# 064: One route form whatever the body's timing

Status: done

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

## Before and after on HttpArena, 2026-12-11

The entry at `980f29e7` (unary-grpc through `plod::post_body`) against the entry at
`007a701e` (`plod::post` with `plod::body`), each with only its Plod import rewritten,
locally, to its own commit. Tiamat (Ryzen 7 5800X3D, WSL2 Ubuntu 26.04, Docker
Desktop) through `bench/httparena.sh run` in the harness container, `RUNS=1` a session,
5 s runs, server on CPUs 0-3, load on 4-15 with 4 threads, the Docker VM's
`ip_local_port_range` at `1024 65535` (already set; checked before each session),
19:54-20:19 UTC. Three sessions a build, alternated A B, B A, A B; json-h2c's ranges
overlapped, so two more of it alone, B A, A B. No request failed or errored.

| Profile | Connections | Before, a run | After, a run | Medians |
|---|---:|---|---|---:|
| unary-grpc | 256 | 1.80 M, 1.79 M, 1.74 M | 1.91 M, 1.89 M, 1.90 M | +6.2% |
| unary-grpc | 1,024 | 1.75 M, 1.76 M, 1.74 M | 1.82 M, 1.83 M, 1.84 M | +4.1% |
| json-h2c | 1,024 | 855 K, 864 K, 826 K, 887 K, 890 K | 852 K, 848 K, 892 K, 847 K, 850 K | -1.6% |
| json-h2c | 4,096 | 855 K, 839 K, 856 K, 833 K, 845 K | 851 K, 855 K, 851 K, 850 K, 832 K | +0.7% |

Server CPU was 261-293% throughout. No loss: json-h2c, whose `GET /json/:count`
passes the POST routes without matching them, stays within its spread, and unary-grpc's
ranges don't overlap, in the after's favour, by 4-6%. Why the method form with
`plod::body` in its block beats `post_body`'s block given the body wasn't looked into.

## Acceptance criteria

- [x] A design where a program can't run state-changing code twice by picking the
  wrong route form
- [x] `test/gather/route_body` shows each route's block runs once for a body after its
  head, for POST, PUT, and PATCH, and the route's limit answers 413
- [x] HttpArena's unary-grpc and json-h2c, before and after, show no loss beyond the
  spread
