// plod::serve_one frees what a route that waits holds in the worker's gather
// budget when nothing answers it: the promise of the reply it asked for, and
// the fields its middleware kept. Each overload that can leave a wait
// unanswered runs more of them than the budget has room for.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";

enum Jobs { Count { n: i64 } }

enum Use { None, Count, Paused }

struct St { use: Use = Use.None }

struct App { to: plod::Lane<Jobs, Use> }

fn handle(cx) {
    plod::cors(cx, plod::Cors { origins: "https://app.example", .. }) {
        plod::routes(cx) { cx =>
            plod::get(cx, "/ask") { plod::ask(cx, cx.app.to, Jobs.Count { n: 1 }); };
            plod::get(cx, "/pause") { plod::pause(cx, 10, Use.Paused); };
        };
    };
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }
fn resume(u: Use.Paused, cx) { plod::text(cx, 200, "paused"); }
fn resume(u: Use.Count, cx) { resume(plod::job<Jobs>(cx), cx); }
fn resume(u: Jobs.Count, cx) { plod::text(cx, 200, str(plod::answer<i64>(cx))); }

fn run(u: Jobs.Count, a) { plod::reply_value(a, u.n); }

fn main() {
    let box, e = http::mail_open(2, 256);
    http::exit_on_error(e);
    var app = App { to: plod::lane_of<Jobs>(box, Use.Count) };
    // Room for two replies and what cors keeps beside them.
    http::gather_budget(2 * plod::REPLY_LIMIT + 1024);
    fn held(what: const u8[:]) {
        print(what, ": ", http::gather_promised, " bytes promised");
        assert(http::gather_promised == 0);
    }
    let ask = expect::request("GET", "/ask", "Origin: https://app.example\r\n");
    let pause = expect::request("GET", "/pause", "Origin: https://app.example\r\n");
    var same = 0;
    for i in 50 {
        let out = plod::serve_one(ask, app, St { .. }, [], handle, resume);
        http::mail_take(box) { key, tag, bytes => };
        if out == "HTTP/1.1 500 Internal Server Error\r\nConnection: close\r\nContent-Length: 0\r\n\r\n" { same++; }
    }
    print("unanswered: ", same);
    held("handle and resume, with no wake");
    for i in 50 {
        plod::serve_one(ask, app, St { .. }, []) { cx =>
            if plod::resumed(cx) { plod::on_reply(cx) { resume(cx.state.use, cx); }; } else { handle(cx); }
        };
        http::mail_take(box) { key, tag, bytes => };
    }
    held("a block, with no wake");
    for i in 50 { plod::serve_one(pause, app, St { .. }, [], handle, resume); }
    held("a pause");
    for i in 50 {
        plod::serve_one(pause, app, St { .. }, handle, resume) { p =>
            plod::play_sent(app.to, p) { u, a => run(u, a); };
        };
    }
    held("a pause, with a lane played");
    var answered = 0;
    for i in 50 {
        let out = plod::serve_one(ask, app, St { .. }, handle, resume) { p =>
            plod::play_sent(app.to, p) { u, a => run(u, a); };
        };
        if expect::body_of(out) == "1" { answered++; }
    }
    print("answered: ", answered);
    held("a lane played");
}
