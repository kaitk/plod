// The auth domain's routes, under /auth, public, each route's flow in the
// order it runs: the route, then each job's run on a lane and its resume.
namespace auth;

import std;
import http;
import plod;
import auth.structs;
import auth.errors;
import auth.rules;

fn routes(cx) {
    cx.post("/session") { sign_in(cx); };
}

// Signing in. On the worker: read the form, and ask the hasher lane.
fn sign_in(cx) {
    let email = cx.form_req("email");
    let password = cx.form_req("password");
    // Returns at once; at the reply, the worker calls resume(u: Use.AuthPassword, cx).
    cx.ask(cx.app.hasher, Hashes.AuthPassword { email: email, password: password }, Use.AuthPassword);
}

// The rows a query of the users table returns, in place of a database. Ada's
// password is goose.
let USERS = [
    User { id: 1, email: "ada@example.com", salt: 7, hash: 1357044906900630754 },
];

// On the hasher lane: CPU work, through the rule. A wrong password fails the
// route from here, with 401.
fn ::run(u: Hashes.AuthPassword, h: Hasher&, a) {
    let user, err = auth::signed_in(h.users, u.email, u.password);
    auth::check(err, a);
    a.reply_value(user);
}

// On the worker: the route's second wait, on the writer lane: at the reply,
// resume(u: Use.AuthSession, cx).
fn ::resume(u: Use.AuthPassword, cx) {
    cx.ask(cx.app.writer, Writes.AuthSession { user: cx.answer<i64>() }, Use.AuthSession);
}

// On the writer lane: one write. The writer's sessions stand in for the
// sessions table.
fn ::run(u: Writes.AuthSession, w: Writer&, a) {
    let s = auth::Session { id: w.sessions.len + 1, user: u.user };
    w.sessions.push(s);
    a.reply_value(s);
}

// On the worker: the answer.
fn ::resume(u: Use.AuthSession, cx) { cx.json(201, cx.answer<auth::Session>()); }
