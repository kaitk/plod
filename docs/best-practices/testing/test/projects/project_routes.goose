// The projects' routes, through plod::serve_one: the request's bytes in, the
// response's bytes out, with no socket or thread.
import std;
import http from "github.com/kaitk/goose-http@ebaf7e5746b363c35f2c405aa1518a08b13b5cef";
import plod from "../../../../../";
import plod.response;
import app from "../../";
import expect from "../";

fn main() {
    // The worker state main.goose's worker builds, with an empty lane: these
    // routes don't ask the writer.
    var projects: projects::Project[>..] = [];
    var a = App { projects: projects, writer: plod::Lane<Writes> { lane: http::Lane { .. } } };
    fn answer(text: const u8[:]) -> u8[>..] {
        let out = plod::serve_one(text, a, St { .. }) { cx => handle(cx); };
        return plod::response(out).shown();
    }

    print("create: ", answer(expect::post("/projects", "name=goose")));
    print("create with no name: ", answer(expect::post("/projects", "other=goose")));
    print("create with an empty name: ", answer(expect::post("/projects", "name=")));
    print("archive: ", answer(expect::post("/projects/1/archive", "")));
    print("archive again: ", answer(expect::post("/projects/1/archive", "")));
    print("archive another: ", answer(expect::post("/projects/9/archive", "")));
}
