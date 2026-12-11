// plod::post_body's block runs once, with the body whole, when the body
// comes after its head: plod::post's code before its plod::body runs at
// both of the handler's calls.
import std;
import http from "github.com/kaitk/goose-http@v0.6.2";
import plod from "../../";
import expect from "../";
import common;

struct Count { before: i64 = 0 }

// The body's length, from plod::post's route at /post, which counts the
// times its code before plod::body runs, and from plod::post_body's at
// /post_body, which counts its block's.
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
    };
}

// text's head, then its body of size bytes as one BODY, and the END, as
// serve gives a body that didn't come with its head; the answer, and how
// many times the counted code ran.
fn exchange(path: const u8[:], size: i64) -> u8[>..], i64 {
    let text = str("POST ", path, " HTTP/1.1\r\nHost: x\r\nContent-Length: ", size, "\r\n\r\n");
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
    let a, runs = exchange("/post", 10);
    expect::same(expect::body_of(a), "10", "post");
    print("plod::post: its code before plod::body ran ", runs, " times");
    let b, once = exchange("/post_body", 10);
    expect::same(expect::body_of(b), "10", "post_body");
    print("plod::post_body: its block ran ", once, " time");
    let c, _ = exchange("/small", 10);
    expect::same(expect::status_of(c), "HTTP/1.1 413 Content Too Large", "post_body's limit");
    print("plod::post_body past its limit: ", expect::status_of(c));
}
