// What the protobuf tests share: bytes as hex, and bytes from hex.
import std;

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
