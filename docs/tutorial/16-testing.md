# 16. Testing the application

Part two's application is tested as part one's is
([Testing without sockets](09-testing.md)): in-process, with no socket or thread, and
against the running server over HTTP. Choose the test by what it has to cover:

| Test | Covers |
|---|---|
| [A whole route](#a-whole-route), with its jobs, through `plod::serve_one` | The checks before the ask, the job's fields, the data after the job, and the answer |
| [A use case, played](#the-use-cases-played) with `lane.play` | Each rule of the job and its transaction, without a request |
| [A route given a reply](#the-case-functions-given-a-reply), a `plod::Wake` | 504 for a wait that ends, 503 for a full box, and a reply that `run` doesn't give in the test |
| [The running server](#the-running-server), over HTTP | The lane's thread at work, a reply that comes late, and a client that has gone |

Best practices' [Testing](../best-practices/testing.md) lays out an application's tests by
domain, each with a golden file.

## A whole route

The routes and their case functions are in [`app.goose`](11-waiting/app.goose), separate
from `main`, so the test can import them as `main.goose` does. The test stands in for the
database lane's thread. It opens a connection of its own, from the [`db`](db/db.goose)
package with no delay per statement, and a box, and makes a lane of that box with
`plod::lane_of`. From [`11-waiting/test.goose`](11-waiting/test.goose):

```rust
    // A lane of one box of the test's own and no thread: nothing takes from
    // it but the test.
    let box, e = http::mail_open(2, 256);
    http::exit_on_error(e);
    var c = db::open(0);
    var app = App { conn: c, db: plod::lane_of<DbJob>(box, Use.Db) };
    ...
    fn answer(text: const u8[:]) -> u8[>..] {
        let out = plod::serve_one(text, app, St { .. }, handle, resume) { p =>
            app.db.play_sent(p) { u, a => run(u, c, a); };
        };
        return plod::response(out).shown();
    }
```

`handle` and `resume` are the ones `main.goose`'s worker gives `plod::serve`. When the
route waits on its `plod::ask`, `serve_one` calls the block. `play_sent` takes the job from
the lane's box, runs it through the lane's `run`, and gives the route its reply, which
`resume` then answers. One call therefore tests the request's path, query, and header on
their way into the job, the job's work, and the answer. The test also checks the data:

```rust
    let assign = "/v1/projects/1/tasks/4/assignee?user=2";
    expect(answer(plod::request("PUT", assign)), "400 {\"error\":\"invalid_parameter\",\"detail\":\"X-User: required\"}");
    expect(answer(plod::request("PUT", assign, "X-User: 3\r\n")), "403 {\"error\":\"not_a_member\"}");
    assert(assignee(c, 4) == 0);
    expect(answer(plod::request("PUT", assign, "X-User: 1\r\n")), "200 {\"task\":4,\"assignee\":2}");
    assert(assignee(c, 4) == 2);
```

The first request fails before it asks, so no job runs. User 3's job is refused and rolled
back: task 4 still has no assignee. User 1's commits.

A route that waits on two lanes in turn needs a `play_sent` for each lane in the block. A
job that none of them takes ends the test with a message.

A reply larger than a slot in the worker's box, `Config.mail_size` bytes, comes in
pieces. Pass the program's `http::Config` as the `cfg` before `handle`,
`plod::serve_one(text, app, fresh, cfg, handle, resume)`, to split replies as the server
does. A small `mail_size` tests how a route relays a long reply, and the limit its
`plod::ask` sets on a collected one
([Two lanes, or a reply in pieces](12-two-lanes.md)).

## The use cases, played

`lane.play(job) { u, a => run(u, c, a); }` runs a job as the lane's thread runs it, and
returns what it replied: an answer, or the refusal a `plod::fail` sends. Use it for the
cases of a use case's rules that don't need a request each, after the one that
[Work that waits](11-waiting.md#one-job-per-route) shows:

```rust
    expect(app.db.play(DbJob.Assign { project: 1, task: 2, user: 1, assignee: 3 }) { u, a => run(u, c, a); },
           "409 assignee_not_a_member");
    assert(assignee(c, 2) == 0);
```

This `expect` reads the refusal's status and code with `plod::refusal`.

## The case functions, given a reply

Some of what a route answers can't come from the lane's `run` in a test: a wait that ends
without a reply, or a failure that the test's database never has. For these, give
`serve_one` a `plod::Wake` for each wait, in order, in place of the block:

```rust
    fn given(wakes: const plod::Wake[:]) -> u8[>..] {
        let text = plod::request("PUT", assign, "X-User: 1\r\n");
        return plod::response(plod::serve_one(text, app, St { .. }, wakes, handle, resume)).shown();
    }

    expect(given([plod::Wake { timeout: true }]), "504 {\"error\":\"timeout\"}");
    let job = DbJob.Assign { project: 1, task: 4, user: 1, assignee: 2 };
    let down = app.db.play(job) { u, a => a.fail(503, "database_down"); };
    expect(given([down.wake()]), "503 {\"error\":\"database_down\"}");
```

`lane.play` with a block of the test's own makes the reply, and `wake` the `Wake` that
gives it. A reply carries its job back, and `resume` dispatches on it, so play the job that
the route sends.

The route still sends its job, which nothing runs. The two jobs above fill the box's two
slots, and the next route gets the 503 that [Limits](13-limits.md#503-for-a-full-box)
shows:

```rust
    expect(answer(plod::request("GET", "/v1/projects/1")), "503 {\"error\":\"unavailable\"}");
```

`scripts/test.sh` runs every `test.goose` under `docs/tutorial/`; to run one on its own, use
`goose docs/tutorial/11-waiting/test.goose`.

## The running server

Each of part two's programs has a `requests.sh` and an `expected.txt`, which
`scripts/test-examples.sh` runs as [Testing without sockets](09-testing.md#the-whole-server)
describes: it builds the program, starts it with its lanes, and compares each
`METHOD PATH STATUS BODY` line. These test the routes with their lanes running:
[`11-waiting`](11-waiting/requests.sh) has each of the lane's answers in the error
shape, [`12-two-lanes`](12-two-lanes/requests.sh) a reply in four pieces and a route
that waits on two lanes in turn, and [`13-limits`](13-limits/requests.sh) the
limits.

A request whose client gives up, such as with `curl -m`, prints status `000` with no
body, and the script goes on. `requests.sh` is a shell script, so a `sleep` line waits
between requests.

### What the timing-dependent cases rely on

These limit tests depend on timing: a wait runs out, a box fills while the database is busy,
and a client disconnects before its job starts. [`13-limits`](13-limits/requests.sh)
uses fixed delays to bring about each case, with enough margin that the time curl takes
to start doesn't matter:

```sh
# The database takes a second, past the route's 200 ms: 504. It goes on with
# the job, and its answer is dropped.
req GET '/v1/projects/1/summary?ms=1000'
# The database is still busy: these two jobs wait in the box's two slots,
# and their clients give up (curl prints 000). The database skips them later.
req GET /v1/projects/1/summary -m 0.05
req GET /v1/projects/1/summary -m 0.05
# The box is full: 503 at once.
req GET /v1/projects/1/summary
sleep 1
req GET /v1/gone
```

```text
GET /v1/projects/1/summary?ms=1000 504 {"error":"timeout"}
GET /v1/projects/1/summary 000
GET /v1/projects/1/summary 000
GET /v1/projects/1/summary 503 {"error":"unavailable"}
GET /v1/gone 200 {"skipped":2,"dropped":1}
```

- **504.** The job takes 1,020 ms: its 1,000 ms delay plus a 20 ms statement. The route
  waits 200, so it answers 504 however fast the machine is.
- **503.** The database works on the first job for 1,020 ms from its start, and the four
  requests must all reach the worker within that time. Their fixed waits total 300 ms:
  200 for the 504, and 50 for each of the two clients. That leaves about 700 ms for
  starting curl four times, which takes longest on Windows. This is the narrowest margin.
- **A client that has gone.** `-m 0.05` gives up at 50 ms, well before the route's
  200, so its connection closes while its job waits in the box. A client that waited
  for the 504 instead would delay the next requests until after the 1,020 ms.
- **The counts.** `sleep 1` lets the database finish the first job, less than a second
  after the 503, and skip the two that wait, before `/v1/gone` reads its counts.

The reports at the end work the same way: a report runs for 500 ms, so a request right
after the `POST` finds it running, and one after `sleep 1` finds it done. On a machine
slow enough to break these margins, raise `ms=1000` and the sleeps together, and keep
the route's wait, `WAIT_MS`, below the job's whole time: its `ms` and the 20 ms statement.

---

[Index](README.md) · Previous: [15. Long responses and files](15-long-responses.md) · Next:
[17. Embedded Linux](17-embedded-linux.md)
