// plod::serve and plod::serve_epoll in their forms with a mail function, each
// on a Unix socket in TMPDIR: a route mails its worker's own address
// (http::worker_address) a tag and bytes, and the mail function gets them,
// with the worker's state, which a later request reads.
import std;
import os;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";

enum Use { None }

struct St { use: Use = Use.None }

// What the worker's mail function last got: in a limited array, which it
// may clear, as it may not a growable one that a request may still read.
struct App { got: u8[..64] = "" }

fn handle(cx) {
    plod::routes(cx) { cx =>
        plod::post(cx, "/mail") {
            let sent = http::mail_send(http::worker_address(), 7, "a note");
            plod::text(cx, 200, if sent == http::SENT { "sent" } else { "not sent" });
        };
        plod::get(cx, "/got") { plod::text(cx, 200, cx.app.got); };
    };
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

fn mail(app: App&, tag: i32, data: const u8[:]) {
    app.got.clear();
    format(app.got, tag, " ", data);
}

thread_fn ring_worker(cfg: http::Config) {
    var app = App { .. };
    let e = plod::serve(cfg, app, St { .. }, handle, resume, mail);
    if e.code != 0 { http::report(e); }
}

thread_fn epoll_worker(cfg: http::Config) {
    var app = App { .. };
    let e = plod::serve_epoll(cfg, app, St { .. }, handle, resume, mail);
    if e.code != 0 { http::report(e); }
}

fn unix_address(name: const u8[:]) -> u8[>..] {
    var dir: u8[>..] = [];
    var a:   u8[>..] = [];
    if env("TMPDIR", dir) && dir.len > 0 { format(a, "unix:", dir, "/", name); }
    else { format(a, "unix:", name); }
    return a;
}

// The body of the answer to method and path at address, on a connection of
// its own.
fn body(address: const u8[:], method: const u8[:], path: const u8[:]) -> u8[>..] {
    var s = http::Socket { .. };
    for i in 500 {
        let t, e = http::connect(address, 0, 1000);
        if e.code == 0 {
            s = t;
            break;
        }
        sleep_ms(10);
    }
    assert(s.fd >= 0);
    let text = str(method, " ", path, " HTTP/1.1\r\nHost: x\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
    assert(http::send_all(s, text, 5000).code == 0);
    var got: u8[>..]  = [];
    var buf: u8[4096] = [0; 4096];
    loop {
        let n = http::recv(s, buf, 5000);
        if n <= 0 { break; }
        got.append(buf[..n]);
    }
    http::hangup(s);
    let at = find(got, "\r\n\r\n");
    assert(at >= 0);
    return got[at + 4..];
}

// Mails the worker at address, and reads what its mail function got once
// the mail has come.
fn mailed(address: const u8[:]) {
    print(body(address, "POST", "/mail"));
    var got: u8[>..] = [];
    for i in 200 {
        got = body(address, "GET", "/got");
        if got.len > 0 { break; }
        sleep_ms(10);
    }
    print("the mail function got: ", got);
}

fn main() {
    let ring = unix_address("plod-mail-ring.sock");
    let epoll = unix_address("plod-mail-epoll.sock");
    let w = [
        thread_spawn(ring_worker, http::Config { address: ring, workers: 1, mail_slots: 8, max_waiting: 8, .. }),
        thread_spawn(epoll_worker, http::Config { address: epoll, workers: 1, mail_slots: 8, max_waiting: 8, .. }),
    ];
    print("== serve");
    mailed(ring);
    print("== serve_epoll");
    mailed(epoll);
    http::stop();
    for t in w { thread_wait(t); }
}
