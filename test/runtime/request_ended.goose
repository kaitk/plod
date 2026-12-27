// plod::serve and plod::serve_epoll in their forms with ended, on loopback
// ports: what ended gets of each request, whether its route answered,
// waited, streamed, failed, or wasn't there, Plod answered for it, or its
// client left, over HTTP/1.1 and over h2. Each line is the method, the
// route's pattern, its scope's, the status, and whether the answer was streamed or cut; its
// bytes are checked against those the client got, and its route's number
// against the pattern's. Windows lacks serve_epoll and a second listener, so
// serve_epoll's lines are asserted to be serve's and h2's to be HTTP/1.1's
// rather than printed, and the golden file is the same everywhere.
import std;
import os;
import http from "github.com/kaitk/goose-http@08dc25822a9d268920d6f2a0be798803655bbc09";
import http.hpack;
import http.h2frame;
import http.shared;
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "../../";
import plod.websocket;

enum Jobs { Quick, Slow }

enum Use { None, Asked, Refused, Ticking, Socket, File, Shared }

struct St {
    use:  Use             = Use.None,
    user: i64             = 0,
    runs: i64             = 0,
    ws:   http::WebSocket = http::WebSocket { .. },
    file: http::FileBody  = http::FileBody { .. },
}

// ids holds the route that each number came with, a line each.
struct App { lane: plod::Lane<Jobs>, log: u8[>..]&, ids: u8[>..]&, blob: http::Shared }

// A file longer than one call sends, a blob's bytes, and patterns past the
// index's first 32.
const FILE = "request_ended.txt";
const FILE_BYTES: i64 = 300000;
const BLOB:       i64 = 40000;
const MANY:       i64 = 150;

struct Answer { n: i64 }

let MANY_ROUTES = many_routes();

fn many_routes() -> u8[..8][..MANY] {
    var all: u8[..8][..MANY] = [];
    for i in MANY {
        var p: u8[..8] = "";
        format(p, "/r", i);
        all.push(p);
    }
    return all;
}

fn run(u: Jobs.Quick, a) { a.reply_value(Answer { n: 1 }); }

// Slower than its route waits.
fn run(u: Jobs.Slow, a) {
    sleep_ms(300);
    a.reply_value(Answer { n: 2 });
}

thread_fn lane(box: http::Box, jobs: plod::Jobs<Jobs>) {
    plod::lane(box, jobs) { u, a => run(u, a); };
}

fn handle(cx) {
    cx.state.user = 7;
    cx.state.runs++;
    // Refused outside every scope once the body is gathered.
    if cx.state.runs > 1 && cx.req.target == "/again/deep/outside" { plod::text(cx, 403, "again"); return; }
    plod::routes(cx) { cx =>
        plod::get(cx, "/log") { plod::text(cx, 200, cx.app.log); };
        plod::scope(cx, "/v1") {
            plod::get(cx, "/items/:id") { plod::text(cx, 200, plod::param(cx, "id")); };
            plod::post(cx, "/items") { plod::text(cx, 201, plod::body(cx, 100000)); };
            plod::scope_param(cx, "/orgs/:org") { org =>
                plod::get(cx, "/quick") { plod::ask(cx, cx.app.lane, Jobs.Quick {}, Use.Asked); };
                plod::get(cx, "/slow") { plod::ask(cx, cx.app.lane, Jobs.Slow {}, Use.Asked, 50); };
            };
        };
        // The same patterns in another scope, and scopes in scopes.
        plod::scope(cx, "/v2") {
            plod::get(cx, "/items/:id") { plod::text(cx, 200, "two"); };
            plod::scope(cx, "/v1") {
                plod::get(cx, "/items/:id") { plod::text(cx, 200, "nested"); };
                plod::post(cx, "/items") { plod::text(cx, 201, plod::body(cx, 100000)); };
            };
            if plod::on(cx, "GET", "/tested") { plod::text(cx, 200, "tested"); }
            if plod::on(cx, "GET", "/left") { cx.state.user = 7; }
        };
        plod::scope(cx, "/guarded") { guarded(cx); };
        // It would match too, but the scope before it took the request.
        plod::scope(cx, "/guarded/orgs") { plod::get(cx, "/3/x") { plod::text(cx, 200, "a sibling"); }; };
        plod::scope(cx, "/again") { again(cx); };
        // What a generated router's operation does.
        plod::scope(cx, "/made") {
            plod::note_operation(cx, "/made/{id}");
            plod::text(cx, 200, "made");
        };
        // Tested by the program: one it answers, and one it leaves to a 404 or
        // to a route after it.
        if plod::on(cx, "GET", "/tested") { plod::text(cx, 200, "tested"); }
        if plod::on(cx, "GET", "/left/:what") { cx.state.user = 7; }
        plod::get(cx, "/left/taken") { plod::text(cx, 200, "taken"); };
        plod::get(cx, "/ws") { plod::ws_upgrade(cx, cx.state.ws, Use.Socket); };
        plod::get(cx, "/file") { plod::file(cx, FILE, cx.state.file, Use.File); };
        plod::get(cx, "/shared") { plod::upgrade(cx, "raw", Use.Shared); };
        plod::scope(cx, "/many") {
            for &p in MANY_ROUTES { plod::get(cx, p[..]) { plod::text(cx, 200, "one of many"); }; }
        };
        plod::get(cx, "/fails") { plod::fail(cx, 409, "conflict"); };
        plod::get(cx, "/cut") {
            plod::begin(cx, 200, "text/plain", -1, Use.None);
            plod::send(cx, "some");
            plod::fail(cx, 500, "midway");
        };
        plod::get(cx, "/ticks") { plod::begin(cx, 200, "text/plain", -1, Use.Ticking, 100); };
        plod::get(cx, "/waits") { plod::begin(cx, 200, "text/plain", -1, Use.Ticking, 60000); };
    };
}

// A scope whose middleware refuses some requests before any route, at once or
// after a wait, and one in it whose middleware does too.
fn guarded(cx) {
    if ends_with(cx.req.target, "?as=nobody") { plod::fail(cx, 401, "nobody"); }
    if ends_with(cx.req.target, "?as=many") { plod::ask(cx, cx.app.lane, Jobs.Quick {}, Use.Refused); return; }
    plod::scope_param(cx, "/orgs/:org") { org => member(cx, org); };
}

fn member(cx, org: const u8[:]) {
    if org == "9" { plod::fail(cx, 403, "not_a_member"); }
    plod::get(cx, "/x") { plod::text(cx, 200, "x"); };
    plod::get(cx, "/fails") { plod::fail(cx, 409, "conflict"); };
}

// Refuses the run after the body is gathered, whose first run went deeper.
fn again(cx) {
    if cx.state.runs > 1 { plod::fail(cx, 403, "again"); }
    plod::scope(cx, "/deep") {
        plod::post(cx, "/inside") { plod::text(cx, 201, plod::body(cx, 100000)); };
        plod::post(cx, "/outside") { plod::text(cx, 201, plod::body(cx, 100000)); };
    };
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

fn resume(u: Use.Asked, cx) {
    let a = plod::answer<Answer>(cx);
    plod::text(cx, 200, str("n ", a.n));
}

fn resume(u: Use.Refused, cx) { plod::fail(cx, 429, "too_many"); }

fn resume(u: Use.Ticking, cx) {
    guard cx.kind != http::CLOSED else { return; }
    plod::send(cx, "tick");
    plod::end(cx);
}

fn resume(u: Use.Socket, cx) {
    plod::ws_read(cx, cx.state.ws) { op, data => http::ws_send(cx.out, op, data); };
}

fn resume(u: Use.File, cx) { plod::send_file(cx, cx.state.file); }

fn resume(u: Use.Shared, cx) {
    guard cx.kind == http::BODY else { return; }
    assert(http::send_shared(cx.out, cx.app.blob, 0, BLOB));
    plod::end(cx);
}

fn mail(app: App&, tag: i32, data: const u8[:]) {}

fn ended(app: App&, st: const St&, e: const plod::Ended&) {
    assert(st.user == 7);
    // 0 where the clock is coarser than the route, as macOS's.
    assert(e.ns >= 0);
    // A route has one number, and a number one route.
    assert((e.route_id == 0) == (e.route.len == 0));
    if e.route_id != 0 {
        let line = str("\n", e.route_id, " ", e.route, "\n");
        let number = str("\n", e.route_id, " ");
        let route = str(" ", e.route, "\n");
        let known = find(app.ids, line) >= 0;
        assert(known || (find(app.ids, number) < 0 && find(app.ids, route) < 0));
        if !known { app.ids.append(line); }
    }
    guard e.route != "/log" else { return; }
    format(app.log, e.method, " ", if e.route.len > 0 { e.route } else { "-" },
           if e.scope.len > 0 { " in " } else { "" }, e.scope, " ", e.status,
           if e.streamed { " streamed" } else { "" }, if e.cut { " cut" } else { "" }, " ", e.sent, "\n");
}

// A worker's blob, which lasts as long as the process.
fn blob() -> http::Shared {
    var bytes: u8[>..] = [];
    bytes.resize(BLOB, 'b');
    let b, err = http::shared_put(bytes, 1);
    assert(err == 0);
    return b;
}

thread_fn ring_worker(cfg: http::Config, to: plod::Lane<Jobs>) {
    var log: u8[>..] = [];
    var ids: u8[>..] = [];
    var app = App { lane: to, log: log, ids: ids, blob: blob() };
    let e = plod::serve(cfg, app, St { .. }, handle, resume, mail, ended);
    if e.code != 0 { http::report(e); }
}

thread_fn epoll_worker(cfg: http::Config, to: plod::Lane<Jobs>) {
    var log: u8[>..] = [];
    var ids: u8[>..] = [];
    var app = App { lane: to, log: log, ids: ids, blob: blob() };
    let e = plod::serve_epoll(cfg, app, St { .. }, handle, resume, mail, ended);
    if e.code != 0 { http::report(e); }
}

// Each port's h2c listener is on the next, except on Windows, where a ring
// takes one listener.
const RING_PORT:  i32 = 18075;
const EPOLL_PORT: i32 = 18077;

fn on_windows() -> bool {
    var os: u8[>..] = [];
    return env("OS", os) && os == "Windows_NT";
}

fn config(port: i32) -> http::Config {
    var cfg = http::Config { address: "127.0.0.1", port: port, workers: 1, mail_slots: 8, max_waiting: 8,
                             max_body: 100000, .. };
    if !on_windows() { cfg.listeners.push(http::Listener { port: port + 1, h2c: true }); }
    return cfg;
}

fn dial(port: i32) -> http::Socket {
    for i in 500 {
        let s, e = http::connect("127.0.0.1", port, 1000);
        if e.code == 0 { return s; }
        sleep_ms(10);
    }
    assert(false);
    return http::Socket { .. };
}

// What the server sends for text on a connection of its own, until it closes.
fn fetch(port: i32, text: const u8[:]) -> u8[>..] {
    var s = dial(port);
    assert(http::send_all(s, text, 5000).code == 0);
    var got: u8[>..]  = [];
    var buf: u8[4096] = [0; 4096];
    loop {
        let n = http::recv(s, buf, 5000);
        if n <= 0 { break; }
        got.append(buf[..n]);
    }
    http::hangup(s);
    return got;
}

fn request(method: const u8[:], path: const u8[:], fields: const u8[:] = "Content-Length: 0\r\n") -> u8[>..] {
    return str(method, " ", path, " HTTP/1.1\r\nHost: x\r\nConnection: close\r\n", fields, "\r\n");
}

// The line that ended wrote after the first seen bytes of its log, once it
// has, without its end.
fn line_after(port: i32, seen: i64) -> u8[>..] {
    for i in 300 {
        let got = fetch(port, request("GET", "/log"));
        let at = find(got, "\r\n\r\n");
        assert(at >= 0);
        let log = got[at + 4..];
        if log.len > seen {
            let line = log[seen..];
            // One line for the request, and no more.
            assert(find(line, "\n") == line.len - 1);
            return str(line[..line.len - 1]);
        }
        sleep_ms(10);
    }
    assert(false);
    return "";
}

// line without its last field, the bytes sent, and that.
fn split_sent(line: const u8[:]) -> const u8[:], i64 {
    var at = line.len;
    while line[at - 1] != ' ' { at--; }
    let n, ok = parse_int(line[at..]);
    assert(ok);
    return line[..at - 1], n;
}

// The h2 frames of a GET of path on stream 1.
fn h2_get(path: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(http::H2_PREFACE);
    http::h2_write_settings(out, http::H2Settings { .. });
    var enc = http::hpack_table();
    var fb: u8[>..] = [];
    http::hpack_encode(enc, fb, ":method", "GET");
    http::hpack_encode(enc, fb, ":scheme", "http");
    http::hpack_encode(enc, fb, ":path", path);
    http::hpack_encode(enc, fb, ":authority", "localhost");
    http::h2_write_headers(out, 1, fb, true);
    return out;
}

// Every line that the server at port gives for the requests here.
fn lines(port: i32) -> u8[>..] {
    var all:  u8[>..] = [];
    var seen: i64     = 0;

    // Adds the line of the request just sent, whose client got bytes of its
    // answer, or -1 where it didn't count them.
    fn ended_with(bytes: i64) {
        let line = line_after(port, seen);
        seen += line.len + 1;
        let what, sent = split_sent(line);
        if bytes >= 0 && sent != bytes {
            print(line, ", and the client got ", bytes);
            assert(false);
        }
        all.append(what);
        all.append("\n");
    }

    // Sends text, whose client gets all of its answer.
    fn whole(text: const u8[:]) {
        let got = fetch(port, text);
        ended_with(got.len);
    }

    // Sends text, and leaves.
    fn left(text: const u8[:]) {
        var s = dial(port);
        assert(http::send_all(s, text, 5000).code == 0);
        sleep_ms(100);
        http::hangup(s);
        ended_with(-1);
    }

    // The body comes in pieces, and is gathered.
    var body: u8[>..] = [];
    body.resize(50000, 'x');
    whole(request("GET", "/v1/items/42?q=1"));
    whole(request("HEAD", "/v1/items/42"));
    whole(str(request("POST", "/v1/items", "Content-Length: 50000\r\n"), body));
    for path in ["/v1/orgs/3/quick", "/v1/orgs/3/slow", "/fails", "/v1/none"] { whole(request("GET", path)); }
    whole(request("DELETE", "/v1/items/42"));
    whole(request("BREW", "/v1/items/42"));
    for path in ["/v2/items/42", "/v2/v1/items/42", "/v2/v1/none", "/tested", "/left/none", "/left/taken", "/ticks",
                 "/cut", "/file"] {
        whole(request("GET", path));
    }

    for path in ["/guarded/orgs/3/x", "/guarded/orgs/3/x?as=nobody", "/guarded/orgs/3/x?as=many", "/guarded/orgs/9/x",
                 "/guarded/orgs/3/none", "/guarded/orgs/3/fails", "/guarded/none", "/v2/tested", "/v2/left",
                 "/made/42"] {
        whole(request("GET", path));
    }
    whole(request("DELETE", "/guarded/orgs/3/x"));
    for path in ["/v2/v1/items", "/again/deep/inside", "/again/deep/outside"] {
        whole(str(request("POST", path, "Content-Length: 50000\r\n"), body));
    }

    // goose-http refuses a chunk past max_body in the route's place, whose
    // answer isn't among the bytes sent.
    fetch(port, str(request("POST", "/v1/items", "Transfer-Encoding: chunked\r\n"), "40000\r\n", body[..20000]));
    ended_with(0);

    // A WebSocket, which echoes a message and closes with its client.
    var ws = dial(port);
    let upgrade = str("GET /ws HTTP/1.1\r\nHost: x\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n",
                      "Sec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n");
    // "hi", masked with zeros.
    assert(http::send_all(ws, str(upgrade, "\x81\x82\x00\x00\x00\x00hi"), 5000).code == 0);
    var head:  u8[4096] = [0; 4096];
    var bytes: i64      = 0;
    while bytes < 2 || head[bytes - 2] != 'h' || head[bytes - 1] != 'i' {
        let n = http::recv(ws, head[bytes..], 5000);
        assert(n > 0);
        bytes += n;
    }
    http::hangup(ws);
    ended_with(bytes);

    // An upgraded connection, sent a blob that the loop sends in its place.
    let blob = fetch(port, "GET /shared HTTP/1.1\r\nHost: x\r\nConnection: Upgrade\r\nUpgrade: raw\r\n\r\ngo");
    assert(blob.len > BLOB);
    ended_with(blob.len);

    // A client that leaves a stream, and one that leaves its body.
    left(request("GET", "/waits"));
    left(str(request("POST", "/v1/items", "Content-Length: 50000\r\n"), body[..20000]));

    // Over h2, what the same requests gave above.
    if !on_windows() {
        let paths = ["/v1/items/42", "/v1/orgs/3/slow", "/cut"];
        let wants = ["GET /v1/items/:id in /v1 200", "GET /v1/orgs/:org/slow in /v1/orgs/:org 504", "GET /cut 200 cut"];
        for i in paths.len {
            var s = dial(port + 1);
            assert(http::send_all(s, h2_get(paths[i]), 5000).code == 0);
            let line = line_after(port, seen);
            seen += line.len + 1;
            let what, sent = split_sent(line);
            assert(what == wants[i]);
            http::hangup(s);
        }
    }

    // More patterns than the index first has room for, each asked for as it is
    // added and again once all are.
    for i in 2 * MANY {
        fetch(port, request("GET", str("/many/r", i % MANY)));
        let line = line_after(port, seen);
        seen += line.len + 1;
        assert(starts_with(line, str("GET /many/r", i % MANY, " in /many 200 ")));
    }
    whole(request("GET", "/v1/items/42"));
    return all;
}

fn main() {
    var bytes: u8[>..] = [];
    bytes.resize(FILE_BYTES, 'f');
    assert(write_file(FILE, bytes));
    let to = plod::lane_open<Jobs>(http::LaneConfig { slots: 8, .. }, lane);
    let ring = thread_spawn(ring_worker, config(RING_PORT), to);
    let got = lines(RING_PORT);
    print(got);
    if on_windows() {
        http::stop();
    } else {
        let epoll = thread_spawn(epoll_worker, config(EPOLL_PORT), to);
        assert(lines(EPOLL_PORT) == got);
        http::stop();
        thread_wait(epoll);
    }
    thread_wait(ring);
    plod::lane_stop(to);
}
