#!/usr/bin/env bash
# Stop only the QEMU process started by this experiment directory.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RESULTS_DIR=${RESULTS_DIR:-"$ROOT/results"}
PID_FILE="$RESULTS_DIR/qemu.pid"

if [ ! -f "$PID_FILE" ]; then
    echo "No running QEMU pid file at $PID_FILE"
    exit 0
fi

PID=$(cat "$PID_FILE" 2>/dev/null || true)
if [ -z "$PID" ] || ! kill -0 "$PID" 2>/dev/null; then
    rm -f "$PID_FILE"
    echo "QEMU is not running; stale pid file removed"
    exit 0
fi

COMMAND=$(ps -p "$PID" -o args= 2>/dev/null || true)
case "$COMMAND" in
    *qemu-system-*pb009-switch-topology*)
        ;;
    *)
        echo "Refusing to stop PID $PID because it does not match this experiment: $COMMAND" >&2
        exit 1
        ;;
esac

kill -TERM "$PID"
for _ in $(seq 1 30); do
    if ! kill -0 "$PID" 2>/dev/null; then
        rm -f "$PID_FILE"
        echo "QEMU stopped"
        exit 0
    fi
    sleep 1
done

echo "QEMU did not exit after SIGTERM; sending SIGKILL to PID $PID" >&2
kill -KILL "$PID" 2>/dev/null || true
rm -f "$PID_FILE"
