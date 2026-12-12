# 065: Middleware runs once per request, and `route_on` becomes `route_before_body`

Status: done (2026-12-12); stays here until the next release's CHANGELOG takes the note
below.

## Problem

A route's handler is called again at every later call of a request: when a body larger
than goose-http's read buffer (`Config.max_head`, 8 KB by default) arrives after its
head, and at `WAKE` or `TIMEOUT` after `plod::ask` or `pause`. Middleware before the
route runs again each time: a log line twice, a counter incremented twice, a second JWT
verification. [A POST, PUT, or PATCH route gathers its body
first](../docs/decisions.md#a-post-put-or-patch-route-gathers-its-body-first) records
this as a limit: middleware before the route "must not change state" at either call.

What makes a body late is its size, not the client's speed. On HTTP/1.1, a body that fits
in the read buffer with its head is held by the loop until it is whole, and the handler
is called once, however slowly it arrives. HTTP/2 and HTTP/3 hold DATA the same way up to
the same limit. Only a body over about 8 KB goes to the handler before it is whole, on
every protocol, even when every byte arrives in one read. Small bodies, the common case
(JSON APIs, forms, unary gRPC), already run middleware once. The decisions entry says
"a body that comes after its head", which reads as timing; part of this task is
correcting it.

The cost today falls on a program's own middleware that changes state (a rate-limit
counter, a request-id counter, an audit log) and on `plod::jwt_bearer` and
`plod::jwt_cookie`, which verify a signature twice for a body over 8 KB. Plod's logging
middleware already avoids the double log by logging only the call that answers.

## Decided (2026-12-12)

- Add `plod::once(cx) { ... }`, which runs its block only at the request's first call,
  and `plod::later_call(cx)`, true at every call after the first (the term the docs
  already use). Both read the `GATHERING` bit and the exchange state that Plod already
  keeps in the request's own `Slot`. No new field in goose-http's shared structs or in
  `Cx`, and nothing on the request path for a program that doesn't call them: a call
  costs about 5 to 6 instructions (a pointer load and null test, a mode load and bit
  test, a kind compare). With no exchange, as under the test harness, the call is the
  first.
- Plod's own middleware with side effects (logging, JWT and other authentication, CORS,
  timing, and any other found when each is checked) uses it internally, so the built-in
  middleware runs its side effects once with no effort from the user. A program's own
  middleware uses `plod::once` for its side effects. It still passes the request on at
  both calls, because the route does its work inside the middleware's block. A value the
  side effect produces, such as a request id, goes in `cx.state` for the later call.
  Checked after the block returns, the predicate is already false at a first call that
  left to gather, so the docs say to check it before the block.
- Rename `plod::route_on` to `plod::route_before_body`. This is a breaking change in
  0.x and goes in the CHANGELOG. The new name says what the route is for: its block runs
  before the body is read, which a route using `body_in_pieces` or answering before its
  body needs. It is also the route for any other method (OPTIONS, custom methods), and
  the reference says so.

## Rejected (analysis of 2026-12-12)

- Gathering every body in `serve` before routing, so the handler runs once. It needs an
  opt-out list of routes for uploads (`body_in_pieces`, early answers), outside the
  handler, because the handler is what is skipped: a second list of routes to keep in
  step with the router, passed to every `serve` overload. A 401 or 404 then comes only
  after the whole upload, and with `Expect` the client is told to continue and uploads
  anyway. Anonymous clients could fill the gather budget (64 MB per worker) before any
  authentication runs, so about 64 slow uploads per worker turn legitimate bodies into
  503s. Today the budget is spent only after the middleware passes the request.
- A route table, or a pre-routing pass before the gather. Routes are inline code in the
  handler, so there is no table; a hand list drifts from the code. A pass that routes
  without running middleware is impossible unless every middleware checks a flag, which
  is the predicate above. The first call already is that pass: it routes, finds the
  POST, PUT, or PATCH, and leaves to gather. Its only defect is the side effects, which
  `plod::once` guards.
- A goose-http setting to gather bodies up to N before the first call. It changes a
  shared struct in another repository, only moves the 8 KB threshold (the re-entry
  remains above N), costs memory in every connection, and holds bodies before
  authentication. A program with routine 8 to 64 KB bodies can raise `cfg.max_head`
  today, at the cost of a bigger read buffer and a higher header limit, as the two are
  one setting.

## Acceptance criteria

- [x] `plod::once` and `plod::later_call` in `runtime.goose`, with a test that sends a
      body over 8 KB through a counting middleware and checks the count is 1, and one
      that shows `plod::once` at a `WAKE` call (`test/gather/once_per_request`, through
      `serve_one`: a 100-byte and a 10,000-byte POST, `TIMEOUT` after `plod::pause`,
      `WAKE` after `plod::ask`, and a context with no exchange; and
      `test/gather/route_body`'s `plod::route_before_body` route).
- [x] Each of Plod's middleware helpers checked for side effects, those that have any
      using `plod::once` or `plod::later_call`, and the result listed in the reference.
      None needed a change: see "Done" below.
- [x] `plod::route_on` renamed to `plod::route_before_body` in `middleware.goose`,
      `extract.goose`, `examples/plain`, `test/gather/route_body` (and its expected
      output and `scripts/test.sh`), tutorials 10 and 14, and `docs/reference.md`,
      `docs/architecture.md`, and `docs/decisions.md`; no use of the old name remains
      but the CHANGELOG's and the decisions' history.
- [x] The reference says `plod::route_before_body` is also the route for other methods.
- [x] The decisions entry "A POST, PUT, or PATCH route gathers its body first" says a
      body is gathered when it is longer than the read buffer (8 KB by default), not
      when it arrives late, and names `plod::once`; a new entry records this task's
      decision and the rejected options, and says which sentence it replaces.
- [x] The CHANGELOG names the rename as breaking and the two new functions: Plod keeps
      no unreleased section, so the note is below, for the next release.
- [x] Tier M's instructions per request show no change for a program that doesn't call
      the new functions: tier M's server compiles to the same code (below).

## Done (2026-12-12)

Plod's own middleware needed no change, so the request path of a program that doesn't
call the new functions is the same:

- `timed` writes its log line and fills `Server-Timing` only at the call that answers;
  at the first call of a gathered body nothing is answered and it keeps nothing.
- `cors`, `security_headers`, and `compressed` change only the answer's fields (and
  `compressed` the `OFFERED` bit, which it restores).
- `bearer`, `basic`, `api_key`, `cookie_auth`, `require_role`, and `require_any_role`
  only read the request.
- `jwt_bearer` and `jwt_cookie` verify again with a gathered body. They have no side
  effect, and skipping the check at a later call would be unsafe: a route that gathers
  its body before them (`plod::post(cx, p) { plod::jwt_bearer(cx, ...) { ... }; }`)
  never reached them at its first call. Skipping it safely needs the claims kept in the
  exchange or the request state, which the decision rules out for one feature.

Tier M's server (`bench/rest/plod/main.goose`), compiled with `goose -O2 -o` to C at
`7f347935` and with this change, gives the same C but for the source paths and line
numbers in its bounds checks (335,048 lines each). The HttpArena entry imports Plod at
`v0.5.18`, so its build doesn't change; checked against this change with its import
rewritten, it compiles as it is (it uses neither `route_on` nor the new calls), so it
wasn't measured.

## For the next release's CHANGELOG

Plod has no unreleased section, so the release names this:

Added:

- `plod::once(cx) { ... }` runs its block at the request's first call alone, and
  `plod::later_call(cx)` says whether a call is after the first: with a body longer
  than the read buffer, once it's gathered, or for a later event such as `WAKE` or
  `TIMEOUT`. A middleware's side effects, such as a counter or an audit log, go in
  `plod::once` ([reference](../docs/reference.md#2-middleware)).

Changed:

- Breaking: `plod::route_on` is renamed `plod::route_before_body`, the route whose
  block runs before the body is read, and the route for any method without a form of
  its own.
