// plod::post, plod::put, and plod::patch with a body limit refuse a
// Content-Length past the limit before the body is sent, a chunked body
// once it passes the limit (closing the connection), and a whole body that
// arrived with the head before the block runs.
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import plod from "../../";
import expect from "../";
import common;

let LIMIT: i64 = 20000;

fn handle(cx, ran: i64&) {
    plod::routes(cx) { cx =>
        plod::post(cx, "/p", LIMIT) {
            ran++;
            plod::text(cx, 200, str("POST ", plod::body(cx).len));
        };
        plod::put(cx, "/u", LIMIT) {
            ran++;
            plod::text(cx, 200, str("PUT ", plod::body(cx).len));
        };
        plod::patch(cx, "/pa", LIMIT) {
            ran++;
            plod::text(cx, 200, str("PATCH ", plod::body(cx).len));
        };
        plod::post(cx, "/small", 50) {
            ran++;
            plod::text(cx, 200, str(plod::body(cx).len));
        };
        plod::post(cx, "/big", 2 * 1024 * 1024) {
            ran++;
            plod::text(cx, 200, str(plod::body(cx).len));
        };
    };
}

// method on path with Content-Length n (or chunked for n < 0), sending size
// bytes in 8 KB pieces unless the route answers first. Returns the answer
// (with "\r\nclosed" if the connection closes), the run's capacity after
// REQUEST and each piece, and how many times the route's block ran.
fn exchange(method: const u8[:], path: const u8[:], n: i64, size: i64) -> u8[>..], i64[>..], i64 {
    let framing = if n < 0 { str("Transfer-Encoding: chunked") } else { str("Content-Length: ", n) };
    let text = str(method, " ", path, " HTTP/1.1\r\nHost: x\r\n", framing, "\r\n\r\n");
    let req, status = http::parse(text, http::MAX_HEAD, 4 * 1024 * 1024);
    assert(status == 200);
    var c = Conn { req: req };
    var app = plod::NoState { .. };
    var out:  u8[>..]  = [];
    var caps: i64[>..] = [];
    var ran:  i64      = 0;
    let body = letters(size);
    let reply0 = http::Reply { buf: out, common: "", keep_alive: c.keep, minor: 1, head: false, stream: c.stream };
    plod::deliver(http::Event { kind: http::REQUEST, req: c.req, data: "", whole: false, trailers: "" }, c.st, app,
                  reply0) { cx => handle(cx, &ran); };
    caps.push(c.st.ex.run.cap);
    var at = 0;
    while at < size && out.len == 0 {
        let end = min(at + 8192, size);
        let reply = http::Reply { buf: out, common: "", keep_alive: c.keep, minor: 1, head: false, stream: c.stream };
        plod::deliver(http::Event { kind: http::BODY, req: c.req, data: body[at..end], whole: false, trailers: "" },
                      c.st, app, reply) { cx => handle(cx, &ran); };
        caps.push(c.st.ex.run.cap);
        at = end;
    }
    if out.len == 0 {
        let reply = http::Reply { buf: out, common: "", keep_alive: c.keep, minor: 1, head: false, stream: c.stream };
        plod::deliver(http::Event { kind: http::END, req: c.req, data: "", whole: false, trailers: "" }, c.st, app,
                      reply) { cx => handle(cx, &ran); };
    }
    assert((c.st.ex.mode & plod::GATHERING) == 0 && c.st.ex.run.cap == 0 && http::gather_promised == 0);
    if !c.keep { out.append("\r\nclosed"); }
    return out, caps, ran;
}

fn main() {
    // Content-Length past the limit: 413 at the head, nothing gathered, block never runs.
    for pair in [["POST", "/p"], ["PUT", "/u"], ["PATCH", "/pa"]] {
        let out, caps, ran = exchange(pair[0], pair[1], 30000, 30000);
        expect::same(expect::status_of(out), "HTTP/1.1 413 Content Too Large", str(pair[0], " length status"));
        expect::same(expect::body_of(out), "{\"error\":\"payload_too_large\"}", str(pair[0], " length body"));
        assert(caps.len == 1 && caps[0] == 0 && ran == 0);
    }
    // Chunked body past the limit: 413 once it passes 20000 (on the 3rd 8 KB piece),
    // connection closes, block never runs.
    for pair in [["POST", "/p"], ["PUT", "/u"], ["PATCH", "/pa"]] {
        let out, caps, ran = exchange(pair[0], pair[1], -1, 30000);
        expect::same(expect::status_of(out), "HTTP/1.1 413 Content Too Large", str(pair[0], " chunked status"));
        expect::same(expect::body_of(out), "{\"error\":\"payload_too_large\"}\r\nclosed", str(pair[0], " chunked body"));
        assert(caps.len == 4 && ran == 0);
    }
    // Within the limit: gathered once, block runs once.
    for pair in [["POST", "/p"], ["PUT", "/u"], ["PATCH", "/pa"]] {
        let out, caps, ran = exchange(pair[0], pair[1], 15000, 15000);
        expect::same(expect::body_of(out), str(pair[0], " 15000"), str(pair[0], " ok"));
        assert(ran == 1);
    }
    // Whole body arriving with the head past a small limit: 413 before the block runs.
    var ran: i64 = 0;
    let small = str("POST /small HTTP/1.1\r\nHost: x\r\nContent-Length: 100\r\n\r\n", letters(100));
    var app = plod::NoState { .. };
    let ans = plod::serve_one(small, app, St { .. }) { cx => handle(cx, &ran); };
    expect::same(expect::status_of(ans), "HTTP/1.1 413 Content Too Large", "whole over small limit");
    expect::same(expect::body_of(ans), "{\"error\":\"payload_too_large\"}", "whole over small limit body");
    assert(ran == 0);
    // An earlier plod::body(cx) in middleware does not bypass the route's explicit limit.
    let ans_mw = plod::serve_one(small, app, St { .. }) { cx =>
        plod::route(cx) {
            plod::body(cx);
            handle(cx, &ran);
        };
    };
    expect::same(expect::status_of(ans_mw), "HTTP/1.1 413 Content Too Large", "after middleware body");
    expect::same(expect::body_of(ans_mw), "{\"error\":\"payload_too_large\"}", "after middleware body text");
    assert(ran == 0);
    // A route limit over 1 MB holds when plod::body(cx) inside uses the 1 MB default.
    let big_len = 1100000;
    let out, _, big_ran = exchange("POST", "/big", big_len, big_len);
    expect::same(expect::body_of(out), str(big_len), "limit over default");
    assert(big_ran == 1);
    print("post/put/patch body limits: ok");
}
