// docs/best-practices/errors.md: Plod's one error shape, a domain's
// errors in its errors.goose, and the errors several domains answer in
// common/errors.goose.
//
//   goose build -o build/errors docs/best-practices/errors/main.goose
//   build/errors 8080
//   curl -s localhost:8080/projects/2
import std;
import os;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../../";
import projects.routes;

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        cx.scope("/projects") { projects::routes(cx); };
    };
}

thread_fn worker(cfg: http::Config) {
    http::exit_on_error(plod::serve(cfg) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { .. }, worker);
}
