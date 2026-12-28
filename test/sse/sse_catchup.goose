// A timed plod::sse_begin books its pause before the head, so no MORE comes
// until that pause ends, even with a first page already sent: a stream that
// begins with more to send wakes itself to continue the catch-up at once,
// and a call that sends without pausing again gets MORE next.
import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import plod from "../../";
import expect from "../";
import common;

struct App { log: u8[>..]& }

fn handle(cx) {
    if plod::resumed(cx) {
        if cx.kind == http::WAKE {
            // The wake that ends the first pause: the next page, with no
            // pause again, so the client's MORE follows.
            cx.app.log.append("W ");
            plod::sse_event(cx, "note", "two", "2");
        } else if cx.kind == http::MORE {
            cx.app.log.append("M ");
            plod::end(cx);
        } else if cx.kind == http::CLOSED {
            cx.app.log.append("C ");
        } else {
            abort("unexpected SSE event");
        }
    } else {
        let to = plod::sse_begin(cx, Use.Events, 1000);
        if cx.out.head { return; }
        // More to send, but no MORE comes until the booked pause ends, so
        // wake the stream's own address to continue the catch-up at once.
        http::wake(to, 0);
        plod::sse_event(cx, "note", "one", "1");
    }
}

fn main() {
    var log: u8[>..] = [];
    var app = App { log: log };
    // The injected wake stands in for the self-wake above: serve_one's loop
    // is driven by its wakes list, and http::wake only mails the exchange's
    // box here, which nothing reads.
    let out = plod::serve_one(expect::request("GET", "/events"), app, St { .. },
                              [plod::Wake { .. }]) { cx => handle(cx); };
    expect::same(expect::body_of(out),
                 str("1d\r\nid: 1\nevent: note\ndata: one\n\n\r\n",
                     "1d\r\nid: 2\nevent: note\ndata: two\n\n\r\n0\r\n\r\n"),
                 "both pages, then the end");
    expect::same(log, "W M ", "no MORE before the wake, MORE after it");
    print("SSE catch-up: ok");
}
