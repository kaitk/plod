// plod::serve_one with the block that plays the lane, for replies longer than
// Config.mail_size: a plod::reply that plod::relay sends on in chunks, and a
// plod::reply_value collected whole within the route's reply limit, or past it
// 502.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import plod.response;
import expect from "../";

enum Reads { Export { lines: i64 }, Total { n: i64 } }

enum Use { None, Read }

struct St { use: Use = Use.None }

struct App { reader: plod::Lane<Reads, Use> }

struct Total { n: i64, name: u8[..200] }

let LIMIT = 300;

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/export/:lines") { cx.ask(cx.app.reader, Reads.Export { lines: cx.param_int("lines") }); };
        cx.get("/total") { cx.ask(cx.app.reader, Reads.Total { n: 5 }, 5000, LIMIT); };
        cx.get("/narrow") { cx.ask(cx.app.reader, Reads.Total { n: 5 }, 5000, LIMIT / 2); };
    };
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }
fn resume(u: Use.Read, cx) { resume(cx.job<Reads>(), cx); }
fn resume(u: Reads.Export, cx) { cx.relay(200, "text/csv"); }
fn resume(u: Reads.Total, cx) {
    let t = cx.answer<Total>();
    cx.text(200, str(t.n, " ", t.name));
}

fn run(u: Reads.Export, a) {
    var csv: u8[>..] = [];
    for i in u.lines { format(csv, "line ", i, "\n"); }
    plod::reply(a, csv);
}
fn run(u: Reads.Total, a) { a.reply_value(Total { n: u.n, name: "goose" }); }

fn main() {
    let box, e = http::mail_open(2, 256);
    http::exit_on_error(e);
    var app = App { reader: plod::lane_of<Reads>(box, Use.Read) };
    fn answer(target: const u8[:]) -> u8[>..] {
        let cfg = http::Config { mail_size: 64, .. };
        return plod::serve_one(plod::request("GET", target), app, St { .. }, cfg, handle, resume) { p =>
            app.reader.play_sent(p) { u, a => run(u, a); };
        };
    }

    print(answer("/export/10"));
    var long: u8[>..] = [];
    for i in 2000 { format(long, "line ", i, "\n"); }
    expect::same(plod::response(answer("/export/2000")).body, long, "a long reply, relayed");
    print("a long reply, relayed: ", long.len, " bytes");
    print("a value in pieces: ", plod::response(answer("/total")).shown());
    print("past its limit: ", plod::response(answer("/narrow")).shown());
}
