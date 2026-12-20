// A response begun and ended in the call that has the gathered body: the
// worker's gather budget gets the body's bytes back, as it does when the
// response ends at a later call.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";
import expect from "../";

enum Use { None, Open }

struct St { use: Use = Use.None }

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

fn resume(u: Use.Open, cx) { plod::end(cx); }

fn up(at_once: bool) {
    var text = expect::request("POST", "/up", "Content-Length: 60000\r\n");
    for i in 60000 { text.push('a'); }
    var app = plod::NoState { .. };
    let out = plod::serve_one(text, app, St { .. }) { cx =>
        if plod::resumed(cx) {
            resume(cx.state.use, cx);
        } else {
            let data = plod::body(cx);
            plod::begin(cx, 200, "text/plain", 5, Use.Open);
            plod::send(cx, str(data.len));
            if at_once { plod::end(cx); }
        }
    };
    expect::same(expect::status_of(out), "HTTP/1.1 200 OK", "status");
    expect::same(expect::body_of(out), "60000", "body");
    assert(http::gather_promised == 0);
}

fn main() {
    up(false);
    up(true);
    print("a gathered body, answered with begin and end in one call: ok");
}
