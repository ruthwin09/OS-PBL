; ==================================================================
; RUTHWIN OS - HD MODE 13h WEBCAM STREAMER (CAMERA.BIN)
; 320x180 256-Color Zero-Lag Pull-Sync Webcam Viewer over COM1 (115200 baud)
; Protocol ('CM' frames):
;   Guest -> Host: 'F' (request next frame), or 'M','C','R','G','B',' ' (mode keys)
;   Host -> Guest: 'C','M', type(1B), len_lo(1B), len_hi(1B), payload..., xor_chk(1B)
;     type=1: 768-byte 6-bit VGA DAC palette
;     type=2: RLE+Delta (235 = skip run_len) frame for 320x180 viewport (y=12..191)
; ==================================================================

	BITS 16
	ORG 32768

%include "mikedev.inc"

BACK_SEG	equ 03000h
PKT_SEG		equ 04000h
VRAM_SEG	equ 0A000h
VIEW_START	equ 3840		; 320 * 12
VIEW_END	equ 61440		; 320 * 192

COM1_DATA	equ 03F8h
COM1_LSR	equ 03FDh

PKT_PALETTE	equ 1
PKT_FRAME	equ 2
DELTA_SKIP	equ 235

COL_BG		equ 0
COL_BAR		equ 236
COL_RED		equ 238
COL_GREEN	equ 239
COL_YELLOW	equ 240
COL_WHITE	equ 255

start:
	; Save BIOS 8x8 ROM font pointer
	push es
	mov ax, 1130h
	mov bh, 03h
	int 10h
	mov word [font_seg], es
	mov word [font_off], bp
	pop es

	; Initialize COM1 UART at 115200 baud, 8N1, 16550 FIFO + DTR/RTS
	call init_com1

	; Switch to VGA Mode 13h (320x200x256)
	mov ax, 0013h
	int 10h

	call set_hud_palette
	call clear_backbuffer
	call draw_hud_and_wait_banner
	call blit_backbuffer

main_loop:
	; 1. Non-blocking keyboard handling (instant Q/ESC + color mode hotkeys)
	call poll_keys_and_forward
	jc exit_camera

	; 2. Pull exactly 1 fresh frame from host ('F') -> guarantees zero buffer lag!
	mov al, 'F'
	call tx_byte

.rx_more:
	call recv_cm_packet
	jc .no_pkt

	mov al, [rx_type]
	cmp al, PKT_PALETTE
	je .apply_pal
	cmp al, PKT_FRAME
	je .render_frame
	jmp .rx_more

.apply_pal:
	call apply_pkt_palette
	jmp .rx_more

.render_frame:
	cmp byte [hud_dirty], 0
	je .skip_hud
	call draw_hud_bars
	call blit_backbuffer
	mov byte [hud_dirty], 0
.skip_hud:
	call decode_rle_viewport
	call blit_viewport
	jmp main_loop

.no_pkt:
	; Bridge offline/restarting: keep checking keys cleanly
	jmp main_loop

exit_camera:
	mov ax, 0003h
	int 10h
	call os_clear_screen
	call os_show_cursor
	ret

; ==================================================================
; Keyboard & Mode Switching
; ==================================================================
poll_keys_and_forward:
	call os_check_for_key
	cmp al, 0
	je .ok
	cmp al, 27		; ESC
	je .quit
	cmp al, 'q'
	je .quit
	cmp al, 'Q'
	je .quit
	cmp al, ' '
	je .fwd_key
	; Normalize lowercase c/r/g/b/m -> uppercase
	cmp al, 'a'
	jb .chk_up
	cmp al, 'z'
	ja .chk_up
	sub al, 32
.chk_up:
	cmp al, 'M'
	je .set_mode
	cmp al, 'C'
	je .set_mode
	cmp al, 'R'
	je .set_mode
	cmp al, 'G'
	je .set_mode
	cmp al, 'B'
	je .set_mode
	jmp .ok

.set_mode:
	mov [cur_mode_ch], al
	mov byte [hud_dirty], 1
.fwd_key:
	call tx_byte
.ok:
	clc
	ret
.quit:
	stc
	ret

; ==================================================================
; Hardware UART COM1 (115200 baud + inline fast RX)
; ==================================================================
init_com1:
	mov dx, 03FBh
	mov al, 80h
	out dx, al
	mov dx, 03F8h
	mov al, 01h		; 115200 baud divisor = 1
	out dx, al
	mov dx, 03F9h
	xor al, al
	out dx, al
	mov dx, 03FBh
	mov al, 03h		; 8N1
	out dx, al
	mov dx, 03FAh
	mov al, 0C7h		; 16550 14-byte FIFO
	out dx, al
	mov dx, 03FCh
	mov al, 03h		; DTR + RTS
	out dx, al
	; Drain stale RX FIFO
	mov cx, 64
.drn:
	mov dx, COM1_LSR
	in al, dx
	test al, 1
	jz .done
	mov dx, COM1_DATA
	in al, dx
	loop .drn
.done:
	ret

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

; Receive 'CM' framed packet -> PKT_SEG:0000
recv_cm_packet:
	push es
	mov ax, PKT_SEG
	mov es, ax

.find_c:
	call rx_byte_tick
	jc .fail
	cmp al, 'C'
	jne .find_c
	call rx_byte_tick
	jc .fail
	cmp al, 'M'
	jne .find_c

	call rx_byte_tick
	jc .fail
	mov [rx_type], al
	mov bl, al

	call rx_byte_tick
	jc .fail
	mov byte [rx_len], al
	xor bl, al

	call rx_byte_tick
	jc .fail
	mov byte [rx_len+1], al
	xor bl, al

	mov cx, [rx_len]
	cmp cx, 64500
	ja .fail
	xor di, di
	jcxz .chk

.fast_pay:
	mov dx, COM1_LSR
	in al, dx
	test al, 1
	jz .slow_pay
	mov dx, COM1_DATA
	in al, dx
	jmp .store_b
.slow_pay:
	call rx_byte_tick
	jc .fail
.store_b:
	mov [es:di], al
	inc di
	xor bl, al
	loop .fast_pay

.chk:
	call rx_byte_tick
	jc .fail
	cmp al, bl
	jne .fail
	pop es
	clc
	ret
.fail:
	pop es
	stc
	ret

; Poll COM1 up to ~0.4s (7 BIOS ticks) while keeping ESC/Q responsive
rx_byte_tick:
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
	mov bx, [046Ch]
.wait_rx:
	mov dx, COM1_LSR
	in al, dx
	test al, 1
	jnz .ready_slow
	mov cx, [046Ch]
	sub cx, bx
	cmp cx, 7
	jb .wait_rx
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
; Graphics, Palette & RLE+Delta Decoding
; ==================================================================
apply_pkt_palette:
	push ds
	mov ax, PKT_SEG
	mov ds, ax
	xor si, si
	mov dx, 03C8h
	xor al, al
	out dx, al
	inc dx
	mov cx, 768
.plp:
	lodsb
	out dx, al
	loop .plp
	pop ds
set_hud_palette:
	mov al, COL_BAR
	mov bh, 6
	mov bl, 10
	mov ch, 20
	call set_dac
	mov al, COL_RED
	mov bh, 56
	mov bl, 8
	mov ch, 8
	call set_dac
	mov al, COL_GREEN
	mov bh, 12
	mov bl, 56
	mov ch, 22
	call set_dac
	mov al, COL_YELLOW
	mov bh, 62
	mov bl, 54
	mov ch, 10
	call set_dac
	mov al, COL_WHITE
	mov bh, 63
	mov bl, 63
	mov ch, 63
	call set_dac
	ret

set_dac:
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

decode_rle_viewport:
	push ds
	push es
	mov cx, [rx_len]
	shr cx, 1
	jcxz .done
	mov ax, PKT_SEG
	mov ds, ax
	mov ax, BACK_SEG
	mov es, ax
	xor si, si
	mov di, VIEW_START
	xor ax, ax
.pair:
	cmp di, VIEW_END
	jae .done
	mov al, [ds:si]
	mov bl, [ds:si+1]
	add si, 2
	push cx
	mov cl, al
	xor ch, ch
	cmp bl, DELTA_SKIP
	je .skip_run
	mov al, bl
	rep stosb
	jmp .next_run
.skip_run:
	add di, cx
.next_run:
	pop cx
	dec cx
	jnz .pair
.done:
	pop es
	pop ds
	ret

draw_hud_and_wait_banner:
	call draw_hud_bars
	mov cx, 24
	mov dx, 84
	mov bl, COL_YELLOW
	mov si, msg_wait1
	call draw_text_320
	mov cx, 28
	mov dx, 102
	mov bl, COL_WHITE
	mov si, msg_wait2
	call draw_text_320
	ret

draw_hud_bars:
	; Top Bar (y=0..11)
	mov byte [rect_col], COL_BAR
	xor ax, ax
	xor bx, bx
	mov cx, 320
	mov dx, 12
	call draw_rect

	mov cx, 4
	mov dx, 2
	mov bl, COL_WHITE
	mov si, hdr_title
	call draw_text_320

	; Mode badge on right (x=264)
	mov al, [cur_mode_ch]
	mov [mode_badge + 5], al
	mov cx, 264
	mov dx, 2
	mov bl, COL_GREEN
	mov si, mode_badge
	call draw_text_320

	; Bottom Bar (y=192..199)
	mov byte [rect_col], COL_BAR
	xor ax, ax
	mov bx, 192
	mov cx, 320
	mov dx, 8
	call draw_rect

	mov cx, 4
	mov dx, 192
	mov bl, COL_WHITE
	mov si, ftr_keys
	call draw_text_320
	ret

clear_backbuffer:
	push es
	mov ax, BACK_SEG
	mov es, ax
	xor di, di
	xor ax, ax
	mov cx, 32000
	rep stosw
	pop es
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

blit_viewport:
	push ds
	push es
	mov ax, BACK_SEG
	mov ds, ax
	mov ax, VRAM_SEG
	mov es, ax
	mov si, VIEW_START
	mov di, VIEW_START
	mov cx, 28800		; (320 * 180) / 2 words
	rep movsw
	pop es
	pop ds
	ret

draw_rect:
	pusha
	push es
	mov [rect_w], cx
	mov [rect_h], dx
	mov cx, ax
	mov ax, bx
	mov bp, 320
	mul bp
	add ax, cx
	mov di, ax
	mov ax, BACK_SEG
	mov es, ax
	mov al, [rect_col]
.rlp:
	push di
	mov cx, [rect_w]
	rep stosb
	pop di
	add di, 320
	dec word [rect_h]
	jnz .rlp
	pop es
	popa
	ret

draw_text_320:
	pusha
.lp:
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
	jmp .lp
.done:
	popa
	ret

draw_char_8x8:
	pusha
	push ds
	push es
	xor ah, ah
	shl ax, 3
	mov si, [font_off]
	add si, ax
	mov ax, [font_seg]
	push ax
	mov ax, dx
	mov bp, 320
	mul bp
	add ax, cx
	mov di, ax
	mov ax, BACK_SEG
	mov es, ax
	pop ds
	mov cx, 8
.row:
	lodsb
	push cx
	mov cx, 8
.col:
	shl al, 1
	jnc .skp
	mov [es:di], bl
.skp:
	inc di
	loop .col
	add di, 312
	pop cx
	loop .row
	pop es
	pop ds
	popa
	ret

; ==================================================================
; Data
; ==================================================================
font_seg	dw 0F000h
font_off	dw 0FA6Eh

rx_type		db 0
rx_len		dw 0
rect_col	db 0
rect_w		dw 0
rect_h		dw 0

cur_mode_ch	db 'M'
hud_dirty	db 1
mode_badge	db 'MODE:M', 0

hdr_title	db 'RUTHWIN HD CAM 320x180 COM1', 0
ftr_keys	db '[M]Full [C]RGB [R]Red [G]Grn [B]Blu Q', 0
msg_wait1	db 'Waiting for webcam_streamer.py...', 0
msg_wait2	db 'Run start_camera.bat on Windows', 0
