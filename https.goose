// HTTPS for a site the program names, with nothing in front of it: a
// certificate for each name, from Let's Encrypt or from files, HTTP/1.1,
// HTTP/2, and HTTP/3 on port 443, and port 80, which answers the CA's
// challenges and sends every other request to HTTPS. Without names, the same
// program serves plain HTTP (docs/reference.md, "A site with HTTPS").
//
//   thread_fn worker(cfg: http::Config, app: App, site: plod::Serving) {
//       var a = app;
//       http::exit_on_error(plod::serve(cfg, a, St { .. }, site, handle, resume, mail));
//   }
//
//   fn main() {
//       http::exit_on_error(http::stop_on_signals());
//       var site = plod::Site { .. };
//       site.names.push("example.com");
//       let problem = plod::run_site(http::Config { .. }, site, App { .. }, worker);
//       if problem.len > 0 { write_stderr(str(problem, "\n")); exit(1); }
//   }
//
// Only a program that imports this module needs goose-tls, goose-acme, and
// goose-hash, which its root file declares at the references goose-http and
// goose-acme name:
//
//   import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
//   import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
//   import acme from "github.com/kaitk/goose-acme@77cc4257f53c353f5b4f6d155825f8f7b3992cbb";
//   import hash from "github.com/kaitk/goose-hash@v0.0.10";
//   import plod from "github.com/kaitk/plod@<tag>";
//   import plod.https;
namespace plod;

import std;
import os;
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import acme from "github.com/kaitk/goose-acme@77cc4257f53c353f5b4f6d155825f8f7b3992cbb";
import http.tls;
import http.h3;
import acme.serve;

// What the program serves, which it fills from its own configuration.
struct Site {
    // The directory for the account key and the certificates, in acme/ there:
    // "" is $XDG_DATA_HOME/plod, or ~/.local/share/plod.
    data: const u8[:] = "",
    // The program's own certificate chain and key, PEM files that cover every
    // name, read again when they change. Without them, a CA issues one for
    // each name.
    cert: const u8[:] = "",
    key:  const u8[:] = "",
    // The ports to bind. Redirects and Alt-Svc name 443 whatever they are.
    https_port: i32 = 443,
    http_port:  i32 = 80,
    // The CA's ACME directory, and the PEM file its own certificate chains to,
    // or "" for the system's store.
    directory: const u8[:] = acme::LETS_ENCRYPT,
    ca:        const u8[:] = "",
    // The site's DNS names. None is plain HTTP on Config's address and port.
    names: u8[][>..],
}

// The most bytes the names take together, a line each: Serving holds them in
// place, so that it stays flat.
let SITE_NAMES = 4096;

// What run_site gives each worker for serve: a flat value, which holds no
// names where the program serves plain HTTP.
struct Serving {
    base:  tls::Context     = tls::Context { .. },
    table: tls::Table       = tls::Table { .. },
    names: u8[..SITE_NAMES] = "",
}

// What each worker's handshakes choose a certificate from. A client whose name
// has none, or that sends none, is refused with unrecognized_name.
struct SiteTable { table: tls::Table }

fn http::tls_hello(c: plod::SiteTable&, conn: tls::Conn) -> bool { tls::choose(c.table, conn) }

// The protocols a certificate's context offers, h2 before HTTP/1.1. A QUIC
// client offers h3 alone.
let SITE_PROTOCOLS = "h2\nhttp/1.1\nh3";

// How often the certificate and key files are read, and how long a stop waits
// for the thread that keeps the certificates.
let PAIR_CHECK_MS = 10000;
let CERTIFICATES_STOP_MS = 5000;

// Tells browsers that HTTP/3 answers on the public port 443, for a day (RFC
// 7838).
let ALT_SVC = "Alt-Svc: h3=\":443\"; ma=86400\r\n";

// The serve forms.

// serve for a worker of run_site: HTTPS for the site's names, or plain HTTP as
// serve(cfg, app, fresh) without names. It makes and frees the worker's TLS.
fn serve<A, S, H>(cfg: http::Config, app: A&, fresh: S, site: Serving) -> http::Error {
    guard site.names.len > 0 else { return serve(cfg, app, fresh) { cx => H(cx) }; }
    return serve_site(cfg, fresh, site) { ev, st, out =>
        let mark = on_event(ev, st, app, out) { cx => H(cx) };
        if (st.ex.mode & (LATER | ASKED)) != 0 {
            if (st.ex.mode & LATER) != 0 { on_later(ev, st, app, out, mark) { cx => H(cx) }; } else { settle_reply(st.ex, out, mark); }
        }
    };
}

// The same for a program whose routes wait and whose workers get mail, as
// serve(cfg, app, fresh, handle, resume, mail).
fn serve<A, S, H, R, M>(cfg: http::Config, app: A&, fresh: S, site: Serving) -> http::Error {
    guard site.names.len > 0 else { return serve(cfg, app, fresh, H, R, M); }
    return serve_site(cfg, fresh, site) { ev, st, out =>
        if ev.kind == http::WORKER {
            M(app, ev.tag, ev.data);
        } else {
            let mark = on_event(ev, st, app, out) { cx =>
                if resumed(cx) { later_turn(cx, R); } else { H(cx); }
            };
            if (st.ex.mode & (LATER | ASKED)) != 0 {
                if (st.ex.mode & LATER) != 0 {
                    on_later(ev, st, app, out, mark) { cx =>
                        if resumed(cx) { later_turn(cx, R); } else { H(cx); }
                    };
                } else {
                    settle_reply(st.ex, out, mark);
                }
            }
        }
    };
}

// The same with ENDED(app, state, e) for each request that has ended, as
// serve(cfg, app, fresh, handle, resume, mail, ended). A request answered 421
// here never reached the program, and isn't among them.
fn serve<A, S, H, R, M, ENDED>(cfg: http::Config, app: A&, fresh: S, site: Serving) -> http::Error {
    guard site.names.len > 0 else { return serve(cfg, app, fresh, H, R, M, ENDED); }
    return serve_site(cfg, fresh, site) { ev, st, out => noted_turn(ev, st, app, out, H, R, M, ENDED); };
}

// TURN with each event of a loop that serves site over TLS, but for a request
// for a host that isn't one of its names, which gets 421 (RFC 9110 §15.5.20):
// a wildcard certificate lets a browser use a connection for other names too
// (RFC 9113 §9.1.1). The answers over TCP carry Alt-Svc where the loop serves
// HTTP/3.
fn serve_site<S, TURN>(cfg: http::Config, fresh: S, site: Serving) -> http::Error {
    var server = http::tls_server(site.base, SiteTable { table: site.table });
    defer http::release(server);
    var h3 = http::h3_server(Slot<S> { state: fresh });
    return http::serve(cfg, Slot<S> { state: fresh }, server, h3) { ev, st, out =>
        var fields: u8[>..] = [];
        var o = out;
        // Only a QUIC stream has no socket.
        if cfg.h3 && out.fd >= 0 {
            fields.append(out.common);
            fields.append(ALT_SVC);
            o.common = fields;
        }
        if ev.kind == http::REQUEST && site_name(site.names, http::authority(ev.req)).len == 0 {
            write_error(o, st.state, 421, "misdirected_request", "", -1, "");
        } else {
            TURN(ev, st, o);
        }
    };
}

// The one of names, a line each, that authority names, a Host's value or an
// :authority, or "": without its port, one final dot, and case.
fn site_name(names: const u8[:], authority: const u8[:]) -> const u8[:] {
    var host = authority;
    let colon = position(host, ':');
    if colon >= 0 {
        // An IPv6 address fails here: its colons aren't followed by digits
        // alone.
        for c in host[colon + 1..] { guard ascii::is_digit(c) else { return ""; } }
        host = host[..colon];
    }
    if host.len > 0 && host[host.len - 1] == '.' { host = host[..host.len - 1]; }
    guard host.len > 0 else { return ""; }
    each_split(names, '\n') { if http::eq_fold(host, it) { return it; } };
    return "";
}

// Running a site.

// Serves site until a stop, with http::run's workers, each thread_fn W(cfg,
// serving), or with app, W(cfg, app, serving), which calls serve with them.
// Returns why the site can't be served, a line for each problem, or "" after a
// stop. Workers that all return end it too, and then every loop in the
// process is stopped (http::stop).
fn run_site<W>(cfg: http::Config, site: const Site&) -> u8[>..] {
    return with_site(cfg, site) { c, s => http::run(c, s, W); };
}

fn run_site<W>(cfg: http::Config, site: const Site&, app) -> u8[>..] {
    return with_site(cfg, site) { c, s => http::run(c, app, s, W); };
}

// The problems with site's names, files, and settings, a line each, or "", as
// run_site finds them, for a program's --check. It opens no socket, asks no
// CA, and writes nothing, so whether the ports are free and the data directory
// can be written shows only in run_site.
fn check_site(site: const Site&) -> u8[>..] {
    var names: u8[>..] = [];
    return site_problems(site, names);
}

// run_site, whose RUN(cfg, serving) runs the workers.
fn with_site<RUN>(cfg: http::Config, site: const Site&) -> u8[>..] {
    var names: u8[>..] = [];
    var why = site_problems(site, names);
    if names.len > 0 || site.names.len > 0 { config_problems(cfg, why); }
    guard why.len == 0 else { return why; }
    guard http::stops() == 0 else { return []; }
    if names.len == 0 {
        let e = http::open_listeners(cfg);
        guard e.code == 0 else { return bind_problem(e); }
        RUN(cfg, Serving { .. });
        http::close_listeners();
        return [];
    }

    var secure = cfg;
    secure.port = site.https_port;
    secure.tls = true;
    secure.h3 = true;
    var plain = port_80(cfg, site.http_port);
    let e = open_site(secure, plain);
    guard e.code == 0 else { return bind_problem(e); }
    var base = tls::Context { .. };
    var table = tls::Table { .. };
    var started = false;
    defer {
        if !started {
            http::close_listeners();
            tls::free(table);
            tls::free(base);
        }
    }
    let placeholder, no_base = acme::placeholder();
    base = placeholder;
    guard no_base.len == 0 else { return copy(no_base); }
    table = tls::table();
    guard tls::ok(table) else { return str("no table for the certificates: ", tls::error_text()); }

    let paired = site.cert.len > 0;
    var service = acme::Service { .. };
    var pair: u8[>..] = [];
    var serving = Serving { base: base, table: table, .. };
    serving.names.append(names);
    log_names(names);
    if paired {
        let ctx, bad = read_pair(site.cert, site.key, names, pair);
        guard bad.len == 0 else { return copy(bad); }
        let unset = publish_pair(table, names, ctx);
        guard unset.len == 0 else { return unset; }
    } else {
        let dir = str(data_dir(site), "/acme");
        write_line(str("plod: certificates and the account key are kept in ", dir));
        var ca: u8[>..] = [];
        guard site.ca.len == 0 || read_file(site.ca, ca) else { return str("can't read the CA's certificate, ", site.ca); }
        var list: (const u8[:])[>..] = [];
        each_split(names, '\n') { if it.len > 0 { list.push(it); } };
        let ordering, bad = acme::serve(acme::Plan { directory: site.directory, cache: dir, ca: ca,
                                                     protocols: split(SITE_PROTOCOLS, '\n') }, list, table);
        guard bad.len == 0 else { return copy(bad); }
        service = ordering;
    }
    started = true;
    let redirects = thread_spawn(redirector, plain, serving, service);
    if paired { thread_spawn(keep_pair, serving, str(site.cert), str(site.key), copy(pair)); }
    RUN(secure, serving);

    // The workers have ended, by a stop or by themselves: port 80 ends too,
    // within its grace_ms, and then nothing answers a challenge.
    http::stop();
    thread_wait(redirects);
    http::close_listeners();
    // A thread still busy, as in a lookup, keeps what it uses to the process's
    // end.
    if stop_certificates(service, paired) {
        tls::free(table);
        tls::free(base);
    }
    return [];
}

fn stop_certificates(service: acme::Service, paired: bool) -> bool {
    guard paired else { return acme::stop(service, CERTIFICATES_STOP_MS); }
    qput(PairStop { now: true });
    let ended, came = qget<PairEnded>(CERTIFICATES_STOP_MS);
    return came;
}

// Opens the listeners of both loops, in main, so that a port that can't be had
// comes back from run_site. An empty address is IPv6's and IPv4's, or IPv4's
// alone where IPv6 is off. goose-http has no UDP on Windows, and no HTTP/3.
fn open_site(secure: http::Config&, plain: http::Config&) -> http::Error {
    let any = secure.address.len == 0;
    if any { secure.address = "::"; }
    var e = http::open_listeners(secure);
    if any && (e.code == http::EAFNOSUPPORT || e.code == EADDRNOTAVAIL) {
        secure.address = "0.0.0.0";
        e = http::open_listeners(secure);
    }
    if e.call == "udp" && e.code == http::ENOSYS {
        secure.h3 = false;
        e = http::open_listeners(secure);
    }
    guard e.code == 0 else { return e; }
    plain.address = secure.address;
    let r = http::open_listeners(plain);
    if r.code != 0 { http::close_listeners(); }
    return r;
}

// "Cannot assign requested address", which goose-http gives by Linux's number
// everywhere.
let EADDRNOTAVAIL = 99;

fn bind_problem(e: http::Error) -> u8[>..] {
    var text: u8[128] = [0; 128];
    let n = http::net_strerror(e.code, text);
    guard e.port != 0 else { return str(e.call, ": ", text[..n]); }
    return str("can't bind ", if e.call == "udp" { "UDP port " } else { "port " }, e.port, ": ", text[..n]);
}

fn log_names(names: const u8[:]) {
    var line: u8[>..] = [];
    each_split(names, '\n') { if it.len > 0 { format(line, if line.len > 0 { ", " } else { "" }, it); } };
    write_line(str("plod: serving HTTPS for ", line));
}

// Port 80.

// Port 80's loop: one worker with limits of its own, whose requests are small
// and answered at once, so that a flood there can't take the program's memory.
// Each connection makes one request.
fn port_80(cfg: http::Config, port: i32) -> http::Config {
    return http::Config { ipv6_only: cfg.ipv6_only, port: port, workers: 1, max_conns: 1024,
                          // Any request is redirected, its body unread.
                          max_body: 1 << 62, max_drain: 0, max_requests: 1, request_ms: 5000, body_ms: 5000, write_ms: 5000,
                          idle_ms:  5000, linger_ms: 1000, server: cfg.server, grace_ms: 1000,
                          ring_entries: 64, ring_buffers: 16, memory_budget: -1, .. };
}

thread_fn redirector(cfg: http::Config, site: Serving, service: acme::Service) {
    let e = http::serve(cfg, false) { ev, st, out =>
        if ev.kind == http::REQUEST && !acme::answer(service, ev.req, out) { to_https(site.names, ev.req, out); }
    };
    http::exit_on_error(e);
}

// Sends req to HTTPS with 308, which keeps its method: to the name it asks for
// as the site has it, never as the client wrote it, with its path and query.
// An unknown token's challenge gets 404, and another host 421.
fn to_https(names: const u8[:], req: const http::Request&, out: http::Reply) {
    if starts_with(http::path_of(req.target), acme::CHALLENGE_PATH) {
        http::respond(out, 404, "", "");
        return;
    }
    let name = site_name(names, http::authority(req));
    guard name.len > 0 else {
        http::respond(out, 421, "", "");
        return;
    }
    http::start(out, 308);
    http::field(out, "Location", str("https://", name, path_and_query(req.target)));
    http::finish(out, http::NO_TYPE, "");
}

// The path and query of target, which starts with '/', or is absolute-form, or
// "*" (RFC 9112 §3.2).
fn path_and_query(target: const u8[:]) -> u8[>..] {
    if starts_with(target, "/") { return str(target); }
    let scheme = find(target, "://");
    guard scheme >= 0 else { return str("/"); }
    var rest = target[scheme + 3..];
    while rest.len > 0 && rest[0] != '/' && rest[0] != '?' { rest = rest[1..]; }
    return str(if starts_with(rest, "/") { "" } else { "/" }, rest);
}

// The certificate and key files.

// What stops keep_pair, and what it answers once it has ended.
struct PairStop { now: bool }
struct PairEnded { now: bool }

// The thread that keeps the program's own certificate: check_pair every
// PAIR_CHECK_MS, from pair, the bytes in use.
thread_fn keep_pair(site: Serving, cert: u8[], key: u8[], pair: u8[]) {
    var used: u8[>..] = [];
    used.append(pair);
    var seen: u8[>..] = [];
    var told: u8[>..] = [];
    loop {
        let stop, stopped = qget<PairStop>(PAIR_CHECK_MS);
        if stopped { break; }
        check_pair(site, cert, key, used, seen, told);
    }
    qput(PairEnded { now: true });
}

// Reads the files again, and publishes them for each name once their bytes
// differ from used's, those in use. Files that can't be used leave the ones in
// use, and are logged, once, when two checks in a row find the same problem:
// the two may be replaced one after the other. seen is the last check's
// problem, and told the one logged.
fn check_pair(site: const Serving&, cert: const u8[:], key: const u8[:], used: u8[>..]&, seen: u8[>..]&,
              told: u8[>..]&) {
    var now: u8[>..] = [];
    let ctx, bad = read_pair(cert, key, site.names, now, used);
    let why = if tls::ok(ctx) { publish_pair(site.table, site.names, ctx) } else { copy(bad) };
    // Some of the names may have ctx now: the next check sets them all, whatever
    // the files are by then.
    if tls::ok(ctx) && why.len > 0 { used.clear(); }
    if why.len == 0 {
        told.clear();
        if tls::ok(ctx) {
            used.clear();
            used.append(now);
            write_line("plod: the new certificate is in use");
        }
    } else if why == seen && why != told {
        each_split(why, '\n') { write_line(str("plod: the certificate files can't be used: ", it)); };
        told.clear();
        told.append(why);
    }
    seen.clear();
    seen.append(why);
}

// The context of the certificate and key in files, and its problems, a line
// each, or "" for one that serves every one of names, with a key that other
// users can't read. pair gets the files' bytes, and where they are used's
// there's no context, and no problem but the key's mode.
fn read_pair(cert: const u8[:], key: const u8[:], names: const u8[:], pair: u8[>..]&,
             used: const u8[:] = "") -> tls::Context, u8[>..] {
    let none = tls::Context { .. };
    guard read_file(cert, pair) else { return none, str("can't read the certificate file ", cert); }
    let chain = pair.len;
    guard read_file(key, pair) else { return none, str("can't read the key file ", key); }
    var why: u8[>..] = [];
    let mode = file_mode_c(key);
    if mode >= 0 && mode & 4 != 0 { problem(why, str("other users can read the key file ", key, " (chmod o-r)")); }
    guard used.len == 0 || pair[..] != used else { return none, why; }
    let ctx, loads = tls::server(pair[..chain], pair[chain..], split(SITE_PROTOCOLS, '\n'));
    guard loads else {
        return none, str("the certificate file ", cert, " and the key file ", key, " don't load: ", tls::error_text());
    }
    each_split(names, '\n') {
        if it.len > 0 && !tls::covers(ctx, it) { problem(why, str("the certificate file ", cert, " doesn't cover ", it)); }
    };
    guard why.len == 0 else {
        tls::free(ctx);
        return none, why;
    }
    return ctx, [];
}

// Sets ctx as every name's certificate, and frees this reference to it. The
// names it isn't set for, a line each, or "".
fn publish_pair(table: tls::Table, names: const u8[:], ctx: tls::Context) -> u8[>..] {
    var why: u8[>..] = [];
    each_split(names, '\n') {
        if it.len > 0 && !tls::set_certificate(table, it, ctx) {
            problem(why, str("the certificate can't be set for ", it, ": ", tls::error_text()));
        }
    };
    if why.len == 0 && tls::not_after(ctx) < time() as i64 { write_line("plod: the certificate file's certificate has expired"); }
    tls::free(ctx);
    return why;
}

// Checks.

// A path's permission bits, or -1 where there are none, as on Windows:
// goose-acme's, which its shim has for the files it keeps.
extern fn file_mode_c(path: const u8[:]) -> i64 = "ga_mode";

// Adds a problem's line to why.
fn problem(why: u8[>..]&, text: const u8[:]) { format(why, if why.len > 0 { "\n" } else { "" }, text); }

// Every problem with site that shows without a socket, a CA, or a new file,
// and its names, a line each: in lower case, without a final dot, and once.
fn site_problems(site: const Site&, names: u8[>..]&) -> u8[>..] {
    var why: u8[>..] = [];
    let paired = site.cert.len > 0 && site.key.len > 0;
    if site.cert.len > 0 && !paired { problem(why, "a certificate file needs a key file"); }
    if site.key.len > 0 && !paired { problem(why, "a key file needs a certificate file"); }
    guard site.names.len > 0 else {
        if site.cert.len > 0 || site.key.len > 0 { problem(why, "a certificate or key file needs the site's names"); }
        return why;
    }
    for given in site.names {
        var name: u8[>..] = [];
        name.append(given);
        to_lower(name);
        if name.len > 0 && name[name.len - 1] == '.' { name.pop(); }
        let bad = name_problem(name, site.cert.len == 0 && site.key.len == 0 && site.directory == acme::LETS_ENCRYPT);
        if bad.len > 0 {
            problem(why, str("the name '", acme::printable(given), "' ", bad));
        } else if site_name(names, name).len == 0 {
            format(names, name, "\n");
        }
    }
    if names.len > SITE_NAMES {
        problem(why, str("the names take ", names.len, " bytes together, a line each, of at most ", SITE_NAMES));
    }
    if site.https_port < 1 || site.https_port > 65535 { problem(why, str("https_port ", site.https_port, " isn't a port from 1 to 65535")); }
    if site.http_port < 1 || site.http_port > 65535 { problem(why, str("http_port ", site.http_port, " isn't a port from 1 to 65535")); }
    if site.https_port == site.http_port { problem(why, "https_port and http_port are the same port"); }
    if paired {
        var pair: u8[>..] = [];
        let ctx, bad = read_pair(site.cert, site.key, names, pair);
        if bad.len > 0 { problem(why, bad); } else { tls::free(ctx); }
    } else if site.cert.len == 0 && site.key.len == 0 {
        if data_dir(site).len == 0 {
            problem(why, "no directory to keep the certificates in: set the site's data, or XDG_DATA_HOME or HOME");
        }
        let u, parsed = http::parse_url(site.directory);
        if !parsed || !u.secure { problem(why, str("the CA's directory isn't an https URL: ", acme::printable(site.directory))); }
        if site.ca.len > 0 {
            var pem: u8[>..] = [];
            if !read_file(site.ca, pem) {
                problem(why, str("can't read the CA's certificate file ", site.ca));
            } else {
                let trusting, ok = tls::client_trusting(pem, ["http/1.1"]);
                if ok { tls::free(trusting); } else {
                    problem(why, str("the CA's certificate file ", site.ca, " doesn't load: ", tls::error_text()));
                }
            }
        }
    }
    return why;
}

// What Config can't have beside names: run_site sets port 443's listener.
fn config_problems(cfg: const http::Config&, why: u8[>..]&) {
    if cfg.tls { problem(why, "a site with names sets Config.tls itself"); }
    if cfg.h3 { problem(why, "a site with names sets Config.h3 itself"); }
    if cfg.h2c { problem(why, "a site with names can't have Config.h2c"); }
    if cfg.listeners.len > 0 { problem(why, "a site with names can't have Config.listeners"); }
    if starts_with(cfg.address, "unix:") { problem(why, "a site with names can't listen on a Unix socket"); }
}

// What's wrong with name, after "the name 'x' ", or "". public says that a
// public CA is to issue for it.
fn name_problem(name: const u8[:], public: bool) -> const u8[:] {
    let ip, is_ip = http::address(name);
    if is_ip { return "is an IP address, which a TLS client never sends as a name"; }
    if starts_with(name, "*.") { return "is a wildcard: give each host's name"; }
    guard acme::is_host_name(name) else { return "isn't a DNS name"; }
    guard public else { return ""; }
    if position(name, '.') < 0 { return "is a single label, which no public CA issues for"; }
    for end in [".local", ".internal", ".home.arpa", ".test"] {
        if ends_with(name, end) || name == end[1..] { return "is private, and no public CA issues for it"; }
    }
    return "";
}

// site's data directory, or "" where it has none and the environment gives
// none. The XDG specification has a relative XDG_DATA_HOME ignored.
fn data_dir(site: const Site&) -> u8[>..] {
    if site.data.len > 0 { return str(site.data); }
    var dir: u8[>..] = [];
    if env("XDG_DATA_HOME", dir) && starts_with(dir, "/") { return str(dir, "/plod"); }
    dir.clear();
    if env("HOME", dir) && dir.len > 0 { return str(dir, "/.local/share/plod"); }
    return [];
}
