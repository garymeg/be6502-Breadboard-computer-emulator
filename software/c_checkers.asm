// CHECKERS: original English/American 8x8 human-vs-computer game.
// WASD moves cursor, SPACE selects a piece/destination, C cancels selection,
// R restarts, Q exits. Captures are mandatory; chains must be completed.
// Men move/capture forwards, kings move/capture both ways; crowning ends a turn.
// Computer chooses the first available capture or first ordinary move.
// The 40-move quiet-king draw is automatic; repetition draws are not modeled.
// LCD shows remaining human/computer pieces on the 4-bit Port B LCD.
// BASIC LOAD at $0301 and RUN; monitor G 030D. $20-$21 saved/restored.
// No timing-critical loops; indexed reads can cross page boundaries.
.cpu _65c02
.encoding "ascii"
#import "../asm/be6502_kernal.asm"
.file [name="checkers.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE
*=$0301 "Checkers"
.word next_line
.word 10
.byte $C5
.text " 781"
.byte 0
next_line:
.word 0
jmp main

main:
    jsr g_start
restart:
    jsr init
    jsr draw
loop:
    jsr g_wait
    cmp #'Q'
    bne not_quit
    jmp quit
not_quit:
    cmp #'R'
    bne not_restart
    jmp restart
not_restart:
    ldx state
    beq playing
    jmp loop
playing:
    cmp #'W'
    bne not_up
    lda cursor
    cmp #8
    bcc loop
    sec
    sbc #8
    sta cursor
    jmp redraw
not_up:
    cmp #'S'
    bne not_down
    lda cursor
    cmp #56
    bcs loop
    clc
    adc #8
    sta cursor
    jmp redraw
not_down:
    cmp #'A'
    bne not_left
    lda cursor
    and #7
    beq loop
    dec cursor
    jmp redraw
not_left:
    cmp #'D'
    bne not_right
    lda cursor
    and #7
    cmp #7
    beq loop
    inc cursor
    jmp redraw
not_right:
    cmp #'C'
    bne not_cancel
    lda forced
    cmp #$FF
    bne loop
    sta selected
    jmp redraw
not_cancel:
    cmp #' '
    bne loop
    lda selected
    cmp #$FF
    bne destination
    ldx cursor
    lda board,x
    cmp #1
    beq select_piece
    cmp #2
    beq select_piece
    jmp loop
select_piece:
    lda cursor
    sta selected
    jmp redraw
destination:
    lda selected
    sta wanted_from
    lda cursor
    sta wanted_to
    lda #1
    sta side
    sta want_jump
    lda forced
    sta search_only
    jsr find_move
    lda #0
    bcc no_mandatory
    lda #1
no_mandatory:
    sta must_jump
    lda wanted_from
    sta move_from
    lda wanted_to
    sta move_to
    jsr evaluate
    bcs valid_destination
    jmp loop
valid_destination:
    lda must_jump
    beq execute_human
    lda capture
    bne execute_human
    jmp loop
execute_human:
    jsr apply_move
    lda quiet_moves
    cmp #80
    bcc human_not_drawn
    lda #3
    sta state
    jmp redraw
human_not_drawn:
    lda capture
    beq human_turn_done
    lda promoted
    bne human_turn_done
    lda move_to
    sta forced
    sta search_only
    sta selected
    sta cursor
    lda #1
    sta want_jump
    jsr find_move
    bcc human_turn_done
    jmp redraw
human_turn_done:
    lda #$FF
    sta selected
    sta forced
    jsr computer_turn
redraw:
    jsr draw
    jmp loop
quit:
    jsr g_stop
    rts

// Initializes 12 pieces per side. Clobbers A/X and flags C/Z/N/V.
init:
    ldx #0
init_loop:
    txa
    lsr
    lsr
    lsr
    sta temp_y
    txa
    clc
    adc temp_y
    and #1
    beq empty_square
    lda temp_y
    cmp #3
    bcc cpu_square
    cmp #5
    bcc empty_square
    lda #1
    bra put_square
cpu_square:
    lda #3
    bra put_square
empty_square:
    lda #0
put_square:
    sta board,x
    inx
    cpx #64
    bne init_loop
    lda #40
    sta cursor
    lda #$FF
    sta selected
    sta forced
    stz state
    stz quiet_moves
    rts

// Validates move_from -> move_to for side (1=human, 2=computer).
// Sets capture and move_mid, returns C=1 if valid.
// Clobbers A/X/Y and flags C/Z/N/V.
evaluate:
    stz capture
    ldx move_to
    lda board,x
    bne invalid_early
    ldx move_from
    lda board,x
    sta piece
    lda side
    cmp #1
    bne cpu_owner
    lda piece
    cmp #1
    beq owner_ok
    cmp #2
    bne invalid_early
    bra owner_ok
cpu_owner:
    lda piece
    cmp #3
    beq owner_ok
    cmp #4
    beq owner_ok
invalid_early:
    clc
    rts
owner_ok:
    lda move_from
    and #7
    sta fx
    lda move_to
    and #7
    sec
    sbc fx
    cmp #1
    beq short_x
    cmp #$FF
    beq short_x
    cmp #2
    beq long_x
    cmp #$FE
    bne invalid
long_x:
    lda #2
    sta distance
    bra check_y
short_x:
    lda #1
    sta distance
check_y:
    lda move_from
    lsr
    lsr
    lsr
    sta fy
    lda move_to
    lsr
    lsr
    lsr
    sec
    sbc fy
    sta delta_y
    cmp distance
    beq downwards
    eor #$FF
    inc
    cmp distance
    bne invalid
    lda piece
    cmp #3
    beq invalid
    bra direction_ok
downwards:
    lda piece
    cmp #1
    beq invalid
direction_ok:
    lda distance
    cmp #2
    beq check_middle
    sec
    rts
check_middle:
    lda move_from
    clc
    adc move_to
    lsr
    sta move_mid
    tax
    lda board,x
    beq invalid
    ldy side
    cpy #1
    bne midpoint_cpu
    cmp #3
    beq valid_jump
    cmp #4
    bne invalid
    bra valid_jump
midpoint_cpu:
    cmp #1
    beq valid_jump
    cmp #2
    bne invalid
valid_jump:
    lda #1
    sta capture
    sec
    rts
invalid:
    clc
    rts

// Finds first simple/jump move for side, optionally limited to search_only.
// want_jump=1 searches captures, 0 ordinary moves. Returns C and move fields.
// Clobbers A/X/Y and flags C/Z/N/V.
find_move:
    stz search_from
find_piece:
    lda search_only
    cmp #$FF
    beq search_this
    cmp search_from
    bne next_piece
search_this:
    stz search_dir
find_direction:
    lda search_from
    and #7
    sta find_x
    lda search_from
    lsr
    lsr
    lsr
    sta find_y
    ldx search_dir
    lda find_x
    clc
    adc dir_x,x
    ldy want_jump
    beq one_x
    clc
    adc dir_x,x
one_x:
    cmp #8
    bcs next_direction
    sta find_x
    lda find_y
    clc
    adc dir_y,x
    ldy want_jump
    beq one_y
    clc
    adc dir_y,x
one_y:
    cmp #8
    bcs next_direction
    asl
    asl
    asl
    clc
    adc find_x
    sta move_to
    lda search_from
    sta move_from
    jsr evaluate
    bcc next_direction
    lda capture
    cmp want_jump
    beq found
next_direction:
    inc search_dir
    lda search_dir
    cmp #4
    bne find_direction
next_piece:
    inc search_from
    lda search_from
    cmp #64
    bne find_piece
    clc
    rts
found:
    sec
    rts

// Applies a validated move and crowning. Sets promoted when crowned.
// Clobbers A/X and flags C/Z/N.
apply_move:
    stz promoted
    ldx move_from
    lda board,x
    sta piece
    lda capture
    bne reset_quiet
    lda piece
    cmp #1
    beq reset_quiet
    cmp #3
    beq reset_quiet
    inc quiet_moves
    bra move_piece
reset_quiet:
    stz quiet_moves
move_piece:
    lda piece
    stz board,x
    ldx move_to
    sta board,x
    lda capture
    beq crown
    ldx move_mid
    stz board,x
crown:
    ldx move_to
    lda board,x
    cmp #1
    bne crown_cpu
    cpx #8
    bcs applied
    lda #2
    sta board,x
    inc promoted
    rts
crown_cpu:
    cmp #3
    bne applied
    cpx #56
    bcc applied
    lda #4
    sta board,x
    inc promoted
applied:
    rts

// Computer plays captures first, including chains, then checks human mobility.
// Clobbers A/X/Y and flags C/Z/N/V.
computer_turn:
    lda #2
    sta side
    lda #$FF
    sta search_only
    lda #1
    sta want_jump
    jsr find_move
    bcs computer_play
    stz want_jump
    jsr find_move
    bcs computer_play
    lda #1
    sta state                    // Human wins: computer has no move.
    rts
computer_play:
    jsr apply_move
    lda quiet_moves
    cmp #80
    bcc computer_not_drawn
    lda #3
    sta state
    rts
computer_not_drawn:
    lda capture
    beq computer_finished
    lda promoted
    bne computer_finished
    lda move_to
    sta search_only
    lda #1
    sta want_jump
    jsr find_move
    bcs computer_play
computer_finished:
    lda #1
    sta side
    lda #$FF
    sta search_only
    lda #1
    sta want_jump
    jsr find_move
    bcs computer_done
    stz want_jump
    jsr find_move
    bcs computer_done
    lda #2
    sta state                    // Computer wins: human has no move.
computer_done:
    rts

// Counts pieces for LCD. Clobbers A/X and flags C/Z/N.
count_pieces:
    stz g_a
    stz g_b
    ldx #63
count_loop:
    lda board,x
    beq count_next
    cmp #3
    bcs count_cpu
    inc g_a
    bra count_next
count_cpu:
    inc g_b
count_next:
    dex
    bpl count_loop
    rts

// Draws board, cursor/selection and LCD. Clobbers A/X/Y and flags C/Z/N/V.
draw:
    jsr count_pieces
    jsr g_header
    stz row
    stz index
draw_row:
    lda #7
    sta VIC_CUR_X
    lda row
    clc
    adc #4
    sta VIC_CUR_Y
    stz col
draw_col:
    ldx index
    lda board,x
    beq draw_empty
    cmp #1
    beq draw_man
    cmp #2
    beq draw_king
    cmp #3
    beq draw_cpu
    lda #'O'
    bra tile_ready
draw_man:
    lda #'x'
    bra tile_ready
draw_king:
    lda #'X'
    bra tile_ready
draw_cpu:
    lda #'o'
    bra tile_ready
draw_empty:
    lda #'.'
tile_ready:
    sta tile
    lda #' '
    ldx index
    cpx cursor
    bne check_selected_left
    lda #'['
    bra left_marker
check_selected_left:
    cpx selected
    bne left_marker
    lda #'{'
left_marker:
    sta VIC_PUTCH
    lda tile
    sta VIC_PUTCH
    lda #' '
    ldx index
    cpx cursor
    bne check_selected_right
    lda #']'
    bra right_marker
check_selected_right:
    cpx selected
    bne right_marker
    lda #'}'
right_marker:
    sta VIC_PUTCH
    inc index
    inc col
    lda col
    cmp #8
    bne draw_col
    inc row
    lda row
    cmp #8
    beq board_drawn
    jmp draw_row
board_drawn:
    lda #2
    sta VIC_CUR_X
    lda #16
    sta VIC_CUR_Y
    lda state
    beq show_play
    cmp #1
    bne not_win
    ldx #<win_text
    ldy #>win_text
    bra show
not_win:
    cmp #2
    beq show_loss
    ldx #<tie_text
    ldy #>tie_text
    bra show
show_loss:
    ldx #<lose_text
    ldy #>lose_text
    bra show
show_play:
    lda forced
    cmp #$FF
    beq lcd
    ldx #<chain_text
    ldy #>chain_text
show:
    jsr g_print
lcd:
    jmp g_lcd_update

game_title: .text "CHECKERS - X VS COMPUTER O" ; .byte 0
game_help: .text "WASD SPACE SELECT C CANCEL R/Q" ; .byte 0
win_text: .text "YOU WIN! R OR Q" ; .byte 0
lose_text: .text "COMPUTER WINS. R OR Q" ; .byte 0
tie_text: .text "DRAW. R OR Q" ; .byte 0
chain_text: .text "CONTINUE CAPTURING WITH THIS PIECE" ; .byte 0
game_lcd_title: .text "CHECKERS        " ; .byte 0
game_lcd_line: .text "YOU00 CPU:  00  " ; .byte 0
dir_x: .byte $FF,1,$FF,1
dir_y: .byte $FF,$FF,1,1
cursor: .byte 0
selected: .byte 0
forced: .byte 0
state: .byte 0
quiet_moves: .byte 0
side: .byte 0
move_from: .byte 0
move_to: .byte 0
move_mid: .byte 0
wanted_from: .byte 0
wanted_to: .byte 0
capture: .byte 0
promoted: .byte 0
must_jump: .byte 0
want_jump: .byte 0
search_only: .byte 0
search_from: .byte 0
search_dir: .byte 0
find_x: .byte 0
find_y: .byte 0
piece: .byte 0
distance: .byte 0
delta_y: .byte 0
fx: .byte 0
fy: .byte 0
temp_y: .byte 0
row: .byte 0
col: .byte 0
index: .byte 0
tile: .byte 0
board: .fill 64,0
#import "game_lcd_hw.asm"
