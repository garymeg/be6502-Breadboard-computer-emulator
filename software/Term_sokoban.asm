// ============================================================================
// SOKOBAN — Standalone VT100 / ANSI Warehouse Puzzle for 65C02
// ============================================================================
// Hardware:   100% direct register I/O via vt100_hw.asm (ZERO ROM calls!)
// Origin:     $0301 (BASIC stub "10 CALL 781" -> machine code at $030D)
//
// Features:
//   - 25 BFS-solver-verified warehouse puzzles (progressive par 1..43 moves)
//   - 128-step Undo stack (U / BACKSPACE reverses both walks and crate pushes!)
//   - Double-wide vivid ANSI tiles (walls, crates, lit goals, player) with
//     flicker-free differential cell redraws on any 80x25 VT100 terminal
//   - Live HD44780 16x2 LCD + optional 6581 SID SFX
//   - Cleanly restores ZP ($20-$4F), VT100 cursor/colors, and SID on Q exit
//
// Controls:
//   ARROWS / WASD = Move / Push Crate
//   U / BACKSPACE = Undo last move (up to 128 steps)
//   R = Restart Level   [ / ] = Prev / Next Level   Q / ESC = Quit
// ============================================================================

.cpu _65c02
.encoding "ascii"

.file [name="bin/sokoban.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

* = $0301 "Sokoban VT100 (BASIC Stub + Machine Code)"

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
// Constants & Bitwise Cell Flags (16x12 stride-16 map = 192 bytes)
// ----------------------------------------------------------------------------
.const NUM_LEVELS  = 25
.const MAP_CELLS   = 192        // 12 rows x 16 cols (idx = (y << 4) | x)

.const S_WALL      = $01
.const S_GOAL      = $02
.const S_BOX       = $04

.const DIR_N       = 0
.const DIR_E       = 1
.const DIR_S       = 2
.const DIR_W       = 3

// ----------------------------------------------------------------------------
// Game Zero-Page Variables ($28-$4F)
// ----------------------------------------------------------------------------
.label ZP_LEVEL    = $28        // Current level (0..24)
.label ZP_W        = $29        // Level width (1..14)
.label ZP_H        = $2A        // Level height (1..12)
.label ZP_PAR      = $2B        // Optimal moves (par)
.label ZP_ORG_X    = $2C        // 1-based VT100 board left col
.label ZP_ORG_Y    = $2D        // 1-based VT100 board top row
.label ZP_PX       = $2E        // Player X
.label ZP_PY       = $2F        // Player Y
.label ZP_BOX_TOT  = $30        // Total crates on level
.label ZP_BOX_ON   = $31        // Crates currently on goals
.label ZP_MOV_L    = $32        // 16-bit move counter
.label ZP_MOV_H    = $33
.label ZP_PSH_L    = $34        // 16-bit push counter
.label ZP_PSH_H    = $35
.label ZP_UNDO_CNT = $36        // Number of entries in UNDO_BUF (0..128)
.label ZP_UNDO_TOP = $37        // Circular write index (0..127)
.label ZP_SOLVED   = $38        // 1 = current level solved
.label ZP_DIR      = $39        // Active direction (0..3)
.label ZP_LPTR_L   = $3A        // Packed level pointer
.label ZP_LPTR_H   = $3B
.label ZP_CX       = $3C        // Scratch X
.label ZP_CY       = $3D        // Scratch Y
.label ZP_NX       = $3E        // Target X
.label ZP_NY       = $3F        // Target Y
.label ZP_BX       = $40        // Box dest X
.label ZP_BY       = $41        // Box dest Y
.label ZP_T0       = $42
.label ZP_T1       = $43
.label ZP_T2       = $44

// ============================================================================
// Entry Point
// ============================================================================
main:
    ldx #<sav_zp
    ldy #>sav_zp
    jsr hw_save_zp

    jsr hw_sid_init
    jsr hw_lcd_init
    jsr hw_vt_hide_cur

    stz ZP_LEVEL
    jsr load_level

// ============================================================================
// Main Gameplay Loop
// ============================================================================
game_loop:
    jsr hw_wait_key
    cmp #'Q'; beq !gl_quit+
    cmp #$1B; beq !gl_quit+
    cmp #'R'; beq !gl_rst+
    cmp #'['; beq !gl_prv+
    cmp #']'; beq !gl_nxt+

    // If level is solved, SPACE/ENTER advances to next level!
    ldx ZP_SOLVED
    beq !gl_play+
    cmp #' '; beq !gl_nxt+
    cmp #$0D; beq !gl_nxt+
    cmp #$0A; beq !gl_nxt+
    bra game_loop

!gl_quit:
    jmp do_quit

!gl_play:
    cmp #KEY_UP; beq !mv_n+
    cmp #'W';    beq !mv_n+
    cmp #KEY_RT; beq !mv_e+
    cmp #'D';    beq !mv_e+
    cmp #KEY_DN; beq !mv_s+
    cmp #'S';    beq !mv_s+
    cmp #KEY_LT; beq !mv_w+
    cmp #'A';    beq !mv_w+
    cmp #'U';    beq !gl_und+
    cmp #$08;    beq !gl_und+
    cmp #$7F;    beq !gl_und+
    bra game_loop

!gl_rst:
    jsr hw_sfx_click
    jsr load_level
    bra game_loop
!gl_prv:
    lda ZP_LEVEL
    bne !gp1+
    lda #NUM_LEVELS
!gp1:
    dec
    sta ZP_LEVEL
    jsr hw_sfx_click
    jsr load_level
    bra game_loop
!gl_nxt:
    lda ZP_LEVEL
    inc
    cmp #NUM_LEVELS
    bcc !gn1+
    lda #$00
!gn1:
    sta ZP_LEVEL
    jsr hw_sfx_click
    jsr load_level
    jmp game_loop
!gl_und:
    jsr do_undo
    jmp game_loop

!mv_n: lda #DIR_N; bra !do_mv+
!mv_e: lda #DIR_E; bra !do_mv+
!mv_s: lda #DIR_S; bra !do_mv+
!mv_w: lda #DIR_W
!do_mv:
    sta ZP_DIR
    jsr try_move
    jmp game_loop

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
// Level Unpacker (RLE -> 16x12 SOKO_MAP)
// ============================================================================
load_level:
    // Clear SOKO_MAP (192 bytes)
    ldx #MAP_CELLS
!cl_m:
    dex
    stz SOKO_MAP,x
    bne !cl_m-

    stz ZP_BOX_TOT
    stz ZP_BOX_ON
    stz ZP_MOV_L; stz ZP_MOV_H
    stz ZP_PSH_L; stz ZP_PSH_H
    stz ZP_UNDO_CNT
    stz ZP_UNDO_TOP
    stz ZP_SOLVED

    ldx ZP_LEVEL
    lda soko_lvl_lo,x; sta ZP_LPTR_L
    lda soko_lvl_hi,x; sta ZP_LPTR_H

    ldy #$00
    lda (ZP_LPTR_L),y; sta ZP_W; iny
    lda (ZP_LPTR_L),y; sta ZP_H; iny
    lda (ZP_LPTR_L),y; sta ZP_PAR; iny

    // Center board on 80x25 VT100: org_x = (80 - W*2)/2 + 1, org_y = (20 - H)/2 + 3
    lda #80
    sec
    sbc ZP_W
    sbc ZP_W
    lsr
    inc
    sta ZP_ORG_X
    lda #20
    sec
    sbc ZP_H
    lsr
    clc
    adc #3
    sta ZP_ORG_Y

    // Decode RLE stream: byte = (count << 3) | tile_code; $00 = end
    stz ZP_CX
    stz ZP_CY
!rle_lp:
    lda (ZP_LPTR_L),y
    beq !rle_dn+
    iny
    pha
    lsr; lsr; lsr
    sta ZP_T0                   // Run count (1..31)
    pla
    and #$07
    sta ZP_T1                   // Tile code (0..6)

!rle_run:
    // Convert (ZP_CX, ZP_CY) -> cell idx in X
    lda ZP_CY; asl; asl; asl; asl
    ora ZP_CX
    tax

    lda ZP_T1
    beq !rt_adv+                // 0 = ' '
    cmp #$01; beq !rt_w+        // 1 = '#'
    cmp #$02; beq !rt_g+        // 2 = '.'
    cmp #$03; beq !rt_b+        // 3 = '$'
    cmp #$04; beq !rt_bg+       // 4 = '*'
    cmp #$05; beq !rt_p+        // 5 = '@'
    // 6 = '+' (player on goal)
    lda #S_GOAL; sta SOKO_MAP,x
    bra !rt_p+
!rt_w:
    lda #S_WALL; sta SOKO_MAP,x; bra !rt_adv+
!rt_g:
    lda #S_GOAL; sta SOKO_MAP,x; bra !rt_adv+
!rt_b:
    lda #S_BOX; sta SOKO_MAP,x
    inc ZP_BOX_TOT
    bra !rt_adv+
!rt_bg:
    lda #(S_BOX | S_GOAL); sta SOKO_MAP,x
    inc ZP_BOX_TOT
    inc ZP_BOX_ON
    bra !rt_adv+
!rt_p:
    lda ZP_CX; sta ZP_PX
    lda ZP_CY; sta ZP_PY

!rt_adv:
    inc ZP_CX
    lda ZP_CX
    cmp ZP_W
    bcc !rt_c1+
    stz ZP_CX
    inc ZP_CY
!rt_c1:
    dec ZP_T0
    bne !rle_run-
    bra !rle_lp-

!rle_dn:
    jsr draw_full_screen
    jsr update_hud
    jsr update_lcd
    rts

// ============================================================================
// Movement, Crate Pushing & 128-Step Undo
// ============================================================================
try_move:
    ldx ZP_DIR
    lda ZP_PX; clc; adc dx_tbl,x; sta ZP_NX
    lda ZP_PY; clc; adc dy_tbl,x; sta ZP_NY
    lda ZP_NY; asl; asl; asl; asl; ora ZP_NX
    tax
    lda SOKO_MAP,x
    bit #S_WALL
    bne !tm_blk+                // Wall blocks movement

    bit #S_BOX
    bne !tm_push+

    // Simple walk (no crate)
    lda ZP_DIR
    jsr push_undo
    jsr commit_player_step
    jsr update_hud
    jsr update_lcd
    rts

!tm_blk:
    jsr hw_sfx_bad
    rts

!tm_push:
    // Check cell behind crate: (ZP_BX, ZP_BY)
    ldy ZP_DIR
    lda ZP_NX; clc; adc dx_tbl,y; sta ZP_BX
    lda ZP_NY; clc; adc dy_tbl,y; sta ZP_BY
    lda ZP_BY; asl; asl; asl; asl; ora ZP_BX
    tay
    lda SOKO_MAP,y
    bit #(S_WALL | S_BOX)
    bne !tm_blk-                // Crate blocked by wall or another crate

    // Valid push! Remove box from X, add box at Y
    lda SOKO_MAP,x
    bit #S_GOAL
    beq !tp1+
    dec ZP_BOX_ON               // Pushed off a goal
!tp1:
    and #($FF - S_BOX)
    sta SOKO_MAP,x

    lda SOKO_MAP,y
    ora #S_BOX
    sta SOKO_MAP,y
    bit #S_GOAL
    beq !tp2+
    inc ZP_BOX_ON               // Pushed onto a goal!
!tp2:
    lda ZP_DIR
    ora #$80                    // Mark push bit in undo record
    jsr push_undo

    inc ZP_PSH_L; bne !tp3+; inc ZP_PSH_H
!tp3:
    jsr commit_player_step
    lda ZP_BX; ldx ZP_BY; jsr draw_cell_ax

    // Check win (ZP_BOX_ON == ZP_BOX_TOT)
    lda ZP_BOX_ON
    cmp ZP_BOX_TOT
    bne !tp_snd+
    lda #$01
    sta ZP_SOLVED
    jsr hw_sfx_good
    jsr update_hud
    jsr update_lcd
    rts
!tp_snd:
    jsr hw_sfx_click
    jsr update_hud
    jsr update_lcd
    rts

// Move player from (ZP_PX, ZP_PY) -> (ZP_NX, ZP_NY) and redraw both cells
commit_player_step:
    lda ZP_PX; pha
    lda ZP_PY; pha
    lda ZP_NX; sta ZP_PX
    lda ZP_NY; sta ZP_PY
    inc ZP_MOV_L; bne !cps1+; inc ZP_MOV_H
!cps1:
    pla; tax                    // old Y
    pla                         // old X
    jsr draw_cell_ax
    lda ZP_PX; ldx ZP_PY
    jmp draw_cell_ax

push_undo:
    ldx ZP_UNDO_TOP
    sta UNDO_BUF,x
    inc ZP_UNDO_TOP
    lda ZP_UNDO_TOP
    and #$7F
    sta ZP_UNDO_TOP
    lda ZP_UNDO_CNT
    cmp #128
    bcs !pu_dn+
    inc ZP_UNDO_CNT
!pu_dn:
    rts

do_undo:
    lda ZP_UNDO_CNT
    bne !du_go+
    rts
!du_go:
    dec ZP_UNDO_CNT
    lda ZP_UNDO_TOP
    dec
    and #$7F
    sta ZP_UNDO_TOP
    tax
    lda UNDO_BUF,x
    sta ZP_T2                   // b7=was_push, b0..1=dir
    and #$03
    sta ZP_DIR

    // Save current player pos as (ZP_NX, ZP_NY) (where crate was pushed FROM if b7=1)
    lda ZP_PX; sta ZP_NX
    lda ZP_PY; sta ZP_NY

    // Step player backwards by opposite direction (dir ^ 2)
    lda ZP_DIR; eor #$02; tax
    lda ZP_PX; clc; adc dx_tbl,x; sta ZP_PX
    lda ZP_PY; clc; adc dy_tbl,x; sta ZP_PY

    // Decrement move counter
    lda ZP_MOV_L; bne !du1+; dec ZP_MOV_H
!du1: dec ZP_MOV_L

    // If it was a push, pull crate from (NX+dx, NY+dy) back to (NX, NY)!
    bit ZP_T2
    bpl !du_dr+
    ldx ZP_DIR
    lda ZP_NX; clc; adc dx_tbl,x; sta ZP_BX
    lda ZP_NY; clc; adc dy_tbl,x; sta ZP_BY
    lda ZP_BY; asl; asl; asl; asl; ora ZP_BX
    tay                         // Y = box's current cell
    lda SOKO_MAP,y
    bit #S_GOAL; beq !du2+; dec ZP_BOX_ON
!du2:
    and #($FF - S_BOX)
    sta SOKO_MAP,y

    lda ZP_NY; asl; asl; asl; asl; ora ZP_NX
    tax                         // X = box's previous cell
    lda SOKO_MAP,x
    ora #S_BOX
    sta SOKO_MAP,x
    bit #S_GOAL; beq !du3+; inc ZP_BOX_ON
!du3:
    lda ZP_PSH_L; bne !du4+; dec ZP_PSH_H
!du4: dec ZP_PSH_L
    lda ZP_BX; ldx ZP_BY; jsr draw_cell_ax

!du_dr:
    lda ZP_NX; ldx ZP_NY; jsr draw_cell_ax
    lda ZP_PX; ldx ZP_PY; jsr draw_cell_ax
    jsr hw_sfx_click
    jsr update_hud
    jsr update_lcd
!du_dn:
    rts

// ============================================================================
// VT100 Rendering & LCD
// ============================================================================
draw_full_screen:
    jsr hw_vt_cls

    // Title Bar Row 1
    ldx #12; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_title; ldy #>str_title; jsr hw_puts

    // Draw every cell of current level
    stz ZP_CY
!dfs_y:
    stz ZP_CX
!dfs_x:
    lda ZP_CX; ldx ZP_CY
    jsr draw_cell_ax
    inc ZP_CX; lda ZP_CX; cmp ZP_W; bcc !dfs_x-
    inc ZP_CY; lda ZP_CY; cmp ZP_H; bcc !dfs_y-

    // Legend Row 22 & Controls Row 24
    ldx #11; ldy #22; jsr hw_vt_goto
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    ldx #<str_legend; ldy #>str_legend; jsr hw_puts

    ldx #6; ldy #24; jsr hw_vt_goto
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx #<str_ctl; ldy #>str_ctl; jsr hw_puts
    jmp hw_vt_reset

// Draw 2-char wide Sokoban tile at (A=x, X=y)
draw_cell_ax:
    sta ZP_T0
    stx ZP_T1
    txa; asl; asl; asl; asl; ora ZP_T0
    tax
    lda SOKO_MAP,x
    pha                         // Save tile flags

    // VT100 col = ORG_X + x*2, row = ORG_Y + y
    lda ZP_T0; asl; clc; adc ZP_ORG_X; tax
    lda ZP_T1; clc; adc ZP_ORG_Y; tay
    jsr hw_vt_goto

    // Is player standing here?
    lda ZP_T0; cmp ZP_PX; bne !dc_np+
    lda ZP_T1; cmp ZP_PY; bne !dc_np+
    pla
    bit #S_GOAL
    bne !dc_pg+
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_CYN; jsr hw_vt_fg_bg
    bra !dc_p2+
!dc_pg:
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_GRN; jsr hw_vt_fg_bg
!dc_p2:
    lda #'@'; jsr hw_putc; lda #'@'; jsr hw_putc
    jmp hw_vt_reset

!dc_np:
    pla
    bit #S_WALL
    bne !dc_wall+
    bit #S_BOX
    bne !dc_box+
    bit #S_GOAL
    bne !dc_goal+

    // Empty floor
    jsr hw_vt_reset
    lda #' '; jsr hw_putc; lda #' '; jmp hw_putc

!dc_wall:
    lda #ANSI_FG_BCYN; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda #'#'; jsr hw_putc; lda #'#'; jsr hw_putc
    jmp hw_vt_reset

!dc_goal:
    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    lda #'.'; jsr hw_putc; lda #'.'; jsr hw_putc
    jmp hw_vt_reset

!dc_box:
    bit #S_GOAL
    bne !dc_bg+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_YEL; jsr hw_vt_fg_bg
    bra !dc_b2+
!dc_bg:
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BGRN; jsr hw_vt_fg_bg
!dc_b2:
    lda #'['; jsr hw_putc; lda #']'; jsr hw_putc
    jmp hw_vt_reset

update_hud:
    ldx #8; ldy #2; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_h_lv; ldy #>str_h_lv; jsr hw_puts
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    lda ZP_LEVEL; inc; jsr hw_put_dec2
    lda #'/'; jsr hw_putc; lda #NUM_LEVELS; jsr hw_put_dec2

    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx #<str_h_mv; ldy #>str_h_mv; jsr hw_puts
    lda ZP_MOV_L; sta HW_DEC_L
    lda ZP_MOV_H; sta HW_DEC_H
    jsr hw_put_u16_5

    ldx #<str_h_ps; ldy #>str_h_ps; jsr hw_puts
    lda ZP_PSH_L; sta HW_DEC_L
    lda ZP_PSH_H; sta HW_DEC_H
    jsr hw_put_u16_5

    ldx #<str_h_pr; ldy #>str_h_pr; jsr hw_puts
    lda ZP_PAR; jsr hw_put_dec2

    ldx #<str_h_bx; ldy #>str_h_bx; jsr hw_puts
    lda ZP_BOX_ON; clc; adc #'0'; jsr hw_putc
    lda #'/'; jsr hw_putc
    lda ZP_BOX_TOT; clc; adc #'0'; jsr hw_putc

    // Solved banner on Row 20
    ldx #16; ldy #20; jsr hw_vt_goto
    lda ZP_SOLVED
    beq !uh_clr+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BGRN; jsr hw_vt_fg_bg
    ldx #<str_solved; ldy #>str_solved; jsr hw_puts
    jmp hw_vt_reset
!uh_clr:
    jsr hw_vt_reset
    ldx #<str_blank; ldy #>str_blank; jmp hw_puts

update_lcd:
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd_0; ldy #>str_lcd_0; jsr hw_lcd_puts
    lda ZP_LEVEL; inc; jsr hw_lcd_dec2
    lda #'/'; jsr hw_lcd_putc
    lda #NUM_LEVELS; jsr hw_lcd_dec2

    ldx #0; ldy #1; jsr hw_lcd_goto
    lda ZP_SOLVED
    bne !ul_s+
    ldx #<str_lcd_m; ldy #>str_lcd_m; jsr hw_lcd_puts
    lda ZP_MOV_L; jsr hw_lcd_dec2
    ldx #<str_lcd_b; ldy #>str_lcd_b; jsr hw_lcd_puts
    lda ZP_BOX_ON; clc; adc #'0'; jsr hw_lcd_putc
    lda #'/'; jsr hw_lcd_putc
    lda ZP_BOX_TOT; clc; adc #'0'; jmp hw_lcd_putc
!ul_s:
    ldx #<str_lcd_win; ldy #>str_lcd_win; jmp hw_lcd_puts

// ============================================================================
// Tables, Strings & 25 BFS-Verified Warehouse Levels
// ============================================================================
dx_tbl:      .byte 0, 1, 0, $FF
dy_tbl:      .byte $FF, 0, 1, 0

str_title:   .text "========== S O K O B A N   W A R E H O U S E  (VT100) =========="; .byte 0
str_h_lv:    .text "LEVEL: "; .byte 0
str_h_mv:    .text "   MOVES:"; .byte 0
str_h_ps:    .text "   PUSH:"; .byte 0
str_h_pr:    .text "   PAR:"; .byte 0
str_h_bx:    .text "   CRATES:"; .byte 0
str_legend:  .text "@@=Worker   []=Crate   ..=Target   (Green [] = Crate on Target)"; .byte 0
str_ctl:     .text "ARW/WASD:Move  U/BS:Undo  R:Reset  [/]:Level  SPACE:Next  Q:Quit"; .byte 0
str_solved:  .text "  *** WAREHOUSE CLEARED! PRESS [SPACE] FOR NEXT LEVEL ***  "; .byte 0
str_blank:   .text "                                                           "; .byte 0

str_lcd_0:   .text "SOKOBAN LV:"; .byte 0
str_lcd_m:   .text "MV:"; .byte 0
str_lcd_b:   .text "  BOX:"; .byte 0
str_lcd_win: .text "* LEVEL CLEAR! *"; .byte 0

// ============================================================================
// SOKOBAN — 25 BFS-Solver-Verified Warehouse Levels (RLE Packed, 807 B)
// ============================================================================
soko_lvl_lo:
    .byte <slvl_00, <slvl_01, <slvl_02, <slvl_03, <slvl_04, <slvl_05, <slvl_06, <slvl_07, <slvl_08, <slvl_09
    .byte <slvl_10, <slvl_11, <slvl_12, <slvl_13, <slvl_14, <slvl_15, <slvl_16, <slvl_17, <slvl_18, <slvl_19
    .byte <slvl_20, <slvl_21, <slvl_22, <slvl_23, <slvl_24
soko_lvl_hi:
    .byte >slvl_00, >slvl_01, >slvl_02, >slvl_03, >slvl_04, >slvl_05, >slvl_06, >slvl_07, >slvl_08, >slvl_09
    .byte >slvl_10, >slvl_11, >slvl_12, >slvl_13, >slvl_14, >slvl_15, >slvl_16, >slvl_17, >slvl_18, >slvl_19
    .byte >slvl_20, >slvl_21, >slvl_22, >slvl_23, >slvl_24

slvl_00: // Level 01 (par=1, 17B)
    .byte $07, $05, $01, $41, $10, $0A, $10, $11, $10, $0B, $10, $11, $10, $0D, $10, $41
    .byte $00
slvl_01: // Level 02 (par=8, 19B)
    .byte $08, $05, $08, $49, $08, $0A, $10, $0A, $08, $11, $10, $13, $10, $11, $10, $0D
    .byte $18, $49, $00
slvl_02: // Level 03 (par=13, 27B)
    .byte $09, $06, $0D, $51, $18, $09, $18, $11, $08, $0B, $08, $0A, $08, $0B, $08, $11
    .byte $08, $0D, $08, $09, $08, $0A, $08, $11, $38, $51, $00
slvl_03: // Level 04 (par=16, 35B)
    .byte $09, $07, $10, $51, $10, $0A, $08, $0A, $10, $11, $08, $09, $0B, $08, $0B, $09
    .byte $08, $11, $10, $0A, $0D, $0A, $10, $11, $08, $09, $0B, $08, $0B, $09, $08, $11
    .byte $38, $51, $00
slvl_04: // Level 05 (par=16, 43B)
    .byte $08, $08, $10, $10, $29, $08, $19, $18, $09, $08, $09, $08, $0A, $08, $0B, $08
    .byte $19, $08, $09, $08, $09, $10, $11, $08, $0A, $08, $0B, $0D, $08, $19, $0B, $08
    .byte $09, $10, $09, $08, $09, $0A, $20, $09, $08, $39, $00
slvl_05: // Level 06 (par=18, 37B)
    .byte $09, $07, $12, $10, $29, $10, $19, $18, $21, $08, $0A, $08, $0B, $08, $0A, $08
    .byte $11, $10, $0B, $0D, $0B, $10, $11, $08, $0A, $08, $0B, $08, $0A, $08, $21, $18
    .byte $19, $10, $29, $10, $00
slvl_06: // Level 07 (par=23, 23B)
    .byte $08, $06, $17, $49, $12, $09, $18, $11, $10, $0B, $08, $0B, $08, $11, $10, $09
    .byte $08, $0D, $08, $11, $30, $49, $00
slvl_07: // Level 08 (par=25, 32B)
    .byte $08, $07, $19, $08, $39, $08, $09, $10, $0A, $10, $19, $08, $0B, $09, $0B, $08
    .byte $11, $08, $0A, $08, $0D, $08, $0A, $11, $10, $0B, $18, $11, $10, $49, $20, $00
slvl_08: // Level 09 (par=26, 31B)
    .byte $0A, $07, $1A, $59, $18, $09, $20, $11, $08, $0B, $20, $0C, $08, $11, $08, $11
    .byte $10, $09, $08, $0A, $11, $40, $11, $0D, $0B, $0A, $08, $09, $18, $59, $00
slvl_09: // Level 10 (par=27, 36B)
    .byte $09, $07, $1B, $51, $08, $0A, $18, $0A, $08, $11, $08, $09, $0B, $09, $0B, $09
    .byte $08, $11, $18, $0D, $18, $21, $08, $0B, $08, $19, $10, $09, $08, $0A, $08, $09
    .byte $20, $29, $10, $00
slvl_10: // Level 11 (par=27, 31B)
    .byte $09, $07, $1B, $51, $38, $11, $0A, $08, $09, $08, $09, $10, $11, $08, $0B, $0A
    .byte $10, $0A, $08, $11, $0B, $08, $09, $0B, $0A, $0B, $0D, $11, $38, $51, $00
slvl_11: // Level 12 (par=27, 38B)
    .byte $0A, $07, $1B, $08, $41, $10, $09, $10, $12, $10, $09, $08, $11, $08, $0B, $11
    .byte $0B, $08, $19, $10, $0B, $10, $0B, $10, $11, $10, $0A, $08, $0D, $0A, $10, $19
    .byte $30, $11, $08, $41, $08, $00
slvl_12: // Level 13 (par=29, 28B)
    .byte $09, $07, $1D, $51, $38, $11, $0A, $0B, $09, $08, $09, $08, $0A, $11, $20, $0B
    .byte $10, $11, $10, $09, $0D, $0B, $10, $11, $30, $0A, $51, $00
slvl_13: // Level 14 (par=30, 34B)
    .byte $0A, $07, $1E, $59, $0A, $0B, $08, $09, $20, $11, $18, $0A, $10, $0B, $08, $11
    .byte $08, $11, $13, $09, $10, $11, $20, $0D, $0A, $10, $11, $20, $09, $08, $0A, $08
    .byte $59, $00
slvl_14: // Level 15 (par=30, 34B)
    .byte $09, $07, $1E, $08, $51, $10, $09, $18, $11, $10, $0B, $10, $0B, $08, $11, $08
    .byte $0A, $09, $0A, $0D, $09, $08, $11, $10, $0B, $08, $0A, $10, $11, $10, $09, $20
    .byte $51, $00
slvl_15: // Level 16 (par=30, 33B)
    .byte $0A, $07, $1E, $08, $41, $08, $11, $0A, $28, $19, $10, $09, $0B, $08, $09, $10
    .byte $11, $10, $0B, $0D, $0A, $0B, $10, $11, $10, $21, $10, $11, $10, $0A, $28, $59
    .byte $00
slvl_16: // Level 17 (par=31, 40B)
    .byte $08, $08, $1F, $10, $29, $18, $09, $18, $09, $08, $19, $0B, $10, $09, $08, $09
    .byte $08, $0A, $08, $0A, $21, $08, $0B, $08, $0B, $0D, $08, $21, $08, $0A, $10, $09
    .byte $10, $09, $10, $19, $10, $21, $10, $00
slvl_17: // Level 18 (par=34, 30B)
    .byte $09, $07, $22, $51, $10, $09, $20, $11, $10, $0B, $0D, $0B, $09, $08, $11, $08
    .byte $09, $28, $11, $0A, $0B, $0A, $08, $09, $10, $11, $30, $0A, $51, $00
slvl_18: // Level 19 (par=35, 29B)
    .byte $0A, $07, $23, $10, $31, $10, $19, $0D, $18, $21, $10, $0B, $11, $0C, $12, $11
    .byte $28, $0B, $10, $11, $10, $09, $10, $09, $10, $11, $40, $59, $00
slvl_19: // Level 20 (par=35, 39B)
    .byte $09, $07, $23, $41, $08, $09, $18, $09, $10, $09, $08, $09, $08, $0B, $08, $09
    .byte $08, $0A, $21, $10, $0B, $08, $12, $09, $08, $09, $08, $0D, $09, $0B, $10, $09
    .byte $08, $09, $30, $09, $08, $41, $00
slvl_20: // Level 21 (par=36, 32B)
    .byte $0A, $07, $24, $10, $31, $10, $19, $08, $0A, $0B, $0D, $21, $0A, $10, $11, $0B
    .byte $10, $11, $40, $11, $08, $0A, $09, $13, $09, $10, $11, $08, $0A, $30, $59, $00
slvl_21: // Level 22 (par=37, 32B)
    .byte $09, $07, $25, $51, $0D, $08, $09, $20, $11, $0C, $0B, $18, $09, $08, $11, $08
    .byte $09, $08, $12, $08, $0A, $11, $08, $0B, $10, $09, $0B, $08, $11, $38, $51, $00
slvl_22: // Level 23 (par=38, 37B)
    .byte $0A, $07, $26, $59, $18, $0A, $09, $0A, $0B, $08, $11, $08, $09, $08, $0B, $10
    .byte $09, $08, $11, $10, $0A, $11, $18, $11, $10, $0B, $28, $21, $0D, $0B, $0A, $08
    .byte $19, $10, $31, $10, $00
slvl_23: // Level 24 (par=42, 35B)
    .byte $0A, $07, $2A, $08, $41, $08, $11, $0A, $0B, $0A, $08, $0A, $08, $19, $10, $09
    .byte $0B, $08, $09, $10, $11, $08, $0B, $0D, $0B, $20, $11, $10, $21, $0A, $08, $11
    .byte $40, $59, $00
slvl_24: // Level 25 (par=43, 35B)
    .byte $0A, $07, $2B, $59, $20, $09, $18, $11, $08, $09, $0A, $0B, $0D, $0B, $09, $08
    .byte $11, $08, $0B, $08, $11, $18, $11, $08, $0A, $20, $0A, $08, $21, $20, $19, $10
    .byte $31, $10, $00

// ============================================================================
// BSS Buffers
// ============================================================================
prog_end:
.label sav_zp   = prog_end
.label SOKO_MAP = sav_zp + 48
.label UNDO_BUF = SOKO_MAP + MAP_CELLS
.label bss_end  = UNDO_BUF + 128
