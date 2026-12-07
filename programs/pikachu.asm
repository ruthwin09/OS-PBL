; ==================================================================
; RUTHWIN OS - EXACT DIGITIZED PIKACHU AUDIO PLAYER (PIKACHU.BIN)
; Plays the 11,025 Hz 8-bit unsigned mono PCM recording of Pikachu
; extracted directly from the user's audio file.
; Primary Output: Sound Blaster 16 (8-bit DMA on port 0x220 / DMA Ch 1)
; Fallback Output: PIT Channel 2 PWM PC Speaker if SB16 is absent
; ==================================================================

	BITS 16
	ORG 32768

%include "mikedev.inc"

SB_BASE		equ 0220h
SB_RESET	equ SB_BASE + 06h
SB_READ		equ SB_BASE + 0Ah
SB_WRITE	equ SB_BASE + 0Ch
SB_STATUS	equ SB_BASE + 0Ch
SB_DATA_AVAIL	equ SB_BASE + 0Eh

start:
	; Print cute Pikachu ASCII art + message
	mov si, pikachu_banner
	call os_print_string

	; Try detecting Sound Blaster 16 DSP
	call sb16_reset
	jc .fallback_pcspk

	; --- Sound Blaster 16 Exact 8-bit DMA Playback ---
	call sb16_play_dma
	jmp .done

.fallback_pcspk:
	; Fallback: Real-time PIT Channel 2 PWM digitized voice playback
	call pcspk_play_pwm

.done:
	ret

; ------------------------------------------------------------------
; sb16_reset -- Reset SB16 DSP and check for 0xAA ready byte
; OUT: Carry Clear if SB16 detected, Carry Set if not present
; ------------------------------------------------------------------
sb16_reset:
	mov dx, SB_RESET
	mov al, 1
	out dx, al

	; Short delay (~10 microseconds)
	mov cx, 64
.rst_delay:
	in al, 080h
	loop .rst_delay

	mov dx, SB_RESET
	xor al, al
	out dx, al

	; Poll SB_DATA_AVAIL (bit 7 = 1) with timeout
	mov cx, 4096
.poll_avail:
	mov dx, SB_DATA_AVAIL
	in al, dx
	test al, 80h
	jnz .read_id
	loop .poll_avail
	stc
	ret

.read_id:
	mov dx, SB_READ
	in al, dx
	cmp al, 0AAh
	jne .not_found
	clc
	ret

.not_found:
	stc
	ret

; ------------------------------------------------------------------
; sb16_dsp_write -- Wait until DSP write buffer is ready and send AL
; ------------------------------------------------------------------
sb16_dsp_write:
	push ax
	mov dx, SB_STATUS
.wait_busy:
	in al, dx
	test al, 80h
	jnz .wait_busy
	pop ax
	mov dx, SB_WRITE
	out dx, al
	ret

; ------------------------------------------------------------------
; sb16_play_dma -- Program 8237 DMA Ch 1 + SB16 8-bit single-cycle DMA
; ------------------------------------------------------------------
sb16_play_dma:
	; 1. Turn SB16 DSP Speaker ON (0xD1)
	mov al, 0D1h
	call sb16_dsp_write

	; 2. Set SB16 Output Sample Rate = 11025 Hz (0x41, high=0x2B, low=0x11)
	mov al, 041h
	call sb16_dsp_write
	mov al, 02Bh
	call sb16_dsp_write
	mov al, 011h
	call sb16_dsp_write

	; 3. Compute 20-bit physical address of pcm_data: (CS << 4) + pcm_data
	mov ax, cs
	mov dx, ax
	shr dx, 12			; DL = upper 4 bits (DMA page)
	shl ax, 4
	add ax, pcm_data
	adc dl, 0			; DL = DMA page, AX = 16-bit offset

	push ax
	push dx

	; 4. Program 8237 DMA Channel 1
	mov al, 05h			; Mask DMA channel 1 (bit 2 | ch 1)
	out 0Ah, al

	xor al, al
	out 0Ch, al			; Clear byte-pointer flip-flop

	mov al, 049h			; Single mode, increment, RAM->device read, ch 1
	out 0Bh, al

	pop dx
	mov al, dl
	out 83h, al			; DMA Ch 1 Page Register

	pop ax
	out 02h, al			; DMA Ch 1 Base Addr Low
	mov al, ah
	out 02h, al			; DMA Ch 1 Base Addr High

	mov ax, PCM_LEN - 1
	out 03h, al			; DMA Ch 1 Word Count Low
	mov al, ah
	out 03h, al			; DMA Ch 1 Word Count High

	mov al, 01h			; Unmask DMA channel 1
	out 0Ah, al

	; 5. Issue SB16 8-bit Single-Cycle DMA Playback (0x14, len_lo, len_hi)
	mov al, 014h
	call sb16_dsp_write
	mov ax, PCM_LEN - 1
	call sb16_dsp_write		; low byte
	mov al, ah
	call sb16_dsp_write		; high byte

	; 6. Wait for DMA completion (~2.12s) or ESC/Q to abort early
	mov cx, 125			; 125 * 20ms = 2.50s safety timeout
.wait_dma:
	push cx
	; Check if key pressed to abort early
	call os_check_for_key
	cmp al, 27
	je .abort_dma
	cmp al, 'q'
	je .abort_dma
	cmp al, 'Q'
	je .abort_dma

	; Check SB16 Mixer IRQ status (reg 0x82 bit 0 = 8-bit DMA IRQ)
	mov dx, SB_BASE + 04h
	mov al, 82h
	out dx, al
	inc dx
	in al, dx
	test al, 01h
	jnz .dma_finished

	; Also check DMA Ch 1 remaining count == 0xFFFF
	xor al, al
	out 0Ch, al
	in al, 03h
	mov bl, al
	in al, 03h
	mov bh, al
	cmp bx, 0FFFFh
	je .dma_finished

	; Wait 20 ms (20,000 us = 0x4E20)
	xor cx, cx
	mov dx, 4E20h
	mov ah, 86h
	int 15h

	pop cx
	loop .wait_dma
	jmp .cleanup_sb16

.abort_dma:
	pop cx
	mov al, 0D0h			; Halt 8-bit DMA
	call sb16_dsp_write
	jmp .cleanup_sb16

.dma_finished:
	pop cx
	; Wait brief 40ms tail so final audio buffer drains cleanly
	xor cx, cx
	mov dx, 9C40h
	mov ah, 86h
	int 15h

.cleanup_sb16:
	; Acknowledge SB16 8-bit IRQ if pending
	mov dx, SB_DATA_AVAIL
	in al, dx
	; Turn SB16 speaker OFF (0xD3)
	mov al, 0D3h
	call sb16_dsp_write
	ret

; ------------------------------------------------------------------
; pcspk_play_pwm -- Fallback: PIT Channel 2 PWM digitized playback
; Plays 8-bit PCM mapped to 6-bit PIT Mode 0 duty cycle at ~11,025 Hz
; ------------------------------------------------------------------
pcspk_play_pwm:
	cli
	; Configure PIT Ch 2 to Mode 0 (Interrupt on Terminal Count), LSB only
	mov al, 090h
	out 43h, al

	; Enable PC Speaker + PIT Ch 2 gate
	in al, 61h
	or al, 03h
	out 61h, al

	mov si, pcm_data
	mov cx, PCM_LEN

.pwm_loop:
	lodsb
	shr al, 2			; Scale 0..255 -> 0..63
	inc al				; Ensure >= 1
	out 42h, al			; Trigger pulse width on PIT Ch 2

	; Delay ~90 microseconds for ~11,025 Hz sample rate (port 0x80 I/O ~1us each)
	push cx
	mov cx, 90
.delay_us:
	in al, 80h
	loop .delay_us
	pop cx

	dec cx
	jnz .pwm_loop

	; Turn off PC speaker
	in al, 61h
	and al, 0FCh
	out 61h, al
	sti
	ret

; ------------------------------------------------------------------
; Data & Embedded Exact PCM Recording
; ------------------------------------------------------------------
pikachu_banner:
	db 13, 10
	db '   (\__/)', 13, 10
	db '   (o^.^)', 13, 10
	db '  z(_(")(")  Pika... Pika... Pikachu!', 13, 10, 13, 10, 0

pcm_data:
	incbin "pikachu.pcm"
pcm_end:

PCM_LEN equ (pcm_end - pcm_data)
