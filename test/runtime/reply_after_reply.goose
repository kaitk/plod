// A lane that replies and then fails, on plod::serve's loop, on a Unix
// socket in TMPDIR: the stream gets the reply, pauses, and ends at the
// pause's TIMEOUT. The lane's refusal after its reply reaches no ask, so it
// doesn't cut the stream.
import std;
import os;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";

enum Feeds { Next }

enum Use { None, Feed, Stream }

struct St { use: Use = Use.None }

struct App { feeds: plod::Lane<Feeds, Use> }

fn handle(cx) {
    plod::route(cx) {
        plod::begin(cx, 200, "text/plain", -1, Use.Stream);
        plod::ask(cx, cx.app.feeds, Feeds.Next);
    };
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

fn resume(u: Use.Feed, cx) { resume(plod::job<Feeds>(cx), cx); }

fn resume(u: Feeds.Next, cx) {
    plod::send(cx, str("reply ", plod::answer<i64>(cx), "\n"));
    cx.state.use = Use.Stream;
    plod::pause(cx, 300);
}

fn resume(u: Use.Stream, cx) {
    if cx.kind == http::TIMEOUT {
        plod::send(cx, "end\n");
        plod::end(cx);
    }
}

fn run(u: Feeds.Next, a) {
    plod::reply_value(a, 3);
    plod::fail(a, 500, "after_reply");
}

thread_fn feeder(box: http::Box, jobs: plod::Jobs<Feeds>) {
    plod::lane(box, jobs) { u, a => run(u, a); };
}

thread_fn worker(cfg: http::Config, feeds: plod::Lane<Feeds, Use>) {
    var app = App { feeds: feeds };
    let e = plod::serve(cfg, app, St { .. }) { cx =>
        if plod::resumed(cx) { plod::on_reply(cx) { resume(cx.state.use, cx); }; } else { handle(cx); }
    };
    if e.code != 0 { http::report(e); }
}

fn main() {
    var dir:     u8[>..] = [];
    var address: u8[>..] = [];
    if env("TMPDIR", dir) && dir.len > 0 { format(address, "unix:", dir, "/plod-reply-after-reply.sock"); }
    else { format(address, "unix:plod-reply-after-reply.sock"); }
    let feeds = plod::lane_open<Feeds>(http::LaneConfig { .. }, Use.Feed, feeder);
    let w = thread_spawn(worker, http::Config { address: address, workers: 1, mail_slots: 8, max_waiting: 8, .. },
                         feeds);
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
    assert(http::send_all(s, "GET / HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n", 5000).code == 0);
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
    print(got[at + 4..]);
    http::stop();
    thread_wait(w);
    plod::lane_stop(feeds);
}
