// A chunked body, gathered in a run of its head that grows as the body
// fills it, never past twice what it holds.
import std;
import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    var caps: i64[>..] = [];
    let h = head(-1).len;
    expect::same(expect::body_of(gather(head(-1), 50000, 1 << 20, caps)), "50000 b", "chunked");
    // The head, then growing with the 8 KB pieces.
    assert(caps[0] == h && caps[caps.len - 1] >= h + 50000);
    for i in caps.len - 1 { assert(caps[i + 1] >= caps[i] && caps[i + 1] <= 2 * (h + min(50000, (i + 1) * 8192))); }
    print("a chunked body: ok");
}
