// error: plod needs the package tls
// A program that imports plod.tls must declare goose-tls in its root file.
import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import plod from "../../";
import plod.tls;

fn main() {}
