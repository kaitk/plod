# 070: Rate limiting

Status: todo. Listed as planned in the README with no task until 2026-12-19; the first
application's sign-in routes need it (task 067).

goose-http limits per connection: its header and idle timeouts, its body limits, and its
connection budget. Nothing limits requests per client over time, and a program that
takes passwords, one-time codes, or invitations needs that against guessing.

Workers share no memory, so a counter lives in one place:

- In each worker's state, counting what that worker sees. A client that holds several
  connections can spread across workers, so the effective limit is up to the worker
  count times the set rate. Cheap, and enough where the limit is a coarse brake.
- On a lane that owns the counters, asked by mail with a reply promised at admission.
  Exact, at the cost of one wait per limited request. Task 056 subtask 09's store is that
  lane.

## In scope

- A limiter by key: a client's address (the /64 for IPv6), a user, or an address and a
  route, with a rate and a burst. A token bucket, or a fixed window if it needs less
  state.
- Applied where a route calls it, as a middleware, so only the sign-in and similar
  routes pay for it (the "program chooses where it calls" rule in `AGENTS.md`).
- An answer of 429 with `Retry-After` in the program's error shape, and the fields the
  middleware kept.
- A table of fixed capacity, set by configuration. When it is full of live keys, a new
  key is refused with 429 or 503 by the program's choice; the table doesn't grow, and it
  drops only entries whose window has ended.
- The client's address from the connection, and from a trusted proxy's header only when
  the program names that proxy.

## Constraints

- Memory is reserved when the limiter starts: the table's bytes are a promise the
  worker or lane keeps, not something a client's keys can grow.
- The check runs on the worker for the worker-local form. The lane form is a lane job,
  with the reply's size promised before the job is sent.
- A program that doesn't use a limiter pays no instructions per request. Tier M's count
  on Linux is the evidence, as for other helpers (task 067 group 3).

## Open questions

1. Worker-local or lane-owned as the default. The first application's limits are
   per client address on the auth routes only, at a rate where a few workers' slack
   doesn't matter, but the choice affects the interface.
2. Does goose-http expose the peer address without a cost to every request, or does
   the limiter need it added there? The answer may be a change in goose-http.
3. Whether a limiter also covers repeated failures for one account, which an address
   limit doesn't stop, or whether that's the program's logic over the session store.
4. Expiry of entries: a sweep on each call that touches a bucket, or a bounded scan every
   N calls. Neither adds a timer thread.

## Depends on

- Task 056 subtask 09, the store on a lane, for the exact form.
- Task 068, for sign-in's use of it beside sessions.
- goose-http's peer address, per question 2.

## Acceptance criteria

- [ ] The open questions are answered in `docs/decisions.md`
- [ ] A limiter by key refuses past its rate with 429 and `Retry-After`, with tests
      that need no socket, a clock the test sets, and a full table
- [ ] The table's bytes are fixed at start, and a test of more keys than it holds shows
      the refusal and no growth
- [ ] Tier M's instructions per request on Linux are unchanged for a program without a
      limiter, and recorded for one with it
- [ ] The README's "Planned" list drops rate limiting, and the reference documents the
      calls
