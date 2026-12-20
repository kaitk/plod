// bench/routes.sh's tier B shape, the same seven routes as org_chain's, on
// Plod's routes and scopes: plod::scope_param over /api/v1/organizations/:org.
//
//   org_param http [port]   (WORKERS 1)
import std;
import http from "github.com/kaitk/goose-http@2de759d2350d91cb13361beb05824c8fdc94fcba";
import plod from "../../";

fn ok(cx) { http::respond(cx.out, 200, "text/plain", "ok"); }

fn handle(cx) {
    plod::routes(cx) { cx =>
        plod::scope(cx, "/api/v1") {
            plod::get(cx, "/session") { ok(cx); };
            plod::get(cx, "/timer") { ok(cx); };
            plod::post(cx, "/timer/stop") { ok(cx); };
            plod::scope_param(cx, "/organizations/:org") { org =>
                plod::get(cx, "/entries") { plod::path_str(cx, org, "org"); ok(cx); };
                plod::get(cx, "/projects") { plod::path_str(cx, org, "org"); ok(cx); };
                plod::patch(cx, "/entries/:id") { plod::path_str(cx, org, "org"); ok(cx); };
                plod::post(cx, "/timer/start") { plod::path_str(cx, org, "org"); ok(cx); };
            };
        };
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
        write_stderr("usage: org_param http [port]\n");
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
