// gRPC's unary calls on a route, by gRPC's protocol over HTTP/2
// (github.com/grpc/grpc/blob/master/doc/PROTOCOL-HTTP2.md): the request's
// one message, the answer's one message with grpc-status in its trailers,
// an error as Trailers-Only, and grpc-status 12 for a call no route serves.
// The messages are bytes, which plod.protobuf reads and writes. A program
// imports it as its own module, `import plod.grpc;`.
//
//   plod::post_body(cx, "/benchmark.BenchmarkService/GetSum") { body =>
//       let m = plod::grpc_message(cx, body);
//       ...
//       plod::grpc_reply(cx) { out => plod::pb_put_int32(out, 1, sum); };
//   };
//   plod::grpc_unimplemented(cx);
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@v0.6.2";

// gRPC's status codes (grpc.github.io/grpc/core/md_doc_statuscodes.html).
let GRPC_OK = 0;
let GRPC_CANCELLED = 1;
let GRPC_UNKNOWN = 2;
let GRPC_INVALID_ARGUMENT = 3;
let GRPC_DEADLINE_EXCEEDED = 4;
let GRPC_NOT_FOUND = 5;
let GRPC_ALREADY_EXISTS = 6;
let GRPC_PERMISSION_DENIED = 7;
let GRPC_RESOURCE_EXHAUSTED = 8;
let GRPC_FAILED_PRECONDITION = 9;
let GRPC_ABORTED = 10;
let GRPC_OUT_OF_RANGE = 11;
let GRPC_UNIMPLEMENTED = 12;
let GRPC_INTERNAL = 13;
let GRPC_UNAVAILABLE = 14;
let GRPC_DATA_LOSS = 15;
let GRPC_UNAUTHENTICATED = 16;

let GRPC_TYPE = "application/grpc";

// Whether req is a gRPC call: a POST whose Content-Type is
// application/grpc, alone, with a suffix such as +proto, or with
// parameters.
fn is_grpc(req: const http::Request&) -> bool {
    guard req.method == "POST" else { return false; }
    let v, found = http::field_of(req, "content-type");
    let n = GRPC_TYPE.len;
    guard found && v.len >= n && http::same_name(v[..n], GRPC_TYPE) else { return false; }
    return v.len == n || v[n] == '+' || v[n] == ';';
}

// The one message of a unary call, body being its request's (plod::body,
// plod::post_body). A request that isn't a gRPC call (is_grpc) fails with
// 415 unsupported_media_type, and one without TE: trailers, which every
// gRPC client sends, with 400 te_required, in the program's error shape:
// gRPC answers a client that isn't one with an HTTP status. A compressed
// message, in an encoding nothing here decodes, gets grpc-status 12
// UNIMPLEMENTED and grpc-accept-encoding: identity, and a body that isn't one
// message, a flag byte, a 4-byte length, and that many bytes, gets 13
// INTERNAL; both leave the route answered.
fn grpc_message(cx, body: const u8[:]) -> const u8[:] {
    guard is_grpc(cx.req) else { fail(cx, 415, "unsupported_media_type"); }
    let te, has_te = http::field_of(cx.req, "te");
    guard has_te && http::same_name(te, "trailers") else { fail(cx, 400, "te_required"); }
    guard body.len >= 5 && body[0] == 0 &&
          (body[1] as i64 << 24 | body[2] as i64 << 16 | body[3] as i64 << 8 | body[4] as i64) == body.len - 5 else {
        if body.len >= 5 && body[0] == 1 {
            grpc_status(cx, GRPC_UNIMPLEMENTED, "message compression not supported") {
                field(cx, "grpc-accept-encoding", "identity");
            };
        } else {
            grpc_status(cx, GRPC_INTERNAL, "not one message");
        }
        return [Failure { status: 0, at: -1, code: "", detail: "", challenge: "" }] from attempt;
    }
    return body[5..];
}

// Answers the call with its one message, which F(out) appends to out, and
// grpc-status 0 in the trailers.
//
//   plod::grpc_reply(cx) { out => plod::pb_put_int32(out, 1, sum); };
inline fn grpc_reply<F>(cx) {
    var m: u8[>..] = [0, 0, 0, 0, 0];
    F(&m);
    let n = m.len - 5;
    m[1] = (n >> 24) as! u8;
    m[2] = (n >> 16) as! u8;
    m[3] = (n >> 8) as! u8;
    m[4] = n as! u8;
    trailed(cx.out, 200, GRPC_TYPE, m, "grpc-status: 0\r\n");
}

// Answers the call with grpc-status code and, unless message is empty,
// grpc-message, percent-encoded as gRPC asks, as gRPC's Trailers-Only: a
// head and no body. A route returns after it, as after any answer.
fn grpc_status(cx, code: i32, message: const u8[:] = "") {
    grpc_status(cx, code, message) {};
}

// The same, with fields of the route's own, which F writes with
// plod::field.
inline fn grpc_status<F>(cx, code: i32, message: const u8[:] = "") {
    http::start(cx.out, 200);
    http::field(cx.out, "Content-Type", GRPC_TYPE);
    var v: u8[..12] = [];
    format(v, code);
    http::field(cx.out, "grpc-status", v);
    if message.len > 0 {
        var m: u8[>..] = [];
        for c in message {
            if c < 0x20 || c > 0x7e || c == '%' {
                m.push('%');
                m.push("0123456789ABCDEF"[c >> 4]);
                m.push("0123456789ABCDEF"[c & 15]);
            } else {
                m.push(c);
            }
        }
        http::field(cx.out, "grpc-message", m);
    }
    in_head(cx, F);
    http::finish(cx.out, http::NO_TYPE, "");
}

// Answers a gRPC call (is_grpc) that no route before it took with
// grpc-status 12 UNIMPLEMENTED, as gRPC answers an unknown service or
// method, and takes it. Placed last in plod::routes' block; any other
// request goes on to its 404 or 405.
fn grpc_unimplemented<S, A>(cx: Cx<S, A, http::Router>&) {
    guard untaken(cx) && is_grpc(cx.req) else { return; }
    taken(cx);
    grpc_status(cx, GRPC_UNIMPLEMENTED, str("unknown method ", http::path_of(cx.req.target)));
}
