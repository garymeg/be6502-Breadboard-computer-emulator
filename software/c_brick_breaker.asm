// BRICK BREAKER: original real-time BE6502 + 4-bit LCD arcade game.
// A/D move the paddle, R restarts, Q exits. Clear all 48 bricks.
// LCD shows remaining lives and bricks broken.
// BASIC LOAD at $0301 and RUN; monitor G 030D. $20-$21 saved/restored.
// Movement uses the VIC frame counter; indexed branches may cross pages.
.cpu _65c02
.encoding "ascii"
#import "../asm/be6502_kernal.asm"
.file [name="brick_breaker.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE
*=$0301 "Brick Breaker"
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
    bne not_restart
    jmp restart
not_restart:
    ldx state
    bne loop
    cmp #'A'
    bne not_left
    lda paddle
    beq check_time
    dec paddle
    bra input_redraw
not_left:
    cmp #'D'
    bne check_time
    lda paddle
    cmp #13
    beq check_time
    inc paddle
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
    jsr step_ball
redraw:
    jsr draw
    jmp loop
quit:
    jsr g_stop
    rts

// Initializes board and ball. Clobbers A/X and flags C/Z/N/V.
init:
    ldx #47
    lda #1
init_bricks:
    sta bricks,x
    dex
    bpl init_bricks
    lda #6
    sta paddle
    lda #3
    sta lives
    stz score
    stz state
    lda VIC_FRAME
    sta last_frame
    jmp serve

// Restarts ball over paddle. Clobbers A, flags C/Z/N/V.
serve:
    lda paddle
    clc
    adc #1
    sta bx
    lda #12
    sta by
    lda #1
    sta dx
    lda #$FF
    sta dy
    rts

// Advances one ball step, resolving walls, bricks and paddle.
// Clobbers A/X and flags C/Z/N/V.
step_ball:
    lda bx
    clc
    adc dx
    cmp #16
    bcc x_ok
    lda dx
    bmi left_wall
    lda #$FF
    sta dx
    lda #14
    bra x_ok
left_wall:
    lda #1
    sta dx
    lda #1
x_ok:
    sta nx
    lda by
    clc
    adc dy
    cmp #$FF
    bne y_top_ok
    lda #1
    sta dy
    lda #1
y_top_ok:
    sta ny
    cmp #13
    bne check_brick
    lda nx
    sec
    sbc paddle
    cmp #3
    bcc bounce_paddle
    dec lives
    bne serve_after_loss
    lda #2
    sta state
    rts
serve_after_loss:
    jmp serve
bounce_paddle:
    lda #$FF
    sta dy
    lda #12
    sta ny
check_brick:
    lda ny
    beq commit
    cmp #4
    bcs commit
    dec
    asl
    asl
    asl
    asl
    clc
    adc nx
    tax
    lda bricks,x
    beq commit
    stz bricks,x
    inc score
    lda score
    cmp #48
    bne bounce_brick
    lda #1
    sta state
bounce_brick:
    lda dy
    eor #$FF
    inc
    sta dy
    lda by
    sta ny
commit:
    lda nx
    sta bx
    lda ny
    sta by
    rts

// Renders game and LCD. Clobbers A/X/Y and flags C/Z/N/V.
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
    adc #3
    sta VIC_CUR_Y
    stz col
draw_col:
    lda #'.'
    ldx row
    beq check_paddle
    cpx #4
    bcs check_paddle
    dex
    txa
    asl
    asl
    asl
    asl
    clc
    adc col
    tax
    lda bricks,x
    beq empty_brick
    lda #'#'
    bra check_paddle
empty_brick:
    lda #'.'
check_paddle:
    ldx row
    cpx #13
    bne check_ball
    lda col
    sec
    sbc paddle
    cmp #3
    lda #'.'
    bcs check_ball
    lda #'='
check_ball:
    ldx col
    cpx bx
    bne print_cell
    ldx row
    cpx by
    bne print_cell
    lda #'O'
print_cell:
    sta VIC_PUTCH
    inc col
    lda col
    cmp #16
    bne draw_col
    inc row
    lda row
    cmp #14
    bne draw_row
    lda state
    beq lcd
    lda #2
    sta VIC_CUR_X
    lda #19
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

game_title: .text "BRICK BREAKER" ; .byte 0
game_help: .text "A/D PADDLE  R RESTART  Q QUIT" ; .byte 0
win_text: .text "ALL BRICKS CLEARED! R OR Q" ; .byte 0
lose_text: .text "OUT OF BALLS. R OR Q" ; .byte 0
game_lcd_title: .text "BRICK BREAKER   " ; .byte 0
game_lcd_line: .text "LF:00 SCORE:00  " ; .byte 0
paddle: .byte 0
bx: .byte 0
by: .byte 0
dx: .byte 0
dy: .byte 0
nx: .byte 0
ny: .byte 0
lives: .byte 0
score: .byte 0
state: .byte 0
last_frame: .byte 0
row: .byte 0
col: .byte 0
bricks: .fill 48,0
#import "game_lcd_hw.asm"
