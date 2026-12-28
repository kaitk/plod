// error: unknown function: from_request
// plod::take of a type no from_request reads. The generator writes one for
// each schema object in its subset, and refuses a schema outside it, such as
// a oneOf of shapes, so a type standing for that schema has none.
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import plod from "../../";

struct Shape { kind: u8[], radius: f64 }

fn main() {
    let out = plod::serve_one("POST / HTTP/1.1\r\n\r\n") { cx =>
        let s = plod::take<Shape>(cx);
        plod::text(cx, 200, str(s.radius));
    };
    print(out);
}
