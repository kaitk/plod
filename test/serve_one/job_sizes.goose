// The sizes a job and a refusal's code take: a job whose image is longer
// than 64 KB, asked with messages of the default 256 bytes, whose reply is
// its value alone; and a refusal's code longer than a message, which
// plod::play gives whole and serve_one cuts to fit, as the lane does on the
// real path.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";

// A job wider than 65,535 bytes.
enum Bigs { Blob { n: i64, s: u8[..70000] } }

// A job its lane refuses with a code of n bytes.
enum Codes { Refuse { n: i64 } }

enum Use { None, Blob { n: i64 }, Refuse }

struct St { use: Use = Use.None }

struct App { bigs: plod::Lane<Bigs>, codes: plod::Lane<Codes> }

fn blob() -> Bigs {
    var s: u8[..70000] = [];
    for i in 70000 { s.push('a' + (i % 26) as u8); }
    return Bigs.Blob { n: 3, s: s };
}

fn handle(cx) {
    if plod::resumed(cx) {
        plod::on_reply(cx) { resume(cx.state.use, cx); };
    } else {
        plod::route(cx) {
            if cx.req.target == "/big" {
                plod::ask(cx, cx.app.bigs, blob(), Use.Blob { n: 3 });
            } else {
                plod::ask(cx, cx.app.codes, Codes.Refuse { n: 300 }, Use.Refuse);
            }
        };
    }
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }
fn resume(u: Use.Blob, cx) { plod::text(cx, 200, str(u.n, " ", plod::answer<i64>(cx))); }
fn resume(u: Use.Refuse, cx) { plod::fail(cx, 500, "not_reached"); }

fn run(u: Bigs.Blob, a) { plod::reply_value(a, u.s.len + u.n); }

fn run(u: Codes.Refuse, a) {
    var code: u8[>..] = [];
    for i in u.n { code.push('a' + (i % 26) as u8); }
    plod::fail(a, 409, code);
}

fn main() {
    let big_box, e = http::mail_open(4, 1 << 17);
    http::exit_on_error(e);
    let code_box, e2 = http::mail_open(4, 256);
    http::exit_on_error(e2);
    var app = App { bigs: plod::lane_of<Bigs>(big_box), codes: plod::lane_of<Codes>(code_box) };
    fn answer(target: const u8[:], wakes: const plod::Wake[:], cfg: http::Config) -> u8[>..] {
        return plod::serve_one(expect::request("GET", target), app, St { .. }, wakes, cfg) { cx => handle(cx); };
    }

    // The reply is the value alone, whatever the job's size, so the default
    // message size takes it.
    let p = plod::play(app.bigs, blob()) { u, a => run(u, a); };
    print("a job of ", plod::value_bytes(blob()).len, " bytes, its reply the value alone: ",
          p.data == plod::value_bytes(70003));
    let big = answer("/big", [plod::wake(p)], http::Config { .. });
    print("in messages of ", (http::Config { .. }).mail_size, ": ", expect::status_of(big), " ", expect::body_of(big));

    // A code longer than a message: play keeps it whole, and serve_one cuts
    // it to the message, as the lane cuts it to the size the ask gave.
    let small = http::Config { mail_size: 64, .. };
    let played = plod::play(app.codes, Codes.Refuse { n: 300 }) { u, a => run(u, a); };
    let status, code = plod::refusal(played);
    print("played: ", status, ", a code of ", code.len, " bytes");
    let from_play = answer("/code", [plod::wake(played)], small);
    let reply_box, e3 = http::mail_open(4, 64);
    http::exit_on_error(e3);
    var asked = plod::Asked<Codes> { reply: http::address(reply_box, 1), piece: 64, job: Codes.Refuse { n: 300 } };
    plod::run_job(&asked) { u, a => run(u, a); };
    var sent:     u8[>..] = [];
    var sent_tag: i32     = 0;
    let n = http::mail_take(reply_box) { key, tag, bytes =>
        sent.append(bytes);
        sent_tag = tag;
    };
    let from_lane = answer("/code", [plod::Wake { data: sent, tag: sent_tag }], small);
    expect::same(from_play, from_lane, "played as sent");
    print("the lane sent ", n, " message of ", sent.len, " bytes; both answer: ", expect::status_of(from_play), " ",
          expect::body_of(from_play));
    http::mail_close(reply_box);
    http::mail_close(code_box);
    http::mail_close(big_box);
}
