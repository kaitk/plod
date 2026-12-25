// The checks a route and a scope make inline before the full match: they
// never refuse a path that http::on, a scope, or a parameter's scope takes,
// and they do refuse the ones they are for. The patterns and paths are a
// table's, with escapes at each place and values that begin with ':' or '*';
// every short one over a small alphabet; and long ones made at random over
// it. Then whole requests whose values look like a pattern's.
import std;
import http from "github.com/kaitk/goose-http@v0.8.28";
import plod from "../../";
import expect from "../";
import common;

let PATTERNS = ["", "/", "/a", "/ab", "/users", "/users/", "/users/:id", "/users/me", "/u/:id", "/:id", "/:id/x",
                "/:id/avatar", "/:username", "/*rest", "/*filepath", "/f/*rest", "/files/*rest", "/files/a/*rest",
                "/projects", "/project", "/projects/", "/projects/:id", "/projects/:id/members", "/projectsx",
                "/projects/a", "/api/orgs", "/api/orgs/:org", "/api/a:b/c", "/api/agent/x",
                "/api/agent/conversations", "/a%20b/cdefgh", "/ab%2Fcdefgh"];

// What a pattern's parameters are in the table's paths.
let VALUES = ["42", ":", "*", ":42", "*42", "4:2", "4*2", ":abcdefgh", "*abcdefgh", "abcd:efgh", "abcd*efgh", ":id",
              "*rest"];

// "%61" is an escaped 'a', which a literal 'a' takes.
let ALPHABET = "/:*%a61";

// The pairs that a full match took, by its kind.
struct Taken { routes: i64 = 0, scopes: i64 = 0, params: i64 = 0 }

fn router_for(path: const u8[:]) -> http::Router {
    var req = http::Request { method: "GET", target: path, .. };
    return http::router(req);
}

// Whether plod::scope_param may be given pattern: it stops the program at a
// pattern without a parameter, or with an empty name.
fn has_param_scope(pattern: const u8[:]) -> bool {
    let at = find(pattern, "/:");
    return at >= 0 && at + 2 < pattern.len;
}

fn check(path: const u8[:], pattern: const u8[:], taken: Taken&) {
    let may = plod::may_match(path, pattern);
    var r = router_for(path);
    if http::on(r, "GET", pattern) {
        taken.routes++;
        if !may || !plod::may_end(path, pattern) { print("refused ", path, " for ", pattern); }
    }
    var s = router_for(path);
    if plod::narrowed(s, pattern) {
        taken.scopes++;
        if !may { print("refused ", path, " for the scope ", pattern); }
    }
    if has_param_scope(pattern) {
        var p = router_for(path);
        let seg, found = plod::narrowed_param(p, pattern);
        if found {
            taken.params++;
            if !may { print("refused ", path, " for the scope of a parameter ", pattern, ", ", seg); }
        }
    }
}

fn check_all(path: const u8[:], taken: Taken&) {
    for pattern in PATTERNS { check(path, pattern, taken); }
}

fn table(taken: Taken&) {
    let hex = "0123456789ABCDEF";
    for pattern in PATTERNS {
        for value in VALUES {
            var path: u8[>..] = [];
            var skip = false;
            var before: u8 = 0;
            for c in pattern {
                if c == '/' { skip = false; }
                if before == '/' && (c == ':' || c == '*') {
                    path.append(value);
                    skip = true;
                }
                if !skip { path.push(c); }
                before = c;
            }
            for tail in ["", "/", "x", "/x", "/members/1234567"] { check_all(str(path, tail), taken); }
            // Each byte escaped in turn, which matches where it's unreserved.
            for c, i in path {
                guard c != '/' && c != '%' else { continue; }
                var e = str(path[..i], "%");
                e.push(hex[c >> 4]);
                e.push(hex[c & 15]);
                e.append(path[i + 1..]);
                check(e, pattern, taken);
                check(str(e, "/x"), pattern, taken);
            }
        }
    }
}

// The n'th text of len bytes over the first 5 of ALPHABET, after a '/'.
fn short_text(n: i64, len: i64) -> u8[>..] {
    var s: u8[>..] = [];
    s.push('/');
    var rest = n;
    for i in len {
        s.push(ALPHABET[rest % 5]);
        rest = rest / 5;
    }
    return s;
}

// Every pattern and path of a '/' and up to 3 more bytes.
fn short(taken: Taken&) {
    let counts = [1, 5, 25, 125];
    for pattern_count, pattern_len in counts {
        for i in pattern_count {
            let pattern = short_text(i, pattern_len);
            for path_count, path_len in counts {
                for j in path_count { check(short_text(j, path_len), pattern, taken); }
            }
        }
    }
}

struct Random { x: u64 }

// A number below n: a linear congruential generator's high bits, the same
// ones in each run.
fn below(r: Random&, n: i64) -> i64 {
    r.x = r.x * 6364136223846793005 + 1442695040888963407;
    return (r.x >> 33) as! i64 % n;
}

// Patterns of 2 to 14 bytes, each with paths made from it, so that most of
// them match: a parameter becomes any bytes, and a literal stays, but for
// some that are escaped or changed.
fn random(taken: Taken&) {
    var r = Random { x: 1 };
    for i in 4000 {
        var pattern: u8[>..] = [];
        pattern.push('/');
        for j in 1 + below(r, 13) { pattern.push(ALPHABET[below(r, ALPHABET.len)]); }
        for j in 8 {
            var path: u8[>..] = [];
            var skip = false;
            var before: u8 = 0;
            for c in pattern {
                if c == '/' { skip = false; }
                if before == '/' && (c == ':' || c == '*') {
                    // Without a '/', which is ALPHABET's first.
                    for k in 1 + below(r, 10) { path.push(ALPHABET[1 + below(r, ALPHABET.len - 1)]); }
                    skip = true;
                }
                if !skip {
                    if c == 'a' && below(r, 6) == 0 {
                        path.append("%61");
                    } else if c != '/' && below(r, 24) == 0 {
                        path.push(ALPHABET[below(r, ALPHABET.len)]);
                    } else {
                        path.push(c);
                    }
                }
                before = c;
            }
            if below(r, 4) == 0 { path.append("/aa:*a61"); }
            check(path, pattern, taken);
        }
    }
}

// Routes whose parameter comes first, alone, in a scope, and as a scope's.
fn served(method: const u8[:], target: const u8[:]) -> u8[>..] {
    return answer(expect::request(method, target)) { cx =>
        plod::routes(cx) { cx =>
            plod::scope(cx, "/files") {
                plod::get(cx, "/*filepath") { plod::text(cx, 200, str("file ", plod::param(cx, "filepath"))); };
            };
            plod::scope(cx, "/people") {
                plod::scope_param(cx, "/:username") { name =>
                    plod::get(cx, "/profile") { plod::text(cx, 200, str("profile ", name)); };
                };
            };
            plod::get(cx, "/:id/avatar") { plod::text(cx, 200, str("avatar ", plod::param(cx, "id"))); };
            plod::put(cx, "/:id/avatar") { plod::text(cx, 200, "put"); };
        };
    };
}

fn requests() {
    for value in [":42", "*42", ":abcdefgh", "*abcdefgh", ":id", "a:b"] {
        let avatar = str("/", value, "/avatar");
        expect::same(expect::body_of(served("GET", avatar)), str("avatar ", value), avatar);
        expect::same(expect::body_of(served("PUT", avatar)), "put", avatar);
        let head = served("HEAD", avatar);
        expect::same(expect::status_of(head), "HTTP/1.1 200 OK", avatar);
        expect::same(expect::body_of(head), "", avatar);
        expect::same(served("DELETE", avatar),
                     str("HTTP/1.1 405 Method Not Allowed\r\nAllow: GET, HEAD, PUT\r\n",
                         "Content-Type: application/json\r\nContent-Length: 30\r\n\r\n",
                         "{\"error\":\"method_not_allowed\"}"), avatar);
        expect::same(served("OPTIONS", avatar), "HTTP/1.1 204 No Content\r\nAllow: GET, HEAD, PUT\r\n\r\n", avatar);

        let file = str("/files/", value);
        expect::same(expect::body_of(served("GET", file)), str("file ", value), file);
        let profile = str("/people/", value, "/profile");
        expect::same(expect::body_of(served("GET", profile)), str("profile ", value), profile);
        expect::same(served("OPTIONS", profile), "HTTP/1.1 204 No Content\r\nAllow: GET, HEAD\r\n\r\n", profile);
    }
}

fn main() {
    // Each part has matches of every kind, so that none checks nothing.
    var by_table = Taken { .. };
    table(by_table);
    assert(by_table.routes > 200 && by_table.scopes > 200 && by_table.params > 200);
    var by_length = Taken { .. };
    short(by_length);
    assert(by_length.routes > 100 && by_length.scopes > 100 && by_length.params > 100);
    var by_chance = Taken { .. };
    random(by_chance);
    assert(by_chance.routes > 1000 && by_chance.scopes > 1000 && by_chance.params > 1000);

    assert(!plod::may_match("/api/users/42", "/api/orgs/:org"));
    assert(!plod::may_match("/api/agent/me", "/api/user/me"));
    assert(!plod::may_end("/users/42/settings", "/users"));
    assert(!plod::may_end("/42", ""));
    requests();
    print("route precheck: ok");
}
