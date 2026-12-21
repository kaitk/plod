// The program: each lane's jobs, what a route waits with, what each lane's
// thread owns, and the routes. As spike 10's app.goose, with an enum per
// lane in place of the one Use.
import std;
import http;
import plod;
import .entries;
import .reports;
import .auth;

// Each lane's use cases: the jobs its threads run.
enum Writes {
    EntryCreate { project: i64, started: i64, stopped: i64 },   // entries::create
    AuthSession { user: i64 },                                  // auth::sign_in, after the password
}
enum Reports { ReportTotals { project: i64 } }                  // reports::project
enum Hashes { AuthPassword { email: u8[..64], password: u8[..64] } }   // auth::sign_in

// The reply a route waits on: one variant per job, None first. The package
// once kept a mark per lane here (README.md).
enum Use { None, EntryCreate, ReportTotals { project: i64 }, AuthPassword, AuthSession }

struct St { use: Use = Use.None }

// What each lane's thread owns: the writer's tables, the rows the reports
// read, and the users the hasher checks.
struct Writer { entries: entries::Entry[>..]&, sessions: auth::Session[>..]& }
struct Reader { entries: const entries::Entry[:] }
struct Hasher { users: const auth::User[:] }

struct App { writer: plod::Lane<Writes>, reports: plod::Lane<Reports>, hasher: plod::Lane<Hashes> }

fn handle(cx) {
    plod::routes(cx) { cx =>
        if plod::on(cx, "GET", "/health") {
            plod::text(cx, 200, "ok");
        } else {
            plod::scope(cx, "/auth") { plod::route(cx) { auth::routes(cx); }; };
            plod::scope(cx, "/entries") { plod::route(cx) { entries::routes(cx); }; };
            plod::scope(cx, "/reports") { plod::route(cx) { reports::routes(cx); }; };
            plod::otherwise(cx);
        }
    };
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }
