# Reference

Plod's middleware, extractors, errors, test helper, Protocol Buffers codec, and gRPC: what
each call does, what it gives, and what it answers when it fails. The
[tutorial](tutorial/README.md) introduces them in order, and the
[generator reference](generator.md) covers what `plod gen` writes.

## 1. Context and routes

`plod::serve(cfg, app) { cx => handle(cx) };` serves requests with the worker state
by reference in `cx.app`. `plod::serve(cfg, app, fresh)` also starts each request's
`cx.state` from `fresh`. A program with no state can call `plod::serve(cfg)`. A `return`
in the block doesn't compile, since it would end the worker; `handle` may return early.
With request state alone, bind `var app = plod::NoState { .. };` and pass it beside
`fresh`. `plod::serve(cfg, app, fresh, handle, resume)` is the same for a program whose
routes wait, with the handler and its `resume` case functions given by name
([Later calls](#4-later-calls)), and `plod::serve(cfg, app, fresh, handle, resume,
mail)` adds a function for mail to the worker itself ([Worker mail](#44-worker-mail)).
A worker ends with
`http::exit_on_error(plod::serve(...))`, which reports a failed listen and ends the
process with status 1; `plod::serve` alone returns the error. goose-http's
`http::gather_budget(bytes)`, called
in `main` before `plod::run`, bounds what each worker's gather pool promises at once:
the bodies it gathers ([Extractors](#3-extractors)), the replies `plod::ask` waits for
([Lanes](#41-lanes)), and what the middleware keeps for an answer at a later call
([Middleware](#2-middleware)). `plod::serve_epoll` has
the same forms, and the module `plod.tls` adds both with HTTPS ([HTTPS](#13-https)).
The module `plod.https` runs a whole site: its certificates, port 443, and port 80
([A site with HTTPS](#14-a-site-with-https)).

**`main`.** `plod::run(cfg, worker)` and `plod::run(cfg, app, worker)` are `http::run`
for a program's `main`: they take the port from the first argument when there is one,
make SIGTERM and SIGINT stop the workers (`http::stop_on_signals`), and spawn the
workers. An argument that isn't a number from 1 to 65535 is refused with a message on
stderr and exit status 2. `worker` is the program's `thread_fn`, named as `http::run`
names it, with `cfg` and the optional `app` as its parameters. A program that builds
its `http::Config` from the environment calls `http::run` itself:

```rust
fn main() {
    plod::run(http::Config { workers: 1, .. }, worker);
}
```

Plod's calls are functions that take the context first, and Goose lets a function be
called on its first argument: `cx.text(200, s)` is `plod::text(cx, 200, s)`. These pages
write the call the first way, and name the function as `plod::text`. Two kinds of call
keep their namespace: `plod::body(cx, limit)`, and `plod::reply(a, data)` on a
[lane](#41-lanes), because the argument has a field of the same name; and a function
whose name already says what it takes, such as `plod::lane_stop(lane)`,
`plod::lane_job(jobs, bytes)`, or `plod::prepare_security_headers(options)`.

The context is `plod::Cx<S, A, R>`: the request state, the worker state, and the
router type. Its `req`, `body`, `out`, and `scratch` carry the request and response.
It has `plod::NoRouter` outside a `plod::routes` block, including when a waiting route
resumes. The block receives a context with an `http::Router`:

```rust
cx.routes() { cx =>
    cx.get("/projects/:id") { show(cx, cx.param_int("id")); };
    cx.delete("/projects/:id") { remove(cx, cx.param_int("id")); };
};
```

`routes` builds the router, passes its context by reference, and runs its block as
the request's one route, so a `plod::fail` anywhere inside answers. When the block
leaves the request unanswered, with no reply, body, or room to send awaited, `routes`
answers as `plod::otherwise` does: 404, 405 with `Allow`, OPTIONS, 501, and 400
`bad_path`.

| Call | Does |
|---|---|
| `cx.get(pattern) { ... }` | For a GET or HEAD on `pattern`, takes the request and runs the block |
| `plod::post`, `plod::put`, `plod::patch`, `plod::delete` | The same for their method; `post`, `put`, and `patch` gather the body before the block, which runs once with it whole, and take an optional byte limit (`cx.post(pattern, limit)`) that holds while the body is gathered ([Extractors](#3-extractors)) |
| `cx.route_before_body(method, pattern) { ... }` | The same for `method`, with the block run before the body is read: for a route that reads its body in pieces or answers before it ([Extractors](#3-extractors)), and for any other method, such as OPTIONS or a method of the program's own |
| `cx.scope("/v1") { ... }` | For a path that starts with the prefix at a segment boundary, runs the block, whose routes match the rest of the path; then answers as `routes` does if the block didn't, and takes the request |
| `cx.scope_param("/organizations/:org") { org => ... }` | `scope` for a prefix of literal segments that ends in one parameter. The block gets that segment, non-empty and still encoded, for `plod::path_str` and `plod::path_int`; `plod::param` can't read it. Parameter scopes nest. A pattern with no parameter, or an empty name, stops the program at the first request that reaches it; the name runs to the pattern's end |
| `cx.route() { ... }` | Inside `routes`, runs the block in its route; outside, opens a route of its own |
| `cx.scoped() { ... }` | Inside `routes`, runs the block as a route of its own, answers as `routes` does if the block didn't, and takes the request; after a route that finished with the request, does nothing; outside, runs the block. For middleware ([Middleware](#2-middleware)) |
| `cx.on(method, pattern)` | Whether the request is `method` on `pattern`, for an `if` of the program's own; it doesn't take the request |
| `cx.otherwise()` | Answers as `routes` does when no route answered, before the block ends; after a route that took the request, nothing |
| `cx.untaken()` | Whether no route has taken the request yet; always true outside `routes` |

A route that matches takes the request, and the routes and scopes after it don't match.
Its block returns as any block does, so the code after the route runs, a middleware's
work after its block included. A scope owns the paths under its prefix: the routes
after it don't match them, and it answers a 404 or 405 for them itself, inside the
middleware around it.

A pattern has literal segments, `:name` for one segment, and `*name` at the end for
the rest of the path. A route that matches with another method adds its method to the
`Allow` of the 405 and OPTIONS answers, across scopes. A guard is an `if` around the
routes it guards, `if admin(cx) { cx.get("/admin") { ... }; }`: a request that
fails it gets 404, not 405. `get` and its kin, `scope`, `on`, `param`, `param_int`,
and `otherwise` require that router's context, so calls outside the block fail to
compile. A typed route helper
can name `type Cx = plod::Cx<St, App, http::Router>;` and take `cx: Cx&`.
The generated `api::dispatch(cx)` works with either context. Inside the block, it reads
the preceding routes' `Allow`, and answers nothing after one of them took the request.
Generated handlers receive path parameters as
arguments; pass those to helpers rather than read the last hand-written match.

`cx.kind` identifies the event the handler is called for: `http::REQUEST` for a request,
and the corresponding event for each later call ([Later calls](#4-later-calls)). `cx.resumed()` is
true for every call after a request's first but the one with a gathered body, which is
`http::REQUEST` too; `cx.later_call()` is true for every one of them
([Middleware](#2-middleware)).

`plod::json` and `plod::json_bytes` answer `application/json`; `plod::text` answers
`text/plain; charset=utf-8`. `cx.empty(status)` answers
without a body: 204 and 304 omit `Content-Length`, and other statuses write
`Content-Length: 0`. `cx.bytes(status, content_type, body)` answers `body` as it
is, under `content_type`, or with no `Content-Type` where that's empty.

Each of the five also takes a block, which runs with the response's head open and
writes fields of the route's own with `cx.field(name, value)` or
[`plod::set_cookie`](#12-cookies-out):

```rust
cx.json(201, p) { cx.field("Location", str("/projects/", p.id)); };
```

`plod::field` returns whether it wrote the field: it writes nothing for a name or value
that `http::is_field` refuses, such as one holding a line break, so a value taken from
the request can't split the response. It also works between `plod::begin` and the first
`plod::send`. Compute what the fields need before the answer: a `plod::fail` inside the
block comes after the head began, so it leaves the response unended and closes the
connection ([Errors](#5-errors)).

`cx.redirect(status, location)` answers 301, 302, 303, 307, or 308 with `location` in
`Location` and no body, and takes the same block:

```rust
cx.redirect(303, "/account") { cx.set_cookie(session); };
```

`location` is sent as given, neither resolved nor escaped. A route must check a target
taken from the request, or a link to the route can lead to any site. Another status, or a
`location` that `http::is_field` refuses, fails the route with 500 `bad_redirect` before
anything is written, so it runs inside a route.

`cx.bytes_with_trailers(status, content_type, body) { t => ... }` answers as
`plod::bytes` does, with trailers after the body, which the block adds with
`plod::trailer(t, name, value)`. That returns whether it added one, as `plod::field`
does. The block runs before anything is written, so a `plod::fail` inside it is
answered as any other. HTTP/1.1 gets the body chunked to carry the trailers; h2 and
HTTP/3 send them as the fields after the body; HTTP/1.0 has no trailers, and gets the
body alone, closing the connection after it:

```rust
cx.bytes_with_trailers(200, "application/grpc", reply) { t =>
    plod::trailer(t, "grpc-status", "0");
};
```

### 1.1 JSON from a struct's fields

`plod::format_fields(out, v)` writes the struct `v` as a JSON object: every field, in
declaration order, keyed by its name as declared. A program's `format` overload calls
it, which `plod::json` then finds:

```rust
fn format(out: u8[>..]&, p: const Project&) { plod::format_fields(out, p); }
```

| Field type | Written as |
|---|---|
| An integer type | a number, by `json::format_int`; a `u64` by Goose's `format`, since `format_int` takes an `i64` |
| `f64`, `f32` | a number, by `json::format_number` |
| `bool` | `true` or `false`, by `json::format_bool` |
| A `u8` array or slice of any kind (`u8[..64]`, `u8[]`, `u8[16]`, `const u8[:]`) | a string, by `http::json_string`, which writes what `json::format_string` does |
| Another array or slice | an array, each element by these rules |
| A struct or enum | by the program's `format` overload for it |
| An optional | `null`, or its value by Goose's `format` |

A struct or enum without its own `format` gets Goose's default format, which isn't
JSON, and an optional string's value isn't quoted: give either type a `format`, or
write the outer struct's by hand. `format_fields` doesn't rename a key, leave out a
field, or read JSON: a writer that needs those stays hand-written, and the generator
writes both from a schema. It builds on Goose's `const for` over `fields<T>` (spec
§6), whose first version names each field and reaches it but doesn't give its type.

### 1.2 Cookies out

`cx.set_cookie(cookie)` writes one `Set-Cookie` field through
`http::set_cookie`. Pass an `http::Cookie`, whose fields and validation are in
[goose-http's cookie API](https://github.com/kaitk/goose-http/blob/v0.4.3/docs/api.md#helpers-for-apis).
It returns `false` and writes nothing when goose-http refuses the cookie. Each call
writes a separate field.

Call it while the response's head is open: in the block of an answer
([Context and routes](#1-context-and-routes)), or after `plod::begin` and before the
first `plod::send` or `plod::end`:

```rust
cx.json_bytes(200, "{\"ok\":true}") {
    cx.set_cookie(http::Cookie { name: "sid", value: id, path: "/",
                                      secure: true, http_only: true, same_site: "Lax" });
};
```

Cookie flags such as `SameSite` don't replace the origin check a cookie-authenticated
route owes on a state-changing request ([Middleware](#2-middleware)).

`cx.clear_cookie(cookie)` uses the same writer, with an empty value,
`Max-Age=0`, and an expiry at the Unix epoch. It preserves the other attributes and
returns the same boolean. Pass the original name, path, and domain to remove the
same cookie. Neither helper stores cookies or adds request state.

### 1.3 HTTPS

To serve named hosts on port 443 with certificates from a CA or from files, use
[a site](#14-a-site-with-https). This section is for a program that makes its own TLS
contexts.

`plod::serve` and `plod::serve_epoll` with HTTPS are in the module `plod.tls`, which
`plod` doesn't import, so a program without it builds without goose-tls and OpenSSL. To
use them, declare goose-tls in the root file at the reference goose-http's `tls.goose`
names, import the module, and give each worker goose-http's `http::TlsServer`:

```rust
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import plod from "github.com/kaitk/plod@<tag>";
import plod.tls;

thread_fn worker(cfg: http::Config, ctx: tls::Context) {
    var server = http::tls_server(ctx);
    var app = plod::NoState { .. };
    let e = plod::serve(cfg, app, St { .. }, server) { cx => handle(cx) };
    http::release(server);
    if e.code != 0 { http::report(e); }
}
```

`plod::serve(cfg, app, fresh, server)` serves TLS 1.3 on the listeners that ask for
it, `Config.tls` or a `Listener`'s `tls`, and the rest as `plod::serve` does;
`plod::serve_epoll` takes the same arguments. A context made with
`["h2", "http/1.1"]` as its ALPN protocols serves h2 to a client that chooses it and
HTTP/1.1 to one that doesn't, on one port; one made with `["http/1.1"]` serves only
HTTP/1.1. Handlers don't change, and a WebSocket on a TLS listener is `wss://`. The
context, the listeners, and what the loops refuse are goose-http's
([HTTPS](https://github.com/kaitk/goose-http/blob/main/docs/api.md#https)), and the
build needs CMake and OpenSSL 3's headers
([goose-tls's setup](https://github.com/kaitk/goose-tls/blob/main/docs/development.md#openssl)).

**A context per connection.** Both forms also take a server with a chooser, goose-http's
`http::TlsServerOf<C>`, which moves a connection to another context at its ClientHello.
ACME's TLS-ALPN-01 challenge (RFC 8737) needs this: a client offering `acme-tls/1` for
the challenged name gets the challenge certificate, and every other client gets the
server's certificate and the routes, on the same port:

```rust
struct Chooser { challenge: tls::Context }

fn http::tls_hello(c: Chooser&, conn: tls::Conn) -> bool {
    if tls::server_name(conn) == "example.com" && tls::offers(conn, "acme-tls/1") {
        return tls::use_context(conn, c.challenge);
    }
    return true;
}

thread_fn worker(cfg: http::Config, ctx: tls::Context, c: Chooser) {
    var server = http::tls_server(ctx, c);
    var app = plod::NoState { .. };
    let e = plod::serve(cfg, app, St { .. }, server) { cx => handle(cx) };
    http::release(server);
    if e.code != 0 { http::report(e); }
}
```

The program calls `tls::choose_context(ctx)` once, before the workers start, and
declares `http::tls_hello` for its chooser's type, which the handshake calls once a
connection. The chooser is the worker's own, and the contexts it holds are the
program's to free. A challenge or a renewed certificate from another thread reaches
the chooser as the program arranges, such as by mail that `tls_hello` takes
([goose-http's context per connection](https://github.com/kaitk/goose-http/blob/main/docs/api.md#https)).

**HTTP/3.** The module `plod.h3` adds forms of `plod::serve` and `plod::serve_epoll`
that take an HTTP/3 server beside the TLS one, for listeners with `h3` as well as
`tls`. The context's ALPN list must offer `h3`, and routes don't change:

```rust
import plod.h3;

thread_fn worker(cfg: http::Config, ctx: tls::Context) {
    var server = http::tls_server(ctx);
    var h3 = plod::h3_server(St { .. });
    var app = plod::NoState { .. };
    let e = plod::serve(cfg, app, St { .. }, server, h3) { cx => handle(cx) };
    http::release(server);
    if e.code != 0 { http::report(e); }
}
```

HTTP/3 is off unless a listener asks, since it costs more per request than h2, and
these forms add no `Alt-Svc`. Routes wait there as on h2, on a lane, a pause, or a pass. The
rest is goose-http's
([HTTP/3](https://github.com/kaitk/goose-http/blob/main/docs/api.md#http3)).

### 1.4 A site with HTTPS

The module `plod.https` serves the hosts a program names, with nothing in front of it. It
isn't imported by `plod`, so a program without it builds without goose-acme, goose-tls, and
OpenSSL. The root file declares goose-tls, goose-acme, and goose-hash beside goose-http:

```rust
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import acme from "github.com/kaitk/goose-acme@77cc4257f53c353f5b4f6d155825f8f7b3992cbb";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "github.com/kaitk/plod@<tag>";
import plod.https;

thread_fn worker(cfg: http::Config, app: App, site: plod::Serving) {
    var a = app;
    http::exit_on_error(plod::serve(cfg, a, St { .. }, site, handle, resume, mail));
}

fn main() {
    http::exit_on_error(http::stop_on_signals());
    var site = plod::Site { .. };
    site.names.push("example.com");
    let problem = plod::run_site(http::Config { .. }, site, App { .. }, worker);
    if problem.len > 0 { write_stderr(str(problem, "\n")); exit(1); }
}
```

The names decide what it serves:

- **No names:** plain HTTP, on `Config`'s address and port.
- **Names:** HTTPS on port 443, with a certificate for each name from Let's Encrypt, and
  port 80. Running it accepts the CA's terms of service, which goose-acme logs.
- **Names, and a certificate and key file:** HTTPS on port 443 with that pair, and port 80.

`plod::Site` has these fields:

| Field | Default | Meaning |
|---|---|---|
| `data` | `$XDG_DATA_HOME/plod`, or `~/.local/share/plod` | The directory for the account key and the certificates, in `acme/` there. Logged at the start. A container must mount it, or each start orders new certificates |
| `cert`, `key` | none | A certificate chain and its key, PEM files |
| `https_port`, `http_port` | 443, 80 | The ports to bind, as behind a port mapping. Redirects and `Alt-Svc` name 443 whatever they are |
| `directory` | Let's Encrypt | The CA's ACME directory, an https URL |
| `ca` | the system's store | The PEM file that `directory`'s own certificate chains to, for a private CA |
| `names` | none | The site's DNS names, without wildcards. Lower case, a final dot, and repeats don't matter |

| Call | Does |
|---|---|
| `plod::run_site(cfg, site, worker)`, `plod::run_site(cfg, site, app, worker)` | Opens the ports, gets the certificates, and runs the workers, each `worker(cfg, serving)` or `worker(cfg, app, serving)`, as `http::run` does. Returns `""` after a stop, or why the site can't be served, a line for each problem. It handles no signals: call `http::stop_on_signals` first |
| `plod::serve(cfg, app, fresh, serving)` with a block, `(..., handle, resume, mail)`, or `(..., handle, resume, mail, ended)` | `plod::serve`'s forms, for that worker. It makes and frees the TLS server |
| `plod::check_site(site)` | The problems with the site's names, files, and settings, a line each, or `""`. It opens no port, asks no CA, and creates no file |

**What stops the start.** `check_site` reports the first five, `run_site` all of them:

- a name that isn't a DNS name, or, for Let's Encrypt, one that no public CA issues for: a
  single label, or one under `.local`, `.internal`, `.home.arpa`, or `.test`. Another
  `directory`, or a pair of files, allows any DNS name. An IP address is always refused,
  since a client sends none as its name;
- names that take more than 4,096 bytes together, a line each;
- one file without the other or without names, or a pair that doesn't load, doesn't cover
  every name, or whose key other users can read. Its group may read it. Windows has no such
  check;
- no data directory: `data` empty, with neither `XDG_DATA_HOME` nor `HOME` set;
- a port that isn't from 1 to 65535, the same port twice, a `directory` that isn't an https
  URL, or a `ca` file that doesn't load;
- beside names, a `Config` with `tls`, `h3`, `h2c`, `listeners`, or a Unix socket's address;
- a port that can't be bound, or a data directory that can't be written.

A CA that can't be reached or refuses stops nothing. The certificates in the data directory
are served, and the others are tried again.

**Port 443** serves HTTP/1.1, HTTP/2, and HTTP/3, the last over UDP. `Config.address` is
honored; an empty one listens on IPv6 and IPv4, or on IPv4 where IPv6 is off.

- A client that sends no name, or one without a certificate, is refused with the TLS alert
  `unrecognized_name`. A health check by address therefore needs the name, as
  `curl --resolve example.com:443:127.0.0.1 https://example.com/health` sends it, or can only
  check that the port takes a connection.
- A request whose `Host` or `:authority` isn't one of the names gets 421
  `misdirected_request`, before middleware, routes, and `ended`. A port in it, case, and one
  final dot don't matter.
- Answers over TCP carry `Alt-Svc: h3=":443"; ma=86400`, so that browsers move to HTTP/3.
  The few that goose-http writes before the handler, such as 400 and 431, don't.

**Port 80** has a thread of its own with small limits, and never runs a route. It answers the
CA's challenges and sends any other request for one of the names to `https://` that name,
with its path and query and status 308. Another host gets 421, and an unknown challenge 404.

**Certificates.** One thread orders and renews them. It tries HTTP-01, which needs port 80
reachable from the internet, and then TLS-ALPN-01, which needs port 443. New connections of
every worker use a new certificate at once, and open ones go on. Files are read again every
10 seconds and used once their contents change. A pair that doesn't load, doesn't cover the
names, or has a key that other users can read is logged once, if the next check still finds
it, and the one in use stays. So is a key in use once other users can read it.

**Stopping.** `run_site` returns once the workers have ended, port 80 within a second or
so, and the certificate thread within 5 seconds, or without it: an order cut short is made
again at the next start. The process's loops have then stopped for good (`http::stop`).

**Behind a proxy or a CDN**, HTTPS must reach the program. Cloudflare's Full (strict) mode
works; Flexible asks port 80, whose redirect it follows in a loop.

Windows has no TLS listeners in goose-http, so a site with names doesn't start there.

## 2. Middleware

Middleware is a block around the routes it applies to, inlined into the handler: a scope
can have its own, and a public route none.

| Call | Does |
|---|---|
| `cx.timed() { ... }` | Adds `Server-Timing: app;dur=<ms>` with a 12-byte duration field padded with trailing spaces, and writes an access log line to standard error: method, target, status, bytes, milliseconds. `cx.timed(false)` skips the log. |
| `cx.cors(plod::Cors { origins: "...", .. }) { ... }` | Adds the CORS fields to every answer inside, errors included, for an origin in `origins` (separated by spaces, or `*`). `*` answers `Access-Control-Allow-Origin: *` and never sends credentials, whatever `credentials` says, so a program that sends credentials lists its origins. Answers a preflight with 204 itself, and an origin not listed with 403 `origin_not_allowed`. Every answer has `Vary: Origin`, for a request without `Origin` and with `*` too, so that a cache doesn't give an answer without the fields to a request that needs them. `methods`, `headers`, `expose`, `max_age`, and `credentials` set the rest. Put it around `plod::routes` or in a scope: inside one route's block it never sees the preflight, an `OPTIONS` request, so browsers refuse every request that needs one. |
| `cx.security_headers(cfg) { ... }` | Adds a prepared security policy to every answer inside, errors included. HTML and API presets, configurable per scope: [Security headers](#22-security-headers). |
| `cx.compressed() { cx => ... }` | Compresses the answers inside, errors included, by the request's `Accept-Encoding`, with goose-http's gzip, deflate, and zstd. An optional module: [Compression](#21-compression). |
| `cx.bearer() { token => ... }` | Fails 401 `unauthenticated` with `WWW-Authenticate: Bearer` without a bearer token; `cx.invalid_token()` refuses one. `cx.bearer_token()` returns it, for a generated router's security check. |
| `cx.jwt_bearer(keys, check) { t => ... }` | `bearer`, with the token verified as an HS256 JWT and its claims in `t`. An optional module: [JWT](#23-jwt). |
| `cx.basic(realm) { user, password => ... }` | Fails 401 `unauthenticated` with `WWW-Authenticate: Basic realm="<realm>", charset="UTF-8"` without Basic credentials (RFC 7617); `cx.invalid_credentials(realm)` refuses them, with the same challenge. They're decoded onto `cx.scratch`; compare the password with `hash::equal` or a password hash. `realm` holds no quote or backslash. |
| `cx.api_key(name) { key => ... }` | Fails 401 `unauthenticated` without the header field `name`, as `X-API-Key`, or with it empty. An API key has no HTTP authentication scheme, so the 401 has no `WWW-Authenticate`. Refuse a key with `cx.fail(401, "invalid_key")`, or a code of your own. |
| `cx.cookie_auth(name) { value => ... }` | The same for the cookie `name`, a session's id or a token. `cx.jwt_cookie(name, keys, check) { t => ... }`, in [JWT](#23-jwt)'s module, verifies it as a JWT. |
| `cx.require_role(roles, role)` | Fails 403 `forbidden`, `detail` `role: <role>`, unless `roles` holds `role`. `roles` is the principal's, any array of strings, as a field of `cx.state` the block above filled in. Call it once for each role a route needs. |
| `cx.require_any_role(roles, ["a", "b"])` | Fails 403 `forbidden`, `detail` `role: a or b`, unless `roles` holds one of them. |
| `cx.once() { ... }` | Runs the block at the request's first call alone, for a middleware's side effects, such as a counter or an audit log: below. |
| `cx.later_call()` | Whether the handler is called after the request's first call: with a gathered body, or for a later event ([Later calls](#4-later-calls)). Outside `plod::serve` and `serve_one`, false for `http::REQUEST`. |

`cookie_auth` and `jwt_cookie` authenticate the cookie alone and don't check the
request's origin. `SameSite=Lax` still leaves a state-changing `GET` and a sibling
subdomain's pages unprotected, since same-site is not same-origin. On every method
except `GET`, `HEAD`, and `OPTIONS`, a cookie-authenticated route must check `Origin`
or `Sec-Fetch-Site` itself and refuse a cross-origin request. `cors` is not a
substitute: it refuses an origin it doesn't list only where the program puts it, and
lets a request without `Origin` through. WebSocket routes use `GET`, so an
unsafe-method check doesn't protect them; they need their own origin check
([WebSocket](#43-websocket)).

`timed`, `cors`, `security_headers`, and `compressed` work on either side of
`plod::routes`. Around it, every answer gets their fields, the 404s outside every
scope included. Inside it, each runs its block in `plod::scoped`, so a failure, a 404,
and a 405 inside it are answered there, with its fields. That also takes the request:
inside `plod::routes`, put such middleware in a scope, or after the routes beside it.
Once a route has finished with the request, answered or waiting, the middleware after it
does nothing: no fields, no log line, and no check.
In a route's own block, middleware answers a check's 401 itself and the route goes on
after it, so the work the check guards goes inside the middleware's block.
`bearer` and anything else that fails go inside `plod::routes`, in a scope or in a
route's own block. Beside the routes, with no middleware around it, a check also runs
after a route that took the request: after one that waits, its 401 replaces the route's
answer. A request has one
route: routes nested in routes don't inline, `plod::scoped`'s aside
([architecture](architecture.md#middleware-and-inlining)). A program's own `inline fn`
can nest several middleware and pass its block on, so a scope has one level:
[A stack of your own](tutorial/07-middleware.md#a-stack-of-your-own).

A program's own middleware that works after its block, or adds fields to answers,
runs its block in `plod::scoped`. Without it, the middleware sees a 404 in its block
before `plod::routes` writes it, and a failure inside unwinds past it:

```rust
// Logs each request its block answers, with the status and the time it took.
inline fn audited<F>(cx) {
    let begun = clock_ns();
    let mark = cx.out.buf.len;
    cx.scoped() { F(); };
    if cx.out.buf.len > mark {
        audit(cx.state, cx.req.method, cx.req.target, cx.out.stream.status, clock_ns() - begun);
    }
}
```

**Middleware at a later call.** The handler runs again for a request whose body is
longer than goose-http's read buffer, 8 KB by default, once the body is gathered
([Extractors](#3-extractors)), and for each later event of a route that waits, or reads,
sends, or upgrades in pieces, when the handler runs its middleware around those calls
too ([Later calls](#4-later-calls)). The middleware before the route runs again at each,
since the route does its work inside the middleware's block. A side effect goes in
`cx.once() { ... }`, which runs its block at the request's first call alone:

```rust
// Counts each request once, and each call to the handler.
inline fn counted<F>(cx) {
    cx.once() { cx.app.requests++; };
    cx.app.calls++;
    F();
}
```

Call `plod::once` and `plod::later_call` before the middleware's block: once the block
has left to gather its body, the first call counts as a later one. A value the side
effect produces, such as a request id, goes in `cx.state`, which lasts for the request,
so the later calls find it. Work after the block, such as `audited`'s, runs at every
call too, so it acts only where the block answered, as `audited` and `timed` do.

Plod's own middleware needs neither call:

| Middleware | At a later call |
|---|---|
| `timed` | Writes its log line and fills its field only at the call that answers, timed from that call for a gathered body and from the request otherwise |
| `cors`, `security_headers`, `compressed` | Change nothing but the answer's fields, which they add again, or keep for a later answer |
| `bearer`, `basic`, `api_key`, `cookie_auth`, `require_role`, `require_any_role` | Read the request and change nothing |
| `jwt_bearer`, `jwt_cookie` | Verify the token again with a gathered body, an HMAC for each body over 8 KB: a route can gather its body before them, so the first call may not have verified it |

Which answers get the fields:

| Answer | CORS fields | `Server-Timing` and log line |
|---|---|---|
| Written in the route, at the request | yes | yes, the route's time |
| A response begun in the route (`plod::begin`, `plod::file`, `plod::upgrade`) | in its head | in its head |
| Written at a later call ([Later calls](#4-later-calls)) of a route that called `plod::ask`, `plod::pause`, or `plod::body_in_pieces` at the request: at `WAKE` or `TIMEOUT`, at a body's `BODY` or `END`, a response begun then, a 504 `timeout`, a 503 `unavailable`, or a 413 past the limit | yes | yes, timed from the request to the answer's head |
| Written once a body left to gather (`plod::post` and its kin, `plod::body`) is whole, when the route runs again | yes | yes, timed from that run |
| Plod's 413 while a body is gathered, for a chunked body past its limit | no | no |

When a route leaves its request unanswered for a later call, each middleware keeps what it
decided with the exchange: the fields its answers get, and `timed`'s start and log
setting. Plod adds them to the answer that call writes, after goose-http's current
`Server` and `Date`, and drops them once the answer's head is written or the exchange
ends. What they keep, about 100 bytes, is a run of the worker's gather pool, promised
from its gather budget ([Extractors](#3-extractors)): a budget that can't promise it
answers the request 503 `unavailable` with `Retry-After: 1` and the fields, ends the
route's wait, and gives a route that reads its body in pieces `CLOSED`. A route that
uses none of these middleware keeps nothing. At a later call,
`cors`, `timed`, and `security_headers` run their block as it is, so a handler can
also wrap its later calls in them.

`timed` reserves its duration field in `cx.out.common` before the block and fills it
after the response is written, so the body doesn't move. Both `timed` and `cors` take
the context by reference. CORS looks for a preflight's request-method field only on
OPTIONS. `bearer_token` uses `http::bearer` and requires a token68 bearer token.

### 2.1 Compression

`plod::compressed` is in the module `plod.compression`, which `plod` doesn't import, so
a program without it builds without goose-compress. To use it, declare goose-compress in
the root file at the tag goose-http's `compression.goose` names, and import the
module:

```rust
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import compress from "github.com/kaitk/goose-compress@v0.1.8";
import plod from "github.com/kaitk/plod@<tag>";
import plod.compression;

fn handle(cx) {
    cx.timed() {
        cx.compressed() { cx =>
            cx.routes() { cx => ... };
        };
    };
}
```

The block gets its own context, as the block passed to `plod::routes` does. Its answer goes
to a separate buffer, and `compressed` then copies it to the response, compressing it as
goose-http's `http::respond_compressed` would: using the coding with the highest
`Accept-Encoding` weight, zstd before gzip before deflate at equal weights, with
`Content-Encoding`, the compressed `Content-Length`, and `Vary: Accept-Encoding`.

A second argument, goose-http's `http::Compression`, sets the levels and which codings
are offered, as [`examples/compress`](../examples/compress/main.goose)'s `/archive` does:

```rust
// The archive's options: gzip and deflate at level 9, their smallest and
// slowest, and no zstd. Only zstd can be turned off: gzip and deflate are
// always offered, and the request's Accept-Encoding picks among the codings
// left.
let ARCHIVE = http::Compression { level: 9, zstd: false, .. };
```

| Field | Default | Sets |
|---|---|---|
| `level` | 1 | gzip's and deflate's level, 1 to 9 |
| `zstd_level` | 1 | zstd's level, 1 to 22 |
| `zstd` | `true` | whether zstd is offered |
| `min_size` | 256 | the shortest body compressed, in bytes |

gzip and deflate can't be turned off. The server follows the
request's `Accept-Encoding` weights when choosing the coding, with zstd before gzip before
deflate when the weights are equal.

| Answer | Gets |
|---|---|
| `plod::json`, `json_bytes`, `text`, and errors, of `min_size` bytes or more | Compressed, with `Vary` |
| Shorter, HEAD, 206, or for a request that accepts no coding | `Vary` alone |
| A type `http::compressible` refuses, such as `image/png`; one with a `Content-Encoding` already | As written |
| Without a body (`plod::empty`, 204, 304) | As written |
| Begun with `plod::begin`, for a request that accepts a coding | Compressed as it's sent, chunked, with `Vary` |
| Begun with `plod::begin` for a request that accepts a coding, but HEAD, 206, a status without a body, or HTTP/1.0 | `Vary` alone, without the length `begin` was given |
| Begun with `plod::begin`, for a request that accepts no coding | `Vary` alone, with the length `begin` was given |
| Begun with `plod::begin`, of a type `http::compressible` refuses, or with no type | As written |
| `plod::file`, `plod::relay`'s reply in pieces, `http::begin` | As written |

Put `compressed` around `plod::routes`, or around a scope's routes inside it, as
[`examples/compress`](../examples/compress/main.goose) compresses two scopes with options
of their own; either way the errors inside are compressed. Put it inside `timed`, which
then logs the compressed size. CORS and other fields added inside
it are kept. An answer written after the block returns, when a waiting route resumes,
is compressed only if the resumed handler runs inside `compressed` too. Each answer
inside is copied once, compressed or not: the response buffer can't shrink while a
handler holds the request. Request bodies sent with a `Content-Encoding` aren't
decoded.

A response begun with `plod::begin` inside `compressed` is compressed as goose-http's
`http::begin_compressed` compresses one: each `plod::send` is compressed and flushed as a
chunk of its own, so the client can decode all it has, and `plod::end` sends the coding's
trailer. Its later calls (`MORE`) needn't run inside `compressed`: the response keeps
the coding it began with, as [`examples/compress`](../examples/compress/main.goose)'s
`/v1/export` shows. Each response being compressed holds an encoder from goose-http's
pool until `plod::end`, or until `CLOSED` when it ends otherwise: about 460 KB for gzip
and deflate, and 1 MB for zstd. A worker builds one per response being compressed at the same time and
reuses it afterward. A program that doesn't compress keeps no bytes for it.

`plod::file` sends a file as it is, inside `compressed` too. Compressed on the fly, the
file would lose its `Content-Length`, its ranges, and the epoll loop's `sendfile`, and
goose-http's `http::serve_file` doesn't compress one either. goose-http serves a copy
stored compressed instead, `path.br`, `path.zst`, or `path.gz`, with
`http::open_precompressed`; `plod::file` opens `path` alone.

Declare your own middleware that takes a block as `inline fn`, as Plod's own are:

```rust
inline fn resolve_tenant<F>(cx) {
    let id, has = cx.header("X-Tenant");
    guard has else { cx.fail(400, "tenant_required"); }
    F(id);
}
```

Goose's `-O2` inlines a function called once only up to a size threshold, and a handler's
routes exceed that threshold as soon as they're passed as the block. A plain `fn` then stays a C function that reaches
the handler's locals through pointers, and every middleware around it stays out of line
too. `inline fn` folds it into the handler ([findings](goose-findings.md#a-function-called-once-isnt-inlined-past-a-size),
aardappel/goose#33).

### 2.2 Security headers

`plod::security_html()` and `plod::security_api()` return editable
`plod::SecurityHeaders` options. In worker setup, pass each scope's options to
`plod::prepare_security_headers(options)`, which validates them and writes the
field bytes once into a `plod::SecurityFields`. Keep that value for the worker's
life, and pass it to `cx.security_headers(cfg) { ... }` by reference.

| Option | HTML | API | Values |
|---|---|---|---|
| `nosniff` | `true` | `true` | Emits `X-Content-Type-Options: nosniff`; `false` omits it. |
| `frame_options` | `"DENY"` | `"DENY"` | `"DENY"`, `"SAMEORIGIN"`, or `""` to omit. |
| `xss_protection` | `true` | `false` | Emits `X-XSS-Protection: 0`; `false` omits it. It never enables the legacy XSS filter. |
| `referrer_policy` | `"strict-origin-when-cross-origin"` | `""` | The eight policies below, or `""` to omit. |
| `hsts` | `true` | `true` | Emits `Strict-Transport-Security`; `false` omits it. |
| `hsts_max_age` | `31536000` | `31536000` | Nonnegative seconds, including `0` to revoke the policy. |
| `hsts_subdomains` | `true` | `true` | Adds `includeSubDomains` to HSTS. |
| `hsts_preload` | `false` | `false` | Adds `preload` to HSTS. |
| `opener_policy` | `"same-origin"` | `""` | COOP: `"same-origin"`, `"same-origin-allow-popups"`, `"unsafe-none"`, or `""`. |
| `resource_policy` | `"same-origin"` | `""` | CORP: `"same-origin"`, `"same-site"`, `"cross-origin"`, or `""`. |
| `embedder_policy` | `""` | `""` | COEP: `"require-corp"`, `"credentialless"`, `"unsafe-none"`, or `""`. |
| `content_security_policy` | `""` | `"frame-ancestors 'none'"` | CSP policy string; empty omits it. |
| `report_only` | `false` | `false` | Writes CSP as `Content-Security-Policy-Report-Only` instead. |
| `permissions_policy` | `""` | `""` | `Permissions-Policy` string; empty omits it. |
| `cross_domain_policy` | `"none"` | `"none"` | `X-Permitted-Cross-Domain-Policies`; empty omits it. |
| `dns_prefetch_control` | `true` | `false` | Emits `X-DNS-Prefetch-Control: off`; `false` omits it. |
| `cache_control` | `""` | `"no-store"` | `Cache-Control` string; empty omits it. |
| `no_cache` | `false` | `false` | Replaces `cache_control` with `no-cache, no-store, max-age=0, must-revalidate`, and adds `Pragma: no-cache` and `Expires: 0`. |

The eight referrer policies are `no-referrer`, `no-referrer-when-downgrade`,
`origin`, `origin-when-cross-origin`, `same-origin`, `strict-origin`,
`strict-origin-when-cross-origin`, and `unsafe-url`. Invalid option values or
HTTP field values, including strings containing CR or LF, abort during preparation.

HSTS is an ordinary configured field: both presets emit it, with no TLS check
or proxy option. Set `hsts = false` to omit it. The API preset sends the
[OWASP REST baseline](https://cheatsheetseries.owasp.org/cheatsheets/REST_Security_Cheat_Sheet.html#security-headers)
plus `X-Permitted-Cross-Domain-Policies: none`. Document policies stay available
as options; the API preset omits them to save bytes on every answer. The HTML
preset leaves CSP, COEP, permissions, and caching to the application.

For routes that need another policy, prepare both policies at setup:

```rust
let options = plod::security_html();
var embedded_options = options;
embedded_options.frame_options = "";
embedded_options.content_security_policy = "frame-ancestors https://partner.example";
let site = plod::prepare_security_headers(options);
let embed = plod::prepare_security_headers(embedded_options);
```

Select one where the handler calls the middleware:

```rust
cx.security_headers(if starts_with(cx.req.target, "/embed") { embed } else { site }) {
    // Dispatch routes here.
};
```

Nesting `security_headers` isn't supported. The middleware restores the outer
common fields when its block returns.

Around `plod::routes` or inside a scope, route errors carry its fields too.
It preserves the selected policy for deferred replies, timeout errors, and
bodies read in pieces, as `cors` does. A call after the request runs its block
without reapplying fields. Body-gathering errors raised before the handler runs
have no scope policy, as in the CORS table above.

When there are no outer common fields, the middleware points `cx.out.common`
at the prepared bytes. `http::start` copies them once into the response. With
outer common fields, it first copies those fields and the policy into scratch.
It validates and formats no fields during a request. Deferred responses retain
fields through `keep_fields`, copying to scratch first only if needed. This adds
no bytes to the connection's request state.

### 2.3 JWT

`plod::jwt_bearer`, `plod::jwt_verify`, and `plod::jwt_sign` are in the module
`plod.jwt`, which `plod` doesn't import, so a program without it builds without
goose-hash. They sign and verify JSON Web Tokens (RFC 7519) with HS256 only. To use
them, declare goose-hash in the root file at the tag `jwt.goose` names, and import the
module:

```rust
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "github.com/kaitk/plod@<tag>";
import plod.jwt;

let KEYS = [plod::JwtKey { kid: "2026-10", secret: SECRET }];

fn me(cx) {
    cx.jwt_bearer(KEYS, plod::JwtCheck { issuer: "plod", audience: "api" }) { t =>
        guard !revoked(cx.app, t.jti) else { cx.invalid_token(); }
        cx.text(200, t.sub);
    };
}
```

| Call | Does |
|---|---|
| `cx.jwt_bearer(keys, check) { t => ... }` | `plod::bearer` with the token verified by `jwt_verify`: no token fails 401 `unauthenticated`, and a token it refuses fails 401 `invalid_token`. Goes inside `plod::routes`, as `bearer` does. |
| `cx.jwt_cookie(name, keys, check) { t => ... }` | `plod::cookie_auth` with the cookie verified by `jwt_verify`: no cookie fails 401 `unauthenticated`, and a token it refuses 401 `invalid_token`, both without `WWW-Authenticate`. |
| `plod::jwt_verify(token, keys, check) { t => ... }` | Runs the block with the token's claims, a `plod::Jwt`, and returns `plod::JwtError.None`; otherwise returns why not, without running the block. |
| `plod::jwt_sign(out, key, claims, ttl) { p => ... }` | Appends a token signed with `key`. The block appends the program's own claims to the payload `p`, with `json::format_key` and json's writer, separated by commas. `{ p => }` adds none. |

What `jwt_verify` checks, in order, and the `JwtError` each refusal returns:

| Check | Refused with |
|---|---|
| Three base64url parts without padding, whose last character's spare bits are zero, so a token has one spelling; a header and a payload that are JSON objects; and dates that are numbers of seconds from 1970 on | `Malformed` |
| The header has no `crit`: the extensions it names aren't supported | `Malformed` |
| No member name in the header or the payload is written with an escape, as `"exp"`, which would skip its check | `Malformed` |
| The header's `alg` is `HS256`. The verifier fixes the algorithm, so `none` and every other `alg` are refused | `Algorithm` |
| A key: the one whose `kid` is the header's. A token without `kid` takes the only key, and is refused when there are several. A key whose secret is empty, as from a variable that isn't set, is refused too | `KeyNotFound` |
| The MAC: HMAC-SHA-256 over the header and payload as sent, compared in constant time | `Signature` |
| `exp`: the time is before `exp` plus `check.leeway`, 60 seconds by default | `Expired` |
| `nbf`: the time plus the leeway is `nbf` or later | `NotYetValid` |
| `check.issuer`, when set, is `iss` | `Issuer` |
| `check.audience`, when set, is `aud`, or one of its strings | `Audience` |

`check.now`, when not 0, stands for the clock, for tests. `exp`, `nbf`, and `iat` are
optional, as RFC 7519 makes them: a token without `exp` never expires, so a program
that requires one checks `t.exp >= 0`. A date's fraction is dropped, except `nbf`'s,
which rounds up, so neither admits a token early or late. A claim that repeats counts
as its last one, `aud` included.

`plod::Jwt` holds the registered claims, `iss`, `sub`, `aud`, `jti`, `exp`, `nbf`, and
`iat`, as `""` or `-1` where a token has none. `aud` is the audience that matched, or
the token's `aud` when that's one string. `payload` is the payload's JSON, which the
program reads its own claims from with `json::reader`. The strings are slices of a
buffer that lasts as long as the block. Revoking a token is the program's check: look
up `t.jti` in the block and call `cx.invalid_token()`.

`jwt_sign` writes `{"alg":"HS256","typ":"JWT"}`, with the key's `kid` when it has one.
In the payload, `iat` is the clock where the claims have none, `nbf` is `iat`, `jti` is
16 random bytes in base64url, and `exp` is `iat + ttl` where the claims have none and
`ttl` is positive. An empty secret ends the program.

RFC 7518 §3.2 requires an HS256 secret of at least 32 bytes. Plod refuses only an empty
one, so check the length where the program reads its secret.

Not supported yet: RS256, PS256, and ES256, which need public-key signatures, and
JWKS, which publishes public keys. HS384 and HS512 need SHA-512, which goose-hash
doesn't have.

## 3. Extractors

Each extractor reads one part of the request, and fails the route with 400 when that
part is malformed ([Errors](#5-errors)), so it runs inside a route. A value that
has escapes to decode is decoded into `cx.scratch`, which lasts until the handler
returns. Otherwise the extractor returns the request's own bytes.

| Call | Gives | Fails with `detail` |
|---|---|---|
| `cx.param("name")` | the path parameter, decoded | |
| `cx.param_int("id")` | the path parameter as an `i64` | `id: integer` |
| `cx.query("q")` | the query parameter, decoded with `+` as a space, and whether it's there | |
| `cx.query_int("page")`, `cx.query_bool("all")` | an `i64` or a `bool` (`true`, `false`), and whether it's there | `page: integer`, `all: boolean` |
| `cx.form("name")` | the field of an `application/x-www-form-urlencoded` body, decoded with `+` as a space, and whether it's there | `name: encoding`; 415 `unsupported_media_type` for another media type |
| `cx.form_int("n")`, `cx.form_bool("on")` | an `i64` or a `bool` (`true`, `false`), and whether it's there | `n: integer`, `on: boolean` |
| `cx.part("name")` | the text of a part of a `multipart/form-data` body, as sent, and whether it's there | 415 `unsupported_media_type` for another media type or a missing or unusable boundary; `body: multipart` for a body that isn't multipart |
| `cx.part_int("n")`, `cx.part_bool("on")` | an `i64` or a `bool` (`true`, `false`), and whether it's there | `n: integer`, `on: boolean`, and `part`'s |
| `cx.file_part("pic")` | a part's bytes, its filename (`""` without one), its content type (`application/octet-stream` without one), and whether it's there | `part`'s |
| `cx.header("X-Request-Id")`, `cx.cookie("sid")` | the value, and whether it's there | |
| `cx.int_of(v, "name")`, `cx.bool_of(v, "name")` | `v` as an `i64` or a `bool` | `name: integer`, `name: boolean` |
| `cx.query_req("q")`, `cx.query_int_req("page")` | the value alone, of `query` or `query_int`, for a parameter the route can't do without | `q: required`, and the reader's |
| `cx.form_req("name")`, `cx.form_int_req("n")` | the value alone, of `form` or `form_int` | `name: required`, and the reader's |
| `cx.header_req("X-Request-Id")` | the value alone, of `header` | `X-Request-Id: required` |
| `cx.require("q", found)` | | `q: required` |
| `cx.take<T>()` | a `T`, by `T`'s `from_request` overload | its own |
| `cx.json_body(limit) { r, scratch => ... }` | the JSON body as the block's reader reads it, of at most `limit` bytes (1 MB by default) | 415 `unsupported_media_type` for another media type (checked before the size); 413 `payload_too_large`; 400 `invalid_body` |
| `plod::body(cx, limit)` | the body, whole, of at most `limit` bytes (1 MB by default); a larger one in pieces with `plod::body_in_pieces` ([later calls](#4-later-calls)) | 413 `payload_too_large`; 503 `unavailable` past the worker's gather budget; 500 `body_too_late` at a later call than the request's |

A query parameter, form field, or cookie that repeats gives its first value, and its
name is compared as sent, without decoding it.

The form extractors read the body with `plod::body`, which gathers it as described below.
They accept a Content-Type with parameters, such as
`application/x-www-form-urlencoded; charset=utf-8`. A route that accepts a form over
1 MB calls `plod::body(cx, limit)` before the first form extractor.

The multipart extractors read the whole body the same way and take the first part
with the name asked for through goose-http's `http::find_part`, whose rules decide
what is malformed. What they return are slices of the body, never copies. An upload
read as it arrives goes through goose-http's `http::each_part`
([goose-http's API](https://github.com/kaitk/goose-http/blob/main/docs/api.md)), a
piece at a time with `plod::body_in_pieces` ([tutorial](tutorial/14-bodies-in-pieces.md#a-multipart-form)).

A program that builds its own `http::Router` can still pass it explicitly to
`cx.param(r, name)`, `cx.param_int(r, name)`, and `cx.otherwise(r)`.

`plod::take<T>` reads any type with an overload declared in the `plod` namespace, as
`fn plod::from_request(cx, v: const app::Session?) -> app::Session`. `v` is always null,
and its type picks the overload. The generator writes one for each schema object, which
calls `plod::json_body` to read the JSON body: 415 unless the request says
`application/json`, 413 past the limit, and 400 `invalid_body` for a body the reader
refuses. `cx.json_body(limit)` takes an optional byte limit (1 MB by default) and checks
the media type before the size, so a wrong media type with an oversized body gets 415
rather than 413.

goose-http hands a body to the handler with its head when both fit its read buffer,
8 KB by default
([goose-http's request bodies](https://github.com/kaitk/goose-http/blob/main/docs/patterns.md#request-bodies)).
For a longer one, `plod::post`, `plod::put`, and `plod::patch` leave the route before
their block, without an answer; `plod::serve` gathers the body, and calls the handler
again with the body whole, so the block runs once. That is the body's length, not its
timing: a body that fits arrives whole however slowly it's sent, and a longer one
leaves the route even when it comes in one read. The code before the route,
middleware included, runs at both calls, with its side effects in `plod::once`
([Middleware](#2-middleware),
[decision](decision-history.md#a-post-put-or-patch-route-gathers-its-body-first)). Passing a
byte limit to `cx.post(pattern, limit)`, `put`, or `patch` enforces it while the body is
gathered: a `Content-Length` past `limit` is refused with 413 before the body is sent, a
chunked body once it passes `limit`, and a body that arrived with the head before the
block runs. That limit holds for the request, so `cx.take<T>()` and `plod::body(cx)`
inside the block inherit it without needing a separate `plod::body` call. Without a
limit on the route, `post`, `put`, and `patch` gather up to `Config.max_body`, and the
route's first `plod::body(cx, limit)` or `cx.json_body(limit)` (1 MB by default) checks
its limit once the body is whole, with 413 `payload_too_large`. A generated route with
`x-body-limit` calls `plod::json_body(cx, limit)` directly, checking 415 before 413
([generator](generator.md)). `http::Config`'s `max_body`, 1 MB by default, caps every
route, and goose-http refuses a longer body before any route runs, so a program with a
larger limit raises it too: to `api::MAX_BODY` with a schema.

`cx.route_before_body(method, pattern) { ... }` runs its block before the body
is read: the route for one that reads its body in pieces with `plod::body_in_pieces`,
which fails with 500 `body_already_read` inside `post`, `put`, or `patch`, or that
answers before its body, such as a 401, without gathering it. It is also the route for
any method the forms above don't name, such as OPTIONS or one of the program's own.
There `plod::body` gathers a body longer than the read buffer: at its first call, the
route leaves without an answer, and the handler's next call runs the block again with
the body whole. The code before a route's first `plod::body`, `plod::take` of a JSON
type, or form extractor therefore runs twice for such a body, and changes state only in
`plod::once`. A `Content-Length` over its limit
is refused with 413 before the body is sent, and a chunked body once it passes the
limit.

Each worker gathers bodies into goose-http's gather pool, memory it keeps for its life,
at the most it has held at once
([goose-http's parts](https://github.com/kaitk/goose-http/blob/main/docs/api.md#parts)).
A body takes a run of its head, which grows to 16 KB and doubles as the body fills it. The gather budget, 64 MB by
default, is the most the worker promises at once, so that the memory follows the
configuration rather than what clients send. A program sets it with goose-http's
`http::gather_budget`, in `main` before `plod::run`, for every worker:

```rust
http::gather_budget(16 * 1024 * 1024);
plod::run(cfg, worker);
```

A body is promised its head, and then its bytes as they arrive, at most twice what it
holds and never past the route's limit, so a client that sends slowly holds only what
it has sent. A head the budget can't hold gets 503 `unavailable` with
`Retry-After: 1`, in the program's error shape, before the body is sent and before
`100 Continue`, and the connection stays open; a piece it can't hold gets the same
partway, and the connection closes. A chunked body past its limit gets 413, and
HTTP/1.1 closes the connection, where HTTP/2 and HTTP/3 end only the stream. The pool can
grow past the budget by what its free spaces leave unused, since a budget of promises
can't see where the pool places a run. Bodies read with `plod::body_in_pieces` don't
count against the budget: a route that takes large bodies, or many at once, reads them
in pieces. The budget also holds the replies `plod::ask` waits for
([Lanes](#41-lanes)), and what the middleware keeps for an answer at a later call
([Middleware](#2-middleware)), which a budget too full to hold answers 503 at the
request: 500 `no_budget_after_send` once `plod::ask` has sent its job, which a retry would
send again, and a response already begun is cut.

```rust
cx.post("/projects") {
    let body = cx.take<api::ProjectCreate>();
    let page, has_page = cx.query_int("page");
    cx.json(201, create_project(cx, body, if has_page { page } else { 1 }));
};
```

`cx.state.profile.once() { load_profile(...) }` computes a value on its first call
in a request and returns it from then on. The slot is a `plod::Once<T>` field of the
request state, so each request starts with a fresh slot. Given the context rather than
a slot, `cx.once() { ... }` runs its block at the request's first call alone
([Middleware](#2-middleware)).

## 4. Later calls

A route that waits on another thread, reads its body in pieces, sends its response in
pieces, or takes an upgraded connection says what it waits on in `cx.state.use`, a
field of the program's `Use` enum, `None` for a route that waits on nothing: `plod::ask`
([Lanes](#41-lanes)) and the other calls put there the variant they're given.
A `resume` function passed to `plod::serve` needs a case for every variant of
`Use`, including `Use.None`, which marks a route that waits on nothing. Goose
checks this dispatch exhaustively, and a tag-dispatched call can't use a case's
default parameters, so Plod can't supply that case for the program. Write it
explicitly, conventionally as
`fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }`. A catch-all
`resume(u, cx)` isn't a default: it takes every variant before tag dispatch
([Goose findings](goose-findings.md#an-overload-that-takes-the-whole-enum-hides-its-case-functions-without-a-word)).
`plod::serve` then calls the handler again for each event of that exchange, and the
handler sends each later call to a `resume` case function per variant, inside
`plod::on_reply`:

```rust
http::exit_on_error(plod::serve(cfg, app, St { .. }, handle, resume));
```

That call is `plod::serve(cfg, app, fresh) { cx => ... }` with this block, which a
program that needs more around it writes itself:

```rust
{ cx =>
    if cx.resumed() { cx.on_reply() { resume(cx.state.use, cx); }; } else { handle(cx); }
}
```

`plod::serve_epoll` and `plod::serve_one` ([Testing](#6-testing)) take `handle` and
`resume` the same way. The forms with HTTPS and HTTP/3 take the block, or `handle`,
`resume`, and a mail function together ([Worker mail](#44-worker-mail)).

`cx.on_reply() { ... }` is `plod::route` for a later call. It fails the route
with a lane's refusal before its block runs, and leaves `cx.state.use` as the route set
it, so a `CLOSED` after an early answer reaches the variant that holds what to release.
goose-http starts the request state afresh for each request. `cx.kind` says which
event it is, and `cx.req` is empty. A variant carries the request data its route needs,
and the request state holds the route's progress.

| The route called | The case function gets `cx.kind` | Plod handles |
|---|---|---|
| `plod::ask` | `http::REPLY`, at the variant the ask named, with the answer in `cx.reply`; on an upgraded connection, also `http::BODY` per arrival during the wait, and `http::TIMEOUT` | a refusal; a value's pieces, collected for one `REPLY`; `TIMEOUT`: 504 `timeout`, except on an upgraded connection, whose route gets it. The reply comes to an address of the ask's own: a wake of the exchange's address during the ask doesn't end it, and the route's next `cx.pause` gets that wake at once. A reply that comes after the ask's `TIMEOUT` reaches nothing |
| `plod::body_in_pieces` | `http::BODY` per piece, in `cx.body`; then `http::END`; or `http::CLOSED` | the limit: 413, or with a response open, the response cut short (HTTP/2 and HTTP/3 keep the connection) |
| `plod::begin` | `http::MORE`; `http::CLOSED` | a `HEAD` request: no calls |
| `plod::pause`, before `plod::begin` | `http::TIMEOUT`; `http::WAKE` for an `http::wake` of its address | no timer free: 503 `unavailable` with `Retry-After: 1`, in the call |
| `plod::pause`, after `plod::begin` | `http::TIMEOUT`, the response still open; `http::WAKE` for an `http::wake` of its address; `http::CLOSED` if the client goes first | no timer free: the call fails with 503, which cuts the response short, then `CLOSED`. A stream that books its first pause with `plod::begin`'s `ms` gets the 503 before its head instead |
| `plod::own_waits`, then a wait of goose-http's, such as `http::wait_socket` | `http::WAKE` when the socket is ready or mail comes, with the mail's bytes in `cx.reply`; `http::REPLY` for a `plod::ask`'s reply; `http::TIMEOUT`; `http::CLOSED` if the client goes during a wait | nothing: the route answers each. A wait it begins with goose-http finds no timer free in the call, with `out.stream.waiting` false after it, and the route answers there; `plod::ask`, `plod::pause`, and `plod::after_pass` answer 503 for it |
| `plod::after_pass` | `http::WAKE` once the worker's pass of events has been handled; `http::TIMEOUT` if the wake couldn't be queued; `http::CLOSED` if the client goes first | no timer free: 503 `unavailable`, in the call, so the route calls it before it writes |
| `plod::file`, `plod::files` | `http::MORE`; `http::CLOSED`, both for `plod::send_file` | a range, as 206; 304, 416, and `HEAD`: no calls |
| `plod::upgrade` | `http::BODY` per arrival; `http::CLOSED`; `http::DRAINED` after `http::after_drain`; `http::REPLY` and `http::TIMEOUT` of a `plod::ask` | |
| `plod::ws_upgrade` | `http::BODY` per arrival and `http::CLOSED`, both for `plod::ws_read`; `http::DRAINED` after `http::after_drain` | pings, Closes, and frames the protocol forbids ([WebSocket](#43-websocket)) |
| `plod::relay`, at a reply's first piece | none | the reply's later pieces |

Every call uses the variant in `cx.state.use` at that call, and `plod::ask` puts the
variant it is given there, so an ask made at a body's `BODY` sends what follows to the
ask's resume, not to the variant the body was read with. An `END` that already follows
the piece in the same read, as on HTTP/1.1, and a whole body's `END`, which Plod gives
right after its one `BODY`, reach the ask's resume before the `REPLY`. A body the call
took with `http::take_input` keeps coming during the wait, its pieces and `END` going
to the ask's resume as well, but against the `REPLY` in either order: the reply can
arrive before the upload has ended. Otherwise the body's later pieces wait, as
goose-http holds a body while the exchange waits. Which of these comes depends on the
protocol and on whether the body came whole with its head. A resume that a
body's events can reach checks `cx.kind` before it answers, since `plod::answer` fails
with 500 `not_a_reply` at any event but `REPLY`, and remembers in the request state an
`END` its reply needs.

`http::CLOSED` means that the exchange ended before the route finished, and that the
case function releases what the state holds, such as a file. It comes once, to a route
that called `body_in_pieces`, `begin`, `file`, or `upgrade`, when the client goes, when a body
passes its limit, when the route answers or fails before a body's `END`, when it
fails with its response begun, or when Plod cuts a paused response short; and to a route
that called `own_waits`, when the client goes during a wait. Anything the case function writes is discarded. A route that answers at the
`END`, or calls `plod::end`, gets none, nor does one that only asked, or paused before a response.
A client that shuts its sending side (`SHUT_WR`) after a whole plain HTTP/1.x request
gets an answer written in the request's call, but not one the route defers with
`plod::ask` or `plod::pause`: goose-http takes the shutdown as the client gone, as
Node and nginx do by default, where Go's `net/http` answers, and the deferred answer
goes nowhere ([goose-http v0.8.11](https://github.com/kaitk/goose-http/blob/main/CHANGELOG.md#v0811-2026-12-20)).
A stream, as a Server-Sent Events response, ends in one of these ways: the client goes,
Plod cuts a pause with no timer free short, or the route fails, which cuts the response
short, and the route gets `CLOSED`; or the route calls `plod::end`, and gets nothing
more. What the stream holds in the worker state, such as its place in a list, is
released at its `CLOSED`, and before its own `plod::end`.

A failure after a response has begun can't be answered: its head has already been sent.
Plod cuts the response (`http::cut`): on HTTP/1.1 goose-http closes the connection with
a chunked or sized body unended, and on HTTP/2 and HTTP/3 it resets the stream, so the
client sees the response cut short. Two bodies still look whole: an HTTP/1.0 one, which
the close delimits, and a sized body already sent in full, `Content-Length: 0` included.
Plod cuts a paused response that finds no timer free the same way.

| Call | Does | Fails with |
|---|---|---|
| `cx.body_in_pieces(limit, u)` | With `u`, a variant of `Use`, in `cx.state.use`: the body in pieces as they arrive, up to `limit` bytes. A body that came whole with its head comes as one `BODY` and the `END`, and an empty one as the `END` alone. The code around it runs once. Called in a `plod::route_before_body` route, or outside `plod::routes`. | 413 `payload_too_large` for a `Content-Length` over `limit`, before the body is sent; a chunked body past it gets 413 and the connection closes, except on HTTP/2 and HTTP/3, or, with a response begun and open, has that response cut short, where HTTP/2 and HTTP/3 keep the connection. 500 `body_already_read` after `plod::body` or inside `plod::post`, `plod::put`, or `plod::patch`, and `plod::body` after it. 500 `body_too_late` at a later call than the request's. 500 `not_served` outside `plod::serve` and `serve_one`. |
| `cx.begin(status, content_type, length, u)` | With `u` in `cx.state.use`, begins a response sent in pieces: `Content-Type` unless `content_type` is empty, and a `Content-Length` of `length`, or chunked for -1. `MORE` comes each time the client has taken what was sent; one that neither sends nor ends closes the connection. If the response begins while a body is being read, the body's pieces still arrive, followed by `MORE`. Inside `plod::compressed`, a response of a type worth compressing is compressed ([Compression](#21-compression)). | |
| `cx.begin(status, content_type, length, u, ms)` | The same, paused for `ms` milliseconds once the head is written, as `cx.pause(ms)` would pause it, and returns the stream's address. It books the pause before writing the head, so a stream that finds no timer free gets 503 rather than begin and be cut. `TIMEOUT` comes after `ms`, `WAKE` sooner for an `http::wake` of the address. | 503 `unavailable` with `Retry-After: 1` with no timer free; 500 `already_waiting`; 500 `not_served` outside `plod::serve` and `serve_one` |
| `cx.pause(ms, u)` | With `u` in `cx.state.use`, pauses the route for `ms` milliseconds before a response has begun, as a long poll does: `TIMEOUT` comes after `ms` milliseconds, or `WAKE` sooner for an `http::wake` of the address it returns, as for `cx.pause(ms)`, and the case function answers or waits again. Needs `Config.mail_slots` and `max_waiting`: past `max_waiting`, or with no mail slots, goose-http has no timer for it, and the call fails. | 503 `unavailable` with `Retry-After: 1` with no timer free; 500 `already_waiting`; 500 `not_served` outside `plod::serve` and `serve_one` |
| `cx.pause(ms)` | Pauses the response `plod::begin` began, for events sent over time such as Server-Sent Events: `TIMEOUT` comes after `ms` milliseconds, and the case function sends the next piece and pauses again, or ends. What was sent still goes out meanwhile, and no `MORE` comes until the pause ends; a `TIMEOUT` call that neither pauses nor ends gets `MORE` next. Call it in the route, or at `MORE`, `TIMEOUT`, or `WAKE`. Returns the stream's address, the same at each pause, which `http::wake(to, 0)` from the same worker ends the pause at with `WAKE` ([Worker mail](#44-worker-mail)). A wake is a doorbell: it may come with nothing new. A wake while the exchange asks a lane doesn't end the ask, whose reply has an address of its own: this pause gets it at once, as `WAKE`. Needs `Config.mail_slots` and `max_waiting`: past `max_waiting`, goose-http has no timer for it, and the call fails with 503, which cuts the response short, so the client doesn't take it for whole; the route gets `CLOSED`. `cx.begin(status, content_type, length, u, ms)` books the first pause before the head, to answer 503 instead. | 503 `unavailable` with no timer free; 500 `not_sending` without a response begun and open; 500 `already_waiting` while a `plod::ask` is outstanding, whose wait it would replace; 500 `not_served` outside `plod::serve` and `serve_one` |
| `cx.own_waits(u)` | With `u` in `cx.state.use`, gives the route every event of the waits it begins itself with goose-http, as on a socket with `http::wait_socket`, or for mail with `http::later`, as a database pool does: the `WAKE`, the `TIMEOUT`, which Plod then doesn't answer, and the `CLOSED` of a client that goes during a wait, where the route gives back what it holds. It holds from the call to the end of the exchange, so a `plod::ask`'s `TIMEOUT` comes to the route too. Each wait needs `Config.mail_slots` and `max_waiting`, as `http::later`'s does: with no timer free, `cx.out.stream.waiting` is false after `http::later`, and the route answers in that call, as with `cx.unavailable()`. | 500 `not_served` outside `plod::serve` and `serve_one` |
| `cx.after_pass(u, ms)` | `cx.own_waits(u)`, then a wake of the exchange itself, which goose-http delivers once the worker has handled the rest of its pass of events: every route that called it in the pass has run before the first `WAKE`, which can commit what they all wrote, as group commit does ([`examples/group-commit/`](../examples/group-commit/main.goose)). Mail that comes mid-pass delivers the wakes asked so far early, which splits a group. `TIMEOUT` after `ms`, 1,000 by default, only if the wake couldn't be queued. `serve_one` gives the `WAKE` only from its wakes. Needs `Config.mail_slots` and `max_waiting`. Call it before the route writes anything, its own state included, as the note it adds to a group: with no timer free it fails, and a write before it stays, which the client's retry writes again. | 503 `unavailable` with `Retry-After: 1` with no timer free; 500 `already_waiting` while a `plod::ask` is outstanding; 500 `not_served` outside `plod::serve` and `serve_one` |
| `cx.send(data)` | `http::send`: the next piece, or raw bytes after an upgrade. | |
| `cx.end(trailers)` | `http::end`: ends the response, with trailers when chunked, or closes an upgraded connection. The route gets no more calls. | |
| `cx.file(path, body, u, content_type)` | With `u` in `cx.state.use`, `http::serve_file`'s answer, with `ETag`, `Last-Modified`, and `Accept-Ranges`, and a type by `path`'s extension when `content_type` is empty. `body`, an `http::FileBody` in the request state, holds what's left to send. | 404 `file_not_found`, 403 `forbidden`, 500 `file_unreadable` |
| `cx.files(dir, name, body, u)` | In a route, `plod::file`'s answer for the file in `dir` that the path parameter `name` names, decoded once. A name that is empty or ends in `/` serves that directory's `index.html`. A copy beside the file, `NAME.br`, `NAME.zst`, or `NAME.gz`, goes in its place when the request's `Accept-Encoding` takes it, with `Content-Encoding` and the original's type (`http::open_precompressed`); each answer has `Vary: Accept-Encoding`. | 404 `file_not_found` also for a `.` or `..` segment, a backslash, a colon, or NUL in the decoded name; 403 `forbidden`, 500 `file_unreadable` |
| `cx.cached_files(dir, name, budget, body, u)` | `plod::files`'s answer, with files of up to 128 KB over TLS, h2, and HTTP/3, and up to 64 KB over plain HTTP/1.1, kept in memory, at most `budget` bytes of them in each worker's cache, and sent whole in the request's turn, with no `MORE` (`http::serve_cached`). Each request stats the file it serves, and each copy it tries, and reads the file again when its size, modification time, or inode changed, so a replaced file's next answer carries its new bytes. Larger files, and those past the budget, come from the disk as `plod::files` reads them. The process holds one copy of each version of a file, which every worker that caches it shares. | as `plod::files` |
| `cx.send_file(body)` | For the case function: at `MORE`, the next piece of up to 64 KB, and the end after the last; at `CLOSED`, closes the file. | |
| `cx.upgrade(protocol, u)` | With `u` in `cx.state.use`, `http::upgrade`'s 101. The client's bytes then come as `BODY`, with no `END` and no limit, and `plod::send` writes bytes as they are. `http::upgrade_of(cx.req)` is what the request asks to switch to. An HTTP/2 stream can't switch: goose-http answers it 501, and the route gets no calls. | |

`plod::files` mounts a directory under a route that ends in `*name`, and its case
function is `plod::file`'s:

```rust
cx.get("/static/*name") { cx.files("/data/static", "name", cx.state.file, Use.File); };

fn resume(u: Use.File, cx) { cx.send_file(cx.state.file); }
```

It reads the parameter as the path has it, still encoded, since a second decoding would
turn `%252e` into `.`. The router answers a `.` or `..` segment, escaped or not, with 400
`bad_path` before any route runs. Only a name that is empty or ends in `/` gets the
directory's `index.html`: a directory requested without the `/`, such as
`/static/docs`, answers 404 `file_not_found`, since its page's relative links would
resolve against `/static/`. The type comes from goose-http's `http::content_type_of`, and an extension it
doesn't know gets `application/octet-stream`.

`plod::files` and `plod::cached_files` follow symbolic links, also out of `dir`, so
whoever can write in `dir` can publish any file the server can read. Don't mount a
directory that holds uploads or other people's files.

The file calls take no fields of the route's own. The route adds them around
the call with goose-http's `http::insert_field`: save `cx.out.buf.len` before
the call as the mark, and insert each field right after it, before the handler
returns or any later `cx.send_file`. The field goes at the end of the head,
before its blank line, and the body bytes already buffered move up; it works
for a head still open (200, 206) and one the call already ended (304, 416,
HEAD, a cached whole answer). It returns whether the field was written, so a
route checks it for a value derived from the request. A file-open failure
fails the route through `plod::fail`, so the statements after the call don't
run: fields an error answer needs belong in middleware, not here. The field
appends at the end of the head and doesn't replace an existing one, so don't
duplicate a field security middleware already adds.

```rust
let mark = cx.out.buf.len;
cx.file(path, cx.state.file, Use.Download);
http::insert_field(cx.out, mark, "X-Content-Type-Options", "nosniff");
http::insert_field(cx.out, mark, "Content-Disposition", "attachment; filename=\"plans.txt\"");
```

`http::Config`'s `max_body` caps `plod::body_in_pieces`'s limit as it caps `plod::body`'s. A
piece of about 16 KB at each `MORE` keeps within `Config.max_queued`
([goose-http's long responses](https://github.com/kaitk/goose-http/blob/main/docs/patterns.md#long-responses)).
A route that upgraded can ask a lane (`plod::ask`), at the request or at a `BODY`.
Every later call goes to the `resume` of the variant in `cx.state.use`, and
`plod::ask` puts the variant it names there, so while the route waits, that `resume`
gets the client's bytes as `BODY`, and `plod::send` can answer them. It then gets the
reply as `REPLY`, or `TIMEOUT` when the time limit passes, in place of a 504, which
can't follow the 101. Only the `REPLY` carries an answer, so this `resume` tells the
events apart by `cx.kind` before it calls `plod::answer`, which fails with 500
`not_a_reply` at any other. A `resume` that does nothing at `TIMEOUT` leaves the
connection open, no longer waiting. To get the bytes where they went before the wait, the program sets
`cx.state.use` back to the upgrade's variant at the `REPLY` and the `TIMEOUT`; nothing
restores it otherwise. `plod::end` during the wait ends it and closes the connection. A
`plod::ask` while the route waits already, as at a `BODY` during a wait, fails with 500
`already_waiting`, which closes the connection: an exchange has one wait, whose reply a
second job would share. A client can send at any time, so a route that asks at a `BODY`
checks `cx.is_waiting()` first.

```rust
fn resume(u: Use.Lookup, cx) {
    if cx.kind == http::REPLY {
        cx.send(cx.answer<Found>().text);   // the reply
        cx.state.use = Use.Echo;            // the bytes after go to the upgrade's again
    } else if cx.kind == http::BODY {
        cx.send(cx.body);                   // bytes during the wait
    } else if cx.kind == http::TIMEOUT {
        cx.send("timeout");
        cx.state.use = Use.Echo;
    }
}
```

A WebSocket is an upgrade with frames ([WebSocket](#43-websocket)). The tutorial builds an upload with `body_in_pieces`
([page 14](tutorial/14-bodies-in-pieces.md)), and an export and downloads with `begin`
and `file` ([page 15](tutorial/15-long-responses.md));
[`examples/upgrade`](../examples/upgrade/main.goose) echoes an upgraded connection.

### 4.1 Lanes

A lane is the threads that do one kind of slow work, each with a box of its own, built
on goose-http's `http::Lane`
([goose-http's lanes](https://github.com/kaitk/goose-http/blob/main/docs/api.md#lanes)).
Each lane takes a fixed-mode enum of its jobs, a variant per use case. The program
writes a `run` case function for each job, which the lane's thread calls. A route that
asks names its `resume` with a variant of the program's `Use`, which `cx.state.use`
holds while the route waits, and the worker calls that `resume` with the reply, which
carries the answer alone:

```rust
enum Reports { Totals { project: i64 } }
enum Use { None, Totals }
struct St { use: Use = Use.None }
struct App { reports: plod::Lane<Reports> }

cx.get("/projects/:id/totals") {
    cx.ask(cx.app.reports, Reports.Totals { project: cx.param_int("id") }, Use.Totals);
};

thread_fn reader(box: http::Box, jobs: plod::Jobs<Reports>) {
    var r = Reader { .. };
    plod::lane(box, jobs) { u, a => run(u, r, a); };
}

fn run(u: Reports.Totals, r: Reader&, a) {
    let t = totals(r, u.project);
    if t.entries == 0 { a.fail(404, "no_such_project"); }   // fails the route
    a.reply_value(t);
}

fn resume(u: Use.Totals, cx) { cx.json(200, cx.answer<Totals>()); }

let reports = plod::lane_open<Reports>(http::LaneConfig { threads: 2, .. }, reader);
defer plod::lane_stop(reports);
plod::run(cfg, App { reports: reports }, worker);
```

| Call | Does | Fails with |
|---|---|---|
| `http::LaneConfig { threads, slots, size }` | A lane's threads (1; at least 1, at most 64), and each box's `slots`, a power of two of at least 2 (64), of `size` bytes (256). | |
| `plod::lane_open<U>(cfg, W)` | Opens a `plod::Lane<U>` of jobs of the enum `U` through `http::lane_open`: spawns its threads, each the `thread_fn W(box: http::Box, jobs: plod::Jobs<U>)` with a box of its own, whose `size` holds the lane's largest job. `plod::lane_open<U>(cfg, a, W)` passes each `a` too: `thread_fn W(box: http::Box, jobs: plod::Jobs<U>, a: A)`. A `W` whose `jobs` names another enum than `U` doesn't compile. The `Lane` is flat, so it crosses `http::run` in worker state. | A box that fails to open ends the program. |
| `plod::lane(box, jobs) { u, a => ... }` | A lane thread's loop: the block gets each job, a `U` of `jobs`, a `plod::Jobs<U>`, and `a`, where its reply goes, in the order they came, until the lane is stopped and its box empty; then closes the box. A `return` in the block doesn't compile; `run` may return early. A job the block neither replies to nor fails refuses with 500 `no_reply`. | |
| `plod::lane_job(jobs, bytes) { u, a => ... }` | One job of `plod::lane`, from a message's bytes: for a thread that writes its own loop, as one doing timed work between jobs does, and for a test that reads the job a route sent, with a `plod::Jobs<U> { .. }` of its own. `plod::lane_of<U>(box)`, a lane of a box with no thread, and a `plod::Jobs<U>` literal passed here are for tests and hand-written loops: nothing checks their `U` against the lane's enum, as `plod::lane_open` checks a thread's. | |
| `plod::lane_stop(lane)` | `http::lane_stop`: stops every box of `lane` and waits for its threads, each of which takes what its box holds first. A full box can't refuse the stop. Written as `defer plod::lane_stop(lane);` right after the open, so that it runs when `main` returns, after the workers. | |
| `cx.ask(lane, job, u, ms, most)` | Sends `job`, a variant of the lane's enum, to the least busy thread of `lane`, the one whose box holds the fewest, or to the others in turn while each is full, and waits for the reply with `u`, the variant of `Use` whose `resume` gets it, in `cx.state.use` ([Later calls](#4-later-calls)), promised `most` bytes, 64 KB by default, of the worker's gather budget while it waits. A variant of another lane's enum doesn't compile. | 503 `unavailable` with `Retry-After: 1`, before the job is sent, when the gather budget can't promise `most`, every box is full, or the lane is stopped; 500 `job_too_long`, before the job is sent, when the job is longer than a slot of the lane's box, which no retry admits; 500 `already_waiting`. With no timer free, 503 `unavailable` too, before the job is sent |
| `cx.try_ask(lane, job, u, ms, most)` | `plod::ask`, except that a job it can't admit doesn't fail the route. Returns `http::SENT` once the job is sent, the route waiting as `plod::ask` leaves it, or else why not, with nothing sent or promised and `cx.state.use` as it was: `plod::NO_BUDGET` when the gather budget can't promise `most`, `http::FULL` when every box is full, `http::STALE` once the lane is stopped, `http::TOO_LONG` for a job longer than a slot, or `plod::NO_ROOM` with no timer free for the wait. | 500 `already_waiting` |
| `a.reply_value(v)` | On the lane: replies `v`, a flat value, in pieces of the worker's message size, each marked as a value's, which the worker collects whole before the `resume` runs. A piece that finds the worker's box full waits for room, a millisecond at a time, until the route's wait ends. Returns false once the route has gone. | The route: 502 `reply_too_large` past the `most` its `plod::ask` gave |
| `plod::reply(a, data)` | On the lane: replies `data`, in pieces of the worker's message size, for `plod::relay`, waiting for room as `plod::reply_value` does. Returns false once the route has gone. | |
| `a.fail(status, code)` | On the lane: refuses the job, which fails the route with `status` and `code` before its `resume` runs, waiting for room as `plod::reply_value` does. A domain's `check(e, x)` that calls `x.fail(...)` serves a route's `cx` and a lane's `a` alike. | |
| `a.try_reply(v)` | On the lane: `plod::reply_value` in one message, which never waits for room. Returns `http::SENT`, or why nothing was sent: `http::FULL` when the worker's box is full, `http::STALE` once the route has gone, or `http::TOO_LONG` when `v` doesn't fit one message. The job counts as answered either way, so a reply not sent leaves the route to its time limit, 504 `timeout`. | |
| `a.try_refuse(status, code)` | On the lane: `plod::fail` in one message, as `plod::try_reply` sends a reply, with its results; `code` is cut to fit. The `run` returns after it. | |
| `a.still_wanted()` | On the lane: whether the route still waits, for work worth skipping. A snapshot: the route can still go before the reply. | |
| `cx.answer<T>()` | In the `resume` the ask named: the value `plod::reply_value` replied, whole however many pieces it came in. | 500 `not_a_reply` at another event than `REPLY`; 502 `bad_reply` for a reply that isn't a `T`, as one `plod::reply` sent in pieces |
| `cx.relay(status, content_type)` | In the `resume` the ask named: answers with the bytes `plod::reply` replied, whole, or chunked as the pieces come. | 500 `not_a_reply` at another event than `REPLY` |

`plod::try_ask` refuses at admission and leaves what follows to the route: it answers
its own way, or pauses and asks again within a deadline it keeps in its variant. A
refusal promises nothing and leaves the route not waiting, so it can pause. Only a
refusal for load is worth a retry: `http::TOO_LONG` refuses the job itself, every time:

```rust
cx.get("/items/:id") {
    let job = Looks.Item { id: cx.param_int("id") };
    let sent = cx.try_ask(cx.app.items, job, Use.Item);
    guard sent != http::TOO_LONG else { cx.fail(500, "job_too_long"); }
    if sent != http::SENT {
        cx.pause(5, Use.Retry { job: job, until: clock_ns() + 250000000 });
    }
};

fn resume(u: Use.Retry, cx) {
    let sent = cx.try_ask(cx.app.items, u.job, Use.Item);
    if sent == http::SENT { return; }
    guard sent != http::TOO_LONG else { cx.fail(500, "job_too_long"); }
    guard clock_ns() < u.until else { cx.fail(503, "busy"); }
    cx.pause(5, u);
}
```

A server whose lanes every worker asks answers a refusal at once, without retrying, and
sizes its boxes from the asks each worker admits
([Sizing a lane's admissions and boxes](best-practices/lanes.md#67-sizing-a-lanes-admissions-and-boxes)).

`plod::try_reply` and `plod::try_refuse` are the lane's side of the same rule: a send to
a full box returns at once, and the lane decides. `plod::reply_value`, `plod::reply`,
and `plod::fail` wait for room instead, which suits most lanes: every lane that replies
to a worker shares its box, as do the pieces of a long reply, which the wait paces. A
lane that every worker asks uses `try_reply`, so that one worker whose box is full
doesn't hold up the jobs of all the others; the reply it drops ends as that route's
504:

```rust
fn run(u: Looks.Item, c: Cache&, a) {
    guard a.still_wanted() else { return; }
    let row, found = look_up(c, u.id);
    guard found else {
        a.try_refuse(404, "not_found");
        return;
    }
    if a.try_reply(row) == http::TOO_LONG { a.try_refuse(500, "reply_too_long"); }
}
```

`ms` defaults to 5000, as for every `plod::ask` and `plod::try_ask`. A reply longer than one message of
the worker's box, `http::Config.mail_size` bytes, 256 by default, comes in pieces. The
pieces of a `plod::reply_value` carry a tag bit of their own, `plod::REPLY_VALUE`, and
the worker collects them in a run of its gather pool, the memory it gathers bodies in,
up to the `most` bytes `plod::ask` promised the reply from the gather budget
([Extractors](#3-extractors)). The `resume` runs once, at the last piece, with the
whole value, so `plod::answer` reads it as it reads one message. `most` limits only a
reply in pieces: one that fits a single message is within `mail_size`, and isn't
checked against it. The wait's time limit restarts at each piece. A reply past `most`
fails the route with 502 `reply_too_large`, or cuts short a response already begun,
and leaves the ask's variant in `cx.state.use`, as a timeout does. A client that goes,
or a time limit that passes, before the last piece frees what was collected.
`plod::reply`'s pieces aren't collected: `plod::relay` sends each on as it comes, and
the worker holds what the client hasn't taken yet, with no limit but the reply's length
([A slow client](tutorial/13-limits.md#a-slow-client)). Raising `mail_size` to the
largest answer avoids pieces altogether, at the cost of every slot of every worker's
box.

A reply carries the answer alone, so `mail_size` is sized for answers, and a job of any
size the lane's box holds gets its reply in the same slots. A lane's enum is
fixed-mode, so every job of the lane is the size of its largest variant, which must fit
a slot of the lane's box (`http::LaneConfig.size`), or every ask of the lane fails with
500 `job_too_long`: adding a larger variant enlarges every job of the lane, and the
lane's slots must grow with it, but no worker's. What a `resume` needs from the request
goes in the variant the route asks with, which the request state holds until the
exchange ends: keep it to what the `resume` reads, an id rather than the text that was
written, since the request state of every connection is the size of `Use`'s largest
variant. A job passes through its
lane's box, and an answer through the worker's; both live in the process's memory and
aren't erased after they're read, so hash a password on the lane, for example, and
reply only what the `resume` needs.

Each `run` and `resume` takes one variant. An overload that takes a whole enum, untyped
(`fn run(u, r: Reader&, a)`) or typed (`fn resume(u: Reports, cx)`), is an exact match,
so it takes every call, and the variants' own cases never run, without a compiler
warning ([findings](goose-findings.md#an-overload-that-takes-the-whole-enum-hides-its-case-functions-without-a-word)).
`plod::lane` answers 500 `no_reply` for a catch-all `run` that doesn't reply; nothing
catches one that does, or a catch-all `resume`. Don't write either.

The best practices give each kind of slow work a lane, and grow one by threads
([Lanes of several threads](best-practices/lanes.md#66-lanes-of-several-threads)).

### 4.2 Server-Sent Events

`cx.sse_begin(u)` begins a 200 response through `plod::begin`, with `u` in
`cx.state.use`. It sets `Content-Type: text/event-stream`, `Cache-Control: no-cache`,
and `X-Accel-Buffering: no`. A HEAD request gets these fields and no body or later
calls. `cx.sse_begin(u, ms)` begins it paused for `ms` milliseconds, as
`cx.begin(status, content_type, length, u, ms)` does, so a stream with no timer free gets
503 before its head. Each helper below sends one complete frame through `plod::send`. A
field the browser would misread fails the route with 500 `bad_sse_field` without
writing, which cuts the stream short:

| Call | Sends |
|---|---|
| `cx.sse_event(event, data)` | A named event, with one `data:` line per line of `data`, then a blank line. An empty name uses the browser's default event type. A name containing CR or LF fails. |
| `cx.sse_event(event, data, id)` | The same, with an `id:` line first: the browser keeps the id, and sends the last one back as `Last-Event-ID` when it reconnects. An empty id, which would clear the browser's, or one containing CR, LF, or NUL, which the browser would ignore, fails. |
| `cx.sse_data(data)` | An unnamed data event. |
| `cx.sse_json(v, event)` | JSON from `v`'s `format` overload, as data in the named event. `event` defaults to `""`, and fails as for `sse_event`. |
| `cx.sse_json(v, event, id)` | The same, with an id, as `sse_event` writes it. |
| `cx.sse_comment(text)` | A comment for a heartbeat, with one `:` line per line of `text`. `text` defaults to `""`. Comments dispatch no event. |
| `cx.sse_retry(ms)` | The browser's reconnect delay in milliseconds. Zero is allowed; a negative delay fails. |

Data and comments split LF, CRLF, and bare CR, including empty and trailing lines.
Every line gets its prefix, so text containing newlines cannot inject another field.
JSON uses the same writer as `plod::json`: give the struct a JSON `format` overload,
hand-written, generated, or using `plod::format_fields` ([JSON writers](#11-json-from-a-structs-fields)).

Pause between frames with `cx.pause(ms)`, handle `http::TIMEOUT` in the
variant's resume function, and finish with `plod::end`. Check HEAD before pausing:

```rust
cx.sse_begin(Use.Events);
if cx.out.head { return; }
cx.sse_comment("alive");
cx.pause(15000);
```

At each timeout, send the next event or a heartbeat, and pause again at the `MORE` that
follows once the client has taken it: a stream that pauses again at once keeps writing
heartbeats to a client that has stopped reading, as an HTTP/2 stream whose window stays
shut, without bound. A stream that
another thread's writes wake, such as a database's writer's, gets a `WAKE` through the
worker's mail ([Worker mail](#44-worker-mail)). The existing
[later-call rules](#4-later-calls) apply, including timer capacity and `CLOSED` when
the client leaves. The helpers keep no stream state of their own and add no work to
requests that don't call them.

A timed `cx.sse_begin(u, ms)` also holds back the first `MORE`: no `MORE` comes until
its booked pause ends, even when the route sent a first page before returning. A
stream that begins a catch-up with more to send waits for that pause to end, at its
`TIMEOUT` or at a `WAKE`. To continue the catch-up at once, end the pause itself: send
the first page, call `http::wake(to, 0)` on the address the call returned, and send
the next page at the `WAKE` that follows:

```rust
let to = cx.sse_begin(Use.Events, 60000);
if cx.out.head { return; }
cx.sse_event("note", page);
http::wake(to, 0);
```

The wake can be dropped, as [Worker mail](#44-worker-mail) says, and the pause then
runs to its `TIMEOUT`.

At the `WAKE`, and at each `MORE` once the client has taken a page, send the next one
without pausing again: a call that sends without pausing gets `MORE` next, so a
catch-up sends its pages one after another and pauses only when it is caught up. With
the unpaused `cx.sse_begin(u)`, a catch-up starts through `MORE` with no first pause:
[`examples/worker-mail`](../examples/worker-mail/main.goose) sends its batches that
way and pauses only when caught up.

An id replays nothing by itself. The browser sends the last id it got as
`Last-Event-ID` when it reconnects, and the server reads that field at the request,
which a later call doesn't have, and sends what followed it from its own store. An id
that says where the event is in that store, as a row's number, serves best. The
arguments are the event's name, its data, then its id:

```rust
cx.sse_event("note", text, str(row));
```

A paused stream holds one of the worker's `Config.max_waiting` timers while it waits;
one catching up through `MORE` holds none. With no timer free, `cx.pause(ms)` fails with
503, which cuts a stream already begun; the browser reconnects after its retry delay,
which `cx.sse_retry(ms)` at the start sets, and the browser chooses without it.
`cx.sse_begin(u, ms)` books the first pause before the head, so such a stream gets the
503 whole instead. A browser's `EventSource` that gets a 503, or any status but 200,
fails for good, whatever `Retry-After` says. So a page that reads with `EventSource`
gets `cx.sse_begin(u)`, whose cut stream it reopens itself, or opens a new
`EventSource` after its `error` event, when `readyState` is `CLOSED`, waiting a few
seconds first, and longer each time. A reader built on `fetch` retries a 503 as any
other. A server that streams can also count its open streams in the worker state and
answer past its own bound with `cx.unavailable()`, 503 `unavailable` with
`Retry-After: 1`, before `plod::sse_begin`.

### 4.3 WebSocket

`plod::ws_upgrade` and `plod::ws_read` are in the module `plod.websocket`, which `plod`
doesn't import, so a program without it builds without goose-hash. To use them, declare
goose-hash in the root file at the tag goose-http's `websocket.goose` names, import the
module, and keep the connection's `http::WebSocket` in the request state:

```rust
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "github.com/kaitk/plod@<tag>";
import plod.websocket;

enum Use { None, Echo }

struct St { use: Use = Use.None, ws: http::WebSocket = http::WebSocket { .. } }

// in a route
cx.get("/ws") { cx.ws_upgrade(cx.state.ws, Use.Echo); };

fn resume(u: Use.Echo, cx) {
    cx.ws_read(cx.state.ws) { op, data => http::ws_send(cx.out, op, data); };
}
```

| Call | Does | Fails with |
|---|---|---|
| `cx.ws_upgrade(ws, u, protocol)` | With `u` in `cx.state.use`, answers a request to open a WebSocket with 101 and `Sec-WebSocket-Accept`, as `plod::upgrade` does, `ws.limit`, 64 KiB by default, is the longest message it takes: while `ws` holds part of a message, a fragment or a frame split across reads, it's promised that many and `http::WS_SLACK` bytes of the worker's gather pool, under the budget `http::gather_budget` sets, and a message the budget can't hold closes the connection with 1013. With `protocol`, the 101 names it in `Sec-WebSocket-Protocol`; `http::field_of(cx.req, "sec-websocket-protocol")` gives those the client offered. | 426 `upgrade_required`, with `Connection: Upgrade` and `Upgrade: websocket`, or with `Sec-WebSocket-Version: 13` for another version; 400 `bad_handshake` for a method other than `GET`, a malformed `Sec-WebSocket-Key`, or a `protocol` that isn't a valid field value (`http::is_field`); 501 `not_implemented` on an HTTP/2 stream |
| `cx.ws_read(ws) { op, data => ... }` | For the case function: at `BODY`, reads the frames `cx.body` completes and runs the block with each whole message, `op` `http::WS_TEXT` or `http::WS_BINARY`, a message in fragments joined; `data` lasts until the block returns. At `CLOSED`, gives back what `ws` holds. Other kinds, such as `TIMEOUT`, are the case function's. | |

A browser lets any page open a WebSocket to any server, and sends the server's cookies
with the request, subject to their `SameSite`. A route that authenticates by cookie must
therefore check the origin itself, or another site's page can open the connection as
the user. The origin rule for cookie-authenticated routes says why a WebSocket needs
its own check ([Middleware](#2-middleware)). List the origins, since `*` lets every
page in.

Send with goose-http's `http::ws_send(cx.out, op, data)`, at any later call, and close
with `http::ws_close(cx.out, ws, code, reason)`. A ping gets its pong and the client's
Close its Close without the block, and a frame the protocol forbids or a message past
`ws.limit` closes the connection with its close code
([goose-http's WebSocket](https://github.com/kaitk/goose-http/blob/main/docs/api.md#websocket)).
Once the connection closes, from either side, the case function gets `CLOSED`, where
`ws_read` gives the pool its bytes back, so pass `CLOSED` to it too. A route that waits
on a lane gets the frames in the `resume` its ask named, as for [`plod::upgrade`](#4-later-calls).
Its `TIMEOUT` comes to the case function too. With no timer free, `plod::ask` fails
with 503 in the call, which closes the connection, since no answer can follow the 101; a
route that would rather go on without the lane calls `plod::try_ask`, which returns
`plod::NO_ROOM`. A reply that comes after its ask's `TIMEOUT` reaches nothing.
A route that publishes to a client that may read slowly calls
`http::after_drain(cx.out)` after a batch, and sends the next one when the case function
gets `http::DRAINED`
([goose-http's broadcasts](https://github.com/kaitk/goose-http/blob/main/docs/patterns.md#broadcasts-to-upgraded-connections)).
[`examples/websocket`](../examples/websocket/main.goose) echoes each message.

### 4.4 Worker mail

Each worker has an address of its own, besides its requests'. A lane that every
worker's streams wait on, such as a database's writer, mails each worker once after a
write, and the worker wakes its own streams, rather than mail each stream: one message
per worker, where one per stream would fill the worker's box. Give `plod::serve` a
function for that mail after `handle` and `resume`. It gets the worker state, `app`,
which the worker set up in its `thread_fn` and its routes have as `cx.app`, and the
message's tag and bytes as the sender gave them. It wakes the streams that wait, and
forgets them: each stream adds its address again when it pauses again, so a burst of
writes wakes each stream once, and the list holds only streams that wait:

```rust
fn mail(app: App&, tag: i32, data: const u8[:]) {
    for to in app.waiting { http::wake(to, 0); }
    app.waiting.clear();
}

thread_fn worker(cfg: http::Config, setup: Setup) {
    var app = App { setup: setup };
    http::exit_on_error(plod::serve(cfg, app, St { .. }, handle, resume, mail));
}
```

`app.waiting` is a limited array, such as `http::MailAddress[..64]`: Goose refuses a
`mail`, or a route, that shrinks a growable array of `app`, which the loop's event may
still point into (spec §5.1).

| Call | Does |
|---|---|
| `plod::serve(cfg, app, fresh, handle, resume, mail)` | `plod::serve(cfg, app, fresh, handle, resume)`, and `mail(app, tag, data)` for each message to the worker's address. The call belongs to no request: it answers nothing, and `data` lasts until it returns. `plod::serve_epoll` has the same form, and `plod.tls` and `plod.h3` have it with their servers before `handle`. |
| `http::worker_address()` | The worker's address, from a route or `mail`, while its loop runs: a route hands it to the lane, as in a job. Before the loop, in the `thread_fn`, it is an address every send finds `STALE`. |
| `cx.pause(ms)`, `cx.pause(ms, u)` | Return the route's address, the same at each pause of the exchange, for the worker to keep in `app` ([Later calls](#4-later-calls)). |
| `http::wake(to, 0)` | From the worker that serves `to`, wakes that route with `http::WAKE` once the call that asked returns. `http::STALE` for a route that has ended or doesn't wait. A worker holds up to 512 of its own wakes not yet delivered outside its box; past them, a wake is a message in the box, and `http::FULL` when the box is full. |

A worker has an address only with `Config.mail_slots` and `max_waiting` set: both are 0
by default, and a send to a worker without them returns `http::STALE`. The forms of
`plod::serve` without `mail`, the block forms among them, drop the worker's mail, and
say so once on stderr.

The lane sends with `http::mail_send(worker, tag, data)`, which returns `http::FULL`
when the worker's box is full. Treat the message, and each wake, as a doorbell: each
stream reads what is new from the store at every `WAKE` and heartbeat `TIMEOUT`, from
its place, so a message the box refused is caught up at the next. A worker's address
exists only once its loop runs, so the worker's first stream gives the lane the
address, and only then reads the store: a write after that read mails the worker. Wake
with tag 0: a stream's case function doesn't see the tag, and Plod reads some of its
high bits as a reply's.

A stream ends at its client's going, when Plod cuts a pause with no timer free short, or at
its own failure, which cuts it short, and then gets `CLOSED`, where it takes its
address out of `app`; or at its own `plod::end`, which gives no `CLOSED`, so it takes
its address out before it ([Later calls](#4-later-calls)). Keep the address that
`cx.pause` returns in the request state for that, or read it from
`cx.out.stream.later`, which holds it for the whole exchange.

A stream can ask a lane after it has given out its address. A lane's reply comes to an
address of the ask's own, as `http::REPLY`, so a wake of the stream's address during
the ask doesn't end it: the route's next `cx.pause` gets that wake at once, as `WAKE`,
or at its `TIMEOUT` when the worker's box is full. Only Plod's pauses give it back: a
route under `plod::own_waits` that waits again with `http::later`, or calls
`plod::after_pass`, loses it, and catches up at its next wake or time limit. A reply
that comes after its ask's `TIMEOUT` reaches nothing, not the route's next wait, and a
`REPLY` with no `plod::ask` waiting for one, as a lane's message after its reply, is
dropped.

Take an address out of `app` when a send to it returns `http::STALE`: the stream
doesn't wait now. It has ended, as at its `CLOSED`, or it catches up through `MORE` and
gives the address again at its next pause, as the example's streams do. On `plod::serve_epoll`, a `WAKE`, `REPLY`, or `TIMEOUT` that comes while a file
handed to the loop (`plod::send_file`) waits for the socket can be lost, a known issue
of goose-http; `plod::serve` keeps it
([goose-http's known issues](https://github.com/kaitk/goose-http/blob/main/docs/known-issues.md)).

[`examples/worker-mail`](../examples/worker-mail/main.goose) keeps notes in a journal
on a lane that mails each worker after each note, and streams them with their ids,
from a reconnecting client's `Last-Event-ID`, a batch at a time
([goose-http's worker addresses](https://github.com/kaitk/goose-http/blob/main/docs/api.md#worker-addresses)).

### 4.5 Ended requests

For metrics and an access log, give `plod::serve` a function after `handle`, `resume`, and
`mail`. It is called once for each request that has ended, whichever call answered it:

```rust
fn ended(app: App&, st: const St&, e: const plod::Ended&) {
    write_stdout(str(e.method, " ", e.route, " ", e.status, " ", e.sent, " ", e.ns / 1000, "us\n"));
}

thread_fn worker(cfg: http::Config) {
    var app = App { .. };
    http::exit_on_error(plod::serve(cfg, app, St { .. }, handle, resume, mail, ended));
}
```

`plod::serve_epoll`, `plod.tls`, and `plod.h3` have the same form. `app` is the worker's
state, and `st` the request's, with what the route left there, such as the user's id. The
call answers nothing, and `e`'s slices last until it returns. It runs on the worker, so
slow work in it holds up the worker's other requests: hand that to a lane.

| `plod::Ended` | Is |
|---|---|
| `method` | The method, or `_OTHER` for one HTTP doesn't define, so that a client can't fill a metric with labels of its own |
| `route` | The pattern of the route that took the request, with its scopes', as `/v1/projects/:id`, or the schema's path for a generated router, as `/v1/projects/{id}`. Never the path that was asked. `""` when no route took it: a 404, a 405, or an answer from middleware before the routes |
| `scope` | The pattern of the innermost `plod::scope` or `plod::scope_param` that the request entered, with those around it, as `/api/organizations/:org`, and `""` outside every scope. It is there without a route too: for a 404 or a 405 in the scope, and for a 401, a 403, or a 429 from its middleware |
| `route_id` | `route`'s number on this worker, from 1, with gaps where a scope has one, and 0 for `""`: for counts by route in an array. Workers number their routes in the order they first match, so add up workers' counts by `route` and `method`, not by number |
| `status` | The answer's status, and 0 for a client that left before one began |
| `sent` | The answer's bytes, head included, before HTTP/2's or HTTP/3's framing and TLS |
| `ns` | Nanoseconds from the handler's first call to the answer's end, as the worker wrote it. The client may still be reading |
| `cut` | Whether the client got no whole answer: the route failed after it began one, or the connection closed first |
| `streamed` | Whether the answer stayed open after the call that began it, as Server-Sent Events, a WebSocket, or a file longer than one call sends. An answer written whole in one call isn't, even after a gathered body or a `plod::ask` |

- **Plod's answers count**, such as the 504 of a `plod::ask` whose time ran out, the 502 of
  a reply too large, and the 503 past the gather budget.
- **goose-http's answers in a route's place count too**, with their status and 0 bytes: 500
  for a request left unanswered, and 400, 408, or 413 for a body it refused.
- **`scope` places a request that no route took**: when `route` is `""`, count it by
  `scope`, so a 401 from the middleware of `/api/agent` is told from one of `/api/user`'s.
  Keep the two apart, as in a metric's `http.route`, which names a matched route alone. An
  operation of a generated router has the scope around its dispatch, if any.
- **A stream counts when it ends**, with all its time, and a WebSocket too, as 101. Leave
  what is `streamed` out of a histogram of latency.
- **A worker keeps each pattern it matches**, so take patterns from your code, never from
  the request, or its memory grows with each new one.
- **A request refused at its head isn't counted**, as one that is malformed or past
  `Config.max_head`: goose-http answers it before the handler is called, and tells nobody.

`plod::timed` measures one block instead, and adds `Server-Timing`
([Middleware](#2-middleware)).

## 5. Errors

By default, every error Plod answers is a JSON object whose member `error` is a
code in snake_case, with `detail` and `at` where the table names them; a program can write
another shape, as the end of this section shows:

```json
{"error":"project_not_found"}
```

A route that fails with 500 also writes one line to stderr, with the code and the
request's method and path, its query left out, or `at a later call` past the request's:
`plod: 500 job_too_long at POST /notes`.
Each worker writes at most 10 a second, the tenth saying so, so a fault every request
meets can't flood the log. The client gets the bare code. The path is logged as it is,
as `plod::timed` logs it, so a route that takes a secret, as a reset token, takes it in
the query or the body.

| Status | Code | From |
|---|---|---|
| any | the code given | `cx.fail(status, code)` in a route, or `a.fail(status, code)` on a lane |
| 400 | `invalid_body`, with `detail` and `at` | `cx.fail_body(r)`, for a body a JSON reader refused |
| 400 | `invalid_parameter`, with `detail` | the [extractors](#3-extractors), `plod::fail_param`, and the generated router: a parameter missing, malformed, or outside its schema, as `id: integer`, `q: required`, or `page: minimum` |
| 400 | `bad_path` | `plod::routes` and `plod::otherwise`: a path with a dot-segment or an escaped control byte |
| 400 | `bad_handshake` | `plod::ws_upgrade`: a method other than `GET`, a malformed `Sec-WebSocket-Key`, or a subprotocol that isn't a valid field value ([WebSocket](#43-websocket)) |
| 401 | `unauthenticated`, with `WWW-Authenticate: Bearer` | `plod::bearer`: no bearer token |
| 401 | `invalid_token`, with `WWW-Authenticate: Bearer error="invalid_token"` | `cx.invalid_token()` |
| 401 | `unauthenticated`, with `WWW-Authenticate: Basic realm="<realm>", charset="UTF-8"` | `plod::basic`: no Basic credentials |
| 401 | `invalid_credentials`, with the same challenge | `cx.invalid_credentials(realm)` |
| 401 | `unauthenticated` | `plod::api_key`, `plod::cookie_auth`, and `plod::jwt_cookie`: no key or cookie, or an empty one |
| 401 | `invalid_token` | `plod::jwt_cookie`: a token `jwt_verify` refuses |
| 403 | `forbidden`, with `detail` | `plod::require_role` and `plod::require_any_role`: a role the principal lacks, as `role: admin` |
| 403 | `origin_not_allowed` | `plod::cors`: an `Origin` it doesn't list |
| 404 | `not_found` | `plod::routes` and `plod::otherwise`: no route's path matched |
| 405 | `method_not_allowed`, with an `Allow` field | `plod::routes` and `plod::otherwise`: a route's path matched with another method |
| 403 | `forbidden` | `plod::file`: a file the program may not read |
| 404 | `file_not_found` | `plod::file`: no file, or a directory, at the path |
| 413 | `payload_too_large` | `plod::body`, `plod::body_in_pieces`, `plod::take` of a schema type, and the form extractors: a body over the limit |
| 415 | `unsupported_media_type` | `plod::take` of a schema type: a JSON body sent as another media type; the form extractors: a body that isn't `application/x-www-form-urlencoded`; the multipart extractors: a body that isn't `multipart/form-data` with a usable boundary; `plod::grpc_message`: a request that isn't a gRPC call |
| 426 | `upgrade_required`, with `Connection: Upgrade` and `Upgrade: websocket`, or `Sec-WebSocket-Version: 13` | `plod::ws_upgrade`: a request that doesn't ask for a WebSocket, or asks for another version |
| 500 | `already_waiting` | `plod::ask` or `cx.pause(ms, u)` while the route waits already, as at an upgraded connection's `BODY` during a wait; `cx.pause(ms)` or `cx.after_pass` while a `plod::ask` is outstanding |
| 500 | `bad_redirect` | `plod::redirect`: a status other than 301, 302, 303, 307, and 308, or a location that can't be a field's value, such as one with a line break ([Context and routes](#1-context-and-routes)) |
| 500 | `bad_sse_field` | `cx.sse_event`, `cx.sse_json`, and `cx.sse_retry`: an event name or id the browser would misread, or a negative delay ([Server-Sent Events](#42-server-sent-events)) |
| 500 | `body_already_read` | `plod::body_in_pieces` after `plod::body` or inside `plod::post`, `plod::put`, or `plod::patch`, or `plod::body` after `plod::body_in_pieces` |
| 500 | `body_too_late` | `plod::body`, `plod::body_in_pieces`, and the extractors that read the body, at a later call than the request's, as in a `resume` |
| 500 | `file_unreadable` | `plod::file`: a file that couldn't be opened for another reason |
| 500 | `job_too_long` | `plod::ask`: a job longer than a slot of the lane's box ([Lanes](#41-lanes)) |
| 500 | `no_budget_after_send` | `plod::cors` and `plod::timed` around a `plod::ask`: fields kept for a later answer past the worker's gather budget once the job is sent, which a retry would send again ([Middleware](#2-middleware)) |
| 500 | `no_reply` | `plod::lane`: a job whose `run` neither replied nor failed |
| 500 | `not_a_reply` | `plod::answer` and `plod::relay` at another event than `REPLY`, as an upgraded connection's `BODY` during a wait |
| 500 | `not_sending` | `plod::pause` without a response begun with `plod::begin` and still open |
| 500 | `not_served` | `plod::body_in_pieces` or `plod::pause` with a context that `plod::serve` or `serve_one` didn't make |
| 501 | `not_implemented` | `plod::routes` and `plod::otherwise`: a method HTTP doesn't define; `plod::ws_upgrade` on an HTTP/2 stream |
| 502 | `bad_reply` | `plod::answer`: a reply that isn't a value of the type read; `plod::on_reply`: a refusal that isn't one |
| 502 | `reply_too_large` | `plod::ask`: a reply of `plod::reply_value`, in pieces, past the `most` the ask gave ([Lanes](#41-lanes)) |
| 503 | `unavailable`, with `Retry-After: 1` | `plod::body`, `plod::take` of a schema type, and the form extractors: a body past the worker's gather budget ([Extractors](#3-extractors)); `plod::ask`: a reply past it, every box of the lane full, or the lane stopped ([Lanes](#41-lanes)); `plod::cors` and `plod::timed`: fields kept for a later answer past it; `plod::ask`, `cx.pause`, `cx.after_pass`, and `cx.begin` and `cx.sse_begin` with a pause: no timer free ([Later calls](#4-later-calls)); `cx.unavailable()`, a route's own refusal for load |

The generated router answers 404, 405, 501, and `bad_path` as `plod::otherwise` does,
through `plod::no_route`, `plod::no_method`, and `plod::not_found`. Each takes the status
from goose-http's `http::unrouted`.

When a generated reader refuses a body, the error names the field and the check that
failed, and gives the position in the body where the reader stopped, counted in bytes:

```json
{"error":"invalid_body","detail":"name: maxLength","at":31}
```

`detail` is one of the reader's messages: `<field>: required`, `<field>: <keyword>` for a
schema keyword such as `minLength`, `maximum`, or `enum`, `<field>: not UTF-8`, `unknown
member`, or a syntax error from `json`, such as `expected a string`.

The first answer wins: a route that answers and then fails keeps its answer.

A program that needs another shape, such as an API whose errors also carry the status,
writes every error's body itself with an overload for its request state's type. It
gets the status, the code, and the detail and `at` the table names (empty and -1 where
there are none); the status line and the fields stay Plod's:

```rust
fn plod::error_body(body: u8[>..]&, st: const app::St&, status: i32, code: const u8[:],
                    detail: const u8[:], at: i64) {
    body.append("{\"error\":");
    http::json_string(body, code);
    body.append(",\"status\":");
    format(body, status);
    body.push('}');
}
```

To use [RFC 9457 problem details](https://www.rfc-editor.org/rfc/rfc9457.html),
have that overload call `plod::problem_body`, and select the media type with
`plod::error_type` for the same state type:

```rust
fn plod::error_body(body: u8[>..]&, st: const app::St&, status: i32, code: const u8[:],
                    detail: const u8[:], at: i64) {
    plod::problem_body(body, status, code, detail, at);
}

fn plod::error_type(st: const app::St&) {
    "Content-Type: application/problem+json\r\nContent-Length: "
}
```

Both overloads resolve at compile time. They apply to every error in the table,
including `plod::fail` and errors answered at later calls. Programs without the
overloads keep the default body and `application/json`.
`error_type` returns the fields `http::finish` takes, ending in `Content-Length: `;
its default returns `http::JSON`. The status line, `Allow`, `WWW-Authenticate`, and
`Retry-After` stay the same.

| Input | Problem member |
|---|---|
| Constant | `type` is always `"about:blank"` |
| `status` | `status`, a number, and `title`, the reason phrase goose-http uses for that status; an unlisted status has an empty title |
| `detail` | `detail`, unchanged, when not empty |
| `at` | `at`, an extension member, when not negative; still a byte offset in the body |
| `code` | Accepted by the helper but not written |

For example, a reader's error becomes:

```json
{"type":"about:blank","title":"Bad Request","status":400,"detail":"name: maxLength","at":31}
```

The preset omits the optional `instance`: the hook has no request path, including
for delayed errors. A program that needs it can write its own `error_body` overload
using an instance it keeps in its request state.

## 6. Testing

| Call | Answers |
|---|---|
| `plod::serve_one(text) { cx => ... }` | The response's bytes to `text`, one request's bytes, answered through the block inside `plod::route`, as `plod::serve` answers it. Each call is a loop pass of its own, so `plod::cached_files` sees a file changed before it |
| `plod::serve_one(text, app) { cx => ... }` | The same, with the worker state by reference in `cx.app` |
| `plod::serve_one(text, app, fresh, cfg) { cx => ... }` | The same, with `fresh` as the request state and `cfg`'s limits; `cfg` is optional. The gather budget is the one `http::gather_budget` last set |
| `plod::serve_one(text, app, fresh, wakes, cfg) { cx => ... }` | The same, with `wakes`, a `plod::Wake` for each wait of a route that calls `plod::ask` or `plod::pause`, in order |
| `plod::serve_one(text, app, fresh, wakes, cfg, handle, resume)` | The same, for a program whose `plod::serve` takes `handle` and `resume`; `wakes` and `cfg` are optional |
| `plod::serve_one(text, app, fresh, cfg, handle, resume) { p => ... }` | The same, with the jobs the route sends: each time the route waits on `plod::ask`, the block offers `p`, its job, to each lane the test plays, with `lane.play_sent(p)`; `cfg` is optional |
| `lane.play_sent(p) { u, a => ... }` | In that block: takes the jobs from the box of `lane`, a `plod::lane_of<U>(box)`, runs the route's own through the block, as `lane.play` does, and gives the route its reply. The jobs of other requests are dropped without running. |
| `plod::request(method, target, fields, body)` | A request's bytes, for `serve_one`. `fields` is whole lines, each ending in `\r\n`, and a body gets its `Content-Length`; both are optional |
| `plod::response(bytes, head_request)` | With `import plod.response;`, which needs goose-http's `http.response`: what `serve_one` returned, read into a `plod::Response`: `status`, and `body`, its chunks joined. `head_request: true` reads the answer to a `HEAD`. Bytes that aren't one whole response, as when a failure cut it short, end the program; what follows a 101 is left out |
| `r.shown()` | `r`'s status and body in one string, for a golden file: `201 {"id":1}` |
| `r.header(name)` | The field `name` of `r`, a `plod::Response`, in any case, and whether it has it |
| `plod::Wake { data, tag, timeout, doorbell, no_room, sent }` | What a wait gets in place of the thread it asked: a reply of `data` with `tag`, as `plod::wake` gives them, as `http::REPLY` to a route that asks, or `http::WAKE` to one that pauses; with `timeout: true`, the end of the wait, which is a `plod::pause`'s time come; with `doorbell: true`, a wake of the exchange's own address, `http::WAKE` even during an ask, which goes on waiting; with `no_room: true`, no timer free for the route's next wait, which fails in its call (503 for `plod::ask`, `plod::pause`, and `plod::after_pass`, the response cut if begun). On an upgraded connection, `sent` comes first, as one `http::BODY` during the wait |
| `lane.play(job) { u, a => ... }` | Runs `job`, a variant of `lane`'s enum, through the block, as `plod::lane` runs it, with no thread or mail, and returns its reply, a `plod::Played`: an answer, a refusal for a `plod::fail`, its code whole, or 500 `no_reply` for neither. `plod::still_wanted` is true. The block is the lane's own, `run(u, state, a)`, to test a use case, or a stand-in that replies what a test needs. |
| `p.wake()` | The `Wake` that gives a route what `p`, a `plod::Played`, replied |
| `p.refusal()` | The status and code of the refusal `p` replied, or 0 and `""` for an answer |

A body that doesn't fit in `cfg.max_head` with its head comes in pieces of
`cfg.max_head` bytes: gathered as the server gathers it, within the gather budget,
so the block runs again once it's whole, or passed to a route that called `plod::body_in_pieces`. A body shorter than its
`Content-Length` is a client that hung up midway: its pieces come, then `http::CLOSED`
in place of `http::END`. A response begun with `plod::begin` or `plod::file` is taken to
its end, `http::MORE` at a time, as by a client that keeps up. On a connection the route
upgraded, the bytes of `text` after the request's head are the client's: they come as
one `http::BODY` once the route doesn't wait, and then the client closes. A request goose-http refuses gets its
refusal, and a block that writes no answer gets 500. An HTTP/1.1 request without `Host`
is given `Host: localhost`. A chunked body isn't decoded: give a test request a
`Content-Length`. The response has no `Date` or `Server` field
([tutorial](tutorial/09-testing.md)).

A route that calls `plod::ask` sends its job, or gets 503 for a full box. `serve_one`
then calls the handler again with the reply that `play_sent` or the wait's `Wake` gives,
as `plod::serve` calls it when the reply comes: as `http::REPLY`, in pieces of
`cfg.mail_size` bytes with the tags
`plod::reply` and `plod::reply_value` give them, a value's collected whole within
the `most` its `plod::ask` gave, a refusal, its code cut to one message as a lane cuts it, as
the route's failure, or as the timeout's 504, which an upgraded connection gets
as `http::TIMEOUT`. On an upgraded connection, the `Wake`'s `sent` comes first, as one
`http::BODY` during the wait. A piece that comes once the route
no longer waits is dropped. A wait with no `Wake` left ends the exchange: the answer is
what the route wrote, or 500 for nothing, and a route paused with its response open
gets `http::CLOSED`, as for a client that goes. A paused route gets each `Wake` with
`timeout: true` as its `http::TIMEOUT`, and any other as its `http::WAKE`. A `Wake` with
`no_room: true` gives no event: the route's next wait finds no timer free in its call,
and a wait that has room anyway, as one asked again at a `WAKE` with the timer it holds,
ends the wakes there.

`serve_one` calls the block of `play_sent`s only for a route that waits on `plod::ask`. A
`plod::pause`, or a wait that the route owns, ends as one with no `Wake` left. A route that
asks and answers in one call doesn't wait, so its job stays in the lane's box. A job that
no `play_sent` in the block takes ends the program with a message.

What these tests don't show ([tutorial](tutorial/16-testing.md)):

- The job runs at once, on the test's thread, and no time passes. Test a late reply, and
  bytes that come during a wait, with a `Wake` or over HTTP, and a client that goes while
  its job waits over HTTP.
- A played `plod::try_reply` takes a reply of any size, where a lane's returns
  `http::TOO_LONG` for one that doesn't fit a message.

## 7. Protocol Buffers

The module `plod.protobuf`, which `plod` doesn't import, reads and writes Protocol
Buffers' [binary wire format](https://protobuf.dev/programming-guides/encoding/). A
message's reader and writer are functions of the program's, one call per field, as a
JSON reader is with `json::each_member`. The reader hands each field's number to a
block, which reads the value with the call for the field's type into the program's own
struct and arrays:

```rust
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import plod from "github.com/kaitk/plod@<tag>";
import plod.protobuf;

// message Point { int32 x = 1; int32 y = 2; }
// message Path { string name = 1; repeated Point points = 2; repeated sint32 deltas = 3; }
struct Point { x: i32 = 0, y: i32 = 0 }

fn read_point(r: plod::PbReader&) -> Point {
    var p = Point { .. };
    plod::pb_message(r) { n =>
        match n {
            1 => { p.x = plod::pb_int32(r); },
            2 => { p.y = plod::pb_int32(r); },
            _ => {},
        }
    };
    return p;
}

// The name, with the points and deltas pushed. The caller makes the reader,
// pb_reader(body), and checks r.error after.
fn read_path(r: plod::PbReader&, points: Point[>..]&, deltas: i32[>..]&) -> const u8[:] {
    var name = plod::pb_none(r);
    plod::pb_fields(r) { n =>
        match n {
            1 => { name = plod::pb_string(r); },
            2 => { points.push(read_point(r)); },
            3 => plod::pb_packed(r) { deltas.push(plod::pb_sint32(r)); },
            _ => {},
        }
    };
    return name;
}

fn write_path(out: u8[>..]&, name: const u8[:], points: const Point[:], deltas: const i32[:]) {
    if name.len > 0 { plod::pb_put_string(out, 1, name); }
    for &p in points {
        plod::pb_put_message(out, 2) {
            if p.x != 0 { plod::pb_put_int32(out, 1, p.x); }
            if p.y != 0 { plod::pb_put_int32(out, 2, p.y); }
        };
    }
    plod::pb_put_packed_sint32(out, 3, deltas);
}
```

Reading:

| Call | Does |
|---|---|
| `plod::pb_reader(bytes)` | A `plod::PbReader` over a message's bytes |
| `plod::pb_fields(r) { n => ... }` | Runs the block for each field, in the order they come, with its field number, an `i32`. The block reads the value, or reads nothing and it's skipped: so is a field the block doesn't know |
| `plod::pb_message(r) { n => ... }` | The same, for the nested message that is the field's value |
| `plod::pb_packed(r) { ... }` | For a repeated scalar field: runs the block once for a value sent on its own, and once for each value of a packed run. The block reads one element |
| `plod::pb_int32`, `pb_int64`, `pb_uint32`, `pb_uint64`, `pb_sint32`, `pb_sint64`, `pb_bool`, `pb_enum` | A varint field's value; `sint` types are ZigZag-decoded, and `pb_enum` gives the number, an `i32` that the program maps to its own enum |
| `plod::pb_fixed32`, `pb_sfixed32`, `pb_float` | A 32-bit field's value |
| `plod::pb_fixed64`, `pb_sfixed64`, `pb_double` | A 64-bit field's value |
| `plod::pb_bytes`, `pb_string` | A length-delimited field's value, as a slice of the message's bytes; a string must be UTF-8 |
| `plod::pb_none(r)` | An empty slice, to start a variable that `pb_string` or `pb_bytes` assigns later: a variable keeps the root of the slice it's bound to first |
| `plod::pb_error_text(r)` | The error as text, `protobuf: <what> at byte <n>` |

Reading allocates nothing: values are returned, strings and bytes are slices of the
message's bytes, and nested and repeated fields go through blocks into the program's
storage. A singular field that comes twice is read twice, so the last value counts, as
protobuf has it. A message read into the same struct each time it comes is merged, as
protobuf merges it.

The first malformed value ends the reading: `r.error` names it and `r.error_at` holds
the byte where it is, every read after it returns zero or an empty slice, and every
loop ends. A program checks `r.error.len == 0` once at the end:

| `r.error` | For |
|---|---|
| `truncated varint` | A varint that runs past the end of its message |
| `varint too long` | A varint of more than 10 bytes, or more than 64 bits |
| `length past the end` | A length-delimited value, a nested message, or a packed run longer than what holds it |
| `truncated value` | A 32-bit or 64-bit value past the end of its message |
| `invalid wire type` | Wire type 3, 4, 6, or 7. Groups, 3 and 4, are refused: proto3 dropped them |
| `field number 0` | A tag with field number 0 |
| `field number too large` | A field number past 2^29 - 1 |
| `wrong wire type` | A value read with the call for another wire type, such as `pb_int32` on a string, or read twice |
| `string not UTF-8` | `pb_string` on bytes that aren't UTF-8 |
| `packed element not read` | A `pb_packed` block that read nothing |
| `nested too deeply` | A `pb_message` inside `plod::PB_MAX_DEPTH`, 100, messages already, protobuf's own default |

The depth bounds a reader for a recursive message, a `recursive fn` that calls
`pb_message` and itself in its block: without it, a body of nested headers alone would
run the thread out of native stack, which ends the process. `r.depth` is the messages
the cursor is inside, for a program that wants a lower limit.

Writing appends to a `u8[>..]`:

| Call | Appends |
|---|---|
| `plod::pb_put_int32(out, field, v)`, and the same for every scalar type, `pb_put_string`, and `pb_put_bytes` | The field, its tag, and its value |
| `plod::pb_put_message(out, field) { ... }` | A nested message: the block appends its fields, and their length goes in front of them |
| `plod::pb_put_packed_int32(out, field, values)`, and the same for every scalar type | A repeated scalar field as one packed run, or nothing for no values |

A writer writes what it's given. A proto3 field without `optional` leaves out its
default value, 0, `false`, or empty, so the message's writer checks it, as
`write_path` does. A field number is 1 to 2^29 - 1.

Not supported: groups, and reading a `.proto` file. A message's reader and writer
are written by hand, one line per field.

### 7.1 gRPC

The module `plod.grpc`, which `plod` doesn't import, serves gRPC's unary calls on
routes, by
[gRPC's protocol over HTTP/2](https://github.com/grpc/grpc/blob/master/doc/PROTOCOL-HTTP2.md).
The messages are bytes, which `plod.protobuf` reads and writes:

```rust
import plod.grpc;
import plod.protobuf;

cx.routes() { cx =>
    cx.post("/benchmark.BenchmarkService/GetSum") {
        var r = plod::pb_reader(cx.grpc_message(plod::body(cx)));
        ... // read the request
        guard r.error.len == 0 else {
            cx.grpc_status(plod::GRPC_INVALID_ARGUMENT, plod::pb_error_text(r));
            return;
        }
        cx.grpc_reply() { out => plod::pb_put_int32(out, 1, sum); };
    };
    cx.grpc_unimplemented();
};
```

| Call | Does |
|---|---|
| `cx.grpc_message(body[, limit])` | The request's one message, unframed. 415 `unsupported_media_type`, in the program's error shape, for a request that isn't a gRPC call; one without `TE: trailers` is served. A body that isn't one message gets `grpc-status` 13, and a [compressed message](#compressed-messages) 12 unless the program imports `plod.grpc_gzip`; both leave the route answered. `limit`, 1 MB by default, is for compressed messages |
| `cx.grpc_reply() { out => ... }` | Answers with the message the block appends to `out`, framed, and `grpc-status: 0` in the trailers |
| `cx.grpc_status(code[, message])` | Answers with `grpc-status` and `grpc-message`, percent-encoded, as Trailers-Only: a head and no body. A block writes fields of the route's own with `plod::field` |
| `cx.grpc_unimplemented()` | Last in `plod::routes`' block: answers a gRPC call no route took with `grpc-status` 12, `unknown method <path>`; any other request goes on to the 404 or 405 |
| `plod::is_grpc(req)` | Whether the request is a POST whose `Content-Type` is `application/grpc`, alone, with a suffix such as `+proto`, or with parameters |
| `plod::GRPC_OK` ... `plod::GRPC_UNAUTHENTICATED` | gRPC's status codes, 0 to 16 |

Not supported: streaming calls, compressed answers, and `grpc-timeout`: a call isn't
cut short at its deadline. A body past `plod::body`'s limit gets its 413.

#### Compressed messages

Some clients compress what they send, as the OpenTelemetry Collector does by default. The
module `plod.grpc_gzip` has `cx.grpc_message` decode gzip. It needs goose-compress, which
the root file declares, so a program without the module builds without that package:

```rust
import compress from "github.com/kaitk/goose-compress@v0.1.8";
import plod.grpc;
import plod.grpc_gzip;

let MAX = 4 * 1024 * 1024;
let m = cx.grpc_message(plod::body(cx, MAX), MAX);
```

A route that gives `plod::body` a limit gives `grpc_message` the same one, or compressed
messages stop at 1 MB. The message is decoded onto `cx.scratch`, which lasts until the
handler returns. What is refused leaves the route answered:

| `grpc-status` | For |
|---|---|
| 8 | A compressed message longer than `limit`, as it came or decoded |
| 12 | A compressed message in an encoding other than gzip, or that `grpc-encoding` doesn't name, with `grpc-accept-encoding: identity,gzip`; without the module, any compressed message, with `identity` |
| 13 | A message that isn't whole, undamaged gzip |
