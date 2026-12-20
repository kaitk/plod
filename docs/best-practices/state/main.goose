// docs/best-practices/state.md: data known at build time in a global, and
// what one worker counts in its own state. One worker, so that the count
// below is the server's.
//
//   goose build -o build/state docs/best-practices/state/main.goose
//   build/state 8080
//   curl -s localhost:8080/holidays
import std;
import os;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../../";
import .app;

thread_fn worker(cfg: http::Config) {
    // Each worker's own App, which its routes reach as cx.app.
    var app = App { lookups: 0 };
    http::exit_on_error(plod::serve(cfg, app) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { workers: 1, .. }, worker);
}
