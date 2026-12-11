# 064: One route form whatever the body's timing

Status: todo

Opened 2026-12-11 as an open item, not designed yet: needing a `_body` route at all is
a smell.

A body that arrives after its head (longer than goose-http's read buffer, or than what
its h2 layer gathers before the request) makes `plod::body` leave the route without an
answer; `plod::serve` gathers the body and calls the handler again. So the code before
a route's `plod::body`, `plod::take` of a JSON type, or form extractor runs twice, and
nothing in the types stops it from changing state. Today a program avoids that by
choosing `plod::post_body`, `plod::put_body`, or `plod::patch_body` over `plod::post`,
`plod::put`, or `plod::patch`: a choice it must know to make, and that only covers the
code inside the route, not middleware before it.

Rejected already ([decision](../docs/decisions.md#a-route-that-reads-its-body-first)):

- Making `plod::post` gather first. It can't know the route's limit, and the first
  call's limit holds for the request, so a route with a larger one would get 413; a
  route reading `plod::body_in_pieces` would get 500 `body_already_read`; and a route
  that answers 401 before its body would gather the body first.
- Running the handler once with the body whole, gathered by `serve` before any route:
  the same three faults, for every route.

## Acceptance criteria

- [ ] A design where a program can't run state-changing code twice by picking the
  wrong route form, or a recorded reason to keep the `_body` forms
