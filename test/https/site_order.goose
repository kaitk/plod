// A stop while the site's certificates are ordered from a CA that takes
// connections and never answers: run_site returns within its bound. Until
// there is a certificate, a client is refused, port 80 answers, and another
// name's order can't hold either up.
import std;
import os;
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import acme from "github.com/kaitk/goose-acme@77cc4257f53c353f5b4f6d155825f8f7b3992cbb";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "../../";
import expect from "../";
import plod.https;
import .client;

thread_fn client(port: i32) {
    let one, ok = tls::client_trusting(read_text("ca.crt"), ["http/1.1"]);
    assert(ok);
    let why = h1(one, port, "one.example", "");
    print("without a certificate: ", if find(why, "alert number 112") > 0 { "unrecognized_name" } else { why });
    print(shown(plain(port + 1, "GET /a HTTP/1.1\r\nHost: one.example\r\n\r\n")));
    tls::free(one);
    sleep_ms(300);
    http::stop();
}

fn read_text(path: const u8[:]) -> u8[>..] {
    var text: u8[>..] = [];
    assert(read_file(path, text));
    return text;
}

fn main() {
    let port = ports(3);
    write_pair("ca", ["localhost"]);
    let a, ok = http::address("127.0.0.1");
    // Its backlog takes the order's connections, and nothing accepts them.
    let fd = http::net_listen(a.ip, port + 2, 16, 0);
    assert(ok && fd >= 0);
    let directory = str("https://127.0.0.1:", port + 2, "/dir");
    var site = plod::Site { data: "data", https_port: port, http_port: port + 1, directory: directory, ca: "ca.crt", .. };
    site.names.push("one.example");
    site.names.push("two.example");
    let lane = plod::lane_open<Job>(http::LaneConfig { .. }, doubler);
    let t = thread_spawn(client, port);
    let began = clock_ns();
    let problem = plod::run_site(http::Config { address: "127.0.0.1", workers: 2, max_waiting: 64, mail_slots: 64, .. }, site,
                                 App { lane: lane }, worker);
    print("run_site: '", problem, "', in time: ", clock_ns() - began < 10000000000);
    thread_wait(t);
    plod::lane_stop(lane);
    http::net_close(fd);
}
