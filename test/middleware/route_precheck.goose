// The checks a route and a scope make inline before the full match: they
// never refuse a path that http::on or a scope takes, with escapes at each
// place, parameters, wildcards, and lengths around their 8-byte words, and
// they do refuse the ones they are for.
import std;
import http from "github.com/kaitk/goose-http@v0.8.28";
import plod from "../../";

let PATTERNS = ["", "/", "/a", "/ab", "/users", "/users/", "/users/:id", "/users/me", "/u/:id", "/:id", "/:id/x",
                "/*rest", "/f/*rest", "/files/*rest", "/files/a/*rest", "/projects", "/project", "/projects/",
                "/projects/:id", "/projects/:id/members", "/projectsx", "/projects/a", "/api/orgs", "/api/orgs/:org",
                "/api/a:b/c", "/api/agent/x", "/api/agent/conversations", "/a%20b/cdefgh", "/ab%2Fcdefgh"];

fn takes(path: const u8[:], pattern: const u8[:]) -> bool {
    var req = http::Request { method: "GET", target: path, .. };
    var r = http::router(req);
    return http::on(r, "GET", pattern);
}

fn takes_scope(path: const u8[:], prefix: const u8[:]) -> bool {
    var req = http::Request { method: "GET", target: path, .. };
    var r = http::router(req);
    return plod::narrowed(r, prefix);
}

// How many of PATTERNS take path, each with the checks' leave.
fn check(path: const u8[:]) -> i64 {
    var taken = 0;
    for pattern in PATTERNS {
        if takes(path, pattern) {
            taken++;
            if !plod::may_match(path, pattern) || !plod::may_end(path, pattern) {
                print("refused ", path, " for ", pattern);
            }
        }
        if find(pattern, ":") < 0 && find(pattern, "*") < 0 && takes_scope(path, pattern) {
            if !plod::may_match(path, pattern) { print("refused ", path, " for the scope ", pattern); }
        }
    }
    return taken;
}

fn main() {
    let hex = "0123456789ABCDEF";
    var taken = 0;
    for p in PATTERNS {
        // The pattern with a value for its parameter, or as it is.
        var path: u8[>..] = [];
        var skip = false;
        for c in p {
            if c == '/' { skip = false; }
            if c == ':' || c == '*' {
                path.append("42");
                skip = true;
            }
            if !skip { path.push(c); }
        }
        for tail in ["", "/", "x", "/x", "/members/1234567"] { taken += check(str(path, tail)); }
        // Each byte escaped in turn, which matches where it's unreserved.
        for c, i in path {
            guard c != '/' && c != '%' else { continue; }
            var e = str(path[..i], "%");
            e.push(hex[c >> 4]);
            e.push(hex[c & 15]);
            e.append(path[i + 1..]);
            taken += check(e);
            taken += check(str(e, "/x"));
        }
    }
    assert(taken > 200);
    assert(!plod::may_match("/api/users/42", "/api/orgs/:org"));
    assert(!plod::may_match("/api/agent/me", "/api/user/me"));
    assert(!plod::may_end("/users/42/settings", "/users"));
    assert(!plod::may_end("/42", ""));
    print("route precheck: ok");
}
