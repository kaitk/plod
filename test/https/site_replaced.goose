// The certificate and key files, replaced while the site serves. check_pair
// first, as its thread calls it: a pair that doesn't fit, or covers not every
// name, or whose key others can read, leaves the one in use, and is logged once, when two checks in a row
// find it. Then a running site, whose thread finds a new pair by itself while
// a connection made before goes on.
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

let NAMES = "one.example\ntwo.example\n";

thread_fn client(port: i32, first: u8[], second: u8[]) {
    let a, a_ok = tls::client_trusting(first, ["http/1.1"]);
    let b, b_ok = tls::client_trusting(second, ["http/1.1"]);
    assert(a_ok && b_ok);
    let get = "GET / HTTP/1.1\r\nHost: one.example\r\n\r\n";
    var open, why = secure(a, port, "one.example");
    assert(why.len == 0);
    var got: u8[>..] = [];
    send(open, get);
    assert(more(open, got));
    print("the first pair: ", short(got));
    move_pair("second");
    var tries = 0;
    loop {
        var t, refused = secure(b, port, "two.example");
        if refused.len == 0 {
            hangup(t);
            break;
        }
        tries++;
        assert(tries < 300);
        sleep_ms(100);
    }
    let t, old = secure(a, port, "two.example");
    print("the second pair is served, and the first isn't: ", old.len > 0);
    got.clear();
    send(open, get);
    assert(more(open, got));
    print("the connection made before: ", short(got));
    hangup(open);
    http::stop();
}

// Copies the pair name over the site's files.
fn move_pair(name: const u8[:]) {
    for end in [".crt", ".key"] {
        var text: u8[>..] = [];
        assert(read_file(str(name, end), text) && write_file(str("site", end), text));
    }
}

fn main() {
    let first = write_pair("first", ["one.example", "two.example"]);
    let second = write_pair("second", ["one.example", "two.example"]);
    write_pair("site", ["one.example"]);
    write_pair("narrow", ["one.example"]);
    var text: u8[>..] = [];

    var names = plod::Serving { table: tls::table(), .. };
    names.names.append(NAMES);
    var used: u8[>..] = [];
    var seen: u8[>..] = [];
    var told: u8[>..] = [];
    fn check(what: const u8[:]) {
        plod::check_pair(names, "site.crt", "site.key", used, seen, told);
        print(what, ": in use ", used.len > 0 && starts_with(used, first), ", problem ", seen.len > 0, ", logged ", told.len > 0);
    }
    move_pair("first");
    check("the first pair");
    check("again");
    assert(read_file("narrow.crt", text) && write_file("site.crt", text));
    check("another certificate");
    check("still");
    check("and still");
    move_pair("narrow");
    check("its key, for one name");
    check("still");
    move_pair("first");
    check("the first pair again");
    assert(write_file("site.crt", ""));
    check("an empty certificate, once");
    move_pair("first");
    check("the first pair again");
    // A new file, which the umask leaves readable to all.
    assert(delete_file("site.key"));
    move_pair("second");
    check("another pair, whose key others can read");
    check("still");
    assert(make_private_c("site.key", false));
    check("once they can't");
    move_pair("first");
    check("the first pair again");
    // The same bytes in a new file, which others can read again.
    assert(delete_file("site.key"));
    move_pair("first");
    check("its key open to others");
    check("still");
    assert(make_private_c("site.key", false));
    check("once it isn't");
    tls::free(names.table);

    let port = ports(2);
    var site = plod::Site { cert: "site.crt", key: "site.key", https_port: port, http_port: port + 1, .. };
    site.names.push("one.example");
    site.names.push("two.example");
    let lane = plod::lane_open<Job>(http::LaneConfig { .. }, doubler);
    let t = thread_spawn(client, port, copy(first), copy(second));
    let problem = plod::run_site(http::Config { address: "127.0.0.1", workers: 1, max_waiting: 64, mail_slots: 64, .. }, site,
                                 App { lane: lane }, worker);
    print("run_site: '", problem, "'");
    thread_wait(t);
    plod::lane_stop(lane);
}
