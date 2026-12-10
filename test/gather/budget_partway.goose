// The worker's gather budget promises a body its bytes as they arrive: a
// 1 MiB body trickled a byte at a time holds only what it has sent, so a
// body beside it gathers under a budget far below 1 MiB, and one that
// outgrows the budget partway gets 503 unavailable with Retry-After, and the
// connection closes. Through plod::serve_one too.
import std;
import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    http::gather_budget(100000);
    let big_text = head(1 << 20);
    let big, status = http::parse(big_text);
    assert(status == 200);
    var a = Conn { req: big };
    var a_out: u8[>..] = [];
    send(a, a_out, http::REQUEST, "", 1 << 20);
    let body = letters(30000);
    for i in 3000 {
        send(a, a_out, http::BODY, body[i..i + 1], 1 << 20);
        // Promised no more than twice what it holds.
        assert(a.st.ex.run.most <= 2 * a.st.ex.run.len);
    }
    assert(a_out.len == 0);
    print("a 1 MiB body, 3000 bytes in: ", a.st.ex.run.most - a.st.ex.run.head, " bytes promised past its head");

    let small_text = head(30000);
    let small, ok = http::parse(small_text);
    assert(ok == 200);
    var b = Conn { req: small };
    var b_out: u8[>..] = [];
    whole(b, b_out, body);
    expect::same(expect::body_of(b_out), "30000 v", "a body beside it");

    // The rest of the 1 MiB comes until the budget can't hold it.
    var sent = 3000;
    while a_out.len == 0 {
        send(a, a_out, http::BODY, body[..8192], 1 << 20);
        if a_out.len == 0 { sent += 8192; }
    }
    expect::same(a_out, UNAVAILABLE_CLOSE, "past the budget partway");
    assert(!a.keep && (a.st.ex.mode & plod::GATHERING) == 0 && http::gather_promised == 0);
    print("refused partway after ", sent, " bytes, and closed");

    // Through serve_one: the route runs once, and the body is refused as it
    // comes.
    let text = str(head(100000), letters(100000));
    var runs = 0;
    var app = plod::NoState { .. };
    let out = plod::serve_one(text, app, St { .. }) { cx =>
        runs++;
        route(cx, 1 << 20);
    };
    expect::same(out, UNAVAILABLE_CLOSE, "a length past the budget");
    assert(runs == 1 && http::gather_promised == 0);
    // A budget of the head and the body takes it.
    http::gather_budget(head(100000).len + 100000);
    expect::same(expect::body_of(plod::serve_one(text, app, St { .. }) { cx =>
        route(cx, 1 << 20);
    }), "100000 d", "a length within the budget");
    http::gather_budget(http::GATHER_BUDGET);
    print("the budget as a body arrives: ok");
}
