// The application's entry: the program's types, the writer lane's jobs, and
// the routes. main.goose imports it to serve, and each test imports it as a
// package, `import app from "../../";`, as a test can't import main.goose.
import std;
import http;
import plod;
import .middleware;
import projects.routes;
import entries.routes;

// The writer lane's jobs, and the route that asks for each.
enum Writes {
    EntryCreate { input: entries::CreateInput },   // entries::create
}

// What a route waits on: the reply to each job, named after it.
enum Use { None, EntryCreate }

struct St { use: Use = Use.None }

// What the writer lane's thread owns, in place of the database's tables.
struct Writer { entries: entries::Entry[>..]&, members: const entries::Member[:] }

// The projects stand in for a database in the worker's memory; the entries
// are the writer lane's, which the routes ask by mail.
struct App { projects: projects::Project[>..]&, writer: plod::Lane<Writes> }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        cx.scope("/projects") { projects::routes(cx); };
        cx.scope("/entries") { authenticate(cx) { user => entries::routes(cx, user); }; };
    };
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }
