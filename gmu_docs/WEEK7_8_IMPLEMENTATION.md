# RUTHWIN OS — Week 7 and Week 8 implementation

## Week 7: DIR listing enhancement

`source/features/cli.asm` now labels the `DIR` output as **RUTHWIN OS - DIRECTORY LISTING** and prints **Files listed: N** after the listing finishes (or when the user exits paging with Esc). The counter increments only for entries that pass the existing display filters and are actually sent to `dir_entry_dump`.

The flow connects the CLI to the FAT12 disk routines:

1. `DIR` dispatches to `dir_list` in `source/features/cli.asm`.
2. `dir_list` calls `disk_read_root_dir` from `source/features/disk.asm`.
3. The CLI filters directory/volume/LFN/deleted/invalid entries, prints each accepted entry through `dir_entry_dump`, and increments `dir_file_count`.
4. The final count is converted with `os_int_to_string` and displayed.

The existing 20-entry paging behavior is retained. If Esc is pressed during paging, the summary says **Files listed** to reflect the entries displayed so far.

## Week 8: C wrapper for the OS file-list service

The kernel already exposes `os_get_file_list` at API vector **0x0042** (`source/kernel.asm`), implemented in `source/features/disk.asm`. This week exposes that existing service to C; it does not add or move a kernel vector.

`c_src/include/gmuos.h` adds:

- `GMU_OS_GET_FILE_LIST` (`0x0042`)
- `gmu_get_file_list(char *buffer)`

The wrapper passes the 16-bit program-segment offset of `buffer` in AX and calls the API vector through BX. It converts the returned carry flag to a C status byte. MikeOS 4.7.0's implementation initializes and uses a 1024-byte list buffer internally, so the caller supplies at least 1024 bytes. On success, the service returns comma-separated 8.3 filenames.

`c_src/examples/gmuinfo.c` retains the Week 6 SYSINFO screen, then shows a second **WEEK 8 C API** screen. It calls `gmu_get_file_list`, prints the returned filenames in rows, and displays the count. This demonstrates the C wrapper crossing the API boundary into the OS disk routine.

## Windows build and controlled-image test

From the project directory in CMD, compile and link the updated C app with the installed MSYS2 Clang/LLD:

```cmd
clang --target=i386-unknown-elf -m16 -march=i386 -ffreestanding -fno-pic -fno-pie -fno-stack-protector -fno-asynchronous-unwind-tables -fomit-frame-pointer -Os -nostdlib -Wall -Wextra -Ic_src/include -c c_src/examples/gmuinfo.c -o c_src/build/gmuinfo.o
ld.lld -m elf_i386 -T c_src/gmu16.ld -o c_src/build/GMUINFO.BIN c_src/build/gmuinfo.o
copy /Y c_src/build/GMUINFO.BIN c_src/prebuilt/GMUINFO.BIN
copy /Y c_src/build/GMUINFO.BIN programs/GMUINFO.BIN
```

Before running `build-gmu-win.bat`, preserve the current image (the Week 6 checkpoint remains unchanged):

```cmd
if not exist disk_images\gmuos.before-week7-8.flp copy /Y disk_images\gmuos.flp disk_images\gmuos.before-week7-8.flp
build-gmu-win.bat
if not exist disk_images\gmuos.week7-8-test.flp copy /Y disk_images\gmuos.flp disk_images\gmuos.week7-8-test.flp
```

Boot the controlled test image:

```cmd
qemu-system-i386 -m 16 -drive file=disk_images\gmuos.week7-8-test.flp,format=raw,if=floppy
```

Demonstrate `DIR` (heading and count), then run `GMUINFO` and advance from SYSINFO to the Week 8 screen. Verify that the C app displays filenames and a count returned by API 0x0042.
