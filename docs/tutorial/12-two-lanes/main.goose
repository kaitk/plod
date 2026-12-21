// docs/tutorial/12-two-lanes.md: what one job per route can't do. A
// project's tasks come back from the database in pieces, sent on as they
// come, and an invitation waits on the database, then on a mailer.
//
//   goose build -o build/invite docs/tutorial/12-two-lanes/main.goose
//   build/invite 8080
//   curl -s localhost:8080/v1/projects/1/tasks
//   curl -s -X POST 'localhost:8080/v1/projects/1/members?user=3'
import std;
import os;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../../";
import db from "../db/";

let DELAY_MS: i64 = 20;

// Each lane's jobs.
enum DbJob {
    Tasks { project: i64 },
    AddMember { project: i64, user: i64 },
}
enum MailJob { Invite { project: i64, user: i64 } }

// What a route waits on: one lane or the other.
enum Use { None, Db, Mail }

struct St { use: Use = Use.None }

struct App { db: plod::Lane<DbJob, Use>, mailer: plod::Lane<MailJob, Use> }

struct Invited { project: i64, user: i64, mail: i64 }

fn format(out: u8[>..]&, i: const Invited&) { plod::format_fields(out, i); }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        cx.get("/v1/projects/:id/tasks") {
            cx.ask(cx.app.db, DbJob.Tasks { project: cx.param_int("id") });
        };
        cx.post("/v1/projects/:id/members") {
            let user = cx.query_int_req("user");
            cx.ask(cx.app.db, DbJob.AddMember { project: cx.param_int("id"), user: user });
        };
    };
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }
fn resume(u: Use.Db, cx) { resume(cx.job<DbJob>(), cx); }
fn resume(u: Use.Mail, cx) { resume(cx.job<MailJob>(), cx); }

// On the database lane: the project's tasks as a JSON array, in pieces of
// the worker's message size, 64 bytes here.
fn run(u: DbJob.Tasks, c: db::Conn&, a) {
    let ts = c.fetch_all<db::Task>("SELECT * FROM tasks WHERE project = $1 ORDER BY id", [u.project]);
    var out: u8[>..] = [];
    out.push('[');
    for t, i in ts {
        if i > 0 { out.push(','); }
        format(out, "{\"id\":", t.id, ",\"title\":");
        http::json_string(out, t.title);
        format(out, ",\"assignee\":", t.assignee, "}");
    }
    out.push(']');
    plod::reply(a, out);
}

// Called at the first piece, which starts a chunked response; the rest go on as chunks.
fn resume(u: DbJob.Tasks, cx) { cx.relay(200, "application/json"); }

fn run(u: DbJob.AddMember, c: db::Conn&, a) {
    c.begin();
    let p, found = c.fetch_one<db::Project>("SELECT * FROM projects WHERE id = $1", [u.project]);
    guard found else { c.rollback(); a.fail(404, "project_not_found"); }
    let m, member = c.fetch_one<db::Member>("SELECT * FROM members WHERE project = $1 AND user = $2", [u.project, u.user]);
    guard !member else { c.rollback(); a.fail(409, "already_a_member"); }
    c.execute("INSERT INTO members (project, user) VALUES ($1, $2)", [u.project, u.user]);
    c.commit();
    // The job alone: the resume needs nothing more.
    plod::reply(a, "");
}

// The database added the member: ask the mailer next, and wait again. The
// job came back with the reply, so its project and user are at hand.
fn resume(u: DbJob.AddMember, cx) {
    cx.ask(cx.app.mailer, MailJob.Invite { project: u.project, user: u.user });
}

// On the mailer: it numbers each invitation it sends.
fn run(u: MailJob.Invite, sent: i64&, a) {
    sleep_ms(DELAY_MS);
    sent++;
    a.reply_value(sent);
}

fn resume(u: MailJob.Invite, cx) {
    cx.json(201, Invited { project: u.project, user: u.user, mail: cx.answer<i64>() });
}

thread_fn database(box: http::Box, jobs: plod::Jobs<DbJob>) {
    var c = db::open(DELAY_MS);
    plod::lane(box, jobs) { u, a => run(u, c, a); };
}

thread_fn mailer(box: http::Box, jobs: plod::Jobs<MailJob>) {
    var sent: i64 = 0;
    plod::lane(box, jobs) { u, a => run(u, sent, a); };
}

thread_fn worker(cfg: http::Config, lanes: App) {
    var app = lanes;
    http::exit_on_error(plod::serve(cfg, app, St { .. }, handle, resume));
}

fn main() {
    let app = App {
        db:     plod::lane_open<DbJob>(http::LaneConfig { .. }, Use.Db, database),
        mailer: plod::lane_open<MailJob>(http::LaneConfig { .. }, Use.Mail, mailer),
    };
    defer plod::lane_stop(app.db);
    defer plod::lane_stop(app.mailer);
    let cfg = http::Config { workers: 1, mail_slots: 64, mail_size: 64, max_waiting: 1024, .. };
    plod::run(cfg, app, worker);
}
