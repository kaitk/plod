// A handler behind Plod's middleware, plod::timed, plod::cors, block
// scopes, and plod::bearer, around plod::get and a failure two calls below
// it, written out under /v1 and as a stack calling a stack under /v2:
// member_routes calls signed_in_routes, and the token passes through both
// blocks. Inside plod::routes, cors and timed run their block in
// plod::scoped, a route of its own inside the request's one route.
// scripts/test.sh compiles it with -O2 and checks that the C holds no
// function of the middleware's, the routes', the scopes', the stacks', or the
// helpers that fail: all of it is inlined into handle, each early answer a jump, as in
// spike 04. handle itself stays a function, as a function given a large block
// does (docs/goose-findings.md).
import std;
import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
import plod from "../";

struct Item { id: i64, owner: i64 }

fn format(out: u8[>..]&, it: const Item&) { format(out, "{\"id\":", it.id, ",\"owner\":", it.owner, "}"); }

fn find_item(cx, id: i64) -> Item {
    guard id > 0 else { plod::fail(cx, 404, "item_not_found"); }
    return Item { id: id, owner: id % 3 };
}

fn load(cx, user: i64, id: i64) -> Item {
    let it = find_item(cx, id);
    guard it.owner == user else { plod::fail(cx, 403, "not_owner"); }
    return it;
}

inline fn signed_in_routes<F>(cx) {
    plod::bearer(cx) { token => F(token); };
}

inline fn member_routes<F>(cx) {
    plod::timed(cx, false) {
        plod::cors(cx, plod::Cors { origins: "https://a.example", .. }) {
            signed_in_routes(cx) { token => F(token); };
        };
    };
}

fn handle(cx) {
    plod::routes(cx) { cx =>
        plod::scope(cx, "/v1") {
            plod::cors(cx, plod::Cors { origins: "https://a.example", .. }) {
                plod::bearer(cx) { token =>
                    let user = plod::int_of(cx, token, "token");
                    plod::get(cx, "/items/:id") { plod::json(cx, 200, load(cx, user, plod::param_int(cx, "id"))); };
                };
            };
        };
        plod::scope(cx, "/v2") {
            member_routes(cx) { token =>
                let user = plod::int_of(cx, token, "token");
                plod::get(cx, "/items/:id") { plod::json(cx, 200, load(cx, user, plod::param_int(cx, "id"))); };
            };
        };
    };
}

fn main() {
    var out: u8[>..] = [];
    for target in ["/v1/items/4", "/v1/items/0", "/v1/items/5", "/v2/items/4", "/v2/items/0", "/v2/items/5"] {
        let text = str("GET ", target, " HTTP/1.1\r\nHost: x\r\nOrigin: https://a.example\r\n",
                       "Authorization: Bearer 1\r\n\r\n");
        let req, status = http::parse(text);
        var keep = true;
        var st = http::Stream { .. };
        var state = plod::NoState { .. };
        var scratch: u8[>..] = [];
        var app = plod::NoState { .. };
        var none = plod::NoRouter { .. };
        var cx = plod::Cx<plod::NoState, plod::NoState, plod::NoRouter> { req: req, body: "", out: http::Reply {
                                           buf: out, common: "", keep_alive: keep, minor: 1, head: false, stream: st },
                                           state: state, app: app, scratch: scratch, router: none };
        handle(cx);
    }
    print(out);
}
