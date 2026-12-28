import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    let body = problems::body(404);
    print("type: ", problems::member(body, "type"));
    print("instance omitted: ", problems::member(body, "instance").len == 0);
}
