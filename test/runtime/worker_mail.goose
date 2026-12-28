// plod::serve and plod::serve_epoll in their forms with a mail function, each
// on a loopback port: a route mails its worker's own address
// (http::worker_address) a tag and bytes, and the mail function gets them,
// with the worker's state, which a later request reads. Windows lacks
// serve_epoll, so its answers are asserted to be serve's rather than printed,
// and the golden file is the same everywhere.
import std;
import os;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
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

const RING_PORT:  i32 = 18071;
const EPOLL_PORT: i32 = 18072;

fn config(port: i32) -> http::Config {
    return http::Config { address: "127.0.0.1", port: port, workers: 1, mail_slots: 8, max_waiting: 8, .. };
}

// The body of the answer to method and path at port, on a connection of
// its own.
fn body(port: i32, method: const u8[:], path: const u8[:]) -> u8[>..] {
    var s = http::Socket { .. };
    for i in 500 {
        let t, e = http::connect("127.0.0.1", port, 1000);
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

// Mails the worker at port, and returns its answer and what its mail
// function got once the mail has come.
fn mailed(port: i32) -> u8[>..] {
    let sent = body(port, "POST", "/mail");
    var got: u8[>..] = [];
    for i in 200 {
        got = body(port, "GET", "/got");
        if got.len > 0 { break; }
        sleep_ms(10);
    }
    return str(sent, "\nthe mail function got: ", got);
}

fn main() {
    let ring = thread_spawn(ring_worker, config(RING_PORT));
    let answers = mailed(RING_PORT);
    print(answers);
    var os: u8[>..] = [];
    if env("OS", os) && os == "Windows_NT" {
        http::stop();
    } else {
        let epoll = thread_spawn(epoll_worker, config(EPOLL_PORT));
        assert(mailed(EPOLL_PORT) == answers);
        http::stop();
        thread_wait(epoll);
    }
    thread_wait(ring);
}
