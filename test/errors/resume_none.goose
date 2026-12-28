// error: no matching overload for call to resume
// Every Use variant needs a resume case, including None: serve's dispatch is
// exhaustive even when no route asks with None.
import std;
import http from "github.com/kaitk/goose-http@ebaf7e5746b363c35f2c405aa1518a08b13b5cef";
import plod from "../../";

enum Use { None, Slow }

struct St { use: Use = Use.None }

fn resume(u: Use.Slow, cx) { plod::text(cx, 200, "slow"); }
fn handle(cx) { plod::text(cx, 200, "plain"); }

fn main() {
    var app = plod::NoState { .. };
    let out = plod::serve_one("GET / HTTP/1.1\r\n\r\n", app, St { .. }, [], handle, resume);
    print(out);
}
