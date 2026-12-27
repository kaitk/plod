// plod::file: a file whole in pieces of 64 KB, a range, a 304 for its ETag,
// HEAD, and no file, with the route's own fields inserted at the call's mark
// on every answer but the error's. Writes test_pieces.tmp in the working
// directory.
import std;
import http from "github.com/kaitk/goose-http@08dc25822a9d268920d6f2a0be798803655bbc09";
import plod from "../../";
import expect from "../";
import common;

// The file at path, by a GET with fields, the request's own.
fn download(path: const u8[:], fields: const u8[:] = "", method: const u8[:] = "GET") -> u8[>..], u8[>..] {
    var log: u8[>..] = [];
    var app = App { log: log };
    let out = plod::serve_one(str(method, " /f HTTP/1.1\r\n", fields, "\r\n"), app, St { .. }) { cx =>
        if plod::resumed(cx) {
            resume(cx.state.use, cx);
        } else {
            // The route's own fields, inserted at the mark the answer began at.
            let mark = cx.out.buf.len;
            plod::file(cx, path, cx.state.file, Use.Download);
            insert_own_fields(cx, mark);
        }
    };
    return out, log;
}

fn main() {
    let path = "test_pieces.tmp";
    var data: u8[>..] = [];
    for i in 150000 { data.push('a' + (i % 26) as u8); }
    assert(write_file(path, data));
    // In pieces of 64 KB, a MORE each.
    let whole, l1 = download(path);
    expect::same(expect::status_of(whole), "HTTP/1.1 200 OK", "file");
    assert(expect::body_of(whole) == data);
    expect::same(l1, "M M M ", "file's calls");
    own_fields(whole, true);
    // A range: 206, and those bytes.
    let part, l2 = download(path, "Range: bytes=26-30\r\n");
    expect::same(expect::status_of(part), "HTTP/1.1 206 Partial Content", "range");
    expect::same(expect::body_of(part), "abcde", "range's bytes");
    own_fields(part, true);
    // The ETag it gave: 304, with no calls.
    let at = find(whole, "ETag: ") + 6;
    let tag = whole[at..at + find(whole[at..], "\r\n")];
    let same_tag, l3 = download(path, str("If-None-Match: ", tag, "\r\n"));
    expect::same(expect::status_of(same_tag), "HTTP/1.1 304 Not Modified", "If-None-Match");
    expect::same(l3, "", "304's calls");
    own_fields(same_tag, true);
    let head, l4 = download(path, "", "HEAD");
    expect::same(expect::body_of(head), "", "HEAD");
    expect::same(l4, "", "HEAD's calls");
    own_fields(head, true);
    let missing, l5 = download("no-such-file.tmp");
    expect::same(expect::body_of(missing), "{\"error\":\"file_not_found\"}", "no file");
    // The fail unwinds before the insertions, so the error answer has none.
    own_fields(missing, false);
    assert(delete_file(path));
    print("plod::file: ok");
}
