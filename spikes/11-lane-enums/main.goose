// Spike 11: task 050's use cases with one enum per lane, on
// docs/best-practices/lanes/'s program, as spike 10 has them with one enum
// for the program. Each lane takes its own enum of jobs and its own state;
// a route waits with its lane's mark, and the lane's reply carries the job
// back, which the mark's resume dispatches on. The calls are the package's,
// waiting.goose, which took them from this spike's proposal.goose.
// README.md has the verdict.
//
// main plays goose-http's loop, as spikes 06, 09, and 10 do, so that the
// output is fixed: each request goes through plod::on_event, the code
// plod::serve runs, and each reply message addressed to it comes back as a
// REPLY. The lanes are real threads, each with its box.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import .app;

// A thread for each lane, each with its own state and its own enum.
thread_fn writer(box: http::Box, jobs: plod::Jobs<Writes>) {
    var all:      entries::Entry[>..] = [];
    var sessions: auth::Session[>..]  = [];
    var w = Writer { entries: all, sessions: sessions };
    plod::lane(box, jobs) { u, a => run(u, w, a); };
}

thread_fn reader(box: http::Box, jobs: plod::Jobs<Reports>) {
    var r = Reader { entries: reports::ENTRIES };
    plod::lane(box, jobs) { u, a => run(u, r, a); };
}

thread_fn hasher(box: http::Box, jobs: plod::Jobs<Hashes>) {
    var h = Hasher { users: auth::USERS };
    plod::lane(box, jobs) { u, a => run(u, h, a); };
}

fn serve_event(cx) {
    if plod::resumed(cx) {
        plod::on_reply(cx) { resume(cx.state.use, cx); };
    } else {
        handle(cx);
    }
}

// The job a reply carries back, for the output: the reply is all the worker
// holds of it.
fn shown(u: Use.None, bytes: const u8[:]) -> u8[>..] { str("") }
fn shown(u: Use.Write, bytes: const u8[:]) -> u8[>..] { str(" ", plod::echoed<Writes>(bytes)) }
fn shown(u: Use.Report, bytes: const u8[:]) -> u8[>..] { str(" ", plod::echoed<Reports>(bytes)) }
fn shown(u: Use.Hash, bytes: const u8[:]) -> u8[>..] { str(" ", plod::echoed<Hashes>(bytes)) }

// One request through to its whole response, printed without CRs: REQUEST,
// then a REPLY for each reply message addressed to it, as the loops do; then
// the request state once the route has answered.
fn exchange<H>(box: http::Box, key: u64, a: App&, text: const u8[:]) {
    let r, s = http::parse(text);
    assert(s == 200);
    var out: u8[>..] = [];
    var keep = r.keep_alive;
    var stream = http::Stream { later: http::address(box, http::later_draw(key as i64)), .. };
    var st = plod::Slot<St> { state: St { .. } };
    let reply = http::Reply { buf: out, common: "", keep_alive: keep, minor: r.minor, head: false, stream: stream };
    plod::on_event(http::Event { kind: http::REQUEST, req: r, data: "", whole: true, trailers: "" }, st, a, reply)
                   { cx => H(cx) };
    var wakes: u8[>..] = [];
    while stream.waiting {
        assert(http::mail_wait(box, 5000));
        http::mail_take(box) { k, tag, bytes =>
            if stream.waiting && k == stream.reply {
                stream.waiting = false;
                // The mark the route waits with, and the job the reply
                // carries back, or that the job failed.
                format(wakes, "\n  wake: ", st.state.use,
                       if (tag & plod::REPLY_REFUSED) != 0 { str(", job failed") } else { shown(st.state.use, bytes) });
                plod::on_event(http::Event { kind: http::REPLY, req: r, data: bytes, whole: false, trailers: "",
                                             tag: tag }, st, a, reply) { cx => H(cx) };
                http::retire(stream);
            }
        };
    }
    let body = find(out, "\r\n\r\n");
    let line = find(out, "\r\n");
    print("-- ", text[..find(text, " HTTP/")], wakes, "\n  ", out[9..line], " ", out[body + 4..],
          "\n  then: ", st.state.use);
}

fn post(target: const u8[:]) -> u8[>..] { str("POST ", target, " HTTP/1.1\r\nHost: x\r\n\r\n") }
fn get(target: const u8[:]) -> u8[>..] { str("GET ", target, " HTTP/1.1\r\nHost: x\r\n\r\n") }

fn main() {
    let worker, e = http::mail_open(16, 256);
    http::exit_on_error(e);
    http::timer_reset(http::wait_timers, 16);   // the loop's waits
    var a = App {
        writer:  plod::lane_open<Writes>(http::LaneConfig { slots: 16, .. }, Use.Write, writer),
        reports: plod::lane_open<Reports>(http::LaneConfig { slots: 2, .. }, Use.Report, reader),
        hasher:  plod::lane_open<Hashes>(http::LaneConfig { threads: 2, slots: 16, .. }, Use.Hash, hasher),
    };
    var key: u64 = 0;
    fn served(text: const u8[:]) {
        key++;
        exchange(worker, key, a, text) { cx => serve_event(cx) };
    }
    served(get("/health"));
    served(post("/entries?project=1&started=1767250800&stopped=1767254400"));
    served(post("/entries?project=1&started=1767254400&stopped=1767250800"));
    served(post("/entries?project=1"));
    served(get("/reports/projects/1"));
    served(get("/reports/projects/9"));
    served(post("/auth/session?email=ada@example.com&password=goose"));
    served(post("/auth/session?email=ada@example.com&password=gander"));
    served(post("/entries?project=2&started=1767268800&stopped=1767270600"));
    plod::lane_stop(a.writer);
    plod::lane_stop(a.reports);
    plod::lane_stop(a.hasher);
    http::mail_close(worker);
}
