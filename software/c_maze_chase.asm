// MAZE CHASE: original turn-based chase for BE6502 + 4-bit LCD.
// WASD move, R restart, Q quit. Collect every dot; avoid the hunter M.
// LCD: lives and dots left. BASIC LOAD at $0301 then RUN; monitor G 030D.
// $20-$21 temporarily allocated and restored by game_lcd_hw.asm.
// No timing-critical loops; indexed reads may cross page boundaries.
.cpu _65c02
.encoding "ascii"
#import "../asm/be6502_kernal.asm"
.file [name="maze_chase.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE
*=$0301 "Maze Chase"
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
    ldx px
    ldy py
    cmp #'W'
    bne not_up
    dey
    bra attempt
not_up:
    cmp #'S'
    bne not_down
    iny
    bra attempt
not_down:
    cmp #'A'
    bne not_left
    dex
    bra attempt
not_left:
    cmp #'D'
    bne loop
    inx
attempt:
    stx nx
    sty ny
    jsr cell_index
    lda map,x
    cmp #'#'
    beq loop
    lda nx
    sta px
    lda ny
    sta py
    lda map,x
    cmp #'.'
    bne no_dot
    lda #' '
    sta map,x
    dec dots
    bne no_dot
    lda #1
    sta state
no_dot:
    jsr check_collision
    lda state
    bne changed
    jsr move_hunter
    jsr check_collision
changed:
    jsr draw
    jmp loop
quit:
    jsr g_stop
    rts

// Copies the maze. Clobbers A/X and flags C/Z/N.
init:
    ldx #0
copy_map:
    lda template,x
    sta map,x
    inx
    cpx #200
    bne copy_map
    lda #1
    sta px
    sta py
    lda #18
    sta mx
    lda #8
    sta my
    lda #3
    sta lives
    lda #99
    sta dots
    lda #' '
    sta map+21
    stz state
    rts

// X=column, Y=row; returns X=row*20+column. Clobbers A/X, flags C/Z/N/V.
cell_index:
    stx temp
    tya
    asl
    asl
    sta calc
    asl
    asl
    clc
    adc calc
    adc temp
    tax
    rts

// If the hunter touches the player, deducts a life and resets positions.
// Clobbers A and flags C/Z/N.
check_collision:
    lda px
    cmp mx
    bne safe
    lda py
    cmp my
    bne safe
    dec lives
    bne respawn
    lda #2
    sta state
    rts
respawn:
    lda #1
    sta px
    sta py
    lda #18
    sta mx
    lda #8
    sta my
safe:
    rts

// Hunter tries a horizontal step, then a vertical step toward the player.
// Clobbers A/X/Y and flags C/Z/N/V.
move_hunter:
    ldx mx
    ldy my
    lda px
    cmp mx
    beq vertical
    bcc hunter_left
    inx
    bra try_hunter
hunter_left:
    dex
try_hunter:
    stx nx
    sty ny
    jsr cell_index
    lda map,x
    cmp #'#'
    beq vertical
    lda nx
    sta mx
    rts
vertical:
    ldx mx
    ldy my
    lda py
    cmp my
    beq hunter_done
    bcc hunter_up
    iny
    bra try_vertical
hunter_up:
    dey
try_vertical:
    stx nx
    sty ny
    jsr cell_index
    lda map,x
    cmp #'#'
    beq hunter_done
    lda ny
    sta my
hunter_done:
    rts

// Renders map and LCD. Clobbers A/X/Y and flags C/Z/N/V.
draw:
    lda lives
    sta g_a
    lda dots
    sta g_b
    jsr g_header
    stz row
    stz index
draw_row:
    lda #8
    sta VIC_CUR_X
    lda row
    clc
    adc #4
    sta VIC_CUR_Y
    stz col
draw_col:
    ldx index
    lda map,x
    ldx col
    cpx mx
    bne player_test
    ldx row
    cpx my
    bne player_test
    lda #'M'
player_test:
    ldx col
    cpx px
    bne print_cell
    ldx row
    cpx py
    bne print_cell
    lda #'@'
print_cell:
    sta VIC_PUTCH
    inc index
    inc col
    lda col
    cmp #20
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

game_title: .text "MAZE CHASE" ; .byte 0
game_help: .text "WASD MOVE  R RESTART  Q QUIT" ; .byte 0
win_text: .text "ALL DOTS COLLECTED! R OR Q" ; .byte 0
lose_text: .text "CAUGHT! R OR Q" ; .byte 0
game_lcd_title: .text "MAZE CHASE      " ; .byte 0
game_lcd_line: .text "LF:00 LEFT: 00  " ; .byte 0
template:
.text "####################"
.text "#....#...#....#....#"
.text "#.#..#.#.#.##.#.##.#"
.text "#.#....#...#.......#"
.text "#...##.###.###...#.#"
.text "##.....#.....#.....#"
.text "#..###.#.###.#.###.#"
.text "#......#...#...#...#"
.text "#..##......#.......#"
.text "####################"
px: .byte 0
py: .byte 0
mx: .byte 0
my: .byte 0
nx: .byte 0
ny: .byte 0
lives: .byte 0
dots: .byte 0
state: .byte 0
temp: .byte 0
calc: .byte 0
row: .byte 0
col: .byte 0
index: .byte 0
map: .fill 200,0
#import "game_lcd_hw.asm"
