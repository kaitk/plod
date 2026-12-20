// docs/tutorial/08-state.md: worker state and request state. One worker, so
// that the count below is the server's.
import std;
import os;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../../";

struct User { name: u8[..64] }

// The request state, which starts from St { .. } for each request.
struct St { user: plod::Once<User> }

// The worker state, which lasts as long as the worker.
struct App { lookups: i64 }

type Cx = plod::Cx<St, App, http::Router>;

// The request's user, looked up on the first call in a request.
fn user(cx: Cx&) -> User& {
    return cx.state.user.once() { lookup(cx) };
}

fn lookup(cx) -> User {
    let name, has = cx.header("X-User");
    guard has else { cx.fail(401, "unauthenticated"); }
    cx.app.lookups++;
    return User { name: name };
}

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/me") {
            guard user(cx).name != "mallory" else { cx.fail(403, "forbidden"); }
            cx.text(200, str(user(cx).name, ", lookups so far: ", cx.app.lookups));
        };
    };
}

thread_fn worker(cfg: http::Config) {
    var app = App { lookups: 0 };
    http::exit_on_error(plod::serve(cfg, app, St { .. }) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { workers: 1, .. }, worker);
}
