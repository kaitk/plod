# 073: Metrics

Status: todo

An optional module, `plod.metrics`, that renders Prometheus text: how long requests took, by
route, method, and status, and the program's own counters and gauges. Only Plod knows a
request's route pattern and the answers it sends itself, so each program that measures its
requests now wraps its handler and keeps a list of its routes by hand.

A program that doesn't import the module pays nothing.

## Depends on

- Counters that all threads share, in goose-http, as below.

It builds on the `ended` function that `plod::serve` calls once for each request
([reference](../docs/reference.md#45-ended-requests)), which has the method, the route's and
the scope's patterns, the status, the bytes, and the time.

## Counters that all threads share

Each Goose thread has its own copy of a global, and Goose has no atomics. Plod has no C, so
these go in goose-http, whose shim uses C's atomics already: an optional module, such as
`http.counters`. Every program would link its object file, but only one that uses the
counters allocates their table. That needs a task there.

- A table of fixed size, with relaxed atomic `add`, `set`, and `read`.
- A label set is registered under a lock, once for each worker, which then keeps the slot's
  number. The labels' bytes are copied into the table and don't change after.
- Any thread can use a counter's handle: a lane adds to it directly, without mail.

Rejected (2026-12-25):

- **A message for each event**: it costs a message a request, and loses counts when a box is
  full.
- **Asking each worker at the scrape**: it is least reliable under load, when it matters
  most, and leaving out a slow worker makes a counter fall.
- **Each worker mailing its totals now and then**: the best form without C, but an idle
  worker needs a timer to send its last counts, and so does each lane.
- **A `worker` label**: a scrape reaches one worker, and the series multiply.
- **A package of its own**: a repository, pins, and releases for a small module. Worth it
  once a package that doesn't use goose-http needs counters.

## First version

- `http_server_request_duration_seconds`, a histogram with OpenTelemetry's labels
  `http_request_method`, `http_route`, and `http_response_status_code`. A request that no
  route matched has no `http_route`, and never its path. An unknown method is `_OTHER`, as
  `ended` gives it.
- What `ended` calls `streamed` stays out of the histogram, since its time is how long the
  stream was open, and is counted apart.
- [OpenTelemetry's buckets](https://opentelemetry.io/docs/specs/semconv/http/http-metrics/),
  from 5 ms to 10 s. The count is the sum of the buckets at the scrape, so that the two always
  agree.
- A limit on label sets, 512 to begin with, which is 8,704 series. Past it, requests are
  counted in one series marked as the overflow, so none is lost without a word.
- The program's own counters and gauges, without labels. A gauge can be set.
- A function that renders into a buffer. The program can append lines of its own, for values
  read at the scrape, so there are no callbacks.
- An example that serves `/metrics` on a private address from a thread of its own, so that a
  slow scrape holds no worker. `Config.listeners` doesn't fit, as those share the public
  address.

Left out: pushing by OTLP, traces, labels on the program's own metrics, and the process's CPU
and memory, which need a source for each platform.

## Open questions

1. Whether 5 ms is too coarse as the first bucket, as many Plod routes answer in well under
   1 ms. Finer ones cost series, and leave OpenTelemetry's defaults.
2. Whether a request that no route took gets a label of its own with its `scope`, so that a 401
   from one part of the API is told from another's. OpenTelemetry has none for it, and
   `http_route` names only a matched route.
3. Whether a second `serve` for the private listener affects the memory budget, which
   goose-http's `run` sets for the whole process.

## Acceptance criteria

- [ ] The shared counters are in a goose-http release that Plod pins
- [ ] The open questions are answered in `docs/decisions.md`
- [ ] A test with several workers and a lane finds exact totals once the load ends
- [ ] Tests cover a matched route, an unmatched one, a deferred answer, a stream, Plod's own
      504, label values that need escaping, and the overflow
- [ ] Tier A's instructions per request are unchanged for a program without the module, and
      recorded for one with it
- [ ] An example with a private listener, and `docs/reference.md` documents the calls
