// later.goose's cases with the middleware inside plod::routes: a plod::get
// or plod::post behind plod::cors, plod::timed, or both, that asks another
// thread and answers its reply at WAKE, or 504 at TIMEOUT, and one that
// gathers its body first.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";
import common;

fn later_routes(cx, what: const u8[:], which: const u8[:], to: const Lane&) {
    plod::routes(cx) { cx =>
        fn inner() {
            plod::get(cx, "/report") { plod::ask(cx, to, Reports.Report, Use.Report); };
            plod::post(cx, "/report") {
                plod::body(cx);
                plod::ask(cx, to, Reports.Report, Use.Report);
            };
        }
        if which == "cors" {
            plod::cors(cx, CORS) { inner(); };
        } else if which == "timed" {
            plod::timed(cx, false) { inner(); };
        } else {
            plod::timed(cx, false) { plod::cors(cx, CORS) { inner(); }; };
        }
    };
}

// What serve answers to text, whose route asks, given the lane's reply, or
// TIMEOUT for none: the REQUEST, the body's pieces when it doesn't come
// whole, and then the WAKE. common is the loop's fields, another at the
// WAKE, as Date's value changes. The exchange keeps nothing after.
fn answered_later(text: const u8[:], which: const u8[:], timeout: bool = false,
                  what: const u8[:] = "ask") -> u8[>..] {
    let box, e = http::mail_open(2, 256);
    http::exit_on_error(e);
    // A lane of the test's own box, and no thread: the test takes the job.
    let to = plod::lane_of<Reports>(box);
    let reply = reported(to);
    let req, status = http::parse(text);
    if status != 200 { print("parse: ", status, "\n", text); assert(false); }
    let body = text[req.len..];
    let whole = what != "gathered";
    var out: u8[>..] = [];
    var keep = true;
    var stream = expect::stream_in(box);
    var st = plod::Slot<St> { state: St { .. } };
    var app = plod::NoState { .. };
    let first = http::Reply { buf: out, common: "Server: t\r\n", keep_alive: keep, minor: 1, head: false,
                              stream: stream };
    fn send(kind: u8, data: const u8[:]) {
        plod::deliver(http::Event { kind: kind, req: req, data: data, whole: whole, trailers: "" }, st, app, first)
            { cx => later_routes(cx, what, which, to); };
    }
    send(http::REQUEST, if whole { body } else { "" });
    if !whole {
        send(http::BODY, body);
        send(http::END, "");
    }
    if !stream.waiting || out.len > 0 { print(which, " ", what, ": ", out); assert(false); }
    let n = http::mail_take(box) { key, tag, bytes => };
    assert(n == 1);
    sleep_ms(2);
    stream.waiting = false;
    let none = http::Request { .. };
    let later = http::Reply { buf: out, common: "Server: t2\r\n", keep_alive: keep, minor: 1, head: false,
                              stream: stream };
    plod::deliver(http::Event { kind: if timeout { http::TIMEOUT } else { http::REPLY }, req: none,
                                data: if timeout { "" } else { reply.data }, whole: false, trailers: "" },
                  st, app, later) { cx =>
        if plod::resumed(cx) { resume(cx.state.use, cx); } else { later_routes(cx, what, which, to); }
    };
    assert(st.ex.mode == 0 && st.ex.run.cap == 0 && http::gather_promised == 0);
    return out;
}

fn main() {
    let get = expect::request("GET", "/report", "Origin: https://a.example\r\n");
    let got = "Content-Type: text/plain; charset=utf-8\r\nContent-Length: 6\r\n\r\ngot 42";
    expect::same(answered_later(get, "cors"), str("HTTP/1.1 200 OK\r\nServer: t2\r\n", ALLOWED, got));
    // Without Origin, nothing kept.
    let plain = expect::request("GET", "/report");
    expect::same(answered_later(plain, "cors"), str("HTTP/1.1 200 OK\r\nServer: t2\r\nVary: Origin\r\n", got));
    // Timed from the request, which came 2 ms before the reply.
    let timed = answered_later(plain, "timed");
    expect::same(expect::status_of(timed), "HTTP/1.1 200 OK");
    expect::same(timing_in(timed, 2), got);
    let both = answered_later(get, "both");
    expect::same(timing_in(both, 2), str(ALLOWED, got));
    // TIMEOUT's 504.
    let late = answered_later(get, "both", true);
    expect::same(expect::status_of(late), "HTTP/1.1 504 Gateway Timeout");
    expect::same(timing_in(late, 2),
                 str(ALLOWED, "Content-Type: application/json\r\nContent-Length: 19\r\n\r\n{\"error\":\"timeout\"}"));
    // A body gathered first, and then the ask.
    let posted = str("POST /report HTTP/1.1\r\nHost: x\r\nOrigin: https://a.example\r\nContent-Length: 5\r\n\r\nhello");
    expect::same(answered_later(posted, "cors", false, "gathered"),
                 str("HTTP/1.1 200 OK\r\nServer: t2\r\n", ALLOWED, got));
    print("the middleware at WAKE and TIMEOUT: ok");
}
