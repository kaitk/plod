// docs/tutorial/07-middleware.md: middleware around the whole handler, around
// one scope, and a middleware of the program's own.
import std;
import os;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../../";

// Runs F with the request's X-Tenant, or fails with 400 tenant_required.
inline fn resolve_tenant<F>(cx) {
    let id, has = cx.header("X-Tenant");
    guard has else { cx.fail(400, "tenant_required"); }
    F(id);
}

// The routes that need the token and a tenant: one level for a scope.
inline fn member_routes<F>(cx) {
    cx.bearer() { token =>
        guard token == "secret" else { cx.invalid_token(); }
        resolve_tenant(cx) { tenant => F(tenant); };
    };
}

fn handle(cx) {
    // Around every route, so that every answer gets the timing and CORS fields.
    cx.timed() {
        cx.cors(plod::Cors { origins: "https://app.example", .. }) {
            // The routes, with the middleware that can fail inside each scope.
            cx.routes() { cx =>
                cx.get("/health") { cx.text(200, "ok"); };
                cx.scope("/v1") {
                    // Every route under /v1 needs a tenant.
                    resolve_tenant(cx) { tenant => v1(cx, tenant); };
                };
                cx.scope("/admin") {
                    // Every route under /admin needs the token.
                    cx.bearer() { token =>
                        guard token == "secret" else { cx.invalid_token(); }
                        admin(cx);
                    };
                };
                cx.scope("/v2") {
                    // The token and a tenant, as the member_routes stack.
                    member_routes(cx) { tenant => v1(cx, tenant); };
                };
            };
        };
    };
}

fn v1(cx, tenant: const u8[:]) {
    cx.get("/projects") { cx.text(200, str("the projects of ", tenant)); };
}

fn admin(cx) {
    cx.post("/reindex") { cx.text(202, "reindexing"); };
}

thread_fn worker(cfg: http::Config) {
    http::exit_on_error(plod::serve(cfg) { cx => handle(cx) });
}

fn main() {
    plod::run(http::Config { .. }, worker);
}
