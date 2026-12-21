import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";
import common;

enum Jobs { Read }

fn main() {
    let box, e = http::mail_open(4, 256);
    http::exit_on_error(e);
    var lane = plod::lane_of<Jobs>(box, 1 as u8);
    let wakes = [plod::Wake { timeout: true, .. }];
    let out = plod::serve_one(expect::request("GET", "/slow"), lane, problems::St { .. }, wakes) { cx =>
        plod::ask(cx, cx.app, Jobs.Read);
    };
    assert(find(out, "Content-Type: application/problem+json\r\n") >= 0);
    print(expect::status_of(out));
    print("Content-Type: application/problem+json");
    print(expect::body_of(out));
    http::mail_close(box);
}
