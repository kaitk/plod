// error: plod needs the package hash
// A program that imports plod.jwt must declare goose-hash, for HMAC-SHA-256,
// in its root file.
import std;
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import plod from "../../";
import plod.jwt;

fn main() {}
