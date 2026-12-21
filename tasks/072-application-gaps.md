# 072: Gaps found in the first application

Status: done (2026-12-21). All six rows are closed: P-r, P-p, P-q, P-s, and P-t
done, P-o reported as a goose-http dependency. `scripts/test.sh` passes at the
final commit.

Snowline found six small Plod gaps while building its support chat. The rows below
were written from the application's side against Plod `v0.6.1`, goose-http `v0.8.14`,
and Goose `v2026.6`. Check every claim against the current code before acting: an
application-side description can be wrong about Plod's insides.

## Read first

- `AGENTS.md`, `agents/goose.md`, `agents/writing.md`, and `agents/pins.md`.
- `docs/reference.md`, `docs/decisions.md`, `docs/architecture.md`, and `CHANGELOG.md`,
  especially `v0.6.0` and `v0.6.1`.
- goose-http's `README.md`, `docs/api.md`, and `docs/patterns.md`.
- The pinned Goose documentation linked in `agents/goose.md`. Read the tutorial before
  writing Goose, and check the specification before assuming a feature exists.

## Rules for every row

- Meet the requirement's intent with the least machinery: usually a name, a default, a
  clear refusal, or a reference sentence, not a redesign. One feature adds no field to
  `Cx` and no code to a shared path.
- Make one commit per row, with its test and every reference, best-practices, tutorial,
  and example page it touches. Those programs build, and `scripts/test.sh` passes before
  the commit. Record a decision in `docs/decisions.md` if the row changes one. Spell out
  any caller change in `CHANGELOG.md`, with before and after.
- A commit is one imperative sentence of at most 72 characters, with no body or trailers.
- Sessions (068), the database on lanes (069), rate limiting (070), public-key JWTs, and
  a job sent without waiting for its reply (P-m) are out of scope. If a row needs one of
  them or a goose-http change, stop and report. A goose-http change is made in goose-http,
  by its rules, from a worktree of its `origin/main`, never worked around in Plod.

## Rows

### P-o: worker addresses before the first request

**Sore point; reported 2026-12-21 as a goose-http dependency.** A worker's address
exists only once its loop runs, and Plod calls the program only for requests and
mail, so a lane that mails workers learns each address from a route: each worker's
first stream asks the writer with `http::worker_address()` before it reads, and the
writer keeps the list. A start function `plod::serve` calls once with the worker's
address, or a lane opened with the workers to mail, would register them before the
first request.

Snowline's stand-in is `Writes.Listen` in `server/delivery/routes.goose`. Start in
`runtime.goose`'s `serve` forms, `waiting.goose`'s `lane_open`, and goose-http's
`http::worker_address` documentation. Check whether goose-http offers a start callback
before designing around its absence.

Checked against goose-http `v0.8.14`: it has no call between a worker's address
existing and its loop's first event. The address is assigned when `open_waiting` opens
the loop's box and `http::worker_address()` returns it; called before the loop it is
stale, as `docs/reference.md` already says, and `docs/decisions.md` records that
goose-http has no call before the loop's first event. `plod::lane_open` opens only the
lane's own threads, so a lane cannot be opened with workers that don't exist yet, and
a registration job sent without waiting for its reply is P-m, out of scope. The
dependency is a per-worker start hook in goose-http, called once the loop's box is open
with the worker's address, covering both loops and the TLS and HTTP/3 forwarders; it
is made in goose-http, by its rules, from a worktree of its `origin/main`. No Plod
file changes for this row.

### P-p: the first pause of an SSE catch-up

**Gotcha, mild; done 2026-12-21.** `plod::sse_begin(cx, u, ms)` books the timer by
pausing, so the stream gets no `MORE` until that pause ends. A stream that sends a
first page of a catch-up and returns, as at any later call, stalls until its heartbeat;
it must wake itself (`http::wake` of its own address) to send the next at the `WAKE`.
The reference says "no `MORE` comes until the pause ends", but not what it means for a
stream that begins with more to send. A form that books the timer without pausing, or a
sentence and an example in the reference, would do.

Snowline's stand-in is the `http::wake(to, 0)` after `plod::sse_begin` in
`server/delivery/routes.goose`. Start in `sse.goose`, `pieces.goose`'s `begin` and
`pause`, and `docs/reference.md` §4.2.

Checked against the current code: the stall is real only for the first, booked pause.
`sse_begin(u, ms)` calls `begin` with `ms`, which books `http::later` before the head is
written, and no `MORE` comes while the exchange waits; but a later call that sends
without pausing again does get `MORE` next, so a catch-up does not stall at every page
as the claim implied. A self-wake that is sent ends the first pause early but is not
required (its `TIMEOUT` ends it too, and a wake the worker's box drops leaves the pause
running), and the unpaused `plod::sse_begin(cx, u)` starts a
catch-up through `MORE` with no first pause. A form that books the timer without pausing
is impossible at goose-http `v0.8.14`, where booking and waiting are one operation in
`http::later`; that would be a goose-http change, so none was attempted. The fix is a
paragraph and an example in `docs/reference.md` §4.2, and `test/sse/sse_catchup.goose`,
which proves the sequence: timed begin, a first page, no `MORE` until the pause ends, the
next page at the `WAKE` without pausing again, then `MORE`.

### P-q: cross-origin changes on cookie-authenticated routes

**Gotcha; done 2026-12-21, documentation only.** Nothing refuses a change from
another origin on a route that a cookie authenticates: `plod::cookie_auth` reads the
cookie alone, and `plod::cors` only adds what a cross-origin caller is allowed. A
cookie route written as the reference shows is open to a page of the same site, such
as a sibling subdomain, which `SameSite` lets through, and to a browser without
`SameSite`. Go 1.25's `http.CrossOriginProtection` is the model:
refuse an unsafe method whose `Sec-Fetch-Site` isn't `same-origin` or `none`, or, without
it, whose `Origin` isn't a listed one or the request's own.

Snowline's stand-in is `same_origin` in `server/middleware.goose`. Start in
`middleware.goose`'s `cookie_auth` and `cors`, and check the current reference's cookie
example before changing it.

Checked against the current code: `cookie_auth` does read the cookie alone, and
`jwt_cookie` delegates to it, but the claim that nothing refuses is wrong as a
universal claim. `cors` refuses an `Origin` it doesn't list with 403
`origin_not_allowed`, and the reference's cookie example (§1.2) is a `set_cookie`
example, not a `cookie_auth` route, so "a cookie route written as the reference
shows" was inaccurate. The residual gap is real: no `Sec-Fetch-Site` policy exists
anywhere, and a request without `Origin`, or with an origin `cors` lists, reaches the
protected block. The fix is documentation only. A runtime refusal is a stop for this
branch: the session helper's CSRF decision belongs to task 068, a new general
`plod::same_origin` middleware would be a new public API, and a default origin check
inside `cookie_auth` or `cors` would change shared authentication and CORS paths,
which the project rules reject for one feature. The reference now says, in §2 after
the middleware table, that `cookie_auth` and `jwt_cookie` authenticate the cookie
alone and don't check the request's origin, that `SameSite=Lax` still leaves a
state-changing `GET` and a sibling subdomain's pages unprotected (same-site is not
same-origin), that on every method but `GET`, `HEAD`, and `OPTIONS` a
cookie-authenticated route must check `Origin` or `Sec-Fetch-Site` itself and refuse
a cross-origin request, that `cors` is not a substitute (it refuses an unlisted origin
only where the program puts it, and lets a request without `Origin` through), and
that WebSocket routes, which use `GET`, need their own origin check; §1.2 and §4.3
cross-reference the rule. This closes the row under the acceptance criterion's
"records why the smaller reading is sufficient" branch.

### P-r: the `Use.None` resume

**Sore point, mild; done 2026-12-21.** Every variant of `Use` needs a `resume`,
`Use.None` too. Without it the dispatch in the `serve` forms that take `resume` doesn't
compile. Plod could not supply a default: Goose specification §8.2 checks case-function
dispatch exhaustively and passes no case's defaults, while §7.1 lets a catch-all overload
take every variant before tag dispatch. The chosen fallback is a sentence where
`docs/reference.md` introduces `Use`, a language-gap entry in `docs/goose-findings.md`,
and `test/errors/resume_none.goose`. There is no runtime API change. Do not redo this row
without new evidence.

### P-s: a body's `END` during an ask

**Gotcha; done 2026-12-21, a reference rule and a regression test.** A route that asks a
lane at a `BODY` of `plod::body_in_pieces`, to write the piece, gets the body's `END`
during the wait, at the resume its ask named: goose-http calls `END` right after the last
piece of a read, and Plod gives a body that came whole with its head as a `BODY` and an
`END` in one call. The reference says the body waits during an ask, but not that its
`END` doesn't. A resume that doesn't expect it loses the `END`, and the route waits for
nothing. A sentence in the reference would do; holding the `END` until the ask's reply has
come would do more.

Snowline's stand-in is in `server/uploads/routes.goose`, which remembers the `END` in the
request state. Start in `pieces.goose`'s `body_in_pieces`, `waiting.goose`'s `ask` and
`on_reply`, and `runtime.goose`'s event dispatch. Holding the `END` may belong to
goose-http; stop rather than work around it here if so.

Checked against the current code: the `END` does reach the ask's resume. `try_ask`
replaces `cx.state.use` with the ask's variant, and every later call dispatches on the
variant current at that call, so for a body that came whole with its head Plod's `after`
gives the `BODY` and then the `END` in the same turn, the `END` going to the resume the
ask named, and goose-http likewise calls `END` right after the last piece of a read on
HTTP/1.1. A resume that ignores the `END` loses it: `after` clears `RECEIVING` at the
`END`, so it is not sent again. Two claims were wrong. HTTP/2 holds the `END` while the
exchange waits (goose-http `v0.8.14`, h2.goose), so the `END` comes during an ask only
for HTTP/1.1 same-read pieces and a whole body's synthetic `END`, not always. And the
route does not wait for nothing: the ask remains waiting, and an unconditional
`plod::answer` at the `END` fails the route with 500 `not_a_reply` rather than hanging.
Holding the `END` until the ask's reply came was not attempted: the HTTP/1.1 same-read
ordering is goose-http's own, and deferring Plod's synthetic `END` for a whole body would
need pending and replay machinery in runtime.goose, a redesign, goose-http promising no
later `END` for a whole request. The fix is the rule `docs/reference.md` §4 now states
after its event table, that every call uses the variant in `cx.state.use` at that call,
so an ask at a body's `BODY` sends the `END` to the ask's resume before the `REPLY` where
one already follows (a body taken with `http::take_input` keeps coming during the wait,
in either order against the `REPLY`), and that a resume a body's events can reach checks
`cx.kind` before
it answers and remembers in the request state an `END` its reply needs, and
`test/serve_one/body_ask.goose`, which proves the sequence for a whole body: the `BODY`
at the upload's resume, the `END` at the ask's resume before the `REPLY`, and the answer
at the `REPLY` with the remembered `END`.

### P-t: fields of the route's own on `plod::file`

**Sore point, mild; done 2026-12-21, reference text and test assertions, no
source change.** `plod::file` takes no fields of the route's own, so a file
served with `nosniff`, `Content-Disposition`, and `Cache-Control` sets them in
`cx.out.common` around the call, through `cx.scratch`, as `plod::cors` does
inside. A `fields` block, as `plod::json_bytes` takes, would do.

Snowline's stand-in is the upload's GET in `server/uploads/`. Start in `pieces.goose`'s
`file` and `files`, `runtime.goose`'s `json_bytes` fields block, and `middleware.goose`'s
`cors`.

Checked against the current code: the file calls do take no fields block
(`pieces.goose`'s `file`, `files`, and `cached_files`), and `plod::json_bytes` does have
one (`runtime.goose`), but the manual `cx.out.common`/`cx.scratch` workaround is not
needed. goose-http `v0.8.14` already provides `http::insert_field(out, mark, name,
value)` (message.goose, documented in its docs/api.md), which adds a field at a saved
mark, `out.buf.len` from before the response began: the field goes at the end of the
head, before its blank line, and the bytes after it, already-buffered body bytes
included, move up, for a head still open and one already ended alike; `cx.out` is
public, so a route calls it directly around the file call. A `json_bytes`-style block
around the file call would not work: `serve_opened` delegates the whole answer to
`http::serve_file`, whose `file_head` writes the head and sometimes ends it itself
(304, 416, HEAD, an empty file), and `http::serve_cached` can send the whole cached body
in the request's turn, while `plod::field` only appends at the buffer's current end and
is valid only while the head is open. No source change was made, and no overload or
`Cx` field added: the capability already exists at the pin, and a fields block would add
machinery without adding capability. The fix is the reference guidance and the
assertions: `docs/reference.md` now documents the mark/`http::insert_field` shape right
after the file-call table, and `test/pieces/send_file.goose` and
`test/pieces/files.goose` capture the mark around the file call and insert
`X-Content-Type-Options`, `Content-Disposition`, and `Cache-Control` with the boolean
results asserted true, then check the fields present on the 200, 206, 304, HEAD, and
cached whole answers and absent on the file-open error answer, where the `plod::fail`
unwinds before the insertions.

## Acceptance criteria

- [x] P-o reports the goose-http dependency that prevents registering workers before
      the first request: no start callback at `v0.8.14` (2026-12-21)
- [x] P-p documents the catch-up stall and the composition that continues it, with a
      regression test (2026-12-21)
- [x] P-q records why the smaller reading is sufficient: the reference states the
      cookie-authenticated route's origin-check duty, and a runtime refusal is left to
      task 068 (2026-12-21)
- [x] P-r documents the exhaustive `resume` requirement and records the Goose gap
      (2026-12-21)
- [x] P-s documents the body's `END` during an ask and what a resume must do with it,
      with a regression test (2026-12-21)
- [x] P-t lets a file route add its own fields without manual `cx.out.common` handling,
      with a test and reference text (2026-12-21: no source change needed, goose-http
      `v0.8.14`'s `http::insert_field` at a saved mark already does it; documented in
      `docs/reference.md` and asserted in `test/pieces/send_file.goose` and
      `test/pieces/files.goose`)
- [x] Every row leaves `scripts/test.sh` passing and updates all documentation and
      programs its change touches (2026-12-21)
