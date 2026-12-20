// The database lane: a run case function per job, which does the job start
// to end on the lane's thread, with plain blocking calls, and the thread
// that owns the connection. test.goose plays them without HTTP.
import std;
import http;
import plod;
import db;
import .app;

fn run(u: DbJob.Project, c: db::Conn&, a) {
    let p, found = c.fetch_one<db::Project>("SELECT * FROM projects WHERE id = $1", [u.id]);
    guard found else { a.fail(404, "project_not_found"); }
    a.reply_value(p);
}

// Assigns a task, for a user who is a member of its project, to another
// member: four statements in one transaction.
fn run(u: DbJob.Assign, c: db::Conn&, a) {
    c.begin();

    // The project exists.
    let p, found = c.fetch_one<db::Project>("SELECT * FROM projects WHERE id = $1", [u.project]);
    guard found else { c.rollback(); a.fail(404, "project_not_found"); }

    // The user asking is one of its members, and so is the assignee.
    let m, member = c.fetch_one<db::Member>("SELECT * FROM members WHERE project = $1 AND user = $2", [u.project, u.user]);
    guard member else { c.rollback(); a.fail(403, "not_a_member"); }
    let n, assignable = c.fetch_one<db::Member>("SELECT * FROM members WHERE project = $1 AND user = $2", [u.project, u.assignee]);
    guard assignable else { c.rollback(); a.fail(409, "assignee_not_a_member"); }

    // The task is in the project: the update changes one row, or none.
    let rows = c.execute("UPDATE tasks SET assignee = $1 WHERE id = $2 AND project = $3", [u.assignee, u.task, u.project]);
    guard rows == 1 else { c.rollback(); a.fail(404, "task_not_found"); }

    c.commit();
    a.reply_value(Assigned { task: u.task, assignee: u.assignee });
}

// The lane's thread: it owns the connection, and takes jobs from its box one
// at a time, until main stops the lane and every job queued before is done.
thread_fn database(box: http::Box, jobs: plod::Jobs<DbJob>, delay_ms: i64) {
    var c = db::open(delay_ms);
    plod::lane(box, jobs) { u, a => run(u, c, a); };
}
