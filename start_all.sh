#!/usr/bin/env sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT"

PYTHON=${PYTHON:-python3}
echo "Starting unified COM1 bridge (YouTube + Chrome + HD Camera)..."
"$PYTHON" ytube_bridge.py "$@" &
BRIDGE_PID=$!
trap 'kill "$BRIDGE_PID" 2>/dev/null || true' EXIT INT TERM

echo "Launching QEMU with SB16, PC Speaker, and COM1 Unified Bridge..."
qemu-system-i386 \
    -fda disk_images/gmuos.week9-10-complete.flp \
    -device sb16 \
    -machine pcspk-audiodev=snd0 \
    -audiodev pa,id=snd0 \
    -serial tcp:127.0.0.1:23456,server,nowait \
    -boot a
