// plod::request, which writes a test's request, and plod::response, which
// reads what plod::serve_one returns, in a program with a request, a
// response, and a header of its own.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import plod.response;
import expect from "../";

enum Use { None, Sending }

struct St { use: Use = Use.None }

struct Response { text: u8[..32] }

fn request(target: const u8[:]) -> u8[>..] { return plod::request("GET", target); }
fn response(bytes: const u8[:]) -> Response { return Response { text: bytes[..15] }; }
fn header(r: const Response&) -> const u8[:] { return r.text; }

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/text") { cx.text(200, "hello"); };
        cx.get("/empty") { cx.empty(204); };
        cx.get("/pieces") { cx.begin(200, "text/plain", -1, Use.Sending); cx.send("one "); };
        cx.put("/echo") { cx.text(200, str(plod::body(cx).len, " bytes: ", plod::body(cx))); };
        cx.get("/closing") { cx.begin(200, "text/plain", -1, Use.Sending); cx.send("one "); };
    };
}

fn resume(u: Use.None, cx) { cx.fail(500, "not_waiting"); }
fn resume(u: Use.Sending, cx) {
    guard cx.kind == http::MORE else { return; }
    cx.send("two ");
    cx.send("three");
    cx.end();
}

fn main() {
    var app = plod::NoState { .. };
    fn answer(text: const u8[:]) -> u8[>..] { return plod::serve_one(text, app, St { .. }, [], handle, resume); }

    // A body's length is its bytes', not its characters'.
    let echo = plod::request("PUT", "/echo", "X-User: 1\r\nAccept: */*\r\n", "häälekas");
    print(echo);
    print("echo: ", plod::response(answer(echo)).shown());
    print(plod::request("GET", "/text"), "end");

    // A field in another case, and one that isn't there.
    let text = plod::response(answer(request("/text")));
    let kind, found = text.header("content-TYPE");
    let none, missing = text.header("X-Other");
    print("text: ", text.shown(), "; ", kind, " ", found, "; \"", none, "\" ", missing);

    let empty = plod::response(answer(request("/empty")));
    print("empty: ", empty.status, ", ", empty.body.len, " bytes");

    let head = plod::response(answer(plod::request("HEAD", "/text")), true);
    print("HEAD: ", head.status, ", ", head.body.len, " bytes, Content-Length ", head.header("Content-Length"));

    let pieces = answer(request("/pieces"));
    assert(find(pieces, "\r\nTransfer-Encoding: chunked\r\n") > 0);
    print("chunked: ", plod::response(pieces).shown());
    // HTTP/1.0 has no chunks: the body ends with the connection.
    print("to the close: ", plod::response(answer("GET /closing HTTP/1.0\r\n\r\n")).shown());

    // The program's own, which plod's don't hide.
    let own = response(pieces);
    print("its own: ", header(own));
}
