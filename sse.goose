// Server-Sent Events over the ordinary response stream.
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";

// A 200 event stream, with u in cx.state.use as for begin. Pause it with
// plod::pause and finish it with plod::end.
fn sse_begin<S, A, R>(cx: Cx<S, A, R>&, u) {
    let common = sse_fields(cx);
    begin(cx, 200, "text/event-stream", -1, u);
    cx.out.common = common;
}

// sse_begin, paused for ms milliseconds from the start, as plod::begin's
// form with ms: a stream that goose-http has no room to pause fails with
// 503 unavailable and Retry-After before its head. Returns the stream's
// address, as plod::pause does.
fn sse_begin<S, A, R>(cx: Cx<S, A, R>&, u, ms: i64) -> http::MailAddress {
    let common = sse_fields(cx);
    let to = begin(cx, 200, "text/event-stream", -1, u, ms);
    cx.out.common = common;
    return to;
}

// Adds an event stream's fields to the answer's common ones, in scratch,
// and returns the common fields before them, which the caller puts back.
fn sse_fields(cx) -> const u8[:] {
    let common = cx.out.common;
    let at = cx.scratch.len;
    cx.scratch.append(common);
    cx.scratch.append("Cache-Control: no-cache\r\nX-Accel-Buffering: no\r\n");
    cx.out.common = cx.scratch[at..];
    return common;
}

// One complete event. An empty name leaves the browser's default event
// type. A name containing CR or LF, which would split the event, fails the
// route with 500 bad_sse_field, which cuts the stream short, before
// anything is written.
fn sse_event(cx, event: const u8[:], data: const u8[:]) {
    guard position(event, '\r') < 0 && position(event, '\n') < 0 else { fail(cx, 500, "bad_sse_field"); }
    var frame: u8[>..] = [];
    if event.len > 0 { format(frame, "event: ", event, "\n"); }
    sse_lines(frame, "data: ", data);
    frame.push('\n');
    send(cx, frame);
}

// One complete event with an id, which the browser sends back as
// Last-Event-ID when it reconnects. An id that is empty, which would clear
// the browser's, or holds CR, LF, or NUL, which the browser would ignore,
// fails the route with 500 bad_sse_field, as a name with CR or LF does.
fn sse_event(cx, event: const u8[:], data: const u8[:], id: const u8[:]) {
    guard id.len > 0 && position(id, '\r') < 0 && position(id, '\n') < 0 && position(id, 0 as u8) < 0 else {
        fail(cx, 500, "bad_sse_field");
    }
    guard position(event, '\r') < 0 && position(event, '\n') < 0 else { fail(cx, 500, "bad_sse_field"); }
    var frame: u8[>..] = [];
    format(frame, "id: ", id, "\n");
    if event.len > 0 { format(frame, "event: ", event, "\n"); }
    sse_lines(frame, "data: ", data);
    frame.push('\n');
    send(cx, frame);
}

fn sse_data(cx, data: const u8[:]) { sse_event(cx, "", data); }

// The same format overload plod::json uses must write JSON for v.
fn sse_json(cx, v, event: const u8[:] = "") {
    var data: u8[>..] = [];
    format(data, v);
    sse_event(cx, event, data);
}

fn sse_json(cx, v, event: const u8[:], id: const u8[:]) {
    var data: u8[>..] = [];
    format(data, v);
    sse_event(cx, event, data, id);
}

// A comment keeps the connection active without dispatching an event.
fn sse_comment(cx, text: const u8[:] = "") {
    var frame: u8[>..] = [];
    sse_lines(frame, ": ", text);
    frame.push('\n');
    send(cx, frame);
}

// The browser's reconnect delay in milliseconds. A negative one fails the
// route with 500 bad_sse_field, as a bad event name does.
fn sse_retry(cx, ms: i64) {
    guard ms >= 0 else { fail(cx, 500, "bad_sse_field"); }
    send(cx, str("retry: ", ms, "\n\n"));
}

// SSE recognizes LF, CRLF, and bare CR. Prefix every line, including an
// empty last one, so data cannot inject another field or end an event.
fn sse_lines(out: u8[>..]&, prefix: const u8[:], text: const u8[:]) {
    var start = 0;
    var i = 0;
    while i < text.len {
        if text[i] == '\r' || text[i] == '\n' {
            format(out, prefix, text[start..i], "\n");
            if text[i] == '\r' && i + 1 < text.len && text[i + 1] == '\n' { i++; }
            start = i + 1;
        }
        i++;
    }
    format(out, prefix, text[start..], "\n");
}
