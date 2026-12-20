// plod::query_req, plod::query_int_req, plod::form_req, plod::form_int_req, and
// plod::header_req: the value alone when it is there, "<name>: required" when
// it isn't, and the reader's own failure for a malformed one.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    let t = "/p?q=a+b&page=3&bad=x";
    expect::same(expect::body_of(says(get(t)) { cx => plod::query_req(cx, "q") }), "a b");
    expect::same(expect::body_of(says(get(t)) { cx => plod::query_int_req(cx, "page") + 1 }), "4");
    expect::same(expect::body_of(says(get(t)) { cx => plod::query_req(cx, "none") }), bad("none: required"));
    expect::same(expect::body_of(says(get(t)) { cx => plod::query_int_req(cx, "none") }), bad("none: required"));
    expect::same(expect::body_of(says(get(t)) { cx => plod::query_int_req(cx, "bad") }), bad("bad: integer"));

    let f = "Content-Type: application/x-www-form-urlencoded\r\n";
    let form = post(f, "name=a+b&n=5&bad=x");
    expect::same(expect::body_of(says(form) { cx => str(plod::form_req(cx, "name")) }), "a b");
    expect::same(expect::body_of(says(form) { cx => plod::form_int_req(cx, "n") + 1 }), "6");
    expect::same(expect::body_of(says(form) { cx => str(plod::form_req(cx, "none")) }), bad("none: required"));
    expect::same(expect::body_of(says(form) { cx => plod::form_int_req(cx, "none") }), bad("none: required"));
    expect::same(expect::body_of(says(form) { cx => plod::form_int_req(cx, "bad") }), bad("bad: integer"));

    let h = "X-Request-Id: r-1\r\n";
    expect::same(expect::body_of(says(get("/", h)) { cx => plod::header_req(cx, "x-request-id") }), "r-1");
    let out = says(get("/", h)) { cx => plod::header_req(cx, "X-Api-Key") };
    expect::same(out, str("HTTP/1.1 400 Bad Request\r\nContent-Type: application/json\r\nContent-Length: 60\r\n\r\n",
                          bad("X-Api-Key: required")));
    print("required extractors: ok");
}
