// The entries' rules, called as plain functions. The clock is a parameter,
// so each case is the same on every run.
import std;
import http from "github.com/kaitk/goose-http@36b8e099ea820bcd9f24f4d892967c63edca805f";
import plod from "../../../../../";
import app from "../../";

let NOW: i64 = 1767268800;

fn main() {
    fn tried(started: i64, stopped: i64) -> entries::Error {
        let input = entries::CreateInput { project: 1, user: 1, started: started, stopped: stopped };
        let e, err = entries::new_entry(input, 1, NOW);
        return err;
    }
    let members = [entries::Member { project: 1, user: 1 }];
    print("a member: ", entries::may_record(members, 1, 1));
    print("a member of another project: ", entries::may_record(members, 2, 1));
    print("an hour, ended: ", tried(NOW - 7200, NOW - 3600));
    print("ending at now: ", tried(NOW - 3600, NOW));
    print("ending before it starts: ", tried(NOW - 3600, NOW - 7200));
    print("ending in the future: ", tried(NOW - 3600, NOW + 1));
}
