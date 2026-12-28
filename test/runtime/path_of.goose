// plod::path_of, on a parsed request's target and on the other forms.
import std;
import http from "github.com/kaitk/goose-http@ebaf7e5746b363c35f2c405aa1518a08b13b5cef";
import plod from "../../";

fn main() {
    let r, s = http::parse("GET /projects/7?fields=name HTTP/1.1\r\nHost: x\r\n\r\n");
    assert(s == 200);
    assert(plod::path_of(r.target) == "/projects/7");
    assert(plod::path_of("http://x/a?b") == "/a");
    assert(plod::path_of("*") == "*");
    print("plod::path_of: ok");
}
