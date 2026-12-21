import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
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
