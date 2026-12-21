// docs/tutorial/11-waiting.md and 16-testing.md: the database lane's jobs,
// played without a thread, and the routes with their jobs, answered without a
// socket or threads. scripts/test.sh runs it through TinyCC:
//
//   goose docs/tutorial/11-waiting/test.goose
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../../";
import plod.response;
import db from "../db/";
import .database;
import .app;

// What the lane replied: "answered", or the refusal's status and code.
fn expect(p: plod::Played, want: const u8[:]) {
    let status, code = p.refusal();
    let got = if status == 0 { str("answered") } else { str(status, " ", code) };
    if got != want { print("got:  ", got, "\nwant: ", want); assert(false); }
}

fn expect(got: const u8[:], want: const u8[:]) {
    if got != want { print("got:  ", got, "\nwant: ", want); assert(false); }
}

fn assignee(c: db::Conn&, task: i64) -> i64 {
    let ts = c.fetch_all<db::Task>("SELECT * FROM tasks WHERE project = $1 ORDER BY id", [1]);
    return ts[task - 1].assignee;
}

fn main() {
    // A lane of one box of the test's own and no thread: nothing takes from
    // it but the test.
    let box, e = http::mail_open(2, 256);
    http::exit_on_error(e);
    var c = db::open(0);
    var app = App { conn: c, db: plod::lane_of<DbJob>(box, Use.Db) };

    // The use cases, played as the lane runs them, on the test's connection.
    expect(app.db.play(DbJob.Assign { project: 1, task: 3, user: 1, assignee: 2 }) { u, a => run(u, c, a); },
           "answered");
    assert(assignee(c, 3) == 2);
    expect(app.db.play(DbJob.Assign { project: 1, task: 2, user: 1, assignee: 3 }) { u, a => run(u, c, a); },
           "409 assignee_not_a_member");
    assert(assignee(c, 2) == 0);

    // The whole route: the job it sends runs on the test's connection, and
    // its reply comes back to the route.
    fn answer(text: const u8[:]) -> u8[>..] {
        let out = plod::serve_one(text, app, St { .. }, handle, resume) { p =>
            app.db.play_sent(p) { u, a => run(u, c, a); };
        };
        return plod::response(out).shown();
    }

    let assign = "/v1/projects/1/tasks/4/assignee?user=2";
    expect(answer(plod::request("PUT", assign)), "400 {\"error\":\"invalid_parameter\",\"detail\":\"X-User: required\"}");
    expect(answer(plod::request("PUT", assign, "X-User: 3\r\n")), "403 {\"error\":\"not_a_member\"}");
    assert(assignee(c, 4) == 0);
    expect(answer(plod::request("PUT", assign, "X-User: 1\r\n")), "200 {\"task\":4,\"assignee\":2}");
    assert(assignee(c, 4) == 2);

    expect(answer(plod::request("GET", "/v1/projects/9")), "404 {\"error\":\"project_not_found\"}");
    // A route that doesn't wait.
    expect(answer(plod::request("GET", "/v1/in-place/projects/1")), "200 {\"id\":1,\"name\":\"goose\",\"owner\":1}");

    // What run can't show here, given by the test: no reply in time, and a
    // refusal the test's database never gives.
    fn given(wakes: const plod::Wake[:]) -> u8[>..] {
        let text = plod::request("PUT", assign, "X-User: 1\r\n");
        return plod::response(plod::serve_one(text, app, St { .. }, wakes, handle, resume)).shown();
    }

    expect(given([plod::Wake { timeout: true }]), "504 {\"error\":\"timeout\"}");
    let job = DbJob.Assign { project: 1, task: 4, user: 1, assignee: 2 };
    let down = app.db.play(job) { u, a => a.fail(503, "database_down"); };
    expect(given([down.wake()]), "503 {\"error\":\"database_down\"}");

    // Nothing ran those two jobs: they fill the box's two slots, and the next
    // route finds it full.
    expect(answer(plod::request("GET", "/v1/projects/1")), "503 {\"error\":\"unavailable\"}");
    print("11-waiting: ok");
}
