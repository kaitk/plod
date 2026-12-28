// A small HTTP/3 client for the tests, over a UDP socket of its own to
// 127.0.0.1: TLS 1.3's client side with X25519 and AES-128-GCM, one QUIC
// connection, and request streams whose frames a test can write itself. The
// keys and the packet protection are goose-tls's, on two of its server
// connections given a client's secrets. It never sends a packet again, since
// nothing is lost on the loopback, and checks no certificate, only the
// server's Finished.
//
// goose-http's own test client, test/h3client.goose there, whose requests name
// the host they ask.
namespace h3client;

import std;
import os;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import tls from "github.com/kaitk/goose-tls@05807d55ed493c47ff70e686040b8aac9680e09f";
import http.quic;
import http.qpack;
import http.tls;
import http.h3;

extern fn ks_set(id: i64, slot: i64, value: const u8[:]) -> bool = "tlsg_ks_set";

// ---- X25519 (RFC 7748), as TweetNaCl computes it ----

type Fe = i64[16];

fn fe_carry(o: Fe&) {
    for i in 16 {
        o[i] += 1 << 16;
        let c = o[i] >> 16;
        if i < 15 { o[i + 1] += c - 1; } else { o[0] += 38 * (c - 1); }
        o[i] -= c << 16;
    }
}

fn fe_swap(p: Fe&, q: Fe&, b: i64) {
    let c = ~(b - 1);
    for i in 16 {
        let t = c & (p[i] ^ q[i]);
        p[i] = p[i] ^ t;
        q[i] = q[i] ^ t;
    }
}

fn fe_mul(o: Fe&, a: const Fe&, b: const Fe&) {
    var t: i64[31] = [0; 31];
    for i in 16 { for j in 16 { t[i + j] += a[i] * b[j]; } }
    for i in 15 { t[i] += 38 * t[i + 16]; }
    for i in 16 { o[i] = t[i]; }
    fe_carry(o);
    fe_carry(o);
}

fn fe_add(o: Fe&, a: const Fe&, b: const Fe&) { for i in 16 { o[i] = a[i] + b[i]; } }
fn fe_sub(o: Fe&, a: const Fe&, b: const Fe&) { for i in 16 { o[i] = a[i] - b[i]; } }

fn x25519(scalar: const u8[:], point: const u8[:]) -> u8[32] {
    var z: u8[32] = [0; 32];
    for i in 32 { z[i] = scalar[i]; }
    z[31] = (z[31] & 127) | 64;
    z[0] = z[0] & 248;
    var x: Fe = [0; 16];
    for i in 16 { x[i] = point[2 * i] | (point[2 * i + 1] as i64) << 8; }
    x[15] = x[15] & 0x7fff;
    var k: Fe = [0; 16];
    k[0] = 0xdb41;
    k[1] = 1;
    var a: Fe = [0; 16];
    var b = x;
    var c: Fe = [0; 16];
    var d: Fe = [0; 16];
    var e: Fe = [0; 16];
    var f: Fe = [0; 16];
    a[0] = 1;
    d[0] = 1;
    for n in 255 {
        let i = 254 - n;
        let r = ((z[i >> 3] >> (i & 7)) & 1) as i64;
        fe_swap(a, b, r);
        fe_swap(c, d, r);
        fe_add(e, a, c);
        fe_sub(a, a, c);
        fe_add(c, b, d);
        fe_sub(b, b, d);
        fe_mul(d, e, e);
        fe_mul(f, a, a);
        fe_mul(a, c, a);
        fe_mul(c, b, e);
        fe_add(e, a, c);
        fe_sub(a, a, c);
        fe_mul(b, a, a);
        fe_sub(c, d, f);
        fe_mul(a, c, k);
        fe_add(a, a, d);
        fe_mul(c, c, a);
        fe_mul(a, d, f);
        fe_mul(d, b, x);
        fe_mul(b, e, e);
        fe_swap(a, b, r);
        fe_swap(c, d, r);
    }
    var inv = c;
    for n in 254 {
        let i = 253 - n;
        fe_mul(inv, inv, inv);
        if i != 2 && i != 4 { fe_mul(inv, inv, c); }
    }
    fe_mul(a, a, inv);
    // The canonical bytes.
    for i in 3 { fe_carry(a); }
    for i in 2 {
        var m: Fe = [0; 16];
        m[0] = a[0] - 0xffed;
        for j in 1..15 {
            m[j] = a[j] - 0xffff - ((m[j - 1] >> 16) & 1);
            m[j - 1] = m[j - 1] & 0xffff;
        }
        m[15] = a[15] - 0x7fff - ((m[14] >> 16) & 1);
        let borrow = (m[15] >> 16) & 1;
        m[14] = m[14] & 0xffff;
        fe_swap(a, m, 1 - borrow);
    }
    var out: u8[32] = [0; 32];
    for i in 16 {
        out[2 * i] = a[i] as! u8;
        out[2 * i + 1] = (a[i] >> 8) as! u8;
    }
    return out;
}

// ---- The connection ----

// A request stream: the bytes the server sent, in order, whether they ended,
// and the codes of its RESET_STREAM and STOP_SENDING, or -1.
struct Got { id: i64, bytes: u8[..8192] = [], fin: bool = false, reset: i64 = -1, stop: i64 = -1 }

// What the ClientHello says and how it goes. split sends it in two Initial
// packets, the second twice.
struct Hello {
    name:    u8[..64] = "localhost",
    alpn:    u8[..32] = "h3",
    split:   bool     = false,
    idle_ms: i64      = 30000,
    // What the server may send on each request stream.
    window: i64 = 1 << 20,
}

struct Client {
    fd:      i32,
    to:      http::UdpPeer,
    initial: tls::Conn,
    keys:    tls::Conn,
    dcid:    u8[..20] = [],
    scid:    u8[8],
    secret:  u8[32],
    next_pn: i64[3] = [0; 3],
    recv:    http::QRanges[3],
    // The handshake messages received at each level, not yet read.
    crypto:    u8[..8192][3],
    crypto_at: i64[3]     = [0; 3],
    offers:    u8[..512]  = [],
    cert:      u8[..2048] = [],
    alpn:      u8[..32]   = [],
    params:    u8[..256]  = [],
    shaken:    bool       = false,
    confirmed: bool       = false,
    tickets:   i64        = 0,
    // A CONNECTION_CLOSE: whether it came, an application's, and its code.
    closed:     bool = false,
    closed_app: bool = false,
    code:       i64  = 0,
    // The PINGs received; mute answers nothing, as a client that's gone, and
    // deaf acknowledges only PINGs.
    pings: i64  = 0,
    mute:  bool = false,
    // The connection's credit for what it sends.
    credit:  i64       = 0,
    streams: Got[..32] = [],
    sent:    i64[..32] = [],
}

var clients: i64 = 0;

// 127.0.0.1 and port as the system's sockaddr_in: macOS's begins with its
// length, and its family is a byte.
fn local(port: i32) -> http::UdpPeer {
    var p = http::UdpPeer { len: 16, addr: [0; 28] };
    if file_exists("/proc/version") { p.addr[0] = 2; } else { p.addr[0] = 16; p.addr[1] = 2; }
    p.addr[2] = (port / 256) as u8;
    p.addr[3] = (port % 256) as u8;
    p.addr[4] = 127;
    p.addr[7] = 1;
    return p;
}

let INITIAL_SALT = "\x38\x76\x2c\xf7\xf5\x59\x34\xb3\x4d\x17\x9a\xe6\xa4\xc8\x0c\xad\xcc\xbb\x7f\x0a";

fn put16(w: u8[>..]&, v: i64) {
    w.push((v >> 8) as! u8);
    w.push(v as! u8);
}

fn extension(w: u8[>..]&, kind: i64, body: const u8[:]) {
    put16(w, kind);
    put16(w, body.len);
    w.append(body);
}

// A client of the server on port, whose first flight is sent. ctx is any
// server context: its connections only hold the keys here.
fn open(ctx: tls::Context, port: i32, hello: Hello) -> Client {
    let a, ok = http::address("127.0.0.1");
    let fd = http::net_udp_open(a.ip, 0, 0);
    assert(ok && fd >= 0);
    clients++;
    var c = Client {
        fd:   fd, to: local(port), initial: tls::quic_accept(ctx, "12345678", ""), keys: tls::quic_accept(ctx, "12345678", ""),
        scid: [0x5c; 8], secret: [0; 32], recv: [http::QRanges { .. }; 3], crypto: [[]; 3], ..
    };
    for i in 8 { c.dcid.push((0xd0 + i) as! u8); }
    for i in 32 { c.secret[i] = (0x11 + 7 * i + clients) as! u8; }
    let seed = random_seed();
    for i in 8 { c.dcid[i] = (seed >> (8 * i as! u64)) as! u8; }
    let id = c.initial.id;
    assert(tls::g_hs_begin(id, 0x1301) && tls::g_hs_begin(c.keys.id, 0x1301));
    assert(ks_set(id, tls::S_PSK, INITIAL_SALT) && ks_set(id, tls::S_SHARED, c.dcid));
    assert(tls::g_extract(id, tls::S_HANDSHAKE, tls::S_PSK, tls::S_SHARED));
    assert(tls::g_expand(id, tls::S_CLIENT_HS, tls::S_HANDSHAKE, "client in", ""));
    assert(tls::g_expand(id, tls::S_SERVER_HS, tls::S_HANDSHAKE, "server in", ""));
    assert(tls::g_quic_keys(id, tls::QL_HANDSHAKE, tls::DIR_WRITE, tls::S_CLIENT_HS));
    assert(tls::g_quic_keys(id, tls::QL_HANDSHAKE, tls::DIR_READ, tls::S_SERVER_HS));

    var ext: u8[>..] = [];
    var b:   u8[>..] = [];
    if hello.name.len > 0 {
        put16(b, hello.name.len + 3);
        b.push(0);
        put16(b, hello.name.len);
        b.append(hello.name);
        extension(ext, 0, b);
    }
    extension(ext, 10, "\x00\x02\x00\x1d");
    extension(ext, 13, "\x00\x04\x04\x03\x08\x04");
    // The protocols, split at commas.
    b.clear();
    var list: u8[>..] = [];
    for p in split(hello.alpn, ',') {
        list.push(p.len as! u8);
        list.append(p);
    }
    put16(b, list.len);
    b.append(list);
    extension(ext, 16, b);
    extension(ext, 43, "\x02\x03\x04");
    extension(ext, 45, "\x01\x01");
    var nine: u8[32] = [0; 32];
    nine[0] = 9;
    let public = x25519(c.secret, nine);
    b.clear();
    put16(b, 36);
    put16(b, 0x1d);
    put16(b, 32);
    b.append(public);
    extension(ext, 51, b);
    b.clear();
    http::quic_param_bytes(b, http::QT_INITIAL_SCID, c.scid);
    http::quic_param_int(b, http::QT_MAX_IDLE_TIMEOUT, hello.idle_ms);
    http::quic_param_int(b, http::QT_INITIAL_MAX_DATA, 1 << 24);
    http::quic_param_int(b, http::QT_INITIAL_MAX_STREAM_DATA_BIDI_LOCAL, hello.window);
    http::quic_param_int(b, http::QT_INITIAL_MAX_STREAM_DATA_UNI, 1 << 20);
    http::quic_param_int(b, http::QT_INITIAL_MAX_STREAMS_UNI, 8);
    extension(ext, 57, b);
    var body: u8[>..] = [];
    put16(body, 0x0303);
    for i in 32 { body.push((0xa0 + i) as! u8); }
    body.append("\x00\x00\x02\x13\x01\x01\x00");
    put16(body, ext.len);
    body.append(ext);
    var msg: u8[>..] = [1, 0];
    put16(msg, body.len);
    msg.append(body);
    assert(tls::g_tr_update(c.keys.id, msg));

    let cut = if hello.split { msg.len / 2 } else { msg.len };
    var f: u8[>..] = [];
    http::quic_write_crypto_head(f, 0, cut);
    f.append(msg[..cut]);
    send(c, 0, f);
    if hello.split {
        f.clear();
        http::quic_write_crypto_head(f, cut, msg.len - cut);
        f.append(msg[cut..]);
        send(c, 0, f);
        send(c, 0, f);
    }
    return c;
}

fn close(c: Client&) {
    http::net_close(c.fd);
    tls::free(c.initial);
    tls::free(c.keys);
}

// Sends frames in one packet at space s, an Initial's datagram padded to
// 1,200 bytes.
fn send(c: Client&, s: i64, frames: const u8[:]) {
    var p: u8[>..] = [];
    let pn = c.next_pn[s];
    c.next_pn[s]++;
    var len_at = -1;
    if s < 2 {
        p.push(if s == 0 { 0xc3 } else { 0xe3 });
        p.append("\x00\x00\x00\x01");
        p.push(c.dcid.len as! u8);
        p.append(c.dcid);
        p.push(8);
        p.append(c.scid);
        if s == 0 { p.push(0); }
        len_at = p.len;
        p.append("\x40\x00");
    } else {
        p.push(0x43);
        p.append(c.dcid);
    }
    let pn_at = p.len;
    for i in 4 { p.push((pn >> (24 - 8 * i)) as! u8); }
    p.append(frames);
    while s == 0 && p.len < 1184 { p.push(0); }
    p.resize(p.len + 16, 0);
    if len_at >= 0 { http::qv_put2_at(p, len_at, p.len - pn_at); }
    let ok = if s == 0 { tls::quic_seal(c.initial, tls::QUIC_HANDSHAKE, p, pn_at + 4, 4, pn) }
             else { tls::quic_seal(c.keys, if s == 1 { tls::QUIC_HANDSHAKE } else { tls::QUIC_APP }, p, pn_at + 4, 4, pn) };
    assert(ok);
    assert(http::net_udp_send(c.fd, p, [p.len as i32], [c.to], false) == 1);
}

// Takes what has come within ms, and acknowledges it. Returns whether
// anything came.
fn take(c: Client&, ms: i32) -> bool {
    var buf:   u8[2048] = [0; 2048];
    var sizes: i32[1]   = [0];
    var from = [c.to];
    http::net_poll(c.fd, http::EPOLLIN, ms);
    var any = false;
    loop {
        let n = http::net_udp_recv(c.fd, buf, 2048, sizes, from);
        guard n == 1 else { break; }
        any = true;
        if !c.mute { datagram(c, buf[..sizes[0]]); }
    }
    return any;
}

// Takes what comes until DONE says so, or ms pass: whether it did.
fn until<DONE>(c: Client&, ms: i64) -> bool {
    let end = http::net_clock_ms() + ms;
    loop {
        if DONE(c) { return true; }
        let left = end - http::net_clock_ms();
        guard left > 0 else { return false; }
        take(c, min(left, 1000) as i32);
    }
}

fn datagram(c: Client&, d: u8[:]) {
    var at = 0;
    while at < d.len {
        let h, ok = http::quic_header(d, at, 8);
        guard ok else { return; }
        let s = if !h.long { 2 } else if h.kind == http::QP_INITIAL { 0 } else { 1 };
        if s == 0 {
            c.dcid.clear();
            c.dcid.append(h.scid);
        }
        let conn = if s == 0 { c.initial } else { c.keys };
        let key = if s == 2 { tls::QUIC_APP } else { tls::QUIC_HANDSHAKE };
        let pkt = d[at..h.end];
        let pn_at = h.pn_at - at;
        at = h.end;
        guard tls::quic_has(conn, key) else { continue; }
        let first = tls::quic_unprotect(conn, key, pkt, pn_at);
        guard first >= 0 else { continue; }
        let n = (first & 3) + 1;
        var truncated: i64 = 0;
        for i in n { truncated = truncated << 8 | pkt[pn_at + i]; }
        let pn = http::quic_decode_pn(http::quic_ranges_largest(c.recv[s]), truncated, n);
        let len = tls::quic_open(conn, key, pkt, pn_at + n, pn);
        guard len >= 0 && http::quic_ranges_add(c.recv[s], pn) else { continue; }
        if frames(c, s, pkt[pn_at + n..pn_at + n + len]) && !c.closed {
            var ack: u8[>..] = [];
            http::quic_write_ack(ack, c.recv[s], 0);
            send(c, s, ack);
        }
        if s < 2 { handshake(c, s); }
    }
}

// The stream id's record.
fn stream(c: Client&, id: i64) -> Got& {
    for i in c.streams.len { if c.streams[i].id == id { return c.streams[i]; } }
    c.streams.push(Got { id: id, .. });
    c.sent.push(0);
    return c.streams[c.streams.len - 1];
}

// A packet's frames: whether any wants an acknowledgment.
fn frames(c: Client&, s: i64, b: const u8[:]) -> bool {
    var r = http::QRd { at: 0, bad: false };
    var eliciting = false;
    while r.at < b.len {
        let t = http::qv(b, r);
        if t == http::QF_PADDING { continue; }
        if t == http::QF_ACK {
            http::quic_read_ack(b, r, false) { lo, hi => };
            continue;
        }
        if t == http::QF_CONNECTION_CLOSE || t == http::QF_CONNECTION_CLOSE_APP {
            c.closed = true;
            c.closed_app = t == http::QF_CONNECTION_CLOSE_APP;
            c.code = http::qv(b, r);
            return false;
        }
        eliciting = true;
        if t == http::QF_PING {
            c.pings++;
        } else if t == http::QF_CRYPTO {
            let off = http::qv(b, r);
            let data = http::qtake(b, r, http::qv(b, r));
            let have = c.crypto_at[s] + c.crypto[s].len;
            assert(off <= have);
            if off + data.len > have { c.crypto[s].append(data[have - off..]); }
            if s == 2 { c.tickets++; }
        } else if t >= http::QF_STREAM && t <= 0x0f {
            let id = http::qv(b, r);
            let off = if t & 4 != 0 { http::qv(b, r) } else { 0 };
            let data = http::qtake(b, r, if t & 2 != 0 { http::qv(b, r) } else { b.len - r.at });
            let g .= stream(c, id);
            assert(off <= g.bytes.len);
            if off + data.len > g.bytes.len { g.bytes.append(data[g.bytes.len - off..]); }
            if t & 1 != 0 { g.fin = true; }
        } else if t == http::QF_RESET_STREAM {
            let id = http::qv(b, r);
            stream(c, id).reset = http::qv(b, r);
            http::qv(b, r);
        } else if t == http::QF_STOP_SENDING {
            let id = http::qv(b, r);
            stream(c, id).stop = http::qv(b, r);
        } else if t == http::QF_MAX_DATA {
            c.credit = http::qv(b, r);
        } else if t == http::QF_MAX_STREAM_DATA {
            http::qv(b, r);
            http::qv(b, r);
        } else if t == http::QF_MAX_STREAMS_BIDI || t == http::QF_MAX_STREAMS_UNI {
            http::qv(b, r);
        } else if t == http::QF_HANDSHAKE_DONE {
            c.confirmed = true;
        } else {
            print("an unexpected frame ", t);
            assert(false);
        }
        assert(!r.bad);
    }
    return eliciting;
}

// The handshake messages that have come whole at space s.
fn handshake(c: Client&, s: i64) {
    loop {
        let have = c.crypto[s].len;
        guard have >= 4 else { return; }
        let len = 4 + ((c.crypto[s][1] as i64) << 16 | (c.crypto[s][2] as i64) << 8 | c.crypto[s][3]);
        guard have >= len else { return; }
        var m: u8[>..] = [];
        m.append(c.crypto[s][..len]);
        for i in have - len { c.crypto[s][i] = c.crypto[s][len + i]; }
        c.crypto[s].resize(have - len, 0);
        c.crypto_at[s] += len;
        message(c, m);
    }
}

fn message(c: Client&, m: const u8[:]) {
    let id = c.keys.id;
    var hash: u8[64] = [0; 64];
    if m[0] == 20 {
        let n = tls::g_tr_hash(id, hash);
        assert(tls::g_finished(id, tls::S_SERVER_FINISHED, tls::S_SERVER_HS, hash[..n]));
        assert(tls::g_check(id, tls::S_SERVER_FINISHED, m[4..]));
    }
    assert(tls::g_tr_update(id, m));
    let n = tls::g_tr_hash(id, hash);
    if m[0] == 2 {
        // ServerHello: its key_share, and the Handshake keys.
        var at = 4 + 2 + 32 + 1 + m[38] as i64 + 3 + 2;
        var share: u8[..32] = [];
        while at < m.len {
            let kind = (m[at] as i64) << 8 | m[at + 1];
            let len = (m[at + 2] as i64) << 8 | m[at + 3];
            if kind == 51 { share.append(m[at + 8..at + 8 + 32]); }
            at += 4 + len;
        }
        assert(share.len == 32);
        let empty = "\xe3\xb0\xc4\x42\x98\xfc\x1c\x14\x9a\xfb\xf4\xc8\x99\x6f\xb9\x24\x27\xae\x41\xe4\x64\x9b\x93\x4c\xa4\x95\x99\x1b\x78\x52\xb8\x55";
        assert(ks_set(id, tls::S_SHARED, x25519(c.secret, share)));
        assert(tls::g_extract(id, tls::S_EARLY, -1, -1));
        assert(tls::g_expand(id, tls::S_DERIVED, tls::S_EARLY, "derived", empty));
        assert(tls::g_extract(id, tls::S_HANDSHAKE, tls::S_DERIVED, tls::S_SHARED));
        assert(tls::g_expand(id, tls::S_CLIENT_HS, tls::S_HANDSHAKE, "c hs traffic", hash[..n]));
        assert(tls::g_expand(id, tls::S_SERVER_HS, tls::S_HANDSHAKE, "s hs traffic", hash[..n]));
        assert(tls::g_expand(id, tls::S_DERIVED, tls::S_HANDSHAKE, "derived", empty));
        assert(tls::g_extract(id, tls::S_MASTER, tls::S_DERIVED, -1));
        assert(tls::g_quic_keys(id, tls::QL_HANDSHAKE, tls::DIR_WRITE, tls::S_CLIENT_HS));
        assert(tls::g_quic_keys(id, tls::QL_HANDSHAKE, tls::DIR_READ, tls::S_SERVER_HS));
    } else if m[0] == 8 {
        // EncryptedExtensions: the protocol, and the transport parameters.
        var at = 6;
        while at < m.len {
            let kind = (m[at] as i64) << 8 | m[at + 1];
            let len = (m[at + 2] as i64) << 8 | m[at + 3];
            if kind == 16 { c.alpn.append(m[at + 7..at + 4 + len]); }
            if kind == 57 { c.params.append(m[at + 4..at + 4 + len]); }
            at += 4 + len;
        }
    } else if m[0] == 11 {
        let len = (m[8] as i64) << 16 | (m[9] as i64) << 8 | m[10];
        c.cert.append(m[11..11 + len]);
    } else if m[0] == 20 {
        assert(tls::g_expand(id, tls::S_CLIENT_AP, tls::S_MASTER, "c ap traffic", hash[..n]));
        assert(tls::g_expand(id, tls::S_SERVER_AP, tls::S_MASTER, "s ap traffic", hash[..n]));
        assert(tls::g_quic_keys(id, tls::QL_APP, tls::DIR_WRITE, tls::S_CLIENT_AP));
        assert(tls::g_quic_keys(id, tls::QL_APP, tls::DIR_READ, tls::S_SERVER_AP));
        assert(tls::g_finished(id, tls::S_CLIENT_FINISHED, tls::S_CLIENT_HS, hash[..n]));
        var fin: u8[>..] = [];
        tls::g_public(id, tls::S_CLIENT_FINISHED, fin);
        var f: u8[>..] = [];
        http::quic_write_crypto_head(f, 0, 4 + fin.len);
        f.append("\x14\x00\x00");
        f.push(fin.len as! u8);
        f.append(fin);
        send(c, 1, f);
        c.shaken = true;
        // The control stream, with empty SETTINGS.
        f.clear();
        http::quic_write_stream_head(f, 2, 0, 3, false);
        f.append("\x00\x04\x00");
        send(c, 2, f);
    }
}

// ---- Requests ----

// Sends bytes on stream id, in packets of about a kilobyte, and its end with
// fin.
fn send_stream(c: Client&, id: i64, bytes: const u8[:], fin: bool) {
    stream(c, id);
    var i = 0;
    while c.streams[i].id != id { i++; }
    var at = 0;
    loop {
        let n = min(bytes.len - at, 1000);
        var f: u8[>..] = [];
        http::quic_write_stream_head(f, id, c.sent[i], n, fin && at + n == bytes.len);
        f.append(bytes[at..at + n]);
        send(c, 2, f);
        c.sent[i] += n;
        at += n;
        guard at < bytes.len else { return; }
    }
}

fn frame(w: u8[>..]&, kind: i64, payload: const u8[:]) {
    http::qv_put(w, kind);
    http::qv_put(w, payload.len);
    w.append(payload);
}

// The HEADERS of a request on stream id, and its end where fin.
fn request(c: Client&, id: i64, method: const u8[:], path: const u8[:], host: const u8[:], fin: bool = true) {
    var fb: u8[>..] = [];
    http::qpack_begin(fb);
    http::qpack_encode(fb, ":method", method);
    http::qpack_encode(fb, ":scheme", "https");
    http::qpack_encode(fb, ":path", path);
    http::qpack_encode(fb, ":authority", host);
    var w: u8[>..] = [];
    frame(w, 1, fb);
    send_stream(c, id, w, fin);
}

// n bytes of b as a DATA frame of the body on stream id.
fn body(c: Client&, id: i64, b: u8, n: i64, fin: bool) {
    var data: u8[>..] = [];
    data.resize(n, b);
    var w: u8[>..] = [];
    frame(w, 0, data);
    send_stream(c, id, w, fin);
}

// RESET_STREAM and STOP_SENDING for stream id, as a client that cancels it
// sends.
fn cancel(c: Client&, id: i64) {
    var i = 0;
    while c.streams[i].id != id { i++; }
    var f: u8[>..] = [];
    f.push(http::QF_RESET_STREAM);
    http::qv_put(f, id);
    http::qv_put(f, 0x10c);
    http::qv_put(f, c.sent[i]);
    http::quic_write_frame2(f, http::QF_STOP_SENDING, id, 0x10c);
    send(c, 2, f);
}

fn send_ping(c: Client&) { send(c, 2, "\x01"); }

// The client's own CONNECTION_CLOSE.
fn leave(c: Client&) {
    var f: u8[>..] = [];
    http::quic_write_close(f, true, 0x100, 0);
    send(c, 2, f);
}

fn over(g: const Got&) -> bool { g.fin || g.reset >= 0 }

// Stream id's response so far: its status, its body, and its trailers, and
// how it ended.
fn answer(c: Client&, id: i64) -> u8[>..] {
    let g .= stream(c, id);
    var out:  u8[>..] = [];
    var huff: u8[>..] = [];
    var r = http::QRd { at: 0, bad: false };
    var said = false;
    while r.at < g.bytes.len {
        let kind = http::qv(g.bytes, r);
        let payload = http::qtake(g.bytes, r, http::qv(g.bytes, r));
        guard !r.bad else { break; }
        if kind == 1 {
            let trailers = said;
            http::qpack_decode(payload, huff) { name, value =>
                if name == ":status" { out.append(value); }
                else if name == "alt-svc" { format(out, " alt-svc ", value); }
                else if trailers { format(out, " [", name, ": ", value, "]"); }
            };
            if !said { out.push(' '); }
            said = true;
        } else if payload.len > 200 { format(out, "<", payload.len, " of ", payload[..1], ">"); } else { out.append(payload); }
    }
    if g.reset >= 0 { format(out, " reset ", g.reset); }
    else if !g.fin { out.append(" ..."); }
    return out;
}

// A GET for path on stream id: its answer once it ends, or after ms.
fn get(c: Client&, id: i64, path: const u8[:], host: const u8[:], ms: i64 = 5000) -> u8[>..] {
    request(c, id, "GET", path, host);
    until(c, ms) { over(stream(it, id)) };
    return answer(c, id);
}

// A client past its handshake, to the server on port.
fn connected(ctx: tls::Context, port: i32, hello: Hello) -> Client {
    var c = open(ctx, port, hello);
    assert(until(c, 10000) { it.confirmed || it.closed });
    return c;
}
