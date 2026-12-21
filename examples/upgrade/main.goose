// An upgraded connection under plod::serve: GET /echo with "Upgrade: echo"
// gets 101, and then each byte the client sends comes back, until a piece
// that holds "bye", after which the server closes the connection. A
// WebSocket would frame its messages on top of this.
//
//   goose build -o build/examples/upgrade examples/upgrade/main.goose
//   build/examples/upgrade 8080
//   printf 'GET /echo HTTP/1.1\r\nHost: x\r\nConnection: Upgrade\r\nUpgrade: echo\r\n\r\nhello\nbye\n' |
//       curl -s telnet://localhost:8080
import std;
import os;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";

enum Use { None, Echo }

struct St { use: Use = Use.None, bytes: i64 = 0 }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        cx.get("/echo") { echo(cx); };
    };
}

fn echo(cx) {
    // Only a request that asks to switch to "echo"; any other gets 426.
    guard http::upgrade_of(cx.req) == "echo" else { cx.fail(426, "upgrade_required"); }
    // Answers 101. From here the connection is the route's: the client's
    // bytes come to resume(Use.Echo) as BODY, and plod::send writes raw.
    cx.upgrade("echo", Use.Echo);
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }

// Each piece of the client's bytes, back as they are.
fn resume(u: Use.Echo, cx) {
    if cx.kind == http::BODY {
        cx.state.bytes += cx.body.len;
        cx.send(cx.body);
        // plod::end closes an upgraded connection.
        if find(cx.body, "bye") >= 0 { cx.end(); }
    } else if cx.kind == http::CLOSED {
        // The client closed first; a route that ends gets no CLOSED.
        write_stderr(str("echo: the client closed after ", cx.state.bytes, " bytes\n"));
    }
}

thread_fn worker(cfg: http::Config) {
    var app = plod::NoState { .. };
    http::exit_on_error(plod::serve(cfg, app, St { .. }, handle, resume));
}

fn main() {
    plod::run(http::Config { workers: 1, .. }, worker);
}
