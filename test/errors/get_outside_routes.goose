// error: no matching overload for call to plod::get
// plod::get outside plod::routes' block, whose context alone has a router.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";

fn main() {
    let out = plod::serve_one("GET / HTTP/1.1\r\n\r\n") { cx =>
        plod::get(cx, "/") { plod::text(cx, 200, "ok"); };
    };
    print(out);
}
