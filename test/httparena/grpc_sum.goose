// The HttpArena entry's gRPC GetSum, through its handler: SumRequests in
// gRPC messages, answered with the SumReply and grpc-status 0 in the
// trailers, which an HTTP/1.1 test sees in the chunked body's end; and
// malformed messages, answered with grpc-status 3 in the head.
import std;
import http from "github.com/kaitk/goose-http@v0.6.2";
import compress from "github.com/kaitk/goose-compress@v0.1.6";
import hash from "github.com/kaitk/goose-hash@v0.0.6";
import pg from "github.com/kaitk/goose-postgres@v0.0.13";
import gooseneck from "github.com/paulosuzart/gooseneck@51534fb65fdae2af6d99a0988760d5d7a962bdc0";
import plod from "../../";
import app from "../../bench/httparena/plod/";
import expect from "../";
import common;

fn call(message: const u8[:]) -> u8[>..] {
    var text = str("POST /benchmark.BenchmarkService/GetSum HTTP/1.1\r\nHost: x\r\n",
                   "Content-Type: application/grpc\r\nTE: trailers\r\nContent-Length: ", message.len, "\r\n\r\n");
    text.append(message);
    return entry(text);
}

fn main() {
    // HttpArena's requests/grpc-sum.bin: SumRequest { a: 1, b: 2 }.
    let three = call(bytes("00 00 00 00 04 08 01 10 02"));
    expect::same(expect::status_of(three), "HTTP/1.1 200 OK", "1 + 2: status");
    expect::same(str(find(three, "Content-Type: application/grpc\r\n") > 0), "true", "1 + 2: Content-Type");
    expect::same(hex(chunks(three)), "00 00 00 00 02 08 03", "1 + 2");
    expect::same(three[find(three, "\r\n0\r\n")..], "\r\n0\r\ngrpc-status: 0\r\n\r\n", "1 + 2: trailers");

    // 700 + 999, a varint of two bytes each way.
    expect::same(hex(chunks(call(bytes("00 00 00 00 06 08 bc 05 10 e7 07")))), "00 00 00 00 03 08 a3 0d", "700 + 999");

    // A sum of 0 is the empty SumReply: proto3 leaves out a field at its
    // default.
    expect::same(hex(chunks(call(bytes("00 00 00 00 0d 08 ff ff ff ff ff ff ff ff ff 01 10 01")))), "00 00 00 00 00",
                 "-1 + 1");

    // Each refused in the head, as Trailers-Only: a compressed message with
    // 12, a length that isn't the body's and a short frame with 13, and a
    // truncated varint with 3.
    for m, i in ["01 00 00 00 04 08 01 10 02", "00 00 00 00 05 08 01 10 02", "00 00 00", "00 00 00 00 02 08 81"] {
        let out = call(bytes(m));
        let status = ["12", "13", "13", "3"][i];
        expect::same(expect::status_of(out), "HTTP/1.1 200 OK", "refused");
        expect::same(str(find(out, str("grpc-status: ", status, "\r\n")) > 0), "true", str("grpc-status ", status));
        expect::same(expect::body_of(out), "", "no message");
    }
    let compressed = call(bytes("01 00 00 00 04 08 01 10 02"));
    expect::same(str(find(compressed, "grpc-accept-encoding: identity\r\n") > 0), "true", "accepted encodings");
    let bad = call(bytes("00 00 00 00 02 08 81"));
    expect::same(str(find(bad, "grpc-message: protobuf: truncated varint at byte 1\r\n") > 0), "true",
                 "grpc-message");

    // A request that isn't a gRPC call gets 415 without gRPC's
    // Content-Type. One without TE: trailers is served.
    let plain = entry("POST /benchmark.BenchmarkService/GetSum HTTP/1.1\r\nHost: x\r\nContent-Length: 0\r\n\r\n");
    expect::same(expect::status_of(plain), "HTTP/1.1 415 Unsupported Media Type", "no Content-Type");
    var no_te = str("POST /benchmark.BenchmarkService/GetSum HTTP/1.1\r\nHost: x\r\n",
                    "Content-Type: application/grpc+proto\r\nContent-Length: 9\r\n\r\n");
    no_te.append(bytes("00 00 00 00 04 08 01 10 02"));
    expect::same(hex(chunks(entry(no_te))), "00 00 00 00 02 08 03", "no TE");

    // A method no route serves gets 12, and a request that isn't gRPC's
    // there gets Plod's 404.
    let unknown = entry(str("POST /benchmark.BenchmarkService/GetProduct HTTP/1.1\r\nHost: x\r\n",
                            "Content-Type: application/grpc\r\nTE: trailers\r\nContent-Length: 0\r\n\r\n"));
    expect::same(expect::status_of(unknown), "HTTP/1.1 200 OK", "unknown method");
    expect::same(str(find(unknown, "grpc-status: 12\r\n") > 0), "true", "unknown method: grpc-status 12");
    expect::same(str(find(unknown, "grpc-message: unknown method /benchmark.BenchmarkService/GetProduct\r\n") > 0),
                 "true", "unknown method: grpc-message");
    let lost = entry("POST /benchmark.BenchmarkService/GetProduct HTTP/1.1\r\nHost: x\r\nContent-Length: 0\r\n\r\n");
    expect::same(expect::status_of(lost), "HTTP/1.1 404 Not Found", "not gRPC");
    print("the entry's GetSum: ok");
}
