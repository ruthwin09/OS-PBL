#!/bin/sh
# RUTHWIN OS (GMU OS 0.1) - Single-Command Linux/WSL Build (rootless!)
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT"

echo ">>> [1/5] Assembling bootloader..."
nasm -O0 -w+orphan-labels -f bin -o source/bootload/bootload.bin source/bootload/bootload.asm

echo ">>> [2/5] Assembling kernel..."
(cd source && nasm -O0 -w+orphan-labels -f bin -o kernel.bin kernel.asm)

echo ">>> [3/5] Assembling NASM applications..."
(
    cd programs
    for i in *.asm; do
        base=$(basename "$i" .asm)
        if [ "$base" = "ytube" ]; then
            nasm -O0 -w+orphan-labels -f bin "$i" -o YTUBE.APP
        elif [ "$base" = "chrome" ]; then
            nasm -O0 -w+orphan-labels -f bin "$i" -o CHROME.APP
        else
            nasm -O0 -w+orphan-labels -f bin "$i" -o "$base.bin"
        fi
    done
)

echo ">>> [4/5] Building 16-bit C applications..."
sh ./c_src/build-c-linux.sh

if [ ! -f programs/YTDEMO.DAT ] && command -v python3 >/dev/null 2>&1; then
    python3 ytube_bridge.py --export-offline programs/YTDEMO.DAT || true
fi

echo ">>> [5/5] Building 1.44 MB FAT12 floppy images..."
python3 tools/mkfloppy.py

if command -v mkisofs >/dev/null 2>&1; then
    rm -f disk_images/gmuos.iso
    mkisofs -quiet -V 'RUTHWINOS' -input-charset iso8859-1 -o disk_images/gmuos.iso -b gmuos.flp disk_images/ || true
fi

printf '%s\n' '>>> RUTHWIN OS images ready: disk_images/gmuos.flp & disk_images/gmuos.week9-10-complete.flp'
