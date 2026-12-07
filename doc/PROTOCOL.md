# RUTHWIN OS Host-to-Guest Video Streaming Protocol (`YT` Protocol v1.0)

`YTUBE.APP` communicates with the Windows/Linux/macOS host bridge (`ytube_bridge.py`) over **QEMU COM1 (`0x3F8`)** backed by TCP (`127.0.0.1:23456`). Because 16-bit real-mode x86 has no TCP/IP stack or video codec, the host handles YouTube search/download (`yt-dlp`), video transcoding (`ffmpeg` / OpenCV fallback), and audio extraction, sending lightweight VGA Mode 13h packets over serial.

## 1. Frame Format

Every packet uses a 6-byte wrapper around a variable-length payload:

| Offset | Field | Size | Encoding | Description |
| :--- | :--- | :--- | :--- | :--- |
| `0` | `Magic` | 2 bytes | `0x59, 0x54` (`"YT"`) | Packet synchronization header |
| `2` | `Type` | 1 byte | `uint8` | Packet type identifier |
| `3` | `Length` | 2 bytes | `uint16` little-endian | Payload length in bytes (`0 .. 64000`) |
| `5` | `Payload` | `Length` bytes | raw bytes | Type-specific data |
| `5 + Length` | `Checksum` | 1 byte | `uint8` | XOR of `Type`, `Length_lo`, `Length_hi`, and every byte of `Payload` |

```text
+------+------+------+--------+--------+------------------+----------+
| 'Y'  | 'T'  | Type | Len_Lo | Len_Hi | Payload (Len B)  | Checksum |
+------+------+------+--------+--------+------------------+----------+
  0x59   0x54    1B      1B       1B       0 .. 64000 B         1B
```

## 2. Packet Types

| Type | Name | Direction | Payload Format |
| :---: | :--- | :--- | :--- |
| `0x01` | `CMD_LIST` | Guest -> Host | Optional ASCII search query (`0` bytes = default catalog/query) |
| `0x02` | `PKT_LIST` | Host -> Guest | `count` (1B, max 5), followed by `count` entries: `[title_len(1B), title..., dur_len(1B), dur...]` |
| `0x03` | `CMD_PLAY` | Guest -> Host | `index` (1B, `0..4`) + optional `volume` (1B, `0` = silent video-only, `>0` = send audio) |
| `0x04` | `PKT_PALETTE` | Host -> Guest | `768` bytes: 256 VGA DAC triplets `(R, G, B)` scaled `0..63` |
| `0x05` | `PKT_FRAME_RLE` | Host -> Guest | Pairs `[run_len(1B), color_idx(1B)]` (`run_len = 1..255`), expanding to `64,000` bytes (`320x200`) |
| `0x06` | `PKT_AUDIO_U8` | Host -> Guest | Mono 8-bit unsigned PCM audio samples (`0..255`, center `128`) for current frame interval |
| `0x07` | `CMD_CONTROL` | Guest -> Host | `action` (1B): `0x01` = Pause, `0x02` = Resume, `0x03` = Stop stream |
| `0x08` | `PKT_EOS` | Host -> Guest | `0` bytes; signals normal end of video stream |
| `0x09` | `PKT_ERROR` | Host -> Guest | ASCII error message describing host-side failure |
| `0x10` | `CMD_BROWSE_URL` | Guest -> Host | ASCII URL or search query opened via headless Chrome CDP |
| `0x11` | `CMD_BROWSER_INPUT` | Guest -> Host | Action byte `'c'` + `<u16 x, u16 y>` click, or `'u'`/`'d'`/`'b'`/`'r'` (scroll/back/reload) |
| `0x12` | `PKT_BROWSER_META` | Host -> Guest | Current active URL string displayed in `CHROME.APP` top bar |
| `0x13` | `CMD_BROWSER_TYPE` | Guest -> Host | ASCII text typed into focused Chrome input field + Enter |

## 3. Offline Demo Container (`YTDEMO.DAT`)

For viva/offline playback without a running bridge, `YTUBE.APP` loads `YTDEMO.DAT` from the FAT12 floppy disk:

| Offset | Size | Content |
| :--- | :--- | :--- |
| `0` | 4 bytes | Magic `"YTD1"` |
| `4` | 2 bytes | `frame_count` (`uint16` LE) |
| `6` | 768 bytes | 256-color 6-bit VGA DAC palette (`0..63`) |
| `774+` | variable | Sequential frame records: `[rle_len(uint16 LE), rle_bytes..., note_freq_hz(uint16 LE)]` |

## 4. Error Handling & Flow Control

- **Bridge Timeout / Disconnected**: Guest waits up to ~1.5s for `PKT_LIST` response after `CMD_LIST`; if absent, displays `Bridge offline` banner and offers `[O]` Offline Demo or `[R]` Retry.
- **Checksum Mismatch**: Guest discards corrupt payload, shows `Bad packet (checksum error)` status, and continues resynchronizing on `0x59 0x54`.
- **16550 UART FIFO**: Guest enables COM1 FIFO (`0x3FA = 0xC7`) and DTR/RTS (`0x3FC = 0x03`) to prevent byte drops during `320x200` RLE bursts.
