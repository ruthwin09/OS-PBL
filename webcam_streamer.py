#!/usr/bin/env python3
"""
RUTHWIN OS - RGB Color Webcam Streamer Bridge
Streams live RED, GREEN, BLUE (and full 16-color) video to QEMU's COM1 serial port.
Supports vibrant Red-Green-Blue separation, pure Red mode, pure Green mode, and pure Blue mode.
"""

import time
import socket
import sys
import math
import os

try:
    import cv2
    import numpy as np
    HAS_CV2 = True
except ImportError:
    HAS_CV2 = False

HOST = '127.0.0.1'
PORT = 23456
COLS = 80
ROWS = 23

# VGA 16 Color Palette in RGB (Foreground: 0..15)
VGA_16 = np.array([
    [0, 0, 0],       # 0: Black
    [0, 0, 170],     # 1: Blue
    [0, 170, 0],     # 2: Green
    [0, 170, 170],   # 3: Cyan
    [170, 0, 0],     # 4: Red
    [170, 0, 170],   # 5: Magenta
    [170, 85, 0],    # 6: Brown
    [170, 170, 170], # 7: Light Gray
    [85, 85, 85],    # 8: Dark Gray
    [85, 85, 255],   # 9: Light Blue
    [85, 255, 85],   # 10: Light Green
    [85, 255, 255],  # 11: Light Cyan
    [255, 85, 85],   # 12: Light Red
    [255, 85, 255],  # 13: Light Magenta
    [255, 255, 85],  # 14: Yellow
    [255, 255, 255]  # 15: White
], dtype=np.int32)

VGA_8 = VGA_16[:8]

def open_webcam():
    if not HAS_CV2:
        return None
    best_cap = None
    best_score = -1
    best_idx = -1

    for idx in [1, 0, 2]:
        try:
            cap = cv2.VideoCapture(idx)
            if cap.isOpened():
                for _ in range(5):
                    ret, frame = cap.read()
                if ret and frame is not None:
                    mean_val = float(np.mean(frame))
                    std_val = float(np.std(frame))
                    score = mean_val * std_val
                    print(f"  [CAMERA] Testing index {idx}: brightness={mean_val:.1f}, detail={std_val:.1f}")
                    if score > best_score and mean_val > 10.0:
                        if best_cap is not None:
                            best_cap.release()
                        best_score = score
                        best_idx = idx
                        best_cap = cap
                        continue
                cap.release()
        except:
            pass

    if best_cap is not None:
        print(f"  [CAMERA] >>> Selected Active RGB Webcam at Index {best_idx}! <<<\n")
        return best_cap

    print("  [CAMERA] No active RGB camera found.")
    return None

def quantize_pixel_rgb(res, color_mode):
    """
    color_mode:
      0 = Vibrant RGB Primary Separation (RED, GREEN, BLUE!)
      1 = Pure RED Mode (Crimson CRT)
      2 = Pure GREEN Mode (Matrix Green CRT)
      3 = Pure BLUE Mode (Ocean Blue CRT)
      4 = Full 16-Color True VGA
    """
    R = res[:, :, 0].astype(np.float32)
    G = res[:, :, 1].astype(np.float32)
    B = res[:, :, 2].astype(np.float32)
    L = 0.299 * R + 0.587 * G + 0.114 * B # Luminance

    if color_mode == 0:
        # VIBRANT RED-GREEN-BLUE PRIMARY SEPARATION
        # Normalize channels to find true dominant color
        R_norm = (R - R.min()) / max(1.0, R.max() - R.min()) * 255.0
        G_norm = (G - G.min()) / max(1.0, G.max() - G.min()) * 255.0
        B_norm = (B - B.min()) / max(1.0, B.max() - B.min()) * 255.0

        is_red = (R_norm >= G_norm) & (R_norm >= B_norm)
        is_green = (G_norm > R_norm) & (G_norm >= B_norm)
        is_blue = (B_norm > R_norm) & (B_norm > G_norm)

        # Map to vibrant Red, Green, Blue
        # Red: 12 (bright red) or 4 (dark red)
        red_col = np.where(L > 100, 12, 4)
        # Green: 10 (bright green) or 2 (dark green)
        green_col = np.where(L > 100, 10, 2)
        # Blue: 9 (bright blue) or 1 (dark blue)
        blue_col = np.where(L > 100, 9, 1)

        colors = np.where(is_red, red_col, np.where(is_green, green_col, blue_col)).astype(np.uint8)
        # Extreme highlights to bright white (15), deep shadows to black (0)
        colors = np.where(L > 225, 15, np.where(L < 25, 0, colors)).astype(np.uint8)
        return colors

    elif color_mode == 1:
        # PURE RED MODE (Black -> Dark Red 4 -> Bright Red 12 -> White 15)
        return np.where(L < 35, 0, np.where(L < 115, 4, np.where(L < 205, 12, 15))).astype(np.uint8)

    elif color_mode == 2:
        # PURE GREEN MODE (Black -> Dark Green 2 -> Bright Green 10 -> White 15)
        return np.where(L < 35, 0, np.where(L < 115, 2, np.where(L < 205, 10, 15))).astype(np.uint8)

    elif color_mode == 3:
        # PURE BLUE MODE (Black -> Dark Blue 1 -> Bright Blue 9 -> White 15)
        return np.where(L < 35, 0, np.where(L < 115, 1, np.where(L < 205, 9, 15))).astype(np.uint8)

    else:
        # FULL 16-COLOR TRUE VGA MODE
        diff = np.sum((res[:, :, None, :] - VGA_16[None, None, :, :]) ** 2, axis=3)
        return np.argmin(diff, axis=2).astype(np.uint8)

def process_frame(frame, color_mode):
    # 1. Flip horizontally (mirror effect)
    frame = cv2.flip(frame, 1)

    # 2. Convert to RGB
    rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)

    # 3. Resize to 80 columns x 46 rows (2 pixels per text cell)
    resized = cv2.resize(rgb, (COLS, ROWS * 2), interpolation=cv2.INTER_AREA).astype(np.int32)
    top_pixels = resized[0::2, :, :]    # (23, 80, 3)
    bottom_pixels = resized[1::2, :, :] # (23, 80, 3)

    # 4. Quantize Top Pixels (0..15)
    c_top = quantize_pixel_rgb(top_pixels, color_mode)

    # 5. Quantize Bottom Pixels (0..7 for standard VGA background)
    c_bottom = quantize_pixel_rgb(bottom_pixels, color_mode)
    c_bottom = (c_bottom % 8).astype(np.uint8) # Wrap to 0..7 background

    # 6. Build attribute byte
    attrs = c_top | (c_bottom << 4)

    # 7. Character: 0xDF (IBM CP437 Upper Half Block '▀')
    chars = np.full((ROWS, COLS), 0xDF, dtype=np.uint8)

    # 8. Interleave into [char, attr, char, attr...]
    interleaved = np.empty((ROWS, COLS, 2), dtype=np.uint8)
    interleaved[:, :, 0] = chars
    interleaved[:, :, 1] = attrs

    return interleaved.tobytes(), frame

def generate_motion_frame_rgb(t, color_mode):
    """Animated colorful retro radar and motion simulator in RGB"""
    interleaved = np.zeros((ROWS, COLS, 2), dtype=np.uint8)
    cx = 40 + int(20 * math.sin(t * 1.3))
    cy = 11 + int(4 * math.cos(t * 1.6))

    for r in range(ROWS):
        for c in range(COLS):
            dist = math.hypot(c - cx, (r - cy) * 2.0)
            if dist < 4.0:
                char = 0xDF
                attr = 0x4C if color_mode in [0, 1] else 0xCE # Bright Red
            elif dist < 8.0:
                char = 0xDF
                attr = 0x2A if color_mode in [0, 2] else 0x1B # Bright Green
            elif r == 22:
                char = 0xDC
                attr = 0x19 # Bright Blue line
            elif (c % 10 == 0) or (r % 5 == 0):
                char = ord('+')
                attr = 0x08 # Gray grid
            else:
                char = ord(' ')
                attr = 0x00
            interleaved[r, c, 0] = char
            interleaved[r, c, 1] = attr

    return interleaved.tobytes()

MODE_NAMES = {
    0: "Vibrant RED-GREEN-BLUE Primary",
    1: "Pure RED Mode (Crimson CRT)",
    2: "Pure GREEN Mode (Matrix CRT)",
    3: "Pure BLUE Mode (Ocean CRT)",
    4: "Full 16-Color True VGA"
}

def main():
    print("=" * 65)
    print("      RUTHWIN OS - RED / GREEN / BLUE WEBCAM STREAMER")
    print("=" * 65)

    print("[1/2] Detecting Active RGB Webcam...")
    cap = open_webcam()
    if cap is not None:
        print("  -> Physical RGB Webcam is ACTIVE and capturing in RED, GREEN, BLUE!")
    else:
        print("  -> Physical Webcam not detected / busy.")
        print("  -> Streaming animated RGB motion simulator to QEMU.")

    print(f"[2/2] Connecting to QEMU Serial Port on {HOST}:{PORT}...")
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)

    connected = False
    for attempt in range(60):
        try:
            sock.connect((HOST, PORT))
            connected = True
            print("  -> Connected to QEMU COM1 successfully!\n")
            break
        except Exception:
            if attempt % 4 == 0:
                print(f"  ... waiting for QEMU on port {PORT} (attempt {attempt+1}/60)...")
            time.sleep(0.5)

    if not connected:
        print("\n[ERROR] Could not connect to QEMU.")
        print("Ensure QEMU is running with: -serial tcp:127.0.0.1:23456,server,nowait")
        input("Press Enter to exit...")
        return

    print("=" * 65)
    print("  LIVE STREAMING TO RUTHWIN OS!")
    print("  In QEMU, type: CAMERA")
    print("  Active Colors: RED, GREEN, BLUE")
    print("  Interactive Key Shortcuts (Preview Window or Console):")
    print("    [C] -> Vibrant RED-GREEN-BLUE Primary Mode (Default)")
    print("    [R] -> Pure RED Mode")
    print("    [G] -> Pure GREEN Mode")
    print("    [B] -> Pure BLUE Mode")
    print("    [M] -> Full 16-Color Mode")
    print("    [SPACE] -> Toggle Simulator")
    print("    [Q] -> Quit Streamer")
    print("=" * 65)

    t = 0.0
    frames_sent = 0
    color_mode = 0 # Default: 0 = Vibrant RED, GREEN, BLUE separation!
    force_simulator = (cap is None)

    try:
        while True:
            if cap is not None and not force_simulator:
                ret, frame = cap.read()
                if ret and frame is not None:
                    payload, preview_img = process_frame(frame, color_mode)
                    
                    status_str = f"RUTHWIN: {MODE_NAMES[color_mode]}"
                    cv2.putText(preview_img, status_str, (15, 30),
                                cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 0), 2)
                    cv2.putText(preview_img, "[C]=RGB [R]=Red [G]=Green [B]=Blue [M]=Full", (15, 60),
                                cv2.FONT_HERSHEY_SIMPLEX, 0.45, (255, 255, 255), 1)
                    cv2.imshow("RUTHWIN Host Webcam Preview", preview_img)

                    key = cv2.waitKey(1) & 0xFF
                    if key in [ord('c'), ord('C')]:
                        color_mode = 0
                        print(f"  [STREAMER] Switched to: {MODE_NAMES[color_mode]}")
                    elif key in [ord('r'), ord('R')]:
                        color_mode = 1
                        print(f"  [STREAMER] Switched to: {MODE_NAMES[color_mode]}")
                    elif key in [ord('g'), ord('G')]:
                        color_mode = 2
                        print(f"  [STREAMER] Switched to: {MODE_NAMES[color_mode]}")
                    elif key in [ord('b'), ord('B')]:
                        color_mode = 3
                        print(f"  [STREAMER] Switched to: {MODE_NAMES[color_mode]}")
                    elif key in [ord('m'), ord('M')]:
                        color_mode = 4
                        print(f"  [STREAMER] Switched to: {MODE_NAMES[color_mode]}")
                    elif key == ord(' '):
                        force_simulator = True
                        print("  [STREAMER] Toggled to RETRO MOTION SIMULATOR mode.")
                    elif key == ord('q'):
                        break
                else:
                    payload = generate_motion_frame_rgb(t, color_mode)
            else:
                payload = generate_motion_frame_rgb(t, color_mode)
                if HAS_CV2 and cap is not None:
                    sim_preview = np.zeros((240, 480, 3), dtype=np.uint8)
                    cv2.putText(sim_preview, "RETRO MOTION SIMULATOR ACTIVE", (20, 100),
                                cv2.FONT_HERSHEY_SIMPLEX, 0.7, (0, 255, 255), 2)
                    cv2.putText(sim_preview, "Press [SPACE] to switch to Live Webcam", (20, 140),
                                cv2.FONT_HERSHEY_SIMPLEX, 0.5, (200, 200, 200), 1)
                    cv2.imshow("RUTHWIN Host Webcam Preview", sim_preview)
                    key = cv2.waitKey(1) & 0xFF
                    if key == ord(' '):
                        force_simulator = False
                        print("  [STREAMER] Toggled back to LIVE WEBCAM mode.")
                    elif key == ord('q'):
                        break

            # Send 2-byte sync header (0xAA 0x55) + 3680 color bytes
            packet = b'\xAA\x55' + payload
            sock.sendall(packet)

            frames_sent += 1
            if frames_sent % 60 == 0:
                print(f"  [STREAMING] {frames_sent} frames delivered in {MODE_NAMES[color_mode]} (~20 FPS)")

            t += 0.08
            time.sleep(0.04)

    except (KeyboardInterrupt, BrokenPipeError, ConnectionResetError):
        print("\n[STREAMER] Session disconnected.")
    except Exception as e:
        print(f"\n[STREAMER] Error: {e}")
    finally:
        if cap is not None:
            cap.release()
        if HAS_CV2:
            cv2.destroyAllWindows()
        sock.close()
        print("[STREAMER] Cleaned up socket and camera.")

if __name__ == "__main__":
    main()
