// docs/tutorial/09-testing.md: the API's routes, answered without a socket.
// scripts/test.sh runs it through TinyCC:
//
//   goose docs/tutorial/05-schema/test.goose
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../../";
import plod.response;
import .api_gen;
import .app;

fn expect(got: const u8[:], want: const u8[:]) {
    if got != want { print("got:  ", got, "\nwant: ", want); assert(false); }
}

// A project named swan, with n spaces before the closing brace.
fn padded(n: i64) -> u8[>..] {
    var body: u8[>..] = [];
    body.append("{\"name\": \"swan\"");
    for i in n { body.push(' '); }
    body.push('}');
    return body;
}

fn main() {
    var projects: api::Project[>..] = [];
    var state = app::App { projects: projects, token: "secret" };
    // The answer to a request, as its status and body.
    fn answer(text: const u8[:]) -> u8[>..] {
        let out = plod::serve_one(text, state) { cx => api::dispatch(cx) };
        return plod::response(out).shown();
    }
    fn create(fields: const u8[:], body: const u8[:]) -> u8[>..] {
        return answer(plod::request("POST", "/v1/projects", str("Content-Type: application/json\r\n", fields), body));
    }

    let auth = "Authorization: Bearer secret\r\n";
    expect(create("", "{\"name\": \"goose\"}"), "401 {\"error\":\"unauthenticated\"}");
    expect(create(auth, "{\"name\": \"goose\"}"), "201 {\"id\":1,\"name\":\"goose\",\"owner\":\"ada\"}");
    expect(answer(plod::request("GET", "/v1/projects/1")), "200 {\"id\":1,\"name\":\"goose\",\"owner\":\"ada\"}");
    expect(answer(plod::request("GET", "/v1/projects/2")), "404 {\"error\":\"project_not_found\"}");
    expect(answer(plod::request("GET", "/v1/projects?limit=0")),
           "400 {\"error\":\"invalid_parameter\",\"detail\":\"limit: minimum\"}");

    // A field of the answer.
    let out = plod::serve_one(plod::request("GET", "/v1/projects/1"), state) { cx => api::dispatch(cx) };
    let project = plod::response(out);
    let kind, found = project.header("Content-Type");
    assert(found);
    expect(kind, "application/json");

    // A body past the 8 KB read buffer, gathered as the server gathers it, and
    // one past the route's 16 KB x-body-limit.
    expect(create(auth, padded(10000)), "201 {\"id\":2,\"name\":\"swan\",\"owner\":\"ada\"}");
    expect(create(auth, padded(20000)), "413 {\"error\":\"payload_too_large\"}");
    print("05-schema: ok");
}
