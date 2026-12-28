// plod.grpc with plod.grpc_gzip: a gzip message decoded for its route, one
// that isn't compressed taken as it is, the limit on both of its lengths,
// damaged gzip, and another encoding.
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import compress from "github.com/kaitk/goose-compress@v0.1.8";
import plod from "../../";
import plod.grpc;
import plod.grpc_gzip;
import expect from "../";

let GRPC = "Content-Type: application/grpc\r\nTE: trailers\r\n";
let LIMIT = 1000;

// Answers with the message's length and its first bytes.
fn handle(cx) {
    plod::routes(cx) { cx =>
        plod::post(cx, "/test.Service/Head") {
            let m = plod::grpc_message(cx, plod::body(cx), LIMIT);
            plod::grpc_reply(cx) { out => format(out, m.len, " ", m[..min(m.len, 4)]); };
        };
    };
}

// message in its frame, with the flag byte flag.
fn frame(flag: u8, message: const u8[:]) -> u8[>..] {
    var f: u8[>..] = [];
    f.push(flag);
    for k in 4 { f.push((message.len >> (24 - 8 * k)) as! u8); }
    f.append(message);
    return f;
}

fn gzip(data: const u8[:]) -> u8[>..] {
    var z: u8[>..] = [];
    compress::compress(data, z);
    return z;
}

fn call(fields: const u8[:], body: const u8[:]) -> u8[>..] {
    var text = str("POST /test.Service/Head HTTP/1.1\r\n", GRPC, fields, "Content-Length: ", body.len, "\r\n\r\n");
    text.append(body);
    return plod::serve_one(text) { cx => handle(cx); };
}

fn replies(fields: const u8[:], body: const u8[:], want: const u8[:], label: const u8[:]) {
    // The chunk's size, in hexadecimal: one digit for every reply here.
    let size = "0123456789abcdef"[want.len + 5..want.len + 6];
    expect::same(call(fields, body),
                 str("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Type: application/grpc\r\n\r\n",
                     size, "\r\n", frame(0, want), "\r\n0\r\ngrpc-status: 0\r\n\r\n"), label);
}

fn refuses(fields: const u8[:], body: const u8[:], status: i64, more: const u8[:], label: const u8[:]) {
    expect::same(call(fields, body),
                 str("HTTP/1.1 200 OK\r\nContent-Type: application/grpc\r\ngrpc-status: ", status, "\r\n", more,
                     "\r\nContent-Length: 0\r\n\r\n"), label);
}

fn main() {
    let coded = "grpc-encoding: gzip\r\n";
    var text: u8[>..] = [];
    while text.len < LIMIT { text.append("abcdefgh"); }

    replies(coded, frame(1, gzip(text)), "1000 abcd", "gzip, at the limit");
    replies(coded, frame(1, gzip("")), "0 ", "gzip, empty");
    replies(coded, frame(0, "abcdef"), "6 abcd", "not compressed, though the call names gzip");

    text.push('i');
    let large = "grpc-message: message larger than 1000 bytes";
    refuses(coded, frame(1, gzip(text)), plod::GRPC_RESOURCE_EXHAUSTED, large, "a byte over the limit");
    replies(coded, frame(0, text), "1001 abcd", "not compressed, bounded by plod::body");
    var empties: u8[>..] = [];
    while empties.len <= LIMIT { empties.append(gzip("")); }
    refuses(coded, frame(1, empties), plod::GRPC_RESOURCE_EXHAUSTED, large, "over the limit before it's decoded");

    var bad = gzip("abcdef");
    bad[bad.len - 5] ^= 1;
    let damaged = "grpc-message: message is not whole gzip";
    refuses(coded, frame(1, bad), plod::GRPC_INTERNAL, damaged, "a wrong checksum");
    refuses(coded, frame(1, bad[..bad.len - 8]), plod::GRPC_INTERNAL, damaged, "cut short");
    refuses(coded, frame(1, ""), plod::GRPC_INTERNAL, damaged, "nothing");
    refuses(coded, frame(1, gzip("abc"))[..20], plod::GRPC_INTERNAL, "grpc-message: not one message", "a short frame");
    refuses(coded, frame(2, "abc"), plod::GRPC_INTERNAL, "grpc-message: not one message", "an unknown flag");

    let other = "grpc-message: message compression not supported\r\ngrpc-accept-encoding: identity,gzip";
    refuses("grpc-encoding: zstd\r\n", frame(1, "abc"), plod::GRPC_UNIMPLEMENTED, other, "another encoding");
    refuses("", frame(1, gzip("abc")), plod::GRPC_UNIMPLEMENTED, other, "no encoding named");
    print("plod.grpc_gzip, unary: ok");
}
