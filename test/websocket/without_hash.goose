// error: plod needs the package hash
// A program that imports plod.websocket must declare goose-hash, for the
// handshake's SHA-1, in its root file.
import std;
import http from "github.com/kaitk/goose-http@76663c17bc2b5f081353830efe8de9e71d03965b";
import plod from "../../";
import plod.websocket;

fn main() {}
