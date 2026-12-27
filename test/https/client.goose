// What the tests of plod.https share: a program's certificate in files, the
// site's app, and clients of 127.0.0.1 over HTTP/1.1, HTTP/2, and HTTP/3.
import std;
import os;
import http;
import tls;
import plod;
import expect;
import http.hpack;
import http.h2frame;
import .h3client;

extern fn make_private_c(path: const u8[:], directory: bool) -> bool = "ga_private";

// The first of n ports in a row that nothing listens on, below the ephemeral
// ports.
fn ports(n: i32) -> i32 {
    let a, ok = http::address("127.0.0.1");
    assert(ok);
    for tries in 1000 {
        let p = 20000 + (random_seed() % 9000) as i32;
        var free = true;
        for i in n {
            let fd = http::net_listen(a.ip, p + i, 1, 0);
            if fd < 0 {
                free = false;
                break;
            }
            http::net_close(fd);
        }
        if free { return p; }
    }
    assert(false);
    return 0;
}

// A new certificate for names, days long, in files name.crt and name.key,
// which only their owner can read. Returns the certificate.
fn write_pair(name: const u8[:], names: const u8[:][:], days: i64 = 1) -> u8[>..] {
    var chain: u8[>..] = [];
    var key:   u8[>..] = [];
    let failed = tls::run() {
        let k = tls::key_generate(tls::P256);
        chain = tls::self_signed(k, names, days);
        key = tls::key_pem(k);
        tls::free(k);
    };
    assert(failed.len == 0);
    assert(write_file(str(name, ".crt"), chain) && write_file(str(name, ".key"), key));
    assert(make_private_c(str(name, ".key"), false));
    return chain;
}

// The app: a route that answers at once, one whose body is read, one that
// asks a lane, a stream of events with pauses between them, and one that
// fails.
enum Job { Double { n: i64 } }
enum Use { None, Doubled, Tick }
struct St { use: Use = Use.None, left: i32 = 0 }
struct App { lane: plod::Lane<Job> }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/") { cx.text(200, "hello"); };
        cx.post("/echo") { cx.text(200, cx.body); };
        cx.get("/double/:n") { cx.ask(cx.app.lane, Job.Double { n: cx.param_int("n") }, Use.Doubled); };
        cx.get("/events") {
            cx.state.left = 2;
            plod::sse_begin(cx, Use.Tick, 20);
        };
        cx.get("/error") { cx.fail(503, "not_now"); };
    };
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }

fn resume(u: Use.Doubled, cx) { cx.text(200, cx.reply); }

fn resume(u: Use.Tick, cx) {
    guard cx.kind == http::TIMEOUT else { return; }
    plod::sse_data(cx, str("left ", cx.state.left));
    cx.state.left--;
    if cx.state.left > 0 { cx.pause(20); } else { plod::end(cx); }
}

fn mail(app: App&, tag: i32, data: const u8[:]) {}

fn run(u: Job.Double, a) {
    sleep_ms(20);
    plod::reply(a, str(2 * u.n));
}

thread_fn doubler(box: http::Box, jobs: plod::Jobs<Job>) { plod::lane(box, jobs) { u, a => run(u, a); }; }

thread_fn worker(cfg: http::Config, app: App, site: plod::Serving) {
    var a = app;
    http::exit_on_error(plod::serve(cfg, a, St { .. }, site, handle, resume, mail));
}

// The clients.

fn dial(port: i64, host: const u8[:] = "127.0.0.1") -> http::Socket {
    for i in 1000 {
        let s, e = http::connect(host, port, 1000);
        if e.code == 0 { return s; }
        sleep_ms(10);
    }
    abort("no connection");
}

// Whether anything listens on port.
fn listens(port: i64) -> bool {
    var s, e = http::connect("127.0.0.1", port, 1000);
    if e.code == 0 { http::hangup(s); }
    return e.code == 0;
}

// What the server on port answers text with, until it closes.
fn plain(port: i64, text: const u8[:], host: const u8[:] = "127.0.0.1") -> u8[>..] {
    var s = dial(port, host);
    assert(http::send_all(s, text, 5000).code == 0);
    var got: u8[>..]   = [];
    var buf: u8[16384] = [0; 16384];
    loop {
        let n = http::recv(s, buf, 10000);
        guard n > 0 else { break; }
        got.append(buf[..n]);
    }
    http::hangup(s);
    return got;
}

fn flush(s: http::Socket, c: tls::Conn) {
    var out: u8[>..] = [];
    tls::seal(c, "", out);
    if out.len > 0 { assert(http::send_all(s, out, 5000).code == 0); }
}

// A connection past its handshake with the server on port, for the
// certificate of name. An address as the name sends none.
struct Tls { s: http::Socket, c: tls::Conn }

// The connection, and why its handshake failed, or "".
fn secure(ctx: tls::Context, port: i64, name: const u8[:], host: const u8[:] = "127.0.0.1") -> Tls, u8[>..] {
    var t = Tls { s: dial(port, host), c: tls::connect(ctx, name) };
    var wire: u8[16384] = [0; 16384];
    loop {
        let r = tls::handshake(t.c);
        let why = if r == tls::FAILED { tls::error_text() } else { str("") };
        flush(t.s, t.c);
        if r == 0 { return t, []; }
        guard r == tls::WANT_INPUT else { hangup(t); return t, why; }
        let n = http::recv(t.s, wire, 10000);
        guard n > 0 else { hangup(t); return t, str("closed"); }
        tls::feed(t.c, wire[..n]);
    }
}

fn hangup(t: Tls&) {
    tls::free(t.c);
    http::hangup(t.s);
}

fn send(t: Tls&, text: const u8[:]) {
    assert(tls::write(t.c, text) == text.len);
    flush(t.s, t.c);
}

// Appends what comes next to got: false once the server has closed.
fn more(t: Tls&, got: u8[>..]&) -> bool {
    var wire: u8[16384] = [0; 16384];
    loop {
        let n = tls::read(t.c, wire);
        if n > 0 {
            got.append(wire[..n]);
            return true;
        }
        guard n == tls::WANT_INPUT else { return false; }
        let m = http::recv(t.s, wire, 10000);
        guard m > 0 else { return false; }
        tls::feed(t.c, wire[..m]);
    }
}

// The answer to text over HTTP/1.1, whole.
fn h1(ctx: tls::Context, port: i64, name: const u8[:], text: const u8[:], at: const u8[:] = "127.0.0.1") -> u8[>..] {
    var t, why = secure(ctx, port, name, at);
    guard why.len == 0 else { return str("refused: ", why); }
    send(t, text);
    var got: u8[>..] = [];
    while more(t, got) {}
    hangup(t);
    return got;
}

// The answer to one request over HTTP/2: its status, its Alt-Svc, and its
// body.
fn h2(ctx: tls::Context, port: i64, name: const u8[:], host: const u8[:], method: const u8[:], path: const u8[:],
      body: const u8[:] = "") -> u8[>..] {
    var t, why = secure(ctx, port, name);
    guard why.len == 0 else { return str("refused: ", why); }
    assert(tls::alpn(t.c) == "h2");
    var enc = http::hpack_table();
    var dec = http::hpack_table();
    var fb: u8[>..] = [];
    http::hpack_encode(enc, fb, ":method", method);
    http::hpack_encode(enc, fb, ":scheme", "https");
    http::hpack_encode(enc, fb, ":path", path);
    http::hpack_encode(enc, fb, ":authority", host);
    var out: u8[>..] = [];
    out.append(http::H2_PREFACE);
    http::h2_write_settings(out, http::H2Settings { .. });
    http::h2_write_headers(out, 1, fb, body.len == 0);
    if body.len > 0 { http::h2_write_data(out, 1, body, true); }
    send(t, out);
    var got:    u8[>..] = [];
    var answer: u8[>..] = [];
    var at = 0;
    var ended = false;
    while !ended && more(t, got) {
        loop {
            let f, size, err = http::h2_parse(got[at..], http::H2_MAX_FRAME_SIZE);
            guard size > 0 else { break; }
            at += size;
            guard f.stream == 1 else { continue; }
            if f.kind == http::H2_HEADERS {
                var scratch: u8[>..] = [];
                http::hpack_decode(dec, f.data, scratch) { name, v =>
                    if name == ":status" { answer.append(v); }
                    else if name == "alt-svc" { format(answer, " alt-svc ", v); }
                };
                answer.push(' ');
            } else if f.kind == http::H2_DATA {
                answer.append(f.data);
            }
            if f.flags & http::H2_END_STREAM != 0 { ended = true; }
        }
    }
    hangup(t);
    return answer;
}

// An HTTP/1.1 answer as h2 gives one, its chunks joined.
fn short(answer: const u8[:]) -> u8[>..] {
    guard starts_with(answer, "HTTP/1.1 ") else { return str(answer); }
    var out: u8[>..] = [];
    out.append(answer[9..12]);
    let head = find(answer, "\r\n\r\n") + 4;
    let v, has = http::field_in(answer[find(answer, "\r\n") + 2..head - 2], "alt-svc");
    if has { format(out, " alt-svc ", v); }
    out.push(' ');
    guard find(answer[..head], "Transfer-Encoding: chunked") >= 0 else {
        out.append(answer[head..]);
        return out;
    }
    var at = head;
    loop {
        let end = at + find(answer[at..], "\r\n");
        var n = 0;
        for c in answer[at..end] { n = 16 * n + (if c <= '9' { c - '0' } else { (c | 32) - 'a' + 10 }); }
        guard n > 0 else { break; }
        out.append(answer[end + 2..end + 2 + n]);
        at = end + 4 + n;
    }
    return out;
}

// The answer without its Date and Server fields.
fn shown(got: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    var at = 0;
    while at < got.len {
        var end = find(got[at..], "\r\n");
        end = if end < 0 { got.len } else { at + end + 2 };
        let line = got[at..end];
        if !starts_with(line, "Date: ") && !starts_with(line, "Server: ") { out.append(line); }
        at = end;
    }
    return out;
}
