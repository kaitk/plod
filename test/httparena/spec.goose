// The HttpArena entry's /spec and /spec/headers, through its handler: GET and
// HEAD with the same head, OPTIONS with 200 and Allow, bodies echoed byte for
// byte, empty included, and the request's fields listed one a line, a POST's
// body read and dropped. plod::serve_one doesn't decode chunked bodies, so a
// chunked echo is left to HttpArena's validate.sh.
import std;
import http from "github.com/kaitk/goose-http@08dc25822a9d268920d6f2a0be798803655bbc09";
import compress from "github.com/kaitk/goose-compress@v0.1.8";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import pg from "github.com/kaitk/goose-postgres@v0.0.16";
import template from "github.com/kaitk/goose-template@v0.0.2";
import plod from "../../";
import app from "../../bench/httparena/plod/";
import expect from "../";
import common;

fn has(out: const u8[:], s: const u8[:]) -> u8[>..] { str(find(out, s) >= 0) }

fn post(target: const u8[:], body: const u8[:]) -> u8[>..] {
    var text = str("POST ", target, " HTTP/1.1\r\nHost: x\r\nContent-Length: ", body.len, "\r\n\r\n");
    text.append(body);
    return entry(text);
}

fn main() {
    let get = entry("GET /spec HTTP/1.1\r\nHost: x\r\n\r\n");
    expect::same(expect::status_of(get), "HTTP/1.1 200 OK", "GET");
    expect::same(has(get, "Content-Type: text/plain"), "true", "GET: Content-Type");
    expect::same(expect::body_of(get), "spec ok", "GET: body");

    let head = entry("HEAD /spec HTTP/1.1\r\nHost: x\r\n\r\n");
    expect::same(expect::status_of(head), "HTTP/1.1 200 OK", "HEAD");
    expect::same(has(head, "Content-Length: 7\r\n"), "true", "HEAD: GET's length");
    expect::same(expect::body_of(head), "", "HEAD: no body");

    let options = entry("OPTIONS /spec HTTP/1.1\r\nHost: x\r\nContent-Length: 3\r\n\r\nabc");
    expect::same(expect::status_of(options), "HTTP/1.1 200 OK", "OPTIONS");
    expect::same(has(options, "Allow: GET, HEAD, POST, OPTIONS\r\n"), "true", "OPTIONS: Allow");

    // Every byte value, and a body larger than one read.
    var all: u8[>..] = [];
    for i in 256 { all.push(i as u8); }
    var large: u8[>..] = [];
    for i in 65536 { large.push(((i * 7 + 3) & 0xFF) as u8); }
    for body, i in [all[..1], all, large] {
        let out = post("/spec", body);
        let what = ["1 byte", "256 bytes", "64 KiB"][i];
        expect::same(expect::status_of(out), "HTTP/1.1 200 OK", what);
        expect::same(has(out, "Content-Type: application/octet-stream\r\n"), "true", what);
        expect::same(str(expect::body_of(out) == body), "true", what);
    }
    let empty = post("/spec", "");
    expect::same(expect::status_of(empty), "HTTP/1.1 200 OK", "empty");
    expect::same(has(empty, "Content-Length: 0\r\n"), "true", "empty: length");

    let fields = entry("GET /spec/headers HTTP/1.1\r\nHost: x\r\nX-Spec-Probe: 4f2a\r\n\r\n");
    expect::same(expect::status_of(fields), "HTTP/1.1 200 OK", "headers");
    print("GET /spec/headers:\n", expect::body_of(fields));
    let posted = post("/spec/headers", "dropped");
    expect::same(expect::status_of(posted), "HTTP/1.1 200 OK", "POST headers");
    print("POST /spec/headers:\n", expect::body_of(posted));
}
