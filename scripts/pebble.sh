#!/bin/sh
# Runs plod.https against Pebble, Let's Encrypt's test CA, on this machine:
# test/https/pebble/site.goose, whose certificates for two names come from it.
# Pebble listens on 127.0.0.1:14000, with pebble-challtestsrv as its DNS on
# 127.0.0.1:8053, answering every name with 127.0.0.1. It validates HTTP-01 on
# 127.0.0.1:5002 and TLS-ALPN-01 on 127.0.0.1:5001. The run takes about two
# minutes.
#
# - http-01: the site's http_port is the one Pebble asks, and its https_port
#   isn't, so that only HTTP-01 can pass.
# - http-01-restart: the same site again with Pebble stopped, from the
#   certificates it kept.
# - tls-alpn-01: the other way around, as where port 80 can't be reached.
# - tls-alpn-01-restart: as http-01-restart.
# - renewal: certificates of 30 seconds, renewed while clients keep asking.
# - stop: 20 stops during an order, 0 to 1,900 ms after the start.
#
# Each run's output must be as test/https/pebble/expected/ has it. The data
# directory is the site's own, $XDG_DATA_HOME's, or $HOME's in turn.
#
# It needs Go, which builds Pebble at the version below into build/pebble/bin/
# at the first run, and passes, running nothing, without it.
#
#   scripts/pebble.sh            run, and compare
#   scripts/pebble.sh --record   run, and write test/https/pebble/expected/
#
# GOOSE names the compiler (default: the pinned release, scripts/goose.sh).
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
command -v go >/dev/null 2>&1 || { echo "pebble.sh: skipped: it needs Go, to build Pebble (https://go.dev/dl/)"; exit 0; }
. "$root/scripts/goose.sh"
goose=$GOOSE

pebble_version=v2.8.0
work=$root/build/pebble
bin=$work/bin
run=$work/run
expected=$root/test/https/pebble/expected
record=
[ "${1:-}" = --record ] && record=1

for tool in pebble pebble-challtestsrv; do
    if [ ! -x "$bin/$tool" ]; then
        echo "building $tool $pebble_version into $bin" >&2
        GOBIN=$bin go install "github.com/letsencrypt/pebble/v2/cmd/$tool@$pebble_version"
    fi
done
src=$(go env GOMODCACHE)/github.com/letsencrypt/pebble/v2@$pebble_version
[ -f "$src/test/certs/pebble.minica.pem" ] ||
    GOFLAGS=-mod=mod go mod download "github.com/letsencrypt/pebble/v2@$pebble_version"
ca=$src/test/certs/pebble.minica.pem

rm -rf "$run"
mkdir -p "$run" "$expected"
"$goose" build -o "$run/site" "$root/test/https/pebble/site.goose" >"$run/build.log" 2>&1 || { cat "$run/build.log" >&2; exit 1; }

pids=
cleanup() {
    for p in $pids; do kill "$p" 2>/dev/null || :; done
}
trap cleanup EXIT INT TERM

"$bin/pebble-challtestsrv" -dns01 127.0.0.1:8053 -defaultIPv4 127.0.0.1 -defaultIPv6 "" \
    -http01 "" -https01 "" -tlsalpn01 "" -doh "" -management 127.0.0.1:8055 \
    >"$run/challtestsrv.log" 2>&1 &
pids="$pids $!"

# Starts Pebble, whose certificates last $1 seconds, waits for its directory,
# and keeps the root it issues from, which is new at each start. Where $2 is
# set, it waits up to that many seconds before it asks for a challenge's
# answer.
pebble=
start_pebble() {
    cat >"$run/config.json" <<EOF
{
  "pebble": {
    "listenAddress": "127.0.0.1:14000",
    "managementListenAddress": "127.0.0.1:15000",
    "certificate": "$src/test/certs/localhost/cert.pem",
    "privateKey": "$src/test/certs/localhost/key.pem",
    "httpPort": 5002,
    "tlsPort": 5001,
    "ocspResponderURL": "",
    "externalAccountBindingRequired": false,
    "profiles": { "default": { "description": "the test's", "validityPeriod": $1 } }
  }
}
EOF
    if [ -n "${2:-}" ]; then export PEBBLE_VA_SLEEPTIME="$2"; unset PEBBLE_VA_NOSLEEP; else export PEBBLE_VA_NOSLEEP=1; fi
    PEBBLE_WFE_NONCEREJECT=0 "$bin/pebble" -config "$run/config.json" -dnsserver 127.0.0.1:8053 >>"$run/pebble.log" 2>&1 &
    pebble=$!
    pids="$pids $pebble"
    for i in $(seq 100); do
        if curl -sf --cacert "$ca" https://localhost:15000/roots/0 -o "$run/root.pem" &&
           curl -sf --cacert "$ca" https://localhost:14000/dir >/dev/null; then return 0; fi
        sleep 0.2
    done
    echo "Pebble didn't start; see $run/pebble.log" >&2
    exit 1
}

stop_pebble() {
    kill "$pebble" 2>/dev/null || :
    wait "$pebble" 2>/dev/null || :
}

# Runs the site as run $1: scenario $2, data directory $3, https_port $4,
# http_port $5, and the scenario's own argument, with the environment that
# follows.
site() {
    as=$1 scenario=$2 data=$3 https_port=$4 http_port=$5 own=$6
    shift 6
    echo "== $as"
    mkdir -p "$run/$as"
    status=0
    (cd "$run/$as" && env "$@" "$run/site" "$scenario" "$data" "$https_port" "$http_port" \
        https://localhost:14000/dir "$ca" "$run/root.pem" "$own") >"$run/$as.out" 2>"$run/$as.err" || status=$?
    [ "$status" = 0 ] || { cat "$run/$as.out" "$run/$as.err" >&2; echo "$as failed ($status); logs in $run" >&2; exit 1; }
    want=$expected/$scenario.out
    if [ -n "$record" ] && [ ! -f "$run/$scenario.recorded" ]; then
        cp "$run/$as.out" "$want"
        : >"$run/$scenario.recorded"
        echo "wrote ${want#"$root"/}"
    elif ! diff -u "$want" "$run/$as.out"; then
        echo "$as's output differs from ${want#"$root"/}; logs in $run" >&2
        exit 1
    fi
}

# Fails unless run $1 logged a line with $2.
logged() {
    grep -qF -- "$2" "$run/$1.err" || { cat "$run/$1.err" >&2; echo "$1 didn't log: $2" >&2; exit 1; }
}

# Fails where a run's log holds a key.
no_secrets() {
    if grep -l "PRIVATE KEY" "$run"/*.err; then echo "a log holds a key" >&2; exit 1; fi
}

start_pebble 3600
site no-data-directory check "" 5443 5002 "" -u HOME -u XDG_DATA_HOME
site http-01 first "" 5443 5002 "" XDG_DATA_HOME="$run/xdg"
logged http-01 "certificates and the account key are kept in $run/xdg/plod/acme"
site tls-alpn-01 first "" 5001 5080 "" -u XDG_DATA_HOME HOME="$run/home"
logged tls-alpn-01 "certificates and the account key are kept in $run/home/.local/share/plod/acme"
stop_pebble
site http-01-restart again "" 5443 5002 "" XDG_DATA_HOME="$run/xdg"
site tls-alpn-01-restart again "$run/home/.local/share/plod" 5001 5080 "" -u HOME -u XDG_DATA_HOME

start_pebble 30
site renewal renewal "$run/renewal-data" 5443 5002 ""
stop_pebble

start_pebble 3600 2
for i in $(seq 0 19); do
    site "stop-$i" stop "$run/stop-data-$i" 5443 5002 $((i * 100))
done
stop_pebble
no_secrets
echo "== pebble.sh: all passed"
