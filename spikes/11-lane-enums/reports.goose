// The reports: the route, its job on the reports lane, and its resume.
namespace reports;

import std;
import plod;
import .entries;

struct Totals { project: i64 = 0, entries: i64 = 0, seconds: i64 = 0 }

fn format(out: u8[>..]&, t: const Totals&) {
    format(out, "{\"project\":", t.project, ",\"entries\":", t.entries, ",\"seconds\":", t.seconds, "}");
}

// The rows a reader's query returns, in place of a database.
let ENTRIES = [
    entries::Entry { id: 1, project: 1, started: 1767250800, stopped: 1767254400 },
    entries::Entry { id: 2, project: 1, started: 1767258000, stopped: 1767265200 },
];

fn routes(cx) {
    if plod::on(cx, "GET", "/projects/:id") { project(cx); } else { plod::otherwise(cx); }
}

fn project(cx) {
    let id = plod::param_int(cx, "id");
    plod::ask(cx, cx.app.reports, Reports.ReportTotals { project: id }, Use.ReportTotals { project: id });
}

// On the reports lane: a project without entries is a 404 from here.
fn ::run(u: Reports.ReportTotals, r: Reader&, a) {
    let t = reports::totals(r.entries, u.project);
    if t.entries == 0 { plod::fail(a, 404, "no_such_project"); }
    plod::reply_value(a, t);
}

// On the worker: the variant the route asked with holds its project.
fn ::resume(u: Use.ReportTotals, cx) {
    let t = plod::answer<reports::Totals>(cx);
    if t.project != u.project { plod::fail(cx, 502, "bad_reply"); }
    plod::json(cx, 200, t);
}

fn totals(all: const entries::Entry[:], project: i64) -> Totals {
    var t = Totals { project: project, .. };
    for e in all {
        if e.project == project {
            t.entries++;
            t.seconds += e.stopped - e.started;
        }
    }
    return t;
}
