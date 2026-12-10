// docs/best-practices/layout.md: an application laid out by domain. main
// starts the workers, app.goose declares the program's types, dispatch.goose
// sends each audience's scope to the domains' routes, and each domain's folder
// holds its own code. One worker, as the projects live in its memory in place
// of a database.
//
//   goose build -o build/layout docs/best-practices/layout/main.goose
//   build/layout 8080
//   curl -s -H 'Authorization: Bearer ada' -H 'X-Organization: 1' localhost:8080/organization/projects
import std;
import os;
import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
import plod from "../../../";
import .app;

let TEAMS = [
    teams::Team { id: 1, organization: 1, name: "design" },
    teams::Team { id: 2, organization: 2, name: "support" },
];

thread_fn worker(cfg: http::Config) {
    var projects: projects::Project[>..] = [];
    var app = App { projects: projects, teams: TEAMS };
    let e = plod::serve(cfg, app) { cx => handle(cx) };
    if e.code != 0 { http::report(e); }
}

fn main() {
    let a = args();
    var port: i64 = 8080;
    if a.len > 1 {
        let p, ok = parse_int(a[1]);
        if ok { port = p; }
    }
    http::exit_on_error(http::stop_on_signals());
    let cfg = http::Config { port: port as i32, workers: 1, .. };
    http::run(cfg, worker);
}
