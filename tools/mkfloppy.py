#!/usr/bin/env python3
"""
Pure-Python FAT12 1.44 MB floppy builder for RUTHWIN OS (GMU OS 0.1).
Works identically on Windows, Linux, and macOS without root/admin mount tools.
"""

import argparse
import os
import struct
import sys

SECTOR_SIZE = 512
TOTAL_SECTORS = 2880
FAT_SECTORS = 9
NUM_FATS = 2
ROOT_ENTRIES = 224
ROOT_DIR_SECTORS = (ROOT_ENTRIES * 32) // SECTOR_SIZE  # 14
DATA_START_SECTOR = 1 + NUM_FATS * FAT_SECTORS + ROOT_DIR_SECTORS  # 33


def to_83_name(filename):
    base = os.path.basename(filename).upper()
    if "." in base:
        name, ext = base.rsplit(".", 1)
    else:
        name, ext = base, ""
    name = name[:8].ljust(8, " ")
    ext = ext[:3].ljust(3, " ")
    return (name + ext).encode("ascii")


def set_fat12(fat, cluster, value):
    off = (cluster * 3) // 2
    if cluster % 2 == 0:
        fat[off] = value & 0xFF
        fat[off + 1] = (fat[off + 1] & 0xF0) | ((value >> 8) & 0x0F)
    else:
        fat[off] = (fat[off] & 0x0F) | ((value & 0x0F) << 4)
        fat[off + 1] = (value >> 4) & 0xFF


def build_floppy(repo_root, out_paths):
    boot_path = os.path.join(repo_root, "source", "bootload", "bootload.bin")
    kern_path = os.path.join(repo_root, "source", "kernel.bin")
    prog_dir = os.path.join(repo_root, "programs")
    gmu_txt = os.path.join(repo_root, "gmu_docs", "GMU_OS.TXT")

    with open(boot_path, "rb") as f:
        boot = f.read()
    if len(boot) != SECTOR_SIZE:
        raise ValueError(f"bootload.bin must be {SECTOR_SIZE} bytes, got {len(boot)}")

    with open(kern_path, "rb") as f:
        kern_data = f.read()

    # Collect files in deterministic order: KERNEL.BIN first, then programs/, then GMU_OS.TXT
    seen = {}
    ordered_files = [("KERNEL.BIN", kern_data)]
    seen[to_83_name("KERNEL.BIN")] = True

    allowed_exts = {".BIN", ".APP", ".DAT", ".BAS", ".PCX", ".TXT", ".4TH", ".512"}
    for fname in sorted(os.listdir(prog_dir), key=lambda s: (s.upper(), s)):
        ext = os.path.splitext(fname)[1].upper()
        if ext not in allowed_exts:
            continue
        fpath = os.path.join(prog_dir, fname)
        if not os.path.isfile(fpath):
            continue
        key = to_83_name(fname)
        if key in seen:
            continue
        with open(fpath, "rb") as f:
            data = f.read()
        seen[key] = True
        ordered_files.append((fname.upper(), data))

    if os.path.isfile(gmu_txt):
        key = to_83_name("GMU_OS.TXT")
        if key not in seen:
            with open(gmu_txt, "rb") as f:
                ordered_files.append(("GMU_OS.TXT", f.read()))
            seen[key] = True

    if len(ordered_files) > ROOT_ENTRIES:
        raise RuntimeError(f"Too many files ({len(ordered_files)} > {ROOT_ENTRIES})")

    img = bytearray(TOTAL_SECTORS * SECTOR_SIZE)
    img[0:SECTOR_SIZE] = boot

    fat = bytearray(FAT_SECTORS * SECTOR_SIZE)
    fat[0] = 0xF0
    fat[1] = 0xFF
    fat[2] = 0xFF

    root = bytearray(ROOT_DIR_SECTORS * SECTOR_SIZE)
    next_cluster = 2
    max_clusters = (TOTAL_SECTORS - DATA_START_SECTOR) + 2

    for idx, (fname, data) in enumerate(ordered_files):
        n83 = to_83_name(fname)
        if len(data) == 0:
            start_cluster = 0
        else:
            n_clusters = (len(data) + SECTOR_SIZE - 1) // SECTOR_SIZE
            if next_cluster + n_clusters > max_clusters:
                raise RuntimeError(f"Floppy image out of space adding {fname}")
            start_cluster = next_cluster
            for c_i in range(n_clusters):
                cl = next_cluster + c_i
                nxt = (cl + 1) if (c_i < n_clusters - 1) else 0xFFF
                set_fat12(fat, cl, nxt)
                lba = DATA_START_SECTOR + (cl - 2)
                off = lba * SECTOR_SIZE
                chunk = data[c_i * SECTOR_SIZE : (c_i + 1) * SECTOR_SIZE]
                img[off : off + len(chunk)] = chunk
            next_cluster += n_clusters

        entry_buf = bytearray(32)
        entry_buf[0:11] = n83
        entry_buf[11] = 0x20
        struct.pack_into("<HI", entry_buf, 26, start_cluster, len(data))
        root[idx * 32 : (idx + 1) * 32] = entry_buf

    # Write FAT1, FAT2, and Root Directory
    fat1_off = 1 * SECTOR_SIZE
    fat2_off = (1 + FAT_SECTORS) * SECTOR_SIZE
    root_off = (1 + NUM_FATS * FAT_SECTORS) * SECTOR_SIZE
    img[fat1_off : fat1_off + len(fat)] = fat
    img[fat2_off : fat2_off + len(fat)] = fat
    img[root_off : root_off + len(root)] = root

    for out_p in out_paths:
        os.makedirs(os.path.dirname(out_p), exist_ok=True)
        with open(out_p, "wb") as f:
            f.write(img)
        used_kb = ((next_cluster - 2) * SECTOR_SIZE) // 1024
        print(f"Created {out_p} ({len(ordered_files)} files, {used_kb} KB data used / 1423 KB)")


def main():
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    parser = argparse.ArgumentParser(description="Build 1.44 MB FAT12 floppy image for RUTHWIN OS")
    parser.add_argument(
        "-o", "--output",
        action="append",
        help="Output .flp path(s). Defaults to gmuos.flp and gmuos.week9-10-complete.flp",
    )
    args = parser.parse_args()
    outputs = args.output or [
        os.path.join(repo_root, "disk_images", "gmuos.flp"),
        os.path.join(repo_root, "disk_images", "gmuos.week9-10-complete.flp"),
    ]
    build_floppy(repo_root, outputs)


if __name__ == "__main__":
    main()
