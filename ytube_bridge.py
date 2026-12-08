#!/usr/bin/env python3
"""
RUTHWIN OS - YTUBE Host Video Bridge (ytube_bridge.py)
Streams real YouTube videos (via yt-dlp + ffmpeg), local videos (OpenCV),
or built-in procedural 256-color demos to YTUBE.APP over QEMU COM1 TCP serial.
Also exports pre-converted offline demo clip (programs/YTDEMO.DAT).
"""

import argparse
import json
import math
import os
import queue
import select
import shutil
import socket
import struct
import subprocess
import sys
import threading
import time
import numpy as np

from chrome_bridge import (
    PAL_6BIT_BYTES,
    rgb_to_vga_indices,
    rle_encode,
    encode_frame_smart,
    make_packet,
    recv_packet,
    ChromeBridgeSession,
)

HOST = "127.0.0.1"
PORT = 23456

MAGIC = b"YT"
CMD_LIST = 0x01
PKT_LIST = 0x02
CMD_PLAY = 0x03
PKT_PALETTE = 0x04
PKT_FRAME_RLE = 0x05
PKT_AUDIO_U8 = 0x06
CMD_CONTROL = 0x07
PKT_EOS = 0x08
PKT_ERROR = 0x09

# Chrome Browser Protocol Commands (handled cleanly via chrome_bridge.py on same COM1)
CMD_BROWSE_URL = 0x10
CMD_BROWSER_INPUT = 0x11
PKT_BROWSER_META = 0x12
CMD_BROWSER_TYPE = 0x13

WIDTH = 320
HEIGHT = 200
FPS = 12
AUDIO_RATE = 4000  # 4000 Hz mono 8-bit unsigned


def find_ytdlp():
    try:
        import yt_dlp  # noqa: F401
        return "python-module"
    except ImportError:
        return shutil.which("yt-dlp")


def find_ffmpeg():
    exe = shutil.which("ffmpeg")
    if exe:
        return exe
    try:
        import imageio_ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        return None


def encode_safe_rle(idx_frame, target_max=16000):
    return encode_frame_smart(idx_frame, target_max=target_max)


def encode_video_list(entries):
    """entries: list of (title, duration_str), max 5."""
    items = entries[:5]
    out = bytearray([len(items)])
    for title, dur in items:
        tb = title[:28].encode("ascii", "replace")
        db = dur[:6].encode("ascii", "replace")
        out.append(len(tb))
        out.extend(tb)
        out.append(len(db))
        out.extend(db)
    return bytes(out)


def search_ytdlp(query):
    """Query live YouTube via yt_dlp Python API (or yt-dlp CLI fallback)."""
    target = query if query.startswith("http") else f"ytsearch5:{query}"
    try:
        import yt_dlp
        opts = {"quiet": True, "extract_flat": True, "no_warnings": True}
        with yt_dlp.YoutubeDL(opts) as ydl:
            info = ydl.extract_info(target, download=False)
        raw_entries = info.get("entries", [info]) if info else []
        videos = []
        for entry in raw_entries:
            if not entry:
                continue
            title = (entry.get("title") or "YouTube Video").encode("ascii", "ignore").decode("ascii").strip() or "YouTube Video"
            dur_s = int(entry.get("duration") or 0)
            dur = f"{dur_s//60}:{dur_s%60:02d}" if dur_s else "LIVE"
            url = entry.get("webpage_url") or entry.get("url")
            if url and not str(url).startswith("http"):
                url = f"https://www.youtube.com/watch?v={url}"
            if url:
                videos.append({"title": title, "dur": dur, "url": url})
            if len(videos) >= 5:
                break
        if videos:
            return videos
    except Exception as e:
        print(f"[BRIDGE] yt_dlp search note: {e}")

    ytdlp = shutil.which("yt-dlp")
    if not ytdlp:
        return None
    cmd = [ytdlp, "--dump-json", "--flat-playlist", "--no-warnings", target]
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=20)
        if res.returncode != 0:
            return None
        videos = []
        for line in res.stdout.strip().splitlines():
            if not line.strip():
                continue
            info = json.loads(line)
            title = (info.get("title") or "YouTube Video").encode("ascii", "ignore").decode("ascii").strip() or "YouTube Video"
            dur_s = int(info.get("duration") or 0)
            dur = f"{dur_s//60}:{dur_s%60:02d}" if dur_s else "LIVE"
            url = info.get("webpage_url") or info.get("url")
            if url and not url.startswith("http"):
                url = f"https://www.youtube.com/watch?v={url}"
            videos.append({"title": title, "dur": dur, "url": url})
            if len(videos) >= 5:
                break
        return videos if videos else None
    except Exception as e:
        print(f"[BRIDGE] yt-dlp search error: {e}")
        return None


def resolve_media_urls(url):
    """Resolve non-AV1 video_url, audio_url, and http_headers via yt_dlp."""
    fmt = "best[height<=360][vcodec!^=av01]/bestvideo[height<=360][vcodec!^=av01]/best"
    try:
        import yt_dlp
        opts = {"quiet": True, "no_warnings": True, "format": fmt}
        with yt_dlp.YoutubeDL(opts) as ydl:
            info = ydl.extract_info(url, download=False)
        rf = info.get("requested_formats")
        hdrs = info.get("http_headers") or {}
        if rf and len(rf) >= 2:
            return rf[0]["url"], rf[1]["url"], (rf[0].get("http_headers") or hdrs)
        if info.get("url"):
            return info["url"], info["url"], hdrs
    except Exception as e:
        print(f"[BRIDGE] yt_dlp resolve error: {e}")

    ytdlp = shutil.which("yt-dlp")
    if ytdlp:
        res = subprocess.run([ytdlp, "-g", "-f", fmt, url],
                             capture_output=True, text=True, timeout=20)
        if res.returncode == 0 and res.stdout.strip():
            lines = res.stdout.strip().splitlines()
            return lines[0], (lines[1] if len(lines) > 1 else lines[0]), {}
    return None, None, {}


def stream_ffmpeg(sock, url, want_audio=False):
    """Stream full 320x200 Bayer-dithered RGB24 with delta compression & async read."""
    ffmpeg = find_ffmpeg()
    if not ffmpeg:
        return False

    v_url, a_url, hdrs = resolve_media_urls(url)
    if not v_url:
        sock.sendall(make_packet(PKT_ERROR, b"yt-dlp failed to resolve stream"))
        return True

    ua = hdrs.get("User-Agent", "Mozilla/5.0")
    hdr_str = "".join(
        f"{k}: {v}\r\n" for k, v in hdrs.items() if k.lower() != "user-agent"
    )

    sock.sendall(make_packet(PKT_PALETTE, PAL_6BIT_BYTES))

    v_cmd = [ffmpeg, "-loglevel", "error", "-user_agent", ua]
    if hdr_str:
        v_cmd += ["-headers", hdr_str]
    v_cmd += [
        "-i", v_url,
        "-vf", f"scale={WIDTH}:{HEIGHT}:flags=lanczos,fps={FPS}",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-"
    ]
    v_proc = subprocess.Popen(v_cmd, stdout=subprocess.PIPE)
    a_proc = None
    if want_audio:
        a_cmd = [ffmpeg, "-loglevel", "error", "-user_agent", ua]
        if hdr_str:
            a_cmd += ["-headers", hdr_str]
        a_cmd += [
            "-i", (a_url or v_url),
            "-vn", "-ac", "1", "-ar", str(AUDIO_RATE),
            "-f", "u8", "-"
        ]
        a_proc = subprocess.Popen(a_cmd, stdout=subprocess.PIPE)

    frame_bytes = WIDTH * HEIGHT * 3
    audio_chunk = AUDIO_RATE // FPS
    fq = queue.Queue(maxsize=4)
    stop_evt = threading.Event()

    def reader_worker():
        prev_idx = None
        prev_rgb = None
        fidx = 0
        try:
            while not stop_evt.is_set():
                raw_v = v_proc.stdout.read(frame_bytes)
                if len(raw_v) < frame_bytes:
                    fq.put(None)
                    break
                raw_a = None
                if a_proc is not None:
                    raw_a = a_proc.stdout.read(audio_chunk)
                    if len(raw_a) < audio_chunk:
                        raw_a = raw_a + bytes([128] * (audio_chunk - len(raw_a)))
                rgb = np.frombuffer(raw_v, dtype=np.uint8).reshape((HEIGHT, WIDTH, 3))
                idx = rgb_to_vga_indices(rgb)
                if (fidx % 30) == 0:
                    rle = encode_frame_smart(idx, target_max=22000)
                else:
                    rle = encode_frame_smart(idx, prev_idx, rgb, prev_rgb, target_max=14000)
                prev_idx = idx
                prev_rgb = rgb
                fidx += 1
                while not stop_evt.is_set():
                    try:
                        fq.put((rle, raw_a), timeout=0.1)
                        break
                    except queue.Full:
                        continue
        except Exception:
            try:
                fq.put(None, timeout=0.1)
            except Exception:
                pass

    t_reader = threading.Thread(target=reader_worker, daemon=True)
    t_reader.start()

    paused = False
    next_deadline = time.monotonic()

    try:
        while True:
            cmd_pkt = recv_packet(sock, timeout=0.002)
            if cmd_pkt:
                ctype, cpay = cmd_pkt
                if ctype == CMD_CONTROL and cpay:
                    if cpay[0] == 1:
                        paused = True
                    elif cpay[0] == 2:
                        paused = False
                        next_deadline = time.monotonic()
                    elif cpay[0] == 3:
                        break
            if paused:
                time.sleep(0.05)
                continue

            try:
                item = fq.get(timeout=0.05)
            except queue.Empty:
                continue

            if item is None:
                sock.sendall(make_packet(PKT_EOS))
                break

            rle, raw_a = item
            sock.sendall(make_packet(PKT_FRAME_RLE, rle))
            if raw_a is not None:
                sock.sendall(make_packet(PKT_AUDIO_U8, raw_a))

            next_deadline += 1.0 / FPS
            now = time.monotonic()
            if next_deadline > now:
                time.sleep(next_deadline - now)
            else:
                next_deadline = now
    finally:
        stop_evt.set()
        v_proc.terminate()
        if a_proc is not None:
            a_proc.terminate()
    return True


def stream_local_cv2(sock, video_path):
    """Stream a local video file using OpenCV when ffmpeg is absent."""
    import cv2
    cap = cv2.VideoCapture(video_path)
    if not cap.isOpened():
        sock.sendall(make_packet(PKT_ERROR, b"Cannot open local video file"))
        return
    sock.sendall(make_packet(PKT_PALETTE, PAL_6BIT_BYTES))
    paused = False
    t = 0.0
    try:
        while True:
            cmd_pkt = recv_packet(sock, timeout=0.005)
            if cmd_pkt:
                ctype, cpay = cmd_pkt
                if ctype == CMD_CONTROL and cpay:
                    if cpay[0] == 1:
                        paused = True
                    elif cpay[0] == 2:
                        paused = False
                    elif cpay[0] == 3:
                        break
            if paused:
                time.sleep(0.05)
                continue
            ret, bgr = cap.read()
            if not ret:
                sock.sendall(make_packet(PKT_EOS))
                break
            rgb = cv2.cvtColor(cv2.resize(bgr, (WIDTH, HEIGHT)), cv2.COLOR_BGR2RGB)
            idx = rgb_to_vga_indices(rgb)
            rle = encode_safe_rle(idx)
            # Synthesize pleasant ambient tone chunk
            samples = synthesize_audio_chunk(t, 261.63, AUDIO_RATE // FPS)
            sock.sendall(make_packet(PKT_FRAME_RLE, rle))
            sock.sendall(make_packet(PKT_AUDIO_U8, samples))
            t += 1.0 / FPS
            time.sleep(1.0 / FPS)
    finally:
        cap.release()


def synthesize_audio_chunk(t_start, freq_hz, n_samples):
    ts = t_start + np.arange(n_samples) / float(AUDIO_RATE)
    wave = 0.5 + 0.35 * np.sin(2.0 * np.pi * freq_hz * ts)
    return np.clip(np.round(wave * 255.0), 0, 255).astype(np.uint8).tobytes()


def generate_demo_frame(channel_idx, frame_num):
    """Generate crisp 320x200 VGA indexed frames for built-in demo channels."""
    y, x = np.mgrid[0:HEIGHT, 0:WIDTH]
    t = frame_num * 0.22

    if channel_idx == 0:
        # Channel 1: Retro 4x4 Pixel Plasma Wave (6x7x5 palette)
        sy, sx = np.mgrid[0:HEIGHT // 4, 0:WIDTH // 4]
        v = (
            np.sin(sx * 0.18 + t)
            + np.sin(sy * 0.22 - t * 1.3)
            + np.sin((sx + sy) * 0.12 + t)
        )
        r = np.clip(((np.sin(v * 1.5) + 1.0) * 2.5).astype(np.int32), 0, 5)
        g = np.clip(((np.cos(v * 1.2 + 1.0) + 1.0) * 3.0).astype(np.int32), 0, 6)
        b = np.clip(((np.sin(v * 0.9 + 2.5) + 1.0) * 2.0).astype(np.int32), 0, 4)
        small = (r * 35 + g * 5 + b).astype(np.uint8)
        frame = np.repeat(np.repeat(small, 4, axis=0), 4, axis=1)
        notes = [261.6, 329.6, 392.0, 523.3]
        freq = notes[(frame_num // 3) % len(notes)]
    elif channel_idx == 1:
        # Channel 2: Matrix Digital Rain Columns
        frame = np.zeros((HEIGHT, WIDTH), dtype=np.uint8)
        for col in range(0, WIDTH, 8):
            head = ((col * 17 + frame_num * 10) % (HEIGHT + 48))
            for k in range(12):
                yy = head - k * 4
                if 0 <= yy < HEIGHT - 3:
                    color = 209 if k == 0 else (30 if k < 4 else (20 if k < 8 else 10))
                    frame[yy:yy+3, col:col+6] = color
        notes = [220.0, 246.9, 293.7, 329.6]
        freq = notes[(frame_num // 2) % len(notes)]
    elif channel_idx == 2:
        # Channel 3: Starfield Warp Drive
        frame = np.full((HEIGHT, WIDTH), 0, dtype=np.uint8)
        cx, cy = WIDTH // 2, HEIGHT // 2
        for s in range(60):
            ang = s * 0.618 * 6.283
            dist = ((s * 13 + frame_num * 9) % 150) + 4
            sx = int(cx + math.cos(ang) * dist * 1.4)
            sy = int(cy + math.sin(ang) * dist * 0.9)
            if 1 <= sx < WIDTH - 2 and 1 <= sy < HEIGHT - 2:
                sz = 2 if dist > 75 else 1
                col = 234 if dist > 90 else (225 if dist > 45 else 218)
                frame[sy:sy+sz, sx:sx+sz] = col
        freq = 440.0 + 180.0 * math.sin(t)
    elif channel_idx == 3:
        # Channel 4: Solar Orbit Simulation
        frame = np.zeros((HEIGHT, WIDTH), dtype=np.uint8)
        # Sun
        sun_mask = (x - 160) ** 2 + (y - 100) ** 2 < 18 ** 2
        frame[sun_mask] = 5 * 35 + 5 * 5 + 0
        # Planet 1 (Cyan)
        px1 = int(160 + 65 * math.cos(t * 1.4))
        py1 = int(100 + 42 * math.sin(t * 1.4))
        p1 = (x - px1) ** 2 + (y - py1) ** 2 < 7 ** 2
        frame[p1] = 0 * 35 + 6 * 5 + 4
        # Planet 2 (Red/Mars)
        px2 = int(160 + 115 * math.cos(-t * 0.7))
        py2 = int(100 + 70 * math.sin(-t * 0.7))
        p2 = (x - px2) ** 2 + (y - py2) ** 2 < 9 ** 2
        frame[p2] = 5 * 35 + 1 * 5 + 0
        freq = 349.2 if (frame_num % 4 < 2) else 440.0
    else:
        # Channel 5: Spectrum Bars Visualizer
        frame = np.zeros((HEIGHT, WIDTH), dtype=np.uint8)
        for bar in range(16):
            bx = 16 + bar * 18
            bh = int(30 + 120 * abs(math.sin(t * 1.5 + bar * 0.45)))
            top = HEIGHT - 15 - bh
            for row in range(max(10, top), HEIGHT - 15):
                frac = (HEIGHT - 15 - row) / 150.0
                color = 175 if frac > 0.7 else (200 if frac > 0.35 else 30)
                frame[row, bx:bx+12] = color
        freq = 293.7 + (frame_num % 6) * 55.0

    # Top sleek channel badge bar (2px)
    frame[0:2, :] = 175
    return frame, freq


BUILTIN_CATALOG = [
    {"title": "Retro Plasma Wave (Live Synth)", "dur": "0:12", "ch": 0},
    {"title": "Matrix Digital Rain Stream", "dur": "0:12", "ch": 1},
    {"title": "Starfield Hyperdrive Warp", "dur": "0:12", "ch": 2},
    {"title": "Solar System Orbital Sim", "dur": "0:12", "ch": 3},
    {"title": "Audio Spectrum Visualizer", "dur": "0:12", "ch": 4},
]


def stream_builtin_demo(sock, channel_idx, num_frames=120):
    sock.sendall(make_packet(PKT_PALETTE, PAL_6BIT_BYTES))
    paused = False
    t = 0.0
    fnum = 0
    while fnum < num_frames:
        cmd_pkt = recv_packet(sock, timeout=0.005)
        if cmd_pkt:
            ctype, cpay = cmd_pkt
            if ctype == CMD_CONTROL and cpay:
                if cpay[0] == 1:
                    paused = True
                elif cpay[0] == 2:
                    paused = False
                elif cpay[0] == 3:
                    return
            elif ctype == CMD_PLAY and cpay:
                channel_idx = cpay[0] % 5
                fnum = 0
        if paused:
            time.sleep(0.05)
            continue

        frame, freq = generate_demo_frame(channel_idx, fnum)
        rle = encode_safe_rle(frame)
        aud = synthesize_audio_chunk(t, freq, AUDIO_RATE // FPS)
        sock.sendall(make_packet(PKT_FRAME_RLE, rle))
        sock.sendall(make_packet(PKT_AUDIO_U8, aud))
        fnum += 1
        t += 1.0 / FPS
        time.sleep(1.0 / FPS)

    sock.sendall(make_packet(PKT_EOS))


def export_offline_demo(out_path, num_frames=22):
    """Export pre-converted offline clip YTDEMO.DAT for bridge-free playback."""
    records = bytearray()
    for fnum in range(num_frames):
        frame, freq = generate_demo_frame(3, fnum)
        rle = rle_encode(frame)
        records.extend(struct.pack("<HH", len(rle), int(round(freq))))
        records.extend(rle)

    header = b"YTD1" + struct.pack("<H", num_frames) + PAL_6BIT_BYTES
    data = header + records
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(data)
    print(f"Exported offline demo clip: {out_path} ({len(data)} bytes, {num_frames} frames)")


def main():
    parser = argparse.ArgumentParser(description="RUTHWIN OS YTUBE Host Streaming Bridge")
    parser.add_argument("query", nargs="*", help="YouTube URL or search query")
    parser.add_argument("--file", help="Stream a local video file via OpenCV/ffmpeg")
    parser.add_argument("--port", type=int, default=PORT, help="QEMU COM1 TCP port (default 23456)")
    parser.add_argument("--export-offline", metavar="PATH", help="Export offline YTDEMO.DAT clip and exit")
    parser.add_argument("--audio", action="store_true", help="Enable COM1 audio stream even when guest starts muted")
    args = parser.parse_args()

    if args.export_offline:
        export_offline_demo(args.export_offline)
        return

    query_str = " ".join(args.query).strip() or "retro 8bit synthwave animation"
    has_ytdlp = find_ytdlp() is not None
    has_ffmpeg = find_ffmpeg() is not None

    print("=" * 64)
    print("   RUTHWIN OS - ALL-IN-ONE BRIDGE (YTUBE + CHROME + CAMERA COM1)")
    print("=" * 64)
    print(f"  Tools detected: yt-dlp={'YES' if has_ytdlp else 'NO'}, ffmpeg={'YES' if has_ffmpeg else 'NO'}")

    catalog = BUILTIN_CATALOG
    catalog_lock = threading.Lock()
    initial_search_done = threading.Event()

    if args.file:
        catalog = [{"title": f"Local: {os.path.basename(args.file)}", "dur": "FILE", "file": args.file}]
        initial_search_done.set()

    print(f"  Connecting to QEMU COM1 at {HOST}:{args.port} ...")
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    connected = False
    for attempt in range(60):
        try:
            sock.connect((HOST, args.port))
            connected = True
            print("  -> Connected to QEMU COM1! Ready for YTUBE, CHROME & CAMERA!\n")
            break
        except Exception:
            if attempt % 5 == 0:
                print(f"  ... waiting for QEMU ({attempt + 1}/60)...")
            time.sleep(0.5)

    if not connected:
        print("[ERROR] Could not connect to QEMU serial port.")
        return

    if not args.file and has_ytdlp and has_ffmpeg:
        def _prefetch_catalog():
            nonlocal catalog
            print(f"  Prefetching live YouTube catalog for: {query_str} ...")
            res = search_ytdlp(query_str)
            if res:
                with catalog_lock:
                    catalog = res
                print(f"  -> Live YouTube catalog ready ({len(res)} entries).")
            initial_search_done.set()
        threading.Thread(target=_prefetch_catalog, daemon=True).start()
    else:
        initial_search_done.set()

    chrome_session = None
    cam_state = {
        "grabber": None,
        "has_cam": False,
        "mode": "M",
        "sim": False,
        "pal_sent": False,
        "prev_idx": None,
        "prev_rgb": None,
        "frame_num": 0,
        "t0": time.monotonic(),
    }
    rx_buf = bytearray()

    def handle_camera_bytes(want_frame):
        from webcam_streamer import (
            LatestCameraGrabber,
            apply_color_filter,
            generate_hd_simulator_rgb,
            make_cm_packet,
            PKT_PALETTE as CAM_PALETTE,
            PKT_FRAME as CAM_FRAME,
            VIEW_W as CAM_W,
            VIEW_H as CAM_H,
        )
        if cam_state["grabber"] is None:
            g = LatestCameraGrabber()
            cam_state["has_cam"] = g.open()
            cam_state["grabber"] = g
            cam_state["sim"] = not cam_state["has_cam"]
            print(f"[CAM] Active source: {'Physical Webcam' if cam_state['has_cam'] else 'HD Simulator'}")
        if not want_frame:
            return
        if not cam_state["pal_sent"]:
            sock.sendall(make_cm_packet(CAM_PALETTE, PAL_6BIT_BYTES))
            cam_state["pal_sent"] = True
        raw_bgr = None if cam_state["sim"] else cam_state["grabber"].get_latest()
        if raw_bgr is not None:
            import cv2
            flipped = cv2.flip(raw_bgr, 1)
            rgb_small = cv2.cvtColor(
                cv2.resize(flipped, (CAM_W, CAM_H), interpolation=cv2.INTER_AREA),
                cv2.COLOR_BGR2RGB,
            )
        else:
            rgb_small = generate_hd_simulator_rgb(time.monotonic() - cam_state["t0"])
        filtered = apply_color_filter(rgb_small, cam_state["mode"])
        idx = rgb_to_vga_indices(filtered, dither=True)
        if (cam_state["frame_num"] % 30) == 0:
            rle = encode_frame_smart(idx, target_max=12000)
        else:
            rle = encode_frame_smart(idx, cam_state["prev_idx"], filtered, cam_state["prev_rgb"], target_max=9000)
        cam_state["prev_idx"] = idx
        cam_state["prev_rgb"] = filtered
        cam_state["frame_num"] += 1
        sock.sendall(make_cm_packet(CAM_FRAME, rle))

    try:
        while True:
            rlist, _, _ = select.select([sock], [], [], 0.2)
            if rlist:
                chunk = sock.recv(4096)
                if not chunk:
                    raise ConnectionResetError("EOF from QEMU")
                rx_buf.extend(chunk)

            while rx_buf:
                if rx_buf[0] == ord("Y"):
                    if len(rx_buf) < 2:
                        break
                    if rx_buf[1] != ord("T"):
                        del rx_buf[:1]
                        continue
                    if len(rx_buf) < 5:
                        break
                    ptype, plen = struct.unpack("<BH", bytes(rx_buf[2:5]))
                    total = 6 + plen
                    if len(rx_buf) < total:
                        break
                    hdr = bytes(rx_buf[2:5])
                    ppayload = bytes(rx_buf[5 : 5 + plen])
                    chk = rx_buf[5 + plen]
                    del rx_buf[:total]
                    calc = 0
                    for b in hdr:
                        calc ^= b
                    for b in ppayload:
                        calc ^= b
                    if (calc & 0xFF) != chk:
                        print("[BRIDGE] Warning: guest checksum mismatch")
                        continue

                    if ptype == CMD_LIST:
                        q = ppayload.decode("ascii", "ignore").strip()
                        if q and has_ytdlp and has_ffmpeg and not args.file:
                            print(f"[BRIDGE] Live YouTube search: {q!r} ...")
                            res = search_ytdlp(q)
                            if res:
                                with catalog_lock:
                                    catalog = res
                        elif not q:
                            initial_search_done.wait(timeout=6.0)
                        with catalog_lock:
                            cur_cat = list(catalog)
                        list_payload = encode_video_list([(v["title"], v["dur"]) for v in cur_cat])
                        print(f"[BRIDGE] Sending video catalog ({len(cur_cat)} entries)")
                        sock.sendall(make_packet(PKT_LIST, list_payload))
                    elif ptype == CMD_PLAY:
                        with catalog_lock:
                            cur_cat = list(catalog)
                        idx = ppayload[0] % len(cur_cat) if ppayload else 0
                        want_audio = args.audio or (len(ppayload) >= 2 and ppayload[1] > 0)
                        item = cur_cat[idx]
                        mode_lbl = "audio+video" if want_audio else "video-only/silent"
                        print(f"[BRIDGE] Streaming [{idx+1}] {item['title']} ({mode_lbl}) ...")
                        if "url" in item and has_ytdlp and has_ffmpeg:
                            stream_ffmpeg(sock, item["url"], want_audio=want_audio)
                        elif "file" in item:
                            stream_local_cv2(sock, item["file"])
                        else:
                            stream_builtin_demo(sock, item.get("ch", idx))
                        print("[BRIDGE] Stream finished.")
                    elif ptype in (CMD_BROWSE_URL, CMD_BROWSER_INPUT, CMD_BROWSER_TYPE):
                        if chrome_session is None:
                            chrome_session = ChromeBridgeSession()
                        try:
                            if ptype == CMD_BROWSE_URL:
                                title, cur_url, rle = chrome_session.navigate(ppayload.decode("ascii", "ignore"))
                            elif ptype == CMD_BROWSER_INPUT:
                                title, cur_url, rle = chrome_session.handle_input(ppayload)
                            else:
                                title, cur_url, rle = chrome_session.handle_type(ppayload)
                            chrome_session.send_view_packets(sock, title, cur_url, rle)
                        except Exception as exc:
                            print(f"[CHROME] Error: {exc}")
                            sock.sendall(make_packet(PKT_ERROR, str(exc).encode("ascii", "replace")[:80]))
                elif chr(rx_buf[0]) in ("F", "M", "C", "R", "G", "B", " "):
                    want_cam_frame = False
                    while rx_buf and chr(rx_buf[0]) in ("F", "M", "C", "R", "G", "B", " "):
                        c = chr(rx_buf[0])
                        del rx_buf[:1]
                        if c == "F":
                            want_cam_frame = True
                        elif c in ("M", "C", "R", "G", "B"):
                            cam_state["mode"] = c
                            cam_state["prev_idx"] = None
                            cam_state["pal_sent"] = False
                            print(f"[CAM] Mode switched -> {c}")
                        elif c == " ":
                            cam_state["sim"] = not cam_state["sim"]
                            cam_state["prev_idx"] = None
                    handle_camera_bytes(want_cam_frame)
                else:
                    del rx_buf[:1]
    except (KeyboardInterrupt, BrokenPipeError, ConnectionResetError):
        print("\n[BRIDGE] Disconnected.")
    finally:
        if cam_state["grabber"] is not None:
            cam_state["grabber"].close()
        if chrome_session is not None:
            chrome_session.close()
        sock.close()


if __name__ == "__main__":
    main()
