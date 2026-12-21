// A wake of a stream's own address while the stream asks a lane, as a
// publisher's: the ask waits on for its reply, which comes as REPLY, and the
// route's next pause gets the wake at once. Past the ask's limit, the wake
// ends the ask as its TIMEOUT does.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";

enum Feeds { Next }

enum Use { None, Stream, Feed }

// late is read at the request: a later call has no head.
struct St { use: Use = Use.None, late: bool = false }

// What the case functions saw, in order: T, L for an ask past its limit, R,
// B for the wake given to the pause, W, t for the ask's TIMEOUT, C.
struct App { to: plod::Lane<Feeds, Use>, log: u8[>..]& }

fn handle(cx) {
    if plod::resumed(cx) {
        plod::on_reply(cx) { resume(cx.state.use, cx); };
    } else {
        cx.state.late = cx.req.target == "/late";
        plod::route(cx) { plod::sse_begin(cx, Use.Stream, 1000); };
    }
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

// At the pause's TIMEOUT, asks the lane: on /late, for a millisecond, which
// has passed when the wake comes.
fn resume(u: Use.Stream, cx) {
    if cx.kind == http::TIMEOUT {
        cx.app.log.append("T ");
        let late = cx.state.late;
        plod::ask(cx, cx.app.to, Feeds.Next, if late { 1 } else { 5000 });
        if late {
            cx.app.log.append("L ");
            sleep_ms(3);
        }
    } else if cx.kind == http::WAKE {
        cx.app.log.append("W ");
        plod::sse_data(cx, "woken");
        plod::end(cx);
    } else if cx.kind == http::CLOSED {
        cx.app.log.append("C ");
    }
}

fn resume(u: Use.Feed, cx) {
    if cx.kind == http::TIMEOUT {
        cx.app.log.append("t ");
        plod::end(cx);
        return;
    }
    cx.app.log.append("R ");
    resume(plod::job<Feeds>(cx), cx);
}

// Sends the reply, and pauses again, which takes the wake that came during
// the ask: serve_one, which has no loop, finds it in the exchange's box.
fn resume(u: Feeds.Next, cx) {
    plod::sse_data(cx, str(plod::answer<i64>(cx)));
    cx.state.use = Use.Stream;
    let to = plod::pause(cx, 1000);
    var rung = 0;
    http::mail_take(http::Box { handle: to.box }) { key, tag, bytes => if key == to.key { rung++; } };
    if rung == 1 { cx.app.log.append("B "); }
}

fn main() {
    let box, e = http::mail_open(16, 256);
    http::exit_on_error(e);
    var log: u8[>..] = [];
    var app = App { to: plod::lane_of<Feeds>(box, Use.Feed), log: log };
    let reply = plod::play(app.to, Feeds.Next) { u, a => plod::reply_value(a, 42); };
    let wakes = [plod::Wake { timeout: true }, plod::Wake { doorbell: true }, plod::wake(reply), plod::Wake { .. }];

    let out = plod::serve_one(expect::request("GET", "/"), app, St { .. }, wakes) { cx => handle(cx); };
    expect::same(expect::body_of(out), "a\r\ndata: 42\n\n\r\nd\r\ndata: woken\n\n\r\n0\r\n\r\n", "body");
    expect::same(log, "T R B W ", "a wake during the ask");

    log.clear();
    let late = plod::serve_one(expect::request("GET", "/late"), app, St { .. },
                               [plod::Wake { timeout: true }, plod::Wake { doorbell: true }, plod::Wake { timeout: true }])
               { cx => handle(cx); };
    expect::same(expect::body_of(late), "0\r\n\r\n", "late body");
    expect::same(log, "T L t ", "a wake past the ask's limit");
    http::mail_close(box);
    print("a wake during an ask: ok");
}
