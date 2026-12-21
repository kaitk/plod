// The entries' route, whole: the request, the job it sends, which the test
// runs in place of the writer's thread, the entries after it, and the answer.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../../../../";
import plod.response;
import app from "../../";
import expect from "../";

let HOUR = "project=1&started=1767250800&stopped=1767254400";

fn main() {
    // The writer lane without its thread: one box of two slots.
    let box, e = http::mail_open(2, 256);
    http::exit_on_error(e);
    var projects: projects::Project[>..] = [];
    var a = App { projects: projects, writer: plod::lane_of<Writes>(box, Use.Write) };
    // What the writer's thread owns, here the test's own.
    var all: entries::Entry[>..] = [];
    let members = [entries::Member { project: 1, user: 1 }];
    var w = Writer { entries: all, members: members };

    // Posts form as the user token signs in, and prints the answer and how
    // many entries there are after it.
    fn create(what: const u8[:], token: const u8[:], form: const u8[:]) {
        let out = plod::serve_one(expect::post("/entries", form, token), a, St { .. }, handle, resume) { p =>
            a.writer.play_sent(p) { u, a => run(u, w, a); };
        };
        print(what, ": ", plod::response(out).shown(), ", entries: ", w.entries.len);
    }

    // The same request from each kind of user.
    create("signed out", "", HOUR);
    create("unknown token", "eve", HOUR);
    create("not a member", "grace", HOUR);
    create("a member", "ada", HOUR);

    // One the route refuses before it asks, and one the writer's rule does.
    create("no project", "ada", "started=1767250800&stopped=1767254400");
    create("in the future", "ada", "project=1&started=1767250800&stopped=4102444800");

    // A wait that the writer doesn't answer in time. Its job stays in the box.
    fn create_late() -> u8[>..] {
        let late = plod::Wake { timeout: true };
        return plod::serve_one(expect::post("/entries", HOUR, "ada"), a, St { .. }, [late], handle, resume);
    }
    print("no reply in time: ", plod::response(create_late()).shown());
    // A second such job fills the box's two slots.
    create_late();
    create("full box", "ada", HOUR);
}
