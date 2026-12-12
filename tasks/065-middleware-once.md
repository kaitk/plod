# 065: Middleware runs once per request, and `route_on` becomes `route_before_body`

Status: todo (2026-12-12). Decided, not started; not now.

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

- [ ] `plod::once` and `plod::later_call` in `runtime.goose`, with a test that sends a
      body over 8 KB through a counting middleware and checks the count is 1, and one
      that shows `plod::once` at a `WAKE` call.
- [ ] Each of Plod's middleware helpers checked for side effects, those that have any
      using `plod::once` or `plod::later_call`, and the result listed in the reference.
- [ ] `plod::route_on` renamed to `plod::route_before_body` in `middleware.goose`,
      `extract.goose`, `examples/plain`, `test/gather/route_body` (and its expected
      output and `scripts/test.sh`), tutorials 10 and 14, and `docs/reference.md`,
      `docs/architecture.md`, and `docs/decisions.md`; no use of the old name remains.
- [ ] The reference says `plod::route_before_body` is also the route for other methods.
- [ ] The decisions entry "A POST, PUT, or PATCH route gathers its body first" says a
      body is gathered when it is longer than the read buffer (8 KB by default), not
      when it arrives late, and names `plod::once`; a new entry records this task's
      decision and the rejected options, and says which sentence it replaces.
- [ ] The CHANGELOG names the rename as breaking and the two new functions.
- [ ] Tier M's instructions per request show no change for a program that doesn't call
      the new functions.
