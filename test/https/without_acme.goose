// error: plod needs the package acme
// A program that imports plod.https must declare goose-acme in its root file,
// beside goose-tls and goose-hash.
import std;
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import plod from "../../";
import plod.https;

fn main() {}
