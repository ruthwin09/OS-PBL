#!/usr/bin/env sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT"

PYTHON=${PYTHON:-python3}
echo "Starting unified host bridge (ytube_bridge.py / Chrome CDP)..."
"$PYTHON" ytube_bridge.py "$@" &
BRIDGE_PID=$!
trap 'kill "$BRIDGE_PID" 2>/dev/null || true' EXIT INT TERM

echo "Launching QEMU directly into CHROME Web Browser..."
qemu-system-i386 \
    -fda disk_images/gmuos.week9-10-complete.flp \
    -device sb16 \
    -machine pcspk-audiodev=snd0 \
    -audiodev pa,id=snd0 \
    -serial tcp:127.0.0.1:23456,server,nowait \
    -smbios type=11,value=RUTHWIN_AUTO=CHROME \
    -boot a
