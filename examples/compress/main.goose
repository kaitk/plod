// Answers compressed by the request's Accept-Encoding: a service's event log
// behind plod::compressed, which only a program that imports
// plod.compression builds with, and goose-compress with it. Under /v1, with
// goose-http's defaults, a listing of 256 bytes or more comes compressed; one
// event, an error, or /health is too short for it. /v1/export sends the
// events in pieces, compressed as they go. /archive serves the same events with options
// of its own.
//
//   goose build -o build/examples/compress examples/compress/main.goose
//   build/examples/compress 8080
//   curl -s --compressed -D - 'localhost:8080/v1/events?limit=100'
//   curl -s --compressed -D - 'localhost:8080/v1/export?limit=1000'
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import compress from "github.com/kaitk/goose-compress@v0.1.7";
import plod from "../../";
import plod.compression;

// The log holds this many events, made up from their ids.
let EVENTS: i64 = 1000;

struct Event { id: i64 }

fn format(out: u8[>..]&, e: const Event&) {
    format(out, "{\"id\":", e.id, ",\"level\":\"", if e.id % 10 == 0 { "warn" } else { "info" },
           "\",\"message\":\"disk check on node-", e.id % 8, "\"}");
}

// The first limit events, as a JSON array.
struct Listing { limit: i64 }

fn format(out: u8[>..]&, l: const Listing&) {
    out.push('[');
    for i in l.limit {
        if i > 0 { out.push(','); }
        format(out, Event { id: i + 1 });
    }
    out.push(']');
}

// The archive's options: gzip and deflate at level 9, their smallest and
// slowest, and no zstd. Only zstd can be turned off: gzip and deflate are
// always offered, and the request's Accept-Encoding picks among the codings
// left.
let ARCHIVE = http::Compression { level: 9, zstd: false, .. };

fn handle(cx) {
    cx.timed() {
        cx.routes() { cx =>
            cx.get("/health") { cx.text(200, "ok"); };
            // goose-http's defaults: level 1, zstd offered, from 256 bytes.
            cx.scope("/v1") { cx.compressed() { cx => events(cx); }; };
            cx.scope("/archive") { cx.compressed(ARCHIVE) { cx => events(cx); }; };
        };
    };
}

// The routes under /v1 and /archive.
fn events(cx) {
    cx.get("/events") {
        var limit, has_limit = cx.query_int("limit");
        if !has_limit { limit = 50; }
        guard limit >= 0 && limit <= EVENTS else { cx.fail(400, "invalid_limit"); }
        cx.json(200, Listing { limit: limit });
    };
    cx.get("/export") {
        var limit, has_limit = cx.query_int("limit");
        if !has_limit { limit = EVENTS; }
        guard limit >= 0 && limit <= EVENTS else { cx.fail(400, "invalid_limit"); }
        cx.begin(200, "application/x-ndjson", -1, Use.Export { limit: limit });
    };
    cx.get("/events/:id") {
        let id = cx.param_int("id");
        guard id >= 1 && id <= EVENTS else { cx.fail(404, "event_not_found"); }
        cx.json(200, Event { id: id });
    };
}

// The export's events sent at each MORE.
let EXPORT_PIECE: i64 = 100;

enum Use {
    None,
    Export { limit: i64 },
}

struct St {
    use:  Use = Use.None,
    next: i64 = 0,   // the export's next event
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }

// The next events of the export, a line each, and the end after the last.
// It runs outside plod::compressed: the response keeps the coding it began
// with.
fn resume(u: Use.Export, cx) {
    guard cx.kind == http::MORE else { return; }   // CLOSED: the state holds nothing to release
    var piece: u8[>..] = [];
    let end = min(cx.state.next + EXPORT_PIECE, u.limit);
    while cx.state.next < end {
        cx.state.next++;
        format(piece, Event { id: cx.state.next });
        piece.push('\n');
    }
    cx.send(piece);
    if cx.state.next == u.limit { cx.end(); }
}

thread_fn worker(cfg: http::Config) {
    var none = plod::NoState { .. };
    http::exit_on_error(plod::serve(cfg, none, St { .. }, handle, resume));
}

fn main() {
    plod::run(http::Config { .. }, worker);
}
