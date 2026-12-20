// bench/routes.sh's tier B shape, the same seven routes as org_chain's, on
// Plod's routes and scopes: a literal scope over /api/v1/organizations, whose routes read the
// id and narrow past it themselves.
//
//   org_lit http [port]   (WORKERS 1)
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";

fn ok(cx) { http::respond(cx.out, 200, "text/plain", "ok"); }

// The segment after the scope's prefix, still encoded, and the path left
// to match after it, narrowed for the routes in the block.
fn past_id(cx) -> const u8[:], bool {
    let path = cx.router.path;
    guard path.len > 1 && path[0] == '/' else { return "", false; }
    var e = 1;
    while e < path.len && path[e] != '/' { e++; }
    guard e > 1 else { return "", false; }
    cx.router.path = path[e..];
    return path[1..e], true;
}

fn handle(cx) {
    plod::routes(cx) { cx =>
        plod::scope(cx, "/api/v1") {
            plod::get(cx, "/session") { ok(cx); };
            plod::get(cx, "/timer") { ok(cx); };
            plod::post(cx, "/timer/stop") { ok(cx); };
            plod::scope(cx, "/organizations") {
                let id, found = past_id(cx);
                if found {
                    plod::get(cx, "/entries") { plod::path_str(cx, id, "org"); ok(cx); };
                    plod::get(cx, "/projects") { plod::path_str(cx, id, "org"); ok(cx); };
                    plod::patch(cx, "/entries/:id") { plod::path_str(cx, id, "org"); ok(cx); };
                    plod::post(cx, "/timer/start") { plod::path_str(cx, id, "org"); ok(cx); };
                }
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
        write_stderr("usage: org_lit http [port]\n");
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
