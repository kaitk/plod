# 07: Access log options

Status: todo. Writes through subtask 14's logger once it exists.

`rest::timed` writes one fixed line to standard error. Aegon's
[access log](https://udaykhare09.github.io/Aegon/guide/access-log) (read 2026-10-20)
has:

- Formats: a combined line, Common Log Format, JSON lines, or the program's own
  formatter
- A level per status class: 2xx and 3xx, 4xx, and 5xx
- A slow threshold that tags the line and raises its level
- Fields to include: the query, the client address (from `X-Forwarded-For` or
  `X-Real-IP`), the byte count, and the protocol
- Request and response fields to copy onto the line, such as `x-request-id` and
  `user-agent`
- Paths to skip, such as `/health`, and a predicate to skip by
- A request logger for the route: every line the route writes carries the correlation
  ID (a header named in the options, `x-request-id` by default), the method, and the path

The options are fixed per scope, so the choices compile into the middleware's block.

## First slice: a line of JSON

Added 2026-12-25. It needs neither subtask 14 nor the options above, only the `ended` function
that `plod::serve` calls once for each request
([reference](../../docs/reference.md#45-ended-requests)), so it can start.

One function that writes a `plod::Ended` as a line of JSON: the method, the route's and the
scope's patterns, the status, the bytes, the duration, with its unit in the name, and whether
the answer was streamed or cut short. The route is `null` where none matched, and the scope
outside every one. The path and the query are left out, as they can hold ids and tokens. The
program calls it from `ended`, so skipping `/health`, a slow threshold, or a level is an `if`
there.

After it, ask of each option above whether a program still needs it. Proposed to cut: the
combined line and Common Log Format, the client's address, copied fields, and options by scope.

`timed`'s line holds the whole target, with its query. Whether it still should is a question of
its own.

## Acceptance criteria

- [ ] The first slice, with a test of its output, a value that needs escaping among it, and
      `docs/reference.md` updated
- [ ] Each option above is kept or cut, with its reason; the criteria below are for those kept
- [ ] The formats, levels, slow threshold, fields, and skip rules above
- [ ] A request ID header, echoed in the response when present, on every line the route
      logs
- [ ] Tests on each format's output, and `docs/reference.md` updated
- [ ] Tier A's instructions per request with the log on, against `rest::timed`
