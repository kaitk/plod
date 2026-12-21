// plod::serve_one with the block that plays the route's lanes: a route from
// its request to its answer, with the job it sent run on the data, how many
// times each job ran, and the data after it.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import plod.response;

enum Writes {
    Rename { id: i64, by: i64, name: u8[..16] },
    Silent,
}
enum Hashes { Hash { password: u8[..16] } }

enum Use { None, Rename, Hash { password: u8[..16] }, Silent, Paused, Owned }

struct St { use: Use = Use.None }

struct App { writer: plod::Lane<Writes>, hasher: plod::Lane<Hashes> }

// What the writer's thread owns, and the runs of each lane's jobs.
struct Table { name: u8[..16] = "goose", renames: i64 = 0, hashes: i64 = 0 }

struct Renamed { id: i64, by: i64, name: u8[..16] }

fn format(out: u8[>..]&, r: const Renamed&) { plod::format_fields(out, r); }

fn handle(cx) {
    cx.routes() { cx =>
        cx.put("/projects/:id/name") {
            cx.ask(cx.app.writer, Writes.Rename {
                id: cx.param_int("id"), by: cx.query_int_req("by"), name: plod::body(cx, 16),
            }, Use.Rename);
        };
        cx.post("/sign-in") {
            let password = plod::body(cx, 16);
            cx.ask(cx.app.hasher, Hashes.Hash { password: password }, Use.Hash { password: password });
        };
        cx.get("/silent") { cx.ask(cx.app.writer, Writes.Silent, Use.Silent); };
        cx.get("/pause") { cx.pause(10, Use.Paused); };
        cx.get("/own") {
            cx.own_waits(Use.Owned);
            http::later(cx.out, 10);
        };
        cx.get("/early") {
            cx.ask(cx.app.writer, Writes.Silent, Use.Silent);
            cx.text(202, "on its way");
        };
    };
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }
fn resume(u: Use.Paused, cx) { cx.text(200, "paused"); }
fn resume(u: Use.Owned, cx) { print("  the owned wait: closed ", cx.kind == http::CLOSED); }

fn resume(u: Use.Rename, cx) { cx.json(200, cx.answer<Renamed>()); }
fn resume(u: Use.Silent, cx) { cx.fail(500, "not_reached"); }
// The second lane in turn, with what the first replied.
fn resume(u: Use.Hash, cx) {
    cx.ask(cx.app.writer, Writes.Rename { id: cx.answer<i64>(), by: 0, name: u.password }, Use.Rename);
}

fn run(u: Writes.Rename, t: Table&, a) {
    t.renames++;
    if u.by == 3 { a.fail(403, "not_a_member"); }
    t.name = u.name;
    a.reply_value(Renamed { id: u.id, by: u.by, name: u.name });
}
fn run(u: Writes.Silent, t: Table&, a) {}
fn run(u: Hashes.Hash, t: Table&, a) {
    t.hashes++;
    a.reply_value(u.password.len);
}

fn main() {
    let box, e = http::mail_open(2, 256);
    http::exit_on_error(e);
    let hash_box, e2 = http::mail_open(2, 256);
    http::exit_on_error(e2);
    var app = App { writer: plod::lane_of<Writes>(box), hasher: plod::lane_of<Hashes>(hash_box) };
    var t = Table { .. };
    fn send(method: const u8[:], target: const u8[:], body: const u8[:] = "") {
        let out = plod::serve_one(plod::request(method, target, "", body), app, St { .. }, handle, resume) { p =>
            app.hasher.play_sent(p) { u, a => run(u, t, a); };
            app.writer.play_sent(p) { u, a => run(u, t, a); };
        };
        print(method, " ", target, ": ", plod::response(out).shown(), "; ", t);
    }

    // The job's fields from the path, the query, and the body; and a refusal,
    // which leaves the data as it was.
    send("PUT", "/projects/7/name?by=1", "gander");
    send("PUT", "/projects/7/name?by=3", "swan");
    send("PUT", "/projects/7/name", "swan");
    // Two lanes in turn, a run that doesn't reply, and the waits that send no
    // job.
    send("POST", "/sign-in", "secret");
    send("GET", "/silent");
    send("GET", "/pause");
    send("GET", "/own");
    // A route that answers as it asks doesn't wait: its job stays in the box.
    send("GET", "/early");

    // That job and one more that nothing answered fill the box's two slots,
    // and the next route gets its 503.
    let swan = plod::request("PUT", "/projects/8/name?by=1", "", "swan");
    plod::serve_one(swan, app, St { .. }, [], handle, resume);
    send("PUT", "/projects/7/name?by=1", "gosling");
    print("in the box: ", http::mail_take(box) { key, tag, bytes => });

    // A job an earlier request left doesn't run beside this one's.
    plod::serve_one(swan, app, St { .. }, [], handle, resume);
    send("PUT", "/projects/7/name?by=1", "gosling");
    print("in the box: ", http::mail_take(box) { key, tag, bytes => });
}
