#!/usr/bin/env python3
"""
RUTHWIN OS - HD Mode 13h Zero-Lag Webcam Streamer Bridge (webcam_streamer.py)
Streams crisp 320x180 256-color (6x7x5 + 25 grays, 4x4 Bayer dithered) video
to CAMERA.BIN over QEMU COM1 (115200 baud) using guest-driven 'F' pull sync so
frames never queue up in TCP/serial buffers (constant 1-frame latency, zero lag).
"""

import argparse
import math
import os
import select
import socket
import struct
import sys
import threading
import time
import numpy as np

from chrome_bridge import (
    PAL_6BIT_BYTES,
    rgb_to_vga_indices,
    encode_frame_smart,
)

try:
    import cv2
    HAS_CV2 = True
except ImportError:
    HAS_CV2 = False

HOST = "127.0.0.1"
PORT = 23456
VIEW_W = 320
VIEW_H = 180

PKT_PALETTE = 1
PKT_FRAME = 2

MODE_NAMES = {
    "M": "Full 235-Color True VGA (Bayer HD)",
    "C": "Vibrant Red-Green-Blue Tri-Color",
    "R": "Crimson Red Shaded HD",
    "G": "Emerald Green Shaded HD",
    "B": "Ocean Blue Shaded HD",
}


def make_cm_packet(pkt_type, payload=b""):
    hdr = struct.pack("<BH", pkt_type, len(payload))
    chk = 0
    for b in hdr:
        chk ^= b
    for b in payload:
        chk ^= b
    return b"CM" + hdr + payload + bytes([chk & 0xFF])


class LatestCameraGrabber:
    """Dedicated background thread that always keeps only the freshest webcam frame."""

    def __init__(self):
        self.cap = None
        self.lock = threading.Lock()
        self.latest_bgr = None
        self.stop_evt = threading.Event()
        self.thread = None
        self.active_idx = -1

    def open(self):
        if not HAS_CV2:
            return False
        backend = cv2.CAP_DSHOW if os.name == "nt" else cv2.CAP_ANY
        best_cap = None
        best_score = -1.0
        best_idx = -1
        best_frame = None

        for idx in (0, 1, 2):
            try:
                cap = cv2.VideoCapture(idx, backend)
                if not cap.isOpened() and backend != cv2.CAP_ANY:
                    cap.release()
                    cap = cv2.VideoCapture(idx)
                if not cap.isOpened():
                    cap.release()
                    continue
                cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
                cap.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
                cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
                cap.set(cv2.CAP_PROP_FPS, 30)
                ret, frame = cap.read()
                if ret and frame is not None:
                    mean_v = float(np.mean(frame))
                    std_v = float(np.std(frame))
                    score = mean_v * (std_v + 1.0)
                    print(f"  [CAMERA] Index {idx}: brightness={mean_v:.1f}, detail={std_v:.1f}")
                    if score > best_score and mean_v > 5.0:
                        if best_cap is not None:
                            best_cap.release()
                        best_cap = cap
                        best_score = score
                        best_idx = idx
                        best_frame = frame
                        continue
                cap.release()
            except Exception:
                pass

        if best_cap is None:
            print("  [CAMERA] No physical webcam available -> HD Simulator active.")
            return False

        self.cap = best_cap
        self.active_idx = best_idx
        self.latest_bgr = best_frame
        self.thread = threading.Thread(target=self._run, daemon=True)
        self.thread.start()
        print(f"  [CAMERA] Active HD webcam locked at index {best_idx} (CAP_DSHOW low-latency thread).")
        return True

    def _run(self):
        while not self.stop_evt.is_set() and self.cap is not None:
            ret, frame = self.cap.read()
            if ret and frame is not None:
                with self.lock:
                    self.latest_bgr = frame
            else:
                time.sleep(0.01)

    def get_latest(self):
        with self.lock:
            return None if self.latest_bgr is None else self.latest_bgr.copy()

    def close(self):
        self.stop_evt.set()
        if self.thread is not None:
            self.thread.join(timeout=1.0)
        if self.cap is not None:
            self.cap.release()
            self.cap = None


def apply_color_filter(rgb, color_mode):
    """Apply crisp color mode transformation in RGB24 space before 235-color VGA mapping."""
    if color_mode == "M":
        return rgb
    if color_mode == "C":
        # Boost channel saturation to accentuate vibrant Red, Green, Blue regions
        f = rgb.astype(np.float32)
        mean = f.mean(axis=2, keepdims=True)
        boosted = np.clip(mean + (f - mean) * 2.1, 0, 255).astype(np.uint8)
        return boosted
    lum = (rgb[:, :, 0].astype(np.float32) * 0.299 +
           rgb[:, :, 1].astype(np.float32) * 0.587 +
           rgb[:, :, 2].astype(np.float32) * 0.114)
    out = np.zeros_like(rgb)
    if color_mode == "R":
        out[:, :, 0] = np.clip(lum * 1.1, 0, 255).astype(np.uint8)
        out[:, :, 1] = np.clip(lum * 0.15, 0, 255).astype(np.uint8)
        out[:, :, 2] = np.clip(lum * 0.15, 0, 255).astype(np.uint8)
    elif color_mode == "G":
        out[:, :, 0] = np.clip(lum * 0.15, 0, 255).astype(np.uint8)
        out[:, :, 1] = np.clip(lum * 1.1, 0, 255).astype(np.uint8)
        out[:, :, 2] = np.clip(lum * 0.15, 0, 255).astype(np.uint8)
    else:  # "B"
        out[:, :, 0] = np.clip(lum * 0.18, 0, 255).astype(np.uint8)
        out[:, :, 1] = np.clip(lum * 0.45, 0, 255).astype(np.uint8)
        out[:, :, 2] = np.clip(lum * 1.15, 0, 255).astype(np.uint8)
    return out


_Y_GRID, _X_GRID = np.mgrid[0:VIEW_H, 0:VIEW_W]


def generate_hd_simulator_rgb(t):
    """Crisp 320x180 colorful gradient + radar wave simulator when no camera is attached."""
    vx = (_X_GRID - 160).astype(np.float32)
    vy = (_Y_GRID - 90).astype(np.float32)
    dist = np.sqrt(vx * vx + vy * vy)
    r = ((np.sin(dist * 0.08 - t * 3.0) + 1.0) * 127.0).astype(np.uint8)
    g = ((np.sin(_X_GRID * 0.03 + t * 2.1) + 1.0) * 127.0).astype(np.uint8)
    b = ((np.cos(_Y_GRID * 0.04 - t * 1.7) + 1.0) * 127.0).astype(np.uint8)
    rgb = np.stack([r, g, b], axis=2)

    # Moving high-contrast white/cyan target reticle
    cx = int(160 + 85 * math.sin(t * 1.4))
    cy = int(90 + 48 * math.cos(t * 1.1))
    mask = ((_X_GRID - cx) ** 2 + (_Y_GRID - cy) ** 2) < 14 ** 2
    rgb[mask] = (255, 255, 255)
    ring = ((_X_GRID - cx) ** 2 + (_Y_GRID - cy) ** 2)
    rgb[(ring >= 196) & (ring <= 324)] = (255, 60, 60)
    return rgb


def main():
    parser = argparse.ArgumentParser(description="RUTHWIN OS HD Zero-Lag Webcam Bridge")
    parser.add_argument("--port", type=int, default=PORT, help="QEMU COM1 TCP port (default 23456)")
    parser.add_argument("--sim", action="store_true", help="Force HD simulator pattern")
    parser.add_argument("--no-preview", action="store_true", help="Disable OpenCV preview window")
    args = parser.parse_args()

    print("=" * 65)
    print("    RUTHWIN OS - HD MODE 13h ZERO-LAG WEBCAM BRIDGE")
    print("=" * 65)

    grabber = LatestCameraGrabber()
    has_cam = False if args.sim else grabber.open()

    print(f"  Connecting to QEMU COM1 at {HOST}:{args.port} ...")
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    connected = False
    for attempt in range(60):
        try:
            sock.connect((HOST, args.port))
            connected = True
            print("  -> Connected to QEMU COM1! Open CAMERA in RUTHWIN OS...\n")
            break
        except Exception:
            if attempt % 5 == 0:
                print(f"  ... waiting for QEMU ({attempt + 1}/60)...")
            time.sleep(0.5)

    if not connected:
        grabber.close()
        print("[ERROR] Could not connect to QEMU serial port.")
        return

    color_mode = "M"
    force_sim = not has_cam
    pal_sent = False
    prev_idx = None
    prev_rgb = None
    frame_num = 0
    t0 = time.monotonic()
    fps_cnt = 0
    fps_t = t0

    try:
        while True:
            # Wait for guest pull trigger ('F') or mode command bytes
            rlist, _, _ = select.select([sock], [], [], 0.05)
            if not rlist:
                if HAS_CV2 and not args.no_preview and has_cam and not force_sim:
                    raw_p = grabber.get_latest()
                    if raw_p is not None:
                        cv2.imshow("RUTHWIN Host Camera Preview", cv2.flip(raw_p, 1))
                        if (cv2.waitKey(1) & 0xFF) in (ord("q"), 27):
                            break
                continue

            data = sock.recv(64)
            if not data:
                raise ConnectionResetError("QEMU disconnected")

            want_frame = False
            for ch in data:
                c = chr(ch)
                if c == "F":
                    want_frame = True
                elif c in MODE_NAMES:
                    color_mode = c
                    prev_idx = None
                    print(f"[CAM] Mode switched -> {MODE_NAMES[c]}")
                elif c == " ":
                    force_sim = not force_sim
                    prev_idx = None
                    print(f"[CAM] Source -> {'Simulator' if force_sim else 'Live Webcam'}")

            if not want_frame:
                continue

            if not pal_sent:
                sock.sendall(make_cm_packet(PKT_PALETTE, PAL_6BIT_BYTES))
                pal_sent = True

            # Grab latest freshest frame (zero queue buildup!)
            raw_bgr = None if force_sim else grabber.get_latest()
            if raw_bgr is not None:
                flipped = cv2.flip(raw_bgr, 1)
                rgb_small = cv2.cvtColor(
                    cv2.resize(flipped, (VIEW_W, VIEW_H), interpolation=cv2.INTER_AREA),
                    cv2.COLOR_BGR2RGB,
                )
                if HAS_CV2 and not args.no_preview:
                    prev_disp = flipped.copy()
                    cv2.putText(prev_disp, f"RUTHWIN HD CAM: {MODE_NAMES[color_mode]}", (12, 28),
                                cv2.FONT_HERSHEY_SIMPLEX, 0.55, (0, 255, 0), 2)
                    cv2.imshow("RUTHWIN Host Camera Preview", prev_disp)
                    k = cv2.waitKey(1) & 0xFF
                    if k in (ord("q"), 27):
                        break
                    elif chr(k).upper() in MODE_NAMES:
                        color_mode = chr(k).upper()
                        prev_idx = None
            else:
                rgb_small = generate_hd_simulator_rgb(time.monotonic() - t0)

            filtered = apply_color_filter(rgb_small, color_mode)
            idx = rgb_to_vga_indices(filtered, dither=True)
            if (frame_num % 30) == 0:
                rle = encode_frame_smart(idx, target_max=12000)
            else:
                rle = encode_frame_smart(idx, prev_idx, filtered, prev_rgb, target_max=9000)
            prev_idx = idx
            prev_rgb = filtered
            frame_num += 1

            sock.sendall(make_cm_packet(PKT_FRAME, rle))

            if frame_num == 1:
                fps_t = time.monotonic()
                fps_cnt = 0
            else:
                fps_cnt += 1
                now = time.monotonic()
                if now - fps_t >= 2.0:
                    fps = fps_cnt / (now - fps_t)
                    print(f"[CAM] Streaming 320x180 @ {fps:.1f} FPS (last frame={len(rle)}B)")
                    fps_cnt = 0
                    fps_t = now

    except (KeyboardInterrupt, BrokenPipeError, ConnectionResetError):
        print("\n[CAM] Streamer disconnected.")
    finally:
        grabber.close()
        if HAS_CV2 and not args.no_preview:
            try:
                cv2.destroyAllWindows()
            except Exception:
                pass
        sock.close()


if __name__ == "__main__":
    main()
