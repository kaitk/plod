import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";
import common;

struct App { log: u8[>..]& }

fn handle(cx) {
    if plod::resumed(cx) {
        if cx.kind == http::TIMEOUT {
            cx.app.log.append("T ");
            plod::sse_event(cx, "tick", "ok");
            plod::end(cx);
        } else if cx.kind == http::CLOSED {
            cx.app.log.append("C ");
        } else if cx.kind == http::WAKE {
            // http::wake of the stream's address, as a worker's mail gives it.
            cx.app.log.append("W ");
            plod::sse_event(cx, "note", "new", "7");
            let to = plod::pause(cx, 1000);
            assert(to.key == cx.out.stream.later.key);
        } else {
            abort("unexpected SSE event");
        }
    } else {
        plod::sse_begin(cx, Use.Events);
        if cx.out.head { return; }
        plod::sse_comment(cx, "alive");
        let to = plod::pause(cx, 1000);
        assert(to.key == cx.out.stream.later.key);
    }
}

fn main() {
    var log: u8[>..] = [];
    var app = App { log: log };
    let get = plod::serve_one(expect::request("GET", "/events"), app, St { .. },
                              [plod::Wake { timeout: true }]) { cx => handle(cx); };
    expect::same(get, str("HTTP/1.1 200 OK\r\nCache-Control: no-cache\r\nX-Accel-Buffering: no\r\n",
                          "Transfer-Encoding: chunked\r\nContent-Type: text/event-stream\r\n\r\n",
                          "9\r\n: alive\n\n\r\n16\r\nevent: tick\ndata: ok\n\n\r\n0\r\n\r\n"), "paused stream");
    expect::same(log, "T ", "one timeout, no MORE or CLOSED after end");
    log.clear();
    let woken = plod::serve_one(expect::request("GET", "/events"), app, St { .. },
                                [plod::Wake { .. }, plod::Wake { timeout: true }]) { cx => handle(cx); };
    expect::same(expect::body_of(woken), str("9\r\n: alive\n\n\r\n1d\r\nid: 7\nevent: note\ndata: new\n\n\r\n",
                                             "16\r\nevent: tick\ndata: ok\n\n\r\n0\r\n\r\n"), "woken stream");
    expect::same(log, "W T ", "a wake, then the timeout");
    log.clear();
    let head = plod::serve_one(expect::request("HEAD", "/events"), app, St { .. }) { cx => handle(cx); };
    expect::same(head, str("HTTP/1.1 200 OK\r\nCache-Control: no-cache\r\nX-Accel-Buffering: no\r\n",
                           "Transfer-Encoding: chunked\r\nContent-Type: text/event-stream\r\n\r\n"), "HEAD");
    expect::same(log, "", "HEAD has no later calls");
    let closed = plod::serve_one(expect::request("GET", "/events"), app, St { .. }) { cx => handle(cx); };
    expect::same(expect::body_of(closed), "9\r\n: alive\n\n\r\n", "client leaves during pause");
    expect::same(log, "C ", "CLOSED during pause");
    print("SSE stream: ok");
}
