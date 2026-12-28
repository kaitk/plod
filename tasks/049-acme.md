# 049: HTTPS by default for a named site

Status: in-progress. Built, tested and released; the staging check remains.

A Plod program that names its site should serve it over HTTPS with nothing else to set up, as
Caddy does: it listens on 443 and 80, gets a certificate for each name from Let's Encrypt,
renews it while serving, and redirects plain HTTP. One binary then faces the internet without a
proxy in front.

The parts exist: [goose-acme](https://github.com/kaitk/goose-acme) `v0.0.7` orders and renews
certificates on a lane and hands them to a server's workers, and `plod.tls` serves with a
certificate chooser. The wiring between them is missing. The two applications built on Plod each
carry their own copy of part of it: reading certificate files again when they change, choosing
between TLS and plain HTTP in the worker, and a redirect listener. Move that into Plod.

Those two applications are the only users. Design it fresh, keep nothing for compatibility, and
move both to it as part of this task.

## Design

A site is a plain struct that the program fills from its own configuration. Plod reads no
settings of its own from the environment.

```rust
import plod.https;

thread_fn worker(cfg: http::Config, app: App, site: plod::Serving) {
    var a = app;
    http::exit_on_error(plod::serve(cfg, a, St { .. }, site, handle, resume, mail));
}

fn main() {
    http::exit_on_error(http::stop_on_signals());
    var site = plod::Site { .. };
    site.names.push("example.com");
    let problem = plod::run_site(http::Config { port: 8080, .. }, site, App { .. }, worker);
    if problem.len > 0 { write_stderr(str(problem, "\n")); exit(1); }
}
```

| The site has | The program serves |
|---|---|
| No names | Plain HTTP on `Config`'s address and port, for local development and behind a proxy |
| Names | HTTPS on 443, with a certificate for each name from Let's Encrypt, and port 80 |
| Names, and a certificate and key file | HTTPS on 443 with that pair, read again when it changes, and port 80. For an origin certificate from a CDN, or a private CA |

| Field | Default | Why it's there |
|---|---|---|
| `names` | None | The site |
| `data` | `$XDG_DATA_HOME/plod`, or `~/.local/share/plod` | Where the account key and certificates are kept, in `acme/`. Logged at the start; a container must mount it |
| `cert`, `key` | None | Files of the program's own |
| `https_port`, `http_port` | 443, 80 | Tests, and hosts where low ports can't be bound. They change only the bind: redirects name the public 443 |
| `directory` | Let's Encrypt | The staging service, or Pebble in tests |
| `ca` | The system's store | The PEM file that `directory`'s own certificate chains to, for a private CA or Pebble |

- **`plod::serve` with a site** has the forms of handlers alone, with `resume` and `mail`, and with
  `ended` too. It makes and frees the TLS server itself, and serves plain HTTP without names. The
  forms wrap `plod.tls`'s, which serve plain HTTP when the server has no context.
- **`run_site(cfg, site, worker)` and `run_site(cfg, site, app, worker)`** return why the site can't
  be served, or nothing after a stop. Other threads and lanes stay in the program's `main`.
- **`check_site(site) -> u8[>..]`** gives the problems with names and files, without opening a
  socket, asking a CA or creating a file, for a program's `--check`.

Nothing else is set: no contact address, challenge type or terms. Running the program accepts the
CA's terms, which the docs say and goose-acme logs when it makes the account.

It is a module of its own, `plod.https`. A program that doesn't import it builds without
goose-acme, goose-tls and OpenSSL, and neither `Cx` nor its request path changes.

### Behavior

- **Protocols:** HTTP/1.1, HTTP/2 and HTTP/3, all on by default. 443 is opened on UDP too, and
  answers over TCP carry `Alt-Svc`. Where goose-http has no HTTP/3, as on Windows, neither is done.
- **Certificates:** one thread owns them, from files or a CA, and publishes them in one table that
  every worker reads at the ClientHello, over TCP and QUIC.
- **Challenges:** HTTP-01, then TLS-ALPN-01, which goose-acme does by itself.
- **One certificate a name,** so a `www` without DNS can't block the apex.
- **Names** are lowercased, lose a final dot and are deduplicated once, before anything uses them.
- **A name without a certificate,** because it isn't the site's or isn't issued yet, is refused in
  the handshake with `unrecognized_name`, and so is a client that sends no name.
- **A request on 443 for a host that isn't one of the names** gets 421 before any route. A wildcard
  certificate from a file lets a browser reuse a connection for another name (RFC 9113 §9.1.1).
- **Port 80** has a thread of its own. It answers open challenge tokens, sends a known host to
  `https://<name>` with 308 and the same path and query, and gives an unknown host 421. It never
  runs a route.
- **`Config.address`** is honored, so a name never exposes a program bound to loopback. Empty means
  IPv6 and IPv4, or IPv4 where IPv6 is off.
- **Listeners** are opened in `main`, before any worker starts, and handed over, so a failure names
  the port and comes back from `run_site`. Check first that each port binds without
  `SO_REUSEPORT`, which would let a second copy of the program share it.
- **A CA that fails** stops neither the start nor the certificates held. Retries back off and
  are logged.
- **What stops the start:** a data directory that can't be found or written, files without names,
  one file of a pair, a pair that doesn't load, that doesn't cover every name or whose key others
  can read, a port that can't be bound, a `Config` with `tls`, `h2c`, `h3`, `listeners` or a Unix
  address beside names, and names no public CA issues for without files (IP addresses, single
  labels, `.local`, `.internal`, `.home.arpa`, `.test`). Another `directory` allows any DNS name.
- **A replaced pair** that doesn't load or cover the names is logged once, if the next check still
  finds it bad, and the one in use stays.
- **Stopping** waits a bounded time for the certificate thread, then leaves it to the process's end.

### Build order

1. **goose-tls:** a locked table from name to context, with a slot for a challenge beside the
   certificate's. Its C shim holds it, since Goose's globals are a thread's own. A reader takes a
   reference under the lock, and nothing does I/O or a handshake under it. Also refusing a
   connection paused at its ClientHello, and `OPENSSL_INIT_NO_ATEXIT` before anything else.
2. **goose-http:** listeners opened before the workers; `tls_hello` returns whether to go on, and
   false refuses; a stop that comes before a loop starts still stops it; and a connection that chose
   `acme-tls/1` ends after its handshake.
3. **goose-http, HTTP/3:** `later` and everything built on it, so lanes, pauses and streams work, and
   the chooser called at the ClientHello. This is the largest part.
4. **goose-acme:** publish to the table in place of mail, seats and joins, answer HTTP-01 on port
   80's thread alone, a limit on each order's time, and `stop(service, ms)`.
5. **Plod:** `plod.https`, the tests, then the docs.
6. **Both applications:** their settings, `--check`, health checks and deployment included.
7. **Releases** in that order, then the applications' pins.

Branches pin each other by commit until then.

### Leave out

- Several sites in one program, and files for some names with a CA for others.
- A CA of its own for `localhost`, on-demand certificates, wildcards from a CA and DNS-01.
- Renewal before its time when a CA asks for it (ARI), as after a revocation.
- Proxying, static sites and a config file.

### Measured before starting

With goose-acme `v0.0.7`, goose-http `v0.8.31` and goose-tls `v0.0.11`, on macOS (2026-12-27):

- A client that sends neither a name nor ALPN completes the handshake on goose-acme's placeholder
  certificate, and its request reaches the routes.
- `acme::stop` took 8.5 seconds with a CA that accepted and never answered, against a grace of 1.
- A program that returned from `main` while a thread made keys and contexts in a loop crashed in
  26 of 30 runs, in `OPENSSL_cleanup`. With `OPENSSL_INIT_NO_ATEXIT` set first, in none of 30.
- goose-http's loops compare `http::stops()` with its value at their own start, so an earlier stop
  is missed. One application repeats its stop from a thread to get around it, which can go.

### Traps

- Only a program's root file declares packages, so one that imports `plod.https` declares goose-tls,
  goose-acme and goose-hash too.
- An application behind a proxy has an `https` address and no site: never infer one from the other.
- Both applications default to a loopback address. With names, they pass one only if it was set.
- One application redirects every host to its configured origin, a port included. That becomes the
  name asked for, on 443, and its setting for the redirect's listener goes away.
- goose-acme imports goose-http and goose-tls by tag, and a program holds one version of each.
- A server that has only certificates from a CA refuses a client that sends no name, so a health
  check by address needs the name, in SNI and `Host`, or only a connection.
- Pebble's certificates lack fields that Python 3.13 checks by default. Clear
  `ssl.VERIFY_X509_STRICT` in a Python client.

## Results

Checked 2026-12-28, with goose-tls, goose-http and goose-acme pinned by commit, and the tests
again with the releases: goose-tls `v0.0.12`, goose-http `v0.9.0`, goose-acme `v0.0.8` and Plod
`v0.7.0`.

- **Tests:** `scripts/test.sh` and `scripts/pebble.sh` pass on macOS arm64. goose-http's tests pass
  there and on Linux arm64, with aioquic as the HTTP/3 client on both loops. Both applications'
  suites pass on macOS.
- **Cost:** a program without the module takes as many instructions a request as before, within
  0.1%, and as many cycles, within 1%: `bench/routes/hand60.goose` over HTTP/1.1 on an M1 Pro, about
  10,800 and 3,180.
- **HTTP/3's security review** found a remote crash, resets and lost frames handled wrongly, and
  memory outside the budget. Each is fixed in goose-http with a test. In a 64 MB container, clients
  that open connections and take nothing leave a worker under 50 MB.
- **Not run:** Windows, x86-64, a browser against HTTP/3, a public host on ports 80 and 443, and
  Cloudflare in front.

## Acceptance criteria

- [x] A program that names its site gets a certificate for each name from Pebble by HTTP-01, and
      by TLS-ALPN-01 when port 80 can't be reached
- [x] Certificates are renewed while it serves, without a dropped connection, and found again
      after a restart with the CA down
- [x] A certificate file pair is served, and a replaced one without a restart
- [x] The same routes, waiting ones included, answer over HTTP/1.1, HTTP/2 and HTTP/3, and a site with
      two names serves each its own certificate over TCP and QUIC
- [x] A stop during an order, or before the workers start, ends the program in time and without a crash
- [x] The same program without names serves plain HTTP and opens neither 443 nor 80
- [x] Each behavior above has a test. Those that need a CA run from a committed script that builds
      Pebble, as goose-acme's `scripts/pebble.sh` does, and skip without it
- [x] A program that doesn't import the module builds without goose-acme and OpenSSL, and its cost
      per request is unchanged
- [x] `README.md`, `docs/reference.md` and a tutorial page show it, with the data directory, the
      ports, Cloudflare (Full (strict), since Flexible loops the redirect) and the CA's terms.
      `docs/decisions.md` records the choice
- [x] Both applications use it, with their own certificate and redirect code removed
- [x] goose-tls, goose-http, goose-acme and Plod are released in that order, and every pin by
      commit is a release tag
- [ ] A certificate from Let's Encrypt's staging service, for a public name. This needs a host that
      the name reaches, so it may come after the rest

The earlier plan, for building goose-acme itself, is in `git show f89613b7:tasks/049-acme.md`.
