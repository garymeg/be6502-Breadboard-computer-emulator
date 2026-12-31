// ASTEROID RUN: original real-time BE6502 + 4-bit LCD shooter.
// A/D steer, SPACE fires, R restart, Q quit. Destroy 20 asteroids.
// LCD shows remaining lives and destroyed asteroids.
// BASIC LOAD at $0301 and RUN; monitor G 030D. $20-$21 saved/restored.
// Movement uses the VIC frame counter; indexed branches may cross pages.
.cpu _65c02
.encoding "ascii"
#import "../asm/be6502_kernal.asm"
.file [name="asteroid_run.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE


*=$0301 "Asteroid Run"

    // BASIC Loader Stub ($0301-$030C): 10 CALL 781 -> jumps to $030D
    basic_stub:
        .word !next_line+
        .word 10
        .byte $C5               // CALL token
        .text " 781"            // $030D
        .byte $00
    !next_line:
        .word $0000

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
    bne not_restart
    jmp restart
not_restart:
    ldx state
    bne loop
    cmp #'A'
    bne not_left
    lda ship
    beq check_time
    dec ship
    bra input_redraw
not_left:
    cmp #'D'
    bne not_right
    lda ship
    cmp #15
    beq check_time
    inc ship
    bra input_redraw
not_right:
    cmp #' '
    bne check_time
    lda bullet_y
    cmp #$FF
    bne check_time
    lda ship
    sta bullet_x
    lda #10
    sta bullet_y
    bra input_redraw
input_redraw:
    jsr draw
check_time:
    lda VIC_FRAME
    sec
    sbc last_frame
    cmp #6
    bcc loop
    lda VIC_FRAME
    sta last_frame
    jsr step_game
redraw:
    jsr draw
    jmp loop
quit:
    jsr g_stop
    rts

// Initializes wave and counters. Clobbers A/X and flags C/Z/N.
init:
    lda #8
    sta ship
    lda #3
    sta lives
    stz score
    stz state
    lda #$FF
    sta bullet_y
    lda VIC_FRAME
    sta last_frame
    ldx #3
init_rocks:
    jsr g_random
    and #15
    sta rock_x,x
    txa
    asl
    asl
    sta rock_y,x
    dex
    bpl init_rocks
    rts

// X=asteroid index; C=1 if it intersects the active shot.
// Preserves X; clobbers A and flags C/Z/N.
test_shot:
    lda bullet_y
    cmp #$FF
    beq no_shot
    cmp rock_y,x
    bne no_shot
    lda bullet_x
    cmp rock_x,x
    bne no_shot
    sec
    rts
no_shot:
    clc
    rts

// X=asteroid index; respawns at top. Preserves X; clobbers A, flags C/Z/N.
respawn:
    jsr g_random
    and #15
    sta rock_x,x
    stz rock_y,x
    rts

// Advances shot and falling objects. Clobbers A/X and flags C/Z/N/V.
step_game:
    lda bullet_y
    cmp #$FF
    beq rocks
    cmp #0
    bne bullet_move
    lda #$FF
    sta bullet_y
    bra rocks
bullet_move:
    dec bullet_y
rocks:
    ldx #3
rock_loop:
    jsr test_shot
    bcs hit
    inc rock_y,x
    jsr test_shot
    bcs hit
    lda rock_y,x
    cmp #11
    bne past_ship
    lda rock_x,x
    cmp ship
    bne past_ship
    dec lives
    bne reset_rock
    lda #2
    sta state
    rts
past_ship:
    lda rock_y,x
    cmp #12
    bcc next_rock
reset_rock:
    jsr respawn
    bra next_rock
hit:
    lda #$FF
    sta bullet_y
    inc score
    lda score
    cmp #20
    bne hit_respawn
    lda #1
    sta state
hit_respawn:
    jsr respawn
next_rock:
    dex
    bpl rock_loop
    rts

// Renders playfield and LCD. Clobbers A/X/Y and flags C/Z/N/V.
draw:
    lda lives
    sta g_a
    lda score
    sta g_b
    jsr g_header
    stz row
draw_row:
    lda #10
    sta VIC_CUR_X
    lda row
    clc
    adc #4
    sta VIC_CUR_Y
    stz col
draw_col:
    lda #'.'
    sta tile
    ldx #3
find_rock:
    lda rock_y,x
    cmp row
    bne other_rock
    lda rock_x,x
    cmp col
    bne other_rock
    lda #'O'
    sta tile
other_rock:
    dex
    bpl find_rock
    lda tile
    ldx col
    cpx bullet_x
    bne find_ship
    ldx row
    cpx bullet_y
    bne find_ship
    lda #'|'
find_ship:
    ldx row
    cpx #11
    bne print_cell
    ldx col
    cpx ship
    bne print_cell
    lda #'^'
print_cell:
    sta VIC_PUTCH
    inc col
    lda col
    cmp #16
    bne draw_col
    inc row
    lda row
    cmp #12
    bne draw_row
    lda state
    beq lcd
    lda #2
    sta VIC_CUR_X
    lda #18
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

game_title: .text "ASTEROID RUN" ; .byte 0
game_help: .text "A/D STEER  SPACE FIRE  R RESET  Q QUIT" ; .byte 0
win_text: .text "DEBRIS CLEARED! R OR Q" ; .byte 0
lose_text: .text "SHIP LOST. R OR Q" ; .byte 0
game_lcd_title: .text "ASTEROID RUN    " ; .byte 0
game_lcd_line: .text "LF:00 SCORE:00  " ; .byte 0
ship: .byte 0
bullet_x: .byte 0
bullet_y: .byte 0
rock_x: .fill 4,0
rock_y: .fill 4,0
lives: .byte 0
score: .byte 0
state: .byte 0
last_frame: .byte 0
row: .byte 0
col: .byte 0
tile: .byte 0
#import "game_lcd_hw.asm"
