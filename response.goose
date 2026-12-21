// Reading what plod::serve_one returns, for tests: a module of its own, so
// that only a program that imports it needs goose-http's http.response.
//
//   import plod.response;
//
//   print(plod::response(out).shown());   // 201 {"id":1}
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import http.response;

// What serve_one returned, read by plod::response: the status, and the body
// whole, its chunks joined. plod::header reads a field.
struct Response { status: i64 = 0, head: http::ResponseReader = http::ResponseReader { .. }, body: u8[>..] = [] }

// The response in bytes; head_request says it answers a HEAD, whose
// Content-Length no body follows. Bytes that aren't one whole response, as
// when a failure cut it short, end the program: a test of those compares
// them itself. What follows a 101 is left out.
fn response(bytes: const u8[:], head_request: bool = false) -> Response {
    var r = Response { head: http::ResponseReader { head_request: head_request, .. } };
    var at = 0;
    loop {
        var part = http::read_part(r.head, bytes[at..]);
        at += part.used;
        if part.kind == http::RESPONSE_MORE { part = http::read_closed(r.head); }
        if part.kind == http::RESPONSE_BODY { r.body.append(part.data); }
        let ended = part.kind == http::RESPONSE_END;
        if part.kind == http::RESPONSE_ERROR || (ended && at < bytes.len && r.head.status != 101) {
            print("plod::response: not one whole response: ", if ended { "more follows" } else { r.head.error }, "\n",
                  bytes);
            assert(false);
        }
        if ended { break; }
    }
    r.status = r.head.status;
    return r;
}

// The response's field name, compared ignoring case, and whether it has it;
// the first, if it repeats.
fn header(r: const Response&, name: const u8[:]) -> const u8[:], bool { return http::header(r.head, name); }

// r, a Response, as a golden file shows it: its status, and its body if it
// has one. Untyped, to take a fresh response as well as a variable. Not a
// format overload: one in this namespace would hide the program's own from
// plod::format_fields.
fn shown(r) -> u8[>..] {
    return if r.body.len > 0 { str(r.status, " ", r.body) } else { str(r.status) };
}
