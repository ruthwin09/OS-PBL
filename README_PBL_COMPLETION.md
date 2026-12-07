# RUTHWIN OS (GMU OS 0.1) - OS PBL Completion & Technical Guide

**Base OS**: MikeOS 4.7.0 (16-bit real-mode x86; original sources preserved in `upstream_original/` under `doc/LICENSE.TXT`)  
**Institution**: GM University, Davanagere (2026)  
**Target Media**: 1.44 MB FAT12 Floppy (`disk_images/gmuos.flp` & `disk_images/gmuos.week9-10-complete.flp`)

---

## 1. System Architecture

```mermaid
flowchart LR
    subgraph Host["Host Machine (Python 3)"]
        YTD["ytube_bridge.py (yt-dlp / ffmpeg / OpenCV + CDP Router)"]
        CHR["chrome_bridge.py (Headless Google Chrome CDP)"]
        CAM["webcam_streamer.py"]
        TEST["tests/test_lab.py"]
    end

    subgraph Guest["QEMU i386 (16-bit Real Mode Segment 0x2000)"]
        BOOT["bootload.asm (512B FAT12 Boot Sector)"]
        KERN["kernel.asm (Main Menu + 0x0003..0x00D2 Syscalls)"]
        CLI["cli.asm (RUTHWIN> Shell + lab/ytube/chrome hooks)"]
        YT["YTUBE.APP (Live YouTube Search + Mode 13h Player)"]
        CH["CHROME.APP (Real Internet Google Chrome Client)"]
        LAB["LAB.BIN (16-bit C Command Lab Weeks 1-10)"]
        WEC["CAMERA.BIN / PIKACHU.BIN / SHUTTLE.BIN"]
        FAT12["FAT12 RootFS + YTDEMO.DAT + LABNOTE.TXT"]
    end

    BOOT --> KERN
    KERN --> CLI
    KERN --> YT
    KERN --> CH
    KERN --> LAB
    YTD <-->|"TCP 23456 <-> COM1 0x3F8 ('YT' Framed Protocol)"| YT
    YTD <-->|"TCP 23456 <-> COM1 0x3F8 (0x10..0x13 CDP)"| CH
    YTD -.-> CHR
    CAM -->|"TCP 12345 <-> COM1 0x3F8 (VGA Text Cells)"| WEC
    YT -->|"Fallback Clip"| FAT12
    LAB -->|"0021h/0096h/009Fh/00A2h/0042h"| FAT12
    TEST -.->|"COM1 Output Verification"| LAB
```

### Memory Map (`Segment 0x2000` + Extended Conventional Segments)

| Region | Address | Purpose |
| :--- | :--- | :--- |
| Kernel + CLI | `0x2000:0000` - `0x2000:5FFF` (24 KiB limit) | `KERNEL.BIN` + MikeOS API vectors + `RUTHWIN>` CLI |
| Kernel Disk Buffer | `0x2000:6000` - `0x2000:7FFF` (8 KiB) | FAT12 sector & cluster scratch buffer |
| External App Slot | `0x2000:8000` - `0x2000:FFFF` (32 KiB) | Loaded `.BIN` / `.APP` apps (`LAB.BIN`, `YTUBE.APP`, `PIKACHU.BIN`) |
| YTUBE Backbuffer | `0x3000:0000` - `0x3000:F9FF` (64,000 B) | Off-screen `320x200x256` Mode 13h framebuffer (`VGA 0xA000`) |
| YTUBE Packet RX | `0x4000:0000` - `0x4000:FBF4` (64,500 B) | COM1 incoming RLE video / palette / PCM packet buffer |

---

## 2. How to Build (Single Command per Platform)

All three build flows assemble the bootloader (`source/bootload/bootload.asm`), kernel (`source/kernel.asm`), NASM apps (`programs/*.asm`, emitting `YTUBE.APP` + `*.bin`), compile the 16-bit C programs (`c_src/examples/*.c` -> `GMUINFO.BIN`, `LEAPYEAR.BIN`, `LAB.BIN`), and pack both 1.44 MB FAT12 images via `tools/mkfloppy.py` without requiring admin/root mount privileges.

### Windows
```bat
build-gmu-win.bat
```
*Requirements*: `nasm.exe` (`C:\msys64\usr\bin\nasm.exe` or on `PATH`), `python` (`C:\Python314\python.exe` or on `PATH`), and optionally MSYS2 UCRT64 `clang.exe` + `ld.lld.exe` (falls back to `c_src\prebuilt\*.BIN` if absent).

### Linux / WSL
```sh
sh ./build-gmu-linux.sh
# or ./build-linux.sh (auto-delegates to rootless build when non-root)
```
*Requirements*: `nasm`, `python3`, `gcc` (with `-m16` support) or `clang` + `ld` / `ld.lld`.

### macOS
```sh
sh ./build-macos.sh
```
*Requirements*: Homebrew `nasm`, `python3`, and optionally `llvm`/`clang` (`--target=i386-unknown-elf`).

---

## 3. How to Run & Verify

### Standard QEMU Boot
```bat
C:\msys64\ucrt64\bin\qemu-system-i386.exe -fda disk_images\gmuos.week9-10-complete.flp -audiodev dsound,id=snd -device sb16,audiodev=snd -machine pcspk-audiodev=snd -boot a
```
*(Linux/macOS: replace `qemu-system-i386.exe` with `qemu-system-i386` and `-audiodev sdl,id=snd` or `-audiodev pa,id=snd`.)*

### Launch Unified Internet Bridge (Live YouTube + Real Google Chrome)
- **Windows**:
  ```bat
  start_ytube.bat
  REM or:
  start_chrome.bat
  ```
  - Inside **YTUBE Video Player** (`YTUBE.APP`): press **`S`** to search real live YouTube over the internet, **`Up/Down` + `Enter`** to stream video + audio, **`Space`** pause/resume, **`O`** offline demo (`YTDEMO.DAT`), **`Q`** back.
  - Inside **CHROME Web Browser** (`CHROME.APP`, menu option 5 or CLI `chrome`): opens live **`https://www.google.com`** via host headless Google Chrome CDP (`chrome_bridge.py`). Use **`G`** to enter any URL or search query (`wikipedia.org`, `youtube.com`, etc.), **Arrow keys** to move cursor, **`Enter`** to click, **`T`** to type text into inputs, **`W`/`S`** to scroll, **`B`** Back, **`R`** Reload, **`Q`** Quit.
- **Linux / macOS**:
  ```sh
  ./start_ytube.sh
  # or ./start_chrome.sh
  ```

### Automated Command Lab Verification (`tests/test_lab.py`)
```sh
python tests/test_lab.py
```
Boots QEMU headless, enters `COMMAND LAB`, runs `lab help` and `lab all` via keyboard automation, captures COM1 serial output, and asserts all 53 expected markers across Weeks 1–10 (`[LAB_ALL_START]` .. `[LAB_ALL_COMPLETE]`).

---

## 4. Command Lab (Weeks 1–10) Curriculum Table

> **Assumed Curriculum Note**: Because the project specification left the week-wise syllabus list blank, Weeks 1–10 use the standard OS Laboratory progression below (accessible via Main Menu option **3. COMMAND LAB (Weeks 1-10)** or CLI commands `lab`, `lab help`, `lab week <1..10>`, `lab run <cmd>`, `lab all`).

| Week | Topic | Commands Implemented | Execution Mode | Notes / Syscalls Used |
| :--- | :--- | :--- | :--- | :--- |
| **Week 1** | Basic Shell | `ls`, `cd`, `pwd`, `cat`, `echo`, `clear` | **Real FAT12/BIOS** (`ls`, `cat`, `echo`, `clear`) + Virtual CWD (`cd`, `pwd`) | `0042h` `os_get_file_list`, `0021h` `os_load_file`, `0003h`, `0009h` |
| **Week 2** | File Operations | `touch`, `cp`, `mv`, `rm`, `mkdir` | **Real FAT12** (`touch`, `cp`, `mv`, `rm`) + Simulated (`mkdir`) | `0099h` `os_file_exists`, `0096h` `os_write_file`, `00A2h` `os_rename_file`, `009Fh` `os_remove_file` |
| **Week 3** | Permissions & File Info | `chmod`, `wc`, `head`, `tail` | **Real FAT12** (`wc`, `head`, `tail`) + Simulated (`chmod`) | Line/word/byte analysis via `0021h`; POSIX bitmask explained over FAT12 |
| **Week 4** | Text Processing | `grep`, `sort`, `uniq` | **Real FAT12 Text Pipeline** | In-RAM line splitting + search/lexicographic sort on real `LABNOTE.TXT` |
| **Week 5** | Process Basics | `ps`, `kill`, `sleep`, `fork` (`fork/exec`) | **Real PIT Sleep** (`sleep`) + Simulated PCB (`ps`, `kill`, `fork`) | `0024h` `os_pause` + cooperative PCB state transitions |
| **Week 6** | CPU Scheduling | `fcfs`, `sjf`, `rr` | **In-OS C Simulator** | ASCII Gantt charts + integer fixed-point Avg WT / Avg TAT |
| **Week 7** | Synchronisation | `prodcons`, `sem` | **In-OS C Simulator** | Bounded 4-slot buffer trace (`empty`/`full`/`mutex`) + Dijkstra P/V trace |
| **Week 8** | Deadlock | `banker`, `wfg` | **In-OS C Simulator** | 5x3 Banker's safety sequence `<P1 -> P3 -> P0 -> P2 -> P4>` + DFS cycle check |
| **Week 9** | Memory Management | `paging`, `fifo`, `lru`, `opt` | **In-OS C Simulator** | Page table frame/offset translation + 3-frame hit/fault trace |
| **Week 10** | File Systems & Disk | `fsinfo`, `diskfcfs`, `sstf`, `scan` | **Real FAT12 Info** (`fsinfo`) + Disk Arm Simulators | Live root slot usage + seek distances (`FCFS=640`, `SSTF=236`, `SCAN=331`) |

---

## 5. Legacy OS Features Preserved
- **Weeks 1–10 Kernel Base**: Custom welcome/menu flow, `RUTHWIN>` prompt, `DIR` pager, `DEL` kernel guard, `TEAM` info, `GMUINFO.BIN`, `LEAPYEAR.BIN`, `SHUTTLE.BIN`, `CAMERA.BIN` (full 16-color VGA webcam streamer via `webcam_streamer.py`), and `PIKACHU.BIN` (11,025 Hz SB16 DMA audio).
- **Upstream Attribution**: All original MikeOS 4.7.0 files, license (`doc/LICENSE.TXT`), and `upstream_original/` backup directory remain intact.

---

## 6. Known 16-Bit Real-Mode Limitations
1. **Networking & Video Codecs (`YTUBE.APP`)**: 8086 real mode has no TCP/IP NIC stack or H.264/AAC decoder within a 64 KiB segment, so `ytube_bridge.py` performs stream fetching/transcoding on the host and sends `320x200` 256-color RLE frames + `4000 Hz` 8-bit PCM over COM1 (`doc/PROTOCOL.md`). Host `ffmpeg` and `yt-dlp` are optional (falls back cleanly to OpenCV local files, built-in 5 live procedural channels, or offline `YTDEMO.DAT`).
2. **Audio Playback**: Live bridged streams approximate `4000 Hz` PCM pitch via PIT Channel 2 PC speaker zero-crossing estimation (avoiding COM1/ISA DMA contention); pre-rendered `PIKACHU.BIN` continues to use true 8-bit SB16 DMA playback.
3. **Flat FAT12 Root Directory**: MikeOS 4.7.0 only resolves 8.3 root directory entries (max 224 entries, no subdirectory traversal or UNIX `rwx` permission bits), so `cd`/`pwd`/`mkdir`/`chmod` honestly model those semantics cleanly in RAM while `ls`, `cat`, `touch`, `cp`, `mv`, `rm`, `wc`, `head`, `tail`, `grep`, `sort`, `uniq`, and `fsinfo` operate on real FAT12 sectors.
4. **No Preemptive Multitasking or Hardware MMU**: Real-mode x86 executes one 32 KiB `.BIN`/`.APP` at `0x2000:8000` at a time, so `ps`/`kill`/`fork`, CPU scheduling, synchronisation, deadlock, paging, and disk scheduling run as deterministic interactive C simulators inside `LAB.BIN`.
