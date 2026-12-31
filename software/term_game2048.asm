// ============================================================================
// 2048 — Standalone VT100 / ANSI Color Tile Edition for 65C02
// ============================================================================
// Hardware:   100% direct register I/O via vt100_hw.asm (ZERO ROM calls!)
// Origin:     $0301 (BASIC stub "10 CALL 781" -> machine code at $030D)
//
// Features:
//   - Big 7x3 ANSI color-coded tile blocks (2 through 32768!) on 80x25 VT100
//   - Authentic 2048 slide/merge physics (each tile merges at most once/move,
//     90% '2' / 10% '4' spawn only on valid moves, full Game Over detection)
//   - 2048 Victory banner with Endless Mode continuation (play past 2048!)
//   - Live Score, persistent Best Score, Move counter & 1-move Undo (U)
//   - Live HD44780 16x2 LCD score display + optional 6581 SID SFX
//   - Cleanly restores ZP ($20-$4F), VT100 cursor/colors, and SID on Q exit
//
// Controls:
//   ARROWS / WASD = Slide Tiles   U / BS = Undo   R = New Game   Q / ESC = Quit
// ============================================================================

.cpu _65c02
.encoding "ascii"

.file [name="bin/game2048.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

* = $0301 "2048 VT100 (BASIC Stub + Machine Code)"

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
// Layout Constants (4x4 board of 7x3 tiles at cols 6..38, rows 5..21)
// ----------------------------------------------------------------------------
.const BRD_X       = 6          // 1-based VT100 left border col
.const BRD_Y       = 5          // 1-based VT100 top border row

// ----------------------------------------------------------------------------
// Game Zero-Page Variables ($28-$4F)
// ----------------------------------------------------------------------------
.label ZP_SCORE_L  = $28
.label ZP_SCORE_H  = $29
.label ZP_BEST_L   = $2A
.label ZP_BEST_H   = $2B
.label ZP_MOV_L    = $2C
.label ZP_MOV_H    = $2D
.label ZP_MOVED    = $2E        // 1 if any tile moved/merged this turn
.label ZP_MERGED   = $2F        // 1 if any merge occurred (plays chime!)
.label ZP_GAMEOVER = $30        // 1 if no legal moves remain
.label ZP_WON      = $31        // 1 if player reached 2048
.label ZP_CAN_UNDO = $32        // 1 if undo snapshot is available
.label ZP_DIR      = $33        // 0=Left, 1=Right, 2=Up, 3=Down
.label ZP_IDX      = $34        // Loop index
.label ZP_ROW      = $35
.label ZP_COL      = $36
.label ZP_TX       = $37        // Tile screen col
.label ZP_TY       = $38        // Tile screen row
.label ZP_EXP      = $39        // Tile exponent (0..15)
.label ZP_T0       = $3A
.label ZP_T1       = $3B
.label ZP_T2       = $3C
.label ZP_PREV_SL  = $3D        // Undo score lo/hi
.label ZP_PREV_SH  = $3E
.label ZP_LINE0    = $3F        // 4-byte scratch line ($3F-$42)
.label ZP_LINE1    = $40
.label ZP_LINE2    = $41
.label ZP_LINE3    = $42
.label ZP_MAX_EXP  = $43        // Highest tile exponent on board

// ============================================================================
// Entry Point
// ============================================================================
main:
    ldx #<sav_zp
    ldy #>sav_zp
    jsr hw_save_zp

    jsr hw_rng_seed
    jsr hw_sid_init
    jsr hw_lcd_init
    jsr hw_vt_hide_cur

    // Clear persistent Best Score only if magic signature not set (keeps Best across games!)
    lda best_magic
    cmp #$48
    beq !keep_best+
    stz best_sav_l
    stz best_sav_h
    lda #$48
    sta best_magic
!keep_best:
    lda best_sav_l; sta ZP_BEST_L
    lda best_sav_h; sta ZP_BEST_H

new_game:
    stz ZP_SCORE_L; stz ZP_SCORE_H
    stz ZP_MOV_L;   stz ZP_MOV_H
    stz ZP_GAMEOVER
    stz ZP_WON
    stz ZP_CAN_UNDO
    stz ZP_MAX_EXP

    ldx #15
!cl_b:
    stz BOARD,x
    dex
    bpl !cl_b-

    jsr spawn_tile
    jsr spawn_tile
    jsr draw_static_ui
    jsr draw_all_tiles
    jsr update_stats
    jsr update_lcd

// ============================================================================
// Main Gameplay Loop
// ============================================================================
game_loop:
    jsr hw_wait_key
    cmp #'Q'; beq do_quit
    cmp #$1B; beq do_quit
    cmp #'R'; beq !gl_new+
    cmp #'U'; beq !gl_undo+
    cmp #$08; beq !gl_undo+
    cmp #$7F; beq !gl_undo+

    ldx ZP_GAMEOVER
    bne game_loop

    cmp #KEY_LT; beq !sl_l+
    cmp #'A';    beq !sl_l+
    cmp #KEY_RT; beq !sl_r+
    cmp #'D';    beq !sl_r+
    cmp #KEY_UP; beq !sl_u+
    cmp #'W';    beq !sl_u+
    cmp #KEY_DN; beq !sl_d+
    cmp #'S';    beq !sl_d+
    bra game_loop

!gl_new:
    jsr hw_sfx_click
    jmp new_game

!gl_undo:
    jsr do_undo
    bra game_loop

!sl_l: lda #$00; bra !do_sl+
!sl_r: lda #$01; bra !do_sl+
!sl_u: lda #$02; bra !do_sl+
!sl_d: lda #$03
!do_sl:
    sta ZP_DIR
    jsr perform_move
    jmp game_loop

do_quit:
    // Persist best score in RAM across runs
    lda ZP_BEST_L; sta best_sav_l
    lda ZP_BEST_H; sta best_sav_h

    jsr hw_sid_silence
    jsr hw_vt_reset
    jsr hw_vt_show_cur
    jsr hw_vt_cls
    ldx #<sav_zp
    ldy #>sav_zp
    jsr hw_rest_zp
    rts

// ============================================================================
// Slide & Merge Engine (Exact 2048 Rules, 1-Move Undo Snapshot)
// ============================================================================
perform_move:
    // Snapshot BOARD + SCORE into temporary buffer first
    ldx #15
!pm_sv:
    lda BOARD,x
    sta TMP_BOARD,x
    dex
    bpl !pm_sv-
    lda ZP_SCORE_L; sta ZP_T0
    lda ZP_SCORE_H; sta ZP_T1

    stz ZP_MOVED
    stz ZP_MERGED

    // Process all 4 lines (rows or columns) according to ZP_DIR (0=L, 1=R, 2=U, 3=D)
    stz ZP_IDX
!pm_ln:
    jsr extract_line
    jsr collapse_line
    jsr store_line
    inc ZP_IDX
    lda ZP_IDX
    cmp #$04
    bcc !pm_ln-

    lda ZP_MOVED
    bne !pm_valid+
    jsr hw_sfx_bad              // Illegal / no-op slide
    rts

!pm_valid:
    // Commit undo snapshot from TMP_BOARD + ZP_T0/T1
    ldx #15
!pm_un:
    lda TMP_BOARD,x
    sta PREV_BOARD,x
    dex
    bpl !pm_un-
    lda ZP_T0; sta ZP_PREV_SL
    lda ZP_T1; sta ZP_PREV_SH
    lda #$01;  sta ZP_CAN_UNDO

    inc ZP_MOV_L; bne !pm_m1+; inc ZP_MOV_H
!pm_m1:
    // Update Best Score if Score > Best
    lda ZP_BEST_H; cmp ZP_SCORE_H
    bcc !pm_nb+
    bne !pm_sp+
    lda ZP_BEST_L; cmp ZP_SCORE_L
    bcs !pm_sp+
!pm_nb:
    lda ZP_SCORE_L; sta ZP_BEST_L; sta best_sav_l
    lda ZP_SCORE_H; sta ZP_BEST_H; sta best_sav_h

!pm_sp:
    jsr spawn_tile
    jsr check_gameover

    lda ZP_GAMEOVER
    bne !pm_sbad+
    lda ZP_MERGED
    bne !pm_sgood+
    jsr hw_sfx_click
    bra !pm_dr+
!pm_sgood:
    jsr hw_sfx_good
    bra !pm_dr+
!pm_sbad:
    jsr hw_sfx_bad
!pm_dr:
    jsr draw_all_tiles
    jsr update_stats
    jsr update_lcd
    rts

// Extract 4 tiles for line ZP_IDX (0..3) in direction ZP_DIR -> ZP_LINE0..3
extract_line:
    lda ZP_DIR
    beq !el_l+
    cmp #$01; beq !el_r+
    cmp #$02; beq !el_u+
    // DOWN: col = ZP_IDX, rows 3,2,1,0
    ldx ZP_IDX
    lda BOARD+12,x; sta ZP_LINE0
    lda BOARD+8,x;  sta ZP_LINE1
    lda BOARD+4,x;  sta ZP_LINE2
    lda BOARD+0,x;  sta ZP_LINE3
    rts
!el_u:
    // UP: col = ZP_IDX, rows 0,1,2,3
    ldx ZP_IDX
    lda BOARD+0,x;  sta ZP_LINE0
    lda BOARD+4,x;  sta ZP_LINE1
    lda BOARD+8,x;  sta ZP_LINE2
    lda BOARD+12,x; sta ZP_LINE3
    rts
!el_l:
    // LEFT: row = ZP_IDX*4, cols 0,1,2,3
    lda ZP_IDX; asl; asl; tax
    lda BOARD+0,x;  sta ZP_LINE0
    lda BOARD+1,x;  sta ZP_LINE1
    lda BOARD+2,x;  sta ZP_LINE2
    lda BOARD+3,x;  sta ZP_LINE3
    rts
!el_r:
    // RIGHT: row = ZP_IDX*4, cols 3,2,1,0
    lda ZP_IDX; asl; asl; tax
    lda BOARD+3,x;  sta ZP_LINE0
    lda BOARD+2,x;  sta ZP_LINE1
    lda BOARD+1,x;  sta ZP_LINE2
    lda BOARD+0,x;  sta ZP_LINE3
    rts

// Store ZP_LINE0..3 back to BOARD for line ZP_IDX in direction ZP_DIR
store_line:
    lda ZP_DIR
    beq !sl_l2+
    cmp #$01; beq !sl_r2+
    cmp #$02; beq !sl_u2+
    ldx ZP_IDX
    lda ZP_LINE0; sta BOARD+12,x
    lda ZP_LINE1; sta BOARD+8,x
    lda ZP_LINE2; sta BOARD+4,x
    lda ZP_LINE3; sta BOARD+0,x
    rts
!sl_u2:
    ldx ZP_IDX
    lda ZP_LINE0; sta BOARD+0,x
    lda ZP_LINE1; sta BOARD+4,x
    lda ZP_LINE2; sta BOARD+8,x
    lda ZP_LINE3; sta BOARD+12,x
    rts
!sl_l2:
    lda ZP_IDX; asl; asl; tax
    lda ZP_LINE0; sta BOARD+0,x
    lda ZP_LINE1; sta BOARD+1,x
    lda ZP_LINE2; sta BOARD+2,x
    lda ZP_LINE3; sta BOARD+3,x
    rts
!sl_r2:
    lda ZP_IDX; asl; asl; tax
    lda ZP_LINE0; sta BOARD+3,x
    lda ZP_LINE1; sta BOARD+2,x
    lda ZP_LINE2; sta BOARD+1,x
    lda ZP_LINE3; sta BOARD+0,x
    rts

// Collapse ZP_LINE0..3 toward index 0 (compact -> single-pass merge -> compact)
collapse_line:
    jsr compact_line
    // Merge adjacent equal non-zero pairs once each
    ldx #$00
!cl_m:
    lda ZP_LINE0,x
    beq !cl_nx+
    cmp ZP_LINE0+1,x
    bne !cl_nx+
    // Merge!
    inc
    cmp #16
    bcc !cl_ok+
    lda #15                     // Clamp at 32768 (2^15)
!cl_ok:
    sta ZP_LINE0,x
    stz ZP_LINE0+1,x
    lda #$01
    sta ZP_MOVED
    sta ZP_MERGED
    // Track max tile & 2048 win!
    lda ZP_LINE0,x
    cmp ZP_MAX_EXP
    bcc !cl_sc+
    sta ZP_MAX_EXP
    cmp #11                     // 2^11 = 2048!
    bcc !cl_sc+
    lda #$01
    sta ZP_WON
!cl_sc:
    // Add tile value to 16-bit score
    ldy ZP_LINE0,x
    clc
    lda ZP_SCORE_L
    adc val_lo,y
    sta ZP_SCORE_L
    lda ZP_SCORE_H
    adc val_hi,y
    sta ZP_SCORE_H
!cl_nx:
    inx
    cpx #$03
    bcc !cl_m-
    // Fall through to second compact_line

// Shift all non-zero bytes in ZP_LINE0..3 left; sets ZP_MOVED=1 if any shifted
compact_line:
    ldx #$00                    // Write pointer
    ldy #$00                    // Read pointer
!cmp_l:
    lda ZP_LINE0,y
    beq !cmp_n+
    sta ZP_LINE0,x
    cpy #$00
    beq !cmp_s+
    sty ZP_T2
    cpx ZP_T2
    beq !cmp_s+
    lda #$00
    sta ZP_LINE0,y
    lda #$01
    sta ZP_MOVED
!cmp_s:
    inx
!cmp_n:
    iny
    cpy #$04
    bcc !cmp_l-
    rts

// Spawn a new tile (90% '2', 10% '4') into a random empty cell
spawn_tile:
    // Count empty cells into ZP_T0
    stz ZP_T0
    ldx #15
!st_cnt:
    lda BOARD,x
    bne !st_c1+
    inc ZP_T0
!st_c1:
    dex
    bpl !st_cnt-
    lda ZP_T0
    beq !st_dn+

    // Pick random index 0..ZP_T0-1
!st_rnd:
    jsr hw_rand
    and #$0F
    cmp ZP_T0
    bcs !st_rnd-
    sta ZP_T1                   // Target empty-cell rank

    // Find that empty cell
    ldx #$00
!st_fnd:
    lda BOARD,x
    bne !st_fn+
    lda ZP_T1
    beq !st_put+
    dec ZP_T1
!st_fn:
    inx
    cpx #16
    bcc !st_fnd-
    rts
!st_put:
    // 10% chance of 4 (exp 2) when hw_rand < 26 (~10.1%), else 2 (exp 1)
    jsr hw_rand
    cmp #26
    bcc !st_4+
    lda #$01
    bra !st_w+
!st_4:
    lda #$02
!st_w:
    sta BOARD,x
    cmp ZP_MAX_EXP
    bcc !st_dn+
    sta ZP_MAX_EXP
!st_dn:
    rts

// Set ZP_GAMEOVER=1 iff board is full and no horizontal or vertical neighbors match
check_gameover:
    stz ZP_GAMEOVER
    // Any empty cell?
    ldx #15
!cg_e:
    lda BOARD,x
    beq !cg_ok+
    dex
    bpl !cg_e-

    // Check horizontal adjacent pairs (cols 0..2 in each row)
    ldx #$00
!cg_h:
    txa; and #$03; cmp #$03; beq !cg_hn+
    lda BOARD,x
    cmp BOARD+1,x
    beq !cg_ok+
!cg_hn:
    inx; cpx #16; bcc !cg_h-

    // Check vertical adjacent pairs (rows 0..2)
    ldx #$00
!cg_v:
    lda BOARD,x
    cmp BOARD+4,x
    beq !cg_ok+
    inx; cpx #12; bcc !cg_v-

    lda #$01
    sta ZP_GAMEOVER
!cg_ok:
    rts

do_undo:
    lda ZP_CAN_UNDO
    beq !du_dn+
    stz ZP_CAN_UNDO
    stz ZP_GAMEOVER
    ldx #15
!du_cp:
    lda PREV_BOARD,x
    sta BOARD,x
    dex
    bpl !du_cp-
    lda ZP_PREV_SL; sta ZP_SCORE_L
    lda ZP_PREV_SH; sta ZP_SCORE_H
    lda ZP_MOV_L; bne !du_m+; dec ZP_MOV_H
!du_m: dec ZP_MOV_L
    jsr hw_sfx_click
    jsr draw_all_tiles
    jsr update_stats
    jsr update_lcd
!du_dn:
    rts

// ============================================================================
// VT100 Big Color-Block Rendering (7x3 Tiles + Side Score Panel) & LCD
// ============================================================================
draw_static_ui:
    jsr hw_vt_cls

    // Header Row 2
    ldx #6; ldy #2; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_title; ldy #>str_title; jsr hw_puts

    // Draw 4x4 grid outer & inner borders (5 horizontal dividers + side bars)
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    stz ZP_ROW
!dsu_h:
    lda ZP_ROW; asl; asl; clc; adc #BRD_Y; tay
    ldx #BRD_X
    jsr hw_vt_goto
    ldx #<str_grid_h; ldy #>str_grid_h; jsr hw_puts
    inc ZP_ROW; lda ZP_ROW; cmp #$05; bcc !dsu_h-

    // Vertical grid separators between the horizontal bars
    stz ZP_ROW
!dsu_v:
    lda ZP_ROW; asl; asl; clc; adc #(BRD_Y + 1); sta ZP_TY
    ldx #$03
!dsu_vr:
    phx
    ldx #BRD_X; ldy ZP_TY; jsr hw_vt_goto
    ldx #<str_grid_v; ldy #>str_grid_v; jsr hw_puts
    inc ZP_TY
    plx; dex; bne !dsu_vr-
    inc ZP_ROW; lda ZP_ROW; cmp #$04; bcc !dsu_v-

    // Right-hand info panel (cols 44..75)
    ldx #44; ldy #5; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_p_box; ldy #>str_p_box; jsr hw_puts

    ldx #44; ldy #6; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; jsr hw_vt_sgr
    ldx #<str_p_sc; ldy #>str_p_sc; jsr hw_puts

    ldx #44; ldy #7; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_p_sp; ldy #>str_p_sp; jsr hw_puts

    ldx #44; ldy #8; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_p_bs; ldy #>str_p_bs; jsr hw_puts

    ldx #44; ldy #9; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_p_sp; ldy #>str_p_sp; jsr hw_puts

    ldx #44; ldy #10; jsr hw_vt_goto
    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    ldx #<str_p_mv; ldy #>str_p_mv; jsr hw_puts

    ldx #44; ldy #11; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_p_sp; ldy #>str_p_sp; jsr hw_puts

    ldx #44; ldy #12; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_p_box; ldy #>str_p_box; jsr hw_puts

    ldx #44; ldy #14; jsr hw_vt_goto
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx #<str_c1; ldy #>str_c1; jsr hw_puts

    ldx #44; ldy #15; jsr hw_vt_goto
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    ldx #<str_c2; ldy #>str_c2; jsr hw_puts

    ldx #44; ldy #16; jsr hw_vt_goto
    ldx #<str_c3; ldy #>str_c3; jsr hw_puts

    ldx #44; ldy #17; jsr hw_vt_goto
    ldx #<str_c4; ldy #>str_c4; jsr hw_puts

    jmp hw_vt_reset

draw_all_tiles:
    stz ZP_ROW
!dat_r:
    stz ZP_COL
!dat_c:
    lda ZP_ROW; asl; asl; ora ZP_COL; tax
    lda BOARD,x
    sta ZP_EXP

    // Tile interior top-left: col = BRD_X + 1 + col*8, row = BRD_Y + 1 + row*4
    lda ZP_COL; asl; asl; asl; clc; adc #(BRD_X + 1); sta ZP_TX
    lda ZP_ROW; asl; asl; clc; adc #(BRD_Y + 1); sta ZP_TY

    // Set tile ANSI fg + bg color
    ldx ZP_EXP
    lda tile_fg_tbl,x
    ldy tile_bg_tbl,x
    tya
    pha
    lda tile_fg_tbl,x
    plx
    jsr hw_vt_fg_bg

    // Row 0 of 7x3 tile: 7 colored spaces
    ldx ZP_TX; ldy ZP_TY; jsr hw_vt_goto
    ldx #<str_7sp; ldy #>str_7sp; jsr hw_puts

    // Row 1 of 7x3 tile: centered 7-char value string
    ldx ZP_TX; lda ZP_TY; inc; tay; jsr hw_vt_goto
    ldx ZP_EXP
    lda tstr_lo,x; pha
    lda tstr_hi,x; tay
    pla; tax
    jsr hw_puts

    // Row 2 of 7x3 tile: 7 colored spaces
    ldx ZP_TX; lda ZP_TY; clc; adc #$02; tay; jsr hw_vt_goto
    ldx #<str_7sp; ldy #>str_7sp; jsr hw_puts
    jsr hw_vt_reset

    inc ZP_COL; lda ZP_COL; cmp #$04; bcc !dat_c-
    inc ZP_ROW; lda ZP_ROW; cmp #$04; bcc !dat_r-
    rts

update_stats:
    lda #ANSI_FG_BWHT; jsr hw_vt_sgr
    ldx #56; ldy #6; jsr hw_vt_goto
    lda ZP_SCORE_L; sta HW_DEC_L
    lda ZP_SCORE_H; sta HW_DEC_H
    jsr hw_put_u16_5

    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #56; ldy #8; jsr hw_vt_goto
    lda ZP_BEST_L; sta HW_DEC_L
    lda ZP_BEST_H; sta HW_DEC_H
    jsr hw_put_u16_5

    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    ldx #56; ldy #10; jsr hw_vt_goto
    lda ZP_MOV_L; sta HW_DEC_L
    lda ZP_MOV_H; sta HW_DEC_H
    jsr hw_put_u16_5

    // Status banner on Row 20, Col 44
    ldx #44; ldy #20; jsr hw_vt_goto
    lda ZP_GAMEOVER
    bne !us_over+
    lda ZP_WON
    bne !us_win+
    jsr hw_vt_reset
    ldx #<str_st_clr; ldy #>str_st_clr; jmp hw_puts
!us_over:
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_RED; jsr hw_vt_fg_bg
    ldx #<str_st_over; ldy #>str_st_over; jsr hw_puts
    jmp hw_vt_reset
!us_win:
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BGRN; jsr hw_vt_fg_bg
    ldx #<str_st_win; ldy #>str_st_win; jsr hw_puts
    jmp hw_vt_reset

update_lcd:
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd_0; ldy #>str_lcd_0; jsr hw_lcd_puts
    lda ZP_BEST_L; sta HW_DEC_L
    lda ZP_BEST_H; sta HW_DEC_H
    jsr lcd_put_u16_5

    ldx #0; ldy #1; jsr hw_lcd_goto
    lda ZP_GAMEOVER
    bne !ul_ov+
    ldx #<str_lcd_1; ldy #>str_lcd_1; jsr hw_lcd_puts
    lda ZP_SCORE_L; sta HW_DEC_L
    lda ZP_SCORE_H; sta HW_DEC_H
    jmp lcd_put_u16_5
!ul_ov:
    ldx #<str_lcd_ov; ldy #>str_lcd_ov; jmp hw_lcd_puts

// Print 16-bit HW_DEC_L/H right-aligned in 5 chars to HD44780 LCD
lcd_put_u16_5:
    stz HW_TMP1
    ldy #$00
!lp5_d:
    ldx #'0'
!lp5_s:
    lda HW_DEC_L; sec; sbc hw_dec16_lo,y; pha
    lda HW_DEC_H; sbc hw_dec16_hi,y
    bcc !lp5_nx+
    sta HW_DEC_H; pla; sta HW_DEC_L; inx; bra !lp5_s-
!lp5_nx:
    pla
    cpy #$04; beq !lp5_pr+
    cpx #'0'; bne !lp5_nz+
    lda HW_TMP1; bne !lp5_pr+
    lda #' '; jsr hw_lcd_putc; bra !lp5_sk+
!lp5_nz:
    inc HW_TMP1
!lp5_pr:
    txa; jsr hw_lcd_putc
!lp5_sk:
    iny; cpy #$05; bcc !lp5_d-
    rts

// ============================================================================
// Tile Tables & Strings
// ============================================================================
val_lo:
    .byte <0, <2, <4, <8, <16, <32, <64, <128
    .byte <256, <512, <1024, <2048, <4096, <8192, <16384, <32768
val_hi:
    .byte >0, >2, >4, >8, >16, >32, >64, >128
    .byte >256, >512, >1024, >2048, >4096, >8192, >16384, >32768

// Vivid ANSI fg/bg color per exponent (0..15)
tile_fg_tbl:
    .byte ANSI_FG_GRY           // 0: empty
    .byte ANSI_FG_BLK           // 1: 2
    .byte ANSI_FG_BLK           // 2: 4
    .byte ANSI_FG_BLK           // 3: 8
    .byte ANSI_FG_BWHT          // 4: 16
    .byte ANSI_FG_BWHT          // 5: 32
    .byte ANSI_FG_BWHT          // 6: 64
    .byte ANSI_FG_BLK           // 7: 128
    .byte ANSI_FG_BLK           // 8: 256
    .byte ANSI_FG_BWHT          // 9: 512
    .byte ANSI_FG_BWHT          // 10: 1024
    .byte ANSI_FG_BLK           // 11: 2048
    .byte ANSI_FG_BWHT          // 12: 4096
    .byte ANSI_FG_BWHT          // 13: 8192
    .byte ANSI_FG_BWHT          // 14: 16384
    .byte ANSI_FG_BWHT          // 15: 32768

tile_bg_tbl:
    .byte ANSI_BG_BLK           // 0: empty
    .byte ANSI_BG_WHT           // 1: 2
    .byte ANSI_BG_BWHT          // 2: 4
    .byte ANSI_BG_YEL           // 3: 8
    .byte ANSI_BG_RED           // 4: 16
    .byte ANSI_BG_BRED          // 5: 32
    .byte ANSI_BG_MAG           // 6: 64
    .byte ANSI_BG_BYEL          // 7: 128
    .byte ANSI_BG_BCYN          // 8: 256
    .byte ANSI_BG_BLU           // 9: 512
    .byte ANSI_BG_BMAG          // 10: 1024
    .byte ANSI_BG_BGRN          // 11: 2048
    .byte ANSI_BG_BBLU          // 12: 4096
    .byte ANSI_BG_GRN           // 13: 8192
    .byte ANSI_BG_CYN           // 14: 16384
    .byte ANSI_BG_RED           // 15: 32768

tstr_lo:
    .byte <ts0, <ts1, <ts2, <ts3, <ts4, <ts5, <ts6, <ts7
    .byte <ts8, <ts9, <ts10, <ts11, <ts12, <ts13, <ts14, <ts15
tstr_hi:
    .byte >ts0, >ts1, >ts2, >ts3, >ts4, >ts5, >ts6, >ts7
    .byte >ts8, >ts9, >ts10, >ts11, >ts12, >ts13, >ts14, >ts15

ts0:  .text "   .   "; .byte 0
ts1:  .text "   2   "; .byte 0
ts2:  .text "   4   "; .byte 0
ts3:  .text "   8   "; .byte 0
ts4:  .text "  16   "; .byte 0
ts5:  .text "  32   "; .byte 0
ts6:  .text "  64   "; .byte 0
ts7:  .text "  128  "; .byte 0
ts8:  .text "  256  "; .byte 0
ts9:  .text "  512  "; .byte 0
ts10: .text " 1024  "; .byte 0
ts11: .text " 2048  "; .byte 0
ts12: .text " 4096  "; .byte 0
ts13: .text " 8192  "; .byte 0
ts14: .text " 16384 "; .byte 0
ts15: .text " 32768 "; .byte 0

str_title:   .text "=============  2 0 4 8   (VT100 COLOR EDITION)  ============="; .byte 0
str_grid_h:  .text "+-------+-------+-------+-------+"; .byte 0
str_grid_v:  .text "|       |       |       |       |"; .byte 0
str_7sp:     .text "       "; .byte 0
str_p_box:   .text "+--------------------------+"; .byte 0
str_p_sp:    .text "|                          |"; .byte 0
str_p_sc:    .text "|  SCORE:                  |"; .byte 0
str_p_bs:    .text "|  BEST:                   |"; .byte 0
str_p_mv:    .text "|  MOVES:                  |"; .byte 0
str_c1:      .text "ARROWS / WASD : Slide Tiles"; .byte 0
str_c2:      .text "U / BACKSPACE : Undo Move"; .byte 0
str_c3:      .text "R             : New Game"; .byte 0
str_c4:      .text "Q / ESC       : Quit"; .byte 0
str_st_win:  .text " * 2048 REACHED! KEEP GOING! * "; .byte 0
str_st_over: .text " * GAME OVER! (U=UNDO R=NEW) * "; .byte 0
str_st_clr:  .text "                               "; .byte 0

str_lcd_0:   .text "2048 BEST: "; .byte 0
str_lcd_1:   .text "SCORE:     "; .byte 0
str_lcd_ov:  .text "** GAME OVER! **"; .byte 0

// Persistent Best Score storage inside program RAM
best_magic:  .byte 0
best_sav_l:  .byte 0
best_sav_h:  .byte 0

// ============================================================================
// BSS Buffers
// ============================================================================
prog_end:
.label sav_zp     = prog_end
.label BOARD      = sav_zp + 48
.label PREV_BOARD = BOARD + 16
.label TMP_BOARD  = PREV_BOARD + 16
.label bss_end    = TMP_BOARD + 16
