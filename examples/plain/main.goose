// A JSON API without a schema: projects kept in memory, behind the access
// log and Server-Timing, CORS, and a bearer token for the writes. One worker,
// since workers share nothing and the projects live in the worker.
//
//   goose build -o build/examples/plain examples/plain/main.goose
//   build/examples/plain 8080
//   curl -s localhost:8080/v1/projects
//   curl -s -H 'Authorization: Bearer secret' -H 'Content-Type: application/json' \
//        -d '{"name": "goose"}' localhost:8080/v1/projects
//   curl -s -H 'Authorization: Bearer secret' -d 'name=wild+goose' localhost:8080/v1/projects
import std;
import os;
import json;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";

struct Project { id: i64, name: u8[..256], deleted: bool = false }

// The worker's projects, which the handlers get by reference, as cx.app.
struct App { projects: Project[>..]&, token: const u8[:] }

// A project's JSON.
fn format(out: u8[>..]&, p: const Project&) {
    out.append("{\"id\":");
    format(out, p.id);
    out.append(",\"name\":");
    http::json_string(out, p.name);
    out.push('}');
}

// The projects whose name holds q, as a JSON array.
struct Listing { projects: const Project[:], q: const u8[:] }

fn format(out: u8[>..]&, l: const Listing&) {
    out.push('[');
    var first = true;
    for p in l.projects {
        if p.deleted || find(p.name, l.q) < 0 { continue; }
        if !first { out.push(','); }
        first = false;
        format(out, p);
    }
    out.push(']');
}

// What POST /v1/projects takes: {"name": "..."}, 1 to 64 code points.
struct ProjectCreate { name: u8[..256] }

fn read_create(r: json::Reader&, scratch: u8[>..]&) -> ProjectCreate {
    var name = r.text[..0];
    var has_name = false;
    json::each_member(r) { key =>
        if key == "name" { name = json::read_string(r, scratch); has_name = true; }
        else { json::fail(r, "unknown member"); }
    };
    if !has_name { json::fail(r, "name: required"); }
    let n = plod::code_points(name);
    if has_name && (n < 1 || n > 64) { json::fail(r, "name: length"); }
    if r.error.len > 0 { return ProjectCreate { name: "" }; }
    return ProjectCreate { name: name };
}

// plod::take<ProjectCreate> reads the body with read_create.
fn plod::from_request(cx, v: const ProjectCreate?) -> ProjectCreate {
    cx.json_body() { r, scratch => read_create(r, scratch) }
}

// What POST /v1/projects takes as a form, name=..., checked as read_create
// checks the JSON.
fn form_create(cx) -> ProjectCreate {
    let name = cx.form_req("name");
    let n = plod::code_points(name);
    if n < 1 || n > 64 { cx.fail_param("name: length"); }
    return ProjectCreate { name: name };
}

// The longest logo PUT /v1/projects/:id/logo takes. Other routes keep
// plod::body's 1 MB, and http::Config's max_body is raised to this, the most
// any route takes.
let LOGO_LIMIT: i64 = 4 * 1024 * 1024;

// What a logo upload answers: its size. The example keeps no files.
struct Logo { id: i64, bytes: i64 }

fn format(out: u8[>..]&, l: const Logo&) {
    format(out, "{\"id\":", l.id, ",\"bytes\":", l.bytes, "}");
}

fn find_project(cx, id: i64) -> Project& {
    for &p in cx.app.projects {
        if p.id == id && !p.deleted { return p; }
    }
    cx.fail(404, "project_not_found");
}

fn handle(cx) {
    cx.timed() {
        cx.cors(plod::Cors { origins: "https://app.example", .. }) {
            cx.routes() { cx =>
                cx.get("/health") { cx.text(200, "ok"); };
                cx.scope("/v1") { projects(cx); };
            };
        };
    };
}

// The routes under /v1.
fn projects(cx) {
    cx.get("/projects") {
        let q, has_q = cx.query("q");
        cx.json(200, Listing { projects: cx.app.projects, q: q });
    };
    cx.post("/projects") {
        cx.bearer() { token =>
            guard token == cx.app.token else { cx.invalid_token(); }
            let form = http::has_type(cx.req, "application/x-www-form-urlencoded");
            let body = if form { form_create(cx) } else { cx.take<ProjectCreate>() };
            let p .= cx.app.projects.push(Project { id: cx.app.projects.len + 1, name: body.name });
            cx.json(201, p);
        };
    };
    cx.get("/projects/:id") { cx.json(200, find_project(cx, cx.param_int("id"))); };
    // route_before_body, not put, so that a request without the token gets
    // its 401 before the logo is gathered. A body past the read buffer runs
    // this block twice, so nothing before plod::body changes state.
    cx.route_before_body("PUT", "/projects/:id/logo") {
        cx.bearer() { token =>
            guard token == cx.app.token else { cx.invalid_token(); }
            let p = find_project(cx, cx.param_int("id"));
            let logo = plod::body(cx, LOGO_LIMIT);
            cx.json(200, Logo { id: p.id, bytes: logo.len });
        };
    };
    cx.delete("/projects/:id") {
        cx.bearer() { token =>
            guard token == cx.app.token else { cx.invalid_token(); }
            let p .= find_project(cx, cx.param_int("id"));
            p.deleted = true;
            cx.empty(204);
        };
    };
}

thread_fn worker(cfg: http::Config) {
    var projects: Project[>..] = [];
    var app = App { projects: projects, token: "secret" };
    http::exit_on_error(plod::serve(cfg, app) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { workers: 1, max_body: LOGO_LIMIT, .. }, worker);
}
