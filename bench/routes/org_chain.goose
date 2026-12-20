// bench/routes.sh's tier B shape, the if chain as tier B's snow is written: seven
// routes under /api/v1, four of them under /organizations/:org, each in full
// over http::router, each answering "ok" after reading :org as a path
// parameter.
//
//   org_chain http [port]   (WORKERS 1)
import std;
import http from "github.com/kaitk/goose-http@2de759d2350d91cb13361beb05824c8fdc94fcba";
import plod from "../../";

fn ok(cx) { http::respond(cx.out, 200, "text/plain", "ok"); }

fn chain(cx) {
    var r = http::router(cx.req);
    if http::on(r, "GET", "/api/v1/session") {
        ok(cx);
    } else if http::on(r, "GET", "/api/v1/timer") {
        ok(cx);
    } else if http::on(r, "POST", "/api/v1/timer/stop") {
        ok(cx);
    } else if http::on(r, "GET", "/api/v1/organizations/:org/entries") {
        plod::param(cx, r, "org");
        ok(cx);
    } else if http::on(r, "GET", "/api/v1/organizations/:org/projects") {
        plod::param(cx, r, "org");
        ok(cx);
    } else if http::on(r, "PATCH", "/api/v1/organizations/:org/entries/:id") {
        plod::param(cx, r, "org");
        ok(cx);
    } else if http::on(r, "POST", "/api/v1/organizations/:org/timer/start") {
        plod::param(cx, r, "org");
        ok(cx);
    } else {
        http::otherwise(r, cx.out);
    }
}

fn handle(cx) { plod::route(cx) { chain(cx); }; }

thread_fn worker(cfg: http::Config) {
    let e = plod::serve_epoll(cfg) { cx => handle(cx) };
    guard e.code != 0 else { return; }
    http::report(e);
    exit(1);
}

fn main() {
    let argv = args();
    guard argv.len >= 2 && argv[1] == "http" else {
        write_stderr("usage: org_chain http [port]\n");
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
