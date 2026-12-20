// docs/best-practices/routes-and-rules.md: a route that extracts, calls one
// rule, and answers, and the rule it calls, which takes typed input and
// returns a result or an error, with no cx. One worker, as the projects
// live in its memory in place of a database.
//
//   goose build -o build/routes-and-rules docs/best-practices/routes-and-rules/main.goose
//   build/routes-and-rules 8080
//   curl -s -d name=goose localhost:8080/projects
import std;
import os;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../../";
import projects.structs;
import projects.routes;

struct App { projects: projects::Project[>..]& }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        cx.scope("/projects") { projects::routes(cx); };
    };
}

thread_fn worker(cfg: http::Config) {
    var projects: projects::Project[>..] = [];
    var app = App { projects: projects };
    http::exit_on_error(plod::serve(cfg, app) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { workers: 1, .. }, worker);
}
