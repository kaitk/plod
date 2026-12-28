// plod::run_site and plod::serve without names: plain HTTP on Config's address
// and port, with neither of the site's ports opened, no certificate and no 421.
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
    for path in ["/", "/double/21", "/events", "/none"] {
        print("GET ", path, " ", short(plain(port, str("GET ", path, " HTTP/1.1\r\nHost: any\r\nConnection: close\r\n\r\n"))));
    }
    print("the site's ports are open: ", listens(port + 1) || listens(port + 2));
    http::stop();
}

fn main() {
    let port = ports(3);
    let site = plod::Site { https_port: port + 1, http_port: port + 2, .. };
    let lane = plod::lane_open<Job>(http::LaneConfig { .. }, doubler);
    let t = thread_spawn(client, port);
    let problem = plod::run_site(http::Config { address: "127.0.0.1", port: port, workers: 2, max_waiting: 64, mail_slots: 64, .. },
                                 site, App { lane: lane }, worker);
    print("run_site: '", problem, "'");
    thread_wait(t);
    plod::lane_stop(lane);
}
