import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    print("at: ", problems::member(problems::body(400, "", 0), "at"));
    print("negative at omitted: ", problems::member(problems::body(404), "at").len == 0);
}
