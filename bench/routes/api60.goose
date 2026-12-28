// hand60.goose's 60 routes without scopes, as a program that repeats its
// prefix writes them: each but /health has its full pattern, "/api" and
// then hand60's, so that every path and pattern begin with "/api/".
//
//   api60 http [port]   (WORKERS 1)
import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import plod from "../../";

fn ok(cx) { http::respond(cx.out, 200, "text/plain", "ok"); }

fn handle(cx) {
    plod::routes(cx) { cx =>
        plod::get(cx, "/health") { ok(cx); };
        plod::post(cx, "/api/auth/login") { ok(cx); };
        plod::post(cx, "/api/auth/logout") { ok(cx); };
        plod::post(cx, "/api/auth/refresh") { ok(cx); };
        plod::get(cx, "/api/auth/session") { ok(cx); };
        plod::get(cx, "/api/users/me") { ok(cx); };
        plod::patch(cx, "/api/users/me") { ok(cx); };
        plod::get(cx, "/api/users/me/settings") { ok(cx); };
        plod::put(cx, "/api/users/me/settings") { ok(cx); };
        plod::get(cx, "/api/users/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::get(cx, "/api/users/:id/avatar") { plod::param_int(cx, "id"); ok(cx); };
        plod::put(cx, "/api/users/:id/avatar") { plod::param_int(cx, "id"); ok(cx); };
        plod::get(cx, "/api/orgs") { ok(cx); };
        plod::post(cx, "/api/orgs") { ok(cx); };
        plod::get(cx, "/api/orgs/:org") { plod::param(cx, "org"); ok(cx); };
        plod::patch(cx, "/api/orgs/:org") { plod::param(cx, "org"); ok(cx); };
        plod::delete(cx, "/api/orgs/:org") { plod::param(cx, "org"); ok(cx); };
        plod::get(cx, "/api/orgs/:org/members") { plod::param(cx, "org"); ok(cx); };
        plod::post(cx, "/api/orgs/:org/members") { plod::param(cx, "org"); ok(cx); };
        plod::delete(cx, "/api/orgs/:org/members/:user") {
            plod::param(cx, "org");
            plod::param_int(cx, "user");
            ok(cx);
        };
        plod::get(cx, "/api/projects") {
            plod::query_int(cx, "page");
            plod::query_bool(cx, "archived");
            plod::query(cx, "q");
            ok(cx);
        };
        plod::post(cx, "/api/projects") { ok(cx); };
        plod::get(cx, "/api/projects/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::patch(cx, "/api/projects/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::delete(cx, "/api/projects/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::post(cx, "/api/projects/:id/archive") { plod::param_int(cx, "id"); ok(cx); };
        plod::post(cx, "/api/projects/:id/restore") { plod::param_int(cx, "id"); ok(cx); };
        plod::get(cx, "/api/projects/:id/members") { plod::param_int(cx, "id"); ok(cx); };
        plod::post(cx, "/api/projects/:id/members") { plod::param_int(cx, "id"); ok(cx); };
        plod::delete(cx, "/api/projects/:id/members/:user") {
            plod::param_int(cx, "id");
            plod::param_int(cx, "user");
            ok(cx);
        };
        plod::get(cx, "/api/tasks") { ok(cx); };
        plod::post(cx, "/api/tasks") { ok(cx); };
        plod::get(cx, "/api/tasks/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::patch(cx, "/api/tasks/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::delete(cx, "/api/tasks/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::post(cx, "/api/tasks/:id/assign") { plod::param_int(cx, "id"); ok(cx); };
        plod::get(cx, "/api/tasks/:id/comments") { plod::param_int(cx, "id"); ok(cx); };
        plod::post(cx, "/api/tasks/:id/comments") { plod::param_int(cx, "id"); ok(cx); };
        plod::patch(cx, "/api/tasks/:id/comments/:comment") {
            plod::param_int(cx, "id");
            plod::param(cx, "comment");
            ok(cx);
        };
        plod::get(cx, "/api/files") { ok(cx); };
        plod::post(cx, "/api/files") { ok(cx); };
        plod::get(cx, "/api/files/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::delete(cx, "/api/files/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::get(cx, "/api/files/:id/content") { plod::param_int(cx, "id"); ok(cx); };
        plod::put(cx, "/api/files/:id/content") { plod::param_int(cx, "id"); ok(cx); };
        plod::get(cx, "/api/webhooks") { ok(cx); };
        plod::post(cx, "/api/webhooks") { ok(cx); };
        plod::get(cx, "/api/webhooks/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::patch(cx, "/api/webhooks/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::delete(cx, "/api/webhooks/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::get(cx, "/api/webhooks/:id/deliveries") { plod::param_int(cx, "id"); ok(cx); };
        plod::get(cx, "/api/reports/time") { ok(cx); };
        plod::get(cx, "/api/reports/time/:user") { plod::param_int(cx, "user"); ok(cx); };
        plod::get(cx, "/api/reports/budget") { ok(cx); };
        plod::get(cx, "/api/reports/exports") { ok(cx); };
        plod::post(cx, "/api/reports/exports") { ok(cx); };
        plod::get(cx, "/api/reports/exports/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::delete(cx, "/api/reports/exports/:id") { plod::param_int(cx, "id"); ok(cx); };
        plod::post(cx, "/api/reports/exports/:id/cancel") { plod::param_int(cx, "id"); ok(cx); };
        plod::get(cx, "/api/reports/exports/:id/download") { plod::param_int(cx, "id"); ok(cx); };
    };
}

thread_fn worker(cfg: http::Config) {
    let e = plod::serve_epoll(cfg) { cx => handle(cx) };
    guard e.code != 0 else { return; }
    http::report(e);
    exit(1);
}

fn main() {
    let argv = args();
    guard argv.len >= 2 && argv[1] == "http" else {
        write_stderr("usage: api60 http [port]\n");
        exit(2);
    }
    var cfg = http::Config { workers: 1, .. };
    if argv.len > 2 {
        let p, ok = parse_int(argv[2]);
        guard ok && p > 0 && p < 65536 else { write_stderr("bad port\n"); exit(2); }
        cfg.port = p as i32;
    }
    var w: u8[>..] = [];
    if env("WORKERS", w) {
        let n, ok = parse_int(w);
        guard ok && n > 0 else { write_stderr("WORKERS must be a positive number\n"); exit(2); }
        cfg.workers = n;
    }
    http::exit_on_error(http::stop_on_signals());
    http::run(cfg, worker);
}
