# 9. Testing without sockets

A test of a route's answers needs no port, no threads, and no client: it gives the route
a request and checks the response, in milliseconds. Plod runs one request this
way, through the same code the server runs.

## One request, in process

`plod::serve_one(text, app) { cx => ... }` takes the bytes of one request, answers it
through the block as `plod::serve` would, and returns the response's bytes.
`plod::request(method, target, fields, body)` writes the request, and `plod::response`
reads the answer. From [`05-schema/test.goose`](05-schema/test.goose):

```rust
    // The answer to a request, as its status and body.
    fn answer(text: const u8[:]) -> u8[>..] {
        let out = plod::serve_one(text, state) { cx => api::dispatch(cx) };
        return plod::response(out).shown();
    }
    fn create(fields: const u8[:], body: const u8[:]) -> u8[>..] {
        return answer(plod::request("POST", "/v1/projects", str("Content-Type: application/json\r\n", fields), body));
    }

    let auth = "Authorization: Bearer secret\r\n";
    expect(create("", "{\"name\": \"goose\"}"), "401 {\"error\":\"unauthenticated\"}");
    expect(create(auth, "{\"name\": \"goose\"}"), "201 {\"id\":1,\"name\":\"goose\",\"owner\":\"ada\"}");
    expect(answer(plod::request("GET", "/v1/projects/1")), "200 {\"id\":1,\"name\":\"goose\",\"owner\":\"ada\"}");
```

`expect`, a function of the test's own, compares two strings and stops at a difference.
`goose test.goose` runs the test through the compiler's TinyCC.

Each request's fields are whole lines, each ending in `\r\n`, and `plod::request` adds the
body's `Content-Length`. `plod::response` is in a module of its own, which the test
imports with `import plod.response;`. `shown` gives the response's status and body as one
string. `status` and `body` hold each alone, and `header` finds a header, in any case:

```rust
    let project = plod::response(out);
    let kind, found = project.header("Content-Type");
    assert(found);
    expect(kind, "application/json");
```

`serve_one` behaves like the server, except that its answer has no `Date` or `Server`
header:

- The block runs inside `plod::route`, so it can call `plod::fail`.
- A body that doesn't fit alongside its head in the 8 KB read buffer arrives in pieces.
  `plod::post` and its kin gather it, then the block runs again with the whole body. A
  test with a large body therefore covers the rule from
  [Large bodies](10-large-bodies.md): the code before a route runs twice.
- goose-http's limits apply. A rejected request, such as one with a body over
  `max_body`, gets goose-http's rejection response. A block that writes no answer gets
  500. The full call is `plod::serve_one(text, app, fresh, cfg)`: `app` is the worker
  state, `fresh` is the request state, and the optional `cfg` changes the limits.
  Leave out `fresh` when there's no request state, and both when there's neither.
- An HTTP/1.1 request without `Host` is given `Host: localhost`, so a test request can
  leave it out.

```rust
    // A body past the 8 KB read buffer, gathered as the server gathers it, and
    // one past the route's 16 KB x-body-limit.
    expect(create(auth, padded(10000)), "201 {\"id\":2,\"name\":\"swan\",\"owner\":\"ada\"}");
    expect(create(auth, padded(20000)), "413 {\"error\":\"payload_too_large\"}");
```

The test imports `api_gen.goose` and `app.goose`, just as `main.goose` does, so it can't
import `main.goose` itself. Keep the handlers outside the file that holds `main`.
[`test/router/same_as_chain.goose`](../../test/router/same_as_chain.goose) does the same
to compare the generated router with an `if` chain of the same 60 routes.
[`test/serve_one/bodies.goose`](../../test/serve_one/bodies.goose) counts how many times a
route runs for a large body.

## The whole server

The tutorial's programs and the examples test the whole server the same way.
Each `requests.sh` lists requests as `req METHOD PATH [curl options]`.
`scripts/test-examples.sh` builds the program, starts it on a local port, runs the
requests with `curl`, and compares the `METHOD PATH STATUS BODY` lines with `expected.txt`.
From `05-schema/requests.sh`:

```sh
req POST /v1/projects -H "$auth" -H "$json" -d '{"name": "goose"}'
req GET '/v1/projects?limit=0'
```

```text
POST /v1/projects 201 {"id":1,"name":"goose","owner":"ada"}
GET /v1/projects?limit=0 400 {"error":"invalid_parameter","detail":"limit: minimum"}
```

Pass the directories to test as arguments; `scripts/test-examples.sh docs/tutorial/05-schema`
tests just that example.

---

[Index](README.md) · Previous: [8. State](08-state.md) · Next:
[10. Large bodies](10-large-bodies.md)
