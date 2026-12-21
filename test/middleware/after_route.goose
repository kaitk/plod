// Middleware after a route beside it in plod::routes, which has answered the
// request or waits to: it adds no response, no fields, and no failure. And
// where it does apply, inside a route's block, in a scope, and around
// plod::routes, it answers as it does alone.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import compress from "github.com/kaitk/goose-compress@v0.1.7";
import plod from "../../";
import plod.compression;
import expect from "../";

enum Use { None, Wait, Upload }

struct St { use: Use = Use.None }

struct App { fields: plod::SecurityFields, ran: i64 = 0 }

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }
fn resume(u: Use.Wait, cx) { plod::text(cx, 200, "waited"); }
fn resume(u: Use.Upload, cx) { if cx.kind == http::END { plod::text(cx, 201, "read"); } }

let C = plod::Cors { origins: "https://a.example", .. };

// A program's own middleware, on plod::scoped alone.
inline fn branded<S, A, R, F>(cx: plod::Cx<S, A, R>&) {
    let common = cx.out.common;
    cx.out.common = "X-Brand: acme\r\n";
    plod::scoped(cx) { F(); };
    cx.out.common = common;
}

// The routes of a middleware's block, behind a bearer token or not.
fn api(cx, signed: bool) {
    cx.app.ran++;
    if signed { plod::bearer(cx) { token => items(cx); }; } else { items(cx); }
}

fn items(cx) { plod::get(cx, "/api") { plod::text(cx, 200, "api"); }; }

// api, or the block of a route, inside the middleware which.
fn wrapped(cx, which: const u8[:], signed: bool) {
    if which == "cors" { plod::cors(cx, C) { api(cx, signed); }; }
    else if which == "timed" { plod::timed(cx, false) { api(cx, signed); }; }
    else if which == "compressed" { plod::compressed(cx) { cx => api(cx, signed); }; }
    else if which == "security" { plod::security_headers(cx, cx.app.fields) { api(cx, signed); }; }
    else if which == "branded" { branded(cx) { api(cx, signed); }; }
    else { plod::timed(cx, false) { plod::cors(cx, C) { api(cx, signed); }; }; }
}

fn beside(cx, which: const u8[:], signed: bool) {
    plod::routes(cx) { cx =>
        plod::get(cx, "/health") { plod::text(cx, 200, "ok"); };
        plod::route_before_body(cx, "OPTIONS", "/health") { plod::text(cx, 200, "options"); };
        plod::get(cx, "/wait") { plod::pause(cx, 5, Use.Wait); };
        plod::post(cx, "/hook") { plod::text(cx, 200, str(plod::body(cx).len)); };
        plod::route_before_body(cx, "POST", "/upload") { plod::body_in_pieces(cx, 100000, Use.Upload); };
        plod::scope(cx, "/v1") { plod::get(cx, "") { plod::text(cx, 200, "root"); }; };
        plod::scope_param(cx, "/orgs/:org") { org => plod::get(cx, "") { plod::text(cx, 200, org); }; };
        wrapped(cx, which, signed);
        // A second one, after the first has answered or taken the request.
        wrapped(cx, which, true);
    };
}

fn app() -> App { App { fields: plod::prepare_security_headers(plod::security_api()) } }

// The whole answer to text of beside's routes.
fn answer(text: const u8[:], which: const u8[:], signed: bool) -> u8[>..] {
    var a = app();
    return plod::serve_one(text, a, St { .. }, [plod::Wake { timeout: true }]) { cx =>
        if plod::resumed(cx) { plod::on_reply(cx) { resume(cx.state.use, cx); }; } else { beside(cx, which, signed); }
    };
}

fn responses(out: const u8[:]) -> i64 {
    var n = 0;
    var at = 0;
    loop {
        let i = find(out[at..], "HTTP/1.1 ");
        if i < 0 { return n; }
        n++;
        at += i + 9;
    }
}

let PLAIN = "Content-Type: text/plain; charset=utf-8\r\nContent-Length: ";

fn plain(status: const u8[:], body: const u8[:]) -> u8[>..] {
    str("HTTP/1.1 ", status, "\r\n", PLAIN, body.len, "\r\n\r\n", body)
}

let ORIGINS = ["", "Origin: https://a.example\r\n", "Origin: https://evil.example\r\n",
               "Origin: https://a.example\r\nAccess-Control-Request-Method: PUT\r\n"];

fn after_routes() {
    let big = str("POST /hook HTTP/1.1\r\nHost: x\r\nContent-Length: 20000\r\n\r\n", repeated('z', 20000));
    let upload = "POST /upload HTTP/1.1\r\nHost: x\r\nContent-Length: 4\r\n\r\nbody";
    for which in ["cors", "timed", "compressed", "security", "branded", "both"] {
        for signed in [false, true] {
            for origin in ORIGINS {
                fn same(text: const u8[:], want: const u8[:]) {
                    expect::same(answer(text, which, signed), want, str(which, " ", signed, " ", text[..find(text, "\r\n")], " ", origin));
                }
                same(expect::request("GET", "/health", origin), plain("200 OK", "ok"));
                same(expect::request("HEAD", "/health", origin), str("HTTP/1.1 200 OK\r\n", PLAIN, "2\r\n\r\n"));
                same(expect::request("OPTIONS", "/health", origin), plain("200 OK", "options"));
                same(expect::request("GET", "/wait", origin), plain("200 OK", "waited"));
                same(expect::request("GET", "/v1", origin), plain("200 OK", "root"));
                same(expect::request("GET", "/orgs/acme", origin), plain("200 OK", "acme"));
                let missing = "HTTP/1.1 404 Not Found\r\nContent-Type: application/json\r\nContent-Length: 21\r\n\r\n{\"error\":\"not_found\"}";
                same(expect::request("GET", "/v1/none", origin), missing);
                same(str("POST /upload HTTP/1.1\r\nHost: x\r\n", origin, "Content-Length: 4\r\n\r\nbody"), plain("201 Created", "read"));
            }
            expect::same(answer(big, which, signed), plain("200 OK", "20000"), str(which, " a gathered body"));
        }
    }
    print("after a route: ok");
}

fn repeated(c: u8, n: i64) -> u8[>..] {
    var s: u8[>..] = [];
    for i in n { s.push(c); }
    return s;
}

// What the middleware itself still answers: its own routes, the 404 and 405
// no route took, and a refused path, once each.
fn no_route_before() {
    for which in ["cors", "timed", "compressed", "security", "branded", "both"] {
        fn status(method: const u8[:], target: const u8[:], signed: bool, fields: const u8[:] = "") -> u8[>..] {
            let out = answer(expect::request(method, target, fields), which, signed);
            if responses(out) != 1 { print(which, " ", method, " ", target, ":\n", out); assert(false); }
            return str(expect::status_of(out)[9..12]);
        }
        print(which, ": ", status("GET", "/api", false), " ", status("GET", "/api", true), " ",
              status("GET", "/none", false), " ", status("POST", "/api", false), " ", status("OPTIONS", "/api", false), " ",
              status("POST", "/health", false), " ", status("GET", "/a/../b", false), " ", status("GET", "/a/../b", true), " ",
              status("GET", "/api", false, ORIGINS[2]), " ", status("OPTIONS", "/api", false, ORIGINS[3]), " ",
              status("GET", "/a/../b", false, ORIGINS[2]));
    }
}

// Inside one route's block, a scope's root among them: the first middleware
// answers nothing, and the one after it still runs.
fn inside(cx, which: const u8[:]) {
    fn both() {
        plod::timed(cx, false) { cx.app.ran++; };
        if which == "cors" { plod::cors(cx, C) { plod::text(cx, 200, "in"); }; }
        else if which == "timed" { plod::timed(cx, false) { plod::bearer(cx) { token => plod::text(cx, 200, "in"); }; }; }
        else if which == "compressed" { plod::compressed(cx) { cx => plod::text(cx, 200, "in"); }; }
        else if which == "security" { plod::security_headers(cx, cx.app.fields) { plod::text(cx, 200, "in"); }; }
        else { branded(cx) { plod::text(cx, 200, "in"); }; }
    }
    plod::routes(cx) { cx =>
        plod::post(cx, "/in") { both(); };
        plod::scope(cx, "/v1") { plod::post(cx, "") { both(); }; };
    };
}

fn inside_a_route() {
    for which in ["cors", "timed", "compressed", "security", "branded"] {
        for target in ["/in", "/v1"] {
            for size in [2, 20000] {
                var a = app();
                let text = str("POST ", target, " HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer t\r\nOrigin: https://a.example\r\nContent-Length: ", size, "\r\n\r\n",
                               repeated('z', size));
                let out = plod::serve_one(text, a, St { .. }) { cx => inside(cx, which) };
                let field = if which == "cors" { "Access-Control-Allow-Origin: https://a.example" }
                    else if which == "timed" { "Server-Timing: app;dur=" }
                    else if which == "compressed" { "Vary: Accept-Encoding" }
                    else if which == "security" { "Content-Security-Policy: frame-ancestors 'none'" }
                    else { "X-Brand: acme" };
                if responses(out) != 1 || a.ran != 1 || find(out, field) < 0 || expect::body_of(out) != "in" {
                    print(which, " inside ", target, " ", size, ", ran ", a.ran, ":\n", out);
                    assert(false);
                }
            }
        }
    }
    print("inside a route's block: ok");
}

// In a scope, and around plod::routes: the fields go on every answer.
fn around_and_in_scope() {
    for target in ["/v1/api", "/v1/none", "/api", "/none"] {
        let out = plod::serve_one(expect::request("GET", target, ORIGINS[1])) { cx =>
            if starts_with(target, "/v1") {
                plod::routes(cx) { cx =>
                    plod::scope(cx, "/v1") { plod::cors(cx, C) { plod::get(cx, "/api") { plod::text(cx, 200, "api"); }; }; };
                };
            } else {
                plod::cors(cx, C) { plod::routes(cx) { cx => plod::get(cx, "/api") { plod::text(cx, 200, "api"); }; }; };
            }
        };
        print(target, ": ", responses(out), " ", expect::status_of(out)[9..], ", allowed ",
              find(out, "Access-Control-Allow-Origin: https://a.example") >= 0);
    }
}

fn main() {
    no_route_before();
    inside_a_route();
    around_and_in_scope();
    after_routes();
}
