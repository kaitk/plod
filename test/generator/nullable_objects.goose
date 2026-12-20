// An object component that is nullable itself, in each way a schema says so,
// is refused at its pointer, whether it holds itself or not. A nullable
// property that refers to an ordinary object, or declares one, isn't.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";
import plod.gen.gen;
import common;

let ADVICE = ": a nullable object component isn't supported; make the component an object, and each property that may be null an anyOf of its $ref and {\"type\": \"null\"}";

fn main() {
    let node = """"properties": {"next": {"$ref": "#/components/schemas/Node"}}}""";
    let want = str("#/components/schemas/Node", ADVICE);
    fails(doc(str("""{"Node": {"type": ["object", "null"], """, node, "}")), want);
    fails(doc(str("""{"Node": {"type": ["null", "object"], """, node, "}")), want);
    fails(doc(str("""{"Node": {"anyOf": [{"type": "object", """, node, """, {"type": "null"}]}}""")), want);
    fails(doc(str("""{"Node": {"anyOf": [{"type": "null"}, {"type": "object", """, node, "]}}")), want);
    fails(doc("""{"Node": {"type": ["object", "null"], "properties": {}}}"""), want);
    fails(doc("""{"Node": {"type": ["object"], "properties": {}}}"""), "#/components/schemas/Node/type: write the type as \"object\"");
    // Reached from a component before it, and through a $ref of a $ref.
    fails(doc("""{"A": {"$ref": "#/components/schemas/B"}, "B": {"$ref": "#/components/schemas/Node"}, "Node": {"type": ["object", "null"], "properties": {}}}"""), want);
    fails(doc("""{"A": {"type": "object", "properties": {"n": {"anyOf": [{"$ref": "#/components/schemas/Node"}, {"type": "null"}]}}}, "Node": {"type": ["object", "null"], "properties": {}}}"""), want);

    // Each level twice, which doubled the objects at every one.
    var deep = str("{");
    for i in 24 {
        format(deep, if i > 0 { ", " } else { "" }, "\"N", i, """": {"type": ["object", "null"], "properties": {"a": {"$ref": "#/components/schemas/N""", i + 1,
               """"}, "b": {"$ref": "#/components/schemas/N""", i + 1, "\"}}}");
    }
    deep.append(""", "N24": {"type": "object", "properties": {}}}""");
    fails(doc(deep), str("#/components/schemas/N0", ADVICE));

    let b = """"B": {"type": "object", "properties": {"x": {"type": "integer"}}}""";
    let out = generated(doc(str("""{"A": {"type": "object", "properties": {"b": {"anyOf": [{"$ref": "#/components/schemas/B"}, {"type": "null"}]}, "c": {"type": ["object", "null"], "properties": {"y": {"$ref": "#/components/schemas/E"}}}, "d": {"$ref": "#/components/schemas/Maybe"}}}, """,
                                b, """, "E": {"type": "string", "enum": ["x"]}, "Maybe": {"anyOf": [{"$ref": "#/components/schemas/B"}, {"type": "null"}]}}""")));
    assert(find(out, "    b_null: bool,\n    b: B,\n") >= 0);
    assert(find(out, "    c_null: bool,\n    c: AC,\n") >= 0);
    assert(find(out, "    d_null: bool,\n    d: B,\n") >= 0);
    // A nullable enum component stays as it was.
    generated(doc("""{"A": {"type": "object", "properties": {"e": {"$ref": "#/components/schemas/E"}}}, "E": {"type": ["string", "null"], "enum": ["x"]}}"""));
    print("nullable object components refused: ok");
}
