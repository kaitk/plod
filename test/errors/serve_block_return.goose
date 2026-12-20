// error: handler_must_not_return_out_of_serve
// A block can't return out of plod::serve: it would end the worker and leave
// its clients waiting. goose-http's loop refuses it.
import std;
import http from "github.com/kaitk/goose-http@2097c33634a37b4d9d757a7fad794384864c6b9d";
import plod from "../../";

struct App { open: bool }

thread_fn worker(cfg: http::Config) {
    var app = App { open: false };
    plod::serve(cfg, app) { cx =>
        if !cx.app.open {
            cx.out.respond(503, "text/plain", "closed");
            return;
        }
        cx.out.respond(200, "text/plain", "open");
    };
}

fn main() { http::run(http::Config { .. }, worker); }
