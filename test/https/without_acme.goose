// error: plod needs the package acme
// A program that imports plod.https must declare goose-acme in its root file,
// beside goose-tls and goose-hash.
import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import plod from "../../";
import plod.https;

fn main() {}
