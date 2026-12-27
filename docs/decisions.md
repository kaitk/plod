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
