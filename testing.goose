// Answering a request's bytes without a socket, as serve answers them, for
// tests that run in-process.

namespace plod;

import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";

// What serve answers to text, one request's bytes, through H(cx) inside
// plod::route: the status line, the fields, and the body, without Date or
// Server. app is the worker state, fresh the request state, cfg the
// limits goose-http applies. A body that doesn't
// fit in cfg.max_head with its head comes in pieces of cfg.max_head bytes:
// gathered as serve gathers it, within http::gather_budget's, so H runs
// again once it's whole if it called plod::body, or passed on
// to a route that called plod::body_in_pieces. A body shorter than its
// Content-Length is a client that hung up midway: its pieces come, then
// http::CLOSED in place of http::END. A response sent in pieces
// (plod::begin) is taken to its end, H called with http::MORE as for a
// client that keeps up. The bytes after the head of a request that
// plod::upgrade answered are what its client sends: they come as one
// http::BODY once the route doesn't wait, then http::CLOSED, as the client
// closing. An HTTP/1.1 request
// without Host is given "Host: localhost". A request goose-http refuses gets
// its refusal, and H that doesn't answer 500, as from the server. A route
// that waits (plod::ask) gets no reply here: see the serve_one below. Each
// call is a loop pass of its own: plod::cached_files sees a file changed
// before it.
fn serve_one<A, S, H>(text: const u8[:], app: A&, fresh: S,
                      cfg: http::Config = http::Config { .. }) -> u8[>..] {
    return serve_one(text, app, fresh, [], cfg) { cx => H(cx) };
}

// serve_one for a program whose serve takes handle and resume
// (plod::serve(cfg, app, fresh, handle, resume)).
fn serve_one<A, S, H, R>(text: const u8[:], app: A&, fresh: S, wakes: const Wake[:] = [],
                         cfg: http::Config = http::Config { .. }) -> u8[>..] {
    return serve_one(text, app, fresh, wakes, cfg) { cx =>
        if resumed(cx) {
            on_reply(cx) { R(cx.state.use, cx); };
        } else {
            H(cx);
        }
    };
}

// serve_one for a whole route, the jobs it sends included: each time the
// route waits on plod::ask, PLAY(p) offers its job to each lane the test
// plays (play_sent), and the route gets the reply in pieces of cfg.mail_size
// bytes, as from the lane's thread. A job that no lane in PLAY took ends the
// program: the test is wrong. PLAY isn't called for a wait that sends no job
// (plod::pause, plod::own_waits), which ends as one with no wake left does,
// nor for a route that asks and answers in one call, which doesn't wait: its
// job stays in the lane's box.
//
//   let out = plod::serve_one(text, app, St { .. }, handle, resume) { p =>
//       app.writer.play_sent(p) { u, a => run(u, w, a); };
//   };
fn serve_one<A, S, H, R, PLAY>(text: const u8[:], app: A&, fresh: S,
                               cfg: http::Config = http::Config { .. }) -> u8[>..] {
    fn either(cx) {
        if resumed(cx) {
            on_reply(cx) { R(cx.state.use, cx); };
        } else {
            H(cx);
        }
    }
    return exchange(text, app, fresh, [], cfg, either) { p =>
        PLAY(p);
        if !p.ran {
            print("plod::serve_one: no lane took the job the route sent; call play_sent for its lane in the block");
            assert(false);
        }
        true
    };
}

// The job a route under serve_one sent and waits on: the address its reply
// goes to, which no other exchange's job has, and once a lane ran it, what
// it replied.
struct SentJob { to: http::MailAddress, ran: bool = false, played: Played = Played { .. } }

// Runs the job p through F(u, a), as play runs one, if the route sent it to
// lane, a plod::lane_of, and keeps its reply in p. Takes everything lane's
// box holds: the jobs of other requests are dropped without running.
fn play_sent<U, M, F>(lane: const Lane<U, M>&, p: SentJob&) {
    for box in lane.lane.boxes {
        http::mail_take(box) { key, tag, bytes =>
            var asked = default<Ask<U>>();
            if http::mail_value(bytes, asked) && asked.reply == p.to {
                p.ran = true;
                var a = Asked<U> { job: asked.job, played: p.played };
                run_job(&a) { u, a => F(u, a); };
            }
        };
    }
}

// What serve_one gives a route that waits, in place of the thread it asked:
// data with tag, a reply as a lane sends it, which plod::play gives (wake),
// as http::REPLY to a route that asks, or the WAKE of a pause or of a wait
// the route owns (plod::own_waits), or with timeout, the end of the wait,
// which plod::ask answers with 504, and plod::pause's and plod::own_waits's
// route gets as http::TIMEOUT. doorbell makes it a message to the
// exchange's own address, as http::wake of a paused stream's, which comes as
// WAKE even while the route asks, and doesn't end the ask. no_room says
// that goose-http has no room for the route's next wait, as past
// Config.max_waiting: the call that waits finds out.stream.waiting false,
// so plod::ask and plod::pause fail with 503, and nothing more is given.
// sent is what the client of an upgraded connection sends while the route
// waits, which comes as one http::BODY before the reply or the timeout; on
// any other connection, goose-http holds it back, and serve_one drops it.
struct Wake {
    data:     const u8[:] = "",
    tag:      i32         = 0,
    timeout:  bool        = false,
    doorbell: bool        = false,
    no_room:  bool        = false,
    sent:     const u8[:] = "",
}

// What a lane replied to one job under plod::play: data, the reply's bytes,
// with tag, REPLY_REFUSED for a refusal and REPLY_VALUE for a
// plod::reply_value.
struct Played { tag: i32 = 0, data: u8[>..] = [] }

// Runs job, a variant of lane's U as plod::ask takes it, through F(u, a), a
// lane's block, as plod::lane runs it, with no thread or mail, and returns
// what it replied: an answer, a refusal for a plod::fail, or 500 no_reply
// for neither. plod::still_wanted is true.
//
//   let p = app.writer.play(Writes.EntryCreate { .. }) { u, a => run(u, w, a); };
//   plod::serve_one(text, app, St { .. }, [p.wake()]) { cx => ... };
fn play<U, M, F>(lane: const Lane<U, M>&, job: U) -> Played {
    var p = Played { .. };
    var a = Asked<U> { job: job, played: p };
    run_job(&a) { u, a => F(u, a); };
    return p;
}

// The Wake that gives the route what p replied.
fn wake(p: const Played&) -> Wake { Wake { data: p.data, tag: p.tag } }

// The status and code of the refusal p replied, or 0 and "" for an answer.
fn refusal(p: const Played&) -> i32, const u8[:] {
    guard (p.tag & REPLY_REFUSED) != 0 else { return 0, ""; }
    let status, code, ok = refusal_of(p.data);
    return status, code;
}

// serve_one, with wakes for the waits of the route, one each, in order: H is
// called again with each, as serve calls it with a reply that comes, in
// pieces of cfg.mail_size bytes, a reply_value's collected whole within the
// most its plod::ask promised from the gather budget, a refusal in one,
// its code cut to fit as a lane cuts it, or with the timeout. plod::ask
// checks its job against cfg.mail_size. A piece that comes
// once the route no longer waits is dropped, as serve drops it. A wait with
// no wake left ends the exchange with what the route wrote so far, or 500
// if nothing; one with a response open, or one the route owns
// (plod::own_waits), is a client that goes, and H gets http::CLOSED.
//
//   let reply = plod::value_bytes(database::AssignReply { .. });
//   let out = plod::serve_one(text, app, St { .. }, [plod::Wake { data: reply }]) { cx => handle(cx) };
fn serve_one<A, S, H>(text: const u8[:], app: A&, fresh: S, wakes: const Wake[:],
                      cfg: http::Config = http::Config { .. }) -> u8[>..] {
    return exchange(text, app, fresh, wakes, cfg, H) { p => false };
}

// serve_one's work. PLAY(p) gives a wait on plod::ask with no wake left its
// reply, or returns false for none.
fn exchange<A, S, H, PLAY>(text: const u8[:], app: A&, fresh: S, wakes: const Wake[:], cfg: http::Config) -> u8[>..] {
    // A loop pass of its own, as serve reads the file watch after each wait,
    // so http::serve_cached sees a file changed before this call.
    http::file_pass();
    var out: u8[>..] = [];
    let full = with_host(text);
    let req, status = http::parse(full, cfg.max_head, cfg.max_body, cfg.max_line, cfg.max_fields);
    if status != 200 {
        http::refuse(out, status, "");
        return out;
    }
    if req.chunked {
        print("plod::serve_one: a chunked body isn't decoded; give the request a Content-Length");
        assert(false);
    }
    let body = full[req.len..min(full.len, req.len + req.body)];
    let short = body.len < req.body;
    let whole = !short && body.len <= cfg.max_head - req.len;
    var keep = req.keep_alive;
    // A box of cfg.mail_size bytes a message gives the exchange an address,
    // as the loop's box does, so that plod::ask reads the size of a reply's
    // message from it. Nothing is sent to it.
    let box, err = http::mail_open(2, cfg.mail_size);
    var stream = http::Stream { later: if err.code == 0 { http::address(box, 1) } else { http::MailAddress { .. } } };
    var st = Slot<S> { state: fresh };
    let reply = http::Reply { buf: out, common: "", keep_alive: keep, minor: req.minor,
                              head: req.method == "HEAD", stream: stream };
    // The worker's timer table, with the one timer this exchange's wait
    // takes, as Config.max_waiting gives the loop's.
    http::timer_reset(http::wait_timers, 1);
    var next = 0;
    deliver(http::Event { kind: http::REQUEST, req: req, data: if whole { body } else { "" }, whole: whole,
                          trailers: "" }, st, app, reply, roomless(wakes, next)) { cx => H(cx) };
    if !whole {
        // goose-http drops the rest of a body once the route has answered.
        var at = 0;
        while at < body.len && (out.len == 0 || stream.open) {
            let end = min(at + cfg.max_head, body.len);
            deliver(http::Event { kind: http::BODY, req: req, data: body[at..end], whole: false, trailers: "" },
                    st, app, reply, roomless(wakes, next)) { cx => H(cx) };
            at = end;
        }
        deliver(http::Event { kind: if short { http::CLOSED } else { http::END }, req: req, data: "",
                              whole: false, trailers: "" }, st, app, reply, roomless(wakes, next)) { cx => H(cx) };
    }
    // MORE while a response is open, as the loop calls it for a client that
    // keeps up. A MORE that neither sends nor ends closes the connection, as
    // the loop closes it, and so does an upgraded connection's client here,
    // once it has sent the bytes after the request's head.
    let none = http::Event { kind: http::MORE, req: req, data: "", whole: false, trailers: "" };
    let gone = http::Request { .. };
    let piece = max(cfg.mail_size as i64, 1);
    let after = full[min(full.len, req.len + req.body)..];
    var sent_after = false;
    loop {
        while stream.open && !stream.waiting {
            let before = out.len;
            stream.moved = false;
            let raw = stream.framing == http::Framing.Raw;
            if raw && !sent_after && after.len > 0 {
                sent_after = true;
                deliver(http::Event { kind: http::BODY, req: gone, data: after, whole: false, trailers: "" },
                        st, app, reply, roomless(wakes, next)) { cx => H(cx) };
                continue;
            }
            if !raw {
                deliver(none, st, app, reply, roomless(wakes, next)) { cx => H(cx) };
            }
            if raw || (out.len == before && !stream.moved && stream.open && !stream.waiting) {
                deliver(http::Event { kind: http::CLOSED, req: req, data: "", whole: false, trailers: "" },
                        st, app, reply) { cx => H(cx) };
                break;
            }
        }
        guard stream.waiting else { break; }
        var p = SentJob { to: http::MailAddress { box: stream.later.box, key: stream.reply }, .. };
        var w = Wake { .. };
        if next < wakes.len {
            w = wakes[next];
            next++;
            // A wait that had room anyway, as one asked again at WAKE: the
            // wakes have ended.
            guard !w.no_room else { break; }
        } else {
            guard (st.ex.mode & ASKED) != 0 && PLAY(p) else { break; }
            w = wake(p.played);
        }
        if w.sent.len > 0 && stream.framing == http::Framing.Raw {
            deliver(http::Event { kind: http::BODY, req: gone, data: w.sent, whole: false, trailers: "" },
                    st, app, reply, roomless(wakes, next)) { cx => H(cx) };
            // An end, or a failure that cut the connection, stops the wait,
            // as goose-http stops it.
            if !stream.open {
                stream.waiting = false;
                http::retire(stream);
                continue;
            }
        }
        if w.timeout {
            // The loop gives the wait back before TIMEOUT: its timer, and
            // later_reply's address.
            stream.waiting = false;
            http::retire(stream);
            deliver(http::Event { kind: http::TIMEOUT, req: gone, data: "", whole: false, trailers: "" },
                    st, app, reply, roomless(wakes, next)) { cx => H(cx) };
            continue;
        }
        if w.doorbell || (st.ex.mode & REPLYING) == 0 {
            stream.waiting = false;
            deliver(http::Event { kind: http::WAKE, req: gone, data: w.data, whole: false, trailers: "", tag: w.tag },
                    st, app, reply, roomless(wakes, next)) { cx => H(cx) };
            continue;
        }
        var at = 0;
        var tag = w.tag & (REPLY_REFUSED | REPLY_VALUE);
        // A refusal is one message, its code cut to fit, as a lane cuts it.
        let data = if (tag & REPLY_REFUSED) != 0 { w.data[..min(w.data.len, piece)] } else { w.data };
        while stream.waiting {
            let end = min(at + piece, data.len);
            let more = end < data.len;
            stream.waiting = false;
            deliver(http::Event { kind: http::REPLY, req: gone, data: data[at..end], whole: false, trailers: "",
                                  tag: if more { tag | REPLY_MORE } else { tag } },
                    st, app, reply, roomless(wakes, next)) { cx => H(cx) };
            guard more else { break; }
            at = end;
            tag = REPLY_CONT | (w.tag & REPLY_VALUE);
        }
    }
    // A response still open, or a wait the route owns, with no wake left is a
    // client that goes: what H writes then goes nowhere, as goose-http's
    // CLOSED gives it.
    if stream.waiting && (stream.open || (st.ex.mode & OWNED) != 0) {
        stream.waiting = false;
        http::retire(stream);
        var sink: u8[>..] = [];
        deliver(http::Event { kind: http::CLOSED, req: gone, data: "", whole: false, trailers: "" }, st, app,
                http::Reply { buf: sink, common: "", keep_alive: keep, minor: req.minor, head: req.method == "HEAD",
                              stream: stream }) { cx => H(cx) };
    }
    // A wait left without an answer ends here, as serve ends it at CLOSED.
    drop_kept(st.ex);
    drop_reply(st.ex);
    http::timer_reset(http::wait_timers, 0);
    if err.code == 0 { http::mail_close(box); }
    if out.len == 0 { http::refuse(out, 500, ""); }
    return out;
}

// ev handled as serve handles it, with H inside plod::route, and the wait
// given back as the loop gives it back after the call: a call that wrote a
// whole response, or ended one, doesn't wait, and one that doesn't wait
// returns its timer and addresses. With roomless, a wait asked for in the
// call finds no room: a timer armed for the call fills the exchange's one
// (exchange), unless the exchange holds it already, as goose-http lets a
// wait asked again at WAKE or REPLY have its own timer.
fn deliver<S, A, H>(ev: http::Event, st: Slot<S>&, app: A&, out: http::Reply, roomless: bool = false) {
    let blocker = if roomless { http::arm(http::wait_timers, 0, 1 << 62) } else { http::Handle { .. } };
    let before = out.buf.len;
    let was_open = out.stream.open;
    let mark = on_event(ev, st, app, out) { cx => route(cx) { H(cx); }; };
    if (st.ex.mode & (LATER | ASKED)) != 0 {
        if (st.ex.mode & LATER) != 0 { on_later(ev, st, app, out, mark) { cx => route(cx) { H(cx); }; }; } else { settle_reply(st.ex, out, mark); }
    }
    if (out.buf.len > before || was_open) && out.stream.waiting && !out.stream.open { out.stream.waiting = false; }
    http::retire(out.stream);
    http::cancel(http::wait_timers, blocker);
}

// Whether the wait that wakes[next] is for finds no room (Wake.no_room).
fn roomless(wakes: const Wake[:], next: i64) -> bool { next < wakes.len && wakes[next].no_room }

// serve_one for a program that keeps no request state.
fn serve_one<A, H>(text: const u8[:], app: A&) -> u8[>..] {
    return serve_one(text, app, NoState { .. }) { cx => H(cx) };
}

// serve_one for a program that keeps no state.
fn serve_one<H>(text: const u8[:]) -> u8[>..] {
    var none = NoState { .. };
    return serve_one(text, none, NoState { .. }) { cx => H(cx) };
}

// A request's bytes, for serve_one: fields are whole lines, each ending in
// CRLF, and a body gets its Content-Length.
//
//   plod::request("POST", "/entries", "X-User: 1\r\n", "project=1")
fn request(method: const u8[:], target: const u8[:], fields: const u8[:] = "", body: const u8[:] = "") -> u8[>..] {
    let length = if body.len > 0 { str("Content-Length: ", body.len, "\r\n") } else { str("") };
    return str(method, " ", target, " HTTP/1.1\r\n", fields, length, "\r\n", body);
}

// text with a Host field after its request line, when it's HTTP/1.1 and has
// none.
fn with_host(text: const u8[:]) -> u8[>..] {
    var full: u8[>..] = [];
    let line = find(text, "\r\n");
    let end = find(text, "\r\n\r\n");
    if line < 0 || end < 0 || !ends_with(text[..line], "HTTP/1.1") {
        full.append(text);
        return full;
    }
    let host, found = http::field_in(text[line + 2..end + 2], "Host");
    full.append(text[..line + 2]);
    if !found { full.append("Host: localhost\r\n"); }
    full.append(text[line + 2..]);
    return full;
}
