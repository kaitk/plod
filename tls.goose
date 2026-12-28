// plod::serve and plod::serve_epoll with HTTPS on the listeners that ask for
// it, with goose-http's http.tls. Only a program that imports this module
// needs goose-tls, which its root file declares at the reference goose-http's
// tls.goose names:
//
//   import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
//   import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
//   import plod from "github.com/kaitk/plod@<tag>";
//   import plod.tls;
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import http.tls;

// serve, whose listeners with tls (http::Listener.tls, or Config.tls for
// Config.port's) serve TLS with server, the worker's http::TlsServer, or
// http::TlsServerOf<C> with a chooser (http::tls_server(ctx, chooser)), which
// http::release frees once serve has returned: h2 where the context lists
// "h2" and the client chose it, HTTP/1.1 otherwise.
// Its block repeats serve's, as serve_epoll's does.
//
//   var server = http::tls_server(ctx);
//   plod::serve(cfg, app, St { .. }, server) { cx => handle(cx) };
//   http::release(server);
fn serve<A, S, C, H>(cfg: http::Config, app: A&, fresh: S, server: http::TlsServerOf<C>&) -> http::Error {
    return http::serve(cfg, Slot<S> { state: fresh }, server) { ev, st, out =>
        let mark = on_event(ev, st, app, out) { cx => H(cx) };
        if (st.ex.mode & (LATER | ASKED)) != 0 {
            if (st.ex.mode & LATER) != 0 { on_later(ev, st, app, out, mark) { cx => H(cx) }; } else { settle_reply(st.ex, out, mark); }
        }
    };
}

// serve with TLS on goose-http's epoll loop.
fn serve_epoll<A, S, C, H>(cfg: http::Config, app: A&, fresh: S, server: http::TlsServerOf<C>&) -> http::Error {
    return http::serve_epoll(cfg, Slot<S> { state: fresh }, server) { ev, st, out =>
        let mark = on_event(ev, st, app, out) { cx => H(cx) };
        if (st.ex.mode & (LATER | ASKED)) != 0 {
            if (st.ex.mode & LATER) != 0 { on_later(ev, st, app, out, mark) { cx => H(cx) }; } else { settle_reply(st.ex, out, mark); }
        }
    };
}

// serve with TLS, for a program whose routes wait, with R(cx.state.use, cx)
// for their later calls, and whose workers get mail of their own, with
// M(app, tag, data), as the core's serve with handle, resume, and mail.
//
//   plod::serve(cfg, app, St { .. }, server, handle, resume, mail);
fn serve<A, S, C, H, R, M>(cfg: http::Config, app: A&, fresh: S, server: http::TlsServerOf<C>&) -> http::Error {
    return http::serve(cfg, Slot<S> { state: fresh }, server) { ev, st, out =>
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

fn serve_epoll<A, S, C, H, R, M>(cfg: http::Config, app: A&, fresh: S, server: http::TlsServerOf<C>&) -> http::Error {
    return http::serve_epoll(cfg, Slot<S> { state: fresh }, server) { ev, st, out =>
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

// The forms above with ENDED(app, state, e) for each request that has ended,
// as the core's serve with ended (ended.goose).
//
//   plod::serve(cfg, app, St { .. }, server, handle, resume, mail, ended);
fn serve<A, S, C, H, R, M, ENDED>(cfg: http::Config, app: A&, fresh: S,
                                  server: http::TlsServerOf<C>&) -> http::Error {
    return http::serve(cfg, Slot<S> { state: fresh }, server) { ev, st, out =>
        noted_turn(ev, st, app, out, H, R, M, ENDED);
    };
}

fn serve_epoll<A, S, C, H, R, M, ENDED>(cfg: http::Config, app: A&, fresh: S,
                                        server: http::TlsServerOf<C>&) -> http::Error {
    return http::serve_epoll(cfg, Slot<S> { state: fresh }, server) { ev, st, out =>
        noted_turn(ev, st, app, out, H, R, M, ENDED);
    };
}
