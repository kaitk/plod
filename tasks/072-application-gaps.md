# 072: Gaps found in the first application

Status: in-progress (2026-12-21). P-r and P-p are done and P-o is reported as a
goose-http dependency; P-q, P-s, and P-t are open.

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
as the claim implied. A self-wake is sufficient but not required to end the first pause
early (its `TIMEOUT` ends it too), and the unpaused `plod::sse_begin(cx, u)` starts a
catch-up through `MORE` with no first pause. A form that books the timer without pausing
is impossible at goose-http `v0.8.14`, where booking and waiting are one operation in
`http::later`; that would be a goose-http change, so none was attempted. The fix is a
paragraph and an example in `docs/reference.md` §4.2, and `test/sse/sse_catchup.goose`,
which proves the sequence: timed begin, a first page, no `MORE` until the pause ends, the
next page at the `WAKE` without pausing again, then `MORE`.

### P-q: cross-origin changes on cookie-authenticated routes

**Gotcha.** Nothing refuses a change from another origin on a route that a cookie
authenticates: `plod::cookie_auth` reads the cookie alone, and `plod::cors` only adds what
a cross-origin caller is allowed. A cookie route written as the reference shows is open to
a page of the same site, such as a sibling subdomain, which `SameSite` lets through, and
to a browser without `SameSite`. Go 1.25's `http.CrossOriginProtection` is the model:
refuse an unsafe method whose `Sec-Fetch-Site` isn't `same-origin` or `none`, or, without
it, whose `Origin` isn't a listed one or the request's own.

Snowline's stand-in is `same_origin` in `server/middleware.goose`. Start in
`middleware.goose`'s `cookie_auth` and `cors`, and check the current reference's cookie
example before changing it.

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

**Gotcha.** A route that asks a lane at a `BODY` of `plod::body_in_pieces`, to write the
piece, gets the body's `END` during the wait, at the resume its ask named: goose-http
calls `END` right after the last piece of a read, and Plod gives a body that came whole
with its head as a `BODY` and an `END` in one call. The reference says the body waits
during an ask, but not that its `END` doesn't. A resume that doesn't expect it loses the
`END`, and the route waits for nothing. A sentence in the reference would do; holding the
`END` until the ask's reply has come would do more.

Snowline's stand-in is in `server/uploads/routes.goose`, which remembers the `END` in the
request state. Start in `pieces.goose`'s `body_in_pieces`, `waiting.goose`'s `ask` and
`on_reply`, and `runtime.goose`'s event dispatch. Holding the `END` may belong to
goose-http; stop rather than work around it here if so.

### P-t: fields of the route's own on `plod::file`

**Sore point, mild.** `plod::file` takes no fields of the route's own, so a file served
with `nosniff`, `Content-Disposition`, and `Cache-Control` sets them in `cx.out.common`
around the call, through `cx.scratch`, as `plod::cors` does inside. A `fields` block, as
`plod::json_bytes` takes, would do.

Snowline's stand-in is the upload's GET in `server/uploads/`. Start in `pieces.goose`'s
`file` and `files`, `runtime.goose`'s `json_bytes` fields block, and `middleware.goose`'s
`cors`.

## Acceptance criteria

- [x] P-o reports the goose-http dependency that prevents registering workers before
      the first request: no start callback at `v0.8.14` (2026-12-21)
- [x] P-p documents the catch-up stall and the composition that continues it, with a
      regression test (2026-12-21)
- [ ] P-q refuses the cross-origin unsafe methods described above, with hostile tests and
      reference text, or records why the smaller reading is sufficient
- [x] P-r documents the exhaustive `resume` requirement and records the Goose gap
      (2026-12-21)
- [ ] P-s documents or holds the body's `END` during an ask, with a regression test
- [ ] P-t lets a file route add its own fields without manual `cx.out.common` handling,
      with a test and reference text
- [ ] Every row leaves `scripts/test.sh` passing and updates all documentation and
      programs its change touches
