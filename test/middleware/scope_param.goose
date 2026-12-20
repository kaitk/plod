// plod::scope_param: a scope whose prefix ends in a parameter, which the
// block takes: a match, no match, an empty segment, an encoded segment,
// nested parameters, 404, 405, and OPTIONS inside, and the path after the
// block.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";
import expect from "../";
import common;

// /organizations/:org holds /entries, its root, and /projects/:project, which
// holds /tasks; /health is outside, after it, which owns the paths under it.
// /groups/:group/tasks is a scope too, before /health.
fn scoped(text: const u8[:]) -> u8[>..] {
    return answer(text) { cx =>
        plod::routes(cx) { cx =>
            plod::scope_param(cx, "/organizations/:org") { org =>
                plod::get(cx, "") { plod::text(cx, 200, str("org ", plod::path_str(cx, org, "org"))); };
                plod::get(cx, "/entries") { plod::text(cx, 200, str("entries of ", plod::path_str(cx, org, "org"))); };
                plod::post(cx, "/entries") { plod::text(cx, 200, "create"); };
                plod::get(cx, "/entries/:id") {
                    plod::text(cx, 200, str("entry ", plod::param_int(cx, "id"), " of ", plod::path_int(cx, org, "org")));
                };
                plod::scope_param(cx, "/projects/:project") { project =>
                    plod::get(cx, "/tasks") {
                        plod::text(cx, 200, str(plod::path_str(cx, org, "org"), "/", plod::path_str(cx, project, "project")));
                    };
                };
            };
            plod::scope_param(cx, "/groups/:group") { group =>
                plod::get(cx, "/tasks") { plod::text(cx, 200, str("group ", group)); };
            };
            plod::get(cx, "/health") { plod::text(cx, 200, "health"); };
            plod::get(cx, "/organizations/") { plod::text(cx, 200, "list"); };
        };
    };
}

fn main() {
    expect::same(expect::body_of(scoped(expect::request("GET", "/organizations/acme/entries"))), "entries of acme");
    expect::same(expect::body_of(scoped(expect::request("POST", "/organizations/acme/entries"))), "create");
    expect::same(expect::body_of(scoped(expect::request("GET", "/organizations/acme"))), "org acme");
    expect::same(expect::body_of(scoped(expect::request("GET", "/organizations/7/entries/12"))), "entry 12 of 7");
    expect::same(expect::body_of(scoped(expect::request("GET", "/organizations/a%20b/entries"))), "entries of a b");
    expect::same(expect::body_of(scoped(expect::request("GET", "/%6frganizations/x/entries"))), "entries of x");
    expect::same(expect::body_of(scoped(expect::request("GET", "/organizations/acme/projects/p1/tasks"))), "acme/p1");
    expect::same(expect::body_of(scoped(expect::request("GET", "/groups/g/tasks"))), "group g");
    expect::same(expect::body_of(scoped(expect::request("GET", "/health"))), "health");
    expect::same(scoped(expect::request("DELETE", "/organizations/acme/entries")),
                 str("HTTP/1.1 405 Method Not Allowed\r\nAllow: GET, HEAD, POST\r\nContent-Type: application/json\r\n",
                     "Content-Length: 30\r\n\r\n{\"error\":\"method_not_allowed\"}"));
    expect::same(scoped(expect::request("OPTIONS", "/organizations/acme/entries")),
                 "HTTP/1.1 204 No Content\r\nAllow: GET, HEAD, POST\r\n\r\n");
    expect::same(scoped(expect::request("POST", "/organizations/acme/projects/p1/tasks")),
                 str("HTTP/1.1 405 Method Not Allowed\r\nAllow: GET, HEAD\r\nContent-Type: application/json\r\n",
                     "Content-Length: 30\r\n\r\n{\"error\":\"method_not_allowed\"}"));
    let missing = str("HTTP/1.1 404 Not Found\r\nContent-Type: application/json\r\nContent-Length: 21\r\n\r\n",
                      "{\"error\":\"not_found\"}");
    expect::same(scoped(expect::request("GET", "/organizations/acme/nope")), missing);
    expect::same(scoped(expect::request("GET", "/organizations/acme/projects/p1/nope")), missing);
    expect::same(scoped(expect::request("GET", "/organizations/acme/projects")), missing);
    // An empty segment, or none, is no match: no scope owns the path, 404.
    expect::same(scoped(expect::request("GET", "/organizations//entries")), missing);
    expect::same(scoped(expect::request("GET", "/organizations")), missing);
    expect::same(scoped(expect::request("GET", "/organizationsx/a/entries")), missing);
    expect::same(scoped(expect::request("GET", "/nothing/a/entries")), missing);
    // A scope that doesn't match leaves the whole path to the routes after it,
    // an empty segment's included.
    expect::same(expect::body_of(scoped(expect::request("GET", "/organizations/"))), "list");
    expect::same(expect::status_of(scoped(expect::request("GET", "/organizations/a/../health"))), "HTTP/1.1 400 Bad Request");
    print("plod::scope_param: ok");
}
