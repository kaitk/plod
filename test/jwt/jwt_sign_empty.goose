// plod::jwt_sign with an empty secret, as from a variable that isn't set,
// ends the program: anyone could sign the same token.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import hash from "github.com/kaitk/goose-hash@v0.0.6";
import plod from "../../";
import plod.jwt;

fn main() {
    var out: u8[>..] = [];
    print("signing with an empty secret");
    plod::jwt_sign(out, plod::JwtKey { secret: "" }, plod::Jwt { sub: "u" }, 60) { p => };
    print("signed ", out);
}
