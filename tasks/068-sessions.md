# 068: Sessions

Status: todo. Listed as planned in the README with no task until 2026-12-19; the first
application's auth routes need it (task 067).

`plod::cookie_auth` hands a program the value of a cookie, and nothing more: a program
that keeps a session writes the lookup, the expiry, the renewal, and the cleanup
itself. Every service with sign-in does the same, and each has to get the cookie's
flags, the id's randomness, and the renewal right. A session helper writes them once.

A session is a row or an entry that a random id names, with a user and an expiry. The
cookie holds only the id. Where the entries live is the program's choice, because Plod
keeps no shared memory between workers ([architecture](../docs/architecture.md)):

- Worker state or a lane's data, for a single node and for tests: the store of task 056
  subtask 09.
- A database table, read on a lane (tasks 052 and 069), for a session that outlives the
  process or is shared with another program.

## In scope

- Creating an id from the system's random source, at least 128 bits, and a cookie
  written with `plod::set_cookie` with `HttpOnly`, `Secure`, `SameSite`, a path, and
  `Max-Age` as defaults, each one the program can change.
- Reading the session at a route's start through one extractor that fails the request
  with 401 when the cookie is absent, unknown, or expired (task 067 group 3 shapes
  the extractor).
- Renewal: a session past half of its life gets a new expiry and a new cookie on the
  answer, with the stored row updated once, not on every request.
- Sign-out, and removal of every session of a user.
- Cleanup of expired sessions as part of the requests that find them, without a timer
  thread, as the first application's own sessions do.
- A store interface of two or three functions, so one program backs it with worker
  state and another with its database.

## Constraints

- A session lookup stays on the route's lane or worker. A lookup that waits on a
  database is a lane job, with its reply promised at admission (task 067).
- The store has a fixed capacity, set by configuration. A full store refuses a new
  session with 503 and `Retry-After`; it doesn't grow, and it doesn't evict a live
  session to make room.
- A program that doesn't use sessions pays nothing: no field in `Cx`, no code on the
  shared path. The program calls the extractor where the route needs it.

- Signing in with a cookie opens a program to cross-site request forgery (CSRF), which a
  bearer token doesn't: the browser adds the cookie to a request another site's page
  makes. The task decides what the helper does about it, and the docs of
  `plod::cookie_auth`, which has the same exposure today, say what a program must do:
  - `SameSite=Lax` by default, which leaves a `GET` that changes something, and a
    sibling subdomain's pages, unprotected.
  - A check of `Origin`, or of `Sec-Fetch-Site`, on every method but `GET`, `HEAD`, and
    `OPTIONS`. `plod::cors` refuses an origin it doesn't list, but only where the
    program uses it, and it lets a request without `Origin` through.
  - A WebSocket route needs the origin check as well
    ([reference](../docs/reference.md#43-websocket)).

## Open questions

1. Is a store interface enough, or does a program want the helper to own the SQL for a
   sessions table? The first application's table has its own columns.
2. Does a session hold data beyond the user id and the active organization, such as a
   per-session flash value? The first application's doesn't.
3. Can a worker's in-memory store be sound with many workers? A client's next request
   may reach another worker, so the in-memory form needs the lane's store, or a cookie
   that carries a signed value, which can't be revoked.
4. Signed or encrypted cookies as a stateless session: whether to offer them beside
   the store, given the revocation cost.

## Depends on

- Task 056 subtask 09, the store on a lane, for the in-memory form.
- Tasks 052 and 069 for the database form.
- A random source in Goose's std or goose-hash. Check before starting.
- Task 070 for limiting sign-in attempts, which a session is no defence against.

## Acceptance criteria

- [ ] The decisions above are recorded in `docs/decisions.md`, with the open questions
      answered
- [ ] Create, read, renew, and delete work against both a lane's store and a database
      table, with tests that need no socket
- [ ] A request another site's page makes with the session's cookie is refused, and a
      test shows it
- [ ] A full store answers 503 with `Retry-After`, and a test shows it
- [ ] Tier M's instructions per request on Linux are unchanged for a program that
      doesn't use sessions, and recorded for one that does
- [ ] The README's "Planned" list drops sessions, and the reference documents the calls
