// SONAR SEARCH: original turn-based submarine hunt, 65C02 + BE6502 VIC.
// WASD move, F fire, R restart, Q quit. Range is Manhattan distance; the
// 4-bit Port B LCD shows torpedoes remaining and range. Ten shots per hunt.
// BASIC: LOAD the raw program at $0301 and RUN (10 CALL 781).
// Monitor: paste sonar_search.mon, which starts at $030D.
// $20-$21 temporarily used by game_lcd_hw.asm and restored on exit.
// Loops are not timing-critical; indexed reads can cross page boundaries.
.cpu _65c02
.encoding "ascii"
#import "../asm/be6502_kernal.asm"
.file [name="sonar_search.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE
*=$0301 "Sonar Search"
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
    beq quit
    cmp #'R'
    beq restart
    ldx state
    bne loop
    cmp #'W'
    bne not_up
    lda py
    beq loop
    dec py
    bra changed
not_up:
    cmp #'S'
    bne not_down
    lda py
    cmp #9
    beq loop
    inc py
    bra changed
not_down:
    cmp #'A'
    bne not_left
    lda px
    beq loop
    dec px
    bra changed
not_left:
    cmp #'D'
    bne not_right
    lda px
    cmp #9
    beq loop
    inc px
    bra changed
not_right:
    cmp #'F'
    bne loop
    dec shots
    lda px
    cmp tx
    bne miss
    lda py
    cmp ty
    bne miss
    lda #1
    sta state
    bra changed
miss:
    jsr index_player
    lda #1
    sta fired,x
    lda shots
    bne changed
    lda #2
    sta state
changed:
    jsr draw
    jmp loop
quit:
    jsr g_stop
    rts

// Initializes board and target. Clobbers A, X, flags C/Z/N/V.
init:
    ldx #99
clear_shots:
    stz fired,x
    dex
    bpl clear_shots
    stz px
    stz py
    stz state
    lda #10
    sta shots
    jsr random_ten
    sta tx
    jsr random_ten
    sta ty
    rts

// Returns A in 0..9. Clobbers A and flags C/Z/N/V.
random_ten:
    jsr g_random
reduce:
    cmp #10
    bcc reduced
    sec
    sbc #10
    bra reduce
reduced:
    rts

// Returns player grid index in X. Clobbers A, X, flags C/Z/N/V.
index_player:
    lda py
    asl
    sta temp
    asl
    asl
    clc
    adc temp
    adc px
    tax
    rts

// Calculates range, draws grid, and updates LCD. Clobbers A/X/Y/C/Z/N/V.
draw:
    lda px
    sec
    sbc tx
    bcs dx_positive
    eor #$FF
    inc
dx_positive:
    sta distance
    lda py
    sec
    sbc ty
    bcs dy_positive
    eor #$FF
    inc
dy_positive:
    clc
    adc distance
    sta g_b
    lda shots
    sta g_a
    jsr g_header
    stz row
draw_row:
    lda #6
    sta VIC_CUR_X
    lda row
    clc
    adc #4
    sta VIC_CUR_Y
    stz col
draw_col:
    lda row
    asl
    sta temp
    asl
    asl
    clc
    adc temp
    adc col
    tax
    lda #'.'
    ldy fired,x
    beq no_shot
    lda #'o'
no_shot:
    ldy col
    cpy px
    bne not_player
    ldy row
    cpy py
    bne not_player
    lda #'@'
not_player:
    sta VIC_PUTCH
    lda #' '
    sta VIC_PUTCH
    inc col
    lda col
    cmp #10
    bne draw_col
    inc row
    lda row
    cmp #10
    bne draw_row
    lda #2
    sta VIC_CUR_X
    lda #16
    sta VIC_CUR_Y
    ldx #<hint
    ldy #>hint
    jsr g_print
    lda state
    beq draw_lcd
    lda #2
    sta VIC_CUR_X
    lda #18
    sta VIC_CUR_Y
    lda state
    cmp #1
    bne lost
    ldx #<win_text
    ldy #>win_text
    bra result
lost:
    ldx #<lose_text
    ldy #>lose_text
result:
    jsr g_print
draw_lcd:
    jmp g_lcd_update

game_title: .text "SONAR SEARCH" ; .byte 0
game_help: .text "WASD MOVE  F FIRE  R RESTART  Q QUIT" ; .byte 0
hint: .text "@ YOUR SUB   o MISSED SHOT" ; .byte 0
win_text: .text "TARGET FOUND! R OR Q" ; .byte 0
lose_text: .text "OUT OF TORPEDOES. R OR Q" ; .byte 0
game_lcd_title: .text "SONAR SEARCH    " ; .byte 0
game_lcd_line: .text "SH:00 RANGE:00  " ; .byte 0
px: .byte 0
py: .byte 0
tx: .byte 0
ty: .byte 0
shots: .byte 0
state: .byte 0
distance: .byte 0
temp: .byte 0
row: .byte 0
col: .byte 0
fired: .fill 100,0
#import "game_lcd_hw.asm"
