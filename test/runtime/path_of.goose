// plod::path_of, on a parsed request's target and on the other forms.
import std;
import http from "github.com/kaitk/goose-http@76663c17bc2b5f081353830efe8de9e71d03965b";
import plod from "../../";

fn main() {
    let r, s = http::parse("GET /projects/7?fields=name HTTP/1.1\r\nHost: x\r\n\r\n");
    assert(s == 200);
    assert(plod::path_of(r.target) == "/projects/7");
    assert(plod::path_of("http://x/a?b") == "/a");
    assert(plod::path_of("*") == "*");
    print("plod::path_of: ok");
}
