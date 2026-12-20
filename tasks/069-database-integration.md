# 069: Database integration beyond task 052

Status: in-progress; the migrator is done. The README lists database integration as planned; task 052 settles how a
database runs on lanes, and this task covers what a first application needs on top of
it (task 067 group 4).

Task 052 decides the split: goose-postgres's protocol without I/O, a blocking facade
for lane jobs, the worker's loop for a single query, and a transaction as a block whose
failure path the compiler checks. This task doesn't repeat it. It covers what 052
leaves, mostly in goose-sqlite, which the first application uses with one writer and
readers on threads in WAL mode.

## In scope

- **goose-sqlite's transaction block**, taking the same form as 052's `pg::transaction`:
  commit on the block's end, rollback and the error on a `fail` at any depth. It
  already has `sqlite::transaction` and savepoints; what is left is the block's result
  form and the rule that a `return` inside the block corrupts state, which the compiler
  should refuse rather than a doc warn.
- **A prepared-statement cache** per connection, keyed by the SQL text, with a fixed
  capacity (the first application's native server holds 256 on the writer and 64 on
  each reader). A full cache evicts its least recently used statement; it doesn't grow.
- **A migrator**, done as `sqlite.migrate` in goose-sqlite `v0.0.5` (2026-12-20). It
  takes the application's list of SQL files compiled in with `embed_file`, since Goose
  can't embed a directory, records each file's SHA-256 in drizzle-orm's table, refuses
  a changed file or a history that isn't the list's first files, and runs the pending
  files in one transaction. One database file opens from either program.
- **Where each runs on a lane**: one lane for the writer, a pool of lanes for readers,
  each a thread that owns its connection. A route's query is a job whose reply size is
  promised at admission, and a full box refuses with 503 as in 052.
- `PRAGMA` setup and `busy_timeout` at open, for a file two programs share.
- A check of which SQLite built-ins the amalgamation compiles in, such as the JSON and
  window functions, against what the first application's reports need.

## Constraints

- Work stays on its lane: a connection is used by its thread only, and a route never
  holds a connection across a wait on the worker.
- Memory is reserved at admission: a pool, a statement cache, and a result buffer have
  a size set by configuration. A pool with every connection busy refuses; it doesn't open
  another.
- The code lives in goose-sqlite and goose-postgres, with Plod's part only the lane
  wiring and the documented pattern. A gap in those repositories is fixed there.

## Open questions

1. Answered: the migrator is a module of goose-sqlite, `sqlite.migrate`. goose-postgres
   would want the same for its own files.
2. Does the cache hold statements across a lane's jobs, which makes a job's use of a
   statement depend on earlier jobs, or is it per job with a prepare cost?
3. How a route reads a row into a struct: by hand, as the first application's code
   does, or a helper the generator writes. This belongs with task 056 subtask 16's data
   layer, and may stay out of this task.
4. Time zones and collation, which the first application's queries use: whether Goose's
   std and SQLite's build provide them.

## Depends on

- Task 052, and the goose-postgres and goose-sqlite tasks it asks for.
- goose-sqlite's x86-64 build, which task 063 also needs.
- Task 056 subtasks 16 and 17, which wait on this one.
- Task 035's data access page, which ports a transaction as one job once the facade
  exists.

## Acceptance criteria

- [ ] goose-sqlite has a transaction block with the same result form as
      `pg::transaction`, and a `return` inside it is a compile error
- [ ] A per-connection statement cache of fixed capacity, with a test of eviction and
      of the cache's size after more statements than its capacity
- [x] A migrator that applies the application's list of SQL files in order, records
      their hashes, and refuses a changed file, tested against drizzle-orm's table
      (goose-sqlite `v0.0.5`)
- [ ] One use case runs as one job on a writer lane inside a transaction, with the
      route's instructions per request recorded on Linux
- [ ] The README's "Planned" list says what is built, and the data access page of task
      035 uses it
