# Current design decisions

Use the [reference](reference.md) for public behavior and the
[architecture](architecture.md) for implementation details. Update each choice
in place when its reason changes. Keep superseded rationale in [history](decision-history.md).

## Framework and transport

Plod handles routes, middleware, extraction and responses in Goose. goose-http
owns sockets, protocol parsing and event loops. Fix a transport issue there so
other HTTP users get the same behavior.

Keep the common route close in cost to hand-written Goose. Let callers choose
middleware where they use it. A feature used by a few routes should avoid
adding state to every request.

## HTTPS

A program describes its site in a value, and `plod.https` serves it. Plod reads no
setting of its own from the environment, so each program keeps one place for them. The
module is apart from `plod`, so that other programs build without goose-acme, goose-tls and
OpenSSL, and `Cx` and the request path don't know of it.

Names choose HTTPS and their absence plain HTTP, so one program runs on a laptop and on a
server. HTTP/3 is on for a site, whose browsers gain from it, and off for other listeners,
since it costs more per request.

Each name gets a certificate of its own, so that one name's failure doesn't hold up
another's renewal. One thread owns them all, and every worker reads the same table at the
ClientHello. A name without a certificate is refused, since a self-signed one would teach
users to click through a warning.

A wrong setting stops the start with its reason, and a CA that fails doesn't: the
certificates on disk may still be good for weeks. The 421 for another host comes before
middleware, since a connection's certificate says nothing about the host a request names.
Port 80 redirects to the name as the site has it, never as the client wrote it.

## Request lifetime

Run middleware side effects once per request. A later event can resume the
handler, so running those effects on each call can double-count a request.
Use lanes for blocking jobs to keep the worker available to other connections.
See [waiting on a lane](architecture.md#waiting-on-a-lane).

## Generated code

Applications can use the framework without a schema. The optional
[generator](generator.md) turns supported OpenAPI constructs into Goose code.
Reject unsupported constructs with their JSON pointer so a schema constraint
cannot silently disappear.
