# Architecture

Plod is a REST framework for Goose on `goose-http`. It follows Actix's model,
changed where Goose differs, and costs nothing over a hand-written `http::router` if
chain wherever the language allows. Routing, extractors, middleware, errors, worker
state, and JSON are the framework. A generator that writes types, readers, writers, and
a router from an OpenAPI document is an optional layer on top; a program without a
schema uses all of the rest.

This page explains how Plod works and why. The [tutorial](tutorial/README.md)
builds a program step by step, the [reference](reference.md) lists every call, and the
[generator reference](generator.md) says what the generator reads and writes.
See [current decisions](decisions.md) for the trade-offs behind the design.

## How Goose shapes the package

Six properties of the language decide the design. Section numbers refer to the Goose
spec.

- **No handler table.** Function values are compile-time generic parameters. They
  can't be stored, returned, or put in data, and there are no runtime function
  pointers (§7.6). Actix's `App::new().route("/x", web::get().to(h))` is a data
  structure of boxed handlers and can't exist. The application is code: routes are
  `plod::get` calls and their kin in `plod::routes`, or a generated `match`.
- **Middleware is a block.** A trailing block is inlined, and a `return` in it returns
  from the enclosing handler (§7.6, §7.9). `cx.cors(plod::Cors { .. }) { ... }`
  can answer a preflight and not run the block, with no boxing, no dynamic dispatch,
  and no layer stack. This is cheaper than Actix's `Transform` and Tower's `Layer`, and
  is the framework's main idea.
- **Extractors by overload.** Generics are monomorphized and re-checked per
  instantiation (§7.7), so `cx.take<T>()` calls `from_request(cx, v: const T?)`
  and overloading chooses by `T`, as Actix's `FromRequest` trait does.
- **Half a derive.** Goose has no macros, and its one compile-time expansion, `const
  for` (spec §6), names a struct's fields without their types. So
  `plod::format_fields` writes any struct's fields as JSON, as serde's derived
  `Serialize` does, but a reader, a renamed key, or a left-out field still comes from
  code written by hand or from the generator
  ([decisions](decision-history.md#a-json-writer-from-a-structs-fields)).
- **No shared memory.** Workers share nothing but `const` data and messages (§11.2).
  A cache, rate limiter, or session store lives in worker state or in lane data owned
  by a separate thread. Workers access lane data by mail.
- **No async.** A handler that waits on another thread splits in two around the reply,
  with what it needs in the job, which the reply carries back
  ([Waiting on a lane](#waiting-on-a-lane)).

## Actix, and where Plod differs

| Actix | Plod | Why |
|---|---|---|
| `HttpServer::new(\|\| App::new())` builds an `App` per worker thread | Each worker's `thread_fn` builds its own state and calls `plod::serve` | The same model. Goose enforces it: workers share nothing. |
| `web::Data<T>`, `app_data` | `App`, a struct of references to the worker's locals, in `cx.app` | A struct holds at most one resizable, as its last field (§3.4); references avoid that limit. |
| `App::route`, `web::scope`, `web::resource`, guards | `plod::get` and its kin inside `plod::routes`, with `cx.scope(prefix) { ... }`; guards are `if` conditions | No handler table. |
| `FromRequest` extractors as handler arguments | `let v = cx.take<T>();`, or `cx.param_int("id")` | `T` is explicit; Goose can't infer it from the result. |
| Middleware: `wrap`, `from_fn`, `Transform` | Blocks around the dispatch or a route, inlined into it | No boxing and no call per layer. |
| `ResponseError`, `Result<impl Responder, E>`, `?` | `cx.fail(status, code)` returns from the route, `plod::routes`' or `plod::route`'s, from any depth | `return ... from` replaces threading a `Result` up. |
| `Responder`, `web::Json<T>` | `cx.json(status, v)`, which calls `format(out, v)` | Goose looks the `format` hook up by `v`'s type (§3.7, §11.1). |
| `HttpResponse::build(status).insert_header(...).body(...)` | `cx.bytes(status, content_type, body)`, and any answer's block form, whose block writes fields with `plod::field` | The block runs while the head is open, so nothing holds the fields in between. |
| serde's `Serialize` and `Deserialize` | `format` and a reader per type, written by hand or generated | No derive. |
| `async fn` handlers awaiting a database | A handler that asks another thread, and a case function that resumes it | No async. |

## A request's path

Each worker's thread builds its own state and calls `plod::serve`, which puts that
state in `cx.app`, starts the request state `cx.state` fresh for each request, and
calls the program's handler with one context, `cx`. Over HTTPS, with the optional
module `plod.tls`, goose-http's loop decrypts the bytes before they reach `serve`, and
over HTTP/3, with `plod.h3`, its QUIC turns each request stream into the same events,
so the path below is the same. The handler is plain code
([a site with HTTPS](#a-site-with-https) has the threads around it):

```rust
fn handle(cx) {
    cx.timed() {
        cx.cors(plod::Cors { origins: "https://app.example", .. }) {
            cx.routes() { cx =>
                cx.get("/health") { cx.text(200, "ok"); };
                cx.scope("/v1") {
                    let s = security_session(cx);
                    cx.get("/projects/:id") { get_project(cx, s, cx.param_int("id")); };
                    cx.post("/projects") { create_project(cx, s, cx.take<ProjectCreate>()); };
                };
            };
        };
    };
}
```

`plod::routes` opens the request's one route. A `plod::get` that matches marks the
request taken and runs its block, which returns as any block does: the routes and
scopes after it see the mark and don't match, and the code after it runs, a
middleware's work after its block included. The mark is goose-http's `Router.bad`,
which otherwise marks a path the router refuses; Plod tells the two apart by
whether the path is routable. `plod::scope` narrows the router to a prefix for its
block, and takes the request, so the scope owns the paths under it.
`cx.scope_param("/organizations/:org") { org => ... }` does so for a prefix that
ends in one parameter and gives its block the segment, still encoded, for
`plod::path_str` and `plod::path_int`, since goose-http clears the router's parameters
for each route it tries. When no route
answered, `routes` answers 404, 405, and OPTIONS across scopes from the routes it
passed, and 501 for an unknown method; a scope answers so itself, inside the
middleware around it. The status is goose-http's `http::unrouted`, the verdict its
`otherwise` writes, and Plod writes it in the program's error shape, as the
generated router does for the paths it doesn't match. An extractor runs only where the
handler calls it, and `goose-http` keeps header lines as bytes until one is asked for,
so a route parses only what it reads. A body taken as a schema type, with `plod::take`
or by the generated router, arrives parsed and validated; a malformed one gets 400 and
its field errors, in one error shape for every route, before the code that uses it
runs. A route that reads `plod::body` gets the bytes and parses them itself. A body
longer than goose-http's read buffer is gathered before the block of `plod::post`,
`plod::put`, or `plod::patch`, which runs once with it whole; `plod::route_before_body`
runs its block before the body is read, for a route that reads it in pieces or answers
first. The handler runs again once the body is whole, middleware and all, as it does
at any later call, and `cx.once() { ... }` runs a middleware's side effect at the
first call alone. It reads the exchange's state, which Plod keeps in the connection's
slot, so it adds no field to the context and costs nothing where it isn't called.

`plod::fail` leaves through `return ... from` the route, so a helper several calls
down can answer 404 without passing an error back up. A call to `fail` outside a route
doesn't compile. Outside `plod::routes`, `plod::route` opens a route; inside, it joins
the one there. The first answer wins: a failure after the handler began a response
leaves that response, and if the response is still open, Plod cuts it (`http::cut`):
HTTP/1.x closes the connection, and HTTP/2 and HTTP/3 reset the stream and keep the
connection, so the client sees it cut short rather than an error inside it.

A check that must run, such as a session lookup, fails the route. Work that can wait,
such as loading a profile, is a lazy extractor: `slot.once()` runs it on first call
and keeps the result in `cx.state` for the request. The request state is fixed-size,
kept in a pool slot, and reset per request ([State](tutorial/08-state.md)).

`GET /projects/42` then costs a router match, an integer parse, the session check, the
handler, and the writer. It looks up no handler, runs no boxed middleware, and parses
nothing the route doesn't read.

## Middleware and inlining

Middleware is a block around the routes it applies to. In a small program, a handler
behind middleware compiles to one C function, with the middleware, the route, and the
code that fails inlined into it, with each early answer compiled as a jump. In a large
one, the route stays a call around the routes behind it: an extractor used at dozens of
call sites stays a call, and returns from the route. That runs fewer instructions than
one function holding every route would. Three rules keep the calls few:

- **One route per request.** A function that fails returns from the innermost route,
  so a route nested in a route keeps both out of line. Middleware opens no route of
  its own outside `plod::routes`. Inside, `plod::scoped`'s route stays inlined with
  the request's (`test/inline_route.goose`).
- **Functions that fail stay small.** A function that fails and stays a call keeps its
  route, everything around it, and the handler out of line. Plod's extractors
  fail in a few statements and do their work in leaves that return whether it
  succeeded.
- **Block-taking functions are `inline fn`.** Given a block of routes, a plain function
  passes the inliner's size limit at once and stays a call, although it's called once.

Middleware that adds fields to answers, such as `timed`, `cors`, `security_headers`,
and `compressed`, works on either side of `plod::routes`. Inside, it runs its block in
`plod::scoped`, a route of its own that answers a failure, a 404, and a 405 there, so
those answers get its fields too. Middleware that can fail, such as `bearer`, goes
inside `plod::routes`. The [reference](reference.md#2-middleware) says which answers
get which fields.

Security policies are prepared once in worker setup. The handler selects one
prepared policy for each request. With no outer common fields, the middleware
points the response's common fields at those bytes until its block returns.
Nesting `security_headers` isn't supported. The
[reference](reference.md#22-security-headers) lists the presets and options.

A program's own middleware is an `inline fn` that takes a block. A stack is one that
nests several middleware and passes its own block on, so a scope has one level however
many it holds, and compiles to the same code as the nesting written out
([A stack of your own](tutorial/07-middleware.md#a-stack-of-your-own)). A stack is code,
not a value: a program can't build a list of middleware at run time.

## Waiting on a lane

Workers share no memory, so I/O-bound work, such as a query to a database server, runs
on a lane, which workers mail: a thread of its own, or several that run the same jobs,
for one kind of work. It's the synchronous half of goose-http's
[half-sync/half-async split](https://github.com/kaitk/goose-http/blob/main/docs/patterns.md#slow-work).
In the route, the worker's core would sit idle through each wait while the worker's
other connections queue. CPU-bound work, including a query on embedded SQLite, runs in
the route. When the workers already use every core, a lane adds no throughput for it;
it helps only work long enough to hold up the worker's other connections, which a lane
lets the operating system interleave with it. A route sends the lane one job naming the
whole use case with `plod::ask`, and the lane does it start to end with blocking calls,
in one transaction. The route waits once, with one time limit and one place where a
full box refuses work, and the job can be tested as a plain call. A route waits more
than once only for what one lane can't do: a second lane in turn.

Each lane takes a fixed-mode enum of its jobs, a variant per use case, and the program
writes a case function per variant on each side: `run` on the lane, and `resume` on
the worker. The compiler dispatches on the tag and checks that every variant has its
case (§8.2). Goose can't store a function to call later, so the route names its
`resume` when it asks: a variant of the program's `Use` enum, with what that `resume`
reads, which the request state keeps while the route waits. The lane's reply carries
the answer alone:

```rust
enum Reports { Totals { project: i64 } }   // the reports lane's jobs
enum Use { None, Totals }                  // a variant for each resume, and None
struct St { use: Use = Use.None }

cx.ask(cx.app.reports, Reports.Totals { project: id }, Use.Totals);   // the route
fn run(u: Reports.Totals, r: Reader&, a) { a.reply_value(t); }        // on the lane
fn resume(u: Use.Totals, cx) { cx.json(200, cx.answer<Totals>()); }

plod::serve(cfg, app, St { .. }, handle, resume);   // calls resume for a later call
```

`plod::ask` takes only the variants of its lane's enum, so a job sent to another lane
doesn't compile. A `plod::fail` in a `run` replies a refusal, which `plod::on_reply`
answers with the same status and code before any `resume` runs, as a `throw` crosses
an `await`. The job crosses as a `to_bytes` image, with no JSON between threads, and
the lane's box carries bytes in fixed-size slots, as goose-http's
[mail between threads](https://github.com/kaitk/goose-http/blob/main/docs/patterns.md#mail-between-threads)
explains. A reply longer than a slot comes in pieces. The lane marks the pieces of a
`plod::reply_value`, and the worker collects them in a run of goose-http's gather
pool, as it gathers bodies, up to the reply limit `plod::ask` promised from the same
budget, and calls the `resume` once with the whole reply. `plod::reply`'s pieces go unmarked,
and `plod::relay` sends each on as a chunk as it comes. The lane's enum is fixed-mode,
so every job takes the size of the largest variant, in the lane's box only: the
worker's slots hold answers.
`plod::still_wanted` tells the lane whether the route still waits, so it can skip the
work of a client that has gone. The ask's variant is all a waiting route keeps in its
state, and a route that never waits keeps nothing on the connection. The tutorial
builds this from [work that waits](tutorial/11-waiting.md) to
[limits](tutorial/13-limits.md), and
[decisions](decision-history.md#one-enum-of-jobs-per-lane) has the shapes it rejected.

The lane is goose-http's `http::Lane`, in a `plod::Lane` with its enum: N
boxes, one per thread, and the threads' ids, which `plod::lane_open` opens and spawns
through `http::lane_open` from an `http::LaneConfig` and the program's `thread_fn`, as
`http::run` spawns the workers. Each thread gets a `plod::Jobs<U>`, which holds no data:
the thread's parameter names `U`, `thread_spawn` checks it against the lane's, and
`plod::lane` takes the jobs' type from it, so a thread opened for another lane's jobs
doesn't compile. `plod::ask` sends through
`http::lane_send`, which puts the job in the box holding the fewest jobs, and in the
next in turn while each is full, so the route gets 503 only when every box is full.
`plod::try_ask` is the same ask, but returns that refusal, or the gather budget's, to
the route, which decides what follows, as a Tina handler does with `mailbox_full`.
`main` stops each lane with `plod::lane_stop`, written as a `defer` right after the open, which calls `http::lane_stop`, once the workers have returned: a flag in
each box, which a full box can't refuse, and each thread's `http::lane` loop returns
once its box is stopped and empty, so the jobs queued before the stop are still done
([goose-http's lanes](https://github.com/kaitk/goose-http/blob/main/docs/api.md#lanes)).

A lane can also mail a worker itself, at its own address, as a writer does after a
commit that the worker's streams wait for. `plod::serve` given a `mail` function after
`handle` and `resume` calls it with the worker state and the message, and the worker
wakes its own streams with `http::wake`, which takes no slot of its box while fewer
than 512 of its wakes wait to be delivered ([Worker mail](reference.md#44-worker-mail)).

An abort in any thread, worker or lane, ends the process, as an abort in Goose does; a
service manager, such as systemd, Docker, or Kubernetes, restarts it
([goose-http's crashes](https://github.com/kaitk/goose-http/blob/main/docs/patterns.md#a-crash-ends-the-process)).

## Bodies and responses in pieces

Every call after a request's first goes through the same case functions, not only a
reply. A route that reads its body in pieces (`plod::body_in_pieces`), sends its
response in pieces (`plod::begin`, `plod::file`), pauses before a response begins
(`cx.pause(ms, u)`), or takes an upgraded connection
(`plod::upgrade`) gives a variant of the program's `Use`, as `plod::ask` does,
which carries what the route needs at each call. `plod::serve` then
calls the handler again for each event of the exchange, with `cx.kind` saying which:
`BODY`, `END`, `MORE`, `TIMEOUT`, or `CLOSED`. `CLOSED` comes once to a route that ended early, so
that its case function releases what the state holds. A route can pause before its
response begins, or after `plod::begin`, with `plod::pause`, and gets `TIMEOUT` when
the time has passed. goose-http books a wait's timer in the call that asks it, so
when none is free, the call itself fails with 503 and `Retry-After`: `plod::pause`
before `plod::begin`, `plod::ask` before its job is sent, and a pause after `plod::begin`
by cutting the open response short. `plod::begin` with a pause books it before the
head, so a stream gets the 503 whole. The exchange keeps a mode bit for a pause before
`plod::begin`. A route that begins its own waits with goose-http, as a database pool
does on its sockets, calls `plod::own_waits` first,
another mode bit: it then gets each wait's `WAKE`, `TIMEOUT`, and `CLOSED`, and Plod
answers none of them. `plod::ask` waits with `http::later_reply`, whose address is the
ask's own: the reply comes as `REPLY`, and a `WAKE` of the exchange's address during
the ask is waited past with `http::wait_on`, its limit kept, and replayed with
`http::wake` at the route's next pause, two more mode bits. `plod::after_pass` is `own_waits` and a wake of the
exchange itself, which goose-http delivers after the rest of the worker's pass: the first
`WAKE` of a pass can commit every write the pass's routes made, and each answers once
its commit is done ([decision](decision-history.md#waiting-on-another-thread),
[example](../examples/group-commit/main.goose)). One case function per variant
handles every kind, because Goose can't keep a block to call at the next event.
[Later calls](reference.md#4-later-calls) has each call and event.

Each call goes to the variant that is in `cx.state.use` at the time, and Plod
keeps no other. An upgraded connection that waits on `plod::ask` therefore gets the
client's bytes in the `resume` its ask named, which also gets the `TIMEOUT`, since
a 504 can't follow the 101, and which sets the upgrade's variant back when the wait
ends. Only the `REPLY` carries an answer, so that `resume` tells the events apart by
`cx.kind`. An exchange has one wait, so a second `plod::ask` during it fails.

A body gathered for `plod::body`, a reply `plod::ask` waits for, and what a route's
middleware keeps for a later answer are each an `http::Gather`, a run of goose-http's
gather pool and the bytes promised it, under the budget a program sets with
`http::gather_budget` in `main`, before `plod::run`
([goose-http's parts](https://github.com/kaitk/goose-http/blob/main/docs/api.md#parts)).
A body is promised its head at `plod::post` and its kin, or at `plod::body`, and then
its bytes as they arrive, at most twice what it holds and never past the limit it's
gathered to, so a piece the budget can't hold
gets 503 partway, and the connection closes. A reply is promised its most at
`plod::ask`, before its job is sent, with the ask's limit, and the middleware's fields
at the request, each refused there with 503. The exchange keeps the body's run, or the
fields', in its slot; a reply's is in a table of the worker's, which the exchange finds
by index, so that the slot goose-http copies for each request doesn't grow for routes
that never ask. A reply's run is freed once the `resume` has had the reply, or when the
client goes, the time limit passes, the reply passes its limit, or the route stops
waiting, ends, or fails at a later call. A reply past its limit gets 502, or cuts a
response begun, and its route gets `CLOSED`.

A route's middleware keeps what it decided with the exchange, so an answer written at a
later call still gets the CORS fields, security policy, and `Server-Timing`. A file
being sent lives in the program's state, so a program that serves no files keeps no
bytes for one.

A WebSocket is an upgrade whose bytes `plod::ws_read` reads as frames, in the optional
module `plod.websocket`. Its `http::WebSocket` lives in the program's state too, and a
message not yet whole in the gather pool, promised its most at the upgrade and refused
there with 503, as a body is.

## A site with HTTPS

`plod.https`'s `run_site` runs on `main`'s thread, and starts these beside the program's own:

| Thread | Does | Uses |
|---|---|---|
| The workers, `http::run`'s | Run the program's `plod::serve` with port 443's TCP and UDP listeners | The table of certificates, at each ClientHello |
| Port 80's, one goose-http loop | Answers challenges, 308, 404, and 421 | The challenges that are open |
| goose-acme's, or the files' | Orders and renews, or reads the files again | Writes the table and the challenges |

It works in this order, and an early return closes and frees what it has opened:

1. Check the site and `Config`. Return if a stop has already come.
2. Open every listener in `main`, so that a taken port comes back as a reason. Clients wait
   in the backlog.
3. Make the table, and publish the certificates on disk or in the files.
4. Start port 80's thread, which the CA's check needs, and then the workers.
5. After the workers, end port 80's thread, and then the certificates' thread, which nothing
   answers a challenge from any more. Free the table only if that thread has ended in time;
   otherwise it lasts until the process ends.

`plod::Serving`, which each worker gets, is flat: the table's handle, and the names in a
fixed array. `serve` wraps the same event handling as `plod.h3`'s forms, and checks the
host at a request's first event only, so later calls of a route that waits don't repeat it.
It adds `Alt-Svc` through `http::Reply.common`, which goose-http writes into every head.

## The generator

The generator is a Goose program that reads an OpenAPI 3.1 document, whose types are
JSON Schema, and writes a Goose file: for each schema, a struct, a reader, and a writer;
and a router, `dispatch`, from its paths. The build compiles that file with the
handlers. OpenAPI is the format clients, documentation tools, and a TypeScript backend
already read and write, so one contract can describe two backends of one API. An
optional TypeScript helper types a document to the supported subset as it's written
([Write it in TypeScript](generator.md#2-write-it-in-typescript)).

Its ideas come from Elysia 2, which composes each route's handler at run time or in an
ahead-of-time build. Goose's compiler already composes a handler with its middleware.
What the generator adds is the rest:

- **Readers** that dispatch keys by length and then bytes, validate as they read, and
  build the struct once, in place.
- **Writers** that write only the declared fields, each key's bytes a constant.
- **A router** that matches static paths by length and then bytes, and the rest by
  segment, so a 404 or 405 costs no more than a match, and each path's `Allow` is a
  constant.
- **Security per operation.** OpenAPI declares `security` per operation, so the router
  applies a check only to the operations that name it.

Each handler call is typed from its operation. A missing handler, or one whose
parameters have the wrong types, fails to compile, which keeps schema and code in step.
A construct outside the supported subset is a generator error that names it, never
silently dropped. The generated code is plain Goose, can be read and debugged like any other
file, and is never edited.

Without a schema, the routes in `plod::routes` are the API. Each `plod::get` scans the
path again from its start, so a long chain costs more per request than a generated router
([tier R](benchmarks.md#tier-r)).

## What each choice costs

- **Routes are code.** A program can't build its routes or its middleware at run time,
  and can't list them, so an OpenAPI document can't yet be written from the routes.
- **Extractor types are explicit.** `cx.take<T>()` names `T`, and a program
  declares its readers in `plod`'s namespace, `fn plod::from_request(...)`, because a
  generic body looks names up where it's defined.
- **No derive.** Without the generator, each type's reader and `format` are written by
  hand. A type with no `format` overload renders as a Goose value, not JSON, and still
  compiles.
- **Inlining has rules.** A route nested in a route, a large function that fails, or a
  plain `fn` that takes a block keeps the handler out of line, and the program still
  works, at a call per layer.
- **Worker state.** A cache or session store lives in worker state or in lane data
  accessed by mail. Workers share nothing by reference.
- **Waiting splits a handler.** A route that waits sends its lane a job, a variant of
  the lane's enum, and resumes in a case function for that job, instead of continuing
  after an `await`. What it needs then travels in the job, which the reply carries
  back. Replies come through fixed-size mail slots, and a larger one in pieces.
- **A catch-all hides the cases.** A `run` or `resume` overload that takes a whole
  enum wins every call, and the compiler says nothing; `plod::lane` catches a `run`
  that doesn't reply, at run time.
- **The first answer wins.** Once a response has begun, a failure can't replace it; an
  open response is cut short instead.
- **Compression copies.** `plod::compressed` writes each answer inside it to a local
  buffer and copies it once into the response.
- **The generator's subset.** It refuses what it can't read yet, such as `pattern` and
  recursive schemas ([The subset](generator.md#4-the-subset)).
