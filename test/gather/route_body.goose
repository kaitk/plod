// plod::post's, put's, and patch's blocks run once, with the body whole,
// when the body comes after its head, and their plod::body's limit is
// checked then: plod::route_before_body's code before its plod::body runs at
// both of the handler's calls, and its plod::once block at the first alone.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";
import common;

struct Count { before: i64 = 0, once: i64 = 0 }

// The body's length, from plod::post's route at /post and
// plod::route_before_body's at /before, which count the times their code
// before plod::body runs, and the latter its plod::once block's; and from
// plod::put's and plod::patch's at /body, which count theirs and name their
// method.
fn handle(cx, n: Count&) {
    plod::routes(cx) { cx =>
        plod::post(cx, "/post") {
            n.before++;
            plod::text(cx, 200, str(plod::body(cx).len));
        };
        plod::post(cx, "/small") { plod::text(cx, 200, str(plod::body(cx, 4).len)); };
        plod::post(cx, "/pieces") { plod::body_in_pieces(cx, 1 << 20, Use.Pieces); };
        plod::route_before_body(cx, "POST", "/before") {
            n.before++;
            plod::once(cx) { n.once++; };
            plod::text(cx, 200, str(plod::body(cx).len));
        };
        plod::put(cx, "/body") {
            n.before++;
            plod::text(cx, 200, str("PUT ", plod::body(cx).len));
        };
        plod::patch(cx, "/body") {
            n.before++;
            plod::text(cx, 200, str("PATCH ", plod::body(cx).len));
        };
        plod::patch(cx, "/small") { plod::text(cx, 200, str(plod::body(cx, 4).len)); };
    };
}

// method's head on path, then its body of size bytes as one BODY, and the
// END, as serve gives a body that didn't come with its head; the answer,
// and how many times the counted code ran.
fn exchange(method: const u8[:], path: const u8[:], size: i64) -> u8[>..], Count {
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
    return out, n;
}

fn main() {
    let a, once = exchange("POST", "/post", 10);
    expect::same(expect::body_of(a), "10", "post");
    print("plod::post: its block ran ", once.before, " time");
    let b, _ = exchange("POST", "/small", 10);
    expect::same(expect::status_of(b), "HTTP/1.1 413 Content Too Large", "post's limit");
    print("plod::post past its plod::body's limit: ", expect::status_of(b));
    let c, _ = exchange("POST", "/pieces", 10);
    expect::same(expect::status_of(c), "HTTP/1.1 500 Internal Server Error", "post's body_in_pieces");
    print("plod::post with plod::body_in_pieces: ", expect::body_of(c));
    let d, twice = exchange("POST", "/before", 10);
    expect::same(expect::body_of(d), "10", "route_before_body");
    print("plod::route_before_body: its code before plod::body ran ", twice.before, " times, its plod::once block ",
          twice.once);
    let e, put_once = exchange("PUT", "/body", 10);
    expect::same(expect::body_of(e), "PUT 10", "put");
    print("plod::put: its block ran ", put_once.before, " time");
    let f, patch_once = exchange("PATCH", "/body", 10);
    expect::same(expect::body_of(f), "PATCH 10", "patch");
    print("plod::patch: its block ran ", patch_once.before, " time");
    let g, _ = exchange("PATCH", "/small", 10);
    expect::same(expect::status_of(g), "HTTP/1.1 413 Content Too Large", "patch's limit");
    print("plod::patch past its plod::body's limit: ", expect::status_of(g));
}
