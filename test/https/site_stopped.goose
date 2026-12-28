// A stop before run_site starts: it returns, with no reason, opening no port
// and making nothing.
import std;
import os;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import acme from "github.com/kaitk/goose-acme@eb2911a3e0505784eac9897c6cbe857de6f4774f";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "../../";
import expect from "../";
import plod.https;
import .client;

thread_fn never(cfg: http::Config, site: plod::Serving) { abort("the workers started"); }

fn main() {
    let port = ports(3);
    http::stop();
    var site = plod::Site { data: "data", https_port: port, http_port: port + 1, directory: "https://ca.example/dir", .. };
    site.names.push("one.example");
    let cfg = http::Config { address: "127.0.0.1", port: port + 2, .. };
    print("with names: '", plod::run_site(cfg, site, never), "'");
    let bare = plod::Site { .. };
    print("without: '", plod::run_site(cfg, bare, never), "'");
    print("a data directory: ", file_exists("data"), ", a port: ", listens(port) || listens(port + 1) || listens(port + 2));
}
