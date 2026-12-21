// docs/tutorial/11-waiting.md: routes that wait on a database. One queries
// in place and holds up the worker; the others ask a lane, a thread that
// owns the connection, and resume when it answers. The routes are in
// app.goose, and the lane in database.goose.
//
//   goose build -o build/waiting docs/tutorial/11-waiting/main.goose
//   build/waiting 8080
//   curl -s localhost:8080/v1/projects/1
//   curl -s -X PUT -H 'X-User: 1' 'localhost:8080/v1/projects/1/tasks/3/assignee?user=2'
import std;
import os;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../../";
import db from "../db/";
import .database;
import .app;

// How long each statement takes, as a query over a network would.
let DELAY_MS: i64 = 20;

thread_fn worker(cfg: http::Config, lane: plod::Lane<DbJob, Use>) {
    var conn = db::open(DELAY_MS);
    var app = App { conn: conn, db: lane };
    http::exit_on_error(plod::serve(cfg, app, St { .. }, handle, resume));
}

fn main() {
    let lane = plod::lane_open<DbJob>(http::LaneConfig { .. }, Use.Db, DELAY_MS, database);
    defer plod::lane_stop(lane);
    let cfg = http::Config { workers: 1, mail_slots: 64, max_waiting: 1024, .. };
    plod::run(cfg, lane, worker);
}
