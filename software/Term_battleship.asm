// ============================================================================
// BATTLESHIP vs 6502 AI (65C02 VT100/ANSI Edition)
// ============================================================================
// Option 9a — 100% ROM-Independent (Zero KERNAL / BASIC / Monitor calls!)
// Uses shared hardware library: software/vt100_hw.asm
//
// Features:
//   - Side-by-side 10x10 Naval Grids on 80x25 VT100:
//       YOUR FLEET (left) + ENEMY RADAR (right) + Live Ship Status Table
//   - 5 Classic Warships (Carrier 5, Battleship 4, Cruiser 3, Sub 3, Destroyer 2)
//   - Smart 6502 Hunt + Target AI:
//       * Checkerboard parity scanning in Hunt mode
//       * Orthogonal neighbor target queue upon scoring a hit to sink ships!
//   - Color-coded combat display, dual salvo battle log, end-of-game reveal
//   - Live HD44780 16x2 LCD score + optional 6581 SID sound effects
//   - Includes Microsoft BASIC loader stub at $0301 (10 CALL 781)
//
// Controls:
//   ARROWS / WASD : Aim Radar Crosshair on Enemy Grid
//   SPACE / ENTER : Fire Salvo at targeted cell
//   R             : Start New Battle (re-randomize both fleets)
//   Q             : Quit cleanly back to BASIC / Monitor
// ============================================================================

.cpu _65c02
.encoding "ascii"
.file [name="bin/battleship.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

* = $0301 "Battleship vs 6502 AI (BASIC Stub + Machine Code)"

    // Microsoft BASIC Loader Stub: 10 CALL 781 ($030D)
    basic_stub:
        .word !next_line+
        .word 10
        .byte $C5
        .text " 781"
        .byte $00
    !next_line:
        .word $0000

    jmp main

#import "vt100_hw.asm"

// ----------------------------------------------------------------------------
// Game Zero Page ($28-$4F; saved/restored around execution)
// ----------------------------------------------------------------------------
.label ZP_CUR_R     = $28       // Radar cursor row 0..9
.label ZP_CUR_C     = $29       // Radar cursor col 0..9
.label ZP_P_HITS    = $2A       // Player hits scored (0..17)
.label ZP_E_HITS    = $2B       // Enemy AI hits scored (0..17)
.label ZP_OVER      = $2C       // 0=playing, 1=player won, 2=AI won
.label ZP_AI_QLEN   = $2D       // Entries in AI target queue (0..32)
.label ZP_GRID_L    = $2E       // Pointer for shared fleet placer
.label ZP_GRID_H    = $2F
.label ZP_SHIP_ID   = $30       // 1..5
.label ZP_SHIP_LEN  = $31       // 5,4,3,3,2
.label ZP_DIR       = $32       // 0=horiz, 1=vert
.label ZP_R         = $33
.label ZP_C         = $34
.label ZP_IDX       = $35
.label ZP_TMP0      = $36
.label ZP_TMP1      = $37
.label ZP_KEY       = $38
.label ZP_P_LASTR   = $39       // Last player shot row ($FF = none)
.label ZP_P_LASTC   = $3A       // Last player shot col
.label ZP_P_RES     = $3B       // 0=none, 1=miss, 2=hit, 3=sunk, 4=already
.label ZP_P_SUNKID  = $3C
.label ZP_E_LASTR   = $3D       // Last AI shot row ($FF = none)
.label ZP_E_LASTC   = $3E       // Last AI shot col
.label ZP_E_RES     = $3F       // 0=none, 1=miss, 2=hit, 3=sunk
.label ZP_E_SUNKID  = $40
.label ZP_SHOTS     = $41       // Player salvo count

.const CELL_SHOT    = $10       // Bit 4 = cell has been fired upon
.const SHIP_MASK    = $07       // Bits 0..2 = ship ID (1..5, 0=water)
.const TOTAL_HITS   = 17        // 5 + 4 + 3 + 3 + 2
.const AI_Q_MAX     = 32

// ============================================================================
// Main Entry Point
// ============================================================================
main:
    ldx #<sav_zp
    ldy #>sav_zp
    jsr hw_save_zp

    jsr hw_rng_seed
    jsr hw_lcd_init
    jsr hw_sid_init
    jsr hw_vt_hide_cur

    jsr new_battle
    jsr draw_static_ui

game_loop:
    jsr draw_dynamic_ui
    jsr update_lcd

    jsr hw_wait_key
    sta ZP_KEY

    cmp #'Q'
    bne !not_q+
    jmp do_quit
!not_q:
    cmp #'R'
    bne !not_r+
    jsr hw_sfx_click
    jsr new_battle
    jmp game_loop
!not_r:
    lda ZP_OVER
    beq !playing+
    jmp game_loop
!playing:
    lda ZP_KEY
    cmp #KEY_UP; beq !mv_u+
    cmp #'W';    beq !mv_u+
    cmp #KEY_DN; beq !mv_d+
    cmp #'S';    beq !mv_d+
    cmp #KEY_LT; beq !mv_l+
    cmp #'A';    beq !mv_l+
    cmp #KEY_RT; beq !mv_r+
    cmp #'D';    beq !mv_r+
    cmp #' ';    beq !do_fire+
    cmp #$0D;    beq !do_fire+
    jmp game_loop

!mv_u:
    lda ZP_CUR_R
    beq !mv_end+
    dec ZP_CUR_R
    jmp game_loop
!mv_d:
    lda ZP_CUR_R
    cmp #9
    bcs !mv_end+
    inc ZP_CUR_R
    jmp game_loop
!mv_l:
    lda ZP_CUR_C
    beq !mv_end+
    dec ZP_CUR_C
    jmp game_loop
!mv_r:
    lda ZP_CUR_C
    cmp #9
    bcs !mv_end+
    inc ZP_CUR_C
!mv_end:
    jmp game_loop

!do_fire:
    jsr player_fire
    jmp game_loop

do_quit:
    jsr hw_sid_silence
    jsr hw_vt_reset
    jsr hw_vt_cls
    jsr hw_vt_show_cur
    ldx #<sav_zp
    ldy #>sav_zp
    jsr hw_rest_zp
    rts

// ============================================================================
// Initialize New Battle & Place Both Fleets
// ============================================================================
new_battle:
    lda #4
    sta ZP_CUR_R
    sta ZP_CUR_C
    stz ZP_P_HITS
    stz ZP_E_HITS
    stz ZP_OVER
    stz ZP_AI_QLEN
    stz ZP_P_RES
    stz ZP_E_RES
    stz ZP_SHOTS
    lda #$FF
    sta ZP_P_LASTR
    sta ZP_E_LASTR

    // Clear both 100-byte grids
    ldx #99
!nb_clr:
    stz P_GRID,x
    stz E_GRID,x
    dex
    bpl !nb_clr-

    // Init ship HP arrays (index 1..5)
    ldx #5
!nb_hp:
    lda ship_lens,x
    sta P_HP,x
    sta E_HP,x
    dex
    bne !nb_hp-

    // Place Player fleet
    lda #<P_GRID; sta ZP_GRID_L
    lda #>P_GRID; sta ZP_GRID_H
    jsr place_fleet

    // Place Enemy AI fleet
    lda #<E_GRID; sta ZP_GRID_L
    lda #>E_GRID; sta ZP_GRID_H
    jmp place_fleet

// ============================================================================
// Randomly Place 5 Ships on Grid at (ZP_GRID_L/H)
// ============================================================================
place_fleet:
    lda #$01
    sta ZP_SHIP_ID
!pf_ship:
    ldx ZP_SHIP_ID
    lda ship_lens,x
    sta ZP_SHIP_LEN

!pf_try:
    // Random orientation: 0=horiz, 1=vert
    jsr hw_rand
    and #$01
    sta ZP_DIR

    // Pick valid start (R, C)
    lda ZP_DIR
    bne !pf_v+
    // Horizontal: R in 0..9, C in 0..(10-len)
    lda #10; jsr rand_mod; sta ZP_R
    lda #11; sec; sbc ZP_SHIP_LEN; jsr rand_mod; sta ZP_C
    bra !pf_chk+
!pf_v:
    // Vertical: R in 0..(10-len), C in 0..9
    lda #11; sec; sbc ZP_SHIP_LEN; jsr rand_mod; sta ZP_R
    lda #10; jsr rand_mod; sta ZP_C

!pf_chk:
    // Verify all ZP_SHIP_LEN cells are empty (0)
    ldx ZP_R
    lda mul10,x
    clc
    adc ZP_C
    sta ZP_IDX                  // start index
    tay
    ldx ZP_SHIP_LEN
!pf_cl:
    lda (ZP_GRID_L),y
    bne !pf_try-                // Collision -> retry!
    lda ZP_DIR
    bne !pf_cv+
    iny
    bra !pf_cn+
!pf_cv:
    tya; clc; adc #10; tay
!pf_cn:
    dex
    bne !pf_cl-

    // Write ship ID into grid
    ldy ZP_IDX
    ldx ZP_SHIP_LEN
!pf_wr:
    lda ZP_SHIP_ID
    sta (ZP_GRID_L),y
    lda ZP_DIR
    bne !pf_wv+
    iny
    bra !pf_wn+
!pf_wv:
    tya; clc; adc #10; tay
!pf_wn:
    dex
    bne !pf_wr-

    inc ZP_SHIP_ID
    lda ZP_SHIP_ID
    cmp #$06
    bcc !pf_ship-
    rts

// Return random byte in 0..(A-1) (A <= 16)
rand_mod:
    sta ZP_TMP0
!rm_lp:
    jsr hw_rand
    and #$0F
    cmp ZP_TMP0
    bcs !rm_lp-
    rts

// ============================================================================
// Player Fires Salvo at (ZP_CUR_R, ZP_CUR_C) -> Then AI Counter-Fires
// ============================================================================
player_fire:
    ldx ZP_CUR_R
    lda mul10,x
    clc
    adc ZP_CUR_C
    tax
    lda E_GRID,x
    and #CELL_SHOT
    beq !pf_ok+
    // Already targeted this cell!
    lda #$04
    sta ZP_P_RES
    jsr hw_sfx_bad
    rts

!pf_ok:
    inc ZP_SHOTS
    lda ZP_CUR_R; sta ZP_P_LASTR
    lda ZP_CUR_C; sta ZP_P_LASTC
    lda E_GRID,x
    ora #CELL_SHOT
    sta E_GRID,x
    and #SHIP_MASK
    beq !pf_miss+

    // Player HIT!
    tay                         // Y = ship ID 1..5
    inc ZP_P_HITS
    lda E_HP,y
    dec
    sta E_HP,y
    bne !pf_hitonly+
    // Sunk enemy ship!
    sty ZP_P_SUNKID
    lda #$03
    sta ZP_P_RES
    jsr hw_sfx_good
    bra !pf_chkwin+
!pf_hitonly:
    lda #$02
    sta ZP_P_RES
    jsr hw_sfx_good
    bra !pf_chkwin+

!pf_miss:
    lda #$01
    sta ZP_P_RES
    jsr hw_sfx_click

!pf_chkwin:
    lda ZP_P_HITS
    cmp #TOTAL_HITS
    bcc !do_ai+
    lda #$01
    sta ZP_OVER
    jsr hw_sfx_good
    rts

!do_ai:
    jmp ai_fire

// ============================================================================
// Smart 6502 Hunt + Target AI Salvo
// ============================================================================
ai_fire:
    // 1. Target Mode: pop queued neighbor cells until finding an unshot cell
!ai_pop:
    lda ZP_AI_QLEN
    beq !ai_hunt+
    dec ZP_AI_QLEN
    ldx ZP_AI_QLEN
    lda AI_QUEUE,x
    tax
    lda P_GRID,x
    and #CELL_SHOT
    bne !ai_pop-
    stx ZP_IDX
    bra !ai_shoot+

    // 2. Hunt Mode: try 40 random checkerboard cells (r+c even)
!ai_hunt:
    lda #40
    sta ZP_TMP1
!ai_hl:
    lda #10; jsr rand_mod; sta ZP_R
    lda #10; jsr rand_mod; sta ZP_C
    lda ZP_R
    clc
    adc ZP_C
    and #$01
    bne !ai_hn+                 // Keep checkerboard parity
    ldx ZP_R
    lda mul10,x
    clc
    adc ZP_C
    tax
    lda P_GRID,x
    and #CELL_SHOT
    bne !ai_hn+
    stx ZP_IDX
    bra !ai_shoot+
!ai_hn:
    dec ZP_TMP1
    bne !ai_hl-

    // 3. Deterministic fallback: first unshot checkerboard cell, then any unshot
    stz ZP_R
!ai_fb1:
    stz ZP_C
!ai_fb1c:
    lda ZP_R
    clc
    adc ZP_C
    and #$01
    bne !ai_fb1n+
    ldx ZP_R
    lda mul10,x
    clc
    adc ZP_C
    tax
    lda P_GRID,x
    and #CELL_SHOT
    bne !ai_fb1n+
    stx ZP_IDX
    bra !ai_shoot+
!ai_fb1n:
    inc ZP_C
    lda ZP_C; cmp #10; bcc !ai_fb1c-
    inc ZP_R
    lda ZP_R; cmp #10; bcc !ai_fb1-

    // Any remaining unshot cell (guaranteed to exist since E_HITS < 17)
    ldx #0
!ai_fb2:
    lda P_GRID,x
    and #CELL_SHOT
    beq !ai_got2+
    inx
    cpx #100
    bcc !ai_fb2-
    rts
!ai_got2:
    stx ZP_IDX

    // --- Execute AI shot at ZP_IDX ---
!ai_shoot:
    // Decode ZP_IDX -> ZP_E_LASTR, ZP_E_LASTC
    lda ZP_IDX
    ldx #$00
!ai_div:
    cmp #10
    bcc !ai_divd+
    sec
    sbc #10
    inx
    bra !ai_div-
!ai_divd:
    stx ZP_E_LASTR
    sta ZP_E_LASTC

    ldx ZP_IDX
    lda P_GRID,x
    ora #CELL_SHOT
    sta P_GRID,x
    and #SHIP_MASK
    beq !ai_miss+

    // AI HIT!
    tay                         // Y = player ship ID 1..5
    inc ZP_E_HITS
    lda P_HP,y
    dec
    sta P_HP,y
    bne !ai_hitonly+
    sty ZP_E_SUNKID
    lda #$03
    sta ZP_E_RES
    bra !ai_qnb+
!ai_hitonly:
    lda #$02
    sta ZP_E_RES

    // Queue orthogonal unshot neighbors of (ZP_E_LASTR, ZP_E_LASTC)
!ai_qnb:
    // North (R-1, C)
    lda ZP_E_LASTR
    beq !aq_s+
    dec
    ldx ZP_E_LASTC
    jsr ai_push_rc
!aq_s:
    // South (R+1, C)
    lda ZP_E_LASTR
    cmp #9
    bcs !aq_w+
    inc
    ldx ZP_E_LASTC
    jsr ai_push_rc
!aq_w:
    // West (R, C-1)
    ldx ZP_E_LASTC
    beq !aq_e+
    dex
    lda ZP_E_LASTR
    jsr ai_push_rc
!aq_e:
    // East (R, C+1)
    ldx ZP_E_LASTC
    cpx #9
    bcs !ai_chkwin+
    inx
    lda ZP_E_LASTR
    jsr ai_push_rc

!ai_chkwin:
    lda ZP_E_HITS
    cmp #TOTAL_HITS
    bcc !ai_done+
    lda #$02
    sta ZP_OVER
    jsr hw_sfx_bad
!ai_done:
    rts

!ai_miss:
    lda #$01
    sta ZP_E_RES
    rts

// Push cell (A=row, X=col) onto AI_QUEUE if unshot and room available
ai_push_rc:
    sta ZP_TMP0
    tay
    lda mul10,y
    stx ZP_TMP1
    clc
    adc ZP_TMP1
    tax
    lda P_GRID,x
    and #CELL_SHOT
    bne !apr_no+
    lda ZP_AI_QLEN
    cmp #AI_Q_MAX
    bcs !apr_no+
    tay
    txa
    sta AI_QUEUE,y
    inc ZP_AI_QLEN
!apr_no:
    rts

// ============================================================================
// VT100 Rendering
// ============================================================================
draw_static_ui:
    jsr hw_vt_cls
    // Header (Row 1)
    ldx #1; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx #<str_hdr; ldy #>str_hdr; jsr hw_puts
    jsr hw_vt_reset

    // Grid titles (Row 3)
    ldx #5; ldy #3; jsr hw_vt_goto
    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    ldx #<str_your; ldy #>str_your; jsr hw_puts

    ldx #36; ldy #3; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_enem; ldy #>str_enem; jsr hw_puts

    ldx #63; ldy #3; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_flt; ldy #>str_flt; jsr hw_puts
    jsr hw_vt_reset

    // Column headers (Row 4)
    ldx #5; ldy #4; jsr hw_vt_goto
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx #<str_cols; ldy #>str_cols; jsr hw_puts
    ldx #36; ldy #4; jsr hw_vt_goto
    ldx #<str_cols; ldy #>str_cols; jsr hw_puts

    // Top & bottom borders (Rows 5 and 16)
    ldx #3; ldy #5; jsr hw_vt_goto
    lda #ANSI_FG_BLU; jsr hw_vt_sgr
    ldx #<str_bdr; ldy #>str_bdr; jsr hw_puts
    ldx #34; ldy #5; jsr hw_vt_goto
    ldx #<str_bdr; ldy #>str_bdr; jsr hw_puts

    ldx #3; ldy #16; jsr hw_vt_goto
    ldx #<str_bdr; ldy #>str_bdr; jsr hw_puts
    ldx #34; ldy #16; jsr hw_vt_goto
    ldx #<str_bdr; ldy #>str_bdr; jsr hw_puts

    // Row labels A..J + side bars (Rows 6..15)
    stz ZP_R
!ds_rl:
    lda ZP_R
    clc
    adc #6
    tay
    // Left grid label
    ldx #1; jsr hw_vt_goto
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    lda ZP_R; clc; adc #'A'; jsr hw_putc
    lda #' '; jsr hw_putc
    lda #ANSI_FG_BLU; jsr hw_vt_sgr
    lda #'|'; jsr hw_putc
    ldx #25; lda ZP_R; clc; adc #6; tay; jsr hw_vt_goto
    lda #'|'; jsr hw_putc

    // Right grid label
    ldx #32; lda ZP_R; clc; adc #6; tay; jsr hw_vt_goto
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    lda ZP_R; clc; adc #'A'; jsr hw_putc
    lda #' '; jsr hw_putc
    lda #ANSI_FG_BLU; jsr hw_vt_sgr
    lda #'|'; jsr hw_putc
    ldx #56; lda ZP_R; clc; adc #6; tay; jsr hw_vt_goto
    lda #'|'; jsr hw_putc

    inc ZP_R
    lda ZP_R; cmp #10; bcc !ds_rl-

    // Fleet table header (Row 5, Col 62)
    ldx #62; ldy #5; jsr hw_vt_goto
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx #<str_ftbl; ldy #>str_ftbl; jsr hw_puts

    // Controls footer (Row 25)
    ldx #1; ldy #25; jsr hw_vt_goto
    lda #ANSI_FG_BLK; ldx #ANSI_BG_WHT; jsr hw_vt_fg_bg
    ldx #<str_ctl; ldy #>str_ctl; jsr hw_puts
    jmp hw_vt_reset

draw_dynamic_ui:
    // --- Header Counters ---
    ldx #35; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BGRN; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda ZP_P_HITS; jsr hw_put_dec2

    ldx #54; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BRED; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda ZP_E_HITS; jsr hw_put_dec2
    jsr hw_vt_reset

    // --- Render Both 10x10 Grids ---
    stz ZP_R
!dd_r:
    // Player grid row at Col 5, Row 6+R
    ldx #5
    lda ZP_R; clc; adc #6; tay
    jsr hw_vt_goto

    stz ZP_C
!dd_pc:
    ldx ZP_R
    lda mul10,x
    clc
    adc ZP_C
    tax
    lda P_GRID,x
    jsr draw_p_cell
    lda #' '; jsr hw_putc
    inc ZP_C
    lda ZP_C; cmp #10; bcc !dd_pc-

    // Enemy radar row at Col 36, Row 6+R
    ldx #36
    lda ZP_R; clc; adc #6; tay
    jsr hw_vt_goto

    stz ZP_C
!dd_ec:
    ldx ZP_R
    lda mul10,x
    clc
    adc ZP_C
    tax
    lda E_GRID,x
    jsr draw_e_cell
    jsr hw_vt_reset
    lda #' '; jsr hw_putc
    inc ZP_C
    lda ZP_C; cmp #10; bcc !dd_ec-

    inc ZP_R
    lda ZP_R; cmp #10; bcc !dd_r-

    // --- Render Fleet Status Panel (Cols 62..79, Rows 7..11) ---
    lda #$01
    sta ZP_SHIP_ID
!dd_fl:
    ldx #62
    lda ZP_SHIP_ID
    clc
    adc #6                      // Rows 7..11
    tay
    jsr hw_vt_goto
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx ZP_SHIP_ID
    lda sshort_lo,x; pha
    lda sshort_hi,x; tay
    pla; tax
    jsr hw_puts

    // Player ship status
    ldx ZP_SHIP_ID
    lda P_HP,x
    jsr print_hp_tag
    lda #' '; jsr hw_putc
    // AI ship status
    ldx ZP_SHIP_ID
    lda E_HP,x
    jsr print_hp_tag

    inc ZP_SHIP_ID
    lda ZP_SHIP_ID; cmp #6; bcc !dd_fl-

    // Legend below Fleet Status (Rows 13..15, Col 62)
    ldx #62; ldy #13; jsr hw_vt_goto
    lda #ANSI_FG_BRED; jsr hw_vt_sgr
    ldx #<str_leg1; ldy #>str_leg1; jsr hw_puts
    ldx #62; ldy #14; jsr hw_vt_goto
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx #<str_leg2; ldy #>str_leg2; jsr hw_puts
    ldx #62; ldy #15; jsr hw_vt_goto
    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    ldx #<str_leg3; ldy #>str_leg3; jsr hw_puts
    jsr hw_vt_reset

    // --- Battle Log (Rows 18 & 19) ---
    jsr draw_battle_log

    // --- Win / Loss Banner (Row 22) ---
    ldx #12; ldy #22; jsr hw_vt_goto
    lda ZP_OVER
    beq !dd_noov+
    cmp #$01
    bne !dd_lose+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BGRN; jsr hw_vt_fg_bg
    ldx #<str_win; ldy #>str_win; jsr hw_puts
    jmp hw_vt_reset
!dd_lose:
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BRED; jsr hw_vt_fg_bg
    ldx #<str_lose; ldy #>str_lose; jsr hw_puts
    jmp hw_vt_reset
!dd_noov:
    ldx #<str_clr56; ldy #>str_clr56; jsr hw_puts
    rts

// Print "OK  " (green) if A>0 else "SUNK" (red)
print_hp_tag:
    beq !pht_s+
    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    ldx #<str_ok; ldy #>str_ok; jsr hw_puts
    jmp hw_vt_reset
!pht_s:
    lda #ANSI_FG_BRED; jsr hw_vt_sgr
    ldx #<str_sunk; ldy #>str_sunk; jsr hw_puts
    jmp hw_vt_reset

// Draw 1 Player Grid cell (A = cell byte)
draw_p_cell:
    sta ZP_TMP0
    and #CELL_SHOT
    bne !dpc_sh+
    // Unshot
    lda ZP_TMP0
    and #SHIP_MASK
    bne !dpc_ship+
    lda #ANSI_FG_BBLU; jsr hw_vt_sgr
    lda #'~'; jmp hw_putc
!dpc_ship:
    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    lda #'S'; jmp hw_putc
!dpc_sh:
    lda ZP_TMP0
    and #SHIP_MASK
    bne !dpc_hit+
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    lda #'o'; jmp hw_putc
!dpc_hit:
    lda #ANSI_FG_BRED; jsr hw_vt_sgr
    lda #'X'; jmp hw_putc

// Draw 1 Enemy Radar cell (A = cell byte; highlights cursor if R==CUR_R & C==CUR_C)
draw_e_cell:
    sta ZP_TMP0
    // Determine symbol in ZP_TMP1 and FG color in A
    and #CELL_SHOT
    bne !dec_sh+
    // Unshot enemy cell: reveal ship only if game over!
    lda ZP_OVER
    beq !dec_fog+
    lda ZP_TMP0
    and #SHIP_MASK
    beq !dec_fog+
    lda #'S'; sta ZP_TMP1
    lda #ANSI_FG_BYEL
    bra !dec_bg+
!dec_fog:
    lda #'~'; sta ZP_TMP1
    lda #ANSI_FG_BBLU
    bra !dec_bg+
!dec_sh:
    lda ZP_TMP0
    and #SHIP_MASK
    bne !dec_hit+
    lda #'o'; sta ZP_TMP1
    lda #ANSI_FG_WHT
    bra !dec_bg+
!dec_hit:
    lda #'X'; sta ZP_TMP1
    lda #ANSI_FG_BRED

!dec_bg:
    // Check if cursor is on this cell (and game not over)
    pha
    lda ZP_OVER
    bne !dec_nbg+
    lda ZP_R
    cmp ZP_CUR_R
    bne !dec_nbg+
    lda ZP_C
    cmp ZP_CUR_C
    bne !dec_nbg+
    pla
    lda #ANSI_FG_BLK
    ldx #ANSI_BG_BCYN
    jsr hw_vt_fg_bg
    lda ZP_TMP1
    jmp hw_putc
!dec_nbg:
    pla
    ldx #ANSI_BG_BLK
    jsr hw_vt_fg_bg
    lda ZP_TMP1
    jmp hw_putc

// Render Battle Log (Rows 18 & 19)
draw_battle_log:
    // Line 1: Player salvo
    ldx #3; ldy #18; jsr hw_vt_goto
    ldx #<str_clr70; ldy #>str_clr70; jsr hw_puts
    ldx #3; ldy #18; jsr hw_vt_goto
    lda ZP_P_RES
    bne !dbl_p+
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_ready; ldy #>str_ready; jsr hw_puts
    bra !dbl_ai+
!dbl_p:
    cmp #$04
    bne !dbl_p1+
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_alrdy; ldy #>str_alrdy; jsr hw_puts
    bra !dbl_ai+
!dbl_p1:
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_you_f; ldy #>str_you_f; jsr hw_puts
    lda ZP_P_LASTR; clc; adc #'A'; jsr hw_putc
    lda ZP_P_LASTC; clc; adc #'0'; jsr hw_putc
    lda #':'; jsr hw_putc; lda #' '; jsr hw_putc
    lda ZP_P_RES
    cmp #$01
    bne !dbl_ph+
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx #<str_miss; ldy #>str_miss; jsr hw_puts
    bra !dbl_ai+
!dbl_ph:
    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    ldx #<str_hit; ldy #>str_hit; jsr hw_puts
    lda ZP_P_RES
    cmp #$03
    bne !dbl_ai+
    ldx #<str_sunk_e; ldy #>str_sunk_e; jsr hw_puts
    ldx ZP_P_SUNKID
    jsr print_ship_name

!dbl_ai:
    // Line 2: 6502 AI salvo
    jsr hw_vt_reset
    ldx #3; ldy #19; jsr hw_vt_goto
    ldx #<str_clr70; ldy #>str_clr70; jsr hw_puts
    ldx #3; ldy #19; jsr hw_vt_goto
    lda ZP_E_RES
    beq !dbl_dn+
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_ai_f; ldy #>str_ai_f; jsr hw_puts
    lda ZP_E_LASTR; clc; adc #'A'; jsr hw_putc
    lda ZP_E_LASTC; clc; adc #'0'; jsr hw_putc
    lda #':'; jsr hw_putc; lda #' '; jsr hw_putc
    lda ZP_E_RES
    cmp #$01
    bne !dbl_eh+
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx #<str_miss; ldy #>str_miss; jsr hw_puts
    bra !dbl_dn+
!dbl_eh:
    lda #ANSI_FG_BRED; jsr hw_vt_sgr
    ldx #<str_hit; ldy #>str_hit; jsr hw_puts
    lda ZP_E_RES
    cmp #$03
    bne !dbl_dn+
    ldx #<str_sunk_y; ldy #>str_sunk_y; jsr hw_puts
    ldx ZP_E_SUNKID
    jsr print_ship_name
!dbl_dn:
    jmp hw_vt_reset

print_ship_name:
    lda sname_lo,x; pha
    lda sname_hi,x; tay
    pla; tax
    jmp hw_puts

// ============================================================================
// HD44780 16x2 LCD Update
// ============================================================================
update_lcd:
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd0; ldy #>str_lcd0; jsr hw_lcd_puts
    ldx #0; ldy #1; jsr hw_lcd_goto
    ldx #<str_lcd1; ldy #>str_lcd1; jsr hw_lcd_puts
    lda ZP_P_HITS; jsr hw_lcd_dec2
    ldx #<str_lcd2; ldy #>str_lcd2; jsr hw_lcd_puts
    lda ZP_E_HITS; jsr hw_lcd_dec2
    rts

// ============================================================================
// Tables & Strings
// ============================================================================
mul10:     .byte 0, 10, 20, 30, 40, 50, 60, 70, 80, 90
ship_lens: .byte 0, 5, 4, 3, 3, 2

sshort_lo: .byte 0, <ss1, <ss2, <ss3, <ss4, <ss5
sshort_hi: .byte 0, >ss1, >ss2, >ss3, >ss4, >ss5
ss1: .text "CAR(5) "; .byte 0
ss2: .text "BAT(4) "; .byte 0
ss3: .text "CRU(3) "; .byte 0
ss4: .text "SUB(3) "; .byte 0
ss5: .text "DES(2) "; .byte 0

sname_lo:  .byte 0, <sn1, <sn2, <sn3, <sn4, <sn5
sname_hi:  .byte 0, >sn1, >sn2, >sn3, >sn4, >sn5
sn1: .text "CARRIER!"; .byte 0
sn2: .text "BATTLESHIP!"; .byte 0
sn3: .text "CRUISER!"; .byte 0
sn4: .text "SUBMARINE!"; .byte 0
sn5: .text "DESTROYER!"; .byte 0

str_hdr:   .text "  BATTLESHIP vs 6502 AI    HITS:  /17     AI HITS:  /17        [R]New [Q]Quit  "; .byte 0
str_your:  .text "YOUR FLEET (DEFENSE)"; .byte 0
str_enem:  .text "ENEMY RADAR (TARGET)"; .byte 0
str_flt:   .text "FLEET STATUS"; .byte 0
str_ftbl:  .text "SHIP   YOU  AI "; .byte 0
str_cols:  .text "0 1 2 3 4 5 6 7 8 9"; .byte 0
str_bdr:   .text "+---------------------+"; .byte 0
str_ok:    .text "OK  "; .byte 0
str_sunk:  .text "SUNK"; .byte 0
str_leg1:  .text "X = Direct Hit"; .byte 0
str_leg2:  .text "o = Splash Miss"; .byte 0
str_leg3:  .text "S = Warship"; .byte 0

str_ready: .text "Aim Enemy Radar with ARROWS/WASD and press SPACE/ENTER to fire!"; .byte 0
str_alrdy: .text "Already fired at that coordinate! Choose an unshot sector."; .byte 0
str_you_f: .text "YOUR SALVO at "; .byte 0
str_ai_f:  .text "6502 SALVO at "; .byte 0
str_miss:  .text "Splash... MISS."; .byte 0
str_hit:   .text "DIRECT HIT! "; .byte 0
str_sunk_e:.text "YOU SUNK ENEMY "; .byte 0
str_sunk_y:.text "6502 SUNK YOUR "; .byte 0

str_win:   .text "  *** VICTORY! ENEMY FLEET DESTROYED! Press [R] Rematch ***  "; .byte 0
str_lose:  .text "  *** DEFEAT! 6502 AI SUNK YOUR FLEET! Press [R] Rematch *** "; .byte 0
str_clr56: .text "                                                             "; .byte 0
str_clr70: .text "                                                                       "; .byte 0
str_ctl:   .text " [ARROWS/WASD] Aim Radar   [SPACE/ENTER] Fire Salvo   [R] New Battle   [Q]Quit "; .byte 0

str_lcd0:  .text "BATTLESHIP  6502"; .byte 0
str_lcd1:  .text "YOU:"; .byte 0
str_lcd2:  .text "/17 AI:"; .byte 0

// ============================================================================
// BSS Buffers
// ============================================================================
prog_end:
.label sav_zp   = prog_end
.label P_GRID   = sav_zp + 48
.label E_GRID   = P_GRID + 100
.label P_HP     = E_GRID + 100              // 6 bytes (1..5 used)
.label E_HP     = P_HP + 6                  // 6 bytes (1..5 used)
.label AI_QUEUE = E_HP + 6                  // 32 bytes
.label bss_end  = AI_QUEUE + 32
