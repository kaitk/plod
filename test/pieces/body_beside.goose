// plod::body beside plod::body_in_pieces, before it and after it: the
// second read fails with body_already_read.
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    let first, l1 = upload(post("", 100), 1 << 20, "first");
    expect::same(expect::body_of(first), "{\"error\":\"body_already_read\"}", "body_in_pieces after body");
    expect::same(l1, "", "body_in_pieces after body's calls");
    let after, l2 = upload(post("", 100), 1 << 20, "after");
    expect::same(expect::body_of(after), "{\"error\":\"body_already_read\"}", "body after body_in_pieces");
    // The route failed before any piece: CLOSED alone.
    expect::same(l2, "C ", "body after body_in_pieces's calls");
    print("plod::body beside plod::body_in_pieces: ok");
}
