# 067: Ready for the first application

Status: todo. Agreed 2026-12-18, from a review of the Goose ecosystem, Plod's open
tasks, and what snowtime-native needs.

snowtime-native is to be Plod's first real application once the benchmark and
resilience work is done. This task lists what makes that port shorter to write without
costing a request any instructions, and the capabilities the port lacks. Each item keeps
work on its lane and reserves its memory at admission. An item that grows into a design
of its own moves to a task or subtask.

The order: group 1 now; group 3 next, because the port needs it; groups 2 and 4 once
the benchmark machines are idle.

## 1. Rules and housekeeping

- [x] `agents/goose.md` gains rules for std helpers first, no two `bool` parameters in
      a row, enum parsers, refusing when full, undo with `defer`, and named wire
      constants (2026-12-18)
- [x] Stale task headers corrected (035, 056, 061), and task 043 archived (2026-12-18)
- [x] `gen/gen.goose` uses `ascii::is_digit` in place of its own; goose-http does the
      same for `is_digit` and `is_hex` in `message.goose` (2026-12-19)
- [x] goose-http's `CHANGELOG.md` covers `v0.8.5` and `v0.8.6`: its release commits
      added both (checked 2026-12-19)
- [ ] `goose format` decided. On v2026.6 it changes 69 of the 355 hand-written
      `.goose` files, 1,420 lines, nearly all column alignment (2026-12-18). Either one
      formatting commit and a `--check` in `scripts/test.sh`, or not at all
- [x] Tasks for what the README lists as planned with no task: sessions (068),
      database integration (069), and rate limiting (070); RS256, ES256, and JWKS are
      056/05 (2026-12-19)
- [x] Tasks 025, 029, and 054 archived, after moving what a current doc needs
      (2026-12-19)

## 2. Hot paths (measure on idle machines)

- [ ] A `goose check --bce-lines` report on goose-http's parser and h2 files, the
      goose-compress kernels, and Plod's extractors; `checkfree` on the functions it
      clears, as the compiler's own check, with no script
- [ ] goose-http: whether WINDOW_UPDATE frames are coalesced; whether a write ever
      leaves exactly one segment in flight, which stalls on delayed ACKs; how the idle
      and slow-header sweep compares with a 1-byte tick per connection. A larger h2
      window is charged to the connection's budget at admission
- [x] Plod's route layers out of line under gcc. Goose leaves `plod::routes`, `routed`
      and `attempt` as calls once a failing helper used twice or more (`param_int`, an
      app's `load`) stays a call, because that helper's `return ... from` needs the
      route's frame. In `test/inline_route.goose` a fourth `param_int` crosses it; an
      application always does. On macOS clang inlines the layers anyway and only the
      extractor's call remains, at no measurable cost (2026-12-19). To check: the
      same handler's instructions per request under gcc on Linux, then either a
      guard on the object code in place of `scripts/test.sh`'s check of Goose's C, or
      a finding for Goose if gcc keeps the layers as calls. On Linux, gcc 15.2.0 at -O2
      on a copy with a `/v3` scope (4 uses of `param_int`) inlined `routes` and
      `attempt` but kept `routed`, copying `Cx` by value for each request. With
      `routed(&c)` gcc inlines all three and only `param_int` stays a call, as on
      macOS, so no Goose finding. Up to 58 fewer instructions per request (group 3's
      Linux counts, 2026-12-19). No guard on the object code: it would need a C
      compiler whose output `objdump` or `nm` reads, where `scripts/test.sh` also runs
      with MSVC, and once gcc inlines the layers it would check nothing that
      `bench/rest.sh count` misses, since a layer kept out of line shows there as
      instructions per request, as `routed`'s copy did. The check of Goose's C stays
      (2026-12-19)
- [ ] Benchmarks report idle RSS and the slope per 1,000 connections, and an
      allocation count backs any claim of no allocation per request. Measured once on
      the entry (goose-http `12782241`): about 0.5 MB in the process and 3.8 MB in the
      kernel per 1,000 idle keep-alive connections, up to 16,000 (goose-http's
      `bench/results/2026-12-19-entry-baselines.md`). The benchmarks don't report it yet
- [x] goose-http's swap to std's ascii helpers (`ed5aa999`) against its parent
      (`953e3523`) on Linux, chunked and not: no cost in time (below, 2026-12-19)

### std's ascii helpers on Linux (2026-12-19)

Machine: Tiamat, AMD Ryzen 7 5800X3D, WSL2 kernel 6.18.58.1-microsoft-standard-WSL2
(Ubuntu 26.04), gcc 15.2.0 at -O2, Goose v2026.6, as root, with nothing else running.
A is `953e3523`, B `ed5aa999`; the only difference is the swap. Every run alternated A
and B, three rounds. Instruction counts were the same in every round, so the A/A spread
is zero for them.

Parser alone: goose-http's `bench/parse.sh` method (each program 10 M iterations on
CPU 2, user instructions from perf stat, best of 3 timed runs, median over the rounds),
on its four heads, plus three programs of the same form: a POST head with a
Content-Length, `chunked_len` and `dechunk` on one whole chunked body, and `read_body`
streaming the same body. The body has five chunks of 10 to 1,000 bytes with sizes in
digits and both cases of hex letters.

| Program | Instructions A | B | ns A | B |
|---|---:|---:|---:|---:|
| wrk | 352.4 | 353.4 | 15.20 | 15.20 |
| wrk-noconn | 340.4 | 341.4 | 15.00 | 14.49 |
| chrome | 4,981.5 | 4,981.5 | 234.99 | 229.65 |
| pico | 2,837.5 | 2,865.5 | 129.47 | 130.64 |
| httparse | 2,849.5 | 2,877.5 | 129.19 | 130.34 |
| POST, Content-Length | 344.7 | 339.6 | 14.94 | 14.69 |
| chunked, whole | 2,242.0 | 2,317.0 | 101.12 | 100.67 |
| chunked, streamed | 969.0 | 1,010.0 | 46.26 | 46.17 |

Whole server: goose-http's io_uring bench server, one worker on CPU 0. Plaintext GET
with `bench/count.sh` (h2load on CPUs 4-15, 8 threads, 256 connections, 16 in flight,
10 M requests): 874.3 user instructions a request in all six runs; cycles 246 to 254
for A and 239 to 251 for B; 1.81 to 1.84 M req/s for A and 1.83 M for B. Chunked POST of
the same body to `/upload` (wrk on CPUs 4-15, 8 threads, 256 connections, 15 s, perf
stat on the server): 13,385.9 instructions a request for A and 13,449.0 for B (+0.5%);
cycles 5,548 to 5,554 for A and 4,617 to 4,644 for B; 123,800 to 126,100 req/s for A
and 126,900 to 127,200 for B.

`ascii::hex_value` maps the byte to its value, where the local `is_hex` only tested
ranges, so scanning a chunk size costs a few instructions more: 41 to 75 a body here.
Time doesn't follow: no program is slower by more than 1%, and the chunked server is
16% lower in cycles. The swap doesn't explain that drop; code layout may, and it wasn't
looked into. The swap stays.

## 3. Shorter application code

Each helper compiles to the code it replaces: tier M's instructions per request on
Linux, before and after, are recorded here. The shorter `rest::get`, cancelled at +26 to
+164 instructions, is the bar.

- [x] One call for `main`: port, signals, `http::run`, and the error report that every
      program writes after `serve` (`900eb172`; Linux counts below, 2026-12-19)
- [x] Required extractors that fail the request themselves, in place of a read and a
      `plod::require` (`900eb172`; Linux counts below, 2026-12-19)
- [x] A `serve` that takes `resume`, so a program with lanes stops copying its wiring
      (`900eb172`; Linux counts below, 2026-12-19)
- [ ] Lanes opened and stopped by one scope
- [x] Task 036, parameters in a scope's prefix (`/organizations/:id/...`)
      (`900eb172`; tuned for gcc, Linux counts below, 2026-12-19)

### Design notes (draft, 2026-12-19, for agreement before building)

Checked on macOS with v2026.6 only: two forms of a program compiled with `-O2`, and
their C, or the handler's disassembly, compared. Identical C means the request path is
unchanged on Linux too; the Linux counts are still to run. Helpers 1, 3 and 4 touch
startup only; 2 and 5 must emit the request code they replace, so each is held to no
instructions more, not to the `rest::get` range. No helper adds a `Cx` field or needs a
goose-http change. No helper can write the program's `thread_fn worker`: the compiler
refuses a generic `thread_fn`, although the spec's grammar allows one (a
`docs/goose-findings.md` entry to write).

**1. One call for `main`.** 18 programs share one 11-line `main`
(`docs/tutorial/01-running/main.goose:33`). Build `plod::run(cfg, worker)` and
`plod::run(cfg, app, worker)` in `runtime.goose`, a plain `fn` over the worker's name as
`http::run` is: port from `args()[1]` (refused, exit 2, unless 1 to 65535), then
`http::exit_on_error(http::stop_on_signals())`, then `http::run`. The report after
`serve` needs no code: write `http::exit_on_error(plod::serve(...))`, as the bench
servers do. That also fixes a fault in the docs' programs: a failed listen prints the
error and exits 0. A program that builds its config from the environment keeps
`http::run`. Check: the C differs only in `main`. Decisions: `#the-api` (2026-10-22,
`gather_budget` in `main` before `http::run`) holds, since `run` takes the program's
`http::Config` and adds no setting.

**2. Required extractors.** 18 read-and-`require` pairs in 12 files. Build `inline fn`
wrappers in `extract.goose` that call the reader and `require` and return the value:
`query_req`, `query_int_req`, `form_req`, `form_int_req`, `header_req`; others only when
a program calls one. Same 400 `"<name>: required"`. A generic
`plod::required(cx, "n") { reader }` doesn't compile, because a block can't yield two
values. Checked: `handle_g`'s disassembly is identical in both forms. To count: the
object-code diff on Linux, and tier F `GET /id/1?name=bun` (3,268 now) with `name` read
by `query_req`. No tier M route calls `require`, so tier M only confirms no change.
Decisions: `#inlining` holds (failing helpers stay small and inline, and get added to
`inline_route`'s keep-list); `#extractors` is unchanged. Open: the `_req` suffix.

**3. `serve` that takes `resume`.** The same 6-line `resumed`/`on_reply` block is copied
into 11 programs (`docs/tutorial/11-waiting/main.goose:24`). Build `serve`,
`serve_epoll` and `serve_one` overloads that take `handle` and `resume` and call the
existing `serve`, never repeat its block: a copied block once cost about 200
instructions per request under gcc (the comment above `serve_epoll`). Checked:
overloads that differ in how many functions they take resolve, and an overload set such
as `resume` can be passed by name. Tutorial 11's C differs by one startup wrapper. To
count: tutorial 11's `GET /v1/projects/1` with goose-http's `bench/count.sh`, before and
after. Decisions: `#waiting-on-another-thread` and `#one-enum-of-jobs-per-lane` hold.
TLS and HTTP/3 twins wait for a program that needs them.

**4. Lanes opened and stopped by one scope: drop.** A `with_lane` block compiles but
nests one level per lane and saves no lines, and it is a second way to open a lane,
which `#waiting-on-another-thread` (2026-10-19) rejects. `defer plod::lane_stop(x)`
right after the open already works: it runs after `http::run`, in reverse order, and on
an early return (checked on tutorial 12). That makes this a docs change in the six
programs that stop lanes, following `agents/goose.md`'s undo-with-`defer` rule.

**5. Task 036: a block parameter, not `param`.** goose-http's `matches` starts with
`r.params.clear()`, so a scope's parameter would be erased by the first route inside;
keeping it would need a `Cx` or `Router` field. Instead,
`plod::scope_param(cx, "/organizations/:org") { org => ... }`, an `inline fn` beside
`scope`: literal segments, then one `:name` last. It narrows past the segment and hands
the still-encoded slice to the block, for `plod::path_str` or `plod::path_int`. Nested
parameters nest; 404, 405 and `Allow` work as in a literal scope. The generator needs
no change, because `dispatch` matches whole paths. Cost: one segment scan, where tier
B's if chain rescans the whole prefix per route. To count: a case in `bench/routes.sh`,
then Linux, against tier B's chain and against a literal scope whose stack narrows past
the id itself; `bench/rest.sh count` gains a tier B case. Check the C against
`inline_route`'s keep-list, since one `rest::scope` once stayed out of line at 1,111
routes (056/01). Decisions: `#the-api` (2026-10-21, a scope is a block that owns its
prefix) holds; the rejected `Router` field for the mark isn't used. Task 036's question
1 changes to this design.

### Linux counts (2026-12-19)

The group 3 helpers cost no instructions per request on Linux with gcc, once
`scope_param` was tuned. Machine: Tiamat, AMD Ryzen 7 5800X3D, WSL2 kernel
6.18.58.1-microsoft-standard-WSL2 (Ubuntu 26.04), gcc 15.2.0, Goose v2026.6, goose-http
v0.8.8. Counts are user instructions per request from goose-http's `bench/count.sh`
(perf stat; one worker on CPU 0; h2load with 8 threads, 256 connections, 16 requests in
flight, 10,000,000 requests), as root, with nothing else running. "Before" is
`c03ca349` (v0.5.32) and "after" is `900eb172`, each with `318cb30f`'s fix so that the
bench server compiles.

- `bench/rest.sh count`, two runs of each tree: every tier A, M, F, and R line is the
  same before and after to the 0.1, as expected with unchanged servers. Tier M
  `/api/items/1` is 4,191.4 in both.
- Org block, `/api/v1/organizations/acme/projects`: `org_chain` 4,208.0, `org_lit`
  3,167.1, `org_param` 3,282.1. `scope_param` cost 115 more than the literal scope,
  where macOS measured 5. Its pattern checks ran on every request, because gcc doesn't
  fold a loop over a literal: the `/:` assert loop cost 75 and the scan for the last `/`
  36. `66138c35` checks the pattern in the walk over the path instead, and drops the
  check that the parameter is last (`docs/decisions.md`): `org_param` 3,171.1, 4 over
  `org_lit`.
- Tutorial 11, `serve` with `resume`: `GET /v1/projects/1` through the lane counts
  28,042 and 28,746 before, 28,765 and 28,184 after. The count varies by ±400 with how
  replies batch per wakeup, so it can't settle a small difference. The lane route
  needed `DELAY_MS = 0`, and `slots`, `mail_slots`, and `max_waiting` of 4,096 for
  count.sh's 4,096 requests in flight; the same copy was counted in both trees. The
  in-place route, `GET /v1/in-place/projects/1`, takes the same `resumed` dispatch and
  counts 3,045.1 in both trees, twice each. The request path's C (`ring_loop`,
  `call_worker`) is the same; only `worker` and the new `serve` wrapper differ.
- Tutorial 02, `_req` extractors, at -O2: the object code isn't identical. gcc
  allocates registers differently in `plod_attempt`, into which it inlines `v1`, but
  the instruction count is the same: 1,714. `GET /v1/me` counts 2,714.5 in both
  trees without `X-User` (400), and 3,530.2 before and 3,529.2 after with `X-User: 1`
  (200, a copy of count.sh that adds the header).
- `routes` passed its context to `routed` by value. Where gcc kept `routed` out of line
  it copied the 156-byte `Cx` for each request. `237724fc` passes `&c`, as `routes`
  already did to its block. On the branch with `66138c35`, before and after:
  tutorial 02 `/v1/me` 2,714.5 to 2,706.5 (400) and 3,529.2 to 3,518.2 (200),
  `/v1/projects/1` 2,371.5 to 2,360.5; `org_lit` 3,167.1 to 3,142.1; `org_param`
  3,171.1 to 3,147.1; tier A `/api/items/1` 3,025.3 to 3,016.3; tier M 4,191.4 to
  4,177.4; tier F `/id/1?name=bun` 2,162.0 to 2,104.0. `org_chain` and tier R, which
  don't call `routes`, are unchanged.

`bench/rest/plod/main.goose` hadn't compiled on Linux since goose-http v0.8.4, whose
bench app's `json_str` shrinks the buffer that tier A's routes write into. The checker
refuses the shrink inside a Plod block given that buffer from outside, because the
block's arguments may point into it (spec §5.1). macOS doesn't build this server.
`318cb30f` declares the buffer in `arena`.

## 4. The port's missing pieces

The port itself goes in a repository of its own, snowtime-goose, a placeholder until
groups 1 to 3 are done (2026-12-19). Its renderer and that renderer's engine updates
belong there; what the port needs from Plod and its libraries stays here.

- [ ] Pages rendered by a separate renderer process beside the server, over a Unix
      socketpair, with a bounded pool and queue that refuse when full (decided
      2026-12-18). The engine stays V8: snowtime-native's render crate on deno_core
      now, the bare `v8` crate when snowtime-native's task 081.50 says to switch, and a
      Node child process if the binding stops getting V8's security releases. To
      measure on Linux first: the V8 child against Node and Bun, the socket hop for a
      page with 3 to 6 API reads, and the app's new framework major version
- [ ] scrypt (RFC 7914) and SHA-512 in goose-hash: existing password hashes are scrypt
- [ ] Signature checks (ECDSA P-256, RSA) for passkeys and 056/05 from libcrypto
      through goose-tls, which already links it; CBOR and COSE as a small Goose module
- [ ] Sessions (task 068) and rate limiting (task 070)
- [ ] Database: task 052, then task 069 for goose-sqlite's transaction block, a
      prepared-statement cache, and a migrator that reads the app's hashed SQL files
- [ ] Hooks the port's conformance harness needs: a fake OAuth provider, a clock, and
      SQL capture
- [ ] Checked: time zones and collation in Goose's std, and whether the harness runs
      unchanged against a Goose binary

## Left for later

Coroutines (`coro fn`, experimental since v2026.6) stay outside Plod until a block can
yield, `return ... from` works in one, the feature is no longer experimental, and a
route waits more than once on its worker loop. Their frames are fixed-size and never
move between threads, so they fit lanes when that happens (2026-12-18).

A coroutine may not hold a pending `defer` across a `yield` or a call of another
coroutine (Goose spec §7.16, "At a yield", rule 4). Plod's package and generator have no
`defer` today. If Plod ever offers a coroutine (yielding) API, a `defer` added by then to
a function that runs a caller's block, such as the flag and `defer` that
`agents/goose.md` gives for undoing work, must be restructured, not carried over: the
block could then yield while it's pending (2026-12-20).
