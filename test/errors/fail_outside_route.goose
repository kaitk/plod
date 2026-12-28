// error: return from attempt: no enclosing call of attempt
// plod::fail outside plod::route: serve's handler runs outside any route, so
// the failure has no route to leave.
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import plod from "../../";

fn main() {
    let e = plod::serve(http::Config { .. }) { cx => plod::fail(cx, 404, "x"); };
    http::exit_on_error(e);
}
