import std;
import http from "github.com/kaitk/goose-http@2de759d2350d91cb13361beb05824c8fdc94fcba";
import plod from "../../";
import expect from "../";
import common;

fn main() {
    print("detail: ", problems::member(problems::body(400, "name: \"required\"\n\\"), "detail"));
    print("empty detail omitted: ", problems::member(problems::body(404), "detail").len == 0);
}
