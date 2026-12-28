// plod::ws_upgrade and plod::ws_read, a WebSocket (RFC 6455) on a route,
// with goose-http's http.websocket. Only a program that imports this module
// needs goose-hash, which its root file declares at the tag goose-http's
// websocket.goose names:
//
//   import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
//   import hash from "github.com/kaitk/goose-hash@v0.0.10";
//   import plod from "github.com/kaitk/plod@<tag>";
//   import plod.websocket;
//
// The program keeps the connection's http::WebSocket in its request state,
// and sends with http::ws_send and http::ws_close on cx.out.
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import http.websocket;

// Answers a request to open a WebSocket with 101 (http::ws_switch), with u
// in cx.state.use: the connection then carries frames into ws, which
// plod::ws_read reads at each later call, as for plod::upgrade. With
// protocol, the 101 names it in Sec-WebSocket-Protocol;
// http::field_of(cx.req, "sec-websocket-protocol") gives those the client
// offered. ws.limit is the longest message it takes; while ws holds part of
// one, it's promised that many bytes of the worker's gather pool, and a
// message the budget can't hold closes the connection with 1013. Refusals,
// in the program's error shape, leave the route: 426 upgrade_required with
// the fields http::ws_check gives; 400 bad_handshake, and for a protocol
// that http::is_field refuses, as http::ws_upgrade answers it; and 501
// not_implemented on an HTTP/2 stream.
fn ws_upgrade<S, A, R>(cx: Cx<S, A, R>&, ws: http::WebSocket&, u, protocol: const u8[:] = "") {
    var status, key, fields = http::ws_check(cx.req, cx.out.minor);
    if status == 101 && protocol.len > 0 && !http::is_field("Sec-WebSocket-Protocol", protocol) { status = 400; }
    guard status == 101 else {
        let code = if status == 426 { "upgrade_required" }
                   else if status == 400 { "bad_handshake" }
                   else { "not_implemented" };
        var body: u8[>..] = [];
        error_body(body, cx.state, status, code, "", -1);
        http::start(cx.out, status);
        cx.out.buf.append(fields);
        http::finish(cx.out, error_type(cx.state), body);
        fail(cx, status, code);   // the first answer wins: this leaves the route
    }
    http::ws_switch(cx.out, key, protocol);
    upgraded(cx, u);
}

// The case function's work for a WebSocket plod::ws_upgrade opened: at
// http::BODY, reads the frames cx.body completes (http::ws_take) and calls
// F(op, data) with each whole message, op http::WS_TEXT or WS_BINARY, data
// lasting until F returns; at http::CLOSED, gives back what ws holds. A
// ping, a Close, and a frame the protocol forbids are answered without F,
// and a Close closes the connection, after which the route gets CLOSED.
// Other kinds, as TIMEOUT, are the case function's.
fn ws_read<S, A, R, F>(cx: Cx<S, A, R>&, ws: http::WebSocket&) {
    if cx.kind == http::BODY {
        http::ws_take(cx.body, ws, cx.out) { op, data, o => F(op, data); };
    } else if cx.kind == http::CLOSED {
        http::ws_release(ws);
    }
}
