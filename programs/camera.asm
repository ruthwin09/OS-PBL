; ==================================================================
; RUTHWIN OS - FULL COLOR WEBCAM VIEWER (CAMERA.BIN)
; 16-bit Real Mode 80x46 Color Pixel Video Streamer via COM1 (0x3F8)
; Receives 1840 cells (char + color attribute) per frame from Host
; Supports full 16 VGA colors for live real-time video playback!
; Press [ESC] or [Q] to exit back to RUTHWIN OS command line.
; ==================================================================

	BITS 16
	ORG 32768

%include "mikedev.inc"

; ------------------------------------------------------------------
; Constants
VIDEO_SEG	equ 0B800h
COM1_DATA	equ 03F8h
COM1_LSR	equ 03FDh	; Line Status Register (Bit 0 = Data Ready)
FRAME_COLS	equ 80
FRAME_ROWS	equ 23
FRAME_CELLS	equ FRAME_COLS * FRAME_ROWS	; 1840 character cells

; ------------------------------------------------------------------
; Program Entry Point
start:
	call os_hide_cursor
	call os_clear_screen

	; Configure COM1 via BIOS
	mov ax, 0		; 9600 baud
	call os_serial_port_enable

	; Enable DTR + RTS on 16550 Modem Control Register (0x3FC)
	mov dx, 03FCh
	mov al, 03h		; DTR (bit 0) | RTS (bit 1)
	out dx, al

	; Enable FIFO on 16550 FIFO Control Register (0x3FA)
	mov dx, 03FAh
	mov al, 0C7h		; Enable FIFO, clear RX/TX FIFO, 14-byte trigger
	out dx, al

	; Draw HUD Header (Row 0), Waiting Message, and Footer (Row 24)
	call draw_ui_frame

; ------------------------------------------------------------------
; Main Reception & Rendering Loop
main_loop:
	; Check for keyboard input (ESC/Q to quit)
	call os_check_for_key
	cmp al, 27
	je exit_camera
	cmp al, 'q'
	je exit_camera
	cmp al, 'Q'
	je exit_camera

; ------------------------------------------------------------------
; Wait for 2-byte Frame Sync: 0xAA followed by 0x55
.wait_sync:
	call read_serial_byte
	jc exit_camera
	cmp al, 0AAh
	jne main_loop

	call read_serial_byte
	jc exit_camera
	cmp al, 055h
	jne main_loop

	; Sync verified! Now read exactly FRAME_CELLS (1840) cells into screen memory
	push es
	mov ax, VIDEO_SEG
	mov es, ax

	; Row 1 starts at byte offset 160 (80 cols * 2 bytes)
	mov di, 160
	mov cx, FRAME_CELLS

.read_cell_loop:
	; 1. Read Character byte
	call read_serial_byte
	jc .esc_in_frame
	mov ah, al			; Save character in AH temporarily

	; 2. Read Attribute byte (VGA Color)
	call read_serial_byte
	jc .esc_in_frame
	; AL = attribute, AH = character
	xchg al, ah			; AL = character, AH = attribute!
	stosw				; Write AX (char + attribute) to ES:DI & advance DI!

	dec cx
	jnz .read_cell_loop

	pop es
	jmp main_loop

.esc_in_frame:
	pop es
	jmp exit_camera

; ------------------------------------------------------------------
; Read one byte from COM1 with non-blocking key check
; Returns: AL = byte, Carry Clear on success; Carry Set if ESC/Q pressed
read_serial_byte:
	mov dx, COM1_LSR

.poll_lsr:
	in al, dx
	test al, 1			; Check Bit 0 (DR: Data Ready)
	jnz .data_ready

	; While waiting, check if user pressed ESC or Q
	call os_check_for_key
	cmp al, 27
	je .abort
	cmp al, 'q'
	je .abort
	cmp al, 'Q'
	je .abort

	jmp .poll_lsr

.data_ready:
	mov dx, COM1_DATA
	in al, dx			; Read data byte from UART
	clc
	ret

.abort:
	stc
	ret

; ------------------------------------------------------------------
; Draw UI Header (Row 0) and Footer (Row 24)
draw_ui_frame:
	push es
	mov ax, VIDEO_SEG
	mov es, ax

	; Top Header (Row 0): Dark Blue Bar (0x1F)
	mov di, 0
	mov cx, 80
	mov ah, 1Fh
	mov al, ' '
	rep stosw

	mov si, header_text
	mov di, 2 * 2
	mov ah, 1Fh
.hdr_loop:
	lodsb
	cmp al, 0
	je .hdr_done
	stosw
	jmp .hdr_loop
.hdr_done:

	; Waiting text at row 10, 12, 14
	mov si, wait_line1
	mov di, (10 * 80 + 16) * 2
	mov ah, 0Eh		; Amber
.w1_loop:
	lodsb
	cmp al, 0
	je .w1_done
	stosw
	jmp .w1_loop
.w1_done:

	mov si, wait_line2
	mov di, (12 * 80 + 14) * 2
	mov ah, 07h		; Gray
.w2_loop:
	lodsb
	cmp al, 0
	je .w2_done
	stosw
	jmp .w2_loop
.w2_done:

	mov si, wait_line3
	mov di, (14 * 80 + 17) * 2
	mov ah, 0Ah		; Green
.w3_loop:
	lodsb
	cmp al, 0
	je .w3_done
	stosw
	jmp .w3_loop
.w3_done:

	; Bottom Footer (Row 24): Dark Blue Bar (0x1F)
	mov di, 24 * 80 * 2
	mov cx, 80
	mov ah, 1Fh
	mov al, ' '
	rep stosw

	mov si, footer_text
	mov di, (24 * 80 + 2) * 2
	mov ah, 1Fh
.ftr_loop:
	lodsb
	cmp al, 0
	je .ftr_done
	stosw
	jmp .ftr_loop
.ftr_done:

	pop es
	ret

; ------------------------------------------------------------------
; Clean exit back to RUTHWIN OS
exit_camera:
	call os_clear_screen
	call os_show_cursor
	ret

; ------------------------------------------------------------------
; Data and Strings
header_text	db 'RUTHWIN OS - RGB COLOR WEBCAM (COM1) | RED, GREEN & BLUE Color Modes', 0
footer_text	db '[C]=RGB Tri-Color | [R]=Red | [G]=Green | [B]=Blue | [ESC]=Exit to Shell', 0

wait_line1	db '>>> WAITING FOR FULL-COLOR WEBCAM STREAM OVER COM1 <<<', 0
wait_line2	db 'Run start_camera.bat (or python webcam_streamer.py) on Windows', 0
wait_line3	db 'Full-color video frames will appear automatically...', 0
