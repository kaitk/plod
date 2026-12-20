// error: no matching overload for call to plod::ask
// error: cannot pass Reports.ReportTotals as U
// Spike 11: a report's job sent to the writer lane. The lane is typed by its
// enum, so the call fails to compile. See README.md.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";
import .app;

fn misrouted(cx) {
    plod::ask(cx, cx.app.writer, Reports.ReportTotals { project: 1 });
}

fn main() {
    var a = App {
        writer:  plod::Lane<Writes, Use> { lane: http::Lane { .. }, mark: Use.Write },
        reports: plod::Lane<Reports, Use> { lane: http::Lane { .. }, mark: Use.Report },
        hasher:  plod::Lane<Hashes, Use> { lane: http::Lane { .. }, mark: Use.Hash },
    };
    print(plod::serve_one("POST / HTTP/1.1\r\n\r\n", a, St { .. }) { cx => misrouted(cx) });
}
