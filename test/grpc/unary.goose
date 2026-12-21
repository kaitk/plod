// plod.grpc on a unary route, byte for byte over HTTP/1.1, where the
// trailers end the chunked body: the request's message unframed and the
// reply framed with grpc-status 0, a Trailers-Only status with its message
// percent-encoded, the refusals of a request that isn't one gRPC message,
// and grpc-status 12 for a call no route serves.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import plod.grpc;
import expect from "../";

let GRPC = "Content-Type: application/grpc\r\nTE: trailers\r\n";

// Echo's reply is the request's message; Fail answers with the status the
// message's first byte names, and a message of the rest.
fn handle(cx) {
    plod::routes(cx) { cx =>
        plod::post(cx, "/test.Service/Echo") {
            let m = plod::grpc_message(cx, plod::body(cx));
            plod::grpc_reply(cx) { out => out.append(m); };
        };
        plod::post(cx, "/test.Service/Fail") {
            let m = plod::grpc_message(cx, plod::body(cx));
            plod::grpc_status(cx, m[0] as i32, m[1..]);
        };
        plod::grpc_unimplemented(cx);
    };
}

fn call(path: const u8[:], fields: const u8[:], body: const u8[:]) -> u8[>..] {
    var text = str("POST ", path, " HTTP/1.1\r\n", fields, "Content-Length: ", body.len, "\r\n\r\n");
    text.append(body);
    return plod::serve_one(text) { cx => handle(cx); };
}

fn main() {
    expect::same(call("/test.Service/Echo", GRPC, "\x00\x00\x00\x00\x02hi"),
                 str("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Type: application/grpc\r\n\r\n",
                     "7\r\n\x00\x00\x00\x00\x02hi\r\n0\r\ngrpc-status: 0\r\n\r\n"), "echo");
    expect::same(call("/test.Service/Echo", GRPC, "\x00\x00\x00\x00\x00"),
                 str("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Type: application/grpc\r\n\r\n",
                     "5\r\n\x00\x00\x00\x00\x00\r\n0\r\ngrpc-status: 0\r\n\r\n"), "empty message");
    expect::same(call("/test.Service/Fail", GRPC, "\x00\x00\x00\x00\x09\x0550% \xc3\xa9\r\n"),
                 str("HTTP/1.1 200 OK\r\nContent-Type: application/grpc\r\ngrpc-status: 5\r\n",
                     "grpc-message: 50%25 %C3%A9%0D%0A\r\nContent-Length: 0\r\n\r\n"), "Trailers-Only");

    // Bodies that aren't one message: compressed, 12, with the encodings
    // taken; and two messages, a short frame, and none, 13.
    expect::same(call("/test.Service/Echo", GRPC, "\x01\x00\x00\x00\x02hi"),
                 str("HTTP/1.1 200 OK\r\nContent-Type: application/grpc\r\ngrpc-status: 12\r\n",
                     "grpc-message: message compression not supported\r\ngrpc-accept-encoding: identity\r\n",
                     "Content-Length: 0\r\n\r\n"), "compressed");
    for b in ["\x00\x00\x00\x00\x01h\x00\x00\x00\x00\x01i", "\x00\x00\x00\x00\x03hi", "\x00\x00", ""] {
        expect::same(call("/test.Service/Echo", GRPC, b),
                     str("HTTP/1.1 200 OK\r\nContent-Type: application/grpc\r\ngrpc-status: 13\r\n",
                         "grpc-message: not one message\r\nContent-Length: 0\r\n\r\n"), "not one message");
    }

    // A client that isn't gRPC's gets an HTTP status: 415 for another
    // Content-Type. A call without TE: trailers is served. A suffix and
    // parameters are gRPC's.
    let plain = call("/test.Service/Echo", "Content-Type: application/grpcx\r\nTE: trailers\r\n", "\x00\x00\x00\x00\x00");
    expect::same(expect::status_of(plain), "HTTP/1.1 415 Unsupported Media Type", "another type");
    let no_te = call("/test.Service/Echo", "Content-Type: application/grpc\r\n", "\x00\x00\x00\x00\x00");
    expect::same(str(find(no_te, "grpc-status: 0\r\n") > 0), "true", "no TE");
    for t in ["application/grpc+proto", "Application/GRPC; charset=utf-8"] {
        let out = call("/test.Service/Echo", str("Content-Type: ", t, "\r\nTE: trailers\r\n"), "\x00\x00\x00\x00\x00");
        expect::same(str(find(out, "grpc-status: 0\r\n") > 0), "true", t);
    }

    // An unknown method gets 12, and the same path without gRPC's
    // Content-Type, plod::routes' 404.
    expect::same(call("/test.Service/Other", GRPC, ""),
                 str("HTTP/1.1 200 OK\r\nContent-Type: application/grpc\r\ngrpc-status: 12\r\n",
                     "grpc-message: unknown method /test.Service/Other\r\nContent-Length: 0\r\n\r\n"), "unknown");
    expect::same(expect::status_of(call("/test.Service/Other", "", "")), "HTTP/1.1 404 Not Found", "not gRPC");
    print("plod.grpc, unary: ok");
}
