// Server-Sent Events woken by worker mail. POST /notes asks the notes lane
// to keep a note, which it appends to a journal file, as a database's writer
// commits a row, and then mails each worker that has a stream once. That
// worker's mail function wakes its own streams with http::wake, which takes
// no slot of its box, and each stream sends what the journal holds past the
// last note it sent, each with its id. GET /events streams them, and a
// comment every 15 seconds. A stream that misses a wake, as when its
// worker's box was full, sends the note at its next wake or heartbeat.
//
//   goose build -o build/examples/worker-mail examples/worker-mail/main.goose
//   JOURNAL=build/notes.txt build/examples/worker-mail 8080
//   curl -N localhost:8080/events &
//   curl -d 'first note' localhost:8080/notes
import std;
import os;
import http from "github.com/kaitk/goose-http@v0.8.11";
import plod from "../../";

// The lane's jobs: a worker to mail after each note, and a note to keep.
enum Notes { Listen { worker: http::MailAddress }, Add { text: u8[..64] } }

enum Use { None, Notes, Stream }

// A stream's progress: the notes it has sent.
struct St { use: Use = Use.None, sent: i64 = 0 }

// What main hands each worker.
struct Setup { journal: u8[..1024], notes: plod::Lane<Notes, Use> }

// The worker's own: whether the lane mails it yet, and the addresses of the
// streams it serves, which its mail function wakes. Each stream holds one of
// the worker's Config.max_waiting timers: the bound leaves the rest to other
// waits.
struct App { setup: Setup, listening: bool = false, streams: http::MailAddress[..64] = [] }

// The lane's own: the notes kept so far, and the workers it mails.
struct Keeper { journal: u8[..1024], kept: i64 = 0, workers: http::MailAddress[>..] = [] }

struct Added { id: i64 }

struct Listening { workers: i64 }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        // The worker's first stream gives the lane its address, before the
        // stream reads the journal, so a note kept after the read wakes it.
        cx.get("/events") {
            if cx.app.listening {
                stream(cx);
            } else {
                cx.ask(cx.app.setup.notes, Notes.Listen { worker: http::worker_address() });
            }
        };
        cx.post("/notes") {
            let text = plod::body(cx, 64);
            guard text.len > 0 && find(text, "\n") < 0 else { cx.fail(422, "one_line"); }
            var t: u8[..64] = "";
            t.append(text);
            cx.ask(cx.app.setup.notes, Notes.Add { text: t });
        };
    };
}

// Begins the stream, sends the notes kept so far, and waits; past the
// worker's bound, 503 with Retry-After, before the stream's head.
fn stream(cx) {
    guard cx.app.streams.len < cx.app.streams.cap else { cx.unavailable(); }
    cx.sse_begin(Use.Stream);
    if cx.out.head { return; }
    cx.sse_retry(2000);
    catch_up(cx);
    cx.app.streams.push(cx.pause(15000));
}

// Sends each note the journal holds past the last one the stream sent, with
// its line number as its id.
fn catch_up(cx) {
    var text: u8[>..] = [];
    read_file(cx.app.setup.journal, text);
    var id = 0;
    for line in split(text, '\n') {
        if line.len > 0 {
            id++;
            if id > cx.state.sent { cx.sse_event("note", line, str(id)); }
        }
    }
    cx.state.sent = id;
}

// Mail to the worker's own address: a note was kept. Wakes every stream the
// worker serves.
fn mail(app: App&, tag: i32, data: const u8[:]) {
    for to in app.streams { http::wake(to, 0); }
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }
fn resume(u: Use.Notes, cx) { resume(cx.job<Notes>(), cx); }

fn resume(u: Notes.Listen, cx) {
    cx.app.listening = true;
    stream(cx);
}

fn resume(u: Notes.Add, cx) { cx.json_bytes(201, str("{\"id\":", cx.answer<Added>().id, "}")); }

// A wake catches up, and a heartbeat sends a comment first; each waits
// again. A client that goes takes its stream's address out.
fn resume(u: Use.Stream, cx) {
    if cx.kind == http::CLOSED {
        let at = cx.out.stream.later;
        let all = cx.app.streams.len;
        for i in all {
            if same(cx.app.streams[i], at) {
                cx.app.streams[i] = cx.app.streams[all - 1];
                cx.app.streams.pop();
                break;
            }
        }
    } else {
        if cx.kind == http::TIMEOUT { cx.sse_comment(); }
        catch_up(cx);
        cx.pause(15000);
    }
}

fn same(a: http::MailAddress, b: http::MailAddress) -> bool { a.key == b.key && a.box.slot == b.box.slot }

fn run(u: Notes.Listen, k: Keeper&, a) {
    var known = false;
    for w in k.workers { if same(w, u.worker) { known = true; } }
    if !known { k.workers.push(u.worker); }
    a.reply_value(Listening { workers: k.workers.len });
}

// Keeps the note, then mails each worker once. A worker whose box is full
// misses this mail, and its streams send the note with the next one.
fn run(u: Notes.Add, k: Keeper&, a) {
    guard append_file(k.journal, str(u.text, "\n")) else { a.fail(500, "not_kept"); }
    k.kept++;
    for w in k.workers { http::mail_send(w, 0, ""); }
    a.reply_value(Added { id: k.kept });
}

thread_fn keeper(box: http::Box, jobs: plod::Jobs<Notes>, journal: u8[..1024]) {
    var k = Keeper { journal: journal };
    var text: u8[>..] = [];
    read_file(journal, text);
    for line in split(text, '\n') { if line.len > 0 { k.kept++; } }
    plod::lane(box, jobs) { u, a => run(u, k, a); };
}

thread_fn worker(cfg: http::Config, setup: Setup) {
    var app = App { setup: setup };
    http::exit_on_error(plod::serve(cfg, app, St { .. }, handle, resume, mail));
}

fn main() {
    var path: u8[>..] = [];
    if !env("JOURNAL", path) { path.append("notes.txt"); }
    guard path.len <= 1024 else { write_stderr("JOURNAL is too long\n"); exit(2); }
    var journal: u8[..1024] = "";
    journal.append(path);
    let notes = plod::lane_open<Notes>(http::LaneConfig { .. }, Use.Notes, journal, keeper);
    defer plod::lane_stop(notes);
    // The streams wait as http::later does, so the loop needs a box.
    plod::run(http::Config { workers: 2, mail_slots: 64, max_waiting: 256, .. },
              Setup { journal: journal, notes: notes }, worker);
}
