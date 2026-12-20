// docs/tutorial/01-running.md: one route, and a failure from below it.
//
//   goose build -o build/hello docs/tutorial/01-running/main.goose
//   build/hello 8080
//   curl -s localhost:8080/hello/goose
import std;
import os;
import http from "github.com/kaitk/goose-http@2de759d2350d91cb13361beb05824c8fdc94fcba";
import plod from "../../../";

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/hello/:name") { hello(cx, cx.param("name")); };
    };
}

fn hello(cx, name: const u8[:]) {
    cx.text(200, greeting(cx, name));
}

fn greeting(cx, name: const u8[:]) -> u8[>..] {
    // Answers 400, and leaves every caller up to the route around hello.
    guard name.len <= 20 else { cx.fail(400, "name_too_long"); }
    return str("hello, ", name);
}

thread_fn worker(cfg: http::Config) {
    http::exit_on_error(plod::serve(cfg) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { port: 8080, .. }, worker);
}
