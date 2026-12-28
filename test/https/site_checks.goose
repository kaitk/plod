// What stops a site's start: check_site's problems, which run_site gives too,
// the Configs run_site refuses beside names, and a data directory that can't
// be written, after which its ports are closed again.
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

let CA = "https://ca.example/dir";

thread_fn never(cfg: http::Config, site: plod::Serving) { abort("the workers started"); }

fn show(what: const u8[:], problems: const u8[:]) {
    print(what, ":");
    if problems.len == 0 { print("  no problem"); }
    each_split(problems, '\n') { if it.len > 0 { print("  ", it); } };
}

// check_site's problems with site and names, which run_site stops for too.
fn check(what: const u8[:], site: plod::Site&, names: const u8[:][:]) {
    for n in names { site.names.push(n); }
    let found = plod::check_site(site);
    if found.len > 0 { expect::same(plod::run_site(http::Config { .. }, site, never), found, what); }
    show(what, found);
}

fn refuse(what: const u8[:], cfg: http::Config) {
    var site = plod::Site { data: "data", directory: CA, .. };
    site.names.push("one.example");
    assert(plod::check_site(site).len == 0);
    show(what, plod::run_site(cfg, site, never));
}

fn main() {
    var a = plod::Site { .. };
    check("no names", a, []);
    var b = plod::Site { data: "data", .. };
    check("names for a public CA", b, ["one.example", "WWW.One.Example.", "xn--bcher-kva.example"]);
    var c = plod::Site { data: "data", .. };
    check("names no public CA issues for", c, ["localhost", "printer.local", "a.internal", "nas.home.arpa", "home.arpa", "a.test", "A.LOCAL."]);
    var d = plod::Site { data: "data", directory: CA, .. };
    check("the same for another directory", d, ["localhost", "printer.local", "a.internal", "nas.home.arpa", "a.test"]);
    var e = plod::Site { data: "data", directory: CA, .. };
    check("names that aren't", e, ["", ".", "a..b", "a b", "*.one.example", "192.0.2.1", "2001:db8::1", "[::1]", "one.example:443",
                                   "https://one.example", "-a.example", "bücher.example", "a\nb.example", "one.example.."]);
    var long: u8[>..] = [];
    while long.len < 260 { long.append("a23456789."); }
    var f = plod::Site { data: "data", directory: CA, .. };
    let long_name: const u8[:] = long;
    check("a name too long", f, [long_name]);
    var g = plod::Site { data: "data", directory: CA, .. };
    var many: u8[>..] = [];
    for i in 400 { format(many, "host", i, ".example\n"); }
    each_split(many, '\n') { if it.len > 0 { g.names.push(it); } };
    check("too many names", g, []);
    var h = plod::Site { data: "data", https_port: 0, http_port: 65536, directory: CA, .. };
    check("ports out of range", h, ["one.example"]);
    var i = plod::Site { data: "data", https_port: 8443, http_port: 8443, directory: CA, .. };
    check("the same port twice", i, ["one.example"]);
    var j = plod::Site { data: "data", directory: "http://ca.example/dir", ca: "none.pem", .. };
    check("a directory without TLS, and no such CA file", j, ["one.example"]);
    assert(write_file("bad.pem", "not a certificate"));
    var j2 = plod::Site { data: "data", directory: CA, ca: "bad.pem", .. };
    j2.names.push("one.example");
    assert(starts_with(plod::check_site(j2), "the CA's certificate file bad.pem doesn't load: "));

    let chain = write_pair("pair", ["one.example", "*.two.example"]);
    write_pair("other", ["one.example"]);
    var k = plod::Site { cert: "pair.crt", key: "pair.key", .. };
    check("files", k, ["one.example", "a.two.example"]);
    var l = plod::Site { cert: "pair.crt", key: "pair.key", .. };
    check("files that cover not every name", l, ["one.example", "two.example", "a.b.two.example", "three.example"]);
    var m = plod::Site { cert: "pair.crt", key: "pair.key", .. };
    check("files without names", m, []);
    var n = plod::Site { cert: "pair.crt", .. };
    check("a certificate alone", n, ["one.example"]);
    var o = plod::Site { key: "pair.key", .. };
    check("a key alone", o, ["one.example"]);
    var p = plod::Site { key: "pair.key", .. };
    check("a key alone, without names", p, []);
    var q = plod::Site { cert: "none.crt", key: "pair.key", .. };
    check("no such certificate", q, ["one.example"]);
    var r = plod::Site { cert: "pair.crt", key: "none.key", .. };
    check("no such key", r, ["one.example"]);
    var s = plod::Site { cert: "pair.crt", key: "other.key", .. };
    s.names.push("one.example");
    let mixed = plod::check_site(s);
    assert(starts_with(mixed, "the certificate file pair.crt and the key file other.key don't load"));
    assert(find(mixed, "PRIVATE") < 0);
    // The umask leaves a new file readable to all.
    var key: u8[>..] = [];
    assert(read_file("pair.key", key) && write_file("open.key", key));
    var t = plod::Site { cert: "pair.crt", key: "open.key", .. };
    check("a key others can read", t, ["one.example"]);
    assert(!file_exists("data"));

    refuse("Config.tls and h3", http::Config { tls: true, h3: true, .. });
    refuse("Config.h2c", http::Config { h2c: true, .. });
    refuse("a Unix socket", http::Config { address: "unix:site.sock", .. });
    let more = [http::Listener { port: 1, .. }];
    refuse("Config.listeners", http::Config { listeners: more, .. });

    let port = ports(2);
    var u = plod::Site { data: "pair.crt/data", https_port: port, http_port: port + 1, directory: CA, .. };
    u.names.push("one.example");
    assert(plod::check_site(u).len == 0);
    show("a data directory that can't be made", plod::run_site(http::Config { address: "127.0.0.1", .. }, u, never));
    print("the ports are closed: ", !listens(port) && !listens(port + 1));
}
