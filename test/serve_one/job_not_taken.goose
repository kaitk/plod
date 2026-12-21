// plod::serve_one ends the program when the route sent its job to a lane
// that the block doesn't play: a mistake in the test, which a 500 would hide.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";

enum Writes { Write }
enum Reads { Read }

enum Use { None, Write, Read }

struct St { use: Use = Use.None }

struct App { writer: plod::Lane<Writes, Use>, reader: plod::Lane<Reads, Use> }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/") { cx.ask(cx.app.reader, Reads.Read); };
    };
}

fn resume(u: Use.None, cx) {}
fn resume(u: Use.Write, cx) {}
fn resume(u: Use.Read, cx) {}

fn run(u: Writes.Write, a) { a.reply_value(1); }

fn main() {
    let box, e = http::mail_open(2, 256);
    http::exit_on_error(e);
    let read_box, e2 = http::mail_open(2, 256);
    http::exit_on_error(e2);
    var app = App { writer: plod::lane_of<Writes>(box, Use.Write), reader: plod::lane_of<Reads>(read_box, Use.Read) };
    let out = plod::serve_one(plod::request("GET", "/"), app, St { .. }, handle, resume) { p =>
        app.writer.play_sent(p) { u, a => run(u, a); };
    };
    print("not reached: ", out);
}
