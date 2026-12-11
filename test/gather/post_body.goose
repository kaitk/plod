// plod::post_body's, put_body's, and patch_body's blocks run once, with the
// body whole, when the body comes after its head: plod::post's code before
// its plod::body runs at both of the handler's calls.
import std;
import http from "github.com/kaitk/goose-http@v0.6.2";
import plod from "../../";
import expect from "../";
import common;

struct Count { before: i64 = 0 }

// The body's length, from plod::post's route at /post, which counts the
// times its code before plod::body runs, and from plod::post_body's at
// /post_body, which counts its block's; and from plod::put_body's and
// plod::patch_body's at /body, which count theirs and name their method.
fn handle(cx, n: Count&) {
    plod::routes(cx) { cx =>
        plod::post(cx, "/post") {
            n.before++;
            plod::text(cx, 200, str(plod::body(cx).len));
        };
        plod::post_body(cx, "/post_body") { body =>
            n.before++;
            plod::text(cx, 200, str(body.len));
        };
        plod::post_body(cx, "/small", 4) { body => plod::text(cx, 200, str(body.len)); };
        plod::put_body(cx, "/body") { body =>
            n.before++;
            plod::text(cx, 200, str("PUT ", body.len));
        };
        plod::patch_body(cx, "/body") { body =>
            n.before++;
            plod::text(cx, 200, str("PATCH ", body.len));
        };
        plod::patch_body(cx, "/small", 4) { body => plod::text(cx, 200, str(body.len)); };
    };
}

// method's head on path, then its body of size bytes as one BODY, and the
// END, as serve gives a body that didn't come with its head; the answer,
// and how many times the counted code ran.
fn exchange(method: const u8[:], path: const u8[:], size: i64) -> u8[>..], i64 {
    let text = str(method, " ", path, " HTTP/1.1\r\nHost: x\r\nContent-Length: ", size, "\r\n\r\n");
    let req, status = http::parse(text);
    assert(status == 200);
    var st = plod::Slot<St> { state: St { .. } };
    var app = plod::NoState { .. };
    var stream = http::Stream { .. };
    var keep = true;
    var out: u8[>..] = [];
    var n = Count { .. };
    let body = letters(size);
    for kind in [http::REQUEST, http::BODY, http::END] {
        let reply = http::Reply { buf: out, common: "", keep_alive: keep, minor: 1, head: false, stream: stream };
        let data = if kind == http::BODY { body[..] } else { body[..0] };
        plod::deliver(http::Event { kind: kind, req: req, data: data, whole: false, trailers: "" }, st, app, reply)
            { cx => handle(cx, &n); };
        if out.len > 0 { break; }
    }
    return out, n.before;
}

fn main() {
    let a, runs = exchange("POST", "/post", 10);
    expect::same(expect::body_of(a), "10", "post");
    print("plod::post: its code before plod::body ran ", runs, " times");
    let b, once = exchange("POST", "/post_body", 10);
    expect::same(expect::body_of(b), "10", "post_body");
    print("plod::post_body: its block ran ", once, " time");
    let c, _ = exchange("POST", "/small", 10);
    expect::same(expect::status_of(c), "HTTP/1.1 413 Content Too Large", "post_body's limit");
    print("plod::post_body past its limit: ", expect::status_of(c));
    let d, put_once = exchange("PUT", "/body", 10);
    expect::same(expect::body_of(d), "PUT 10", "put_body");
    print("plod::put_body: its block ran ", put_once, " time");
    let e, patch_once = exchange("PATCH", "/body", 10);
    expect::same(expect::body_of(e), "PATCH 10", "patch_body");
    print("plod::patch_body: its block ran ", patch_once, " time");
    let f, _ = exchange("PATCH", "/small", 10);
    expect::same(expect::status_of(f), "HTTP/1.1 413 Content Too Large", "patch_body's limit");
    print("plod::patch_body past its limit: ", expect::status_of(f));
}
