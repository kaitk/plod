// gRPC messages the client compressed with gzip, which plod::grpc_message
// decodes in a program that imports this module beside plod.grpc. Only such a
// program needs goose-compress, which its root file declares at the tag this
// file names:
//
//   import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
//   import compress from "github.com/kaitk/goose-compress@v0.1.8";
//   import plod from "github.com/kaitk/plod@<tag>";
//   import plod.grpc;
//   import plod.grpc_gzip;
namespace plod;

import std;
import http from "github.com/kaitk/goose-http@2e41edcb1b0f717c3b00cc63fc1dbe6187587e05";
import compress from "github.com/kaitk/goose-compress@v0.1.8";
import .grpc;

// These overload the ones in plod.grpc, which know no encoding.
fn grpc_codings(req: const http::Request&) -> const u8[:] { return "identity,gzip"; }

fn grpc_gunzip(data: const u8[:], out: u8[>..]&, limit: i64) -> i32 {
    guard data.len <= limit else { return GRPC_RESOURCE_EXHAUSTED; }
    // Decoded apart, then copied: gzip_decompress may shrink what it decodes to,
    // which Goose refuses for cx.scratch while the context is in use.
    var m: u8[>..] = [];
    let err = compress::gzip_decompress(data, m, limit);
    if err == compress::DecodeError.None {
        out.append(m);
        return GRPC_OK;
    }
    return if err == compress::DecodeError.TooLarge { GRPC_RESOURCE_EXHAUSTED } else { GRPC_INTERNAL };
}
