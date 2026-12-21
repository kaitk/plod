// plod::pb_fields over what a writer may send besides what plod's writers
// do: repeated scalars packed and unpacked in one message, an empty packed
// run, unknown fields of each wire type and the largest field number, a
// field the block leaves unread, and a singular field that repeats.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../";
import plod.protobuf;
import expect from "../";
import common;

fn main() {
    let text = bytes(str(
        "20 01 20 02 22 02 03 04 20 05 22 00 ",           // 4: int32, unpacked, packed, empty
        "2d 01 00 00 00 2a 08 02 00 00 00 03 00 00 00 ",  // 5: fixed32, unpacked then packed
        "32 03 01 02 03 30 04 ",                           // 6: sint32, packed then unpacked
        "a0 06 96 01 ",                                    // 100, varint
        "a1 06 01 02 03 04 05 06 07 08 ",                  // 100, 64-bit
        "a2 06 03 61 62 63 ",                              // 100, length-delimited
        "a5 06 01 02 03 04 ",                              // 100, 32-bit
        "aa 06 04 08 01 10 02 ",                           // 101, a nested message
        "f8 ff ff ff 0f 01 ",                              // 2^29 - 1, varint
        "3a 05 6c 61 74 65 72 ",                           // 7: a string the block leaves unread
        "08 01 08 02 ",                                    // 1: twice, the last counts
        "12 03 6f 6e 65"));                                // 2: a string after them all
    var r = plod::pb_reader(text);
    var ints:  i32[>..] = [];
    var fixed: u32[>..] = [];
    var zig:   i32[>..] = [];
    var one = 0;
    var two = plod::pb_none(r);
    var seen: i32[>..] = [];
    plod::pb_fields(r) { n =>
        seen.push(n);
        match n {
            1 => { one = plod::pb_int32(r); },
            2 => { two = plod::pb_string(r); },
            4 => plod::pb_packed(r) { ints.push(plod::pb_int32(r)); },
            5 => plod::pb_packed(r) { fixed.push(plod::pb_fixed32(r)); },
            6 => plod::pb_packed(r) { zig.push(plod::pb_sint32(r)); },
            _ => {},
        }
    };
    if r.error.len > 0 { print(plod::pb_error_text(r)); assert(false); }
    print("fields: ", seen);
    print("4: ", ints);
    print("5: ", fixed);
    print("6: ", zig);
    print("1: ", one);
    print("2: ", two);

    // A nested message's unknown fields are skipped, and the message after
    // it is read.
    let nested = bytes("0a 0a 18 00 0a 02 68 69 a2 06 01 7a 10 07");
    var m = plod::pb_reader(nested);
    plod::pb_fields(m) { n =>
        match n {
            1 => plod::pb_message(m) { k => if k == 1 { print("1.1: ", plod::pb_string(m)); } },
            2 => print("2: ", plod::pb_int32(m)),
            _ => {},
        }
    };
    assert(m.error.len == 0);

    // An empty message, and an empty nested one.
    let empty: u8[0] = [];
    var e = plod::pb_reader(empty);
    plod::pb_fields(e) { n => print("none expected: ", n); };
    let hollow = bytes("0a 00");
    var h = plod::pb_reader(hollow);
    plod::pb_fields(h) { n => plod::pb_message(h) { k => print("none expected: ", k); }; };
    assert(e.error.len == 0 && h.error.len == 0);
    print("empty messages: ok");
}
