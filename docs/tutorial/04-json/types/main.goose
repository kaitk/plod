// docs/tutorial/04-json.md: the same routes as reader/, with the types,
// readers, and writers generated from api.json, a schema without paths.
//
//   build/plod gen docs/tutorial/04-json/types/api.json -o docs/tutorial/04-json/types/api_gen.goose
import std;
import os;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../../../";
import .api_gen;

struct App { projects: api::Project[>..]& }

fn handle(cx) {
    cx.routes() { cx =>
        cx.post("/projects") {
            let body = cx.take<api::ProjectCreate>();
            let p .= cx.app.projects.push(api::Project {
                id: cx.app.projects.len + 1, name: body.name, has_color: body.has_color, color: body.color,
            });
            cx.json(201, p);
        };
        cx.get("/projects/:id") {
            let id = cx.param_int("id");
            guard id >= 1 && id <= cx.app.projects.len else { cx.fail(404, "project_not_found"); }
            cx.json(200, cx.app.projects[id - 1]);
        };
    };
}

thread_fn worker(cfg: http::Config) {
    var projects: api::Project[>..] = [];
    var app = App { projects: projects };
    http::exit_on_error(plod::serve(cfg, app) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { workers: 1, .. }, worker);
}
