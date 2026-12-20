# 071: Tests of an application's whole routes

Status: done (2026-12-20). Agreed 2026-12-20, after a comparison with Elysia's Eden and the
other Goose frameworks, and a second review of the design.

An application should test a route with its middleware, its lane's job, its data, and its
answer in one call, without a socket or a thread. `plod::serve_one` already does this for
a route that doesn't wait. For a route that asks a lane, the test builds the job a second
time, plays it with `lane.play`, and passes the reply as a `plod::Wake`. The job that the
route sent is therefore never the one that is answered: a route that fills a field wrongly
still passes.

Tests also repeat the same small functions, which build a request and read an answer:
Plod's own tests and docs define them in over a dozen files.

## What others do

Read on 2026-12-20, not run:

- Puffin drives whole connections in memory on a simulated clock, and parses the response.
- Sagada has `oneshot`, `test_get`, and `test_post_json`.
- goose-web tests over sockets from Python. goose-spring has only a sketch.
- A text search of goose-wing found no in-process client. None has a typed client.

## Design

### 1. `serve_one` runs the jobs a route sends

A `serve_one` overload takes `handle`, `resume`, and a block. `serve_one` calls the block
each time the route waits on `plod::ask`. The block offers the waiting job to each lane the
test plays. The names are proposed:

```rust
let out = plod::serve_one(text, app, St { .. }, handle, resume) { p =>
    app.writer.play_sent(p) { u, a => run(u, w, a); };
};
```

- `play_sent` takes the job from the one box of a lane made with `plod::lane_of`, runs it
  through `run_job`, and keeps the reply in `p`, as `lane.play` does. The reply then goes
  through the code that gives a `Wake` today, so pieces, refusals, and `most` behave the same.
- **Only this request's job runs.** `http::mail_take` drains the whole box, which can hold
  jobs that earlier requests left. `play_sent` compares each job's reply address, its box's
  generation included, with this exchange's, and drops the others without running them.
- **Two lanes** are two `play_sent` calls in the block. A route asks one at a time.
- **A job no lane took** is a mistake in the test: it fails with a message that says so,
  rather than answering 500.
- The block isn't called for `plod::pause` or `plod::own_waits`, which send no job. Those
  waits end as they do today with no `Wake` left.
- `wakes` stays for what the block can't show: a timeout, a chosen reply, and a client's
  bytes during a wait.

### 2. An unanswered ask frees its promise

When a route waits on an ask and no `Wake` is left, `serve_one` returns without
`drop_reply`, so the reply's promise stays in the worker's gather budget. Fields that a
middleware kept may stay too. Many such requests in one test program can use up the budget.
`serve_one` must free both, in every overload, with its answer unchanged.

### 3. A request and an answer

- `plod::request(method, target, fields, body)` returns a request's bytes, with
  `Content-Length` when there is a body.
- A reader of an answer gives its status, body, and a field by name, ignoring case. It
  reuses goose-http's response reader (`http.response`) for lengths and chunks.

`request` goes in `testing.goose`, and the reader, `plod::response`, in a module of its
own, `plod.response`: the HttpArena entry's goose-http has no `http.response`.
`plod::answer`, `body`, `field`, `get`, and `post` are taken, so
choose names that don't clash, and check that a program with its own `request` still compiles.
Replace the copies in the tutorial and the best practices, which readers copy. Leave
Plod's own tests alone unless a file changes anyway.

### 4. Docs

The docs explain `serve_one` piece by piece, and no page shows a whole route tested with its
data. Improve them, rather than append a section:

- Best practices §8 opens with which test to write for what: a rule as a plain call, a whole
  route through `serve_one`, a scenario over HTTP for threads and timing.
- §8.5 leads with the whole route: a request, the job it sends, the data after it, and the
  answer. Replies the test makes itself come after, for timeouts and full boxes.
- A new example tests one route as several users, prints one line for each, and shows its
  golden file. It also shows a refused write that leaves the data unchanged.
- It says how tests stay apart: each test program builds its own state, and one that uses
  SQLite opens its own `:memory:` database and gives that connection to the worker and the lane.
- Tutorial 16 follows the same order, and its table says what each kind of test covers.
  Tutorial 9 uses the request and answer helpers.
- The reference's §6 describes the overload, `play_sent`, and the helpers, and the limits
  below. `lanes.md`'s testing paragraph and the README's line agree with them.

## Limits to document

- A played `plod::try_reply` takes a reply of any size, where a lane's box refuses one
  longer than a slot.
- The job runs at once on the test's thread. A late reply, a client that goes, and bytes
  that come during a wait are tested with `wakes` or over HTTP.

## Left out

- **A typed client or route tree.** Goose has no type for a route tree, and a golden file
  shows a wrong path as a 404. A program with a schema already has generated structs and
  writers. Request builders from the generator wait until a program asks.
- **A test framework, assertions, or a shared runner.** `docs/decisions.md` (Tests) keeps
  golden files and each application's own runner.
- **Database and sign-in helpers.** The database is the application's; a function that
  returns a user's header is too. Sessions (task 068) may change the second.
- **Snowline's and the Snowtime port's own tests.** Each changes in its repository after a
  Plod release. Snowline's decision that tests talk to the built program needs an amendment
  there first. The Snowtime port starts from its conformance suite over HTTP.

## Acceptance criteria

Stop and report instead of working around it if item 1 needs a goose-http change, a field
in `Cx`, or code on the path `plod::serve` runs.

- [x] A spike shows that the overload with `handle`, `resume`, and a block resolves beside
      the existing ones, and that `run`'s `plod::fail` works inside it
- [x] Existing overloads and `Wake`s keep their behavior: the tests there pass unchanged
- [x] A golden test shows a job's fields from the path, query, and body; one committed
      write; a refused write with the data unchanged; and how many times each job ran
- [x] Tests cover two lanes in turn, a stale job left in the box that doesn't run, a full
      box's 503, a job no lane took, a pause, an owned wait, `plod::fail` in `run`, and
      `no_reply`
- [x] Tests cover a long `reply` through `relay`, and a `reply_value` in pieces within
      and past `most`
- [x] Many unanswered asks in one program leave the gather budget as it was, with a test
      that fails without the fix
- [x] The helpers count a body's bytes, and read an empty body, a `HEAD` answer, a field in
      another case, and a chunked answer
- [x] The docs above are improved, with every code block from a program that runs
- [x] `docs/decisions.md` records the overload, the address check, and what was rejected
- [x] `scripts/test.sh` passes
