// plod gen's errors for keywords outside its subset, each naming the
// keyword and its JSON pointer.
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import plod from "../../";
import plod.gen.gen;
import common;

fn main() {
    fails(doc("""{"A": {"type": "object", "properties": {"c": {"type": "string", "pattern": "^#"}}}}"""),
        "#/components/schemas/A/properties/c/pattern: not supported on a string");
    fails(doc("""{"A": {"type": "object", "properties": {"c": {"type": "string", "nullable": true}}}}"""),
        "#/components/schemas/A/properties/c/nullable: nullable is OpenAPI 3.0's; write the type as [\"<type>\", \"null\"]");
    fails(doc("""{"A": {"type": "object", "oneOf": [], "properties": {}}}"""),
        "#/components/schemas/A/oneOf: not supported on an object");
    fails(doc("""{"A": {"type": "object", "properties": {"c": {"oneOf": [{"type": "string"}]}}}}"""),
        "#/components/schemas/A/properties/c: a schema needs a type or a $ref");
    fails(doc("""{"A": {"type": "object", "properties": {"c": {"type": "array", "items": {"type": "string"}, "uniqueItems": true}}}}"""),
        "#/components/schemas/A/properties/c/uniqueItems: not supported on an array");
    fails(doc("""{"A": {"type": "object", "properties": {"c": {"type": "integer", "multipleOf": 2}}}}"""),
        "#/components/schemas/A/properties/c/multipleOf: not supported on an integer");
    fails(doc("""{"A": {"type": "object", "properties": {"c": {"type": "string", "default": "x"}}}}"""),
        "#/components/schemas/A/properties/c/default: not supported on a string");
    print("keywords refused: ok");
}
