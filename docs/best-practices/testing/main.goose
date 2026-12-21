// docs/best-practices/testing.md: an application with its tests. app.goose
// declares the program's types and routes, which the tests under test/ import
// as a package; this file starts the writer lane and the worker, which only a
// scenario over HTTP runs. test/run_tests.py runs both kinds:
//
//   python3 docs/best-practices/testing/test/run_tests.py
//   goose build -o build/testing docs/best-practices/testing/main.goose
//   build/testing 8080
//   curl -s -H 'Authorization: Bearer ada' \
//       -d 'project=1&started=1767250800&stopped=1767254400' localhost:8080/entries
import std;
import os;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../../";
import .app;

// A write takes a millisecond or so: 64 queued wait under a tenth of a second.
let WRITER_SLOTS: i32 = 64;

// The writer lane, one thread: it owns the entries, and runs every job that
// writes, one at a time.
thread_fn writer(box: http::Box, jobs: plod::Jobs<Writes>) {
    var all: entries::Entry[>..] = [];
    let members = [entries::Member { project: 1, user: 1 }];
    var w = Writer { entries: all, members: members };
    plod::lane(box, jobs) { u, a => run(u, w, a); };
}

thread_fn worker(cfg: http::Config, lane: plod::Lane<Writes, Use>) {
    var projects: projects::Project[>..] = [];
    var app = App { projects: projects, writer: lane };
    http::exit_on_error(plod::serve(cfg, app, St { .. }, handle, resume));
}

fn main() {
    let lane = plod::lane_open<Writes>(http::LaneConfig { slots: WRITER_SLOTS, .. }, Use.Write, writer);
    defer plod::lane_stop(lane);
    let cfg = http::Config { workers: 1, mail_slots: 64, max_waiting: 1024, .. };
    plod::run(cfg, lane, worker);
}
