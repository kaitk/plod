// What the tests of bodies read in pieces and responses sent in pieces
// share: the routes' waits and the case functions that resume them, which
// log what they saw, through plod::serve_one, and the helpers that read a
// response's fields and insert a route's own.
import std;
import http from "github.com/kaitk/goose-http@ebaf7e5746b363c35f2c405aa1518a08b13b5cef";
import plod from "../../";
import expect from "../";

enum Use { None, Upload, Export { rows: i64 }, Echo, Download }

struct St { use: Use = Use.None, size: i64 = 0, file: http::FileBody = http::FileBody { .. } }

// What the case function saw, in order: B and a piece's length, E, C.
struct App { log: u8[>..]& }

// A POST whose body starts with start, then letters, n bytes in all, with a
// Content-Length of length, or n when length is negative.
fn post(start: const u8[:], n: i64, length: i64 = -1) -> u8[>..] {
    var text = str("POST /up HTTP/1.1\r\nHost: x\r\nContent-Length: ", if length < 0 { n } else { length }, "\r\n\r\n");
    text.append(start);
    for i in n - start.len { text.push('a' + (i % 26) as u8); }
    return text;
}

fn resume(w: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

// A piece that starts with "fail" fails the route, and one that starts with
// "stop" answers it.
fn resume(w: Use.Upload, cx) {
    if cx.kind == http::BODY {
        format(cx.app.log, "B", cx.body.len, " ");
        cx.state.size += cx.body.len;
        if starts_with(cx.body, "fail") { plod::fail(cx, 422, "refused"); }
        if starts_with(cx.body, "stop") { plod::text(cx, 200, "stopped"); }
    } else if cx.kind == http::END {
        cx.app.log.append("E ");
        plod::text(cx, 201, str(cx.state.size));
    } else if cx.kind == http::CLOSED {
        cx.app.log.append("C ");
    }
}

// A row at each MORE, up to w.rows, and then the end; row 2 of 99 fails.
fn resume(w: Use.Export, cx) {
    if cx.kind == http::MORE {
        cx.state.size++;
        format(cx.app.log, "M", cx.state.size, " ");
        if w.rows == 99 && cx.state.size == 2 { plod::fail(cx, 500, "broken"); }
        plod::send(cx, str("row", cx.state.size, "\n"));
        if cx.state.size == w.rows { plod::end(cx); }
    } else if cx.kind == http::CLOSED {
        cx.app.log.append("C ");
    }
}

// Sends each piece of the body back as it comes.
fn resume(w: Use.Echo, cx) {
    if cx.kind == http::BODY {
        format(cx.app.log, "B", cx.body.len, " ");
        plod::send(cx, cx.body[..min(cx.body.len, 4)]);
    } else if cx.kind == http::END {
        cx.app.log.append("E ");
        plod::end(cx);
    } else if cx.kind == http::CLOSED {
        cx.app.log.append("C ");
    }
}

fn resume(w: Use.Download, cx) {
    format(cx.app.log, if cx.kind == http::MORE { "M " } else if cx.kind == http::CLOSED { "C " } else { "? " });
    plod::send_file(cx, cx.state.file);
}

// Receives with limit; "both" reads the body whole first, and "after" after.
fn upload(text: const u8[:], limit: i64 = 1 << 20, both: const u8[:] = "") -> u8[>..], u8[>..] {
    var log: u8[>..] = [];
    var app = App { log: log };
    let out = plod::serve_one(text, app, St { .. }, http::Config { max_body: 4 << 20, .. }) { cx =>
        if plod::resumed(cx) {
            resume(cx.state.use, cx);
        } else {
            if both == "first" { plod::body(cx); }
            plod::body_in_pieces(cx, limit, Use.Upload);
            if both == "after" { plod::body(cx); }
        }
    };
    return out, log;
}

// A response of rows rows, with a Content-Length of length, or chunked.
fn rows_of(text: const u8[:], rows: i64, length: i64 = -1) -> u8[>..], u8[>..] {
    var log: u8[>..] = [];
    var app = App { log: log };
    let out = plod::serve_one(text, app, St { .. }) { cx =>
        if plod::resumed(cx) {
            resume(cx.state.use, cx);
        } else {
            plod::begin(cx, 200, "text/csv", length, Use.Export { rows: rows });
        }
    };
    return out, log;
}

// The value of a response's field name, or "-" for none.
fn field_of(out: const u8[:], name: const u8[:]) -> const u8[:] {
    let at = find(out, str("\r\n", name, ": "));
    guard at >= 0 && at < find(out, "\r\n\r\n") else { return "-"; }
    let from = at + name.len + 4;
    return out[from..from + find(out[from..], "\r\n")];
}

// The route's own fields a file answer carries in these tests, inserted at
// the mark the answer began at, each insertion's result asserted.
fn insert_own_fields(cx, mark: i64) {
    assert(http::insert_field(cx.out, mark, "X-Content-Type-Options", "nosniff"));
    assert(http::insert_field(cx.out, mark, "Content-Disposition", "attachment; filename=\"f.txt\""));
    assert(http::insert_field(cx.out, mark, "Cache-Control", "no-store"));
}

// Whether out carries the fields insert_own_fields inserted.
fn own_fields(out: const u8[:], present: bool) {
    let nosniff = field_of(out, "X-Content-Type-Options");
    let disposition = field_of(out, "Content-Disposition");
    let cache = field_of(out, "Cache-Control");
    if present {
        assert(nosniff == "nosniff");
        assert(disposition == "attachment; filename=\"f.txt\"");
        assert(cache == "no-store");
    } else {
        assert(nosniff == "-" && disposition == "-" && cache == "-");
    }
}
