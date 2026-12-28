// plod::cors around a WebSocket route: an origin it lists and a request
// without one, as a program that isn't a browser sends, get the 101, and
// another origin 403 before the upgrade.
import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "../../";
import plod.websocket;
import expect from "../";

enum Use { None, Echo }

struct St { use: Use = Use.None, ws: http::WebSocket = http::WebSocket { .. } }

struct App { closed: i64 }

fn handle(cx) {
    if plod::resumed(cx) {
        plod::on_reply(cx) { resume(cx.state.use, cx); };
    } else {
        plod::cors(cx, plod::Cors { origins: "https://app.example", credentials: true, .. }) {
            plod::routes(cx) { cx =>
                plod::get(cx, "/ws") { plod::ws_upgrade(cx, cx.state.ws, Use.Echo); };
            };
        };
    }
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

fn resume(u: Use.Echo, cx) {
    if cx.kind == http::CLOSED { cx.app.closed++; }
    plod::ws_read(cx, cx.state.ws) { op, data => http::ws_send(cx.out, op, data); };
}

let ASKED = "Connection: Upgrade\r\nUpgrade: websocket\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n";

fn main() {
    for origin in ["Origin: https://app.example\r\n", "Origin: https://evil.example\r\n", "Origin: null\r\n", ""] {
        var app = App { closed: 0 };
        let out = plod::serve_one(expect::request("GET", "/ws", str(ASKED, origin)), app, St { .. }) { cx => handle(cx); };
        print(origin, out, "upgraded: ", app.closed, "\n");
    }
}
