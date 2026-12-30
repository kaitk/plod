# 074: A test suite that takes much less time

Status: todo

`scripts/test.sh` took 6 minutes 12 seconds on 2026-12-30, on a Mac with Apple silicon that
did little else. Every push to `main` and every moved pin waits for it, and so does each
program that needs the release. goose-http has the same question in its task 105.

`test/run_tests.py` already checks and runs its tests in parallel. All that follows it in
`scripts/test.sh` goes one at a time: the generator's golden files, the TypeScript helper,
the examples and the tutorial's programs, their tests, and the spikes. Many of them don't
depend on each other.

Measure first: the time of each step, alone and in the whole run, so that the largest go
first. Then to look at:

- Run steps that share no port and no output file at the same time, with a limit on how
  many compilers run at once. `build/spike` and `build/gen` are shared names today.
- Build the generator once. It is compiled again for each schema.
- Check what is compiled more than once, at which levels, and whether each time finds
  something that another can't.
- The excerpts of the docs start a `cat` for each file and block.
- On GitHub, whether jobs can be split, and what each spends on setup and on waiting for a
  machine.

Then ask of each test whether it is needed at all. Say what fault it finds that no other
does, and:

- Drop one that finds nothing of its own, or that tests what can no longer break.
- Merge those that build almost the same program to look at one thing each.
- Rewrite one that is slow for what it finds, such as one that waits on the clock or
  serves a program for what a small test could show.

List each that is dropped, merged, or rewritten, with the reason. A test that came with a
fix stays, or its fault is caught elsewhere, shown by putting the fault back.

Have a second reviewer, Codex for one, read the plan and that list before anything changes.

## Acceptance criteria

- [ ] The time of each step is recorded, with the machine and how it was measured.
- [ ] The whole suite takes at most half as long on the same machine.
- [ ] Every test was looked at, and the list of those dropped, merged, and rewritten has a
      reason for each. What the suite caught before, it still catches: a fault put back for
      each of them fails the run, and the output names it.
- [ ] Ten runs in a row pass, two of them beside other work.
