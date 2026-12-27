// ============================================================================
// Conway's Game of Life — Toroidal (Wrap-Around) 65C02 Edition for be6502
// ============================================================================
// Target:     be6502 (W65C02S + ST7796S VIC Video Chip $4000-$4FFF + ACIA)
// Assembler:  KickAssembler v5.25 (.cpu _65c02)
// Grid:       29 x 19 toroidal universe (fills ST7796S 2x zoom screen edge-to-edge)
//             (Change GRID_W=40, GRID_H=25, VIC_MODE=$01 for 40x25 1x mode!)
//
// Controls (via PuTTY serial terminal):
//   R         Random soup reseed
//   G         Glider fleet (great for watching edge wrap-around!)
//   P         R-Pentomino (long-lived chaotic methuselah)
//   SPACE     Pause / Resume
//   S         Single-step one generation (when paused)
//   Q         Quit and return cleanly to Action Replay Monitor
//
// Build (PC):
//   java -jar KickAss.jar life.asm -odir .
// Run in Monitor:
//   Paste life_monitor.txt into PuTTY, or run: G 0300
// ============================================================================

.cpu _65c02
.encoding "ascii"

#import "../asm/be6502_kernal.asm"

.file [name="life.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0300]
.segment CODE

// ----------------------------------------------------------------------------
// Grid & Display Configuration
// ----------------------------------------------------------------------------
.const GRID_W      = 29         // Visible columns in VIC 2x zoom mode (0..28)
.const GRID_H      = 19         // Visible rows in VIC 2x zoom mode (0..18)
.const STRIDE      = GRID_W + 2 // Padded row width (31 bytes: col 0 & 30 are wrap ghosts)
.const VIC_STRIDE  = 40         // VIC Screen/Color RAM hardware row stride
.const VIC_MODE    = $03        // CTRL: Enable ($01) | 2x Zoom ($02), cursor & mirror OFF

.const CELL_GLYPH  = $80        // Custom rounded live-cell tile in VIC_CHARRAM ($4C00)
.const DEAD_GLYPH  = $20        // Space
.const COL_BORN    = COL_LTGREEN // Newborn cell color (bright green on black)
.const COL_LIVE    = COL_CYAN    // Surviving cell color (cyan on black)
.const COL_DEAD    = COL_BLACK

// ----------------------------------------------------------------------------
// Zero-Page Variables ($20-$3F — safely outside Monitor $F0-$F7 & KERNAL $F8-$FF)
// ----------------------------------------------------------------------------
.label P_UP_L      = $20        // Pointer to previous row (col 0) in source grid
.label P_UP_H      = $21
.label P_MID_L     = $22        // Pointer to current row (col 0) in source grid
.label P_MID_H     = $23
.label P_DN_L      = $24        // Pointer to next row (col 0) in source grid
.label P_DN_H      = $25
.label P_DST_L     = $26        // Pointer to current row (col 0) in dest grid
.label P_DST_H     = $27
.label P_SCR_L     = $28        // Pointer to current row in VIC_SCREEN ($4000+)
.label P_SCR_H     = $29
.label P_COL_L     = $2A        // Pointer to current row in VIC_COLOR ($4400+)
.label P_COL_H     = $2B

.label ROW_CNT     = $2C        // Row loop counter
.label SRC_BASE_H  = $2D        // High byte of active source grid ($10 or $14)
.label DST_BASE_H  = $2E        // High byte of active dest grid   ($14 or $10)
.label PAUSED      = $2F        // 0 = running, 1 = paused
.label RNG_L       = $30        // 16-bit Galois LFSR state
.label RNG_H       = $31
.label SAV_CTRL    = $32        // Saved VIC registers for clean exit
.label SAV_BORDER  = $33
.label SAV_BG      = $34
.label SAV_FG      = $35
.label TMP_A       = $36

// Double-buffered padded grids in RAM: (29+2) x (19+2) = 31 x 21 = 651 bytes each
.const GRID_A      = $1000      // $1000-$128A
.const GRID_B      = $1400      // $1400-$168A
.const LAST_ROW_OFF = GRID_H * STRIDE          // Row 19 offset = 589 ($024D)
.const BOT_GHOST_OFF = (GRID_H + 1) * STRIDE   // Row 20 offset = 620 ($026C)

// ============================================================================
// Entry Point ($0300)
// ============================================================================
* = USER_RAM "Game of Life"

main:
    // Save current VIC display settings so 'Q' restores the console cleanly
    lda VIC_CTRL
    sta SAV_CTRL
    lda VIC_BORDER
    sta SAV_BORDER
    lda VIC_BGCOL
    sta SAV_BG
    lda VIC_FGCOL
    sta SAV_FG

    // Print controls help to PuTTY before turning off VIC serial mirroring
    :PrintStr(str_banner)

    // Configure VIC for full-screen 29x19 color Life playfield
    lda #COL_BLUE
    sta VIC_BORDER
    lda #COL_BLACK
    sta VIC_BGCOL
    lda #COL_CYAN
    sta VIC_FGCOL
    lda #VIC_MODE
    sta VIC_CTRL
    lda #VIC_CMD_CLS
    sta VIC_CMD

    // Upload custom rounded cell glyph into char $80 ($4C00-$4C07)
    ldx #7
!glyph:
    lda cell_bitmap,x
    sta VIC_CHARRAM,x
    dex
    bpl !glyph-

    // Seed 16-bit LFSR from hardware counters (guaranteed non-zero)
    lda VIC_FRAME
    eor VIA_T1CL
    ora #$01
    sta RNG_L
    lda #$A5
    eor VIA_T1CH
    sta RNG_H

    // Start with Grid A ($1000) as source, Grid B ($1400) as dest
    lda #>GRID_A
    sta SRC_BASE_H
    lda #>GRID_B
    sta DST_BASE_H
    stz PAUSED

    // Start with a lively random soup (press G for gliders, P for R-pentomino!)
    jsr seed_random
    jsr render_full

// ----------------------------------------------------------------------------
// Main Simulation & Input Loop
// ----------------------------------------------------------------------------
main_loop:
    jsr KRN_CHKKEY
    bcc !no_key+
    jsr handle_key
    bcs quit_game               // C=1 means user pressed Q
!no_key:
    lda PAUSED
    bne main_loop               // Paused: wait for SPACE / S / R / G / P / Q

    jsr step_generation
    bra main_loop

// Clean exit back to Action Replay Monitor
quit_game:
    lda #VIC_CMD_ROM_HI         // Restore default upper-128 graphics charset
    sta VIC_CMD
    lda SAV_BORDER
    sta VIC_BORDER
    lda SAV_BG
    sta VIC_BGCOL
    lda SAV_FG
    sta VIC_FGCOL
    lda SAV_CTRL
    sta VIC_CTRL
    lda #VIC_CMD_CLS
    sta VIC_CMD
    :PrintStr(str_bye)
    rts

// ----------------------------------------------------------------------------
// Keyboard Command Handler (A = ASCII key; returns C=1 to quit, C=0 continue)
// ----------------------------------------------------------------------------
handle_key:
    // Uppercase a-z
    cmp #'a'
    bcc !chk+
    cmp #'z' + 1
    bcs !chk+
    and #$DF
!chk:
    cmp #'Q'
    beq !do_quit+
    cmp #' '
    beq !do_pause+
    cmp #'R'
    beq !do_rand+
    cmp #'G'
    beq !do_gliders+
    cmp #'P'
    beq !do_rpent+
    cmp #'S'
    beq !do_step+
    clc
    rts

!do_quit:
    sec
    rts

!do_pause:
    lda PAUSED
    eor #$01
    sta PAUSED
    clc
    rts

!do_rand:
    jsr seed_random
    jsr render_full
    clc
    rts

!do_gliders:
    jsr seed_gliders
    jsr render_full
    clc
    rts

!do_rpent:
    jsr seed_rpent
    jsr render_full
    clc
    rts

!do_step:
    jsr step_generation
    clc
    rts

// ============================================================================
// Toroidal Edge Wrap (Copies live borders into padded ghost cells)
//   1. Row 19 -> Row 0  (top wrap)
//   2. Row 1  -> Row 20 (bottom wrap)
//   3. For all rows 0..20: Col 29 -> Col 0 (left wrap), Col 1 -> Col 30 (right wrap)
//      Doing left/right AFTER top/bottom wraps all 4 corners automatically!
// ============================================================================
wrap_edges:
    // P_UP = src + 0 (Row 0), P_MID = src + LAST_ROW_OFF (Row 19)
    stz P_UP_L
    lda SRC_BASE_H
    sta P_UP_H
    lda #<LAST_ROW_OFF
    sta P_MID_L
    lda SRC_BASE_H
    clc
    adc #>LAST_ROW_OFF
    sta P_MID_H

    // Copy Row 19 (cols 1..GRID_W) -> Row 0 (cols 1..GRID_W)
    ldy #GRID_W
!top_wrap:
    lda (P_MID_L),y
    sta (P_UP_L),y
    dey
    bne !top_wrap-

    // P_UP = src + STRIDE (Row 1), P_MID = src + BOT_GHOST_OFF (Row 20)
    lda #STRIDE
    sta P_UP_L
    lda SRC_BASE_H
    sta P_UP_H
    lda #<BOT_GHOST_OFF
    sta P_MID_L
    lda SRC_BASE_H
    clc
    adc #>BOT_GHOST_OFF
    sta P_MID_H

    // Copy Row 1 (cols 1..GRID_W) -> Row 20 (cols 1..GRID_W)
    ldy #GRID_W
!bot_wrap:
    lda (P_UP_L),y
    sta (P_MID_L),y
    dey
    bne !bot_wrap-

    // Wrap Left & Right columns for every row 0..GRID_H+1 (21 rows)
    stz P_MID_L
    lda SRC_BASE_H
    sta P_MID_H
    lda #(GRID_H + 2)
    sta ROW_CNT
!lr_loop:
    ldy #GRID_W                 // Col 29 -> Col 0
    lda (P_MID_L),y
    ldy #0
    sta (P_MID_L),y
    ldy #1                      // Col 1 -> Col 30
    lda (P_MID_L),y
    ldy #(GRID_W + 1)
    sta (P_MID_L),y

    // Advance P_MID by STRIDE
    clc
    lda P_MID_L
    adc #STRIDE
    sta P_MID_L
    bcc !no_c+
    inc P_MID_H
!no_c:
    dec ROW_CNT
    bne !lr_loop-
    rts

// ============================================================================
// Compute One Generation & Delta-Render Directly to VIC Screen/Color RAM
// ============================================================================
step_generation:
    jsr wrap_edges

    // Initialize source row pointers:
    //   P_UP  = src + 0          (Row 0)
    //   P_MID = src + STRIDE     (Row 1)
    //   P_DN  = src + 2*STRIDE   (Row 2)
    //   P_DST = dst + STRIDE     (Row 1)
    stz P_UP_L
    lda SRC_BASE_H
    sta P_UP_H

    lda #STRIDE
    sta P_MID_L
    sta P_DST_L
    lda SRC_BASE_H
    sta P_MID_H
    lda DST_BASE_H
    sta P_DST_H

    lda #(2 * STRIDE)
    sta P_DN_L
    lda SRC_BASE_H
    sta P_DN_H

    // Initialize VIC pointers to (row 0, col 0) - 1 so Y=1..GRID_W indexes col 0..28!
    lda #<(VIC_SCREEN - 1)
    sta P_SCR_L
    lda #>(VIC_SCREEN - 1)
    sta P_SCR_H
    lda #<(VIC_COLOR - 1)
    sta P_COL_L
    lda #>(VIC_COLOR - 1)
    sta P_COL_H

    lda #GRID_H
    sta ROW_CNT

row_loop:
    ldy #0                      // Y starts at left neighbor (col 0) of cell col 1

col_loop:
    // Sum all 8 neighbors (max = 8, so carry stays clear throughout!)
    clc
    lda (P_UP_L),y              // top-left
    adc (P_MID_L),y             // mid-left
    adc (P_DN_L),y              // bot-left
    iny
    adc (P_UP_L),y              // top-center
    adc (P_DN_L),y              // bot-center
    iny
    adc (P_UP_L),y              // top-right
    adc (P_MID_L),y             // mid-right
    adc (P_DN_L),y              // bot-right
    dey                         // Y is now center column (1..GRID_W)

    // Apply Conway's rules:
    //   neighbors == 3 -> Alive
    //   neighbors == 2 -> Keep current state
    //   otherwise      -> Dead
    cmp #3
    beq !alive+
    cmp #2
    bne !dead+
    lda (P_MID_L),y
    beq !dead+

!alive:
    lda #1
    sta (P_DST_L),y
    // Color: newborn (was 0) = Light Green, surviving (was 1) = Cyan
    lda (P_MID_L),y
    bne !survive+
    lda #CELL_GLYPH
    sta (P_SCR_L),y
    lda #COL_BORN
    sta (P_COL_L),y
    bra !next_col+

!survive:
    lda #COL_LIVE
    sta (P_COL_L),y
    bra !next_col+

!dead:
    lda #0
    sta (P_DST_L),y
    // Only touch VIC RAM if cell was previously alive (huge speed boost!)
    lda (P_MID_L),y
    beq !next_col+
    lda #DEAD_GLYPH
    sta (P_SCR_L),y
    lda #COL_DEAD
    sta (P_COL_L),y

!next_col:
    // Note: Y is currently col (1..GRID_W), which is ALSO the left neighbor of col+1!
    cpy #GRID_W
    bcc col_loop

    // Advance P_UP = P_MID, P_MID = P_DN, P_DN += STRIDE, P_DST += STRIDE
    lda P_MID_L
    sta P_UP_L
    lda P_MID_H
    sta P_UP_H

    lda P_DN_L
    sta P_MID_L
    lda P_DN_H
    sta P_MID_H

    clc
    lda P_DN_L
    adc #STRIDE
    sta P_DN_L
    bcc !c1+
    inc P_DN_H
!c1:
    clc
    lda P_DST_L
    adc #STRIDE
    sta P_DST_L
    bcc !c2+
    inc P_DST_H
!c2:
    // Advance VIC Screen & Color pointers by VIC_STRIDE (40)
    clc
    lda P_SCR_L
    adc #VIC_STRIDE
    sta P_SCR_L
    bcc !c3+
    inc P_SCR_H
!c3:
    clc
    lda P_COL_L
    adc #VIC_STRIDE
    sta P_COL_L
    bcc !c4+
    inc P_COL_H
!c4:
    dec ROW_CNT
    beq !rows_done+
    jmp row_loop

!rows_done:
    // Swap source and destination grid high bytes ($10 <-> $14)
    lda SRC_BASE_H
    ldx DST_BASE_H
    stx SRC_BASE_H
    sta DST_BASE_H
    rts

// ============================================================================
// Full Screen Render from Active Source Grid (called after seeding)
// ============================================================================
render_full:
    lda #STRIDE
    sta P_MID_L
    lda SRC_BASE_H
    sta P_MID_H

    lda #<(VIC_SCREEN - 1)
    sta P_SCR_L
    lda #>(VIC_SCREEN - 1)
    sta P_SCR_H
    lda #<(VIC_COLOR - 1)
    sta P_COL_L
    lda #>(VIC_COLOR - 1)
    sta P_COL_H

    lda #GRID_H
    sta ROW_CNT
!r_row:
    ldy #GRID_W
!r_col:
    lda (P_MID_L),y
    beq !r_dead+
    lda #CELL_GLYPH
    sta (P_SCR_L),y
    lda #COL_BORN
    sta (P_COL_L),y
    bra !r_nxt+
!r_dead:
    lda #DEAD_GLYPH
    sta (P_SCR_L),y
    lda #COL_DEAD
    sta (P_COL_L),y
!r_nxt:
    dey
    bne !r_col-

    clc
    lda P_MID_L
    adc #STRIDE
    sta P_MID_L
    bcc !rc1+
    inc P_MID_H
!rc1:
    clc
    lda P_SCR_L
    adc #VIC_STRIDE
    sta P_SCR_L
    bcc !rc2+
    inc P_SCR_H
!rc2:
    clc
    lda P_COL_L
    adc #VIC_STRIDE
    sta P_COL_L
    bcc !rc3+
    inc P_COL_H
!rc3:
    dec ROW_CNT
    bne !r_row-
    rts

// ============================================================================
// Grid Clear & Pattern Seeders
// ============================================================================
clear_src_grid:
    stz P_MID_L
    lda SRC_BASE_H
    sta P_MID_H
    ldx #3                      // Clear 3 pages (768 bytes >= 651 bytes)
    lda #0
!cp:
    ldy #0
!cb:
    sta (P_MID_L),y
    iny
    bne !cb-
    inc P_MID_H
    dex
    bne !cp-
    rts

// 16-bit Galois LFSR (polynomial $B400) -> returns random byte in A
next_rng:
    lsr RNG_H
    ror RNG_L
    bcc !done+
    lda RNG_H
    eor #$B4
    sta RNG_H
!done:
    lda RNG_L
    rts

// Seed active source grid with ~31% random live cells
seed_random:
    jsr clear_src_grid
    lda #STRIDE
    sta P_MID_L
    lda SRC_BASE_H
    sta P_MID_H
    lda #GRID_H
    sta ROW_CNT
!sr_row:
    ldy #GRID_W
!sr_col:
    jsr next_rng
    cmp #80                     // ~31% density (80 / 256)
    bcs !sr_zero+
    lda #1
    bra !sr_st+
!sr_zero:
    lda #0
!sr_st:
    sta (P_MID_L),y
    dey
    bne !sr_col-
    clc
    lda P_MID_L
    adc #STRIDE
    sta P_MID_L
    bcc !sr_c+
    inc P_MID_H
!sr_c:
    dec ROW_CNT
    bne !sr_row-
    rts

// Helper: stamp a list of (col 1..29, row 1..19) pairs terminated by $FF
// Entry: X(lo)/Y(hi) = pattern table address
stamp_pattern:
    stx P_UP_L
    sty P_UP_H
    jsr clear_src_grid
    ldy #0
!sp_loop:
    lda (P_UP_L),y              // col (1..GRID_W) or $FF = end
    cmp #$FF
    beq !sp_done+
    sta TMP_A
    iny
    lda (P_UP_L),y              // row (1..GRID_H)
    iny
    phy
    // Compute P_MID = SRC_BASE + row * STRIDE
    tax
    stz P_MID_L
    lda SRC_BASE_H
    sta P_MID_H
!sp_mul:
    clc
    lda P_MID_L
    adc #STRIDE
    sta P_MID_L
    bcc !sp_nc+
    inc P_MID_H
!sp_nc:
    dex
    bne !sp_mul-
    ldy TMP_A
    lda #1
    sta (P_MID_L),y
    ply
    bra !sp_loop-
!sp_done:
    rts

// Seed 3 Gliders heading across the edges (shows toroidal wrap-around immediately!)
seed_gliders:
    ldx #<pat_gliders
    ldy #>pat_gliders
    jmp stamp_pattern

// Seed the famous R-Pentomino at center of screen (15, 10)
seed_rpent:
    ldx #<pat_rpent
    ldy #>pat_rpent
    jmp stamp_pattern

// ============================================================================
// Data: Custom Rounded Cell Glyph, Preset Patterns & Serial Banner
// ============================================================================
cell_bitmap:
    .byte %00111100
    .byte %01111110
    .byte %11111111
    .byte %11111111
    .byte %11111111
    .byte %11111111
    .byte %01111110
    .byte %00111100

// (col, row) pairs (1-based), terminated by $FF
pat_gliders:
    // Glider 1 near bottom-right (wraps right & bottom edges within seconds!)
    .byte 26,16, 27,17, 25,18, 26,18, 27,18
    // Glider 2 near top-left
    .byte  4, 3,  5, 4,  3, 5,  4, 5,  5, 5
    // Glider 3 mid-screen
    .byte 15, 9, 16,10, 14,11, 15,11, 16,11
    .byte $FF

pat_rpent:
    // R-Pentomino centered at (15, 10):
    //   .XX
    //   XX.
    //   .X.
    .byte 15, 9, 16, 9
    .byte 14,10, 15,10
    .byte 15,11
    .byte $FF

str_banner:
    .byte $0D, $0A
    .text "CONWAY'S GAME OF LIFE (29x19 TOROIDAL)"
    .byte $0D, $0A
    .text "[R]and [G]liders [P]entomino [SPC]Pause [S]tep [Q]uit"
    .byte $0D, $0A, 0

str_bye:
    .byte $0D, $0A
    .text "LIFE EXITED."
    .byte $0D, $0A, 0
