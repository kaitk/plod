// What the tests share. Each test's root imports test/ as the package expect:
//
//   import expect from "../";
//
// which also reaches test/gen/'s generated modules, as
// `import expect.gen.api_gen;`.
namespace expect;

import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";

// A stream as the loop gives an exchange, for a test that plays the loop:
// its address in box, in slot, and room in the worker's timer table for 16
// waits, as Config.max_waiting gives the loop's, unless the test made the
// table itself (http::timer_reset).
fn stream_in(box: http::Box, slot: i64 = 0) -> http::Stream {
    if http::wait_timers.capacity == 0 { http::timer_reset(http::wait_timers, 16); }
    return http::Stream { later: http::address(box, http::later_draw(slot)) };
}

// Fails the test unless got is want, and shows both.
fn same(got: const u8[:], want: const u8[:]) {
    if got != want {
        print("got:\n", got, "\nwant:\n", want);
        assert(false);
    }
}

// same, naming what it compares.
fn same(got: const u8[:], want: const u8[:], what: const u8[:]) {
    if got != want {
        print(what, ":\ngot:\n", got, "\nwant:\n", want);
        assert(false);
    }
}

// A whole answer's body and status line.
fn body_of(out: const u8[:]) -> const u8[:] { out[find(out, "\r\n\r\n") + 4..] }

fn status_of(out: const u8[:]) -> const u8[:] { out[..find(out, "\r\n")] }

// A request without a body, with Host and then fields.
fn request(method: const u8[:], target: const u8[:], fields: const u8[:] = "") -> u8[>..] {
    str(method, " ", target, " HTTP/1.1\r\nHost: x\r\n", fields, "\r\n")
}
