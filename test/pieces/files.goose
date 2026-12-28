// plod::files, and plod::cached_files alike: a file with its type, a
// directory's index.html, a directory without one, paths that leave the
// directory, precompressed copies by Accept-Encoding, HEAD, and a range; an
// empty directory, the working directory, whose names can't be absolute
// paths; a cached file replaced; and the route's own fields, inserted at the
// call's mark, on each answer that serves a file and on no error. Writes
// test_files/ in the working directory.
import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import plod from "../../";
import expect from "../";
import common;

// The response to a request for target under /static/, with fields, from
// plod::cached_files where cached, of the files in dir.
fn fetch(cached: bool, target: const u8[:], fields: const u8[:] = "", method: const u8[:] = "GET",
         dir: const u8[:] = "test_files") -> u8[>..] {
    var log: u8[>..] = [];
    var app = App { log: log };
    return plod::serve_one(str(method, " ", target, " HTTP/1.1\r\n", fields, "\r\n"), app, St { .. }) { cx =>
        if plod::resumed(cx) {
            resume(cx.state.use, cx);
        } else {
            plod::routes(cx) { cx =>
                plod::get(cx, "/static/*name") {
                    // The route's own fields, inserted at the mark the answer began at.
                    let mark = cx.out.buf.len;
                    if cached { plod::cached_files(cx, dir, "name", 1 << 20, cx.state.file, Use.Download); }
                    else { plod::files(cx, dir, "name", cx.state.file, Use.Download); }
                    insert_own_fields(cx, mark);
                };
            };
        }
    };
}

fn show(what: const u8[:], out: const u8[:]) {
    print(what, ": ", expect::status_of(out), " | ", field_of(out, "Content-Type"), " | ",
          field_of(out, "Content-Encoding"), " | ", field_of(out, "Vary"), " | ", expect::body_of(out));
}

fn main() {
    assert(make_dir("test_files"));
    assert(make_dir("test_files/docs"));
    assert(make_dir("test_files/empty"));
    assert(write_file("test_files/app.js", "let plain = 1;\n"));
    assert(write_file("test_files/app.js.gz", "gzip bytes"));
    assert(write_file("test_files/app.js.br", "brotli bytes"));
    assert(write_file("test_files/style.css", "body {}\n"));
    assert(write_file("test_files/docs/index.html", "<h1>docs</h1>\n"));
    assert(write_file("secret.txt", "secret\n"));

    for cached in [false, true] {
        print(if cached { "== plod::cached_files" } else { "== plod::files" });
        let served = fetch(cached, "/static/style.css");
        show("file", served);
        own_fields(served, true);
        // Without its '/', a directory is 404: its index's relative links would miss.
        show("directory without /", fetch(cached, "/static/docs"));
        show("directory/", fetch(cached, "/static/docs/"));
        show("root without index", fetch(cached, "/static/"));
        show("no index", fetch(cached, "/static/empty/"));
        let missing = fetch(cached, "/static/none.js");
        show("no file", missing);
        // The fail unwinds before the insertions, so the error answer has none.
        own_fields(missing, false);
        // The router refuses dot segments, escaped or not, before any route.
        show("..", fetch(cached, "/static/../secret.txt"));
        show("%2e%2e", fetch(cached, "/static/%2e%2e/secret.txt"));
        // An escaped slash or backslash reaches plod::files, which refuses them.
        show("%2f..", fetch(cached, "/static/docs%2f..%2f..%2fsecret.txt"));
        show("%5c", fetch(cached, "/static/docs%5c..%5c..%5csecret.txt"));
        show("plain", fetch(cached, "/static/app.js"));
        show("gzip", fetch(cached, "/static/app.js", "Accept-Encoding: gzip\r\n"));
        show("br", fetch(cached, "/static/app.js", "Accept-Encoding: gzip, br\r\n"));
        show("identity", fetch(cached, "/static/app.js", "Accept-Encoding: identity\r\n"));
        let head = fetch(cached, "/static/app.js", "Accept-Encoding: gzip\r\n", "HEAD");
        show("HEAD", head);
        print("HEAD length: ", field_of(head, "Content-Length"));
        own_fields(head, true);
        let part = fetch(cached, "/static/app.js", "Range: bytes=4-8\r\n");
        show("range", part);
        print("range: ", field_of(part, "Content-Range"));
        assert(field_of(part, "ETag") != "-" && field_of(part, "Last-Modified") != "-");
        own_fields(part, true);
        show("empty dir", fetch(cached, "/static/test_files/style.css", "", "GET", ""));
        show("empty dir, %2f", fetch(cached, "/static/%2fetc%2fhosts", "", "GET", ""));
    }

    // Replaced as a deploy replaces it, at the same length: the next answer
    // carries the new bytes.
    assert(write_file("test_files/style.new", "main {}\n"));
    assert(rename_file("test_files/style.new", "test_files/style.css"));
    let replaced = fetch(true, "/static/style.css");
    show("replaced", replaced);
    own_fields(replaced, true);

    for name in ["app.js", "app.js.gz", "app.js.br", "style.css", "docs/index.html"] {
        assert(delete_file(str("test_files/", name)));
    }
    assert(delete_dir("test_files/docs") && delete_dir("test_files/empty") && delete_dir("test_files"));
    assert(delete_file("secret.txt"));
}
