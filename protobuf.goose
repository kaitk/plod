// Protocol Buffers' binary wire format (protobuf.dev/programming-guides/encoding):
// a reader that hands a message's fields to a block, which reads each value
// into the program's own types, and writers that append fields to a buffer.
// A program imports it as its own module, `import plod.protobuf;`.
// docs/reference.md §7 shows a message's reader and writer.
namespace plod;

import std;
import binary;

// The wire types. PB_PACKED stands for an element of a packed run, which
// every scalar reader takes, and PB_READ for a value already read.
let PB_VARINT = 0;
let PB_I64 = 1;
let PB_LEN = 2;
let PB_I32 = 5;
let PB_PACKED = -1;
let PB_READ = -2;

// The largest field number (2^29 - 1).
let PB_MAX_FIELD = 536870911;

// The most messages pb_message reads one inside another, protobuf's own
// libraries' default: a reader for a recursive message recurses once for
// each, and a body of nothing but nested headers would otherwise run its
// thread out of native stack, which ends the process (spec §9.3).
let PB_MAX_DEPTH = 100;

// A message's bytes and the cursor in them. end bounds the message being
// read, a nested one's or a packed run's while it is read, wire is the
// wire type of the value at the cursor, and depth counts the messages
// pb_message is inside. A read that meets malformed bytes
// records what it found and where, and moves the cursor to the end of the
// bytes, so that every read after it fails too and every loop ends.
struct PbReader {
    data:  const u8[:], pos: i64 = 0, end: i64 = 0, wire: i64 = PB_READ,
    error: const u8[:]           = "", error_at: i64 = 0, depth: i64 = 0,
}

fn pb_reader(data: const u8[:]) -> PbReader { PbReader { data: data, end: data.len, .. } }

fn pb_fail(r: PbReader&, what: const u8[:]) {
    if r.error.len == 0 {
        r.error = what;
        r.error_at = r.pos;
    }
    r.pos = r.data.len;
    r.wire = PB_READ;
}

// An empty slice rooted as pb_bytes' and pb_string's results are, for a
// variable that one of them assigns later: the checker refuses to rebind a
// variable to a slice of another root.
fn pb_none(r: PbReader&) -> const u8[:] { return r.data[..0]; }

// The error as a message: "protobuf: <what> at byte <n>".
fn pb_error_text(r: const PbReader&) -> u8[>..] { str("protobuf: ", r.error, " at byte ", r.error_at) }

// F(n) for each field of the message to r.end, n its field number, in the
// order they come: a repeated field comes once for each of its values, or
// once for each packed run. F reads the value with the reader for its type,
// or reads nothing, and the value is skipped: an unknown field is. Groups,
// wire types 3 and 4, which proto3 dropped, are refused as invalid.
fn pb_fields<F>(r: PbReader&) {
    while r.pos < r.end {
        let at = r.pos;
        let tag = pb_varint(r);
        guard r.error.len == 0 else { return; }
        let wire = (tag & 7) as! i64;
        let n = tag >> 3;
        let bad = if wire != PB_VARINT && wire != PB_I64 && wire != PB_LEN && wire != PB_I32 { "invalid wire type" }
                  else if n == 0 { "field number 0" }
                  else if n > PB_MAX_FIELD { "field number too large" }
                  else { "" };
        if bad.len > 0 {
            r.pos = at;
            pb_fail(r, bad);
            return;
        }
        r.wire = wire;
        F(n as! i32);
        if r.wire != PB_READ { pb_skip(r); }
    }
}

// F(n) for each field of the nested message at the cursor, as pb_fields
// gives them; "nested too deeply" inside PB_MAX_DEPTH messages already.
fn pb_message<F>(r: PbReader&) {
    let wire = r.wire;
    r.wire = PB_READ;
    if wire != PB_LEN { pb_fail(r, "wrong wire type"); return; }
    if r.depth >= PB_MAX_DEPTH { pb_fail(r, "nested too deeply"); return; }
    let end = pb_len(r);
    guard r.error.len == 0 else { return; }
    let outer = r.end;
    r.end = end;
    r.depth++;
    pb_fields(r) { n => F(n); };
    r.depth--;
    r.end = outer;
    r.wire = PB_READ;
}

// F() for each element of the repeated scalar field at the cursor: once for
// a value on its own, and once for each value of a packed run. F reads one
// element, with the reader for the field's type.
fn pb_packed<F>(r: PbReader&) {
    if r.wire != PB_LEN {
        F();
        return;
    }
    let end = pb_len(r);
    guard r.error.len == 0 else { return; }
    let outer = r.end;
    r.end = end;
    while r.pos < end {
        let at = r.pos;
        r.wire = PB_PACKED;
        F();
        if r.pos == at && r.error.len == 0 { pb_fail(r, "packed element not read"); }
    }
    r.end = outer;
    r.wire = PB_READ;
}

// Passes over the value at the cursor.
fn pb_skip(r: PbReader&) {
    let wire = r.wire;
    if wire == PB_VARINT { pb_varint(r); }
    else if wire == PB_I64 { pb_fixed(r, 8); }
    else if wire == PB_I32 { pb_fixed(r, 4); }
    else if wire == PB_LEN { r.pos = pb_len(r); }
    r.wire = PB_READ;
}

// Whether the value at the cursor has wire type want, or is an element of
// a packed run; records "wrong wire type" if not.
fn pb_take(r: PbReader&, want: i64) -> bool {
    let wire = r.wire;
    if wire == PB_PACKED { return true; }
    r.wire = PB_READ;
    if wire != want {
        pb_fail(r, "wrong wire type");
        return false;
    }
    return true;
}

// A varint at the cursor, at most 10 bytes, within r.end.
fn pb_varint(r: PbReader&) -> u64 {
    var v:     u64 = 0;
    var shift: u64 = 0;
    var at = r.pos;
    loop {
        if at >= r.end { pb_fail(r, "truncated varint"); return 0; }
        let b = r.data[at];
        at++;
        if shift == 63 && b > 1 { pb_fail(r, "varint too long"); return 0; }
        v = v | ((b & 0x7F) as u64 << shift);
        if b < 0x80 { break; }
        shift += 7;
    }
    r.pos = at;
    return v;
}

// The end of the length-delimited value at the cursor, after reading its
// length, which must not pass r.end.
fn pb_len(r: PbReader&) -> i64 {
    let at = r.pos;
    let n = pb_varint(r);
    guard r.error.len == 0 else { return r.pos; }
    let room = (r.end - r.pos) as! u64;
    if n > room {
        r.pos = at;
        pb_fail(r, "length past the end");
        return r.pos;
    }
    return r.pos + n as! i64;
}

// The size bytes at the cursor, little-endian, within r.end.
fn pb_fixed(r: PbReader&, size: i64) -> u64 {
    if r.end - r.pos < size { pb_fail(r, "truncated value"); return 0; }
    let v = if size == 8 { binary::u64le(r.data, r.pos) } else { binary::u32le(r.data, r.pos) as u64 };
    r.pos += size;
    return v;
}

fn pb_uint64(r: PbReader&) -> u64 {
    guard pb_take(r, PB_VARINT) else { return 0; }
    return pb_varint(r);
}

fn pb_int64(r: PbReader&) -> i64 { pb_uint64(r) as! i64 }
fn pb_uint32(r: PbReader&) -> u32 { pb_uint64(r) as! u32 }
// An int32 is written as the i64 it widens to, and read as its low 32 bits.
fn pb_int32(r: PbReader&) -> i32 { pb_uint64(r) as! u32 as! i32 }
// An enum's number. An unknown number is kept, as proto3's open enums keep
// it: the program maps it to its own enum.
fn pb_enum(r: PbReader&) -> i32 { pb_int32(r) }
fn pb_bool(r: PbReader&) -> bool { pb_uint64(r) != 0 }

fn pb_sint64(r: PbReader&) -> i64 {
    let v = pb_uint64(r);
    return ((v >> 1) ^ (0 - (v & 1))) as! i64;
}

fn pb_sint32(r: PbReader&) -> i32 {
    let v = pb_uint64(r) as! u32;
    return ((v >> 1) ^ (0 - (v & 1))) as! i32;
}

fn pb_fixed64(r: PbReader&) -> u64 {
    guard pb_take(r, PB_I64) else { return 0; }
    return pb_fixed(r, 8);
}

fn pb_sfixed64(r: PbReader&) -> i64 { pb_fixed64(r) as! i64 }
fn pb_double(r: PbReader&) -> f64 { binary::f64_of_bits(pb_fixed64(r)) }

fn pb_fixed32(r: PbReader&) -> u32 {
    guard pb_take(r, PB_I32) else { return 0; }
    return pb_fixed(r, 4) as! u32;
}

fn pb_sfixed32(r: PbReader&) -> i32 { pb_fixed32(r) as! i32 }
fn pb_float(r: PbReader&) -> f32 { binary::f32_of_bits(pb_fixed32(r)) }

// A bytes value, as a slice of the message's bytes.
fn pb_bytes(r: PbReader&) -> const u8[:] {
    let wire = r.wire;
    r.wire = PB_READ;
    if wire != PB_LEN { pb_fail(r, "wrong wire type"); return r.data[..0]; }
    let end = pb_len(r);
    guard r.error.len == 0 else { return r.data[..0]; }
    let s = r.data[r.pos..end];
    r.pos = end;
    return s;
}

// A string value, as a slice of the message's bytes; proto3 requires
// UTF-8, and one that isn't is an error.
fn pb_string(r: PbReader&) -> const u8[:] {
    let s = pb_bytes(r);
    if code_points(s) < 0 {
        r.pos -= s.len;
        pb_fail(r, "string not UTF-8");
        return r.data[..0];
    }
    return s;
}

// --- writing ---------------------------------------------------------------

fn pb_put_varint(out: u8[>..]&, v: u64) {
    var x = v;
    while x >= 0x80 {
        out.push((x & 0x7F) as! u8 | 0x80);
        x = x >> 7;
    }
    out.push(x as! u8);
}

fn pb_put_tag(out: u8[>..]&, field: i32, wire: i64) {
    assert(field >= 1 && field <= PB_MAX_FIELD);
    pb_put_varint(out, (field as u64 << 3) | wire as! u64);
}

fn pb_put_uint64(out: u8[>..]&, field: i32, v: u64) { pb_put_tag(out, field, PB_VARINT); pb_put_varint(out, v); }
fn pb_put_int64(out: u8[>..]&, field: i32, v: i64) { pb_put_uint64(out, field, v as! u64); }
fn pb_put_uint32(out: u8[>..]&, field: i32, v: u32) { pb_put_uint64(out, field, v); }
// A negative int32 is written as the i64 it widens to: ten bytes.
fn pb_put_int32(out: u8[>..]&, field: i32, v: i32) { pb_put_uint64(out, field, v as! u64); }
fn pb_put_enum(out: u8[>..]&, field: i32, v: i32) { pb_put_int32(out, field, v); }
fn pb_put_bool(out: u8[>..]&, field: i32, v: bool) { pb_put_uint64(out, field, if v { 1 } else { 0 }); }
fn pb_put_sint64(out: u8[>..]&, field: i32, v: i64) { pb_put_uint64(out, field, pb_zigzag(v)); }
fn pb_put_sint32(out: u8[>..]&, field: i32, v: i32) { pb_put_uint64(out, field, pb_zigzag(v)); }
fn pb_put_fixed64(out: u8[>..]&, field: i32, v: u64) { pb_put_tag(out, field, PB_I64); binary::write_u64le(out, v); }
fn pb_put_sfixed64(out: u8[>..]&, field: i32, v: i64) { pb_put_fixed64(out, field, v as! u64); }
fn pb_put_double(out: u8[>..]&, field: i32, v: f64) { pb_put_fixed64(out, field, binary::bits_of_f64(v)); }
fn pb_put_fixed32(out: u8[>..]&, field: i32, v: u32) { pb_put_tag(out, field, PB_I32); binary::write_u32le(out, v); }
fn pb_put_sfixed32(out: u8[>..]&, field: i32, v: i32) { pb_put_fixed32(out, field, v as! u32); }
fn pb_put_float(out: u8[>..]&, field: i32, v: f32) { pb_put_fixed32(out, field, binary::bits_of_f32(v)); }

fn pb_put_bytes(out: u8[>..]&, field: i32, v: const u8[:]) {
    pb_put_tag(out, field, PB_LEN);
    pb_put_varint(out, v.len as! u64);
    out.append(v);
}

fn pb_put_string(out: u8[>..]&, field: i32, v: const u8[:]) { pb_put_bytes(out, field, v); }

// ZigZag: 0, -1, 1, -2 ... as 0, 1, 2, 3 ..., for sint32 and sint64, whose
// small negative values then take few bytes.
fn pb_zigzag(v: i64) -> u64 { ((v << 1) ^ (v >> 63)) as! u64 }

// A nested message as field: F appends its fields to out, and their
// length goes in front of them.
fn pb_put_message<F>(out: u8[>..]&, field: i32) {
    pb_put_tag(out, field, PB_LEN);
    pb_put_length_of(out) { F(); };
}

// What F appends to out, preceded by its length: F's bytes are moved up by
// the length's size, at most 5 bytes for a body under 4 GB.
fn pb_put_length_of<F>(out: u8[>..]&) {
    let start = out.len;
    F();
    let n = (out.len - start) as! u64;
    var size = 1;
    var x = n;
    while x >= 0x80 { x = x >> 7; size++; }
    for i in size { out.push(0); }
    var i = out.len - 1;
    while i >= start + size {
        out[i] = out[i - size];
        i--;
    }
    var at = start;
    x = n;
    while x >= 0x80 {
        out[at] = (x & 0x7F) as! u8 | 0x80;
        x = x >> 7;
        at++;
    }
    out[at] = x as! u8;
}

// A repeated scalar field as one packed run, F appending each value's bytes
// without a tag; nothing for no values, as protobuf writes it.
fn pb_put_packed<F>(out: u8[>..]&, field: i32, values) {
    guard values.len > 0;
    pb_put_tag(out, field, PB_LEN);
    pb_put_length_of(out) { for v in values { F(v); } };
}

fn pb_put_packed_int32(out: u8[>..]&, field: i32, values: const i32[:]) { pb_put_packed(out, field, values) { v => pb_put_varint(out, v as! u64); }; }
fn pb_put_packed_int64(out: u8[>..]&, field: i32, values: const i64[:]) { pb_put_packed(out, field, values) { v => pb_put_varint(out, v as! u64); }; }
fn pb_put_packed_uint32(out: u8[>..]&, field: i32, values: const u32[:]) { pb_put_packed(out, field, values) { v => pb_put_varint(out, v); }; }
fn pb_put_packed_uint64(out: u8[>..]&, field: i32, values: const u64[:]) { pb_put_packed(out, field, values) { v => pb_put_varint(out, v); }; }
fn pb_put_packed_sint32(out: u8[>..]&, field: i32, values: const i32[:]) { pb_put_packed(out, field, values) { v => pb_put_varint(out, pb_zigzag(v)); }; }
fn pb_put_packed_sint64(out: u8[>..]&, field: i32, values: const i64[:]) { pb_put_packed(out, field, values) { v => pb_put_varint(out, pb_zigzag(v)); }; }
fn pb_put_packed_bool(out: u8[>..]&, field: i32, values: const bool[:]) { pb_put_packed(out, field, values) { v => out.push(if v { 1 } else { 0 }); }; }
fn pb_put_packed_enum(out: u8[>..]&, field: i32, values: const i32[:]) { pb_put_packed_int32(out, field, values); }
fn pb_put_packed_fixed32(out: u8[>..]&, field: i32, values: const u32[:]) { pb_put_packed(out, field, values) { v => binary::write_u32le(out, v); }; }
fn pb_put_packed_sfixed32(out: u8[>..]&, field: i32, values: const i32[:]) { pb_put_packed(out, field, values) { v => binary::write_u32le(out, v as! u32); }; }
fn pb_put_packed_float(out: u8[>..]&, field: i32, values: const f32[:]) { pb_put_packed(out, field, values) { v => binary::write_u32le(out, binary::bits_of_f32(v)); }; }
fn pb_put_packed_fixed64(out: u8[>..]&, field: i32, values: const u64[:]) { pb_put_packed(out, field, values) { v => binary::write_u64le(out, v); }; }
fn pb_put_packed_sfixed64(out: u8[>..]&, field: i32, values: const i64[:]) { pb_put_packed(out, field, values) { v => binary::write_u64le(out, v as! u64); }; }
fn pb_put_packed_double(out: u8[>..]&, field: i32, values: const f64[:]) { pb_put_packed(out, field, values) { v => binary::write_u64le(out, binary::bits_of_f64(v)); }; }
