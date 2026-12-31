// RIVER DASH: original real-time crossing game for BE6502 + 4-bit LCD.
// WASD move, R restart, Q quit. Cross three times; # currents cost a life.
// LCD shows remaining lives and successful crossings.
// BASIC LOAD at $0301 and RUN; monitor G 030D. $20-$21 saved/restored.
// Movement uses the VIC frame counter; indexed branches may cross pages.
.cpu _65c02
.encoding "ascii"
#import "../asm/be6502_kernal.asm"
.file [name="river_dash.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE
*=$0301 "River Dash"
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
    jsr g_poll
    cmp #'Q'
    bne not_quit
    jmp quit
not_quit:
    cmp #'R'
    beq restart
    ldx state
    bne loop
    cmp #'W'
    bne not_up
    lda py
    beq check_time
    dec py
    bra moved
not_up:
    cmp #'S'
    bne not_down
    lda py
    cmp #9
    beq check_time
    inc py
    bra moved
not_down:
    cmp #'A'
    bne not_left
    lda px
    beq check_time
    dec px
    bra moved
not_left:
    cmp #'D'
    bne check_time
    lda px
    cmp #15
    beq check_time
    inc px
moved:
    lda py
    bne test_hit
    inc goals
    lda goals
    cmp #3
    bcc reset_player
    lda #1
    sta state
reset_player:
    lda #9
    sta py
    bra input_redraw
test_hit:
    jsr collision
input_redraw:
    jsr draw
    lda state
    bne loop
check_time:
    lda VIC_FRAME
    sec
    sbc last_frame
    cmp #8
    bcc loop
    lda VIC_FRAME
    sta last_frame
    inc phase
    jsr collision
redraw:
    jsr draw
    jmp loop
quit:
    jsr g_stop
    rts

// Initializes a new match. Clobbers A and flags Z/N.
init:
    lda #8
    sta px
    lda #9
    sta py
    lda #3
    sta lives
    stz goals
    stz phase
    stz state
    lda VIC_FRAME
    sta last_frame
    rts

// X/Y=column/row. C=1 for current; preserves X/Y.
// Clobbers A, flags C/Z/N/V.
hazard:
    cpy #0
    beq safe
    cpy #9
    beq safe
    tya
    asl
    sta temp
    tya
    clc
    adc temp
    sta temp
    tya
    and #1
    beq reverse
    txa
    clc
    adc phase
    bra add_row
reverse:
    txa
    sec
    sbc phase
add_row:
    clc
    adc temp
    and #7
    cmp #3
    bcc unsafe
safe:
    clc
    rts
unsafe:
    sec
    rts

// Deducts life on collision. Clobbers A/X/Y and flags C/Z/N/V.
collision:
    ldx px
    ldy py
    jsr hazard
    bcc collision_done
    dec lives
    bne respawn
    lda #2
    sta state
respawn:
    lda #8
    sta px
    lda #9
    sta py
collision_done:
    rts

// Draws lanes and updates LCD. Clobbers A/X/Y, flags C/Z/N/V.
draw:
    lda lives
    sta g_a
    lda goals
    sta g_b
    jsr g_header
    stz row
draw_row:
    lda #8
    sta VIC_CUR_X
    lda row
    clc
    adc #4
    sta VIC_CUR_Y
    stz col
draw_col:
    ldx col
    ldy row
    jsr hazard
    lda #'.'
    bcc check_player
    lda #'#'
check_player:
    ldx col
    cpx px
    bne print_cell
    ldx row
    cpx py
    bne print_cell
    lda #'@'
print_cell:
    sta VIC_PUTCH
    inc col
    lda col
    cmp #16
    bne draw_col
    inc row
    lda row
    cmp #10
    bne draw_row
    lda state
    beq lcd
    lda #2
    sta VIC_CUR_X
    lda #17
    sta VIC_CUR_Y
    lda state
    cmp #1
    bne lost
    ldx #<win_text
    ldy #>win_text
    bra show
lost:
    ldx #<lose_text
    ldy #>lose_text
show:
    jsr g_print
lcd:
    jmp g_lcd_update

game_title: .text "RIVER DASH - THREE CROSSINGS" ; .byte 0
game_help: .text "WASD MOVE  R RESTART  Q QUIT" ; .byte 0
win_text: .text "ACROSS! R OR Q" ; .byte 0
lose_text: .text "SWEPT AWAY! R OR Q" ; .byte 0
game_lcd_title: .text "RIVER DASH      " ; .byte 0
game_lcd_line: .text "LF:00 GOALS:00  " ; .byte 0
px: .byte 0
py: .byte 0
lives: .byte 0
goals: .byte 0
phase: .byte 0
last_frame: .byte 0
state: .byte 0
temp: .byte 0
row: .byte 0
col: .byte 0
#import "game_lcd_hw.asm"
