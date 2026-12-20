// The projects' routes, under /projects: each extracts, calls one rule, and
// answers.
namespace projects;

import std;
import http;
import plod;
import projects.structs;
import projects.errors;
import projects.rules;

fn routes(cx) {
    cx.post("") { create(cx); };
    cx.post("/:id/archive") { archive(cx); };
}

fn create(cx) {
    // 400 invalid_parameter for a request without a name: the rule never runs.
    let name = cx.form_req("name");
    let project, err = new_project(CreateInput { name: name }, cx.app.projects.len + 1);
    // The rule's refusal, such as 422 project_name_required, ends the route.
    check(err, cx);
    // In place of a job on a lane, as the program has no database.
    cx.app.projects.push(project);
    cx.json(201, project);
}

fn archive(cx) {
    let id = cx.param_int("id");
    guard id >= 1 && id <= cx.app.projects.len else { check(Error.NotFound, cx); }
    let project, err = archived(cx.app.projects[id - 1]);
    check(err, cx);
    cx.app.projects[id - 1] = project;
    cx.json(200, project);
}
