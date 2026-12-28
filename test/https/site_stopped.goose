// A stop before run_site starts: it returns, with no reason, opening no port
// and making nothing.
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
    http::stop();
    var site = plod::Site { data: "data", https_port: port, http_port: port + 1, directory: "https://ca.example/dir", .. };
    site.names.push("one.example");
    let cfg = http::Config { address: "127.0.0.1", port: port + 2, .. };
    print("with names: '", plod::run_site(cfg, site, never), "'");
    let bare = plod::Site { .. };
    print("without: '", plod::run_site(cfg, bare, never), "'");
    print("a data directory: ", file_exists("data"), ", a port: ", listens(port) || listens(port + 1) || listens(port + 2));
}
