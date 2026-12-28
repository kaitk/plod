import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import plod from "../../";
import expect from "../";
import common;

enum Jobs { Read }

fn main() {
    let box, e = http::mail_open(4, 256);
    http::exit_on_error(e);
    var lane = plod::lane_of<Jobs>(box);
    let wakes = [plod::Wake { timeout: true, .. }];
    let out = plod::serve_one(expect::request("GET", "/slow"), lane, problems::St { .. }, wakes) { cx =>
        plod::ask(cx, cx.app, Jobs.Read, 1 as u8);
    };
    assert(find(out, "Content-Type: application/problem+json\r\n") >= 0);
    print(expect::status_of(out));
    print("Content-Type: application/problem+json");
    print(expect::body_of(out));
    http::mail_close(box);
}
