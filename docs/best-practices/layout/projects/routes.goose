// The projects' routes, under /organization/projects: each extracts, calls
// one rule, and answers.
namespace projects;

import std;
import http;
import plod;
import common.members.structs;
import projects.structs;
import projects.errors;
import projects.rules;

fn routes(cx, member: members::Member) {
    cx.get("") { list(cx, member); };
    cx.post("") { create(cx, member); };
}

fn list(cx, member: members::Member) {
    var mine: Project[>..] = [];
    for p in cx.app.projects {
        if p.organization == member.organization { mine.push(p); }
    }
    cx.json(200, mine);
}

fn create(cx, member: members::Member) {
    let name = cx.form_req("name");
    let project, err = new_project(CreateInput { name: name }, member, cx.app.projects.len + 1);
    check(err, cx);
    cx.app.projects.push(project);
    cx.json(201, project);
}
