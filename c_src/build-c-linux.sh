#!/bin/sh
# Build GMU OS C applications with GCC (-m16) or Clang (--target=i386-unknown-elf -m16).
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
if [ -n "${CC:-}" ]; then
    C_COMP="$CC"
elif command -v gcc >/dev/null 2>&1 && gcc -m16 -E - </dev/null >/dev/null 2>&1; then
    C_COMP="gcc"
elif command -v clang >/dev/null 2>&1; then
    C_COMP="clang --target=i386-unknown-elf"
else
    echo ">>> No suitable 16-bit C compiler (gcc/clang) found; using existing programs/*.BIN."
    exit 0
fi

if [ -n "${LD:-}" ]; then
    LINKER="$LD"
elif command -v ld >/dev/null 2>&1; then
    LINKER="ld"
else
    LINKER="ld.lld"
fi

CFLAGS="-m16 -march=i386 -ffreestanding -fno-builtin -fno-pic -fno-pie -fno-stack-protector -fno-asynchronous-unwind-tables -fomit-frame-pointer -Os -nostdlib -Wall -Wextra"
mkdir -p "$ROOT/c_src/build"
for src in "$ROOT"/c_src/examples/*.c; do
    name=$(basename "$src" .c)
    obj="$ROOT/c_src/build/$name.o"
    bin="$ROOT/c_src/build/$(echo "$name" | tr '[:lower:]' '[:upper:]').BIN"
    echo ">>> C compile: $(basename "$src")"
    $C_COMP $CFLAGS -I"$ROOT/c_src/include" -c "$src" -o "$obj"
    "$LINKER" -m elf_i386 -T "$ROOT/c_src/gmu16.ld" -o "$bin" "$obj"
    cp "$bin" "$ROOT/programs/"
    echo "    created: $bin"
done
printf '%s\n' '>>> GMU OS C applications built and copied to programs/'
