# Sourced by scripts/test-examples.sh before it starts this example: a new
# journal, and a heartbeat every second.
export JOURNAL=$out/worker-mail-notes.txt
export HEARTBEAT=1000
rm -f "$JOURNAL"
