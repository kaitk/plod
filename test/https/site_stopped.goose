// A stop before run_site starts: it returns, with no reason, opening no port
// and making nothing.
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
    http::stop();
    var site = plod::Site { data: "data", https_port: port, http_port: port + 1, directory: "https://ca.example/dir", .. };
    site.names.push("one.example");
    let cfg = http::Config { address: "127.0.0.1", port: port + 2, .. };
    print("with names: '", plod::run_site(cfg, site, never), "'");
    let bare = plod::Site { .. };
    print("without: '", plod::run_site(cfg, bare, never), "'");
    print("a data directory: ", file_exists("data"), ", a port: ", listens(port) || listens(port + 1) || listens(port + 2));
}
