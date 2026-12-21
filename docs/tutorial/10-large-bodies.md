# 10. Large bodies

Projects now have tasks, imported from a spreadsheet as CSV. Thousands of lines don't fit
in the 8 KB buffer that goose-http reads requests into. Plod gathers the whole
body, then runs the route with it, which checks it against a limit of its own.
[goose-http's request bodies](https://github.com/kaitk/goose-http/blob/main/docs/patterns.md#request-bodies)
covers how goose-http reads a body, and the other ways to read one.

## Gathered whole, up to a limit

A body that fits alongside its head in the read buffer reaches the handler whole. A longer
body is gathered before the block of a `plod::post`, `plod::put`, or `plod::patch` runs.
The block reads it with `plod::body(cx, limit)`, which refuses a body over its limit, or
with `plod::take` of a JSON type, which calls `plod::body` with its default of 1 MB. From
[`10-large-bodies`](10-large-bodies/main.goose):

```rust
// The most bytes an import takes: past the 8 KB read buffer, and below the
// server's 1 MB, so the route's limit is the one that applies.
let IMPORT_LIMIT: i64 = 256 * 1024;
```

```rust
// Each record is title,assignee. The whole body is checked before any task
// is added, so a bad record adds none.
fn import_tasks(cx, project: i64) {
    let kind, has_kind = cx.header("Content-Type");
    guard has_kind && starts_with(kind, "text/csv") else { cx.fail(415, "unsupported_media_type"); }
    let text = plod::body(cx, IMPORT_LIMIT);
    var good = true;
    let ok = csv::each_record(text) { f =>
        if f.len != 2 || f[0].len < 1 || f[0].len > 128 || f[1].len > 32 { good = false; }
    };
    guard ok && good else { cx.fail(400, "invalid_csv"); }
    var n = 0;
    csv::each_record(text) { f =>
        cx.app.tasks.push(Task { project: project, title: f[0], assignee: f[1] });
        n++;
    };
    cx.json(201, Imported { project: project, imported: n });
}
```

```text
POST /v1/projects/1/tasks/import 201 {"project":1,"imported":2}
POST /v1/projects/1/tasks/import 201 {"project":1,"imported":1000}     13 KB, gathered
POST /v1/projects/1/tasks/import 413 {"error":"payload_too_large"}     289 KB
POST /v1/projects/9/tasks/import 404 {"error":"project_not_found"}
POST /v1/projects/1/tasks/import 415 {"error":"unsupported_media_type"}
POST /v1/projects/1/tasks/import 400 {"error":"invalid_csv"}
```

## The block runs once

If the body doesn't fit in the read buffer with its head, `plod::post` leaves the route
before its block, without answering, however fast the body arrives. `plod::serve` gathers the body, then calls the handler again
with it whole, and the block runs then, once. The import route's checks, its project
and its `Content-Type`, and the tasks it adds all run once, with the complete body:

```rust
        cx.post("/v1/projects/:id/tasks/import") { import_tasks(cx, project(cx)); };
```

```rust
fn project(cx) -> i64 {
    let id = cx.param_int("id");
    guard id >= 1 && id <= PROJECTS else { cx.fail(404, "project_not_found"); }
    return id;
}
```

The code before the route, middleware included, runs at both calls. Plod's own
middleware allows for that, and a program's must too. Middleware that changes state,
such as a count of requests or an audit log, does so inside `cx.once() { ... }`,
which runs its block at the request's first call alone. Call it before the
middleware's own block, which still passes the request on at both calls.
`cx.later_call()` says whether a call is a later one
([reference](../reference.md#2-middleware)).

A route that should answer before the body is read, such as an import into a project
that doesn't exist, is `cx.route_before_body("POST", pattern)` instead: its block
runs before the body is gathered, so a 404 there costs none of the 13 KB. Its
`plod::body` then leaves the route until the body is whole, and the block runs again, so
the code before `plod::body` runs twice and changes state only inside `plod::once`.

## Body limits and the gather budget

Three limits apply to each body, and the smallest wins; a fourth, the gather budget,
applies to the bodies a worker gathers at once:

| Limit | Set by | Past it |
|---|---|---|
| A route's | `cx.post(pattern, limit)` (or `put`, `patch`), or its first `plod::body(cx, limit)` / `cx.json_body(limit)`; 1 MB without one | 413 `{"error":"payload_too_large"}` |
| A generated route's | `x-body-limit` on its `requestBody`, in bytes | the same |
| The server's | `http::Config`'s `max_body`, 1 MB by default | goose-http's 413, without a body, before any route runs |
| The gather budget, per worker | `http::gather_budget(bytes)` in `main`, 64 MB by default | 503 `{"error":"unavailable"}` with `Retry-After: 1` |

The import accepts up to 256 KB, below the server's 1 MB limit, so the program keeps
the default. A route that accepts more raises `max_body` to its limit, as
[`05-schema`](05-schema/main.goose) does for its 2 MB uploads:

```rust
    plod::run(http::Config { workers: 1, max_body: max(api::MAX_BODY, UPLOAD_LIMIT), .. }, worker);
```

`api::MAX_BODY` is the largest `x-body-limit` in the schema, or 1 MB.

A body over the server's limit is refused before it's sent, or for a chunked body, once
it passes the limit. Giving `plod::post`, `plod::put`, or `plod::patch` a limit —
`cx.post(pattern, limit)` — enforces it the same way while the body is gathered, and
that limit holds for `plod::body(cx)` and `cx.take<T>()` inside the block. Without a
limit on `post`, `put`, or `patch`, a body over a route's limit is refused once it has
been gathered up to `max_body`; in a `plod::route_before_body` route, as the server's
is. The first limit set holds for the request. To give a JSON reader a limit of its own
with 415 checked before 413, pass it to `cx.json_body(limit)`; generated routes do this
for `x-body-limit`.

The worker holds each body it gathers until the route returns, so the server's limit bounds
the memory that each connection importing at the same time uses for its body. The
worker keeps that memory after the request, for the bodies it gathers next: the most it
has gathered at once stays with it for its life. The route then reads the whole body in
one call, and the worker answers no other request meanwhile.

The gather budget bounds what the worker promises its bodies at once. When a route
calls `plod::body`, a body with a `Content-Length` is promised its whole length plus its
head, and a chunked body the route's limit plus its head. If the budget can't promise
that much, the worker answers 503 with `Retry-After: 1`, in the program's error shape,
at once, before the client sends the body; a body it admits is never refused later. The
client can try again a second later, once the worker has answered the requests whose
bodies it gathered in the meantime.

The default, 64 MB, lets a worker gather 63 bodies at the 1 MB limit at once, since each
takes its head too. The import sets a budget of its own with goose-http's
`http::gather_budget`, in `main` before `plod::run`, for every worker:

```rust
    // The most bytes each worker gathers at once: 15 imports at the limit,
    // with their heads, where the default, 64 MB, would take 255.
    http::gather_budget(16 * IMPORT_LIMIT);
```

A body too large to gather, such as an attachment of any size, or an import of many
megabytes, is read in pieces as it arrives, which the budget doesn't count:
[page 14](14-bodies-in-pieces.md).

---

[Index](README.md) · Previous: [9. Testing without sockets](09-testing.md) · Next:
[11. Work that waits](11-waiting.md)
