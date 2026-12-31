// ============================================================================
// CONNECT FOUR vs 6502 AI (65C02 VT100/ANSI Edition)
// ============================================================================
// Option 9b — 100% ROM-Independent (Zero KERNAL / BASIC / Monitor calls!)
// Uses shared hardware library: software/vt100_hw.asm
//
// Features:
//   - Classic 7-column x 6-row Connect Four in vivid ANSI color blocks
//     (Blue game frame, bright Yellow Player discs, bright Red 6502 AI discs)
//   - Smart 6502 Tactical AI:
//       1. Takes immediate winning drops (1-ply win)
//       2. Blocks immediate player winning drops (1-ply block)
//       3. Avoids "gift" moves that set up a player win directly above
//       4. Evaluates double-threat lookahead + center control + adjacency!
//   - Persistent Win / Loss / Draw scoreboard across rematches
//   - Live HD44780 16x2 LCD scoreboard + optional 6581 SID sound effects
//   - Includes Microsoft BASIC loader stub at $0301 (10 CALL 781)
//
// Controls:
//   LEFT/RIGHT or A/D : Move drop cursor across columns 1-7
//   SPACE / ENTER     : Drop Yellow disc into selected column
//   1 - 7             : Instant drop directly into column 1-7
//   R                 : Start New Game
//   Q                 : Quit cleanly back to BASIC / Monitor
// ============================================================================

.cpu _65c02
.encoding "ascii"
.file [name="bin/connect4.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

* = $0301 "Connect Four vs 6502 AI (BASIC Stub + Machine Code)"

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
.label ZP_CUR_COL   = $28       // Selected column 0..6
.label ZP_STATE     = $29       // 0=playing, 1=player win, 2=AI win, 3=draw
.label ZP_WINS      = $2A       // Session player wins
.label ZP_LOSSES    = $2B       // Session AI wins
.label ZP_DRAWS     = $2C       // Session draws
.label ZP_MOVES     = $2D       // Total discs dropped (0..42)
.label ZP_LAST_AI   = $2E       // Last AI drop col ($FF = none)
.label ZP_MSG       = $2F       // Status message ID
.label ZP_R         = $30
.label ZP_C         = $31
.label ZP_PIECE     = $32       // 1=Player, 2=AI
.label ZP_IDX       = $33
.label ZP_KEY       = $34
.label ZP_BEST_COL  = $35
.label ZP_BEST_SCR  = $36
.label ZP_CUR_SCR   = $37
.label ZP_TRY_COL   = $38
.label ZP_TRY_ROW   = $39
.label ZP_TRY_IDX   = $3A
.label ZP_TMP0      = $3B
.label ZP_TMP1      = $3C
.label ZP_SUB_R     = $3D
.label ZP_SUB_C     = $3E

.const P_EMPTY      = 0
.const P_PLAYER     = 1
.const P_AI         = 2

// Message IDs
.const MSG_YOURTURN = 0
.const MSG_FULL     = 1
.const MSG_WIN      = 2
.const MSG_LOSE     = 3
.const MSG_DRAW     = 4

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

    stz ZP_WINS
    stz ZP_LOSSES
    stz ZP_DRAWS
    jsr new_game
    jsr draw_static_ui

game_loop:
    jsr draw_board_ui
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
    jsr new_game
    jmp game_loop
!not_r:
    lda ZP_STATE
    beq !playing+
    jmp game_loop
!playing:
    lda ZP_KEY
    cmp #KEY_LT; beq !mv_l+
    cmp #'A';    beq !mv_l+
    cmp #KEY_RT; beq !mv_r+
    cmp #'D';    beq !mv_r+
    cmp #' ';    beq !drop_cur+
    cmp #$0D;    beq !drop_cur+
    cmp #'1'
    bcc !gl_end+
    cmp #'8'
    bcs !gl_end+
    sec
    sbc #'1'
    sta ZP_CUR_COL
    bra !drop_cur+

!mv_l:
    lda ZP_CUR_COL
    beq !gl_end+
    dec ZP_CUR_COL
    bra !gl_end+
!mv_r:
    lda ZP_CUR_COL
    cmp #6
    bcs !gl_end+
    inc ZP_CUR_COL
!gl_end:
    jmp game_loop

!drop_cur:
    jsr player_turn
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
// Reset Board for a New Game
// ============================================================================
new_game:
    lda #3
    sta ZP_CUR_COL
    stz ZP_STATE
    stz ZP_MOVES
    stz ZP_MSG
    lda #$FF
    sta ZP_LAST_AI

    ldx #41
!ng_b:
    stz BOARD,x
    dex
    bpl !ng_b-

    ldx #6
!ng_h:
    stz COL_H,x
    dex
    bpl !ng_h-
    rts

// ============================================================================
// Drop Piece A (1 or 2) into Column X (0..6)
// Returns C=1 if dropped (with row in Y, board idx in ZP_IDX), C=0 if full
// ============================================================================
drop_piece:
    sta ZP_TMP0
    lda COL_H,x
    cmp #6
    bcc !dp_ok+
    clc
    rts
!dp_ok:
    lda #5
    sec
    sbc COL_H,x                 // row = 5 - COL_H[col]
    tay
    lda mul7,y
    stx ZP_TMP1
    clc
    adc ZP_TMP1
    sta ZP_IDX
    phx
    tax
    lda ZP_TMP0
    sta BOARD,x
    plx
    inc COL_H,x
    sec
    rts

// Undo top piece in Column X (0..6)
undo_piece:
    dec COL_H,x
    lda #5
    sec
    sbc COL_H,x
    tay
    lda mul7,y
    stx ZP_TMP1
    clc
    adc ZP_TMP1
    phx
    tax
    stz BOARD,x
    plx
    rts

// ============================================================================
// Check if Piece A (1 or 2) has 4-in-a-row anywhere on the 7x6 board
// Returns C=1 if win, C=0 if not.
// ============================================================================
check_win:
    sta ZP_PIECE

    // 1. Horizontal: rows 0..5, cols 0..3 (stride +1)
    stz ZP_R
!cw_hr:
    ldy ZP_R
    lda mul7,y
    tax
    ldy #4                      // 4 starting columns (0..3)
!cw_hc:
    lda BOARD,x;   cmp ZP_PIECE; bne !cw_hn+
    lda BOARD+1,x; cmp ZP_PIECE; bne !cw_hn+
    lda BOARD+2,x; cmp ZP_PIECE; bne !cw_hn+
    lda BOARD+3,x; cmp ZP_PIECE; bne !cw_hn+
    sec; rts
!cw_hn:
    inx
    dey
    bne !cw_hc-
    inc ZP_R
    lda ZP_R; cmp #6; bcc !cw_hr-

    // 2. Vertical: rows 0..2, cols 0..6 (stride +7 -> indices 0..20)
    ldx #0
!cw_v:
    lda BOARD,x;    cmp ZP_PIECE; bne !cw_vn+
    lda BOARD+7,x;  cmp ZP_PIECE; bne !cw_vn+
    lda BOARD+14,x; cmp ZP_PIECE; bne !cw_vn+
    lda BOARD+21,x; cmp ZP_PIECE; bne !cw_vn+
    sec; rts
!cw_vn:
    inx
    cpx #21
    bcc !cw_v-

    // 3. Diagonal Down-Right: rows 0..2, cols 0..3 (stride +8)
    stz ZP_R
!cw_dr:
    ldy ZP_R
    lda mul7,y
    tax
    ldy #4
!cw_drc:
    lda BOARD,x;    cmp ZP_PIECE; bne !cw_drn+
    lda BOARD+8,x;  cmp ZP_PIECE; bne !cw_drn+
    lda BOARD+16,x; cmp ZP_PIECE; bne !cw_drn+
    lda BOARD+24,x; cmp ZP_PIECE; bne !cw_drn+
    sec; rts
!cw_drn:
    inx
    dey
    bne !cw_drc-
    inc ZP_R
    lda ZP_R; cmp #3; bcc !cw_dr-

    // 4. Diagonal Down-Left: rows 0..2, cols 3..6 (stride +6)
    stz ZP_R
!cw_dl:
    ldy ZP_R
    lda mul7,y
    clc
    adc #3
    tax
    ldy #4
!cw_dlc:
    lda BOARD,x;    cmp ZP_PIECE; bne !cw_dln+
    lda BOARD+6,x;  cmp ZP_PIECE; bne !cw_dln+
    lda BOARD+12,x; cmp ZP_PIECE; bne !cw_dln+
    lda BOARD+18,x; cmp ZP_PIECE; bne !cw_dln+
    sec; rts
!cw_dln:
    inx
    dey
    bne !cw_dlc-
    inc ZP_R
    lda ZP_R; cmp #3; bcc !cw_dl-

    clc
    rts

// ============================================================================
// Execute Player Move + 6502 AI Response
// ============================================================================
player_turn:
    ldx ZP_CUR_COL
    lda #P_PLAYER
    jsr drop_piece
    bcs !pt_ok+
    lda #MSG_FULL
    sta ZP_MSG
    jsr hw_sfx_bad
    rts

!pt_ok:
    inc ZP_MOVES
    jsr hw_sfx_click
    lda #P_PLAYER
    jsr check_win
    bcc !pt_draw+
    lda #$01; sta ZP_STATE
    lda #MSG_WIN; sta ZP_MSG
    inc ZP_WINS
    jsr hw_sfx_good
    rts

!pt_draw:
    lda ZP_MOVES
    cmp #42
    bcc !pt_ai+
    lda #$03; sta ZP_STATE
    lda #MSG_DRAW; sta ZP_MSG
    inc ZP_DRAWS
    rts

!pt_ai:
    jsr ai_choose_col           // Returns chosen column in A (0..6)
    sta ZP_LAST_AI
    tax
    lda #P_AI
    jsr drop_piece
    inc ZP_MOVES

    lda #P_AI
    jsr check_win
    bcc !ai_draw+
    lda #$02; sta ZP_STATE
    lda #MSG_LOSE; sta ZP_MSG
    inc ZP_LOSSES
    jsr hw_sfx_bad
    rts

!ai_draw:
    lda ZP_MOVES
    cmp #42
    bcc !ai_cont+
    lda #$03; sta ZP_STATE
    lda #MSG_DRAW; sta ZP_MSG
    inc ZP_DRAWS
    rts

!ai_cont:
    lda #MSG_YOURTURN
    sta ZP_MSG
    rts

// ============================================================================
// Smart 6502 Tactical AI (Returns best playable column 0..6 in A)
// ============================================================================
ai_choose_col:
    // --- Pass 1: Immediate AI Win? ---
    stz ZP_TRY_COL
!ai_p1:
    ldx ZP_TRY_COL
    lda #P_AI
    jsr drop_piece
    bcc !ai_p1n+
    lda #P_AI
    jsr check_win
    php
    ldx ZP_TRY_COL
    jsr undo_piece
    plp
    bcc !ai_p1n+
    lda ZP_TRY_COL
    rts
!ai_p1n:
    inc ZP_TRY_COL
    lda ZP_TRY_COL; cmp #7; bcc !ai_p1-

    // --- Pass 2: Immediate Player Win Block? ---
    stz ZP_TRY_COL
!ai_p2:
    ldx ZP_TRY_COL
    lda #P_PLAYER
    jsr drop_piece
    bcc !ai_p2n+
    lda #P_PLAYER
    jsr check_win
    php
    ldx ZP_TRY_COL
    jsr undo_piece
    plp
    bcc !ai_p2n+
    lda ZP_TRY_COL
    rts
!ai_p2n:
    inc ZP_TRY_COL
    lda ZP_TRY_COL; cmp #7; bcc !ai_p2-

    // --- Pass 3: Heuristic Evaluation (center + lookahead + blunder check) ---
    stz ZP_BEST_SCR
    lda #$FF
    sta ZP_BEST_COL
    stz ZP_TRY_COL
!ai_p3:
    ldx ZP_TRY_COL
    lda #P_AI
    jsr drop_piece
    bcs !ai_p3ok+
    jmp !ai_p3n+
!ai_p3ok:
    sty ZP_TRY_ROW
    lda ZP_IDX
    sta ZP_TRY_IDX

    // Base score = 40 + center_weight[col] + (rand & 3)
    ldx ZP_TRY_COL
    lda col_weight,x
    clc
    adc #40
    sta ZP_CUR_SCR
    jsr hw_rand
    and #$03
    clc
    adc ZP_CUR_SCR
    sta ZP_CUR_SCR

    // 3a. Blunder check: would playing here allow Player to win immediately above?
    ldx ZP_TRY_COL
    lda #P_PLAYER
    jsr drop_piece
    bcc !ai_nobl+
    lda #P_PLAYER
    jsr check_win
    php
    ldx ZP_TRY_COL
    jsr undo_piece
    plp
    bcc !ai_nobl+
    // Huge penalty! Only play this column if every other move is impossible!
    lda #$02
    sta ZP_CUR_SCR
    jmp !ai_eval_dn+

!ai_nobl:
    // 3b. Adjacency bonus around (ZP_TRY_ROW, ZP_TRY_COL)
    // Check left neighbor
    lda ZP_TRY_COL
    beq !ai_adj_r+
    ldx ZP_TRY_IDX
    dex
    jsr score_neighbor
!ai_adj_r:
    lda ZP_TRY_COL
    cmp #6
    bcs !ai_adj_d+
    ldx ZP_TRY_IDX
    inx
    jsr score_neighbor
!ai_adj_d:
    lda ZP_TRY_ROW
    cmp #5
    bcs !ai_dbl+
    lda ZP_TRY_IDX
    clc
    adc #7
    tax
    jsr score_neighbor

!ai_dbl:
    // 3c. 2-ply threat lookahead: count columns where AI would win next turn
    stz ZP_C
!ai_2p:
    ldx ZP_C
    lda #P_AI
    jsr drop_piece
    bcc !ai_2pn+
    lda #P_AI
    jsr check_win
    php
    ldx ZP_C
    jsr undo_piece
    plp
    bcc !ai_2pn+
    lda ZP_CUR_SCR
    clc
    adc #10                     // Threatening a win is great!
    sta ZP_CUR_SCR
!ai_2pn:
    inc ZP_C
    lda ZP_C; cmp #7; bcc !ai_2p-

!ai_eval_dn:
    // Undo our trial AI piece
    ldx ZP_TRY_COL
    jsr undo_piece

    // Keep if better than ZP_BEST_SCR (or first valid col)
    lda ZP_BEST_COL
    bmi !ai_take+
    lda ZP_CUR_SCR
    cmp ZP_BEST_SCR
    bcc !ai_p3n+
!ai_take:
    lda ZP_CUR_SCR
    sta ZP_BEST_SCR
    lda ZP_TRY_COL
    sta ZP_BEST_COL

!ai_p3n:
    inc ZP_TRY_COL
    lda ZP_TRY_COL
    cmp #7
    bcs !ai_ret+
    jmp !ai_p3-

!ai_ret:
    lda ZP_BEST_COL
    rts

// Add +4 if BOARD[X] == AI, +2 if BOARD[X] == PLAYER
score_neighbor:
    lda BOARD,x
    cmp #P_AI
    bne !sn_p+
    lda ZP_CUR_SCR
    clc
    adc #4
    sta ZP_CUR_SCR
    rts
!sn_p:
    cmp #P_PLAYER
    bne !sn_dn+
    lda ZP_CUR_SCR
    clc
    adc #2
    sta ZP_CUR_SCR
!sn_dn:
    rts

// ============================================================================
// VT100 Rendering
// ============================================================================
draw_static_ui:
    jsr hw_vt_cls
    // Header bar (Row 1)
    ldx #1; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx #<str_hdr; ldy #>str_hdr; jsr hw_puts
    jsr hw_vt_reset

    // Column numbers (Row 3)
    ldx #5; ldy #3; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_cnum; ldy #>str_cnum; jsr hw_puts
    jsr hw_vt_reset

    // Top Blue Board Lip (Row 5) & Bottom Stand (Row 18)
    ldx #5; ldy #5; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx #<str_top; ldy #>str_top; jsr hw_puts

    ldx #5; ldy #18; jsr hw_vt_goto
    ldx #<str_bot; ldy #>str_bot; jsr hw_puts
    jsr hw_vt_reset

    // Right Sidebar Info (Cols 52..78)
    ldx #52; ldy #5; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_sb0; ldy #>str_sb0; jsr hw_puts

    ldx #52; ldy #7; jsr hw_vt_goto
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BYEL; jsr hw_vt_fg_bg
    ldx #<str_d_p; ldy #>str_d_p; jsr hw_puts
    jsr hw_vt_reset
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_sb_y; ldy #>str_sb_y; jsr hw_puts

    ldx #52; ldy #9; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BRED; jsr hw_vt_fg_bg
    ldx #<str_d_a; ldy #>str_d_a; jsr hw_puts
    jsr hw_vt_reset
    lda #ANSI_FG_BRED; jsr hw_vt_sgr
    ldx #<str_sb_a; ldy #>str_sb_a; jsr hw_puts

    ldx #52; ldy #12; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_sb_sc; ldy #>str_sb_sc; jsr hw_puts

    // Footer controls (Row 25)
    ldx #1; ldy #25; jsr hw_vt_goto
    lda #ANSI_FG_BLK; ldx #ANSI_BG_WHT; jsr hw_vt_fg_bg
    ldx #<str_ctl; ldy #>str_ctl; jsr hw_puts
    jmp hw_vt_reset

draw_board_ui:
    // --- Floating Drop Cursor (Row 4) ---
    ldx #5; ldy #4; jsr hw_vt_goto
    ldx #<str_clr44; ldy #>str_clr44; jsr hw_puts
    lda ZP_STATE
    bne !db_grid+               // Hide cursor when game over
    ldx ZP_CUR_COL
    lda cur_col_x,x
    tax
    ldy #4
    jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_arr; ldy #>str_arr; jsr hw_puts
    jsr hw_vt_reset

!db_grid:
    // --- Render 6 Rows x 7 Columns (each board row = 2 screen lines!) ---
    // Rows 6..17 on VT100 (row r occupies lines 6+2r and 7+2r)
    stz ZP_R
!db_r:
    lda ZP_R
    asl                         // 2*r
    clc
    adc #6
    sta ZP_SUB_R

    // Top half of disc row (line 6+2r)
    ldx #5; ldy ZP_SUB_R; jsr hw_vt_goto
    jsr draw_grid_line_top

    // Bottom half of disc row (line 7+2r)
    ldx #5; ldy ZP_SUB_R; iny; jsr hw_vt_goto
    jsr draw_grid_line_bot

    inc ZP_R
    lda ZP_R; cmp #6; bcc !db_r-

    // --- Update Sidebar Scoreboard & Last AI Move ---
    ldx #52; ldy #14; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_sc_y; ldy #>str_sc_y; jsr hw_puts
    lda ZP_WINS; jsr hw_put_dec2

    ldx #52; ldy #15; jsr hw_vt_goto
    lda #ANSI_FG_BRED; jsr hw_vt_sgr
    ldx #<str_sc_a; ldy #>str_sc_a; jsr hw_puts
    lda ZP_LOSSES; jsr hw_put_dec2

    ldx #52; ldy #16; jsr hw_vt_goto
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx #<str_sc_d; ldy #>str_sc_d; jsr hw_puts
    lda ZP_DRAWS; jsr hw_put_dec2

    ldx #52; ldy #18; jsr hw_vt_goto
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    lda ZP_LAST_AI
    bmi !db_noai+
    ldx #<str_last; ldy #>str_last; jsr hw_puts
    lda ZP_LAST_AI; clc; adc #'1'; jsr hw_putc
    lda #' '; jsr hw_putc
    bra !db_msg+
!db_noai:
    ldx #<str_clr20; ldy #>str_clr20; jsr hw_puts

!db_msg:
    // --- Status Banner (Row 21) ---
    jsr hw_vt_reset
    ldx #5; ldy #21; jsr hw_vt_goto
    lda ZP_MSG
    cmp #MSG_WIN
    bne !dm_1+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BGRN; jsr hw_vt_fg_bg
    bra !dm_p+
!dm_1:
    cmp #MSG_LOSE
    bne !dm_2+
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BRED; jsr hw_vt_fg_bg
    bra !dm_p+
!dm_2:
    cmp #MSG_DRAW
    bne !dm_3+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BYEL; jsr hw_vt_fg_bg
    bra !dm_p+
!dm_3:
    cmp #MSG_FULL
    bne !dm_4+
    lda #ANSI_FG_BRED; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
    bra !dm_p+
!dm_4:
    lda #ANSI_FG_BYEL; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
!dm_p:
    ldx ZP_MSG
    lda msg_lo,x; pha
    lda msg_hi,x; tay
    pla; tax
    jsr hw_puts
    jmp hw_vt_reset

// Draw top line of board row ZP_R (43 chars wide: "| " + 7 * ("(O)  | "))
// Each cell is 6 chars: 1 Blue space + 4-char colored disc + 1 Blue space!
// Total width = 1 + 7*6 = 43 chars!
draw_grid_line_top:
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda #' '; jsr hw_putc
    stz ZP_C
!dgt_c:
    ldy ZP_R
    lda mul7,y
    clc
    adc ZP_C
    tax
    lda BOARD,x
    jsr print_disc_top
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda #' '; jsr hw_putc
    lda #' '; jsr hw_putc
    inc ZP_C
    lda ZP_C; cmp #7; bcc !dgt_c-
    jmp hw_vt_reset

draw_grid_line_bot:
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda #' '; jsr hw_putc
    stz ZP_C
!dgb_c:
    ldy ZP_R
    lda mul7,y
    clc
    adc ZP_C
    tax
    lda BOARD,x
    jsr print_disc_bot
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda #' '; jsr hw_putc
    lda #' '; jsr hw_putc
    inc ZP_C
    lda ZP_C; cmp #7; bcc !dgb_c-
    jmp hw_vt_reset

// Print 4-char disc top half for piece A (0=empty, 1=Player Yellow, 2=AI Red)
print_disc_top:
    beq !pdt_e+
    cmp #P_PLAYER
    bne !pdt_a+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BYEL; jsr hw_vt_fg_bg
    ldx #<str_p_t; ldy #>str_p_t; jmp hw_puts
!pdt_a:
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BRED; jsr hw_vt_fg_bg
    ldx #<str_a_t; ldy #>str_a_t; jmp hw_puts
!pdt_e:
    lda #ANSI_FG_GRY; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
    ldx #<str_e_t; ldy #>str_e_t; jmp hw_puts

print_disc_bot:
    beq !pdb_e+
    cmp #P_PLAYER
    bne !pdb_a+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BYEL; jsr hw_vt_fg_bg
    ldx #<str_p_b; ldy #>str_p_b; jmp hw_puts
!pdb_a:
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BRED; jsr hw_vt_fg_bg
    ldx #<str_a_b; ldy #>str_a_b; jmp hw_puts
!pdb_e:
    lda #ANSI_FG_GRY; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
    ldx #<str_e_b; ldy #>str_e_b; jmp hw_puts

// ============================================================================
// HD44780 16x2 LCD Update
// ============================================================================
update_lcd:
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd0; ldy #>str_lcd0; jsr hw_lcd_puts
    ldx #0; ldy #1; jsr hw_lcd_goto
    ldx #<str_lcd1; ldy #>str_lcd1; jsr hw_lcd_puts
    lda ZP_WINS; jsr hw_lcd_dec2
    ldx #<str_lcd2; ldy #>str_lcd2; jsr hw_lcd_puts
    lda ZP_LOSSES; jsr hw_lcd_dec2
    ldx #<str_lcd3; ldy #>str_lcd3; jsr hw_lcd_puts
    lda ZP_DRAWS; clc; adc #'0'; jsr hw_lcd_putc
    rts

// ============================================================================
// Tables & Strings
// ============================================================================
mul7:       .byte 0, 7, 14, 21, 28, 35
col_weight: .byte 4, 8, 12, 16, 12, 8, 4
cur_col_x:  .byte 6, 12, 18, 24, 30, 36, 42

str_hdr:    .text "  C O N N E C T   F O U R   vs  6502 AI                         [R]New [Q]Quit "; .byte 0
str_cnum:   .text "  1     2     3     4     5     6     7    "; .byte 0
str_arr:    .text " VV "; .byte 0
str_top:    .text "+=========================================+"; .byte 0
str_bot:    .text "+=========================================+"; .byte 0

str_p_t:    .text " OO "; .byte 0
str_p_b:    .text " OO "; .byte 0
str_a_t:    .text " XX "; .byte 0
str_a_b:    .text " XX "; .byte 0
str_e_t:    .text " .. "; .byte 0
str_e_b:    .text " .. "; .byte 0

str_sb0:    .text "=== PLAYERS ==="; .byte 0
str_d_p:    .text " OO "; .byte 0
str_d_a:    .text " XX "; .byte 0
str_sb_y:   .text "  YOU (Yellow)"; .byte 0
str_sb_a:   .text "  6502 AI (Red)"; .byte 0
str_sb_sc:  .text "=== SCOREBOARD ==="; .byte 0
str_sc_y:   .text "YOUR WINS : "; .byte 0
str_sc_a:   .text "6502 WINS : "; .byte 0
str_sc_d:   .text "DRAWS     : "; .byte 0
str_last:   .text "6502 dropped Col "; .byte 0

str_clr20:  .text "                    "; .byte 0
str_clr44:  .text "                                            "; .byte 0
str_ctl:    .text " [LEFT/RIGHT or A/D] Aim   [SPACE/ENTER or 1-7] Drop   [R] New Game   [Q] Quit "; .byte 0

str_lcd0:   .text "CONNECT 4   6502"; .byte 0
str_lcd1:   .text "W:"; .byte 0
str_lcd2:   .text " L:"; .byte 0
str_lcd3:   .text " D:"; .byte 0

msg_lo:     .byte <m0, <m1, <m2, <m3, <m4
msg_hi:     .byte >m0, >m1, >m2, >m3, >m4
m0: .text "Your turn! Pick a column (1-7 or ARROWS + SPACE) to drop your Yellow disc."; .byte 0
m1: .text "That column is FULL! Choose another column (1-7).                         "; .byte 0
m2: .text "  *** CONNECT FOUR! YOU BEAT THE 6502 AI! Press [R] for Rematch! ***      "; .byte 0
m3: .text "  *** 6502 AI CONNECTS FOUR! Press [R] to Challenge Again! ***            "; .byte 0
m4: .text "  *** BOARD FULL - IT'S A DRAW! Press [R] for a Rematch! ***              "; .byte 0

// ============================================================================
// BSS Buffers
// ============================================================================
prog_end:
.label sav_zp   = prog_end
.label BOARD    = sav_zp + 48               // 42 bytes (6 rows x 7 cols)
.label COL_H    = BOARD + 42                // 7 bytes (height 0..6 per col)
.label bss_end  = COL_H + 7
