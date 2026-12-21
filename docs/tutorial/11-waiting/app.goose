// The routes and their resume case functions, apart from main so that
// test.goose can import them.
import std;
import http;
import plod;
import db;

struct Project { id: i64, name: u8[..64], owner: i64 }

fn format(out: u8[>..]&, p: const Project&) { plod::format_fields(out, p); }

fn project_of(p: const db::Project&) -> Project { Project { id: p.id, name: p.name, owner: p.owner } }

struct Assigned { task: i64, assignee: i64 }

fn format(out: u8[>..]&, a: const Assigned&) { plod::format_fields(out, a); }

// The database lane's jobs: a use case each, with what it needs.
enum DbJob {
    Project { id: i64 },
    Assign { project: i64, task: i64, user: i64, assignee: i64 },
}

// What a route waits on: here, the reply to each job, with what its
// resume reads.
enum Use { None, Project, Assign }

struct St { use: Use = Use.None }

// The worker state: a connection of its own, for the route that queries
// in place, and the database lane.
struct App { conn: db::Conn&, db: plod::Lane<DbJob> }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        cx.scope("/v1") { v1(cx); };
    };
}

fn v1(cx) {
    cx.get("/in-place/projects/:id") {
        // Blocks the worker, and every connection it holds, for the query.
        let id = cx.param_int("id");
        let p, found = cx.app.conn.fetch_one<db::Project>("SELECT * FROM projects WHERE id = $1", [id]);
        guard found else { cx.fail(404, "project_not_found"); }
        cx.json(200, project_of(p));
    };
    cx.get("/projects/:id") { cx.ask(cx.app.db, DbJob.Project { id: cx.param_int("id") }, Use.Project); };
    cx.put("/projects/:id/tasks/:task/assignee") {
        let user = cx.header_req("X-User");
        let assignee = cx.query_int_req("user");
        // Returns at once; the reply comes to resume(u: Use.Assign, cx).
        cx.ask(cx.app.db, DbJob.Assign {
            project: cx.param_int("id"), task: cx.param_int("task"),
            user:    cx.int_of(user, "X-User"), assignee: assignee,
        }, Use.Assign);
    };
}

// The resume case functions: one per Use variant, called when the reply
// comes.
fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }

fn resume(u: Use.Project, cx) {
    let p = cx.answer<db::Project>();
    cx.json(200, project_of(p));
}

fn resume(u: Use.Assign, cx) { cx.json(200, cx.answer<Assigned>()); }
