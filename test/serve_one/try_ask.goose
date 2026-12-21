// plod::try_ask: a job admitted, which the route then waits on as on
// plod::ask's; refused for a full lane box, for the gather budget, and for a
// stopped lane, with nothing sent or promised, and the route answering its
// own way, or pausing and answering at the TIMEOUT; and plod::ask's own
// answers to the same refusals, 503 with Retry-After. A job longer than a
// slot of the lane's box, which no retry admits: http::TOO_LONG, and
// plod::ask's 500 job_too_long.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";

enum Looks { Up { n: i64 } }

// Up resumes the lane's job, and Later a refused route's pause.
enum Use { None, Up { n: i64 }, Later { why: i32 } }

struct St { use: Use = Use.None }

// narrow's box has slots too short for a job.
struct App { to: plod::Lane<Looks>, narrow: plod::Lane<Looks> }

fn handle(cx) {
    if plod::resumed(cx) {
        plod::on_reply(cx) { resume(cx.state.use, cx); };
    } else {
        plod::route(cx) {
            if cx.req.target == "/ask" {
                plod::ask(cx, cx.app.to, Looks.Up { n: 4 }, Use.Up { n: 4 });
            } else if cx.req.target == "/narrow" {
                plod::ask(cx, cx.app.narrow, Looks.Up { n: 4 }, Use.Up { n: 4 });
            } else if cx.req.target == "/try_narrow" {
                let sent = plod::try_ask(cx, cx.app.narrow, Looks.Up { n: 4 }, Use.Up { n: 4 });
                plod::text(cx, 200, str("not asked: ", why(sent)));
            } else {
                let sent = plod::try_ask(cx, cx.app.to, Looks.Up { n: 4 }, Use.Up { n: 4 });
                if sent != http::SENT {
                    if cx.req.target == "/later" {
                        plod::pause(cx, 5, Use.Later { why: sent });
                    } else {
                        plod::text(cx, 200, str("not asked: ", why(sent)));
                    }
                }
            }
        };
    }
}

fn why(sent: i32) -> const u8[:] {
    return if sent == plod::NO_BUDGET { "budget" } else if sent == http::FULL { "full" } else if sent == http::STALE {
        "stopped"
    } else if sent == http::TOO_LONG {
        "too long"
    } else {
        "other"
    };
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }
fn resume(u: Use.Later, cx) { plod::text(cx, 200, str("paused, then: ", why(u.why))); }
fn resume(u: Use.Up, cx) { plod::text(cx, 200, str(u.n, " ", plod::answer<i64>(cx))); }

fn run(u: Looks.Up, a) { plod::reply_value(a, u.n * u.n); }

fn main() {
    // A box of two slots, which the test plays the lane of.
    let box, e = http::mail_open(2, 256);
    http::exit_on_error(e);
    let narrow, e2 = http::mail_open(2, 8);
    http::exit_on_error(e2);
    var app = App { to: plod::lane_of<Looks>(box), narrow: plod::lane_of<Looks>(narrow) };
    let four = plod::play(app.to, Looks.Up { n: 4 }) { u, a => run(u, a); };
    fn answer(target: const u8[:], wakes: const plod::Wake[:]) -> u8[>..] {
        return plod::serve_one(expect::request("GET", target), app, St { .. }, wakes) { cx => handle(cx); };
    }

    // Admitted, and answered with the reply; each leaves its job in the box,
    // and two fill it.
    print("admitted: ", expect::body_of(answer("/try", [plod::wake(four)])));
    expect::same(expect::body_of(answer("/try", [plod::wake(four)])), "4 16", "admitted again");

    // Refused for the full box: the route answers its own way, or pauses and
    // answers at the TIMEOUT, and nothing stays promised.
    print("box full: ", expect::body_of(answer("/try", [])), ", promised ", http::gather_promised);
    print("box full, paused: ", expect::body_of(answer("/later", [plod::Wake { timeout: true }])));
    let full = answer("/ask", []);
    print("box full, plod::ask: ", expect::status_of(full), " ", expect::body_of(full));
    assert(find(full, "\r\nRetry-After: 1\r\n") >= 0);
    let held = http::mail_take(box) { key, tag, bytes => assert(bytes.len > 0); };
    print("jobs in the box: ", held);

    // Refused for the gather budget, which can't promise the reply its most.
    http::gather_budget(plod::REPLY_LIMIT - 1);
    print("over the budget: ", expect::body_of(answer("/try", [])), ", promised ", http::gather_promised);
    print("over the budget, paused: ", expect::body_of(answer("/later", [plod::Wake { timeout: true }])));
    let over = answer("/ask", []);
    print("over the budget, plod::ask: ", expect::status_of(over), " ", expect::body_of(over));
    assert(find(over, "\r\nRetry-After: 1\r\n") >= 0);
    http::gather_budget(http::GATHER_BUDGET);
    let sent = http::mail_take(box) { key, tag, bytes => assert(bytes.len > 0); };
    print("jobs sent past the budget: ", sent);

    // A job longer than a slot: the program's error, not load, so no
    // Retry-After.
    print("narrow: ", expect::body_of(answer("/try_narrow", [])));
    let long = answer("/narrow", []);
    print("narrow, plod::ask: ", expect::status_of(long), " ", expect::body_of(long));
    assert(find(long, "Retry-After") < 0);
    http::mail_close(narrow);

    // Refused once the lane is stopped.
    http::mail_stop(box);
    print("stopped: ", expect::body_of(answer("/try", [])));
    let stopped = answer("/ask", []);
    print("stopped, plod::ask: ", expect::status_of(stopped), " ", expect::body_of(stopped));
    assert(find(stopped, "\r\nRetry-After: 1\r\n") >= 0);
    http::mail_close(box);
}
