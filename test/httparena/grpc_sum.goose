// The HttpArena entry's gRPC GetSum, through its handler: SumRequests in
// gRPC messages, answered with the SumReply and grpc-status 0 in the
// trailers, which an HTTP/1.1 test sees in the chunked body's end; and
// malformed messages, answered with grpc-status 3 in the head.
import std;
import http from "github.com/kaitk/goose-http@v0.6.0";
import compress from "github.com/kaitk/goose-compress@v0.1.5";
import hash from "github.com/kaitk/goose-hash@v0.0.5";
import pg from "github.com/kaitk/goose-postgres@v0.0.11";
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

    // Each refused with grpc-status 3 in the head: a compressed message, a
    // length that isn't the body's, a short frame, and a truncated varint.
    for m in ["01 00 00 00 04 08 01 10 02", "00 00 00 00 05 08 01 10 02", "00 00 00", "00 00 00 00 02 08 81"] {
        let out = call(bytes(m));
        expect::same(expect::status_of(out), "HTTP/1.1 200 OK", "refused");
        expect::same(str(find(out, "grpc-status: 3\r\n") > 0), "true", "grpc-status 3");
        expect::same(expect::body_of(out), "", "no message");
    }
    print("the entry's GetSum: ok");
}
