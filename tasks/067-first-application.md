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
- [ ] Plod's route layers out of line under gcc. Goose leaves `plod::routes`, `routed`
      and `attempt` as calls once a failing helper used twice or more (`param_int`, an
      app's `load`) stays a call, because that helper's `return ... from` needs the
      route's frame. In `test/inline_route.goose` a fourth `param_int` crosses it; an
      application always does. On macOS clang inlines the layers anyway and only the
      extractor's call remains, at no measurable cost (2026-12-19). To check: the
      same handler's instructions per request under gcc on Linux, then either a
      guard on the object code in place of `scripts/test.sh`'s check of Goose's C, or
      a finding for Goose if gcc keeps the layers as calls
- [ ] Benchmarks report idle RSS and the slope per 1,000 connections, and an
      allocation count backs any claim of no allocation per request

## 3. Shorter application code

Each helper compiles to the code it replaces: tier M's instructions per request on
Linux, before and after, are recorded here. The shorter `rest::get`, cancelled at +26 to
+164 instructions, is the bar.

- [ ] One call for `main`: port, signals, `http::run`, and the error report that every
      program writes after `serve`
- [ ] Required extractors that fail the request themselves, in place of a read and a
      `plod::require`
- [ ] A `serve` that takes `resume`, so a program with lanes stops copying its wiring
- [ ] Lanes opened and stopped by one scope
- [ ] Task 036, parameters in a scope's prefix (`/organizations/:id/...`)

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
