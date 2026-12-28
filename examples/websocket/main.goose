// A WebSocket under plod::serve, with the optional plod.websocket module: GET
// /ws opens one, and each message the client sends comes back. A ping gets
// its pong and a Close its Close from goose-http, after which the route
// gets CLOSED.
//
//   goose build -o build/examples/websocket examples/websocket/main.goose
//   build/examples/websocket 8080
//   websocat ws://localhost:8080/ws
import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "../../";
import plod.websocket;

enum Use { None, Echo }

// The connection's WebSocket lives in the request state, from the upgrade to
// CLOSED.
struct St { use: Use = Use.None, ws: http::WebSocket = http::WebSocket { .. } }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        cx.get("/ws") { cx.ws_upgrade(cx.state.ws, Use.Echo); };
    };
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }

// Each message back as it came; CLOSED goes to ws_read too, which gives the
// gather pool the WebSocket's bytes back.
fn resume(u: Use.Echo, cx) {
    cx.ws_read(cx.state.ws) { op, data => http::ws_send(cx.out, op, data); };
}

thread_fn worker(cfg: http::Config) {
    var app = plod::NoState { .. };
    http::exit_on_error(plod::serve(cfg, app, St { .. }, handle, resume));
}

fn main() {
    plod::run(http::Config { workers: 1, .. }, worker);
}
