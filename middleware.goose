// Middleware: blocks around a group of routes, inlined into the handler
// (spike 04), and prefix scopes over http::router. One plod::route takes a
// request's failures: routes nested in routes keep each other out of line
// (docs/architecture.md, "Middleware and inlining"). So middleware that adds fields
// to every answer, timed and cors, goes outside the route and answers what
// it refuses itself, and checks that fail, as bearer, go inside it.
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@ebaf7e5746b363c35f2c405aa1518a08b13b5cef";

// Server-Timing as plod::timed writes it before its value, and the spaces it
// leaves for the value.
let TIMING = "Server-Timing: app;dur=";
let TIMING_WIDTH = 12;

// Writes ms into the Server-Timing placeholder of the response begun at mark
// in out's buffer, which follows its status line and the before bytes of
// common before timed's. Nothing for a response written without
// http::start, which has no placeholder there.
fn fill_timing(out: http::Reply, mark: i64, before: i64, ms: const u8[:]) {
    let eol = find(out.buf[mark..], "\r\n");
    guard eol >= 0 else { return; }
    let at = mark + eol + 2 + before + TIMING.len;
    guard at + TIMING_WIDTH <= out.buf.len && out.buf[at - TIMING.len..at] == TIMING else { return; }
    for c, i in ms[..min(ms.len, TIMING_WIDTH)] { out.buf[at + i] = c; }
}

// Cross-origin resource sharing (the Fetch standard's CORS protocol), for
// plod::cors. origins lists the origins allowed, separated by spaces, as
// "https://app.example https://admin.example", or is "*" for any, answered
// as "*" and never with credentials: a program that sends them lists its origins.
struct Cors {
    origins:     const u8[:],
    methods:     const u8[:] = "GET, HEAD, POST, PUT, PATCH, DELETE",
    headers:     const u8[:] = "Authorization, Content-Type",
    expose:      const u8[:] = "",
    max_age:     i64         = 600,
    credentials: bool        = false,
}

// Whether origin is one of list's, separated by spaces, or list is "*".
fn origin_in(list: const u8[:], origin: const u8[:]) -> bool {
    if list == "*" { return true; }
    var found = false;
    each_split(list, ' ') { if it.len > 0 && it == origin { found = true; } };
    return found;
}

// The Access-Control-Allow-Origin value for an allowed origin: "*" for any,
// which never goes with credentials, or the origin itself.
fn allow_origin(c: Cors, origin: const u8[:]) -> const u8[:] {
    if c.origins == "*" { return "*"; }
    return origin;
}

// Runs F for a request c allows, with the CORS fields in every answer F
// writes, errors included: they go in cx.out.common, which http::start
// writes after each status line, for as long as F runs. A request without
// Origin, same-origin or not from a browser, gets only Vary: Origin, so that
// a cache doesn't give its answer to one that needs the fields. An Origin c
// doesn't list gets 403 origin_not_allowed, with that Vary. A preflight, OPTIONS with
// Access-Control-Request-Method, gets 204 with c's methods, headers, and max
// age, without running F; the browser checks the request against them. A
// route F leaves to answer at a later call keeps the fields with its
// exchange, and serve adds them to that answer (keep_fields). Inside
// plod::routes, F runs in plod::scoped.
//
//   cx.cors(plod::Cors { origins: "https://app.example", .. }) { ... };
inline fn cors<S, A, R, F>(cx: Cx<S, A, R>&, c: Cors) {   // a reference: the block sees the caller's cx.out
    guard !finished(cx) else { return; }
    let origin, has_origin = http::field_of(cx.req, "origin");
    let common = cx.out.common;
    let at = cx.scratch.len;
    if has_origin {
        guard origin_in(c.origins, origin) else {
            cx.out.common = with_vary(cx.scratch, common);
            write_error(cx.out, cx.state, 403, "origin_not_allowed", "", -1, "");
            cx.out.common = common;
            finish(cx);
            return;
        }
        if cx.req.method == "OPTIONS" {
            let method, preflight = http::field_of(cx.req, "access-control-request-method");
            if preflight {
                answer_preflight(cx.out, c, origin);
                finish(cx);
                return;
            }
        }
        cx.out.common = with_cors(cx.scratch, common, c, origin);
    } else if cx.kind == http::REQUEST {   // a later call has no fields to read
        cx.out.common = with_vary(cx.scratch, common);
    }
    let mark = cx.out.buf.len;
    scoped(cx) { F(); };
    if cx.out.buf.len == mark { keep_fields(cx, at, at + cx.out.common.len); }
    cx.out.common = common;
}

// Keeps the fields the middleware around F adds, cx.out.common, which is
// cx.scratch[from..to], for the answer at a later call, when F left the
// request unanswered for one: a reply it waits for (plod::ask), or a body
// it reads in pieces. The innermost middleware keeps them first, with the
// outer ones' in them. Kept holds offsets, not the slice: the checker can't
// tell that the scratch outlives what cx.kept points to.
fn keep_fields(cx, from: i64, to: i64) {
    var k .= cx.kept;
    guard k && !k.taken && answers_later(cx) else { return; }
    k.from = from;
    k.to = to;
    k.taken = true;
}

// Whether the route waits to answer at a later call, at REQUEST. A body
// left to gather (plod::body) runs the route again, middleware and all,
// once it's whole.
fn answers_later(cx) -> bool {
    guard cx.kind == http::REQUEST else { return false; }
    var x .= cx.ex;
    guard x else { return false; }
    guard (x.mode & GATHERING) == 0 || !cx.more else { return false; }
    return cx.out.stream.waiting || (x.mode & RECEIVING) != 0;
}

// Appends ns as milliseconds with three decimals, as "0.042".
fn format_ms(out: u8[..32]&, ns: i64) {
    let us = ns / 1000;
    format(out, us / 1000, ".");
    let frac = us % 1000;
    if frac < 100 { out.push('0'); }
    if frac < 10 { out.push('0'); }
    format(out, frac);
}

fn answer_preflight(out: http::Reply, c: Cors, origin: const u8[:]) {
    http::start(out, 204);
    http::field(out, "Access-Control-Allow-Origin", allow_origin(c, origin));
    if c.credentials && c.origins != "*" { http::field(out, "Access-Control-Allow-Credentials", "true"); }
    http::field(out, "Access-Control-Allow-Methods", c.methods);
    if c.headers.len > 0 { http::field(out, "Access-Control-Allow-Headers", c.headers); }
    if c.max_age > 0 {
        var age: u8[..20] = [];
        format(age, c.max_age);
        http::field(out, "Access-Control-Max-Age", age);
    }
    http::field(out, "Vary", "Origin, Access-Control-Request-Method, Access-Control-Request-Headers");
    http::finish(out, http::NO_TYPE, "");
}

// common with Vary: Origin after it, onto scratch, which the result points
// into.
fn with_vary(scratch: u8[>..]&, common: const u8[:]) -> const u8[:] {
    let at = scratch.len;
    scratch.append(common);
    scratch.append("Vary: Origin\r\n");
    return scratch[at..];
}

// common with the CORS fields of an allowed origin after it, onto scratch,
// which the result points into.
fn with_cors(scratch: u8[>..]&, common: const u8[:], c: Cors, origin: const u8[:]) -> const u8[:] {
    let at = scratch.len;
    scratch.append(common);
    scratch.append("Access-Control-Allow-Origin: ");
    scratch.append(allow_origin(c, origin));
    scratch.append("\r\n");
    if c.credentials && c.origins != "*" { scratch.append("Access-Control-Allow-Credentials: true\r\n"); }
    if c.expose.len > 0 {
        scratch.append("Access-Control-Expose-Headers: ");
        scratch.append(c.expose);
        scratch.append("\r\n");
    }
    scratch.append("Vary: Origin\r\n");
    return scratch[at..];
}

// Runs F(token) with the request's bearer token (RFC 6750 §2.1), which the
// block checks. A request without one fails with 401 unauthenticated and
// WWW-Authenticate: Bearer. The block refuses a token with invalid_token.
// It goes inside plod::route, as any code that fails does.
inline fn bearer<F>(cx) {
    F(bearer_token(cx));
}

// The request's bearer token, or a failure, 401 unauthenticated with
// WWW-Authenticate: Bearer, as plod::bearer gives it. For a generated
// router's security_<scheme> function.
fn bearer_token(cx) -> const u8[:] {
    let token, found = http::bearer(cx.req);
    guard found else { fail_auth(cx, "unauthenticated", "Bearer"); }
    return token;
}

// Fails the enclosing route with 401 invalid_token and WWW-Authenticate:
// Bearer error="invalid_token", for a bearer token the program refuses.
fn invalid_token(cx) {
    fail_auth(cx, "invalid_token", "Bearer error=\"invalid_token\"");
}

// Runs F(user, password) with the request's Basic credentials (RFC 7617),
// decoded onto cx.scratch, which the block checks, comparing the password
// with hash::equal or a password hash. A request without them fails with
// 401 unauthenticated and WWW-Authenticate: Basic realm="<realm>",
// charset="UTF-8"; realm holds no quote or backslash. The block refuses
// them with cx.invalid_credentials(realm). It goes inside
// plod::route, as any code that fails does.
inline fn basic<F>(cx, realm: const u8[:]) {
    let user, password, found = http::basic_auth(cx.req, cx.scratch);
    guard found else { fail_auth(cx, "unauthenticated", basic_challenge(realm)); }
    F(user, password);
}

// Fails the enclosing route with 401 invalid_credentials and plod::basic's
// challenge, for Basic credentials the program refuses.
fn invalid_credentials(cx, realm: const u8[:]) {
    fail_auth(cx, "invalid_credentials", basic_challenge(realm));
}

fn basic_challenge(realm: const u8[:]) -> u8[>..] { str("Basic realm=\"", realm, "\", charset=\"UTF-8\"") }

// Runs F(key) with the value of the request's header field name, as
// "X-API-Key", which the block checks. A request without it fails with 401
// unauthenticated, without WWW-Authenticate, since an API key has no HTTP
// authentication scheme; the block refuses a key with
// cx.fail(401, "invalid_key"), or its own code. It goes inside
// plod::route.
inline fn api_key<F>(cx, name: const u8[:]) {
    let key, found = http::field_of(cx.req, name);
    guard found && key.len > 0 else { fail(cx, 401, "unauthenticated"); }
    F(key);
}

// Runs F(value) with the request's cookie name, a session's id or a token,
// which the block checks. A request without it fails with 401
// unauthenticated, without WWW-Authenticate, as plod::api_key does. It goes
// inside plod::route.
inline fn cookie_auth<F>(cx, name: const u8[:]) {
    let value, found = http::cookie_of(cx.req, name);
    guard found && value.len > 0 else { fail(cx, 401, "unauthenticated"); }
    F(value);
}

// Fails the enclosing route with 403 forbidden, detail "role: <role>",
// unless roles, the principal's, any array of strings, holds role.
fn require_role(cx, roles, role: const u8[:]) {
    guard !has_role(roles, role) else { return; }
    return [Failure { status: 403, at: -1, code: str("forbidden"), detail: str("role: ", role), challenge: "" }]
        from attempt;
}

// Fails the enclosing route with 403 forbidden, detail "role: <one> or
// <another>", unless roles holds one of wanted.
fn require_any_role(cx, roles, wanted: const u8[:][:]) {
    for w in wanted { if has_role(roles, w) { return; } }
    var detail: u8[>..] = [];
    detail.append("role: ");
    for w, i in wanted {
        if i > 0 { detail.append(" or "); }
        detail.append(w);
    }
    return [Failure { status: 403, at: -1, code: str("forbidden"), detail: str(detail), challenge: "" }]
        from attempt;
}

fn has_role(roles, role: const u8[:]) -> bool {
    for r in roles { if r == role { return true; } }
    return false;
}

// Runs F, with Server-Timing in its answer, the milliseconds F took, as
// "app;dur=0.042", and, when log is set, writes an access log line to
// standard error: method, target, status, the response's bytes, and the
// milliseconds, as "GET /v1/projects?page=2 200 87 0.042". A route F leaves
// to answer at a later call keeps the field and the start with its
// exchange, and serve fills in the field and writes the line for that
// answer, timed from the request (keep_fields); one that writes no answer
// gets neither. The field goes in cx.out.common, which
// http::start writes after the status line, with TIMING_WIDTH spaces for its
// value, and timed fills them in once F has answered, so that no byte of the
// answer moves. The spaces the value doesn't take are whitespace a field
// value may end in (RFC 9110 §5.5). At a later call, F runs as it is.
// Inside plod::routes, F runs in plod::scoped.
inline fn timed<S, A, R, F>(cx: Cx<S, A, R>&, log: bool = true) {   // a reference, as cors's
    guard !finished(cx) else { return; }
    let begun = clock_ns();
    let mark = cx.out.buf.len;
    let common = cx.out.common;
    let first = cx.kind == http::REQUEST;
    let at = cx.scratch.len;
    if first {
        cx.scratch.append(common);
        cx.scratch.append(TIMING);
        cx.scratch.append("            \r\n");
        cx.out.common = cx.scratch[at..];
    }
    scoped(cx) { F(); };
    guard first else { return; }
    if cx.out.buf.len == mark {
        keep_fields(cx, at, at + common.len + TIMING.len + TIMING_WIDTH + 2);
        var k .= cx.kept;
        if k && k.taken {
            k.timed = true;
            k.log = log;
            k.begun = begun;
        }
    }
    cx.out.common = common;
    guard cx.out.buf.len > mark else { return; }
    var ms: u8[..32] = [];
    format_ms(ms, clock_ns() - begun);
    fill_timing(cx.out, mark, common.len, ms);
    if log {
        write_stderr(str(cx.req.method, " ", cx.req.target, " ", cx.out.stream.status, " ", cx.out.buf.len - mark,
                         " ", ms, "\n"));
    }
}

// Whether the request is method on a path pattern matches, as http::on
// takes them, against the router of the plod::routes block around it, the
// only context that has one. A pattern that matches with another method adds
// the method to the router's Allow, which plod::routes answers with.
fn on<S, A>(cx: Cx<S, A, http::Router>&, method: const u8[:], pattern: const u8[:]) -> bool {
    guard http::on(cx.router, method, pattern) else { return false; }
    note_route(cx, pattern);
    return true;
}

// False when path can't match pattern, a route's or a scope's, because the
// bytes after their first '/' differ: a router tries every route before the
// one that matches, and most differ there, so that a route costs a compare
// inline rather than a call. An escape, a parameter, and a path or pattern
// of one byte are left to the full match. A parameter's value may begin with
// ':' or '*' too, so the pattern's first byte is checked for one before it's
// compared with the path's.
inline fn may_match(path: const u8[:], pattern: const u8[:]) -> bool {
    guard pattern.len >= 2 && path.len >= 2 else { return true; }
    guard pattern[1] != ':' && pattern[1] != '*' else { return true; }
    guard path[1] == pattern[1] else { return path[1] == '%'; }
    return pattern.len < 10 || path.len < 10 || same_word(path, pattern, 2);
}

// False when a route of pattern can't take path because path goes on after
// it: "/users" and a scope's "" for "/users/42/settings". It takes a path
// that may_match takes, and leaves a pattern of 10 bytes or more, one with a
// parameter, and an escape to the full match.
inline fn may_end(path: const u8[:], pattern: const u8[:]) -> bool {
    if pattern.len < 2 { return path.len == pattern.len; }
    return pattern.len >= 10 || path.len < 10 || has_param(pattern) || bytes_of(word_at(path, 1), '%') != 0;
}

// Whether pattern, of 2 to 9 bytes, has a ':' or a '*' in it. Without a loop,
// which C compilers don't fold over a literal.
inline fn has_param(pattern: const u8[:]) -> bool {
    return param_at(pattern, 1) || param_at(pattern, 2) || param_at(pattern, 3) || param_at(pattern, 4) ||
        param_at(pattern, 5) || param_at(pattern, 6) || param_at(pattern, 7) || param_at(pattern, 8);
}

inline fn param_at(pattern: const u8[:], i: i64) -> bool {
    return i < pattern.len && (pattern[i] == ':' || pattern[i] == '*');
}

// Whether the 8 bytes from at of path and of pattern may match: they are the
// same up to the pattern's first ':' or '*', where a parameter may begin, or
// path's hold a '%', which may begin an escape.
inline fn same_word(path: const u8[:], pattern: const u8[:], at: i64) -> bool {
    let have = word_at(path, at);
    let want = word_at(pattern, at);
    // The lowest bit of the first such byte, and so the bits of those before it.
    let params = (bytes_of(want, ':') | bytes_of(want, '*')) >> 7;
    let literal = (params - 1) & ~params;
    return ((have ^ want) & literal) == 0 || bytes_of(have, '%') != 0;
}

// The 8 bytes of s from at, little-endian, which C compilers load at once.
inline fn word_at(s: const u8[:], at: i64) -> u64 {
    let c = s[at..at + 8];
    return c[0] | (c[1] as u64) << 8 | (c[2] as u64) << 16 | (c[3] as u64) << 24 |
        (c[4] as u64) << 32 | (c[5] as u64) << 40 | (c[6] as u64) << 48 | (c[7] as u64) << 56;
}

// The high bit of each byte of w that is c. One after the first may be set
// for a byte that isn't.
inline fn bytes_of(w: u64, c: u8) -> u64 {
    let x = w ^ (c as u64) * 0x0101010101010101;
    return (x - 0x0101010101010101) & ~x & 0x8080808080808080;
}

// Runs F when the request is method on pattern, and marks the request
// taken first, so that the routes and scopes after it don't match. F returns
// as any block does, so middleware around it works after it. The mark,
// may_match, and may_end are checked here before http::on, so that a route
// after the one that took the request, or one they rule out, costs a few
// branches rather than a call. F runs before the body is read, so it's the
// route for one that reads its body in pieces (plod::body_in_pieces) or
// answers before its body, such as with a 401, and for any method the forms
// below don't name; a body left to gather by its plod::body runs F again
// once it's whole.
//
//   cx.route_before_body("POST", "/uploads") { upload(cx); };
inline fn route_before_body<S, A, F>(cx: Cx<S, A, http::Router>&, method: const u8[:], pattern: const u8[:]) {
    // Not plod::on, whose note would need a stack frame at each route tried.
    if !cx.router.bad && may_match(cx.router.path, pattern) && may_end(cx.router.path, pattern) &&
        http::on(cx.router, method, pattern) {
        note_route(cx, pattern);
        taken(cx);
        F();
        finish(cx);
    }
}

// The route for a method on pattern, inside plod::routes. get takes HEAD too.
// post, put, and patch run their block once, with the body whole: one
// longer than goose-http's read buffer leaves the route before the block,
// which runs at the handler's next call (gather_body). When limit is given,
// it holds while the body is gathered: a Content-Length over limit fails
// with 413 before the body is sent, and a chunked body once it passes limit.
// Without it, the route's own limit, plod::body's or plod::json_body's, is
// checked once the body is whole.
//
//   cx.get("/projects/:id") { project(cx, cx.param_int("id")); };
inline fn get<S, A, F>(cx: Cx<S, A, http::Router>&, pattern: const u8[:]) {
    route_before_body(cx, "GET", pattern) { F(); };
}
inline fn post<S, A, F>(cx: Cx<S, A, http::Router>&, pattern: const u8[:], limit: i64 = ANY_LIMIT) {
    route_before_body(cx, "POST", pattern) { gather_body(cx, limit); F(); };
}
inline fn put<S, A, F>(cx: Cx<S, A, http::Router>&, pattern: const u8[:], limit: i64 = ANY_LIMIT) {
    route_before_body(cx, "PUT", pattern) { gather_body(cx, limit); F(); };
}
inline fn patch<S, A, F>(cx: Cx<S, A, http::Router>&, pattern: const u8[:], limit: i64 = ANY_LIMIT) {
    route_before_body(cx, "PATCH", pattern) { gather_body(cx, limit); F(); };
}
inline fn delete<S, A, F>(cx: Cx<S, A, http::Router>&, pattern: const u8[:]) {
    route_before_body(cx, "DELETE", pattern) { F(); };
}

// Runs F when the path left to match starts with prefix, as narrowed below
// takes it, against the router of the plod::routes block around it, so that
// plod::get and its kin in F match the rest. Then it answers as plod::routes
// does when F left the request unanswered, and takes it: the scope owns the
// paths under prefix, and the routes after it don't match.
//
//   cx.routes() { cx =>
//       cx.get("/health") { ... };
//       cx.scope("/v1") {
//           cx.get("/projects") { ... };
//       };
//   };
inline fn scope<S, A, F>(cx: Cx<S, A, http::Router>&, prefix: const u8[:]) {
    if !cx.router.bad && may_match(cx.router.path, prefix) && narrowed(cx.router, prefix) {
        note_scope(cx, prefix);
        let mark = cx.out.buf.len;
        F();
        // Unmarked, no route in F matched, and the path is routable: narrowed took it.
        if !cx.router.bad && unanswered(cx, mark) { otherwise(cx); }
        finish(cx);
    }
}

// plod::scope for a prefix that ends in one path parameter, such as
// "/organizations/:org": literal segments, then one ":name", last. F gets the
// parameter's segment, still encoded, for plod::path_str and plod::path_int;
// it isn't plod::param, which goose-http's match clears for the route in F.
// The segment must be non-empty. A scope in F with another parameter nests.
// Otherwise it runs and answers as plod::scope does. A pattern with no
// parameter, or an empty name, aborts at the first request that reaches it;
// the name runs to the pattern's end, so text after a parameter is its name.
//
//   cx.scope_param("/organizations/:org") { org =>
//       cx.get("/entries") { list(cx, cx.path_int(org, "org")); };
//   };
inline fn scope_param<S, A, F>(cx: Cx<S, A, http::Router>&, pattern: const u8[:]) {
    if !cx.router.bad && may_match(cx.router.path, pattern) {
        let seg, found = narrowed_param(cx.router, pattern);
        if found {
            note_scope(cx, pattern);
            let mark = cx.out.buf.len;
            F(seg);
            if !cx.router.bad && unanswered(cx, mark) { otherwise(cx); }
            finish(cx);
        }
    }
}

// narrowed for scope_param's pattern: whether r's path starts with the
// pattern's literal segments and a non-empty segment, which it returns with
// r's path becoming what follows it. r's path is unchanged when it doesn't.
// One walk over pattern and path together, as narrowed's, which checks only
// what it meets on the way: gcc doesn't fold a loop over a literal pattern,
// so any other check of its shape would run on every request.
fn narrowed_param(r: http::Router&, pattern: const u8[:]) -> const u8[:], bool {
    let path = r.path;
    var p = 0;
    var q = 0;
    while p < pattern.len {
        guard q < path.len && pattern[p] == '/' && path[q] == '/' else { return "", false; }
        p++;
        q++;
        var qe = q;
        while qe < path.len && path[qe] != '/' { qe++; }
        if p < pattern.len && pattern[p] == ':' {
            assert(pattern.len - p > 1);
            guard qe > q else { return "", false; }
            r.path = path[qe..];
            return path[q..qe], true;
        }
        var pe = p;
        while pe < pattern.len && pattern[pe] != '/' { pe++; }
        guard http::same_segment(pattern[p..pe], path[q..qe]) else { return "", false; }
        p = pe;
        q = qe;
    }
    assert(false);   // a pattern without a parameter
    return "", false;
}

// Whether r's path starts with prefix, one or more literal segments such as
// "/v1" or "/api/v1", ending at a segment's end, as http::on compares
// segments. If it does, r's path becomes the rest, which the routes inside
// the scope match: "/projects" for "/v1/projects", "" for "/v1" itself. A
// route that doesn't match there still adds its method to r's Allow, so
// plod::otherwise answers 404, 405, and OPTIONS across scopes. The caller
// checks r.bad first, inline, so that a scope after a route that took the
// request costs a branch rather than a call.
fn narrowed(r: http::Router&, prefix: const u8[:]) -> bool {
    let path = r.path;
    var p = 0;
    var q = 0;
    while p < prefix.len {
        guard q < path.len && prefix[p] == '/' && path[q] == '/' else { return false; }
        p++;
        q++;
        var pe = p;
        while pe < prefix.len && prefix[pe] != '/' { pe++; }
        var qe = q;
        while qe < path.len && path[qe] != '/' { qe++; }
        guard http::same_segment(prefix[p..pe], path[q..qe]) else { return false; }
        p = pe;
        q = qe;
    }
    r.path = path[q..];
    return true;
}
