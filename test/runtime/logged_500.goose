// A route that fails with 500 says so on stderr, with its code, method, and
// path, its query left out (test/expected/logged_500.stderr); other
// statuses say nothing. A control byte in a code is logged as \xNN.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";

fn main() {
    var app = plod::NoState { .. };
    let failed = plod::serve_one(expect::request("GET", "/fail?token=t"), app, plod::NoState { .. }) { cx =>
        plod::fail(cx, 500, "broken");
    };
    expect::same(expect::status_of(failed), "HTTP/1.1 500 Internal Server Error", "500");
    let split = plod::serve_one(expect::request("GET", "/split"), app, plod::NoState { .. }) { cx =>
        plod::fail(cx, 500, "first\nsecond");
    };
    expect::same(expect::status_of(split), "HTTP/1.1 500 Internal Server Error", "500 with a line break");
    let refused = plod::serve_one(expect::request("GET", "/refuse"), app, plod::NoState { .. }) { cx =>
        plod::fail(cx, 409, "conflict");
    };
    expect::same(expect::status_of(refused), "HTTP/1.1 409 Conflict", "409");
    print("500s logged: ok");
}
