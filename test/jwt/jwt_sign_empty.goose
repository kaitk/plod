// plod::jwt_sign with an empty secret, as from a variable that isn't set,
// ends the program: anyone could sign the same token.
import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "../../";
import plod.jwt;

fn main() {
    var out: u8[>..] = [];
    print("signing with an empty secret");
    plod::jwt_sign(out, plod::JwtKey { secret: "" }, plod::Jwt { sub: "u" }, 60) { p => };
    print("signed ", out);
}
