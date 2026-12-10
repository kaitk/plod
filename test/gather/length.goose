// A body with a Content-Length, gathered as a chunked one is: in a run of
// its head that grows as the body fills it, never past twice what it holds.
import std;
import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    let text = head(100000);
    var caps: i64[>..] = [];
    expect::same(expect::body_of(gather(text, 100000, 1 << 20, caps)), "100000 d", "with a length");
    // The head, then growing with the 8 KB pieces.
    let h = text.len;
    assert(caps.len == 1 + (100000 + 8191) / 8192);
    assert(caps[0] == h && caps[caps.len - 1] >= h + 100000);
    for i in caps.len - 1 { assert(caps[i + 1] >= caps[i] && caps[i + 1] <= 2 * (h + min(100000, (i + 1) * 8192))); }
    print("a body with a length: ok");
}
