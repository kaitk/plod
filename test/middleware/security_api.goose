import std;
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import plod from "../../";
import expect from "../";
import security_common;

fn main() {
    let cfg = plod::prepare_security_headers(plod::security_api());
    expect::same(secured(cfg), str("HTTP/1.1 200 OK\r\n", API_FIELDS, OK));
    let empty = answer(expect::request("GET", "/")) { cx =>
        plod::security_headers(cx, cfg) { plod::empty(cx, 204); };
    };
    expect::same(empty, str("HTTP/1.1 204 No Content\r\n", API_FIELDS, "\r\n"));
    print("security headers API: ok");
}
