# RUTHWIN OS — PBL Final Project Delivery Report

**Course**: UE25CS2304 Operating System PBL  
**System Name**: RUTHWIN OS (GMU OS 0.1 / MikeOS 4.7.0 16-bit Real-Mode x86 Derivative)  
**Shell Prompt**: `RUTHWIN> `  
**Status**: All Milestones (Weeks 1–10) + Extra Subsystems Fully Implemented & Verified  

---

## 1. Overall Milestone Progress Table (Weeks 1 – 10)

| Week | Milestone Requirement | Implemented Feature | Primary Files | Verification Status |
| :---: | :--- | :--- | :--- | :---: |
| **W1** | Base OS Boot & Welcome | Real-mode bootloader, kernel setup, welcome dialog | `source/bootload/bootload.bin`, `source/kernel.asm` | **Verified** |
| **W2** | Custom CLI Prompt | Team shell prompt `RUTHWIN> ` | `source/features/cli.asm` | **Verified** |
| **W3** | HELP System | Custom help reference cataloging all commands | `source/features/cli.asm` | **Verified** |
| **W4** | New CLI Command | `TEAM` command + PC speaker `PIKACHU` sound command | `source/features/cli.asm` | **Verified** |
| **W5** | C Application | 16-bit C app compiled with Clang/LLD without Linux/WSL (`GMUINFO.BIN`) | `c_src/examples/gmuinfo.c`, `c_src/include/gmuos.h` | **Verified** |
| **W6** | Richer SYSINFO | C-to-OS API wrappers for time, date, version, memory offset | `c_src/examples/gmuinfo.c`, `c_src/include/gmuos.h` | **Verified** |
| **W7** | Enhanced File Listing | `DIR` header banner, 3-column layout, file count footer | `source/features/cli.asm` | **Verified** |
| **W8** | New OS API Wrapper | `gmu_get_file_list()` (API Vector `0x0042`) integrated into C app | `c_src/include/gmuos.h`, `c_src/examples/gmuinfo.c` | **Verified** |
| **W9** | File Behavior & Protection | 1. `STAT <file>`: metadata, cluster math (512B/cluster), FAT integrity.<br>2. System Protection: `DEL KERNEL.BIN` blocked with access denied warning. | `source/features/cli.asm`, `source/features/disk.asm` | **Verified** |
| **W10** | Team Subsystem Extension | Dynamic VGA UI Theme Switcher (`COLOR [0..5]`) using BIOS `int 10h, ah=6` full-screen scroll with prompt preservation | `source/features/cli.asm` | **Verified** |
| **Bonus 1** | Retro Arcade Game | **Space Shuttle Defender** (`SHUTTLE.BIN` or `GAME`): full real-mode arcade shooter with player shuttle, alien waves, lasers, lives, and PC speaker audio | `programs/shuttle.asm`, `programs/SHUTTLE.BIN` | **Verified** |
| **Bonus 2** | Live Webcam Streaming | **Retro Low-Res Webcam** (`CAMERA.BIN` + `webcam_streamer.py`): streams 80x23 ASCII/pixel grid from host webcam via QEMU COM1 (`0x3F8`) with live palette switching | `programs/camera.asm`, `webcam_streamer.py`, `start_camera.bat` | **Verified** |

---

## 2. Week 9 & 10 Technical Details

### Week 9: File-Management Behavior & Protection
- **System File Protection Guard**:
  In `del_file`, prior to deleting a root directory entry or freeing FAT clusters, the target filename is compared against `'KERNEL'` using `os_string_strincmp`.
  - **Output on `DEL KERNEL.BIN`**:
    ```text
    Access denied: System protected file cannot be deleted!
    ```
- **Deep File Inspection (`STAT <file>`)**:
  - Validates entry in FAT12 root directory via `os_get_file_size`.
  - Computes allocated 512-byte disk sectors:
    $$\text{Sectors} = \left\lfloor \frac{\text{FileSize} + 511}{512} \right\rfloor$$
  - Reports status and FAT integrity.
  - **Expected Output (`STAT KERNEL.BIN`)**:
    ```text
    --- FILE INFORMATION REPORT ---
    File Name   : KERNEL.BIN
    File Size   : 21769 bytes
    Disk Space  : 43 sector(s) (512B/cluster)
    File Status : Valid FAT12 file (Integrity Verified)
    ```

### Week 10: Dynamic VGA UI Palette Switcher (`COLOR [0..5]`)
- Command `COLOR` invokes BIOS video interrupt service `int 10h, ah=6`:
  - `COLOR 0`: Standard Monochrome (attribute `0x07`)
  - `COLOR 1`: Matrix CRT (Bright Green, attribute `0x0A`)
  - `COLOR 2`: Amber CRT (Bright Yellow/Amber, attribute `0x0E`)
  - `COLOR 3`: Turbo C / DOS Blue (Bright White on Blue, attribute `0x1F`)
  - `COLOR 4`: Synthwave Purple (attribute `0x5F`)
  - `COLOR 5`: Cyan Terminal (attribute `0x3F`)
- Calling `COLOR` without parameters displays an interactive theme menu:
  ```text
  COLOR [0-5]: 0=Mono 1=Green 2=Amber 3=Blue 4=Purple 5=Cyan
  ```

---

## 3. Bonus Subsystems

### 1. Space Shuttle Defender (`SHUTTLE.BIN`)
- **Direct VGA Text Buffer (`0xB800:0000`) Rendering**: Smooth 30+ FPS arcade performance.
- **Controls**:
  - `[<- ->]` or `[A/D]`: Steer space shuttle (`^`, `/M\`).
  - `[SPACE]`: Fire yellow laser missiles.
  - `[ESC]`: Clean exit back to `RUTHWIN>` shell.
- **Features**: 8 alien invaders (Scouts `<#>`, Cruisers `{*}`) and Asteroids `(O)`, falling bombs (`v`), 3 player lives, progressive waves with speed acceleration, and PC speaker laser/explosion sound effects.

### 2. Live Low-Res Webcam Streaming (`CAMERA.BIN`)
- **Host-to-Guest Bridge**: `webcam_streamer.py` captures the Windows webcam using OpenCV, applies CLAHE contrast equalization, flips horizontally, downsamples to an 80×23 ASCII grid (`" .:-=+*#%@"`), and streams over QEMU's virtual serial port COM1 (`0x3F8`).
- **Real-Time Palette Switching**:
  - Press `1`: Green Matrix CRT
  - Press `2`: Vintage Amber CRT
  - Press `3`: Sci-Fi Cyan
  - Press `ESC` or `Q`: Return to shell.

---

## 4. Quick Execution Guide

All components are pre-compiled and injected into the floppy disk image `disk_images/gmuos.week9-10-complete.flp`.

### Standard OS Session (Shell, C Apps, Games)
In the project directory, run:
```cmd
run
```
*(or run `C:\msys64\ucrt64\bin\qemu-system-i386.exe -fda disk_images\gmuos.week9-10-complete.flp -boot a`)*

### Webcam Streaming Session
In the project directory, run:
```cmd
start_camera
```
*(launches the Python webcam bridge and starts QEMU with COM1 enabled)*

---

## 5. Verified Command Reference in RUTHWIN OS

| Command | Action |
| :--- | :--- |
| `HELP` | Catalog of all available shell commands |
| `TEAM` | Displays course information and team identity |
| `PIKACHU` | Plays 8-bit PC speaker audio sound sample |
| `DIR` / `LS` | Enhanced 3-column directory listing with footer count |
| `STAT <file>` | File metadata, byte size, cluster count, and integrity status |
| `DEL <file>` | Deletes file (with protection guard against `KERNEL.BIN`) |
| `COLOR [0-5]` | Real-time VGA color theme switcher |
| `GMUINFO` | Student 16-bit C application (Week 5–8 C API integration) |
| `SHUTTLE` / `GAME` | Retro Space Shuttle Defender arcade shooting game |
| `CAMERA` | Live 80x23 pixelated webcam feed from host via COM1 |
| `CLS` | Clears the terminal screen |
| `EXIT` | Reboots or exits shell |
