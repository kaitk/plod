// A response begun that Plod can't finish is cut (http::cut), on HTTP/1.1
// and on HTTP/2, where the route fails mid-body, where the request's body
// passes its limit, and where a pause finds no timer free: the framing is
// Cut, no closing chunk is written, HTTP/1.1 doesn't keep the connection
// and HTTP/2 does, and the route gets CLOSED once. A body past its limit
// with no response open, read in pieces or gathered, gets a whole 413, and
// HTTP/2 keeps the connection.
import std;
import http from "github.com/kaitk/goose-http@v0.8.11";
import plod from "../../";
import expect from "../";

enum Use { None, Rows, Body }

struct St { use: Use = Use.None }

struct App { closed: i64 = 0 }

fn resume(u: Use.None, cx) {}

fn resume(u: Use.Rows, cx) {
    if cx.kind == http::CLOSED { cx.app.closed++; }
}

fn resume(u: Use.Body, cx) {
    if cx.kind == http::CLOSED { cx.app.closed++; }
}

fn handle(cx) {
    if plod::resumed(cx) {
        resume(cx.state.use, cx);
    } else if cx.req.target == "/fail" {
        plod::route(cx) {
            plod::begin(cx, 200, "text/plain", -1, Use.Rows);
            plod::send(cx, "row1\n");
            plod::fail(cx, 500, "broken");
        };
    } else if cx.req.target == "/pause" {
        plod::route(cx) {
            plod::begin(cx, 200, "text/plain", -1, Use.Rows);
            plod::send(cx, "row1\n");
            plod::pause(cx, 50);
        };
    } else if cx.req.target == "/unbegun" {
        plod::route(cx) { plod::body_in_pieces(cx, 4, Use.Body); };
    } else if cx.req.target == "/gathered" {
        plod::route(cx) { plod::text(cx, 200, plod::body(cx, 4)); };
    } else {
        plod::route(cx) {
            plod::body_in_pieces(cx, 4, Use.Body);
            plod::begin(cx, 200, "text/plain", -1, Use.Body);
            plod::send(cx, "row1\n");
        };
    }
}

// Delivers kind with data to the exchange, as serve does, with no body yet
// at the request.
fn give(kind: u8, req: http::Request, data: const u8[:], tag: i32, st: plod::Slot<St>&, app: App&, out: http::Reply) {
    plod::deliver(http::Event { kind: kind, req: req, data: data, whole: false, trailers: "", tag: tag },
                  st, app, out) { cx => handle(cx); };
}

// The response to the request for target, after its second event, on a
// connection of minor's version.
fn cut(target: const u8[:], minor: i32) {
    let unbegun = target == "/unbegun" || target == "/gathered";
    let text = if target == "/body" || unbegun {
        str("POST ", target, " HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\n")
    } else {
        str("GET ", target, " HTTP/1.1\r\nHost: x\r\n\r\n")
    };
    let req, status = http::parse(text);
    assert(status == 200);
    var app = App { .. };
    var out: u8[>..] = [];
    var keep = true;
    var stream = http::Stream { .. };
    var st = plod::Slot<St> { state: St { .. } };
    let reply = http::Reply { buf: out, common: "", keep_alive: keep, minor: minor, head: false, stream: stream };
    give(http::REQUEST, req, "", 0, st, app, reply);
    if target == "/pause" {
        assert(stream.waiting);
        stream.waiting = false;
        give(http::TIMEOUT, req, "", http::NO_ROOM, st, app, reply);
    } else if target == "/body" || unbegun {
        give(http::BODY, req, "too long", 0, st, app, reply);
    }
    expect::same(str(stream.open), "false", str(target, " open, minor ", minor));
    expect::same(str(keep), str(minor == http::H2_MINOR), str(target, " kept, minor ", minor));
    if unbegun {
        // No response was open: a whole 413, and HTTP/2 keeps the connection.
        assert(find(out, "413") >= 0);
    } else {
        assert(stream.framing == http::Framing.Cut);
        // Only HTTP/1.1 writes a closing chunk, so this check matters there.
        assert(find(out, "\r\n0\r\n\r\n") < 0);
        expect::same(str(app.closed), "1", str(target, " CLOSED"));
    }
    // goose-http's CLOSED, as HTTP/1.1 gives after a cut, reaches no route.
    let closed = app.closed;
    give(http::CLOSED, req, "", 0, st, app, reply);
    expect::same(str(app.closed), str(closed), str(target, " CLOSED again, minor ", minor));
}

fn main() {
    for target in ["/fail", "/body", "/pause", "/unbegun", "/gathered"] {
        cut(target, 1);
        cut(target, http::H2_MINOR);
    }
    print("a response begun and not finished is cut: ok");
}
