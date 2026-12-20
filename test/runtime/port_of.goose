// plod::port_of, which plod::run reads the port argument with: a port from 1 to
// 65535, and 0, which plod::run refuses, for anything else.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";

fn main() {
    assert(plod::port_of("8080") == 8080);
    assert(plod::port_of("1") == 1);
    assert(plod::port_of("65535") == 65535);
    assert(plod::port_of("0") == 0);
    assert(plod::port_of("65536") == 0);
    assert(plod::port_of("-1") == 0);
    assert(plod::port_of("http") == 0);
    assert(plod::port_of("") == 0);
    assert(plod::port_of("80 ") == 0);
    print("plod::port_of: ok");
}
