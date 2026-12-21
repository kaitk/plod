// plod::own_waits: a route that waits itself, as on a socket, gets the WAKE,
// the TIMEOUT, and the CLOSED of a client that goes, in its resume, and
// answers a wait goose-http has no room for in the call, while a lane's wait
// still gets Plod's 504. serve_one gives a wait no socket, so the route
// waits with http::later, the wait http::wait_socket begins too.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";

enum Jobs { Slow }

enum Use { None, Socket, Stream, Asked }

struct St { use: Use = Use.None, wakes: i64 = 0 }

// What the case functions saw, in order: W and the WAKE's bytes, T, C.
struct App { to: plod::Lane<Jobs, Use>, log: u8[>..]& }

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

// The first WAKE waits again, as a query does between its socket's steps.
fn resume(u: Use.Socket, cx) {
    if cx.kind == http::WAKE {
        format(cx.app.log, "W", cx.reply, " ");
        cx.state.wakes++;
        if cx.state.wakes == 1 {
            wait(cx);
        } else {
            plod::text(cx, 200, str("woke ", cx.reply));
        }
    } else if cx.kind == http::TIMEOUT {
        cx.app.log.append("T ");
        plod::json_bytes(cx, 200, "{\"items\":[],\"count\":0}");
    } else if cx.kind == http::CLOSED {
        cx.app.log.append("C ");
        plod::text(cx, 200, "nowhere");
    }
}

// The route's own wait, which with no room it answers itself, in the call.
fn wait(cx) {
    http::later(cx.out, 50);
    guard cx.out.stream.waiting else {
        cx.app.log.append("N ");
        plod::unavailable(cx);
    }
}

fn resume(u: Use.Stream, cx) {}

fn resume(u: Use.Asked, cx) {
    format(cx.app.log, "A", cx.kind, " ");
    resume(plod::job<Jobs>(cx), cx);
}

fn resume(u: Jobs.Slow, cx) { plod::text(cx, 200, "asked"); }

fn handle(cx) {
    if plod::resumed(cx) {
        plod::on_reply(cx) { resume(cx.state.use, cx); };
        return;
    }
    plod::routes(cx) { cx =>
        plod::get(cx, "/socket") {
            plod::own_waits(cx, Use.Socket);
            wait(cx);
        };
        plod::get(cx, "/stream") {
            plod::begin(cx, 200, "text/plain", -1, Use.Stream);
            plod::own_waits(cx, Use.Stream);
            plod::send(cx, "x");
            http::later(cx.out, 50);
            if !cx.out.stream.waiting {
                plod::end(cx);
                cx.app.log.append("E ");
            }
        };
        plod::get(cx, "/ask") { plod::ask(cx, cx.app.to, Jobs.Slow); };
    };
}

fn main() {
    let box, e = http::mail_open(16, 256);
    http::exit_on_error(e);
    var log: u8[>..] = [];
    var app = App { to: plod::lane_of<Jobs>(box, Use.Asked), log: log };
    fn req(target: const u8[:], wakes: const plod::Wake[:]) -> u8[>..] {
        return plod::serve_one(expect::request("GET", target), app, St { .. }, wakes) { cx => handle(cx); };
    }

    // Two WAKEs, the socket ready twice: the route waits again at the first.
    let woke = req("/socket", [plod::Wake { data: "1", tag: http::SOCKET_READY },
                               plod::Wake { data: "2", tag: http::SOCKET_READY }]);
    expect::same(expect::status_of(woke), "HTTP/1.1 200 OK", "woke status");
    expect::same(expect::body_of(woke), "woke 2", "woke body");
    expect::same(log, "W1 W2 ", "woke's calls");

    // A TIMEOUT, after a WAKE, goes to the route, which answers it.
    log.clear();
    let late = req("/socket", [plod::Wake { data: "1" }, plod::Wake { timeout: true }]);
    expect::same(expect::status_of(late), "HTTP/1.1 200 OK", "timeout status");
    expect::same(expect::body_of(late), "{\"items\":[],\"count\":0}", "timeout body");
    expect::same(log, "W1 T ", "timeout's calls");

    // No timer free for the wait, which the route finds in the call, and
    // answers there. A wait asked again at a WAKE has the timer it holds.
    log.clear();
    let early = req("/socket", [plod::Wake { no_room: true }]);
    expect::same(expect::status_of(early), "HTTP/1.1 503 Service Unavailable", "no room's status");
    assert(find(early, "\r\nRetry-After: 1\r\n") >= 0);
    expect::same(log, "N ", "no room's calls");
    log.clear();
    let again = req("/socket", [plod::Wake { data: "1" }, plod::Wake { no_room: true }]);
    expect::same(expect::status_of(again), "HTTP/1.1 500 Internal Server Error", "a wait asked again");
    expect::same(log, "W1 C ", "a wait asked again's calls");

    // A stream that ends there.
    log.clear();
    let ended = req("/stream", [plod::Wake { no_room: true }]);
    assert(ends_with(ended, "\r\n1\r\nx\r\n0\r\n\r\n"));
    expect::same(log, "E ", "a stream ended for no room");

    // A client that goes during the wait: CLOSED, whose answer goes nowhere,
    // and serve_one's 500 for a route that never answered.
    log.clear();
    let gone = req("/socket", [plod::Wake { data: "1" }]);
    expect::same(expect::status_of(gone), "HTTP/1.1 500 Internal Server Error", "closed status");
    assert(find(gone, "nowhere") < 0);
    expect::same(log, "W1 C ", "closed's calls");

    // A lane's wait: Plod answers its TIMEOUT with 504, and the route gets
    // no call, nor a CLOSED when the client goes.
    log.clear();
    let asked = req("/ask", [plod::Wake { timeout: true }]);
    expect::same(expect::status_of(asked), "HTTP/1.1 504 Gateway Timeout", "ask timeout");
    expect::same(log, "", "ask timeout's calls");
    log.clear();
    let left = req("/ask", []);
    expect::same(expect::status_of(left), "HTTP/1.1 500 Internal Server Error", "ask closed");
    expect::same(log, "", "ask closed's calls");

    // And not_served outside serve and serve_one.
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
        state: st, app: app, scratch: scratch, router: none,
    };
    plod::route(cx) { plod::own_waits(cx, Use.Socket); };
    expect::same(expect::body_of(buf), "{\"error\":\"not_served\"}", "not served");
    http::mail_close(box);
    print("plod::own_waits: ok");
}
