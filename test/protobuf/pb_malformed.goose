// Each error plod's protobuf reader reports, with the byte it reports it
// at, and that the first error is kept and every read after it stops.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";
import plod.protobuf;
import expect from "../";
import common;

// Reads the message in hex as one whose field 1 is an int32, 2 a string, 3
// a nested message of the same kind, 4 a packed int32, and 5 a packed
// fixed32, and prints the error.
fn try(what: const u8[:], text: const u8[:]) {
    let data = bytes(text);
    var r = plod::pb_reader(data);
    read(r);
    print(what, ": ", if r.error.len > 0 { plod::pb_error_text(r) } else { str("no error") });
}

fn read(r: plod::PbReader&) {
    plod::pb_fields(r) { n =>
        match n {
            1 => { plod::pb_int32(r); },
            2 => { plod::pb_string(r); },
            3 => plod::pb_message(r) { k =>
                match k {
                    1 => { plod::pb_int32(r); },
                    2 => { plod::pb_string(r); },
                    _ => {},
                }
            },
            4 => plod::pb_packed(r) { plod::pb_int32(r); },
            5 => plod::pb_packed(r) { plod::pb_fixed32(r); },
            _ => {},
        }
    };
}

fn main() {
    try("truncated tag", "08 01 96");
    try("truncated varint", "08 96");
    try("no value", "08");
    try("varint too long", "08 ff ff ff ff ff ff ff ff ff 02");
    try("varint of 11 bytes", "08 ff ff ff ff ff ff ff ff ff ff 01");
    try("length past the end", "12 05 61 62");
    try("length of 2^64-1", "12 ff ff ff ff ff ff ff ff ff 01");
    try("unknown field's length", "a2 06 05 61");
    try("length past a nested message", "1a 04 12 05 61 62");
    try("truncated fixed32", "2d 01 00");
    try("truncated unknown fixed64", "31 01 02 03 04 05 06 07");
    try("wire type 3 (group start)", "0b");
    try("wire type 4 (group end)", "0c");
    try("wire type 6", "08 01 0e");
    try("wire type 7", "0f 00");
    try("tag 0", "00 01");
    try("field 0, length-delimited", "02 00");
    try("field 2^29", "80 80 80 80 10 01");
    try("tag past 32 bits", "f8 ff ff ff ff 01 01");
    try("wrong wire type", "0a 01 00");
    try("wrong wire type, nested", "1a 02 15 00");
    try("a message as a varint", "18 01");
    try("string not UTF-8", "08 01 12 02 c3 28");
    try("truncated packed varint", "22 02 01 96");
    try("truncated packed fixed32", "2a 03 01 00 00");
    try("packed run past the end", "22 05 01");

    // The first error is kept, and the reader reads nothing after it.
    let data = bytes("12 02 c3 28 08 96");
    var r = plod::pb_reader(data);
    var after = 0;
    plod::pb_fields(r) { n => after++; plod::pb_string(r); };
    print("first kept: ", plod::pb_error_text(r), ", fields seen ", after, ", at ", r.pos, " of ", data.len);
    print("a read after it: ", plod::pb_int32(r), " ", plod::pb_string(r).len, " ", plod::pb_error_text(r));

    // A packed run's block must read an element.
    let packed = bytes("22 01 01");
    var p = plod::pb_reader(packed);
    plod::pb_fields(p) { n => plod::pb_packed(p) {}; };
    print("block that reads nothing: ", plod::pb_error_text(p));
}
