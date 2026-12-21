// error: struct NoState has no field use
// The routes served with request state of another type than St: a route that
// asks a lane keeps the lane's mark in the state's use, so the program
// doesn't compile.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../../../../";
import app from "../../";

fn main() {
    var projects: projects::Project[>..] = [];
    var a = App { projects: projects, writer: plod::Lane<Writes, Use> { lane: http::Lane { .. }, mark: Use.Write } };
    let out = plod::serve_one("POST /entries HTTP/1.1\r\n\r\n", a, plod::NoState { .. }) { cx =>
        if cx.resumed() { cx.on_reply() { resume(cx.state.use, cx); }; } else { handle(cx); }
    };
    print(out);
}
