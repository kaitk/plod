// What the HttpArena entry's tests share: a request answered by the entry's
// handler, and bytes as hex and from hex.
import std;
import plod;
import pg;
import app;

// The entry's answer to text, one request's bytes, without Postgres.
fn entry(text: const u8[:]) -> u8[>..] {
    var a = App { db: pg::pool(db_cfg, 1) };
    let out = plod::serve_one(text, a, St { .. }) { cx => on_call(cx); };
    pg::close(a.db);
    return out;
}

// The bytes of a chunked response's chunks, joined.
fn chunks(out: const u8[:]) -> u8[>..] {
    var body = out[find(out, "\r\n\r\n") + 4..];
    var joined: u8[>..] = [];
    while body.len > 0 {
        let line = find(body, "\r\n");
        var n: i64 = 0;
        for c in body[..line] { n = n * 16 + nibble(c); }
        if n == 0 { break; }
        joined.append(body[line + 2..line + 2 + n]);
        body = body[line + 4 + n..];
    }
    return joined;
}

// b as lowercase hex, a space between bytes.
fn hex(b: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    for c, i in b {
        if i > 0 { out.push(' '); }
        out.push("0123456789abcdef"[c >> 4]);
        out.push("0123456789abcdef"[c & 15]);
    }
    return out;
}

fn nibble(c: u8) -> u8 { if c <= '9' { c - '0' } else { c - 'a' + 10 } }

// The bytes that s, hex pairs separated by spaces, spells.
fn bytes(s: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    var i = 0;
    while i + 1 < s.len {
        out.push(nibble(s[i]) << 4 | nibble(s[i + 1]));
        i += 3;
    }
    return out;
}
