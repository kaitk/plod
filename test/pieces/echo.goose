// A response begun while the body is read: each piece's first bytes back.
import std;
import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    var log: u8[>..] = [];
    var app = App { log: log };
    let out = plod::serve_one(post("", 20000), app, St { .. }) { cx =>
        if plod::resumed(cx) {
            resume(cx.state.use, cx);
        } else {
            plod::body_in_pieces(cx, 1 << 20, Use.Echo);
            plod::begin(cx, 200, "text/plain", -1, Use.Echo);
        }
    };
    expect::same(expect::body_of(out), "4\r\nabcd\r\n4\r\ncdef\r\n4\r\nefgh\r\n0\r\n\r\n", "echo");
    expect::same(log, "B8192 B8192 B3616 E ", "echo's calls");
    print("a response begun while the body is read: ok");
}
