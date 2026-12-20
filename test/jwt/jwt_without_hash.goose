// error: plod needs the package hash
// A program that imports plod.jwt must declare goose-hash, for HMAC-SHA-256,
// in its root file.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";
import plod.jwt;

fn main() {}
