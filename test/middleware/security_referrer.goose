import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import plod from "../../";
import expect from "../";
import security_common;

fn main() {
    security_baseline_field("Referrer-Policy", "strict-origin-when-cross-origin", "");
    print("security headers referrer policy: ok");
}
