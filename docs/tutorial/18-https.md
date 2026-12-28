# 18. HTTPS

A server on the internet usually sits behind a proxy that holds its certificate. With the
module `plod.https`, the program does that itself: it gets a certificate for each of its
names from Let's Encrypt, renews it, serves HTTP/1.1, HTTP/2, and HTTP/3 on port 443, and
sends port 80 there. Without names, the same program serves plain HTTP, so it also runs on a
laptop and behind a proxy.

## Describe the site

A root file that imports `plod.https` declares three more packages than before, at the
references Plod's `https.goose` names. Building it needs CMake and OpenSSL 3's headers
([goose-tls's setup](https://github.com/kaitk/goose-tls/blob/main/docs/development.md#openssl)).
From [`18-https`](18-https/main.goose):

```rust
import http from "github.com/kaitk/goose-http@ebaf7e5746b363c35f2c405aa1518a08b13b5cef";
import tls from "github.com/kaitk/goose-tls@bf2d6f471fd79b9391834226e51a39e3b308cf2d";
import acme from "github.com/kaitk/goose-acme@73a73f13ded0a5905517aec69e3aa44f321a0491";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "../../../";
import plod.https;
```

`main` fills a `plod::Site` from wherever the program keeps its settings, here the
environment. Plod reads no setting of its own there:

```rust
    let data = setting("SITE_DATA");
    let cert = setting("SITE_CERT");
    let key = setting("SITE_KEY");
    var site = plod::Site { data: data, cert: cert, key: key, .. };
    each_split(setting("SITE_NAMES"), ',') { if it.len > 0 { site.names.push(it); } };
```

`plod::run_site` then takes the place of `plod::run`. It returns nothing after a stop, or why
the site can't be served, such as a port that is taken:

```rust
    let problem = plod::run_site(cfg, site, worker);
    if problem.len > 0 {
        write_stderr(str(problem, "\n"));
        exit(1);
    }
```

Each worker gets a `plod::Serving` and gives it to `plod::serve`. The routes don't change:

```rust
thread_fn worker(cfg: http::Config, site: plod::Serving) {
    var app = plod::NoState { .. };
    http::exit_on_error(plod::serve(cfg, app, plod::NoState { .. }, site) { cx => handle(cx) });
}
```

## Run it

Without names, it's the plain server of the other pages:

```sh
goose build -o build/https docs/tutorial/18-https/main.goose
build/https 8080
curl -s localhost:8080/hello/goose              # hello, goose
```

On the server that `example.com` points to, with ports 80 and 443 reachable from the
internet:

```sh
SITE_NAMES=example.com,www.example.com build/https --check    # the site can start
SITE_NAMES=example.com,www.example.com build/https
```

**Running with names accepts the CA's terms of service**, which goose-acme logs when it makes
the account. For Let's Encrypt, that's its
[subscriber agreement](https://letsencrypt.org/repository/).

The server starts at once and logs its names and where it keeps the certificates. Until a
name's certificate is there, usually seconds later, a client for that name is refused. If the
CA can't be reached or refuses, the server runs on, logs why, and tries again.

`--check` prints what `plod::check_site` finds, a line for each problem, without opening a
port, asking the CA, or creating a file. Use it in a deployment before the old version stops.

## Before you deploy

- **Keep the data directory.** It holds the account key and the certificates, in
  `$XDG_DATA_HOME/plod` or `~/.local/share/plod` unless `Site.data` names another. A
  container must mount it as a volume. Without one, each start orders new certificates, and
  Let's Encrypt issues only five a week for the same name.
- **Let the program bind ports 80 and 443.** On Linux, only root can by default. Under
  systemd, set `AmbientCapabilities=CAP_NET_BIND_SERVICE`; for a binary, run
  `sudo setcap cap_net_bind_service=+ep build/https` after each build. A Docker container can
  bind them. macOS lets any user bind them on every address.
- **Open UDP 443 too**, for HTTP/3. In Docker:
  `-p 80:80 -p 443:443/tcp -p 443:443/udp -v plod-data:/data`, with the site's data in
  `/data`.
- **Check health by name.** A health check by address gets no certificate and no route. Send
  the name, as `curl --resolve example.com:443:127.0.0.1 https://example.com/health` does, or
  check only that port 443 accepts a connection.
- **Behind Cloudflare**, choose Full (strict) as the SSL/TLS mode. With Flexible, Cloudflare
  asks port 80, which redirects to HTTPS, and the browser is sent in a loop.

## Your own certificate

With a certificate and key in PEM files, the program asks no CA. The pair must cover every
name, and other users must not be able to read the key:

```sh
SITE_NAMES=example.com SITE_CERT=/etc/ssl/site.crt SITE_KEY=/etc/ssl/private/site.key build/https
```

The files are read again every ten seconds. A new pair is used from then on, without a restart
or a dropped connection, and a pair that doesn't fit is logged while the old one stays.

The [reference](../reference.md#14-a-site-with-https) has every field, what stops the start,
and the forms with an app and with routes that wait.

---

[Index](README.md) · Previous: [17. Embedded Linux](17-embedded-linux.md) · Next:
[Best practices](../best-practices/README.md)
