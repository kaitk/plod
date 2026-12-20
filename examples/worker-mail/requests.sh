# The requests scripts/test-examples.sh sends to this example, in order.
#
# listen reads GET /events for the seconds given into $out/worker-mail-NAME,
# and shown prints it, as it came, after a line with NAME.
listen() {
    curl -s -N -m "$1" "http://127.0.0.1:$port/events" >"$out/worker-mail-$2" || true
}
shown() {
    echo "GET /events $1:"
    cat "$out/worker-mail-$1"
}
req GET /health
# Two streams wait; each note wakes both, whichever workers they are on.
listen 3 first &
first=$!
listen 3 second &
second=$!
sleep 1
req POST /notes -d 'first note'
req POST /notes -d 'second note'
req POST /notes -d ''
wait "$first" "$second"
shown first
shown second
# A stream that begins later sends the notes kept so far.
listen 1 later
shown later
