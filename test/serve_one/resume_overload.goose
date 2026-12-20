// plod::serve_one with handle and resume as function values, in place of the
// block that tells a later call from a request: the same answers, a route that
// asks a lane resumed at the reply's WAKE, and a route that doesn't wait
// answered whole.
import std;
import http from "github.com/kaitk/goose-http@2de759d2350d91cb13361beb05824c8fdc94fcba";
import plod from "../../";
import expect from "../";

enum Jobs { Slow { n: i64 } }

enum Use { None, Slow }

struct St { use: Use = Use.None }

struct App { to: plod::Lane<Jobs, Use> }

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }
fn resume(u: Use.Slow, cx) { resume(plod::job<Jobs>(cx), cx); }
fn resume(u: Jobs.Slow, cx) { plod::text(cx, 200, str("slow ", plod::answer<i64>(cx))); }

fn run(u: Jobs.Slow, a) { plod::reply_value(a, u.n * 7); }

fn handle(cx) {
    plod::routes(cx) { cx =>
        plod::get(cx, "/plain") { plod::text(cx, 200, "plain"); };
        plod::get(cx, "/slow") { plod::ask(cx, cx.app.to, Jobs.Slow { n: 6 }); };
    };
}

fn main() {
    let box, e = http::mail_open(32, 256);
    http::exit_on_error(e);
    var app = App { to: plod::lane_of<Jobs>(box, Use.Slow) };
    let plain = plod::serve_one("GET /plain HTTP/1.1\r\nHost: x\r\n\r\n", app, St { .. }, [], handle, resume);
    expect::same(expect::status_of(plain), "HTTP/1.1 200 OK", "route that doesn't wait");
    expect::same(expect::body_of(plain), "plain", "route that doesn't wait");
    let p = plod::play(app.to, Jobs.Slow { n: 6 }) { u, a => run(u, a); };
    let slow = plod::serve_one("GET /slow HTTP/1.1\r\nHost: x\r\n\r\n", app, St { .. }, [plod::wake(p)], handle, resume);
    expect::same(expect::status_of(slow), "HTTP/1.1 200 OK", "lane's reply");
    expect::same(expect::body_of(slow), "slow 42", "lane's reply");
    print("plod::serve_one with handle and resume: ok");
}
