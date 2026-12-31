// ============================================================================
// MINESWEEPER — Standalone VT100 / ANSI Terminal Edition for 65C02
// ============================================================================
// Hardware:   100% direct register I/O via vt100_hw.asm (ZERO ROM calls!)
// Origin:     $0301 (BASIC stub "10 CALL 781" -> machine code at $030D)
//
// Features:
//   - 3 Difficulty levels: Beginner (9x9/10), Intermediate (16x12/28),
//     Expert (24x16/65)
//   - First click guaranteed safe (3x3 clear zone around first dig!)
//   - Iterative BFS flood-fill reveal + chord digging on satisfied numbers
//   - Vivid ANSI color-coded numbers (1-8), flags, mines, reverse cursor
//   - Differential cell redraws (flicker-free on any VT100 terminal / PuTTY)
//   - Live HD44780 16x2 LCD mine counter + optional 6581 SID SFX
//   - Cleanly restores ZP ($20-$4F), VT100 cursor/colors, and SID on Q exit
//
// Controls:
//   Menu: 1 / 2 / 3 = Difficulty, Q = Quit
//   Game: ARROWS / WASD = Move, SPACE / ENTER = Dig (or Chord), F = Flag
//         R = Restart, N = Menu, Q = Quit to BASIC / Monitor
// ============================================================================

.cpu _65c02
.encoding "ascii"

.file [name="bin/minesweeper.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

* = $0301 "Minesweeper VT100 (BASIC Stub + Machine Code)"

    // BASIC Loader Stub ($0301-$030C): 10 CALL 781 -> jumps to $030D
    basic_stub:
        .word !next_line+
        .word 10
        .byte $C5               // CALL token
        .text " 781"            // $030D
        .byte $00
    !next_line:
        .word $0000

    jmp main                    // $030D: Stable entry point

#import "vt100_hw.asm"

// ----------------------------------------------------------------------------
// Constants & Cell Bit Flags
// ----------------------------------------------------------------------------
.const MAX_W       = 24
.const MAX_H       = 16
.const MAX_CELLS   = 384

.const CELL_MINE   = $10
.const CELL_OPEN   = $20
.const CELL_FLAG   = $40
.const CELL_BOOM   = $80

.const ST_PLAY     = 0
.const ST_WON      = 1
.const ST_LOST     = 2

// ----------------------------------------------------------------------------
// Game Zero-Page Variables ($28-$4F, saved/restored with $20-$27)
// ----------------------------------------------------------------------------
.label ZP_DIFF     = $28        // 0=Beginner, 1=Intermediate, 2=Expert
.label ZP_W        = $29        // Active board width (9, 16, 24)
.label ZP_H        = $2A        // Active board height (9, 12, 16)
.label ZP_MINES    = $2B        // Total mines (10, 28, 65)
.label ZP_FLAGS    = $2C        // Flags currently placed
.label ZP_ORG_X    = $2D        // 1-based VT100 board interior left col
.label ZP_ORG_Y    = $2E        // 1-based VT100 board interior top row
.label ZP_CUR_X    = $2F        // Cursor X (0..W-1)
.label ZP_CUR_Y    = $30        // Cursor Y (0..H-1)
.label ZP_FIRST    = $31        // 1 = waiting for first safe dig
.label ZP_STATE    = $32        // ST_PLAY, ST_WON, ST_LOST
.label ZP_OPEN_L   = $33        // 16-bit opened safe cell count
.label ZP_OPEN_H   = $34
.label ZP_SAFE_L   = $35        // 16-bit total safe cells (W*H - mines)
.label ZP_SAFE_H   = $36
.label ZP_CPTR_L   = $37        // Current cell pointer in BOARD
.label ZP_CPTR_H   = $38
.label ZP_CX       = $39        // Helper X
.label ZP_CY       = $3A        // Helper Y
.label ZP_NX       = $3B        // Neighbor X
.label ZP_NY       = $3C        // Neighbor Y
.label ZP_DX       = $3D        // Delta X (-1..1)
.label ZP_DY       = $3E        // Delta Y (-1..1)
.label ZP_QH_L     = $3F        // 16-bit BFS queue head (0..511)
.label ZP_QH_H     = $40
.label ZP_QT_L     = $41        // 16-bit BFS queue tail (0..511)
.label ZP_QT_H     = $42
.label ZP_T0       = $43
.label ZP_T1       = $44
.label ZP_T2       = $45
.label ZP_T3       = $46
.label ZP_OLD_X    = $47
.label ZP_OLD_Y    = $48

// ============================================================================
// Main Entry Point
// ============================================================================
main:
    ldx #<sav_zp
    ldy #>sav_zp
    jsr hw_save_zp

    jsr hw_rng_seed
    jsr hw_sid_init
    jsr hw_lcd_init
    jsr hw_vt_hide_cur

show_menu:
    jsr hw_vt_cls

    // Title Banner
    ldx #22; ldy #3; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_m_top; ldy #>str_m_top; jsr hw_puts

    ldx #22; ldy #4; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_m_tit; ldy #>str_m_tit; jsr hw_puts

    ldx #22; ldy #5; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_m_top; ldy #>str_m_top; jsr hw_puts

    ldx #24; ldy #7; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; jsr hw_vt_sgr
    ldx #<str_m_sel; ldy #>str_m_sel; jsr hw_puts

    ldx #20; ldy #9; jsr hw_vt_goto
    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    ldx #<str_m_d1; ldy #>str_m_d1; jsr hw_puts

    ldx #20; ldy #11; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_m_d2; ldy #>str_m_d2; jsr hw_puts

    ldx #20; ldy #13; jsr hw_vt_goto
    lda #ANSI_FG_BRED; jsr hw_vt_sgr
    ldx #<str_m_d3; ldy #>str_m_d3; jsr hw_puts

    ldx #16; ldy #16; jsr hw_vt_goto
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx #<str_m_c1; ldy #>str_m_c1; jsr hw_puts

    ldx #16; ldy #17; jsr hw_vt_goto
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    ldx #<str_m_c2; ldy #>str_m_c2; jsr hw_puts

    ldx #27; ldy #20; jsr hw_vt_goto
    lda #ANSI_FG_CYN; jsr hw_vt_sgr
    ldx #<str_m_q; ldy #>str_m_q; jsr hw_puts
    jsr hw_vt_reset

    // LCD Title
    jsr hw_lcd_clear
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd_t0; ldy #>str_lcd_t0; jsr hw_lcd_puts
    ldx #0; ldy #1; jsr hw_lcd_goto
    ldx #<str_lcd_t1; ldy #>str_lcd_t1; jsr hw_lcd_puts

menu_loop:
    jsr hw_wait_key
    cmp #'Q'; beq do_quit
    cmp #$1B; beq do_quit
    cmp #'1'; beq !m_d0+
    cmp #'2'; beq !m_d1+
    cmp #'3'; beq !m_d2+
    bra menu_loop
!m_d0: lda #$00; bra !m_go+
!m_d1: lda #$01; bra !m_go+
!m_d2: lda #$02
!m_go:
    sta ZP_DIFF
    jsr hw_sfx_click
    jmp start_game

do_quit:
    jsr hw_sid_silence
    jsr hw_vt_reset
    jsr hw_vt_show_cur
    jsr hw_vt_cls
    ldx #<sav_zp
    ldy #>sav_zp
    jsr hw_rest_zp
    rts

// ============================================================================
// Initialize New Round for ZP_DIFF (0..2)
// ============================================================================
start_game:
    ldx ZP_DIFF
    lda diff_w,x;      sta ZP_W
    lda diff_h,x;      sta ZP_H
    lda diff_m,x;      sta ZP_MINES
    lda diff_org_x,x;  sta ZP_ORG_X
    lda diff_org_y,x;  sta ZP_ORG_Y
    lda diff_safe_l,x; sta ZP_SAFE_L
    lda diff_safe_h,x; sta ZP_SAFE_H

    stz ZP_FLAGS
    stz ZP_STATE
    stz ZP_OPEN_L
    stz ZP_OPEN_H
    lda #$01
    sta ZP_FIRST

    // Center starting cursor
    lda ZP_W; lsr; sta ZP_CUR_X
    lda ZP_H; lsr; sta ZP_CUR_Y

    // Clear BOARD (384 bytes)
    lda #<BOARD; sta ZP_CPTR_L
    lda #>BOARD; sta ZP_CPTR_H
    ldx #$00
    ldy #$00
!cb_lp:
    lda #$00
    sta (ZP_CPTR_L),y
    iny
    bne !cb_lp-
    inc ZP_CPTR_H
    inx
    cpx #$02
    bcc !cb_lp-

    jsr draw_full_board
    jsr update_hud
    jsr update_lcd

// ============================================================================
// Main Gameplay Loop
// ============================================================================
game_loop:
    jsr hw_wait_key
    cmp #'Q'; beq do_quit
    cmp #'N'; beq !gl_menu+
    cmp #$1B; beq !gl_menu+
    cmp #'R'; beq !gl_rst+

    ldx ZP_STATE
    bne game_loop               // Won/Lost: wait for R, N, or Q

    cmp #KEY_UP; beq !mv_u+
    cmp #'W';    beq !mv_u+
    cmp #KEY_DN; beq !mv_d+
    cmp #'S';    beq !mv_d+
    cmp #KEY_LT; beq !mv_l+
    cmp #'A';    beq !mv_l+
    cmp #KEY_RT; beq !mv_r+
    cmp #'D';    beq !mv_r+
    cmp #'F';    beq !do_flg+
    cmp #' ';    beq !do_dig+
    cmp #$0D;    beq !do_dig+
    cmp #$0A;    beq !do_dig+
    bra game_loop

!gl_menu:
    jmp show_menu
!gl_rst:
    jsr hw_sfx_click
    jmp start_game

!mv_u:
    jsr save_old_cur
    lda ZP_CUR_Y; bne !mu1+; lda ZP_H
!mu1: dec; sta ZP_CUR_Y; bra !mv_dn+
!mv_d:
    jsr save_old_cur
    lda ZP_CUR_Y; inc; cmp ZP_H; bcc !md1+; lda #$00
!md1: sta ZP_CUR_Y; bra !mv_dn+
!mv_l:
    jsr save_old_cur
    lda ZP_CUR_X; bne !ml1+; lda ZP_W
!ml1: dec; sta ZP_CUR_X; bra !mv_dn+
!mv_r:
    jsr save_old_cur
    lda ZP_CUR_X; inc; cmp ZP_W; bcc !mr1+; lda #$00
!mr1: sta ZP_CUR_X
!mv_dn:
    lda ZP_OLD_X; ldx ZP_OLD_Y; jsr draw_cell_ax
    lda ZP_CUR_X; ldx ZP_CUR_Y; jsr draw_cell_ax
    jmp game_loop

!do_flg:
    jsr toggle_flag
    jmp game_loop

!do_dig:
    jsr dig_cursor
    jmp game_loop

save_old_cur:
    lda ZP_CUR_X; sta ZP_OLD_X
    lda ZP_CUR_Y; sta ZP_OLD_Y
    rts

// ============================================================================
// Flag Toggle
// ============================================================================
toggle_flag:
    lda ZP_CUR_X; ldx ZP_CUR_Y
    jsr calc_cell_ptr
    ldy #$00
    lda (ZP_CPTR_L),y
    bit #CELL_OPEN
    bne !tf_dn+
    eor #CELL_FLAG
    sta (ZP_CPTR_L),y
    bit #CELL_FLAG
    beq !tf_un+
    inc ZP_FLAGS
    bra !tf_dr+
!tf_un:
    dec ZP_FLAGS
!tf_dr:
    jsr hw_sfx_click
    lda ZP_CUR_X; ldx ZP_CUR_Y; jsr draw_cell_ax
    jsr update_hud
    jsr update_lcd
!tf_dn:
    rts

// ============================================================================
// Dig / First-Click Safe Mine Placement / BFS Flood-Fill / Chord Dig
// ============================================================================
dig_cursor:
    lda ZP_FIRST
    beq !dc_go+
    // First click: place mines avoiding 3x3 safe zone around cursor!
    stz ZP_FIRST
    jsr place_mines_safe
!dc_go:
    lda ZP_CUR_X; ldx ZP_CUR_Y
    jsr calc_cell_ptr
    ldy #$00
    lda (ZP_CPTR_L),y
    bit #CELL_FLAG
    bne !dc_ret+                // Cannot dig a flagged cell
    bit #CELL_OPEN
    bne !dc_chord+              // Already open -> try chord dig!

    lda ZP_CUR_X; ldx ZP_CUR_Y
    jsr reveal_cell_bfs
    jsr check_win_state
!dc_ret:
    rts

// Chord dig: if surrounding flags == cell's mine count, reveal all unflagged closed neighbors
!dc_chord:
    and #$0F
    beq !dc_ret-                // Empty 0-cell: nothing to chord
    sta ZP_T2                   // Required flag count
    stz ZP_T3                   // Found flag count
    lda ZP_CUR_X; sta ZP_CX
    lda ZP_CUR_Y; sta ZP_CY

    // Count flags around (ZP_CX, ZP_CY)
    lda #$FF; sta ZP_DY
!ch_dy1:
    lda #$FF; sta ZP_DX
!ch_dx1:
    lda ZP_DX; ora ZP_DY; beq !ch_n1+
    jsr get_neighbor
    bcc !ch_n1+
    lda ZP_NX; ldx ZP_NY; jsr calc_cell_ptr
    ldy #$00; lda (ZP_CPTR_L),y
    bit #CELL_FLAG
    beq !ch_n1+
    inc ZP_T3
!ch_n1:
    inc ZP_DX; lda ZP_DX; cmp #$02; bne !ch_dx1-
    inc ZP_DY; lda ZP_DY; cmp #$02; bne !ch_dy1-

    lda ZP_T3
    cmp ZP_T2
    bne !dc_ret-

    // Flags match! Reveal every unflagged closed neighbor
    lda #$FF; sta ZP_DY
!ch_dy2:
    lda #$FF; sta ZP_DX
!ch_dx2:
    lda ZP_DX; ora ZP_DY; beq !ch_n2+
    jsr get_neighbor
    bcc !ch_n2+
    lda ZP_NX; ldx ZP_NY; jsr calc_cell_ptr
    ldy #$00; lda (ZP_CPTR_L),y
    bit #(CELL_OPEN | CELL_FLAG)
    bne !ch_n2+
    // Save outer loop vars across BFS
    lda ZP_DX; pha
    lda ZP_DY; pha
    lda ZP_NX; ldx ZP_NY
    jsr reveal_cell_bfs
    pla; sta ZP_DY
    pla; sta ZP_DX
    lda ZP_CUR_X; sta ZP_CX
    lda ZP_CUR_Y; sta ZP_CY
    lda ZP_STATE
    bne !ch_stop+               // Hit a mine during chord!
!ch_n2:
    inc ZP_DX; lda ZP_DX; cmp #$02; bne !ch_dx2-
    inc ZP_DY; lda ZP_DY; cmp #$02; bne !ch_dy2-
!ch_stop:
    jmp check_win_state

// Reveal cell (A=x, X=y) and flood-fill if adjacent count == 0
reveal_cell_bfs:
    sta ZP_T0                   // x
    stx ZP_T1                   // y
    jsr calc_cell_ptr
    ldy #$00
    lda (ZP_CPTR_L),y
    bit #(CELL_OPEN | CELL_FLAG)
    beq !rcb_go+
    rts
!rcb_go:

    // Check if mine!
    bit #CELL_MINE
    beq !rcb_safe+
    ora #(CELL_OPEN | CELL_BOOM)
    sta (ZP_CPTR_L),y
    lda #ST_LOST
    sta ZP_STATE
    jsr hw_sfx_bad
    jsr reveal_all_mines
    jsr update_hud
    jsr update_lcd
    rts

!rcb_safe:
    // Reset BFS queue and enqueue (ZP_T0, ZP_T1)
    stz ZP_QH_L; stz ZP_QH_H
    stz ZP_QT_L; stz ZP_QT_H
    lda ZP_T0; ldx ZP_T1
    jsr bfs_open_and_push
    jsr hw_sfx_click

!bfs_lp:
    lda ZP_QH_L; cmp ZP_QT_L; bne !bfs_pop+
    lda ZP_QH_H; cmp ZP_QT_H; beq !rcb_ret+
!bfs_pop:
    // Pop (ZP_CX, ZP_CY) from BFS_QX / BFS_QY[head]
    lda ZP_QH_L; sta ZP_CPTR_L
    lda ZP_QH_H; clc; adc #>BFS_QX; sta ZP_CPTR_H
    ldy #$00; lda (ZP_CPTR_L),y; sta ZP_CX
    lda ZP_QH_H; clc; adc #>BFS_QY; sta ZP_CPTR_H
    lda (ZP_CPTR_L),y; sta ZP_CY
    inc ZP_QH_L; bne !bph1+; inc ZP_QH_H
!bph1:
    // Expand all 8 neighbors of zero-cell (ZP_CX, ZP_CY)
    lda #$FF; sta ZP_DY
!bf_dy:
    lda #$FF; sta ZP_DX
!bf_dx:
    lda ZP_DX; ora ZP_DY; beq !bf_nx+
    jsr get_neighbor
    bcc !bf_nx+
    lda ZP_NX; ldx ZP_NY
    jsr bfs_open_and_push
!bf_nx:
    inc ZP_DX; lda ZP_DX; cmp #$02; bne !bf_dx-
    inc ZP_DY; lda ZP_DY; cmp #$02; bne !bf_dy-
    bra !bfs_lp-
!rcb_ret:
    rts

// Open cell (A=x, X=y) if closed & unflagged; if count==0, push to BFS queue
bfs_open_and_push:
    sta ZP_T0
    stx ZP_T1
    jsr calc_cell_ptr
    ldy #$00
    lda (ZP_CPTR_L),y
    bit #(CELL_OPEN | CELL_FLAG | CELL_MINE)
    bne !bop_dn+
    ora #CELL_OPEN
    sta (ZP_CPTR_L),y
    inc ZP_OPEN_L; bne !bop1+; inc ZP_OPEN_H
!bop1:
    pha
    lda ZP_T0; ldx ZP_T1
    jsr draw_cell_ax
    pla
    and #$0F
    bne !bop_dn+                // Non-zero border cell: don't expand further
    // Push (ZP_T0, ZP_T1) onto BFS queue at tail
    lda ZP_QT_L; sta ZP_CPTR_L
    lda ZP_QT_H; clc; adc #>BFS_QX; sta ZP_CPTR_H
    ldy #$00; lda ZP_T0; sta (ZP_CPTR_L),y
    lda ZP_QT_H; clc; adc #>BFS_QY; sta ZP_CPTR_H
    lda ZP_T1; sta (ZP_CPTR_L),y
    inc ZP_QT_L; bne !bop_dn+; inc ZP_QT_H
!bop_dn:
    rts

check_win_state:
    lda ZP_STATE
    bne !cws_dn+
    lda ZP_OPEN_L; cmp ZP_SAFE_L; bne !cws_dn+
    lda ZP_OPEN_H; cmp ZP_SAFE_H; bne !cws_dn+
    lda #ST_WON
    sta ZP_STATE
    lda ZP_MINES; sta ZP_FLAGS
    jsr hw_sfx_good
    jsr flag_all_mines
    jsr update_hud
    jsr update_lcd
!cws_dn:
    rts

// ============================================================================
// Random Mine Placement (Avoiding 3x3 Around First Click) & Neighbor Counts
// ============================================================================
place_mines_safe:
    lda ZP_MINES
    sta ZP_T2                   // Mines left to place
!pm_lp:
    lda ZP_T2
    beq !pm_cnt+
    // Random X in 0..ZP_W-1
!pm_rx:
    jsr hw_rand
    and #$1F
    cmp ZP_W
    bcs !pm_rx-
    sta ZP_T0
    // Random Y in 0..ZP_H-1
!pm_ry:
    jsr hw_rand
    and #$0F
    cmp ZP_H
    bcs !pm_ry-
    sta ZP_T1

    // Reject if within 3x3 of (ZP_CUR_X, ZP_CUR_Y)
    lda ZP_T0; sec; sbc ZP_CUR_X
    bpl !pm_ax+; eor #$FF; inc
!pm_ax:
    cmp #$02
    bcs !pm_chk+
    lda ZP_T1; sec; sbc ZP_CUR_Y
    bpl !pm_ay+; eor #$FF; inc
!pm_ay:
    cmp #$02
    bcc !pm_lp-                 // Inside 3x3 safe zone!

!pm_chk:
    lda ZP_T0; ldx ZP_T1
    jsr calc_cell_ptr
    ldy #$00
    lda (ZP_CPTR_L),y
    bit #CELL_MINE
    bne !pm_lp-                 // Already a mine
    ora #CELL_MINE
    sta (ZP_CPTR_L),y
    dec ZP_T2
    bra !pm_lp-

    // Compute adjacent mine counts (0..8) for every cell
!pm_cnt:
    stz ZP_CY
!pc_y:
    stz ZP_CX
!pc_x:
    lda ZP_CX; ldx ZP_CY; jsr calc_cell_ptr
    ldy #$00; lda (ZP_CPTR_L),y
    bit #CELL_MINE
    bne !pc_nx+
    stz ZP_T3                   // Neighbor mine count
    lda #$FF; sta ZP_DY
!pc_dy:
    lda #$FF; sta ZP_DX
!pc_dx:
    lda ZP_DX; ora ZP_DY; beq !pc_n1+
    jsr get_neighbor
    bcc !pc_n1+
    lda ZP_NX; ldx ZP_NY; jsr calc_cell_ptr
    ldy #$00; lda (ZP_CPTR_L),y
    bit #CELL_MINE
    beq !pc_n1+
    inc ZP_T3
!pc_n1:
    inc ZP_DX; lda ZP_DX; cmp #$02; bne !pc_dx-
    inc ZP_DY; lda ZP_DY; cmp #$02; bne !pc_dy-
    lda ZP_CX; ldx ZP_CY; jsr calc_cell_ptr
    ldy #$00; lda (ZP_CPTR_L),y
    and #$F0
    ora ZP_T3
    sta (ZP_CPTR_L),y
!pc_nx:
    inc ZP_CX; lda ZP_CX; cmp ZP_W; bcc !pc_x-
    inc ZP_CY; lda ZP_CY; cmp ZP_H; bcc !pc_y-
    rts

// Compute neighbor (ZP_NX, ZP_NY) = (ZP_CX + ZP_DX, ZP_CY + ZP_DY), C=1 if in bounds
get_neighbor:
    lda ZP_CX; clc; adc ZP_DX
    bmi !gn_no+
    cmp ZP_W; bcs !gn_no+
    sta ZP_NX
    lda ZP_CY; clc; adc ZP_DY
    bmi !gn_no+
    cmp ZP_H; bcs !gn_no+
    sta ZP_NY
    sec
    rts
!gn_no:
    clc
    rts

// Set ZP_CPTR = BOARD + X(y) * 24 + A(x)
calc_cell_ptr:
    clc
    adc row_off_lo,x
    sta ZP_CPTR_L
    lda row_off_hi,x
    adc #$00
    sta ZP_CPTR_H
    rts

// ============================================================================
// VT100 Rendering (Frame, Cells, HUD, End-of-Round Reveals & LCD)
// ============================================================================
draw_full_board:
    jsr hw_vt_cls

    // Top border row: (ORG_X - 1, ORG_Y - 1)
    lda ZP_ORG_X; dec; tax
    lda ZP_ORG_Y; dec; tay
    jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    jsr draw_h_border

    // Side borders + cells
    stz ZP_CY
!dfb_r:
    lda ZP_ORG_X; dec; tax
    lda ZP_ORG_Y; clc; adc ZP_CY; tay
    jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    lda #'|'; jsr hw_putc

    stz ZP_CX
!dfb_c:
    lda ZP_CX; ldx ZP_CY
    jsr draw_cell_ax
    inc ZP_CX; lda ZP_CX; cmp ZP_W; bcc !dfb_c-

    lda ZP_ORG_X; clc; adc ZP_W; clc; adc ZP_W; tax
    lda ZP_ORG_Y; clc; adc ZP_CY; tay
    jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    lda #'|'; jsr hw_putc

    inc ZP_CY; lda ZP_CY; cmp ZP_H; bcc !dfb_r-

    // Bottom border row: (ORG_X - 1, ORG_Y + H)
    lda ZP_ORG_X; dec; tax
    lda ZP_ORG_Y; clc; adc ZP_H; tay
    jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    jsr draw_h_border

    // Bottom controls bar on Row 24
    ldx #8; ldy #24; jsr hw_vt_goto
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    ldx #<str_g_ctl; ldy #>str_g_ctl; jsr hw_puts
    jmp hw_vt_reset

draw_h_border:
    lda #'+'; jsr hw_putc
    lda ZP_W; asl; tax
!dhb_l:
    lda #'-'; jsr hw_putc
    dex
    bne !dhb_l-
    lda #'+'; jmp hw_putc

// Draw single cell (A=x, X=y) at VT100 (ORG_X + x*2, ORG_Y + y)
draw_cell_ax:
    sta ZP_T0
    stx ZP_T1
    jsr calc_cell_ptr

    // Position cursor: col = ORG_X + x*2, row = ORG_Y + y
    lda ZP_T0; asl; clc; adc ZP_ORG_X; tax
    lda ZP_T1; clc; adc ZP_ORG_Y; tay
    jsr hw_vt_goto

    // Is this the active cursor cell?
    lda #$00
    ldx ZP_T0; cpx ZP_CUR_X; bne !dc_nc+
    ldx ZP_T1; cpx ZP_CUR_Y; bne !dc_nc+
    lda #$01
!dc_nc:
    sta ZP_T2                   // 1 if cursor cell

    ldy #$00
    lda (ZP_CPTR_L),y
    sta ZP_T3                   // Cell byte

    // Determine glyph & ANSI fg/bg
    bit #CELL_BOOM
    bne !dc_boom+
    bit #CELL_OPEN
    beq !dc_no+
    jmp dc_open_lbl
!dc_no:
    bit #CELL_FLAG
    bne !dc_flag+

    // Closed cell
    lda ZP_T2
    beq !dc_cl0+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_CYN; jsr hw_vt_fg_bg
    lda #'['; jsr hw_putc; lda #']'; jsr hw_putc
    jmp hw_vt_reset
!dc_cl0:
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    lda #'.'; jsr hw_putc; lda #' '; jsr hw_putc
    jmp hw_vt_reset

!dc_boom:
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_RED; jsr hw_vt_fg_bg
    lda #'*'; jsr hw_putc; lda #'*'; jsr hw_putc
    jmp hw_vt_reset

!dc_flag:
    // If lost and NOT a mine -> show wrong flag 'X'
    lda ZP_STATE
    cmp #ST_LOST
    bne !dc_fok+
    lda ZP_T3
    bit #CELL_MINE
    bne !dc_fok+
    lda #ANSI_FG_BYEL; ldx #ANSI_BG_RED; jsr hw_vt_fg_bg
    lda #'X'; jsr hw_putc; lda #' '; jsr hw_putc
    jmp hw_vt_reset
!dc_fok:
    lda ZP_T2
    beq !dc_f0+
    lda #ANSI_FG_BRED; ldx #ANSI_BG_CYN; jsr hw_vt_fg_bg
    bra !dc_f1+
!dc_f0:
    lda #ANSI_FG_BRED; jsr hw_vt_sgr
!dc_f1:
    lda #'F'; jsr hw_putc; lda #' '; jsr hw_putc
    jmp hw_vt_reset

dc_open_lbl:
    bit #CELL_MINE
    bne !dc_mine+
    and #$0F
    beq !dc_zero+
    // Number 1..8
    pha
    tax
    lda num_col_tbl,x
    ldx ZP_T2
    beq !dc_n0+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_CYN; jsr hw_vt_fg_bg
    bra !dc_n1+
!dc_n0:
    jsr hw_vt_sgr
!dc_n1:
    pla
    clc; adc #'0'; jsr hw_putc
    lda #' '; jsr hw_putc
    jmp hw_vt_reset

!dc_zero:
    lda ZP_T2
    beq !dc_z0+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_CYN; jsr hw_vt_fg_bg
    lda #' '; jsr hw_putc; lda #' '; jsr hw_putc
    jmp hw_vt_reset
!dc_z0:
    lda #' '; jsr hw_putc; lda #' '; jsr hw_putc
    rts

!dc_mine:
    lda #ANSI_FG_BRED; jsr hw_vt_sgr
    lda #'*'; jsr hw_putc; lda #' '; jsr hw_putc
    jmp hw_vt_reset

reveal_all_mines:
    stz ZP_CY
!rm_y:
    stz ZP_CX
!rm_x:
    lda ZP_CX; ldx ZP_CY; jsr calc_cell_ptr
    ldy #$00; lda (ZP_CPTR_L),y
    bit #CELL_MINE
    bne !rm_sh+
    bit #CELL_FLAG
    beq !rm_nx+
    bra !rm_dr+                 // Redraw wrong flag as 'X'
!rm_sh:
    bit #CELL_FLAG
    bne !rm_nx+                 // Correctly flagged mine stays 'F'
    ora #CELL_OPEN
    sta (ZP_CPTR_L),y
!rm_dr:
    lda ZP_CX; ldx ZP_CY; jsr draw_cell_ax
!rm_nx:
    inc ZP_CX; lda ZP_CX; cmp ZP_W; bcc !rm_x-
    inc ZP_CY; lda ZP_CY; cmp ZP_H; bcc !rm_y-
    rts

flag_all_mines:
    stz ZP_CY
!fm_y:
    stz ZP_CX
!fm_x:
    lda ZP_CX; ldx ZP_CY; jsr calc_cell_ptr
    ldy #$00; lda (ZP_CPTR_L),y
    bit #CELL_MINE
    beq !fm_nx+
    ora #CELL_FLAG
    sta (ZP_CPTR_L),y
    lda ZP_CX; ldx ZP_CY; jsr draw_cell_ax
!fm_nx:
    inc ZP_CX; lda ZP_CX; cmp ZP_W; bcc !fm_x-
    inc ZP_CY; lda ZP_CY; cmp ZP_H; bcc !fm_y-
    rts

update_hud:
    ldx #12; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_h_nm; ldy #>str_h_nm; jsr hw_puts

    lda #ANSI_FG_BWHT; jsr hw_vt_sgr
    ldx #<str_h_mn; ldy #>str_h_mn; jsr hw_puts
    lda ZP_MINES; sec; sbc ZP_FLAGS
    bpl !uh_p+
    lda #'-'; jsr hw_putc
    lda ZP_FLAGS; sec; sbc ZP_MINES
    jsr hw_put_dec2
    bra !uh_st+
!uh_p:
    jsr hw_put_dec2
    lda #' '; jsr hw_putc
!uh_st:
    // Status banner on Row 22
    ldx #20; ldy #22; jsr hw_vt_goto
    lda ZP_STATE
    beq !uh_clr+
    cmp #ST_WON
    beq !uh_win+
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_RED; jsr hw_vt_fg_bg
    ldx #<str_s_boom; ldy #>str_s_boom; jsr hw_puts
    jmp hw_vt_reset
!uh_win:
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BGRN; jsr hw_vt_fg_bg
    ldx #<str_s_win; ldy #>str_s_win; jsr hw_puts
    jmp hw_vt_reset
!uh_clr:
    jsr hw_vt_reset
    ldx #<str_s_clr; ldy #>str_s_clr; jsr hw_puts
    rts

update_lcd:
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd_t0; ldy #>str_lcd_t0; jsr hw_lcd_puts
    ldx #0; ldy #1; jsr hw_lcd_goto
    lda ZP_STATE
    cmp #ST_WON; beq !ul_w+
    cmp #ST_LOST; beq !ul_l+
    ldx #<str_lcd_m; ldy #>str_lcd_m; jsr hw_lcd_puts
    lda ZP_MINES; sec; sbc ZP_FLAGS
    bpl !ul_p+
    lda #$00
!ul_p:
    jsr hw_lcd_dec2
    ldx #<str_lcd_sp; ldy #>str_lcd_sp; jmp hw_lcd_puts
!ul_w:
    ldx #<str_lcd_w; ldy #>str_lcd_w; jmp hw_lcd_puts
!ul_l:
    ldx #<str_lcd_b; ldy #>str_lcd_b; jmp hw_lcd_puts

// ============================================================================
// Tables & Strings
// ============================================================================
diff_w:      .byte 9, 16, 24
diff_h:      .byte 9, 12, 16
diff_m:      .byte 10, 28, 65
diff_org_x:  .byte 31, 24, 16
diff_org_y:  .byte 7, 5, 4
diff_safe_l: .byte <(81 - 10), <(192 - 28), <(384 - 65)
diff_safe_h: .byte >(81 - 10), >(192 - 28), >(384 - 65)

row_off_lo:  .fill 16, <(BOARD + i * 24)
row_off_hi:  .fill 16, >(BOARD + i * 24)

num_col_tbl:
    .byte ANSI_FG_WHT           // 0
    .byte ANSI_FG_BBLU          // 1: Bright Blue
    .byte ANSI_FG_BGRN          // 2: Bright Green
    .byte ANSI_FG_BRED          // 3: Bright Red
    .byte ANSI_FG_BMAG          // 4: Bright Magenta
    .byte ANSI_FG_BYEL          // 5: Bright Yellow
    .byte ANSI_FG_BCYN          // 6: Bright Cyan
    .byte ANSI_FG_BWHT          // 7: Bright White
    .byte ANSI_FG_GRY           // 8: Grey

str_m_top:   .text "+----------------------------------+"; .byte 0
str_m_tit:   .text "|    M I N E S W E E P E R  VT100  |"; .byte 0
str_m_sel:   .text "SELECT DIFFICULTY LEVEL:"; .byte 0
str_m_d1:    .text "[1] BEGINNER     ( 9 x  9, 10 MINES)"; .byte 0
str_m_d2:    .text "[2] INTERMEDIATE (16 x 12, 28 MINES)"; .byte 0
str_m_d3:    .text "[3] EXPERT       (24 x 16, 65 MINES)"; .byte 0
str_m_c1:    .text "ARROWS/WASD: Move   SPACE/ENTER: Dig / Chord"; .byte 0
str_m_c2:    .text "F: Flag Mine   R: Restart   N: Menu   Q: Quit"; .byte 0
str_m_q:     .text "Press 1-3 to play, Q to quit"; .byte 0

str_h_nm:    .text "MINESWEEPER VT100   |   "; .byte 0
str_h_mn:    .text "MINES LEFT: "; .byte 0
str_g_ctl:   .text "ARW/WASD:Move  SPC:Dig/Chord  F:Flag  R:Reset  N:Menu  Q:Quit"; .byte 0
str_s_boom:  .text "  *** BOOM! MINE DETONATED! (R=RETRY N=MENU) ***  "; .byte 0
str_s_win:   .text "  *** MINEFIELD CLEARED! YOU WIN! (R/N) ***       "; .byte 0
str_s_clr:   .text "                                                  "; .byte 0

str_lcd_t0:  .text "  MINESWEEPER   "; .byte 0
str_lcd_t1:  .text " 1:BEG 2:INT 3:X"; .byte 0
str_lcd_m:   .text "MINES LEFT: "; .byte 0
str_lcd_sp:  .text "  "; .byte 0
str_lcd_w:   .text " YOU CLEARED IT!"; .byte 0
str_lcd_b:   .text " ** B O O M ! **"; .byte 0

// ============================================================================
// BSS Buffers (Zero-initialized RAM above binary)
// ============================================================================
prog_end:
.label sav_zp   = prog_end
.label BOARD    = sav_zp + 48
.label BFS_QX   = (BOARD + MAX_CELLS + $FF) & $FF00     // Page-aligned (512 B)
.label BFS_QY   = BFS_QX + $0200                        // Page-aligned (512 B)
.label bss_end  = BFS_QY + $0200
