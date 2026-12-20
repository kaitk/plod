// An array that a body within its route's limit can fill with more than
// 256 MB is refused, and one that can't isn't.
import std;
import http from "github.com/kaitk/goose-http@2de759d2350d91cb13361beb05824c8fdc94fcba";
import plod from "../../";
import plod.gen.gen;
import common;

// A route whose body, Body, has an array xs, with more, of Row, which has a
// string of length max, required or not; other isn't a body.
fn rows(more: const u8[:] = "", limit: const u8[:] = "", length: i64 = 2000, required: const u8[:] = "") -> u8[>..] {
    str("""{"openapi": "3.1.0", "paths": {"/a": {"post": {"operationId": "a", "requestBody": {"required": true""", limit,
        """, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Body"}}}}}}}, "components": {"schemas": {"Body": {"type": "object", "properties": {"xs": {"type": "array", "items": {"$ref": "#/components/schemas/Row"}""",
        more, """}}}, "Other": {"type": "object", "properties": {"xs": {"type": "array", "items": {"$ref": "#/components/schemas/Row"}}}}, "Row": {"type": "object", "properties": {"s": {"type": "string", "maxLength": """,
        length, "}}", required, "}}}}")
}

fn outcome(text: const u8[:]) -> u8[] {
    var out: u8[>..] = [];
    let err = gen::generate(text, "api", "app", "api.json", out);
    return if err.len > 0 { err } else { str("ok") };
}

fn main() {
    print("no maxItems: ", outcome(rows()));
    print("maxItems 100: ", outcome(rows(""", "maxItems": 100""")));
    print("maxItems 100000: ", outcome(rows(""", "maxItems": 100000""")));
    print("a 16 KB limit: ", outcome(rows("", """, "x-body-limit": 16384""")));
    print("a 100 MB limit: ", outcome(rows(""", "maxItems": 9223372036854775807""", """, "x-body-limit": 104857600""", 20)));
    print("a short string: ", outcome(rows("", "", 20)));
    print("a required string: ", outcome(rows("", "", 2000, """, "required": ["s"]""")));

    // Limited arrays in a limited array multiply, and an object that two
    // properties hold is counted through each.
    fn nested(outer: i64) -> u8[>..] {
        doc(str("""{"A": {"type": "object", "properties": {"b": {"type": "array", "maxItems": """, outer,
                """, "items": {"$ref": "#/components/schemas/B"}}, "c": {"$ref": "#/components/schemas/B"}}}, "B": {"type": "object", "properties": {"s": {"type": "array", "maxItems": 100, "items": {"type": "string", "maxLength": 2000}}}}}"""))
    }
    print("100 of 100: ", outcome(nested(100)));
    print("1000 of 100: ", outcome(nested(1000)));

    // Each level twice: a size that doubles 40 times.
    var deep = str("""{"A": {"type": "object", "properties": {"xs": {"type": "array", "items": {"$ref": "#/components/schemas/N0"}}}}""");
    for i in 40 {
        format(deep, """, "N""", i, """": {"type": "object", "properties": {"a": {"$ref": "#/components/schemas/N""", i + 1,
               """"}, "b": {"$ref": "#/components/schemas/N""", i + 1, "\"}}}");
    }
    deep.append(""", "N40": {"type": "object", "properties": {"s": {"type": "string"}}}}""");
    print("doubled: ", outcome(doc(deep)));
}
