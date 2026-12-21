// docs/tutorial/02-routes.md and 03-errors.md: routes in a plod::routes chain, a
// scope, the extractors, and answers in JSON.
import std;
import os;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../../";

struct Project { id: i64, name: u8[..64], archived: bool }

let PROJECTS = [
    Project { id: 1, name: "goose", archived: false },
    Project { id: 2, name: "gander", archived: false },
    Project { id: 3, name: "gosling", archived: true },
];

// How plod::json writes a Project.
fn format(out: u8[>..]&, p: const Project&) {
    out.append("{\"id\":");
    format(out, p.id);
    out.append(",\"name\":");
    http::json_string(out, p.name);
    out.push('}');
}

// The projects a listing shows, as a JSON array.
struct Listing { q: const u8[:], archived: bool, limit: i64 }

fn format(out: u8[>..]&, l: const Listing&) {
    out.push('[');
    var n = 0;
    for p in PROJECTS {
        if p.archived != l.archived || find(p.name, l.q) < 0 || n == l.limit { continue; }
        if n > 0 { out.push(','); }
        format(out, p);
        n++;
    }
    out.push(']');
}

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        cx.scope("/v1") { v1(cx); };
    };
}

// The routes under /v1, matched without the prefix.
fn v1(cx) {
    cx.get("/projects") {
        let q, has_q = cx.query("q");
        let archived, has_archived = cx.query_bool("archived");
        let limit, has_limit = cx.query_int("limit");
        cx.json(200, Listing { q: q, archived: archived, limit: if has_limit { limit } else { 10 } });
    };
    cx.get("/projects/:id") { cx.json(200, find_project(cx, cx.param_int("id"))); };
    cx.get("/me") {
        let user = cx.header_req("X-User");
        let theme, has_theme = cx.cookie("theme");
        cx.text(200, str(user, " likes ", if has_theme { theme } else { "light" }));
    };
}

fn find_project(cx, id: i64) -> const Project& {
    for &p in PROJECTS {
        if p.id == id { return p; }
    }
    cx.fail(404, "project_not_found");
}

thread_fn worker(cfg: http::Config) {
    http::exit_on_error(plod::serve(cfg) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { .. }, worker);
}
