// docs/tutorial/05-schema.md: an API from api.json, whose router and types
// plod gen writes into api_gen.goose, with the handlers in app.goose,
// and a hand-written route before it.
//
//   build/plod gen docs/tutorial/05-schema/api.json -o docs/tutorial/05-schema/api_gen.goose
//   goose build -o build/projects docs/tutorial/05-schema/main.goose
import std;
import os;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../../";
import .api_gen;
import .app;

// The longest upload PUT /uploads/:name takes, past the schema's longest
// body, api::MAX_BODY.
let UPLOAD_LIMIT: i64 = 2 * 1024 * 1024;

struct Upload { name: const u8[:], bytes: i64 }

fn format(out: u8[>..]&, u: const Upload&) { plod::format_fields(out, u); }

fn handle(cx) {
    cx.routes() { cx =>
        cx.put("/uploads/:name") { upload(cx); };
        api::dispatch(cx);
    };
}

// An upload of any bytes, which a schema can't describe: its bodies are JSON.
fn upload(cx) {
    app::security_token(cx);
    let data = plod::body(cx, UPLOAD_LIMIT);
    cx.json(200, Upload { name: cx.param("name"), bytes: data.len });
}

thread_fn worker(cfg: http::Config) {
    var projects: api::Project[>..] = [];
    var app = app::App { projects: projects, token: "secret" };
    http::exit_on_error(plod::serve(cfg, app) { cx =>
        cx.timed() { handle(cx); };
    });
}

fn main() {
    plod::run(http::Config { workers: 1, max_body: max(api::MAX_BODY, UPLOAD_LIMIT), .. }, worker);
}
