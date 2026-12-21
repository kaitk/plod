// A nullable string sent again as null, after a value its schema refuses:
// the null replaces the value, as a repeated key's last value does, and the
// value's checks and its copy into the field don't see it.
import std;
import json;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";
import expect.gen.limits_gen;

// What text reads as, written back, or the error.
fn texts(text: const u8[:]) -> u8[>..] {
    var r = json::reader(text);
    var scratch: u8[>..] = [];
    let v = api::read_texts(r, scratch);
    var out: u8[>..] = [];
    if json::finish(r) { api::format(out, v); } else { out.append(r.error); }
    return out;
}

fn main() {
    expect::same(texts("""{"nick": "more than the twenty bytes it holds", "nick": null}"""), """{"nick":null}""",
                 "a long value, then null");
    expect::same(texts("""{"day": "more than the ten bytes it holds", "day": null}"""), """{"day":null}""",
                 "no date, then null");
    expect::same(texts("""{"nick": null, "nick": "more than the twenty bytes it holds"}"""), "nick: maxLength",
                 "null, then a long value");
    expect::same(texts("""{"nick": null, "nick": "ada"}"""), """{"nick":"ada"}""", "null, then a value");
    print("a nullable string repeated: ok");
}
