// What the tests share. Each test imports test/ as the package expect:
//
//   import expect from "../";
namespace expect;

import std;
import plod;

// A POST of a form, from the user token signs in, or from no one for "".
fn post(target: const u8[:], form: const u8[:], token: const u8[:] = "") -> u8[>..] {
    var fields = str("Content-Type: application/x-www-form-urlencoded\r\n");
    if token.len > 0 { format(fields, "Authorization: Bearer ", token, "\r\n"); }
    return plod::request("POST", target, fields, form);
}
