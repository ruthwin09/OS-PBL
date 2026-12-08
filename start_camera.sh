#!/usr/bin/env sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT"

PYTHON=${PYTHON:-python3}
echo "Starting webcam_streamer.py in background..."
"$PYTHON" webcam_streamer.py "$@" &
BRIDGE_PID=$!
trap 'kill "$BRIDGE_PID" 2>/dev/null || true' EXIT INT TERM

echo "Launching QEMU directly into HD CAMERA Mode..."
qemu-system-i386 \
    -fda disk_images/gmuos.week9-10-complete.flp \
    -device sb16 \
    -machine pcspk-audiodev=snd0 \
    -audiodev pa,id=snd0 \
    -serial tcp:127.0.0.1:23456,server,nowait \
    -smbios type=11,value=RUTHWIN_AUTO=CAMERA \
    -boot a
