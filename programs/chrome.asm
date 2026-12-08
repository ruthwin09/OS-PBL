; ==================================================================
; RUTHWIN OS - CHROME WEB BROWSER (CHROME.APP)
; Host-Bridged Real Internet Google Chrome Client in VGA Mode 13h
; Features:
;   - Connects over COM1 (0x3F8) to chrome_bridge.py / ytube_bridge.py
;   - Displays live headless Google Chrome pages (320x168 viewport)
;   - Address/Search bar [G], In-page Type [T], Cursor (Arrows), Click (Enter)
;   - Scroll Up/Down (W/S or PgUp/PgDn), Back [B], Reload [R], Quit [Q/ESC]
; ==================================================================

	BITS 16
	ORG 32768

%include "mikedev.inc"

BACK_SEG	equ 03000h
PKT_SEG		equ 04000h
VRAM_SEG	equ 0A000h
VIEW_START	equ 6400		; 320 * 20
VIEW_END	equ 60160		; 320 * 188

COM1_DATA	equ 03F8h
COM1_LSR	equ 03FDh

; Custom UI colors (236..255)
COL_BG		equ 0
COL_BAR		equ 236
COL_ACCENT	equ 237
COL_RED		equ 238
COL_GREEN	equ 239
COL_YELLOW	equ 240
COL_GRAY	equ 245
COL_WHITE	equ 255

; Protocol IDs
PKT_PALETTE	equ 04h
PKT_FRAME_RLE	equ 05h
PKT_ERROR	equ 09h
CMD_BROWSE_URL	equ 10h
CMD_BROWSER_INP	equ 11h
PKT_BROWSER_META equ 12h
CMD_BROWSER_TYPE equ 13h

start:
	; Save BIOS 8x8 ROM font address
	push es
	mov ax, 1130h
	mov bh, 03h
	int 10h
	mov word [font_seg], es
	mov word [font_off], bp
	pop es

	call init_com1

	mov ax, 0013h
	int 10h

	call set_ui_palette
	call clear_backbuffer
	call draw_chrome_bars

	; Load default homepage: https://www.google.com
	mov si, default_url
	mov cx, 22
	call copy_to_input
	call navigate_input_buf

browser_loop:
	call blit_with_cursor
	call os_wait_for_key

	cmp al, 'q'
	je exit_chrome
	cmp al, 'Q'
	je exit_chrome
	cmp al, 27		; ESC
	je exit_chrome

	cmp ah, 48h		; Up arrow
	je .cur_up
	cmp ah, 50h		; Down arrow
	je .cur_down
	cmp ah, 4Bh		; Left arrow
	je .cur_left
	cmp ah, 4Dh		; Right arrow
	je .cur_right

	cmp al, 13		; Enter -> Click
	je .do_click
	cmp al, 'g'
	je .do_go
	cmp al, 'G'
	je .do_go
	cmp al, 't'
	je .do_type
	cmp al, 'T'
	je .do_type
	cmp al, 'w'
	je .scroll_up
	cmp al, 'W'
	je .scroll_up
	cmp ah, 49h		; PgUp
	je .scroll_up
	cmp al, 's'
	je .scroll_dn
	cmp al, 'S'
	je .scroll_dn
	cmp ah, 51h		; PgDn
	je .scroll_dn
	cmp al, 'b'
	je .go_back
	cmp al, 'B'
	je .go_back
	cmp al, 'r'
	je .reload
	cmp al, 'R'
	je .reload
	jmp browser_loop

.cur_up:
	cmp word [cur_y], 26
	jb .clamp_y0
	sub word [cur_y], 6
	jmp browser_loop
.clamp_y0:
	mov word [cur_y], 20
	jmp browser_loop

.cur_down:
	add word [cur_y], 6
	cmp word [cur_y], 182
	jbe browser_loop
	mov word [cur_y], 182
	jmp browser_loop

.cur_left:
	cmp word [cur_x], 6
	jb .clamp_x0
	sub word [cur_x], 6
	jmp browser_loop
.clamp_x0:
	mov word [cur_x], 0
	jmp browser_loop

.cur_right:
	add word [cur_x], 6
	cmp word [cur_x], 313
	jbe browser_loop
	mov word [cur_x], 313
	jmp browser_loop

.do_click:
	mov byte [inp_pkt], 'c'
	mov ax, [cur_x]
	mov [inp_pkt + 1], ax
	mov ax, [cur_y]
	sub ax, 20
	mov [inp_pkt + 3], ax
	call show_loading_banner
	mov al, CMD_BROWSER_INP
	mov si, inp_pkt
	mov cx, 5
	call send_yt_packet
	call recv_browser_view
	jmp browser_loop

.do_go:
	mov si, lbl_go
	call prompt_bar_input
	jc browser_loop
	call navigate_input_buf
	jmp browser_loop

.do_type:
	mov si, lbl_type
	call prompt_bar_input
	jc browser_loop
	call show_loading_banner
	mov al, CMD_BROWSER_TYPE
	mov si, input_buf
	mov cx, [input_len]
	call send_yt_packet
	call recv_browser_view
	jmp browser_loop

.scroll_up:
	mov byte [inp_pkt], 'u'
	jmp .send_simple_inp
.scroll_dn:
	mov byte [inp_pkt], 'd'
	jmp .send_simple_inp
.go_back:
	mov byte [inp_pkt], 'b'
	jmp .send_simple_inp
.reload:
	mov byte [inp_pkt], 'r'
.send_simple_inp:
	call show_loading_banner
	mov al, CMD_BROWSER_INP
	mov si, inp_pkt
	mov cx, 1
	call send_yt_packet
	call recv_browser_view
	jmp browser_loop

exit_chrome:
	mov ax, 0003h
	int 10h
	call os_clear_screen
	call os_show_cursor
	ret

; ==================================================================
; Navigation & Bridge Packet Reception
; ==================================================================
navigate_input_buf:
	call show_loading_banner
	call drain_com1
	mov byte [.tries], 2
.retry:
	mov al, CMD_BROWSE_URL
	mov si, input_buf
	mov cx, [input_len]
	call send_yt_packet
	call recv_browser_view
	cmp byte [got_frame], 1
	je .done
	dec byte [.tries]
	jnz .retry
.done:
	ret
.tries db 2

recv_browser_view:
	mov byte [got_frame], 0
.next_pkt:
	mov word [rx_timeout], 360	; up to ~20s for Chrome launch / page load
	call recv_yt_packet
	jc .timeout_or_err

	mov al, [rx_type]
	cmp al, PKT_PALETTE
	je .do_pal
	cmp al, PKT_BROWSER_META
	je .do_meta
	cmp al, PKT_FRAME_RLE
	je .do_frame
	cmp al, PKT_ERROR
	je .do_err
	jmp .next_pkt

.do_pal:
	call apply_pkt_palette
	jmp .next_pkt

.do_meta:
	call copy_meta_url
	jmp .next_pkt

.do_frame:
	call decode_rle_viewport
	call draw_chrome_bars
	mov byte [got_frame], 1
	ret

.do_err:
	call draw_chrome_bars
	mov si, msg_err
	call draw_center_notice
	ret

.timeout_or_err:
	cmp byte [got_frame], 1
	je .done
	call draw_chrome_bars
	mov si, msg_offline
	call draw_center_notice
.done:
	ret

copy_meta_url:
	push ds
	push es
	mov ax, ds
	mov es, ax
	mov ax, PKT_SEG
	mov ds, ax
	xor si, si
	mov cx, [cs:rx_len]
	cmp cx, 32
	jbe .len_ok
	mov cx, 32
.len_ok:
	mov di, url_buf
	jcxz .zterm
.cp:
	lodsb
	stosb
	loop .cp
.zterm:
	xor al, al
	stosb
	pop es
	pop ds
	ret

; ==================================================================
; UI Prompt, Chrome Toolbars & Cursor Drawing
; ==================================================================
; IN: DS:SI = prompt label ("URL: " or "Type:")
prompt_bar_input:
	mov word [input_len], 0
	mov byte [input_buf], 0
	mov [.lbl], si
.redraw:
	mov byte [rect_col], COL_ACCENT
	xor ax, ax
	xor bx, bx
	mov cx, 320
	mov dx, 20
	call draw_rect

	mov cx, 6
	mov dx, 6
	mov bl, COL_YELLOW
	mov si, [.lbl]
	call draw_text_320

	mov cx, 54
	mov dx, 6
	mov bl, COL_WHITE
	mov si, input_buf
	call draw_text_320
	call blit_with_cursor

	call os_wait_for_key
	cmp al, 27
	je .cancel
	cmp al, 13
	je .submit
	cmp al, 8
	je .bksp
	cmp al, 32
	jb .redraw
	cmp al, 126
	ja .redraw
	mov bx, [input_len]
	cmp bx, 31
	jae .redraw
	mov [input_buf + bx], al
	inc bx
	mov byte [input_buf + bx], 0
	mov [input_len], bx
	jmp .redraw

.bksp:
	mov bx, [input_len]
	cmp bx, 0
	je .redraw
	dec bx
	mov byte [input_buf + bx], 0
	mov [input_len], bx
	jmp .redraw

.submit:
	cmp word [input_len], 0
	je .cancel
	clc
	ret
.cancel:
	stc
	ret
.lbl dw 0

copy_to_input:
	push ax
	push di
	mov [input_len], cx
	mov di, input_buf
.lp:
	lodsb
	stosb
	loop .lp
	mov byte [di], 0
	pop di
	pop ax
	ret

show_loading_banner:
	mov byte [rect_col], COL_BAR
	xor ax, ax
	xor bx, bx
	mov cx, 320
	mov dx, 20
	call draw_rect
	mov cx, 8
	mov dx, 6
	mov bl, COL_YELLOW
	mov si, msg_loading
	call draw_text_320
	call blit_with_cursor
	ret

draw_center_notice:
	push si
	mov byte [rect_col], COL_BAR
	mov ax, 16
	mov bx, 72
	mov cx, 288
	mov dx, 48
	call draw_rect
	pop si
	mov cx, 24
	mov dx, 84
	mov bl, COL_RED
	call draw_text_320
	mov cx, 24
	mov dx, 102
	mov bl, COL_WHITE
	mov si, msg_offline_hint
	call draw_text_320
	ret

draw_chrome_bars:
	; Top URL Bar (y=0..19)
	mov byte [rect_col], COL_BAR
	xor ax, ax
	xor bx, bx
	mov cx, 320
	mov dx, 20
	call draw_rect

	mov byte [rect_col], COL_RED
	mov ax, 4
	mov bx, 3
	mov cx, 50
	mov dx, 14
	call draw_rect
	mov cx, 6
	mov dx, 6
	mov bl, COL_WHITE
	mov si, lbl_brand
	call draw_text_320

	mov cx, 60
	mov dx, 6
	mov bl, COL_GREEN
	mov si, url_buf
	call draw_text_320

	; Bottom Controls Bar (y=188..199)
	mov byte [rect_col], COL_BAR
	xor ax, ax
	mov bx, 188
	mov cx, 320
	mov dx, 12
	call draw_rect
	mov cx, 4
	mov dx, 190
	mov bl, COL_WHITE
	mov si, ui_footer
	call draw_text_320
	ret

blit_with_cursor:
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

	; Overlay 6x6 crisp pointer crosshair directly onto VRAM
	push es
	mov ax, VRAM_SEG
	mov es, ax
	mov ax, [cur_y]
	mov bx, 320
	mul bx
	add ax, [cur_x]
	mov di, ax
	mov byte [es:di], COL_YELLOW
	mov byte [es:di+1], COL_RED
	mov byte [es:di+320], COL_RED
	mov byte [es:di+321], COL_YELLOW
	mov byte [es:di+640], COL_YELLOW
	mov byte [es:di+641], COL_WHITE
	mov byte [es:di+962], COL_WHITE
	pop es
	ret

; ==================================================================
; Shared Hardware, Protocol & Graphics Helpers
; ==================================================================
init_com1:
	mov dx, 03FBh
	mov al, 80h
	out dx, al
	mov dx, 03F8h
	mov al, 01h
	out dx, al
	mov dx, 03F9h
	xor al, al
	out dx, al
	mov dx, 03FBh
	mov al, 03h
	out dx, al
	mov dx, 03FAh
	mov al, 0C7h
	out dx, al
	mov dx, 03FCh
	mov al, 03h
	out dx, al
	ret

drain_com1:
	mov cx, 256
.lp:
	mov dx, COM1_LSR
	in al, dx
	test al, 1
	jz .done
	mov dx, COM1_DATA
	in al, dx
	loop .lp
.done:
	ret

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
	xor bl, al
	call tx_byte
	mov al, byte [.plen]
	xor bl, al
	call tx_byte
	mov al, byte [.plen+1]
	xor bl, al
	call tx_byte
	mov cx, [.plen]
	jcxz .chk
.tx_pay:
	lodsb
	xor bl, al
	call tx_byte
	loop .tx_pay
.chk:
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
.wait:
	in al, dx
	test al, 20h
	jz .wait
	pop ax
	mov dx, COM1_DATA
	out dx, al
	pop dx
	ret

recv_yt_packet:
	push es
	mov ax, PKT_SEG
	mov es, ax
.find_y:
	call rx_byte_timed
	jc .to
	cmp al, 'Y'
	jne .find_y
	call rx_byte_timed
	jc .to
	cmp al, 'T'
	jne .find_y

	call rx_byte_timed
	jc .to
	mov [rx_type], al
	mov bl, al
	call rx_byte_timed
	jc .to
	mov byte [rx_len], al
	xor bl, al
	call rx_byte_timed
	jc .to
	mov byte [rx_len+1], al
	xor bl, al

	mov cx, [rx_len]
	cmp cx, 64500
	ja .bad
	xor di, di
	jcxz .chk
.pay:
	mov dx, COM1_LSR
	in al, dx
	test al, 1
	jz .pay_slow
	mov dx, COM1_DATA
	in al, dx
	jmp .pay_store
.pay_slow:
	call rx_byte_timed
	jc .to
.pay_store:
	mov [es:di], al
	inc di
	xor bl, al
	loop .pay
.chk:
	call rx_byte_timed
	jc .to
	cmp al, bl
	jne .bad
	pop es
	clc
	ret
.bad:
.to:
	pop es
	stc
	ret

rx_byte_timed:
	push dx
	mov dx, COM1_LSR
	in al, dx
	test al, 1
	jnz .fast

	push bx
	push cx
	push ds
	xor bx, bx
	mov ds, bx
	mov bx, [046Ch]
.wait:
	mov dx, COM1_LSR
	in al, dx
	test al, 1
	jnz .slow
	mov cx, [046Ch]
	sub cx, bx
	cmp cx, [cs:rx_timeout]
	jb .wait
	pop ds
	pop cx
	pop bx
	pop dx
	stc
	ret
.slow:
	pop ds
	pop cx
	pop bx
.fast:
	mov dx, COM1_DATA
	in al, dx
	pop dx
	clc
	ret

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
set_ui_palette:
	mov al, COL_BAR
	mov bh, 7
	mov bl, 9
	mov ch, 14
	call set_dac
	mov al, COL_ACCENT
	mov bh, 12
	mov bl, 20
	mov ch, 42
	call set_dac
	mov al, COL_RED
	mov bh, 54
	mov bl, 8
	mov ch, 8
	call set_dac
	mov al, COL_GREEN
	mov bh, 12
	mov bl, 54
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
	cmp bl, 235		; DELTA_SKIP unchanged pixels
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

cur_x		dw 160
cur_y		dw 100
got_frame	db 0

rx_timeout	dw 180
rx_type		db 0
rx_len		dw 0

rect_col	db 0
rect_w		dw 0
rect_h		dw 0

inp_pkt		db 0, 0, 0, 0, 0
input_len	dw 0
input_buf	times 40 db 0

default_url	db 'https://www.google.com', 0
url_buf		db 'https://www.google.com', 0
		times 20 db 0

lbl_brand	db 'CHROME', 0
lbl_go		db 'URL:', 0
lbl_type	db 'Type:', 0
ui_footer	db '[G]URL [T]Typ [ENT]Clk [W/S]Scr [B]Bk Q', 0
msg_loading	db 'Loading page via host Google Chrome...', 0
msg_offline	db 'Chrome Bridge Offline on COM1!', 0
msg_err		db 'Chrome bridge returned an error!', 0
msg_offline_hint db 'Start via start_ytube.bat / start_chrome.bat', 0
