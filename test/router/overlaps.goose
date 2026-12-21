// A generated router whose operations and parameters could hide one another:
// a head beside a get, in either order, whose own security applies; a get
// alone, which takes HEAD; and a query or header parameter with a path
// parameter's name, which leaves the path's type and bounds as they are.
import std;
import json;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";
import expect.gen.overlaps_gen;
import expect.gen.overlaps_app;

fn fields_of(out: const u8[:]) -> const u8[:] { out[find(out, "\r\n") + 2..find(out, "\r\n\r\n") + 2] }

// The status and X-Op, or the body of an error.
fn answer(method: const u8[:], target: const u8[:], fields: const u8[:] = "") -> u8[>..] {
    let out = plod::serve_one(expect::request(method, target, fields)) { cx => api::dispatch(cx) };
    let op, found = http::field_in(fields_of(out), "x-op");
    return str(expect::status_of(out)[9..12], " ", if found { op } else { expect::body_of(out) });
}

fn main() {
    let auth = "Authorization: Bearer t\r\n";
    for path in ["/get-head/7?id=q", "/head-get", "/get"] {
        for method in ["GET", "HEAD"] {
            print(method, " ", path, ": ", answer(method, path), ", signed in: ", answer(method, path, auth));
        }
        let options = plod::serve_one(expect::request("OPTIONS", path)) { cx => api::dispatch(cx) };
        let allow, found = http::field_in(fields_of(options), "allow");
        print("  Allow: ", allow);
    }
    for id in ["0", "101", "x"] { print("/get-head/", id, ": ", answer("GET", str("/get-head/", id, "?id=7"))); }
    print("/header/9: ", answer("GET", "/header/9", "id: h\r\n"));
    print("/header/10: ", answer("GET", "/header/10", "id: h\r\n"));
}
