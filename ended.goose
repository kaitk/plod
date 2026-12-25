// What a program learns of each request once it has ended, for its metrics
// and its access log: the forms of serve that take a function for it, ended,
// after handle, resume, and mail (docs/reference.md, "Ended requests").
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@v0.8.28";

// A request that has ended, as ended gets it. Its slices last until ended
// returns.
struct Ended {
    // The method, or "_OTHER" for one http::known_method doesn't know, so
    // that a client can't make up values for a metric's label.
    method: const u8[:],
    // The pattern of the route that took the request, with those of the
    // scopes around it, as "/v1/projects/:id", and never the path that was
    // asked. "" when no route did, as for a 404 or a 405, or an answer from
    // middleware before the routes.
    route: const u8[:],
    // 0 for a client that went before an answer began.
    status: i32,
    // The bytes of the answer, its head included, as the handler wrote them,
    // before HTTP/2's or HTTP/3's framing and TLS.
    sent: i64,
    // From the handler's first call to its answer's end, in nanoseconds.
    ns: i64,
    // The client got no whole answer: the route failed with its response
    // begun, or the connection closed first. An upgraded connection's end is
    // never one.
    cut: bool,
}

// What the worker keeps of a request until it ends: read says that the
// request's body has ended.
struct Note { method: u8[..8] = "", route: i32 = 0, read: bool = false, sent: i64 = 0, began: i64 = 0 }

// Each worker's notes, found by Exchange.note, so that a program without
// ended keeps none.
reusable var notes: Note[>..] = [];

// The patterns this worker's requests have matched, each kept once, a route's
// or a scope's: under is the scope it was matched in, one more than its place
// in patterns, or 0 for none. Its text with its scopes' is
// pattern_text[at..end], and its own starts at own.
struct Pattern { under: i32, at: i64, own: i64, end: i64 }

var patterns:     Pattern[>..] = [];
var pattern_text: u8[>..]      = [];

// The scope that the handler's current call is in, as Pattern.under.
var scope_now: i32 = 0;

// serve for a program whose routes wait and whose workers get mail
// (serve(cfg, app, fresh, handle, resume, mail)), with ENDED(app, state, e)
// once for each request the handler was called for, when its answer has
// ended or its connection has closed. e is an Ended, and state the request's,
// which holds what the route left there. The call answers nothing. serve
// itself gives it the answers Plod writes, such as the 504 of a plod::ask
// whose time ran out.
//
//   fn ended(app: App&, st: const St&, e: const plod::Ended&) {
//       app.requests++;
//   }
//   http::exit_on_error(plod::serve(cfg, app, St { .. }, handle, resume, mail, ended));
fn serve<A, S, H, R, M, ENDED>(cfg: http::Config, app: A&, fresh: S) -> http::Error {
    return http::serve(cfg, Slot<S> { state: fresh }) { ev, st, out =>
        noted_turn(ev, st, app, out, H, R, M, ENDED);
    };
}

fn serve_epoll<A, S, H, R, M, ENDED>(cfg: http::Config, app: A&, fresh: S) -> http::Error {
    return http::serve_epoll(cfg, Slot<S> { state: fresh }) { ev, st, out =>
        noted_turn(ev, st, app, out, H, R, M, ENDED);
    };
}

// What each serve form with ENDED does with an event: what the form with
// mail does, between the note's start and its end.
fn noted_turn<S, A, H, R, M, ENDED>(ev: http::Event, st: Slot<S>&, app: A&, out: http::Reply) {
    if ev.kind == http::WORKER {
        M(app, ev.tag, ev.data);
        return;
    }
    // Config.log's, after the answer's end, which goose-http gives for
    // HTTP/1.1 alone.
    guard ev.kind != http::DONE else { return; }
    if ev.kind == http::REQUEST { begin_note(st.ex, ev); }
    scope_now = 0;
    let from = out.buf.len;
    let was_open = out.stream.open;
    let was_raw = out.stream.framing == http::Framing.Raw;
    // At CLOSED the handler may start an answer that goes nowhere.
    let begun = if was_open { out.stream.status } else { 0 };
    let mark = on_event(ev, st, app, out) { cx =>
        if resumed(cx) { later_turn(cx, R); } else { H(cx); }
    };
    if (st.ex.mode & (LATER | ASKED)) != 0 {
        if (st.ex.mode & LATER) != 0 {
            on_later(ev, st, app, out, mark) { cx =>
                if resumed(cx) { later_turn(cx, R); } else { H(cx); }
            };
        } else {
            settle_reply(st.ex, out, mark);
        }
    }
    guard st.ex.note != 0 else { return; }
    let i: i64 = st.ex.note - 1;
    var status = out.stream.status;
    var cut = out.stream.framing == http::Framing.Cut;
    if ev.kind == http::CLOSED {
        // goose-http's own refusal, as of a body past Config.max_body, is a
        // whole answer, which only goes where none has begun.
        status = if was_open { begun } else { ev.status };
        cut = ev.status == 0 && !(was_open && was_raw);
    } else {
        if ev.kind == http::END { notes[i].read = true; }
        let wrote = out.buf.len > from;
        notes[i].sent += out.buf.len - from;
        // A file the loop sends itself, which goose-http counts so too.
        if out.stream.file >= 0 { notes[i].sent += out.stream.file_left; }
        guard !out.stream.open else { return; }
        if !wrote && !was_open {
            // Unanswered: goose-http answers 500 for it once its body has
            // ended, or was dropped.
            guard !out.stream.waiting && (notes[i].read || out.stream.dropped) else { return; }
            status = 500;
            cut = false;
        }
    }
    let n = notes[i];
    notes.free(i);
    st.ex.note = 0;
    let e = Ended { method: n.method[..], route: pattern_of(n.route), status: status, sent: n.sent,
                    ns: clock_ns() - n.began, cut: cut };
    ENDED(app, st.state, e);
}

fn begin_note(x: Exchange&, ev: const http::Event&) {
    let i = notes.alloc_index(Note { read: ev.whole, began: clock_ns(), .. });
    notes[i].method.append(if http::known_method(ev.req.method) { ev.req.method } else { "_OTHER" });
    x.note = (i + 1) as i32;
}

// Notes pattern as the route that took the request, in the scopes around it.
// Without ended, a test of the exchange.
inline fn note_route(cx, pattern: const u8[:]) {
    var x .= cx.ex;
    if x && x.note != 0 { notes[x.note - 1].route = pattern_in(scope_now, pattern); }
}

// note_route for an operation of a generated router, which matches the whole
// path whatever scope it runs in.
inline fn note_operation(cx, template: const u8[:]) {
    var x .= cx.ex;
    if x && x.note != 0 { notes[x.note - 1].route = pattern_in(0, template); }
}

// Notes that the handler's call goes on in the scope of prefix, to its end:
// a scope takes the request, so no route after it matches.
inline fn note_scope(cx, prefix: const u8[:]) {
    var x .= cx.ex;
    if x && x.note != 0 { scope_now = pattern_in(scope_now, prefix); }
}

// One more than the place in patterns of pattern in the scope under, added
// when it's new.
fn pattern_in(under: i32, pattern: const u8[:]) -> i32 {
    for p, i in patterns {
        if p.under == under && pattern_text[p.own..p.end] == pattern { return (i + 1) as i32; }
    }
    let at = pattern_text.len;
    if under != 0 {
        let scope = patterns[under - 1];
        for i in scope.at..scope.end {
            let c = pattern_text[i];
            pattern_text.push(c);
        }
    }
    let own = pattern_text.len;
    pattern_text.append(pattern);
    patterns.push(Pattern { under: under, at: at, own: own, end: pattern_text.len });
    return patterns.len as i32;
}

// The whole pattern of k, pattern_in's, or "" for 0.
fn pattern_of(k: i32) -> const u8[:] {
    guard k != 0 else { return ""; }
    let p = patterns[k - 1];
    return pattern_text[p.at..p.end];
}
