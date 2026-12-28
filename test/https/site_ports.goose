// A port that can't be bound stops the start and is named: port 443's for TCP
// or UDP, port 80's, and a program's own without names. Whatever was opened is
// closed again.
import std;
import os;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import acme from "github.com/kaitk/goose-acme@ba96a55bf170569f5ebc6f6052527d351e133f65";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "../../";
import expect from "../";
import plod.https;
import .client;

thread_fn never(cfg: http::Config, site: plod::Serving) { abort("the workers started"); }

fn main() {
    let port = ports(3);
    write_pair("site", ["one.example"]);
    var site = plod::Site { cert: "site.crt", key: "site.key", https_port: port, http_port: port + 1, .. };
    site.names.push("one.example");
    let cfg = http::Config { address: "127.0.0.1", port: port + 2, .. };
    let a, ok = http::address("127.0.0.1");
    assert(ok);
    // The reason, with each port as its place among the three.
    fn show(what: const u8[:], s: const plod::Site&) {
        let why = plod::run_site(cfg, s, never);
        let k = find(why, "port ") + 5;
        assert(k >= 5);
        print(what, ": ", why[..k], "PORT+", parse_port(why[k..]) - port, why[k + 5..]);
        for i in 3 { print("  PORT+", i, " is open: ", listens(port + i)); }
    }
    fn held(what: const u8[:], p: i32, s: const plod::Site&) {
        let fd = http::net_listen(a.ip, p, 1, 0);
        assert(fd >= 0);
        show(what, s);
        http::net_close(fd);
    }
    held("443 taken", port, site);
    held("80 taken", port + 1, site);
    let bare = plod::Site { .. };
    held("a program's own port taken", port + 2, bare);
    let fd = http::net_udp_open(a.ip, port, 0);
    assert(fd >= 0);
    show("443 taken over UDP", site);
    http::net_close(fd);
}

fn parse_port(text: const u8[:]) -> i64 {
    var n = 0;
    for c in text[..5] { n = 10 * n + (c - '0'); }
    return n;
}
