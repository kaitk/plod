// The errors that more than one domain, or the middleware, answers.
namespace common;

import std;
import plod;

enum Error { None, NotAMember }

// Fails the route with e's status and code, or returns for Error.None.
fn check(e: Error.None, cx) {}
fn check(e: Error.NotAMember, cx) { cx.fail(403, "not_a_member"); }
