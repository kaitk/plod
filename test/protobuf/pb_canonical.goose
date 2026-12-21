// plod's protobuf writers against the encodings protobuf's encoding guide
// gives, each read back, and HttpArena's SumRequest { a: 1, b: 2 }.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import plod.protobuf;
import expect from "../";
import common;

fn check(what: const u8[:], got: const u8[:], want: const u8[:]) {
    expect::same(hex(got), want, what);
    print(what, ": ", hex(got));
}

fn main() {
    // Test1 { int32 a = 1; } with a = 150.
    var out: u8[>..] = [];
    plod::pb_put_int32(out, 1, 150);
    check("int32 150", out, "08 96 01");

    // Test2 { string b = 2; } with b = "testing".
    out.clear();
    plod::pb_put_string(out, 2, "testing");
    check("string testing", out, "12 07 74 65 73 74 69 6e 67");

    // Test3 { Test1 c = 3; } with c.a = 150.
    out.clear();
    plod::pb_put_message(out, 3) { plod::pb_put_int32(out, 1, 150); };
    check("message", out, "1a 03 08 96 01");

    // Test5 { repeated int32 f = 6 [packed = true]; } with 3, 270, 86942.
    out.clear();
    plod::pb_put_packed_int32(out, 6, [3, 270, 86942]);
    check("packed", out, "32 06 03 8e 02 9e a7 05");

    // A negative int32 takes ten bytes, as the i64 it widens to; a sint32
    // ZigZag's: -2 is 3.
    out.clear();
    plod::pb_put_int32(out, 1, -2);
    check("int32 -2", out, "08 fe ff ff ff ff ff ff ff ff 01");
    out.clear();
    plod::pb_put_sint32(out, 1, -2);
    check("sint32 -2", out, "08 03");
    out.clear();
    plod::pb_put_sint64(out, 1, 2147483647);
    check("sint64 2^31-1", out, "08 fe ff ff ff 0f");
    out.clear();
    plod::pb_put_sint64(out, 1, -2147483648);
    check("sint64 -2^31", out, "08 ff ff ff ff 0f");

    // The fixed types are little-endian; a float's and a double's bits.
    out.clear();
    plod::pb_put_fixed32(out, 1, 1);
    plod::pb_put_sfixed64(out, 2, -1);
    plod::pb_put_float(out, 3, 1.0);
    plod::pb_put_double(out, 4, 1.0);
    check("fixed", out, "0d 01 00 00 00 11 ff ff ff ff ff ff ff ff 1d 00 00 80 3f 21 00 00 00 00 00 00 f0 3f");

    out.clear();
    plod::pb_put_bool(out, 1, true);
    plod::pb_put_enum(out, 2, 2);
    plod::pb_put_bytes(out, 3, "");
    check("bool, enum, empty bytes", out, "08 01 10 02 1a 00");

    // The largest field number, 2^29 - 1, in a five-byte tag.
    out.clear();
    plod::pb_put_uint32(out, 536870911, 1);
    check("field 2^29-1", out, "f8 ff ff ff 0f 01");

    // A body of 128 bytes needs a two-byte length.
    out.clear();
    var long: u8[>..] = [];
    for i in 128 { long.push('x'); }
    plod::pb_put_message(out, 1) { plod::pb_put_bytes(out, 1, long[..125]); };
    expect::same(hex(out[..5]), "0a 7f 0a 7d 78", "short length");
    out.clear();
    plod::pb_put_message(out, 1) { plod::pb_put_bytes(out, 1, long[..126]); };
    expect::same(hex(out[..6]), "0a 80 01 0a 7e 78", "long length");
    expect::same(out[5..], long[..126], "long body");
    print("lengths: 127 in one byte, 128 in two");

    // HttpArena's gRPC SumRequest { int32 a = 1; int32 b = 2; }, a message
    // like any other.
    out.clear();
    plod::pb_put_int32(out, 1, 1);
    plod::pb_put_int32(out, 2, 2);
    check("SumRequest", out, "08 01 10 02");
    var a = 0;
    var b = 0;
    let sum = bytes("08 01 10 02");
    var r = plod::pb_reader(sum);
    plod::pb_fields(r) { n =>
        match n {
            1 => { a = plod::pb_int32(r); },
            2 => { b = plod::pb_int32(r); },
            _ => {},
        }
    };
    assert(r.error.len == 0);
    print("SumRequest read: a=", a, " b=", b);

    // Each of the guide's encodings read back.
    let guide = bytes("08 96 01 12 07 74 65 73 74 69 6e 67 1a 03 08 96 01 32 06 03 8e 02 9e a7 05");
    var g = plod::pb_reader(guide);
    plod::pb_fields(g) { n =>
        match n {
            1 => print("1: ", plod::pb_int32(g)),
            2 => print("2: ", plod::pb_string(g)),
            3 => plod::pb_message(g) { m => if m == 1 { print("3.1: ", plod::pb_int32(g)); } },
            6 => plod::pb_packed(g) { print("6: ", plod::pb_int32(g)); },
            _ => {},
        }
    };
    assert(g.error.len == 0);
}
