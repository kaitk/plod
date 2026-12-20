// A gathered request's head is read again once its body is whole, with the
// limits it was let in by: Config.max_fields and max_line above their
// defaults hold for a long body as for a short one.
import std;
import http from "github.com/kaitk/goose-http@2de759d2350d91cb13361beb05824c8fdc94fcba";
import plod from "../../";
import expect from "../";
import common;

// What the route sees of a request with fields extra fields and a target of
// length bytes: its body's length, the target's, and the last field.
fn seen(fields: i64, length: i64, size: i64, cfg: http::Config) -> u8[>..] {
    var text = str("POST /up?q=");
    while text.len < 5 + length { text.push('a'); }
    text.append(" HTTP/1.1\r\nHost: x\r\n");
    for i in fields { format(text, "X-", i, ": v\r\n"); }
    format(text, "X-Last: yes\r\nContent-Length: ", size, "\r\n\r\n");
    text.append(letters(size));
    var app = plod::NoState { .. };
    let out = plod::serve_one(text, app, plod::NoState { .. }, cfg) { cx =>
        plod::routes(cx) { cx =>
            plod::post(cx, "/up") {
                let last, found = plod::header(cx, "x-last");
                plod::text(cx, 200, str(cx.body.len, " ", cx.req.target.len, " ", last));
            };
        };
    };
    assert(http::gather_promised == 0);
    return str(expect::status_of(out)[9..], " ", expect::body_of(out));
}

fn main() {
    for size in [5, 100000] {
        print("a body of ", size, ": ", seen(10, 20, size, http::Config { .. }));
        print("  120 fields: ", seen(120, 20, size, http::Config { max_fields: 200, .. }));
        print("  a target of 9000: ", seen(10, 9000, size, http::Config { max_head: 20000, max_line: 12000, .. }));
    }

    // A head that can't be read again: 500, the route not called, and the run freed.
    let text = head(8);
    let req, status = http::parse(text);
    var c = Conn { req: req };
    var out: u8[>..] = [];
    send(c, out, http::REQUEST, "", 1000);
    http::gathered[c.st.ex.run.at] = ' ';
    send(c, out, http::BODY, "12345678", 1000);
    send(c, out, http::END, "", 1000);
    print("a broken head: ", expect::status_of(out), ", promised ", http::gather_promised);
}
