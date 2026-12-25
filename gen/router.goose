// Writes dispatch, the router, from load's tables. A path without '%' is
// looked up among the static paths by length, then bytes. Then every path is
// matched segment by segment, as a trie: at each segment the literals first,
// in the document's order, then a parameter, so that a concrete path wins
// over a template, and a branch that doesn't answer falls through to the
// next. docs/generator.md shows the code.
namespace gen;

import std;

let SPACES = "                                                                                                    ";

fn indent(level: i64) -> const u8[:] { SPACES[..min(4 * level, SPACES.len)] }

// A byte count as Goose, in whole MB or KB where it is one: 4 * 1024 * 1024.
fn size(n: i64) -> u8[>..] {
    if n % (1024 * 1024) == 0 { return str(n / (1024 * 1024), " * 1024 * 1024"); }
    if n % 1024 == 0 { return str(n / 1024, " * 1024"); }
    return str(n);
}

// What the router's emitters read, and where they write: dispatch to out,
// and each operation's function to fns once, which emitted records.
struct Tables {
    out:      u8[>..]&,
    fns:      u8[>..]&,
    emitted:  bool[>..]&,
    ns:       const u8[:],
    handlers: const u8[:],
    routes:   const Route[:],
    segs:     const Seg[:],
    ops:      const Op[:],
    params:   const Param[:],
    objs:     const Obj[:],
}

// The checks on an integer x, the parameter p, at indent, written to out:
// present says it was given, for an optional one.
fn int_checks(out: u8[>..]&, p: Param, x: const u8[:], present: const u8[:], ind: const u8[:]) {
    if p.int32 {
        let open = if present.len > 0 { "(" } else { "" };
        let close = if present.len > 0 { ")" } else { "" };
        format(out, ind, "if ", present, open, x, " < -2147483648 || ", x, " > 2147483647", close,
               " { plod::fail_param(cx, \"", p.name, ": format\"); }\n");
    }
    if p.has_minimum {
        format(out, ind, "if ", present, x, " < ", p.minimum, " { plod::fail_param(cx, \"", p.name, ": minimum\"); }\n");
    }
    if p.has_maximum {
        format(out, ind, "if ", present, x, " > ", p.maximum, " { plod::fail_param(cx, \"", p.name, ": maximum\"); }\n");
    }
}

// The struct of o's query, header, and cookie parameters, and its
// from_request, which reads and checks each and fails the route at the
// first that doesn't fit.
fn emit_params(t: Tables&, o: Op) {
    let qs = t.params[o.first_q..o.first_q + o.count_q];
    format(t.out, "\n// The query, header, and cookie parameters of ", o.handler, ".\nstruct ", o.params_type, " {\n");
    for q in qs {
        if !q.required { format(t.out, "    has_", q.local, ": bool,\n"); }
        format(t.out, "    ", q.local, ": ", if q.int { "i64" } else if q.boolean { "bool" } else { "const u8[:]" }, ",\n");
    }
    t.out.append("}\n");
    format(t.out, "\n// ", o.handler, "'s parameters, for plod::take: 400 invalid_parameter for one that's\n");
    t.out.append("// missing or doesn't fit its schema.\n");
    format(t.out, "fn plod::from_request(cx, v: const ", t.ns, "::", o.params_type, "?) -> ", t.ns, "::", o.params_type, " {\n");
    for q in qs {
        let from = match q.at { P_QUERY => "query", P_HEADER => "header", _ => "cookie" };
        let raw = if q.int || q.boolean { "_s" } else { "" };
        format(t.out, "    let ", q.local, raw, ", has_", q.local, " = plod::", from, "(cx, \"", q.name, "\");\n");
        if q.required { format(t.out, "    plod::require(cx, \"", q.name, "\", has_", q.local, ");\n"); }
        if q.int || q.boolean {
            format(t.out, "    let ", q.local, " = if has_", q.local, " { plod::", if q.int { "int_of" } else { "bool_of" },
                   "(cx, ", q.local, "_s, \"", q.name, "\") } else { ", if q.int { "0" } else { "false" }, " };\n");
        }
        let present: u8[>..] = if q.required { "" } else { str("has_", q.local, " && ") };
        if q.int { int_checks(t.out, q, q.local, present, "    "); }
        if q.min_len >= 0 || q.max_len >= 0 {
            format(t.out, "    if has_", q.local, " {\n");
            format(t.out, "        let n_ = plod::code_points(", q.local, ");\n");
            format(t.out, "        if n_ < 0 { plod::fail_param(cx, \"", q.name, ": not UTF-8\"); }\n");
            if q.min_len >= 0 {
                format(t.out, "        if n_ < ", q.min_len, " { plod::fail_param(cx, \"", q.name, ": minLength\"); }\n");
            }
            if q.max_len >= 0 {
                format(t.out, "        if n_ > ", q.max_len, " { plod::fail_param(cx, \"", q.name, ": maxLength\"); }\n");
            }
            t.out.append("    }\n");
        }
        if q.ascii {
            format(t.out, "    if ", present, "!plod::is_ascii(", q.local, ") { plod::fail_param(cx, \"", q.name, ": format\"); }\n");
        }
    }
    format(t.out, "    return ", t.ns, "::", o.params_type, " {");
    for q, i in qs {
        if i > 0 { t.out.push(','); }
        if !q.required { format(t.out, " has_", q.local, ": has_", q.local, ","); }
        format(t.out, " ", q.local, ": ", q.local);
    }
    t.out.append(" };\n}\n");
}

// The statements, at level, that answer a request whose path matched r:
// each operation in the path item's order, then OPTIONS' 204 or a 405, with
// r's Allow. Each answer returns. A get takes HEAD where the path has no head.
fn emit_ops(t: Tables&, r: Route, level: i64) {
    let ind = indent(level);
    var has_head = false;
    for o in t.ops[r.first_op..r.first_op + r.nops] { if o.method == "HEAD" { has_head = true; } }
    for j in r.nops {
        let o = t.ops[r.first_op + j];
        if o.method == "GET" && !has_head { format(t.out, ind, "if m == \"GET\" || m == \"HEAD\" {\n"); }
        else { format(t.out, ind, "if m == \"", o.method, "\" {\n"); }
        // By reference: an untyped parameter given plod::Cx itself copies
        // it, which gcc keeps at a call that stays one.
        format(t.out, ind, "    route_", o.handler, "(&cx");
        for s, i in t.segs[r.first_seg..r.first_seg + r.nsegs] {
            if s.param { format(t.out, ", s", i + 1); }
        }
        format(t.out, ");\n", ind, "    return;\n", ind, "}\n");
        if !t.emitted[r.first_op + j] {
            t.emitted[r.first_op + j] = true;
            emit_op(t, r, o);
        }
    }
    format(t.out, ind, "plod::no_method(cx, \"", r.allow, "\");\n", ind, "return;\n");
}

// The function that answers o, an operation of r, inside plod::route, given
// the path's segments that hold r's parameters. Each operation has its own
// function, which dispatch calls from an arm that returns, so that Goose
// keeps it out of line: inlined, every route's temporaries would add to
// dispatch's stack frame, which the C compiler's stack probes touch page by
// page on every request (docs/goose-findings.md).
fn emit_op(t: Tables&, r: Route, o: Op) {
    let in2 = indent(2);
    format(t.fns, "\n// ", o.method, " ", r.template, "\nfn route_", o.handler, "(cx");
    for s, i in t.segs[r.first_seg..r.first_seg + r.nsegs] {
        if s.param { format(t.fns, ", s", i + 1, ": const u8[:]"); }
    }
    format(t.fns, ") {\n    plod::note_operation(cx, \"", r.template, "\");\n    plod::route(cx) {\n");
    if o.scheme.len > 0 { format(t.fns, in2, "let s_ = ", t.handlers, "::", o.scheme, "(cx);\n"); }
    var k = 0;
    for s, i in t.segs[r.first_seg..r.first_seg + r.nsegs] {
        if !s.param { continue; }
        let p = t.params[o.first + k];
        k++;
        if !p.int {
            format(t.fns, in2, "let ", p.local, " = plod::path_str(cx, s", i + 1, ", \"", p.name, "\");\n");
            if p.ascii {
                format(t.fns, in2, "if !plod::is_ascii(", p.local, ") { plod::fail_param(cx, \"", p.name, ": format\"); }\n");
            }
            continue;
        }
        format(t.fns, in2, "let ", p.local, " = plod::path_int(cx, s", i + 1, ", \"", p.name, "\");\n");
        int_checks(t.fns, p, p.local, "", in2);
    }
    if o.count_q > 0 { format(t.fns, in2, "let q_ = plod::take<", o.params_type, ">(cx);\n"); }
    if o.body >= 0 {
        if o.body_limit > 0 {
            format(t.fns, in2, "let body_ = plod::json_body(cx, ", size(o.body_limit), ") { r, scratch => ", t.ns, "::read_");
            format_snake_name(t.fns, t.objs[o.body].name);
            t.fns.append("(r, scratch) };\n");
        } else {
            format(t.fns, in2, "let body_ = plod::take<", t.objs[o.body].name, ">(cx);\n");
        }
    }
    format(t.fns, in2, t.handlers, "::", o.handler, "(cx");
    if o.scheme.len > 0 { t.fns.append(", s_"); }
    for p in t.params[o.first..o.first + o.count] { format(t.fns, ", ", p.local); }
    if o.count_q > 0 { t.fns.append(", q_"); }
    if o.body >= 0 { t.fns.append(", body_"); }
    t.fns.append(");\n    };\n}\n");
}

// The trie's node for the routes idx[lo..hi], whose first d segments all
// match the path's, at level: the route that ends there, then the segment
// after, each literal and then a parameter, each with the routes that go on
// through it. idx is a stack of route indices, each node's above its
// parent's.
recursive fn emit_node(t: Tables&, idx: i64[>..<]&, lo: i64, hi: i64, d: i64, level: i64) {
    let ind = indent(level);
    var deeper = false;
    for k in lo..hi {
        let r = t.routes[idx[k]];
        if r.nsegs == d {
            format(t.out, ind, "if e", d, " == path.len {\n");
            emit_ops(t, r, level + 1);
            format(t.out, ind, "}\n");
        } else {
            deeper = true;
        }
    }
    guard deeper else { return; }
    format(t.out, ind, "if e", d, " < path.len {\n");
    format(t.out, ind, "    let s", d + 1, ", e", d + 1, " = plod::segment(path, e", d, ");\n");
    for k in lo..hi {
        let r = t.routes[idx[k]];
        if r.nsegs <= d || t.segs[r.first_seg + d].param { continue; }
        let lit = t.segs[r.first_seg + d].text;
        var first = true;
        for j in lo..k {
            let q = t.routes[idx[j]];
            if q.nsegs > d && !t.segs[q.first_seg + d].param && t.segs[q.first_seg + d].text == lit { first = false; }
        }
        if !first { continue; }
        let mark = idx.len;
        for j in k..hi {
            let q = t.routes[idx[j]];
            if q.nsegs > d && !t.segs[q.first_seg + d].param && t.segs[q.first_seg + d].text == lit { idx.push(idx[j]); }
        }
        format(t.out, ind, "    if plod::segment_is(s", d + 1, ", \"", lit, "\", plain) {\n");
        emit_node(t, idx, mark, idx.len, d + 1, level + 2);
        format(t.out, ind, "    }\n");
        idx.resize(mark);
    }
    let mark = idx.len;
    for k in lo..hi {
        let r = t.routes[idx[k]];
        if r.nsegs > d && t.segs[r.first_seg + d].param { idx.push(idx[k]); }
    }
    if idx.len > mark {
        format(t.out, ind, "    if s", d + 1, ".len > 0 {\n");
        emit_node(t, idx, mark, idx.len, d + 1, level + 2);
        format(t.out, ind, "    }\n");
    }
    idx.resize(mark);
    format(t.out, ind, "}\n");
}

// Writes dispatch, which calls the handlers in the namespace handlers.
fn emit_router(out: u8[>..]&, ns: const u8[:], handlers: const u8[:], routes: const Route[:], segs: const Seg[:],
               ops: const Op[:], params: const Param[:], objs: const Obj[:]) {
    var fns:     u8[>..]   = [];
    var emitted: bool[>..] = [];
    for o in ops { emitted.push(false); }
    var t = Tables { out: out, fns: fns, emitted: emitted, ns: ns, handlers: handlers, routes: routes, segs: segs,
                     ops: ops, params: params, objs: objs };
    for o in ops { if o.count_q > 0 { emit_params(t, o); } }
    // goose-http's MAX_BODY and plod's BODY_LIMIT, a route's default.
    var max_body: i64 = 1024 * 1024;
    for o in ops { max_body = max(max_body, o.body_limit); }
    out.append("\n// The longest body a route takes, for http::Config's max_body.\n");
    format(out, "let MAX_BODY: i64 = ", size(max_body), ";\n");
    format(out, "\n// Answers a request through the handler in ", handlers, " that its path and method\n");
    out.append("// name, inside plod::route; with 405 or OPTIONS' 204 and Allow for another method of\n");
    out.append("// a path; and as plod::otherwise does for a path no route takes. Inside plod::routes,\n");
    out.append("// the Allow lists the methods of the program's routes tried before dispatch first,\n");
    out.append("// and dispatch answers nothing when one of them took the request.\n");
    out.append("fn dispatch(cx) {\n");
    out.append("    guard plod::untaken(cx) else { return; }\n");
    out.append("    let path = http::path_of(cx.req.target);\n");
    out.append("    let m = cx.req.method;\n");
    out.append("    guard http::known_method(m) && http::is_routable(path) else { plod::no_route(cx, m, path); return; }\n");
    out.append("    let plain = find(path, \"%\") < 0;\n");
    var lens: i64[>..] = [];
    for r in routes { if r.is_static && !lens.contains(r.template.len) { lens.push(r.template.len); } }
    sort(lens) { a, b => a < b };
    if lens.len > 0 {
        out.append("    if plain {\n");
        out.append("        match path.len {\n");
        for n in lens {
            format(out, "            ", n, " => {\n");
            for r in routes {
                if !r.is_static || r.template.len != n { continue; }
                format(out, "                if path == \"", r.template, "\" {\n");
                emit_ops(t, r, 5);
                out.append("                }\n");
            }
            out.append("            },\n");
        }
        out.append("            _ => {},\n");
        out.append("        }\n");
        out.append("    }\n");
    }
    out.append("    if path.len > 0 && path[0] == '/' {\n");
    out.append("        let e0 = 0;\n");
    var idx: i64[>..<] = [];
    for i in routes.len { idx.push(i); }
    emit_node(t, idx, 0, routes.len, 0, 2);
    out.append("    }\n");
    out.append("    plod::not_found(cx, m, path);\n");
    out.append("}\n");
    out.append(fns);
}
