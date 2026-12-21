# Writing Goose, and recording what it lacks

## Read the pinned release first

Run `GOOSE=$(scripts/goose.sh)` once. The release unpacks under
`build/goose-<release>-<asset>/`, with `docs/`, `samples/`, and `stdlib/`. Read
[the tutorial][goose-tutorial] before writing Goose, check
[the specification][goose-spec] before assuming a feature exists, and search
[the stdlib][goose-stdlib] before writing a helper. Use the pinned archive when its
docs differ from `main`; update these links with the pin.

For enum dispatch, read specification §7.1, §7.6, and §8.2 beside the
case-function entries in `docs/goose-findings.md`. Ordinary overloads resolve
before tag dispatch, function values are compile-time entities, every variant
needs a case, and a dispatched call passes no case's defaults.

- Write Goose the way the pinned release's `samples/` and `stdlib/` do: flat data,
  references into growing arrays, `return ... from` for errors, untyped parameters for
  generics.
- In docs, examples, and programs, call Plod's functions on their first argument:
  `cx.text(200, s)`, `cx.take<T>()`, `a.reply_value(v)`, `p.wake()`. Prose names the
  function with its namespace, `plod::text`. These stay qualified: `plod::body` and
  `plod::reply`, whose argument has a field of that name; a function whose name already
  says what it takes, such as `plod::lane_stop`, `plod::lane_job`,
  `plod::prepare_security_headers`, or `plod::pb_int32`; and goose-http's and std's
  functions, as their own docs write them. `test/` and the generator's output keep the
  qualified form, so the suite compiles both (2026-12-20).
- Look in std before writing a small helper: `ascii::is_digit`, `ascii::hex_value`,
  `trim`, and the rest of `docs/stdlib.md`. A helper std lacks has one copy per
  repository, not one per module (2026-12-18).
- No two `bool` parameters in a row: a caller can swap them and the compiler can't
  tell. Take an enum, or a config struct whose fields are named at the call.
- A parser from text to an enum returns `(E, bool)`, or an enum with an explicit
  unknown variant, never a real variant as its fallback.
- When a fixed-capacity array is full, refuse visibly (return an error or a flag the
  caller checks), never skip the push silently. A silent skip turns a budget into a
  wrong answer.
- Undo on every exit but success with a flag and a `defer`:
  `var done = false; defer { if !done { rollback() } }`, then `done = true` last. The
  body runs on `return ... from` too, and may not itself start one (`goose_spec.md`
  §6.6).
- A wire constant (a frame type, a status code, a limit from an RFC) is a named
  `const`, and its name or a short comment cites the RFC section.
- When the compiler rejects something it should accept, miscompiles, or the stdlib
  lacks something, reduce it to a minimal program, record it in
  `docs/goose-findings.md`, and work around it here.
- Every finding names the Goose commit it was found on, the pin at the time (for a
  release, its commit). When one lacks it, recover it from this repository's history:
  the pin in the commit that added the entry.
- `docs/goose-findings.md` lists bugs first and feature requests after, each part from
  the least work a fix is expected to take to the most. Place a new entry by that
  order, and delete an entry once the pin has its fix (2026-10-14).

[goose-tutorial]: https://github.com/aardappel/goose/blob/v2026.6/docs/tutorial.md
[goose-spec]: https://github.com/aardappel/goose/blob/v2026.6/docs/goose_spec.md
[goose-stdlib]: https://github.com/aardappel/goose/blob/v2026.6/docs/stdlib.md
