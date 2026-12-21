// Group commit with plod::after_pass: each POST /notes writes its note into
// the open transaction, beginning one if none is open, and waits for the end
// of the worker's pass. The first WAKE of the pass commits every note written
// in it with one append to the journal, and each note is answered 201 only
// after its commit, or 500 if the commit failed. A database's BEGIN and
// COMMIT go where begin and settle are below; the open transaction and its
// generation live in App, the worker's own.
//
//   goose build -o build/examples/group-commit examples/group-commit/main.goose
//   JOURNAL=build/notes.txt build/examples/group-commit 8080
//   curl -s -d 'first note' localhost:8080/notes
import std;
import os;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";

enum Use { None, Written }

// The request's note, and the transaction it went into.
struct St { use: Use = Use.None, id: i64 = 0, gen: i64 = 0 }

// The worker's journal and its open transaction: the notes written since it
// began, and its generation. failed is the last generation whose commit
// failed.
struct App {
    journal: u8[..1024]  = "",
    pending: u8[..65536] = "",
    open:    bool        = false,
    gen:     i64         = 0,
    failed:  i64         = -1,
    notes:   i64         = 0,
    commits: i64         = 0,
}

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        cx.post("/notes") {
            let text = plod::body(cx, 1024);
            guard text.len > 0 && find(text, "\n") < 0 else { cx.fail(422, "one_line"); }
            // Before the write: with no room to wait, the route fails with 503
            // and has written nothing.
            cx.after_pass(Use.Written);
            // A note that won't fit commits the open transaction first.
            if cx.app.pending.len + text.len + 1 > cx.app.pending.cap { settle(cx.app, cx.app.gen); }
            begin(cx.app);
            cx.app.pending.append(text);
            cx.app.pending.append("\n");
            cx.app.notes++;
            cx.state.gen = cx.app.gen;
            cx.state.id = cx.app.notes;
        };
        cx.get("/notes") {
            var text: u8[>..] = [];
            read_file(cx.app.journal, text);
            cx.text(200, text);
        };
        cx.get("/stats") {
            cx.json_bytes(200, str("{\"notes\":", cx.app.notes, ",\"commits\":", cx.app.commits, "}"));
        };
    };
}

// BEGIN, unless a transaction is open already.
fn begin(app: App&) {
    guard !app.open else { return; }
    app.open = true;
    app.gen++;
}

// COMMIT gen's transaction, if it's still open: the first call of the pass
// commits, and the rest find it done.
fn settle(app: App&, gen: i64) {
    guard app.open && app.gen == gen else { return; }
    app.open = false;
    app.commits++;
    if !append_file(app.journal, app.pending) { app.failed = gen; }
    app.pending.clear();
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }

// Every event settles the note's transaction: a client that goes, or a
// TIMEOUT, must not leave it open.
fn resume(u: Use.Written, cx) {
    settle(cx.app, cx.state.gen);
    guard cx.kind != http::CLOSED else { return; }
    guard cx.app.failed != cx.state.gen else { cx.fail(500, "not_committed"); }
    cx.json_bytes(201, str("{\"id\":", cx.state.id, "}"));
}

thread_fn worker(cfg: http::Config, journal: u8[..1024]) {
    var app = App { journal: journal };
    http::exit_on_error(plod::serve(cfg, app, St { .. }, handle, resume));
}

fn main() {
    var path: u8[>..] = [];
    if !env("JOURNAL", path) { path.append("notes.txt"); }
    guard path.len <= 1024 else { write_stderr("JOURNAL is too long\n"); exit(2); }
    var journal: u8[..1024] = "";
    journal.append(path);
    // after_pass waits as http::later does, so the loop needs a box.
    let cfg = http::Config { workers: 1, mail_slots: 64, max_waiting: 1024, .. };
    plod::run(cfg, journal, worker);
}
