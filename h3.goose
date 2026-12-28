// plod::serve and plod::serve_epoll with HTTP/3 too, on the listeners with h3
// (http::Listener.h3), with goose-http's http.h3 beside http.tls. HTTP/3 needs
// TLS on the same listener, and costs more per request than h2, so it's served
// only where a program imports this module and a listener asks:
//
//   import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
//   import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
//   import plod from "github.com/kaitk/plod@<tag>";
//   import plod.h3;
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@4962ed28dc69e577d7ad84497bbc8a8a0917195b";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import http.tls;
import http.h3;

// A worker's HTTP/3 server for serve with state that starts as fresh.
// Its connections are the TlsServer's beside it, whose context, or the one its
// chooser moves a connection to, must list "h3".
fn h3_server<S>(fresh: S) -> http::H3ServerOf<Slot<S>> {
    return http::h3_server(Slot<S> { state: fresh });
}

// serve, with TLS as plod.tls's serve gives it, and HTTP/3 with h3 on the
// listeners with h3. Its block repeats serve's.
//
//   var server = http::tls_server(ctx);
//   var h3 = plod::h3_server(St { .. });
//   plod::serve(cfg, app, St { .. }, server, h3) { cx => handle(cx) };
//   http::release(server);
fn serve<A, S, C, H>(cfg: http::Config, app: A&, fresh: S, server: http::TlsServerOf<C>&,
                     h3: http::H3ServerOf<Slot<S>>&) -> http::Error {
    return http::serve(cfg, Slot<S> { state: fresh }, server, h3) { ev, st, out =>
        let mark = on_event(ev, st, app, out) { cx => H(cx) };
        if (st.ex.mode & (LATER | ASKED)) != 0 {
            if (st.ex.mode & LATER) != 0 { on_later(ev, st, app, out, mark) { cx => H(cx) }; } else { settle_reply(st.ex, out, mark); }
        }
    };
}

// serve with TLS and HTTP/3, for a program whose routes wait, with
// R(cx.state.use, cx) for their later calls, and whose workers get mail of
// their own, with M(app, tag, data), as the core's serve with handle,
// resume, and mail.
//
//   plod::serve(cfg, app, St { .. }, server, h3, handle, resume, mail);
fn serve<A, S, C, H, R, M>(cfg: http::Config, app: A&, fresh: S, server: http::TlsServerOf<C>&,
                           h3: http::H3ServerOf<Slot<S>>&) -> http::Error {
    return http::serve(cfg, Slot<S> { state: fresh }, server, h3) { ev, st, out =>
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

fn serve_epoll<A, S, C, H, R, M>(cfg: http::Config, app: A&, fresh: S, server: http::TlsServerOf<C>&,
                                 h3: http::H3ServerOf<Slot<S>>&) -> http::Error {
    return http::serve_epoll(cfg, Slot<S> { state: fresh }, server, h3) { ev, st, out =>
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

// serve with TLS and HTTP/3 on goose-http's epoll loop.
fn serve_epoll<A, S, C, H>(cfg: http::Config, app: A&, fresh: S, server: http::TlsServerOf<C>&,
                           h3: http::H3ServerOf<Slot<S>>&) -> http::Error {
    return http::serve_epoll(cfg, Slot<S> { state: fresh }, server, h3) { ev, st, out =>
        let mark = on_event(ev, st, app, out) { cx => H(cx) };
        if (st.ex.mode & (LATER | ASKED)) != 0 {
            if (st.ex.mode & LATER) != 0 { on_later(ev, st, app, out, mark) { cx => H(cx) }; } else { settle_reply(st.ex, out, mark); }
        }
    };
}

// The forms above with ENDED(app, state, e) for each request that has ended,
// as the core's serve with ended (ended.goose).
//
//   plod::serve(cfg, app, St { .. }, server, h3, handle, resume, mail, ended);
fn serve<A, S, C, H, R, M, ENDED>(cfg: http::Config, app: A&, fresh: S, server: http::TlsServerOf<C>&,
                                  h3: http::H3ServerOf<Slot<S>>&) -> http::Error {
    return http::serve(cfg, Slot<S> { state: fresh }, server, h3) { ev, st, out =>
        noted_turn(ev, st, app, out, H, R, M, ENDED);
    };
}

fn serve_epoll<A, S, C, H, R, M, ENDED>(cfg: http::Config, app: A&, fresh: S, server: http::TlsServerOf<C>&,
                                        h3: http::H3ServerOf<Slot<S>>&) -> http::Error {
    return http::serve_epoll(cfg, Slot<S> { state: fresh }, server, h3) { ev, st, out =>
        noted_turn(ev, st, app, out, H, R, M, ENDED);
    };
}
