# 049: HTTPS by default for a named site

Status: todo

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
environment variables. The names below are a proposal: check them against what Goose allows.

```rust
import plod.https;

thread_fn worker(cfg: http::Config, site: plod::Site) {
    http::exit_on_error(plod::serve(cfg, site) { cx => handle(cx) });
}

fn main() {
    var site = plod::Site { .. };
    site.names.push("example.com");
    site.data.append("/var/lib/example");
    plod::run_site(http::Config { port: 8080, .. }, site, worker);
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
| `data` | None, needed for certificates from a CA | Where the account key and certificates are kept. The program has a data directory already |
| `cert`, `key` | None | Files of the program's own |
| `https_port`, `http_port` | 443, 80 | Tests, and hosts where low ports can't be bound. They change only the bind: redirects name the public 443 |
| `directory` | Let's Encrypt | The staging service, or Pebble in tests |

Nothing else is set: no contact address, challenge type or terms. Running the program accepts the
CA's terms, which the docs say and goose-acme logs when it makes the account.

It is a module of its own, `plod.https`. A program that doesn't import it builds without
goose-acme, goose-tls and OpenSSL, and neither `Cx` nor the request path changes. `plod.tls` stays
beneath it, for a chooser of the program's own.

### Behavior

- **Challenges:** HTTP-01, then TLS-ALPN-01, which goose-acme does by itself.
- **One certificate a name,** so a `www` without DNS can't block the apex.
- **A name without a certificate,** because it isn't the site's or isn't issued yet, is refused in
  the handshake. With files, every client gets the one pair.
- **Port 80** answers open challenge tokens, sends a known host to HTTPS with 308 and the same
  target, and gives an unknown host 421. It never runs a route.
- **A CA that fails** stops neither the start nor the certificates held. Retries back off and
  are logged.
- **What stops the start,** with a message the program can print: a data directory that can't be
  written, a pair that doesn't load, and names no public CA issues for without files (IP
  addresses, single labels, `.local`, `.internal`, `.home.arpa`, `.test`). A program's own check of
  its configuration needs the last two without starting to serve.
- **A replaced pair** that doesn't load is logged once, and the one in use stays.

### To settle first

- **The forms of `plod::serve`.** One application passes `handle, resume, mail` and the other also
  `ended`. The worker should make one call for plain HTTP and TLS alike. If Goose can't express
  that without a third copy of every form, choose the smallest alternative.
- **How `run_site` takes the program's `app`,** and work the program starts beside its workers,
  such as a metrics listener. One application calls `http::run` itself for this.
- **Which thread runs port 80,** and how it stops with the rest within `Config.grace_ms`.

### Leave out

- Several sites in one program, and files for some names with a CA for others.
- HTTP/3, on which a route can't wait yet.
- A CA of its own for `localhost`, on-demand certificates, wildcards and DNS-01.
- Proxying, static sites and a config file.

### Traps

- goose-acme's lane orders nothing until as many threads as `Plan.workers` have joined, and port
  80's thread counts as one.
- goose-acme imports goose-http and goose-tls by tag, and a program holds one version of each.
  Moving Plod's pins past goose-acme's needs a goose-acme release first.
- A server that has only certificates from a CA refuses a client that sends no name, so a health
  check by address needs plain HTTP, the name, or only a connection.
- Pebble's certificates lack fields that Python 3.13 checks by default. Clear
  `ssl.VERIFY_X509_STRICT` in a Python client.

## Acceptance criteria

- [ ] A program that names its site gets a certificate for each name from Pebble by HTTP-01, and
      by TLS-ALPN-01 when port 80 can't be reached
- [ ] Certificates are renewed while it serves, without a dropped connection, and found again
      after a restart with the CA down
- [ ] A certificate file pair is served, and a replaced one without a restart
- [ ] The same program without names serves plain HTTP and opens neither 443 nor 80
- [ ] Each behavior above has a test. Those that need a CA run from a committed script that builds
      Pebble, as goose-acme's `scripts/pebble.sh` does, and skip without it
- [ ] A program that doesn't import the module builds without goose-acme and OpenSSL, and its cost
      per request is unchanged
- [ ] `README.md`, `docs/reference.md` and a tutorial page show it, with the data directory, the
      ports, Cloudflare (Full (strict), since Flexible loops the redirect) and the CA's terms.
      `docs/decisions.md` records the choice
- [ ] Both applications use it, with their own certificate and redirect code removed
- [ ] A certificate from Let's Encrypt's staging service, for a public name. This needs a host that
      the name reaches, so it may come after the rest

The earlier plan, for building goose-acme itself, is in `git show f89613b7:tasks/049-acme.md`.
