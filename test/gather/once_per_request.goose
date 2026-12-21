// plod::once runs its block at a request's first call alone, and the code
// around it at every call: with a body longer than the read buffer, which
// plod::post gathers before its block, and at the WAKE after plod::ask and
// the TIMEOUT after plod::pause. plod::later_call is true at each later call.
// plod::timed's log line comes once for each request (once.stderr).
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";

enum Jobs { Sum { n: i64 } }

enum Use { None, Paused, Asked }

struct St { use: Use = Use.None }

struct App { to: plod::Lane<Jobs, Use>, requests: i64 = 0, calls: i64 = 0, later: i64 = 0 }

// Counts each request once, and each call to the handler.
inline fn counted<F>(cx) {
    plod::once(cx) { cx.app.requests++; };
    cx.app.calls++;
    F();
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

fn resume(u: Use.Paused, cx) { plod::text(cx, 200, "paused"); }

fn resume(u: Use.Asked, cx) { resume(plod::job<Jobs>(cx), cx); }

fn resume(u: Jobs.Sum, cx) { plod::text(cx, 200, str("sum ", plod::answer<i64>(cx))); }

fn handle(cx) {
    counted(cx) {
        if plod::later_call(cx) { cx.app.later++; }
        if plod::resumed(cx) {
            plod::on_reply(cx) { resume(cx.state.use, cx); };
        } else {
            plod::timed(cx) {
                plod::routes(cx) { cx =>
                    plod::post(cx, "/up") { plod::text(cx, 200, str(plod::body(cx).len)); };
                    plod::get(cx, "/pause") { plod::pause(cx, 10, Use.Paused); };
                    plod::get(cx, "/ask") { plod::ask(cx, cx.app.to, Jobs.Sum { n: 2 }); };
                };
            };
        }
    };
}

fn main() {
    let box, e = http::mail_open(16, 256);
    http::exit_on_error(e);
    var app = App { to: plod::lane_of<Jobs>(box, Use.Asked) };
    fn req(text: const u8[:], wakes: const plod::Wake[:]) -> u8[>..] {
        app.requests = 0;
        app.calls = 0;
        app.later = 0;
        let out = plod::serve_one(text, app, St { .. }, wakes) { cx => handle(cx); };
        print(expect::status_of(out), " ", expect::body_of(out), ": plod::once ran ", app.requests,
              " time, the code around it ", app.calls, ", plod::later_call true at ", app.later);
        return out;
    }
    fn post(size: i64) -> u8[>..] {
        var body: u8[>..] = [];
        for i in size { body.push('a'); }
        return str("POST /up HTTP/1.1\r\nHost: x\r\nContent-Length: ", size, "\r\n\r\n", body);
    }

    print("a body that fits in the read buffer:");
    req(post(100), []);
    print("one past it, gathered:");
    req(post(10000), []);
    print("plod::pause, then TIMEOUT:");
    req(expect::request("GET", "/pause"), [plod::Wake { timeout: true }]);
    print("plod::ask, then WAKE:");
    let reply = plod::play(app.to, Jobs.Sum { n: 2 }) { u, a => plod::reply_value(a, 42); };
    req(expect::request("GET", "/ask"), [plod::wake(reply)]);

    // Outside serve, with no exchange, a REQUEST is a first call.
    let parsed, status = http::parse("GET / HTTP/1.1\r\nHost: x\r\n\r\n");
    assert(status == 200);
    var buf: u8[>..] = [];
    var keep = true;
    var stream = http::Stream { .. };
    var st = St { .. };
    var scratch: u8[>..] = [];
    var none = plod::NoRouter { .. };
    var cx = plod::Cx<St, App, plod::NoRouter> {
        req:   parsed, body: "", out: http::Reply { buf: buf, common: "", keep_alive: keep, minor: 1, head: false, stream: stream },
        state: st, app: app, scratch: scratch, kind: http::REQUEST, router: none,
    };
    var ran = 0;
    plod::once(cx) { ran++; };
    print("outside serve: plod::once ran ", ran, " time, plod::later_call ", plod::later_call(cx));

    http::mail_close(box);
}
