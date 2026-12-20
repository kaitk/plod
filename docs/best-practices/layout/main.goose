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
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../../";
import .app;

let TEAMS = [
    teams::Team { id: 1, organization: 1, name: "design" },
    teams::Team { id: 2, organization: 2, name: "support" },
];

thread_fn worker(cfg: http::Config) {
    var projects: projects::Project[>..] = [];
    var app = App { projects: projects, teams: TEAMS };
    http::exit_on_error(plod::serve(cfg, app) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { workers: 1, .. }, worker);
}
