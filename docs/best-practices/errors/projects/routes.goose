// The projects' routes, under /projects. Project 1 exists, and project 2
// is archived.
namespace projects;

import std;
import http;
import plod;
import common.errors;
import projects.errors;
import projects.rules;

fn routes(cx) {
    cx.get("/:id") { show(cx); };
    cx.delete("/:id") { remove(cx); };
}

fn show(cx) {
    let id = cx.param_int("id");
    // Ends the route with the rule's refusal, or goes on for Error.None.
    check(readable(id), cx);
    cx.text(200, str("project ", id));
}

fn remove(cx) {
    let role, has = cx.header("X-Role");
    guard has && role == "admin" else { common::check(common::Error.NotAnAdmin, cx); }
    check(removable(cx.param_int("id")), cx);
    cx.empty(204);
}
