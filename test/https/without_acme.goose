// error: plod needs the package acme
// A program that imports plod.https must declare goose-acme in its root file,
// beside goose-tls and goose-hash.
import std;
import http from "github.com/kaitk/goose-http@08dc25822a9d268920d6f2a0be798803655bbc09";
import tls from "github.com/kaitk/goose-tls@b55ecfd414ff4fc7a75abab62f3ddce43b6ab232";
import plod from "../../";
import plod.https;

fn main() {}
