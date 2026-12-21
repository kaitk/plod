// maxItems for an array of each kind of element, at the limit and past it:
// the reader stops at the first element too many, before it reads it, and
// says where that is.
import std;
import json;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import expect from "../";
import expect.gen.limits_gen;

fn read(text: const u8[:]) -> u8[>..] {
    var scratch: u8[>..] = [];
    var r = json::reader(text);
    let v = api::read_lists(&r, scratch);
    if !json::finish(r) { return str(r.error, " at ", text[r.error_at..]); }
    var out: u8[>..] = [];
    format(out, v);
    expect::same(out, text);
    return str("ok");
}

fn main() {
    for text in ["""{"none":[]}""", """{"none":[1]}""", """{"none":[true]}""",
                 """{"ints":[]}""", """{"ints":[1,2]}""", """{"ints":[1,2,3,4]}""", """{"ints":[1,2,"x"]}""", """{"ints":[1,"x",3]}""",
                 """{"texts":[]}""", """{"texts":["a","b"]}""", """{"texts":["a","b","c"]}""",
                 """{"levels":["low","high"]}""", """{"levels":["low","high","other"]}""",
                 """{"rows":[{"n":1},{"n":2}]}""", """{"rows":[{"n":1},{"n":2},{"n":-1}]}""",
                 """{"open":[1,2,3,4,5,6,7,8]}"""] {
        print(text, ": ", read(text));
    }
}
