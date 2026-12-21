// The entries' routes, under /entries, each route's flow in the order it
// runs: the route, its job's run on a lane, its resume.
namespace entries;

import std;
import os;
import http;
import plod;
import entries.structs;
import entries.errors;
import entries.rules;

fn routes(cx, user: i64) {
    cx.post("") { create(cx, user); };
}

// Creating an entry. On the worker: read the form, and ask the writer lane.
fn create(cx, user: i64) {
    let project = cx.form_int_req("project");
    let started = cx.form_int_req("started");
    let stopped = cx.form_int_req("stopped");
    let input = CreateInput { project: project, user: user, started: started, stopped: stopped };
    // Returns at once; at the reply, the worker calls resume(u: Use.EntryCreate, cx).
    cx.ask(cx.app.writer, Writes.EntryCreate { input: input }, Use.EntryCreate);
}

// On the writer lane: the rules decide, at the time the job runs, and a
// refusal, such as 422 entry_in_future, fails the route from here. The
// writer's entries stand in for the entries table.
fn ::run(u: Writes.EntryCreate, w: Writer&, a) {
    entries::check(entries::may_record(w.members, u.input.project, u.input.user), a);
    let e, err = entries::new_entry(u.input, w.entries.len + 1, time() as i64);
    entries::check(err, a);
    w.entries.push(e);
    a.reply_value(e);
}

// On the worker: the answer.
fn ::resume(u: Use.EntryCreate, cx) { cx.json(201, cx.answer<entries::Entry>()); }
