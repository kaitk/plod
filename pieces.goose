// Bodies and responses in pieces, and upgraded connections: a route that
// reads its body as it arrives (body_in_pieces), sends its response as the client
// takes it, or takes the connection's bytes says so with a variant of the
// program's Use, which holds what the route needs at each call and goes in
// cx.state.use, as a lane's mark does at plod::ask. serve calls the handler
// again for each event of the exchange, plod::resumed, with cx.kind saying
// which (goose-http's docs/patterns.md, "Request bodies" and "Long
// responses"):
//
//   enum Use { None, Upload { project: i64 } }
//   plod::serve(cfg, app, St { .. }) { cx =>
//       if cx.resumed() { cx.on_reply() { resume(cx.state.use, cx); }; } else { handle(cx); }
//   };
//
// A case function gets http::CLOSED once when the exchange ends before the
// route finished, and releases what the state holds then.
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";

// Reads the request's body in pieces as they arrive, up to limit bytes, with
// u in cx.state.use. The route returns without an answer, and the
// handler is called again with http::BODY and each piece in cx.body, then
// http::END, where the route answers. A body that came whole with its head
// comes the same way, as one BODY, and an empty one as END alone. The
// handler gets http::CLOSED once, writing nowhere, if the route ends before
// the END: when its client goes, when the body passes limit, or when it
// answers or fails first, after which it gets no more pieces. A
// Content-Length over limit fails here with 413 payload_too_large, before
// the body is sent; a chunked body past it gets 413, and HTTP/1.1 closes
// the connection while HTTP/2 and HTTP/3 end only the stream. With a
// response open, Plod cuts that response instead. Config.max_body caps
// limit. 500 body_already_read after plod::body, 500 body_too_late at a
// later call than the request's, and 500 not_served outside serve and
// serve_one.
fn body_in_pieces<S, A, R>(cx: Cx<S, A, R>&, limit: i64, u) {
    var x .= cx.ex;
    guard x else { fail(cx, 500, "not_served"); }
    guard cx.kind == http::REQUEST else { fail(cx, 500, "body_too_late"); }
    guard x.limit == 0 else { fail(cx, 500, "body_already_read"); }
    let over = if cx.more { !cx.req.chunked && cx.req.body > limit } else { cx.body.len > limit };
    if over { fail(cx, 413, "payload_too_large"); }
    x.limit = limit;
    x.mode |= RECEIVING;
    cx.state.use = u;
}

// Begins a response sent in pieces, with status, a Content-Type of
// content_type unless it's empty, and a body of length bytes, or -1 for one
// of a length not known yet, chunked. u goes in cx.state.use, and the
// handler is called again with http::MORE each time the client has taken
// what was sent, and sends the next piece with plod::send, until plod::end.
// A piece of about 16 KB each time keeps within Config.max_queued. A
// handler that neither sends nor ends at MORE closes the connection. The
// handler gets http::CLOSED once if the response ends otherwise: when the
// client goes, or when the route fails with it open, which cuts it short
// (plod::route). A HEAD request, or a status without a body, gets the head
// alone, and no calls. Begun after plod::body_in_pieces, the pieces of the body
// still come, then MORE once it has ended. Inside plod::compressed, a
// response of a type worth compressing is compressed (compression.goose).
fn begin<S, A, R>(cx: Cx<S, A, R>&, status: i32, content_type: const u8[:], length: i64, u) {
    var x .= cx.ex;
    var begun = false;
    if x { begun = begin_coded(x, cx.out, cx.req, status, content_type, length); }
    if !begun {
        http::begin(cx.out, status, length);
        if content_type.len > 0 { http::field(cx.out, "Content-Type", content_type); }
    }
    if cx.out.head || cx.out.stream.bodyless {
        http::end(cx.out);
        return;
    }
    cx.state.use = u;
    guard x else { return; }
    x.mode |= SENDING;
}

// plod::begin, paused for ms milliseconds from the start, as plod::pause
// pauses it, for a stream that waits for its events: the pause is booked
// before the head is written, so a stream that goose-http has no room for
// fails with 503 unavailable and Retry-After rather than begin and be cut.
// What the call sends after it goes out meanwhile, and a pause in the same
// call replaces it. Returns the stream's address, as plod::pause does. 500
// already_waiting when the route waits already, and 500 not_served outside
// serve and serve_one.
fn begin<S, A, R>(cx: Cx<S, A, R>&, status: i32, content_type: const u8[:], length: i64, u, ms: i64)
    -> http::MailAddress {
    var x .= cx.ex;
    guard x else { fail(cx, 500, "not_served"); }
    if is_waiting(cx) { fail(cx, 500, "already_waiting"); }
    let to = booked(cx, x, http::later(cx.out, ms));
    begin(cx, status, content_type, length, u);
    return to;
}

// Pauses the response plod::begin began for ms milliseconds, for events
// sent over time, such as Server-Sent Events: the handler is called again
// with http::TIMEOUT then, or with http::WAKE when the stream is woken
// sooner, the response still open, and sends the next piece, pauses again,
// or ends. What was sent before still goes to the client meanwhile, and no
// MORE comes until the pause ends. A call that neither pauses nor ends gets
// MORE once the client has taken what it sent. A client that goes meanwhile
// ends the pause, and the handler gets http::CLOSED. Needs
// Config.mail_slots and max_waiting, as plod::ask does. Past max_waiting,
// goose-http has no room for the pause, and the route fails with 503
// unavailable, which cuts the response short (http::cut), so the client
// doesn't take it for whole, and the handler gets CLOSED: a stream begun
// with its pause (the begin above, plod::sse_begin) gets the 503 before its
// head instead. 500 not_sending without a response begun and open, 500
// already_waiting while a plod::ask is outstanding, whose wait it would
// replace, and 500 not_served outside serve and serve_one.
//
// Returns the stream's address, the same at each pause of the response:
// http::wake(to, 0) on the worker, as from its mail function (serve's M),
// ends the pause with a WAKE. A wake is a doorbell: it says to look again,
// and may come with nothing new. The address is stale, and http::wake
// returns http::STALE, once the route no longer pauses: at its end, its
// CLOSED, or a call that doesn't pause again. A wake that comes while the
// route asks a lane (plod::ask) doesn't end the ask: the pause after it
// gets it, as a WAKE on the loop's next pass, or at its TIMEOUT when the
// worker's box is full.
fn pause<S, A, R>(cx: Cx<S, A, R>&, ms: i64) -> http::MailAddress {
    var x .= cx.ex;
    guard x else { fail(cx, 500, "not_served"); }
    guard (x.mode & SENDING) != 0 && cx.out.stream.open else { fail(cx, 500, "not_sending"); }
    // A second pause in a call resets the time, as v0.5.35's did; one after
    // an ask would replace the ask's wait.
    if is_waiting(cx) && (x.mode & ASKED) != 0 { fail(cx, 500, "already_waiting"); }
    return booked(cx, x, http::later(cx.out, ms));
}

// Pauses a route before its response has begun for ms milliseconds, with u
// in cx.state.use, as for a long poll: the handler is called again with
// http::TIMEOUT then, or with http::WAKE when the route is woken sooner, and
// answers or waits again. Returns the route's address, which wakes it as
// the paused response's does (the pause above). Past max_waiting, or with
// no mail slots, goose-http has no room for the pause, and the route fails
// with 503 unavailable and Retry-After. 500 already_waiting when the route
// waits already, and 500 not_served outside serve and serve_one.
fn pause<S, A, R>(cx: Cx<S, A, R>&, ms: i64, u) -> http::MailAddress {
    var x .= cx.ex;
    guard x else { fail(cx, 500, "not_served"); }
    if is_waiting(cx) { fail(cx, 500, "already_waiting"); }
    let to = booked(cx, x, http::later(cx.out, ms));
    cx.state.use = u;
    x.mode |= PAUSED;
    return to;
}

// to, the address of a wait just asked for, once the exchange waits: fails
// with 503 unavailable where goose-http had no room for it. A wake that
// came during an ask (WOKEN) is given to the wait now, as a WAKE on the
// loop's next pass.
fn booked(cx, x: Exchange&, to: http::MailAddress) -> http::MailAddress {
    guard cx.out.stream.waiting else { unavailable(cx); }
    if (x.mode & WOKEN) != 0 {
        x.mode &= ~WOKEN;
        http::wake(to, 0);
    }
    return to;
}

// Gives the route, with u in cx.state.use, the events of the waits it
// begins itself with goose-http, as on a socket with http::wait_socket, or
// for mail with http::later, such as a database pool's: the handler is
// called again with http::WAKE when the socket is ready or the mail comes,
// with its bytes in cx.reply, http::TIMEOUT when the time limit passes, and
// http::CLOSED, writing nowhere, if the client goes during a wait. A wait
// goose-http has no room for is refused in its call: the route checks
// cx.out.stream.waiting after it, as goose-http's docs say. It holds for
// the rest of the exchange, so a plod::ask's TIMEOUT comes to the route too,
// in place of Plod's 504. 500 not_served outside serve and serve_one.
fn own_waits<S, A, R>(cx: Cx<S, A, R>&, u) {
    var x .= cx.ex;
    guard x else { fail(cx, 500, "not_served"); }
    cx.state.use = u;
    x.mode |= OWNED;
}

// Calls the route again with http::WAKE, in u's case function, once the
// worker has handled the rest of this pass's events: every route that called
// after_pass in the pass has run before the first WAKE, so the first can
// commit what they all wrote, as group commit does. Mail that comes mid-pass
// delivers the wakes asked so far early, which splits a group. The route owns
// its waits from here, as with plod::own_waits: it gets the TIMEOUT after ms
// if the wake can't be queued, and the CLOSED of a client that goes, which
// must settle what it wrote too. Needs Config.mail_slots and max_waiting, as
// http::later does: past max_waiting, or without them, the route fails with
// 503 unavailable and Retry-After, so a route calls it before it writes.
// serve_one gives the WAKE only from its wakes. 500 already_waiting while a
// plod::ask is outstanding, whose wait it would replace, and 500 not_served
// outside serve and serve_one.
fn after_pass<S, A, R>(cx: Cx<S, A, R>&, u, ms: i64 = 1000) {
    var x .= cx.ex;
    guard x else { fail(cx, 500, "not_served"); }
    if is_waiting(cx) && (x.mode & ASKED) != 0 { fail(cx, 500, "already_waiting"); }
    let to = http::later(cx.out, ms);
    guard cx.out.stream.waiting else { unavailable(cx); }
    own_waits(cx, u);
    http::wake(to, 0);
}

// Sends data, the next piece of the response plod::begin began, or bytes as
// they are on a connection plod::upgrade took.
fn send(cx, data: const u8[:]) {
    var x .= cx.ex;
    if x {
        if (x.mode & CODED) != 0 {
            send_coded(x, cx.out, data);
            return;
        }
    }
    http::send(cx.out, data);
}

// Ends the response plod::begin began, with trailers when it's chunked
// (http::end), or closes a connection plod::upgrade took. The route has
// finished: it gets no more calls, CLOSED included.
fn end<S, A, R>(cx: Cx<S, A, R>&, trailers: const u8[:] = "") {
    var x .= cx.ex;
    guard x else {
        http::end(cx.out, trailers);
        return;
    }
    if (x.mode & CODED) != 0 { end_coded(x, cx.out, trailers); } else { http::end(cx.out, trailers); }
    x.mode &= KEPT | ASKED | GATHERING;
}

// What a response plod::begin begins inside plod::compressed does: these
// leave it as written. plod.compression overloads them for an Exchange, and
// where a program imports it, its overloads win, as a concrete match does
// over a generic one (spec §7.1), so that the core neither imports
// goose-compress nor keeps a byte for it. begin_coded returns whether it
// began the response; the others run only for one it began with an encoder
// (CODED), at each plod::send, at plod::end, and at CLOSED.
fn begin_coded(x, out: http::Reply, req: const http::Request&, status: i32, content_type: const u8[:],
               length: i64) -> bool {
    return false;
}

fn send_coded(x, out: http::Reply, data: const u8[:]) { http::send(out, data); }

fn end_coded(x, out: http::Reply, trailers: const u8[:]) { http::end(out, trailers); }

fn release_coded(x, out: http::Reply) {}

// Answers a GET or HEAD with the file at path, as http::serve_file does:
// 200, 206 for a range, 304 when the request's validators match, or 416,
// with ETag, Last-Modified, and Accept-Ranges, and a Content-Type of
// content_type, or by path's extension when it's empty
// (http::content_type_of). body, a field of the request state, holds
// what is left to send, and u goes in cx.state.use: the case function
// calls cx.send_file(body) for each call, which sends the rest and
// closes the file. A response with nothing to send, as for HEAD or 304,
// gets no calls. Fails with 404 file_not_found for no file, or a
// directory, at path, 403 forbidden where reading it isn't allowed, and 500
// file_unreadable. Inside plod::compressed, the file goes as it is: coded on
// the fly, it would lose its Content-Length, its ranges, and the loop's
// sendfile.
fn file<S, A, R>(cx: Cx<S, A, R>&, path: const u8[:], body: http::FileBody&, u, content_type: const u8[:] = "") {
    let f, status = http::open_file(path);
    serve_opened(cx, f, status, if content_type.len > 0 { content_type } else { http::content_type_of(path) }, body,
                 u);
}

// Answers a GET or HEAD with the file in dir that the route's path parameter
// name names, as plod::file does, or with the copy http::open_precompressed
// picks by the request's Accept-Encoding, under the original's type. The
// parameter is decoded once, by http::file_path, which refuses a "." or ".."
// segment, a backslash, a colon, or NUL: 404 file_not_found, as for no file.
// An empty name, or one that ends in '/', serves the index.html in that
// directory, if any; a directory named without the '/' is 404, as no file is,
// since its page's relative links would resolve against its parent.
fn files<S, A>(cx: Cx<S, A, http::Router>&, dir: const u8[:], name: const u8[:], body: http::FileBody&, u) {
    let path = files_path(cx, dir, name);
    let f, status = http::open_precompressed(cx.req, path);
    serve_opened(cx, f, status, http::content_type_of(path), body, u);
}

// Answers as plod::files does, with the files of at most 128 KB over TLS, h2,
// and HTTP/3, and 64 KB over plain HTTP/1.1, kept in the worker's cache,
// within budget bytes, and sent whole from there
// (http::serve_cached). Each request checks the file it serves with a stat,
// and reads it again where it changed. Larger files, and those past the
// budget, are read from the disk as plod::files reads them.
fn cached_files<S, A>(cx: Cx<S, A, http::Router>&, dir: const u8[:], name: const u8[:], budget: i64,
                      body: http::FileBody&, u) {
    let path = files_path(cx, dir, name);
    let status = http::serve_cached(cx.req, cx.out, path, http::content_type_of(path), budget, body);
    file_failed(cx, status);
    file_sending(cx, u);
}

// The path in dir that the path parameter name names, for plod::files.
fn files_path<S, A>(cx: Cx<S, A, http::Router>&, dir: const u8[:], name: const u8[:]) -> u8[>..] {
    var path: u8[>..] = [];
    guard http::file_path(dir, http::param(cx.router, name), path) else { fail(cx, 404, "file_not_found"); }
    if path.len == 0 || path[path.len - 1] == '/' { path.append("index.html"); }
    return path;
}

// plod::file's answer for f, which open_file or open_precompressed opened
// with status.
fn serve_opened<S, A, R>(cx: Cx<S, A, R>&, f: http::File, status: i32, content_type: const u8[:],
                         body: http::FileBody&, u) {
    file_failed(cx, status);
    http::serve_file(cx.req, cx.out, f, content_type, body);
    file_sending(cx, u);
}

// Fails the route for a file's status other than 200.
fn file_failed<S, A, R>(cx: Cx<S, A, R>&, status: i32) {
    if status == 404 { fail(cx, 404, "file_not_found"); }
    if status == 403 { fail(cx, 403, "forbidden"); }
    if status != 200 { fail(cx, 500, "file_unreadable"); }
}

// Puts u in cx.state.use for the MORE calls of a file's response still open.
fn file_sending<S, A, R>(cx: Cx<S, A, R>&, u) {
    guard cx.out.stream.open else { return; }
    cx.state.use = u;
    var x .= cx.ex;
    guard x else { return; }
    x.mode |= SENDING;
}

// Answers 101 and switches the connection to protocol (http::upgrade), with
// u in cx.state.use. The handler is called again with http::BODY and the
// client's bytes in cx.body as they arrive, with no END and no limit, and
// writes with plod::send, bytes as they are, until plod::end closes the
// connection. It gets http::CLOSED once if the client closes first, or the
// route fails, and http::DRAINED after http::after_drain.
// http::upgrade_of(cx.req) says what the request asks to switch to. A route that then waits on a lane (plod::ask) gets the bytes that come
// meanwhile in the resume of the lane's mark, and sets cx.state.use back to
// u's to get them where they went before. An HTTP/2 stream can't switch:
// goose-http answers it 501, and the route gets no calls.
fn upgrade<S, A, R>(cx: Cx<S, A, R>&, protocol: const u8[:], u) {
    http::upgrade(cx.out, protocol);
    upgraded(cx, u);
}

// Gives the route the connection's later bytes, with u in cx.state.use,
// once a 101 has switched its stream; an answer that didn't, as h2's 501,
// leaves it to end as any answer does.
fn upgraded<S, A, R>(cx: Cx<S, A, R>&, u) {
    guard cx.out.stream.open else { return; }
    cx.state.use = u;
    var x .= cx.ex;
    guard x else { return; }
    x.mode |= UPGRADED;
}

// The case function's work for a file plod::file answered: at http::MORE,
// sends the next piece of body, and ends the response after the last; at
// http::CLOSED, closes the file.
fn send_file<S, A, R>(cx: Cx<S, A, R>&, body: http::FileBody&) {
    if cx.kind == http::MORE {
        if !http::send_file(cx.out, body) { end(cx); }
    } else if cx.kind == http::CLOSED {
        http::close_body(body);
    }
}
