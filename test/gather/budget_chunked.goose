// A chunked body against the gather budget: it's promised its bytes as they
// arrive, so one the budget can't hold gets 503 once it outgrows it, and the
// connection closes, and one it can hold is gathered whole.
import std;
import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    // 100,000 bytes at a limit of 1 MB, past a budget of 40,000 bytes: 503
    // partway, after the pieces the budget held.
    var some: i64[>..] = [];
    expect::same(gather(head(-1), 100000, 1 << 20, some, 40000), str(UNAVAILABLE_CLOSE, "\r\nclosed"), "past the budget");
    assert(some.len > 2);
    // A limit of 60,000 within a budget of its head and that: gathered whole,
    // however the run grows.
    var caps: i64[>..] = [];
    let h = head(-1).len;
    expect::same(expect::body_of(gather(head(-1), 60000, 60000, caps, h + 60000)), "60000 r", "a limit within it");
    print("a chunked body against the budget: ok");
}
