// ============================================================================
// be6502 ROM App Bank 2 (placed after kernal.asm, before $FFAE Jump Table)
// Hidden Easter-Egg ROM Games (no boot menu — documented in docs/):
//   1. ROM_LIFE     : 40x25 Toroidal Conway's Game of Life
//   2. ROM_SNAKE    : 40x25 16-Color Snake (WASD / Arrows)
//   3. ROM_INVADERS : 40x25 Space Invaders (4x8 aliens, bunkers, lasers)
//   4. ROM_TETRIS   : 40x25 C64 Tetris (7 pieces, rotation, line clear, score)
//
// All games save/restore ZP $20-$2F & VIC registers via APP_ENTER / APP_EXIT
// and use high RAM ($2800-$37FF) so typical BASIC programs stay intact.
// ============================================================================

// Shared non-blocking key reader: returns C=1 + uppercase key in A (arrows -> W/A/S/D)
GAME_POLL_KEY:
    jsr K_CHKKEY
    bcc GPK_NONE
    cmp #$1B
    bne GPK_CASE
    jsr K_CHKKEY
    bcc GPK_ESC         // Plain ESC
    cmp #'['
    bne GPK_NONE
    jsr K_CHRIN
    cmp #'A'
    beq GPK_W
    cmp #'B'
    beq GPK_S
    cmp #'C'
    beq GPK_D
    cmp #'D'
    beq GPK_A
    bra GPK_NONE
GPK_W:
    lda #'W'
    sec
    rts
GPK_S:
    lda #'S'
    sec
    rts
GPK_D:
    lda #'D'
    sec
    rts
GPK_A:
    lda #'A'
    sec
    rts
GPK_ESC:
    lda #$1B
    sec
    rts
GPK_CASE:
    cmp #'a'
    bcc GPK_OK
    cmp #'z'+1
    bcs GPK_OK
    and #$DF
GPK_OK:
    sec
    rts
GPK_NONE:
    clc
    rts

// Shared 16-bit decimal printer: prints ($2A/$2B) as 5 digits on VIC at ($2E, K_VIC_ROW, $2F)
GAME_DEC_LO: .byte <10000, <1000, <100, <10, <1
GAME_DEC_HI: .byte >10000, >1000, >100, >10, >1

GAME_DRAW_DEC16:
    lda $2A
    pha
    lda $2B
    pha
    ldy #$00
GDD_DIG:
    ldx #'0'
GDD_SUB:
    lda $2A
    sec
    sbc GAME_DEC_LO,y
    pha
    lda $2B
    sbc GAME_DEC_HI,y
    bcc GDD_DONE_D
    sta $2B
    pla
    sta $2A
    inx
    bra GDD_SUB
GDD_DONE_D:
    pla
    txa
    phy
    ldx $2E
    ldy $2F
    jsr K_VIC_PLOT
    inc $2E
    ply
    iny
    cpy #$05
    bcc GDD_DIG
    pla
    sta $2B
    pla
    sta $2A
    rts

// Wait X frames via K_VIC_VSYNC while polling for a key (stores latest non-zero key in $29)
GAME_DELAY_POLL:
    phx
GDP_L:
    jsr K_VIC_VSYNC
    jsr GAME_POLL_KEY
    bcc GDP_N
    sta $29
GDP_N:
    dex
    bne GDP_L
    plx
    rts

// Draw box border around (x0..x1, y0..y1) or full 40x25 border
// Simple full 40x25 border on rows 1..24, cols 0..39 in color A
GAME_DRAW_BOX:
    sta $2F
    // Top & bottom horizontal bars (row 1 and row 24)
    ldx #$01
GDB_H:
    lda #$01
    sta K_VIC_ROW
    lda #$C4            // Horizontal line (upper charset box drawing)
    ldy $2F
    jsr K_VIC_PLOT
    lda #24
    sta K_VIC_ROW
    lda #$C4
    jsr K_VIC_PLOT
    inx
    cpx #39
    bcc GDB_H
    // Left & right vertical bars (rows 2..23)
    lda #$02
    sta $2E
GDB_V:
    lda $2E
    sta K_VIC_ROW
    ldx #$00
    lda #$B3            // Vertical line
    ldy $2F
    jsr K_VIC_PLOT
    ldx #39
    lda #$B3
    jsr K_VIC_PLOT
    inc $2E
    lda $2E
    cmp #24
    bcc GDB_V
    // Corners
    lda #$01
    sta K_VIC_ROW
    ldx #$00
    lda #$DA
    ldy $2F
    jsr K_VIC_PLOT
    ldx #39
    lda #$BF
    jsr K_VIC_PLOT
    lda #24
    sta K_VIC_ROW
    ldx #$00
    lda #$C0
    jsr K_VIC_PLOT
    ldx #39
    lda #$D9
    jsr K_VIC_PLOT
    rts

// Shared SID quick-SFX trigger: Voice 1 (X=0), Voice 2 (X=7), Voice 3 (X=14)
// Input: A = freq_hi, Y = ctrl (with gate=1), X = voice offset (0/7/14)
SFX_PLAY:
    pha
    lda #$0F
    sta $4818           // Master volume = 15
    stz $4800,x         // freq lo = 0
    pla
    sta $4801,x         // freq hi
    stz $4802,x
    lda #$08
    sta $4803,x         // 50% pulse width
    lda #$04            // Fast attack (2ms), crisp decay (114ms)
    sta $4805,x
    lda #$04            // Sustain 0 (percussive one-shot!), release 114ms
    sta $4806,x
    stz $4804,x         // Reset gate so rising edge retriggers attack!
    tya
    sta $4804,x         // Trigger waveform + gate ON
    rts

// ============================================================================
// 1. ROM_LIFE: 40x25 Toroidal Conway's Game of Life
//    Grids in RAM: GRID_A = $2800 (42x27 = 1134B), GRID_B = $2D00 (1134B)
//    Controls: R=Random  G=Gliders  P=R-Pentomino  SPC=Pause  S=Step  Q=Quit
// ============================================================================
.const LF_W       = 40
.const LF_H       = 25
.const LF_STRIDE  = 42
.const LF_GRID_A  = $2800
.const LF_GRID_B  = $2D00
.const LF_LAST_R  = LF_H * LF_STRIDE        // 1050 ($041A)
.const LF_BOT_G   = (LF_H + 1) * LF_STRIDE  // 1092 ($0444)

.label LF_UP_L    = $20
.label LF_UP_H    = $21
.label LF_MID_L   = $22
.label LF_MID_H   = $23
.label LF_DN_L    = $24
.label LF_DN_H    = $25
.label LF_DST_L   = $26
.label LF_DST_H   = $27
.label LF_SCR_L   = $28
.label LF_SCR_H   = $29
.label LF_COL_L   = $2A
.label LF_COL_H   = $2B
.label LF_ROW     = $2C
.label LF_SRC_H   = $2D
.label LF_DSTB_H  = $2E
.label LF_PAUSED  = $2F

ROM_LIFE:
    jsr APP_ENTER
    // Print controls to Serial Console before turning off VIC mirror
    ldx #<STR_LF_HLP
    ldy #>STR_LF_HLP
    jsr K_PUTSTR

    lda #$06            // Blue border
    sta $4901
    stz $4902           // Black BG
    lda #$03
    sta $4908
    lda #$01            // Mode 0 (40x25), mirror & cursor OFF
    sta $4900
    jsr K_VIC_CLS

    // Upload rounded cell glyph into custom char $80 ($4C00-$4C07)
    ldx #$07
LF_GL:
    lda LF_CELL_BMP,x
    sta $4C00,x
    dex
    bpl LF_GL

    lda #>LF_GRID_A
    sta LF_SRC_H
    lda #>LF_GRID_B
    sta LF_DSTB_H
    stz LF_PAUSED
    jsr LF_SEED_RAND
    jsr LF_DRAW_ALL

LF_MAIN:
    jsr GAME_POLL_KEY
    bcc LF_TICK
    cmp #'Q'
    beq LF_QUIT
    cmp #$1B
    beq LF_QUIT
    cmp #' '
    bne LF_K1
    lda LF_PAUSED
    eor #$01
    sta LF_PAUSED
    bra LF_MAIN
LF_K1:
    cmp #'R'
    bne LF_K2
    jsr LF_SEED_RAND
    jsr LF_DRAW_ALL
    bra LF_MAIN
LF_K2:
    cmp #'G'
    bne LF_K3
    ldx #<LF_PAT_GLID
    ldy #>LF_PAT_GLID
    jsr LF_LOAD_PAT
    jsr LF_DRAW_ALL
    bra LF_MAIN
LF_K3:
    cmp #'P'
    bne LF_K4
    ldx #<LF_PAT_RPEN
    ldy #>LF_PAT_RPEN
    jsr LF_LOAD_PAT
    jsr LF_DRAW_ALL
    bra LF_MAIN
LF_K4:
    cmp #'S'
    bne LF_TICK
    jsr LF_STEP
    bra LF_MAIN

LF_TICK:
    lda LF_PAUSED
    bne LF_MAIN
    jsr K_VIC_VSYNC
    jsr LF_STEP
    bra LF_MAIN

LF_QUIT:
    lda #$03            // Restore upper-128 ROM charset
    sta $4907
    jmp APP_EXIT

LF_COPY_GHOSTS:
    // Top ghost (row 0) <- row 25 (LF_LAST_R)
    stz LF_UP_L
    lda LF_SRC_H
    sta LF_UP_H
    lda #<LF_LAST_R
    sta LF_MID_L
    lda LF_SRC_H
    clc
    adc #>LF_LAST_R
    sta LF_MID_H
    ldy #LF_W
LF_CG1:
    lda (LF_MID_L),y
    sta (LF_UP_L),y
    dey
    bne LF_CG1
    // Bottom ghost (row 26) <- row 1 (offset 42)
    lda #LF_STRIDE
    sta LF_UP_L
    lda LF_SRC_H
    sta LF_UP_H
    lda #<LF_BOT_G
    sta LF_MID_L
    lda LF_SRC_H
    clc
    adc #>LF_BOT_G
    sta LF_MID_H
    ldy #LF_W
LF_CG2:
    lda (LF_UP_L),y
    sta (LF_MID_L),y
    dey
    bne LF_CG2
    // Left/Right ghosts for all 27 rows
    stz LF_MID_L
    lda LF_SRC_H
    sta LF_MID_H
    lda #(LF_H + 2)
    sta LF_ROW
LF_CG3:
    ldy #LF_W
    lda (LF_MID_L),y
    ldy #$00
    sta (LF_MID_L),y
    ldy #$01
    lda (LF_MID_L),y
    ldy #(LF_W + 1)
    sta (LF_MID_L),y
    clc
    lda LF_MID_L
    adc #LF_STRIDE
    sta LF_MID_L
    bcc LF_CG4
    inc LF_MID_H
LF_CG4:
    dec LF_ROW
    bne LF_CG3
    rts

LF_STEP:
    jsr LF_COPY_GHOSTS
    stz LF_UP_L
    lda LF_SRC_H
    sta LF_UP_H
    lda #LF_STRIDE
    sta LF_MID_L
    sta LF_DST_L
    lda LF_SRC_H
    sta LF_MID_H
    lda LF_DSTB_H
    sta LF_DST_H
    lda #(LF_STRIDE * 2)
    sta LF_DN_L
    lda LF_SRC_H
    sta LF_DN_H
    // VIC pointers start at $3FFF/$43FF so Y=1..40 maps directly to cols 0..39
    lda #$FF
    sta LF_SCR_L
    lda #$3F
    sta LF_SCR_H
    lda #$FF
    sta LF_COL_L
    lda #$43
    sta LF_COL_H
    lda #LF_H
    sta LF_ROW
LF_SR:
    ldy #$00
LF_SC:
    clc
    lda (LF_UP_L),y
    adc (LF_MID_L),y
    adc (LF_DN_L),y
    iny
    adc (LF_UP_L),y
    adc (LF_DN_L),y
    iny
    adc (LF_UP_L),y
    adc (LF_MID_L),y
    adc (LF_DN_L),y
    dey                 // Y = current col (1..40)
    cmp #$03
    beq LF_ALIVE
    cmp #$02
    bne LF_DEAD
    lda (LF_MID_L),y
    beq LF_DEAD
LF_ALIVE:
    lda #$01
    sta (LF_DST_L),y
    lda (LF_MID_L),y
    bne LF_SURV
    lda #$80
    sta (LF_SCR_L),y
    lda #$0D            // Newborn bright green
    sta (LF_COL_L),y
    bra LF_NC
LF_SURV:
    lda #$03            // Surviving cyan
    sta (LF_COL_L),y
    bra LF_NC
LF_DEAD:
    lda #$00
    sta (LF_DST_L),y
    lda (LF_MID_L),y
    beq LF_NC
    lda #$20
    sta (LF_SCR_L),y
    lda #$00
    sta (LF_COL_L),y
LF_NC:
    cpy #LF_W
    bcc LF_SC
    // Advance pointers to next row
    lda LF_MID_L
    sta LF_UP_L
    lda LF_MID_H
    sta LF_UP_H
    lda LF_DN_L
    sta LF_MID_L
    lda LF_DN_H
    sta LF_MID_H
    clc
    lda LF_DN_L
    adc #LF_STRIDE
    sta LF_DN_L
    bcc LF_A1
    inc LF_DN_H
LF_A1:
    clc
    lda LF_DST_L
    adc #LF_STRIDE
    sta LF_DST_L
    bcc LF_A2
    inc LF_DST_H
LF_A2:
    clc
    lda LF_SCR_L
    adc #LF_W
    sta LF_SCR_L
    bcc LF_A3
    inc LF_SCR_H
LF_A3:
    clc
    lda LF_COL_L
    adc #LF_W
    sta LF_COL_L
    bcc LF_A4
    inc LF_COL_H
LF_A4:
    dec LF_ROW
    beq !sr_dn+
    jmp LF_SR
!sr_dn:
    // Swap source & dest grid pages
    lda LF_SRC_H
    ldx LF_DSTB_H
    stx LF_SRC_H
    sta LF_DSTB_H
    rts

LF_DRAW_ALL:
    lda #LF_STRIDE
    sta LF_MID_L
    lda LF_SRC_H
    sta LF_MID_H
    lda #$FF
    sta LF_SCR_L
    lda #$3F
    sta LF_SCR_H
    lda #$FF
    sta LF_COL_L
    lda #$43
    sta LF_COL_H
    lda #LF_H
    sta LF_ROW
LF_DR:
    ldy #LF_W
LF_DC:
    lda (LF_MID_L),y
    beq LF_DD
    lda #$80
    sta (LF_SCR_L),y
    lda #$0D
    sta (LF_COL_L),y
    bra LF_DN
LF_DD:
    lda #$20
    sta (LF_SCR_L),y
    lda #$00
    sta (LF_COL_L),y
LF_DN:
    dey
    bne LF_DC
    clc
    lda LF_MID_L
    adc #LF_STRIDE
    sta LF_MID_L
    bcc LF_D1
    inc LF_MID_H
LF_D1:
    clc
    lda LF_SCR_L
    adc #LF_W
    sta LF_SCR_L
    bcc LF_D2
    inc LF_SCR_H
LF_D2:
    clc
    lda LF_COL_L
    adc #LF_W
    sta LF_COL_L
    bcc LF_D3
    inc LF_COL_H
LF_D3:
    dec LF_ROW
    bne LF_DR
    rts

LF_CLEAR_GRID:
    stz LF_MID_L
    lda LF_SRC_H
    sta LF_MID_H
    ldx #$05            // 5 pages (1280 B > 1134 B)
    lda #$00
    ldy #$00
LF_CL:
    sta (LF_MID_L),y
    iny
    bne LF_CL
    inc LF_MID_H
    dex
    bne LF_CL
    rts

LF_SEED_RAND:
    jsr LF_CLEAR_GRID
    lda #LF_STRIDE
    sta LF_MID_L
    lda LF_SRC_H
    sta LF_MID_H
    lda #LF_H
    sta LF_ROW
LF_SR1:
    ldy #LF_W
LF_SR2:
    jsr K_RAND16
    cmp #$48            // ~28% density
    bcs LF_SR3
    lda #$01
    bra LF_SR4
LF_SR3:
    lda #$00
LF_SR4:
    sta (LF_MID_L),y
    dey
    bne LF_SR2
    clc
    lda LF_MID_L
    adc #LF_STRIDE
    sta LF_MID_L
    bcc LF_SR5
    inc LF_MID_H
LF_SR5:
    dec LF_ROW
    bne LF_SR1
    rts

// Load (col, row) pattern terminated by $FF at X(lo)/Y(hi)
LF_LOAD_PAT:
    stx LF_UP_L
    sty LF_UP_H
    jsr LF_CLEAR_GRID
    ldy #$00
LF_LP1:
    lda (LF_UP_L),y
    cmp #$FF
    beq LF_LPD
    sta LF_ROW          // col (1..40)
    iny
    lda (LF_UP_L),y     // row (1..25)
    iny
    phy
    tax
    stz LF_MID_L
    lda LF_SRC_H
    sta LF_MID_H
LF_LP2:
    clc
    lda LF_MID_L
    adc #LF_STRIDE
    sta LF_MID_L
    bcc LF_LP3
    inc LF_MID_H
LF_LP3:
    dex
    bne LF_LP2
    ldy LF_ROW
    lda #$01
    sta (LF_MID_L),y
    ply
    bra LF_LP1
LF_LPD:
    rts

LF_CELL_BMP:
    .byte $3C, $7E, $FF, $FF, $FF, $FF, $7E, $3C
LF_PAT_GLID:
    .byte 5,3, 6,4, 4,5, 5,5, 6,5
    .byte 20,10, 21,11, 19,12, 20,12, 21,12
    .byte 32,18, 33,19, 31,20, 32,20, 33,20, $FF
LF_PAT_RPEN:
    .byte 20,11, 21,11, 19,12, 20,12, 20,13, $FF
STR_LF_HLP:
    .byte $0D, $0A
    .text "LIFE 40X25: [R]AND [G]LIDER [P]ENT [SPC]PAUSE [S]TEP [Q]UIT"
    .byte $0D, $0A, 0

// ============================================================================
// 2. ROM_SNAKE: 40x25 16-Color Snake
//    Ring buffer in RAM: $3000-$31FF = X (512B), $3200-$33FF = Y (512B)
//    ZP: $20=head_lo, $21=head_hi(0..1), $22=tail_lo, $23=tail_hi(0..1),
//        $24=dir(0=R,1=D,2=L,3=U), $25=hx, $26=hy, $27=fx, $28=fy,
//        $29=key, $2A/$2B=score, $2C=grow, $2D=speed
// ============================================================================
.const SNK_XBUF = $3000  // 2 pages ($3000-$31FF)
.const SNK_YBUF = $3200  // 2 pages ($3200-$33FF)

ROM_SNAKE:
    jsr APP_ENTER
SNK_RESTART:
    lda #$05            // Green border
    sta $4901
    stz $4902           // Black BG
    lda #$0D
    sta $4908
    lda #$01            // Mode 0 (40x25)
    sta $4900
    jsr K_VIC_CLS

    // HUD Row 0
    stz K_VIC_ROW
    lda #$01
    sta $2E
    lda #$07
    sta $2F
    lda #<STR_SNK_HUD
    sta $2C
    lda #>STR_SNK_HUD
    sta $2D
    jsr APP_DRAW_STR

    lda #$0E            // Light blue border box
    jsr GAME_DRAW_BOX

    // Initialize snake of length 4 at (20, 12) moving right
    stz $20             // head idx lo = 3
    stz $21             // head idx hi = 0
    stz $22             // tail idx lo = 0
    stz $23             // tail idx hi = 0
    stz $24             // dir = 0 (Right)
    stz $2A             // score lo
    stz $2B             // score hi
    stz $2C             // grow counter
    lda #$07            // frame delay (speed)
    sta $2D

    ldx #$00
SNK_INIT_S:
    txa
    clc
    adc #17
    sta SNK_XBUF,x
    lda #12
    sta SNK_YBUF,x
    sta K_VIC_ROW
    phx
    tax
    lda SNK_XBUF,x
    // Simpler: compute col = 17 + X
    plx
    phx
    txa
    clc
    adc #17
    tax
    lda #$09            // Circle body glyph
    ldy #$05            // Green
    jsr K_VIC_PLOT
    plx
    inx
    cpx #$04
    bcc SNK_INIT_S

    lda #$03
    sta $20             // head = 3
    lda #20
    sta $25             // hx = 20
    lda #12
    sta $26             // hy = 12
    // Draw head
    lda #12
    sta K_VIC_ROW
    ldx #20
    lda #$02            // Filled smiley head
    ldy #$0D            // Bright green
    jsr K_VIC_PLOT

    jsr SNK_DRAW_SCORE
    jsr SNK_SPAWN_FOOD

SNK_LOOP:
    stz $29
    ldx $2D
    jsr GAME_DELAY_POLL
    lda $29
    beq SNK_MOVE
    cmp #'Q'
    bne !nq+
    jmp SNK_QUIT
!nq:
    cmp #$1B
    bne !ne+
    jmp SNK_QUIT
!ne:
    cmp #'W'
    bne SNK_KD
    lda $24
    cmp #$01            // Don't reverse into self
    beq SNK_MOVE
    lda #$03
    sta $24
    bra SNK_MOVE
SNK_KD:
    cmp #'S'
    bne SNK_KL
    lda $24
    cmp #$03
    beq SNK_MOVE
    lda #$01
    sta $24
    bra SNK_MOVE
SNK_KL:
    cmp #'A'
    bne SNK_KR
    lda $24
    beq SNK_MOVE
    lda #$02
    sta $24
    bra SNK_MOVE
SNK_KR:
    cmp #'D'
    bne SNK_MOVE
    lda $24
    cmp #$02
    beq SNK_MOVE
    stz $24

SNK_MOVE:
    // Turn old head into body segment
    lda $26
    sta K_VIC_ROW
    ldx $25
    lda #$09
    ldy #$05
    jsr K_VIC_PLOT

    // Advance (hx, hy) according to dir ($24)
    lda $24
    beq SNK_MR
    cmp #$01
    beq SNK_MD
    cmp #$02
    beq SNK_ML
    dec $26             // Up
    bra SNK_CHK
SNK_MR:
    inc $25
    bra SNK_CHK
SNK_MD:
    inc $26
    bra SNK_CHK
SNK_ML:
    dec $25

SNK_CHK:
    // Wall collision: col 1..38, row 2..23
    lda $25
    beq SNK_JDEAD
    cmp #39
    bcs SNK_JDEAD
    lda $26
    cmp #$02
    bcc SNK_JDEAD
    cmp #24
    bcs SNK_JDEAD

    // Read VIC Screen RAM at new (hx, hy) to detect self-collision or food!
    ldx $26
    clc
    lda $25
    adc K_ROW_LO,x
    sta $2E
    lda K_ROW_HI,x
    adc #$40
    sta $2F
    lda ($2E)
    cmp #$09            // Hit snake body!
    bne SNK_CHK_F
SNK_JDEAD:
    jmp SNK_DEAD
SNK_CHK_F:
    cmp #$03            // Ate apple/heart!
    bne SNK_NO_EAT

    // Ate food: grow by 2, score += 10, speed up slightly
    inc $2C
    inc $2C
    clc
    lda $2A
    adc #10
    sta $2A
    bcc SNK_SC1
    inc $2B
SNK_SC1:
    lda $2D
    cmp #$03
    bcc SNK_SC2
    lda $2A
    and #$3F
    bne SNK_SC2
    dec $2D
SNK_SC2:
    // Happy apple-eat chirp on SID Voice 1
    ldx #$00
    lda #$28            // Bright chirp (~600 Hz)
    ldy #$41            // Pulse gate ON
    jsr SFX_PLAY
    jsr SNK_DRAW_SCORE
    jsr SNK_SPAWN_FOOD
    bra SNK_PUSH_HEAD

SNK_NO_EAT:
    lda $2C
    beq SNK_POP_TAIL
    dec $2C
    bra SNK_PUSH_HEAD

SNK_POP_TAIL:
    // Erase tail segment from VIC & advance tail index (mod 512)
    lda $22
    sta $2E
    lda $23
    clc
    adc #>SNK_XBUF
    sta $2F
    lda ($2E)
    tax                 // tail X
    lda $23
    clc
    adc #>SNK_YBUF
    sta $2F
    lda ($2E)
    sta K_VIC_ROW       // tail Y
    lda #' '
    ldy #$00
    jsr K_VIC_PLOT
    inc $22
    bne SNK_PUSH_HEAD
    lda $23
    eor #$01
    sta $23

SNK_PUSH_HEAD:
    inc $20
    bne SNK_PH1
    lda $21
    eor #$01
    sta $21
SNK_PH1:
    lda $20
    sta $2E
    lda $21
    clc
    adc #>SNK_XBUF
    sta $2F
    lda $25
    sta ($2E)
    lda $21
    clc
    adc #>SNK_YBUF
    sta $2F
    lda $26
    sta ($2E)
    // Draw new head
    lda $26
    sta K_VIC_ROW
    ldx $25
    lda #$02
    ldy #$0D
    jsr K_VIC_PLOT
    jmp SNK_LOOP

SNK_DEAD:
    ldx #$00
    lda #$06            // Low Game Over buzz
    ldy #$21            // Sawtooth
    jsr SFX_PLAY
    lda #12
    sta K_VIC_ROW
    lda #9
    sta $2E
    lda #$0A            // Light red
    sta $2F
    lda #<STR_GAMEOVER
    sta $2C
    lda #>STR_GAMEOVER
    sta $2D
    jsr APP_DRAW_STR
SNK_OVER_W:
    jsr K_CHRIN
    and #$DF
    cmp #'R'
    bne SNK_OQ
    jmp SNK_RESTART
SNK_OQ:
    cmp #'Q'
    bne SNK_OVER_W
SNK_QUIT:
    jmp APP_EXIT

SNK_DRAW_SCORE:
    stz K_VIC_ROW
    lda #14
    sta $2E
    lda #$01
    sta $2F
    jmp GAME_DRAW_DEC16

SNK_SPAWN_FOOD:
    jsr K_RAND16
    and #$3F
    cmp #37
    bcs SNK_SPAWN_FOOD
    inc                 // 1..37
    sta $27
SNK_SF_Y:
    jsr K_RAND16
    and #$1F
    cmp #21
    bcs SNK_SF_Y
    clc
    adc #$02            // 2..22
    sta $28
    // Verify cell is empty space
    tax
    clc
    lda $27
    adc K_ROW_LO,x
    sta $2E
    lda K_ROW_HI,x
    adc #$40
    sta $2F
    lda ($2E)
    cmp #' '
    bne SNK_SPAWN_FOOD
    lda $28
    sta K_VIC_ROW
    ldx $27
    lda #$03            // Heart/apple glyph
    ldy #$0A            // Light red
    jmp K_VIC_PLOT

STR_SNK_HUD:
    .text "SNAKE  SCORE:00000   WASD/ARROWS Q:QUIT"
    .byte 0
STR_GAMEOVER:
    .text "GAME OVER! [R]ESTART [Q]UIT"
    .byte 0

// ============================================================================
// 3. ROM_INVADERS: 40x25 Space Invaders
//    RAM $3000-$301F: 32 aliens (4 rows x 8 cols, 1=alive, 0=dead)
//    RAM $3020-$302F: 4 bunkers x 4 cells (HP 0..3)
//    RAM $3030-$303B: game vars (px, bx, by, ex, ey, ax, ay, adir, tick, lives, alive, anim)
// ============================================================================
.const INV_ALIENS = $3000  // 32 bytes
.const INV_PX     = $3030  // Player X (2..37)
.const INV_BX     = $3031  // Player laser X
.const INV_BY     = $3032  // Player laser Y (0 = inactive)
.const INV_EX     = $3033  // Enemy bomb X
.const INV_EY     = $3034  // Enemy bomb Y (0 = inactive)
.const INV_AX     = $3035  // Fleet left X (1..15)
.const INV_AY     = $3036  // Fleet top Y (3..17)
.const INV_ADIR   = $3037  // Fleet dir: 1 = right, $FF = left
.const INV_TICK   = $3038  // Fleet step countdown
.const INV_SPEED  = $3039  // Frames per fleet step
.const INV_LIVES  = $303A  // Lives (3)
.const INV_ALIVE  = $303B  // Remaining aliens (32)
.const INV_ANIM   = $303C  // Animation toggle (0/1)

ROM_INVADERS:
    jsr APP_ENTER
INV_NEWGAME:
    lda #$00
    sta $4901           // Black border (deep space)
    sta $4902           // Black BG
    lda #$01
    sta $4908
    lda #$01            // Mode 0 (40x25)
    sta $4900
    stz $2A             // score lo
    stz $2B             // score hi
    lda #$03
    sta INV_LIVES
    lda #18
    sta INV_SPEED

INV_NEWWAVE:
    jsr K_VIC_CLS
    // HUD Row 0
    stz K_VIC_ROW
    lda #$01
    sta $2E
    lda #$07
    sta $2F
    lda #<STR_INV_HUD
    sta $2C
    lda #>STR_INV_HUD
    sta $2D
    jsr APP_DRAW_STR

    // Init 32 aliens alive
    ldx #31
    lda #$01
INV_IA:
    sta INV_ALIENS,x
    dex
    bpl INV_IA
    lda #32
    sta INV_ALIVE
    lda #$04
    sta INV_AX
    lda #$03
    sta INV_AY
    lda #$01
    sta INV_ADIR
    lda INV_SPEED
    sta INV_TICK
    lda #19
    sta INV_PX
    stz INV_BY
    stz INV_EY
    stz INV_ANIM

    // Draw 4 green bunkers on row 20 at cols 5, 14, 23, 32 (3 blocks each)
    lda #20
    sta K_VIC_ROW
    ldx #$00
INV_BK_L:
    lda INV_BK_POS,x
    sta $20
    phx
    ldx $20
    ldy #$05            // Green
    lda #$B2            // Shaded block
    jsr K_VIC_PLOT
    inx
    jsr K_VIC_PLOT
    inx
    jsr K_VIC_PLOT
    plx
    inx
    cpx #$04
    bcc INV_BK_L

    jsr INV_HUD_UPD
    jsr INV_DRAW_FLEET
    jsr INV_DRAW_PLAYER

INV_LOOP:
    jsr K_VIC_VSYNC
    jsr K_VIC_VSYNC     // 30 FPS game tick

    // Poll player input
    jsr GAME_POLL_KEY
    bcc INV_UPD_LASER
    cmp #'Q'
    bne !iq+
    jmp INV_QUIT
!iq:
    cmp #$1B
    bne !ie+
    jmp INV_QUIT
!ie:
    cmp #'A'
    bne INV_KR
    lda INV_PX
    cmp #$02
    bcc INV_UPD_LASER
    jsr INV_ERASE_PLAYER
    dec INV_PX
    jsr INV_DRAW_PLAYER
    bra INV_UPD_LASER
INV_KR:
    cmp #'D'
    bne INV_KF
    lda INV_PX
    cmp #37
    bcs INV_UPD_LASER
    jsr INV_ERASE_PLAYER
    inc INV_PX
    jsr INV_DRAW_PLAYER
    bra INV_UPD_LASER
INV_KF:
    cmp #' '
    beq INV_FIRE
    cmp #'W'
    bne INV_UPD_LASER
INV_FIRE:
    lda INV_BY
    bne INV_UPD_LASER   // Only 1 laser on screen at once
    lda INV_PX
    sta INV_BX
    lda #21
    sta INV_BY
    // Laser pew on SID Voice 1
    ldx #$00
    lda #$34
    ldy #$21            // Crisp sawtooth pew
    jsr SFX_PLAY

INV_UPD_LASER:
    lda INV_BY
    beq INV_UPD_BOMB
    // Erase old laser
    sta K_VIC_ROW
    ldx INV_BX
    lda #' '
    ldy #$00
    jsr K_VIC_PLOT
    dec INV_BY
    lda INV_BY
    cmp #$02
    bcc INV_LASER_OFF
    // Check if laser hit bunker or alien
    jsr INV_CHECK_HIT
    bcs INV_LASER_OFF
    // Draw laser
    lda INV_BY
    sta K_VIC_ROW
    ldx INV_BX
    lda #'|'
    ldy #$07            // Yellow laser
    jsr K_VIC_PLOT
    bra INV_UPD_BOMB
INV_LASER_OFF:
    stz INV_BY

INV_UPD_BOMB:
    lda INV_EY
    bne INV_BOMB_MV
    // Randomly spawn enemy bomb from a living alien
    jsr K_RAND16
    cmp #32
    bcc !ib1+
    jmp INV_UPD_FLEET
!ib1:
    tax
    lda INV_ALIENS,x
    bne !ib2+
    jmp INV_UPD_FLEET
!ib2:
    // col = INV_AX + (X & 7)*3, row = INV_AY + (X >> 3)*2 + 1
    txa
    and #$07
    sta $20
    asl
    clc
    adc $20
    adc INV_AX
    sta INV_EX
    txa
    lsr
    lsr
    lsr
    asl
    clc
    adc INV_AY
    inc
    sta INV_EY
    jmp INV_UPD_FLEET

INV_BOMB_MV:
    // Erase old bomb
    sta K_VIC_ROW
    ldx INV_EX
    lda #' '
    ldy #$00
    jsr K_VIC_PLOT
    inc INV_EY
    lda INV_EY
    cmp #23
    bcs INV_BOMB_OFF
    // Check player hit (row 22, X within px-1..px+1)
    cmp #22
    bne INV_BOMB_BK
    lda INV_EX
    sec
    sbc INV_PX
    clc
    adc #$01
    cmp #$03
    bcc INV_HIT_PLAYER
INV_BOMB_BK:
    // Check bunker hit on row 20
    lda INV_EY
    cmp #20
    bne INV_BOMB_DRW
    ldx #20
    clc
    lda INV_EX
    adc K_ROW_LO,x
    sta $2E
    lda K_ROW_HI,x
    adc #$40
    sta $2F
    lda ($2E)
    cmp #' '
    beq INV_BOMB_DRW
    // Damage bunker cell
    lda #' '
    sta ($2E)
    bra INV_BOMB_OFF
INV_BOMB_DRW:
    lda INV_EY
    sta K_VIC_ROW
    ldx INV_EX
    lda #'!'
    ldy #$0A            // Light red bomb
    jsr K_VIC_PLOT
    bra INV_UPD_FLEET
INV_BOMB_OFF:
    stz INV_EY
    bra INV_UPD_FLEET

INV_HIT_PLAYER:
    stz INV_EY
    // Player explosion noise on SID Voice 3
    ldx #14
    lda #$0C
    ldy #$81            // Noise burst
    jsr SFX_PLAY
    dec INV_LIVES
    jsr INV_HUD_UPD
    lda INV_LIVES
    bne !il+
    jmp INV_OVER
!il:
    jsr INV_DRAW_PLAYER

INV_UPD_FLEET:
    // Check wave clear
    lda INV_ALIVE
    bne INV_FL_T
    // Speed up next wave!
    lda INV_SPEED
    cmp #$05
    bcc INV_NW
    sec
    sbc #$02
    sta INV_SPEED
INV_NW:
    jmp INV_NEWWAVE

INV_FL_T:
    dec INV_TICK
    beq !it_go+
    jmp INV_LOOP
!it_go:
    lda INV_SPEED
    sta INV_TICK

    jsr INV_ERASE_FLEET
    lda INV_ANIM
    eor #$01
    sta INV_ANIM

    // Move fleet horizontally, drop & reverse at edges (AX 1..15)
    lda INV_AX
    clc
    adc INV_ADIR
    cmp #$01
    bcc INV_DROP
    cmp #16
    bcs INV_DROP
    sta INV_AX
    bra INV_FL_DRW
INV_DROP:
    lda INV_ADIR
    eor #$FE            // Negate +1 <-> -1 ($01 <-> $FF)
    sta INV_ADIR
    inc INV_AY
    lda INV_AY
    cmp #14
    bcs INV_OVER        // Aliens reached bunkers!
INV_FL_DRW:
    jsr INV_DRAW_FLEET
    // Classic alternating Space Invaders bass thump on SID Voice 2
    ldx #$07
    lda INV_ANIM
    bne !b1+
    lda #$07            // Low note A
    bra !b2+
!b1:
    lda #$06            // Low note B
!b2:
    ldy #$11            // Triangle bass thump
    jsr SFX_PLAY
    jmp INV_LOOP

INV_OVER:
    lda #12
    sta K_VIC_ROW
    lda #7
    sta $2E
    lda #$0A
    sta $2F
    lda #<STR_GAMEOVER
    sta $2C
    lda #>STR_GAMEOVER
    sta $2D
    jsr APP_DRAW_STR
INV_OW:
    jsr K_CHRIN
    and #$DF
    cmp #'R'
    bne INV_OQ
    jmp INV_NEWGAME
INV_OQ:
    cmp #'Q'
    bne INV_OW
INV_QUIT:
    jmp APP_EXIT

INV_ERASE_PLAYER:
    lda #22
    sta K_VIC_ROW
    ldx INV_PX
    dex
    lda #' '
    ldy #$00
    jsr K_VIC_PLOT
    inx
    jsr K_VIC_PLOT
    inx
    jmp K_VIC_PLOT

INV_DRAW_PLAYER:
    lda #22
    sta K_VIC_ROW
    ldx INV_PX
    dex
    lda #'/'
    ldy #$0D            // Bright green cannon
    jsr K_VIC_PLOT
    inx
    lda #$1E            // Up-triangle cannon barrel (or '^')
    lda #'A'
    jsr K_VIC_PLOT
    inx
    lda #$5C            // '\'
    jmp K_VIC_PLOT

INV_ERASE_FLEET:
    lda #$00            // 0 = erase mode
    sta $22
    stz $23
    bra INV_FL_COMMON

INV_DRAW_FLEET:
    lda #$01
    sta $22             // non-zero = draw mode
INV_FL_COMMON:
    ldx #$00            // alien index 0..31
INV_FC_L:
    lda INV_ALIENS,x
    beq INV_FC_N
    phx
    // row = INV_AY + (X >> 3) * 2
    txa
    lsr
    lsr
    lsr
    tay                 // Y = alien row 0..3
    asl
    clc
    adc INV_AY
    sta K_VIC_ROW
    // col = INV_AX + (X & 7) * 3
    txa
    and #$07
    sta $20
    asl
    clc
    adc $20
    adc INV_AX
    tax                 // X = screen col
    lda $22
    beq INV_FC_ER
    lda INV_ROW_COL,y
    tay                 // Y = row color
    lda INV_ANIM
    beq INV_FC_F0
    lda #$0F            // Frame 1: star/bug glyph
    bra INV_FC_PL
INV_FC_F0:
    lda #$02            // Frame 0: alien face glyph
    bra INV_FC_PL
INV_FC_ER:
    lda #' '
    ldy #$00
INV_FC_PL:
    jsr K_VIC_PLOT
    inx
    jsr K_VIC_PLOT
    plx
INV_FC_N:
    inx
    cpx #32
    bcc INV_FC_L
    rts

// Check if player laser (INV_BX, INV_BY) hits bunker or any alive alien -> C=1 if hit
INV_CHECK_HIT:
    // Check bunker on row 20
    lda INV_BY
    cmp #20
    bne ICH_ALIEN
    ldx #20
    clc
    lda INV_BX
    adc K_ROW_LO,x
    sta $2E
    lda K_ROW_HI,x
    adc #$40
    sta $2F
    lda ($2E)
    cmp #' '
    beq ICH_ALIEN
    lda #' '
    sta ($2E)
    sec
    rts
ICH_ALIEN:
    ldx #$00
ICH_L:
    lda INV_ALIENS,x
    beq ICH_N
    // Alien row = INV_AY + (X >> 3)*2
    txa
    lsr
    lsr
    lsr
    asl
    clc
    adc INV_AY
    cmp INV_BY
    bne ICH_N
    // Alien col = INV_AX + (X & 7)*3 (2 chars wide!)
    txa
    and #$07
    sta $20
    asl
    clc
    adc $20
    adc INV_AX
    sta $21
    lda INV_BX
    sec
    sbc $21
    cmp #$02
    bcs ICH_N
    // HIT! Kill alien X, erase its 2 chars, score += 20
    stz INV_ALIENS,x
    dec INV_ALIVE
    // Alien explosion crunch on SID Voice 3
    phx
    ldx #14
    lda #$18
    ldy #$81            // Noise burst
    jsr SFX_PLAY
    plx
    lda INV_BY
    sta K_VIC_ROW
    ldx $21
    lda #' '
    ldy #$00
    jsr K_VIC_PLOT
    inx
    jsr K_VIC_PLOT
    clc
    lda $2A
    adc #20
    sta $2A
    bcc ICH_S
    inc $2B
ICH_S:
    jsr INV_HUD_UPD
    sec
    rts
ICH_N:
    inx
    cpx #32
    bcc ICH_L
    clc
    rts

INV_HUD_UPD:
    stz K_VIC_ROW
    lda #16
    sta $2E
    lda #$01
    sta $2F
    jsr GAME_DRAW_DEC16
    lda #30
    sta $2E
    lda INV_LIVES
    ora #'0'
    ldx $2E
    ldy #$0D
    jmp K_VIC_PLOT

INV_BK_POS:  .byte 5, 14, 23, 32
INV_ROW_COL: .byte $0A, $07, $0D, $03  // LtRed, Yellow, LtGreen, Cyan
STR_INV_HUD:
    .text "INVADERS SCORE:00000   LIVES:3  Q:QUIT"
    .byte 0

// ============================================================================
// 4. ROM_TETRIS: 40x25 C64 Tetris (10x20 well, 7 pieces, rotation, line clear)
//    RAM $3000-$30C7: 10x20 board (0 = empty, 1..15 = C64 color of locked cell)
//    RAM $30D0-$30DF: game state (cur_type, cur_rot, cur_x, cur_y, next_type,
//                     drop_tick, drop_spd, lines_lo, lines_hi)
// ============================================================================
.const TET_BOARD = $3000  // 200 bytes (row 0..19, col 0..9)
.const TET_TYPE  = $30D0  // 0..6
.const TET_ROT   = $30D1  // 0..3
.const TET_X     = $30D2  // signed col (-2..9)
.const TET_Y     = $30D3  // signed row (0..19)
.const TET_NEXT  = $30D4  // next piece 0..6
.const TET_TICK  = $30D5
.const TET_SPD   = $30D6
.const TET_LINES = $30D7

ROM_TETRIS:
    jsr APP_ENTER
TET_NEWGAME:
    lda #$04            // Purple border
    sta $4901
    stz $4902           // Black BG
    lda #$01
    sta $4908
    lda #$01            // Mode 0 (40x25)
    sta $4900
    jsr K_VIC_CLS

    // Clear 200-byte board
    ldx #199
    lda #$00
TET_CLB:
    sta TET_BOARD,x
    dex
    bpl TET_CLB

    stz $2A             // Score lo
    stz $2B             // Score hi
    stz TET_LINES
    lda #24
    sta TET_SPD
    sta TET_TICK

    // Draw well border (playfield cols 6..25 = 10 cells * 2 chars wide, rows 2..21)
    lda #$02
    sta $20
TET_WB:
    lda $20
    sta K_VIC_ROW
    ldx #$05
    lda #$B3
    ldy #$0E
    jsr K_VIC_PLOT
    ldx #26
    lda #$B3
    jsr K_VIC_PLOT
    inc $20
    lda $20
    cmp #22
    bcc TET_WB
    lda #22
    sta K_VIC_ROW
    ldx #$05
    lda #$C0
    ldy #$0E
    jsr K_VIC_PLOT
    ldx #$06
TET_BOT:
    lda #$C4
    jsr K_VIC_PLOT
    inx
    cpx #26
    bcc TET_BOT
    lda #$D9
    jsr K_VIC_PLOT

    // Side HUD (cols 28..39)
    lda #$02
    sta K_VIC_ROW
    lda #28
    sta $2E
    lda #$07
    sta $2F
    lda #<STR_TET_T
    sta $2C
    lda #>STR_TET_T
    sta $2D
    jsr APP_DRAW_STR

    lda #$05
    sta K_VIC_ROW
    lda #28
    sta $2E
    lda #$0F
    sta $2F
    lda #<STR_TET_SC
    sta $2C
    lda #>STR_TET_SC
    sta $2D
    jsr APP_DRAW_STR

    lda #$08
    sta K_VIC_ROW
    lda #28
    sta $2E
    lda #<STR_TET_LN
    sta $2C
    lda #>STR_TET_LN
    sta $2D
    jsr APP_DRAW_STR

    lda #12
    sta K_VIC_ROW
    lda #28
    sta $2E
    lda #$03
    sta $2F
    lda #<STR_TET_H1
    sta $2C
    lda #>STR_TET_H1
    sta $2D
    jsr APP_DRAW_STR
    lda #13
    sta K_VIC_ROW
    lda #28
    sta $2E
    lda #<STR_TET_H2
    sta $2C
    lda #>STR_TET_H2
    sta $2D
    jsr APP_DRAW_STR
    lda #14
    sta K_VIC_ROW
    lda #28
    sta $2E
    lda #<STR_TET_H3
    sta $2C
    lda #>STR_TET_H3
    sta $2D
    jsr APP_DRAW_STR

    jsr TET_RAND7
    sta TET_NEXT
    jsr TET_UPD_HUD
    jsr TET_SPAWN
    bcc !t0+
    jmp TET_OVER
!t0:

TET_LOOP:
    jsr K_VIC_VSYNC
    jsr GAME_POLL_KEY
    bcs !tk+
    jmp TET_GRAV
!tk:
    cmp #'Q'
    bne !tq+
    jmp TET_QUIT
!tq:
    cmp #$1B
    bne !te+
    jmp TET_QUIT
!te:
    cmp #'A'
    bne TET_KR
    // Move left
    jsr TET_ERASE_CUR
    dec TET_X
    jsr TET_FITS
    bcc TET_MV_OK
    inc TET_X
    bra TET_MV_OK
TET_KR:
    cmp #'D'
    bne TET_KW
    jsr TET_ERASE_CUR
    inc TET_X
    jsr TET_FITS
    bcc TET_MV_OK
    dec TET_X
    bra TET_MV_OK
TET_KW:
    cmp #'W'
    bne TET_KS
    jsr TET_ERASE_CUR
    lda TET_ROT
    pha
    inc
    and #$03
    sta TET_ROT
    jsr TET_FITS
    bcc TET_ROT_OK
    pla
    sta TET_ROT
    bra TET_MV_OK
TET_ROT_OK:
    pla
    ldx #$00
    lda #$22            // Crisp rotate blip
    ldy #$11
    jsr SFX_PLAY
    bra TET_MV_OK
TET_KS:
    cmp #'S'
    bne TET_KSP
    jsr TET_DROP_ONE
    bcs TET_OVER
    jmp TET_LOOP
TET_KSP:
    cmp #' '
    bne TET_GRAV
    // Hard drop!
TET_HD:
    jsr TET_ERASE_CUR
    inc TET_Y
    jsr TET_FITS
    bcc TET_HD
    dec TET_Y
    jsr TET_DRAW_CUR
    jsr TET_LOCK
    jsr TET_SPAWN
    bcs TET_OVER
    jmp TET_LOOP

TET_MV_OK:
    jsr TET_DRAW_CUR

TET_GRAV:
    dec TET_TICK
    beq !tt_go+
    jmp TET_LOOP
!tt_go:
    lda TET_SPD
    sta TET_TICK
    jsr TET_DROP_ONE
    bcs !tt_ov+
    jmp TET_LOOP
!tt_ov:

TET_OVER:
    ldx #$00
    lda #$05
    ldy #$21
    jsr SFX_PLAY
    lda #11
    sta K_VIC_ROW
    lda #6
    sta $2E
    lda #$0A
    sta $2F
    lda #<STR_GAMEOVER
    sta $2C
    lda #>STR_GAMEOVER
    sta $2D
    jsr APP_DRAW_STR
TET_OW:
    jsr K_CHRIN
    and #$DF
    cmp #'R'
    bne TET_OQ
    jmp TET_NEWGAME
TET_OQ:
    cmp #'Q'
    bne TET_OW
TET_QUIT:
    jmp APP_EXIT

// Drop piece by 1 row; lock & spawn if blocked. Returns C=1 on game over.
TET_DROP_ONE:
    jsr TET_ERASE_CUR
    inc TET_Y
    jsr TET_FITS
    bcc TDO_OK
    dec TET_Y
    jsr TET_DRAW_CUR
    jsr TET_LOCK
    jmp TET_SPAWN
TDO_OK:
    jsr TET_DRAW_CUR
    clc
    rts

// Random 0..6 in A
TET_RAND7:
    jsr K_RAND16
    and #$07
    cmp #$07
    beq TET_RAND7
    rts

// Spawn next piece -> C=1 if blocked (game over)
TET_SPAWN:
    lda TET_NEXT
    sta TET_TYPE
    jsr TET_RAND7
    sta TET_NEXT
    stz TET_ROT
    lda #$03
    sta TET_X
    stz TET_Y
    jsr TET_FITS
    bcs TSP_FAIL
    jsr TET_DRAW_CUR
    clc
    rts
TSP_FAIL:
    sec
    rts

// Compute pointer to 4-byte shape offsets: TET_SHAPES + (TET_TYPE*4 + TET_ROT)*4 -> $20/$21
// Each byte is (dy << 4) | dx (0..3 each)
TET_GET_SHAPE:
    lda TET_TYPE
    asl
    asl
    ora TET_ROT
    asl
    asl
    clc
    adc #<TET_SHAPES
    sta $20
    lda #>TET_SHAPES
    adc #$00
    sta $21
    rts

// Check if current piece fits on TET_BOARD -> C=0 fits, C=1 collision
TET_FITS:
    jsr TET_GET_SHAPE
    ldy #$00
TF_L:
    lda ($20),y
    pha
    and #$0F
    clc
    adc TET_X
    bmi TF_BAD_P        // col < 0
    cmp #10
    bcs TF_BAD_P        // col >= 10
    sta $22             // cx
    pla
    lsr
    lsr
    lsr
    lsr
    clc
    adc TET_Y
    cmp #20
    bcs TF_BAD          // row >= 20
    // board idx = row * 10 + cx
    tax
    lda TET_ROW10,x
    clc
    adc $22
    tax
    lda TET_BOARD,x
    bne TF_BAD
    iny
    cpy #$04
    bcc TF_L
    clc
    rts
TF_BAD_P:
    pla
TF_BAD:
    sec
    rts

// Draw or erase current piece (color=0 erases, else TET_COL[TET_TYPE])
TET_ERASE_CUR:
    lda #$00
    bra TET_DRAW_COL
TET_DRAW_CUR:
    ldx TET_TYPE
    lda TET_COL,x
TET_DRAW_COL:
    sta $24             // color (0 = erase)
    jsr TET_GET_SHAPE
    ldy #$00
TDC_L:
    phy
    lda ($20),y
    pha
    and #$0F
    clc
    adc TET_X
    asl                 // 2 screen cols per cell
    clc
    adc #$06
    sta $22             // screen col
    pla
    lsr
    lsr
    lsr
    lsr
    clc
    adc TET_Y
    clc
    adc #$02
    sta K_VIC_ROW
    ldx $22
    ldy $24
    beq TDC_SP
    lda #$8F            // Solid block
    jsr K_VIC_PLOT
    inx
    lda #$8F
    jsr K_VIC_PLOT
    bra TDC_N
TDC_SP:
    lda #' '
    jsr K_VIC_PLOT
    inx
    jsr K_VIC_PLOT
TDC_N:
    ply
    iny
    cpy #$04
    bcc TDC_L
    rts

// Lock current piece into TET_BOARD, clear any completed lines, redraw board if cleared
TET_LOCK:
    jsr TET_GET_SHAPE
    ldx TET_TYPE
    lda TET_COL,x
    sta $24
    ldy #$00
TLK_L:
    lda ($20),y
    pha
    and #$0F
    clc
    adc TET_X
    sta $22
    pla
    lsr
    lsr
    lsr
    lsr
    clc
    adc TET_Y
    tax
    lda TET_ROW10,x
    clc
    adc $22
    tax
    lda $24
    sta TET_BOARD,x
    iny
    cpy #$04
    bcc TLK_L

    // Scan rows 19..0 for full lines
    stz $25             // lines cleared this drop
    ldx #19
TLK_ROW:
    lda TET_ROW10,x
    tay
    lda #10
    sta $23
TLK_CHK:
    lda TET_BOARD,y
    beq TLK_NOTFULL
    iny
    dec $23
    bne TLK_CHK
    // Row X is full! Shift rows X-1..0 down by 1
    inc $25
    inc TET_LINES
    phx
    lda TET_ROW10,x
    clc
    adc #$09
    tay                 // dest end of row X
TLK_SHF:
    cpy #10
    bcc TLK_TOP0
    lda TET_BOARD-10,y
    sta TET_BOARD,y
    dey
    bra TLK_SHF
TLK_TOP0:
    lda #$00
    sta TET_BOARD,y
    dey
    bpl TLK_TOP0
    plx
    bra TLK_ROW         // Re-check same row X after shift!
TLK_NOTFULL:
    dex
    bpl TLK_ROW

    // Score += 10 + 100 * lines_cleared
    clc
    lda $2A
    adc #10
    sta $2A
    bcc TLK_S0
    inc $2B
TLK_S0:
    lda $25
    beq TLK_DONE
    // Line clear celebratory chime on SID Voice 2!
    ldx #$07
    lda #$38
    ldy #$41
    jsr SFX_PLAY
    lda $25
    tax
TLK_S1:
    clc
    lda $2A
    adc #100
    sta $2A
    bcc TLK_S2
    inc $2B
TLK_S2:
    dex
    bne TLK_S1
    // Speed up slightly per line cleared (min 6 frames)
    lda TET_SPD
    cmp #$07
    bcc TLK_REDRAW
    dec TET_SPD
TLK_REDRAW:
    jsr TET_REDRAW_BOARD
TLK_DONE:
    jmp TET_UPD_HUD

TET_REDRAW_BOARD:
    stz $20             // row 0..19
TRB_R:
    ldx $20
    lda TET_ROW10,x
    sta $22             // board offset
    txa
    clc
    adc #$02
    sta K_VIC_ROW
    stz $21             // col 0..9
TRB_C:
    ldy $22
    lda TET_BOARD,y
    tay                 // color
    lda $21
    asl
    clc
    adc #$06
    tax                 // screen col
    cpy #$00
    beq TRB_SP
    lda #$8F
    jsr K_VIC_PLOT
    inx
    jsr K_VIC_PLOT
    bra TRB_NC
TRB_SP:
    lda #' '
    jsr K_VIC_PLOT
    inx
    jsr K_VIC_PLOT
TRB_NC:
    inc $22
    inc $21
    lda $21
    cmp #10
    bcc TRB_C
    inc $20
    lda $20
    cmp #20
    bcc TRB_R
    rts

TET_UPD_HUD:
    lda #$06
    sta K_VIC_ROW
    lda #28
    sta $2E
    lda #$01
    sta $2F
    jsr GAME_DRAW_DEC16
    lda #$09
    sta K_VIC_ROW
    lda #28
    sta $2E
    lda TET_LINES
    jsr APP_DRAW_HEX
    rts

TET_ROW10:
    .for (var r = 0; r < 20; r++) .byte r * 10
TET_COL:
    .byte $03, $07, $04, $0D, $0A, $0E, $08  // I=Cyan, O=Yel, T=Purp, S=LtGrn, Z=LtRed, J=LtBlu, L=Org

// 7 tetrominoes x 4 rotations x 4 cells = 112 bytes; each byte = (dy<<4)|dx
TET_SHAPES:
    // 0: I
    .byte $10,$11,$12,$13, $02,$12,$22,$32, $20,$21,$22,$23, $01,$11,$21,$31
    // 1: O
    .byte $01,$02,$11,$12, $01,$02,$11,$12, $01,$02,$11,$12, $01,$02,$11,$12
    // 2: T
    .byte $01,$10,$11,$12, $01,$11,$12,$21, $10,$11,$12,$21, $01,$10,$11,$21
    // 3: S
    .byte $01,$02,$10,$11, $01,$11,$12,$22, $11,$12,$20,$21, $00,$10,$11,$21
    // 4: Z
    .byte $00,$01,$11,$12, $02,$11,$12,$21, $10,$11,$21,$22, $01,$10,$11,$20
    // 5: J
    .byte $00,$10,$11,$12, $01,$02,$11,$21, $10,$11,$12,$22, $01,$11,$20,$21
    // 6: L
    .byte $02,$10,$11,$12, $01,$11,$21,$22, $10,$11,$12,$20, $00,$01,$11,$21

STR_TET_T:  .text "TETRIS" ; .byte 0
STR_TET_SC: .text "SCORE:" ; .byte 0
STR_TET_LN: .text "LINES:$" ; .byte 0
STR_TET_H1: .text "A/D:MOVE" ; .byte 0
STR_TET_H2: .text "W:ROT S:DN" ; .byte 0
STR_TET_H3: .text "SPC:DRP Q" ; .byte 0
B2_END:
