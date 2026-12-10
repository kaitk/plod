// error: no matching overload for call to plod::on
// plod::on outside plod::routes' block, whose context alone has a router.
import std;
import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
import plod from "../../";

fn main() {
    let out = plod::serve_one("GET / HTTP/1.1\r\n\r\n") { cx =>
        if plod::on(cx, "GET", "/") { plod::text(cx, 200, "ok"); }
    };
    print(out);
}
