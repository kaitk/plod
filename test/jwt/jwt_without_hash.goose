// error: plod needs the package hash
// A program that imports plod.jwt must declare goose-hash, for HMAC-SHA-256,
// in its root file.
import std;
import http from "github.com/kaitk/goose-http@76663c17bc2b5f081353830efe8de9e71d03965b";
import plod from "../../";
import plod.jwt;

fn main() {}
