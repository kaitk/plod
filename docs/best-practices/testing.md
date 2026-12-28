# 8. Testing

Choose the test by what it has to show:

| To show | Write | Section |
|---|---|---|
| Each case of a domain's logic | A plain call of the rule | [8.3](#83-rules-are-tested-as-plain-calls) |
| What a request does: who may send it, the job it sends, the data after it, and the answer | The whole route, through `plod::serve_one` | [8.4](#84-routes-are-tested-through-plodserve_one), [8.5](#85-a-route-that-asks-a-lane-is-tested-whole) |
| That wrong code doesn't compile | A fixture | [8.6](#86-what-must-not-compile-is-a-fixture) |
| Threads, timing, and several domains in turn | A scenario over HTTP | [8.7](#87-a-test-that-needs-the-running-server-is-a-scenario) |

Write a plain call for every case of a rule, a route test for what the route adds to its
rules, and only a few scenarios. All but the scenarios run without a socket or a thread.

The code on this page is from [`testing/`](testing/), a slice of the time-tracking API
with two domains, `projects` and `entries`. Its tests are laid out by domain, as the code
is:

```text
testing/
  main.goose              the writer lane, the worker, and main
  app.goose               App, St, Use, the writer's jobs, and the routes
  middleware.goose        who sent a request
  projects/  entries/     the domains
  test/
    run_tests.py          the runner
    expect.goose          what the tests share
    projects/             project_rules.goose, project_routes.goose
    entries/              entry_rules.goose, entry_routes.goose, wrong_state.goose
    record_time/          a scenario: requests.sh
    expected/             a golden file for each test and scenario
```

## 8.1 A test imports the application as a package

A test has a `main` of its own, so it can't import `main.goose`. Instead, it imports
the application's folder as a package, which loads `app.goose` and everything
it imports ([Layout by domain](layout.md#27-the-programs-types-are-in-appgoose)). From
[`testing/test/projects/project_routes.goose`](testing/test/projects/project_routes.goose):

```rust
import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import plod from "../../../../../";
import plod.response;
import app from "../../";
import expect from "../";
```

Being a root file, a test declares goose-http and Plod itself, at the same
releases as `main.goose`. `expect` is `test/expect.goose`: the helpers this application's
tests share, in one module rather than a copy in each test.

## 8.2 A folder per domain, a golden file per test

Put each domain's tests in `test/<domain>/`, such as `test/projects/`. Each test is a
program that prints what it checks, and the runner compares that with
`test/expected/<name>.out`. Name each test for its domain too, as in
`project_rules.goose`, because the golden files all share one folder.

A golden file shows every answer at once, so a reviewer sees what changed in behavior
without reading the test's code. When one fails, the runner prints the difference and
goes on, so one broken rule doesn't hide the rest.

Each test program builds its own state, so tests run in parallel and none sees another's
data. A test of an application that uses SQLite opens a `:memory:` database of its own,
and gives that one connection to both the worker's state and the lane's, because each
connection to `:memory:` is a separate, empty database.

## 8.3 Rules are tested as plain calls

A rule takes typed input and does no I/O, so a test calls it directly
([Routes and rules](routes-and-rules.md#34-why-the-split-pays)). A rule that needs the
time takes `now`, so the test passes a fixed one and gets the same answers on every
run. From [`testing/test/entries/entry_rules.goose`](testing/test/entries/entry_rules.goose):

```rust
    print("an hour, ended: ", tried(NOW - 7200, NOW - 3600));
    print("ending at now: ", tried(NOW - 3600, NOW));
    print("ending before it starts: ", tried(NOW - 3600, NOW - 7200));
    print("ending in the future: ", tried(NOW - 3600, NOW + 1));
```

```text
an hour, ended: Error.None
ending at now: Error.None
ending before it starts: Error.EndsBeforeStart
ending in the future: Error.InFuture
```

Each call takes microseconds, so test every case of the domain's logic here.

## 8.4 Routes are tested through `plod::serve_one`

`plod::serve_one` takes one request's bytes and returns the response's, through the
same code `plod::serve` runs
([Testing without sockets](../tutorial/09-testing.md)). The test builds the worker state
as `main.goose`'s worker does, and gives each request to the program's `handle`.
`plod::response`, in the module `plod.response`, reads the answer, and `shown` gives its
status and body for the golden file:

```rust
    fn answer(text: const u8[:]) -> u8[>..] {
        let out = plod::serve_one(text, a, St { .. }) { cx => handle(cx); };
        return plod::response(out).shown();
    }

    print("create: ", answer(expect::post("/projects", "name=goose")));
    print("create with no name: ", answer(expect::post("/projects", "other=goose")));
```

```text
create: 201 {"id":1,"name":"goose","archived":false}
create with no name: 400 {"error":"invalid_parameter","detail":"name: required"}
create with an empty name: 422 {"error":"project_name_required"}
archive: 200 {"id":1,"name":"goose","archived":true}
archive again: 409 {"error":"project_already_archived"}
archive another: 404 {"error":"project_not_found"}
```

`plod::request` writes a request's bytes. What this application's requests have in
common, a form and a user's token, is its own helper, in
[`testing/test/expect.goose`](testing/test/expect.goose):

```rust
// A POST of a form, from the user token signs in, or from no one for "".
fn post(target: const u8[:], form: const u8[:], token: const u8[:] = "") -> u8[>..] {
    var fields = str("Content-Type: application/x-www-form-urlencoded\r\n");
    if token.len > 0 { format(fields, "Authorization: Bearer ", token, "\r\n"); }
    return plod::request("POST", target, fields, form);
}
```

## 8.5 A route that asks a lane is tested whole

Creating an entry asks the writer lane. Its test sends a request, runs the job that the
route sent, and checks both the answer and the writer's data. The test stands in for the
lane's thread: it owns a lane of one box, made with `plod::lane_of`, and a `Writer` of
its own. From
[`testing/test/entries/entry_routes.goose`](testing/test/entries/entry_routes.goose):

```rust
    // The writer lane without its thread: one box of two slots.
    let box, e = http::mail_open(2, 256);
    http::exit_on_error(e);
    var projects: projects::Project[>..] = [];
    var a = App { projects: projects, writer: plod::lane_of<Writes>(box) };
    // What the writer's thread owns, here the test's own.
    var all: entries::Entry[>..] = [];
    let members = [entries::Member { project: 1, user: 1 }];
    var w = Writer { entries: all, members: members };
```

`serve_one` takes the program's `handle` and `resume`, as `plod::serve` does, and a block
that it calls when the route waits. `play_sent` runs the job through the lane's own `run`
and gives the route its reply:

```rust
    // Posts form as the user token signs in, and prints the answer and how
    // many entries there are after it.
    fn create(what: const u8[:], token: const u8[:], form: const u8[:]) {
        let out = plod::serve_one(expect::post("/entries", form, token), a, St { .. }, handle, resume) { p =>
            a.writer.play_sent(p) { u, a => run(u, w, a); };
        };
        print(what, ": ", plod::response(out).shown(), ", entries: ", w.entries.len);
    }
```

Send the same request as each kind of user, and then the requests that the route or a
rule refuses:

```rust
    // The same request from each kind of user.
    create("signed out", "", HOUR);
    create("unknown token", "eve", HOUR);
    create("not a member", "grace", HOUR);
    create("a member", "ada", HOUR);

    // One the route refuses before it asks, and one the writer's rule does.
    create("no project", "ada", "started=1767250800&stopped=1767254400");
    create("in the future", "ada", "project=1&started=1767250800&stopped=4102444800");
```

The golden file then reads as a table of who may do what. The count after each answer
shows that only the member's request wrote an entry, and that a refused one left the data
as it was:

```text
signed out: 401 {"error":"unauthenticated"}, entries: 0
unknown token: 401 {"error":"invalid_token"}, entries: 0
not a member: 403 {"error":"not_a_member"}, entries: 0
a member: 201 {"id":1,"project":1,"user":1,"started":1767250800,"stopped":1767254400}, entries: 1
no project: 400 {"error":"invalid_parameter","detail":"project: required"}, entries: 1
in the future: 422 {"error":"entry_in_future"}, entries: 1
```

For a route that asks several lanes in turn, call `play_sent` for each of them in the
block.

The lane's `run` can't show a reply that doesn't come in time, or a full box. For the
first, give `serve_one` a `plod::Wake` in place of the block. Nothing runs the job then,
so it stays in the box, and two of them fill its two slots:

```rust
    // A wait that the writer doesn't answer in time. Its job stays in the box.
    fn create_late() -> u8[>..] {
        let late = plod::Wake { timeout: true };
        return plod::serve_one(expect::post("/entries", HOUR, "ada"), a, St { .. }, [late], handle, resume);
    }
    print("no reply in time: ", plod::response(create_late()).shown());
    // A second such job fills the box's two slots.
    create_late();
    create("full box", "ada", HOUR);
```

```text
no reply in time: 504 {"error":"timeout"}
full box: 503 {"error":"unavailable"}, entries: 1
```

A `Wake` can also carry a reply that the test chooses
([The replies a test gives](../tutorial/16-testing.md#the-case-functions-given-a-reply)).
The reference lists what `serve_one` [leaves out](../reference.md#6-testing).

## 8.6 What must not compile is a fixture

A test file with a `// error: <message>` line must fail to compile, with that message
among the compiler's errors. It guards a promise the types make: a change that
loosens it fails a test. From
[`testing/test/entries/wrong_state.goose`](testing/test/entries/wrong_state.goose), a
route served with request state that has no `use`:

```rust
// error: struct NoState has no field use
// The routes served with request state of another type than St: a route that
// asks a lane keeps the variant it resumes with in the state's use, so the
// program doesn't compile.
```

## 8.7 A test that needs the running server is a scenario

A test that needs a socket, a thread, or more than one domain at once is a scenario: a
folder under `test/` with a `requests.sh`. The runner builds `main.goose`, serves it
on a local port with its lanes, sends each request with curl, and compares the
answers with `test/expected/<scenario>.out`. Name a scenario for what the user does,
since it crosses domains. From
[`testing/test/record_time/requests.sh`](testing/test/record_time/requests.sh):

```text
ada='Authorization: Bearer ada'
req GET /health
req POST /projects -d name=goose
req POST /entries -H "$ada" -d 'project=1&started=1767250800&stopped=1767254400'
req POST /entries -H "$ada" -d 'project=1&started=1767254400&stopped=1767258000'
req POST /entries -H "$ada" -d 'project=1&started=1767258000&stopped=1767254400'
req POST /projects/1/archive
```

```text
GET /health 200 ok
POST /projects 201 {"id":1,"name":"goose","archived":false}
POST /entries 201 {"id":1,"project":1,"user":1,"started":1767250800,"stopped":1767254400}
POST /entries 201 {"id":2,"project":1,"user":1,"started":1767254400,"stopped":1767258000}
POST /entries 422 {"error":"entry_ends_before_start"}
POST /projects/1/archive 200 {"id":1,"name":"goose","archived":true}
```

A scenario shows that `main.goose` starts the lane and the worker, and that the lane's
thread replies. It's slow, and when it fails it's hard to say where, so keep scenarios
few. What depends on timing, such as a reply after the route has stopped waiting, is a
scenario too ([Testing the application](../tutorial/16-testing.md#the-running-server)).

## 8.8 The application keeps its own runner

Keep a `test/run_tests.py` in the application rather than install a shared one, as
Goose and Plod each keep their own ([Tests](../decision-history.md#tests)).
[`testing/test/run_tests.py`](testing/test/run_tests.py) is about 140 lines of Python to
copy. It finds the tests and scenarios, runs the small
tests through the compiler's TinyCC and the fixtures through `goose --check`, serves
the program for the scenarios, and reports every failure:

```text
$ python3 test/run_tests.py
ok   entries/entry_routes.goose
ok   entries/entry_rules.goose
ok   entries/wrong_state.goose
ok   projects/project_routes.goose
ok   projects/project_rules.goose
ok   record_time
6 passed
```

`--bless` writes each output as its golden file, for a new test or a change in behavior
you mean to make. Review the golden file's diff as you would the code's.

---

[Best practices](README.md) · Previous: [State](state.md)
