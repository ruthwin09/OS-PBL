#!/usr/bin/env python3
"""
Automated headless QEMU verification test for RUTHWIN OS Command Lab (Weeks 1-10).
Boots the floppy image, opens CLI, runs `lab help` and `lab all`, captures COM1
serial output + monitor verification, and asserts expected markers for Weeks 1-10.
"""

import argparse
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time


KEY_MAP = {
    " ": "spc",
    "\n": "ret",
    "-": "minus",
    ".": "dot",
    "/": "slash",
}


def find_qemu():
    for cand in (
        shutil.which("qemu-system-i386"),
        r"C:\msys64\ucrt64\bin\qemu-system-i386.exe",
        "/opt/homebrew/bin/qemu-system-i386",
        "/usr/local/bin/qemu-system-i386",
    ):
        if cand and os.path.exists(cand):
            return cand
    raise FileNotFoundError("qemu-system-i386 executable not found")


def find_free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def send_mon(mon, cmd, delay=0.12):
    mon.sendall((cmd + "\n").encode("ascii"))
    time.sleep(delay)
    mon.settimeout(0.05)
    try:
        while True:
            chunk = mon.recv(4096)
            if not chunk:
                break
    except Exception:
        pass


def type_line(mon, text):
    for ch in text:
        key = KEY_MAP.get(ch, ch.lower())
        send_mon(mon, f"sendkey {key}", 0.06)
    send_mon(mon, "sendkey ret", 0.25)


def run_test(image_path):
    qemu = find_qemu()
    mon_port = find_free_port()

    with tempfile.TemporaryDirectory() as tmpdir:
        serial_log = os.path.join(tmpdir, "lab_serial.log")
        cmd = [
            qemu,
            "-fda", image_path,
            "-serial", f"file:{serial_log}",
            "-monitor", f"tcp:127.0.0.1:{mon_port},server,nowait",
            "-display", "none",
            "-boot", "a",
        ]
        print(f"Booting QEMU: {' '.join(cmd)}")
        qproc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

        mon = None
        for _ in range(30):
            try:
                mon = socket.create_connection(("127.0.0.1", mon_port), timeout=2)
                break
            except Exception:
                time.sleep(0.2)

        if mon is None:
            qproc.kill()
            raise RuntimeError("Could not connect to QEMU monitor")

        try:
            # Wait for welcome dialog
            time.sleep(3.6)
            # Dismiss Welcome dialog -> RUTHWIN OS Main Menu
            send_mon(mon, "sendkey ret", 0.7)

            # Quick check of Menu Option 3 (COMMAND LAB) interactive entry & clean Q exit
            send_mon(mon, "sendkey down", 0.15)  # 2: CLI
            send_mon(mon, "sendkey down", 0.15)  # 3: COMMAND LAB
            send_mon(mon, "sendkey ret", 0.9)
            type_line(mon, "q")
            time.sleep(0.5)

            # Now select Menu Option 2: Command Line (RUTHWIN>)
            send_mon(mon, "sendkey down", 0.15)
            send_mon(mon, "sendkey ret", 0.6)

            # Run `lab help` then `lab all`
            type_line(mon, "lab help")
            time.sleep(0.8)
            type_line(mon, "lab all")

            # Wait up to 25 seconds for [LAB_ALL_COMPLETE] marker in serial log
            deadline = time.time() + 25.0
            output = ""
            while time.time() < deadline:
                if os.path.exists(serial_log):
                    with open(serial_log, "r", encoding="ascii", errors="replace") as f:
                        output = f.read()
                    if "[LAB_ALL_COMPLETE]" in output:
                        break
                time.sleep(0.4)
        finally:
            try:
                send_mon(mon, "quit", 0.15)
                mon.close()
            except Exception:
                pass
            try:
                qproc.wait(timeout=5)
            except Exception:
                qproc.kill()

        if os.path.exists(serial_log):
            with open(serial_log, "r", encoding="ascii", errors="replace") as f:
                output = f.read()

        required_markers = [
            "RUTHWIN OS COMMAND LAB",
            "[LAB_ALL_START]",
            "[WEEK 1]", "[WEEK 1 PASS]",
            "[WEEK 2]", "[WEEK 2 PASS]",
            "[WEEK 3]", "[WEEK 3 PASS]",
            "[WEEK 4]", "[WEEK 4 PASS]",
            "[WEEK 5]", "[WEEK 5 PASS]",
            "[WEEK 6]", "[WEEK 6 PASS]",
            "[WEEK 7]", "[WEEK 7 PASS]",
            "[WEEK 8]", "[WEEK 8 PASS]",
            "[WEEK 9]", "[WEEK 9 PASS]",
            "[WEEK 10]", "[WEEK 10 PASS]",
            "[CMD ls]", "FAT12 Root Files",
            "[CMD cp]", "[CMD mv]", "[CMD rm]",
            "[CMD wc]", "[CMD grep]", "[CMD sort]", "[CMD uniq]",
            "[CMD ps]", "[CMD fork]",
            "[CMD fcfs]", "[CMD sjf]", "[CMD rr]",
            "[CMD prodcons]", "[CMD sem]",
            "[CMD banker]", "SYSTEM SAFE! Sequence: <P1 -> P3 -> P0 -> P2 -> P4>",
            "[CMD wfg]", "CYCLE FOUND! DEADLOCK: P1 -> P2 -> P3 -> P1",
            "[CMD paging]", "[CMD fifo]", "[CMD lru]", "[CMD opt]",
            "[CMD fsinfo]", "[CMD diskfcfs]", "Total Seek Distance = 640",
            "[CMD sstf]", "Total Seek Distance = 236",
            "[CMD scan]",
            "[LAB_ALL_COMPLETE]",
        ]

        missing = [m for m in required_markers if m not in output]
        print(f"Captured {len(output)} bytes from COM1 serial.")
        if missing:
            print("FAIL: Missing expected markers:")
            for m in missing:
                print(f"  - {m}")
            print("\n--- SERIAL LOG EXCERPT ---")
            print(output[-2000:])
            return 1

        print(f"PASS: All {len(required_markers)} Command Lab markers verified across Weeks 1-10!")
        return 0


def main():
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    default_img = os.path.join(repo_root, "disk_images", "gmuos.week9-10-complete.flp")
    parser = argparse.ArgumentParser(description="Verify RUTHWIN OS Command Lab in headless QEMU")
    parser.add_argument("--image", default=default_img, help="Path to floppy image (.flp)")
    args = parser.parse_args()
    sys.exit(run_test(args.image))


if __name__ == "__main__":
    main()
