// A compressed response in pieces that ends early, the connection closed or
// cut short by a failure or by a pause with no timer free: what was sent,
// then CLOSED, and the encoder back.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import compress from "github.com/kaitk/goose-compress@v0.1.7";
import plod from "../../";
import plod.compression;
import expect from "../";
import common;

fn main() {
    let get = str("GET /export HTTP/1.1\r\n", GZIP, "\r\n");
    // The connection closes at the second MORE: what was sent, then CLOSED,
    // and the encoder is back.
    let gone, l1 = streamed(get, 5, "text/csv", -1, 2);
    expect::same(l1, "M1 M2 C ");
    assert(starts_with(gone, str(CSV_HEAD, "Content-Encoding: gzip\r\n\r\n")));
    assert(!ends_with(gone, "0\r\n\r\n"));
    assert(all_released());
    // A failure with the response open cuts it short, the same way.
    let cut, l2 = streamed(get, 5, "text/csv", -1, 0, true);
    expect::same(l2, "M1 M2 C ");
    assert(!ends_with(cut, "0\r\n\r\n"));
    assert(all_released());
    // A pause that finds no timer free fails with 503, which cuts it short
    // too.
    var calls: u8[>..] = [];
    var app = App { calls: calls };
    let roomless = plod::serve_one(get, app, St { .. }, [plod::Wake { no_room: true }]) { cx =>
        if cx.kind == http::MORE {
            plod::pause(cx, 10);
        } else if plod::resumed(cx) {
            resume(cx.state.use, cx);
        } else {
            plod::compressed(cx) { cx =>
                plod::begin(cx, 200, "text/csv", -1, Use.Rows { rows: 5, stop: 0, fail: false });
                plod::send(cx, piece(0));
            };
        }
    };
    expect::same(calls, "C ");
    assert(starts_with(roomless, str(CSV_HEAD, "Content-Encoding: gzip\r\n\r\n")));
    assert(!ends_with(roomless, "0\r\n\r\n"));
    assert(all_released());
    print("compressed responses in pieces, ended early: ok");
}
