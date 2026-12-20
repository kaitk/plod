// A recursive message read through plod::pb_message: PB_MAX_DEPTH messages
// one inside another are read, and one more is refused as "nested too
// deeply" before its reader recurses again, so that a body of nothing but
// nested headers can't run the thread out of native stack.
import std;
import http from "github.com/kaitk/goose-http@2de759d2350d91cb13361beb05824c8fdc94fcba";
import plod from "../../";
import plod.protobuf;

// message Node { int32 v = 1; Node child = 2; }, the one at the cursor, at
// depth: the innermost v, and how deep it was.
recursive fn node(r: plod::PbReader&, depth: i64) -> i64, i64 {
    var v:  i64 = 0;
    var at: i64 = depth;
    plod::pb_message(r) { k =>
        match k {
            1 => {
                v = plod::pb_int32(r);
                at = depth;
            },
            2 => {
                let cv, cat = node(r, depth + 1);
                v = cv;
                at = cat;
            },
            _ => {},
        }
    };
    return v, at;
}

// A Node whose child is levels Nodes one inside another, the innermost with
// v = 7, written outside in: each level's length is known from the sizes
// below it, so building it takes no copies.
fn nested(levels: i64) -> u8[>..] {
    var sizes: i64[>..] = [2];
    for i in levels {
        let inner = sizes[sizes.len - 1];
        var n = 1;
        var x = inner;
        while x >= 0x80 { x = x >> 7; n++; }
        sizes.push(1 + n + inner);
    }
    var m: u8[>..] = [];
    var i = levels;
    while i > 0 {
        m.push(0x12);
        plod::pb_put_varint(m, sizes[i - 1] as! u64);
        i--;
    }
    m.append([0x08, 0x07]);
    return m;
}

fn try(levels: i64) {
    let data = nested(levels);
    var r = plod::pb_reader(data);
    var v:  i64 = 0;
    var at: i64 = 0;
    plod::pb_fields(r) { n =>
        if n == 2 {
            let nv, nat = node(r, 1);
            v = nv;
            at = nat;
        }
    };
    print(levels, " nested: ", if r.error.len > 0 { plod::pb_error_text(r) } else { str("v ", v, " at ", at) },
          ", depth after ", r.depth);
}

fn main() {
    try(1);
    try(plod::PB_MAX_DEPTH);
    try(plod::PB_MAX_DEPTH + 1);
    // About a megabyte of nested headers, as a request body could be.
    try(300000);
}
