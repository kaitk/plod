# 049: HTTPS by default for a named site

Status: todo

A Plod program that names its site should serve it over HTTPS with nothing else to set up, as
Caddy does: it listens on 443 and 80, gets a certificate for each name from Let's Encrypt,
renews it while serving, and redirects plain HTTP. One binary then faces the internet without a
proxy in front.

The parts exist. [goose-acme](https://github.com/kaitk/goose-acme) `v0.0.7` orders and renews
certificates on a lane, and its module `acme.serve` hands them to a server's workers.
`plod.tls` serves with a certificate chooser. What's missing is the wiring: today a program
would write the plan, the lane, a second thread for port 80, the redirect and the shutdown
itself. Waddle, a reverse proxy on the same packages, did that wiring in its task 019. Use its
`waddle.goose` (`order`, `plain_worker`, `redirect`), `proxy/certs.goose` and
`test/test_acme.py` as the worked example.

## Design

The names and forms below are a proposal. Check them against what Goose allows before building
on them, and keep the difference from the `README.md` quick start this small:

```rust
import http from "github.com/kaitk/goose-http@v0.8.31";
import tls from "github.com/kaitk/goose-tls@v0.0.11";
import acme from "github.com/kaitk/goose-acme@v0.0.7";
import plod from "github.com/kaitk/plod@<tag>";
import plod.https;

thread_fn worker(cfg: http::Config, site: plod::Site) {
    let e = plod::serve(cfg, site) { cx => handle(cx) };
    http::report(e);
}

fn main() {
    plod::run_site(http::Config { port: 8080, .. }, ["example.com", "www.example.com"], worker);
}
```

- **With names,** the program serves HTTPS on 443 and redirects port 80. `Config.port` is
  unused.
- **With no names,** it serves plain HTTP on `Config.port`, with no lane and no OpenSSL work.
  This is for local development and for running behind a proxy. The same binary does both, so
  a program can read its names from its own configuration.
- **A module of its own,** `plod.https`, as `plod.tls` is. A program that doesn't import it
  builds without goose-acme, goose-tls and OpenSSL, and `Cx` and the request path don't change.
- **`plod.tls` stays** for a program with certificate files or a chooser of its own.

Each setting goes in the environment, since it belongs to the machine and not the program:

| Variable | Default | Why it can't be inferred |
|---|---|---|
| `PLOD_DATA` | `/var/lib/plod` | Where the account key and certificates are kept |
| `PLOD_ACME_DIRECTORY` | Let's Encrypt | Let's Encrypt's staging service, or Pebble in tests. `SSL_CERT_FILE`, which OpenSSL reads, trusts a private CA |
| `PLOD_HTTPS_PORT`, `PLOD_HTTP_PORT` | 443, 80 | Tests, and hosts where low ports can't be bound. They change only the bind: redirects name the public 443 |

There is no setting for a contact address, the challenge type or the CA's terms. Running the
program accepts the terms, which the docs say and goose-acme logs when it makes the account.

### Behavior

Match Waddle, so that the two behave alike:

- **Challenges:** HTTP-01 first, then TLS-ALPN-01, which goose-acme does by itself. HTTP-01
  passes a proxy that ends TLS, such as Cloudflare's.
- **One certificate a name,** so a `www` without DNS can't block the apex.
- **A name that isn't the site's,** no name, or one whose certificate isn't there yet is
  refused in the handshake.
- **Port 80** answers open challenge tokens, sends a known host to HTTPS with 308 and the same
  target, and gives an unknown host 421. It never runs a route.
- **A CA that fails** stops neither the start nor the certificates held. Retries back off and
  are logged.
- **A data directory that can't be written** stops the start. Otherwise each restart would order
  again until the CA's limits refuse.
- **Names no public CA issues for** stop the start with a message that offers plain HTTP: IP
  addresses, single labels such as `localhost`, `.local`, `.internal`, `.home.arpa`, `.test`
  and wildcards.

### To settle first

- **The forms of `plod::serve`.** `plod.tls` repeats each form, with `resume`, `mail` and
  `ended`, for a TLS server. A `plod::Site` should work with all of them without a third copy.
  If one worker can't serve both plain HTTP and TLS from a single call, say so and choose the
  smallest alternative.
- **`run_site` with a worker state.** `plod::run` also takes an `app`, such as a lane's address.
- **The port argument.** `plod::run` reads the port from the first argument. Decide what that
  means with names. Refusing it is the simplest.
- **Two programs on one machine** would share `/var/lib/plod`. Check whether goose-acme's cache
  allows that. Otherwise the docs must say to set `PLOD_DATA` for each.
- **Windows.** goose-acme can't make its cache private there. Plain HTTP must work, and names
  may be refused.

### Leave out

- Certificate files beside automatic ones, and reloading them. A program can do both today with
  `plod.tls` and `acme::choose`, so add a form only when one needs it.
- HTTP/3. A route can't wait on it yet.
- A CA of its own for `localhost`, on-demand certificates, wildcards and DNS-01.
- Proxying, static sites and a config file. Those are Waddle's.

### Traps

- goose-acme's lane orders nothing until as many threads as `Plan.workers` have joined. Port
  80's thread counts as one.
- goose-acme imports goose-http and goose-tls by tag, and a program holds one version of each.
  Moving Plod's pins past goose-acme's needs a goose-acme release first.
- Pebble's certificates lack fields that Python 3.13 checks by default. Clear
  `ssl.VERIFY_X509_STRICT` in a Python client.

## Acceptance criteria

- [ ] The quick start with names in place of a port gets a certificate for each name from Pebble
      by HTTP-01, and by TLS-ALPN-01 when port 80 can't be reached
- [ ] Certificates are renewed while it serves, without a dropped connection, and found again
      after a restart with the CA down
- [ ] The same program without names serves plain HTTP and opens neither 443 nor 80
- [ ] A route that waits on a lane works over it, on both loops
- [ ] Each behavior above has a test. The ones that need a CA run from a committed script that
      builds Pebble, as goose-acme's and Waddle's `scripts/pebble.sh` do, and skip without it
- [ ] A program that doesn't import the module builds without goose-acme and OpenSSL, as
      `test/tls/without_tls.goose` shows for `plod.tls`, and its cost per request is unchanged
- [ ] `README.md`, `docs/reference.md` and a tutorial page show it, with the data directory, the
      ports, running behind Cloudflare (Full (strict), since Flexible loops the redirect) and
      the CA's terms. `docs/decisions.md` records the choice
- [ ] A certificate from Let's Encrypt's staging service, for a public name. This needs a host
      that the name reaches, so it may come after the rest

## Done before

goose-acme is a package of its own because goose-tls can't depend on an HTTP client, and other
Goose servers can use it. Its hooks in goose-tls and goose-http are in place. A Plod server got
and renewed a certificate from Pebble through a chooser on 2026-10-22, by hand and not committed.
goose-acme's own tests cover its cache layout and file modes. For the earlier plan, see
`git show f89613b7:tasks/049-acme.md`.
