// error: plod needs the package acme
// A program that imports plod.https must declare goose-acme in its root file,
// beside goose-tls and goose-hash.
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import plod from "../../";
import plod.https;

fn main() {}
