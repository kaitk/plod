// The generated router's JSON body: read and given its handler, its media
// type, and the reader's errors.
import std;
import json;
import http from "github.com/kaitk/goose-http@ebaf7e5746b363c35f2c405aa1518a08b13b5cef";
import plod from "../../";
import expect from "../";
import expect.gen.routes_gen;
import expect.gen.app;
import common;

fn post(content_type: const u8[:], body: const u8[:]) -> u8[>..] {
    let text = str("POST /v1/projects HTTP/1.1\r\nHost: x\r\nCookie: session=1\r\n", content_type,
                   "Content-Length: ", body.len, "\r\n\r\n", body);
    return answer(text, true);
}

fn main() {
    expect::same(expect::status_of(post("Content-Type: application/json\r\n", "{\"name\": \"goose\"}")),
                 "HTTP/1.1 201 Created", "201");
    expect::same(expect::body_of(post("Content-Type: application/json\r\n", "{\"name\": \"goose\"}")),
                 "create_project goose", "201");
    expect::same(expect::body_of(post("", "{\"name\": \"goose\"}")), "{\"error\":\"unsupported_media_type\"}", "415");
    expect::same(expect::body_of(post("Content-Type: application/json\r\n", "{\"name\": \"\"}")),
                 "{\"error\":\"invalid_body\",\"detail\":\"name: minLength\",\"at\":12}", "minLength");
    expect::same(expect::body_of(post("Content-Type: application/json\r\n", "{\"name\": \"goose\", \"x\": 1}")),
                 "{\"error\":\"invalid_body\",\"detail\":\"unknown member\",\"at\":22}", "unknown member");
    // Over x-body-limit (4 MB) with wrong media type gets 415 before 413; with
    // application/json gets 413 at Content-Length.
    let h415 = str("POST /v1/projects HTTP/1.1\r\nHost: x\r\nCookie: session=1\r\n",
                   "Content-Type: text/plain\r\nContent-Length: 5000000\r\n\r\n");
    let req415, st415 = http::parse(h415, http::MAX_HEAD, 8 * 1024 * 1024);
    assert(st415 == 200);
    var slot415 = plod::Slot<plod::NoState> { state: plod::NoState { .. } };
    var app415 = plod::NoState { .. };
    var out415: u8[>..] = [];
    var keep415 = true;
    var stream415 = http::Stream { .. };
    plod::deliver(http::Event { kind: http::REQUEST, req: req415, data: "", whole: false, trailers: "" }, slot415,
                  app415,
                  http::Reply { buf: out415, common: "", keep_alive: keep415, minor: 1, head: false, stream: stream415 })
        { cx => api::dispatch(cx); };
    expect::same(expect::body_of(out415), "{\"error\":\"unsupported_media_type\"}", "x-body-limit 415 before 413");
    let h413 = str("POST /v1/projects HTTP/1.1\r\nHost: x\r\nCookie: session=1\r\n",
                   "Content-Type: application/json\r\nContent-Length: 5000000\r\n\r\n");
    let req413, st413 = http::parse(h413, http::MAX_HEAD, 8 * 1024 * 1024);
    assert(st413 == 200);
    var slot413 = plod::Slot<plod::NoState> { state: plod::NoState { .. } };
    var out413: u8[>..] = [];
    var keep413 = true;
    var stream413 = http::Stream { .. };
    plod::deliver(http::Event { kind: http::REQUEST, req: req413, data: "", whole: false, trailers: "" }, slot413,
                  app415,
                  http::Reply { buf: out413, common: "", keep_alive: keep413, minor: 1, head: false, stream: stream413 })
        { cx => api::dispatch(cx); };
    expect::same(expect::body_of(out413), "{\"error\":\"payload_too_large\"}", "x-body-limit 413");
    print("the generated router's JSON body: ok");
}
