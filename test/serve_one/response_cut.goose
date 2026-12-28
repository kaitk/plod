// plod::response ends the program for a response cut short, as a failure
// with its response open leaves it, rather than give the part that came.
import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import plod from "../../";
import plod.response;

fn main() {
    print(plod::shown(plod::response("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello")));
    print("not reached: ", plod::shown(plod::response("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhel")));
}
