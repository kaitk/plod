// A route that fails with its response begun is cut, and gets CLOSED from
// Plod: plod::try_ask there finds no room, as at goose-http's own CLOSED,
// and sends no job.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";

enum Jobs { Release }

enum Use { None, Stream, Release }

struct St { use: Use = Use.None }

struct App { to: plod::Lane<Jobs>, log: u8[>..]& }

fn handle(cx) {
    if plod::resumed(cx) {
        plod::on_reply(cx) { resume(cx.state.use, cx); };
    } else {
        plod::route(cx) {
            plod::begin(cx, 200, "text/plain", -1, Use.Stream);
            plod::send(cx, "a");
            plod::fail(cx, 500, "boom");
        };
    }
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }
fn resume(u: Use.Release, cx) { plod::fail(cx, 500, "not_waiting"); }

fn resume(u: Use.Stream, cx) {
    if cx.kind == http::CLOSED {
        let sent = plod::try_ask(cx, cx.app.to, Jobs.Release, Use.Release);
        let said: u8[>..] = if sent == plod::NO_ROOM { "no room" } else { str("sent ", sent) };
        cx.app.log.append(said);
    }
}

fn main() {
    let box, e = http::mail_open(4, 256);
    http::exit_on_error(e);
    var log: u8[>..] = [];
    var app = App { to: plod::lane_of<Jobs>(box), log: log };
    plod::serve_one(expect::request("GET", "/"), app, St { .. }, []) { cx => handle(cx); };
    expect::same(log, "no room", "try_ask at Plod's CLOSED");
    let jobs = http::mail_take(box) { key, tag, bytes => assert(bytes.len > 0); };
    assert(jobs == 0 && http::gather_promised == 0);
    http::mail_close(box);
    print("an ask at Plod's CLOSED: ok");
}
