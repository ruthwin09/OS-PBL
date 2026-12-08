; ==================================================================
; RUTHWIN OS - YTUBE VIDEO PLAYER (YTUBE.APP)
; VGA Mode 13h (320x200x256) Double-Buffered Host-Bridged Video Player
; Features:
;   - Framed serial protocol over COM1 (0x3F8) to ytube_bridge.py
;   - Double-buffered rendering (Backbuffer 0x3000 -> VRAM 0xA000)
;   - Packet receive buffer in segment 0x4000 (supports 64KB frames)
;   - Interactive Home Screen, Arrow Keys, Enter, Space Pause, +/- Vol, Q Back
;   - Built-in Offline Demo Mode playing YTDEMO.DAT from floppy disk
; ==================================================================

	BITS 16
	ORG 32768

%include "mikedev.inc"

BACK_SEG	equ 03000h	; 64KB double buffer for Mode 13h
PKT_SEG		equ 04000h	; 64KB packet receive buffer
VRAM_SEG	equ 0A000h	; VGA Mode 13h framebuffer
DEMO_LOAD_ADDR	equ 0B000h	; 45056: safely above ytube.app (~4KB)

COM1_DATA	equ 03F8h
COM1_LSR	equ 03FDh
SB_BASE		equ 0220h

; Custom UI palette indices (set in Mode 13h standard + custom UI slots)
COL_BG		equ 0
COL_PANEL	equ 236
COL_SEL		equ 237
COL_RED		equ 238
COL_WHITE	equ 255
COL_GRAY	equ 245
COL_GREEN	equ 239
COL_YELLOW	equ 240

; Protocol types
CMD_LIST	equ 01h
PKT_LIST	equ 02h
CMD_PLAY	equ 03h
PKT_PALETTE	equ 04h
PKT_FRAME_RLE	equ 05h
PKT_AUDIO_U8	equ 06h
CMD_CONTROL	equ 07h
PKT_EOS		equ 08h
PKT_ERROR	equ 09h

start:
	; Save BIOS 8x8 ROM font address (ES:BP)
	push es
	mov ax, 1130h
	mov bh, 03h
	int 10h
	mov word [font_seg], es
	mov word [font_off], bp
	pop es

	; Initialize COM1 UART (115200 baud + 16550 FIFO + DTR/RTS)
	call init_com1

	; Probe SB16 presence (optional for audio)
	call detect_sb16

	; Switch to VGA Mode 13h (320x200x256)
	mov ax, 0013h
	int 10h

	call set_ui_palette

	; Attempt initial handshake with host bridge
	call sync_bridge_list

home_loop:
	call draw_home_screen
	call blit_backbuffer

.wait_key:
	call os_wait_for_key
	; AH = scancode, AL = ASCII
	cmp ah, 48h		; Up arrow
	je .move_up
	cmp ah, 50h		; Down arrow
	je .move_down
	cmp al, 'q'
	je exit_ytube
	cmp al, 'Q'
	je exit_ytube
	cmp al, 27		; ESC
	je exit_ytube
	cmp al, 'r'
	je .resync
	cmp al, 'R'
	je .resync
	cmp al, 's'
	je .search_yt
	cmp al, 'S'
	je .search_yt
	cmp al, 'o'
	je .run_offline
	cmp al, 'O'
	je .run_offline
	cmp al, 13		; Enter
	je .play_selected
	jmp .wait_key

.move_up:
	cmp byte [sel_idx], 0
	je home_loop
	dec byte [sel_idx]
	jmp home_loop

.move_down:
	mov al, [vid_count]
	cmp al, 0
	je home_loop
	dec al
	cmp byte [sel_idx], al
	jae home_loop
	inc byte [sel_idx]
	jmp home_loop

.resync:
	call sync_bridge_list
	jmp home_loop

.search_yt:
	call prompt_search_query
	jc home_loop
	call sync_bridge_query
	jmp home_loop

.run_offline:
	call play_offline_demo
	call set_ui_palette
	jmp home_loop

.play_selected:
	cmp byte [bridge_online], 1
	je .start_stream
	; Not connected: run offline demo if item 0, or show message
	call show_offline_notice
	call play_offline_demo
	call set_ui_palette
	jmp home_loop

.start_stream:
	call play_live_stream
	call set_ui_palette
	jmp home_loop

exit_ytube:
	call os_speaker_off
	mov ax, 0003h		; Restore 80x25 text mode
	int 10h
	call os_clear_screen
	call os_show_cursor
	ret

; ==================================================================
; Hardware Init: COM1 UART & SB16
; ==================================================================
init_com1:
	mov dx, 03FBh		; LCR: DLAB = 1
	mov al, 80h
	out dx, al
	mov dx, 03F8h		; Divisor = 1 (115200 baud)
	mov al, 01h
	out dx, al
	mov dx, 03F9h
	xor al, al
	out dx, al
	mov dx, 03FBh		; LCR: 8N1, DLAB = 0
	mov al, 03h
	out dx, al
	mov dx, 03FAh		; FCR: Enable + clear FIFO
	mov al, 0C7h
	out dx, al
	mov dx, 03FCh		; MCR: DTR + RTS
	mov al, 03h
	out dx, al
	ret

detect_sb16:
	mov dx, SB_BASE + 06h
	mov al, 1
	out dx, al
	mov cx, 64
.dly:
	in al, 80h
	loop .dly
	xor al, al
	out dx, al
	mov cx, 1024
.poll:
	mov dx, SB_BASE + 0Eh
	in al, dx
	test al, 80h
	jnz .got
	loop .poll
	mov byte [has_sb16], 0
	ret
.got:
	mov dx, SB_BASE + 0Ah
	in al, dx
	cmp al, 0AAh
	jne .no
	mov byte [has_sb16], 1
	mov al, 0D1h		; SB16 speaker on
	call sb_write
	ret
.no:
	mov byte [has_sb16], 0
	ret

sb_write:
	push ax
	mov dx, SB_BASE + 0Ch
.wb:
	in al, dx
	test al, 80h
	jnz .wb
	pop ax
	out dx, al
	ret

; ==================================================================
; Bridge Sync & Protocol Helpers
; ==================================================================
sync_bridge_list:
	mov word [query_len], 0
	mov word [rx_wait_sync], 32	; ~1.8s per try x 4 retries = resilient auto-launch sync
	mov byte [sync_tries], 4
	jmp sync_bridge_common

sync_bridge_query:
	mov word [rx_wait_sync], 220	; ~12s for live internet yt-dlp search
	mov byte [sync_tries], 1

sync_bridge_common:
	mov byte [bridge_online], 0
	; Drain stale RX bytes
	mov cx, 256
.drain:
	mov dx, COM1_LSR
	in al, dx
	test al, 1
	jz .send_req
	mov dx, COM1_DATA
	in al, dx
	loop .drain

.send_req:
	mov al, CMD_LIST
	mov si, search_buf
	mov cx, [query_len]
	call send_yt_packet

	mov ax, [rx_wait_sync]
	mov word [rx_timeout], ax
	call recv_yt_packet
	jnc .got_resp
	dec byte [sync_tries]
	jnz .send_req
	jmp .offline
.got_resp:
	cmp byte [rx_type], PKT_LIST
	jne .offline

	; Parse PKT_LIST into video_titles / video_durs
	push es
	mov ax, PKT_SEG
	mov es, ax
	xor si, si
	mov al, [es:si]
	inc si
	cmp al, 5
	jbe .cnt_ok
	mov al, 5
.cnt_ok:
	mov [vid_count], al
	cmp al, 0
	je .parse_done

	xor bx, bx		; index 0..4
.parse_entry:
	push bx
	; dest title offset = bx * 32
	mov ax, bx
	shl ax, 5
	mov di, video_titles
	add di, ax

	; Read title_len
	mov cl, [es:si]
	inc si
	xor ch, ch
	cmp cx, 28
	jbe .tcopy
	mov cx, 28
.tcopy:
	jcxz .tdone
.tlp:
	mov al, [es:si]
	inc si
	mov [di], al
	inc di
	loop .tlp
.tdone:
	mov byte [di], 0

	; Read dur_len
	pop bx
	push bx
	mov ax, bx
	shl ax, 3
	mov di, video_durs
	add di, ax
	mov cl, [es:si]
	inc si
	xor ch, ch
	cmp cx, 6
	jbe .dcopy
	mov cx, 6
.dcopy:
	jcxz .ddone
.dlp:
	mov al, [es:si]
	inc si
	mov [di], al
	inc di
	loop .dlp
.ddone:
	mov byte [di], 0

	pop bx
	inc bl
	cmp bl, [vid_count]
	jb .parse_entry

.parse_done:
	pop es
	mov byte [bridge_online], 1
	mov byte [sel_idx], 0
	ret

.offline:
	mov byte [bridge_online], 0
	mov byte [vid_count], 5
	ret

; Send framed packet: AL = type, CX = payload_len (payload at DS:SI)
send_yt_packet:
	pusha
	mov byte [.ptype], al
	mov word [.plen], cx
	mov al, 'Y'
	call tx_byte
	mov al, 'T'
	call tx_byte
	mov al, [.ptype]
	xor bl, bl
	xor bl, al		; checksum in BL
	call tx_byte
	mov al, byte [.plen]
	xor bl, al
	call tx_byte
	mov al, byte [.plen+1]
	xor bl, al
	call tx_byte
	mov cx, [.plen]
	jcxz .send_chk
.tx_pay:
	lodsb
	xor bl, al
	call tx_byte
	loop .tx_pay
.send_chk:
	mov al, bl
	call tx_byte
	popa
	ret
.ptype db 0
.plen dw 0

tx_byte:
	push dx
	push ax
	mov dx, COM1_LSR
.wait_tx:
	in al, dx
	test al, 20h
	jz .wait_tx
	pop ax
	mov dx, COM1_DATA
	out dx, al
	pop dx
	ret

; Receive framed packet into PKT_SEG:0000
; Uses [rx_timeout] outer loops; Carry Clear = OK ([rx_type], [rx_len]), Carry Set = timeout/bad chk
recv_yt_packet:
	push es
	mov ax, PKT_SEG
	mov es, ax

.find_y:
	call rx_byte_timed
	jc .fail_to
	cmp al, 'Y'
	jne .find_y
	call rx_byte_timed
	jc .fail_to
	cmp al, 'T'
	jne .find_y

	call rx_byte_timed
	jc .fail_to
	mov [rx_type], al
	mov bl, al		; checksum accumulator

	call rx_byte_timed
	jc .fail_to
	mov byte [rx_len], al
	xor bl, al

	call rx_byte_timed
	jc .fail_to
	mov byte [rx_len+1], al
	xor bl, al

	mov cx, [rx_len]
	cmp cx, 64500
	ja .bad_chk
	xor di, di
	jcxz .read_chk
.rx_pay:
	mov dx, COM1_LSR
	in al, dx
	test al, 1
	jz .rx_slow
	mov dx, COM1_DATA
	in al, dx
	jmp .rx_store
.rx_slow:
	call rx_byte_timed
	jc .fail_to
.rx_store:
	mov [es:di], al
	inc di
	xor bl, al
	loop .rx_pay

.read_chk:
	call rx_byte_timed
	jc .fail_to
	cmp al, bl
	jne .bad_chk

	mov byte [last_err], 0
	pop es
	clc
	ret

.bad_chk:
	mov byte [last_err], 1
	pop es
	stc
	ret

.fail_to:
	mov byte [last_err], 2
	pop es
	stc
	ret

; Poll COM1 up to [rx_timeout] BIOS ticks (18.2 Hz, ~55 ms/tick)
; Returns: Carry Clear & AL = byte, or Carry Set on timeout
rx_byte_timed:
	push dx
	mov dx, COM1_LSR
	in al, dx
	test al, 1
	jnz .ready_fast

	push bx
	push cx
	push ds
	xor bx, bx
	mov ds, bx
	mov bx, [046Ch]		; Start BIOS tick count
.loop_rx:
	mov dx, COM1_LSR
	in al, dx
	test al, 1
	jnz .ready_slow
	mov cx, [046Ch]
	sub cx, bx
	cmp cx, [cs:rx_timeout]
	jb .loop_rx
	pop ds
	pop cx
	pop bx
	pop dx
	stc
	ret

.ready_slow:
	pop ds
	pop cx
	pop bx
.ready_fast:
	mov dx, COM1_DATA
	in al, dx
	pop dx
	clc
	ret

; ==================================================================
; Live Stream Player
; ==================================================================
play_live_stream:
	mov byte [is_paused], 0
	mov al, [sel_idx]
	mov [play_idx_byte], al
	mov al, [volume]
	mov [play_vol_byte], al

	; Show "Connecting..." banner
	call clear_backbuffer
	mov cx, 40
	mov dx, 92
	mov bl, COL_YELLOW
	mov si, msg_connecting
	call draw_text_320
	call blit_backbuffer

	mov al, CMD_PLAY
	mov si, play_idx_byte
	mov cx, 2
	call send_yt_packet

	; Wait up to ~6s for initial PKT_PALETTE while yt-dlp resolves stream URL
	mov word [rx_timeout], 110
	call recv_yt_packet
	jc .stream_loop
	cmp byte [rx_type], PKT_PALETTE
	jne .got_pkt
	call apply_pkt_palette

.stream_loop:
	; Check keyboard controls non-blockingly
	call os_check_for_key
	cmp al, 0
	je .read_pkt
	cmp al, 'q'
	je .stop_stream
	cmp al, 'Q'
	je .stop_stream
	cmp al, 27
	je .stop_stream
	cmp al, ' '
	je .toggle_pause
	cmp al, '+'
	je .vol_up
	cmp al, '='
	je .vol_up
	cmp al, '-'
	je .vol_down
	cmp al, 'm'
	je .toggle_mute
	cmp al, 'M'
	je .toggle_mute
	jmp .read_pkt

.toggle_pause:
	xor byte [is_paused], 1
	cmp byte [is_paused], 1
	je .send_pause
	mov byte [ctrl_byte], 2
	jmp .send_ctrl
.send_pause:
	mov byte [ctrl_byte], 1
	call os_speaker_off
.send_ctrl:
	mov al, CMD_CONTROL
	mov si, ctrl_byte
	mov cx, 1
	call send_yt_packet
	call draw_play_hud
	call blit_backbuffer
	jmp .read_pkt

.vol_up:
	cmp byte [volume], 4
	jae .read_pkt
	inc byte [volume]
	call draw_play_hud
	call blit_backbuffer
	jmp .read_pkt

.vol_down:
	cmp byte [volume], 0
	je .read_pkt
	dec byte [volume]
	cmp byte [volume], 0
	jne .vol_hud
	call os_speaker_off
.vol_hud:
	call draw_play_hud
	call blit_backbuffer
	jmp .read_pkt

.toggle_mute:
	cmp byte [volume], 0
	jne .mute_now
	mov byte [volume], 3
	jmp .vol_hud
.mute_now:
	mov byte [volume], 0
	call os_speaker_off
	jmp .vol_hud

.read_pkt:
	cmp byte [is_paused], 1
	jne .do_rx
	mov ax, 1
	call os_pause
	jmp .stream_loop

.do_rx:
	mov word [rx_timeout], 9	; ~0.5s tick timeout so Q/Space stay responsive
	call recv_yt_packet
	jnc .got_pkt

	cmp byte [last_err], 1
	jne .stream_loop
	; Checksum error banner
	mov cx, 8
	mov dx, 188
	mov bl, COL_RED
	mov si, msg_bad_pkt
	call draw_text_320
	call blit_backbuffer
	jmp .stream_loop

.got_pkt:
	mov al, [rx_type]
	cmp al, PKT_PALETTE
	je .handle_palette
	cmp al, PKT_FRAME_RLE
	je .handle_frame
	cmp al, PKT_AUDIO_U8
	je .handle_audio
	cmp al, PKT_EOS
	je .handle_eos
	cmp al, PKT_ERROR
	je .handle_error
	jmp .stream_loop

.handle_palette:
	call apply_pkt_palette
	jmp .stream_loop

.handle_frame:
	call decode_rle_to_backbuffer
	call draw_play_hud
	call blit_backbuffer
	jmp .stream_loop

.handle_audio:
	call play_pkt_audio
	jmp .stream_loop

.handle_eos:
	call os_speaker_off
	mov cx, 48
	mov dx, 92
	mov bl, COL_YELLOW
	mov si, msg_eos
	call draw_text_320
	call blit_backbuffer
	call os_wait_for_key
	ret

.handle_error:
	call os_speaker_off
	call clear_backbuffer
	mov cx, 24
	mov dx, 84
	mov bl, COL_RED
	mov si, msg_bridge_err
	call draw_text_320
	call blit_backbuffer
	call os_wait_for_key
	ret

.stop_stream:
	call os_speaker_off
	mov byte [ctrl_byte], 3
	mov al, CMD_CONTROL
	mov si, ctrl_byte
	mov cx, 1
	call send_yt_packet
	ret

; ==================================================================
; Offline Demo Mode (YTDEMO.DAT)
; ==================================================================
play_offline_demo:
	mov ax, demo_filename
	mov cx, DEMO_LOAD_ADDR
	call os_load_file
	jc .demo_missing

	; Validate header "YTD1"
	mov si, DEMO_LOAD_ADDR
	cmp byte [si], 'Y'
	jne .demo_bad
	cmp byte [si+1], 'T'
	jne .demo_bad
	cmp byte [si+2], 'D'
	jne .demo_bad
	cmp byte [si+3], '1'
	jne .demo_bad

	mov ax, [si+4]		; frame_count
	mov [demo_frames], ax

	; Load 768-byte palette from SI+6
	push si
	add si, 6
	call apply_ds_palette
	call restore_hud_colors
	pop si
	add si, 774
	mov [demo_start_ptr], si
	mov [demo_cur_ptr], si
	mov word [demo_cur_idx], 0
	mov byte [is_paused], 0

.demo_loop:
	call os_check_for_key
	cmp al, 'q'
	je .demo_exit
	cmp al, 'Q'
	je .demo_exit
	cmp al, 27
	je .demo_exit
	cmp al, ' '
	je .demo_toggle_pause
	cmp al, '+'
	je .demo_vol_up
	cmp al, '='
	je .demo_vol_up
	cmp al, '-'
	je .demo_vol_down
	jmp .demo_tick

.demo_toggle_pause:
	xor byte [is_paused], 1
	cmp byte [is_paused], 1
	jne .demo_tick
	call os_speaker_off
	jmp .demo_tick

.demo_vol_up:
	cmp byte [volume], 4
	jae .demo_tick
	inc byte [volume]
	jmp .demo_tick

.demo_vol_down:
	cmp byte [volume], 0
	je .demo_tick
	dec byte [volume]
	cmp byte [volume], 0
	jne .demo_tick
	call os_speaker_off

.demo_tick:
	cmp byte [is_paused], 1
	jne .demo_render
	call draw_play_hud
	call blit_backbuffer
	mov ax, 1
	call os_pause
	jmp .demo_loop

.demo_render:
	mov si, [demo_cur_ptr]
	lodsw				; AX = rle_len
	mov cx, ax
	lodsw				; AX = note_freq_hz
	mov [demo_note], ax

	; Decode RLE from DS:SI (len CX) -> BACK_SEG:0000
	push si
	push cx
	call decode_ds_rle_to_backbuffer
	pop cx
	pop si
	add si, cx
	mov [demo_cur_ptr], si

	; Play note if volume > 0
	cmp byte [volume], 0
	je .no_snd
	mov ax, [demo_note]
	call play_freq_pit
	jmp .after_snd
.no_snd:
	call os_speaker_off
.after_snd:
	call draw_play_hud
	call blit_backbuffer

	; ~100 ms frame delay
	mov ax, 1
	call os_pause

	inc word [demo_cur_idx]
	mov ax, [demo_cur_idx]
	cmp ax, [demo_frames]
	jb .demo_loop
	; Loop clip seamlessly
	mov ax, [demo_start_ptr]
	mov [demo_cur_ptr], ax
	mov word [demo_cur_idx], 0
	jmp .demo_loop

.demo_exit:
	call os_speaker_off
	ret

.demo_missing:
	call clear_backbuffer
	mov cx, 28
	mov dx, 88
	mov bl, COL_RED
	mov si, msg_demo_missing
	call draw_text_320
	call blit_backbuffer
	call os_wait_for_key
	ret

.demo_bad:
	call clear_backbuffer
	mov cx, 36
	mov dx, 88
	mov bl, COL_RED
	mov si, msg_bad_pkt
	call draw_text_320
	call blit_backbuffer
	call os_wait_for_key
	ret

show_offline_notice:
	call clear_backbuffer
	mov cx, 16
	mov dx, 80
	mov bl, COL_YELLOW
	mov si, msg_no_bridge
	call draw_text_320
	mov cx, 28
	mov dx, 96
	mov bl, COL_WHITE
	mov si, msg_start_offline
	call draw_text_320
	call blit_backbuffer
	mov ax, 8
	call os_pause
	ret

; ==================================================================
; Video, Palette, RLE & Audio Helpers
; ==================================================================
set_ui_palette:
	; Ensure clean VGA colors for UI slots 236..255
	mov al, COL_BG
	mov bh, 2
	mov bl, 3
	mov ch, 5
	call set_dac_color
	mov al, COL_PANEL
	mov bh, 8
	mov bl, 9
	mov ch, 14
	call set_dac_color
	mov al, COL_SEL
	mov bh, 18
	mov bl, 8
	mov ch, 12
	call set_dac_color
	mov al, COL_RED
	mov bh, 56
	mov bl, 6
	mov ch, 6
	call set_dac_color
	mov al, COL_GREEN
	mov bh, 10
	mov bl, 54
	mov ch, 18
	call set_dac_color
	mov al, COL_YELLOW
	mov bh, 62
	mov bl, 54
	mov ch, 12
	call set_dac_color
	mov al, COL_GRAY
	mov bh, 38
	mov bl, 40
	mov ch, 44
	call set_dac_color
	mov al, COL_WHITE
	mov bh, 63
	mov bl, 63
	mov ch, 63
	call set_dac_color
	ret

; IN: AL = index, BH=R, BL=G, CH=B (0..63)
set_dac_color:
	mov dx, 03C8h
	out dx, al
	inc dx
	mov al, bh
	out dx, al
	mov al, bl
	out dx, al
	mov al, ch
	out dx, al
	ret

apply_pkt_palette:
	push ds
	mov ax, PKT_SEG
	mov ds, ax
	xor si, si
	call apply_ds_palette
	pop ds
restore_hud_colors:
	mov al, COL_RED
	mov bh, 56
	mov bl, 6
	mov ch, 6
	call set_dac_color
	mov al, COL_GREEN
	mov bh, 10
	mov bl, 54
	mov ch, 18
	call set_dac_color
	mov al, COL_YELLOW
	mov bh, 62
	mov bl, 54
	mov ch, 12
	call set_dac_color
	mov al, COL_WHITE
	mov bh, 63
	mov bl, 63
	mov ch, 63
	call set_dac_color
	ret

apply_ds_palette:
	mov dx, 03C8h
	xor al, al
	out dx, al
	inc dx
	mov cx, 768
.pal_lp:
	lodsb
	out dx, al
	loop .pal_lp
	ret

; Decode RLE from PKT_SEG:0000 ([rx_len] bytes) -> BACK_SEG:0000 (max 64000 bytes)
decode_rle_to_backbuffer:
	push ds
	push es
	mov cx, [rx_len]
	shr cx, 1		; pairs count
	jcxz .rle_done
	mov ax, PKT_SEG
	mov ds, ax
	mov ax, BACK_SEG
	mov es, ax
	xor si, si
	xor di, di
	xor ax, ax
.rle_pair:
	cmp di, 64000
	jae .rle_done
	mov al, [ds:si]		; count
	mov bl, [ds:si+1]	; color (235 = DELTA_SKIP)
	add si, 2
	push cx
	mov cl, al
	xor ch, ch
	cmp bl, 235
	je .rle_skip
	mov al, bl
	rep stosb
	jmp .rle_next
.rle_skip:
	add di, cx
.rle_next:
	pop cx
	dec cx
	jnz .rle_pair
.rle_done:
	pop es
	pop ds
	ret

; Decode RLE from DS:SI (CX bytes) -> BACK_SEG:0000
decode_ds_rle_to_backbuffer:
	push es
	shr cx, 1
	jcxz .done
	mov ax, BACK_SEG
	mov es, ax
	xor di, di
.pair:
	cmp di, 64000
	jae .done
	mov al, [ds:si]
	mov bl, [ds:si+1]
	add si, 2
	push cx
	mov cl, al
	xor ch, ch
	mov al, bl
	rep stosb
	pop cx
	dec cx
	jnz .pair
.done:
	pop es
	ret

play_pkt_audio:
	cmp byte [volume], 0
	je .muted

	; Zero-crossing pitch estimation from 4000 Hz mono 8-bit PCM chunk
	; Count upward crossings through midpoint 128 across PKT_SEG:0000..[rx_len]
	push ds
	mov cx, [rx_len]
	cmp cx, 2
	jb .silence_pop
	mov ax, PKT_SEG
	mov ds, ax
	xor si, si
	xor bx, bx		; upward crossing counter
	lodsb
	mov ah, al		; AH = previous sample
	dec cx
.zc_loop:
	lodsb			; AL = current sample
	cmp ah, 128
	jae .not_cross
	cmp al, 128
	jb .not_cross
	inc bx
.not_cross:
	mov ah, al
	loop .zc_loop
	pop ds

	cmp bx, 1
	jb .muted
	; freq = (bx * 4000) / [rx_len]
	mov ax, bx
	mov cx, 4000
	mul cx
	mov cx, [rx_len]
	cmp cx, 1
	jbe .muted
	div cx
	cmp ax, 60
	jb .muted
	cmp ax, 2000
	jbe .play_it
	mov ax, 2000
.play_it:
	call play_freq_pit
	ret

.silence_pop:
	pop ds
.muted:
	call os_speaker_off
	ret

play_freq_pit:
	cmp ax, 50
	jb .off
	pusha
	mov bx, ax
	mov dx, 0012h
	mov ax, 34DCh
	div bx
	mov bx, ax
	mov al, 0B6h
	out 43h, al
	mov ax, bx
	out 42h, al
	mov al, ah
	out 42h, al
	in al, 61h
	or al, 03h
	out 61h, al
	popa
	ret
.off:
	call os_speaker_off
	ret

; ==================================================================
; UI Drawing (Backbuffer Segment 0x3000)
; ==================================================================
clear_backbuffer:
	push es
	mov ax, BACK_SEG
	mov es, ax
	xor di, di
	mov al, COL_BG
	mov ah, al
	mov cx, 32000
	rep stosw
	pop es
	ret

; Draw filled rect: AX=x, BX=y, CX=w, DX=h, [rect_col]=color
draw_rect:
	pusha
	push es
	mov [rect_w], cx
	mov [rect_h], dx
	mov si, ax		; x
	mov ax, BACK_SEG
	mov es, ax
	; offset = y * 320 + x
	mov ax, bx
	mov bp, 320
	mul bp
	add ax, si
	mov di, ax
	mov al, [rect_col]
.row_lp:
	push di
	mov cx, [rect_w]
	rep stosb
	pop di
	add di, 320
	dec word [rect_h]
	jnz .row_lp
	pop es
	popa
	ret

; Draw zero-terminated string DS:SI at X=CX, Y=DX, color=BL into BACK_SEG
draw_text_320:
	pusha
.next_ch:
	lodsb
	cmp al, 0
	je .done
	push cx
	push dx
	push bx
	call draw_char_8x8
	pop bx
	pop dx
	pop cx
	add cx, 8
	jmp .next_ch
.done:
	popa
	ret

draw_char_8x8:
	pusha
	push ds
	push es
	; Get glyph addr = font_off + AL * 8
	xor ah, ah
	shl ax, 3
	mov si, [font_off]
	add si, ax
	mov ax, [font_seg]
	push ax

	; Dest DI = Y*320 + X
	mov ax, dx
	mov bp, 320
	mul bp
	add ax, cx
	mov di, ax

	mov ax, BACK_SEG
	mov es, ax
	pop ds			; DS:SI = ROM font glyph

	mov cx, 8		; 8 rows
.char_row:
	lodsb			; font row bitmap
	push cx
	mov cx, 8
.char_col:
	shl al, 1
	jnc .skip_px
	mov [es:di], bl
.skip_px:
	inc di
	loop .char_col
	add di, 312		; next scanline (320 - 8)
	pop cx
	loop .char_row

	pop es
	pop ds
	popa
	ret

draw_home_screen:
	call clear_backbuffer

	; Top red YouTube header (y=0..22)
	mov byte [rect_col], COL_RED
	xor ax, ax
	xor bx, bx
	mov cx, 320
	mov dx, 22
	call draw_rect

	mov cx, 10
	mov dx, 7
	mov bl, COL_WHITE
	mov si, ui_title
	call draw_text_320

	; Status row (y=26..38)
	cmp byte [bridge_online], 1
	je .st_on
	mov cx, 10
	mov dx, 28
	mov bl, COL_YELLOW
	mov si, ui_status_off
	call draw_text_320
	jmp .draw_list
.st_on:
	mov cx, 10
	mov dx, 28
	mov bl, COL_GREEN
	mov si, ui_status_on
	call draw_text_320

.draw_list:
	; Panel box (y=42..170)
	mov byte [rect_col], COL_PANEL
	mov ax, 8
	mov bx, 42
	mov cx, 304
	mov dx, 130
	call draw_rect

	xor ax, ax
.row_loop:
	push ax
	mov bl, 24
	mul bl
	add ax, 48
	mov [.row_y], ax
	pop ax
	push ax

	cmp al, [sel_idx]
	jne .not_sel
	mov byte [rect_col], COL_SEL
	mov bx, [.row_y]
	sub bx, 3
	mov ax, 12
	mov cx, 296
	mov dx, 20
	call draw_rect
.not_sel:
	pop ax
	push ax
	shl ax, 5
	mov si, video_titles
	add si, ax
	mov cx, 18
	mov dx, [.row_y]
	mov bl, COL_WHITE
	call draw_text_320

	pop ax
	push ax
	shl ax, 3
	mov si, video_durs
	add si, ax
	mov cx, 260
	mov dx, [.row_y]
	mov bl, COL_GRAY
	call draw_text_320

	pop ax
	inc al
	cmp al, [vid_count]
	jb .row_loop

	; Bottom footer controls (y=178..199)
	mov byte [rect_col], COL_PANEL
	xor ax, ax
	mov bx, 178
	mov cx, 320
	mov dx, 22
	call draw_rect

	mov cx, 4
	mov dx, 185
	mov bl, COL_WHITE
	mov si, ui_footer
	call draw_text_320
	ret
.row_y dw 0

draw_play_hud:
	mov byte [rect_col], 0
	xor ax, ax
	mov bx, 184
	mov cx, 320
	mov dx, 16
	call draw_rect

	cmp byte [is_paused], 1
	je .hud_p
	mov si, hud_playing
	mov bl, COL_GREEN
	jmp .hud_s
.hud_p:
	mov si, hud_paused
	mov bl, COL_YELLOW
.hud_s:
	mov cx, 6
	mov dx, 188
	call draw_text_320

	; Volume / Mute status
	cmp byte [volume], 0
	je .hud_mute
	mov al, [volume]
	add al, '0'
	mov [hud_vol_txt + 4], al
	mov si, hud_vol_txt
	jmp .draw_v
.hud_mute:
	mov si, hud_mute_txt
.draw_v:
	mov cx, 80
	mov dx, 188
	mov bl, COL_WHITE
	call draw_text_320
	ret

prompt_search_query:
	mov word [query_len], 0
	mov byte [search_buf], 0
.redraw:
	call draw_home_screen
	mov byte [rect_col], COL_SEL
	mov ax, 8
	mov bx, 23
	mov cx, 304
	mov dx, 14
	call draw_rect

	mov cx, 12
	mov dx, 26
	mov bl, COL_YELLOW
	mov si, msg_srch_lbl
	call draw_text_320

	mov cx, 76
	mov dx, 26
	mov bl, COL_WHITE
	mov si, search_buf
	call draw_text_320
	call blit_backbuffer

	call os_wait_for_key
	cmp al, 27		; ESC
	je .cancel
	cmp al, 13		; Enter
	je .submit
	cmp al, 8		; Backspace
	je .bksp
	cmp al, 32
	jb .redraw
	cmp al, 126
	ja .redraw
	mov bx, [query_len]
	cmp bx, 26
	jae .redraw
	mov [search_buf + bx], al
	inc bx
	mov byte [search_buf + bx], 0
	mov [query_len], bx
	jmp .redraw

.bksp:
	mov bx, [query_len]
	cmp bx, 0
	je .redraw
	dec bx
	mov byte [search_buf + bx], 0
	mov [query_len], bx
	jmp .redraw

.submit:
	cmp word [query_len], 0
	je .cancel
	; Show "Searching..." banner
	mov byte [rect_col], COL_BG
	mov ax, 8
	mov bx, 23
	mov cx, 304
	mov dx, 14
	call draw_rect
	mov cx, 12
	mov dx, 26
	mov bl, COL_YELLOW
	mov si, msg_searching
	call draw_text_320
	call blit_backbuffer
	clc
	ret

.cancel:
	stc
	ret

blit_backbuffer:
	push ds
	push es
	mov ax, BACK_SEG
	mov ds, ax
	mov ax, VRAM_SEG
	mov es, ax
	xor si, si
	xor di, di
	mov cx, 32000
	rep movsw
	pop es
	pop ds
	ret

; ==================================================================
; Data & Variables
; ==================================================================
font_seg	dw 0F000h
font_off	dw 0FA6Eh

bridge_online	db 0
has_sb16	db 0
vid_count	db 5
sel_idx		db 0
is_paused	db 0
volume		db 0
play_idx_byte	db 0
play_vol_byte	db 0
ctrl_byte	db 0

rx_timeout	dw 18
rx_type		db 0
rx_len		dw 0
last_err	db 0

rect_col	db 0
rect_w		dw 0
rect_h		dw 0

demo_filename	db 'YTDEMO.DAT', 0
demo_frames	dw 0
demo_start_ptr	dw 0
demo_cur_ptr	dw 0
demo_cur_idx	dw 0
demo_note	dw 0

ui_title	db 'YTUBE - RUTHWIN OS VIDEO STREAMER', 0
ui_status_on	db 'Bridge: COM1 Connected (Live Stream)', 0
ui_status_off	db 'Bridge: Offline (Press [O] for Demo)', 0
ui_footer	db '[UP/DN]Sel [ENT]Play [S]Srch [O]Demo Q', 0

msg_srch_lbl	db 'Search:', 0
msg_searching	db 'Searching live YouTube over COM1...', 0
rx_wait_sync	dw 36
sync_tries	db 1
query_len	dw 0
search_buf	times 32 db 0

hud_playing	db 'PLAYING', 0
hud_paused	db 'PAUSED ', 0
hud_vol_txt	db 'VOL:3/4  [SPC] [M]Snd [Q]Back', 0
hud_mute_txt	db 'SILENT   [SPC] [M]Snd [Q]Back', 0

msg_connecting	db 'Connecting to YTUBE bridge...', 0
msg_no_bridge	db 'Host bridge not connected on COM1!', 0
msg_start_offline db 'Starting Offline Demo (YTDEMO.DAT)...', 0
msg_eos		db 'End of stream - Press any key...', 0
msg_bad_pkt	db 'Bad packet / checksum error!', 0
msg_bridge_err	db 'Bridge stream error! Press any key...', 0
msg_demo_missing db 'YTDEMO.DAT not found on disk!', 0

; 5 slots * 32 bytes for titles (offline defaults)
video_titles:
.t0:	db '1. Solar Orbit (Offline)   ', 0
	times 32 - ($ - .t0) db 0
.t1:	db '2. Matrix Rain (Bridge)    ', 0
	times 32 - ($ - .t1) db 0
.t2:	db '3. Starfield (Bridge)      ', 0
	times 32 - ($ - .t2) db 0
.t3:	db '4. Retro Plasma (Bridge)   ', 0
	times 32 - ($ - .t3) db 0
.t4:	db '5. Spectrum Bars (Bridge)  ', 0
	times 32 - ($ - .t4) db 0

; 5 slots * 8 bytes for durations
video_durs:
	db 'DEMO  ', 0, 0
	db '0:12  ', 0, 0
	db '0:12  ', 0, 0
	db '0:12  ', 0, 0
	db '0:12  ', 0, 0
