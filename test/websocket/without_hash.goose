// error: plod needs the package hash
// A program that imports plod.websocket must declare goose-hash, for the
// handshake's SHA-1, in its root file.
import std;
import http from "github.com/kaitk/goose-http@08dc25822a9d268920d6f2a0be798803655bbc09";
import plod from "../../";
import plod.websocket;

fn main() {}
