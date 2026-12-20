# The requests scripts/test-examples.sh sends to this example, in order.
#
# listen NAME [ID] reads GET /events, with Last-Event-ID: ID if given, into
# $out/worker-mail-NAME in the background, and waits for its first frame;
# seen NAME TEXT waits for TEXT on it; hang_up NAME ends it; and shown NAME
# prints it, as it came, after a line with NAME.
listen() {
    : >"$out/worker-mail-$1"
    if [ -n "${2:-}" ]; then
        curl -s -N -m 10 -H "Last-Event-ID: $2" "http://127.0.0.1:$port/events" >"$out/worker-mail-$1" &
    else
        curl -s -N -m 10 "http://127.0.0.1:$port/events" >"$out/worker-mail-$1" &
    fi
    eval "listener_$1=$!"
    seen "$1" '^retry: '
}
seen() {
    k=0
    until grep -q "$2" "$out/worker-mail-$1"; do
        k=$((k + 1))
        if [ "$k" -gt 100 ]; then
            echo "GET /events $1: no $2 within 5 seconds"
            return 0
        fi
        sleep 0.05
    done
}
hang_up() {
    eval "kill \$listener_$1" 2>/dev/null || true
    eval "wait \$listener_$1" 2>/dev/null || true
}
shown() {
    echo "GET /events $1:"
    cat "$out/worker-mail-$1"
}
# before_beat NAME TEXT says whether TEXT came on NAME before its first
# heartbeat, as a wake brings it.
before_beat() {
    if awk -v t="$2" 'index($0, t) { found = 1; exit } /^:/ { exit } END { exit !found }' "$out/worker-mail-$1"; then
        echo "GET /events $1: $2, before its first heartbeat"
    else
        echo "GET /events $1: $2, not before its first heartbeat"
    fi
}
req GET /health
# A stream that reconnects before the first note starts from the journal's
# start.
listen early 11
hang_up early
shown early
# Two streams wait, each with its first frame in. A note wakes both, before
# their first heartbeat (setup.sh: a second), whichever workers they are on.
listen first
listen second
req POST /notes -d 'first note'
seen first 'first note'
seen second 'first note'
# A heartbeat, and then the next note wakes the streams again.
seen first '^:'
req POST /notes -d 'second note'
seen first 'second note'
seen second 'second note'
hang_up first
hang_up second
req POST /notes -d ''
req POST /notes --data-binary "$(printf 'a\rb')"
before_beat first 'first note'
before_beat second 'first note'
shown first
# The second stream's heartbeats may come before the second note or after,
# so only its notes are shown.
echo "GET /events second, its notes:"
grep -v '^:' "$out/worker-mail-second" | grep -v '^$' || true
# A stream that reconnects with the first note's id gets only what follows.
listen later 11
seen later 'second note'
hang_up later
shown later
