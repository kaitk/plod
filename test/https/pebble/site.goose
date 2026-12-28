// A site whose certificates come from Pebble, Let's Encrypt's test CA, which
// scripts/pebble.sh starts and runs this against:
//
//   site <scenario> <data directory> <https_port> <http_port> <directory> <the
//        directory's CA, PEM> <the root it issues from, PEM>
//
// An empty data directory is the default one.
//
// first: two names get a certificate each, which HTTP/1.1, HTTP/2, and HTTP/3
//   serve; every protocol answers the routes that wait; and any other name is
//   refused.
// again: the same, with the certificates there at once, as from the cache.
// renewal: the certificates, of 30 seconds, are renewed while clients keep
//   asking, on connections made before and on new ones.
// check: prints check_site's problems.
// stop <ms>: a stop that long after the start, during the orders.
import std;
import os;
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import acme from "github.com/kaitk/goose-acme@77cc4257f53c353f5b4f6d155825f8f7b3992cbb";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "../../../";
import expect from "../../";
import plod.https;
import expect.https.client;
import expect.https.h3client;

let ONE = "one.plod.test";
let TWO = "two.plod.test";

fn argument(i: i64) -> u8[>..] {
    var text: u8[>..] = [];
    arg(i, text);
    return text;
}

fn text_of(path: const u8[:]) -> u8[>..] {
    var text: u8[>..] = [];
    assert(read_file(path, text));
    return text;
}

fn get(host: const u8[:], path: const u8[:]) -> u8[>..] {
    str("GET ", path, " HTTP/1.1\r\nHost: ", host, "\r\nConnection: close\r\n\r\n")
}

// The certificate name gets over TCP, which must chain to the CA's root,
// within ms.
fn certificate(root: tls::Context, port: i32, name: const u8[:], ms: i64) -> u8[>..] {
    let end = clock_ns() + ms * 1000000;
    loop {
        var t, why = secure(root, port, name);
        if why.len == 0 {
            let pem = tls::peer_certificate(t.c);
            hangup(t);
            return pem;
        }
        if clock_ns() > end { abort(str("no certificate for ", name, ": ", why)); }
        sleep_ms(50);
    }
}

fn quic(keys: tls::Context, port: i32, name: const u8[:]) -> h3client::Client {
    return h3client::connected(keys, port, h3client::Hello { name: name, .. });
}

fn hang_up(c: h3client::Client&) {
    h3client::leave(c);
    h3client::close(c);
}

// Both names, over each protocol.
fn both(h1_root: tls::Context, h2_root: tls::Context, keys: tls::Context, port: i32, ms: i64) {
    let one = certificate(h1_root, port, ONE, ms);
    let two = certificate(h1_root, port, TWO, ms);
    print("a certificate each: ", one != two);
    for name in [ONE, TWO] {
        print(name);
        for path in ["/", "/double/4", "/events"] {
            let want = short(h1(h1_root, port, name, get(name, path)));
            print("  HTTP/1.1 ", path, " ", want[..3], ", HTTP/2 the same: ", h2(h2_root, port, name, name, "GET", path) == want);
            var c = quic(keys, port, name);
            let other = if name == ONE { TWO } else { ONE };
            print("  HTTP/3 with its certificate: ", find(c.cert, name) > 0 && find(c.cert, other) < 0, ", ",
                  find(want, h3client::get(c, 0, path, name)[4..]) > 0);
            hang_up(c);
        }
    }
    for name in ["three.plod.test", "127.0.0.1"] {
        let why = h1(h1_root, port, name, "");
        var c = quic(keys, port, if name == "127.0.0.1" { "" } else { name });
        print(name, " is refused: ", find(why, "alert number 112") > 0, ", over QUIC ", c.closed && c.code == 368);
        h3client::close(c);
    }
}

// Asks on two connections made before, HTTP/1.1's and HTTP/3's, and on a new
// one, all the while both names' certificates are renewed.
fn renewals(root: tls::Context, keys: tls::Context, port: i32) {
    let one = certificate(root, port, ONE, 60000);
    let two = certificate(root, port, TWO, 60000);
    var old, why = secure(root, port, ONE);
    assert(why.len == 0);
    var before = quic(keys, port, ONE);
    let first: u8[>..] = str(before.cert);
    let request = str("GET /double/4 HTTP/1.1\r\nHost: ", ONE, "\r\n\r\n");
    var asked = 0;
    var failed = 0;
    var renewed_one = false;
    var renewed_two = false;
    let end = clock_ns() + 90000000000;
    while !renewed_one || !renewed_two {
        assert(clock_ns() < end);
        var got: u8[>..] = [];
        send(old, request);
        if !more(old, got) || short(got)[^1..] != "8" { failed++; }
        // The client keeps 32 streams.
        if asked < 30 && h3client::get(before, 4 * asked, "/double/4", ONE) != "200 8" { failed++; }
        renewed_one = renewed_one || certificate(root, port, ONE, 0) != one;
        renewed_two = renewed_two || certificate(root, port, TWO, 0) != two;
        asked++;
        sleep_ms(100);
    }
    print("renewed while serving, no request failed: ", failed == 0 && asked > 10);
    var after = quic(keys, port, ONE);
    print("over QUIC too: ", first[..] != after.cert[..] && h3client::get(after, 0, "/", ONE) == "200 hello");
    print("and the connections made before: ", h3client::get(before, 124, "/", ONE) == "200 hello");
    hang_up(after);
    hang_up(before);
    hangup(old);
}

thread_fn client(scenario: u8[], port: i32, http_port: i32, root_path: u8[], chain: u8[], key: u8[]) {
    if scenario == "stop" {
        sleep_ms(parse_ms(argument(8)));
        http::stop();
        return;
    }
    let root = text_of(root_path);
    let h1_root, a = tls::client_trusting(root, ["http/1.1"]);
    let h2_root, b = tls::client_trusting(root, ["h2", "http/1.1"]);
    let keys, c = tls::server(chain, key, ["h3"]);
    assert(a && b && c);
    if scenario == "renewal" { renewals(h1_root, keys, port); }
    else { both(h1_root, h2_root, keys, port, if scenario == "again" { 1000 } else { 60000 }); }
    let moved = plain(http_port, str("GET /a HTTP/1.1\r\nHost: ", TWO, "\r\n\r\n"));
    print("port 80 redirects: ", find(moved, str("Location: https://", TWO, "/a\r\n")) > 0);
    http::stop();
    tls::free(h1_root);
    tls::free(h2_root);
    tls::free(keys);
}

fn parse_ms(text: const u8[:]) -> i64 {
    var n = 0;
    for c in text { n = 10 * n + (c - '0'); }
    return n;
}

fn main() {
    let data = argument(2);
    let directory = argument(5);
    let ca = argument(6);
    let chain = write_pair("client", ["client.test"]);
    let port = parse_ms(argument(3)) as i32;
    let http_port = parse_ms(argument(4)) as i32;
    var site = plod::Site { data: data, https_port: port, http_port: http_port, directory: directory, ca: ca, .. };
    site.names.push(ONE);
    site.names.push(TWO);
    if argument(1) == "check" {
        print(plod::check_site(site));
        return;
    }
    let lane = plod::lane_open<Job>(http::LaneConfig { .. }, doubler);
    let t = thread_spawn(client, str(argument(1)), port, http_port, str(argument(7)), copy(chain), text_of("client.key"));
    let began = clock_ns();
    let problem = plod::run_site(http::Config { address: "127.0.0.1", workers: 2, max_waiting: 64, mail_slots: 64, .. }, site,
                                 App { lane: lane }, worker);
    print("run_site: '", problem, "'");
    if argument(1) == "stop" { print("in time: ", clock_ns() - began < 10000000000); }
    thread_wait(t);
    plod::lane_stop(lane);
}
