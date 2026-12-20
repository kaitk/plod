// plod::port_of, which plod::run reads the port argument with: a port from 1 to
// 65535, and 0, which plod::run refuses, for anything else.
import std;
import http from "github.com/kaitk/goose-http@2de759d2350d91cb13361beb05824c8fdc94fcba";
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
