// error: no matching overload for call to resume
// Every Use variant needs a resume case, including None: serve's dispatch is
// exhaustive even when no route asks with None.
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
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
