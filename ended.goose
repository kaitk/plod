// What a program learns of each request once it has ended, for its metrics
// and its access log: the forms of serve that take a function for it, ended,
// after handle, resume, and mail (docs/reference.md, "Ended requests").
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";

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
    // The pattern of the innermost scope the request entered, with those of
    // the scopes around it, as "/v1/orgs/:org", or "" outside every scope. It
    // is there without a route too, for a 404 in the scope or a 401 from its
    // middleware.
    scope: const u8[:],
    // route's number on this worker, from 1 with gaps, and 0 for "": for an
    // array of counts by route. Another worker may number a route otherwise,
    // so totals over workers join by the text.
    route_id: i32,
    // 0 for a client that went before an answer began.
    status: i32,
    // The bytes of the answer, its head included, as the handler wrote them,
    // before HTTP/2's or HTTP/3's framing and TLS.
    sent: i64,
    // From the handler's first call to its answer's end, in nanoseconds: 0 for
    // one shorter than a step of the clock, a microsecond on macOS.
    ns: i64,
    // The client got no whole answer: the route failed with its response
    // begun, or the connection closed first. An upgraded connection's end is
    // never one.
    cut: bool,
    // The answer stayed open after the call that began it, as a stream of
    // events, an upgraded connection, or a file longer than one call sends,
    // so that ns says how long the client stayed or read. An answer written
    // whole in one call isn't, whatever came before that call: a body
    // gathered, or a reply waited for.
    streamed: bool,
}

// What the worker keeps of a request until it ends: read says that the
// request's body has ended, and streamed is Ended's.
struct Note {
    method:   u8[..8] = "",
    route:    i32     = 0,
    scope:    i32     = 0,
    read:     bool    = false,
    streamed: bool    = false,
    sent:     i64     = 0,
    began:    i64     = 0,
}

// Each worker's notes, found by Exchange.note, so that a program without
// ended keeps none.
reusable var notes: Note[>..] = [];

// The patterns this worker's requests have matched, each kept once, a route's
// or a scope's: under is the scope it was matched in, one more than its place
// in patterns, or 0 for none. Its text with its scopes' is
// pattern_text[at..end], and its own starts at own. pattern_slots finds one by
// its hash: a power of two of slots, each one more than a place in patterns,
// or 0. Nothing is ever dropped, so the patterns a program matches must come
// from a bounded set, as those written in its code do.
struct Pattern { hash: u64, under: i32, at: i64, own: i64, end: i64 }

var patterns:      Pattern[>..] = [];
var pattern_text:  u8[>..]      = [];
var pattern_slots: i32[>..]     = [];

// The scope that the handler's current run is in, as Pattern.under.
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
    let from = out.buf.len;
    let was_open = out.stream.open;
    let was_raw = http::raw(out.stream);
    let shared = http::shared_pending();
    // At CLOSED the handler may start an answer that goes nowhere.
    let begun = if was_open { out.stream.status } else { 0 };
    let mark = on_event(ev, st, app, out) { cx =>
        if resumed(cx) { later_turn(cx, R); } else { note_run(cx); H(cx); }
    };
    if (st.ex.mode & (LATER | ASKED)) != 0 {
        if (st.ex.mode & LATER) != 0 {
            on_later(ev, st, app, out, mark) { cx =>
                if resumed(cx) { later_turn(cx, R); } else { note_run(cx); H(cx); }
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
        // With what http::send_shared left for the loop to send.
        notes[i].sent += out.buf.len - from + http::shared_pending() - shared;
        // A file the loop sends itself, which goose-http counts so too.
        if out.stream.file >= 0 { notes[i].sent += out.stream.file_left; }
        if out.stream.open {
            notes[i].streamed = true;
            return;
        }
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
    let e = Ended { method: n.method[..], route: pattern_of(n.route), scope: pattern_of(n.scope),
                    route_id: n.route, status: status, sent: n.sent, ns: clock_ns() - n.began, cut: cut, streamed: n.streamed };
    ENDED(app, st.state, e);
}

fn begin_note(x: Exchange&, ev: const http::Event&) {
    let i = notes.alloc_index(Note { read: ev.whole, began: clock_ns(), .. });
    notes[i].method.append(if http::known_method(ev.req.method) { ev.req.method } else { "_OTHER" });
    x.note = (i + 1) as i32;
}

// Notes that the handler runs from its start, in no scope yet. A gathered body
// runs it again, maybe within one event, and what that run matches is the
// request's, not what the run before it did. A run for a later event, as a
// piece of a body, keeps what it doesn't match anew.
fn note_run(cx) {
    scope_now = 0;
    var x .= cx.ex;
    if x && x.note != 0 && cx.kind == http::REQUEST {
        notes[x.note - 1].route = 0;
        notes[x.note - 1].scope = 0;
    }
}

// Notes pattern, matched in the scopes around it, as the request's route.
// Without ended, the notes cost a test of the exchange alone: the work is in
// functions that stay out of the routes' code. The last pattern to match
// counts, and an answer of Plod's that no route took the request drops it
// (note_unrouted), so a program that tests cx.on itself has its route where it
// answers, and no route where it goes on and nothing else matches.
inline fn note_route(cx, pattern: const u8[:]) {
    var x .= cx.ex;
    if x && x.note != 0 { note_as(x, scope_now, pattern); }
}

// note_route for an operation of a generated router, which matches the whole
// path whatever scope it runs in.
inline fn note_operation(cx, template: const u8[:]) {
    var x .= cx.ex;
    if x && x.note != 0 { note_as(x, 0, template); }
}

fn note_as(x: const Exchange&, under: i32, pattern: const u8[:]) {
    notes[x.note - 1].route = pattern_in(under, pattern);
}

// Notes that no route took the request, for the answers that say so. Its scope
// stays.
fn note_unrouted(cx) {
    var x .= cx.ex;
    if x && x.note != 0 { notes[x.note - 1].route = 0; }
}

// Notes that the handler's run goes on in the scope of prefix, to its end:
// a scope takes the request, so no route after it matches.
inline fn note_scope(cx, prefix: const u8[:]) {
    var x .= cx.ex;
    if x && x.note != 0 { enter_scope(x, prefix); }
}

fn enter_scope(x: const Exchange&, prefix: const u8[:]) {
    scope_now = pattern_in(scope_now, prefix);
    notes[x.note - 1].scope = scope_now;
}

// One more than the place in patterns of pattern in the scope under, added
// when it's new. It compares text, not addresses, as a program may build a
// pattern in storage that it uses again.
fn pattern_in(under: i32, pattern: const u8[:]) -> i32 {
    if pattern_slots.len == 0 { grow_slots(); }
    let h = ::hash_combine(::hash(under), ::hash(pattern));
    let slot = pattern_slot(h, under, pattern);
    let found = pattern_slots[slot];
    guard found == 0 else { return found; }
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
    patterns.push(Pattern { hash: h, under: under, at: at, own: own, end: pattern_text.len });
    let k = patterns.len as i32;
    pattern_slots[slot] = k;
    if patterns.len * 2 > pattern_slots.len { grow_slots(); }
    return k;
}

// The place in pattern_slots of the pattern in the scope under, whose hash is
// h, or the free one where it goes. At least half the slots are free.
fn pattern_slot(h: u64, under: i32, pattern: const u8[:]) -> i64 {
    let mask = pattern_slots.len - 1;
    var i = (h & (mask as u64)) as i64;
    while pattern_slots[i] != 0 {
        let p = patterns[pattern_slots[i] - 1];
        if p.hash == h && p.under == under && pattern_text[p.own..p.end] == pattern { break; }
        i = (i + 1) & mask;
    }
    return i;
}

// Twice the slots, 64 at first. It pushes them: a resize might shrink, which
// Goose refuses while a request's slices are in use (spec §5.1).
fn grow_slots() {
    let had = pattern_slots.len;
    for i in had { pattern_slots[i] = 0; }
    for i in max(had, 64) { pattern_slots.push(0); }
    let mask = pattern_slots.len - 1;
    for p, k in patterns {
        var i = (p.hash & (mask as u64)) as i64;
        while pattern_slots[i] != 0 { i = (i + 1) & mask; }
        pattern_slots[i] = (k + 1) as i32;
    }
}

// The whole pattern of k, pattern_in's, or "" for 0.
fn pattern_of(k: i32) -> const u8[:] {
    guard k != 0 else { return ""; }
    let p = patterns[k - 1];
    return pattern_text[p.at..p.end];
}
