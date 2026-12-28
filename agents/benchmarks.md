# Benchmarks

- Every number comes with how it was measured: machine, kernel, command, worker and
  connection counts, and run count. A result without them doesn't go in a doc.
- Plod is measured on goose-http's REST tiers and its own (`docs/benchmarks.md`), against goose-http alone and
  against Axum, actix-web, ntex, dusty (Zig), Aegon (C++, task 048, 2026-10-19), and
  viltrum (V, task 061, 2026-10-24) in their fastest documented configuration,
  built in release mode, with the same worker count. Each framework serves through its
  own router, extractors, and middleware, not one catch-all handler. Losses are recorded as plainly as wins.
- A framework that fails a cell's checks isn't measured there: the README's cell says
  "fails" and links to its row in `docs/benchmarks.md`'s "Failed checks", which says
  why (2026-10-20).
- A setting one rival's documented configuration has, and the others take as idiomatically
  (a release profile flag, a CPU target), goes to all of them, and each `NOTES.md` says
  where it departs from the entry it follows (2026-10-17).
- Count instructions as well as cycles when a change shows a cost. Goose writes a program
  as one C file, so code added anywhere moves where the hot code lands: a commit that
  left the instruction count unchanged cost 12% in cycles on a loop that takes a byte at a
  time (2026-10-20). Scan such loops 16 bytes at a time with std's `find_any` and a
  `ByteSet`, in place of building with alignment flags.
- Compare two versions built from folders whose paths have several lengths. A program holds its
  sources' paths, so the length moves its constants: one version of `bench/routes/hand60.goose` took
  110 instructions a request more, 1%, with the same machine code (2026-12-28).
