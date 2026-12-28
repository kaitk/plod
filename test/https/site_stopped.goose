// A stop before run_site starts: it returns, with no reason, opening no port
// and making nothing.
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
