// The handlers overlaps.json's dispatch calls. Each answers 200 with its
// name and path parameter in X-Op, which HEAD has too.
namespace app;

import std;
import http;
import plod;

fn security_admin_auth(cx) -> const u8[:] { plod::bearer_token(cx) }

fn say(cx, s: const u8[:]) { plod::empty(cx, 200) { plod::field(cx, "X-Op", s); }; }

fn get_first(cx, id: i64, q) { say(cx, str("get_first ", id, " ", q.id)); }
fn head_second(cx, token, id: i64) { say(cx, str("head_second ", id)); }
fn head_first(cx) { say(cx, "head_first"); }
fn get_second(cx) { say(cx, "get_second"); }
fn get_alone(cx, token) { say(cx, "get_alone"); }
fn get_header(cx, id: i64, q) { say(cx, str("get_header ", id, " ", q.id)); }
