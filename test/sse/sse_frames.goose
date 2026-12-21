import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";
import common;

struct Update { text: u8[], n: i64 }
fn format(out: u8[>..]&, v: const Update&) { plod::format_fields(out, v); }

// Fails the test unless F fails the route with 500 bad_sse_field.
inline fn refused<F>() {
    let failed = plod::attempt() { F(); };
    var n = 0;
    for f in failed {
        assert(f.status == 500 && f.code == "bad_sse_field");
        n++;
    }
    assert(n == 1);
}

fn main() {
    expect::same(frame() { cx => plod::sse_data(cx, "one\n\ntwo\n"); },
                 "data: one\ndata: \ndata: two\ndata: \n\n", "LF and empty lines");
    expect::same(frame() { cx => plod::sse_data(cx, "one\r\ntwo\rthree\r\n"); },
                 "data: one\ndata: two\ndata: three\ndata: \n\n", "CRLF and CR");
    expect::same(frame() { cx => plod::sse_data(cx, ""); }, "data: \n\n", "empty data");
    expect::same(frame() { cx => plod::sse_event(cx, "update", "first\nsecond"); },
                 "event: update\ndata: first\ndata: second\n\n", "named event");
    expect::same(frame() { cx => plod::sse_event(cx, "", "default"); },
                 "data: default\n\n", "default event");
    // A name or an id that would split the event, or that the browser would
    // ignore, fails the route with 500 bad_sse_field, writing nothing.
    expect::same(frame() { cx =>
        refused() { plod::sse_event(cx, "bad\nevent", "ignored"); };
        refused() { plod::sse_event(cx, "bad\revent", "ignored"); };
        plod::sse_data(cx, "\nevent: still data");
    }, "data: \ndata: event: still data\n\n", "field injection");
    expect::same(frame() { cx =>
        plod::sse_event(cx, "note", "first", "41");
        plod::sse_event(cx, "", "second", "42");
    }, "id: 41\nevent: note\ndata: first\n\nid: 42\ndata: second\n\n", "ids");
    expect::same(frame() { cx =>
        refused() { plod::sse_event(cx, "note", "ignored", ""); };
        refused() { plod::sse_event(cx, "note", "ignored", "4\n2"); };
        refused() { plod::sse_event(cx, "note", "ignored", "4\r2"); };
        refused() { plod::sse_event(cx, "note", "ignored", "4\x002"); };
        refused() { plod::sse_event(cx, "bad\nevent", "ignored", "42"); };
        refused() { plod::sse_json(cx, Update { text: "no", n: 1 }, "bad\nevent"); };
        refused() { plod::sse_json(cx, Update { text: "no", n: 1 }, "update", ""); };
        plod::sse_json(cx, Update { text: "ok", n: 9 }, "update", "43");
    }, "id: 43\nevent: update\ndata: {\"text\":\"ok\",\"n\":9}\n\n", "ids refused, and JSON with an id");
    expect::same(frame() { cx => plod::sse_comment(cx); }, ": \n\n", "empty heartbeat");
    expect::same(frame() { cx => plod::sse_comment(cx, "alive\r\nretry: 0\n"); },
                 ": alive\n: retry: 0\n: \n\n", "comment lines");
    expect::same(frame() { cx =>
        plod::sse_retry(cx, 2500);
        plod::sse_retry(cx, 0);
        refused() { plod::sse_retry(cx, -1); };
    }, "retry: 2500\n\nretry: 0\n\n", "retry");
    expect::same(frame() { cx =>
        plod::sse_json(cx, Update { text: "hello\nworld", n: 7 }, "update");
        plod::sse_json(cx, Update { text: "ok", n: 8 });
    }, "event: update\ndata: {\"text\":\"hello\\nworld\",\"n\":7}\n\ndata: {\"text\":\"ok\",\"n\":8}\n\n", "JSON writer");
    // Uncaught, the failure cuts the stream: no closing chunk.
    var app = plod::NoState { .. };
    let cut = plod::serve_one(expect::request("GET", "/events"), app, St { .. }) { cx =>
        plod::sse_begin(cx, Use.Events);
        plod::sse_data(cx, "sent");
        plod::sse_event(cx, "bad\nevent", "never");
        plod::end(cx);
    };
    expect::same(expect::body_of(cut), "c\r\ndata: sent\n\n\r\n", "cut at a bad field");
    print("SSE frames: ok");
}
