// plod::json_body(cx, limit) checks the media type (415) before the size
// (413), both directly and through plod::take<T>, and enforces its limit at
// Content-Length and while gathering a chunked body in route_before_body.
import std;
import json;
import http from "github.com/kaitk/goose-http@08dc25822a9d268920d6f2a0be798803655bbc09";
import plod from "../../";
import expect from "../";
import common;

struct Item { name: u8[..64] }

fn read_item(r: json::Reader&, scratch: u8[>..]&) -> Item {
    var name = r.text[..0];
    var has_name = false;
    json::each_member(r) { key =>
        if key == "name" {
            name = json::read_string(r, scratch);
            has_name = true;
        } else {
            json::fail(r, "unknown member");
        }
    };
    if !has_name { json::fail(r, "name: required"); }
    if r.error.len > 0 { return Item { name: "" }; }
    return Item { name: name };
}

fn plod::from_request(cx, v: const Item?) -> Item {
    plod::json_body(cx, 64) { r, scratch => read_item(r, scratch) }
}

struct BigItem { name: u8[..64] }

fn plod::from_request(cx, v: const BigItem?) -> BigItem {
    let it = plod::json_body(cx, 20000) { r, scratch => read_item(r, scratch) };
    return BigItem { name: it.name };
}

fn handle(cx) {
    plod::routes(cx) { cx =>
        plod::post(cx, "/items") {
            let it = plod::take<Item>(cx);
            plod::text(cx, 200, it.name);
        };
        plod::route_before_body(cx, "POST", "/before") {
            let it = plod::take<BigItem>(cx);
            plod::text(cx, 200, it.name);
        };
    };
}

fn post_one(path: const u8[:], content_type: const u8[:], body: const u8[:]) -> u8[>..] {
    let ct = if content_type.len > 0 { str("Content-Type: ", content_type, "\r\n") } else { str("") };
    let text = str("POST ", path, " HTTP/1.1\r\nHost: x\r\n", ct, "Content-Length: ", body.len, "\r\n\r\n", body);
    var app = plod::NoState { .. };
    return plod::serve_one(text, app, St { .. }) { cx => handle(cx); };
}

fn send_before(content_type: const u8[:], n: i64, size: i64) -> u8[>..], i64[>..] {
    let framing = if n < 0 { str("Transfer-Encoding: chunked") } else { str("Content-Length: ", n) };
    let text = str("POST /before HTTP/1.1\r\nHost: x\r\nContent-Type: ", content_type, "\r\n", framing, "\r\n\r\n");
    let req, status = http::parse(text);
    assert(status == 200);
    var c = Conn { req: req };
    var app = plod::NoState { .. };
    var out:  u8[>..]  = [];
    var caps: i64[>..] = [];
    let body = letters(size);
    let reply0 = http::Reply { buf: out, common: "", keep_alive: c.keep, minor: 1, head: false, stream: c.stream };
    plod::deliver(http::Event { kind: http::REQUEST, req: c.req, data: "", whole: false, trailers: "" }, c.st, app,
                  reply0) { cx => handle(cx); };
    caps.push(c.st.ex.run.cap);
    var at = 0;
    while at < size && out.len == 0 {
        let end = min(at + 8192, size);
        let reply = http::Reply { buf: out, common: "", keep_alive: c.keep, minor: 1, head: false, stream: c.stream };
        plod::deliver(http::Event { kind: http::BODY, req: c.req, data: body[at..end], whole: false, trailers: "" },
                      c.st, app, reply) { cx => handle(cx); };
        caps.push(c.st.ex.run.cap);
        at = end;
    }
    if out.len == 0 {
        let reply = http::Reply { buf: out, common: "", keep_alive: c.keep, minor: 1, head: false, stream: c.stream };
        plod::deliver(http::Event { kind: http::END, req: c.req, data: "", whole: false, trailers: "" }, c.st, app,
                      reply) { cx => handle(cx); };
    }
    assert((c.st.ex.mode & plod::GATHERING) == 0 && c.st.ex.run.cap == 0 && http::gather_promised == 0);
    if !c.keep { out.append("\r\nclosed"); }
    return out, caps;
}

fn main() {
    // Within 64 bytes, valid JSON: 200.
    let ok = post_one("/items", "application/json", "{\"name\":\"goose\"}");
    expect::same(expect::body_of(ok), "goose", "valid json");

    // Over 64 bytes, valid JSON media type: 413.
    let big = str("{\"name\":\"", letters(60), "\"}");
    assert(big.len > 64);
    let over = post_one("/items", "application/json", big);
    expect::same(expect::status_of(over), "HTTP/1.1 413 Content Too Large", "over limit status");
    expect::same(expect::body_of(over), "{\"error\":\"payload_too_large\"}", "over limit body");

    // Over 64 bytes, wrong media type: 415 before 413.
    let wrong = post_one("/items", "text/plain", big);
    expect::same(expect::status_of(wrong), "HTTP/1.1 415 Unsupported Media Type", "wrong type status");
    expect::same(expect::body_of(wrong), "{\"error\":\"unsupported_media_type\"}", "wrong type body");

    // Over 64 bytes, missing media type: 415 before 413.
    let missing = post_one("/items", "", big);
    expect::same(expect::status_of(missing), "HTTP/1.1 415 Unsupported Media Type", "missing type status");
    expect::same(expect::body_of(missing), "{\"error\":\"unsupported_media_type\"}", "missing type body");

    // Under route_before_body: wrong media type with Content-Length over 20000 gets 415 at head, nothing gathered.
    let b415, caps415 = send_before("text/plain", 30000, 30000);
    expect::same(expect::status_of(b415), "HTTP/1.1 415 Unsupported Media Type", "before 415");
    assert(caps415.len == 1 && caps415[0] == 0);

    // Under route_before_body: application/json with Content-Length over 20000 gets 413 at head, nothing gathered.
    let b413, caps413 = send_before("application/json", 30000, 30000);
    expect::same(expect::status_of(b413), "HTTP/1.1 413 Content Too Large", "before 413 length");
    assert(caps413.len == 1 && caps413[0] == 0);

    // Under route_before_body: application/json chunked over 20000 gets 413 while gathering and closes.
    let bc413, capsc = send_before("application/json", -1, 30000);
    expect::same(expect::status_of(bc413), "HTTP/1.1 413 Content Too Large", "before 413 chunked");
    expect::same(expect::body_of(bc413), "{\"error\":\"payload_too_large\"}\r\nclosed", "before 413 chunked body");
    assert(capsc.len == 4);

    print("json_body limit: ok");
}
