// docs/best-practices/middleware.md: middleware named for what it does, in
// middleware.goose, and a stack per audience, in stacks.goose, each scope
// behind one stack.
//
//   goose build -o build/middleware docs/best-practices/middleware/main.goose
//   build/middleware 8080
//   curl -s -H 'Authorization: Bearer ada' -H 'X-Organization: 1' localhost:8080/organization/projects
import std;
import os;
import http from "github.com/kaitk/goose-http@v0.8.9";
import plod from "../../../";
import stacks;

fn handle(cx) {
    plod::timed(cx) {
        plod::cors(cx, plod::Cors { origins: "https://app.example", .. }) {
            plod::routes(cx) { cx =>
                public_routes(cx) { plod::get(cx, "/health") { plod::text(cx, 200, "ok"); }; };
                plod::scope(cx, "/settings") { user_routes(cx) { user => settings(cx, user); }; };
                plod::scope(cx, "/organization") { member_routes(cx) { member => projects(cx, member); }; };
            };
        };
    };
}

fn settings(cx, user: users::User) {
    plod::get(cx, "") { plod::text(cx, 200, str("the settings of user ", user.id)); };
}

fn projects(cx, member: members::Member) {
    plod::get(cx, "/projects") { plod::text(cx, 200, str("the projects of organization ", member.organization)); };
}

thread_fn worker(cfg: http::Config) {
    http::exit_on_error(plod::serve(cfg) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { .. }, worker);
}
