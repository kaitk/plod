# 064: One route form whatever the body's timing

Status: in-progress

Opened 2026-12-11 as an open item: needing a `_body` route at all was a smell.

A body that arrives after its head (longer than goose-http's read buffer, or than what
its h2 layer gathers before the request) made `plod::body` leave the route without an
answer; `plod::serve` gathers the body and calls the handler again. So the code before
a route's `plod::body`, `plod::take` of a JSON type, or form extractor ran twice, and
nothing in the types stopped it from changing state. A program avoided that by
choosing `plod::post_body`, `plod::put_body`, or `plod::patch_body` over `plod::post`,
`plod::put`, or `plod::patch`: a choice it had to know to make.

## Design

Approved 2026-12-11, and recorded as the decision "A POST, PUT, or PATCH route gathers
its body first" in `docs/decisions.md`, which replaces "A route that reads its body
first":

- `plod::post`, `plod::put`, and `plod::patch` gather the body before their block
  (`gather_body` in `runtime.goose`), up to goose-http's `Config.max_body`, and the
  route's first `plod::body(cx, limit)` is checked once the body is whole.
- `plod::route_on(cx, method, pattern)`, the route the method forms are built on, is
  documented as the form whose block runs before the body is read: for
  `plod::body_in_pieces` and for an answer before the body. A limit above the server's
  needs no form of its own: `Config.max_body` caps every route, as before.
  `body_in_pieces` inside `plod::post` fails with 500 `body_already_read` whatever the
  body's timing.
- `post_body`, `put_body`, and `patch_body` are removed; HttpArena's entry, the gRPC
  example, the tests (`test/gather/route_body.goose`), tutorials 10 and 14, and
  `examples/plain`'s logo upload, which answers 401 before its body, are ported.
- Middleware before the route still runs at both calls: recorded in the decision,
  rather than gathering in `serve`, which would need to know the route first.

## For the next release's CHANGELOG

Plod has no unreleased section, so the release names this under "Changed", as a
breaking change:

- `plod::post`, `plod::put`, and `plod::patch` gather a body that comes after its head
  before their block, which runs once with it whole; the route's `plod::body` limit is
  checked then. `plod::post_body`, `plod::put_body`, and `plod::patch_body` are removed:
  use the method form, with `plod::body(cx[, limit])` in the block. A route that reads
  its body with `plod::body_in_pieces`, or answers before reading it, is
  `plod::route_on(cx, "POST", pattern)`; inside `plod::post`, `body_in_pieces` fails
  with 500 `body_already_read`.

## Acceptance criteria

- [x] A design where a program can't run state-changing code twice by picking the
  wrong route form
- [x] `test/gather/route_body` shows each route's block runs once for a body after its
  head, for POST, PUT, and PATCH, and the route's limit answers 413
- [ ] HttpArena's unary-grpc and json-h2c, before and after, show no loss beyond the
  spread
