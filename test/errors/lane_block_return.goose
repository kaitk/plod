// error: job_must_not_return_out_of_lane
// A lane's block can't return out of plod::lane, which would end its thread.
import std;
import http from "github.com/kaitk/goose-http@3bf5c0cd92f0201bc9d2088ae4c16ce6562865fb";
import plod from "../../";

enum Writes { Create { project: i64 } }

thread_fn writer(box: http::Box, jobs: plod::Jobs<Writes>) {
    plod::lane(box, jobs) { u, a =>
        let project = match u { Create c => c.project };
        if project == 0 { return; }
        a.reply(200, "text/plain", "made");
    };
}

fn main() {
    let lane = plod::lane_open<Writes>(http::LaneConfig { .. }, writer);
    plod::lane_stop(lane);
}
