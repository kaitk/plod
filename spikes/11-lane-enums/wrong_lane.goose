// error: no matching overload for call to plod::ask
// error: cannot pass Reports.ReportTotals as U
// Spike 11: a report's job sent to the writer lane. The lane is typed by its
// enum, so the call fails to compile. See README.md.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import .app;

fn misrouted(cx) {
    plod::ask(cx, cx.app.writer, Reports.ReportTotals { project: 1 }, Use.ReportTotals { project: 1 });
}

fn main() {
    var a = App {
        writer:  plod::Lane<Writes> { lane: http::Lane { .. } },
        reports: plod::Lane<Reports> { lane: http::Lane { .. } },
        hasher:  plod::Lane<Hashes> { lane: http::Lane { .. } },
    };
    print(plod::serve_one("POST / HTTP/1.1\r\n\r\n", a, St { .. }) { cx => misrouted(cx) });
}
