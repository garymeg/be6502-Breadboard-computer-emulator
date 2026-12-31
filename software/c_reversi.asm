// REVERSI: original 8x8 human-versus-computer board game for BE6502.
// WASD moves the cursor, SPACE places X, R restarts, Q exits. The computer is
// O. Legal placements bracket opposing pieces; passes and final scoring are
// automatic. The computer selects its first legal move.
// LCD shows human/computer piece counts on the 4-bit Port B LCD.
// BASIC LOAD at $0301 and RUN; monitor G 030D. $20-$21 saved/restored.
// No timing-critical loops; indexed reads can cross page boundaries.
.cpu _65c02
.encoding "ascii"
#import "../asm/be6502_kernal.asm"
.file [name="reversi.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE
*=$0301 "Reversi"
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
    bne loop
    cmp #'W'
    bne not_up
    lda cursor_y
    beq loop
    dec cursor_y
    bra redraw
not_up:
    cmp #'S'
    bne not_down
    lda cursor_y
    cmp #7
    beq loop
    inc cursor_y
    bra redraw
not_down:
    cmp #'A'
    bne not_left
    lda cursor_x
    beq loop
    dec cursor_x
    bra redraw
not_left:
    cmp #'D'
    bne not_right
    lda cursor_x
    cmp #7
    beq loop
    inc cursor_x
    bra redraw
not_right:
    cmp #' '
    bne loop
    lda cursor_x
    sta try_x
    lda cursor_y
    sta try_y
    lda #1
    sta side
    sta do_flip
    jsr try_move
    bcc loop
    jsr origin_index
    lda #1
    sta board,x
    jsr computer_turn
redraw:
    jsr draw
    jmp loop
quit:
    jsr g_stop
    rts

// Initializes board and cursor. Clobbers A/X and flags Z/N.
init:
    ldx #63
    lda #0
clear_board:
    sta board,x
    dex
    bpl clear_board
    lda #2
    sta board+27
    sta board+36
    lda #1
    sta board+28
    sta board+35
    lda #2
    sta cursor_x
    lda #3
    sta cursor_y
    stz state
    rts

// Converts scan_x/scan_y into X=index. Clobbers A/X and flags C/Z/N/V.
scan_index:
    lda scan_y
    asl
    asl
    asl
    clc
    adc scan_x
    tax
    rts

// Converts try_x/try_y into X=index. Clobbers A/X and flags C/Z/N/V.
origin_index:
    lda try_y
    asl
    asl
    asl
    clc
    adc try_x
    tax
    rts

// Tests try_x/try_y for side; if do_flip=1, flips all bracketed rays.
// Returns carry set for a legal move; clobbers A/X/Y and C/Z/N/V.
try_move:
    stz legal
    jsr origin_index
    lda board,x
    beq empty_square
    clc
    rts
empty_square:
    stz direction
next_direction:
    lda try_x
    sta scan_x
    lda try_y
    sta scan_y
    stz ray_count
ray_step:
    ldx direction
    lda scan_x
    clc
    adc dir_x,x
    sta scan_x
    cmp #8
    bcs end_direction
    lda scan_y
    clc
    adc dir_y,x
    sta scan_y
    cmp #8
    bcs end_direction
    jsr scan_index
    lda board,x
    beq end_direction
    cmp side
    beq bracket
    inc ray_count
    bra ray_step
bracket:
    lda ray_count
    beq end_direction
    lda #1
    sta legal
    lda do_flip
    beq end_direction
flip_back:
    ldx direction
    lda scan_x
    sec
    sbc dir_x,x
    sta scan_x
    lda scan_y
    sec
    sbc dir_y,x
    sta scan_y
    lda scan_x
    cmp try_x
    bne flip_piece
    lda scan_y
    cmp try_y
    beq end_direction
flip_piece:
    jsr scan_index
    lda side
    sta board,x
    bra flip_back
end_direction:
    inc direction
    lda direction
    cmp #8
    beq directions_done
    jmp next_direction
directions_done:
    lda legal
    beq illegal
    sec
    rts
illegal:
    clc
    rts

// Finds first legal move for side and returns it in try_x/try_y, carry set.
// Clobbers A/X/Y and flags C/Z/N/V.
find_move:
    stz candidate
    stz do_flip
find_loop:
    lda candidate
    and #7
    sta try_x
    lda candidate
    lsr
    lsr
    lsr
    sta try_y
    jsr try_move
    bcs found_move
    inc candidate
    lda candidate
    cmp #64
    bne find_loop
    clc
found_move:
    rts

// Plays computer moves until the human can move or neither side can.
// Clobbers A/X/Y and flags C/Z/N/V.
computer_turn:
    lda #2
    sta side
    jsr find_move
    bcc computer_pass
    lda #1
    sta do_flip
    jsr try_move
    jsr origin_index
    lda #2
    sta board,x
    lda #1
    sta side
    jsr find_move
    bcs computer_done
    bra computer_turn
computer_pass:
    lda #1
    sta side
    jsr find_move
    bcs computer_done
    lda #1
    sta state
computer_done:
    rts

// Counts pieces for score/LCD. Clobbers A/X and flags C/Z/N.
count_pieces:
    stz g_a
    stz g_b
    ldx #63
count_loop:
    lda board,x
    cmp #1
    bne count_cpu
    inc g_a
count_cpu:
    cmp #2
    bne count_next
    inc g_b
count_next:
    dex
    bpl count_loop
    rts

// Renders board and LCD. Clobbers A/X/Y and flags C/Z/N/V.
draw:
    jsr count_pieces
    jsr g_header
    stz row
draw_row:
    lda #7
    sta VIC_CUR_X
    lda row
    clc
    adc #4
    sta VIC_CUR_Y
    stz col
draw_col:
    lda col
    sta scan_x
    lda row
    sta scan_y
    jsr scan_index
    lda board,x
    beq empty
    cmp #1
    bne cpu_piece
    lda #'X'
    bra piece_ready
cpu_piece:
    lda #'O'
    bra piece_ready
empty:
    lda #'.'
piece_ready:
    sta tile
    lda #' '
    ldx col
    cpx cursor_x
    bne left_marker
    ldx row
    cpx cursor_y
    bne left_marker
    lda #'['
left_marker:
    sta VIC_PUTCH
    lda tile
    sta VIC_PUTCH
    lda #' '
    ldx col
    cpx cursor_x
    bne right_marker
    ldx row
    cpx cursor_y
    bne right_marker
    lda #']'
right_marker:
    sta VIC_PUTCH
    inc col
    lda col
    cmp #8
    bne draw_col
    inc row
    lda row
    cmp #8
    bne draw_row
    lda state
    beq lcd
    lda #2
    sta VIC_CUR_X
    lda #16
    sta VIC_CUR_Y
    lda g_a
    cmp g_b
    beq draw_tie
    bcc draw_loss
    ldx #<win_text
    ldy #>win_text
    bra result
draw_loss:
    ldx #<lose_text
    ldy #>lose_text
    bra result
draw_tie:
    ldx #<tie_text
    ldy #>tie_text
result:
    jsr g_print
lcd:
    jmp g_lcd_update

game_title: .text "REVERSI - X VS COMPUTER O" ; .byte 0
game_help: .text "WASD MOVE SPACE PLACE R RESET Q QUIT" ; .byte 0
win_text: .text "YOU WIN! R OR Q" ; .byte 0
lose_text: .text "COMPUTER WINS. R OR Q" ; .byte 0
tie_text: .text "DRAW. R OR Q" ; .byte 0
game_lcd_title: .text "REVERSI         " ; .byte 0
game_lcd_line: .text "YOU00 CPU:  00  " ; .byte 0
dir_x: .byte $FF,0,1,$FF,1,$FF,0,1
dir_y: .byte $FF,$FF,$FF,0,0,1,1,1
cursor_x: .byte 0
cursor_y: .byte 0
try_x: .byte 0
try_y: .byte 0
scan_x: .byte 0
scan_y: .byte 0
side: .byte 0
do_flip: .byte 0
legal: .byte 0
direction: .byte 0
ray_count: .byte 0
candidate: .byte 0
state: .byte 0
row: .byte 0
col: .byte 0
tile: .byte 0
board: .fill 64,0
#import "game_lcd_hw.asm"
