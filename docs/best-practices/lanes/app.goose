// The application's entry: the program's types, each lane's jobs, and the
// routes. main.goose imports it to serve, and a test imports it as a
// package, `import app from "../../";`, as a test can't import main.goose.
import std;
import http;
import plod;
import entries.routes;
import reports.routes;
import auth.routes;

// Each lane's jobs: a use case each, and the route that asks for it, a
// route's jobs together and in the order they run.
enum Writes {
    EntryCreate { input: entries::CreateInput },   // entries::create
    AuthSession { user: i64 },                     // auth::sign_in, after the password
}
enum Reports { ReportTotals { project: i64, ms: i64 } }               // reports::project
enum Hashes { AuthPassword { email: u8[..64], password: u8[..64] } }  // auth::sign_in

// What a route waits on: the reply to each job, named after it, with the
// fields its resume reads, or None.
enum Use { None, EntryCreate, AuthSession, ReportTotals, AuthPassword }

struct St { use: Use = Use.None }

// What each lane's thread owns: the writer's tables, the rows the reports
// read, and the users the hasher checks.
struct Writer { entries: entries::Entry[>..]&, sessions: auth::Session[>..]& }
struct Reader { entries: const entries::Entry[:] }
struct Hasher { users: const auth::User[:] }

// The lanes the routes send their jobs to: plod::ask takes a lane's least
// busy thread, and only that lane's jobs.
struct App { writer: plod::Lane<Writes>, reports: plod::Lane<Reports>, hasher: plod::Lane<Hashes> }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        cx.scope("/auth") { auth::routes(cx); };
        cx.scope("/entries") { entries::routes(cx); };
        cx.scope("/reports") { reports::routes(cx); };
    };
}

// A later call with nothing awaited. Each job's resume is in its domain.
fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }
