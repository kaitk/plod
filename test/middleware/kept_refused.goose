// What plod::cors keeps for an answer at a later call is promised from the
// worker's gather budget: a route that reads its body in pieces behind it,
// on a budget that can't hold the fields, gets 503 with them at its
// request, and its case function CLOSED; on a budget that can, the answer
// at the END has them. A route that owns its waits gets its CLOSED for the
// 503 too. A route whose job plod::ask sent before the budget refused the
// fields gets 500, with no Retry-After to send the job again.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";

enum Jobs { Write }

enum Use { None, Up, Own, Asked }

struct St { use: Use = Use.None, size: i64 = 0 }

struct App { log: u8[>..]& }

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

fn resume(u: Use.Up, cx) {
    if cx.kind == http::BODY {
        cx.state.size += cx.body.len;
    } else if cx.kind == http::END {
        plod::text(cx, 200, str(cx.state.size));
    } else if cx.kind == http::CLOSED {
        cx.app.log.append("CLOSED");
    }
}

fn resume(u: Use.Asked, cx) { plod::fail(cx, 500, "not_waiting"); }

fn resume(u: Use.Own, cx) {
    if cx.kind == http::CLOSED { cx.app.log.append("CLOSED"); } else { plod::text(cx, 200, "woke"); }
}

// A GET behind plod::cors of a route that owns its waits, woken once.
fn own(budget: i64, log: u8[>..]&) -> u8[>..] {
    var app = App { log: log };
    http::gather_budget(budget);
    let out = plod::serve_one(expect::request("GET", "/own", "Origin: https://a.example\r\n"), app, St { .. },
                              [plod::Wake { data: "" }]) { cx =>
        if plod::resumed(cx) {
            resume(cx.state.use, cx);
        } else {
            plod::cors(cx, plod::Cors { origins: "https://a.example" }) {
                plod::own_waits(cx, Use.Own);
                http::later(cx.out, 50);
            };
        }
    };
    http::gather_budget(http::GATHER_BUDGET);
    return out;
}

// A GET behind plod::cors that asks a lane, on a budget that holds the
// reply's promise and not the fields: returns the answer and whether the
// job was sent. begun begins a response before the ask, which the refusal
// then cuts.
fn asked(log: u8[>..]&, begun: bool) -> u8[>..], bool {
    let box, e = http::mail_open(4, 256);
    http::exit_on_error(e);
    let lane = plod::lane_of<Jobs>(box, Use.Asked);
    var app = App { log: log };
    http::gather_budget(plod::REPLY_LIMIT + 4);
    let out = plod::serve_one(expect::request("GET", "/ask", "Origin: https://a.example\r\n"), app, St { .. }, []) { cx =>
        if plod::resumed(cx) {
            resume(cx.state.use, cx);
        } else {
            if begun { plod::begin(cx, 200, "text/plain", -1, Use.Asked); }
            plod::cors(cx, plod::Cors { origins: "https://a.example" }) { plod::ask(cx, lane, Jobs.Write); };
        }
    };
    http::gather_budget(http::GATHER_BUDGET);
    var jobs = 0;
    http::mail_take(box) { key, tag, bytes => jobs++; };
    http::mail_close(box);
    return out, jobs == 1;
}

fn answer(budget: i64, log: u8[>..]&) -> u8[>..] {
    var text = str("POST /up HTTP/1.1\r\nHost: x\r\nOrigin: https://a.example\r\nContent-Length: 600\r\n\r\n");
    for i in 600 { text.push('a'); }
    var app = App { log: log };
    let cfg = http::Config { max_head: 512, .. };
    http::gather_budget(budget);
    let out = plod::serve_one(text, app, St { .. }, cfg) { cx =>
        if plod::resumed(cx) {
            resume(cx.state.use, cx);
        } else {
            plod::cors(cx, plod::Cors { origins: "https://a.example" }) { plod::body_in_pieces(cx, 1 << 20, Use.Up); };
        }
    };
    http::gather_budget(http::GATHER_BUDGET);
    return out;
}

fn main() {
    var log: u8[>..] = [];
    let refused = answer(10, log);
    expect::same(expect::status_of(refused), "HTTP/1.1 503 Service Unavailable", "a budget too small");
    assert(find(refused, "\r\nRetry-After: 1\r\n") >= 0);
    assert(find(refused, "\r\nAccess-Control-Allow-Origin: https://a.example\r\n") >= 0);
    expect::same(log, "CLOSED", "the route's case function");
    assert(http::gather_promised == 0);
    var none: u8[>..] = [];
    let kept = answer(http::GATHER_BUDGET, none);
    expect::same(expect::body_of(kept), "600", "a budget that holds them");
    assert(find(kept, "\r\nAccess-Control-Allow-Origin: https://a.example\r\n") >= 0 && none.len == 0);
    assert(http::gather_promised == 0);
    log.clear();
    expect::same(expect::status_of(own(10, log)), "HTTP/1.1 503 Service Unavailable", "own_waits, a budget too small");
    expect::same(log, "CLOSED", "own_waits' case function");
    expect::same(expect::body_of(own(http::GATHER_BUDGET, none)), "woke", "own_waits, a budget that holds them");
    assert(none.len == 0 && http::gather_promised == 0);
    let after_send, sent = asked(none, false);
    assert(sent);
    expect::same(expect::status_of(after_send), "HTTP/1.1 500 Internal Server Error", "a job sent, then refused");
    assert(find(after_send, "Retry-After") < 0 && http::gather_promised == 0);
    let cut, also_sent = asked(none, true);
    expect::same(expect::status_of(cut), "HTTP/1.1 200 OK", "a response begun, then refused");
    assert(also_sent && find(cut, "500") < 0 && find(cut, "503") < 0 && find(cut, "\r\n0\r\n\r\n") < 0);
    print("the fields kept for a later answer, against the budget: ok");
}
