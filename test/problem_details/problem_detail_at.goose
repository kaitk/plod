import std;
import json;
import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
import plod from "../../";
import expect from "../";
import expect.gen.api_gen;
import common;

fn main() {
    var app = plod::NoState { .. };
    let request = expect::request("POST", "/projects", "Content-Length: 16\r\n");
    let out = plod::serve_one(str(request, "{\"name\":\"goose\"}"), app, problems::St { .. }) { cx =>
        var r = json::reader(plod::body(cx));
        var scratch: u8[>..] = [];
        let project = api::read_project(r, scratch);
        if !json::finish(r) { plod::fail_body(cx, r); }
        plod::json(cx, 200, project);
    };
    print(expect::status_of(out));
    print(expect::body_of(out));
}
