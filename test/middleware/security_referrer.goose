import std;
import http from "github.com/kaitk/goose-http@76663c17bc2b5f081353830efe8de9e71d03965b";
import plod from "../../";
import expect from "../";
import security_common;

fn main() {
    security_baseline_field("Referrer-Policy", "strict-origin-when-cross-origin", "");
    print("security headers referrer policy: ok");
}
