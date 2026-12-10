// One worker's gather budget across exchanges: a body that doesn't fit
// beside the bytes another holds, a route on plod::body_in_pieces beside
// them, and a body that fits once another has finished.
import std;
import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    let one = head(30000).len + 30000;
    http::gather_budget(one + 100);
    let body = letters(30000);
    let text = head(30000);
    let req, status = http::parse(text);
    assert(status == 200);

    // a holds the 10,000 bytes it has sent; b, beside it, gets 503 when its
    // 30,000 come, and closes.
    let held = one - 20000;
    var a = Conn { req: req };
    var a_out: u8[>..] = [];
    send(a, a_out, http::REQUEST, "", 1 << 20);
    send(a, a_out, http::BODY, body[..10000], 1 << 20);
    assert(http::gather_promised == held && a_out.len == 0);
    var second = Conn { req: req };
    var second_out: u8[>..] = [];
    send(second, second_out, http::REQUEST, "", 1 << 20);
    assert(second_out.len == 0);
    send(second, second_out, http::BODY, body, 1 << 20);
    expect::same(second_out, UNAVAILABLE_CLOSE, "beside another");
    assert(!second.keep && http::gather_promised == held);

    // A route on plod::body_in_pieces beside it reads its body.
    var pieces = Conn { req: req };
    var pieces_out: u8[>..] = [];
    send(pieces, pieces_out, http::REQUEST, "", -1);
    send(pieces, pieces_out, http::BODY, body[..20000], -1);
    send(pieces, pieces_out, http::BODY, body[20000..], -1);
    send(pieces, pieces_out, http::END, "", -1);
    expect::same(expect::body_of(pieces_out), "30000", "in pieces beside it");
    assert(http::gather_promised == held);

    // Once a has its answer, the budget is free, and the next body fits.
    send(a, a_out, http::BODY, body[10000..], 1 << 20);
    send(a, a_out, http::END, "", 1 << 20);
    expect::same(expect::body_of(a_out), "30000 v", "the first");
    assert(http::gather_promised == 0);
    var third = Conn { req: req };
    var third_out: u8[>..] = [];
    whole(third, third_out, body);
    expect::same(expect::body_of(third_out), "30000 v", "after the first");
    assert(http::gather_promised == 0);
    print("a budget shared by exchanges: ok");
}
