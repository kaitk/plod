// The promise plod::ask takes from the gather budget for its reply, event by
// event as goose-http gives them: held for as long as the exchange waits,
// and given back once when the wait ends, however it ends. After each event,
// Conn ends the wait as goose-http's call does, and the promise must agree.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";

enum Counts { Next }

enum Use { None, Count, Upload, Raw, Open, Paused }

struct St { use: Use = Use.None, asks: i64 = 0 }

struct App { to: plod::Lane<Counts, Use> }

// A value wider than a piece.
struct Row { n: i64, digits: u8[..40] }

let MOST = 1000;

fn ask(cx) {
    cx.state.asks++;
    plod::ask(cx, cx.app.to, Counts.Next, 5000, MOST);
}

fn handle(cx) {
    plod::routes(cx) { cx =>
        plod::get(cx, "/ask") { ask(cx); };
        plod::get(cx, "/fail") { ask(cx); plod::fail(cx, 400, "bad"); };
        plod::get(cx, "/twice") { ask(cx); ask(cx); };
        plod::get(cx, "/answer") { ask(cx); plod::text(cx, 200, "early"); };
        plod::get(cx, "/again") { cx.state.asks = -1; ask(cx); };
        plod::get(cx, "/own") { plod::own_waits(cx, Use.Open); ask(cx); };
        plod::get(cx, "/pause") { cx.state.asks = 10; ask(cx); };
        plod::post(cx, "/body") { ask(cx); };
        plod::post(cx, "/body/fail") { ask(cx); plod::fail(cx, 400, "bad"); };
        plod::post(cx, "/body/again") { cx.state.asks = -1; ask(cx); };
        plod::route_before_body(cx, "POST", "/upload") { plod::body_in_pieces(cx, 100, Use.Upload); };
        plod::get(cx, "/open") {
            plod::begin(cx, 200, "text/plain", -1, Use.Open);
            ask(cx);
            plod::send(cx, "first ");
        };
        plod::get(cx, "/raw") { plod::upgrade(cx, "echo", Use.Raw); ask(cx); };
    };
}

fn resume(u: Use.None, cx) { plod::fail(cx, 500, "not_waiting"); }

fn resume(u: Use.Paused, cx) { plod::text(cx, 200, "paused"); }

// Asks at the first piece, and fails at one of 4 bytes.
fn resume(u: Use.Upload, cx) {
    if cx.kind == http::BODY { ask(cx); if cx.body.len == 4 { plod::fail(cx, 400, "bad"); } }
}

// A route that owns its waits, or has a response open, after its own events.
fn resume(u: Use.Open, cx) {}

fn resume(u: Use.Raw, cx) {}

// The lane's mark: the reply, and what else comes while it's awaited.
fn resume(u: Use.Count, cx) {
    if cx.kind == http::TIMEOUT {
        if cx.state.asks < 2 { ask(cx); } else { plod::text(cx, 200, "gave up"); }
        return;
    }
    if cx.kind == http::BODY {
        if cx.body == "write" { plod::send(cx, "bytes"); }
        else if cx.body == "end" { plod::end(cx); }
        else if cx.body == "fail" { plod::fail(cx, 400, "bad"); }
        return;
    }
    guard cx.kind == http::REPLY else { return; }
    let r = plod::answer<Row>(cx);
    if cx.out.stream.open {
        if r.n == 1 { plod::send(cx, "again "); ask(cx); }
        else if r.n == 2 { ask(cx); plod::end(cx); }
        else if r.n == 3 { plod::end(cx); ask(cx); }
        else if r.n == 4 { ask(cx); plod::fail(cx, 400, "bad"); }
        else { plod::send(cx, "last"); plod::end(cx); }
    } else if cx.state.asks == 11 {
        plod::pause(cx, 5, Use.Paused);
    } else if cx.state.asks == 0 {
        ask(cx);
    } else {
        plod::text(cx, 200, str(r.n, " ", r.digits));
    }
}

fn resume(u: Counts.Next, cx) {}

// The bytes promised to replies, and how many are live.
fn live() -> i64, i64 {
    var most: i64 = 0;
    var n = 0;
    for g in plod::replies { if g.most > 0 { most += g.most; n++; } }
    return most, n;
}

// One exchange of a worker, whose gather pool the test's thread holds.
struct Conn {
    req:    http::Request,
    st:     plod::Slot<St> = plod::Slot<St> { state: St { .. } },
    keep:   bool           = true,
    stream: http::Stream   = http::Stream { .. },
    out:    u8[>..]        = [],
}

fn send(c: Conn&, app: App&, kind: u8, data: const u8[:], tag: i32 = 0, whole: bool = true) {
    // goose-http's wait ends before the event that ends it.
    if kind == http::REPLY || kind == http::TIMEOUT || kind == http::CLOSED {
        c.stream.waiting = false;
        if kind != http::REPLY { http::retire(c.stream); }
    }
    let before = c.out.len;
    let was_open = c.stream.open;
    let reply = http::Reply { buf: c.out, common: "", keep_alive: c.keep, minor: 1, head: false, stream: c.stream };
    let gone = http::Request { .. };
    plod::deliver(http::Event { kind: kind, req: if kind == http::REQUEST { c.req } else { gone }, data: data, whole: whole, trailers: "", tag: tag }, c.st, app,
                  reply) { cx =>
        if plod::resumed(cx) { plod::on_reply(cx) { resume(cx.state.use, cx); }; } else { handle(cx); }
    };
    // http.goose's call and h2.goose's: a call that wrote, or began with the
    // response open, ends the wait once the response isn't open.
    if (c.out.len > before || was_open) && c.stream.waiting && !c.stream.open { c.stream.waiting = false; }
    let most, n = live();
    let asked = c.stream.waiting && (c.st.ex.mode & plod::PAUSED) == 0;
    let run = if (c.st.ex.mode & plod::GATHERING) != 0 { c.st.ex.run.most } else { 0 };
    if n != (if asked { 1 } else { 0 }) || most != n * MOST || http::gather_promised != most + run ||
       ((c.st.ex.mode & plod::ASKED) != 0) != asked {
        print("after event ", kind, ", '", data, "': waiting ", c.stream.waiting, ", open ", c.stream.open, ", ", n, " live, ",
              most, " bytes, promised ", http::gather_promised, "\n", c.out);
        assert(false);
    }
}

fn run(u: Counts.Next, n: i64, a) { plod::reply_value(a, Row { n: n, digits: "0123456789" }); }

// The reply n, in pieces of size bytes, for as long as the exchange waits.
fn wake(c: Conn&, app: App&, n: i64, size: i64, pieces: i64 = 1 << 30) {
    let p = plod::play(app.to, Counts.Next) { u, a => run(u, n, a); };
    var at = 0;
    var tag = p.tag;
    for i in pieces {
        if at >= p.data.len || !c.stream.waiting { return; }
        let end = min(at + size, p.data.len);
        send(c, app, http::REPLY, p.data[at..end], if end < p.data.len { tag | plod::REPLY_MORE } else { tag });
        tag = plod::REPLY_CONT | (p.tag & plod::REPLY_VALUE);
        at = end;
    }
}

let WHOLE = 1 << 20;

fn main() {
    let box, e = http::mail_open(256, 256);
    http::exit_on_error(e);
    var app = App { to: plod::lane_of<Counts>(box, Use.Count) };

    // Runs F on an exchange that has had its request: method on target, with a
    // body of size bytes, whole with the head, or gathered. Without room, the
    // worker has no timer free for the request's wait.
    fn exchange<F>(what: const u8[:], method: const u8[:], target: const u8[:], size: i64 = 0, gathered: bool = false,
                   room: bool = true) {
        let text = str(method, " ", target, " HTTP/1.1\r\nHost: x\r\nContent-Length: ", size, "\r\n\r\n");
        let req, status = http::parse(text);
        assert(status == 200);
        var body: u8[>..] = [];
        for i in size { body.push('z'); }
        var c = Conn { req: req, stream: expect::stream_in(box) };
        if !room { http::timer_reset(http::wait_timers, 0); }
        send(c, app, http::REQUEST, if gathered { "" } else { body }, 0, !gathered);
        if !room { http::timer_reset(http::wait_timers, 16); }
        if gathered {
            send(c, app, http::BODY, body[..size / 2], 0, false);
            send(c, app, http::BODY, body[size / 2..], 0, false);
            send(c, app, http::END, "", 0, false);
        }
        F(&c);
        let most, n = live();
        print(what, ": ", if c.out.len == 0 { "no answer" } else { expect::status_of(c.out)[9..] }, ", '",
              if c.out.len == 0 { "" } else { expect::body_of(c.out)[..min(expect::body_of(c.out).len, 60)] },
              "', live ", n, ", promised ", http::gather_promised);
        assert(n == 0 && http::gather_promised == 0);
    }

    for size in [WHOLE, 20] {
        let how = if size == WHOLE { "in one" } else { "in pieces" };
        exchange(str("a reply ", how), "GET", "/ask") { c => wake(c, app, 1, size); };
        exchange(str("asked again, ", how), "GET", "/again") { c => wake(c, app, 1, size); wake(c, app, 2, size); };
        exchange(str("a whole body, ", how), "POST", "/body", 10) { c => wake(c, app, 1, size); };
        exchange(str("a gathered body, ", how), "POST", "/body", 100000, true) { c => wake(c, app, 1, size); };
        exchange(str("a gathered body asking again, ", how), "POST", "/body/again", 100000, true) { c =>
            wake(c, app, 1, size);
            wake(c, app, 2, size);
        };
        exchange(str("paused after the reply, ", how), "GET", "/pause") { c =>
            wake(c, app, 1, size);
            send(c, app, http::TIMEOUT, "");
        };
        exchange(str("an open response, ", how), "GET", "/open") { c => wake(c, app, 1, size); wake(c, app, 9, size); };
        exchange(str("asked, then ended, ", how), "GET", "/raw") { c => wake(c, app, 2, size); };
        exchange(str("ended, then asked, ", how), "GET", "/raw") { c => wake(c, app, 3, size); };
        exchange(str("asked again, then failed, ", how), "GET", "/raw") { c => wake(c, app, 4, size); };
    }

    // The route ends the wait in the call that began it.
    exchange("asked, then failed", "GET", "/fail") { c => };
    exchange("asked twice", "GET", "/twice") { c => };
    exchange("asked, then answered", "GET", "/answer") { c => };
    exchange("a gathered body, failed", "POST", "/body/fail", 100000, true) { c => };

    // The wait ends without a reply, or midway through one.
    exchange("timed out", "GET", "/ask") { c => send(c, app, http::TIMEOUT, ""); };
    exchange("no room", "GET", "/ask", 0, false, false) { c => };
    exchange("timed out midway", "GET", "/ask") { c => wake(c, app, 1, 20, 2); send(c, app, http::TIMEOUT, ""); };
    exchange("a gathered body, timed out", "POST", "/body", 100000, true) { c => send(c, app, http::TIMEOUT, ""); };
    exchange("a client that goes", "GET", "/ask") { c => send(c, app, http::CLOSED, ""); };
    exchange("a client that goes midway", "POST", "/body", 100000, true) { c =>
        wake(c, app, 1, 20, 2);
        send(c, app, http::CLOSED, "");
    };
    exchange("a wait the route owns", "GET", "/own") { c =>
        send(c, app, http::TIMEOUT, "");
        send(c, app, http::TIMEOUT, "");
    };
    exchange("a wait the route owns, gone", "GET", "/own") { c => send(c, app, http::CLOSED, ""); };

    // A body in pieces, whose route asks at the first.
    exchange("asked during a body", "POST", "/upload", 10) { c => wake(c, app, 1, 20); };
    exchange("asked during a body, failed", "POST", "/upload", 4) { c => };

    // An upgraded connection's bytes during the wait: a write keeps it, and an
    // end, which writes nothing, or a failure ends it.
    for bytes in ["end", "fail"] {
        exchange(str("bytes, then ", bytes), "GET", "/raw") { c =>
            send(c, app, http::BODY, "write");
            assert(c.stream.waiting);
            send(c, app, http::BODY, bytes);
            assert(!c.stream.waiting);
        };
    }
    http::mail_close(box);
}
