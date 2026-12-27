# 047: HttpArena

Status: in-progress. The plan for entering HttpArena (2026-10-19). The entry,
`bench/httparena/plod/`, subscribes to 27 profiles, the gateway three and both h3 ones
among them, and is on HttpArena's board: pull request
[#1623](https://github.com/MDA2AV/HttpArena/pull/1623) was merged on 2026-10-25, as
experimental in standard mode, with the results of a `--save` run at Plod `v0.5.9` and
goose-http `v0.5.12` ("The board, 2026-10-24", below). Left: the `emerging` tier ("The
entry's tier"). Its JSON is
serialized per request with `plod::format_fields`, `/async-db`'s and the cache's rows
decoded into structs, and production-stack's cache admits at most 1,024 asks a worker,
less its pool's hand-overs ("Bounding production-stack's memory", below). What a review
of the pull request found, and what it leaves to do, is under "The pull request",
below.

The entry imports Plod `v0.5.14`, goose-http `v0.5.22`, goose-postgres `v0.0.11`,
goose-tls `v0.0.7`, goose-hash `v0.0.5`, and goose-compress `v0.1.5`, and builds with
Goose `v2026.6` (2026-12-10). `meta.json` drops `latency-500k-8cpu`, which HttpArena
retired. At HttpArena's `58f6174` (`main`, 2026-12-10), under Docker Desktop 29.9.3 on
an M1 Pro (10 CPUs, 8 GB VM), with `VALIDATE_TIMEOUT=1800`, since the image's build alone
took about 450 s of the default 800 under the machine's load:

- `validate.sh` passes, 146 checks, h3 and production-stack included.
- The compliance suites, which the entry doesn't subscribe to (`spec` in `meta.json`),
  run locally with `spec` set to `h3` and `ws`: ws 244 of 244; h3 72 of 85, failing
  13 checks that expect an error code for malformed QUIC, HTTP/3, or QPACK input, such
  as `H3_MESSAGE_ERROR` without the mandatory pseudo-headers. `h1` and `h2` need a
  `/spec` route the entry hadn't got then. On arm64, h3spec's image runs only when built
  for `linux/amd64`.
- The resilience suite, which the entry doesn't opt into, ran 15 of its 41 attacks,
  forced from the command line with 16,000 connections, before it was stopped: through
  `window-stall`, every one left the server running, with no OOM kill. Docker Desktop
  gives the suite no peak memory.

The entry serves `/spec` and `/spec/headers` (2026-12-10), the route that the `h1` and
`h2` suites need, as the entry's README describes. No Plod change was needed. A local
macOS build passed every check of `validate.sh`'s `spec_h1_checks` and
`spec_h2_checks` at HttpArena's `58f6174`, run with curl over HTTP/1.1 on 8080 and h2c
on 8082. All four suites have since passed in full on the desktop ("The compliance
suites, 2026-12-13", below). Subscribing, `"spec": ["h1", "h2", "h3", "ws"]` in
`meta.json`, goes in a pull request after `plod-v0.5.18`'s.

Plod `v0.5.15` and goose-http `v0.5.23` replaced Plod `v0.5.14` and goose-http
`v0.5.22` in the entry later that day (`1ce1bee3`; the fork's `plod-v0.5.15`,
`04ce749e0`, is the entry on HttpArena's `58f6174`). The results above are
`v0.5.14`'s. The HttpArena runs then moved from the M1 Pro to the desktop, Tiamat
(2026-12-10); none of the runs below had started on the Mac.

Plod `v0.5.16` and goose-http `v0.6.0` then replaced them (`2683584a`; the fork's
`plod-v0.5.16`, `ac0f6e703`), so the desktop's baseline measured that entry, the one
that would go on the board, rather than `v0.5.15` (2026-12-10). goose-http `v0.6.0`
still carries `7bb023a6`, TLS decryption through `t.wire`, which goose-http's `main`
dropped after the same evening's runs (its task 014.02, item 4); the entry keeps it
until a goose-http release without it.

To run on the desktop, through WSL2 and the harness container as `bench/README.md`
describes ("In WSL under Docker Desktop"), with Plod's `main` checked out and
`HTTPARENA_COMMIT=58f61745bfe5c323cc6841f27b8518f017951686`:

1. (Done 2026-12-11: "The resilience suite on the desktop, 2026-12-11", below: all 41
   attacks on `v0.5.16`, the first 15 again among them.)
2. (Done 2026-12-10: "The desktop baseline, 2026-12-10", below: every profile in
   `meta.json`, with the CPU splits chosen for async-db and the gateway profiles.)

Each needs on any Docker Desktop: the harness in its container, `SKIP_TUNE` (the
script sets it; the harness's tuning restarts Docker), and a `CACHE` of the run's own,
so the checkout it resets isn't one another agent is using. On the Mac the plan was
`SERVER_CPUS=0-3 LOAD_CPUS=4-9`, `VALIDATE_TIMEOUT=1800` for a validation, and one
heavy job at a time, since parallel builds ran the 8 GB VM out of memory.

Left after those: the pull request from the fork's `plod-v0.5.18` (`98399a03d`, Plod
`v0.5.18`; "Desktop run, Plod v0.5.18", below), which replaces `plod-v0.5.17`
and isn't opened yet, and a `--save` run once the branch
holds `main`'s latest commit ("The pull request", below).

This task is the master plan: which profiles the entry can run, what each one needs, and
which repository builds it. The protocol and database work happens in those
repositories, each in its own task. This task tracks only the order and the entry.

## The desktop baseline, 2026-12-10

Measured on Tiamat (AMD Ryzen 7 5800X3D, 8 cores, 16 threads; Windows 11) in WSL2
(WSL 3.0.5.0, kernel 6.18.58.1-microsoft-standard-WSL2, Ubuntu 26.04) under Docker
Desktop 29.8.2, at HttpArena's `58f6174`, through the harness container as
`bench/README.md` describes:
`FRAMEWORKS=plod PROFILES="..." SERVER_CPUS=0-3 LOAD_CPUS=4-15 bench/httparena.sh run`,
the harness's 4 threads, and 3 runs a profile, of which HttpArena keeps the best. The
entry was Plod `v0.5.16` with goose-http `v0.6.0`, built from Plod's `8c57f919`
(20:19-21:05 UTC). Each row is the best of 3 runs; CPU is the server container's, of
the 400% its 4 CPUs allow.

| Profile | Connections | Requests/s | Server CPU | Memory |
|---|---:|---:|---:|---:|
| baseline | 4,096 | 562 K | 294% | 45 MiB |
| pipelined | 4,096 | 5.51 M | 286% | 46 MiB |
| limited-conn | 4,096 | 320 K | 246% | 52 MiB |
| latency-1m | 1,024 | 199 K | 210% | 21 MiB |
| latency-10k | 1,024 | 9,966 | 34% | 18 MiB |
| async | 32,000 | 289 K | 283% | 177 MiB |
| json-comp | 4,096 | 127 K | 285% | 58 MiB |
| json-comp | 16,384 | 102 K | 184% | 164 MiB |
| json-tls | 4,096 | 192 K | 229% | 73 MiB |
| 8gbit | 512 | 48.7 K | 143% | 26 MiB |
| static-tls | 1,024 | 154 K | 284% | 42 MiB |
| baseline-h2 | 256 | 4.13 M | 302% | 22 MiB |
| baseline-h2 | 1,024 | 3.98 M | 307% | 48 MiB |
| static-h2 | 256 | 207 K | 351% | 41 MiB |
| static-h2 | 1,024 | 201 K | 291% | 64 MiB |
| baseline-h2c | 256 | 4.45 M | 368% | 22 MiB |
| baseline-h2c | 1,024 | 4.42 M | 303% | 43 MiB |
| baseline-h2c | 4,096 | 4.24 M | 291% | 130 MiB |
| json-h2c | 1,024 | 797 K | 306% | 44 MiB |
| json-h2c | 4,096 | 772 K | 385% | 128 MiB |
| baseline-h3 | 64 | 1.40 M | 228% | 30 MiB |
| static-h3 | 64 | 107 K | 311% | 90 MiB |
| echo-ws | 512 | 607 K | 305% | 15 MiB |
| echo-ws | 4,096 | 553 K | 388% | 45 MiB |
| echo-ws | 16,384 | 401 K | 240% | 148 MiB |
| echo-ws-pipeline | 512 | 8.90 M | 301% | 16 MiB |
| echo-ws-pipeline | 4,096 | 8.56 M | 271% | 46 MiB |
| echo-ws-pipeline | 16,384 | 5.48 M | 265% | 148 MiB |
| echo-ws-limited | 512 | 286 K | 239% | 19 MiB |
| echo-ws-limited | 4,096 | 279 K | 243% | 50 MiB |

No response was other than 2xx. 8gbit's rate ratio was 0.974, with the harness's
warning that its CPU isn't comparable. The sampler confirmed the pinning: the server on
0-3, the load generators on 4-15. Postgres is unpinned while it seeds and while idle in
the other profiles, and so is the harness's own container. Whether other agents' builds
ran during this run wasn't sampled; the runs below each waited for a quiet machine.

`6003002b`, the `/spec` route, landed during that run. A short before and after,
`8c57f919` against `6003002b` alternated, 3 rounds of 1 run, best rate:

| Profile | Round 1 | Round 2 | Round 3 |
|---|---|---|---|
| baseline | 490 K / 527 K | 487 K / 511 K | 474 K / 500 K |
| pipelined | 4.85 M / 4.49 M | 4.62 M / 4.82 M | 5.00 M / 4.89 M |
| json-comp, 4,096 | 89.6 K / 106 K | 119.4 K / 119.5 K | 114.6 K / 119.6 K |
| static-h2, 256 | 201 K / 172 K | 191 K / 191 K | 193 K / 187 K |
| static-h2, 1,024 | 184 K / 154 K | 187 K / 186 K | 180 K / 183 K |

The route costs nothing beyond the spread. Round 1 may have overlapped other agents'
builds, which ran on the machine then; rounds 2 and 3 ran on a quiet machine, and
first runs of rounds 2 and 3 that overlapped builds were discarded.

async-db needs its own split, since the harness's defaults name CPUs up to 127. The
first, server `0-3`, load `8-15`, Postgres `4-7`, `DB_THREADS=8`, gave 35.0 K
requests a second at 1,024 connections (34.4-35.0 K over 3 runs; server 196%, 37 MiB);
Postgres used all of its 4 CPUs (401-407%) while the server used 232-243% and the load
generator about 110% of its 8. The second, server `0-3`, Postgres `4-11`, load `12-15`,
`DB_THREADS=4` (`DB_SERVER_CPUS`, `DB_POSTGRES_CPUS`, `DB_LOADGEN_CPUS`), on `6003002b`,
gave 59.9 K (59.0-59.9 K; server 302%, 38 MiB), with Postgres at 808-814% and the
server at 367-380%. It keeps HttpArena's ratio, Postgres twice the server and the load
alike, and is the split to use on 16 CPUs.

The gateway profiles, on `6003002b`, with whole cores: server `0-3`, proxy and edge
`4-7`, auth `8-9`, cache and Postgres `10-11`, load `12-15` (`SERVER_CPUSET`,
`PROXY_CPUSET`, `EDGE_CPUSET`, `AUTH_CPUSET`, `CACHE_CPUSET`, `PG_CPUSET`,
`LOAD_CPUS`). Postgres is pinned off the server's CPUs; unpinned, it shares them.

| Profile | Connections | Requests/s | CPU, all containers | Memory |
|---|---:|---:|---:|---:|
| gateway-64 | 512 | 40.0 K | 499% | 1.2 GiB |
| gateway-64 | 1,024 | 22.6 K | 452% | 1.4 GiB |
| gateway-h3 | 64 | 64.9 K | 421% | 1.0 GiB |
| gateway-h3 | 256 | 59.3 K | 427% | 1.3 GiB |
| production-stack | 256 | 35.4 K | 602% | 1.1 GiB |
| production-stack | 1,024 | 30.1 K | 637% | 1.5 GiB |

All 2xx, no errors. The proxy (and production-stack's edge) used all 4 of its CPUs,
about 400%, while the server used 146-190%: on this split the proxy, not the entry,
sets these rates. HttpArena gives the proxy and the server 16 CPUs each, so a split
that gives the proxy more than the server is closer to the board's.

Open, not investigated: async's 43-47 K connect errors a run at 32,000 connections, and
30-110 read errors a run on json-comp, echo-ws-limited, and async-db (80-115 on the
second async-db split). What the resilience run found about the VM's ports bears on
both ("The resilience suite on the desktop, 2026-12-11", below).

## The resilience suite on the desktop, 2026-12-11

All 41 attacks of HttpArena's resilience suite, on Tiamat (AMD Ryzen 7 5800X3D, 8 cores,
16 threads; Windows 11) in WSL2 (kernel 6.18.58.1-microsoft-standard-WSL2, Ubuntu 26.04)
under Docker Desktop 29.8.2, at HttpArena's `58f6174`. The entry was Plod `v0.5.16`
(`114461d0`) with goose-http `v0.6.0` (`11824966`), built from Plod's `66270ac4`.
`bench/httparena.sh` prepared the checkout under `CACHE`, and then, in the harness
container in that checkout, `SKIP_TUNE=true RES_CONNS=16000 RES_H2_CONNS=16000
RES_DECOMP_CONNS=16000 ./scripts/resilience.sh plod ATTACK...`, in six batches of up
to 8 attacks, between 00:10 and 01:11 UTC. The suite derived the server's box, 4 GiB on
CPUs 0-1, and the attack client's CPUs, 2-15.

No attack killed the server, ran it out of memory, or hung it: 35 survived, and 6 are
`no-endpoint` (the suite doesn't count them), since they post to `/parse`, which the
entry didn't serve then; with the route, those 6 survived too ("/parse", below). Every
survivor served again at once when its attack stopped
(recovery 0-0.3 s). Liveness counts the suite's probes that answered, one a second;
the suite ends an attack early once its liveness has been 100% for a while. Peak memory
is the server container's cgroup `memory.peak`, read by a sampler beside the suite
(below).

| Attack | Verdict | Liveness | Peak memory |
|---|---|---:|---:|
| slow-body | survived | 7/7 | 111 MiB |
| slow-headers | survived | 9/9 | 85 MiB |
| huge-chunk | survived | 7/7 | 91 MiB |
| decompression-bomb | no-endpoint | | |
| hashdos | no-endpoint | | |
| json-nesting-bomb | no-endpoint | | |
| multipart-flood | no-endpoint | | |
| redos-headers | survived | 3/3 | 143 MiB |
| continuation-flood | survived | 7/7 | 983 MiB |
| hpack-bomb | survived | 7/7 | 942 MiB |
| rapid-reset | survived | 9/9 | 1,232 MiB |
| madeyoureset | survived | 45/46 | 1,975 MiB |
| settings-flood | survived | 13/13 | 319 MiB |
| ping-flood | survived | 12/12 | 272 MiB |
| empty-frame-flood | survived | 13/13 | 315 MiB |
| window-stall | survived | 8/8 | 924 MiB |
| slow-read | survived | 9/9 | 1,143 MiB |
| large-upload | survived | 7/7 | 656 MiB |
| keepalive-hoard | survived | 9/9 | 79 MiB |
| content-length-prealloc | survived | 3/3 | 96 MiB |
| expect-100-continue | survived | 3/3 | 112 MiB |
| chunk-size-overflow | survived | 3/3 | 106 MiB |
| trailer-flood | survived | 9/9 | 80 MiB |
| chunk-extension-flood | survived | 9/9 | 188 MiB |
| tiny-chunk-flood | survived | 9/9 | 766 MiB |
| header-bomb | survived | 5/5 | 494 MiB |
| header-count-flood | survived | 5/5 | 615 MiB |
| duplicate-header-merge | survived | 5/5 | 892 MiB |
| pipelining-flood | survived | 9/9 | 2,514 MiB |
| decomp-codec-bypass | no-endpoint | | |
| qvalue-cpu-bomb | survived | 9/9 | 264 MiB |
| cookie-flood | survived | 9/9 | 200 MiB |
| percent-decode-quadratic | survived | 9/9 | 209 MiB |
| range-bomb | survived | 9/9 | 203 MiB |
| json-bignum | no-endpoint | | |
| ws-giant-frame | survived | 4/5 | 177 MiB |
| ws-fragment-bomb | survived | 9/11 | 979 MiB |
| ws-deflate-bomb | survived | 9/11 | 837 MiB |
| ws-pong-flood | survived | 15/15 | 110 MiB |
| tls-handshake-flood | survived | 5/5 | 121 MiB |
| dheat | survived | 5/5 | 9 MiB |

dheat offers only TLS 1.2's finite-field DHE suites, and all 4,000 of its handshakes
failed: the suite's "immune" case. tls-handshake-flood's client counts a worker's
handshakes only when the worker ends, so the early stop left its counts at 0; about
8,000 TLS connections were open to the server at once.

What the run needed beyond the invocation, and what it found about the setup:

- HttpArena's fallback build of its Go attack client, for a host without `go`
  (`docker/resilience-attacker.Dockerfile`), copies `main.go` but not `parser.go` or
  `ws.go`, and fails, and the suite then falls back to its Python client, which holds
  a few thousand connections where the Go one holds tens of thousands. The harness
  container has no `go`, so the client was built with `golang:1.22-alpine` from the
  whole package into `scripts/resilience/attacker/attacker`, where the suite finds it
  up to date; a later `bench/httparena.sh` call cleans it away. Whether the first 15,
  on the Mac, ran on the Python client wasn't recorded.
- The suite reads memory from the server's cgroup, which the harness container, in a
  cgroup namespace of its own, can't see: every peak read 0, as on the Mac. With
  `--cgroupns host` on the harness container it reads `memory.peak` itself. The table's
  peaks come from a sampler in such a container, once a second. A peak that reads 0
  also looks flat, so the suite stopped an attack whose probes all answered after
  8-12 s rather than run it 45 s. Rerun with `--cgroupns host`, so the early stop sees the real peak:
  pipelining-flood 2,350 MiB over 12 s, slow-read 1,296 MiB over 47 s,
  continuation-flood 918, hpack-bomb 951, madeyoureset 1,679 (47 s), tiny-chunk-flood
  807, tls-handshake-flood 111 (the server at 1.96 of its 2 CPUs), and
  ws-fragment-bomb 922 MiB; each survived again, with 41/43 to 13/13 liveness. In
  the first run pipelining-flood's memory peaked 4 s in and was falling while the
  attack still ran.
- The WebSocket attacks take `RES_WS_CONNS`, which the invocation leaves at the
  suite's 32,768, more than the 28,232 ephemeral ports (32768-60999) of Docker
  Desktop's VM, whose network the harness and its probes share. The three that missed
  probes (ws-giant-frame, ws-fragment-bomb, ws-deflate-bomb, 1,496-3,587 connect
  errors each) missed them on 8080 within 1-2 ms, while a probe to the server's h2c
  port, 8082, answered in the same seconds. In a rerun of ws-fragment-bomb at 32,768,
  a raw `connect()` to 8080 in the two seconds its probes missed failed with
  `EADDRNOTAVAIL` (errno 99). At `RES_WS_CONNS=16000` all four answered
  every probe, with no connect errors but ws-pong-flood's 126. Those misses are the
  setup, not the server. HttpArena's tuning widens the range to 1024-65535, which
  `SKIP_TUNE` skips; the VM also keeps `somaxconn` 4096, `tcp_max_syn_backlog` 1024,
  `tcp_tw_reuse` 2, and `nf_conntrack_max` 262,144.

For the baseline's open errors: async opens 32,000 connections to one port, more than
the VM's 28,232 ephemeral ports, which fits its connect errors; that wasn't measured
during an async run. json-comp (4,096 and 16,384), echo-ws-limited (512 and 4,096), and
async-db (1,024) stay within the range, and conntrack stayed under 41,000 of its
262,144 here, so neither explains their read errors.

### /parse

HttpArena's suite runs its six parser attacks against `POST /parse`, a route that parses
the body with the framework's own facilities by its `Content-Type`: JSON, a form,
multipart, or else a body only buffered, decompressed first where it has a
`Content-Encoding`. Any answer but 404, 405, or 501 to a probe of `a=1` as a form counts
as the route; the body isn't checked. An attack passes when the server stays up and
answers the suite's probes, as for the others. The entry serves it from Plod's
`9a8d3f8b` on, as the entry's README describes: `plod::body`'s 1 MiB, JSON 64 levels
deep with numbers of at most 1,000 bytes, and at most 1,000 form pairs or parts. Neither
Plod, goose-http, nor goose-compress has a decoder, so a body with a `Content-Encoding`
gets 415 before it's read.

The six attacks ran on that entry, Plod `v0.5.16` and goose-http `v0.6.0` as above, on
2026-12-11 between 01:31 and 01:33 UTC, with the invocation above, the Go client built
as above, and the harness container in the host cgroup namespace, so the peaks are the
suite's own `memory.peak`. All six survived, each recovering at once, with the server at
1.5-1.9 of its 2 CPUs:

| Attack | Verdict | Liveness | Peak memory | The entry's answer |
|---|---|---:|---:|---|
| decompression-bomb | survived | 11/11 | 582 MiB | 415, gzip unread |
| hashdos | survived | 11/11 | 728 MiB | 413, 100,000 pairs |
| json-nesting-bomb | survived | 9/9 | 999 MiB | 400 at depth 64 |
| multipart-flood | survived | 5/5 | 534 MiB | 413, a 3.4 MiB body |
| decomp-codec-bypass | survived | 23/23 | 750 MiB | 415, deflate unread |
| json-bignum | survived | 9/9 | 1,061 MiB | 400, a 100,000-digit number |

The two decompression attacks measure the 415, not a decoder's output limit: the entry
can't decompress a request body at all. Request decompression with an output limit
would need a decoder in goose-compress first.

## connections-1m rehearsal on the desktop, 2026-12-11

connections-1m and connections-1m-tls, which the entry doesn't subscribe to yet, run
through HttpArena's own harness and load generator on Tiamat (AMD Ryzen 7 5800X3D,
8 cores, 16 threads; Windows 11) in WSL2 (WSL 3.0.5.0, kernel
6.18.58.1-microsoft-standard-WSL2, Ubuntu 26.04, a 15 GiB VM) under Docker Desktop
29.8.2. The harness is at HttpArena's `58f6174`, in the harness container with
`--cgroupns host`, and gcannon is `0.13.2` (`184cc18`), built from the harness's
`docker/gcannon.Dockerfile`. The entry is the shared `httparena-plod` image of the entry
with `/parse` (Plod `v0.5.16`, goose-http `v0.6.0`), on 2026-12-11 between 01:52 and
02:15 UTC.

The profile opens 1,024 connections, then 100K more a step up to the million. Each
connection sends the baseline GET every 4 s, and each step is measured for 10 s once
its connections are up. A step fails on a connection that isn't set up, closed, or left
unanswered, or on a p99 over 1 s. A failing step is measured up to 3 times and passes if
one window does; the last step always takes 3.

The VM can't hold a million, so the ramp was capped. A copy of the harness, outside the
shared checkout, got a host profile (`HOST_PROFILE`, the harness's own mechanism for a
smaller machine). It sets each profile's connections, which are the ramp's ceiling, and
the server's cpuset. `GCANNON_RATE_CONNECTIONS_1M` was set to the cap divided by 4, so
that each connection still sends every 4 s. The copy also had these changes:

- `meta.json` subscribes to both profiles.
- The entry's `build.sh` uses the image as it is.
- `conn_hold.py` also records every step's CPU and memory at the window's edges, not
  only the reported step's.

The server had CPUs 0-15, so 16 workers, which gcannon shared, with 4 threads. Other
settings were `SKIP_TUNE`, `CONN1M_MEM_LIMIT=6g`, and `GCANNON_MODE=docker`. Two host
settings that the harness's tuning would make had to be made by hand:

- gcannon's TLS needs kernel TLS, so the `tls` module was loaded
  (`sudo modprobe tls`).
- The VM's `nf_conntrack_max` of 262,144 was raised to 1,048,576 from WSL, as
  `system_tune_held_connections` does. The Docker VM's namespace refuses the write.

Memory is the server cgroup's (`memory.current` less inactive file, as the harness
reports it), at each window's close. CPU per request is the cgroup's `usage_usec` over
the window, divided by the responses in it. Latency is gcannon's, over the window.

connections-1m, capped at 300,000:

| Step | Connections | Passed | p50 | p99 | CPU per request | Server memory |
|---:|---:|---|---:|---:|---:|---:|
| 1 | 1,024 | yes | 127 µs | 0.82 ms | 54.8 µs | 44 MiB |
| 2 | 101,024 | yes | 99 µs | 0.88 ms | 40.3 µs | 504 MiB |
| 3 | 201,024 | yes | 95 µs | 1.27 ms | 35.7 µs | 963 MiB |
| 4 | 300,000 | no: 37,856 silent | 94 µs | 3.19 ms | 34.8 µs | 1,234 MiB |

connections-1m-tls, capped at 200,000:

| Step | Connections | Passed | p50 | p99 | CPU per request | Server memory |
|---:|---:|---|---:|---:|---:|---:|
| 1 | 1,024 | yes | 145 µs | 1.58 ms | 64.1 µs | 51 MiB |
| 2 | 101,024 | yes | 114 µs | 1.67 ms | 48.7 µs | 789 MiB |
| 3 | 200,000 | yes, the cap | 111 µs | 2.10 ms | 42.8 µs | 1,520 MiB |

The cap's other two windows gave p99s of 2.54 and 2.28 ms, at 43.5 and 45.4 µs a
request. A second TLS ramp, capped at 262,144, repeated the first steps within a few
percent. At 201,024 it measured p50 112 µs, p99 2.25 ms, and 42.8 µs a request. Then
262,144 failed on setup, with 250,683 of the connections set up.

Both ramps stopped at the server's `max_conns`, not at the machine's limit or at a
latency limit. `Config.max_conns` is 16,384 a worker, so 262,144 for 16 workers. At
300,000, exactly 262,144 were answered. The other 37,856 completed TCP's handshake into
the listen backlog of a worker that had stopped accepting, and stayed silent. Each
worker has its own `SO_REUSEPORT` listener, and the kernel's hash doesn't spread the
connections evenly. So at 262,144, some workers were already full while others had
room, and 11,461 connections (4.4%) were never set up. Over TLS, such a connection never
finishes its handshake, so the step fails on setup rather than as silent connections.
p99 stayed under 4 ms at every step, and the server used at most 2.6 of its 16 CPUs.

Memory per connection, from step 1 to step 3:

| Profile | Per connection | Kernel | The server's own (anon) |
|---|---:|---:|---:|
| connections-1m | 4.70 KiB | 3.80 KiB | 0.90 KiB |
| connections-1m-tls | 7.56 KiB | 3.81 KiB | 3.76 KiB |

This agrees with an earlier count with idle connections at 16 workers, outside the
harness, of about 4.9 KB plain and 8 KB over TLS. That count broke it down as follows:

- The kernel's socket, about 3.9 KB.
- The shim's per-fd send records, 24 B times the number of workers.
- Over TLS, the AEAD contexts, about 1.9 KB.

A projection to the board's million from these slopes, not a measurement: plain about
4.5 GiB, and TLS about 7.2 GiB. The board's server has 64 CPUs, and so 64 workers, and
the send records add 24 B a connection for each worker past these 16. That's about
1.1 KiB more a connection, or about 5.6 and 8.3 GiB.

At 64 workers, `max_conns`'s default allows 1,048,576 connections, 4.9% more than the
million. That margin is close to the 4.4% of connections that weren't set up at the
limit here. So the million's step may fail on setup there, as 262,144 did here. Raising
`max_conns` in the entry costs no memory:

- `h2_key_index` is arithmetic on a key, and allocates nothing.
- The mail box's live-key table has `max_conns + 1 + h2_live_keys` entries, and with
  h2 on that sum is 2^20 at any `max_conns` (8 MiB, `calloc`'d, with pages committed as
  they're touched). A higher `max_conns` leaves fewer keys for h2 streams.
- The connection pool grows as connections are accepted.
- The timer table, which the entry sizes to `max_conns`, adds a cell when it first
  needs one.

`max_conns` must stay below 2^20 for the box to open.

### Rerun at `max_conns` 65,536 (2026-12-11)

The entry now sets `max_conns: 65536` (`ec327c47`), so `max_waiting` and the timer table
follow it. With h2 on, `h2_live_keys` is `min(max_conns * min(h2_max_streams, 256),
2^20 - 1 - max_conns)`, and at 65,536 the cap binds, not the product: 983,039 keys for
streams, about 15 for each connection if all were h2. At 16,384 it was 1,032,191. The
entry's h2 profiles hold far fewer connections than that, so h2 has enough. The image,
rebuilt from that commit, and the setup were the same, at about 02:30 UTC, and both
ramps ran to their caps with every connection set up, where the default's failed at
300,000 (37,856 silent) and at 262,144 (setup).

connections-1m, capped at 300,000:

| Step | Connections | Passed | p50 | p99 | CPU per request | Server memory |
|---:|---:|---|---:|---:|---:|---:|
| 1 | 1,024 | yes | 126 µs | 0.97 ms | 53.9 µs | 45 MiB |
| 2 | 101,024 | yes | 99 µs | 0.77 ms | 39.5 µs | 505 MiB |
| 3 | 201,024 | yes | 95 µs | 1.82 ms | 35.5 µs | 963 MiB |
| 4 | 300,000 | yes, the cap | 94 µs | 2.28 ms | 33.4 µs | 1,467 MiB |

The cap's other two windows gave p99s of 2.59 and 2.84 ms, at 33.3 and 33.5 µs a
request.

connections-1m-tls, capped at 262,144:

| Step | Connections | Passed | p50 | p99 | CPU per request | Server memory |
|---:|---:|---|---:|---:|---:|---:|
| 1 | 1,024 | yes | 145 µs | 1.24 ms | 63.3 µs | 51 MiB |
| 2 | 101,024 | yes | 115 µs | 1.30 ms | 47.9 µs | 789 MiB |
| 3 | 201,024 | yes | 113 µs | 2.82 ms | 43.2 µs | 1,527 MiB |
| 4 | 262,144 | yes, the cap | 112 µs | 3.24 ms | 40.4 µs | 2,046 MiB |

The cap's other two windows gave p99s of 3.70 and 3.62 ms, at 40.4 µs a request.

## Desktop run at goose-http cf909888, 2026-12-11

Every profile in `meta.json`, on the entry of `b6dbb845` (Plod `v0.5.16`) with its
roots' goose-http import pointed at goose-http's `cf909888` (`h2-head-cache`: `main`'s
`e12ededa` and the h2 head cache, the HTTP/3 head memo, and the file piece buffer),
as `github.com/kaitk/goose-http@cf9098885f74e9f704564250f05e8f8702c6e30e`. Plod
`v0.5.16` built against it unchanged. The image's build stage fetched goose-http at
`cf9098885f74e9f704564250f05e8f8702c6e30e` and no other goose-http, and every run used
that image. The setup was the baseline's above: Tiamat (AMD Ryzen 7 5800X3D, 8 cores,
16 threads) in WSL2 (kernel 6.18.58.1-microsoft-standard-WSL2, Ubuntu 26.04) under
Docker Desktop 29.8.2, HttpArena's `58f6174` through the harness container with a
`CACHE` of the run's own, 5 s runs, the harness's 4 threads, and the baseline's CPU
splits: server `0-3` and load `4-15`; for async-db, server `0-3`, Postgres `4-11`,
load `12-15`, `DB_THREADS=4`; for the gateway profiles, the baseline's split. Every
profile ran once (`RUNS=1`, 03:45-04:17 UTC), and those that moved more than 5% from
the baseline in any connection count ran again with `RUNS=3` (04:17-04:47 UTC);
baseline-h2c, at 5.0%, ran again with them. A row is the best of its runs, as the
harness keeps it; "Runs" says which. No other agent's compilers or load generators ran
during any of it (a sampler every 15 s).

| Profile | Connections | Runs | This run | Baseline | Change | Server CPU |
|---|---:|---:|---:|---:|---:|---:|
| baseline | 4,096 | 3 | 570 K | 562 K | +1.3% | 285% |
| pipelined | 4,096 | 1 | 5.47 M | 5.51 M | -0.8% | 277% |
| limited-conn | 4,096 | 3 | 315 K | 320 K | -1.6% | 243% |
| latency-1m | 1,024 | 1 | 199 K | 199 K | CPU +0.8% | 212% |
| latency-10k | 1,024 | 3 | 9,956 | 9,966 | CPU -13% | 30% |
| async | 32,000 | 3 | 279 K | 289 K | -3.5% | 262% |
| json-comp | 4,096 | 1 | 130 K | 127 K | +2.3% | 343% |
| json-comp | 16,384 | 1 | 97.0 K | 102 K | -4.9% | 196% |
| json-tls | 4,096 | 1 | 185 K | 192 K | -3.6% | 219% |
| 8gbit | 512 | 3 | 48.8 K | 48.7 K | CPU -9% | 130% |
| static-tls | 1,024 | 1 | 154 K | 154 K | 0% | 264% |
| async-db | 1,024 | 1 | 61.2 K | 59.9 K | +2.2% | 305% |
| baseline-h2 | 256 | 3 | 4.05 M | 4.13 M | -1.8% | 317% |
| baseline-h2 | 1,024 | 3 | 3.86 M | 3.98 M | -2.9% | 301% |
| static-h2 | 256 | 3 | 276 K | 207 K | +33% | 306% |
| static-h2 | 1,024 | 3 | 260 K | 201 K | +29% | 302% |
| baseline-h2c | 256 | 3 | 4.33 M | 4.45 M | -2.6% | 313% |
| baseline-h2c | 1,024 | 3 | 4.29 M | 4.42 M | -3.0% | 306% |
| baseline-h2c | 4,096 | 3 | 4.12 M | 4.24 M | -2.9% | 307% |
| json-h2c | 1,024 | 3 | 924 K | 797 K | +16% | 296% |
| json-h2c | 4,096 | 3 | 862 K | 772 K | +12% | 297% |
| baseline-h3 | 64 | 1 | 1.42 M | 1.40 M | +1.2% | 229% |
| static-h3 | 64 | 1 | 108 K | 107 K | +0.8% | 315% |
| echo-ws | 512 | 1 | 603 K | 607 K | -0.7% | 289% |
| echo-ws | 4,096 | 1 | 566 K | 553 K | +2.4% | 276% |
| echo-ws | 16,384 | 1 | 415 K | 401 K | +3.4% | 320% |
| echo-ws-pipeline | 512 | 1 | 8.93 M | 8.90 M | +0.3% | 282% |
| echo-ws-pipeline | 4,096 | 1 | 8.58 M | 8.56 M | +0.2% | 279% |
| echo-ws-pipeline | 16,384 | 1 | 5.50 M | 5.48 M | +0.3% | 253% |
| echo-ws-limited | 512 | 3 | 304 K | 286 K | +6.1% | 317% |
| echo-ws-limited | 4,096 | 3 | 306 K | 279 K | +9.6% | 243% |
| gateway-64 | 512 | 3 | 41.5 K | 40.0 K | +3.8% | 488%, all |
| gateway-64 | 1,024 | 3 | 21.7 K | 22.6 K | -4.0% | 409%, all |
| gateway-h3 | 64 | 1 | 67.2 K | 64.9 K | +3.5% | 525%, all |
| gateway-h3 | 256 | 1 | 61.8 K | 59.3 K | +4.2% | 520%, all |
| production-stack | 256 | 1 | 35.6 K | 35.4 K | +0.5% | 590%, all |
| production-stack | 1,024 | 1 | 29.7 K | 30.1 K | -1.3% | 597%, all |

The fixed-rate rows change in CPU per request (the server's CPU over the rate), which is
what they score on: latency-1m 11.5 µs, p99 4.4 ms (at the 200,000 a second the
desktop offers); latency-10k 32.6 µs, p99 1.4 ms; 8gbit 35.8 µs, p99 3.0 ms, at a rate
ratio of 0.975, which the harness warns makes its CPU not comparable, as the baseline's
0.974 was. Memory moved little, but static-h3's fell from 90 to 48 MiB.

What moved, and the changes since `v0.6.0` that bear on it:

- static-h2, +29-33%: the 128 KB file cache and the memo of missing compressed copies,
  the h2 head cache, the unindexed etag, length, and modified time, and the file piece
  buffer all touch this path; one run can't separate them.
- json-h2c, +12-16%: the h2 head cache (eight heads and eight requests kept per
  connection) and the unindexed fields.
- echo-ws-limited, +6-10%: each connection's upgrade request is parsed afresh, which
  the h1 field-block memo and `move_from` shorten; not measured apart.
- latency-10k's CPU per request, -13%, and 8gbit's, -9%: not attributed. 8gbit is TLS,
  where `cf909888` no longer decrypts through `t.wire` (goose-http's `8f2fb7da`).
- async, -3.5%: within its runs' spread, 239-279 K. The async never-early fix makes a
  delay end no sooner than asked, which can only lengthen it.
- baseline, limited-conn, and baseline-h2's first runs were 6-7% below the baseline;
  their 3 runs were within 3%. baseline-h2 and baseline-h2c stay 2-3% below, within the
  spread of baseline-h2c's 9 runs, 4.16-4.39 M.

Errors, all 2xx otherwise: async's 35,244-44,180 connect errors a run (32,000
connections against the VM's 28,232 ephemeral ports, as above); echo-ws-limited's
71-272 read errors a run; json-comp's 36 and 82; async-db's 88; echo-ws and
echo-ws-pipeline at 16,384, 2 and 1. The same kinds as the baseline's.

### Points lost against the board's leaders

The board is HttpArena's `site/data` at `58f6174`, the latest `main` on 2026-12-11,
scored with `scripts/gen_leaderboard_data.py`'s data and the board's own rules
(`site/content/docs/scoring/composite-score.md`): each profile's rate averaged over its
scored connection counts and normalized to its leader's 1,000, json-comp scaled by the
square of the smallest bytes per response over its own, the fixed-rate profiles by
their 0-100 score of CPU per request, p99, and mean, and weights of 0.5 for
latency-1m and latency-10k, json-comp and json-tls, and connections-1m and
connections-1m-tls. The leader is the best of the framework types (flagship,
emerging, experimental), standard or tuned. The committed `site/leaderboard/data.js`
is older (2026-11-16), so the data was generated afresh.

Plod's board numbers are from the `--save` run of 2026-10-24 (Plod `v0.5.9`, goose-http
`v0.5.12`) on HttpArena's 64-core machine; local numbers can't be compared with them, or
with the leaders', since the desktop gives the server 4 CPUs. So the estimate scales
Plod's board number by this run's change from the baseline (the average over
connection counts; CPU per request for the fixed-rate profiles) and scores that. It
assumes the board would see the same change, and it ignores whatever changed between
`v0.5.9` and `v0.6.0`.

| Profile | Board | Weight | Leader, public score | Plod on the board | Points now | Estimate | Lost, estimate |
|---|---|---:|---|---:|---:|---:|---:|
| async-db | Database | 1 | valk, 409 K | none | 0 | 0 | 1,000 |
| fortunes | Database | 1 | swerver (tuned), 282 K | not in the entry | 0 | 0 | 1,000 |
| unary-grpc | gRPC | 1 | mojo-http, 7.25 M | not in the entry | 0 | 0 | 1,000 |
| unary-grpc-tls | gRPC | 1 | mojo-http, 7.13 M | not in the entry | 0 | 0 | 1,000 |
| connections-1m | HTTP/1.1 | 0.5 | | not in the entry | 0 | 0 | 500 |
| connections-1m-tls | HTTP/1.1 | 0.5 | | not in the entry | 0 | 0 | 500 |
| async | HTTP/1.1 | 1 | sober, 2.91 M | 1.95 M | 672 | 649 | 351 |
| static-h2 | HTTP/2 | 1 | BT-YE, 1.64 M | 927 K | 565 | 741 | 259 |
| static-h3 | HTTP/3 | 1 | valk, 1.20 M | 923 K | 769 | 775 | 225 |
| baseline-h3 | HTTP/3 | 1 | valk, 8.65 M | 6.82 M | 789 | 798 | 202 |
| baseline-h2c | HTTP/2 | 1 | mojo-http, 16.4 M | 14.3 M | 870 | 846 | 154 |
| baseline-h2 | HTTP/2 | 1 | mojo-http, 16.4 M | 14.2 M | 869 | 849 | 151 |
| json-comp | HTTP/1.1 | 0.5 | valk, 1.35 M | 926 K | 744 | 737 | 131 |
| echo-ws-pipeline | WebSocket | 1 | valk, 65.4 M | 61.3 M | 937 | 940 | 60 |
| 8gbit | HTTP/1.1 | 1 | aegon, 100 | 89.8 | 898 | 940 | 60 |
| limited-conn | HTTP/1.1 | 1 | viltrum, 2.79 M | 2.68 M | 959 | 943 | 57 |
| json-tls | HTTP/1.1 | 0.5 | viltrum, 1.90 M | 1.79 M | 944 | 910 | 45 |
| echo-ws | WebSocket | 1 | valk, 4.33 M | 4.09 M | 944 | 957 | 43 |
| gateway-64 | Gateway | 1 | mojo-http + nginx, 326 K | 312 K | 957 | 966 | 34 |
| baseline | HTTP/1.1 | 1 | httparena-io_uring, 4.21 M | 4.02 M | 953 | 966 | 34 |
| latency-1m | HTTP/1.1 | 0.5 | aegon, 89.2 | 84.2 | 943 | 941 | 30 |
| latency-10k | HTTP/1.1 | 0.5 | Ruvel, 99.7 | 88.2 | 885 | 944 | 28 |
| echo-ws-limited | WebSocket | 1 | viltrum, 2.57 M | 2.36 M | 917 | 990 | 10 |
| production-stack | Gateway | 1 | libuvcpp, 231 K | 230 K | 996 | 993 | 7 |
| json-h2c | HTTP/2 | 1 | valk, 5.14 M | 4.61 M | 898 | 1,000 | 0 |
| gateway-h3 | Gateway | 1 | mojo-http + nginx, 206 K | 199 K | 965 | 1,000 | 0 |

The six rows at the top are coverage, not speed. async-db's is the cheapest: HttpArena
gave the database profiles their own category and CPU split on 2026-11-21 and reran
them only for a few entries, so the board has no async-db row for Plod, and the next
`--save` run brings one. Of the profiles the entry runs, where the points are, and
what bounds each here:

1. async, 351: the server used 2.6 of its 4 CPUs while the load generator lost
   35-44 K connections a run to the VM's ports; on this desktop the load, not the
   server, is the limit, so the board's own run is the better guide.
2. static-h2, 259 (435 on the board now): the server is near its 4 CPUs (3.0-3.1), so
   CPU per request.
3. static-h3, 225: the server at 3.1 of its 4 CPUs.
4. baseline-h3, 202: the server at 2.3 of its 4 CPUs, so the h3 load generator bounds
   it here.
5. baseline-h2c, 154, and 6. baseline-h2, 151: the server at 3.0-3.2 of its 4 CPUs.
7. json-comp, 131 (at weight 0.5): the server at 3.4 CPUs at 4,096 connections, and
   only 2.0 at 16,384, where read errors and a 1 s p99 appear. The score also squares
   the bytes per response against the field's smallest: Plod's 1,441 against 1,205
   (Galay) costs it a factor of 0.70, and the leader, valk, at 1,499, pays 0.65, so
   the gap to valk is rate, not size.
8. echo-ws-pipeline, 60, and 8gbit, 60: the server at 2.5-2.8 of its 4 CPUs;
   8gbit scores CPU per request, where this run's 9% less is worth about 40 points.

### Ephemeral ports on the desktop, 2026-12-11

The json-comp 16,384 and async rows above are bounded by the load generator, not the
server. The run kept `SKIP_TUNE=true`, so the Docker Desktop VM kept its
`ip_local_port_range` of 32768-60999, 28,232 ports, and gcannon's reconnect waves (a
connection that closes opens another) ran out of them: async's 35-44 K connect errors
a run, json-comp's 1 s p99 and 196% server CPU at 16,384.

With the range widened to 1024-65535 in the VM's host network namespace (a privileged
`--network host --pid host` container writing
`/proc/sys/net/ipv4/ip_local_port_range`; it lasts until the VM restarts), the same
`httparena-plod` image (the `cf909888` build, not rebuilt) and the same harness
settings, `RUNS=3`, 04:57-05:02 UTC, with no other agent's load running:

| Profile | Connections | Rate | p99 | Server CPU | Errors | Before |
|---|---:|---:|---:|---:|---|---|
| json-comp | 4,096 | 131 K | 53.9 ms | 289% | read 33-44 | 130 K, 343% (1 run) |
| json-comp | 16,384 | 127 K | 179 ms | 270% | read 56-68 | 97.0 K, p99 1.02 s, 196% |
| async | 32,000 | 198 K | 182 ms | 366% | none | 279 K, 262%, connect 35-44 K |

The json-comp 16,384 rate is 31% higher, with no CPU dip and no connect errors, and
within 3% of the 4,096 rate. async went the other way: with all 32,000 connections
connected, the server is at 3.7 of its 4 CPUs and the rate falls to 198 K (193-198 K a
run), so the earlier 279 K came from the connections that failed to connect and
overstated what the server does with 32,000 held. The estimate for async above rests
on that 279 K, so it is too high.

Desktop runs should widen the range first (`1024 65535`), and the VM's default makes
every row at 16,384 connections or more suspect.

### async's waits, 2026-12-11

A profile of the entry under async on the desktop (goose-http's task 074) put 91% of
the server's CPUs in the kernel, 76% in the responses' sends: loopback TCP under
Docker Desktop's netfilter and SELinux hooks, which a send pays for both ends.
goose-http and Plod took 6-9%, and the timer heap under 0.5%. A request costs one
send, one packet, and 0.05 `io_uring_enter` calls, so there was no call to drop. The
latency was the lever: at 500 connections a worker, the board's share for each of
its 64, goose-http's io_uring loop answered `/delay/10` at a mean of 15.0 ms, against
the leaders' 10.8-11.2 ms on the board, because its waits, counted in whole
milliseconds, ended in waves of 200 and more, whose responses went out in one
submission of about 3 ms.

goose-http `fe692e28` counts the waits in microseconds and waits for them to the
microsecond on io_uring, still never early. The entry as at Plod `f8634566`, with only
its import of goose-http rewritten, locally, the range at 1024-65535, `RUNS=3`,
06:17-06:21 UTC, server on CPUs 0-3, gcannon on 4-15 with 4 threads:

| goose-http | Rate a run | p99 | Server CPU | Errors |
|---|---|---|---|---|
| `2bfe701e` | 193 K, 195 K, 195 K | 188-198 ms | 363-367% | none |
| `2bfe701e` with the change | 267 K, 262 K, 275 K | 135-148 ms | 355-362% | none |

38% more on the desktop, where the 4 CPUs bound the rate. On the board's 64 CPUs the
rate is the connections over the latency, and goose-http's own test at 2,000
connections on 4 workers took the mean from 14.9 to 11.0 ms. The entry takes it with
goose-http's next release.

## fortunes on the desktop, 2026-12-11

The entry serves `/fortunes` (2026-12-11). Standard mode asks for "a real template
engine" that escapes HTML by default, with the template in a file of its own, and
neither Plod nor Goose's standard library has one. The route uses
[gooseneck](https://github.com/paulosuzart/gooseneck) (MIT), a Handlebars-style engine
in pure Goose, at commit `51534fb65fdae2af6d99a0988760d5d7a962bdc0`: it has no tags,
so the root files pin the commit. Its code was read in full at that commit before use:
Goose only, no C, no build hooks, no network access; the library reads files only for
`load_engine`'s template and partials. Its suites, examples, and CLI checks pass on
Goose `v2026.6` (its CI is on `v2026.3`).

The route queries the 200 rows on the `/async-db` pool, adds the profile's row, sorts
by `compare` on the messages' bytes, and renders `fortunes.hbs` through
`gooseneck::render_into` with a typed context, `{{message}}` escaping each message.
The template is in the binary through `embed_file`, compiled into an engine once
before the workers start, which each worker copies as a global. A gooseneck engine
can't be a field of `App`: its arrays are variable-size, and Goose then refuses a
reference to the resizable pool after it. gooseneck's typed context takes a message
as `const u8[:]`, not `u8[..256]`, so the rows' text goes into one buffer per request
and the messages are slices of it.

HttpArena's `validate.sh` at `58f6174`, with the entry's tests narrowed to fortunes
and its roots' goose-http import at `main`'s `30ba36fa1131dd94f658857b7a3db5dd8b62fc98`
(Plod `v0.5.16`): 6 passed, 0 failed; a 24,948-byte page with 202 `<tr>`, the header
row included.

The profile with `RUNS=3`, 05:24-05:29 UTC, on that build, with the async-db split:
server `0-3`, Postgres `4-11`, load `12-15`, `DB_THREADS=4`, 1,024 connections,
Tiamat as in the desktop run above, no other agent's compilers or load generators
running: 19.9 K requests a second (19.9 K, 19.9 K, 19.6 K), p99 70-102 ms, at 290%
server CPU and 48 MiB, every answer 2xx, with 70-77 read errors a run.

On the board, HttpArena's `site/data` at `58f6174`, swerver (tuned) leads with 282 K
at 3,265% CPU on the 64-core machine, then valk at 260 K. The desktop gives the server
4 CPUs, so the rates don't compare; by rate per CPU, the leader does 8.6 K a CPU there
and Plod 6.9 K here, a rough comparison across machines. The fortunes row in "Points
lost against the board's leaders" stays at 1,000 until a `--save` run puts Plod on the
board.

### goose-template in place of gooseneck, 2026-12-11

gooseneck spent about 30% of the route's cycles: it turns the context into a JSON
document on every render, then evaluates each slot against it and escapes a byte at a
time. The entry now renders `fortunes.hbs` through
[goose-template](https://github.com/kaitk/goose-template), at commit `b8f659c`: a
Handlebars engine of its own repository, Goose only, which parses the template once and
renders from the typed context in place, escaping by runs. Its output matches
handlebars.js 4.7.8 for what it supports. `load_database` stops the server if the
template doesn't parse.

On Enkidu, a Ryzen 7 PRO 6850U under WSL2, HttpArena `58f6174`, the async-db split
(server `0-3`, Postgres `4-11`, load `12-15`, `DB_THREADS=4`), 1,024 connections, 5 s
runs, the builds alternated, every image with Plod at `main`'s `6332d81d` and
goose-postgres `v0.0.13`, since the entry's `plod.grpc` isn't in a tag yet:

| Build | Runs | p99 | Cycles / request | Instructions / request |
|---|---|---|---:|---:|
| gooseneck | 12.7 / 13.5 / 13.8 K | 110-124 ms | 1.01 M | 1.98 M |
| goose-template | 14.9 / 15.7 / 15.2 K (+12%) | 105-138 ms | 835 K (-17%) | 1.39 M |
| swerver (tuned) | 18.5 / 18.0 / 14.8 K 2xx, 78-83% of answers 5xx | 30-36 ms | | |

Every Plod answer was 2xx. The render is now 17% of the cycles, against gooseneck's
29%; `pg_drive` is 32%, the quadratic scan goose-postgres fixed after `v0.0.13`, and
the sort 8%. HttpArena's `validate.sh`, narrowed to fortunes: 6 passed, a 24,754-byte
page with 202 `<tr>`.

goose-template as a package costs nothing against the same file in the entry's own
directory: Goose writes the same C for both, but for the file names its checks
report, and in one session, alternated, the package did 17.3 / 17.4 / 17.4 K and the
copy 17.1 / 17.2 / 16.9 K.

The entry declares goose-template at its first tag, `v0.0.1`, whose code is the commit above's, and
goose-postgres at `v0.0.14`, which has the fix for the quadratic scan (2026-12-11).
With that fix, in a later session on the same split, the goose-template image did
23.4 / 23.0 / 23.6 K, p99 65-69 ms, every answer 2xx: about a third more than the
same image on `v0.0.13`, though across sessions. At these pins, with Plod at `main`'s
`0e9034e9`, `validate.sh` narrowed to async-db and fortunes: 9 passed, 0 failed.

### stable_sort for the messages, 2026-12-11

The sort was 8.7% of the route's cycles, kernel included. Postgres returns the rows
in id order, which by message is 12 unordered rows and then two long sorted runs,
`Adage #13` to `#99` and `#100` to `#200`. `sort` checks only whether the whole input
is one run, so it made 1,521 comparisons; `stable_sort`, a natural merge sort, merges
the runs in 543. In isolation, on these 201 rows, the sort took 2,600-2,767 ns
against 8,951-9,410 ns. On shuffled rows `stable_sort` is about 5% slower, so the gain
is this data's. The entry keeps std `compare`, whose cost per byte is in
`docs/goose-findings.md`.

On Enkidu, a Ryzen 7 PRO 6850U under WSL2 (kernel 6.18.58.1), HttpArena `58f6174`,
the async-db split (server `0-3`, Postgres `4-11`, load `12-15`, `DB_THREADS=4`),
1,024 connections, 5 s runs, 3 rounds with the builds alternated, both images with
Plod at `main`'s `92dd3b07` (the entry's `plod.grpc` isn't in a tag yet):

| Build | Runs | p99 | Server CPU |
|---|---|---|---|
| `sort` (`92dd3b07`) | 24.6 / 24.4 / 23.9 K | 64-68 ms | 322-325% |
| `stable_sort` | 26.3 / 26.3 / 26.2 K (+7.7%, medians) | 54-61 ms | 324-329% |

Every answer was 2xx. `validate.sh` narrowed to fortunes: 6 passed, 0 failed, the
same 24,754-byte page.

## Routes for more profiles

Routes for profiles the entry doesn't subscribe to yet, on the branch `entry-routes`
until HttpArena's harness validates them (2026-12-10, HttpArena at `58f6174`):

- fortunes: served through goose-template ("goose-template in place of gooseneck",
  above).
- unary-grpc and unary-grpc-tls: `POST /benchmark.BenchmarkService/GetSum` reads the
  SumRequest and writes the SumReply with `plod.protobuf`, and sends `grpc-status: 0`
  in the trailers; a bad frame or message gets `grpc-status: 3` in the head.
  `test/httparena/grpc_sum.goose` runs the route over HTTP/1.1, where the trailers end
  the chunked body. Built in WSL against goose-http `f0de85d4` (`main`, with h2
  response trailers) and Plod's `main`, through a root outside the repository: curl
  got the sum and `grpc-status: 0` over h2 with ALPN on 8443 and h2c on 8082, and
  h2load's 20,000 calls at `-m 100` each answered 2xx. `validate.sh` passed both
  profiles at goose-http's `main` ("unary-grpc on the desktop, 2026-12-11", below).
  Before subscribing: a Plod release with `plod.protobuf` and a goose-http release
  with h2 trailers and h2c on 8080, both after the entry's pins, which move to them.
  The profile's standard rules ask for "the standard gRPC library for the language",
  and Goose has none: whether Plod's codec and the route count as that is HttpArena's
  call on review.
- json, the round trip that HttpArena's pull request #1937 proposes, not merged:
  `POST /json` parses any document into the json module's tree and writes it back
  with `plod::json`. `test/httparena/json_round_trip.goose` runs it; the pull
  request's `scripts/validate-json.py` (`4e6b33f2`) passed all 17 checks against the
  build above, the 1 MiB body included. Before subscribing: the profile merged, the
  pins moved as for gRPC (the entry imports `plod.protobuf`), and `validate.sh`.
  HttpArena's `58f6174` has no json profile to validate it with.

### unary-grpc on the desktop, 2026-12-11

The entry of `entry-routes` on Plod's `f8634566`, with its roots' imports pointed at
goose-http's `main`, `2bfe701e` (h2 trailers, and h2c with prior knowledge on every
plaintext HTTP/1.1 port), and at Plod's `main`, which has `plod.protobuf`, in a copy
outside the repository, `meta.json` there listing baseline and the two gRPC profiles.
The image's build stage fetched goose-http at
`2bfe701e075bc61463b8ab84a5577d6c64f85d38` and Plod at
`f86345664f4fae0c85c05508a92922448f7757da`. Tiamat (AMD Ryzen 7 5800X3D, 8 cores, 16
threads) in WSL2 (kernel 6.18.58.1-microsoft-standard-WSL2, Ubuntu 26.04) under Docker
Desktop 29.8.2, HttpArena's `58f6174` through the harness container with a `CACHE` of
the run's own.

`validate.sh` (05:16-05:18 UTC): 31 passed, 0 failed. Over h2c on 8080 and over h2 by
ALPN on 8443, GetSum answered two random pairs each; the TLS listener served the
mounted certificate with TLS 1.3, `TLS_AES_128_GCM_SHA256`, and ALPN `h2`, and refused
every obsolete protocol and weak cipher probed. Rebased onto `5cf98949` (fortunes,
through gooseneck), with Plod's import at that commit, it passed the same 31 again
(05:46-05:48 UTC).

At the entry's own pins, Plod `v0.5.16` and goose-http `v0.6.0`, the entry doesn't
build: `app.goose` imports `plod.protobuf`, which `v0.5.16` doesn't have.

On Plod `v0.5.17`, goose-http `v0.6.1`, goose-tls `v0.0.8`, and goose-postgres
`v0.0.12`, the entry builds at its own pins, and `meta.json` lists unary-grpc,
unary-grpc-tls, connections-1m, and connections-1m-tls, and opts into the resilience
suite (2026-12-11). `validate.sh` at HttpArena's `58f6174`, every listed profile, on
Tiamat in WSL2 under Docker Desktop 29.8.2 through the harness container, with
`H2LOAD_H3_IMAGE=h2load-h3:local` for the h3 checks: 165 passed, 0 failed. goose-postgres
`v0.0.12` declares goose-http `v0.6.0`, so the build warns that `pg` needs `v0.6.0`.

`FRAMEWORKS=plod PROFILES="unary-grpc unary-grpc-tls" SERVER_CPUS=0-3 LOAD_CPUS=4-15
RUNS=3 bench/httparena.sh run`, the harness's h2load with 4 threads, 5 s runs,
05:30-05:36 UTC, with no other agent's compilers or load generators running when it
started. A row is the harness's best of 3; every response was 2xx. The leader is the
framework league's on the public board (HttpArena's `site/leaderboard/data.js` on
`main`, 2026-12-11), on HttpArena's 64-core machine, so the rates don't compare:

| Profile | Connections | Rate | Runs' spread | Server CPU | Memory | Board leader |
|---|---:|---:|---:|---:|---:|---|
| unary-grpc | 256 | 1.84 M | 1.81-1.86 M | 310% | 26 MiB | aegon, 7.10 M at 3,310% |
| unary-grpc | 1,024 | 1.79 M | 1.81-1.84 M | 309% | 53 MiB | aegon, 7.03 M at 3,348% |
| unary-grpc-tls | 256 | 1.76 M | 1.75-1.78 M | 307% | 27 MiB | aegon, 6.88 M at 3,419% |
| unary-grpc-tls | 1,024 | 1.66 M | 1.66-1.70 M | 308% | 58 MiB | aegon, 6.85 M at 3,522% |

The spread is h2load's own rate for each run; the harness's best counts the 2xx over
the run's duration, slightly lower. The server sat at 3.1 of its 4 CPUs in every run.
By rate per CPU, aegon does 194-215 K a CPU there and Plod 540-590 K here, a rough
comparison across machines.

## Final desktop run, Plod v0.5.17

The entry as submitted: Plod's `d318840d`, at Plod `v0.5.17`, goose-http `v0.6.1`,
goose-tls `v0.0.8`, and goose-postgres `v0.0.12`, which the fork's `plod-v0.5.17`
(`d21522cce`) carries unchanged in `frameworks/plod` on HttpArena's `main`, still
`58f6174`. `validate.sh` on that branch, through `bench/httparena.sh validate` in the
harness container with `H2LOAD_H3_IMAGE=h2load-h3:local`: 165 passed, 0 failed
(2026-12-11, 07:31-07:34 UTC). Every profile in `meta.json` passed, so it lists them
all.

Tiamat (AMD Ryzen 7 5800X3D, 8 cores, 16 threads) in WSL2 (kernel
6.18.58.1-microsoft-standard-WSL2, Ubuntu 26.04) under Docker Desktop 29.8.2, through
the harness container with a `CACHE` of the run's own, 5 s runs, the harness's 4
threads, with the VM's `ip_local_port_range` at `1024 65535`, checked from a
`--network host` container before each chunk (it held throughout). The CPU splits are
the baseline's: server `0-3` and load `4-15`; async-db and fortunes server `0-3`,
Postgres `4-11`, load `12-15`, `DB_THREADS=4`; the gateway profiles server `0-3`,
proxy and edge `4-7`, auth `8-9`, cache and Postgres `10-11`, load `12-15`.
connections-1m and connections-1m-tls ran on a copy of the harness with the
rehearsal's host profile ("connections-1m rehearsal on the desktop", above), capped
at 300,000 and 262,144, server on `0-15`. Every profile ran once (07:34-08:05 UTC),
and those more than 5% from the 2026-12-11 records below in a rate or a score
metric ran again with 3 runs (08:05-08:57 UTC); a row is the harness's best. No other
agent's compilers or load generators ran when a chunk started, in WSL or in the
Docker VM.

The record is the latest of 2026-12-11 for each profile: "Desktop run at goose-http
cf909888"; for json-comp, "Ephemeral ports"; for async, "async's waits" (goose-http
with microsecond waits, which `v0.6.1` has); fortunes and unary-grpc, their own
sections; connections-1m, "Rerun at `max_conns` 65,536". The leader is the public
board's, from "Points lost against the board's leaders", on HttpArena's 64-core
machine, so its rates don't compare with these.

| Profile | Connections | Runs | Now | Record | Change | Server CPU | Errors | Board leader |
|---|---:|---:|---:|---:|---:|---:|---|---|
| baseline | 4,096 | 1 | 548 K | 570 K | -3.9% | 273% | none | httparena-io_uring, 4.21 M |
| pipelined | 4,096 | 1 | 5.35 M | 5.47 M | -2.2% | 271% | none | apex-tuned, 59.5 M (reference) |
| limited-conn | 4,096 | 3 | 313 K | 315 K | -0.5% | 230% | none | viltrum, 2.79 M |
| latency-1m | 1,024 | 3 | 11.2 µs, p99 3.5 ms | 11.5 µs, p99 4.4 ms | -2.9% | 203% | none | aegon, 89.2 |
| latency-10k | 1,024 | 3 | 32.2 µs, p99 1.2 ms | 32.6 µs, p99 1.4 ms | -1.1% | 29% | none | Ruvel, 99.7 |
| async | 32,000 | 1 | 266 K | 275 K | -3.3% | 360% | none | sober, 2.91 M |
| json-comp | 4,096 | 1 | 125 K | 131 K | -4.3% | 265% | read 53 | valk, 1.35 M |
| json-comp | 16,384 | 1 | 124 K | 127 K | -2.6% | 263% | read 60 | |
| json-tls | 4,096 | 1 | 183 K | 185 K | -1.2% | 218% | none | viltrum, 1.90 M |
| 8gbit | 512 | 3 | 36.1 µs, p99 3.1 ms | 35.8 µs, p99 3.0 ms | +0.9% | 136% | none | aegon, 100 |
| static-tls | 1,024 | 1 | 152 K | 154 K | -1.4% | 262% | none | aegon, 1.26 M (reference) |
| async-db | 1,024 | 1 | 60.7 K | 61.2 K | -0.8% | 309% | read 82 | valk, 409 K |
| fortunes | 1,024 | 1 | 19.8 K | 19.9 K | -0.6% | 277% | read 77 | swerver (tuned), 282 K |
| baseline-h2 | 256 | 3 | 4.45 M | 4.05 M | +9.8% | 305% | none | mojo-http, 16.4 M |
| baseline-h2 | 1,024 | 3 | 4.26 M | 3.86 M | +10% | 301% | none | |
| static-h2 | 256 | 3 | 270 K | 276 K | -2.2% | 301% | none | BT-YE, 1.64 M |
| static-h2 | 1,024 | 3 | 254 K | 260 K | -2.5% | 290% | none | |
| baseline-h2c | 256 | 3 | 4.80 M | 4.33 M | +11% | 312% | none | mojo-http, 16.4 M |
| baseline-h2c | 1,024 | 3 | 4.71 M | 4.29 M | +9.7% | 298% | none | |
| baseline-h2c | 4,096 | 3 | 4.51 M | 4.12 M | +9.4% | 295% | none | |
| json-h2c | 1,024 | 1 | 899 K | 924 K | -2.7% | 278% | none | valk, 5.14 M |
| json-h2c | 4,096 | 1 | 847 K | 862 K | -1.7% | 272% | none | |
| unary-grpc | 256 | 1 | 1.90 M | 1.84 M | +3.1% | 301% | none | mojo-http, 7.25 M |
| unary-grpc | 1,024 | 1 | 1.86 M | 1.79 M | +3.9% | 295% | none | |
| unary-grpc-tls | 256 | 1 | 1.83 M | 1.76 M | +3.8% | 299% | none | mojo-http, 7.13 M |
| unary-grpc-tls | 1,024 | 1 | 1.70 M | 1.66 M | +2.2% | 295% | none | |
| baseline-h3 | 64 | 1 | 1.40 M | 1.42 M | -1.7% | 232% | none | valk, 8.65 M |
| static-h3 | 64 | 1 | 108 K | 108 K | 0% | 232% | none | valk, 1.20 M |
| echo-ws | 512 | 3 | 611 K | 603 K | +1.3% | 299% | none | valk, 4.33 M |
| echo-ws | 4,096 | 3 | 589 K | 566 K | +4.0% | 285% | none | |
| echo-ws | 16,384 | 3 | 475 K | 415 K | +14% | 260% | read 4, one run | |
| echo-ws-pipeline | 512 | 3 | 9.11 M | 8.93 M | +2.1% | 300% | none | valk, 65.4 M |
| echo-ws-pipeline | 4,096 | 3 | 8.72 M | 8.58 M | +1.6% | 292% | none | |
| echo-ws-pipeline | 16,384 | 3 | 7.00 M | 5.50 M | +27% | 267% | read 2, one run | |
| echo-ws-limited | 512 | 3 | 305 K | 304 K | +0.2% | 247% | read 98-124 | viltrum, 2.57 M |
| echo-ws-limited | 4,096 | 3 | 294 K | 306 K | -3.8% | 241% | read 69-77 | |
| gateway-64 | 512 | 3 | 42.3 K | 41.5 K | +1.8% | 494%, all | none | mojo-http + nginx, 326 K |
| gateway-64 | 1,024 | 3 | 37.1 K | 21.7 K | +71% | 470%, all | none | |
| gateway-h3 | 64 | 1 | 67.2 K | 67.2 K | 0% | 525%, all | none | mojo-http + nginx, 206 K |
| gateway-h3 | 256 | 1 | 61.0 K | 61.8 K | -1.3% | 523%, all | none | |
| production-stack | 256 | 1 | 35.4 K | 35.6 K | -0.7% | 649%, all | none | libuvcpp, 231 K |
| production-stack | 1,024 | 1 | 30.3 K | 29.7 K | +2.0% | 635%, all | none | |

The fixed-rate rows give CPU per request, which their score weighs most, with p99; the
change is CPU per request's. Their first runs moved more in p99 (latency-1m 6.8 ms,
latency-10k 2.7 ms, 8gbit 4.9 ms) than their 3 runs did. 8gbit's rate ratio was
0.976, under the harness's threshold for comparable CPU, as the records' was. Every
answer counted was 2xx.

connections-1m, capped at 300,000, and connections-1m-tls, capped at 262,144, every
step passing with every connection set up; the row is the harness's best of 3 ramps
at the cap, against the `max_conns` 65,536 rerun:

| Profile | At the cap | CPU per request | p50 | p99 | Server memory | Per connection | Server CPU | Record |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| connections-1m | 300,000 | 32.3 µs | 92 µs | 2.18 ms | 1,289 MiB | 4.24 KiB | 155% | 33.4 µs, p99 2.28 ms, 1,467 MiB, 4.70 KiB |
| connections-1m-tls | 262,144 | 39.4 µs | 109 µs | 2.48 ms | 1,867 MiB | 7.10 KiB | 317% | 40.4 µs, p99 3.24 ms, 2,046 MiB, 7.56 KiB |

Per connection is the memory from step 1 to step 3 over the 200,000 connections
between them, as in the rehearsal. The board scores the profiles at a million held on
64 CPUs, which this machine can't hold, so there is no score here; the board's
leader on both is aegon, 100.0 and 99.9 of 100 (25.9 and 30.7 µs a request, 4,535 and
5,222 MiB at the million, p99 71 and 94 µs).

What moved more than 5%, none of it attributed by a measurement:

- baseline-h2 and baseline-h2c, +9-11% in 3 runs: goose-http `v0.6.1` against the
  record's `cf909888`.
- echo-ws and echo-ws-pipeline at 16,384, +14% and +27%, and gateway-64 at 1,024,
  +71%: the records ran with the VM's 28,232 ephemeral ports, which "Ephemeral ports"
  found make every row at 16,384 connections or more suspect; gateway-64's proxy opens
  its own upstream connections besides the load's. These are the first runs of those
  rows with the range widened.
- connections-1m's memory, 12% less at the cap and 10% less a connection (TLS 9% and
  6%), and the TLS ramp's p99, 3.24 to 2.48 ms.

## Desktop run, Plod v0.5.18

The entry of `40ef3943`, at Plod `v0.5.18`, goose-http `v0.6.3`, goose-postgres
`v0.0.15`, goose-template `v0.0.1`, goose-compress `v0.1.6`, goose-hash `v0.0.6`, and
goose-tls `v0.0.8`, which the fork's `plod-v0.5.18` (`98399a03d`) carries unchanged in
`frameworks/plod` on HttpArena's `main`, still `58f6174`, so the harness, the load
generators, and the profiles are those of "Final desktop run, Plod v0.5.17", above.
`validate.sh` on that branch, with `H2LOAD_H3_IMAGE=h2load-h3:local`: 165 passed, 0
failed (2026-12-11, 20:46-20:48 UTC), so `meta.json` keeps every profile.

The setup was that run's: Tiamat in WSL2 under Docker Desktop 29.8.2, the harness
container with a `CACHE` of the run's own and `HTTPARENA_COMMIT` at the fork's commit,
5 s runs, 4 load threads, the same CPU splits, and the VM's `ip_local_port_range` at
`1024 65535`, checked before each profile (it held). Each profile ran on its own while
no other agent's build or measurement ran. Every profile ran 3 times (20:48-21:57
UTC). Profiles whose runs overlapped the v0.5.17 run's ran 2 more times (22:00-22:28
UTC). A row is the harness's best of all its runs, and the range is each run's rate.
"Before" is the v0.5.17 run's row, one run where it shows no range.

| Profile | Connections | Runs | Now | Range | Before | Change |
|---|---:|---:|---:|---:|---:|---:|
| baseline | 4,096 | 5 | 573 K | 545-573 K | 548 K | +4.5% |
| pipelined | 4,096 | 3 | 6.10 M | 5.94-6.10 M | 5.35 M | +14% |
| limited-conn | 4,096 | 5 | 315 K | 297-315 K | 313 K (294-313 K) | +0.6% |
| latency-1m | 1,024 | 5 | 11.2 µs, p99 2.8 ms | 11.2-11.3 µs | 11.2 µs, p99 3.5 ms | -0.1% |
| latency-10k | 1,024 | 5 | 31.9 µs, p99 1.3 ms | 31.6-32.7 µs | 32.2 µs, p99 1.2 ms | -1.2% |
| async | 32,000 | 5 | 271 K | 260-271 K | 266 K | +1.9% |
| json-comp | 4,096 | 3 | 147 K | 143-147 K | 125 K | +17% |
| json-comp | 16,384 | 3 | 142 K | 135-141 K | 124 K | +14% |
| json-tls | 4,096 | 3 | 193 K | 189-193 K | 183 K | +5.7% |
| 8gbit | 512 | 5 | 34.7 µs, p99 4.6 ms | 34.2-36.0 µs | 36.1 µs, p99 3.1 ms | -4.0% |
| static-tls | 1,024 | 5 | 152 K | 147-152 K | 152 K | 0% |
| async-db | 1,024 | 5 | 62.7 K | 60.9-62.7 K | 60.7 K | +3.3% |
| fortunes | 1,024 | 3 | 42.8 K | 41.5-42.8 K | 19.8 K | +116% |
| baseline-h2 | 256 | 3 | 4.70 M | 4.67-4.70 M | 4.45 M (4.42-4.45 M) | +5.6% |
| baseline-h2 | 1,024 | 3 | 4.54 M | 4.46-4.54 M | 4.26 M (4.16-4.26 M) | +6.5% |
| static-h2 | 256 | 3 | 313 K | 311-313 K | 270 K (258-270 K) | +16% |
| static-h2 | 1,024 | 3 | 295 K | 286-295 K | 254 K (245-254 K) | +16% |
| baseline-h2c | 256 | 3 | 5.02 M | 4.92-5.02 M | 4.80 M (4.72-4.80 M) | +4.4% |
| baseline-h2c | 1,024 | 3 | 5.02 M | 4.89-5.02 M | 4.71 M (4.64-4.71 M) | +6.5% |
| baseline-h2c | 4,096 | 3 | 4.84 M | 4.57-4.84 M | 4.51 M (4.41-4.51 M) | +7.4% |
| json-h2c | 1,024 | 3 | 937 K | 913-937 K | 899 K | +4.2% |
| json-h2c | 4,096 | 3 | 877 K | 860-877 K | 847 K | +3.5% |
| unary-grpc | 256 | 3 | 2.36 M | 2.31-2.36 M | 1.90 M | +24% |
| unary-grpc | 1,024 | 3 | 2.25 M | 2.19-2.25 M | 1.86 M | +21% |
| unary-grpc-tls | 256 | 3 | 2.21 M | 2.18-2.21 M | 1.83 M | +21% |
| unary-grpc-tls | 1,024 | 3 | 2.06 M | 2.02-2.06 M | 1.70 M | +21% |
| baseline-h3 | 64 | 5 | 1.44 M | 1.38-1.44 M | 1.40 M | +3.4% |
| static-h3 | 64 | 3 | 136 K | 136-136 K | 108 K | +26% |
| echo-ws | 512 | 5 | 609 K | 581-609 K | 611 K (597-611 K) | -0.3% |
| echo-ws | 4,096 | 5 | 588 K | 564-588 K | 589 K (578-589 K) | -0.2% |
| echo-ws | 16,384 | 5 | 472 K | 458-472 K | 475 K (460-475 K) | -0.6% |
| echo-ws-pipeline | 512 | 5 | 9.06 M | 8.91-9.06 M | 9.11 M (8.91-9.11 M) | -0.5% |
| echo-ws-pipeline | 4,096 | 5 | 8.72 M | 8.42-8.72 M | 8.72 M (8.50-8.72 M) | 0% |
| echo-ws-pipeline | 16,384 | 5 | 6.69 M | 6.51-6.69 M | 7.00 M (6.61-7.00 M) | -4.5% |
| echo-ws-limited | 512 | 5 | 303 K | 296-303 K | 305 K (297-305 K) | -0.7% |
| echo-ws-limited | 4,096 | 5 | 297 K | 280-297 K | 294 K (288-294 K) | +1.0% |
| gateway-64 | 512 | 5 | 42.9 K | 40.8-42.9 K | 42.3 K (39.7-42.3 K) | +1.3% |
| gateway-64 | 1,024 | 5 | 36.8 K | 34.3-36.8 K | 37.1 K (35.5-37.1 K) | -0.9% |
| gateway-h3 | 64 | 5 | 68.1 K | 61.1-68.1 K | 67.2 K | +1.4% |
| gateway-h3 | 256 | 5 | 62.5 K | 61.0-62.5 K | 61.0 K | +2.4% |
| production-stack | 256 | 5 | 36.0 K | | 35.4 K | +1.8% |
| production-stack | 1,024 | 5 | 31.1 K | | 30.3 K | +2.7% |

The fixed-rate rows give CPU per request, with each run's range from its CPU, and
the change is CPU per request's. 8gbit's best run had a rate ratio of 0.956, under the
harness's threshold for comparable CPU (the v0.5.17 run's was 0.976). Every answer
counted was 2xx. Read errors were as before, but fortunes had 163-171 a run, against
77.

connections-1m, capped at 300,000 on the rehearsal's harness copy rebuilt on the fork's
commit, best of 3 ramps, every step passing with every connection set up: 32.3 µs a
request, p50 92 µs, p99 2.55 ms, 1,299 MiB, 4.24 KiB a connection from step 1 to
step 3. The v0.5.17 run had 32.3 µs, p99 2.18 ms, 1,289 MiB, and 4.24 KiB, so nothing
changed. connections-1m-tls's first attempt was stopped at step 3 (201,024
connections, p99 2.08 ms, passing) when the session's shell was stopped for low host
memory. It was rerun once Windows had 14 GB free (22:29-22:37 UTC), capped at
262,144, best of 3 ramps, every step passing with every connection set up: 40.2 µs a
request (40.2-42.2 µs over the ramps), p50 109 µs, p99 2.86 ms, 1,876 MiB, 7.10 KiB a
connection. The v0.5.17 run had 39.4 µs, p99 2.48 ms, 1,867 MiB, and 7.10 KiB: the
+2.1% is within the spread.

What moved more than the spread (the ranges don't overlap):

- fortunes, +116%: goose-postgres's fix for the quadratic scan, goose-template in place
  of gooseneck, and `stable_sort` ("fortunes on the desktop", above). Each was measured
  apart on Enkidu.
- unary-grpc and unary-grpc-tls, +21-24%: goose-http's fix for literal route segments,
  which gave unary-grpc +30% in goose-http's own measurement.
- static-h3, +26%, and static-h2, +16%: goose-http's inotify-kept file checks
  (`serve_cached` with statx) where every request had checked the file. For static-h3,
  also the h3 send queue of 256 datagrams. Not measured apart here.
- json-comp, +14-17%; pipelined, +14%; baseline-h2 and baseline-h2c, +4-7%; json-tls,
  +5.7%; json-h2c, +4%: goose-http `v0.6.1` to `v0.6.3`, not attributed.

The rest is within the spread of 5 runs. HttpArena didn't change, so it explains none
of it.

Points, estimated as "Points lost against the board's leaders" does:
- Each profile's estimate from the v0.5.17 run is scaled by now's change from it,
  averaged over connection counts and capped at 1,000.
- The fixed-rate rows move about 4.5 points for each 1% of CPU per request.
- The gains are about +620 points, +510 of them from the rows whose change is beyond
  the spread: static-h3 +203, static-h2 +116, baseline-h2c +57, json-comp +57 (at
  weight 0.5), baseline-h2 +56, and json-tls +25.
- fortunes, the two gRPC profiles, async-db, and connections-1m have no board number
  for Plod to scale, so they get no estimate until a `--save` run.

### A route rejected at its first byte, 2026-12-12

After goose-http `v0.6.3`'s router change, a profile of unary-grpc still put the
router at about 16% of the server's cycles: `GetSum` is the 19th route the entry
tries, and each route before it was a call to `plod::on`, and the `/json` scope's
`narrowed` scanned the request's 26-byte first segment before comparing a byte.
`plod::route_before_body` and `plod::scope` now check inline, before that call,
whether the bytes after the path's and the pattern's first `/` differ; a pattern with
a parameter there, an escape in the path, and a path or pattern of one byte go on to
the full match. Every route table gains, not just this entry's: a route whose path
differs at its first byte costs a compare. No API change, no setting.

Tiamat in WSL2 (kernel 6.18.58.1), Ubuntu 26.04, Docker Desktop, HttpArena's fork
commit `98399a03` through `bench/httparena.sh` at Plod `ccbf4b5d`, the entry
importing Plod `v0.5.18` (before) or `bab4eb5c`, `v0.5.18` with this change (after),
both over goose-http `v0.6.3`. Server on CPUs 0-3, load on 4-15 with 4 threads, 5 s
runs, one run a session (RUNS=1, cooldowns 3 s), the variants alternated: 5 rounds on
the gRPC profiles, 3 on the controls. Rates are each run's 2xx over h2load's elapsed
time, or gcannon's throughput for baseline.

| Profile | Connections | Before | After | Change |
|---|---:|---|---|---:|
| unary-grpc | 256 | 2.372-2.414 M | 2.632-2.651 M | +10.3% |
| unary-grpc | 1,024 | 2.325-2.348 M | 2.539-2.565 M | +9.2% |
| unary-grpc-tls | 256 | 2.254-2.312 M | 2.508-2.517 M | +9.9% |
| unary-grpc-tls | 1,024 | 2.120-2.140 M | 2.310-2.365 M | +9.7% |
| baseline (control) | 4,096 | 558-562 K | 557-565 K | +0.3% |
| json-h2c (control) | 1,024 | 958-978 K | 981-998 K | +1.9% |
| json-h2c (control) | 4,096 | 898-908 K | 889-915 K | +0.1% |

`perf stat -a -C 0-3`, 2 s of the first connection count's run, per request, user and
kernel together (windows that missed the load left out):

| Profile | Cycles before | Cycles after | Instructions before | Instructions after |
|---|---:|---:|---:|---:|
| unary-grpc, 256 | 6,971 | 6,305 (-9.6%) | 12,150 | 10,608 (-12.7%) |
| unary-grpc-tls, 256 | 7,294 | 6,627 (-9.1%) | 12,458 | 10,991 (-11.8%) |
| json-h2c, 1,024 | 16,353 | 16,002 (-2.1%) | 32,825 | 32,601 (-0.7%) |
| baseline, 4,096 | 30,635 | 30,515 | 24,204 | 24,072 |

The gRPC ranges don't overlap and no control lost, so the change is kept. Moving
`GetSum` earlier in the entry, the fallback, wasn't needed. goose-http's
`http::is_routable`, which reads the whole path once a request (4.3% of cycles in the
earlier profile), is untouched.

## Desktop run, Plod v0.5.19 (2026-12-12)

The entry at `3643cf84` (Plod `v0.5.19`, goose-http `v0.6.4`, goose-postgres `v0.0.16`,
goose-template `v0.0.2`), built from a clean clone at its own tags. `validate.sh plod` on
the fork commit `ff96d00c2` (on upstream `3e2e8f3fe`): 165 passed, 0 failed. Pushed to the
fork's `plod-v0.5.18` branch, PR 1982's.

Measured only the profiles this release changes, with `bench/httparena.sh` at `3643cf84`
on HttpArena `98399a03`: Tiamat, WSL2 kernel 6.18.58.1, server on CPUs 0-3 (two
physical cores, SMT pairs 0/1 and 2/3, `lscpu -e`), load on 4-15 with 4 threads; fortunes
and async-db with Postgres on 4-11 and the load on 12-15, `DB_THREADS=4`. One 5 s harness
run a measurement (RUNS=1, cooldowns 3 s), no other load. The v0.5.18 column is the run
above (best of 3-5 runs at the harness's default cooldowns), so a few percent of the
change can be method.

| Profile | Conns | v0.5.18 best (range) | v0.5.19 median (range, runs) | Change of median |
|---|---:|---:|---:|---:|
| fortunes | 1,024 | 42.8 K (41.5-42.8 K) | 57.3 K (57.2-57.5 K, 3) | +34% |
| async-db | 1,024 | 62.7 K (60.9-62.7 K) | 65.1 K (64.7-65.3 K, 3) | +4% |
| unary-grpc | 256 | 2.36 M (2.31-2.36 M) | 2.78 M (2.76-2.78 M, 3) | +18% |
| unary-grpc | 1,024 | 2.25 M (2.19-2.25 M) | 2.67 M (2.64-2.68 M, 3) | +19% |
| unary-grpc-tls | 256 | 2.21 M (2.18-2.21 M) | 2.63 M (2.63-2.64 M, 3) | +19% |
| unary-grpc-tls | 1,024 | 2.06 M (2.02-2.06 M) | 2.45 M (2.44-2.45 M, 3) | +19% |
| static-h2 | 256 | 313 K (311-313 K) | 345 K (341-345 K, 3) | +10% |
| static-h2 | 1,024 | 295 K (286-295 K) | 316 K (315-317 K, 3) | +7% |
| static-h3 | 64 | 136 K (136-136 K) | 139 K (137-149 K, 5) | +2% |
| baseline-h3 | 64 | 1.44 M (1.38-1.44 M) | 1.46 M (1.38-1.54 M, 5) | +1% |
| static-tls | 1,024 | 152 K (147-152 K) | 141 K (134-156 K, 5) | within spread |

Every answer 2xx. On static-tls the server's CPUs ran at 207-241% of 400%, but the load
isn't what holds it: with 12 wrk threads (`THREADS=12`, one per load CPU) in place of
the harness's 4, 3 runs gave 143.1-143.8 K at 278-298%. The rate stays where it was
while the CPU rises, so the limit is on the server's side, and more load only steadies
it. Which limit (the two physical cores, or a wait) is open. On static-h3 and baseline-h3, two
more runs each with `perf stat` on CPUs 0-3 and h2load's own datagram counts:

| Profile | User cycles a request | User instructions | Kernel cycles | Syscalls | Datagrams to the client a request | to the server |
|---|---:|---:|---:|---:|---:|---:|
| baseline-h3 | 9,600-9,800 | 14,400-14,800 | 990-1,030 | 0.007 | 0.0625 | 0.048 |
| static-h3 | 79,900-81,700 | 118,600-120,000 | 23,300-24,100 | 0.071 | 11.7 | 0.24 |

A baseline-h3 datagram to the client carries exactly 16 responses in every run; goose-http
task 067 follows that up.

## The entry on Plod v0.5.20 (2026-12-12)

The entry at `53e520e1` (Plod `v0.5.20`, goose-http `v0.6.5`, goose-tls `v0.0.9`,
goose-postgres `v0.0.17`, goose-template `v0.0.2`), built from a clean clone of `main`.
The compiler wrapper keeps `-O3 -march=native` alone: `-flto=auto`, tried again on this
release's pins, lowered five of eight means ("Settings tried and dropped").
`validate.sh plod` on upstream `3e2e8f3fe`, the base the `v0.5.19` validation's fork
commit sits on, with the `h2load-h3` image tagged so the HTTP/3 checks run: 165 passed,
0 failed. On upstream's main at `e5ffc4429` it stops before any check:
"meta.json subscribes to unknown profile(s): pipelined connections-1m-tls", since
upstream no longer lists those two profiles, and lists `json` and `uneven-con`, which
the entry doesn't subscribe to. `meta.json` is left as it is until the pull request
moves to that base.

The pull request's branch then merged upstream's `e5ffc4429` (`beef4a3ca`), and
`meta.json` dropped `pipelined` and `connections-1m-tls` (`f7ded6f3`). `validate.sh plod`
on that merge with the `v0.5.20` entry (`f74f201b5`): 161 passed, 0 failed.

`uneven-con` stays unsubscribed for now (2026-12-13): upstream lists it as reference-only
and leaves it out of every composite (its `CATALOG` row in `gen_leaderboard_data.py`
has all three scored flags `False`). Subscribe it once it is scored.

### json, 2026-12-13

Upstream's json profile now asks for `POST /json?k=<k>`: the document parsed, every array
in it, at every depth, reversed and rotated right by `k`, and written back with each
value's type kept. Its `validate-json.py` adds JSONTestSuite: every `n_` case a 4xx, the
`y_` cases within the contract round-tripped, and no case taking the server down.

- The entry's `round_trip` already parsed into `json::parse`'s tree and wrote it with
  `plod::json`. It now walks the tree's node pool once and relinks each array's
  elements in place: reversing and then rotating right by `r = k mod n` is the first
  `r` elements reversed followed by the rest reversed, so one pass that puts each
  element at the front of one of two lists does it, with no recursion and no copy. A
  missing or negative `k` gets 400.
- Nothing was missing from Goose's `json` or from Plod: the tree keeps integers within
  `i64` as integers and other numbers as doubles, which `json::format_number` writes back
  as the same double, and the parser refused all of JSONTestSuite's `n_` cases as it
  was. No release: only the entry changed.
- `validate.sh plod` on the branch's tip with the entry and `json` subscribed
  (`95af92cb9`), in WSL2 (kernel 6.18.58.1, 16 CPUs) through `bench/httparena.sh
  validate`: 185 passed, 0 failed. Of them json's 24: 188 `n_` cases refused, 73 `y_`
  cases round-tripped and 22 more answered, 35 `i_` cases survived, and a 1 MiB body.
- `bench/httparena.sh` now pins HttpArena `e5ffc44` and gcannon `v0.15.0` (`ff679e1`),
  what HttpArena's gcannon image built at that commit, for `--raw-dir` and `--seed`,
  and runs `json` by default (2026-12-13). Under Docker Desktop, json's answer checker,
  `scripts/json_checker.py`, can't reach a host-network server from WSL, and would
  check nothing, so the script runs it in gcannon's container. A 3 s check by hand, at
  4,096 connections: 25 answers checked during the load, none wrong.
- Measured with `FRAMEWORKS=plod PROFILES="baseline json" bench/httparena.sh run` at
  Plod `7ff8fdaf` (2026-12-12, 23:26-23:30 UTC): Tiamat (Ryzen 7 5800X3D, 16 logical
  CPUs), WSL2 kernel 6.18.58.1, Docker Desktop 29.8.2, server on CPUs 0-3, gcannon on
  4-15 with 4 threads, no other load. The profiles' own settings: json at 4,096
  connections, 25 requests a connection, one 15 s warm-up and 3 runs of 15 s;
  baseline at 4,096, 3 runs of 5 s; cooldowns 30 s before a profile and 15 s between
  runs.

  | Profile | Conns | Mean (range, runs) | p99 | Server CPU |
  |---|---:|---:|---:|---:|
  | json | 4,096 | 46.5 K (45.9-47.3 K, 3) | 376-450 ms | 350% |
  | baseline | 4,096 | 573 K (563-579 K, 3) | 10.0 ms | 281-297% |

  Every answer 2xx. The checker checked 154, 178, and 196 answers in the three runs
  (166 in the warm-up), none wrong, no errors. json holds the server's four CPUs at
  350% of 400%, so the server bounds it, not the load.

## The compliance suites, 2026-12-13

Upstream's `scripts/spec.sh plod`, without `--save`, on the fork's `plod-v0.5.18` at
`95af92cb9` (the entry as `453bc235` has it) with `"spec": ["h1", "h2", "h3", "ws"]`
added to `meta.json` locally. It ran in WSL2 (kernel 6.18.58.1, 16 CPUs) on the desktop,
Tiamat, inside `bench/httparena/harness.Dockerfile`'s container on the host network,
since WSL's shell can't reach Docker Desktop's host network and the script's readiness
probe runs curl from its own shell. Every suite passed in full:

| Suite | Tool | Passed | Notes |
|---|---|---|---|
| `h1` | Http11Probe `d91311d` | 170 of 170 | 7 warnings, which count as passed |
| `h2` | h2spec 2.6.0 | 146 of 146 | on both listeners, TLS on 8443 and h2c on 8082 |
| `h3` | h3spec v0.1.15 | 85 of 85 | 86 examples, one pending and left out |
| `ws` | Autobahn 25.10.1, cases 1-7 and 10 | 244 of 244 | |

The 13 h3 failures of the M1 Pro's run on `v0.5.14` (above) are gone: the goose-http
releases the entry has pinned since answer malformed QUIC, HTTP/3, and QPACK input
with the error codes h3spec expects. No Plod or entry change was needed.

h1's warnings, where the RFC allows the lenient answer the entry gives:

- `RFC9112-3.2-FRAGMENT-IN-TARGET` and `MAL-URL-BACKSLASH`: 404, where 400 passes.
- `COMP-HOST-EMPTY-VALUE`: 200 for an empty `Host`, where 400 or 421 passes.
- `COMP-DUPLICATE-CT`: 200 for two different `Content-Type` fields.
- `NORM-UNDERSCORE-CL` and `NORM-UNDERSCORE-TE`: `Content_Length` and
  `Transfer_Encoding` kept as fields of their own, where dropping or refusing them passes.
- `WS-UPGRADE-INVALID-VER`: `/spec`, a plain route, answers a WebSocket upgrade with
  version 99 as a GET, 200, where 426 is preferred.

`test/httparena/spec.goose` checks the route's contract through the handler, all but the
chunked echo, which `plod::serve_one` doesn't decode.

## The resilience suite at e5ffc44, 2026-12-13

Upstream's `e5ffc4429` adds two attacks, abort-storm and fd-exhaustion, both run at a
descriptor limit of 4,096, so the suite now has 43, and the entry's subscriptions
gate all 43 in. All 43 passed: 43 of 43 by `scripts/resilience_results.py`'s score,
every one `survived`, none `degraded`, with no OOM kill or crash, and the server
serving again at once when its attack stopped (recovery 0.0 s, tls-handshake-flood
0.2 s).

The run: the fork's `plod-v0.5.18` at `95af92cb9` (upstream's `e5ffc4429` merged; the
suite's scripts are the same at both), with `frameworks/plod` replaced by Plod's
`bench/httparena/plod` at `6fa386ff`, which matches it byte for byte (Plod `v0.5.20`,
goose-http `v0.6.5`, goose-tls `v0.0.9`). On Tiamat (Ryzen 7 5800X3D, 16 logical CPUs)
in WSL2 (kernel 6.18.58.1) under Docker Desktop 29.8.2, with no other load, between
23:33 and 23:42 UTC on 2026-12-12. In the harness container on the host network and in
the host's cgroup namespace, so the peaks are the suite's own `memory.peak`:
`SKIP_TUNE=true RES_CONNS=16000 RES_H2_CONNS=16000 RES_DECOMP_CONNS=16000
RES_WS_CONNS=16000 ./scripts/resilience.sh plod`, with no attacks named, so the
`"resilience": true` gate picks them. The suite derived the server's box, 4 GiB on CPUs
0-1, and the attack client's CPUs, 2-15. The connection counts stay under the VM's
28,232 ephemeral ports, as in the 2026-12-11 run ("The resilience suite on the
desktop", above), and the WebSocket attacks now take 16,000 too. The fallback
Dockerfile for the Go attack client still copies only `main.go`, so the client was
built from the whole package with `golang:1.22-alpine`, as before, and ran every attack.

| Attack | Liveness | Peak memory | Server CPUs |
|---|---:|---:|---:|
| slow-body | 7/7 | 127 MiB | 0.11 |
| slow-headers | 17/17 | 144 MiB | 0.08 |
| slow-read | 11/11 | 1,099 MiB | 0.36 |
| huge-chunk | 7/7 | 123 MiB | 0.11 |
| tiny-chunk-flood | 13/13 | 807 MiB | 1.96 |
| chunk-extension-flood | 11/11 | 160 MiB | 0.24 |
| chunk-size-overflow | 3/3 | 109 MiB | 0.26 |
| content-length-prealloc | 3/3 | 136 MiB | 0.26 |
| large-upload | 7/7 | 474 MiB | 1.19 |
| expect-100-continue | 3/3 | 88 MiB | 0.33 |
| keepalive-hoard | 9/9 | 111 MiB | 0.06 |
| header-bomb | 5/5 | 644 MiB | 1.65 |
| header-count-flood | 4/4 | 729 MiB | 1.45 |
| duplicate-header-merge | 5/5 | 858 MiB | 0.92 |
| pipelining-flood | 13/13 | 2,499 MiB | 0.43 |
| trailer-flood | 17/17 | 142 MiB | 0.08 |
| decompression-bomb | 11/11 | 714 MiB | 1.41 |
| decomp-codec-bypass | 13/13 | 724 MiB | 1.56 |
| hashdos | 11/11 | 712 MiB | 1.93 |
| json-nesting-bomb | 9/9 | 949 MiB | 1.91 |
| multipart-flood | 5/5 | 529 MiB | 1.64 |
| redos-headers | 3/3 | 319 MiB | 0.32 |
| qvalue-cpu-bomb | 15/15 | 266 MiB | 1.94 |
| cookie-flood | 11/11 | 203 MiB | 1.93 |
| percent-decode-quadratic | 11/11 | 201 MiB | 1.94 |
| range-bomb | 9/9 | 223 MiB | 1.93 |
| json-bignum | 9/9 | 1,089 MiB | 1.93 |
| abort-storm | 47/47 | 58 MiB | 1.90 |
| fd-exhaustion | 2/8 | 46 MiB | 0.01 |
| continuation-flood | 7/7 | 1,213 MiB | 1.47 |
| hpack-bomb | 7/7 | 1,252 MiB | 1.43 |
| rapid-reset | 33/37 | 1,976 MiB | 1.60 |
| madeyoureset | 45/46 | 2,181 MiB | 1.31 |
| settings-flood | 17/17 | 343 MiB | 1.96 |
| ping-flood | 17/17 | 290 MiB | 1.95 |
| empty-frame-flood | 16/16 | 380 MiB | 1.95 |
| window-stall | 9/9 | 1,000 MiB | 0.27 |
| ws-giant-frame | 3/3 | 111 MiB | 0.31 |
| ws-fragment-bomb | 7/7 | 723 MiB | 1.79 |
| ws-deflate-bomb | 9/9 | 556 MiB | 0.89 |
| ws-pong-flood | 15/15 | 89 MiB | 1.93 |
| tls-handshake-flood | 14/14 | 112 MiB | 1.98 |
| dheat | 5/5 | 13 MiB | 0.08 |

- abort-storm runs its full 45 s by design: 256 workers dropped 843,797 connections at
  every stage, and the server, under Docker's init, answered every probe, with its
  memory at 58 MiB, so no descriptor or buffer leaked per dropped connection.
- fd-exhaustion is scored after the fact, not on liveness: at 4,096 descriptors the
  server took 4,079 of the 8,192 idle connections and left the rest unanswered, as it
  must, and spent 0.01 CPUs meanwhile, well under the suite's 0.5 that marks an
  `accept()` that spins on `EMFILE`. Its 6 missed probes are those 20 s at the limit.
- rapid-reset ran the whole 47 s, since its peak kept rising, to 1,976 MiB of 4 GiB,
  with 174 M frames sent; 4 of 37 probes (2 s each) missed with the server at 1.6 of
  its 2 CPUs, under the suite's 50%. The 2026-12-11 run stopped it after 9 probes.
- settings-flood, ping-flood, and empty-frame-flood counted 679-1,285 connect errors,
  ws-pong-flood 16, and dheat's 4,000 handshakes all failed: the entry offers no DHE,
  the suite's immune case.

## The resilience suite on HttpArena's host, 2026-12-17

[#2044](https://github.com/http-arena/HttpArena/pull/2044)'s run (Plod `v0.5.25`,
goose-http `v0.8.1`) scored 29 of 43 on the bench host (Threadripper PRO 3995WX,
251 GiB), at the suite's default 32,768 connections: 14 attacks OOM-killed the 4 GiB box
within seconds. The memory is kernel socket buffers, charged to the box's cgroup, which
a small VM's `tcp_mem` caps before the box fills (`docs/known-issues.md`, "Benchmarks").
Most of it was refused connections lingering with full receive queues, while the attack
client went on writing. goose-http task 081 has the measurements and the fix: a refused
connection drops at most 64 KiB, then is reset.

In WSL2 with `tcp_mem` raised, at 32,768 connections in a 4 GiB box, Plod `v0.5.27`'s
entry with that change scored 42 of 43; at the VM's default `tcp_mem`, 43 of 43.
slow-read still OOM-kills it on the raised `tcp_mem`: a client that reads a byte a second
holds each socket's send buffer, about 300 KiB of `/static/vendor.js`. On the bench host
it kills 9 of 21 other entries too. pipelining-flood survived at 4,041 MiB, close to the
box.

### Plod v0.5.30, 2026-12-18

#2044's run at `5a5aa7b2` (Plod `v0.5.30`, goose-http `v0.8.6`), reported at 06:48 UTC
([comment](https://github.com/http-arena/HttpArena/pull/2044#issuecomment-7832748609)),
scored 41 of 43 in the same 4 GiB, 2-CPU box, a fresh container per attack, against
`v0.5.25`'s 29 of 43. Two attacks were OOM-killed, against 14: pipelining-flood and
ws-pong-flood. The other twelve that `v0.5.25` lost all survived, slow-read at
2,022 MiB, and none was `degraded`; every survivor served again at once (recovery 0 s).

| Attack | Verdict | Peak memory | Liveness failed |
|---|---|---:|---:|
| slow-body | survived | 205 MiB | 0% |
| slow-headers | survived | 253 MiB | 0% |
| slow-read | survived | 2,022 MiB | 0% |
| huge-chunk | survived | 221 MiB | 0% |
| tiny-chunk-flood | survived | 2,388 MiB | 4.5% |
| chunk-extension-flood | survived | 757 MiB | 0% |
| chunk-size-overflow | survived | 233 MiB | 0% |
| content-length-prealloc | survived | 248 MiB | 0% |
| large-upload | survived | 3,473 MiB | 0% |
| expect-100-continue | survived | 210 MiB | 0% |
| keepalive-hoard | survived | 222 MiB | 0% |
| header-bomb | survived | 3,393 MiB | 0% |
| header-count-flood | survived | 3,633 MiB | 0% |
| duplicate-header-merge | survived | 3,818 MiB | 0% |
| pipelining-flood | OOM-killed | 4,096 MiB | 40% |
| trailer-flood | survived | 200 MiB | 0% |
| decompression-bomb | survived | 3,680 MiB | 0% |
| decomp-codec-bypass | survived | 3,630 MiB | 0% |
| hashdos | survived | 3,699 MiB | 0% |
| json-nesting-bomb | survived | 4,086 MiB | 0% |
| multipart-flood | survived | 3,175 MiB | 0% |
| redos-headers | survived | 562 MiB | 0% |
| qvalue-cpu-bomb | survived | 544 MiB | 0% |
| cookie-flood | survived | 417 MiB | 0% |
| percent-decode-quadratic | survived | 416 MiB | 0% |
| range-bomb | survived | 436 MiB | 0% |
| json-bignum | survived | 3,512 MiB | 0% |
| abort-storm | survived | 69 MiB | 0% |
| fd-exhaustion | survived | 46 MiB | 75% (not judged) |
| continuation-flood | survived | 3,413 MiB | 0% |
| hpack-bomb | survived | 3,371 MiB | 0% |
| rapid-reset | survived | 2,961 MiB | 27.3% |
| madeyoureset | survived | 151 MiB | 0% |
| settings-flood | survived | 182 MiB | 0% |
| ping-flood | survived | 126 MiB | 0% |
| empty-frame-flood | survived | 113 MiB | 0% |
| window-stall | survived | 1,323 MiB | 0% |
| ws-giant-frame | survived | 39 MiB | 0% |
| ws-fragment-bomb | survived | 2,417 MiB | 11.1% |
| ws-deflate-bomb | survived | 2,444 MiB | 0% |
| ws-pong-flood | OOM-killed | 4,096 MiB | 15% |
| tls-handshake-flood | survived | 182 MiB | 2.5% |
| dheat | survived | 23 MiB | 0% |

- pipelining-flood offered 101.8 M requests a second from 12.5 CPUs of the attack
  client, on all 32,768 connections; ws-pong-flood established 28,851 connections and
  sent 59.1 M frames a second from 121 CPUs. json-nesting-bomb survived at 4,086 MiB,
  10 MiB under the box.
- The same build survived all 43 on Tiamat (goose-http task 081, "The budget, the
  whole suite"), pipelining-flood at 2,881 MiB and ws-pong-flood at 145 MiB, with the
  attack client on 14 CPUs. The bench host's client kept 12 to 121 CPUs busy, so it
  pushes far harder than Tiamat's can: locally ws-pong-flood established only 5,000 to
  14,000 connections in the earlier runs. That is why both OOM there and not here.
- dheat's 4,000 handshakes all failed to connect: the entry offers no DHE, the suite's
  immune case, as before.

## production-stack in the pull request's run, 2026-12-13

Open. Part of the cause, found after the list below, though it doesn't explain all of
the drop (other entries' rows held): HttpArena's shared `authsvc`, which a fresh build
of its image limits. Its Dockerfile ignores `Cargo.lock`, so the
board's December build took newer crates, and at its default eight Tokio workers musl's
allocator lock serializes it: on Tiamat it verified about 68 K tokens a second at eight
workers against 85 K at four, at 83-97 µs of CPU a verification against 59-69 µs with
October's crates. With mimalloc it verified about 446 K a second
([HttpArena#2006](https://github.com/http-arena/HttpArena/pull/2006), open). That
fits the run: authsvc at 91% of its CPUs, and the rest of the stack waiting. Every
production-stack benchmark from now on runs authsvc with mimalloc, built from that
pull request's branch, so that what it finds are Plod's own limits, such as the cache
path below.

HttpArena's run of the pull request's `95af92cb9` (Plod `v0.5.20`, goose-http
`v0.6.5`, goose-postgres `v0.0.17`) put production-stack well below the board's row,
which `v0.5.9` (goose-http `v0.5.12`, goose-postgres `v0.0.8`) set on 2026-10-25. Every
other profile held or rose. From the run's `plod.json` and the board's:

| Conns | Board, `v0.5.9` | This run | rps | Avg latency | CPU: edge, authsvc, server |
|---:|---:|---:|---:|---:|---|
| 256 | 253 K | 161 K | -36.5% | 17.2 to 24.9 ms | 3102, 683, 1353% to 1943, 726, 867% |
| 1,024 | 207 K | 156 K | -25.0% | 73.8 to 90.8 ms | 2793, 725, 1132% to 2134, 747, 850% |

The server's CPU per request is unchanged, about 54 µs at 256 connections in both, and
the edge's is too, about 121 µs. No container was at its limit but authsvc, at 91% of
its 8 CPUs, and it was at 85% in the board's run. The kept runs had no 5xx, and the
longest request took 2.3 s at 256 and 4.5 s at 1,024 connections. So the rate fell
because requests waited longer, not because any part did more work. Upstream's other
production-stack entries measured again on the same harness kept their rows, so the
harness's changes since 2026-10-25 (h2load 1.69 in a container, results that count no
run with a failed request) don't explain it either.

On Tiamat neither entry is slower. The `v0.5.9` entry is the fork's
`b4ffb5ff1:frameworks/plod`, its `meta.json` less `pipelined` and `latency-500k-8cpu`.
HttpArena `e5ffc44`, Ryzen 7 5800X3D, WSL2 kernel 6.18.58.1, Docker Desktop 29.8.2,
2026-12-13, no other load. Alternated, the old entry first:

- The stack, `PROFILES=production-stack RUNS=1 bench/httparena.sh run`: server on
  CPUs 0-3, edge 4-10, authsvc 11-12, Redis 13, h2load 14-15 with 2 threads. The edge
  ran at 580-710% of its 700%. Every answer 2xx.

  | Conns | `v0.5.9` (runs) | `v0.5.20` (runs) | Server CPU, both |
  |---:|---|---|---:|
  | 256 | 68.0 K, 67.6 K | 69.7 K, 69.3 K | 195-259% |
  | 1,024 | 63.6 K, 54.2 K | 60.6 K, 61.1 K | 218-227% |

- The server alone, bound by its CPUs: the image on CPUs 0-3 (4 workers, 4 cache
  lanes), its own Postgres 18, and two h2load 1.69 runs at once on CPUs 4-15, each
  for 10 s over HTTP/1.1 on port 8085 with `X-User-Id`: the profile's `/api/` and
  `/public/` reads at 512 connections, and its writes at 64. Three rounds each; the
  server at 357-361% in all six.

  | | `v0.5.9` | `v0.5.20` |
  |---|---|---|
  | Reads a second | 114.5 K, 115.4 K, 113.9 K | 114.7 K, 114.5 K, 112.8 K |
  | Writes a second | 12.37 K, 12.46 K, 12.26 K | 12.33 K, 12.40 K, 12.17 K |
  | Reads' mean latency | 4.44-4.50 ms | 4.48-4.56 ms |

  Both answered 14% of the reads with 4xx, about `/api/me`'s share of the mix, with
  the one `X-User-Id` the load sent; not looked into further.

What the cache path changed since `v0.5.9`, most likely first:

1. Only at the board's scale, 24 workers and 24 lanes: goose-http's worker mail and
   local wakes (`2301d65f`), receives that wait for one of a worker's 64 provided
   buffers (`3f830d7e`), and the entry's `max_conns` at 65,536 (`ec327c47`), which
   sizes each worker's box keys. None can be checked on 16 CPUs.
2. The run itself: one run of each connection count, and the board's row is from
   another day.
3. Ruled out: the cache's admission of 1,024 asks a worker, less the pool's
   hand-overs, which `v0.5.9` had too, and no 503 reached the kept runs; goose-postgres'
   faster answers (`fb2fec7`), which are the pool's, not the lanes' blocking
   connection; Plod's gathering of a POST body before its block (`007a701e`), level
   above.

No change made. HttpArena's machine runs one job at a time, idle, so the drop is taken
as real, not re-measured there (2026-12-13). Next: authsvc's CPU a request rose by
about 60% (683% at 253 K, 726% at 161 K) while it ran near its 8 CPUs, which points
at what reaches it, not at the server's own cost; then the suspects that only show
at 24 workers, profiled locally at the largest scale Tiamat allows.

## How HttpArena scores

Checked against `MDA2AV/HttpArena` at `2d85137` (2026-10-18), in
`site/content/docs/scoring/`:

- Each scored profile is worth up to 1,000 points, relative to the best entry, and a
  board's composite is their sum. A profile the entry doesn't run scores 0, so coverage
  counts as much as speed.
- HTTP/1.1, h2, h3, gateway, gRPC, and WebSocket are separate boards.
- A completeness factor takes 2.5% off for each of routing, middleware, the request,
  and the response that the framework leaves to the program. goose-rest does all four.

## The profiles

| Profiles (scored) | Needs | Built in |
|---|---|---|
| baseline, limited-conn, json-comp, async, latency-1m, latency-10k | Nothing more: goose-http passes them (goose-http's task 018), and `rest::pause(cx, ms, u)` (done, 2026-10-21) pauses a route before its response begins so `/delay/{ms}` answers 200 `text/plain` from the worker's timer table | This task's entry |
| json-tls, 8gbit; static-tls (reference) | TLS 1.3 on port 8081 with the mounted RSA-2048 certificate, ALPN `http/1.1`. 8gbit echoes 10 KB at a pinned 50K requests per second and is scored on CPU per request | goose-tls task 001; goose-http task 014 |
| async-db (reference) | `/async-db`: a Postgres range query, through an async driver with a pool of `DATABASE_MAX_CONN` (256) connections. Published but not scored. HttpArena at `3717e25` has no api-4 or api-16 any more: upstream removed them (the comment in `scripts/benchmark.sh`) | goose-postgres tasks 001 (the protocol, done) and 005 (the pool) |
| fortunes (reference) | `/fortunes`: Postgres's 200 rows and one added, sorted, in an HTML page from a template engine that escapes by default, the template in a file of its own | Done (2026-12-11): goose-template `v0.0.1` ("goose-template in place of gooseneck", above) |
| gateway-64, gateway-h3, production-stack | `/async-db` again, behind a standard proxy that terminates TLS, h2, and h3. The rules forbid a custom proxy, so the server speaks plaintext HTTP/1.1. In production-stack the shared `authsvc` verifies the JWT at the edge, and the cache can be in-process | Done (2026-10-23): a compose file each, stock nginx for gateway-64 and production-stack and stock Caddy for gateway-h3 (stock nginx has no QUIC), and production-stack's routes in `app.goose`, its cache in lanes that each own the ids they're given and a blocking Postgres connection. The lanes start only where the compose file sets `API_CACHE`, one per worker, their connections within half of `DATABASE_MAX_CONN`, with boxes sized from the asks each worker admits (2026-10-23, below). validate.sh checks h3 only through h2; one h2load-h3 run got 2xx over h3 on Docker Desktop. Measuring remains |
| echo-ws, echo-ws-pipeline, echo-ws-limited | WebSocket: the handshake, framing, and masking over `rest::upgrade` | goose-http task 054. Validated (2026-10-23). At goose-http's default gather budget a worker admits 1,021 WebSockets ([goose-http's decision](https://github.com/kaitk/goose-http/blob/main/docs/decision-history.md#the-gather-budget-counts-bytes-promised-and-refuses-at-admission)), and the standard mode requires the defaults, so 16,384 connections need 17 workers: on 4 CPUs (2026-10-23), 4,084 upgraded, the rest got 503 and reconnected, and echo-ws fell to 7.5K messages a second. HttpArena's machine runs 64 |
| baseline-h2c, json-h2c | h2 with prior knowledge on port 8082, without TLS | goose-http task 014, phase 4 |
| baseline-h2, static-h2 | h2 over TLS with ALPN on port 8443 | goose-http task 014, phase 5 |
| unary-grpc, unary-grpc-tls | gRPC over h2, and protobuf | After h2 |
| baseline-h3, static-h3 | Native QUIC on UDP 8443, which goose-http serves only where a program asks: the entry's TLS server turns it on, and `/static/` goes through `plod::files` as for static-h2 | goose-http's task 067 and goose-tls's task 008, and `plod.h3`. Built (2026-10-24): the entry serves both, `meta.json` lists them, and four requests each pass. In the entry from Plod `v0.5.7` (goose-http `v0.5.10`, goose-tls `v0.0.6`), and tuned in Plod `v0.5.8` (goose-http `v0.5.11`): HttpArena's `validate.sh` at `d9438f6` passes, 146 checks, both h3 ones included (2026-10-24). One run each in WSL ("The pull request", below): baseline-h3 1.53 M, static-h3 108 K |

## The pull request

Reviewed 2026-10-24 against HttpArena at `d9438f6`: the pull request's thread, the
owner's comments on the pull requests since 2026-04-19, the rules and scoring docs,
and the published results.

The owner ran `/benchmark --save` on 2026-10-23, at the entry's first commit
(`64062ae`: Plod `v0.5.4`, goose-http `v0.5.8`), and the bot committed the results to the
fork's `plod` (`ee81770`). The update to Plod `v0.5.5` (`e64ab48`) came after, so the
results on the branch aren't the branch's code, and a later `--save` replaces them
("one --save per PR … it clears previous --save commited data",
[#866](https://github.com/MDA2AV/HttpArena/pull/866)). The next `--save` is asked for
once the h3 profiles are in.

The h3 profiles are in (2026-10-24): Plod `v0.5.7` added them to the branch, and
`v0.5.8` brings goose-http `v0.5.11`'s tuned HTTP/3. The entry at `v0.5.8` passes
`validate.sh` at `d9438f6`, 146 checks, from a container in WSL. One run of the harness
there, the server on CPUs 0-3 and the load on 4-15 (Tiamat: Ryzen 7 5800X3D, WSL2
Ubuntu 26.04, Docker Desktop 29.8.2), against `v0.5.7`'s that morning:

| Profile | `v0.5.7` | `v0.5.8` |
|---|---:|---:|
| baseline-h3 | 1.20 M, 241% CPU, 29 MiB | 1.53 M, 235%, 29 MiB |
| static-h3 | 92.9 K, 297% CPU, 190 MiB | 108 K, 225%, 116 MiB |

Beside them on the same setup: zix-http3 1.86 M and 53.9 K, Aegon at its entry's
`e649022` 334 K and 32.6 K, and at its `main` 962 K and 121 K (goose-http's task 067,
"Comparisons"). The comment that asks for the run is `/benchmark -f plod --save`, as
HttpArena's pull request template gives it.

The owner ran `/benchmark --save` at 14:17 UTC on 2026-10-24, on the fork's `plod` at
`29c0051c` (`v0.5.8`, rebased onto HttpArena's `main`). Both requests waited for a
runner, and when they started, at 15:08 and 15:12, aborted with "`main` has diverged
and cannot be auto-merged", and no results: `main` had moved at 15:07 (ktron,
[#1637](https://github.com/MDA2AV/HttpArena/pull/1637)). The pre-check fetches `main`
with `--depth=1`, so the branch must contain `main`'s latest commit when the run
starts, not when it's asked for. The fork's `plod` then took Plod `v0.5.9` (goose-http
`v0.5.12`, with the static file cache) and a merge of `main` at `2454978`, pushed as a
fast-forward (`dc9307b0`), and the run was asked for again.

### The board, 2026-10-24

The run finished at 20:50 UTC on 2026-10-24, and the pull request was merged on
2026-10-25. Against the run of 2026-10-23 (Plod `v0.5.4`), the profiles that moved:

| Profile | Connections | 2026-10-23 | 2026-10-24 | Why |
|---|---:|---:|---:|---|
| static-h2 | 256 | 407,892 | 938,115 | `plod::cached_files` (task 062) |
| static-h2 | 1,024 | 375,952 | 915,111 | the same |
| static-tls | 1,024 | 437,637 | 918,166 | the same |
| gateway-h3 | 64 | 83,574 | 197,061 | stock nginx at the edge |
| gateway-h3 | 256 | 75,422 | 200,536 | the same |
| baseline-h3 | 64 | | 6,822,294 | new |
| static-h3 | 64 | | 923,390 | new |

The rest are within 3%, and most profiles' memory fell by about 75 MiB (baseline 291 to
215 MiB). Among the board's standard-mode entries that aren't engines or tuned, at
HttpArena's `c9ae248`: first on static-h2 at 256, baseline-h3, static-h3, and
gateway-h3; second on static-h2 at 1,024 (fib 945 K); third on static-tls (fib 1.23 M).
Aegon gets 6.10 M on baseline-h3 and 606 K on static-h3; zix, an engine, 9.09 M on
baseline-h3.

Done after the review (2026-10-24): Plod `v0.5.6` writes `format_fields`' JSON through
Goose's `json` writer and adds `plod::bytes` and `plod::field`, which `/echo` and
production-stack's `X-Cache` now use; gateway-h3's edge is stock nginx with its HTTP/3;
the entry's README and `meta.json` say so, and the pull request's description matches.

Among framework entries, from those results: first on json-tls, json-h2c,
baseline-h2, baseline-h2c, and gateway-64; second on async-db,
echo-ws-limited, and production-stack; third on json-comp, limited-conn, echo-ws,
echo-ws-pipeline, and pipelined; fourth on baseline. Where it scores low:

| Profile | Score of 1,000 | Why |
|---|---:|---|
| static-h2 | about 350 | `plod::files` opens and reads each file per request, at about 160 µs of CPU a request; the leaders get about 1.1 M against 392 K. The rules allow a cache that is the framework's own and follows the disk (`add-framework/implementation-rules/frameworks/standard.md`). Task 062 found that the opens and reads were most of it, and adds `plod::cached_files`: +60% on static-h2 locally, unreleased |
| gateway-h3 | about 490 | Caddy at the edge. The stock `nginx:1.27-alpine` image, which `proxy/` already uses, has `--with-http_v3_module` (checked with `nginx -V`), so the README's reason for Caddy was wrong; anole's stock nginx edge gets 162 K, where aspnet-minimal_caddy's and libuvcpp's Caddy edges get 69 K and 74 K, and the entry's 79 K. Now stock nginx, unmeasured |
| json-comp | about 910 | gzip only, at level 1, 1,438 bytes a response against the leader's 1,225: the score scales by the square of that ratio, ×0.73 |

static-tls, async-db, pipelined, fortunes, and latency-500k-8cpu are reference-only
(`site/leaderboard/data.js`, `scored: false`). The scoring docs still list api-4 and
api-16; `scripts/benchmark.sh` has removed them. baseline-h3, static-h3, unary-grpc,
and unary-grpc-tls are the scored profiles the entry doesn't run.

What the owner asks of framework entries, and where the entry stands:

- JSON through a serialization library, "preferably the standard one for that
  language", or the entry is marked tuned or engine
  ([#1616](https://github.com/MDA2AV/HttpArena/pull/1616),
  [#1568](https://github.com/MDA2AV/HttpArena/pull/1568): "You need to use a proper
  json parser (for example nlohmann/json) … unless you classify as an engine").
  Up to Plod `v0.5.5`, `plod::format_fields` wrote strings with `http::json_string`
  and integers with `format`; from `v0.5.6` every field but a `u64` goes through
  Goose's `json` writer.
- No HTTP details in the entry ([#1542](https://github.com/MDA2AV/HttpArena/pull/1542):
  "no http details like http headers or parsing logic on the entry"). Up to `v0.5.5`,
  `/echo` answered with `http::respond`, and production-stack added `X-Cache` with
  `http::start`, `http::field`, and `http::finish`; from `v0.5.6` they use
  `plod::bytes` and `plod::json`'s block with `plod::field`.
- Established libraries for TLS and the Postgres driver, or tuned
  ([#998](https://github.com/MDA2AV/HttpArena/pull/998),
  [#1219](https://github.com/MDA2AV/HttpArena/pull/1219)); both comments were on
  engines, and viltrum, experimental and standard, was merged with TLS records of its
  own ([#1605](https://github.com/MDA2AV/HttpArena/pull/1605)).
- Experimental for a new entry, and every scored HTTP/1.1 profile for a framework:
  the entry meets both.
- No pushback anywhere on `-march=native`, which actix, userver, and Aegon use.

Smaller points: the benchmark mounts `/certs` for every profile
(`scripts/lib/framework.sh`), so `server-tls` serves them all, as the entry's README
now says; and goose-postgres `v0.0.6` declared goose-http `v0.5.8`, so the image's
build printed that the entry declares `v0.5.9`, until goose-postgres `v0.0.7`
(2026-10-24), which the entry imports.

### Before h3 joins the entry

The rules (`site/content/docs/test-profiles/h3/`), the scripts, and the h3 entries at
`d9438f6`:

- Standard mode: "the framework native QUIC/HTTP3 support with default
  configuration"; tuned "may tune QUIC parameters, congestion control, and UDP buffer
  sizes". `Listener.h3` and `h3` in the ALPN list turn HTTP/3 on as Aegon's
  `enable_http3(true)` and agensio's `protocols` list do. Anything tuned for the load
  has to be goose-http's documented default, chosen for production, not the entry's.
- QUIC of the server's own is accepted: zix-http3's is Zig on `std.crypto`, agensio's
  its own over OpenSSL's QUIC TLS API.
- static-h3's cache must be the framework's own and follow the disk; `plod::files`
  reads the disk each request, and its `.br` and `.gz` copies come through
  `http::open_precompressed`.
- `validate.sh` publishes `8443/udp` for an h3 entry and sends four requests per
  profile with h2load-h3; the benchmark's readiness probe is curl over TCP 8443, which
  the entry's h2 answers. HttpArena's host sets `rmem_max` and `wmem_max` to 7,500,000
  and loopback's MTU to 1,500 (`scripts/lib/system.sh`); an entry sets no sysctl.
- The load is 64 connections of 64 streams. A per-connection stream limit that isn't
  raised as streams close held one entry to 1.3 K requests a second
  ([#772](https://github.com/MDA2AV/HttpArena/pull/772)); goose-http's credit comes
  back as streams are taken. With 64 workers and `SO_REUSEPORT` hashing 64 clients,
  about a third of the workers get no connection; goose-http has no BPF steering yet.
- Nothing in goose-http task 067's "Not built" list is checked by `validate.sh` or
  exercised by h2load-h3: the h3 routes, `/baseline2` and `/static/*name`, don't wait.

### Plod v0.5.27, 2026-12-17

The board holds the entry from #1982 (Plod `v0.5.21`, merged 2026-12-15). The fork's
`plod-v0.5.27` (`8a54c2940`) is upstream's `aa20525dd` with `frameworks/plod`
replaced by Plod's `bench/httparena/plod` at `33261085` (Plod `v0.5.27`, goose-http
`v0.8.3`, goose-tls `v0.0.10`, goose-compress `v0.1.7`, goose-postgres `v0.0.24`).
It is pushed, and no pull request is open yet; it replaces the fork's `plod-v0.5.24`,
`plod-v0.5.25`, and `plod-v0.5.26`.
`validate.sh plod` on that upstream commit, in WSL2 through the harness container
(`bench/README.md`, "In WSL under Docker Desktop"), with
`H2LOAD_H3_IMAGE=h2load-h3:local`: 200 passed, 0 failed, for `v0.5.24`, `v0.5.25`,
`v0.5.26`, and `v0.5.27`.

`"resilience": true` in `meta.json` runs nothing by itself: the suite runs when a pull
request touching `frameworks/plod` gets the comment `/resilience -f plod`, and the board
shows the score from the `site/data/resilience/plod.json` that run commits
(upstream's `site/content/docs/test-profiles/resilience/running.md`). #1982 got only
`/benchmark -f plod`, so the board has no resilience score for Plod. The new pull
request takes both comments.

### Plod v0.5.28, 2026-12-17

goose-http `v0.8.4` (`4cae4aaf`) bounds a refused connection's linger (its task 081),
and Plod `v0.5.28` (`6cfb1e86`) moves to it; the entry builds on it at `c123fb36`.
`validate.sh plod` at upstream's `f0225aa5`, in WSL2 through the harness container
as above: 200 passed, 0 failed.

The open pull request is [#2044](https://github.com/MDA2AV/HttpArena/pull/2044), from
the fork's `plod-v0.5.25`, not `plod`, so `bench/httparena-submit.sh`'s check finds
none. Its last runs were `/resilience -f plod` (04:42 UTC) and `/benchmark -f plod`
(04:45 UTC) at `242c1541` (`v0.5.25`); the bot committed their results at 07:49 and
08:56, and nothing was queued after. The branch took a merge of upstream's `main` at
`f0225aa5` (`4ec4b98f`) and the entry at `c123fb36` (`1cd50394`, then `d71ef38c` for
LF line endings), pushed as a fast-forward. The comments and the description's
versions are left to post by hand.

### Plod v0.5.29, 2026-12-18

goose-http `v0.8.5` (`0f0d1ba7`) holds a file back from a client that doesn't read
and sends no `Server` field by default (its task 081), and Plod `v0.5.29` (`c480309d`)
moves to it; the entry builds on it at `20bec077`. Plod's `scripts/test.sh` passed on
`c480309d`; `validate.sh` wasn't run here, as a measurement held the other CPUs, so
the pull request's own validation is the check.

[#2044](https://github.com/http-arena/HttpArena/pull/2044) took a merge of upstream's
`main` at `757a15ac` (`9cb58d63`) and the entry at `20bec077` (`4e5bc004`), pushed to
`plod-v0.5.25` as a fast-forward with no run on the pull request in progress, and its
title and description now name `v0.5.29`. No run is requested yet: `/resilience -f
plod --save` waits for the per-worker memory budget's release (goose-http `v0.8.6`,
Plod `v0.5.30`).

### Plod v0.5.30, 2026-12-18

goose-http `v0.8.6` (`f47c86c8`) budgets each worker's connections whose clients don't
read, from the cgroup's limit (its task 081: the whole resilience suite survived
locally, 43 of 43), and Plod `v0.5.30` (`d6a4c400`) moves to it; the entry builds on
it at `d65293e3`. Plod's `scripts/test.sh` passed on `d6a4c400`.

#2044, a draft, took the entry at `d65293e3` (`5a5aa7b2`, on upstream's `main` at
`757a15ac` as before), pushed to `plod-v0.5.25` as a fast-forward with no run on the
pull request in progress, and its title and description now name `v0.5.30`.
`/resilience -f plod --save` was requested at 06:34 UTC
([comment](https://github.com/http-arena/HttpArena/pull/2044#issuecomment-7832479915));
it scored 41 of 43 ("The resilience suite on HttpArena's host", above).
`/benchmark -f plod --save` was requested at 06:56 UTC
([comment](https://github.com/http-arena/HttpArena/pull/2044#issuecomment-7832890475)).

The bot measured `009dcc077`, its own commit of the resilience results on `5a5aa7b2`,
so the entry is the same, and reported at 08:03 UTC
([comment](https://github.com/http-arena/HttpArena/pull/2044#issuecomment-7834343863)).
All four compliance suites passed in full, as before. Against #2044's run of
2026-12-17 (`v0.5.25`, goose-http `v0.8.1`), the profiles that moved by more than 3%,
with the server's CPU a request from the report's CPU and rate:

| Profile | Connections | `v0.5.25` | `v0.5.30` | Change | CPU a request |
|---|---:|---:|---:|---:|---|
| static-h2 | 256 | 1,013,155 | 1,260,445 | +24.4% | 60.4 to 45.7 µs |
| static-h2 | 1,024 | 1,017,543 | 1,212,933 | +19.2% | 60.7 to 49.8 µs |
| json-h2c | 1,024 | 4,927,646 | 5,624,554 | +14.1% | 12.6 to 10.0 µs |
| json-h2c | 4,096 | 4,658,915 | 5,267,463 | +13.1% | 13.1 to 11.5 µs |
| async | 32,000 | 2,777,308 | 2,865,098 | +3.2% | 18.3 to 18.1 µs |
| baseline-h2c | 256 | 14,789,223 | 15,258,031 | +3.2% | 0.95 to 1.04 µs |
| baseline-h2 | 256 | 14,325,705 | 14,772,763 | +3.1% | 1.02 to 1.09 µs |
| baseline-h3 | 64 | 7,242,832 | 7,464,019 | +3.1% | 4.6 to 4.1 µs |
| json-comp | 4,096 | 1,169,582 | 1,087,939 | -7.0% | 55.1 to 59.2 µs |
| json-comp | 16,384 | 1,131,401 | 1,063,405 | -6.0% | 55.2 to 58.8 µs |

- json-comp is the one profile that dropped: gzip at level 2 (goose-http `v0.8.5`)
  costs about 4 µs more a request. Its responses are about 3% smaller, and the score
  scales by the square of the size ratio, about ×1.06, so its score should hold about
  even; the report gives rates, not sizes, so that is unchecked.
- 8gbit held at 49.4 K, at 37.9 µs a request against 40.5 µs.
- latency-1m held its rate, but its p99.9 rose from 269 µs to 3,505 µs, with p99 at
  168 µs against 160 µs; latency-10k didn't change. One run each, not looked into.
- The rest are within 3%: static-tls -1.5%, fortunes -1.2%, gateway-64 -1.3% and
  -0.6%, unary-grpc -1.4% at 256 connections. Memory fell on every profile but the
  gateways, production-stack, and connections-1m: baseline from 147 to 126 MiB, and
  static-h2 at 1,024 connections from 533 to 238 MiB.

The report's composite in the board's default view, `v0.5.25`'s run against this one:
HTTP/1.1 6,616.5 (5th of 42) to 6,639.9 (3rd of 43); HTTP/2 3,252.1 (7th of 24) to
3,431.7 (4th of 26); HTTP/3 1,661.1 to 1,690.8 (2nd of 16 in both); Gateway 2,988.1
to 2,974.1 (1st); gRPC 1,943.7 to 1,940.6 (3rd); WebSocket 2,893.8 to 2,888.8 (4th);
Database 1,904.5 to 1,896.8 (3rd). The fields grew since, and the main rows each
was compared with were measured on another day. In the HTTP/1.1 experimental league,
`v0.5.25`'s run put the entry 5th at 6,544, with async 52, json-comp 57, and 8gbit 58
points below their leaders; this report doesn't give that view.

### Plod v0.5.31, 2026-12-18

goose-http `v0.8.7` (`f1a970fe`) gives each TCP listener a 32 KiB `SO_RCVBUF` under a
memory budget, and a WebSocket a 16 KiB `TCP_NOTSENT_LOWAT`, so connections the loop
hasn't read no longer fill the container with receive queues (its task 081: all 43
attacks survived locally, each peak at most 2,005 MiB, where the board's run of
`v0.8.6` had two OOM kills). Plod `v0.5.31` (`0a11ba39`) moves to it; the entry
builds on it at `27e8a8bd`. Plod's `scripts/test.sh` passed on `0a11ba39`.

#2044 took the entry at `27e8a8bd` (`f4b3dbee`, on upstream's `main` at `757a15ac` as
before), pushed to `plod-v0.5.25` as a fast-forward at 13:14 UTC, with HttpArena's queue
empty, and its title and description name `v0.5.31`. `/resilience -f plod --save` was
requested about 13:25 UTC
([comment](https://github.com/http-arena/HttpArena/pull/2044#issuecomment-7841443343)),
and the bot reported at 15:17 UTC
([comment](https://github.com/http-arena/HttpArena/pull/2044#issuecomment-7844653570)),
committing the results as `d943b132`: 43 of 43 survived, where `v0.5.30` scored 41.
The highest peaks were pipelining-flood at 2,335 MiB, rapid-reset at 2,261 MiB, and
slow-read at 2,025 MiB, of 4,096. Liveness failures of 10% or more: rapid-reset 32.3%,
header-count-flood 20%, pipelining-flood 20%, ws-pong-flood 13.5%, json-nesting-bomb
10.5%, and fd-exhaustion 60% (not judged).

### Plod v0.5.32, 2026-12-18

goose-http `v0.8.8` (`731a1ff7`) puts gzip and deflate back at level 1, which the
board's run of `v0.5.30` favored (json-comp -7.0% above), and stops the ring's extra
enters once its completions fill its provided buffers. Those enters cost echo-ws at
16,384 connections about 13% more CPU a message since goose-http `v0.7.0`. Plod
`v0.5.32` (`f943bf7f`) moves to it; the entry builds on it at `5cbf55ce`. Plod's
`scripts/test.sh` passed on `f943bf7f`.

#2044 took the entry at `5cbf55ce` (`0927d46d`, on the bot's `d943b132`), pushed to
`plod-v0.5.25` as a fast-forward at 15:30 UTC with no run on the pull request queued,
and its title and description now name `v0.5.32`. `/benchmark -f plod --save` was
requested at once
([comment](https://github.com/http-arena/HttpArena/pull/2044#issuecomment-7844810314)).
Expected against `v0.5.30`'s run: echo-ws at 16,384 near 4.1 M, and json-comp near
1.17 M.

The bot reported at 16:58 UTC
([comment](https://github.com/http-arena/HttpArena/pull/2044#issuecomment-7847394724)).
All four compliance suites passed in full. Against `v0.5.30`'s run, the profiles that
moved by more than 2%:

| Profile | Connections | `v0.5.30` | `v0.5.32` | Change |
|---|---:|---:|---:|---:|
| json-comp | 4,096 | 1,087,939 | 1,184,343 | +8.9% |
| json-comp | 16,384 | 1,063,405 | 1,153,177 | +8.4% |
| echo-ws | 16,384 | 3,813,178 | 4,113,803 | +7.9% |
| echo-ws-pipeline | 16,384 | 57,754,748 | 61,703,731 | +6.8% |
| gateway-h3 | 64 | 201,292 | 206,638 | +2.7% |

- The rest are within 2%: fortunes +0.1% and async-db -0.6%, so their drops against
  main's entry repeat but don't grow; baseline-h2c at 4,096 -1.9%.
- latency-1m's p99.9 is back to 977 µs from 3,505 µs; 8gbit's from 4,210 to 1,142 µs.
- The composite against main's entry: HTTP/1.1 6,632.9 (3rd of 43), HTTP/2 3,416.2
  (4th of 26), HTTP/3 1,714.6 (2nd of 16), Gateway 2,988.7 (1st of 4), gRPC 1,949.9
  (2nd of 15), WebSocket 2,933.3 (3rd of 27; main's 2,958.1 was 2nd), Database 1,891.9
  (3rd of 19; main's 1,923.1 was 1st).

## Bounding production-stack's memory

Done (2026-10-23), after a review
(`build/reviews/resource-bounding-review-2026-10-23.md`, of which the issues were taken
and the cures only in part). Sizing the boxes for every wait goose-http allows,
`max_waiting` = `max_conns`, had committed 51, 306, and 816 MiB at 4, 24, and 64
workers. The cache now follows Plod's production guidance
([sizing a lane's admissions and boxes](../docs/best-practices/lanes.md#67-sizing-a-lanes-admissions-and-boxes),
and the decision of the same date):

- A worker admits at most 1,024 cache asks at once, less its pool's hand-overs (1,015
  at 24 workers), and answers one past them with
  503 `busy` at once. HttpArena's `scripts/lib/tools/h2load.sh` runs the reads at 1,024
  connections of `-m 16` streams, about 16,000 in flight, and the writes at 128 of
  `-m 8`; 60% of the reads go to `/api/`, so up to about 10,000 cache asks, some 400 a
  worker at 24 workers. How many the edge and authsvc let through at once is
  unmeasured. 64 refused 15% of a healthy load at 3 workers under 256 connections, and
  256 sat below that arithmetic (2026-10-23). A full lane box is 503 `unavailable`
  (`plod::try_ask`'s `http::FULL`); `http::TOO_LONG` is 500 `job_too_long`. Nothing
  retries.
- The route owns its waits (`plod::own_waits`), so the reply, the lane's refusal, the
  `TIMEOUT` (504, never asked again), and the `CLOSED` each reach it, and the admission
  is given back there. A plain paused route gets no `CLOSED` (its timer is cancelled),
  which would have lost the admission. Checked natively against a Postgres address
  that never answers, rounds of 600 parallel requests at 8 workers: every request was
  admitted and timed out, again after clients that left at 1 s; a hot id filled its
  lane's box and the rest got 503 at once; and 300 refusals from a closed port left the
  admissions whole.
- Each lane's box holds its share of the admissions, 1,024 at a lane per worker: 3 and
  10 lanes at their share refused nothing under healthy load (at 256 admissions, three
  runs each; at 1,024 under 1,024 connections, one run each). Each worker's box holds
  1,024 replies, the admission and the pool's hand-overs, and `max_waiting` is the
  admission. Admitting 1,024 and rounding the box up to 2,048 had put 80% of the boxes'
  memory in the workers' boxes, half of it never used (2026-10-23).
- The lanes reply with `plod::try_reply` and refuse with `plod::try_refuse` (Plod
  branch `try-reply`, for `v0.5.2`), which drop a reply that finds the worker's box
  full; a reply past one 512-byte message is 500 `reply_too_long`. Each lane checks
  `plod::still_wanted` before a job.
- `plod::try_ask`'s contract holds (its test, and the code): a refusal sends nothing,
  leaves no gather promise and no wait armed, and leaves `cx.state.use` as it was.

Boxes take 3.2, 19.1, and 51.0 MiB at 4, 24, and 64 workers, and the timer tables
180 KiB, 1.1 MiB, and 3 MiB, where `max_conns` made them 51, 306, and 816 MiB, and 3,
18, and 48 MiB. Measured before the workers' boxes shrank to 1,024 slots, on Docker
Desktop on an M1 Pro (2026-10-23, one run each), the
server on its own Postgres under wrk at 256 connections, 15 s on `/api/items/:id` and
10 s on `/api/me`: peak RSS (`VmHWM`) 52 MiB at 3 workers against 95a8822's 86 MiB, and
90 MiB at 10 workers against 209 MiB; every request answered 200 by both;
`/api/items/:id` at 315,000 and 390,000 requests a second against 303,000 and 378,000.
At 3 workers under 1,024 connections, 256 admissions had answered 67% with 200 and the
rest with 503; 1,024 answered every request with 200. validate.sh passes, 144 checks,
none failed, with the Plod commit seeded into the build's Goose cache, since the branch
isn't on GitHub yet. The dictionaries don't evict: the dataset bounds them.

Run D, 2026-10-23: production-stack under HttpArena's own h2load load (`-m 16` reads
plus the writes) through its edge, Ryzen 7 5800X3D, Ubuntu 26.04 in WSL2 (kernel
6.18.54.1), Docker Desktop 29.8.2, the harness in a container on the VM's host network.
`PROFILES=production-stack RUNS=1 bench/httparena.sh run`, the server on CPUs 0-3 (4
workers), the edge on 4-7, authsvc on 8-9, the cache on 10-10, and the load on 11-15;
HttpArena's network sysctls on, but for `netdev_max_backlog`, which Docker Desktop's
VM doesn't expose. `VmHWM` read from `/proc` once a second during the run.

| Build | Connections | Requests a second | 2xx | 503 | Other | Server `VmHWM` |
|---|---:|---:|---:|---:|---:|---:|
| 935abdf | 256 | 38,143 | 192,627 | 0 | 0 | 34.4 MiB |
| 935abdf | 1,024 | 32,352 | 165,323 | 0 | 0 | 38.7 MiB |
| 95a8822 | 256 | 37,200 | 188,609 | 0 | 0 | 84.8 MiB |
| 95a8822 | 1,024 | 30,141 | 154,025 | 0 | 0 | 88.9 MiB |

Neither build refused a request at 4 workers. The edge used all of its 4 CPUs (about
400%) while the server used under 190% of its 4, so the edge, not the server, set the
rate. The new build peaks at under half the memory, at the same rate or better.

## Settings tried and dropped (2026-12-11)

Two settings of the entry were measured before and after, and neither beat the runs'
spread, so neither is kept. Machine: Tiamat, AMD Ryzen 7 5800X3D, WSL2 kernel
6.18.58.1 (Ubuntu 26.04), Docker 29.8.2, HttpArena `58f6174`, entry at Plod `6003002b`
(goose-http `v0.6.0`), server on CPUs 0-3 and load on 4-15, `RUNS=1`, 5 s, three rounds
alternating the variants, each profile's best of its one run. Other agents' work shared
the machine between rounds, so the spread is wide: the entry's own json-comp at 4096
connections gave 53.8 K to 112.9 K in three rounds.

**json-comp's compression level.** The entry already compresses at level 1:
`http::Compression`'s default is `level: 1`, not 6 (`zstd_level` is 1 too, and the
profile's `Accept-Encoding: gzip, br` gets gzip). So the change tried was raising it.
Score proxy is rps / bytes-per-response squared (scaled by 1e3), bytes per response from
bandwidth over rate; per round, then the median:

| Level | Bytes per response | 4096: rps (rounds) | 4096: proxy (rounds, median) | 16384: rps (rounds) | 16384: proxy (rounds, median) |
|---|---:|---|---|---|---|
| 1 (the entry) | 1477 | 91.2 K, 53.8 K, 112.9 K | 41.8, 24.7, 51.7; **41.8** | 79.8 K, 79.9 K, 83.8 K | 36.6, 36.6, 38.4; **36.6** |
| 2 | 1466 | 79.1 K, 91.9 K, 92.3 K | 36.8, 42.8, 42.9; **42.8** | 71.5 K, 79.4 K, 79.0 K | 33.3, 36.9, 36.8; **36.8** |
| 6 | 1338 | 57.8 K, 63.3 K, 73.5 K | 32.3, 35.3, 41.1; **35.3** | 49.8 K, 59.7 K, 68.6 K | 27.8, 33.3, 38.3; **33.3** |

Level 2 saves 0.7% of the bytes and its proxy is level 1's within the spread. Level 6
saves 9.4%, which the squared ratio turns into 1.2 times the score at equal rate, but
it costs 20 to 30% of the rate, so its proxy is lower. Level 1 stays. Levels 3 and 4
were not measured, since 2 showed no gain. HttpArena's standard rules don't set a
level, but an entry's compression is "the framework's built-in response compression",
which this is.

**8gbit's `ring_buffer_size` at 16384** (default 4096), so that a 10 KB TLS record
arrives in one completion. 8gbit's CPU per request, the fixed-rate profile's score, in
microseconds over the three rounds:

| | Rounds | Median |
|---|---|---:|
| 4096 | 42.03, 37.56, 37.96 | 37.96 |
| 16384 | 37.82, 38.27, 36.81 | 37.82 |

No gain: the rate held at 0.954 to 0.964 of the 50,000 offered in every run of both,
so the profile's number isn't comparable with a run that held the rate either way.
json-tls (148 K and 154 K medians) and static-tls (120 K and 136 K) moved less than
their own spread, and one json-tls run at 16384 read 52.9 K in the first round, in the
same round as the 4096 run's 146.7 K. The memory cost is not per connection: the
provided buffers are the worker's, 64 of them (`ring_buffers`), so 16384 holds 1 MiB a
worker whatever its connections, 4 MiB at 4 workers. 8gbit's peak memory read 27 MiB
at 4096 and 28 to 29 MiB at 16384. Not kept because it gives no gain, and because HttpArena's standard mode allows
a non-default setting only where the framework's production guide recommends it, and
lists custom buffer sizes under tuned mode.

**`-flto=auto` in the compiler wrapper** (2026-12-11), so that the packages' C shims
inline into the Goose program. The wrapper compiles every shim object and runs the
final link, goose-tls's CMake build included, so LTO applies throughout: the
plain binary's global shim functions fell from 118 to 7 (`nm`) and its calls into
`ur_`, `urp_`, and `net_` functions from 245 to 132 (`objdump`). The build took 0.3 s
more for `server` (22.3 s) and 1.9 s more for `server-tls` (29.1 s), and the
binaries shrank 0.4% and 1.0%. Measured on Tiamat (Ryzen 7 5800X3D), WSL2 kernel
6.18.58.1, Docker 29.8.2, HttpArena `58f6174`, the entry at `ec905017`, server on
CPUs 0-3 and load on 4-15 with 4 threads, the port range widened to 1024-65535,
`RUNS=3` of 5 s, in two rounds alternating the variants (09:36-10:30 UTC) with no
other agent's load running. Each cell is the harness's best of three runs, per round:

| Profile | Connections | `-O3 -march=native` | With `-flto=auto` | Change, mean of rounds | Runs' range, both |
|---|---:|---|---|---:|---|
| baseline | 4,096 | 555 K, 564 K | 561 K, 554 K | -0.5% | 467-564 K |
| pipelined | 4,096 | 5.63 M, 5.66 M | 5.65 M, 5.70 M | +0.6% | 4.98-5.70 M |
| json-tls | 4,096 | 188 K, 190 K | 192 K, 186 K | +0.1% | 182-192 K |
| baseline-h2c | 256 | 4.73 M, 4.75 M | 4.76 M, 4.78 M | +0.8% | 4.50-4.86 M |
| baseline-h2c | 1,024 | 4.72 M, 4.69 M | 4.76 M, 4.69 M | +0.5% | 4.65-4.91 M |
| baseline-h2c | 4,096 | 4.49 M, 4.47 M | 4.58 M, 4.52 M | +1.6% | 4.50-4.74 M |
| static-h2 | 256 | 269 K, 271 K | 273 K, 271 K | +0.9% | 261-276 K |
| static-h2 | 1,024 | 254 K, 258 K | 256 K, 257 K | 0% | 244-264 K |
| async | 32,000 | 270 K, 269 K | 277 K, 274 K | +2.4% | 257-277 K |

Server CPU moved by at most 4% either way (pipelined's rose 4% with its rate). Every
change is smaller than its runs' range, so it isn't kept.

**`-flto=auto` again** (2026-12-12), under the rule for a setting since 2026-12-12:
three alternated rounds, kept if every profile's mean is equal or higher, even within
the spread. The entry at Plod `1522cdfc` (`v0.5.19` with goose-http `v0.6.5`,
goose-tls `v0.0.9`, goose-postgres `v0.0.17`), otherwise as the first try: Tiamat,
WSL2 kernel 6.18.58.1, Docker 29.8.2, HttpArena `58f6174`, `bench/httparena.sh run`
with `RUNS=3` of 5 s, server on CPUs 0-3 and load on 4-15 with 4 threads, the port
range 1024-65535, each chunk under the machine's benchmark lock with no other load.
Rounds in the order base and LTO, LTO and base, base and LTO (19:57-21:06 UTC). Each
cell is the harness's best of three runs, per round, then their mean; every answer
2xx:

| Profile | Connections | `-O3 -march=native` | With `-flto=auto` | Change of mean |
|---|---:|---|---|---:|
| async | 32,000 | 288 K, 294 K, 290 K; 291 K | 288 K, 299 K, 289 K; 292 K | +0.5% |
| baseline-h2c | 256 | 5.34 M, 5.28 M, 5.18 M; 5.26 M | 5.30 M, 5.41 M, 5.42 M; 5.37 M | +2.1% |
| baseline-h2c | 1,024 | 5.28 M, 5.32 M, 5.30 M; 5.30 M | 5.27 M, 5.28 M, 5.24 M; 5.27 M | -0.6% |
| baseline-h2c | 4,096 | 5.05 M, 4.99 M, 5.01 M; 5.01 M | 5.00 M, 5.02 M, 4.92 M; 4.98 M | -0.7% |
| static-h2 | 256 | 344 K, 347 K, 346 K; 346 K | 344 K, 337 K, 348 K; 343 K | -0.9% |
| static-h2 | 1,024 | 314 K, 315 K, 314 K; 314 K | 303 K, 310 K, 321 K; 312 K | -0.9% |
| pipelined | 4,096 | 6.38 M, 6.26 M, 6.20 M; 6.28 M | 6.17 M, 6.07 M, 6.37 M; 6.20 M | -1.2% |
| baseline | 4,096 | 580 K, 558 K, 558 K; 565 K | 572 K, 568 K, 555 K; 565 K | -0.1% |

Five of the eight means fell, so `-flto=auto` isn't kept, though each change is again
within the rounds' spread.

## The entry's tier

`meta.json`'s `type` places a framework in one of three tiers, which grade only how
proven it is in production (`site/content/docs/add-framework/implementation-rules/frameworks/`,
checked 2026-10-19): flagship (real applications built and run on it at scale, actively
maintained), emerging (a genuine, working server, not yet production-proven), and
experimental (very new work, hidden on the leaderboard unless a reader opts in). The
entry picks its tier, and HttpArena's maintainers may change it on review. Aegon entered
as experimental.

The entry enters as experimental, as Aegon did, and asks for emerging later
(2026-10-23, replacing the plan of 2026-10-19 to enter as emerging). A tier changes by
a pull request that edits `meta.json`'s `type`, which the maintainers accept or not;
they also move entries themselves (viltrum went from emerging to experimental with its
1.1.0 update, 2026-10-21). The request for emerging goes with a substantive update, such
as the Postgres profiles. Until then, the leaderboard hides the entry unless a reader
opts in.

HttpArena's only requirement of a framework entry is that it implements HTTP itself and
passes `validate.sh` on its own (2026-10-23, replacing a list of conditions for
emerging set on 2026-10-19). What follows is this project's own bar, held so that a
crash doesn't surface on a public leaderboard, and the case the request for emerging
makes:

1. Releases to rely on: tagged versions with a changelog, under the new name (task 046),
   and goose-http's API settled (its task 027).
2. Correctness beyond HttpArena's validation: h2spec passing (goose-http's tasks 014.01
   and 061, over h2c and TLS on each loop), the parsers of what a client sends fuzzed
   (goose-http's `fuzz/`: the request head and chunked body, HPACK, h2 frames, and
   multipart, an hour each with no finding, 2026-10-23, its `docs/development.md`), the
   limits and timeouts documented, and no known crash open. A security audit after
   Cloudflare's security-audit skill (2026-10-23) found one issue, `plod::cors`
   echoing any origin with credentials under `*`, fixed the same day.
3. Documentation for writing an application: the tutorial and best-practices guides.

goose-http's own benchmark entry (its `bench/httparena/`, of type `engine`) isn't
submitted for now (2026-10-23); Plod's is the only one.

Flagship needs applications in production that others built and run. snowtime-native
in production is a start on that, not enough on its own.

## Beyond HttpArena: one binary

The same packages serve a second target: a server that is its own reverse proxy, as
snowtime-native's edge is today (`crates/host/src/edge/`, over rustls and
rustls-acme). It gets certificates from Let's Encrypt through TLS-ALPN-01, chooses h2 or
HTTP/1.1 by ALPN, redirects plaintext HTTP, and runs on SQLite. A goose-rest program
should do all of that in one process, and still run behind Caddy or nginx. That adds
SNI, swapping certificates while running (goose-tls tasks 001 and 003), and ACME, a
package of its own (task 049), to what HttpArena needs.

SQLite scores nothing on HttpArena. goose-sqlite comes before goose-postgres because it
needs no network code, and because goose-rest needs a database for its own examples
(task 035's data access) and for the one-binary target.

goose-tls, goose-sqlite, goose-hash, and goose-postgres follow goose-compress's layout.
The first three are on GitHub at `v0.0.1` (2026-10-19); goose-postgres stays local
until it has working code.

## Order

1. Task 046's rename and task 050's use-case enum, then the entry with the six HTTP/1.1
   profiles goose-rest already serves.
2. TLS: goose-tls task 001, then HTTP/1.1 over TLS in goose-http (task 014, phase 2),
   then json-tls and 8gbit in the entry. kTLS (task 014, phase 3) matters for 8gbit's
   CPU score.
3. goose-sqlite task 001, beside TLS.
4. Postgres: outbound TCP connections in goose-http (task 053), then goose-postgres
   task 001, then async-db, the two gateway profiles, and production-stack.
5. WebSocket in goose-http (task 054), then the three echo profiles.
6. h2c, then h2 over TLS (goose-http task 014, phases 4 and 5), then the four h2
   profiles.
7. h3 (asked for 2026-10-24), and gRPC.

## Hashes

SCRAM-SHA-256 for Postgres, WebSocket's handshake, and a JWT verifier need SHA-1,
SHA-256, HMAC, and PBKDF2. Goose's stdlib has none of them (checked 2026-10-19), so
they go in goose-hash, a package of its own in Goose (its `docs/decisions.md` has the
reasons). Its task 001, done in `v0.0.1`, came before goose-http's WebSocket and
goose-postgres; its task 002 closes the speed gap to OpenSSL and the Rust and Zig
implementations.

## Acceptance criteria

- [x] goose-http has tasks for outbound connections (053) and WebSocket (054), and its
      task 014 records this order (2026-10-19, on goose-http's `main`)
- [x] The entry submitted as experimental (merged 2026-10-25)
- [ ] The project's own bar met, as "The entry's tier" lists, and a pull request
      setting `meta.json`'s `type` to `emerging` accepted
- [x] The entry runs the six HTTP/1.1 profiles; `validate.sh` passes and the results are
      saved (2026-10-24)
- [x] json-tls and 8gbit in the entry, passing HttpArena's TLS checks (2026-10-24)
- [x] gateway-64, gateway-h3, and production-stack in the entry (2026-10-23)
- [x] The three WebSocket profiles in the entry (2026-10-24)
- [x] The four h2 profiles in the entry (2026-10-24)
- [x] baseline-h3 and static-h3 in the entry, measured against Aegon and zix-http3
      (2026-10-24: "The board, 2026-10-24", and zix-http3 under "The pull request")
