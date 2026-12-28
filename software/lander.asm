// ============================================================================
// ASCII LUNAR LANDER (65C02 VT100/ANSI Real-Time Arcade)
// ============================================================================
// Option 11 — 100% ROM-Independent (Zero KERNAL / BASIC / Monitor calls!)
// Uses shared hardware library: software/vt100_hw.asm
//
// Features:
//   - Real-time 8.8 signed fixed-point lunar gravity & thruster physics
//   - Differential VT100 redraws: terrain drawn once per mission; only the
//     3x2 Lunar Module + flickering thruster plume update each frame!
//   - Procedural jagged lunar craters & flat green landing pad that narrows
//     as you advance through missions (Levels 1..99)
//   - Color-coded HUD telemetry: Altitude, Vertical Speed (V/S green=safe,
//     red=too fast), Horizontal Speed (H/S), Fuel gauge, Score & Level
//   - Live HD44780 16x2 LCD flight computer + optional 6581 SID engine SFX
//   - Includes Microsoft BASIC loader stub at $0301 (10 CALL 781)
//
// Controls:
//   UP / W / SPACE : Fire Main Descent Engine (reduces fall speed, 3-tick burn)
//   LEFT / A       : Fire Right RCS (thrust left)
//   RIGHT / D      : Fire Left RCS (thrust right)
//   P              : Pause / Resume
//   R              : Restart Mission from Level 1
//   Q              : Quit cleanly back to BASIC / Monitor
// ============================================================================

.cpu _65c02
.encoding "ascii"
.file [name="bin/lander.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

* = $0301 "ASCII Lunar Lander (BASIC Stub + Machine Code)"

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
.label ZP_X_LO      = $28       // Lander X (8.8 unsigned, 1..71)
.label ZP_X_HI      = $29
.label ZP_Y_LO      = $2A       // Lander Y (8.8 unsigned, 0..18)
.label ZP_Y_HI      = $2B
.label ZP_VX_LO     = $2C       // Signed 8.8 horizontal velocity
.label ZP_VX_HI     = $2D
.label ZP_VY_LO     = $2E       // Signed 8.8 vertical velocity (+ = falling)
.label ZP_VY_HI     = $2F
.label ZP_OLD_X     = $30       // Previously drawn integer X ($FF = none)
.label ZP_OLD_Y     = $31       // Previously drawn integer Y
.label ZP_OLD_FLM   = $32       // Was flame drawn under old sprite?
.label ZP_FUEL      = $33       // 0..150
.label ZP_LEVEL     = $34       // 1..99
.label ZP_SCORE_L   = $35
.label ZP_SCORE_H   = $36
.label ZP_PAD_X     = $37       // Landing pad left X (0..75)
.label ZP_PAD_W     = $38       // Landing pad width (6..10)
.label ZP_PAD_Y     = $39       // Landing pad ground row (14..18)
.label ZP_THRUST    = $3A       // Main burn pulse ticks remaining (0..3)
.label ZP_RCS_L     = $3B       // Left RCS pulse flag
.label ZP_RCS_R     = $3C       // Right RCS pulse flag
.label ZP_STATE     = $3D       // 0=flying, 1=landed, 2=crash_pad, 3=crash_vy, 4=crash_vx
.label ZP_PAUSED    = $3E
.label ZP_QUIT      = $3F
.label ZP_RESTART   = $40
.label ZP_DLY_OUT   = $41
.label ZP_DLY_IN    = $42
.label ZP_TMP0      = $43
.label ZP_TMP1      = $44
.label ZP_ALT       = $45       // Current altitude above ground under center
.label ZP_GRAV      = $46       // Gravity per tick (lo byte)
.label ZP_KEY       = $47

.const VIEW_W       = 76        // Arena Cols 3..78 (0..75)
.const VIEW_H       = 20        // Arena Rows 3..22 (0..19)
.const VIEW_X0      = 3
.const VIEW_Y0      = 3

.const SAFE_VY_LO   = $90       // Safe landing vertical speed <= 0.56 chars/tick ($0090)
.const SAFE_VX_LO   = $68       // Safe landing horizontal speed <= 0.41 chars/tick ($0068)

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

reset_campaign:
    lda #$01
    sta ZP_LEVEL
    stz ZP_SCORE_L
    stz ZP_SCORE_H

start_mission:
    jsr init_mission
    jsr draw_mission_screen
    jsr draw_lander
    jsr draw_hud
    jsr update_lcd

// ============================================================================
// Real-Time Flight Loop
// ============================================================================
flight_loop:
    jsr frame_delay_poll
    lda ZP_QUIT
    beq !fl_1+
    jmp do_quit
!fl_1:
    lda ZP_RESTART
    beq !fl_2+
    jmp reset_campaign
!fl_2:
    lda ZP_PAUSED
    bne flight_loop

    jsr physics_step
    jsr erase_old_lander
    jsr check_touchdown
    lda ZP_STATE
    bne mission_end

    jsr draw_lander
    jsr draw_hud
    jsr update_lcd
    jmp flight_loop

// ============================================================================
// Mission Outcome (Landed or Crashed)
// ============================================================================
mission_end:
    lda ZP_STATE
    cmp #$01
    bne !me_crash+

    // --- Safe Landing! ---
    // Snap lander cleanly onto pad surface (Y = PAD_Y - 2)
    lda ZP_PAD_Y
    sec
    sbc #$02
    sta ZP_Y_HI
    stz ZP_THRUST
    jsr draw_lander

    // Score += 100 * level + 2 * remaining fuel
    ldx ZP_LEVEL
!me_sc:
    lda ZP_SCORE_L; clc; adc #100; sta ZP_SCORE_L
    bcc !me_s1+; inc ZP_SCORE_H
!me_s1:
    dex
    bne !me_sc-

    lda ZP_FUEL
    asl                         // * 2 (fuel <= 125 so fits or carry)
    bcc !me_f1+
    inc ZP_SCORE_H
!me_f1:
    clc; adc ZP_SCORE_L; sta ZP_SCORE_L
    bcc !me_f2+; inc ZP_SCORE_H
!me_f2:

    jsr draw_hud
    jsr update_lcd
    jsr hw_sfx_good

    ldx #18; ldy #9; jsr hw_vt_goto
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BGRN; jsr hw_vt_fg_bg
    ldx #<str_landed; ldy #>str_landed; jsr hw_puts
    jsr hw_vt_reset

    ldx #19; ldy #11; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
    ldx #<str_nextm; ldy #>str_nextm; jsr hw_puts
    jsr hw_vt_reset
    bra !me_wait+

!me_crash:
    // --- Crash Explosion! ---
    jsr draw_explosion
    jsr draw_hud
    jsr update_lcd
    jsr hw_sfx_bad

    ldx #18; ldy #9; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BRED; jsr hw_vt_fg_bg
    lda ZP_STATE
    cmp #$02; beq !mc_pad+
    cmp #$03; beq !mc_vy+
    ldx #<str_cr_vx; ldy #>str_cr_vx; bra !mc_pr+
!mc_pad:
    ldx #<str_cr_pad; ldy #>str_cr_pad; bra !mc_pr+
!mc_vy:
    ldx #<str_cr_vy; ldy #>str_cr_vy
!mc_pr:
    jsr hw_puts
    jsr hw_vt_reset

    ldx #19; ldy #11; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
    ldx #<str_retry; ldy #>str_retry; jsr hw_puts
    jsr hw_vt_reset

!me_wait:
    jsr hw_wait_key
    cmp #'Q'; bne !mw1+; jmp do_quit
!mw1:
    cmp #'R'; bne !mw2+; jsr hw_sfx_click; jmp reset_campaign
!mw2:
    cmp #' '; beq !mw_go+
    cmp #$0D; beq !mw_go+
    bra !me_wait-

!mw_go:
    jsr hw_sfx_click
    lda ZP_STATE
    cmp #$01
    bne !mw_same+
    inc ZP_LEVEL
!mw_same:
    jmp start_mission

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
// Initialize Mission: Generate Procedural Lunar Terrain & Spawn Lander
// ============================================================================
init_mission:
    stz ZP_STATE
    stz ZP_PAUSED
    stz ZP_QUIT
    stz ZP_RESTART
    stz ZP_THRUST
    stz ZP_RCS_L
    stz ZP_RCS_R
    lda #$FF
    sta ZP_OLD_X

    // Pad width narrows from 10 down to 6 across levels
    lda #11
    sec
    sbc ZP_LEVEL
    cmp #6
    bcs !im_pw+
    lda #6
!im_pw:
    sta ZP_PAD_W

    // Pad X in 12..56
!im_px:
    jsr hw_rand
    and #$3F
    cmp #44
    bcs !im_px-
    clc
    adc #12
    sta ZP_PAD_X

    // Pad Y in 15..18
    jsr hw_rand
    and #$03
    clc
    adc #15
    sta ZP_PAD_Y

    // Generate smooth jagged terrain across 0..75
    lda #14
    sta ZP_TMP0                 // Current height
    ldx #$00
!im_ter:
    // Random height step in {-1, 0, +1}
    jsr hw_rand
    and #$03
    beq !it_up+
    cmp #$01
    beq !it_dn+
    bra !it_cl+
!it_up:
    lda ZP_TMP0
    cmp #11
    bcc !it_cl+
    dec ZP_TMP0
    bra !it_cl+
!it_dn:
    lda ZP_TMP0
    cmp #18
    bcs !it_cl+
    inc ZP_TMP0
!it_cl:
    lda ZP_TMP0
    sta TERRAIN,x
    inx
    cpx #VIEW_W
    bcc !im_ter-

    // Flatten the Landing Pad [PAD_X .. PAD_X + PAD_W - 1] to PAD_Y
    ldx ZP_PAD_X
    ldy ZP_PAD_W
    lda ZP_PAD_Y
!im_fp:
    sta TERRAIN,x
    inx
    dey
    bne !im_fp-

    // Spawn Lander near top (Y = 1.0), X offset away from pad with slight drift
    lda #$00; sta ZP_X_LO; sta ZP_Y_LO
    lda #$01; sta ZP_Y_HI
    lda ZP_PAD_X
    cmp #36
    bcc !im_sp_r+
    // Pad is on right -> spawn on left with rightward orbital drift
    lda #12; sta ZP_X_HI
    lda #$22; sta ZP_VX_LO
    lda #$00; sta ZP_VX_HI
    bra !im_vy+
!im_sp_r:
    // Pad is on left -> spawn on right with leftward orbital drift
    lda #58; sta ZP_X_HI
    lda #$DE; sta ZP_VX_LO      // -$0022
    lda #$FF; sta ZP_VX_HI
!im_vy:
    stz ZP_VY_LO
    stz ZP_VY_HI

    // Fuel starts at 120 (slightly less on higher levels, min 75)
    lda ZP_LEVEL; dec; asl; asl; asl    // (level-1)*8
    sta ZP_TMP0
    lda #120
    sec
    sbc ZP_TMP0
    cmp #75
    bcs !im_fl+
    lda #75
!im_fl:
    sta ZP_FUEL

    // Lunar gravity scales subtly: $0C + min(level, 6) * 2
    lda ZP_LEVEL
    cmp #7; bcc !im_g+; lda #6
!im_g:
    asl
    clc
    adc #$0C
    sta ZP_GRAV

    // Initialize starting altitude above terrain beneath ship center
    ldx ZP_X_HI
    lda TERRAIN+1,x
    sec
    sbc #$03                    // Y_HI=1, ship bottom = Y_HI+2 = 3
    bcs !im_a+
    lda #$00
!im_a:
    sta ZP_ALT
    rts

// ============================================================================
// Physics Step (8.8 Signed Fixed Point)
// ============================================================================
physics_step:
    // 1. Apply Lunar Gravity: VY += ZP_GRAV
    lda ZP_VY_LO
    clc
    adc ZP_GRAV
    sta ZP_VY_LO
    bcc !ps_t+
    inc ZP_VY_HI

!ps_t:
    // 2. Apply Main Descent Engine if ZP_THRUST > 0 and ZP_FUEL > 0
    lda ZP_THRUST
    beq !ps_rcs+
    dec ZP_THRUST
    lda ZP_FUEL
    beq !ps_nofuel+
    dec ZP_FUEL
    // VY -= $002A (strong upward thrust)
    lda ZP_VY_LO
    sec
    sbc #$2A
    sta ZP_VY_LO
    bcs !ps_rcs+
    dec ZP_VY_HI
    bra !ps_rcs+
!ps_nofuel:
    stz ZP_THRUST

!ps_rcs:
    // 3. Apply Lateral RCS Impulses
    lda ZP_RCS_L
    beq !ps_rcsr+
    stz ZP_RCS_L
    lda ZP_FUEL
    beq !ps_rcsr+
    dec ZP_FUEL
    lda ZP_VX_LO
    sec
    sbc #$1C
    sta ZP_VX_LO
    bcs !ps_rcsr+
    dec ZP_VX_HI

!ps_rcsr:
    lda ZP_RCS_R
    beq !ps_clamp+
    stz ZP_RCS_R
    lda ZP_FUEL
    beq !ps_clamp+
    dec ZP_FUEL
    lda ZP_VX_LO
    clc
    adc #$1C
    sta ZP_VX_LO
    bcc !ps_clamp+
    inc ZP_VX_HI

!ps_clamp:
    // Clamp VY to [-$0100 .. +$01A0]
    lda ZP_VY_HI
    bmi !pc_vyn+
    cmp #$01
    bcc !pc_vx+
    bne !pc_vymax+
    lda ZP_VY_LO
    cmp #$A0
    bcc !pc_vx+
!pc_vymax:
    lda #$01; sta ZP_VY_HI
    lda #$A0; sta ZP_VY_LO
    bra !pc_vx+
!pc_vyn:
    cmp #$FF
    bcs !pc_vx+
    lda #$FF; sta ZP_VY_HI
    lda #$00; sta ZP_VY_LO

!pc_vx:
    // Integrate X += VX (signed 16-bit)
    lda ZP_X_LO
    clc
    adc ZP_VX_LO
    sta ZP_X_LO
    lda ZP_X_HI
    adc ZP_VX_HI
    sta ZP_X_HI
    // Keep X inside [1 .. VIEW_W - 4] (1..72)
    bpl !px_hi+
    lda #$01; sta ZP_X_HI; stz ZP_X_LO
    stz ZP_VX_LO; stz ZP_VX_HI
    bra !py_int+
!px_hi:
    cmp #$01
    bcs !px_max+
    lda #$01; sta ZP_X_HI; stz ZP_X_LO
    stz ZP_VX_LO; stz ZP_VX_HI
    bra !py_int+
!px_max:
    cmp #(VIEW_W - 3)
    bcc !py_int+
    lda #(VIEW_W - 4); sta ZP_X_HI; stz ZP_X_LO
    stz ZP_VX_LO; stz ZP_VX_HI

!py_int:
    // Integrate Y += VY (signed 16-bit)
    lda ZP_Y_LO
    clc
    adc ZP_VY_LO
    sta ZP_Y_LO
    lda ZP_Y_HI
    adc ZP_VY_HI
    sta ZP_Y_HI
    // Clamp top of sky (Y >= 0)
    bpl !py_alt+
    stz ZP_Y_HI; stz ZP_Y_LO
    stz ZP_VY_LO; stz ZP_VY_HI

!py_alt:
    // Compute altitude above terrain directly below lander center (X+1)
    ldx ZP_X_HI
    inx
    lda TERRAIN,x
    sec
    sbc ZP_Y_HI
    sbc #$02
    bpl !pa_ok+
    lda #$00
!pa_ok:
    sta ZP_ALT
    rts

// ============================================================================
// Touchdown / Collision Detection
// ============================================================================
check_touchdown:
    // Minimum terrain height across lander footprint [X, X+1, X+2]
    ldx ZP_X_HI
    lda TERRAIN,x
    cmp TERRAIN+1,x
    bcc !ct_1+
    lda TERRAIN+1,x
!ct_1:
    cmp TERRAIN+2,x
    bcc !ct_2+
    lda TERRAIN+2,x
!ct_2:
    sta ZP_TMP0                 // Highest ground peak under lander
    // Lander bottom occupies row Y_HI + 1; touchdown when Y_HI + 2 >= ground
    lda ZP_Y_HI
    clc
    adc #$02
    cmp ZP_TMP0
    bcc !ct_air+

    // Touched ground! Check if fully within landing pad [PAD_X .. PAD_X+PAD_W-1]
    lda ZP_X_HI
    cmp ZP_PAD_X
    bcc !ct_bad_pad+
    clc
    adc #$02                    // Right foot X+2
    sta ZP_TMP1
    lda ZP_PAD_X
    clc
    adc ZP_PAD_W
    cmp ZP_TMP1
    beq !ct_bad_pad+            // Need X+2 < PAD_X + PAD_W
    bcc !ct_bad_pad+

    // On pad! Check vertical speed VY <= $0090 (or negative/hovering)
    lda ZP_VY_HI
    bmi !ct_chk_vx+             // Going slightly up is fine
    bne !ct_bad_vy+             // VY >= 1.0 -> way too fast!
    lda ZP_VY_LO
    cmp #(SAFE_VY_LO + 1)
    bcs !ct_bad_vy+

!ct_chk_vx:
    // Check |VX| <= SAFE_VX_LO
    lda ZP_VX_HI
    bmi !ct_vxn+
    bne !ct_bad_vx+
    lda ZP_VX_LO
    cmp #(SAFE_VX_LO + 1)
    bcs !ct_bad_vx+
    bra !ct_safe+
!ct_vxn:
    cmp #$FF
    bne !ct_bad_vx+
    lda #$00
    sec
    sbc ZP_VX_LO
    cmp #(SAFE_VX_LO + 1)
    bcs !ct_bad_vx+

!ct_safe:
    lda #$01; sta ZP_STATE; rts
!ct_bad_pad:
    lda #$02; sta ZP_STATE; rts
!ct_bad_vy:
    lda #$03; sta ZP_STATE; rts
!ct_bad_vx:
    lda #$04; sta ZP_STATE; rts
!ct_air:
    rts

// ============================================================================
// Frame Delay & Continuous Real-Time Input Polling
// ============================================================================
frame_delay_poll:
    lda #18
    sta ZP_DLY_OUT
!fd_o:
    lda #30
    sta ZP_DLY_IN
!fd_i:
    jsr hw_rand
    jsr hw_poll_key
    bcc !fd_nk+
    jsr handle_key
    lda ZP_QUIT
    ora ZP_RESTART
    bne !fd_dn+
!fd_nk:
    dec ZP_DLY_IN
    bne !fd_i-
    dec ZP_DLY_OUT
    bne !fd_o-
!fd_dn:
    rts

handle_key:
    sta ZP_KEY
    cmp #'Q'; bne !hk1+; lda #$01; sta ZP_QUIT; rts
!hk1:
    cmp #'R'; bne !hk2+; lda #$01; sta ZP_RESTART; rts
!hk2:
    cmp #'P'; bne !hk3+
    lda ZP_PAUSED; eor #$01; sta ZP_PAUSED
    jsr draw_hud
    jmp hw_sfx_click
!hk3:
    cmp #KEY_UP; beq !hk_up+
    cmp #'W';    beq !hk_up+
    cmp #' ';    beq !hk_up+
    cmp #KEY_LT; beq !hk_lt+
    cmp #'A';    beq !hk_lt+
    cmp #KEY_RT; beq !hk_rt+
    cmp #'D';    beq !hk_rt+
    rts
!hk_up:
    lda #$03; sta ZP_THRUST
    lda #$09; ldx #$41; jmp hw_sfx_tone
!hk_lt:
    lda #$01; sta ZP_RCS_L
    jmp hw_sfx_click
!hk_rt:
    lda #$01; sta ZP_RCS_R
    jmp hw_sfx_click

// ============================================================================
// Differential VT100 Lander Drawing & Terrain Renderer
// ============================================================================
draw_mission_screen:
    jsr hw_vt_cls

    // Top & Bottom Frame Borders (Rows 2 and 23, Cols 2..79)
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    ldx #2; ldy #2; jsr hw_vt_goto; jsr draw_bdr_line
    ldx #2; ldy #23; jsr hw_vt_goto; jsr draw_bdr_line
    ldy #3
!dms_s:
    phy
    ldx #2;  jsr hw_vt_goto; lda #'|'; jsr hw_putc
    ply; phy
    ldx #79; jsr hw_vt_goto; lda #'|'; jsr hw_putc
    ply
    iny; cpy #23; bcc !dms_s-

    // Subtle background starfield (14 deterministic stars above terrain)
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    ldx #13
!dms_st:
    phx
    lda star_x,x; tay
    lda star_y,x
    cmp TERRAIN,y               // Only draw star if above ground!
    bcs !dms_sn+
    clc; adc #VIEW_Y0; tay
    lda star_x,x; clc; adc #VIEW_X0; tax
    jsr hw_vt_goto
    lda #'.'; jsr hw_putc
!dms_sn:
    plx
    dex
    bpl !dms_st-

    // Render Lunar Terrain + Bright Green Flat Landing Pad
    stz ZP_TMP0                 // x = 0..75
!dms_tx:
    ldx ZP_TMP0
    lda TERRAIN,x
    sta ZP_TMP1                 // y = ground top .. 19
!dms_ty:
    // Cursor at (VIEW_X0 + x, VIEW_Y0 + y)
    lda ZP_TMP0; clc; adc #VIEW_X0; tax
    lda ZP_TMP1; clc; adc #VIEW_Y0; tay
    jsr hw_vt_goto

    // Is this the top surface of the Landing Pad?
    ldx ZP_TMP0
    lda ZP_TMP1
    cmp TERRAIN,x
    bne !dms_rock+
    lda ZP_TMP0
    cmp ZP_PAD_X
    bcc !dms_surf+
    sec; sbc ZP_PAD_X
    cmp ZP_PAD_W
    bcs !dms_surf+
    // Bright Green Landing Pad!
    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    lda #'='; jsr hw_putc
    bra !dms_yn+
!dms_surf:
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    lda #'^'; jsr hw_putc
    bra !dms_yn+
!dms_rock:
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    lda #'#'; jsr hw_putc
!dms_yn:
    inc ZP_TMP1
    lda ZP_TMP1
    cmp #VIEW_H
    bcc !dms_ty-

    inc ZP_TMP0
    lda ZP_TMP0
    cmp #VIEW_W
    bcc !dms_tx-

    // Footer Controls (Row 25)
    ldx #1; ldy #25; jsr hw_vt_goto
    lda #ANSI_FG_BLK; ldx #ANSI_BG_WHT; jsr hw_vt_fg_bg
    ldx #<str_ctl; ldy #>str_ctl; jsr hw_puts
    jmp hw_vt_reset

draw_bdr_line:
    lda #'+'; jsr hw_putc
    ldx #VIEW_W
!dbl: lda #'-'; jsr hw_putc; dex; bne !dbl-
    lda #'+'; jmp hw_putc

erase_old_lander:
    lda ZP_OLD_X
    bmi !eol_dn+
    // Erase row 0 (3 spaces)
    clc; adc #VIEW_X0; tax
    lda ZP_OLD_Y; clc; adc #VIEW_Y0; tay
    jsr hw_vt_goto
    ldx #<str_3sp; ldy #>str_3sp; jsr hw_puts
    // Erase row 1 (3 spaces)
    lda ZP_OLD_X; clc; adc #VIEW_X0; tax
    lda ZP_OLD_Y; clc; adc #(VIEW_Y0 + 1); tay
    jsr hw_vt_goto
    ldx #<str_3sp; ldy #>str_3sp; jsr hw_puts
    // Erase flame below if previously drawn AND still above terrain!
    lda ZP_OLD_FLM
    beq !eol_dn+
    ldx ZP_OLD_X; inx
    lda ZP_OLD_Y; clc; adc #$02
    cmp TERRAIN,x
    bcs !eol_dn+
    clc; adc #VIEW_Y0; tay
    lda ZP_OLD_X; clc; adc #(VIEW_X0 + 1); tax
    jsr hw_vt_goto
    lda #' '; jsr hw_putc
!eol_dn:
    rts

draw_lander:
    lda ZP_X_HI; sta ZP_OLD_X
    lda ZP_Y_HI; sta ZP_OLD_Y
    stz ZP_OLD_FLM

    // Top cabin "/A\" in Bright Cyan
    lda ZP_X_HI; clc; adc #VIEW_X0; tax
    lda ZP_Y_HI; clc; adc #VIEW_Y0; tay
    jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_lm1; ldy #>str_lm1; jsr hw_puts

    // Landing gear "/_\" in Bright White
    lda ZP_X_HI; clc; adc #VIEW_X0; tax
    lda ZP_Y_HI; clc; adc #(VIEW_Y0 + 1); tay
    jsr hw_vt_goto
    lda #ANSI_FG_BWHT; jsr hw_vt_sgr
    ldx #<str_lm2; ldy #>str_lm2; jsr hw_puts

    // Thruster flame 'V' directly below if firing and above terrain!
    lda ZP_THRUST
    beq !dl_dn+
    ldx ZP_X_HI; inx
    lda ZP_Y_HI; clc; adc #$02
    cmp TERRAIN,x
    bcs !dl_dn+
    lda #$01; sta ZP_OLD_FLM
    lda ZP_Y_HI; clc; adc #(VIEW_Y0 + 2); tay
    lda ZP_X_HI; clc; adc #(VIEW_X0 + 1); tax
    jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    lda #'V'; jsr hw_putc
!dl_dn:
    jmp hw_vt_reset

draw_explosion:
    lda ZP_X_HI; clc; adc #VIEW_X0; tax
    lda ZP_Y_HI; clc; adc #VIEW_Y0; tay
    jsr hw_vt_goto
    lda #ANSI_FG_BYEL; ldx #ANSI_BG_BRED; jsr hw_vt_fg_bg
    ldx #<str_exp1; ldy #>str_exp1; jsr hw_puts
    lda ZP_X_HI; clc; adc #VIEW_X0; tax
    lda ZP_Y_HI; clc; adc #(VIEW_Y0 + 1); tay
    jsr hw_vt_goto
    ldx #<str_exp2; ldy #>str_exp2; jsr hw_puts
    jmp hw_vt_reset

// ============================================================================
// Top Telemetry HUD (Row 1) & 16x2 LCD
// ============================================================================
draw_hud:
    ldx #1; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx #<str_hud; ldy #>str_hud; jsr hw_puts

    // Level (Col 17)
    ldx #17; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda ZP_LEVEL; jsr hw_put_dec2

    // Altitude (Col 25)
    ldx #25; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda ZP_ALT; jsr hw_put_dec2

    // Vertical Speed V/S (Col 33): GREEN if safe, RED if too fast!
    ldx #33; ldy #1; jsr hw_vt_goto
    lda ZP_VY_HI
    bmi !dh_vyg+
    bne !dh_vyr+
    lda ZP_VY_LO; cmp #(SAFE_VY_LO + 1); bcc !dh_vyg+
!dh_vyr:
    lda #ANSI_FG_BRED; bra !dh_vyc+
!dh_vyg:
    lda #ANSI_FG_BGRN
!dh_vyc:
    ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda ZP_VY_LO; ldx ZP_VY_HI
    jsr print_signed_vel

    // Horizontal Speed H/S (Col 43): GREEN if safe, RED if too fast!
    ldx #43; ldy #1; jsr hw_vt_goto
    lda ZP_VX_HI
    bmi !dh_vxn+
    bne !dh_vxr+
    lda ZP_VX_LO; cmp #(SAFE_VX_LO + 1); bcc !dh_vxg+
    bra !dh_vxr+
!dh_vxn:
    cmp #$FF; bne !dh_vxr+
    lda #$00; sec; sbc ZP_VX_LO
    cmp #(SAFE_VX_LO + 1); bcc !dh_vxg+
!dh_vxr:
    lda #ANSI_FG_BRED; bra !dh_vxc+
!dh_vxg:
    lda #ANSI_FG_BGRN
!dh_vxc:
    ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda ZP_VX_LO; ldx ZP_VX_HI
    jsr print_signed_vel

    // Fuel (Col 54): RED if <= 20 else YELLOW
    ldx #54; ldy #1; jsr hw_vt_goto
    lda ZP_FUEL; cmp #21; bcs !dh_fg+
    lda #ANSI_FG_BRED; bra !dh_fc+
!dh_fg:
    lda #ANSI_FG_BYEL
!dh_fc:
    ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda ZP_FUEL; sta HW_DEC_L; stz HW_DEC_H
    jsr hw_put_u16_5

    // Score (Col 67)
    ldx #67; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda ZP_SCORE_L; sta HW_DEC_L
    lda ZP_SCORE_H; sta HW_DEC_H
    jsr hw_put_u16_5
    jmp hw_vt_reset

// Print signed 8.8 velocity (A=lo, X=hi) scaled by >> 3 as "+00" / "-00"
print_signed_vel:
    sta ZP_TMP0
    stx ZP_TMP1
    txa
    bpl !psv_p+
    lda #'-'; jsr hw_putc
    // Negate 16-bit (ZP_TMP1:ZP_TMP0)
    lda #$00; sec; sbc ZP_TMP0; sta ZP_TMP0
    lda #$00; sbc ZP_TMP1; sta ZP_TMP1
    bra !psv_sc+
!psv_p:
    lda #'+'; jsr hw_putc
!psv_sc:
    // Divide magnitude by 8 (>> 3) -> 0..99
    lsr ZP_TMP1; ror ZP_TMP0
    lsr ZP_TMP1; ror ZP_TMP0
    lsr ZP_TMP1; ror ZP_TMP0
    lda ZP_TMP0
    cmp #100; bcc !psv_ok+; lda #99
!psv_ok:
    jmp hw_put_dec2

update_lcd:
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd0; ldy #>str_lcd0; jsr hw_lcd_puts
    lda ZP_LEVEL; jsr hw_lcd_dec2
    ldx #<str_lcd_f; ldy #>str_lcd_f; jsr hw_lcd_puts
    lda ZP_FUEL
    cmp #100; bcc !ul_f+; lda #99
!ul_f:
    jsr hw_lcd_dec2

    ldx #0; ldy #1; jsr hw_lcd_goto
    ldx #<str_lcd1; ldy #>str_lcd1; jsr hw_lcd_puts
    lda ZP_ALT; jsr hw_lcd_dec2
    ldx #<str_lcd_v; ldy #>str_lcd_v; jsr hw_lcd_puts
    lda ZP_VY_LO; sta ZP_TMP0
    lda ZP_VY_HI; sta ZP_TMP1
    bpl !ul_vp+
    lda #'-'; jsr hw_lcd_putc
    lda #$00; sec; sbc ZP_TMP0; sta ZP_TMP0
    lda #$00; sbc ZP_TMP1; sta ZP_TMP1
    bra !ul_vs+
!ul_vp:
    lda #'+'; jsr hw_lcd_putc
!ul_vs:
    lsr ZP_TMP1; ror ZP_TMP0
    lsr ZP_TMP1; ror ZP_TMP0
    lsr ZP_TMP1; ror ZP_TMP0
    lda ZP_TMP0
    cmp #100; bcc !ul_vo+; lda #99
!ul_vo:
    jmp hw_lcd_dec2

// ============================================================================
// Tables & Strings
// ============================================================================
star_x: .byte 4, 11, 17, 23, 29, 34, 41, 47, 52, 58, 63, 68, 72, 19
star_y: .byte 2,  5,  1,  7,  3,  6,  2,  4,  8,  1,  5,  3,  7,  9

str_hud:    .text "  LUNAR LANDER L   ALT:   V/S:     H/S:     FUEL:      SCORE:                  "; .byte 0
str_lm1:    .byte '/', 'A', $5C, 0
str_lm2:    .byte '/', '_', $5C, 0
str_3sp:    .text "   "; .byte 0
str_exp1:   .text "*#*"; .byte 0
str_exp2:   .text "#*#"; .byte 0

str_landed: .text "   *** THE EAGLE HAS LANDED! SAFE TOUCHDOWN! ***   "; .byte 0
str_cr_pad: .text "   *** CRASHED ON LUNAR ROCKS! MISSED PAD! ***     "; .byte 0
str_cr_vy:  .text "   *** HARD IMPACT! VERTICAL SPEED TOO FAST! ***   "; .byte 0
str_cr_vx:  .text "   *** LANDING GEAR SNAPPED! DRIFT TOO FAST! ***   "; .byte 0
str_nextm:  .text "  [SPACE/ENTER] Next Mission   [R] Restart   [Q] Quit  "; .byte 0
str_retry:  .text "  [SPACE/ENTER] Retry Level    [R] Restart   [Q] Quit  "; .byte 0

str_ctl:    .text " [UP/W/SPACE] Main Engine   [LEFT/A][RIGHT/D] RCS   [P] Pause  [R]New  [Q]Quit "; .byte 0

str_lcd0:   .text "LANDER L"; .byte 0
str_lcd_f:  .text " FL:"; .byte 0
str_lcd1:   .text "ALT:"; .byte 0
str_lcd_v:  .text " VS:"; .byte 0

// ============================================================================
// BSS Buffers
// ============================================================================
prog_end:
.label sav_zp   = prog_end
.label TERRAIN  = sav_zp + 48               // 76 bytes (ground row 0..19)
.label bss_end  = TERRAIN + VIEW_W
