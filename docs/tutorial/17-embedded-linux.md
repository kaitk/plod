# 17. Embedded Linux

A board that runs embedded Linux has megabytes of memory, not gigabytes, and its
programs are built on another machine, with the board's cross compiler. Plod is
written in Goose with no C of its own, so its programs cross-build for
embedded Linux boards the same way goose-http's do: with `goose build --cc`
and the board's C cross compiler. goose-http's
[embedded Linux guide](https://github.com/kaitk/goose-http/blob/main/docs/embedded.md)
covers distribution cross compilers, Yocto SDKs, board requirements, and checks to run
on the board.

[`examples/device`](../../examples/device/) defines a board API from a schema. It
serves temperature and uptime from sysfs and `/proc`, settings that set an LED's
brightness through sysfs and are checked against the schema's bounds, a firmware upload,
bearer-token protection for writes, CORS, and a web page. It runs on one worker with
small limits:

```rust
    let cfg = http::Config {
        workers: 1, max_body: api::MAX_BODY, max_conns: 64, ring_entries: 256, ring_buffers: 64, ..
    };
```

Environment variables (`THERMAL`, `LED`, `UPTIME`) name the hardware paths, so the
example also runs on a laptop, and its test uses files in place of sysfs.
`scripts/test-aarch64.sh` cross-builds every example for aarch64 in an amd64 container,
then runs the checks in an arm64 container and prints each example's peak RSS:

```sh
scripts/test-aarch64.sh
```

In that test, `examples/device` reached a peak RSS of 4,728 kB with one worker. None of
the examples has run on a board yet. [Development](../development.md#run-the-examples-on-arm64)
covers the setup, and how it measures.

---

[Index](README.md) · Previous: [16. Testing the application](16-testing.md) · Next:
[Best practices](../best-practices/README.md)
