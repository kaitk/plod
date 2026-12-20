// A route that fails with its response begun: Plod cuts the response
// (http::cut), so HTTP/2 resets the stream and keeps the connection, and
// HTTP/1.1 closes the connection, neither with the body's end, which would
// make the part sent look whole.
import std;
import http from "github.com/kaitk/goose-http@v0.8.11";
import plod from "../../";
import expect from "../";

enum Use { None, Rows }

struct St { use: Use = Use.None }

struct App { n: i64 = 0 }

fn resume(u: Use.None, cx) {}

fn resume(u: Use.Rows, cx) {}

// The response after a failure mid-body, on a connection of minor's version.
fn failed(minor: i32) {
    let req, status = http::parse("GET /rows HTTP/1.1\r\nHost: x\r\n\r\n");
    assert(status == 200);
    var app = App { .. };
    var out: u8[>..] = [];
    var keep = true;
    var stream = http::Stream { .. };
    var st = plod::Slot<St> { state: St { .. } };
    let reply = http::Reply { buf: out, common: "", keep_alive: keep, minor: minor, head: false, stream: stream };
    plod::deliver(http::Event { kind: http::REQUEST, req: req, data: "", whole: true, trailers: "" }, st, app, reply) { cx =>
        if plod::resumed(cx) {
            resume(cx.state.use, cx);
        } else {
            plod::begin(cx, 200, "text/plain", -1, Use.Rows);
            plod::send(cx, "row1\n");
            plod::fail(cx, 500, "broken");
        }
    };
    assert(!stream.open);
    assert(stream.framing == http::Framing.Cut);
    assert(keep == (minor == http::H2_MINOR));
    assert(find(out, "\r\n0\r\n\r\n") < 0);
}

fn main() {
    failed(1);
    failed(http::H2_MINOR);
    print("a failure mid-body is cut: ok");
}
