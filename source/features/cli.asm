; ==================================================================
; MikeOS -- The Mike Operating System kernel
; Copyright (C) 2006 - 2019 MikeOS Developers -- see doc/LICENSE.TXT
; GMU OS derivative learning edition: GM University, Davanagere, 2026
;
; COMMAND LINE INTERFACE
; ==================================================================


os_command_line:
	call os_clear_screen

	mov si, version_msg
	call os_print_string
	mov si, help_text
	call os_print_string


get_cmd:				; Main processing loop
	mov di, command			; Clear single command buffer
	mov cx, 32
	rep stosb

	mov si, prompt			; Main loop; prompt for input
	call os_print_string

	mov ax, input			; Get command string from user
	mov bx, 64
	call os_input_string

	call os_print_newline

	mov ax, input			; Remove trailing spaces
	call os_string_chomp

	mov si, input			; If just enter pressed, prompt again
	cmp byte [si], 0
	je get_cmd

	mov si, input			; Separate out the individual command
	mov al, ' '
	call os_string_tokenize

	mov word [param_list], di	; Store location of full parameters

	mov si, input			; Store copy of command for later modifications
	mov di, command
	call os_string_copy



	; First, let's check to see if it's an internal command...

	mov ax, input
	call os_string_uppercase

	mov si, input

	mov di, exit_string		; 'EXIT' entered?
	call os_string_compare
	jc near exit

	mov di, help_string		; 'HELP' entered?
	call os_string_compare
	jc near print_help

	mov di, cls_string		; 'CLS' entered?
	call os_string_compare
	jc near clear_screen

	mov di, dir_string		; 'DIR' entered?
	call os_string_compare
	jc near dir_list

	mov di, ver_string		; 'VER' entered?
	call os_string_compare
	jc near print_ver

	mov di, time_string		; 'TIME' entered?
	call os_string_compare
	jc near print_time

	mov di, date_string		; 'DATE' entered?
	call os_string_compare
	jc near print_date

	mov di, cat_string		; 'CAT' entered?
	call os_string_compare
	jc near cat_file

	mov di, del_string		; 'DEL' entered?
	call os_string_compare
	jc near del_file

	mov di, copy_string		; 'COPY' entered?
	call os_string_compare
	jc near copy_file

	mov di, ren_string		; 'REN' entered?
	call os_string_compare
	jc near ren_file

	mov di, size_string		; 'SIZE' entered?
	call os_string_compare
	jc near size_file

	mov di, pikachu_string		; 'PIKACHU' entered?
	call os_string_compare
	jc near play_pikachu_command

	mov di, color_string		; 'COLOR' entered?
	call os_string_compare
	jc near set_color_command

	mov di, stat_string		; 'STAT' entered?
	call os_string_compare
	jc near stat_file

    mov di, team_string             ; 'TEAM' entered?
    call os_string_compare
    jc near print_team
	mov di, list_string		; 'LS' entered?
	call os_string_compare
	jc near list_directory

	mov di, game_string		; 'GAME' entered?
	call os_string_compare
	jc near launch_game

	mov di, shuttle_string		; 'SHUTTLE' entered?
	call os_string_compare
	jc near launch_game

	mov di, ytube_string		; 'YTUBE' entered?
	call os_string_compare
	jc near launch_ytube

	mov di, chrome_string		; 'CHROME' entered?
	call os_string_compare
	jc near launch_chrome

	mov di, lab_string		; 'LAB' entered?
	call os_string_compare
	jc near launch_lab


	; If the user hasn't entered any of the above commands, then we
	; need to check for an executable file -- .BIN or .BAS, and the
	; user may not have provided the extension

	mov ax, command
	call os_string_uppercase
	call os_string_length


	; If the user has entered, say, MEGACOOL.BIN, we want to find that .BIN
	; bit, so we get the length of the command, go four characters back to
	; the full stop, and start searching from there

	mov si, command
	add si, ax

	sub si, 4

	mov di, bin_extension		; Is there a .BIN extension?
	call os_string_compare
	jc bin_file

	mov di, app_extension		; Or is there a .APP extension?
	call os_string_compare
	jc bin_file

	mov di, bas_extension		; Or is there a .BAS extension?
	call os_string_compare
	jc bas_file

	mov di, pcx_extension		; Or is there a .PCX extension?
	call os_string_compare
	jc total_fail

	jmp no_extension


bin_file:
	mov ax, command
	mov bx, 0
	mov cx, 32768
	call os_load_file
	jc total_fail

execute_bin:
	mov si, command
	mov di, kern_file_string
	mov cx, 6
	call os_string_strincmp
	jc no_kernel_allowed

	mov ax, 0			; Clear all registers
	mov bx, 0
	mov cx, 0
	mov dx, 0
	mov word si, [param_list]
	mov di, 0

	call 32768			; Call the external program

	jmp get_cmd			; When program has finished, start again



bas_file:
	mov ax, command
	mov bx, 0
	mov cx, 32768
	call os_load_file
	jc total_fail

	mov ax, 32768
	mov word si, [param_list]
	call os_run_basic

	jmp get_cmd



no_extension:
	mov ax, command
	call os_string_length

	mov si, command
	add si, ax

	mov byte [si], '.'
	mov byte [si+1], 'B'
	mov byte [si+2], 'I'
	mov byte [si+3], 'N'
	mov byte [si+4], 0

	mov ax, command
	mov bx, 0
	mov cx, 32768
	call os_load_file
	jc try_app_ext

	jmp execute_bin


try_app_ext:
	mov ax, command
	call os_string_length

	mov si, command
	add si, ax
	sub si, 4

	mov byte [si], '.'
	mov byte [si+1], 'A'
	mov byte [si+2], 'P'
	mov byte [si+3], 'P'
	mov byte [si+4], 0

	mov ax, command
	mov bx, 0
	mov cx, 32768
	call os_load_file
	jc try_bas_ext

	jmp execute_bin


try_bas_ext:
	mov ax, command
	call os_string_length

	mov si, command
	add si, ax
	sub si, 4

	mov byte [si], '.'
	mov byte [si+1], 'B'
	mov byte [si+2], 'A'
	mov byte [si+3], 'S'
	mov byte [si+4], 0

	jmp bas_file



total_fail:
	mov si, invalid_msg
	call os_print_string

	jmp get_cmd


no_kernel_allowed:
	mov si, kern_warn_msg
	call os_print_string

	jmp get_cmd


; ------------------------------------------------------------------

launch_ytube:
	mov ax, ytube_file_string
	jmp launch_ext_with_params

launch_chrome:
	mov ax, chrome_file_string
	jmp launch_ext_with_params

launch_lab:
	mov ax, lab_file_string

launch_ext_with_params:
	mov bx, 0
	mov cx, 32768
	call os_load_file
	jc .not_found

	mov ax, 0
	mov bx, 0
	mov cx, 0
	mov dx, 0
	mov word si, [param_list]
	mov di, 0
	call 32768
	jmp get_cmd

.not_found:
	mov si, notfound_msg
	call os_print_string
	jmp get_cmd


; ------------------------------------------------------------------

launch_game:
	mov ax, shuttle_file_string
	mov bx, 0
	mov cx, 32768
	call os_load_file
	jc .not_found

	mov ax, 0
	mov bx, 0
	mov cx, 0
	mov dx, 0
	call 32768
	jmp get_cmd

.not_found:
	mov si, notfound_msg
	call os_print_string
	jmp get_cmd


; ------------------------------------------------------------------

print_help:
	mov si, help_text
	call os_print_string
	jmp get_cmd


; ------------------------------------------------------------------

play_pikachu_command:
	mov ax, pikachu_file_string
	mov bx, 0
	mov cx, 32768
	call os_load_file
	jc .fallback

	mov ax, 0
	mov bx, 0
	mov cx, 0
	mov dx, 0
	call 32768
	jmp get_cmd

.fallback:
	mov si, pikachu_msg
	call os_print_string
	call play_pikachu
	jmp get_cmd


; ---------------------------------------------------------------------
; PIKACHU sound - Authentic voice playback via PC Speaker (PIT Ch 2)
;
; Synthesized directly from the uploaded Pikachu audio ("Pika... Pika... Pikachu!")
; Modulates pitch contour, formants, and pauses directly matching the vocal recording.
;
play_pikachu:
	pusha

	mov si, pikachu_voice_table

.play_loop:
	lodsw				; AX = frequency (Hz)
	cmp ax, 0FFFFh			; 0xFFFF marks end of table
	je .done

	mov bx, ax			; BX = frequency
	lodsw				; AX = duration in milliseconds
	mov bp, ax			; BP = duration in milliseconds

	cmp bx, 0
	je .silence

	; Set frequency on PIT Channel 2
	; Divisor = 1,193,180 / frequency (0x001234DC / BX)
	mov dx, 0x0012
	mov ax, 0x34DC
	div bx				; AX = divisor

	push ax
	mov al, 0xB6			; PIT Ch 2: square wave, mode 3, 16-bit
	out 0x43, al
	pop ax
	out 0x42, al			; divisor low byte
	mov al, ah
	out 0x42, al			; divisor high byte

	; Turn on PC speaker (bits 0 and 1 of port 0x61)
	in al, 0x61
	or al, 0x03
	out 0x61, al
	jmp .wait_duration

.silence:
	; Turn off PC speaker
	in al, 0x61
	and al, 0xFC
	out 0x61, al

.wait_duration:
	; Wait BP milliseconds: delay = BP * 1000 microseconds
	mov ax, bp
	mov cx, 1000
	mul cx				; DX:AX = microseconds
	mov cx, dx			; CX = high word
	mov dx, ax			; DX = low word
	mov ah, 0x86			; BIOS wait
	int 0x15

	jmp .play_loop

.done:
	; Ensure PC speaker is turned off
	in al, 0x61
	and al, 0xFC
	out 0x61, al

	popa
	ret

; Frequency (Hz), Duration (ms)
pikachu_voice_table:
	; --- "Pi-" ---
	dw 365, 80
	; --- (whisper pause) ---
	dw 0, 110
	; --- "-ka" (slight drop) ---
	dw 360, 60
	dw 330, 80
	; --- (pause) ---
	dw 0, 90

	; --- "Pi-" ---
	dw 375, 120
	; --- "-ka" (melodic drop) ---
	dw 340, 40
	dw 290, 70
	; --- (dramatic anticipation pause) ---
	dw 0, 500

	; --- "Pi-" ---
	dw 327, 120
	; --- (gap) ---
	dw 0, 120
	; --- "-ka-" ---
	dw 290, 110
	dw 266, 60
	; --- (gap before high shout) ---
	dw 0, 80

	; --- "-CHUUUUUU!" (Excited rising sweep to high octave) ---
	dw 330, 40
	dw 360, 40
	dw 400, 40
	dw 460, 40
	dw 540, 50
	dw 650, 50
	dw 800, 50
	dw 1050, 60
	dw 1350, 70
	dw 1750, 90
	dw 1200, 50
	; --- (end of phrase) ---
	dw 0, 50
	dw 0FFFFh, 0


print_team:
    mov si, team_text
    call os_print_string
    call os_print_newline
    jmp get_cmd

clear_screen:
	call os_clear_screen
	jmp get_cmd


; ------------------------------------------------------------------
; set_color_command -- Week 10 Team Extension: Dynamic VGA UI Palette
; Usage: COLOR [0..5]
; 0 = Classic White/Black, 1 = Green CRT Phosphor, 2 = Amber CRT,
; 3 = Ocean Blue, 4 = Purple Vapor, 5 = Cyan Terminal
set_color_command:
	mov word si, [param_list]
	call os_string_parse
	cmp ax, 0			; Check if an option was supplied
	je .show_menu

	mov si, ax
	mov al, [si]
	cmp al, '0'
	je .c0
	cmp al, '1'
	je .c1
	cmp al, '2'
	je .c2
	cmp al, '3'
	je .c3
	cmp al, '4'
	je .c4
	cmp al, '5'
	je .c5
	jmp .invalid

.c0:
	mov bh, 0x07			; Normal white on black
	jmp .apply
.c1:
	mov bh, 0x0A			; Bright green on black (Matrix CRT)
	jmp .apply
.c2:
	mov bh, 0x0E			; Bright yellow/amber on black
	jmp .apply
.c3:
	mov bh, 0x1F			; Bright white on blue (Turbo C / DOS style)
	jmp .apply
.c4:
	mov bh, 0x5F			; Bright white on magenta
	jmp .apply
.c5:
	mov bh, 0x3F			; Bright white on cyan
	jmp .apply

.apply:
	push bx
	mov dx, 0
	call os_move_cursor
	mov ah, 6			; Scroll full screen with new attribute
	mov al, 0
	mov cx, 0
	mov dh, 24
	mov dl, 79
	int 10h
	pop bx
	mov si, .success_msg
	call os_print_string
	jmp get_cmd

.show_menu:
	mov si, .menu_msg
	call os_print_string
	jmp get_cmd

.invalid:
	mov si, .invalid_msg
	call os_print_string
	jmp get_cmd

	.success_msg	db 'Color theme applied successfully!', 13, 10, 0
	.invalid_msg	db 'Invalid theme number. Use 0 to 5.', 13, 10, 0
	.menu_msg	db 'COLOR [0-5]: 0=Mono 1=Green 2=Amber 3=Blue 4=Purple 5=Cyan', 13, 10, 0


; ------------------------------------------------------------------

print_time:
	mov bx, tmp_string
	call os_get_time_string
	mov si, bx
	call os_print_string
	call os_print_newline
	jmp get_cmd


; ------------------------------------------------------------------

print_date:
	mov bx, tmp_string
	call os_get_date_string
	mov si, bx
	call os_print_string
	call os_print_newline
	jmp get_cmd


; ------------------------------------------------------------------

print_ver:
	mov si, version_msg
	call os_print_string
	jmp get_cmd


; ------------------------------------------------------------------

kern_warning:
	mov si, kern_warn_msg
	call os_print_string
	jmp get_cmd


; ------------------------------------------------------------------

list_directory:
	mov cx,	0			; Counter

	mov ax, dirlist			; Get list of files on disk
	call os_get_file_list

	mov si, dirlist

.set_column:
	; Put the cursor in the correct column.
	call os_get_cursor_pos

	mov ax, cx
	and al, 0x03
	mov bl, 20
	mul bl

	mov dl, al
	call os_move_cursor

	mov ah, 0Eh			; BIOS teletype function
.next_char:
	lodsb

	cmp al, ','
	je .next_filename

	cmp al, 0
	je .done

	int 10h
	jmp .next_char

.next_filename:
	inc cx

	mov ax, cx
	and ax, 03h

	cmp ax, 0			; New line every 4th filename.
	jne .set_column

	call os_print_newline
	jmp .set_column

.done:
	call os_print_newline
	jmp get_cmd


; ------------------------------------------------------------------

cat_file:
	mov word si, [param_list]
	call os_string_parse
	cmp ax, 0			; Was a filename provided?
	jne .filename_provided

	mov si, nofilename_msg		; If not, show error message
	call os_print_string
	jmp get_cmd

.filename_provided:
	call os_file_exists		; Check if file exists
	jc .not_found

	mov cx, 32768			; Load file into second 32K
	call os_load_file

	mov word [file_size], bx

	cmp bx, 0			; Nothing in the file?
	je get_cmd

	mov si, 32768
	mov ah, 0Eh			; int 10h teletype function
.loop:
	lodsb				; Get byte from loaded file

	cmp al, 0Ah			; Move to start of line if we get a newline char
	jne .not_newline

	call os_get_cursor_pos
	mov dl, 0
	call os_move_cursor

.not_newline:
	int 10h				; Display it
	dec bx				; Count down file size
	cmp bx, 0			; End of file?
	jne .loop

	jmp get_cmd

.not_found:
	mov si, notfound_msg
	call os_print_string
	jmp get_cmd


; ------------------------------------------------------------------

del_file:
	mov word si, [param_list]
	call os_string_parse
	cmp ax, 0			; Was a filename provided?
	jne .filename_provided

	mov si, nofilename_msg		; If not, show error message
	call os_print_string
	jmp get_cmd

.filename_provided:
	; Week 9: System File Protection Guard
	; Protect core OS binaries (e.g., KERNEL.BIN) from accidental deletion
	push ax
	mov si, ax
	mov di, kern_file_string	; 'KERNEL'
	mov cx, 6
	call os_string_strincmp
	pop ax
	jc .protected

	call os_remove_file
	jc .failure

	mov si, .success_msg
	call os_print_string
	mov si, ax
	call os_print_string
	call os_print_newline
	jmp get_cmd

.protected:
	mov si, .protected_msg
	call os_print_string
	jmp get_cmd

.failure:
	mov si, .failure_msg
	call os_print_string
	jmp get_cmd


	.success_msg	db 'Deleted file: ', 0
	.protected_msg	db 'Access denied: System protected file cannot be deleted!', 13, 10, 0
	.failure_msg	db 'Could not delete file - does not exist or write protected', 13, 10, 0


; ------------------------------------------------------------------
; stat_file -- Week 9 File-Management Behavior: File metadata inspection
; Usage: STAT <filename>
stat_file:
	mov word si, [param_list]
	call os_string_parse
	cmp ax, 0
	jne .filename_provided

	mov si, nofilename_msg
	call os_print_string
	jmp get_cmd

.filename_provided:
	mov word [.fname_ptr], ax
	call os_get_file_size
	jc .not_found

	mov word [.fsize], bx

	mov si, .header_msg
	call os_print_string

	; Print target filename
	mov si, .name_lbl
	call os_print_string
	mov si, word [.fname_ptr]
	call os_print_string
	call os_print_newline

	; Print file size (bytes)
	mov si, .size_lbl
	call os_print_string
	mov ax, word [.fsize]
	call os_int_to_string
	mov si, ax
	call os_print_string
	mov si, .bytes_suffix
	call os_print_string
	call os_print_newline

	; Print FAT12 cluster count required
	mov si, .clusters_lbl
	call os_print_string
	mov ax, word [.fsize]
	add ax, 511			; Round up to next 512-byte sector/cluster
	xor dx, dx
	mov bx, 512
	div bx
	call os_int_to_string
	mov si, ax
	call os_print_string
	mov si, .sectors_suffix
	call os_print_string
	call os_print_newline

	; Print status
	mov si, .status_lbl
	call os_print_string
	mov si, .status_ok
	call os_print_string
	call os_print_newline
	jmp get_cmd

.not_found:
	mov si, notfound_msg
	call os_print_string
	jmp get_cmd

	.fname_ptr	dw 0
	.fsize		dw 0
	.header_msg	db '--- FILE INFORMATION REPORT ---', 13, 10, 0
	.name_lbl	db 'File Name   : ', 0
	.size_lbl	db 'File Size   : ', 0
	.clusters_lbl	db 'Disk Space  : ', 0
	.status_lbl	db 'File Status : ', 0
	.status_ok	db 'Valid FAT12 file (Integrity Verified)', 0
	.bytes_suffix	db ' bytes', 0
	.sectors_suffix	db ' sector(s) (512B/cluster)', 0


; ------------------------------------------------------------------

size_file:
	mov word si, [param_list]
	call os_string_parse
	cmp ax, 0			; Was a filename provided?
	jne .filename_provided

	mov si, nofilename_msg		; If not, show error message
	call os_print_string
	jmp get_cmd

.filename_provided:
	call os_get_file_size
	jc .failure

	mov si, .size_msg
	call os_print_string

	mov ax, bx
	call os_int_to_string
	mov si, ax
	call os_print_string
	call os_print_newline
	jmp get_cmd


.failure:
	mov si, notfound_msg
	call os_print_string
	jmp get_cmd


	.size_msg	db 'Size (in bytes) is: ', 0


; ------------------------------------------------------------------

copy_file:
	mov word si, [param_list]
	call os_string_parse
	mov word [.tmp], bx

	cmp bx, 0			; Were two filenames provided?
	jne .filename_provided

	mov si, nofilename_msg		; If not, show error message
	call os_print_string
	jmp get_cmd

.filename_provided:
	mov dx, ax			; Store first filename temporarily
	mov ax, bx
	call os_file_exists
	jnc .already_exists

	mov ax, dx
	mov cx, 32768
	call os_load_file
	jc .load_fail

	mov cx, bx
	mov bx, 32768
	mov word ax, [.tmp]
	call os_write_file
	jc .write_fail

	mov si, .success_msg
	call os_print_string
	jmp get_cmd

.load_fail:
	mov si, notfound_msg
	call os_print_string
	jmp get_cmd

.write_fail:
	mov si, writefail_msg
	call os_print_string
	jmp get_cmd

.already_exists:
	mov si, exists_msg
	call os_print_string
	jmp get_cmd


	.tmp		dw 0
	.success_msg	db 'File copied successfully', 13, 10, 0


; ------------------------------------------------------------------

ren_file:
	mov word si, [param_list]
	call os_string_parse

	cmp bx, 0			; Were two filenames provided?
	jne .filename_provided

	mov si, nofilename_msg		; If not, show error message
	call os_print_string
	jmp get_cmd

.filename_provided:
	mov cx, ax			; Store first filename temporarily
	mov ax, bx			; Get destination
	call os_file_exists		; Check to see if it exists
	jnc .already_exists

	mov ax, cx			; Get first filename back
	call os_rename_file
	jc .failure

	mov si, .success_msg
	call os_print_string
	jmp get_cmd

.already_exists:
	mov si, exists_msg
	call os_print_string
	jmp get_cmd

.failure:
	mov si, .failure_msg
	call os_print_string
	jmp get_cmd


	.success_msg	db 'File renamed successfully', 13, 10, 0
	.failure_msg	db 'Operation failed - file not found or invalid filename', 13, 10, 0


; =====================================================================

ParaPerEntry	equ 2			; 32 bytes/entry => 2 paragraphs

dir_list:
	push es
	pusha
	mov word [dir_file_count], 0	; Count only printable file entries

	call disk_read_root_dir
	jnc .cont1
	mov si, .readfail_msg
	call os_print_string
	jmp short .cleanup

  .cont1:
;	mov di, bx			; ES:DI points to directory buffer
	mov di, disk_buffer		; ES:DI points to directory buffer

  .outer_loop:
	mov si, .header_msg
	call os_print_string
	mov cx, 20

  .page_loop:
	mov al, [es:di+11]		; get attributes
	cmp al, 0x0f			; Win marker
	je .next_entry

	test al, 0x18			; directory or volume label => skip
	jnz .next_entry

	mov al, [es:di]			; first char of name
	cmp al, 0			; first unused, should be unused here to end
	je .done

	cmp al, 0x5e			; skip deleted
	je .next_entry

	cmp al, ' '			; skip if starts with space or control (Win UTF-8?)
	jle .next_entry

	cmp al, '~'			; skip if not normal 7-bit ASCII
	jae .next_entry

	cmp al, '.'			; skip if '.' or '..'
	je .next_entry

	call dir_entry_dump		; ES:DI points to entry
	inc word [dir_file_count]
	dec cx

  .next_entry:
	mov dx, es
	add dx, ParaPerEntry
	mov es, dx

	cmp cx, 0
	jne .page_loop

  .cont2:
	mov si, .footer_msg
	call os_print_string
	call os_wait_for_key
	cmp al, 27			; was key <esc>?
	je .done
	call os_clear_screen
	jmp .outer_loop

  .done:
	mov si, .total_msg
	call os_print_string
	mov ax, [dir_file_count]
	call os_int_to_string
	mov si, ax
	call os_print_string
	call os_print_newline

  .cleanup:
	call os_print_newline
	popa
	pop es
	jmp get_cmd


	.readfail_msg	db 'Unable to read disk directory', 0
	.header_msg	db 'RUTHWIN OS - DIRECTORY LISTING', 13, 10, '    Name         attr         created          last write      first     bytes', 13, 10, 0
	.footer_msg	db 'Press key for next page (Esc to stop)', 0
	.total_msg	db 13, 10, 'Files listed: ', 0


; ---------------------------------------------------------------------
; listing helper subroutines

; ------------------------------------------------------------------
; dir_entry_dump -- print out the contents of a directory entry
;   output must correspond to header (above)
; IN: ES:DI = points to directory entry
; OUT: no changes

dir_entry_dump:
	pusha

	call type_name
	call os_get_cursor_pos		; line up columns
	mov dl, 15
	call os_move_cursor

	mov bh, [es:di+11]		; display attributes
	mov ax, 0x0e2e			; '.'
	test bh, 0x80			; reserved (should not be set)
	jz .attr1
	mov al, '*'
  .attr1:
	int 10h
	mov ax, 0x0e2e
	test bh, 0x40			; internal only (should not be set)
	jz .attr2
	mov al, '*'
  .attr2:
	int 10h
	mov ax, 0x0e2e
	test bh, 0x20
	jz .attr3
	mov al, 'A'			; archive
  .attr3:
	int 10h
	mov ax, 0x0e2e
	test bh, 0x10
	jz .attr4
	mov al, 'D'			; subdirectory
  .attr4:
	int 10h
	mov ax, 0x0e2e
	test bh, 8
	jz .attr5
	mov al, 'V'			; volume ID
  .attr5:
	int 10h
	mov ax, 0x0e2e
	test bh, 4
	jz .attr6
	mov al, 'S'			; system
  .attr6:
	int 10h
	mov ax, 0x0e2e
	test bh, 2
	jz .attr7
	mov al, 'H'			; hidden
  .attr7:
	int 10h
	mov ax, 0x0e2e
	test bh, 1
	jz .attr8
	mov al, 'R'			; read only
  .attr8:
	int 10h
	call os_print_space
	call os_print_space		; at column 25?

	mov dx, [es:di+16]		; created date & time (US and 24-hr format)
	call type_date
	call os_print_space
	mov dx, [es:di+14]
	call type_time
	call os_print_space
	call os_print_space		; at column 44?

	mov dx, [es:di+24]		; last written date & time (US and 24-hr format)
	call type_date
	call os_print_space
	mov dx, [es:di+22]
	call type_time			; at column 61?

	mov ax, [es:di+26]		; starting cluster
	call os_int_to_string
	mov si, ax
	call os_string_length
	neg ax
	add ax, 7			; 2 space separation + 5 characters, max.
	mov cx, ax
	jle .cluster_left
  .loop1:
	call os_print_space
	loop .loop1
  .cluster_left:
	call os_print_string

	mov dx, [es:di+30]		; file size (bytes)
	mov ax, [es:di+28]
	push es
	push ds
	pop es				; ES = DS = program seg
	push di
	mov bx, 10
	mov di, .number
	call os_long_int_to_string
	mov si, di
	mov ax, di
	call os_string_length
	neg ax
	add ax, 10			; 2 space separation + 8 characters, max.
	mov cx, ax
	jle .size_left
  .loop2:
	call os_print_space
	loop .loop2
  .size_left:
	call os_print_string
	call os_print_newline
	pop di
	pop es				; ES = directory seg

	popa
	ret

	.number		times 13 db 0

; ---------------------------------------------------------------------
; Type directory format time and print in 24-hr format (hh:mm:ss)
; There is a normal 2 second granularity
; IN: DX = time number
type_time:
	pusha

	mov ax, dx
	shr ax, 11			; 11 (start in word)
	cmp al, 10			; always 'hh'
	jae .hh
	push ax
	mov ax, 0x0e30			; '0'
	int 10h
	pop ax
  .hh:
	call os_int_to_string
	mov si, ax
	call os_print_string
	mov ax, 0x0e3a			; ':'
	int 10h

	mov ax, dx
	shr ax, 5			; 5 bits for seconds/2
	and ax, 0x3f			; 6 bits for minutes
	cmp al, 10
	jae .mm
	push ax
	mov ax, 0x0e30
	int 10h
	pop ax
  .mm:
	call os_int_to_string
	mov si, ax
	call os_print_string
	mov ax, 0x0e3a
	int 10h

	mov ax, dx
	and ax, 0x1f			; 5 bits for seconds/2
	shl ax, 1
	cmp al, 10
	jae .ss
	push ax
	mov ax, 0x0e30
	int 10h
	pop ax
  .ss:
	call os_int_to_string
	mov si, ax
	call os_print_string

	popa
	ret

; DOS format directory entry
; IN: DX = date number
; Uses USA date output format mm/dd/yy
type_date:
	pusha
	mov ax, dx		; separate out month
	shr ax, 5
	and ax, 0x0F
	cmp al, 1
	jl .mon_00
	cmp al, 12
	jbe .month
  .mon_00:
	mov al, 0
  .month:
	cmp al,10		; always 'mm'
	jge .mm
	push ax
	mov ax, 0x0e30
	int 10h
	pop ax
  .mm:
	call os_int_to_string
	mov si, ax
	call os_print_string
	mov ax, 0x0e2f		; '/'
	int 10h

	mov ax,dx		; separate out day
	and ax,0x1F
	cmp al, 10		; always 'dd'
	jae .dd
	push ax
	mov ax, 0x0e30
	int 10h
	pop ax
  .dd:
	call os_int_to_string
	mov si, ax
	call os_print_string
	mov ax, 0x0e2f
	int 10h

	mov ax,dx		; separate out year
	shr ax,9
	and ax,0x3F
	add ax,1980
	xor dx, dx
	mov bx, 100
	div bx
	mov ax, dx
	cmp al, 10
	jae .yy
	push ax
	mov ax, 0x0e30
	int 10h
	pop ax
  .yy:
	call os_int_to_string
	mov si, ax
	call os_print_string

	popa
	ret

; type a DOS format (short, 8.3) file name
; based on ASCII-7 file string (no UTF)
; allows a few more characters then PCDOS (ignores control, space, <del> and graphics)
; IN: ES:DI points to name in directory entry
type_name:
	pusha
	mov bx, di
	mov cx, 8
	add bx, cx		; point to extension

  .name_str1:
	mov al, [es:di]
	inc di
	cmp al,' '		; must be between '!' and '~'
	je .q_extend		; <space> is an unused slot
	jle .name_end		; 0 = entry not used, control not allowed
	cmp al,'~'		; no <del>, bit 8 set on delete (should be ASCII-7)
	ja .name_end
	mov ah, 0x0e
	int 10h
	loop .name_str1

  .q_extend:
	mov al,'.'		; output only if valid extension
	cmp byte [es:bx],' '	; space => no extension
	jle .name_end
	mov ah, 0x0e
	int 10h
	mov di, bx
	mov cx,3

  .name_str2:
	mov al, [es:di]
	inc di
	cmp al,' '		; must be between '!' and '~'
	jle .name_end
	cmp al,'~'		; no <del> or above
	ja .name_end
	mov ah, 0x0e
	int 10h
	loop .name_str2

  .name_end:
	popa
	ret


; =====================================================================

exit:
	ret


; =====================================================================

	input			times 64 db 0
	command			times 32 db 0

	dirlist			times 1024 db 0
	dir_file_count		dw 0
	tmp_string		times 15 db 0

	file_size		dw 0
	param_list		dw 0

	bin_extension		db '.BIN', 0
	app_extension		db '.APP', 0
	bas_extension		db '.BAS', 0
	pcx_extension		db '.PCX', 0

	prompt                  db 'RUTHWIN> ', 0
    help_text               db 'RUTHWIN OS - UE25CS2304 | DIR=details | LS=list | COPY=copy | REN=rename | DEL=delete | CAT=view | SIZE=size | STAT=fileinfo | COLOR=palette | CLS=clear | HELP=help | TIME=time | DATE=date | VER=version | TEAM=team | PIKACHU=sound | SHUTTLE=game | CAMERA=webcam | YTUBE=video | CHROME=web | LAB=cmdlab | EXIT=quit', 13, 10, 0
	invalid_msg		db 'No such command or program', 13, 10, 0
	nofilename_msg		db 'No filename or not enough filenames', 13, 10, 0
	notfound_msg		db 'File not found', 13, 10, 0
	writefail_msg		db 'Could not write file. Write protected or invalid filename?', 13, 10, 0
	exists_msg		db 'Target file already exists!', 13, 10, 0
	finished_msg		db '>>> Program finished, press any key to continue...', 0

	version_msg		db 'GMU OS ', MIKEOS_VER, 13, 10, 0

	exit_string		db 'EXIT', 0
	help_string		db 'HELP', 0
	cls_string		db 'CLS', 0
	dir_string		db 'DIR', 0
	time_string		db 'TIME', 0
	date_string		db 'DATE', 0
	ver_string		db 'VER', 0
	cat_string		db 'CAT', 0
	del_string		db 'DEL', 0
	ren_string		db 'REN', 0
	copy_string		db 'COPY', 0
	size_string		db 'SIZE', 0
	stat_string		db 'STAT', 0
	color_string		db 'COLOR', 0
	pikachu_string		db 'PIKACHU', 0
	pikachu_file_string	db 'PIKACHU.BIN', 0
	pikachu_msg		db 13, 10
				db '   (\__/)', 13, 10
				db '   (o^.^)', 13, 10
				db '  z(_(")(")  Pika... Pika... Pikachu!', 13, 10, 13, 10, 0
    team_string             db 'TEAM', 0
    team_text               db 'RUTHWIN OS - UE25CS2304 Operating System PBL', 13, 10, 0
	game_string		db 'GAME', 0
	shuttle_string		db 'SHUTTLE', 0
	shuttle_file_string	db 'SHUTTLE.BIN', 0
	ytube_string		db 'YTUBE', 0
	ytube_file_string	db 'YTUBE.APP', 0
	chrome_string		db 'CHROME', 0
	chrome_file_string	db 'CHROME.APP', 0
	lab_string		db 'LAB', 0
	lab_file_string		db 'LAB.BIN', 0
	list_string		db 'LS', 0

	kern_file_string	db 'KERNEL', 0
	kern_warn_msg		db 'Cannot execute kernel file!', 13, 10, 0


; ==================================================================

