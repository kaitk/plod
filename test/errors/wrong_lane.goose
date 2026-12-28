// error: no matching overload for call to plod::ask
// A report's job sent to the writer lane: a lane takes only its own enum's
// variants, and the candidate's note says "cannot pass Reports.Totals as U".
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import plod from "../../";

enum Writes { Create { project: i64 } }
enum Reports { Totals { project: i64 } }

enum Use { None, Totals }

struct St { use: Use = Use.None }

struct App { writer: plod::Lane<Writes>, reports: plod::Lane<Reports> }

fn main() {
    var a = App {
        writer:  plod::Lane<Writes> { lane: http::Lane { .. } },
        reports: plod::Lane<Reports> { lane: http::Lane { .. } },
    };
    print(plod::serve_one("POST / HTTP/1.1\r\n\r\n", a, St { .. }) { cx =>
        plod::ask(cx, cx.app.writer, Reports.Totals { project: 1 }, Use.Totals);
    });
}
