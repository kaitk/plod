// The HttpArena entry's POST /json?k=, through its handler: documents parsed
// into the json module's tree, every array in it reversed and rotated right
// by k, and written back, each value with its type, keys and strings decoded
// from their escapes; bodies that aren't JSON, and a k that isn't a whole
// number, refused with 400.
import std;
import http from "github.com/kaitk/goose-http@08dc25822a9d268920d6f2a0be798803655bbc09";
import compress from "github.com/kaitk/goose-compress@v0.1.8";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import pg from "github.com/kaitk/goose-postgres@v0.0.18";
import template from "github.com/kaitk/goose-template@v0.0.2";
import plod from "../../";
import app from "../../bench/httparena/plod/";
import expect from "../";
import common;

fn post(body: const u8[:], query: const u8[:]) -> u8[>..] {
    var text = str("POST /json", query, " HTTP/1.1\r\nHost: x\r\nContent-Type: application/json\r\nContent-Length: ",
                   body.len, "\r\n\r\n");
    text.append(body);
    return entry(text);
}

fn same_back(body: const u8[:], query: const u8[:], want: const u8[:], what: const u8[:]) {
    let out = post(body, query);
    expect::same(expect::status_of(out), "HTTP/1.1 200 OK", what);
    expect::same(str(find(out, "Content-Type: application/json\r\n") > 0), "true", what);
    expect::same(expect::body_of(out), want, what);
    print(what, ": ", expect::body_of(out));
}

fn main() {
    let doc = "{\"orders\":[{\"uid\":482913077,\"summary\":\"Caf\xc3\xa9 \\\"Nova\\\"\",\"price\":129.99,\"paid\":true,\"coupon\":null}]}";
    same_back(doc, "?k=7", doc, "an order");
    same_back("{\"version\":4,\"tags\":[\"a\",\"b\",\"c\",\"d\"],\"orders\":[{\"uid\":482913077,\"lines\":[1,2,3]},{\"uid\":731004512,\"lines\":[]}]}",
              "?k=2",
              "{\"version\":4,\"tags\":[\"b\",\"a\",\"d\",\"c\"],\"orders\":[{\"uid\":731004512,\"lines\":[]},{\"uid\":482913077,\"lines\":[2,1,3]}]}",
              "the contract's example, k=2");
    let abcd = "[\"a\",\"b\",\"c\",\"d\"]";
    same_back(abcd, "?k=0", "[\"d\",\"c\",\"b\",\"a\"]", "k=0");
    same_back(abcd, "?k=1", "[\"a\",\"d\",\"c\",\"b\"]", "k=1");
    same_back(abcd, "?k=4", "[\"d\",\"c\",\"b\",\"a\"]", "k=4");
    same_back(abcd, "?k=999999999", "[\"c\",\"b\",\"a\",\"d\"]", "k=999999999");
    same_back("[[1,[2,3,[4,5,6]],7],[],[[[]]],[{\"in\":[8,9]},{\"in\":[]}]]", "?k=1",
              "[[1,7,[2,[4,6,5],3]],[{\"in\":[8,9]},{\"in\":[]}],[[[]]],[]]", "nested, k=1");
    same_back("[{}, [], 0, -1, 9007199254740991, -9007199254740991, 0.30000000000000004, 2.5E-3, -1.5e-7, 1.255E+2]", "?k=0",
              "[125.5,-1.5e-7,0.0025,0.30000000000000004,-9007199254740991,9007199254740991,-1,0,[],{}]", "values");
    same_back("{}", "?k=3", "{}", "empty object");
    same_back("[]", "?k=3", "[]", "empty array");
    same_back("{\"\":1,\"Name\":\"a\",\"name\":\"b\",\"\\u0041rena\":\"\\u0041\\\\u0041\",\"t\\tk\":\"\\u0000\\u001f\"}", "?k=0",
              "{\"\":1,\"Name\":\"a\",\"name\":\"b\",\"Arena\":\"A\\\\u0041\",\"t\\tk\":\"\\u0000\\u001f\"}", "keys and strings");
    same_back("\t{\r\n \"a\" : [ 1 ,\t2 ] ,\r\n \"b\" : { } }\r\n", "?k=0", "{\"a\":[2,1],\"b\":{}}", "white space");
    same_back("{\"s\":\"\\ud83d\\ude00\"}", "?k=0", "{\"s\":\"\xf0\x9f\x98\x80\"}", "a surrogate pair");

    // 32 levels of arrays and objects.
    var deep: u8[>..] = [];
    for i in 16 { deep.append("[{\"k\":"); }
    deep.append("1");
    for i in 16 { deep.append("}]"); }
    same_back(deep, "?k=5", deep, "32 levels");

    for bad in ["{\"a\":[1,2}", "{\"a\":", "", "nope"] {
        expect::same(expect::status_of(post(bad, "?k=1")), "HTTP/1.1 400 Bad Request", bad);
    }
    print("refused: ", expect::body_of(post("{\"a\":[1,2}", "?k=1")));
    for query in ["", "?k=", "?k=-1", "?k=x", "?m=1"] {
        expect::same(expect::status_of(post("[1,2]", query)), "HTTP/1.1 400 Bad Request", query);
    }
    print("no k: ", expect::body_of(post("[1,2]", "")));

    // Past ROUND_TRIP_DEPTH, refused before the tree is built; brackets in a
    // string don't count.
    var deepest: u8[>..] = [];
    for i in 512 { deepest.push('['); }
    for i in 512 { deepest.push(']'); }
    expect::same(expect::status_of(post(deepest, "?k=1")), "HTTP/1.1 200 OK", "512 levels");
    var too_deep: u8[>..] = [];
    for i in 100000 { too_deep.push('['); }
    for i in 100000 { too_deep.push(']'); }
    expect::same(expect::status_of(post(too_deep, "?k=1")), "HTTP/1.1 400 Bad Request", "100,000 levels");
    same_back("[\"[[[[\",\"\\\"[\"]", "?k=0", "[\"\\\"[\",\"[[[[\"]", "brackets in strings");
    print("too deep: ", expect::body_of(post(too_deep, "?k=1")));
}
