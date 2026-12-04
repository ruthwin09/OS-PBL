; ==================================================================
; RUTHWIN OS - SPACE SHUTTLE DEFENDER (SHUTTLE.BIN)
; 16-bit Real Mode Arcade Space Shooter for GMU OS / MikeOS
; Controls: Left/Right arrows or A/D to steer, SPACEBAR to shoot
; ESC to exit back to RUTHWIN OS command line.
; ==================================================================

	BITS 16
	ORG 32768

%include "mikedev.inc"

; ------------------------------------------------------------------
; Constants
VIDEO_SEG	equ 0B800h
ROW_BYTES	equ 160
SCREEN_W	equ 80
SCREEN_H	equ 25
MAX_MISSILES	equ 4
MAX_ENEMIES	equ 8
MAX_BOMBS	equ 3

; Colors (Attribute byte)
COL_HUD		equ 1Fh		; White on Blue
COL_STAR	equ 08h		; Dark Gray
COL_STAR_BRIGHT	equ 0Fh		; Bright White
COL_SHIP_TOP	equ 0Bh		; Bright Cyan
COL_SHIP_BODY	equ 0Fh		; Bright White
COL_MISSILE	equ 0Eh		; Bright Yellow
COL_BOMB	equ 0Ch		; Bright Red

; ------------------------------------------------------------------
; Program Entry Point
start:
	call os_hide_cursor
	call os_clear_screen

	; Show welcome dialog box
	mov ax, dlg_title
	mov bx, dlg_line1
	mov cx, dlg_line2
	mov dx, 0
	call os_dialog_box

	; Initialize game state
	call init_full_game

; ------------------------------------------------------------------
; Main Game Loop
game_loop:
	; 1. Process player input
	call handle_input
	cmp byte [game_exit_flag], 1
	je exit_game
	cmp byte [game_over_flag], 1
	je show_game_over

	; 2. Game tick updates
	inc word [tick_counter]

	; Move player missiles every 1 tick (fast)
	call update_missiles

	; Move enemy bombs every 2 ticks
	mov ax, word [tick_counter]
	test ax, 1
	jnz .skip_bombs
	call update_bombs
.skip_bombs:

	; Move enemy formation based on wave speed
	mov ax, word [tick_counter]
	xor dx, dx
	mov bx, word [enemy_speed_delay]
	div bx
	cmp dx, 0
	jne .skip_enemies
	call update_enemies
.skip_enemies:

	; Check collisions
	call check_collisions

	; 3. Render frame to VGA text buffer (0xB800:0000)
	call render_frame

	; 4. Frame pacing delay (approx 35-40 ms / 25-30 FPS)
	mov cx, 0
	mov dx, 35000		; 35 milliseconds BIOS wait
	mov ah, 86h
	int 15h

	jmp game_loop

; ------------------------------------------------------------------
; Initialize full game session
init_full_game:
	mov word [score], 0
	mov byte [lives], 3
	mov word [wave], 1
	mov word [enemy_speed_delay], 5
	mov byte [game_exit_flag], 0
	mov byte [game_over_flag], 0
	mov word [tick_counter], 0
	mov word [player_x], 38

	call init_wave
	ret

; ------------------------------------------------------------------
; Initialize a new wave of alien invaders
init_wave:
	; Clear missiles and bombs
	mov cx, MAX_MISSILES
	mov di, missile_active
	xor al, al
	rep stosb

	mov cx, MAX_BOMBS
	mov di, bomb_active
	xor al, al
	rep stosb

	mov word [enemy_dir], 1
	mov word [enemy_step_down], 0

	; Enemy 0
	mov byte [enemy_alive + 0], 1
	mov word [enemy_x + 0], 14
	mov word [enemy_y + 0], 4
	mov byte [enemy_type + 0], 1	; Cruiser

	; Enemy 1
	mov byte [enemy_alive + 1], 1
	mov word [enemy_x + 2], 26
	mov word [enemy_y + 2], 4
	mov byte [enemy_type + 1], 0	; Scout

	; Enemy 2
	mov byte [enemy_alive + 2], 1
	mov word [enemy_x + 4], 38
	mov word [enemy_y + 4], 4
	mov byte [enemy_type + 2], 0	; Scout

	; Enemy 3
	mov byte [enemy_alive + 3], 1
	mov word [enemy_x + 6], 50
	mov word [enemy_y + 6], 4
	mov byte [enemy_type + 3], 1	; Cruiser

	; Enemy 4 (Row 2)
	mov byte [enemy_alive + 4], 1
	mov word [enemy_x + 8], 18
	mov word [enemy_y + 8], 6
	mov byte [enemy_type + 4], 2	; Asteroid

	; Enemy 5
	mov byte [enemy_alive + 5], 1
	mov word [enemy_x + 10], 30
	mov word [enemy_y + 10], 6
	mov byte [enemy_type + 5], 1	; Cruiser

	; Enemy 6
	mov byte [enemy_alive + 6], 1
	mov word [enemy_x + 12], 42
	mov word [enemy_y + 12], 6
	mov byte [enemy_type + 6], 1	; Cruiser

	; Enemy 7
	mov byte [enemy_alive + 7], 1
	mov word [enemy_x + 14], 54
	mov word [enemy_y + 14], 6
	mov byte [enemy_type + 7], 2	; Asteroid
	ret

; ------------------------------------------------------------------
; Keyboard input handling
handle_input:
	call os_check_for_key
	cmp ax, 0
	je .done

	; Check ESC (Quit)
	cmp al, 27
	je .quit

	; Check Left Arrow (AH=75) or 'a'/'A'
	cmp ah, KEY_LEFT
	je .move_left
	cmp al, 'a'
	je .move_left
	cmp al, 'A'
	je .move_left

	; Check Right Arrow (AH=77) or 'd'/'D'
	cmp ah, KEY_RIGHT
	je .move_right
	cmp al, 'd'
	je .move_right
	cmp al, 'D'
	je .move_right

	; Check Spacebar (Fire missile)
	cmp al, ' '
	je .fire_missile

	jmp .done

.move_left:
	cmp word [player_x], 3
	jle .done
	dec word [player_x]
	dec word [player_x]
	jmp .done

.move_right:
	cmp word [player_x], 73
	jge .done
	inc word [player_x]
	inc word [player_x]
	jmp .done

.fire_missile:
	; Find inactive missile slot
	mov cx, MAX_MISSILES
	mov bx, 0
.find_slot:
	cmp byte [bx + missile_active], 0
	je .spawn_missile
	inc bx
	loop .find_slot
	jmp .done

.spawn_missile:
	mov byte [bx + missile_active], 1
	mov ax, word [player_x]
	inc ax				; Fire from center of shuttle
	mov si, bx
	shl si, 1
	mov word [si + missile_x], ax
	mov word [si + missile_y], 20	; Just above shuttle nose

	; High pitch firing laser audio chirp
	mov ax, 2200
	call os_speaker_tone
	mov cx, 0
	mov dx, 1500
	mov ah, 86h
	int 15h
	call os_speaker_off
	jmp .done

.quit:
	mov byte [game_exit_flag], 1

.done:
	ret

; ------------------------------------------------------------------
; Update player missiles
update_missiles:
	mov cx, MAX_MISSILES
	mov bx, 0
.loop:
	cmp byte [bx + missile_active], 1
	jne .next

	mov si, bx
	shl si, 1
	; Move missile up
	dec word [si + missile_y]
	cmp word [si + missile_y], 1
	jg .next

	; Reached top border, deactivate
	mov byte [bx + missile_active], 0

.next:
	inc bx
	loop .loop
	ret

; ------------------------------------------------------------------
; Update enemy formation movement and bomb drops
update_enemies:
	; First check if formation needs to bounce off screen edges
	mov cx, MAX_ENEMIES
	mov bx, 0
	mov dx, 0			; Bounce flag
.check_edges:
	cmp byte [bx + enemy_alive], 1
	jne .next_edge

	mov si, bx
	shl si, 1
	mov ax, word [si + enemy_x]
	cmp word [enemy_dir], 1
	jne .check_left
	; Moving right
	cmp ax, 72
	jge .trigger_bounce
	jmp .next_edge

.check_left:
	cmp ax, 3
	jle .trigger_bounce
	jmp .next_edge

.trigger_bounce:
	mov dx, 1

.next_edge:
	inc bx
	loop .check_edges

	; If hit edge, reverse direction and step down
	cmp dx, 1
	jne .move_normal

	neg word [enemy_dir]
	mov word [enemy_step_down], 1
	jmp .apply_move

.move_normal:
	mov word [enemy_step_down], 0

.apply_move:
	mov cx, MAX_ENEMIES
	mov bx, 0
.move_loop:
	cmp byte [bx + enemy_alive], 1
	jne .next_enemy

	mov si, bx
	shl si, 1
	; Update horizontal position
	mov ax, word [enemy_dir]
	add word [si + enemy_x], ax

	; Update vertical position if stepping down
	cmp word [enemy_step_down], 1
	jne .check_descent
	inc word [si + enemy_y]

.check_descent:
	; If enemy reached player line (row 21), player takes damage!
	cmp word [si + enemy_y], 21
	jl .try_drop_bomb
	call player_hit
	jmp .done_enemies

.try_drop_bomb:
	; Random chance to drop bomb from this enemy
	mov ax, word [tick_counter]
	add ax, bx
	xor dx, dx
	mov di, 29
	div di
	cmp dx, 0
	jne .next_enemy

	; Spawn bomb at this enemy position
	call spawn_bomb

.next_enemy:
	inc bx
	loop .move_loop

.done_enemies:
	ret

; ------------------------------------------------------------------
; Spawn enemy bomb at enemy index BX
spawn_bomb:
	push cx
	mov cx, MAX_BOMBS
	mov di, 0
.find_bomb_slot:
	cmp byte [di + bomb_active], 0
	je .found
	inc di
	loop .find_bomb_slot
	pop cx
	ret

.found:
	mov byte [di + bomb_active], 1
	mov si, bx
	shl si, 1
	mov ax, word [si + enemy_x]
	inc ax
	mov bp, di
	shl bp, 1
	mov word [bp + bomb_x], ax
	mov ax, word [si + enemy_y]
	inc ax
	mov word [bp + bomb_y], ax
	pop cx
	ret

; ------------------------------------------------------------------
; Update enemy bombs falling toward shuttle
update_bombs:
	mov cx, MAX_BOMBS
	mov bx, 0
.loop:
	cmp byte [bx + bomb_active], 1
	jne .next

	mov si, bx
	shl si, 1
	inc word [si + bomb_y]
	cmp word [si + bomb_y], 24
	jl .check_player_hit

	; Fallen off bottom of screen
	mov byte [bx + bomb_active], 0
	jmp .next

.check_player_hit:
	; Check if bomb hit shuttle (row 21 or 22, X within [player_x .. player_x+2])
	mov ax, word [si + bomb_y]
	cmp ax, 21
	jl .next
	cmp ax, 23
	jg .next

	mov ax, word [si + bomb_x]
	mov dx, word [player_x]
	cmp ax, dx
	jl .next
	add dx, 3
	cmp ax, dx
	jg .next

	; Bomb hit player!
	mov byte [bx + bomb_active], 0
	call player_hit

.next:
	inc bx
	loop .loop
	ret

; ------------------------------------------------------------------
; Check missile vs enemy collisions
check_collisions:
	mov cx, MAX_MISSILES
	mov bx, 0
.missile_loop:
	cmp byte [bx + missile_active], 1
	jne .next_missile

	; Check against each living enemy
	push cx
	mov cx, MAX_ENEMIES
	mov di, 0
.enemy_loop:
	cmp byte [di + enemy_alive], 1
	jne .next_enemy_col

	mov si, bx
	shl si, 1
	mov bp, di
	shl bp, 1

	; Compare row: missile_y must be enemy_y
	mov ax, word [si + missile_y]
	cmp ax, word [bp + enemy_y]
	jne .next_enemy_col

	; Compare column: missile_x must be within [enemy_x .. enemy_x+2]
	mov ax, word [si + missile_x]
	mov dx, word [bp + enemy_x]
	cmp ax, dx
	jl .next_enemy_col
	add dx, 3
	cmp ax, dx
	jg .next_enemy_col

	; Collision detected!
	mov byte [bx + missile_active], 0
	mov byte [di + enemy_alive], 0

	; Add points based on enemy type
	mov al, byte [di + enemy_type]
	cmp al, 0
	je .scout_pts
	cmp al, 1
	je .cruiser_pts
	; Asteroid
	add word [score], 30
	jmp .play_explode

.scout_pts:
	add word [score], 50
	jmp .play_explode

.cruiser_pts:
	add word [score], 100

.play_explode:
	; Explosion sound effect
	mov ax, 350
	call os_speaker_tone
	mov cx, 0
	mov dx, 2500
	mov ah, 86h
	int 15h
	call os_speaker_off

	; Check if all enemies in wave destroyed
	call check_wave_clear

	pop cx
	jmp .next_missile

.next_enemy_col:
	inc di
	loop .enemy_loop
	pop cx

.next_missile:
	inc bx
	dec cx
	jnz .missile_loop
	ret

; ------------------------------------------------------------------
; Check if current wave is cleared
check_wave_clear:
	push cx
	mov cx, MAX_ENEMIES
	mov di, 0
.check_any:
	cmp byte [di + enemy_alive], 1
	je .not_cleared
	inc di
	loop .check_any

	; Wave cleared! Bonus + next wave
	add word [score], 250
	inc word [wave]

	; Increase speed
	cmp word [enemy_speed_delay], 2
	jle .skip_accel
	dec word [enemy_speed_delay]
.skip_accel:

	; Fanfare victory sound
	mov ax, 1200
	call os_speaker_tone
	mov cx, 0
	mov dx, 20000
	mov ah, 86h
	int 15h
	mov ax, 1600
	call os_speaker_tone
	mov cx, 0
	mov dx, 30000
	mov ah, 86h
	int 15h
	call os_speaker_off

	call init_wave

.not_cleared:
	pop cx
	ret

; ------------------------------------------------------------------
; Player shuttle hit handler
player_hit:
	; Low rumble explosion
	mov ax, 180
	call os_speaker_tone
	mov cx, 0
	mov dx, 35000
	mov ah, 86h
	int 15h
	call os_speaker_off

	; Lose life
	dec byte [lives]
	cmp byte [lives], 0
	jg .respawn

	; Game Over
	mov byte [game_over_flag], 1
	ret

.respawn:
	; Reset shuttle to center
	mov word [player_x], 38
	; Clear bombs
	mov cx, MAX_BOMBS
	mov di, bomb_active
	xor al, al
	rep stosb
	ret

; ------------------------------------------------------------------
; Render game scene directly to VGA Text Memory 0xB800:0000
render_frame:
	push es
	mov ax, VIDEO_SEG
	mov es, ax

	; Clear active playfield (rows 1 to 24) to black with stars
	call draw_starfield

	; Draw HUD (Row 0)
	call draw_hud

	; Draw Enemies
	call draw_enemies

	; Draw Enemy Bombs
	call draw_bombs

	; Draw Missiles
	call draw_missiles

	; Draw Player Shuttle
	call draw_shuttle

	pop es
	ret

; ------------------------------------------------------------------
; Draw starry space background
draw_starfield:
	; Clear rows 1 to 24 to black
	mov di, ROW_BYTES
	mov cx, 80 * 24
	mov ax, 0020h		; Black bg, space char
	rep stosw

	; Scatter 10 twinkling stars
	mov di, (2 * 80 + 10) * 2
	mov word [es:di], 082Eh	; '.' dim gray
	mov di, (5 * 80 + 65) * 2
	mov word [es:di], 0F2Ah	; '*' bright white
	mov di, (8 * 80 + 22) * 2
	mov word [es:di], 072Eh	; '.'
	mov di, (11 * 80 + 74) * 2
	mov word [es:di], 082Eh
	mov di, (14 * 80 + 8) * 2
	mov word [es:di], 0F2Ah
	mov di, (16 * 80 + 45) * 2
	mov word [es:di], 072Eh
	mov di, (18 * 80 + 32) * 2
	mov word [es:di], 082Eh
	mov di, (19 * 80 + 68) * 2
	mov word [es:di], 0F2Ah
	mov di, (7 * 80 + 40) * 2
	mov word [es:di], 082Eh
	mov di, (13 * 80 + 58) * 2
	mov word [es:di], 072Eh
	ret

; ------------------------------------------------------------------
; Draw HUD Banner on Row 0
draw_hud:
	; Row 0 background: Blue bar
	mov di, 0
	mov cx, 80
	mov ah, COL_HUD
	mov al, ' '
	rep stosw

	; Title: "SHUTTLE DEFENDER"
	mov si, hud_title
	mov di, 2 * 2
	call print_vga_string

	; "SCORE:"
	mov si, hud_score_lbl
	mov di, 22 * 2
	call print_vga_string

	; Score digits
	mov ax, word [score]
	call os_int_to_string
	mov si, ax
	mov di, 29 * 2
	call print_vga_string

	; "LIVES:"
	mov si, hud_lives_lbl
	mov di, 38 * 2
	call print_vga_string

	; Lives count
	mov al, byte [lives]
	add al, '0'
	mov di, 45 * 2
	mov ah, COL_HUD
	stosw

	; "WAVE:"
	mov si, hud_wave_lbl
	mov di, 50 * 2
	call print_vga_string

	mov ax, word [wave]
	call os_int_to_string
	mov si, ax
	mov di, 56 * 2
	call print_vga_string

	; "[ESC]=QUIT"
	mov si, hud_esc_lbl
	mov di, 67 * 2
	call print_vga_string
	ret

; ------------------------------------------------------------------
; Print zero-terminated string to VGA at ES:DI with color COL_HUD
print_vga_string:
	push ax
	mov ah, COL_HUD
.str_loop:
	lodsb
	cmp al, 0
	je .str_done
	stosw
	jmp .str_loop
.str_done:
	pop ax
	ret

; ------------------------------------------------------------------
; Draw Alien Invaders
draw_enemies:
	mov cx, MAX_ENEMIES
	mov bx, 0
.loop:
	cmp byte [bx + enemy_alive], 1
	jne .next

	; Calculate VGA offset: (y * 80 + x) * 2
	mov si, bx
	shl si, 1
	mov ax, word [si + enemy_y]
	mov dx, 80
	mul dx
	add ax, word [si + enemy_x]
	shl ax, 1
	mov di, ax

	; Choose sprite based on enemy type
	mov al, byte [bx + enemy_type]
	cmp al, 0
	je .draw_scout
	cmp al, 1
	je .draw_cruiser

	; Draw Asteroid: "(O)" in Amber
	mov ah, 0Eh		; Yellow/Amber
	mov al, '('
	stosw
	mov al, 'O'
	stosw
	mov al, ')'
	stosw
	jmp .next

.draw_scout:
	; Draw Scout: "<#>" in Bright Red
	mov ah, 0Ch		; Red
	mov al, '<'
	stosw
	mov al, '#'
	stosw
	mov al, '>'
	stosw
	jmp .next

.draw_cruiser:
	; Draw Cruiser: "{*}" in Bright Magenta
	mov ah, 0Dh		; Magenta
	mov al, '{'
	stosw
	mov al, '*'
	stosw
	mov al, '}'
	stosw

.next:
	inc bx
	loop .loop
	ret

; ------------------------------------------------------------------
; Draw Enemy Bombs
draw_bombs:
	mov cx, MAX_BOMBS
	mov bx, 0
.loop:
	cmp byte [bx + bomb_active], 1
	jne .next

	mov si, bx
	shl si, 1
	mov ax, word [si + bomb_y]
	mov dx, 80
	mul dx
	add ax, word [si + bomb_x]
	shl ax, 1
	mov di, ax

	; Red 'v' bomb
	mov ah, COL_BOMB
	mov al, 'v'
	stosw

.next:
	inc bx
	loop .loop
	ret

; ------------------------------------------------------------------
; Draw Player Missiles
draw_missiles:
	mov cx, MAX_MISSILES
	mov bx, 0
.loop:
	cmp byte [bx + missile_active], 1
	jne .next

	mov si, bx
	shl si, 1
	mov ax, word [si + missile_y]
	mov dx, 80
	mul dx
	add ax, word [si + missile_x]
	shl ax, 1
	mov di, ax

	; Yellow '|' missile
	mov ah, COL_MISSILE
	mov al, '|'
	stosw

.next:
	inc bx
	loop .loop
	ret

; ------------------------------------------------------------------
; Draw Player Space Shuttle (Row 21 & 22)
draw_shuttle:
	; Shuttle Nose (Row 21): " ^ "
	mov ax, 21
	mov dx, 80
	mul dx
	add ax, word [player_x]
	shl ax, 1
	mov di, ax

	mov ah, COL_SHIP_TOP
	mov al, ' '
	stosw
	mov al, '^'
	stosw
	mov al, ' '
	stosw

	; Shuttle Body & Wings (Row 22): "/M\"
	mov ax, 22
	mov dx, 80
	mul dx
	add ax, word [player_x]
	shl ax, 1
	mov di, ax

	mov ah, COL_SHIP_BODY
	mov al, '/'
	stosw
	mov ah, 0Bh		; Engine core in Cyan
	mov al, 'M'
	stosw
	mov ah, COL_SHIP_BODY
	mov al, '\'
	stosw
	ret

; ------------------------------------------------------------------
; Show Game Over Screen
show_game_over:
	call os_clear_screen

	; Game Over Box
	mov ax, go_title
	mov bx, go_line1
	mov cx, go_line2
	mov dx, 1		; OK / Cancel
	call os_dialog_box

	; AX = 0 for OK (Restart), 1 for Cancel (Exit)
	cmp ax, 0
	je .restart
	jmp exit_game

.restart:
	call init_full_game
	jmp game_loop

; ------------------------------------------------------------------
; Exit program cleanly back to RUTHWIN OS command line
exit_game:
	call os_clear_screen
	call os_show_cursor
	ret

; ------------------------------------------------------------------
; Variables and Game Data
score			dw 0
lives			db 3
wave			dw 1
enemy_speed_delay	dw 5
enemy_dir		dw 1
enemy_step_down		dw 0
game_exit_flag		db 0
game_over_flag		db 0
tick_counter		dw 0
player_x		dw 38

; Missiles
missile_active		times MAX_MISSILES db 0
missile_x		times MAX_MISSILES dw 0
missile_y		times MAX_MISSILES dw 0

; Bombs
bomb_active		times MAX_BOMBS db 0
bomb_x			times MAX_BOMBS dw 0
bomb_y			times MAX_BOMBS dw 0

; Enemies
enemy_alive		times MAX_ENEMIES db 0
enemy_type		times MAX_ENEMIES db 0
enemy_x			times MAX_ENEMIES dw 0
enemy_y			times MAX_ENEMIES dw 0

; Strings & Text
dlg_title		db '*** RUTHWIN SPACE SHUTTLE DEFENDER ***', 0
dlg_line1		db 'Controls: [<- ->] or [A/D] steer, [SPACE] Fire!', 0
dlg_line2		db 'Destroy alien invaders before they reach Earth!', 0

hud_title		db 'SHUTTLE DEFENDER', 0
hud_score_lbl		db 'SCORE:', 0
hud_lives_lbl		db 'LIVES:', 0
hud_wave_lbl		db 'WAVE:', 0
hud_esc_lbl		db '[ESC]=QUIT', 0

go_title		db 'GAME OVER - MISSION TERMINATED', 0
go_line1		db 'Your Space Shuttle was destroyed!', 0
go_line2		db 'Press OK to Play Again, or Cancel to Exit.', 0
