import std;
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    print("detail: ", problems::member(problems::body(400, "name: \"required\"\n\\"), "detail"));
    print("empty detail omitted: ", problems::member(problems::body(404), "detail").len == 0);
}
