// error: plod needs the package acme
// A program that imports plod.https must declare goose-acme in its root file,
// beside goose-tls and goose-hash.
import std;
import http from "github.com/kaitk/goose-http@v0.10.0";
import tls from "github.com/kaitk/goose-tls@v0.0.12";
import plod from "../../";
import plod.https;

fn main() {}
