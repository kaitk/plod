// The check that no array of a request body can take more than MAX_ARRAY.
namespace gen;

import std;

// The memory one array of a body may take, an eighth of the 2 GB a thread's
// data stack has, where the array is built.
let MAX_ARRAY: i64 = 256 * 1024 * 1024;

// A route's body limit without x-body-limit, plod's BODY_LIMIT.
let DEFAULT_BODY: i64 = 1024 * 1024;

// Sizes and counts stop here, so that the product of two fits an i64.
let MOST: i64 = 1 << 31;

// The bytes a value of type ty takes in its struct, about: a limited array
// its length and whole capacity, anything else its scalar or slice header.
// What an array or a string without maxLength holds isn't counted.
fn bytes_of(ty: Ty, sizes: const i64[:]) -> i64 {
    if ty.kind == K_OBJ { return sizes[ty.ref]; }
    if ty.kind == K_STR && ty.max_len >= 0 { return 8 + ty.max_len * (if ty.format == F_NONE { 4 } else { 1 }); }
    return 8;
}

// The shortest JSON that a value of type ty has, about.
fn json_of(ty: Ty, shortest: const i64[:]) -> i64 {
    let n = if ty.kind == K_OBJ { shortest[ty.ref] } else if ty.kind == K_STR { 2 + max(ty.min_len, 0) }
        else if ty.kind == K_ENUM || ty.kind == K_ARR { 2 } else { 1 };
    return if ty.nullable { min(n, 4) } else { n };
}

// The index in fields of an array that a body within its route's limit can
// fill with more than MAX_ARRAY of elements, and the error for it; -1 and ""
// when there's none. Without any operation, each object counts as the body of
// a route written by hand. order holds the indexes of objs, each after the
// objects it holds.
fn oversized_array(order: const i64[:], objs: const Obj[:], fields: const Field[:], ops: const Op[:]) -> i64, u8[] {
    var sizes:    i64[>..] = [];
    var shortest: i64[>..] = [];
    var many:     i64[>..] = [];   // the most of each object one body holds
    var limits:   i64[>..] = [];   // the largest body that holds it
    for o in objs {
        sizes.push(0);
        shortest.push(2);
        many.push(if ops.len == 0 { 1 } else { 0 });
        limits.push(if ops.len == 0 { DEFAULT_BODY } else { 0 });
    }
    for op in ops {
        if op.body < 0 { continue; }
        many[op.body] = 1;
        limits[op.body] = max(limits[op.body], min(if op.body_limit > 0 { op.body_limit } else { DEFAULT_BODY }, MOST));
    }
    for o in order {
        for f in fields[objs[o].first..objs[o].first + objs[o].count] {
            sizes[o] = min(sizes[o] + bytes_of(f.ty, sizes), MOST);
            if f.required { shortest[o] = min(shortest[o] + f.key.len + 4 + json_of(f.ty, shortest), MOST); }
        }
    }
    for j in order.len {
        let o = order[order.len - 1 - j];
        if many[o] == 0 { continue; }
        for k in objs[o].count {
            let at = objs[o].first + k;
            let f = fields[at];
            let arr = f.ty.kind == K_ARR;
            let ty = if arr { f.item } else { f.ty };
            var n = many[o];
            if arr {
                n = limits[o] / (json_of(ty, shortest) + 1);
                if f.ty.max_items >= 0 { n = min(n, many[o] * min(f.ty.max_items, MOST)); }
                let bytes = n * bytes_of(ty, sizes);
                guard bytes <= MAX_ARRAY else {
                    return at, str("a body of ", limits[o], " bytes can hold ", n, " elements, about ", bytes / (1024 * 1024),
                                   " MB in memory, and at most ", MAX_ARRAY / (1024 * 1024), " MB is supported; ",
                                   if f.ty.max_items < 0 { "give the array a maxItems" } else { "lower maxItems" });
                }
            }
            if ty.kind == K_OBJ {
                many[ty.ref] = max(many[ty.ref], n);
                limits[ty.ref] = max(limits[ty.ref], limits[o]);
            }
        }
    }
    return -1, "";
}
