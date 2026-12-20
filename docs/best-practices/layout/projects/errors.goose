// The projects' errors, and the status and code each answers.
namespace projects;

import std;
import plod;

enum Error { None, NameRequired, NameTooLong }

// Fails the route with e's status and code, or returns for Error.None.
fn check(e: Error.None, cx) {}
fn check(e: Error.NameRequired, cx) { cx.fail(422, "project_name_required"); }
fn check(e: Error.NameTooLong, cx) { cx.fail(422, "project_name_too_long"); }
