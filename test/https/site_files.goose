// plod::run_site with a certificate and key in files: the same routes, those
// that wait among them, over HTTP/1.1, HTTP/2, and HTTP/3, on IPv4 and IPv6;
// Alt-Svc on every answer over TCP; 421 for a host that isn't the site's; no
// certificate for a client that names another host or none, over TCP and QUIC;
// what port 80 sends to HTTPS, whatever a client asks it; and a stop.
import std;
import os;
import http from "github.com/kaitk/goose-http@08dc25822a9d268920d6f2a0be798803655bbc09";
import tls from "github.com/kaitk/goose-tls@b55ecfd414ff4fc7a75abab62f3ddce43b6ab232";
import acme from "github.com/kaitk/goose-acme@a890b030efbe8f9e49b7af9f3e68dd8cccc7e9f5";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "../../";
import expect from "../";
import plod.https;
import .client;
import .h3client;

fn get(host: const u8[:], path: const u8[:]) -> u8[>..] {
    str("GET ", path, " HTTP/1.1\r\nHost: ", host, "\r\nConnection: close\r\n\r\n")
}

// Every protocol's answer to a GET for path of host, on a connection for
// one.example.
fn each_protocol(one: tls::Context, two: tls::Context, keys: tls::Context, port: i32, host: const u8[:], path: const u8[:]) {
    print("  HTTP/1.1 ", short(h1(one, port, "one.example", get(host, path))));
    print("  HTTP/2   ", h2(two, port, "one.example", host, "GET", path));
    var c = h3client::connected(keys, port, h3client::Hello { name: "one.example", .. });
    print("  HTTP/3   ", h3client::get(c, 0, path, host));
    h3client::leave(c);
    h3client::close(c);
}

fn refused(one: tls::Context, keys: tls::Context, port: i32, name: const u8[:]) {
    let why = h1(one, port, if name.len > 0 { name } else { "127.0.0.1" }, "");
    print("  TLS over TCP: ", if find(why, "alert number 112") > 0 { "unrecognized_name" } else { why });
    var c = h3client::connected(keys, port, h3client::Hello { name: name, .. });
    print("  QUIC: ", if c.closed { str("closed, ", c.code) } else { str("open") });
    h3client::close(c);
}

// Port 80's status and Location for a request.
fn moved(port: i32, text: const u8[:]) {
    let got = plain(port, text);
    let end = find(got, "\r\n");
    var said: u8[>..] = [];
    http::json_string(said, text);
    print("  ", said, "\n    ", if end < 0 { "closed" } else { got[..end] });
    let k = find(got, "Location: ");
    if k >= 0 { print("    ", got[k..k + find(got[k..], "\r\n")]); }
    assert(find(got[max(end, 0)..], "HTTP/1.1 ") < 0);
}

thread_fn client(https_port: i32, http_port: i32, chain: u8[]) {
    let one, a = tls::client_trusting(chain, ["http/1.1"]);
    let two, b = tls::client_trusting(chain, ["h2", "http/1.1"]);
    let keys, c = tls::server(chain, read_key(), ["h3"]);
    assert(a && b && c);
    for path in ["/", "/double/21", "/events", "/error", "/none"] {
        print("GET ", path);
        each_protocol(one, two, keys, https_port, "one.example", path);
    }
    print("POST");
    print("  HTTP/1.1 ", short(h1(one, https_port, "two.example",
          "POST /echo HTTP/1.1\r\nHost: two.example\r\nContent-Length: 4\r\nConnection: close\r\n\r\nbody")));
    print("  HTTP/2   ", h2(two, https_port, "two.example", "two.example", "POST", "/echo", "body"));
    print("the whole answer over HTTP/1.1");
    print(shown(h1(one, https_port, "one.example", get("one.example", "/"))));
    print("over IPv6");
    print("  ", short(h1(one, https_port, "one.example", get("one.example", "/"), "::1")));
    print("  ", short(plain(http_port, get("one.example", "/"), "::1")));
    for host in ["three.example", "ONE.example.:443", "one.example..", "one.example:x", "[::1]:443", "127.0.0.1", "example"] {
        print("host ", host);
        each_protocol(one, two, keys, https_port, host, "/");
    }
    print("421 with a body, and then another request");
    print(shown(h1(one, https_port, "one.example",
          str("POST /echo HTTP/1.1\r\nHost: x\r\nContent-Length: 4\r\n\r\nbody", get("two.example", "/")))));
    print("a name without a certificate");
    refused(one, keys, https_port, "three.example");
    print("no name");
    refused(one, keys, https_port, "");

    print("port 80");
    let http1 = " HTTP/1.1\r\nHost: one.example\r\n\r\n";
    moved(http_port, str("GET /a/b?c=d&e", http1));
    moved(http_port, str("POST /a HTTP/1.1\r\nHost: TWO.example.:8080\r\nContent-Length: 5\r\n\r\nhello"));
    moved(http_port, str("GET //evil.example/a", http1));
    moved(http_port, str("GET /\\evil.example", http1));
    moved(http_port, str("GET http://one.example", http1));
    moved(http_port, str("GET http://two.example?a", http1));
    moved(http_port, str("GET http://evil.example/a", http1));
    moved(http_port, str("GET http://one.example@evil.example/a", http1));
    moved(http_port, str("OPTIONS *", http1));
    moved(http_port, str("CONNECT one.example:443", http1));
    moved(http_port, "GET / HTTP/1.1\r\nHost: evil.example\r\n\r\n");
    moved(http_port, "GET / HTTP/1.1\r\nHost: one.example/evil\r\n\r\n");
    moved(http_port, "GET / HTTP/1.1\r\nHost: one.example\r\nHost: evil.example\r\n\r\n");
    moved(http_port, "GET / HTTP/1.1\r\n\r\n");
    moved(http_port, "GET / HTTP/1.0\r\n\r\n");
    moved(http_port, str("GET /a\rSet-Cookie:b", http1));
    moved(http_port, str("GET /a\nSet-Cookie:b", http1));
    moved(http_port, str("GET /a%0d%0aSet-Cookie:b", http1));
    moved(http_port, str("GET /.well-known/acme-challenge/unknown", http1));
    moved(http_port, str("GET /.well-known/acme-challenge/../../a", http1));
    moved(http_port, str("GET /double/21", http1, get("one.example", "/")));
    http::stop();
    tls::free(one);
    tls::free(two);
    tls::free(keys);
}

fn read_key() -> u8[>..] {
    var key: u8[>..] = [];
    assert(read_file("site.key", key));
    return key;
}

fn main() {
    let port = ports(2);
    let chain = write_pair("site", ["one.example", "two.example"]);
    var site = plod::Site { cert: "site.crt", key: "site.key", https_port: port, http_port: port + 1, .. };
    site.names.push("one.example");
    site.names.push("Two.Example.");
    site.names.push("two.example");
    let lane = plod::lane_open<Job>(http::LaneConfig { .. }, doubler);
    let t = thread_spawn(client, port, port + 1, copy(chain));
    let problem = plod::run_site(http::Config { workers: 2, max_waiting: 64, mail_slots: 64, .. }, site,
                                 App { lane: lane }, worker);
    print("run_site: '", problem, "'");
    thread_wait(t);
    plod::lane_stop(lane);
    print("the ports are closed: ", !listens(port) && !listens(port + 1));
}
