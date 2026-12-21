// Server-Sent Events woken by worker mail. POST /notes asks the notes lane
// to keep a note, which it appends to a journal file, as a database's writer
// commits a row, and then mails each worker that serves streams. The
// worker's mail function wakes the streams that wait, once each, and
// forgets them: each stream gives its address again when it waits again, so
// a burst of notes wakes it once, and a stream that has gone is forgotten
// at the next note. A woken stream sends what the journal holds past its
// place, a batch at a time, each note with an id, its end in the journal,
// which a client sends back as Last-Event-ID when it reconnects. GET
// /events streams them, with a comment every HEARTBEAT milliseconds (15000
// unless the environment says), which also catches up a stream that missed
// a wake, as when its worker's box was full.
//
//   goose build -o build/examples/worker-mail examples/worker-mail/main.goose
//   JOURNAL=build/notes.txt build/examples/worker-mail 8080
//   curl -N localhost:8080/events &
//   curl -d 'first note' localhost:8080/notes
import std;
import os;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";

// The lane's jobs: a worker to mail after each note, and a note to keep.
enum Notes { Listen { worker: http::MailAddress }, Add { text: u8[..64] } }

enum Use { None, Notes, Stream }

// A stream's place in the journal, and its address while it waits.
struct St { use: Use = Use.None, at: i64 = 0, to: http::MailAddress = http::MailAddress { .. } }

// What main hands each worker and the lane: the journal, and its size.
struct Journal { path: u8[..1024], bytes: i64 = 0 }

struct Setup { journal: Journal, heartbeat: i64, notes: plod::Lane<Notes, Use> }

// The most streams a worker serves: each holds one of its
// Config.max_waiting timers while it waits, and the bound leaves the rest
// to other waits.
let MOST_STREAMS = 64;

// The worker's own: whether the lane mails it yet, how many streams it
// serves, and the addresses of those that wait, which its mail function
// wakes.
struct App {
    setup:     Setup,
    listening: bool                    = false,
    open:      i64                     = 0,
    waiting:   http::MailAddress[..64] = [],
}

// The lane's own: the journal, whether an append failed, after which the
// journal's size is unknown, and the workers it mails.
struct Keeper { journal: Journal, broken: bool = false, workers: http::MailAddress[>..] = [] }

// The journal's most bytes, past which a note is refused.
let MOST_JOURNAL: i64 = 1 << 20;

// The most bytes of the journal a stream reads at once.
let BATCH: i64 = 4096;

struct Added { id: i64 }

struct Listening { workers: i64 }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        // The worker's first stream gives the lane its address, before the
        // stream reads the journal, so a note kept after the read wakes it.
        // The request's fields are read here: a later call has none.
        cx.get("/events") {
            cx.state.at = last_seen(cx);
            if cx.app.listening {
                stream(cx);
            } else {
                cx.ask(cx.app.setup.notes, Notes.Listen { worker: http::worker_address() });
            }
        };
        cx.post("/notes") {
            let text = plod::body(cx, 64);
            guard text.len > 0 && find(text, "\n") < 0 && find(text, "\r") < 0 else { cx.fail(422, "one_line"); }
            var t: u8[..64] = "";
            t.append(text);
            cx.ask(cx.app.setup.notes, Notes.Add { text: t });
        };
    };
}

// Begins the stream from its place, and sends what the journal holds past
// it; past the worker's bound, 503 with Retry-After, before the stream's
// head.
fn stream(cx) {
    guard cx.app.open < MOST_STREAMS else { cx.unavailable(); }
    cx.sse_begin(Use.Stream);
    if cx.out.head { return; }
    cx.app.open++;
    cx.sse_retry(2000);
    go_on(cx);
}

// Where the client's Last-Event-ID says it got to: the end of a note in the
// journal. Any other value starts from the journal's start; a journal that
// can't be read answers 503, rather than send every note again.
fn last_seen(cx) -> i64 {
    let id, found = cx.header("Last-Event-ID");
    guard found else { return 0; }
    let at, ok = parse_int(id);
    guard ok && at > 0 else { return 0; }
    var before: u8[>..] = [];
    let n = read_file(cx.app.setup.journal.path, at - 1, 1, before);
    guard n >= 0 else { cx.unavailable(); }
    guard n == 1 && before[0] == '\n' else { return 0; }
    return at;
}

// Sends the next batch, and waits once the stream has caught up; after a
// batch, the handler gets MORE once the client has taken it, and reads on.
fn go_on(cx) {
    guard caught_up(cx) else { return; }
    let to = cx.pause(cx.app.setup.heartbeat);
    cx.state.to = to;
    for w in cx.app.waiting { if same(w, to) { return; } }
    if cx.app.waiting.len < cx.app.waiting.cap { cx.app.waiting.push(to); }
}

// Sends each whole note in the next BATCH bytes of the journal past the
// stream's place, and moves its place past them. True when there was none,
// or the read failed: the next wake or heartbeat tries again from the same
// place. A file read per wake keeps the example short: a real store would
// keep its recent tail in memory.
fn caught_up(cx) -> bool {
    var text: u8[>..] = [];
    let n = read_file(cx.app.setup.journal.path, cx.state.at, BATCH, text);
    guard n > 0 else { return true; }
    var from = 0;
    for b, i in text {
        if b == '\n' {
            cx.sse_event("note", text[from..i], str(cx.state.at + i + 1));
            from = i + 1;
        }
    }
    cx.state.at += from;
    return from == 0;
}

// Mail to the worker's own address: a note was kept. Wakes each stream that
// waits, once, and forgets them until they wait again.
fn mail(app: App&, tag: i32, data: const u8[:]) {
    for to in app.waiting { http::wake(to, 0); }
    app.waiting.clear();
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }
fn resume(u: Use.Notes, cx) { resume(cx.job<Notes>(), cx); }

fn resume(u: Notes.Listen, cx) {
    cx.app.listening = true;
    stream(cx);
}

fn resume(u: Notes.Add, cx) { cx.json_bytes(201, str("{\"id\":", cx.answer<Added>().id, "}")); }

// A wake, or MORE, catches up; a heartbeat sends a comment, and the stream
// pauses again only at the MORE that says the client took it, so a client
// that stops reading, as an HTTP/2 stream whose window stays shut, isn't
// sent heartbeats without bound. A client
// that goes, or a pause past Config.max_waiting, which Plod cuts, gives
// CLOSED: the stream's count and address go. The stream never ends itself,
// which would give no CLOSED.
fn resume(u: Use.Stream, cx) {
    if cx.kind == http::CLOSED {
        cx.app.open--;
        let all = cx.app.waiting.len;
        for i in all {
            if same(cx.app.waiting[i], cx.state.to) {
                cx.app.waiting[i] = cx.app.waiting[all - 1];
                cx.app.waiting.pop();
                break;
            }
        }
        return;
    }
    if cx.kind == http::TIMEOUT {
        cx.sse_comment("heartbeat");
        return;
    }
    go_on(cx);
}

fn same(a: http::MailAddress, b: http::MailAddress) -> bool { a.key == b.key && a.box.slot == b.box.slot }

fn run(u: Notes.Listen, k: Keeper&, a) {
    var known = false;
    for w in k.workers { if same(w, u.worker) { known = true; } }
    if !known { k.workers.push(u.worker); }
    a.reply_value(Listening { workers: k.workers.len });
}

// Keeps the note, then mails each worker once. A worker whose box is full
// misses this mail, and its streams send the note at their next wake or
// heartbeat. An append that fails may have written part of the note, so
// the lane keeps no more: a note's id is where it ends.
fn run(u: Notes.Add, k: Keeper&, a) {
    let line = str(u.text, "\n");
    guard !k.broken else { a.fail(500, "not_kept"); }
    guard k.journal.bytes + line.len <= MOST_JOURNAL else { a.fail(507, "journal_full"); }
    guard append_file(k.journal.path, line) else {
        k.broken = true;
        a.fail(500, "not_kept");
    }
    k.journal.bytes += line.len;
    for w in k.workers { http::mail_send(w, 0, ""); }
    a.reply_value(Added { id: k.journal.bytes });
}

// Whether text is whole notes, each ended by a newline, of at most BATCH
// bytes with it.
fn whole_notes(text: const u8[:]) -> bool {
    var from: i64 = 0;
    for b, i in text {
        if b == '\n' {
            guard i + 1 - from <= BATCH else { return false; }
            from = i + 1;
        }
    }
    return from == text.len;
}

thread_fn keeper(box: http::Box, jobs: plod::Jobs<Notes>, journal: Journal) {
    var k = Keeper { journal: journal };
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
    var journal = Journal { path: "" };
    journal.path.append(path);
    // A journal that's there but can't be read would have the lane append
    // past notes the streams can't count.
    if file_exists(path) {
        var text: u8[>..] = [];
        let n = read_file(path, 0, MOST_JOURNAL + 1, text);
        guard n >= 0 else { write_stderr("JOURNAL can't be read\n"); exit(2); }
        guard n <= MOST_JOURNAL else { write_stderr("JOURNAL is past its most bytes\n"); exit(2); }
        // A note cut short, as by an append that failed, would run into the
        // next, and one longer than BATCH would hold a stream in place.
        guard whole_notes(text) else { write_stderr("JOURNAL ends in part of a note, or has one too long\n"); exit(2); }
        journal.bytes = n;
    } else {
        // An empty journal, so a stream that reconnects before the first
        // note reads it from the start, rather than fail to read it.
        guard write_file(path, "") else { write_stderr("JOURNAL can't be made\n"); exit(2); }
    }
    var heartbeat: i64     = 15000;
    var beat:      u8[>..] = [];
    if env("HEARTBEAT", beat) {
        let ms, ok = parse_int(beat);
        guard ok && ms > 0 else { write_stderr("HEARTBEAT is not a number of milliseconds\n"); exit(2); }
        heartbeat = ms;
    }
    let notes = plod::lane_open<Notes>(http::LaneConfig { .. }, Use.Notes, journal, keeper);
    defer plod::lane_stop(notes);
    // The streams wait as http::later does, so the loop needs a box, and
    // each worker an address.
    plod::run(http::Config { workers: 2, mail_slots: 64, max_waiting: 256, .. },
              Setup { journal: journal, heartbeat: heartbeat, notes: notes }, worker);
}
