// error: job_must_not_return_out_of_lane
// A lane's block can't return out of plod::lane, which would end its thread.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";

enum Writes { Create { project: i64 } }

enum Use { None, Write }

thread_fn writer(box: http::Box, jobs: plod::Jobs<Writes>) {
    plod::lane(box, jobs) { u, a =>
        let project = match u { Create c => c.project };
        if project == 0 { return; }
        a.reply(200, "text/plain", "made");
    };
}

fn main() {
    let lane = plod::lane_open<Writes>(http::LaneConfig { .. }, Use.Write, writer);
    plod::lane_stop(lane);
}
