# 066: The HttpArena entry's memory floor

Status: in-progress (asked for 2026-12-14)

On HttpArena's board, Plod's entry holds 220 to 240 MiB on rows whose connections
cost little: `latency-10k-1024` (h1) 222 MiB, `baseline-h2c-256` 230 MiB,
`baseline-h2-256` 236 MiB, and `echo-ws-512` 224 MiB (the PR's run of 2026-12-14,
Plod `v0.5.21`, goose-http `v0.6.6`, 64 workers). goose-http's task 079 cut what an h2
connection holds, and the rows it aimed at fell: `baseline-h2c-4096` from 354 to
274 MiB and `json-h2c-4096` from 462 to 398 MiB, against the run of 2026-12-13 on Plod
`v0.5.20`. The floor didn't move. At 64 workers it is about 3.5 MB a worker, before
any connection, against goose-http's own 375 KB a worker in task 079.

Find where the floor goes and keep only what the entry needs. Pack what stays with
what Goose offers, as task 079 did: packed layouts without padding, arrays whose
length is stored inline (`T[varint]`), and values held as one inline block, so a
worker or connection pays for what it holds rather than for its largest case
(spec §3.3). Data every worker reads and none writes is kept once, not once a
worker, where Goose allows it: static data is shared by every thread (spec §1.2),
and goose-http's shared blobs hold bytes many threads read (`http.shared`).

### How HttpArena counts memory

The column is `docker stats`' figure, the peak over the run: the container cgroup's
`memory.current` less its `inactive_file` (HttpArena's `scripts/lib/stats.sh`, and
`scripts/conn_hold.py`, which says so). It counts the process's anonymous memory,
the kernel's for the container (sockets, io_uring's rings, page tables), and active
page cache, such as files read twice. HttpArena's scripts don't set transparent huge
pages, so the host's kernel default applies.

### On Docker Desktop, arm64: the idle floor is mostly huge pages (2026-12-14)

M1 Pro, Docker Desktop's VM (Linux 7.0.14-linuxkit, arm64, 10 CPUs, transparent huge
pages `always`, `defrag` `madvise`), the entry's image built from its Dockerfile
(Ubuntu 26.04, glibc 2.43), run with HttpArena's `dataset.json` and `static/` mounted,
no database, and `--cpuset-cpus` choosing the worker count (one worker a CPU). No
connections; sampled 3 s after start. `docker stats` is `memory.current` less
`inactive_file`; Private_Dirty and AnonHugePages are the process's `smaps_rollup`.
In KB:

| Workers | `docker stats` | Private_Dirty | AnonHugePages |
|---|---|---|---|
| 2 | 14,028, 15,760 | 5,760, 5,752 | 4,096, 4,096 |
| 4 | 29,660, 31,988 | 19,148, 19,152 | 16,384, 16,384 |
| 8 | 39,140, 35,256, 49,364, 44,996, 50,660 | 29,596, 25,516, 39,824, 35,732, 37,776 | 24,576, 20,480, 34,816, 30,720, 32,768 |
| 10 | 48,336, 58,572 | 34,824, 47,080 | 28,672, 40,960 |

Kernel memory was 1.5 to 2.8 MB and sockets 0; the rest is anonymous. Private_Dirty
less AnonHugePages, the program's small pages, stays at 1.7 to 6.1 MB at every worker
count. The growth with workers is 2 MB huge pages, and which regions get one varies
from run to run, hence the spread at 8 and 10.

At 8 workers, each worker thread has a 2 MB mapping on a 64 MB boundary, wholly
resident as one huge page and flagged `hg` (`MADV_HUGEPAGE`): glibc's malloc arena
for that thread. Goose's own data stacks are flagged `nh` (`MADV_NOHUGEPAGE`, the
runtime's `runtime_impl.h`) and hold under 1 MB. With the huge-page setting at
`madvise` instead, 8 workers still held 35.7 MB, because the arenas ask for huge
pages themselves. glibc tunables, three runs each at 8 workers, `docker stats` in KB:

| `GLIBC_TUNABLES` | `docker stats` | AnonHugePages |
|---|---|---|
| none | 49,364, 44,996, 50,660 | 34,816, 30,720, 32,768 |
| `glibc.pthread.stack_hugetlb=0` | 49,880, 35,108, 37,104 | 34,816, 24,576, 20,480 |
| that and `glibc.malloc.arena_max=1` | 26,044, 23,712, 20,956 | 10,240, 6,144, 4,096 |

With a single arena, 8 idle workers hold about half. What allocates with malloc in
each worker (goose-http's C, such as `shim/mail.c` and `shim/uring.c`, and Goose's
runtime) isn't traced yet, and neither are the huge pages left with one arena.
These are measurements on Docker Desktop, not on HttpArena's host, whose huge-page
setting is unknown; the board's floor, about 3.5 MB a worker, fits arenas of 2 MB
with huge pages. A single arena for 64 workers may cost throughput where workers
malloc on a hot path, which needs measuring before it's chosen.

Logs: `idle.sh` and its outputs in the session's scratch directory; not kept.

### On Linux x86-64: huge pages in the mailbox's key table (2026-12-14)

Enkidu: AMD Ryzen 7 PRO 6850U, 16 logical CPUs, WSL2 (kernel
6.18.58.1-microsoft-standard-WSL2, Ubuntu 26.04), Docker Engine 29.1.3 in the
distribution, cgroup v2. Transparent huge pages were `madvise`, `defrag` `madvise`,
and went back to that after each script. The entry's image from its Dockerfile at
Plod `3d592ffe`; HttpArena's `dataset.json` and `static/` at `e5ffc44` mounted; no
database. The figure is HttpArena's (`memory.current` less `inactive_file`), in KB.
Idle samples are 3 s after start with no connections, `--cpuset-cpus` choosing the
worker count; 64 workers come from a scratch `server.goose` that sets
`cfg.workers = 64`, on all 16 CPUs.

| Workers | huge pages `always` | `madvise` |
|---|---|---|
| 1 | 4,008, 2,980 | 3,260, 3,196 |
| 2 | 8,056, 8,224 | 3,764, 3,780 |
| 4 | 13,656, 14,172 | 5,988, 5,748 |
| 8 | 18,520, 16,212 | 10,612, 9,920 |
| 16 | 50,424, 44,720 | 17,756, 18,240 |
| 64 | 100,156, 163,764, 165,968, 150,928, 149,608 | 63,928, 63,580, 63,372, 63,476, 63,552 |

Under `madvise` no page is huge, and a worker costs about 0.96 MB. At 64 workers that
is 50.7 MB anonymous and 10.8 MB kernel (170 KB a worker). Of the anonymous memory,
the data stacks (`nh`) hold 28.1 MB (440 KB a worker), each worker's malloc arena
204 KB on a 64 MB boundary without `hg` (13 MB), and the rest about 9 MB. The arenas
here take no huge pages under either setting.

Under `always` the growth is huge pages in mappings of 8 MB and 4 KB, or several such
merged, flagged neither `hg` nor `nh`: glibc's mmap'd chunks. A bpftrace uprobe on
libc's allocators at 16 workers, the server binary run on the host during start-up,
found one calloc of 8,388,608 bytes a worker, from `mail_open` in goose-http's
`shim/mail.c`: the mailbox's `live` table, a key for each of `max_conns` (65,536)
connection slots, the worker's own, and each h2 stream's, 2^20 in all. Its comment
counts on calloc's lazy zeroes so that only the keys in use cost memory. A huge page
undoes that: the worker's key, which every box marks as it opens, commits the first
2 MB, and h2 streams' keys commit 2 MB more each time they reach another 2 MB of the
table. That is the board's 3.5 MB a worker (inferred, since HttpArena's host setting
isn't known: `always` is the default on RHEL and Fedora; Ubuntu's is `madvise`).
The other large allocations at start-up are 256 KB of provided buffers a worker
(`ur_ring_init`, aligned_alloc).

glibc's tunables, the fix's parent, 3 runs at 16 workers and 1 at 64:

| `GLIBC_TUNABLES` | 16, `always` | 64, `always` | 16, `madvise` | 64, `madvise` |
|---|---|---|---|---|
| none | 36,948, 26,268, 45,760 | 163,764 | 18,268, 17,580, 17,796 | 63,580 |
| `glibc.pthread.stack_hugetlb=0` | 43,188, 40,276, 33,812 | 165,968 | 17,240, 17,792, 17,636 | 63,372 |
| that and `glibc.malloc.arena_max=1` | 32,036, 23,784, 25,504 | 86,116 | 17,948, 17,952, 17,572 | 63,492 |

`stack_hugetlb=0` marks glibc's thread stacks `nh`, which hold no huge page here
anyway. One arena lowers `always`'s figure for a reason not traced; under `madvise` it
changes nothing, so it isn't worth its risk on a hot path. Why arm64's arenas above
ask for huge pages (`hg`) where x86-64's don't is open, and so is the fix's effect
there.

The fix is goose-http's `82d4356f`: `mail_open`
advises `MADV_NOHUGEPAGE` over the table's whole pages. Measured with that `mail.c`
in the entry's build (a scratch image whose build stage replaces it in Goose's
package cache), paired with the parent; 64 workers on CPUs 0 to 11, host network,
h2load on CPUs 12 to 15. Peak of the figure sampled each second, one run each:

| Load | `always`, parent | `always`, fix | `madvise`, parent | `madvise`, fix |
|---|---|---|---|---|
| idle (2 runs) | 150,928, 149,608 | 71,608, 67,536 | 63,476, 63,552 | 63,540, 63,652 |
| 1,024 h1 connections, 10 requests/s each, `/baseline11` | 176,520, 139,976 | 78,796 | 74,236, 75,432 | 74,080 |
| h2c, 1,024 connections, `-m 100`, `/baseline2` | 157,756, 162,888 | 110,420 | 92,652, 92,924 | 92,136 |
| h2c, 4,096 connections | 163,268, 183,700 | 98,908 | 95,424, 94,432 | 94,140 |

With the fix, `always` holds what `madvise` holds. Paired for requests a second, the
same setup under `always`, h2load `-m 100 --warm-up-time 3 -D 10`, 3 rounds
alternating parent and fix; requests a second, then the peak figure in KB:

| h2c | parent | fix |
|---|---|---|
| 1,024 connections | 2,098,140, 2,073,410, 1,980,970 (mean 2,050,840) | 2,092,690, 2,049,370, 2,064,290 (2,068,783) |
| peak | 174,508, 202,592, 178,164 | 105,148, 103,256, 101,496 |
| 4,096 connections | 2,128,540, 2,112,740, 2,098,530 (2,113,270) | 2,123,310, 2,092,280, 2,073,400 (2,096,330) |
| peak | 159,460, 128,908, 175,300 | 100,564, 101,040, 103,908 |

The means differ by +0.9% and −0.8%, inside each side's spread. Released as goose-http
`v0.6.7` (2026-12-14).

Scripts and outputs: the session's scratch directory; not kept.

### Candidates beyond the arenas

From the code, not yet measured:

- Each worker keeps its own static-file cache, a budget of 1 MiB
  (`STATIC_CACHE`), which HttpArena's 43 files of up to 64 KB fill to 0.7 MB:
  about 45 MB over 64 workers on the static profiles, the same bytes 64 times.
- Each worker copies the dataset (`Item`, with `u8[..64]`, `u8[..24]`, and six
  `u8[..24]` tags inline, about 300 bytes an item whatever its strings' lengths)
  and the fortunes template.
- Every connection's handler state (`St`) holds an `http::FileBody`, an
  `http::WebSocket`, and a `pg::Ticket` inline, whatever its route uses.
- goose-http's fixed buffers per worker: 64 ring buffers of 4 KB, a ring of 4,096
  entries (the kernel's, counted in the cgroup), and the mailbox's 256 slots of
  256 bytes (1,024 of 512 with production-stack's cache). `max_conns: 65536` sizes
  the mailbox's key table to about a million keys and the timer table to 65,536
  cells, both allocated lazily, so they count only as touched.
- Data stacks keep their highest point committed after a large request; the
  pinned Goose (`v2026.6`) has `trim_memory()`, which the entry doesn't call.
- Under load, the peak: task 079 saw `VmHWM` run 30 to 50 MB above its sample while
  connections opened.

## Acceptance criteria

- [ ] The floor on a Linux x86-64 host, as HttpArena counts it, idle and busy, at 4,
      16, and 64 workers, with the host's huge-page setting recorded, split into
      arenas, thread stacks, data stacks, goose-http's buffers, the entry's own
      data, kernel memory, and page cache
- [ ] What mallocs in each worker named, by caller, and the arenas' huge pages
      avoided at their source, or a reason recorded why not; a fix in goose-http's
      C or Goose's runtime goes to that repository
- [ ] Each candidate above measured, then done or recorded as not worth its cost:
      read-only data kept once rather than once a worker, per-connection state
      only for the routes that need it, and what stays packed with Goose's
      variable-class layouts
- [ ] Each change measured in `docker stats`' figure at 1,024 and 4,096 connections
      and in requests a second on the profiles it touches, paired against its parent
- [ ] A memory trace each second through warm-up, load, and close, for the peak
      the board reports
