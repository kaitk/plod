// plod::redirect, byte for byte: each status it takes, its block form, and
// HEAD; and a status or location it refuses, which answers 500 bad_redirect
// with no Location and no field from the location.
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    redirects(301, "Moved Permanently");
    redirects(302, "Found");
    redirects(303, "See Other");
    redirects(307, "Temporary Redirect");
    redirects(308, "Permanent Redirect");
    answers(GET, "HTTP/1.1 303 See Other\r\nLocation: https://example.com/a?b=1#c\r\n",
                 "Set-Cookie: sid=1; Path=/\r\nX-A: 1\r\nContent-Length: 0\r\n\r\n") { cx =>
        plod::route(cx) {
            plod::redirect(cx, 303, "https://example.com/a?b=1#c") {
                plod::set_cookie(cx, http::Cookie { name: "sid", value: "1", path: "/" });
                plod::field(cx, "X-A", "1");
            };
        };
    };
    expect::same(served("HEAD", "/go?to=/next"), served("GET", "/go?to=/next"), "HEAD");

    for status in [200, 300, 304, 305, 306, 400] {
        answers(GET, REFUSED) { cx => plod::route(cx) { plod::redirect(cx, status as i32, "/next"); }; };
    }
    // A line break and other control bytes, decoded from the request, with
    // and without a block.
    for to in ["/a%0d%0aX-Evil:%201", "/a%0aX-Evil:%201", "/a%0dX-Evil:%201", "/a%00b", "/a%7f"] {
        let got = served("GET", str("/go?to=", to));
        expect::same(expect::status_of(got), "HTTP/1.1 500 Internal Server Error", to);
        expect::same(expect::body_of(got), "{\"error\":\"bad_redirect\"}", to);
        assert(find(got, "Location") < 0 && find(got, "X-Evil") < 0);
    }
    answers(GET, REFUSED) { cx =>
        plod::route(cx) { plod::redirect(cx, 302, "/a\r\nX-Evil: 1") { plod::field(cx, "X-A", "1"); }; };
    };
    print("plod::redirect: ok");
}

let REFUSED = "HTTP/1.1 500 Internal Server Error\r\nContent-Type: application/json\r\nContent-Length: 24\r\n\r\n{\"error\":\"bad_redirect\"}";

fn redirects(status: i32, reason: const u8[:]) {
    answers(GET, str("HTTP/1.1 ", status, " ", reason, "\r\nLocation: /next\r\nContent-Length: 0\r\n\r\n")) { cx =>
        plod::route(cx) { plod::redirect(cx, status, "/next"); };
    };
}

// What a route that redirects to its query's to answers.
fn served(method: const u8[:], target: const u8[:]) -> u8[>..] {
    var app = plod::NoState { .. };
    return plod::serve_one(expect::request(method, target), app, plod::NoState { .. }) { cx =>
        plod::routes(cx) { cx =>
            plod::get(cx, "/go") {
                let to, found = plod::query(cx, "to");
                assert(found);
                plod::redirect(cx, 302, to);
            };
        };
    };
}
