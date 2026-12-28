// error: struct NoState has no field use
// The routes served with request state of another type than St: a route that
// asks a lane keeps the variant it resumes with in the state's use, so the
// program doesn't compile.
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import plod from "../../../../../";
import app from "../../";

fn main() {
    var projects: projects::Project[>..] = [];
    var a = App { projects: projects, writer: plod::Lane<Writes> { lane: http::Lane { .. } } };
    let out = plod::serve_one("POST /entries HTTP/1.1\r\n\r\n", a, plod::NoState { .. }) { cx =>
        if cx.resumed() { cx.on_reply() { resume(cx.state.use, cx); }; } else { handle(cx); }
    };
    print(out);
}
