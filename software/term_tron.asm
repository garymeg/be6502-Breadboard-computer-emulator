// ============================================================================
// TRON LIGHTCYCLES (65C02 VT100/ANSI Real-Time Arcade)
// ============================================================================
// Option 10 — 100% ROM-Independent (Zero KERNAL / BASIC / Monitor calls!)
// Uses shared hardware library: software/vt100_hw.asm
//
// Features:
//   - Differential cell redraws (only 4 updated cells per tick!) — smooth and
//     flicker-free even over real 19200 baud serial terminals
//   - 1-Player vs Smart 6502 AI (lookahead ray-casting + dead-end avoidance)
//     OR 2-Player Local Mode on one keyboard!
//   - 3 Speed Levels (1=Chill, 2=Normal, 3=Turbo) + Pause ([P])
//   - 64x20 Arena with vivid ANSI Cyan vs Red light trails & crash explosions
//   - Live HD44780 16x2 LCD match scoreboard + optional 6581 SID sound effects
//   - Includes Microsoft BASIC loader stub at $0301 (10 CALL 781)
//
// Controls:
//   1P Mode : ARROWS or WASD steer Cyan Lightcycle vs 6502 AI (Red)
//   2P Mode : WASD = Player 1 (Cyan)  |  ARROWS or IJKL = Player 2 (Red)
//   P       : Pause / Resume
//   M       : Toggle 1P vs AI / 2P Local (between rounds or anytime)
//   1 / 2 / 3 : Select Speed (Slow / Normal / Turbo)
//   R       : Reset Match Scores & Restart
//   Q       : Quit cleanly back to BASIC / Monitor
// ============================================================================

.cpu _65c02
.encoding "ascii"
.file [name="bin/tron.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

* = $0301 "Tron Lightcycles (BASIC Stub + Machine Code)"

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
.label ZP_MODE      = $28       // 0 = 1P vs 6502 AI, 1 = 2P Local
.label ZP_SPEED     = $29       // 0 = Slow, 1 = Normal, 2 = Turbo
.label ZP_P1_X      = $2A       // 0..63
.label ZP_P1_Y      = $2B       // 0..19
.label ZP_P1_DIR    = $2C       // 0=Up, 1=Right, 2=Down, 3=Left
.label ZP_P1_NDIR   = $2D       // Buffered next direction
.label ZP_P2_X      = $2E
.label ZP_P2_Y      = $2F
.label ZP_P2_DIR    = $30
.label ZP_P2_NDIR   = $31
.label ZP_P1_WINS   = $32
.label ZP_P2_WINS   = $33
.label ZP_DRAWS     = $34
.label ZP_ROUND     = $35
.label ZP_P1_DEAD   = $36
.label ZP_P2_DEAD   = $37
.label ZP_PTR_L     = $38
.label ZP_PTR_H     = $39
.label ZP_DLY_OUT   = $3A
.label ZP_DLY_IN    = $3B
.label ZP_QUIT      = $3C
.label ZP_RESTART   = $3D
.label ZP_TMP0      = $3E
.label ZP_TMP1      = $3F
.label ZP_AI_BESTD  = $40
.label ZP_AI_BESTS  = $41
.label ZP_AI_TRYD   = $42
.label ZP_AI_SCR    = $43
.label ZP_CX        = $44
.label ZP_CY        = $45
.label ZP_PAUSED    = $46
.label ZP_OLD1_X    = $47
.label ZP_OLD1_Y    = $48
.label ZP_OLD2_X    = $49
.label ZP_OLD2_Y    = $4A
.label ZP_KEY       = $4B

.const ARENA_W      = 64
.const ARENA_H      = 20
.const ARENA_X0     = 9         // VT100 1-based X offset (Cols 9..72)
.const ARENA_Y0     = 3         // VT100 1-based Y offset (Rows 3..22)

.const DIR_UP       = 0
.const DIR_RT       = 1
.const DIR_DN       = 2
.const DIR_LT       = 3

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

    stz ZP_MODE                 // Default: 1P vs 6502 AI
    lda #$01
    sta ZP_SPEED                // Default: Normal speed

reset_match:
    stz ZP_P1_WINS
    stz ZP_P2_WINS
    stz ZP_DRAWS
    lda #$01
    sta ZP_ROUND

start_round:
    jsr init_round
    jsr draw_arena_frame
    jsr draw_hud
    jsr update_lcd

    // Draw initial Lightcycle heads
    lda ZP_P1_X; ldx ZP_P1_Y; jsr draw_p1_head
    lda ZP_P2_X; ldx ZP_P2_Y; jsr draw_p2_head

    // Short countdown/ready pause (~1 tick) so player sees start position
    jsr tick_delay_poll
    lda ZP_QUIT
    beq !loop_go+
    jmp do_quit
!loop_go:
    lda ZP_RESTART
    beq !round_loop+
    jmp reset_match

// ============================================================================
// Real-Time Game Tick Loop
// ============================================================================
!round_loop:
    jsr tick_delay_poll
    lda ZP_QUIT
    beq !rl_1+
    jmp do_quit
!rl_1:
    lda ZP_RESTART
    beq !rl_2+
    jmp reset_match
!rl_2:
    lda ZP_PAUSED
    bne !round_loop-

    // Apply buffered player 1 direction (prevent 180-deg reverse!)
    lda ZP_P1_NDIR
    eor ZP_P1_DIR
    cmp #$02                    // Opposite directions differ by XOR 2!
    beq !p1_keep+
    lda ZP_P1_NDIR
    sta ZP_P1_DIR
!p1_keep:

    // Player 2 direction: AI or human buffered input
    lda ZP_MODE
    bne !p2_human+
    jsr ai_pick_dir
    sta ZP_P2_DIR
    bra !do_step+
!p2_human:
    lda ZP_P2_NDIR
    eor ZP_P2_DIR
    cmp #$02
    beq !do_step+
    lda ZP_P2_NDIR
    sta ZP_P2_DIR

!do_step:
    // Save old heads so we can convert them to solid trail blocks
    lda ZP_P1_X; sta ZP_OLD1_X
    lda ZP_P1_Y; sta ZP_OLD1_Y
    lda ZP_P2_X; sta ZP_OLD2_X
    lda ZP_P2_Y; sta ZP_OLD2_Y

    // Advance P1 coordinates & check wall/trail collision
    stz ZP_P1_DEAD
    stz ZP_P2_DEAD
    ldx ZP_P1_DIR
    lda ZP_P1_X; clc; adc dir_dx,x; sta ZP_P1_X
    lda ZP_P1_Y; clc; adc dir_dy,x; sta ZP_P1_Y
    lda ZP_P1_X; ldx ZP_P1_Y; jsr is_blocked
    bcc !p1_ok+
    lda #$01; sta ZP_P1_DEAD
!p1_ok:

    // Advance P2 coordinates & check wall/trail collision
    ldx ZP_P2_DIR
    lda ZP_P2_X; clc; adc dir_dx,x; sta ZP_P2_X
    lda ZP_P2_Y; clc; adc dir_dy,x; sta ZP_P2_Y
    lda ZP_P2_X; ldx ZP_P2_Y; jsr is_blocked
    bcc !p2_ok+
    lda #$01; sta ZP_P2_DEAD
!p2_ok:

    // Check head-on collision (both moved into exact same cell)
    lda ZP_P1_DEAD; ora ZP_P2_DEAD
    bne !chk_end+
    lda ZP_P1_X; cmp ZP_P2_X; bne !chk_end+
    lda ZP_P1_Y; cmp ZP_P2_Y; bne !chk_end+
    lda #$01
    sta ZP_P1_DEAD
    sta ZP_P2_DEAD

!chk_end:
    // Convert old heads into trails on screen (differential redraw!)
    lda ZP_OLD1_X; ldx ZP_OLD1_Y; jsr draw_p1_trail
    lda ZP_OLD2_X; ldx ZP_OLD2_Y; jsr draw_p2_trail

    // Mark surviving heads in ARENA and draw them!
    lda ZP_P1_DEAD
    bne !p1_boom+
    lda ZP_P1_X; ldx ZP_P1_Y; ldy #$01; jsr arena_set
    lda ZP_P1_X; ldx ZP_P1_Y; jsr draw_p1_head
    bra !p2_dr+
!p1_boom:
    lda ZP_OLD1_X; ldx ZP_OLD1_Y; jsr draw_crash

!p2_dr:
    lda ZP_P2_DEAD
    bne !p2_boom+
    lda ZP_P2_X; ldx ZP_P2_Y; ldy #$02; jsr arena_set
    lda ZP_P2_X; ldx ZP_P2_Y; jsr draw_p2_head
    bra !chk_over+
!p2_boom:
    lda ZP_OLD2_X; ldx ZP_OLD2_Y; jsr draw_crash

!chk_over:
    lda ZP_P1_DEAD
    ora ZP_P2_DEAD
    bne round_over
    jmp !round_loop-

// ============================================================================
// Round Over Banner & Post-Round Menu
// ============================================================================
round_over:
    jsr hw_sfx_bad
    lda ZP_P1_DEAD
    beq !ro_p1w+
    lda ZP_P2_DEAD
    beq !ro_p2w+
    // Both crashed -> Draw!
    inc ZP_DRAWS
    ldx #<str_draw; ldy #>str_draw
    lda #ANSI_FG_BLK; pha; lda #ANSI_BG_BYEL; pha
    bra !ro_show+
!ro_p1w:
    inc ZP_P1_WINS
    jsr hw_sfx_good
    ldx #<str_p1w; ldy #>str_p1w
    lda #ANSI_FG_BLK; pha; lda #ANSI_BG_BCYN; pha
    bra !ro_show+
!ro_p2w:
    inc ZP_P2_WINS
    lda ZP_MODE
    bne !ro_p2h+
    ldx #<str_aiw; ldy #>str_aiw
    bra !ro_p2c+
!ro_p2h:
    ldx #<str_p2w; ldy #>str_p2w
!ro_p2c:
    lda #ANSI_FG_BWHT; pha; lda #ANSI_BG_BRED; pha

!ro_show:
    stx ZP_TMP0
    sty ZP_TMP1
    jsr draw_hud
    jsr update_lcd

    ldx #21; ldy #12; jsr hw_vt_goto
    pla; tax                    // BG
    pla                         // FG
    jsr hw_vt_fg_bg
    ldx ZP_TMP0; ldy ZP_TMP1; jsr hw_puts
    jsr hw_vt_reset

    ldx #18; ldy #14; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
    ldx #<str_next; ldy #>str_next; jsr hw_puts
    jsr hw_vt_reset

!ro_wait:
    jsr hw_wait_key
    cmp #'Q'; bne !rw1+; jmp do_quit
!rw1:
    cmp #'R'; bne !rw2+; jsr hw_sfx_click; jmp reset_match
!rw2:
    cmp #'M'; bne !rw3+
    lda ZP_MODE; eor #$01; sta ZP_MODE
    jsr hw_sfx_click
    jmp reset_match
!rw3:
    cmp #'1'; beq !rw_sp+
    cmp #'2'; beq !rw_sp+
    cmp #'3'; beq !rw_sp+
    cmp #' '; beq !rw_go+
    cmp #$0D; beq !rw_go+
    bra !ro_wait-

!rw_sp:
    sec; sbc #'1'; sta ZP_SPEED
    jsr hw_sfx_click
    jsr draw_hud
    bra !ro_wait-

!rw_go:
    inc ZP_ROUND
    jsr hw_sfx_click
    jmp start_round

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
// Initialize Arena & Lightcycle Starting Positions
// ============================================================================
init_round:
    stz ZP_QUIT
    stz ZP_RESTART
    stz ZP_PAUSED

    // Clear 1280-byte ARENA (5 pages of 256 bytes)
    lda #<ARENA; sta ZP_PTR_L
    lda #>ARENA; sta ZP_PTR_H
    ldx #$05
    ldy #$00
    lda #$00
!ir_cl:
    sta (ZP_PTR_L),y
    iny
    bne !ir_cl-
    inc ZP_PTR_H
    dex
    bne !ir_cl-

    // Start P1 on left moving Right, P2/AI on right moving Left
    lda #12; sta ZP_P1_X
    lda #10; sta ZP_P1_Y
    lda #DIR_RT; sta ZP_P1_DIR; sta ZP_P1_NDIR

    lda #51; sta ZP_P2_X
    lda #10; sta ZP_P2_Y
    lda #DIR_LT; sta ZP_P2_DIR; sta ZP_P2_NDIR

    // Mark starting cells occupied
    lda ZP_P1_X; ldx ZP_P1_Y; ldy #$01; jsr arena_set
    lda ZP_P2_X; ldx ZP_P2_Y; ldy #$02; jsr arena_set
    rts

// ============================================================================
// Arena Grid Helpers (A = x 0..63, X = y 0..19)
// ============================================================================
// Returns C=1 if (A=x, X=y) is out of bounds or occupied, C=0 if free
is_blocked:
    cmp #ARENA_W
    bcs !ib_yes+
    cpx #ARENA_H
    bcs !ib_yes+
    clc
    adc row_lo,x
    sta ZP_PTR_L
    lda row_hi,x
    adc #$00
    sta ZP_PTR_H
    ldy #$00
    lda (ZP_PTR_L),y
    bne !ib_yes+
    clc
    rts
!ib_yes:
    sec
    rts

// Set ARENA[X][A] = Y
arena_set:
    clc
    adc row_lo,x
    sta ZP_PTR_L
    lda row_hi,x
    adc #$00
    sta ZP_PTR_H
    tya
    ldy #$00
    sta (ZP_PTR_L),y
    rts

// ============================================================================
// Smart 6502 Lightcycle AI (Ray-casting + Open-Neighbor Heuristic)
// Returns best direction 0..3 in A
// ============================================================================
ai_pick_dir:
    stz ZP_AI_BESTS
    lda ZP_P2_DIR
    sta ZP_AI_BESTD

    // Test 3 candidate relative turns: 0 (straight), 1 (right), 3 (left)
    ldy #$00
!ai_lp:
    phy
    lda ZP_P2_DIR
    clc
    adc ai_turn_off,y
    and #$03
    sta ZP_AI_TRYD

    // Step 1 in candidate direction
    tax
    lda ZP_P2_X; clc; adc dir_dx,x; sta ZP_CX
    lda ZP_P2_Y; clc; adc dir_dy,x; sta ZP_CY
    lda ZP_CX; ldx ZP_CY
    jsr is_blocked
    bcc !ai_ok+
    jmp !ai_nx+                 // Immediate crash -> score 0
!ai_ok:

    // Base score = 10 + small straight preference (+3 if y==0) + rand(0..3)
    lda #10
    ply; phy
    bne !ai_ns+
    clc; adc #3
!ai_ns:
    sta ZP_AI_SCR
    jsr hw_rand
    and #$03
    clc
    adc ZP_AI_SCR
    sta ZP_AI_SCR

    // Bonus for free left/right flanks at first step (avoid 1-wide traps!)
    lda ZP_AI_TRYD; inc; and #$03; tax
    lda ZP_CX; clc; adc dir_dx,x
    pha
    lda ZP_CY; clc; adc dir_dy,x
    tax
    pla
    jsr is_blocked
    bcs !ai_fl2+
    lda ZP_AI_SCR; clc; adc #4; sta ZP_AI_SCR
!ai_fl2:
    lda ZP_AI_TRYD; dec; and #$03; tax
    lda ZP_CX; clc; adc dir_dx,x
    pha
    lda ZP_CY; clc; adc dir_dy,x
    tax
    pla
    jsr is_blocked
    bcs !ai_ray+
    lda ZP_AI_SCR; clc; adc #4; sta ZP_AI_SCR

!ai_ray:
    // Cast ray up to 14 cells ahead along ZP_AI_TRYD (+3 per open cell)
    lda #14
    sta ZP_TMP0
!ai_rl:
    ldx ZP_AI_TRYD
    lda ZP_CX; clc; adc dir_dx,x; sta ZP_CX
    lda ZP_CY; clc; adc dir_dy,x; sta ZP_CY
    lda ZP_CX; ldx ZP_CY
    jsr is_blocked
    bcs !ai_rdn+
    lda ZP_AI_SCR; clc; adc #3; sta ZP_AI_SCR
    dec ZP_TMP0
    bne !ai_rl-

!ai_rdn:
    lda ZP_AI_SCR
    cmp ZP_AI_BESTS
    bcc !ai_nx+
    sta ZP_AI_BESTS
    lda ZP_AI_TRYD
    sta ZP_AI_BESTD

!ai_nx:
    ply
    iny
    cpy #$03
    bcs !ai_ret+
    jmp !ai_lp-
!ai_ret:
    lda ZP_AI_BESTD
    rts

// ============================================================================
// Non-Blocking Tick Pacing & Continuous Keyboard Input Polling
// ============================================================================
tick_delay_poll:
    ldx ZP_SPEED
    lda speed_delay,x
    sta ZP_DLY_OUT
!td_out:
    lda #28
    sta ZP_DLY_IN
!td_in:
    jsr hw_rand                 // Stir LFSR continuously
    jsr hw_poll_key
    bcc !td_nk+
    jsr handle_live_key
    lda ZP_QUIT
    ora ZP_RESTART
    bne !td_done+
!td_nk:
    dec ZP_DLY_IN
    bne !td_in-
    dec ZP_DLY_OUT
    bne !td_out-
!td_done:
    rts

handle_live_key:
    sta ZP_KEY
    cmp #'Q'; bne !hk1+
    lda #$01; sta ZP_QUIT; rts
!hk1:
    cmp #'R'; bne !hk2+
    lda #$01; sta ZP_RESTART; rts
!hk2:
    cmp #'P'; bne !hk3+
    lda ZP_PAUSED; eor #$01; sta ZP_PAUSED
    jsr draw_hud
    jmp hw_sfx_click
!hk3:
    cmp #'M'; bne !hk4+
    lda ZP_MODE; eor #$01; sta ZP_MODE
    lda #$01; sta ZP_RESTART
    jmp hw_sfx_click
!hk4:
    cmp #'1'; beq !hk_sp+
    cmp #'2'; beq !hk_sp+
    cmp #'3'; beq !hk_sp+
    bra !hk_dirs+
!hk_sp:
    sec; sbc #'1'; sta ZP_SPEED
    jsr draw_hud
    jmp hw_sfx_click

!hk_dirs:
    lda ZP_KEY
    // WASD always steers P1
    cmp #'W'; bne !d1+; lda #DIR_UP; sta ZP_P1_NDIR; rts
!d1:cmp #'D'; bne !d2+; lda #DIR_RT; sta ZP_P1_NDIR; rts
!d2:cmp #'S'; bne !d3+; lda #DIR_DN; sta ZP_P1_NDIR; rts
!d3:cmp #'A'; bne !d4+; lda #DIR_LT; sta ZP_P1_NDIR; rts

!d4:
    // IJKL steers P2 (in 2P mode)
    cmp #'I'; bne !d5+; lda #DIR_UP; sta ZP_P2_NDIR; rts
!d5:cmp #'L'; bne !d6+; lda #DIR_RT; sta ZP_P2_NDIR; rts
!d6:cmp #'K'; bne !d7+; lda #DIR_DN; sta ZP_P2_NDIR; rts
!d7:cmp #'J'; bne !d8+; lda #DIR_LT; sta ZP_P2_NDIR; rts

!d8:
    // Arrow keys: steer P1 in 1P mode, steer P2 in 2P mode!
    lda ZP_MODE
    bne !arr_p2+
    lda ZP_KEY
    cmp #KEY_UP; bne !a1+; lda #DIR_UP; sta ZP_P1_NDIR; rts
!a1:cmp #KEY_RT; bne !a2+; lda #DIR_RT; sta ZP_P1_NDIR; rts
!a2:cmp #KEY_DN; bne !a3+; lda #DIR_DN; sta ZP_P1_NDIR; rts
!a3:cmp #KEY_LT; bne !a4+; lda #DIR_LT; sta ZP_P1_NDIR
!a4:rts

!arr_p2:
    lda ZP_KEY
    cmp #KEY_UP; bne !b1+; lda #DIR_UP; sta ZP_P2_NDIR; rts
!b1:cmp #KEY_RT; bne !b2+; lda #DIR_RT; sta ZP_P2_NDIR; rts
!b2:cmp #KEY_DN; bne !b3+; lda #DIR_DN; sta ZP_P2_NDIR; rts
!b3:cmp #KEY_LT; bne !b4+; lda #DIR_LT; sta ZP_P2_NDIR
!b4:rts

// ============================================================================
// Differential VT100 Cell Drawing
// ============================================================================
goto_arena:
    // Input: A = arena x (0..63), X = arena y (0..19)
    clc; adc #ARENA_X0
    pha
    txa; clc; adc #ARENA_Y0
    tay
    pla; tax
    jmp hw_vt_goto

draw_p1_head:
    jsr goto_arena
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BCYN; jsr hw_vt_fg_bg
    lda #'@'; jsr hw_putc
    jmp hw_vt_reset

draw_p1_trail:
    jsr goto_arena
    lda #ANSI_FG_BCYN; ldx #ANSI_BG_CYN; jsr hw_vt_fg_bg
    lda #' '; jsr hw_putc
    jmp hw_vt_reset

draw_p2_head:
    jsr goto_arena
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BRED; jsr hw_vt_fg_bg
    lda #'O'; jsr hw_putc
    jmp hw_vt_reset

draw_p2_trail:
    jsr goto_arena
    lda #ANSI_FG_BRED; ldx #ANSI_BG_RED; jsr hw_vt_fg_bg
    lda #' '; jsr hw_putc
    jmp hw_vt_reset

draw_crash:
    jsr goto_arena
    lda #ANSI_FG_BYEL; ldx #ANSI_BG_BRED; jsr hw_vt_fg_bg
    lda #'*'; jsr hw_putc
    jmp hw_vt_reset

// ============================================================================
// Static Frame, HUD & LCD
// ============================================================================
draw_arena_frame:
    jsr hw_vt_cls
    // Top & Bottom Arena Borders (Rows 2 and 23, Cols 8..73)
    lda #ANSI_FG_BBLU; jsr hw_vt_sgr
    ldx #8; ldy #2; jsr hw_vt_goto
    jsr print_horiz_bdr
    ldx #8; ldy #23; jsr hw_vt_goto
    jsr print_horiz_bdr

    // Left & Right Arena Borders (Rows 3..22, Cols 8 and 73)
    ldy #3
!daf_v:
    phy
    ldx #8; jsr hw_vt_goto
    lda #'|'; jsr hw_putc
    ply; phy
    ldx #73; jsr hw_vt_goto
    lda #'|'; jsr hw_putc
    ply
    iny
    cpy #23
    bcc !daf_v-

    // Footer controls (Row 25)
    ldx #1; ldy #25; jsr hw_vt_goto
    lda #ANSI_FG_BLK; ldx #ANSI_BG_WHT; jsr hw_vt_fg_bg
    lda ZP_MODE
    bne !daf_2p+
    ldx #<str_ctl1; ldy #>str_ctl1; jsr hw_puts
    jmp hw_vt_reset
!daf_2p:
    ldx #<str_ctl2; ldy #>str_ctl2; jsr hw_puts
    jmp hw_vt_reset

print_horiz_bdr:
    lda #'+'; jsr hw_putc
    ldx #ARENA_W
!phb_l:
    lda #'-'; jsr hw_putc
    dex
    bne !phb_l-
    lda #'+'; jmp hw_putc

draw_hud:
    ldx #1; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx #<str_hdr; ldy #>str_hdr; jsr hw_puts

    ldx #22; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx #<str_p1; ldy #>str_p1; jsr hw_puts
    lda ZP_P1_WINS; jsr hw_put_dec2

    ldx #33; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BRED; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda ZP_MODE
    bne !dh_p2+
    ldx #<str_ai; ldy #>str_ai; jsr hw_puts
    bra !dh_p2v+
!dh_p2:
    ldx #<str_p2; ldy #>str_p2; jsr hw_puts
!dh_p2v:
    lda ZP_P2_WINS; jsr hw_put_dec2

    ldx #44; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx #<str_rnd; ldy #>str_rnd; jsr hw_puts
    lda ZP_ROUND; jsr hw_put_dec2

    ldx #56; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx #<str_spd; ldy #>str_spd; jsr hw_puts
    lda ZP_SPEED; clc; adc #'1'; jsr hw_putc

    ldx #65; ldy #1; jsr hw_vt_goto
    lda ZP_PAUSED
    beq !dh_np+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BYEL; jsr hw_vt_fg_bg
    ldx #<str_pau; ldy #>str_pau; jsr hw_puts
    jmp hw_vt_reset
!dh_np:
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx #<str_clr8; ldy #>str_clr8; jsr hw_puts
    jmp hw_vt_reset

update_lcd:
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd0; ldy #>str_lcd0; jsr hw_lcd_puts
    ldx #0; ldy #1; jsr hw_lcd_goto
    ldx #<str_lcd1; ldy #>str_lcd1; jsr hw_lcd_puts
    lda ZP_P1_WINS; jsr hw_lcd_dec2
    lda ZP_MODE
    bne !ul_2+
    ldx #<str_lcd_ai; ldy #>str_lcd_ai; jsr hw_lcd_puts
    bra !ul_v+
!ul_2:
    ldx #<str_lcd_p2; ldy #>str_lcd_p2; jsr hw_lcd_puts
!ul_v:
    lda ZP_P2_WINS; jsr hw_lcd_dec2
    ldx #<str_lcd_r; ldy #>str_lcd_r; jsr hw_lcd_puts
    lda ZP_ROUND; jsr hw_lcd_dec2
    rts

// ============================================================================
// Tables & Strings
// ============================================================================
dir_dx:      .byte 0, 1, 0, $FF         // Up, Right, Down, Left
dir_dy:      .byte $FF, 0, 1, 0
ai_turn_off: .byte 0, 1, 3              // Straight, Turn Right, Turn Left
speed_delay: .byte 26, 15, 8            // Slow, Normal, Turbo

row_lo: .fill ARENA_H, <(ARENA + i * ARENA_W)
row_hi: .fill ARENA_H, >(ARENA + i * ARENA_W)

str_hdr:    .text "  TRON LIGHTCYCLES                                                [M]Mode [Q]  "; .byte 0
str_p1:     .text "CYAN:"; .byte 0
str_ai:     .text "  AI:"; .byte 0
str_p2:     .text " RED:"; .byte 0
str_rnd:    .text "RND:"; .byte 0
str_spd:    .text "SPD:"; .byte 0
str_pau:    .text " PAUSED "; .byte 0
str_clr8:   .text "        "; .byte 0

str_p1w:    .text "  *** CYAN LIGHTCYCLE WINS THE ROUND! ***  "; .byte 0
str_aiw:    .text "  *** 6502 AI LIGHTCYCLE WINS ROUND! ***   "; .byte 0
str_p2w:    .text "  *** RED LIGHTCYCLE WINS THE ROUND! ***   "; .byte 0
str_draw:   .text "  *** HEAD-ON COLLISION! ROUND DRAW! ***   "; .byte 0
str_next:   .text " [SPACE/ENTER] Next Round  [M] 1P/2P  [1-3] Speed  [Q] "; .byte 0

str_ctl1:   .text " 1P: [ARROWS/WASD] Steer   [1-3] Speed   [M] 2P Mode   [P] Pause  [R]New [Q] "; .byte 0
str_ctl2:   .text " 2P: P1=[WASD]  P2=[ARROWS/IJKL]   [1-3] Speed   [M] 1P AI   [P] Pause  [Q]  "; .byte 0

str_lcd0:   .text "TRON LIGHTCYCLES"; .byte 0
str_lcd1:   .text "P1:"; .byte 0
str_lcd_ai: .text " AI:"; .byte 0
str_lcd_p2: .text " P2:"; .byte 0
str_lcd_r:  .text " R"; .byte 0

// ============================================================================
// BSS Buffers
// ============================================================================
prog_end:
.label sav_zp   = prog_end
.label ARENA    = sav_zp + 48               // 64 * 20 = 1280 bytes ($0500)
.label bss_end  = ARENA + 1280
