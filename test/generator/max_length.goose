// A maxLength whose buffer a reader can't keep is refused: past 4 MB, which
// is 1048576 code points of 4 bytes, or 4194304 in a format that's ASCII. A
// parameter is a slice of the request, with no buffer, so it has no such limit.
import std;
import http from "github.com/kaitk/goose-http@2de759d2350d91cb13361beb05824c8fdc94fcba";
import plod from "../../";
import plod.gen.gen;
import common;

fn limited(n: const u8[:], format: const u8[:]) -> u8[>..] {
    doc(str("""{"A": {"type": "object", "properties": {"s": {"type": "string", "maxLength": """, n, format, "}}}}"))
}

let ASCII = ", \"format\": \"ascii\"";

fn main() {
    let at = "#/components/schemas/A/properties/s/maxLength: ";
    let advice = "; leave it out, and check the length in the handler";
    assert(find(generated(limited("1048576", "")), "    s: u8[..4194304],\n") >= 0);
    assert(find(generated(limited("4194304", ASCII)), "    s: u8[..4194304],\n") >= 0);
    for n in ["1048577", "2147483647", "2305843009213693952", "4611686018427387904", "9223372036854775807"] {
        fails(limited(n, ""), str(at, "at most 1048576 is supported", advice));
    }
    for n in ["4194305", "9223372036854775807"] {
        fails(limited(n, ASCII), str(at, "at most 4194304 is supported with a format", advice));
    }
    fails(doc("""{"A": {"type": "object", "properties": {"s": {"type": "array", "items": {"type": ["string", "null"], "maxLength": 1048577}}}}}"""),
        str("#/components/schemas/A/properties/s/items/maxLength: at most 1048576 is supported", advice));
    generated(api("""{"/a": {"get": {"operationId": "a", "parameters": [{"name": "q", "in": "query", "schema": {"type": "string", "maxLength": 2147483647}}]}}}"""));
    print("maxLength past its limit refused: ok");
}
