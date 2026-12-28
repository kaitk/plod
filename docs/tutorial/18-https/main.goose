// docs/tutorial/18-https.md: one program that serves HTTPS for the names it
// is given, with certificates from Let's Encrypt, and plain HTTP without any.
//
//   goose build -o build/https docs/tutorial/18-https/main.goose
//   build/https 8080
//   SITE_NAMES=example.com,www.example.com build/https --check
//   SITE_NAMES=example.com,www.example.com build/https
import std;
import os;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import acme from "github.com/kaitk/goose-acme@ba96a55bf170569f5ebc6f6052527d351e133f65";
import hash from "github.com/kaitk/goose-hash@v0.0.10";
import plod from "../../../";
import plod.https;

fn handle(cx) {
    cx.routes() { cx =>
        cx.get("/health") { cx.text(200, "ok"); };
        cx.get("/hello/:name") { cx.text(200, str("hello, ", cx.param("name"))); };
    };
}

thread_fn worker(cfg: http::Config, site: plod::Serving) {
    var app = plod::NoState { .. };
    http::exit_on_error(plod::serve(cfg, app, plod::NoState { .. }, site) { cx => handle(cx) });
}

fn setting(name: const u8[:]) -> u8[>..] {
    var value: u8[>..] = [];
    env(name, value);
    return value;
}

fn argument() -> u8[>..] {
    var value: u8[>..] = [];
    if arg_count() > 1 { arg(1, value); }
    return value;
}

fn main() {
    http::exit_on_error(http::stop_on_signals());
    let data = setting("SITE_DATA");
    let cert = setting("SITE_CERT");
    let key = setting("SITE_KEY");
    var site = plod::Site { data: data, cert: cert, key: key, .. };
    each_split(setting("SITE_NAMES"), ',') { if it.len > 0 { site.names.push(it); } };

    let first = argument();
    if first == "--check" {
        let problems = plod::check_site(site);
        print(if problems.len > 0 { problems } else { "the site can start" });
        exit(if problems.len > 0 { 1 } else { 0 });
    }

    let port, given = parse_int(first);
    let cfg = http::Config { port: if given { port as i32 } else { 8080 }, .. };
    let problem = plod::run_site(cfg, site, worker);
    if problem.len > 0 {
        write_stderr(str(problem, "\n"));
        exit(1);
    }
}
