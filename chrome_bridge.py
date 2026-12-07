#!/usr/bin/env python3
"""
RUTHWIN OS - Real Internet Chrome Browser Bridge (chrome_bridge.py)
Runs real headless Google Chrome / Edge on the host via DevTools Protocol (CDP),
renders live websites, converts 960x504 viewport frames into 320x168 256-color
VGA RLE packets, and forwards keyboard/URL/click/scroll inputs from CHROME.APP
over QEMU COM1 serial (or directly shares the unified bridge on port 23456).
"""

import argparse
import base64
import io
import json
import os
import shutil
import socket
import struct
import subprocess
import tempfile
import time
import urllib.parse
import urllib.request
import numpy as np
from PIL import Image
import websockets.sync.client as ws_client

HOST = "127.0.0.1"
PORT = 23456

MAGIC = b"YT"
PKT_PALETTE = 0x04
PKT_FRAME_RLE = 0x05
PKT_ERROR = 0x09

# Browser Protocol Commands & Packets (0x10..0x1F)
CMD_BROWSE_URL = 0x10
CMD_BROWSER_INPUT = 0x11
PKT_BROWSER_META = 0x12
CMD_BROWSER_TYPE = 0x13

VIEW_W = 320
VIEW_H = 168
CHROME_W = 960
CHROME_H = 504


def build_vga_palette():
    pal_8bit = []
    for r in range(6):
        for g in range(6):
            for b in range(6):
                pal_8bit.append((r * 51, g * 51, b * 51))
    for i in range(40):
        v = int(i * 255 / 39)
        pal_8bit.append((v, v, v))
    pal_8bit = np.array(pal_8bit, dtype=np.uint8)
    return (pal_8bit >> 2).astype(np.uint8).tobytes()


PAL_6BIT_BYTES = build_vga_palette()


def rgb_to_vga_indices(rgb_frame):
    r_idx = (rgb_frame[:, :, 0].astype(np.uint16) * 5 + 127) // 255
    g_idx = (rgb_frame[:, :, 1].astype(np.uint16) * 5 + 127) // 255
    b_idx = (rgb_frame[:, :, 2].astype(np.uint16) * 5 + 127) // 255
    return (r_idx * 36 + g_idx * 6 + b_idx).astype(np.uint8)


def rle_encode(flat_pixels):
    arr = np.asarray(flat_pixels, dtype=np.uint8).ravel()
    if len(arr) == 0:
        return b""
    diff_idx = np.flatnonzero(arr[1:] != arr[:-1]) + 1
    starts = np.concatenate(([0], diff_idx))
    ends = np.concatenate((diff_idx, [len(arr)]))
    out = bytearray()
    for length, val in zip(ends - starts, arr[starts]):
        v = int(val)
        n = int(length)
        while n > 255:
            out.append(255)
            out.append(v)
            n -= 255
        if n > 0:
            out.append(n)
            out.append(v)
    return bytes(out)


def encode_safe_rle(idx_frame):
    rle = rle_encode(idx_frame)
    if len(rle) > 58000:
        small = np.array(idx_frame, dtype=np.uint8, copy=True)
        small[:, 1::2] = small[:, ::2]
        rle = rle_encode(small)
    return rle


def make_packet(pkt_type, payload=b""):
    header = struct.pack("<BH", pkt_type, len(payload))
    chk = 0
    for b in header:
        chk ^= b
    for b in payload:
        chk ^= b
    return MAGIC + header + payload + bytes([chk & 0xFF])


def recv_exact(sock, n):
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise ConnectionResetError("EOF from QEMU")
        buf.extend(chunk)
    return bytes(buf)


def recv_packet(sock, timeout=0.2):
    sock.settimeout(timeout)
    try:
        while True:
            b0 = sock.recv(1)
            if not b0:
                raise ConnectionResetError("EOF from QEMU")
            if b0 == b"Y":
                break
        b1 = recv_exact(sock, 1)
        if b1 != b"T":
            return None
        hdr = recv_exact(sock, 3)
        pkt_type, length = struct.unpack("<BH", hdr)
        payload = recv_exact(sock, length) if length > 0 else b""
        chk = recv_exact(sock, 1)
        calc = 0
        for b in hdr:
            calc ^= b
        for b in payload:
            calc ^= b
        if (calc & 0xFF) != chk[0]:
            return None
        return (pkt_type, payload)
    except socket.timeout:
        return None
    finally:
        sock.settimeout(10.0)


def find_browser_exe():
    candidates = [
        shutil.which("chrome"),
        shutil.which("google-chrome"),
        shutil.which("chromium"),
        shutil.which("chromium-browser"),
        r"C:\Program Files\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    ]
    for path in candidates:
        if path and os.path.exists(path):
            return path
    return None


def find_free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def normalize_url_or_search(raw_text):
    q = (raw_text or "").strip()
    if not q:
        return "https://www.google.com"
    if q.startswith("http://") or q.startswith("https://"):
        return q
    if " " not in q and "." in q:
        return "https://" + q
    return "https://www.google.com/search?q=" + urllib.parse.quote_plus(q)


class ChromeBridgeSession:
    """Manages one headless real Chrome instance controlled via CDP."""

    def __init__(self):
        self.proc = None
        self.ws = None
        self.tmp_dir = None
        self.msg_id = 0
        self.palette_sent = False
        self.cdp_port = None

    def ensure_started(self):
        if self.ws is not None and self.proc is not None and self.proc.poll() is None:
            return
        exe = find_browser_exe()
        if not exe:
            raise RuntimeError("No Chrome/Edge executable found on host")
        self.cdp_port = find_free_port()
        self.tmp_dir = tempfile.mkdtemp(prefix="ruthwin_chrome_")
        cmd = [
            exe,
            "--headless=new",
            "--disable-gpu",
            "--no-first-run",
            "--no-default-browser-check",
            f"--remote-debugging-port={self.cdp_port}",
            f"--window-size={CHROME_W},{CHROME_H + 80}",
            f"--user-data-dir={self.tmp_dir}",
            "about:blank",
        ]
        print(f"[CHROME] Launching headless browser: {os.path.basename(exe)}")
        self.proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

        ws_url = None
        for _ in range(40):
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{self.cdp_port}/json", timeout=1) as resp:
                    pages = json.loads(resp.read().decode("utf-8"))
                    for pg in pages:
                        if pg.get("type") == "page" and pg.get("webSocketDebuggerUrl"):
                            ws_url = pg["webSocketDebuggerUrl"]
                            break
                    if ws_url:
                        break
            except Exception:
                time.sleep(0.25)

        if not ws_url:
            raise RuntimeError("Timed out waiting for Chrome DevTools JSON endpoint")
        self.ws = ws_client.connect(ws_url, max_size=32 * 1024 * 1024)
        self.cdp("Page.enable")
        self.cdp("Emulation.setDeviceMetricsOverride", {
            "width": CHROME_W,
            "height": CHROME_H,
            "deviceScaleFactor": 1,
            "mobile": False,
        })

    def cdp(self, method, params=None):
        self.msg_id += 1
        cur_id = self.msg_id
        payload = {"id": cur_id, "method": method, "params": params or {}}
        self.ws.send(json.dumps(payload))
        deadline = time.time() + 15.0
        while time.time() < deadline:
            raw = self.ws.recv()
            msg = json.loads(raw)
            if msg.get("id") == cur_id:
                return msg.get("result", {})
        raise TimeoutError(f"CDP timeout on {method}")

    def navigate(self, url_or_query):
        self.ensure_started()
        url = normalize_url_or_search(url_or_query)
        print(f"[CHROME] Navigating: {url}")
        self.cdp("Page.navigate", {"url": url})
        time.sleep(1.6)
        return self.capture_view()

    def handle_input(self, action_bytes):
        self.ensure_started()
        if not action_bytes:
            return self.capture_view()
        act = chr(action_bytes[0])
        if act == "c" and len(action_bytes) >= 5:
            gx, gy = struct.unpack("<HH", action_bytes[1:5])
            cx = int(max(0, min(VIEW_W - 1, gx)) * (CHROME_W / VIEW_W))
            cy = int(max(0, min(VIEW_H - 1, gy)) * (CHROME_H / VIEW_H))
            print(f"[CHROME] Click guest=({gx},{gy}) -> chrome=({cx},{cy})")
            for mtype in ("mouseMoved", "mousePressed", "mouseReleased"):
                self.cdp("Input.dispatchMouseEvent", {
                    "type": mtype,
                    "x": cx,
                    "y": cy,
                    "button": "left",
                    "clickCount": 1,
                })
            time.sleep(1.0)
        elif act == "d":
            self.cdp("Input.dispatchMouseEvent", {
                "type": "mouseWheel", "x": CHROME_W // 2, "y": CHROME_H // 2,
                "deltaX": 0, "deltaY": 320,
            })
            time.sleep(0.4)
        elif act == "u":
            self.cdp("Input.dispatchMouseEvent", {
                "type": "mouseWheel", "x": CHROME_W // 2, "y": CHROME_H // 2,
                "deltaX": 0, "deltaY": -320,
            })
            time.sleep(0.4)
        elif act == "b":
            self.cdp("Runtime.evaluate", {"expression": "history.back()"})
            time.sleep(1.0)
        elif act == "r":
            self.cdp("Page.reload")
            time.sleep(1.2)
        return self.capture_view()

    def handle_type(self, text_bytes):
        self.ensure_started()
        text = text_bytes.decode("ascii", "ignore")
        print(f"[CHROME] Typing text + Enter: {text!r}")
        if text:
            self.cdp("Input.insertText", {"text": text})
        for et in ("rawKeyDown", "char", "keyUp"):
            self.cdp("Input.dispatchKeyEvent", {
                "type": et,
                "key": "Enter",
                "code": "Enter",
                "windowsVirtualKeyCode": 13,
                "nativeVirtualKeyCode": 13,
            })
        time.sleep(1.3)
        return self.capture_view()

    def capture_view(self):
        meta = self.cdp("Runtime.evaluate", {
            "expression": "document.title + '\\n' + location.href",
            "returnByValue": True,
        })
        raw_meta = str(meta.get("result", {}).get("value", "Chrome\\nabout:blank"))
        parts = raw_meta.split("\n", 1)
        title = parts[0].strip()[:36] or "RUTHWIN Chrome"
        cur_url = (parts[1].strip() if len(parts) > 1 else "")[:60]

        shot = self.cdp("Page.captureScreenshot", {"format": "png"})
        png_bytes = base64.b64decode(shot["data"])
        img = Image.open(io.BytesIO(png_bytes)).convert("RGB")
        img = img.resize((VIEW_W, VIEW_H), Image.Resampling.LANCZOS)
        rgb = np.asarray(img, dtype=np.uint8)
        idx = rgb_to_vga_indices(rgb)
        rle = encode_safe_rle(idx)
        return title, cur_url, rle

    def send_view_packets(self, sock, title, cur_url, rle):
        if not self.palette_sent:
            sock.sendall(make_packet(PKT_PALETTE, PAL_6BIT_BYTES))
            self.palette_sent = True
        meta_bytes = f"{cur_url}".encode("ascii", "replace")[:64]
        sock.sendall(make_packet(PKT_BROWSER_META, meta_bytes))
        sock.sendall(make_packet(PKT_FRAME_RLE, rle))
        print(f"[CHROME] Sent view ({len(rle)}B RLE): {title} | {cur_url}")

    def close(self):
        try:
            if self.ws:
                self.ws.close()
        except Exception:
            pass
        self.ws = None
        if self.proc:
            try:
                self.proc.terminate()
                self.proc.wait(timeout=3)
            except Exception:
                pass
        self.proc = None
        if self.tmp_dir and os.path.isdir(self.tmp_dir):
            shutil.rmtree(self.tmp_dir, ignore_errors=True)


def main():
    parser = argparse.ArgumentParser(description="RUTHWIN OS Real Chrome Bridge")
    parser.add_argument("--port", type=int, default=PORT, help="QEMU COM1 TCP port (default 23456)")
    args = parser.parse_args()

    print("=" * 64)
    print("       RUTHWIN OS - GOOGLE CHROME HOST BRIDGE (COM1 CDP)")
    print("=" * 64)
    exe = find_browser_exe()
    print(f"  Browser detected: {exe or 'NONE FOUND'}")
    print(f"  Connecting to QEMU COM1 at {HOST}:{args.port} ...")

    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    connected = False
    for attempt in range(60):
        try:
            sock.connect((HOST, args.port))
            connected = True
            print("  -> Connected to QEMU COM1! Waiting for CHROME.APP...\n")
            break
        except Exception:
            time.sleep(0.5)

    if not connected:
        print("[ERROR] Could not connect to QEMU serial port.")
        return

    session = ChromeBridgeSession()
    try:
        while True:
            pkt = recv_packet(sock, timeout=0.2)
            if not pkt:
                continue
            ptype, ppayload = pkt
            try:
                if ptype == CMD_BROWSE_URL:
                    q = ppayload.decode("ascii", "ignore")
                    title, cur_url, rle = session.navigate(q)
                    session.send_view_packets(sock, title, cur_url, rle)
                elif ptype == CMD_BROWSER_INPUT:
                    title, cur_url, rle = session.handle_input(ppayload)
                    session.send_view_packets(sock, title, cur_url, rle)
                elif ptype == CMD_BROWSER_TYPE:
                    title, cur_url, rle = session.handle_type(ppayload)
                    session.send_view_packets(sock, title, cur_url, rle)
            except Exception as exc:
                msg = str(exc).encode("ascii", "replace")[:80]
                print(f"[CHROME] Error: {exc}")
                sock.sendall(make_packet(PKT_ERROR, msg))
    except (KeyboardInterrupt, BrokenPipeError, ConnectionResetError):
        print("\n[CHROME] Disconnected.")
    finally:
        session.close()
        sock.close()


if __name__ == "__main__":
    main()
