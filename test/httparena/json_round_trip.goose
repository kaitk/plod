// The HttpArena entry's POST /json, through its handler: documents parsed and
// written back from the json module's tree, each value with its type, keys
// and strings decoded from their escapes, and bodies that aren't JSON
// refused with 400.
import std;
import http from "github.com/kaitk/goose-http@v0.6.2";
import compress from "github.com/kaitk/goose-compress@v0.1.6";
import hash from "github.com/kaitk/goose-hash@v0.0.6";
import pg from "github.com/kaitk/goose-postgres@v0.0.13";
import gooseneck from "github.com/paulosuzart/gooseneck@51534fb65fdae2af6d99a0988760d5d7a962bdc0";
import plod from "../../";
import app from "../../bench/httparena/plod/";
import expect from "../";
import common;

fn post(body: const u8[:]) -> u8[>..] {
    var text = str("POST /json HTTP/1.1\r\nHost: x\r\nContent-Type: application/json\r\nContent-Length: ", body.len,
                   "\r\n\r\n");
    text.append(body);
    return entry(text);
}

fn same_back(body: const u8[:], want: const u8[:], what: const u8[:]) {
    let out = post(body);
    expect::same(expect::status_of(out), "HTTP/1.1 200 OK", what);
    expect::same(str(find(out, "Content-Type: application/json\r\n") > 0), "true", what);
    expect::same(expect::body_of(out), want, what);
    print(what, ": ", expect::body_of(out));
}

fn main() {
    let doc = "{\"orders\":[{\"uid\":482913077,\"summary\":\"Caf\xc3\xa9 \\\"Nova\\\"\",\"price\":129.99,\"paid\":true,\"coupon\":null}]}";
    same_back(doc, doc, "an order");
    same_back("[{}, [], 0, -1, 9007199254740991, -9007199254740991, 0.30000000000000004, 2.5E-3, -1.5e-7, 1.255E+2]",
              "[{},[],0,-1,9007199254740991,-9007199254740991,0.30000000000000004,0.0025,-1.5e-7,125.5]", "values");
    same_back("{}", "{}", "empty object");
    same_back("[]", "[]", "empty array");
    same_back("{\"\":1,\"Name\":\"a\",\"name\":\"b\",\"\\u0041rena\":\"\\u0041\\\\u0041\",\"t\\tk\":\"\\u0000\\u001f\"}",
              "{\"\":1,\"Name\":\"a\",\"name\":\"b\",\"Arena\":\"A\\\\u0041\",\"t\\tk\":\"\\u0000\\u001f\"}", "keys and strings");
    same_back("\t{\r\n \"a\" : [ 1 ,\t2 ] ,\r\n \"b\" : { } }\r\n", "{\"a\":[1,2],\"b\":{}}", "white space");
    same_back("{\"s\":\"\\ud83d\\ude00\"}", "{\"s\":\"\xf0\x9f\x98\x80\"}", "a surrogate pair");

    // 32 levels of arrays and objects.
    var deep: u8[>..] = [];
    for i in 16 { deep.append("[{\"k\":"); }
    deep.append("1");
    for i in 16 { deep.append("}]"); }
    same_back(deep, deep, "32 levels");

    for bad in ["{\"a\":[1,2}", "{\"a\":", "", "nope"] {
        expect::same(expect::status_of(post(bad)), "HTTP/1.1 400 Bad Request", bad);
    }
    print("refused: ", expect::body_of(post("{\"a\":[1,2}")));

    // Past ROUND_TRIP_DEPTH, refused before the tree is built; brackets in a
    // string don't count.
    var deepest: u8[>..] = [];
    for i in 512 { deepest.push('['); }
    for i in 512 { deepest.push(']'); }
    expect::same(expect::status_of(post(deepest)), "HTTP/1.1 200 OK", "512 levels");
    var too_deep: u8[>..] = [];
    for i in 100000 { too_deep.push('['); }
    for i in 100000 { too_deep.push(']'); }
    expect::same(expect::status_of(post(too_deep)), "HTTP/1.1 400 Bad Request", "100,000 levels");
    same_back("[\"[[[[\",\"\\\"[\"]", "[\"[[[[\",\"\\\"[\"]", "brackets in strings");
    print("too deep: ", expect::body_of(post(too_deep)));
}
