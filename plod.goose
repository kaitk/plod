// Plod: a REST framework on goose-http (docs/architecture.md). A
// program declares both packages in its root file, goose-http at the
// reference this file imports it at, a release tag or a commit:
//
//   import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
//   import plod from "github.com/kaitk/plod@<commit>";
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@e6232d2931f811d366696aa7cef12c80c0133b4f";
import .check;
import .runtime;
import .extract;
import .middleware;
import .security;
import .waiting;
import .pieces;
import .testing;
import .fields;
import .sse;
import .cookies;

// The path a route matches: the request target without its query, as goose-http
// reads it.
fn path_of(target: const u8[:]) -> const u8[:] { http::path_of(target) }
