// docs/best-practices/middleware.md: middleware named for what it does, in
// middleware.goose, and a stack per audience, in stacks.goose, each scope
// behind one stack.
//
//   goose build -o build/middleware docs/best-practices/middleware/main.goose
//   build/middleware 8080
//   curl -s -H 'Authorization: Bearer ada' -H 'X-Organization: 1' localhost:8080/organization/projects
import std;
import os;
import http from "github.com/kaitk/goose-http@2de759d2350d91cb13361beb05824c8fdc94fcba";
import plod from "../../../";
import stacks;

fn handle(cx) {
    cx.timed() {
        cx.cors(plod::Cors { origins: "https://app.example", .. }) {
            cx.routes() { cx =>
                public_routes(cx) { cx.get("/health") { cx.text(200, "ok"); }; };
                cx.scope("/settings") { user_routes(cx) { user => settings(cx, user); }; };
                cx.scope("/organization") { member_routes(cx) { member => projects(cx, member); }; };
            };
        };
    };
}

fn settings(cx, user: users::User) {
    cx.get("") { cx.text(200, str("the settings of user ", user.id)); };
}

fn projects(cx, member: members::Member) {
    cx.get("/projects") { cx.text(200, str("the projects of organization ", member.organization)); };
}

thread_fn worker(cfg: http::Config) {
    http::exit_on_error(plod::serve(cfg) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { .. }, worker);
}
