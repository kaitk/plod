// error: plod needs the package hash
// A program that imports plod.jwt must declare goose-hash, for HMAC-SHA-256,
// in its root file.
import std;
import http from "github.com/kaitk/goose-http@ebaf7e5746b363c35f2c405aa1518a08b13b5cef";
import plod from "../../";
import plod.jwt;

fn main() {}
