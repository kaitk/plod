# Changelog

What each tag adds. Each release names the Goose compiler it was built and tested with.
Plod was named goose-rest up to `v0.3.4`; the entries before `v0.4.0` keep that name.

## v0.7.1 (2026-12-30)

goose-http `v0.10.0`, from `v0.9.0`, and goose-acme `v0.0.9`, from `v0.0.8`. No program
changes its code but its pins. Built with Goose `v2026.6`, and goose-compress `v0.1.8`,
goose-hash `v0.0.10`, and goose-tls `v0.0.12`, as before.

Changed, by goose-http
([its changelog](https://github.com/kaitk/goose-http/blob/v0.10.0/CHANGELOG.md)):

- With `http::Config.max_trusted` and `http::trust(out)`, clients that a handler knows keep
  their TCP connections at `max_conns`, and others give way. Off by default.
- With `http::Config.head_first`, a handler gets a request's head before its body, and can
  refuse at once. Off by default.
- On h2, a handler that answered before the request's body ended gets no more of it.
- At `max_conns`, `serve_epoll` with several listeners takes waiting clients from each in
  turn.

## v0.7.0 (2026-12-28)

HTTPS by default for a program that names its site, with no proxy in front, and routes that
wait over HTTP/3. goose-http `v0.9.0`, from `v0.8.31`, and goose-tls `v0.0.12`, from
`v0.0.11`. Built with Goose `v2026.6`, and goose-compress `v0.1.8` and goose-hash `v0.0.10`,
as before.

Breaking, and what a program changes:

- `plod::h3_server(fresh)` takes no context, and nothing is released after `plod::serve`:
  HTTP/3's connections use the TLS server's context and chooser. Drop the first argument
  and the `http::release(h3)`.
- A program with a chooser of its own returns a `bool` from `http::tls_hello`: true to go
  on, and false to refuse the client.
- A stop is final: after `http::stop()`, the process's loops don't serve again.

Added:

- `plod.https`, a module that serves the hosts a program names in a `plod::Site`: HTTP/1.1,
  HTTP/2, and HTTP/3 on port 443, with a certificate for each name from Let's Encrypt, or a
  pair of files read again when they change, and port 80, which redirects and answers the
  CA's challenges. Without names, the same program serves plain HTTP. `plod::run_site` runs
  it, `plod::serve` takes its `plod::Serving` in a worker, and `plod::check_site` finds the
  problems with a site's settings. A program that imports it declares goose-tls `v0.0.12`,
  goose-acme `v0.0.8`, and goose-hash `v0.0.10`, and builds with OpenSSL. Not on Windows
  ([tutorial](docs/tutorial/18-https.md), [reference](docs/reference.md#14-a-site-with-https)).
- Routes wait over HTTP/3 as they do over HTTP/2: `plod::ask`, `cx.pause`, and
  `cx.after_pass` failed there with 503.

Changed, by goose-http
([its changelog](https://github.com/kaitk/goose-http/blob/v0.9.0/CHANGELOG.md)):

- `http::Config.memory_budget` covers what HTTP/3's clients hold, in one share with TCP's.
- An HTTP/3 stream whose client holds its response for `Config.write_ms` is reset, and a
  flood of new or reset HTTP/3 connections and requests is limited.
- `http::open_listeners(cfg)`, called in main, finds a port that can't be had before any
  worker starts.

## v0.6.10 (2026-12-26)

Redirects, and goose-http `v0.8.31`, from `v0.8.28`, with which Linux programs no longer
need liburing. No program changes its code but its pins. Built with Goose `v2026.6`, and
goose-compress `v0.1.8`, goose-hash `v0.0.10`, and goose-tls `v0.0.11`, as before.

Added:

- `plod::redirect(cx, status, location)` answers 301, 302, 303, 307, or 308 with a
  `Location` and no body, and takes a block for fields of the route's own, such as a
  sign-in's cookie. Another status, or a `location` that can't be a field's value, fails
  the route with 500 `bad_redirect` ([reference](docs/reference.md#1-context-and-routes)).

Changed, by goose-http
([its changelog](https://github.com/kaitk/goose-http/blob/v0.8.31/CHANGELOG.md)):

- Linux programs no longer need liburing: not `liburing-dev` to build, nor
  `liburing.so.2` to run. Building needs kernel headers from Linux 6.1 or later, which
  `libc6-dev` brings on Debian 12, Ubuntu 24.04, and later.
- On `serve`, requests pipelined behind one that waits cost CPU in step with their
  number, and a TLS client that pipelines and then sends close_notify gets every response.
- With `http::Config.ring_direct`, a listener whose clients filled every ring's file
  table takes clients again as connections close.

## v0.6.9 (2026-12-25)

A function called for each request that has ended, for logs and metrics, and a faster router
for routes that share a prefix. No program changes its code but its pin. goose-http `v0.8.28`,
Goose `v2026.6`, goose-compress `v0.1.8`, goose-hash `v0.0.10`, and goose-tls `v0.0.11`, as in
`v0.6.8`.

Added:

- `plod::serve(cfg, app, fresh, handle, resume, mail, ended)`, and its `serve_epoll`,
  `plod.tls`, and `plod.h3` forms, call `ended(app, state, e)` once for each request that
  has ended, with a `plod::Ended`: the method, the matched route's pattern and its number,
  the innermost scope's pattern, which a 401 from a scope's middleware has too, the status,
  the bytes, the time, and whether the answer was cut short or streamed. Plod's own answers
  count, such as the 504 of a `plod::ask` whose time ran out
  ([reference](docs/reference.md#45-ended-requests)).

Changed:

- A generated router tells Plod which operation it matched, by its path in the schema.
  Generate it again for `ended` to have the route; one generated before still compiles.
- A route that doesn't match is passed over by comparing 8 bytes of the path, not one, so
  routes written out with the same prefix cost less. The last of 60 under `/api/` takes
  17,200 instructions a request over HTTP, from 23,400, and the first about 50 more, of
  12,200 (M1 Pro, macOS, clang). Routes in scopes cost about the same as before.

## v0.6.8 (2026-12-25)

goose-http `v0.8.28`, from `v0.8.27`. No program changes its code but its pins. Built with
Goose `v2026.6`, and goose-compress `v0.1.8`, goose-hash `v0.0.10`, and goose-tls `v0.0.11`,
as before.

Changed, by goose-http
([its changelog](https://github.com/kaitk/goose-http/blob/v0.8.28/CHANGELOG.md)):

- With a memory limit, such as a container's, what a client doesn't read of a response
  waits in the program, where `Config.memory_budget` bounds it, and no longer in the
  kernel. Over h2, a program with little memory sets `Config.h2_pass` lower too.
- A lane's thread and a waiting route take memory for the longest message they find, where
  they took a whole slot's.

## v0.6.7 (2026-12-25)

goose-http `v0.8.27`, from `v0.8.26`. No program changes its code but its pins. Built with
Goose `v2026.6`, and goose-compress `v0.1.8`, goose-hash `v0.0.10`, and goose-tls `v0.0.11`,
as before.

Changed, by goose-http
([its changelog](https://github.com/kaitk/goose-http/blob/v0.8.27/CHANGELOG.md)):

- At `Config.max_conns`, a new client takes the place of the connection that has been idle
  longest, where it waited for one to close. With none idle, it waits as before.

## v0.6.6 (2026-12-24)

gRPC messages compressed with gzip, and goose-http `v0.8.26`, from `v0.8.24`, with the
goose-compress tag it names. No program changes its code but its pins. Built with Goose
`v2026.6`; goose-compress `v0.1.8`, from `v0.1.7`, and goose-hash `v0.0.10` and goose-tls
`v0.0.11` as before.

Added:

- `plod.grpc_gzip`, a module that has `plod::grpc_message` decode messages the client
  compressed with gzip, as the OpenTelemetry Collector does by default. A program that
  imports it declares goose-compress, as one that imports `plod.compression` does.
- `plod::grpc_message` takes a `limit`, 1 MB by default, for a compressed message, as it
  came and decoded. A longer one gets `grpc-status` 8.

Changed:

- A compressed gRPC body whose length isn't its message's gets `grpc-status` 13, as one
  that isn't compressed did, where it got 12.
- goose-compress `v0.1.8`: a program that imports `plod.compression` declares it. Its
  encoders give the same bytes.

goose-http `v0.8.25` and `v0.8.26`
([its changelog](https://github.com/kaitk/goose-http/blob/v0.8.26/CHANGELOG.md)), added,
and not wrapped by Plod:

- `http::decoded_body`, in `http.compression`, which decodes a whole request body sent
  with gzip, such as `plod::body`'s, within a limit.
- `http::mail_wait` can sleep without its spin, for a thread nobody waits on.

## v0.6.5 (2026-12-24)

goose-http `v0.8.24`, from `v0.8.20`, with the goose-hash and goose-tls tags it names.
No program changes its code but its pins, and Plod's own code is as in v0.6.4. Built
with Goose `v2026.6`; goose-compress `v0.1.7` as before, goose-hash `v0.0.10`, and
goose-tls `v0.0.11`.

Changed:

- goose-hash `v0.0.10`, from `v0.0.8`, which `plod.jwt` and `plod.websocket` declare, and
  goose-tls `v0.0.11`, from `v0.0.10`, which `plod.tls` and `plod.h3` do: a program that
  imports one of these declares the same tag. goose-hash's scrypt gives its memory back
  to the OS when it returns, 64 MB at the usual cost, so a lane that checks passwords
  no longer keeps it, and goose-hash checks bcrypt hashes. goose-tls adds `tls::covers`
  and `tls::not_after`, a certificate's names and expiry.

goose-http `v0.8.21` to `v0.8.24`
([its changelog](https://github.com/kaitk/goose-http/blob/v0.8.24/CHANGELOG.md)), fixed:

- `http::forwarded_client` with `Forwarded`: an element it couldn't read hid the hops
  after it, so a client behind a trusted proxy could pass for the proxy. It now hides
  only the hops before it.
- TLS: a response cut short ends its connection without close_notify, so a client that
  checks for it can tell that the body isn't whole.

goose-http, changed:

- `http::peer`, and `http::client` through it, make one system call a connection on
  Linux, rather than one a call.

goose-http, added, and not wrapped by Plod:

- `http::write_fd`, `http::open_connections`, and the refusal's status at `CLOSED`, for
  access logs and metrics.
- `http::STARTED`, which the loop calls the handler with once as a worker starts. Plod
  drops it: no route or mail function is called.

## v0.6.4 (2026-12-22)

A program whose routes wait compiles faster, and goose-http `v0.8.20`, from `v0.8.14`,
which fixes three ways a client that hasn't signed in could take a server down or tie
it up. No program changes its code, except one that calls goose-http's `http::answer`
itself. Built with Goose `v2026.6`; goose-compress `v0.1.7`, goose-hash `v0.0.8`, and
goose-tls `v0.0.10` as before.

Changed:

- `plod::serve`, `plod::serve_epoll`, and `plod::serve_one` compile a program's
  `resume`s once, rather than once at each place that calls them. On an Apple laptop,
  one application's type check went from 27.5 s to 3.2 s, and its build from 54 s to
  28 s. Requests cost the same, within about 1% in requests per second.

goose-http `v0.8.15` to `v0.8.20`
([its changelog](https://github.com/kaitk/goose-http/blob/v0.8.20/CHANGELOG.md)), fixed:

- HTTP/2: a client that lowered its window during a response could stop the whole
  process, and one that sent a header block in many tiny CONTINUATION frames could keep
  a worker busy. A header block now takes at most 64 CONTINUATION frames; more end the
  connection with `ENHANCE_YOUR_CALM`. A server that takes HTTP/2 should upgrade.
- HTTP/3: packets that fail authentication no longer leave connections behind that hold
  memory for good. A server that uses `plod.h3` should upgrade.
- HTTP/2: DATA or trailers still on their way when the server resets their stream, as
  after an answer before the body's end, no longer end the connection and every other
  stream on it. Neither do streams a client opens after the server's GOAWAY. The server
  answers a client's GOAWAY with its own, and frames on a stream never opened end the
  connection.
- HTTP/2: streams that wait for the connection's window take it in turn, so one can't
  starve another.
- HTTP/1.1 on Linux: `Config.write_ms` no longer closes a client that reads a large
  response slowly but steadily, as at 64 KiB/s. One that takes less than about 16 KiB
  per `write_ms` is still closed.
- `http::hold_input` after `http::take_input` pauses the request's body, where it did
  nothing.

goose-http, changed:

- A chunk's size line, extensions included, holds at most 128 bytes, in a request and in
  a response that goose-http's client reads. A request with a longer one gets 400, or
  its connection closes once a response has begun.
- An HTTP/2 stream whose client leaves no window for its response for `Config.write_ms`,
  10 s by default, is reset with `CANCEL`, and a route owed a call gets `http::CLOSED`.
  The connection's other streams go on.
- `http::answer` takes one more function, after the handler. Plod doesn't call it.

goose-http, added, and not wrapped by Plod:

- `http::raise_open_files(need)` raises the process's soft limit on open files. Call it
  in `main` before the workers start, for a server that holds more connections than the
  limit, often 1,024 on Linux and 256 on macOS, allows.
- `http::drop_input(out)` gives up the rest of a request's body, so that a response can
  go out while the upload still comes.

## v0.6.3 (2026-12-21)

Route-level body limits for `post`, `put`, and `patch`, and a body limit on
`plod::json_body` that checks the media type before the size: backwards compatible, no
existing program changes. Built with Goose `v2026.6`; goose-http `v0.8.14`,
goose-compress `v0.1.7`, goose-hash `v0.0.8`, and goose-tls `v0.0.10` as before.

- `plod::post`, `plod::put`, and `plod::patch` take an optional byte `limit`
  (`cx.post(pattern, limit)`), defaulting to no route-level cap while gathering. When
  set, a `Content-Length` over `limit` is refused with 413 `payload_too_large` before
  the body is sent, a chunked body is refused once it passes `limit`, and a body that
  arrived with the head (or after middleware read `plod::body`) is refused before the
  block runs. The limit holds for `plod::body(cx)` and `cx.take<T>()` inside the block.
- `plod::json_body` takes an optional byte `limit` (`cx.json_body(limit)`, 1 MB by
  default) and checks `application/json` (415 `unsupported_media_type`) before reading
  the body against `limit` (413 `payload_too_large`).
- Generated `x-body-limit` routes emit `plod::json_body(cx, n)` directly instead of
  `plod::body(cx, n)` before `plod::take`, so a wrong media type with an oversized body
  gets 415 rather than 413. `plod::take<T>` stays generic.

## v0.6.2 (2026-12-21)

Documentation and tests only, closing the gaps the first application found: this
release breaks nothing, and no program changes. Built with Goose `v2026.6`; goose-http
`v0.8.14`, goose-compress `v0.1.7`, goose-hash `v0.0.8`, and goose-tls `v0.0.10` as
before.

- Where a `resume` goes to `plod::serve`, every variant of `Use` needs a case,
  `Use.None` too: the [reference](docs/reference.md) says so where it introduces
  `Use`, the Goose gap is recorded in `docs/goose-findings.md`, and
  `test/errors/resume_none.goose` must not compile without the case.
- A stream that begins a catch-up with a timed `cx.sse_begin(u, ms)` gets no `MORE`
  until that first pause ends: the reference says so, with the self-wake that ends the
  pause early (a dropped wake leaves it running to its `TIMEOUT`), and
  `test/sse/sse_catchup.goose` proves the sequence.
- `plod::cookie_auth` and `plod::jwt_cookie` authenticate the cookie alone: the
  reference states the origin check a cookie-authenticated route owes on every method
  but `GET`, `HEAD`, and `OPTIONS`, and that `plod::cors` is not a substitute.
- A route that asks a lane at a body's `BODY` gets an `END` already following at the
  ask's `resume`, before the `REPLY` (a body taken with `http::take_input` keeps
  coming in either order against it): the reference says so, and
  `test/serve_one/body_ask.goose` proves it for a whole body.
- A file route adds fields of its own with goose-http's `http::insert_field` at a mark
  saved before the call, for open and ended heads alike: the reference shows the
  shape, and `test/pieces/send_file.goose` and `test/pieces/files.goose` assert the
  fields on the answers that serve a file and their absence on the error answer.
- Registering worker addresses before the first request needs a start callback
  goose-http `v0.8.14` does not have: reported as a goose-http dependency, not worked
  around here.

## v0.6.1 (2026-12-21)

A route names its `resume` when it asks, and a lane's reply carries the answer alone,
so `Config.mail_size` only needs to fit answers. This is a breaking API change despite
the patch number: every program with a lane changes its asks, its `resume`s, and
`plod::lane_open`, as the note under "Breaking" below shows. goose-http `v0.8.14`, whose
`http::closed_reply` builds Plod's own `CLOSED` reply. Built with Goose `v2026.6`;
goose-compress `v0.1.7`, goose-hash `v0.0.8`, and goose-tls `v0.0.10` as before.

Breaking, and what a program changes:

- A route names its `resume` when it asks, and a lane's reply carries the answer alone:
  `cx.ask(lane, job, u)` and `cx.try_ask(lane, job, u)` take `u`, a variant of the
  program's `Use` holding what the `resume` reads, and put it in `cx.state.use`.
  `plod::job` and the lane's mark are gone: `plod::Lane<U>` takes no `Use`, and
  `plod::lane_open<U>(cfg, W)` and `plod::lane_of<U>(box)` no mark. Since no job comes
  back, `Config.mail_size` only needs to fit answers, and 500 `job_too_large` is gone;
  a job still fits a slot of its lane's box, or gets 500 `job_too_long`.
  `plod::answer` and `plod::relay` fail with 500 `not_a_reply` at another event than
  `REPLY`, as `plod::job` did. Each `resume` on a job's variant moves to a `Use`
  variant of the same name, with the fields it reads, so its body stays as it was
  ([reference](docs/reference.md#41-lanes),
  [decision](docs/decision-history.md#one-enum-of-jobs-per-lane)):

  ```rust
  // v0.6.0
  enum Use { None, Write }
  cx.ask(cx.app.writer, Writes.Rename { id: id, name: name });
  fn resume(u: Use.Write, cx) { resume(cx.job<Writes>(), cx); }
  fn resume(u: Writes.Rename, cx) { cx.json(200, cx.answer<Renamed>()); }
  let writer = plod::lane_open<Writes>(http::LaneConfig { .. }, Use.Write, writer_thread);

  // now
  enum Use { None, Rename }
  cx.ask(cx.app.writer, Writes.Rename { id: id, name: name }, Use.Rename);
  fn resume(u: Use.Rename, cx) { cx.json(200, cx.answer<Renamed>()); }
  let writer = plod::lane_open<Writes>(http::LaneConfig { .. }, writer_thread);
  ```

  A `resume` that read the job's fields, as `u.id`, gets them from its variant:
  `Use.Rename { id: i64 }`, filled at the ask. Keep the variant to what the `resume`
  reads, since every connection's request state is the size of `Use`'s largest
  variant: an id, not a message's text or a password.

Fixed:

- The `CLOSED` Plod gives a route that failed or answered early gets its reply from
  goose-http's `http::closed_reply`. An `http::wait_on` there gave back the exchange's
  own timer, sockets, and reply address, and a `send_file` there could take a file that
  nothing closed.

## v0.6.0 (2026-12-21)

goose-http `v0.8.13`, whose waits refuse in the call that asks and whose replies have an
address of their own: every wait of Plod's refuses before anything is sent, and a
stream can ask a lane while its address is out. Built with Goose `v2026.6`;
goose-compress `v0.1.7`, goose-hash `v0.0.8`, and goose-tls `v0.0.10` as before.

Breaking, and what a program changes:

- A lane's reply comes as `http::REPLY`, not `http::WAKE`, and `plod::job` fails with
  500 `not_a_reply` at any other event. A `resume` that tests `cx.kind == http::WAKE`
  for a reply, as an upgraded connection's does, tests `http::REPLY`. A route paused
  with `plod::pause` still gets `WAKE`.
- With no timer free, `plod::ask`, `plod::pause`, and `plod::after_pass` fail with 503
  `unavailable` in the call. `plod::ask` refuses before the job is sent, where the job
  was sent and then answered 503, and `plod::try_ask` returns `plod::NO_ROOM`. A pause
  after `plod::begin` cuts the response, where v0.5.35 ended it in order. `cx.no_room()` is gone, since no
  `TIMEOUT` comes at once: a route that owns its waits reads `cx.out.stream.waiting`
  after `http::later`. `plod::after_pass` is called before the route writes, as
  [`examples/group-commit`](examples/group-commit/main.goose) does.
- `plod::Wake`'s `early` is gone. `no_room: true` makes the route's next wait find no
  timer free; `doorbell: true` is a wake of the exchange's own address, which a route
  that asks gets as `WAKE` while it goes on waiting.
- `cx.sse_event`, `cx.sse_json`, and `cx.sse_retry` return nothing. A name or id the
  browser would misread, or a negative delay, fails the route with 500 `bad_sse_field`,
  which cuts the stream; they returned false, which no caller checked
  ([reference](docs/reference.md#42-server-sent-events)). Since they can fail, so can
  `cx.sse_data`, and a handler that calls any of them outside `plod::route`, as a
  block-form `serve`'s can, no longer compiles: wrap it in `plod::route`.
- `plod::ask` answers a job longer than a slot of the lane's box with 500
  `job_too_long`, as it answers one that doesn't fit a reply's message with 500
  `job_too_large`. It answered 503 `unavailable`, which tells a client to retry a
  request that fails every time ([reference](docs/reference.md#41-lanes)).
- `plod::pause(cx, ms)` and `plod::after_pass` fail with 500 `already_waiting` while
  a `plod::ask` is outstanding, as after one in the same call; they replaced the ask's
  wait. A second pause in a call still sets the time again.
- goose-http `v0.8.13`: `http::NO_ROOM` and `Stream.rearm` are gone. A program that
  calls `http::later` itself checks `out.stream.waiting` after it.

Added:

- `plod::begin(cx, status, content_type, length, u, ms)` and
  `plod::sse_begin(cx, u, ms)` begin a stream paused, booking the pause before the
  head, so a stream with no timer free gets 503 whole rather than begin and be cut.
  They return the stream's address ([reference](docs/reference.md#4-later-calls)).
- A route that fails with 500 writes one line to stderr with the code, method, and
  path, a control byte in them as `\xNN`, at most 10 a second on each worker.
  `job_too_large`'s line gives the reply's message size and what the job needs
  ([reference](docs/reference.md#5-errors)).
- Worker mail: `plod::serve(cfg, app, fresh, handle, resume, mail)` and
  `plod::serve_epoll`, and `plod.tls`'s and `plod.h3`'s forms with `handle` and
  `resume`, call `mail(app, tag, data)` for each message to the worker's own address,
  `http::worker_address()`, with the worker state. A lane mails each worker once after
  a write, and the worker wakes its own streams with `http::wake`. Plod dropped such
  mail without a word; the other forms still drop it, and now say so once on stderr.
  Both forms of `plod::pause` return the route's address for that. A wake during an
  ask doesn't end it: the route's next pause gets it at once
  ([reference](docs/reference.md#44-worker-mail),
  [example](examples/worker-mail/main.goose)).
- `cx.unavailable()`, in the reference: 503 `unavailable` with `Retry-After: 1`, for a
  route's own refusal for load ([reference](docs/reference.md#5-errors)).
- `cx.sse_event(event, data, id)` and `cx.sse_json(v, event, id)`: an event with an
  id, which the browser sends back as `Last-Event-ID` when it reconnects. An empty id,
  or one with CR, LF, or NUL, fails as a bad name does
  ([reference](docs/reference.md#42-server-sent-events)).
- A whole route under test, the jobs it sends included:
  `plod::serve_one(text, app, fresh, cfg, handle, resume) { p => ... }` calls the
  block each time the route waits on `plod::ask`, and
  `lane.play_sent(p) { u, a => ... }` in it runs the job the route sent through the
  lane's `run` and gives the route its reply. Before, a test built the job a second
  time and passed its reply as a `plod::Wake`, so a route that filled a field wrongly
  still passed. `play_sent` runs only this exchange's job and drops the jobs other
  requests left in the box; a job that no lane in the block takes ends the program
  with a message. A `plod::Wake` still gives what the block can't, such as a timeout
  ([reference](docs/reference.md#6-testing),
  [best practices](docs/best-practices/testing.md)).
- `plod::request(method, target, fields, body)`: a request's bytes for `serve_one`,
  with a `Content-Length` for a body.
- `plod.response`, a module of its own that needs goose-http's `http.response`:
  `plod::response(bytes, head_request)` reads what `serve_one` returned into a
  `plod::Response`, its `status` and its `body` with the chunks joined;
  `r.header(name)` gives a field; and `r.shown()` gives the status and body for a
  golden file. Bytes that aren't one whole response, as when a failure cut it short,
  end the program ([reference](docs/reference.md#6-testing)).

Changed:

- On HTTP/1.1, a paused response that finds no timer free is cut and closes its
  connection, where it ended chunked and kept the connection, so a refused
  Server-Sent Events stream reconnects on a new connection.

Fixed:

- An ask after a pause before `plod::begin` that a wake ended got the pause's
  `TIMEOUT` rather than its own 504.
- A route that fails with its response begun has it cut with `http::cut`: HTTP/2 and
  HTTP/3 reset the stream, where they ended it as if whole, and HTTP/1.1 closes the
  connection, as before. So does a body past its limit with a response open, and a
  paused response that finds no timer free, which Plod ended in order, so that a body
  cut by load looked whole.
- On HTTP/2 and HTTP/3, a body past its limit with no response begun, gathered by
  `plod::body` or read with `plod::body_in_pieces`, gets its 413 and the connection
  stays open, where Plod closed the whole connection.
- A reply that came after its ask's `TIMEOUT` reached the route's next wait, and a
  wake during an ask was taken for the reply; each now reaches nothing, or the next
  pause. A lane's message after its reply, as a refusal after `reply_value` or a second
  reply, reached the route's next pause and cut a healthy stream; it's now dropped.
- What the middleware keeps for a later answer, refused by a full gather budget after
  `plod::ask` sent its job, answered 503 with `Retry-After`, which invited a retry that
  ran the job twice; it answers 500 `no_budget_after_send`. A response already begun is
  cut, where the 503 was written into it.
- A wait asked at the `CLOSED` Plod gives a route that failed or answered early, as a
  cleanup's `plod::try_ask`, sent its job and booked a timer no exchange owned; it
  finds no room, as at goose-http's own `CLOSED`.
- `test/httparena/spec.goose` declares goose-http as the entry does.

## v0.5.35 (2026-12-20)

goose-http `v0.8.11`, which sends whole responses to a client that shuts its side, and
`Retry-After` on `plod::ask`'s 503s. Built with Goose `v2026.6`; goose-hash `v0.0.8`,
and goose-compress `v0.1.7` and goose-tls `v0.0.10` as before.

Changed:

- `plod::ask` answers a full lane box and a stopped lane with `Retry-After: 1` on its
  503 `unavailable`, as it answers the gather budget's refusal. A program that called
  `plod::try_ask` to add the header can call `plod::ask`
  ([reference](docs/reference.md#41-lanes)).
- goose-http `v0.8.11`: `http::serve` sends the whole responses to a plain HTTP/1.x
  client that shuts its side after its requests, and then closes; it dropped them.
- goose-hash `v0.0.8`, from `v0.0.6`, which `plod.jwt` and `plod.websocket` declare: a
  program that imports either declares the same tag. It adds scrypt, wipes HMAC's and
  PBKDF2's secrets, and links one more C file, `shim/wipe.c`.

## v0.5.34 (2026-12-20)

goose-http `v0.8.10`, with what a reverse proxy needs, and a `return` that would stop a
worker refused at compile time. Built with Goose `v2026.6`; goose-compress `v0.1.7`,
goose-hash `v0.0.6`, and goose-tls `v0.0.10` as before.

Changed:

- A `return` in the block given to `plod::serve`, `plod::serve_epoll`, or `plod::lane`
  doesn't compile. It ended the worker, or the lane's thread, and left its clients
  waiting. A program with one should put the handler in a named function, which may
  return early ([reference](docs/reference.md#1-context-and-routes)).
- goose-http `v0.8.10`: `http::take_input`, `http::hold_input`, `http::cut`,
  `http::resolve`, and the module `http.response` for proxies, and `http::wait_socket` on
  macOS with `http::serve`. `http::serve` closes a connection whose response ends short
  at a `WAKE`, which stayed open.
- The docs and examples call Plod's functions on their first argument, as
  `cx.take<T>()`. The other form, `plod::take<T>(cx)`, works as before.

## v0.5.33 (2026-12-19)

Fixes from a security audit, in Plod and in goose-http `v0.8.9`, and shorter ways to
write a program's `main`, its resumed routes, and its required parameters. Built with
Goose `v2026.6`; goose-compress `v0.1.7`, goose-hash `v0.0.6`, and goose-tls `v0.0.10` as
before.

To upgrade, **regenerate every `_gen.goose` file**. `plod gen` now refuses some documents
it accepted, listed last under "Fixed": most likely, an array in a request body needs a
`maxItems`.

Added:

- `plod::run(cfg, worker)` and `plod::run(cfg, app, worker)`, a program's `main` in one
  call: the port from the first argument, refused with exit status 2 unless it is from
  1 to 65535, SIGINT and SIGTERM stopping the workers, and `http::run`
  ([reference](docs/reference.md#1-context-and-routes)).
- `plod::serve(cfg, app, fresh, handle, resume)`, `plod::serve_epoll` and
  `plod::serve_one` with the same two functions, for a program whose routes wait: the
  block that sends a later call to `resume`, given by name. The same instructions per
  request ([reference](docs/reference.md#4-later-calls)).
- `plod::scope_param(cx, "/organizations/:org") { org => ... }`, a scope whose prefix
  ends in a path parameter, which its block receives
  ([reference](docs/reference.md#1-context-and-routes)).
- `plod::query_req`, `plod::query_int_req`, `plod::form_req`, `plod::form_int_req` and
  `plod::header_req`: the value alone, or a 400 `name: required`, in place of a reader
  followed by `plod::require`. The same instructions per request
  ([reference](docs/reference.md#3-extractors)).

Changed:

- goose-http `v0.8.9`: `http::file_path` refuses a name with an escaped `/` or an empty
  segment other than the last, so `/static//app.js`, which got the file, gets the
  program's answer for a refused name. A response paused with `later` has `write_ms` for
  its client to take some of it, as any other has.
- Under gcc, a request through `plod::routes` costs 8 to 58 fewer instructions:
  `routes` passes its context to the route by reference, so a route that gcc keeps out
  of line no longer copies it (task 067).
- The tutorial, best-practices, and example programs end a worker with
  `http::exit_on_error(plod::serve(...))`, so that a failed listen ends the process
  with status 1 where it ended with status 0, and stop their lanes with
  `defer plod::lane_stop(lane)` right after the open.

Fixed:

- goose-http `v0.8.9`, for a program that serves h2, h2c, or HTTP/3:
  - HTTP/2 closes a client that stops reading a response paused with `later`, such as
    server-sent events. It kept its connection, whose unsent output grew for as long as
    the route wrote.
  - A client that floods an HTTP/2 connection with resets is cut off before its answers
    fill the memory.
  - HTTP/2 and HTTP/3 refuse a field name that isn't a token, a control byte in a field's
    value, and a `content-length` without a body, as HTTP/1.1 did, and answer `CONNECT`
    with 501.
- goose-http `v0.8.9`: on io_uring, a large HTTP/1.1 response that takes its client longer
  than `write_ms` to read is no longer cut off, as long as the client's socket takes some
  of it within each `write_ms`.
- `plod::timed`, `cors`, `security_headers`, `compressed`, and middleware on
  `plod::scoped`, placed after a route in `plod::routes`, no longer answer a request the
  route already answered. A check inside them, or a refused origin, sent a second
  response, which a client read as the answer to its next request, or replaced the
  answer of a route that waits ([reference](docs/reference.md#2-middleware)).
- A route whose body was gathered, such as a `plod::post` of 100 KB, gets a
  `plod::reply_value` that comes in pieces: it got 502 `reply_too_large`.
- A route that calls `plod::ask` and then fails or answers in the same call gives back
  the bytes promised for the reply. They stayed promised until the worker ended, and
  with the budget full, every `ask` on that worker got 503.
- A request whose body is gathered keeps the limits `http::Config` sets for its head: one
  with more than the default fields or a longer target got an empty 500.
- `plod::cors` adds `Vary: Origin` to the answer to a request without `Origin`, and to
  its 403. A shared cache could give either to a browser on an allowed origin, which
  then refused it.
- `plod::jwt_verify` refuses a key whose secret is empty with `KeyNotFound`, and
  `plod::jwt_sign` ends the program for one. With the secret's variable unset, anyone
  could sign a token that passed ([reference](docs/reference.md#23-jwt)).
- `plod gen`: a query, header, or cookie parameter with a path parameter's name no longer
  replaces the path parameter's type and bounds, and a path parameter repeated in one
  list is an error.
- `plod gen`: a path's `head` operation answers HEAD when the path item lists `get` before
  it. The `get` took those requests, with its own security.
- `plod gen`: a reader checks `maxItems` before it reads each element, not after the whole
  array is built. A 1 MB body of empty objects against `maxItems: 2` took 671 MB, and
  takes 3 MB. Regenerate to get it. The error's `at` is now the first element too many.
- A route that answers its gathered body with `plod::begin` and `plod::end` in one call
  gives the body's bytes back to the worker's gather budget.
- A route that owns its waits (`plod::own_waits`) gets `http::CLOSED` when the worker's
  gather budget can't keep its middleware's fields and Plod answers 503.
- `plod gen`: a reader drops a nullable string's value when its key comes again as
  `null`. **Regenerate every `_gen.goose` file** to get it.
- `plod gen` refuses what it wrote wrong code for, or failed on
  ([generator](docs/generator.md#72-what-it-refuses)):
  - two security schemes whose handlers have one name, as `admin-auth` and `admin_auth`
  - a path item that repeats a method
  - a required property `x` beside a property `has_x`. An optional `x` was refused already
  - an object component that is nullable itself. One that held itself ran the generator
    out of memory. Put the null at each property that refers to it
  - an array of a request body that could take more than 256 MB, because its `maxItems` is
    missing or too high. A 1 MB body could end the program
  - a `maxLength` whose buffer would pass 4 MB: above 1,048,576, or 4,194,304 with a
    format. At 2,147,483,647, the program ended at its first body

## v0.5.32 (2026-12-18)

gzip at level 1 again and the io_uring loop's buffers kept from running dry, over
goose-http `v0.8.8` and Goose `v2026.6`. goose-compress `v0.1.7`, goose-hash `v0.0.6`,
and goose-tls `v0.0.10` as before. No breaking changes, and no change to Plod's own
code.

Changed:

- goose-http `v0.8.8`: gzip and deflate compress at level 1 again, as before v0.5.29's
  goose-http `v0.8.5`; HttpArena's board run showed level 2 losing about 1.6 percent
  net on json-comp. A program that wants level 2 sets it in its `http::Compression`.
- goose-http `v0.8.8`: on Linux 6.10 and later, the io_uring loop's extra enters stop
  once the ring holds as many completions as it has provided buffers. Since goose-http
  `v0.7.0`, at 256 connections a worker, a receive found the buffers used up about once
  a message, which cost the board's echo-ws at 16,384 connections 7 to 8 percent.

## v0.5.31 (2026-12-18)

Small receive buffers under the memory budget, over goose-http `v0.8.7` and Goose
`v2026.6`. goose-compress `v0.1.7`, goose-hash `v0.0.6`, and goose-tls `v0.0.10` as
before. No breaking changes, and no change to Plod's own code.

Changed:

- goose-http `v0.8.7`: under a memory budget, each Linux TCP listener gets a 32 KiB
  `SO_RCVBUF`, so connections that wait for the loop to read them no longer fill a
  container with receive queues. Receive autotuning is off then, so one upload over an
  80 ms path tops out at about 0.4 to 0.8 MB/s. A WebSocket gets a 16 KiB
  `TCP_NOTSENT_LOWAT`, so a client that doesn't read leaves its frames where the budget
  charges them. HttpArena's resilience suite, the entry in a 4 GiB box at 32,768
  connections, 20 s attacks: all 43 survive, each peak at most 2,005 MiB.

## v0.5.30 (2026-12-18)

A memory budget for connections whose clients don't read, over goose-http `v0.8.6` and
Goose `v2026.6`. goose-compress `v0.1.7`, goose-hash `v0.0.6`, and goose-tls `v0.0.10`
as before. No breaking changes, and no change to Plod's own code.

Changed:

- goose-http `v0.8.6`: each worker budgets the connections whose clients don't take
  their responses, 3 MiB each, out of `http::Config.memory_budget`, which defaults to
  the container's cgroup limit; when a worker's share is full, the connection that has
  waited longest is reset, which frees its kernel buffers at once. HttpArena's
  resilience suite, the entry in a 4 GiB box at 32,768 connections: all 43 attacks
  survive, at the same rate (goose-http task 081).

## v0.5.29 (2026-12-18)

No `Server` field by default, gzip at level 2, and files held back from clients that
don't read, over goose-http `v0.8.5` and Goose `v2026.6`. goose-compress `v0.1.7`,
goose-hash `v0.0.6`, and goose-tls `v0.0.10` as before. No change to Plod's own code.

Breaking:

- goose-http `v0.8.5`: responses carry no `Server` field unless the program names one
  in `http::Config.server`, which was `goose`. A program whose clients require the
  field sets it in the `Config` it serves with.

Changed:

- goose-http `v0.8.5`: gzip and deflate compress at level 2 by default, 3 percent
  smaller on small JSON bodies; a worker's 16 KiB read buffer gives a handler a request
  of up to 16 KB whole, so a 10 KB upload no longer comes in pieces; h2 passes follow
  the worker count, 256 KiB at 8 workers and 64 KiB from 32; and a file the loop sends
  waits in the file for a client that doesn't read, which `write_ms` then closes, where
  the kernel took it whole. With these, HttpArena's slow-read, which OOM-killed the
  entry's 4 GiB box, passes in a VM with `tcp_mem` raised as on its host (goose-http
  task 081).

## v0.5.28 (2026-12-17)

A refused connection's linger bounded, over goose-http `v0.8.4` and Goose `v2026.6`.
goose-compress `v0.1.7`, goose-hash `v0.0.6`, and goose-tls `v0.0.10` as before. No
breaking changes, and no change to Plod's own code.

Changed:

- goose-http `v0.8.4`: a refused connection drops at most 64 KiB while it lingers, and
  is reset past that, which frees its socket's queue. On HttpArena's 251 GiB host, the
  resilience suite OOM-killed the entry's 4 GiB box in 14 of 43 attacks, filled with
  the receive buffers of lingering connections. In WSL2 with `tcp_mem` raised as on
  that host, at the suite's 32,768 connections, the entry passes 42 of 43; slow-read,
  which holds each socket's send buffer, still fails (goose-http task 081).

## v0.5.27 (2026-12-17)

Smaller io_uring rings, over goose-http `v0.8.3` and Goose `v2026.6`. goose-compress
`v0.1.7`, goose-hash `v0.0.6`, and goose-tls `v0.0.10` as before. No breaking changes,
and no change to Plod's own code.

Changed:

- goose-http `v0.8.3`: a worker's io_uring rings have 512 entries, where they had
  1,024, and take 68 KiB of kernel memory instead of 132 KiB. The HttpArena entry, 64
  workers: 57 to 51 MiB idle, and about 6 MiB less at the static-h2 and async peaks, at
  the same rate.

## v0.5.26 (2026-12-17)

Timed waits answered in smaller passes, over goose-http `v0.8.2` and Goose `v2026.6`.
goose-compress `v0.1.7`, goose-hash `v0.0.6`, and goose-tls `v0.0.10` as before. No
breaking changes, and no change to Plod's own code.

Changed:

- goose-http `v0.8.2`: `serve`'s io_uring loop answers at most 64 due waits a pass. A
  pass that answered every due wait at once bunched a worker's connections into one
  wave a cycle; with 1,000 connections a worker on a timed route, the rate rose by half
  and latency fell by a third.

## v0.5.25 (2026-12-17)

`plod::cached_files` keeps its file watch with many workers, over goose-http `v0.8.1`
and Goose `v2026.6`. goose-compress `v0.1.7`, goose-hash `v0.0.6`, and goose-tls
`v0.0.10` as before. No breaking changes, and no change to Plod's own code.

Changed:

- goose-http `v0.8.1`: the workers share one inotify instance for the process, where
  each opened one, so 64 workers no longer run past the default limit of 128 a user,
  past which a worker ran a `stat` on its files at every request. Where the watch can't
  be set up for such a limit, the process says so once on stderr.

## v0.5.24 (2026-12-17)

Less memory a worker, and less CPU and memory traffic for static files over h2 and TLS,
over goose-http `v0.8.0`, goose-tls `v0.0.10`, goose-compress `v0.1.7`, and Goose
`v2026.6`. goose-hash `v0.0.6` as before. No breaking changes, and no change to Plod's
own code.

Changed:

- goose-http `v0.8.0`: the large globals of a worker grow on first use, and its
  io_uring rings take 1,024 entries; `plod::cached_files` keeps one copy of each version
  of a file for the process, which every worker's cache shares; h2 over TLS seals
  straight into the buffer it sends (goose-tls `v0.0.10`), 64 KiB at a time, and sends
  once 1 MiB is sealed or the burst is answered (`Config.h2_pass`). In the HttpArena
  entry at 64 workers, idle memory falls from 178 to 73 MiB, and static-h2 takes 8
  percent less CPU a request, with 26 percent less memory traffic.
- goose-compress `v0.1.7`: level 1, the default for `plod::compressed`, is 6 to 10
  percent faster and 2.5 to 3.8 percent smaller on 4 to 8 KB JSON bodies.
- The HttpArena entry's `POST /json` checks the nesting limit as it writes the answer,
  and writes strings with `http::json_string`, where it scanned the body once more
  first: 24 percent less CPU a request.

## v0.5.23 (2026-12-16)

Faster io_uring with many connections a worker below saturation, over goose-http
`v0.7.0` and Goose `v2026.6`. goose-compress `v0.1.6`, goose-hash `v0.0.6`, and
goose-tls `v0.0.9` as before. No change to Plod's own code.

Breaking, for programs that call goose-http's client directly:

- goose-http `v0.7.0`: `http::client` and `http::forwarded_client` read only the field
  the program names, `X-Forwarded-For` by default, where they read `Forwarded` whenever
  a request had one. Plod doesn't call them.

Changed:

- goose-http `v0.7.0`: on Linux 6.10 and later, the io_uring loop no longer leaves
  requests unread while its kernel work waits past the 20 items an enter runs. In the
  HttpArena entry, 8 workers with 4,000 connections on `/delay/10` went from 241,000 to
  347,000 requests a second, and latency from 16 to 11 ms; saturated loads, `/baseline11`,
  and `/json` stayed within the runs' spread. Its client, h2, and HTTP/3 fixes are in its
  changelog.

## v0.5.22 (2026-12-14)

Less memory per worker where Linux's transparent huge pages are `always`, over
goose-http `v0.6.7` and Goose `v2026.6`. goose-compress `v0.1.6`, goose-hash `v0.0.6`,
and goose-tls `v0.0.9` as before. No breaking changes, and no change to Plod's own
code.

Changed:

- goose-http `v0.6.7`: a worker's mailbox keeps transparent huge pages out of its key
  table, sized for `max_conns`, where with huge pages `always` the first key took 2 MB.
  In the HttpArena entry with 64 workers under `always`, idle memory falls from about
  150 MB to 70 MB, and the peak at 4,096 h2c connections from 129 to 175 MB to 101 to
  104 MB, with requests a second within the runs' spread.

## v0.5.21 (2026-12-13)

Less memory per h2 connection, over goose-http `v0.6.6` and Goose `v2026.6`.
goose-compress `v0.1.6`, goose-hash `v0.0.6`, and goose-tls `v0.0.9` as before. No
breaking changes, and no change to Plod's own code.

Changed:

- goose-http `v0.6.6`: an h2 connection keeps up to 24 response heads of up to 320
  bytes to replay, so a static file's head fits, and its kept heads and requests and
  its two HPACK tables take runs that grow with what they hold, where fixed arrays
  held room for the most. An idle h2c connection takes 3.7 KB where it took 31.3 KB.
  In the HttpArena entry with 4 workers at 4,096 connections, baseline-h2c's memory
  falls from about 144 MB to 32 MB and json-h2c's to 53 MB, with requests a second
  within the runs' spread, by goose-http's measurement.

## v0.5.20 (2026-12-12)

Cheaper HTTP/3 requests, over goose-http `v0.6.5` and Goose `v2026.6`. goose-compress
`v0.1.6` and goose-hash `v0.0.6` as before; `plod.tls` and `plod.h3` declare goose-tls
`v0.0.9`. No breaking changes, and no change to Plod's own code.

Changed:

- goose-http `v0.6.5`: each worker reuses what it found in a repeated HTTP/3 request
  field section, HTTP/3 visits only the streams with work, and a flush's QUIC packets
  are sealed in one call. On HttpArena's baseline-h3 profile, 29% fewer user
  instructions a request and 7% more requests a second, by goose-http's measurement.
- goose-tls `v0.0.9`, from `v0.0.8`. A program that imports `plod.tls` or `plod.h3`
  declares it in its root file.
- The HttpArena entry declares goose-postgres `v0.0.17`, from `v0.0.16`, the release
  that imports goose-http `v0.6.5`.

## v0.5.19 (2026-12-12)

Middleware side effects once per request, and a cheaper router, over goose-http
`v0.6.4` and Goose `v2026.6`. goose-compress `v0.1.6`, goose-hash `v0.0.6`, and
goose-tls `v0.0.8` as before. One breaking change, a rename, under "Changed".

Added:

- `plod::once(cx) { ... }` runs its block at the request's first call alone, and
  `plod::later_call(cx)` says whether a call is after the first: with a body longer
  than the read buffer, once it's gathered, or for a later event such as `WAKE` or
  `TIMEOUT`. A middleware's side effects, such as a counter or an audit log, go in
  `plod::once` ([reference](docs/reference.md#2-middleware)).

Changed:

- Breaking: `plod::route_on` is renamed `plod::route_before_body`, the route whose
  block runs before the body is read, and the route for any method without a form of
  its own.
- A route or scope whose pattern differs from the path at its first byte is rejected
  inline, before the full match. What a route matches is unchanged. On HttpArena's
  unary-grpc and unary-grpc-tls profiles, where the gRPC route is the 19th tried,
  9-10% more requests a second.
- goose-http `v0.6.4`: h2 trailers that repeat replay their kept HPACK block, and
  `serve_cached`'s inotify watch is read once a loop pass, not each request.
  `plod::serve_one` makes each call a loop pass of its own, so `plod::cached_files`
  in a test still sees a file changed before the call.

## v0.5.18 (2026-12-11)

`plod.grpc`, and POST, PUT, and PATCH routes that run once with the body whole, over
goose-http `v0.6.3` and Goose `v2026.6`. goose-compress `v0.1.6`; `plod.websocket`
and `plod.jwt` declare goose-hash `v0.0.6`, and `plod.tls` and `plod.h3` goose-tls
`v0.0.8`. One breaking change, to `plod::post`, `plod::put`, and `plod::patch`, under
"Changed".

Added:

- `plod.grpc`, a module `plod` doesn't import: gRPC's unary calls on routes, with
  `plod::grpc_message`, `plod::grpc_reply`, `plod::grpc_status`, and
  `plod::grpc_unimplemented`, over `plod.protobuf`'s messages. A call without
  `TE: trailers` is served too. Not supported: streaming calls, message compression,
  and `grpc-timeout` ([reference](docs/reference.md#71-grpc)).
- `plod::bytes_with_trailers(cx, status, content_type, body) { t => ... }` answers as
  `plod::bytes` does, with the trailers the block adds with
  `plod::trailer(t, name, value)` after the body: HTTP/1.1 gets the body chunked, h2
  and HTTP/3 send them as the fields after the body, and HTTP/1.0 gets the body alone.

Changed:

- Breaking: `plod::post`, `plod::put`, and `plod::patch` gather a body that comes after
  its head before their block, which runs once with it whole; the route's `plod::body`
  limit is checked then. Before, the code before a route's first `plod::body`,
  `plod::take` of a JSON type, or form extractor ran twice for such a body. A route
  that reads its body with `plod::body_in_pieces`, or answers before reading it, is
  `plod::route_on(cx, "POST", pattern)`; inside `plod::post`, `body_in_pieces` fails
  with 500 `body_already_read`. Middleware before the route still runs at both calls
  ([decision](docs/decision-history.md#a-post-put-or-patch-route-gathers-its-body-first)).
  `plod::post_body`, `plod::put_body`, and `plod::patch_body`, which `main` had for a
  while after `v0.5.17` and no release did, are gone: use the method form, with
  `plod::body(cx[, limit])` in the block. On HttpArena's unary-grpc, the entry's
  `GetSum` through `plod::post` serves 4-6% more requests a second than through
  `plod::post_body` (task 064).
- goose-http `v0.6.3`, from `v0.6.1`: the router compares a route's literal segment as
  it reads the path, `http::serve_cached`, under `plod::cached_files`, watches its
  files with inotify on Linux and stats them again only after a change, and HTTP/3's
  send queue holds 256 datagrams. goose-hash `v0.0.6`, from `v0.0.5`, and
  goose-compress `v0.1.6`, from `v0.1.5`, whose level 1 matches greedily, so a body
  compressed at level 1 may differ in size by a few bytes.
- The HttpArena entry declares goose-postgres `v0.0.15`, from `v0.0.11`, whose pool
  checks that an answer is whole once rather than once a row, renders `/fortunes` with
  [goose-template](https://github.com/kaitk/goose-template) `v0.0.1` in place of
  gooseneck (+12% requests a second), and sorts the fortunes with `stable_sort`, which
  merges the rows' two sorted runs in a third of `sort`'s comparisons (+7.7%)
  (task 047).

Fixed:

- `plod.protobuf` refuses a message nested inside 100 others, `plod::PB_MAX_DEPTH`,
  protobuf's own default, with `nested too deeply`. A reader for a recursive message
  recursed once a level, and a body of nested headers alone ran the thread out of
  native stack, which ended the process.
- The HttpArena entry answers a `POST /json` body nested deeper than 512 levels with
  400 `nested_too_deeply` before parsing it. Writing such a document back recursed once
  a level and ended the process, since `json::parse` takes no nesting limit
  ([finding](docs/goose-findings.md#jsonparse-takes-no-nesting-limit-so-a-writer-of-its-tree-can-run-out-of-stack)).

## v0.5.17 (2026-12-11)

`plod.protobuf`, over goose-http `v0.6.1` and Goose `v2026.6`. goose-compress
`v0.1.5`; `plod.websocket` and `plod.jwt` declare goose-hash `v0.0.5`, and `plod.tls`
and `plod.h3` goose-tls `v0.0.8`. No breaking changes.

Added:

- `plod.protobuf`, a module `plod` doesn't import: Protocol Buffers' binary wire
  format, every scalar type, strings, bytes, nested messages, and repeated fields,
  read into the program's own types without allocating, and written to a buffer
  ([reference](docs/reference.md#7-protocol-buffers)).

Changed:

- goose-http `v0.6.1`, from `v0.6.0`: `http::end`'s trailers are sent on h2 and
  HTTP/3, as gRPC's `grpc-status` needs, a plaintext HTTP/1.1 port serves h2c with
  prior knowledge too, `plod::cached_files` keeps files of up to 128 KB over TLS, h2,
  and HTTP/3, and a `later` wait is timed to the microsecond.
- goose-tls `v0.0.8`, from `v0.0.7`, in `plod.tls` and `plod.h3`: a QUIC call on a
  connection whose `quic_accept` failed fails rather than crashes.

## v0.5.16 (2026-12-10)

goose-http `v0.6.0` and Goose `v2026.6`. goose-compress `v0.1.5`; `plod.websocket`
and `plod.jwt` declare goose-hash `v0.0.5`, and `plod.tls` and `plod.h3` goose-tls
`v0.0.7`. No breaking changes in Plod's API; goose-http `v0.6.0` changes
`http::gather_head` and `http::gather_piece`, which a program that gathers its own runs
calls.

Changed:

- goose-http `v0.6.0`, from `v0.5.23`: a gathered body is promised its bytes of the
  worker's gather budget as they arrive, and an HTTP/3 response that ends before its
  request sends STOP_SENDING for the rest of the request.

Fixed:

- A body `plod::body` gathers is promised its bytes of the worker's gather budget as
  they arrive, at most twice what it holds and never past its route's limit, where it
  was promised its whole `Content-Length`, or the limit for a chunked body, at its head.
  About 64 connections that each announced 1 MB and sent a byte every few seconds held
  a worker's 64 MB budget, and every other body the worker gathered got 503 meanwhile.
  A piece the budget can't hold now gets 503 `unavailable` with `Retry-After: 1`
  partway, and the connection closes. goose-http `v0.6.0`'s `http::gather_piece` grows
  the promise.

## v0.5.15 (2026-12-10)

goose-http `v0.5.23` and Goose `v2026.6`. goose-compress `v0.1.5`; `plod.websocket`
and `plod.jwt` declare goose-hash `v0.0.5`, and `plod.tls` and `plod.h3` goose-tls
`v0.0.7`. No breaking changes in the API; goose-http's `write_ms` no longer applies to
h2.

Changed:

- goose-http `v0.5.23`, from `v0.5.22`: an h2 stream that closes frees its body's run
  once, where since h2c came in goose-http `v0.4.0` it could free it twice and corrupt
  a later request or abort the server. h2 and HTTP/3 connections stay open only while
  a stream moves, an h2 or HTTP/3 body without `content-length` is gathered up to the
  handler's limit, h2 and HTTP/3 check `content-length` and `Host` as HTTP/1.1 does,
  and h2 reuses HPACK blocks.

## v0.5.14 (2026-12-10)

goose-http `v0.5.22` and Goose `v2026.6`. goose-compress `v0.1.5`; `plod.websocket`
and `plod.jwt` declare goose-hash `v0.0.5`, and `plod.tls` and `plod.h3` goose-tls
`v0.0.7`. No breaking changes in the API; a program needs Goose `v2026.5` or later, as
goose-http `v0.5.21` does.

Changed:

- Goose `v2026.6`, from `v2026.4`.
- goose-http `v0.5.22`, from `v0.5.20`: the WebSocket client's masks and HTTP/3's
  connection IDs come from the OS's random bytes, and an exchange that waits when its
  worker has no timer free keeps waiting until its `TIMEOUT` comes.

## v0.5.13 (2026-11-14)

goose-http `v0.5.20` and Goose `v2026.4`. goose-compress `v0.1.4`; `plod.websocket`
and `plod.jwt` declare goose-hash `v0.0.4`, and `plod.tls` and `plod.h3` goose-tls
`v0.0.6`. No breaking changes.

Added:

- `plod::after_pass(cx, u, ms)` calls the route again with `WAKE` once the worker has
  handled the rest of its pass of events, so that the pass's first `WAKE` can commit
  every write its routes made, each answered after the commit. `examples/group-commit/`
  shows it.

Changed:

- goose-http `v0.5.20`, from `v0.5.19`: a receive that finds no free buffer waits for
  one, rather than being queued again pass after pass.

## v0.5.12 (2026-11-12)

goose-http `v0.5.19` and Goose `v2026.4`. goose-compress `v0.1.4`; `plod.websocket`
and `plod.jwt` declare goose-hash `v0.0.4`, and `plod.tls` and `plod.h3` goose-tls
`v0.0.6`. No breaking changes.

Changed:

- goose-http `v0.5.19`, from `v0.5.16`: `Config.ring_batch_us` and `Config.ring_direct`
  on io_uring, which a server sets in its `Config` as before, and a WebSocket client.
- Goose `v2026.4`, from `v2026.3`.
- Fields' strings in JSON bodies are escaped with `http::json_string`, which scans for
  the bytes to escape with the runtime's vector search.

## v0.5.11 (2026-10-30)

A security fix for compressed responses in pieces. Goose `v2026.3`, goose-http
`v0.5.16`, goose-compress `v0.1.4`; `plod.websocket` and `plod.jwt` declare goose-hash
`v0.0.4`, and `plod.tls` and `plod.h3` goose-tls `v0.0.6`. No breaking changes.

Fixed:

- Responses in pieces inside `plod::compressed` found their encoders by the
  connection's fd, so two at once on one h2 connection, or on HTTP/3, where every
  exchange has fd -1, could send with each other's encoder: one client's bytes could
  reach another's response. Each now finds its own by its exchange's address
  ([decision](docs/decision-history.md#compression)).

Changed:

- goose-http `v0.5.16`, from `v0.5.15`: later addresses that don't repeat, and an
  address for every exchange, HTTP/3's included.

Goose `v2026.3`, goose-http `v0.5.15`, goose-compress `v0.1.4`; `plod.websocket` and
`plod.jwt` declare goose-hash `v0.0.4`, and `plod.tls` and `plod.h3` goose-tls
`v0.0.6`. No breaking changes.

Added:

- `plod.jwt`, a module `plod` doesn't import, over goose-hash: `plod::jwt_bearer`,
  `plod::jwt_verify`, and `plod::jwt_sign`, for JWTs signed with HS256, with the
  algorithm fixed by the verifier, keys chosen by `kid`, and `exp`, `nbf`, `iss`, and
  `aud` checked ([reference](docs/reference.md#23-jwt)), and `plod::jwt_cookie`, the
  same for a token in a cookie.
- `plod::basic`, `plod::api_key`, and `plod::cookie_auth`, which fail 401 without
  their credential, with `plod::invalid_credentials` for Basic's refusal; and
  `plod::require_role` and `plod::require_any_role`, which fail 403 naming the role
  ([reference](docs/reference.md#2-middleware)).

Changed:

- goose-http `v0.5.15`, from `v0.5.12`: its security fixes, to h2 and HTTP/3 trailers,
  `http::file_path`, HTTP/3's stream and ACK handling, and the keys of exchanges that
  wait, so a reply reaches each waiting h2 stream and no other; and, for a program to
  use directly, shared blobs for one message to many connections (`http.shared`),
  worker addresses, and `http::wake`
  ([goose-http's changelog](https://github.com/kaitk/goose-http/blob/v0.5.15/CHANGELOG.md)).

## v0.5.9 (2026-10-24)

Goose `v2026.3`, goose-http `v0.5.12`, goose-compress `v0.1.4`; `plod.websocket`
declares goose-hash `v0.0.4`, and `plod.tls` and `plod.h3` goose-tls `v0.0.6`. No
breaking changes.

Added:

- `plod::cached_files`: `plod::files`'s answer, with files of up to 64 KB kept in the
  worker's memory within a byte budget, and checked against the disk with a `stat` on
  every request, over goose-http's `http::serve_cached`
  ([reference](docs/reference.md#4-later-calls)). The HttpArena entry
  serves `/static/` with it: static-h2 +60% requests a second
  ([task 062](tasks/062-static-files.md#results)).

Changed:

- goose-http `v0.5.12`: `plod.h3`'s HTTP/3 probes each connection for 1,452-byte
  datagrams.

## v0.5.8 (2026-10-24)

Goose `v2026.3`, goose-http `v0.5.11`, goose-compress `v0.1.4`; `plod.websocket`
declares goose-hash `v0.0.4`, and `plod.tls` and `plod.h3` goose-tls `v0.0.6`. No
breaking changes.

Changed:

- goose-http `v0.5.11`: `plod.h3`'s HTTP/3 does less work a request and holds less,
  with new requests waiting while a connection has 64 KB queued unsent. HttpArena's
  baseline-h3 +25% and static-h3 +11% requests a second, and static-h3's memory 193 to
  119 MiB, in the entry's build
  ([goose-http's task 067](https://github.com/kaitk/goose-http/blob/v0.5.11/tasks/067-http3.md#tuning)).

## v0.5.7 (2026-10-24)

Goose `v2026.3`, goose-http `v0.5.10`, goose-compress `v0.1.4`; `plod.websocket`
declares goose-hash `v0.0.4`, and `plod.tls` and `plod.h3` goose-tls `v0.0.6`. No
breaking changes.

Added:

- `plod.h3`: `plod::serve` and `plod::serve_epoll` with HTTP/3 beside HTTPS, on the
  listeners with `h3`, over goose-http `v0.5.10`'s HTTP/3, and `plod::h3_server` for
  each worker ([HTTPS](docs/reference.md#13-https)). A program that doesn't import it
  opens no UDP socket.

## v0.5.6 (2026-10-24)

Goose `v2026.3`, goose-http `v0.5.9`, goose-compress `v0.1.4`; `plod.websocket`
declares goose-hash `v0.0.4`, and `plod.tls` goose-tls `v0.0.5`. No breaking changes.

Added:

- `plod::bytes(cx, status, content_type, body)` answers bytes as they are, under any
  type, such as a page.
- `plod::json`, `json_bytes`, `text`, `empty`, and `bytes` each take a block, which
  writes fields of the route's own with the new `plod::field(cx, name, value)` or with
  `plod::set_cookie`: `plod::json(cx, 201, p) { plod::field(cx, "Location", url); };`
  ([Context and routes](docs/reference.md#1-context-and-routes)).

Changed:

- `plod::format_fields` writes integers, booleans, and strings through Goose's `json`
  writer (`json::format_int`, `format_bool`, `format_string`), as it already wrote
  floats; a `u64` still goes through `format`. The bytes are the same.

## v0.5.5 (2026-10-24)

Goose `v2026.3`, goose-http `v0.5.9`, goose-compress `v0.1.4`; `plod.websocket`
declares goose-hash `v0.0.4`, and `plod.tls` goose-tls `v0.0.5`. Plod's API is
unchanged; goose-http `v0.5.9` removes `http::ws_admit`, which a program that upgrades
with `plod::ws_upgrade` never called.

Changed:

- goose-http `v0.5.9`: timers fall due by the precise clock, so `plod::pause` and
  a route's time limit answer on time rather than up to a scheduler tick late; a
  worker commits about 1.5 MiB less, from timer tables that grow as used and 64
  io_uring provided buffers rather than 256.
- `plod::ws_upgrade` no longer answers 503 `unavailable` where the gather budget is
  spent: a WebSocket is promised its bytes only while it holds part of a message, so
  idle connections and whole messages cost none, and a message the budget can't hold
  closes its connection with 1013. A worker holds as many WebSockets as
  `Config.max_conns` allows, where the defaults stopped it at 1,021.

## v0.5.4 (2026-10-23)

Goose `v2026.3`, goose-http `v0.5.8`, goose-compress `v0.1.4`; `plod.websocket`
declares goose-hash `v0.0.4`, and `plod.tls` goose-tls `v0.0.5`. No breaking changes.

Changed:

- goose-http `v0.5.8`: `plod::compressed` compresses bodies from 256 bytes, down from
  1,024, since gzip saves bytes on JSON from about 192 bytes on. A route that wants the
  old threshold passes `http::Compression { min_size: 1024, .. }`
  ([Compression](docs/reference.md#21-compression)).
- goose-compress `v0.1.4`: gzip at level 1 takes 12 to 15 percent less time on 4 to 8
  KB JSON bodies, with the same bytes; its level 1 matcher and symbol coder are C.

## v0.5.3 (2026-10-23)

Goose `v2026.3`, goose-http `v0.5.7`, goose-compress `v0.1.3`; `plod.websocket`
declares goose-hash `v0.0.4`, and `plod.tls` goose-tls `v0.0.5`. No breaking changes.

Changed:

- goose-http `v0.5.7` and goose-compress `v0.1.3`: gzip and deflate are faster with the
  same bytes (CRC-32 on the CPU's carryless multiply, an inlined `load32`), and an
  io_uring send made at once reserves its completion before sending. In the HttpArena
  entry, json-comp serves 20% more requests a second.
- The best practices' lane guide sizes a lane's admissions from the requests in flight
  a worker, not its connections, with the HttpArena entry as the example
  ([Lanes](docs/best-practices/lanes.md)).

## v0.5.2 (2026-10-23)

Goose `v2026.3`, goose-http `v0.5.6`, goose-compress `v0.1.2`; `plod.websocket`
declares goose-hash `v0.0.4`, and `plod.tls` goose-tls `v0.0.5`. No breaking changes.

Added:

- `plod::try_reply(a, v)` replies on a lane as `plod::reply_value` does, in one message
  that never waits for room: it returns `http::SENT`, or `http::FULL`, `http::STALE`,
  or `http::TOO_LONG` with nothing sent, and the route's time limit answers a reply not
  sent. `plod::try_refuse(a, status, code)` is `plod::fail` on a lane the same way. For
  a lane that every worker asks, which must not wait on one worker's box
  ([Lanes](docs/reference.md#41-lanes)). `plod::reply_value`, `plod::reply`, and
  `plod::fail` still wait for room.

## v0.5.1 (2026-10-23)

Goose `v2026.3`, goose-http `v0.5.6`, goose-compress `v0.1.2`; `plod.websocket`
declares goose-hash `v0.0.4`, and `plod.tls` goose-tls `v0.0.5`. No breaking changes.

Added:

- `plod::try_ask` asks a lane as `plod::ask` does, but returns its refusal rather than
  answering 503: `plod::NO_BUDGET` when the gather budget can't promise the reply, or
  `http::FULL`, `http::STALE`, or `http::TOO_LONG` from the lane's send. The route
  answers its own way, or pauses and asks again within a deadline
  ([Lanes](docs/reference.md#41-lanes)). `plod::ask` is unchanged.

## v0.5.0 (2026-10-23)

Goose `v2026.3`, goose-http `v0.5.6`, goose-compress `v0.1.2`; `plod.websocket`
declares goose-hash `v0.0.4`, and `plod.tls` goose-tls `v0.0.5`.

Changed:

- `plod::cors` with `origins: "*"` answers `Access-Control-Allow-Origin: *` and never
  sends `Access-Control-Allow-Credentials`, even with `credentials: true`; it used to
  echo any origin with credentials, which let any website read a signed-in user's
  answers. A program that sends credentials lists its origins
  ([reference](docs/reference.md)).

Added:

- An upgraded route, a WebSocket's among them, gets goose-http's `http::DRAINED` after
  it calls `http::after_drain(cx.out)`, so a publisher sends its next batch once the
  last has reached the socket ([WebSocket](docs/reference.md#43-websocket)).
- `plod::files` serves a directory under a `*name` route: a directory's `index.html`,
  `.br`, `.zst`, and `.gz` copies by `Accept-Encoding`, and 404 for a name that would
  leave the directory ([Later calls](docs/reference.md#4-later-calls)).
- `plod::own_waits(cx, u)` gives a route every event of the waits it begins itself
  with goose-http, as on a database pool's sockets with `http::wait_socket`: the
  `WAKE`, the `TIMEOUT`, which Plod then doesn't answer with 504 or 503, and the
  `CLOSED` of a client that goes during a wait
  ([Later calls](docs/reference.md#4-later-calls)).

## v0.4.0 (2026-10-23)

goose-rest is now Plod. The package, its namespace, and its generator take the new
name; error codes, JSON shapes, and HTTP behaviour are as in `v0.3.4`. The repository
is now `github.com/kaitk/plod`; GitHub redirects `kaitk/goose-rest`, so imports of
earlier tags keep working. Goose
`v2026.3`, goose-http `v0.5.4`, goose-compress `v0.1.1`; `plod.websocket` declares
goose-hash `v0.0.4`, and `plod.tls` goose-tls `v0.0.5`.

Breaking changes, and what a program changes:

- The package is `plod`, and its entry `plod.goose`: write
  `import plod from "github.com/kaitk/plod@v0.4.0";` where the root wrote
  `import rest from ...`, and `import plod;` in the files that wrote `import rest;`.
- Every call and type is in namespace `plod`: `rest::get` becomes `plod::get`,
  `rest::Cx` `plod::Cx`, and an overload a program declares, such as
  `fn rest::from_request` or `fn rest::error_body`, `fn plod::from_request` and
  `fn plod::error_body`.
- The optional modules are `plod.compression`, `plod.websocket`, and `plod.tls`.
- The generator is `plod gen`, and its files `import plod;` and call `plod::`:
  regenerate each `_gen.goose`. Its errors start with `plod:`.

## v0.3.4 (2026-10-22)

An HTTP client, from goose-http `v0.5.4`. Goose `v2026.3`, goose-http `v0.5.4`,
goose-compress `v0.1.1`; `rest.websocket` declares goose-hash `v0.0.4`, and `rest.tls`
goose-tls `v0.0.5`. No breaking changes in goose-rest's API.

Added:

- goose-http's `http.client`, its blocking HTTP/1.1 and HTTPS client on goose-tls,
  reaches a goose-rest program through goose-http: a lane imports it to make requests,
  with a JSON body from `rest::format_fields`.

## v0.3.3 (2026-10-22)

A TLS connection's context chosen per connection, from goose-http `v0.5.3`. Goose
`v2026.3`, goose-http `v0.5.3`, goose-compress `v0.1.1`; `rest.websocket` declares
goose-hash `v0.0.4`, and `rest.tls` goose-tls `v0.0.5`. No breaking changes in
goose-rest's API.

Added:

- `rest::serve` and `rest::serve_epoll` in `rest.tls` take goose-http's
  `http::TlsServerOf<C>`, a server with a chooser, as well as `http::TlsServer`. The
  chooser's `http::tls_hello` moves a connection to another context at its
  ClientHello, as ACME's TLS-ALPN-01 needs (`docs/reference.md`, "HTTPS").

## v0.3.2 (2026-10-22)

Faster TLS, from goose-tls `v0.0.5`. Goose `v2026.3`, goose-http `v0.5.2`,
goose-compress `v0.1.1`; `rest.websocket` declares goose-hash `v0.0.4`, and `rest.tls`
goose-tls `v0.0.5`. No breaking changes in goose-rest's API; a program that imports
`rest.tls` moves its goose-tls import to `v0.0.5`.

Changed:

- goose-tls `v0.0.5` cuts its TLS server's overhead: one HKDF and one HMAC context
  reused through a handshake, and records decrypted in place. In goose-tls's own
  measurements, 8.3% less CPU a json-like request, 2.7% a full handshake, and 11.8% a
  resumed one.

## v0.3.1 (2026-10-22)

h2 over TLS, and less memory per TLS connection, from goose-http `v0.5.1`. Goose
`v2026.3`, goose-http `v0.5.1`, goose-compress `v0.1.1`; `rest.websocket` declares
goose-hash `v0.0.4`, and `rest.tls` goose-tls `v0.0.4`. No breaking changes in
goose-rest's API; a program that imports `rest.tls` moves its goose-tls import to
`v0.0.4`.

Added:

- `rest.tls` serves h2 over TLS: a context made with `["h2", "http/1.1"]` as its ALPN
  protocols serves h2 to a client that chooses it and HTTP/1.1 to one that doesn't, on
  one port, through `rest::serve` and `rest::serve_epoll` alike. Handlers don't change
  ([reference](docs/reference.md#13-https)).

Changed:

- goose-tls `v0.0.4`'s TLS 1.3 server, written in Goose over libcrypto, holds 2.9 KB
  per idle connection where libssl's held 28.5 KB, and sends session tickets. The kTLS
  handoff is gone. A client whose ALPN offer shares no protocol with the context's now
  fails with `no_application_protocol`. The build still needs CMake
  and OpenSSL 3.

Fixed, in goose-http:

- On io_uring, a socket a handler waits on with `http::wait_socket` is released when
  the handler answers in the call that waited, or when its h2 stream is reset, rather
  than held open until the connection's next event or close.
- An h2 stream refused with 413, for a body past `Config.max_body`, calls its handler
  with `CLOSED` when it was owed a call, so a socket it holds is hung up.
- An idle h2 connection, h2c or over TLS, is sent GOAWAY before it closes.

## v0.3.0 (2026-10-22)

Shorter routes, goose-http's gather pool for gathered bodies and replies, WebSocket and
HTTPS modules, and helpers for security headers, cookies, Server-Sent Events, and
problem details. Goose `v2026.3`, goose-http `v0.5.0`, goose-compress `v0.1.1`;
`rest.websocket` declares goose-hash `v0.0.4`, and `rest.tls` goose-tls `v0.0.3`.

Breaking changes, and what a program changes:

- `rest::scope(cx, "/p") { ... };` is a block, which owns the paths under its prefix
  and answers a 404 or 405 for them itself. The `bool` `rest::scope` is gone: write the
  block where a program wrote `if rest::scope(cx, "/p") { ... }`.
- `rest::Config` is gone, and `rest::serve`, `rest::serve_epoll`, and `rest::serve_one`
  no longer take `limits`: drop the argument. A program sets its gather budget with
  `http::gather_budget(bytes)` in `main`, before `http::run`; `rest::serve` and
  `rest::serve_one` leave the budget as it is. `rest::GATHER_BUDGET`, `rest::Budget`,
  `rest::Run`, and `Cx.budget` are gone.
- `rest::ask` takes `most`, the reply's limit, `rest::REPLY_LIMIT`, 64 KB, by default,
  promised from the gather pool before the job is sent, and refused there with 503
  `unavailable`. A `rest::reply_value` past it gets 502 `reply_too_large`: pass a
  larger `most` to a lane that replies more.
- A chunked body is refused at its head, with 503 `unavailable` and `Retry-After: 1`,
  when the gather budget can't promise its route's limit, not once it grows past the
  budget.
- goose-http's `TIMEOUT` at once, for want of a timer, is told by its tag
  `http::NO_ROOM`, not by the clock, so a busy loop no longer passes it for a pause's
  own. `rest::ask` answers it 503 `unavailable` with `Retry-After: 1`, where it
  answered 504 `timeout`.
- `rest::body` and `rest::body_in_pieces` called at a later call than the request's
  fail with 500 `body_too_late`, where `rest::body` returned an empty body and
  `rest::body_in_pieces` ended a body after its first piece: read the body at the
  request.

Shorter routes: a program's routes are statements in a row, and scopes are blocks
([reference](docs/reference.md#1-context-and-routes),
[decision](docs/decision-history.md#the-api)).

- `rest::get`, `post`, `put`, `patch`, and `delete` match a method and a pattern, take
  the request, and run their block. The routes and scopes after a route that took the
  request don't match, and the code after it runs.
- `rest::routes` opens the request's one route, and answers 404, 405, OPTIONS, and 501
  itself when its block answered nothing. Inside it, `rest::route` joins that route.
- `rest::scoped(cx) { ... }` runs a middleware's block, inside `rest::routes`, as a
  route of its own that gives the default answer. `rest::cors`, `rest::timed`,
  `rest::security_headers`, and `rest::compressed` run their block in it, so each works
  inside a scope, its errors, 404s, and 405s getting its fields.
- `rest::on` and `rest::otherwise` stay; `rest::otherwise` answers nothing after a
  route that took the request. The generated `dispatch` begins with
  `rest::untaken(cx)`, and answers nothing after a hand-written route that took it.
- `rest::routes`, `rest::otherwise`, and the generated router take a request no route
  took's status from `http::unrouted`, rather than deciding it again.
- The generated `dispatch` passes the context to each operation by reference, which
  saves a copy of `rest::Cx` per request. Regenerate a router to take it.

goose-http's parts in place of goose-rest's own copies
([decisions](docs/decision-history.md#waiting-on-another-thread)).

- Gathered bodies, collected replies, and the fields middleware keeps for a later answer
  are runs of goose-http's gather pool, in place of goose-rest's own spill. Each is
  promised its most when it's admitted, and refused there with 503 `unavailable` and
  `Retry-After: 1`.
- Whether a body came whole is goose-http's `Event.whole`, read where it's given, with
  no bit kept per connection.
- `rest::upgrade` on an HTTP/2 stream, which goose-http answers 501, no longer gives the
  route a `CLOSED`.

WebSocket and HTTPS, each in a module `rest` doesn't import, made of goose-http's parts
([decisions](docs/decision-history.md#websocket-and-https)).

- `rest.websocket`: `rest::ws_upgrade(cx, ws, u, protocol)` answers a WebSocket's
  handshake with 101, its `http::WebSocket` promised its bytes from the gather pool, and
  refuses in the program's error shape: 426 `upgrade_required`, 400 `bad_handshake`, 501
  `not_implemented` on h2, and 503 `unavailable`. `rest::ws_read(cx, ws) { op, data =>
  ... }` gives a case function each whole message, and releases at `CLOSED`
  ([reference](docs/reference.md#43-websocket)). `examples/websocket` is an echo server.
- `rest.tls`: `rest::serve` and `rest::serve_epoll` take goose-http's
  `http::TlsServer`, and serve HTTPS on the listeners that ask for it
  ([reference](docs/reference.md#13-https)).

Helpers:

- `rest::security_headers(cx, cfg) { ... }` adds a prepared security policy to every
  answer inside, errors included, from the `rest::security_html()` or
  `rest::security_api()` presets that `rest::prepare_security_headers` writes once per
  worker ([reference](docs/reference.md#22-security-headers)).
- `rest::set_cookie` and `rest::clear_cookie` write a `Set-Cookie` field through
  goose-http's `http::set_cookie` ([reference](docs/reference.md#12-cookies-out)).
- `rest::sse_begin`, `sse_event`, `sse_data`, `sse_json`, `sse_comment`, and
  `sse_retry` send Server-Sent Events ([reference](docs/reference.md#42-server-sent-events)).
- `rest::problem_body` writes an error as RFC 9457 problem details, chosen with a
  program's `rest::error_body` and `rest::error_type` overloads.
- `rest::pause(cx, ms, u)` pauses a route before a response has begun, with `u` in
  `cx.state.use`.

Benchmarks: `bench/rest.sh count` takes `LOOP=uring`, and tier A's server takes
`SECURITY=1` for the API security headers. Instructions per request, from `bd9967b` on
goose-http `v0.4.3` to `0dd585f` on goose-http `e128cb39`, the commit `v0.5.0` tags,
with goose-http's `count.sh` and 1 million requests a case, one run each, on a Ryzen 7 PRO 6850U (WSL2, kernel 6.18.54, gcc 15.2,
Goose `v2026.3` both sides): on epoll, every case costs the same or less, from 15 fewer
on tier F's `/` to 105 fewer on tier M's 401. On io_uring, most cost less, up to 90
fewer on tier M's 401, but tier A's `/api/me` 401 costs 14 more and tier R's
`/authorizations` 6 more.

## v0.2.1 (2026-10-20)

The tier C benchmark's JWT check scans 16 bytes at a time, and the goose-http pin
moves to `v0.4.3`: faster bearer and header scans, and h2 state kept off epoll's
HTTP/1.1 turns. Goose master `f114b5a`, goose-compress `v0.1.1`.
The tag names `62c340d`, the commit measured in the 2026-10-20 benchmark session.

## v0.2.0 (2026-10-19)

Lanes of several threads, each typed by an enum of its jobs, replies in pieces, and
workers started with `http::run`. Goose master `f114b5a`, since no release has
[aardappel/goose#37](https://github.com/aardappel/goose/pull/37) yet, which `http::run`
and `http::lane_open` need; goose-http `v0.4.0`, goose-compress `v0.1.1`.

- Lanes are goose-http's, and there is one way to use them
  ([reference](docs/reference.md#41-lanes)). Each lane takes a fixed-mode enum of its
  jobs, a variant per use case: `rest::lane_open<U>(cfg, mark, W)` opens a
  `rest::Lane<U, M>` of `http::LaneConfig`'s `threads`, spawning each `thread_fn W(box,
  jobs: rest::Jobs<U>)`, and a thread whose `jobs` names another enum doesn't compile.
  `rest::lane(box, jobs) { u, a => ... }` is a lane thread's loop, `rest::lane_job` one
  job of it, and `rest::lane_stop` stops the lane once the jobs queued are done.
- `rest::ask(cx, lane, job, ms)` sends a variant of the lane's enum to the least busy
  thread and keeps only the lane's mark in `cx.state.use`. The reply carries the job
  back: the mark's `resume` dispatches on `rest::job<U>(cx)`, and the job's `resume`
  reads `rest::answer<T>(cx)`. `rest::ask` fails with 500 `job_too_large` before it
  sends a job that can't fit a message with its length. Breaking: the ask to a box,
  `rest::ask_by`, the tagged `ask`, `rest::asked`, `rest::read_reply`, and
  `cx.state.waiting` are gone.
- `rest::fail` on a lane refuses the job, which fails the route with its status and
  code before the `resume` runs, so a domain's checks serve a route and a lane alike. A
  job that gets no reply answers 500 `no_reply`.
- `rest::reply_value` replies in pieces that the worker collects in its spill, counted
  against `gather_budget`, and the `resume` runs once with the whole reply; past the
  budget the route fails with 502 `reply_too_large`. `rest::reply`'s pieces still go on
  one at a time through `rest::relay`.
- `cx.state.use` keeps a route's variant after it answers, so the `CLOSED` that follows
  an early answer reaches the variant that holds what to release.
- Every program starts its workers with `http::run`, and tests play a lane's job with
  `rest::play`, with no thread.
- The REST benchmark adds ntex on io_uring and Aegon (C++) beside Axum, actix-web, and
  dusty, and the Rust servers share one release profile.

## v0.1.2 (2026-10-16)

A JSON writer from a struct's fields, multipart extractors, and pauses for events sent
over time. Goose `v2026.2` (`3ee3871`), goose-http `v0.3.6`, goose-compress `v0.1.1`.

- `rest::format_fields(out, v)` writes a struct as a JSON object, every field under its
  declared name, through Goose's new `const for`: a program's `format` overload can be
  one line. It doesn't rename a key, leave out a field, or read JSON
  ([reference](docs/reference.md#11-json-from-a-structs-fields)).
- `rest::part`, `part_int`, `part_bool`, and `file_part` read a part of a whole
  `multipart/form-data` body as slices of it, over goose-http's `http::find_part`.
- `rest::pause(cx, ms)` pauses a response begun with `rest::begin`, for events sent over
  time such as Server-Sent Events: the handler is called again with `http::TIMEOUT` and
  sends the next piece.
- An upgraded route that waits with `rest::ask` gets its client's bytes as `BODY`
  meanwhile, and `TIMEOUT` in place of a 504. A second `ask` while one waits fails with
  500 `already_waiting`.
- The REST benchmark server imports goose-http's shared application module, so it does
  the same work outside the framework as goose-http's server.
- The docs call the threads a program asks "lanes", and the Best practices have a
  Testing page.

## v0.1.1 (2026-10-16)

A faster generated router, and goose-http's fix for its emulated ring. Goose `v2026.1`
(`ac759c3`), goose-http `v0.3.4`.

- The generator writes each operation as a function of its own, which `dispatch` calls,
  where it wrote every operation inside `dispatch`. With them all inline, `dispatch`'s
  stack frame grew with the document's routes, and the C compiler's stack probes
  touched it page by page on every request: on 203 routes, more than half a request's
  cycles. Regenerate a router to take it.
- goose-http `v0.3.4`: the ring's emulation over epoll, and over kqueue on macOS, no
  longer leaves a connection waiting for seconds under load.
- The README and the architecture name the event-loop and offload patterns: I/O-bound
  work goes to services, CPU-bound work stays in routes. The best practices show the
  example app's domains and data model.

## v0.1.0 (2026-10-15)

Bodies and responses in pieces, files and upgraded connections, forms, compression, and
bounded memory for gathered bodies, with renamed service calls. Goose `v2026.1`
(`ac759c3`), goose-http `v0.3.3`.

- Bodies and responses in pieces: `rest::body_in_pieces` reads a body of any size as it
  arrives, up to a route's limit, and `rest::begin`, `send`, and `end` send a response
  as the client takes it. Each later call goes to the route's case function, with
  `cx.kind` saying which event it is.
- `rest::file` and `rest::send_file` serve a file in pieces, with ranges, `ETag`,
  `Last-Modified`, and 304; `rest::upgrade` answers 101 and hands the upgraded
  connection's bytes to the route, which `rest::send` writes back raw.
- URL-encoded form extractors: `rest::form`, `rest::form_int`, and `rest::form_bool`.
- An optional `rest.compression` module: `rest::compressed` compresses answers with
  gzip, deflate, or zstd according to `Accept-Encoding`, including responses sent in
  pieces with `rest::begin`. It declares goose-compress at `v0.1.0`.
- The CORS fields and `Server-Timing` that a route's middleware decided reach an answer
  written at a later call: a reply, a body's end, a 504, or a 413.
- `rest::serve_one` takes a waiting route's replies or its timeout (`rest::Wake`), so a
  test can drive a route that asks a service.
- A body with a `Content-Length` is gathered in one run of its exact size.
- A per-worker budget for bodies being gathered, `rest::Config`'s `gather_budget` (64 MB
  by default), passed to `rest::serve` or `serve_one`. A body past it gets 503
  `unavailable` with `Retry-After`.
- The generator's `format: ascii`, and strings of the ASCII formats sized in bytes, not
  four bytes a code point.
- Every JSON string goose-rest writes, in the generated writers and the error bodies,
  goes through goose-http's `http::json_string`, which looks for a byte to escape 16
  bytes at a time. The output is unchanged.
- Docs: tutorial pages on bodies in pieces, long responses, services, limits, testing
  with services, and middleware stacks of a program's own; a Best practices section on
  laying out an application; and the architecture split into how goose-rest works and
  the decisions behind it.
- The tests follow Goose's convention: small programs by area under `test/`, each
  checked against its expected output, run by `test/run_tests.py`.
- API changes: `rest::woken` is `rest::resumed`, and is true for every call after the
  request's first. The service calls are renamed: `rest::answer` is `rest::reply`,
  `rest::answer_value` is `rest::reply_value`, and `rest::wanted` is
  `rest::still_wanted`; the route reads a value reply with `rest::read_reply<T>`, which
  was `rest::reply_value<T>`. `rest::serve` and `serve_one` take an optional
  `rest::Config`.

## v0.0.1 (2026-10-15)

The first tag, of the API goose-rest means to keep: routes, middleware, extractors, and
errors, and a generator for OpenAPI. Goose `v2026.1` (`ac759c3`), goose-http `v0.3.1`.

- The runtime core: `rest::Cx`, `serve`, `routes`, `on`, `route`, `fail`, `json`,
  `text`, `empty`, and `otherwise`, with one error shape a program can replace.
- Extractors: path, query, header, and cookie parameters, `take<T>` for a JSON body or a
  program's own type, `once`, and bodies gathered past the read buffer up to a route's
  limit.
- Middleware: CORS, a bearer check, Server-Timing with the access log, and prefix
  scopes.
- `goose-rest gen`: types, readers, writers, extractors, and a router from an OpenAPI
  3.1 document, with `x-body-limit`; the router answers 405 and `OPTIONS` with
  hand-written routes beside it.
- The TypeScript helper, `ts/api.mts`, typed to the generator's subset.
- Waiting on another thread: `rest::ask`, replies of any size in pieces, and
  `rest::wanted` to skip the work for a client that has gone.
- `rest::serve_one`, to test a handler without sockets.
- Examples: a JSON API with and without a schema, waiting on a thread, and a board's
  API, cross-built and run on arm64 under Docker.
