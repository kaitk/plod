// plod::jwt_sign with an empty secret, as from a variable that isn't set,
// ends the program: anyone could sign the same token.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import hash from "github.com/kaitk/goose-hash@v0.0.8";
import plod from "../../";
import plod.jwt;

fn main() {
    var out: u8[>..] = [];
    print("signing with an empty secret");
    plod::jwt_sign(out, plod::JwtKey { secret: "" }, plod::Jwt { sub: "u" }, 60) { p => };
    print("signed ", out);
}
