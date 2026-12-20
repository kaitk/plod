// A message with a field of every protobuf type, nested and repeated ones
// among them, at the ends of each type's range: written, read back into a
// struct and arrays of the program's own, and written again to the same
// bytes.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";
import plod.protobuf;
import expect from "../";
import common;

enum Color { Red, Green, Blue }

fn color_of(n: i32) -> Color {
    match n { 1 => Color.Green, 2 => Color.Blue, _ => Color.Red }
}

fn number_of(c: Color) -> i32 {
    match c { Red => 0, Green => 1, Blue => 2 }
}

// message Inner { int32 id = 1; string name = 2; }
struct Inner { id: i32 = 0, name: const u8[:] = "" }

// message All, a field of each type numbered as in write below.
struct All {
    i32v: i32         = 0, i64v: i64 = 0, u32v: u32 = 0, u64v: u64 = 0,
    s32:  i32         = 0, s64: i64 = 0, f32v: u32 = 0, f64v: u64 = 0,
    sf32: i32         = 0, sf64: i64 = 0, fl: f32 = 0.0, db: f64 = 0.0,
    flag: bool        = false, color: Color = Color.Red,
    text: const u8[:] = "", data: const u8[:] = "", inner: Inner = Inner { .. },
}

fn write_inner(out: u8[>..]&, v: const Inner&) {
    plod::pb_put_int32(out, 1, v.id);
    plod::pb_put_string(out, 2, v.name);
}

fn read_inner(r: plod::PbReader&) -> Inner {
    var v = Inner { name: plod::pb_none(r), .. };
    plod::pb_message(r) { n =>
        match n {
            1 => { v.id = plod::pb_int32(r); },
            2 => { v.name = plod::pb_string(r); },
            _ => {},
        }
    };
    return v;
}

root struct Lists {
    ints:  i32[>..] = [], zig: i64[>..] = [], doubles: f64[>..] = [], flags: bool[>..] = [],
    fixed: u32[>..] = [], u64s: u64[>..] = [], words: const u8[:][>..] = [], inners: Inner[>..] = [],
}

fn write(out: u8[>..]&, v: const All&, l: const Lists&) {
    plod::pb_put_int32(out, 1, v.i32v);
    plod::pb_put_int64(out, 2, v.i64v);
    plod::pb_put_uint32(out, 3, v.u32v);
    plod::pb_put_uint64(out, 4, v.u64v);
    plod::pb_put_sint32(out, 5, v.s32);
    plod::pb_put_sint64(out, 6, v.s64);
    plod::pb_put_fixed32(out, 7, v.f32v);
    plod::pb_put_fixed64(out, 8, v.f64v);
    plod::pb_put_sfixed32(out, 9, v.sf32);
    plod::pb_put_sfixed64(out, 10, v.sf64);
    plod::pb_put_float(out, 11, v.fl);
    plod::pb_put_double(out, 12, v.db);
    plod::pb_put_bool(out, 13, v.flag);
    plod::pb_put_enum(out, 14, number_of(v.color));
    plod::pb_put_string(out, 15, v.text);
    plod::pb_put_bytes(out, 16, v.data);
    plod::pb_put_message(out, 17) { write_inner(out, v.inner); };
    plod::pb_put_packed_int32(out, 18, l.ints);
    plod::pb_put_packed_sint64(out, 19, l.zig);
    plod::pb_put_packed_double(out, 20, l.doubles);
    plod::pb_put_packed_bool(out, 21, l.flags);
    plod::pb_put_packed_fixed32(out, 22, l.fixed);
    plod::pb_put_packed_uint64(out, 23, l.u64s);
    for w in l.words { plod::pb_put_string(out, 24, w); }
    for &i in l.inners { plod::pb_put_message(out, 25) { write_inner(out, i); }; }
}

fn read(r: plod::PbReader&, l: Lists&) -> All {
    let none = plod::pb_none(r);
    var v = All { text: none, data: none, inner: Inner { name: none, .. }, .. };
    plod::pb_fields(r) { n =>
        match n {
            1 => { v.i32v = plod::pb_int32(r); },
            2 => { v.i64v = plod::pb_int64(r); },
            3 => { v.u32v = plod::pb_uint32(r); },
            4 => { v.u64v = plod::pb_uint64(r); },
            5 => { v.s32 = plod::pb_sint32(r); },
            6 => { v.s64 = plod::pb_sint64(r); },
            7 => { v.f32v = plod::pb_fixed32(r); },
            8 => { v.f64v = plod::pb_fixed64(r); },
            9 => { v.sf32 = plod::pb_sfixed32(r); },
            10 => { v.sf64 = plod::pb_sfixed64(r); },
            11 => { v.fl = plod::pb_float(r); },
            12 => { v.db = plod::pb_double(r); },
            13 => { v.flag = plod::pb_bool(r); },
            14 => { v.color = color_of(plod::pb_enum(r)); },
            15 => { v.text = plod::pb_string(r); },
            16 => { v.data = plod::pb_bytes(r); },
            17 => { v.inner = read_inner(r); },
            18 => plod::pb_packed(r) { l.ints.push(plod::pb_int32(r)); },
            19 => plod::pb_packed(r) { l.zig.push(plod::pb_sint64(r)); },
            20 => plod::pb_packed(r) { l.doubles.push(plod::pb_double(r)); },
            21 => plod::pb_packed(r) { l.flags.push(plod::pb_bool(r)); },
            22 => plod::pb_packed(r) { l.fixed.push(plod::pb_fixed32(r)); },
            23 => plod::pb_packed(r) { l.u64s.push(plod::pb_uint64(r)); },
            24 => { l.words.push(plod::pb_string(r)); },
            25 => { l.inners.push(read_inner(r)); },
            _ => {},
        }
    };
    return v;
}

fn trip(what: const u8[:], v: const All&, l: const Lists&) {
    var out: u8[>..] = [];
    write(out, v, l);
    var r = plod::pb_reader(out);
    var back = Lists { .. };
    let got = read(r, back);
    if r.error.len > 0 { print(plod::pb_error_text(r)); assert(false); }
    var again: u8[>..] = [];
    write(again, got, back);
    expect::same(hex(again), hex(out), what);
    print(what, ", ", out.len, " bytes:");
    print("  ", got.i32v, " ", got.i64v, " ", got.u32v, " ", got.u64v, " ", got.s32, " ", got.s64);
    print("  ", got.f32v, " ", got.f64v, " ", got.sf32, " ", got.sf64, " ", got.fl, " ", got.db);
    print("  ", got.flag, " ", got.color, " ", got.text, " [", hex(got.data), "] ", got.inner.id, " ", got.inner.name);
    print("  ", back.ints, " ", back.zig, " ", back.doubles, " ", back.flags, " ", back.fixed, " ", back.u64s);
    for w in back.words { print("  word ", w); }
    for i in back.inners { print("  inner ", i.id, " ", i.name); }
}

fn main() {
    var l = Lists { .. };
    let zero = All { .. };
    trip("zero", zero, l);

    let low = All {
        i32v:  -2147483648, i64v: -9223372036854775807 - 1, u32v: 0, u64v: 0,
        s32:   -2147483648, s64: -9223372036854775807 - 1, f32v: 0, f64v: 0,
        sf32:  -2147483648, sf64: -9223372036854775807 - 1, fl: -1.5, db: -2.25,
        flag:  false, color: Color.Green, text: "", data: "",
        inner: Inner { id: -1, name: "" },
    };
    l.ints.append([-2147483648, -1, 0]);
    l.zig.append([-9223372036854775807 - 1, -1]);
    l.doubles.append([-0.5]);
    l.flags.append([false]);
    l.fixed.append([0]);
    l.u64s.append([0]);
    l.words.append(["", "été"]);
    l.inners.push(Inner { id: 0, name: "" });
    trip("low", low, l);

    let high = All {
        i32v:  2147483647, i64v: 9223372036854775807, u32v: 4294967295, u64v: 18446744073709551615,
        s32:   2147483647, s64: 9223372036854775807, f32v: 4294967295, f64v: 18446744073709551615,
        sf32:  2147483647, sf64: 9223372036854775807, fl: 3.5, db: 1e300,
        flag:  true, color: Color.Blue, text: "héllo, 世界", data: "\x00\xff\x80",
        inner: Inner { id: 150, name: "inner" },
    };
    var h = Lists { .. };
    h.ints.append([2147483647, 1, 300]);
    h.zig.append([9223372036854775807, 1, -64, 63]);
    h.doubles.append([1e-300, 0.1]);
    h.flags.append([true, false, true]);
    h.fixed.append([4294967295, 1]);
    h.u64s.append([18446744073709551615, 127, 128]);
    h.words.append(["a", "bc"]);
    h.inners.push(Inner { id: 1, name: "one" });
    h.inners.push(Inner { id: 2, name: "two" });
    trip("high", high, h);
}
