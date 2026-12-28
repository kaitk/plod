// A port that can't be bound stops the start and is named: port 443's for TCP
// or UDP, port 80's, and a program's own without names. Whatever was opened is
// closed again.
import std;
import os;
import http from "github.com/kaitk/goose-http@ebaf7e5746b363c35f2c405aa1518a08b13b5cef";
import tls from "github.com/kaitk/goose-tls@bf2d6f471fd79b9391834226e51a39e3b308cf2d";
import acme from "github.com/kaitk/goose-acme@73a73f13ded0a5905517aec69e3aa44f321a0491";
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
