# Known issues

Environment traps and incidents met while building, testing, and benchmarking
Plod, grouped by platform. A date records when an incident happened. Setup steps
are in [development](development.md). Plod runs goose-http's loops and many of
its scripts, so
[goose-http's known issues](https://github.com/kaitk/goose-http/blob/main/docs/known-issues.md)
apply here too.

## Goose

Traps met while writing the generator and its tests (2026-10-13):

- A `"""` string must start its text on the line after the `"""` if it spans lines.
  Keep a one-line JSON document on one line.
- A slice that starts as `""` can't later point into a buffer, nor into the JSON
  document: start it from that buffer (`r.text[..0]`), or return it from a function
  (spike 05). From Goose `v2026.4`, a slice that `json::read_string(r, scratch)` will
  replace must start from a function with `read_string`'s two branches, as the
  generator's `no_string` does: which buffer roots the result depends on the caller
  (2026-11-12).
- An optional reference field is rebound with `.=`, not assigned: `ty.minimum .= n`.
- Mutually recursive emitters need `recursive fn`; split them instead where one level
  is enough (`write_value` and `write_one`).

## Tests

- `examples/device` reads its fake sysfs from `build/examples/` and takes paths of up to
  1 KB, so a checkout deeper than that fails its run as "no answer on port", with
  "THERMAL is too long" in `build/examples/device.log`.
- `scripts/test-examples.sh` serves from port 18081 up, and a port in use there fails
  the run. Two runs at once in one checkout also share `build/examples/body`, so each
  can print the other's bodies against its own statuses: a diff of shifted answers in
  examples that didn't change (2026-10-16). Run one at a time.
- The first `scripts/test.sh` after a pin moves, natively on Windows, can fail one test
  with `lld-link: error: undefined symbol: mail_open`: `test/run_tests.py`'s parallel
  builds meet the newly fetched goose-http while its C is still being compiled. The
  same test passes on its own and in the next run (2026-10-24).

## CI

- A macOS job that GitHub cancels after 15 minutes, with no runner, no steps, and no
  log, never started. Its annotation reads "The job was not acquired by Runner of type
  hosted even after multiple attempts". GitHub tries for a runner at 0, 5, and 10
  minutes, then gives up. Between 2026-12-10 and 2026-12-18 this happened to one
  macOS job in ten, every time between 09:00 and 21:00 UTC, and to goose-http's as
  often. From 2026-12-21 to 2026-12-25 it was 9 of 13, at any hour, with a second
  annotation naming "capacity constraints" on macOS arm64 runners. Rerun it with
  `gh run rerun <run id> --failed`.

## Windows

- goose-http has neither Unix sockets nor `serve_epoll` on Windows. A test that listens
  on `unix:` fails there with "Address family not supported by protocol", though it
  passes on Linux and macOS, as `runtime/worker_mail` and `runtime/reply_after_reply`
  did from 2026-12-20 to 2026-12-25. Listen on a loopback port of the test's own.
- `plod::serve` takes one listener there. With another in `Config.listeners` it fails with
  "listeners: Function not implemented", as `runtime/request_ended` did on 2026-12-25.

## Git Bash on Windows

Traps met making the suite pass natively (2026-10-18). goose-http's
[Git Bash](https://github.com/kaitk/goose-http/blob/main/docs/known-issues.md#git-bash)
traps apply too.

- Git Bash hands a native program a path as `C:/...`, so a program's message names it
  that way, not as the `/c/...` the script holds. Compare against `cygpath -m`'s form.
- An argument with a non-ASCII character reaches a native program, curl included, in
  the ANSI code page, not UTF-8. Send such a body through stdin
  (`printf ... | req ... --data-binary @-`).
- curl's `telnet://` reads stdin as text and sends each CRLF as a bare LF, which the
  server refuses with 400. Pass the bytes as an upload, `-T -`, which sends them as
  they are.
- Git Bash's `sed` drops the CR before each LF as it reads, so `/^\r$/` never matches
  and a range such as `sed '1,/^\r$/d'` deletes to the end. Strip the CRs first,
  `tr -d '\r' | sed '1,/^$/d'` (2026-11-14).
- `sleep_ms` rounds up to Windows' timer tick, about 15.6 ms, and starting curl takes
  longer than on Linux. A request script that times a server's work against several
  curl runs needs a wider margin than on Linux.
- A PNG among the files searched for a docs excerpt makes Git Bash's `bash` warn about
  null bytes in each command substitution; the excerpt check leaves images out.

## WSL2 on Windows

- Windows npx on WSL's `PATH` accepts neither the Linux paths the suite passes nor its
  Linux TypeScript package. Put Linux Node and npx first. `scripts/test.sh` falls back
  to npx when no `tsc` is installed, so `bench/all.sh` needs it too: its test step
  stopped with `error TS5058: The specified path does not exist` on `ts/` (2026-10-16).
- Ubuntu's Node 22.22.1 was built without TypeScript support, despite its version;
  Node 24.14.1's Linux distribution runs the `.mts` files.
- The Ubuntu distribution runs as `root`. Without a global Git identity there, Git
  records the author as `root@<hostname>`, so set `user.name` and `user.email` in WSL
  before committing from it (2026-10-14).
- WSL's Git can't read a worktree that Windows Git created. The worktree's `.git` file
  holds a Windows path, so `git` in WSL answers "not a git repository", and
  `bench/rest.sh run` records Plod in `env.txt` as blank and "(modified)". Create
  a worktree that WSL benchmarks with from WSL's Git (2026-10-20).
- Windows Git's installer sets `core.autocrlf=true`, so a checkout made on Windows has
  CRLF files. The generator writes LF, and `bench/rest.sh build` stops with
  "github_gen.goose is stale". Benchmark from a clone on WSL's own filesystem
  (2026-10-22).
- perf can't write its data to the Windows drive: `perf record` into a directory under
  `/mnt/c` fails with "failed to write perf data, error: Bad address". Keep `OUT` on
  WSL's filesystem (2026-10-22).
- A Unix socket can't be made on the Windows drive: `listen` on a path under `/mnt/c`
  fails with "Operation not supported". `tls/choose` and `tls/tls_served` listen on
  sockets in `TMPDIR`, and in the working directory without it, so they failed when
  `bench/all.sh` ran the tests from a checkout there. `test/run_tests.py` sets `TMPDIR`
  to Python's temporary directory when it isn't set (2026-10-24).
- A perf built from the WSL kernel's source without libelf records, but its reports name
  only kernel functions and show a program's own as bare addresses.
  `perf version --build-options` shows `libelf: [ OFF ]`. Ubuntu 26.04's `linux-perf`
  package (7.0) has it and reads WSL's 6.18 kernel's recordings (2026-10-22).
- Ubuntu 22.04's kernel headers are 5.15's, which lack what goose-http's io_uring loop
  needs (`IORING_SETUP_DEFER_TASKRUN` and others), so the build fails. Use Ubuntu 24.04
  or later, or copy two newer headers
  ([goose-http's Linux setup](https://github.com/kaitk/goose-http/blob/main/docs/development.md#linux),
  2026-12-26).
- Under Docker Desktop, WSL's own `localhost` doesn't reach a container on the host
  network: `curl localhost:8080` from WSL fails to connect while a container on
  `--network host` gets the answer, and no other address of the VM's answers either
  (2026-12-13). `bench/httparena.sh run` probes through a helper container for that
  reason, and runs json's answer checker in gcannon's container, but `bench/httparena.sh validate` runs HttpArena's
  `validate.sh`, whose every check curls `localhost`, so it fails with "Server did not
  start within 30s" and the server's container empty of output. Validate from a container
  on the host network, as `bench/README.md` shows (2026-10-24).
- HttpArena's `validate.sh` looks for the HTTP/3 load generator's image as
  `h2load-h3`, while `scripts/benchmark.sh` builds it as `h2load-h3:local`. Without
  the first, validation prints "SKIP [h3]: no h2load-h3 image" and passes without
  checking HTTP/3. Build `docker/h2load-h3.Dockerfile` with both tags (2026-10-24).
- WSL's and Docker Desktop's virtual disks only grow on the Windows drive, and
  HttpArena's image builds and Goose's per-program builds (`~/.goose/build/prog`) feed
  them. The drive filled on 2026-10-24, and Docker's storage turned read-only during a
  build. Prune after a benchmark session; goose-http's
  [known issues](https://github.com/kaitk/goose-http/blob/main/docs/known-issues.md#kernel-and-toolchain)
  say how, and how to recover.

## Benchmarks

On Windows with `core.autocrlf=true`, `git archive` writes text files with CRLF, so
`bench/httparena-submit.sh` there commits `frameworks/plod` with every line changed
(2026-12-17). Run it with `git -c core.autocrlf=false`, or from Linux.

Traps met counting the routers' instructions (2026-10-13, h2load 1.70.0):

- h2load counts a 4xx response as "failed", not "succeeded", and `count.sh` exits unless
  every request succeeded. `bench/routes.sh` checks h2load's status-code line instead.
- `h2load -d /dev/null` fails with "Could not mmap file" at `-t 8`; an empty regular
  file can't be mapped either.
- h2load's POSTs ran at a tenth of its GETs' rate against the same server, which kept
  the connection open: about 35,000 requests a second against 330,000. The kernel's
  share then buries a router's cost, so `bench/routes.sh` sends only GETs.
- Ubuntu 26.04's sudo ignores `-E` ("preserving the entire environment is not
  supported") and passes no variables on, so a root step lost `GOOSE_HTTP` and cloned
  goose-http as root into `build/`. `bench/all.sh` names each variable with `env`
  (2026-10-16).
- A Windows update rebooted the desktop 2 h 30 min into `bench/all.sh`, and WSL ended
  with it. Pause updates before an unattended session (2026-10-16).
- In a fresh checkout, `ONLY=goose bench/rest.sh build` leaves goose-http's
  `build/bench/` unbuilt, and `bench/rest.sh run` with `STEPS=none` doesn't check for
  it. wrk then runs without `wrk-monotonic.so`, with only an `LD_PRELOAD` error in the
  log, and WSL's clock steps count about 250 timeouts in each cell. `bench/rest.sh count`
  fails at `ln`. Build the helpers first with
  `ONLY=goose "$GOOSE_HTTP"/bench/build.sh` (2026-10-20).
- Aegon's CMake build directory in the cache, `aegon-build/`, kept the source path of
  the checkout it was first configured from, so `bench/rest.sh build` from another
  checkout, or from goose-rest's before the rename, stops at Aegon with "does not match
  the source ... used to generate cache", before viltrum is built. Delete
  `aegon-build/CMakeCache.txt` and build again; CMake configures afresh and keeps the
  fetched sources (2026-10-24).
- `plod::cached_files` over a directory reached through a symbolic link, such as a
  `/data` that links to a checkout's data, can't be watched: goose-http's file cache
  watches no path through a link, and then stats each file, and each `.br` or `.gz`
  sibling it tries, on every request. On Tiamat that was about 1.7 `statx` calls and 3.5
  to 4.9 µs of CPU a static-h2 request, growing with the workers. HttpArena bind-mounts
  `/data/static` as a directory. Point the entry at the real path when measuring the
  static profiles natively (2026-12-17).
- In WSL2 on Tiamat (kernel 6.18), `perf` counts hardware events: cycles, instructions,
  and the AMD fill events (`ls_any_fills_from_sys.*`, `l2_pf_*`), with `sudo`, since
  `perf_event_paranoid` is 2 (2026-12-17).
- HttpArena's resilience suite passes in a small VM and OOM-kills the entry on a large
  host, because the kernel charges socket buffers to the box's memory cgroup and
  `net.ipv4.tcp_mem`, which caps all TCP memory, is sized from the machine's RAM: about
  1.4 GiB in a 15 GiB WSL2 VM, about 23 GiB on HttpArena's 251 GiB host. In the VM the
  kernel throttles the sockets before the 4 GiB box fills. To reproduce the host, raise
  it and use Ubuntu's `tcp_rmem` (WSL's kernel defaults to a 32 MiB maximum), then put
  both back:

  ```sh
  sysctl -w net.ipv4.tcp_mem="1500000 2000000 2500000" \
      net.ipv4.tcp_rmem="4096 131072 6291456" net.ipv4.ip_local_port_range="1024 65535"
  ```

  2.5 M pages (about 10 GiB) is past the box but leaves the VM room for the attack
  client's own sockets. Run all 32,768 connections (`RES_CONNS`, `RES_DECOMP_CONNS`,
  `RES_WS_CONNS`, `RES_H2_CONNS`) in the default 4 GiB box: the host's limit is 128 KiB
  a connection, the default receive buffer. During an attack, the box's
  `memory.stat` (`/sys/fs/cgroup/system.slice/docker-<id>.scope/`) splits `sock` from
  `anon`, and `ss -tmna '( sport = :8080 )'` gives each socket's `skmem` with its TCP
  state. `ss` puts `skmem` on the line after the state (goose-http task 081,
  2026-12-17).

### The REST benchmark on macOS

What `bench/rest.sh check` met on macOS (2026-10-14):

- dusty pins Zig 0.16.0, and Homebrew's `zig` is 0.17.0. ziglang.org's 0.16.0 tarball
  for `aarch64-macos` works; set `ZIG` to its `zig`. zio 0.19.1 runs on kqueue.
- Zig 0.16 fetches packages into `zig-pkg/` beside `build.zig.zon`, so `bench/rest.sh`
  builds dusty from a copy in `CACHE`, and passes tier R's route list with `-Dgithub`.
- In zsh, `env $v` passes a variable holding `A=1 B=2` as one argument; `bench/rest.sh`
  is `sh`, where it splits.
- Both Goose REST servers call glibc's `mallopt`, which macOS lacks, so they don't link
  there (2026-10-16). They build and pass `check` in an `ubuntu:26.04` arm64 container
  on Docker Desktop, with `--security-opt seccomp=unconfined` so `LOOP=uring` gets
  io_uring, Goose built from source by `scripts/goose.sh`, and goose-http's datasets in
  `GOOSE_HTTP`'s `build/rest`. `bench/rest.sh` needs `nc` (`netcat-openbsd`), which the
  base image lacks.
- `bench/stack.sh` builds that same server and fails to link before counting
  instructions (checked again 2026-10-20). The pinned Goose has no target-platform
  constant in its source language; its platform-specific `.build` entries select C
  build inputs. A fix limited to the benchmark's `main.goose`, with no C and unchanged
  Linux output, isn't available ([finding](goose-findings.md#goose-code-has-no-target-platform-constant)).

## ARM under Docker

What `scripts/test-aarch64.sh` met (2026-10-14, Docker Desktop 29.8.2 on an Apple M1
Pro):

- On an arm64 host, the arm64 container runs natively in Docker Desktop's VM, and the
  amd64 one under Rosetta. On an x86-64 host it's the reverse: the checks run under
  qemu, whose own memory adds to each RSS.
- The compiler fetches goose-http with git into `build/aarch64/goose-home`, and git
  refuses the mounted directory ("detected dubious ownership"), as it refuses the clone
  of a `GOOSE_COMMIT` build there (2026-10-15). The script sets `safe.directory` through
  `GIT_CONFIG_*` variables for both.
- Docker's seccomp profile blocks `io_uring_setup`, so `plod::serve` runs on goose-http's
  emulated ring over epoll there.
- Building the HttpArena entry's image for amd64 on an Apple Silicon Mac
  (`docker buildx build --platform linux/amd64`) fails where it unpacks Goose's
  release: `ubuntu:26.04`'s GNU tar 1.35, emulated, gets "Function not implemented" for
  every file and directory inside a directory of the archive (2026-10-23). A native
  x86-64 build unpacks it. To check the rest of the build from a Mac, unpack the
  archive in a stage `FROM --platform=$BUILDPLATFORM` and copy it into the build stage.
