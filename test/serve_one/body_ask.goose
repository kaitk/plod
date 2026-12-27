// plod::serve_one with a route that asks a lane at a BODY of
// plod::body_in_pieces, for a body that came whole with its head: the body's
// END comes to the resume the ask named, before the reply, and the route
// remembers it in its request state and checks cx.kind before it answers, as
// docs/reference.md §4 requires.
import std;
import http from "github.com/kaitk/goose-http@08dc25822a9d268920d6f2a0be798803655bbc09";
import plod from "../../";
import expect from "../";

// The lane's jobs.
enum Jobs { Write }

enum Use { None, Upload, Write }

// The request state remembers the END the reply needs.
struct St { use: Use = Use.None, ended: bool = false }

struct App { to: plod::Lane<Jobs>, log: u8[>..]& }

fn handle(cx) {
    if plod::resumed(cx) {
        plod::on_reply(cx) { resume(cx.state.use, cx); };
    } else {
        plod::route(cx) {
            plod::body_in_pieces(cx, 1024, Use.Upload);
        };
    }
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

// At the body's one piece, ask the lane to write it.
fn resume(u: Use.Upload, cx) {
    if cx.kind == http::BODY {
        cx.app.log.append("B ");
        plod::ask(cx, cx.app.to, Jobs.Write, Use.Write);
    } else {
        plod::fail(cx, 500, "not_a_body");
    }
}

// The ask's resume. The body's END comes here before the reply: remember it
// and answer nothing, since plod::answer fails with 500 not_a_reply at any
// event but REPLY. At the REPLY, answer with what the lane replied.
fn resume(u: Use.Write, cx) {
    if cx.kind == http::END {
        cx.state.ended = true;
        cx.app.log.append("E ");
        return;
    }
    guard cx.kind == http::REPLY else { plod::fail(cx, 500, "not_expected"); };
    cx.app.log.append("R ");
    assert(cx.state.ended);
    plod::text(cx, 200, str("wrote ", plod::answer<i64>(cx)));
}

// On the lane, the job's run.
fn run(u: Jobs.Write, a) { plod::reply_value(a, 42); }

fn main() {
    let box, e = http::mail_open(32, 256);
    http::exit_on_error(e);
    // A lane of the test's own box, and no thread: the test plays it.
    var log: u8[>..] = [];
    var app = App { to: plod::lane_of<Jobs>(box), log: log };
    let played = plod::play(app.to, Jobs.Write) { u, a => run(u, a); };
    // A body small enough to come whole with its head.
    let out = plod::serve_one(plod::request("PUT", "/up", "", "hello world"), app, St { .. },
                              [plod::wake(played)]) { cx => handle(cx); };
    print("events: ", log);
    print("answer: ", expect::body_of(out));
    expect::same(log, "B E R ", "the events at the resumes");
    expect::same(expect::body_of(out), "wrote 42", "the answer");
    http::mail_close(box);
    print("a body's END during an ask: ok");
}
