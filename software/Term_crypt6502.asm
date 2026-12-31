// ============================================================================
// CRYPT OF 6502 — Standalone VT100 / ANSI Roguelike Dungeon Crawler
// ============================================================================
// Hardware:   100% direct register I/O via vt100_hw.asm (ZERO ROM calls!)
// Origin:     $0301 (BASIC stub "10 CALL 781" -> machine code at $030D)
//
// Features:
//   - Procedural 40x18 multi-room dungeons with corridors, stairs (>), gold ($),
//     healing potions (!), weapon/shield shrines (+), and 5 scaling monster types
//   - Fog-of-war torch radius (explored dim grey, visible bright!)
//   - Bump-to-attack RPG combat, XP & Level-Up progression, potion belt (H)
//   - Live combat log, side HUD panel, HD44780 16x2 LCD & optional 6581 SID SFX
//
// Controls:
//   ARROWS / WASD = Move / Attack   SPACE / > = Descend Stairs / Wait
//   H = Drink Healing Potion        R = New Game       Q / ESC = Quit
// ============================================================================

.cpu _65c02
.encoding "ascii"

.file [name="bin/crypt6502.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

* = $0301 "Crypt of 6502 VT100 (BASIC Stub + Machine Code)"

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
// Map & Entity Constants
// ----------------------------------------------------------------------------
.const MAP_W       = 40
.const MAP_H       = 18
.const MAP_CELLS   = 720        // 40 x 18
.const MAX_MONS    = 8
.const MAX_ROOMS   = 6

// Map Tile IDs
.const MT_WALL     = 0
.const MT_FLOOR    = 1
.const MT_STAIRS   = 2
.const MT_GOLD     = 3
.const MT_POTION   = 4
.const MT_SHRINE   = 5

// Fog states in VIS[720]
.const VIS_UNSEEN  = 0
.const VIS_SEEN    = 1
.const VIS_LIT     = 2

// ----------------------------------------------------------------------------
// Game Zero-Page Variables ($28-$4F)
// ----------------------------------------------------------------------------
.label ZP_PX       = $28
.label ZP_PY       = $29
.label ZP_HP       = $2A
.label ZP_MAXHP    = $2B
.label ZP_ATK      = $2C
.label ZP_DEF      = $2D
.label ZP_LVL      = $2E
.label ZP_XP       = $2F
.label ZP_FLOOR    = $30
.label ZP_POTS     = $31
.label ZP_GOLD_L   = $32
.label ZP_GOLD_H   = $33
.label ZP_DEAD     = $34
.label ZP_MPTR_L   = $35        // Map/Vis 16-bit pointer
.label ZP_MPTR_H   = $36
.label ZP_VPTR_L   = $37
.label ZP_VPTR_H   = $38
.label ZP_CX       = $39
.label ZP_CY       = $3A
.label ZP_NX       = $3B
.label ZP_NY       = $3C
.label ZP_T0       = $3D
.label ZP_T1       = $3E
.label ZP_T2       = $3F
.label ZP_T3       = $40
.label ZP_T4       = $41
.label ZP_RCNT     = $42        // Rooms carved
.label ZP_PRX      = $43        // Previous room center X
.label ZP_PRY      = $44        // Previous room center Y
.label ZP_RCX      = $45        // Current room center X
.label ZP_RCY      = $46        // Current room center Y
.label ZP_MIDX     = $47        // Active monster index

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

new_game:
    lda #20; sta ZP_HP; sta ZP_MAXHP
    lda #4;  sta ZP_ATK
    lda #1;  sta ZP_DEF; sta ZP_LVL; sta ZP_FLOOR
    stz ZP_XP
    lda #2;  sta ZP_POTS
    stz ZP_GOLD_L; stz ZP_GOLD_H
    stz ZP_DEAD

    jsr generate_floor
    jsr draw_static_frame
    jsr update_visibility
    jsr render_map_full
    jsr update_stats
    ldx #<str_msg_welcome; ldy #>str_msg_welcome; jsr set_log
    jsr update_lcd

// ============================================================================
// Main Turn-Based Roguelike Loop
// ============================================================================
game_loop:
    jsr hw_wait_key
    cmp #'Q'; beq !gl_q+
    cmp #$1B; beq !gl_q+
    cmp #'R'; beq !gl_rst+

    ldx ZP_DEAD
    bne game_loop

    cmp #KEY_UP; beq !mv_u+
    cmp #'W';    beq !mv_u+
    cmp #KEY_DN; beq !mv_d+
    cmp #'S';    beq !mv_d+
    cmp #KEY_LT; beq !mv_l+
    cmp #'A';    beq !mv_l+
    cmp #KEY_RT; beq !mv_r+
    cmp #'D';    beq !mv_r+
    cmp #'H';    beq !do_heal+
    cmp #' ';    beq !do_act+
    cmp #'.';    beq !do_act+
    cmp #'>';    beq !do_act+
    bra game_loop

!gl_q:
    jmp do_quit
!gl_rst:
    jsr hw_sfx_click
    jmp new_game

!mv_u: lda ZP_PX; sta ZP_NX; lda ZP_PY; dec; sta ZP_NY; bra !try_step+
!mv_d: lda ZP_PX; sta ZP_NX; lda ZP_PY; inc; sta ZP_NY; bra !try_step+
!mv_l: lda ZP_PX; dec; sta ZP_NX; lda ZP_PY; sta ZP_NY; bra !try_step+
!mv_r: lda ZP_PX; inc; sta ZP_NX; lda ZP_PY; sta ZP_NY
!try_step:
    jsr player_step
    bcc game_loop               // Blocked by wall -> free action
    jsr end_turn
    jmp game_loop

!do_heal:
    jsr drink_potion
    jmp game_loop

!do_act:
    // If standing on stairs, descend to next deeper floor!
    lda ZP_PX; ldx ZP_PY; jsr map_get
    cmp #MT_STAIRS
    bne !da_wait+
    inc ZP_FLOOR
    jsr hw_sfx_good
    jsr generate_floor
    jsr update_visibility
    jsr render_map_full
    jsr update_stats
    ldx #<str_msg_desc; ldy #>str_msg_desc; jsr set_log
    jsr update_lcd
    jmp game_loop
!da_wait:
    ldx #<str_msg_wait; ldy #>str_msg_wait; jsr set_log
    jsr end_turn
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
// Player Movement, Pickups, Combat & Monster AI
// ============================================================================
// Returns C=1 if turn consumed, C=0 if bumped wall
player_step:
    lda ZP_NX; cmp #MAP_W; bcs !ps_no+
    lda ZP_NY; cmp #MAP_H; bcs !ps_no+
    ldx ZP_NY; jsr map_get
    cmp #MT_WALL
    beq !ps_no+

    // Check if a monster occupies (ZP_NX, ZP_NY)
    lda ZP_NX; ldx ZP_NY; jsr find_monster_at
    bcc !ps_walk+
    // Attack monster X!
    stx ZP_MIDX
    jsr attack_monster
    sec
    rts

!ps_no:
    clc
    rts

!ps_walk:
    lda ZP_NX; sta ZP_PX
    lda ZP_NY; sta ZP_PY
    // Check floor item pickup
    lda ZP_PX; ldx ZP_PY; jsr map_get
    cmp #MT_GOLD;   beq !pk_gold+
    cmp #MT_POTION; beq !pk_pot+
    cmp #MT_SHRINE; beq !pk_shr+
    cmp #MT_STAIRS; beq !pk_str+
    sec
    rts

!pk_gold:
    lda #MT_FLOOR; jsr set_cur_tile
    jsr hw_rand; and #$0F; clc; adc #8
    clc; adc ZP_GOLD_L; sta ZP_GOLD_L
    bcc !pg1+; inc ZP_GOLD_H
!pg1:
    jsr hw_sfx_good
    ldx #<str_msg_gold; ldy #>str_msg_gold; jsr set_log
    sec; rts

!pk_pot:
    lda #MT_FLOOR; jsr set_cur_tile
    lda ZP_POTS; cmp #9; bcs !pp1+; inc ZP_POTS
!pp1:
    jsr hw_sfx_good
    ldx #<str_msg_pot; ldy #>str_msg_pot; jsr set_log
    sec; rts

!pk_shr:
    lda #MT_FLOOR; jsr set_cur_tile
    inc ZP_ATK
    inc ZP_DEF
    jsr hw_sfx_good
    ldx #<str_msg_shr; ldy #>str_msg_shr; jsr set_log
    sec; rts

!pk_str:
    ldx #<str_msg_str; ldy #>str_msg_str; jsr set_log
    sec; rts

set_cur_tile:
    pha
    lda ZP_PX; ldx ZP_PY; jsr calc_map_ptr
    pla
    ldy #$00; sta (ZP_MPTR_L),y
    rts

drink_potion:
    lda ZP_POTS
    bne !dp_ok+
    jsr hw_sfx_bad
    ldx #<str_msg_nopot; ldy #>str_msg_nopot; jmp set_log
!dp_ok:
    dec ZP_POTS
    lda ZP_HP; clc; adc #12
    cmp ZP_MAXHP; bcc !dp_st+; lda ZP_MAXHP
!dp_st:
    sta ZP_HP
    jsr hw_sfx_good
    ldx #<str_msg_heal; ldy #>str_msg_heal; jsr set_log
    jmp end_turn

attack_monster:
    jsr hw_rand; and #$03
    clc; adc ZP_ATK
    sta ZP_T0                   // Damage dealt
    ldx ZP_MIDX
    lda MON_HP,x
    sec; sbc ZP_T0
    beq !am_kill+
    bcc !am_kill+
    sta MON_HP,x
    jsr hw_sfx_click
    ldx #<str_msg_hit; ldy #>str_msg_hit; jmp set_log

!am_kill:
    stz MON_HP,x                // Monster slain!
    ldy MON_TYPE,x
    lda mon_xp_tbl,y
    clc; adc ZP_XP
    sta ZP_XP
    // Check Level Up every 20 XP!
    cmp #20
    bcc !am_nlv+
    sec; sbc #20; sta ZP_XP
    inc ZP_LVL
    lda ZP_MAXHP; clc; adc #5; sta ZP_MAXHP
    sta ZP_HP
    inc ZP_ATK
    jsr hw_sfx_good
    ldx #<str_msg_lvlup; ldy #>str_msg_lvlup; jmp set_log
!am_nlv:
    jsr hw_sfx_good
    ldx #<str_msg_slain; ldy #>str_msg_slain; jmp set_log

end_turn:
    jsr move_monsters
    jsr update_visibility
    jsr render_map_full
    jsr update_stats
    jsr update_lcd
    rts

// Monster AI: monsters within sight chase player or attack if adjacent!
move_monsters:
    stz ZP_MIDX
!mm_lp:
    ldx ZP_MIDX
    lda MON_HP,x
    bne !mm_go+
    jmp !mm_nx+
!mm_go:
    // Check Manhattan distance <= 7
    lda MON_X,x; sec; sbc ZP_PX; bpl !mm_ax+; eor #$FF; inc
!mm_ax:
    sta ZP_T0
    lda MON_Y,x; sec; sbc ZP_PY; bpl !mm_ay+; eor #$FF; inc
!mm_ay:
    clc; adc ZP_T0
    cmp #$01
    beq !mm_atk+                // Adjacent -> attack player!
    cmp #$08
    bcc !mm_chs+
    jmp !mm_nx+                 // Too far away -> idle

!mm_atk:
    ldy MON_TYPE,x
    lda mon_atk_tbl,y
    clc; adc ZP_FLOOR; lsr      // Gentle depth scaling
    sec; sbc ZP_DEF
    bpl !ma_1+; lda #$01
!ma_1:
    bne !ma_2+; lda #$01
!ma_2:
    sta ZP_T0
    lda ZP_HP
    sec; sbc ZP_T0
    beq !ma_die+
    bcc !ma_die+
    sta ZP_HP
    jsr hw_sfx_bad
    ldx #<str_msg_hurt; ldy #>str_msg_hurt; jsr set_log
    jmp !mm_nx+
!ma_die:
    stz ZP_HP
    lda #$01; sta ZP_DEAD
    jsr hw_sfx_bad
    ldx #<str_msg_dead; ldy #>str_msg_dead; jsr set_log
    rts

!mm_chs:
    // Try stepping toward player in X, else Y
    lda MON_X,x; sta ZP_NX
    lda MON_Y,x; sta ZP_NY
    lda MON_X,x; cmp ZP_PX
    beq !mc_y+
    bcc !mc_xr+
    dec ZP_NX; bra !mc_tx+
!mc_xr:
    inc ZP_NX
!mc_tx:
    jsr can_mon_enter
    bcs !mc_mv+
    ldx ZP_MIDX
    lda MON_X,x; sta ZP_NX
!mc_y:
    lda MON_Y,x; cmp ZP_PY
    beq !mm_nx+
    bcc !mc_yd+
    dec ZP_NY; bra !mc_ty+
!mc_yd:
    inc ZP_NY
!mc_ty:
    jsr can_mon_enter
    bcc !mm_nx+
!mc_mv:
    ldx ZP_MIDX
    lda ZP_NX; sta MON_X,x
    lda ZP_NY; sta MON_Y,x
!mm_nx:
    inc ZP_MIDX
    lda ZP_MIDX
    cmp #MAX_MONS
    bcs !mm_dn+
    jmp !mm_lp-
!mm_dn:
    rts

// Return C=1 if monster can step onto (ZP_NX, ZP_NY)
can_mon_enter:
    lda ZP_NX; cmp ZP_PX; bne !cme1+
    lda ZP_NY; cmp ZP_PY; beq !cme_no+
!cme1:
    lda ZP_NX; ldx ZP_NY; jsr map_get
    cmp #MT_WALL; beq !cme_no+
    lda ZP_NX; ldx ZP_NY; jsr find_monster_at
    bcs !cme_no+
    sec; rts
!cme_no:
    clc; rts

// Return C=1 and X=monster index if living monster at (A=x, X=y)
find_monster_at:
    sta ZP_T3
    stx ZP_T4
    ldx #$00
!fma_l:
    lda MON_HP,x
    beq !fma_n+
    lda MON_X,x; cmp ZP_T3; bne !fma_n+
    lda MON_Y,x; cmp ZP_T4; beq !fma_y+
!fma_n:
    inx; cpx #MAX_MONS; bcc !fma_l-
    clc; rts
!fma_y:
    sec; rts

// ============================================================================
// Procedural Multi-Room Dungeon Generator
// ============================================================================
generate_floor:
    // Fill MAP (720 B) and VIS (720 B) with 0 (MT_WALL / VIS_UNSEEN)
    lda #<MAP; sta ZP_MPTR_L; lda #>MAP; sta ZP_MPTR_H
    lda #<VIS; sta ZP_VPTR_L; lda #>VIS; sta ZP_VPTR_H
    ldx #$03
    ldy #$00
!gf_cl:
    lda #$00
    sta (ZP_MPTR_L),y
    sta (ZP_VPTR_L),y
    iny; bne !gf_cl-
    inc ZP_MPTR_H; inc ZP_VPTR_H
    dex; bne !gf_cl-

    // Clear all monster slots
    ldx #(MAX_MONS - 1)
!gf_cm:
    stz MON_HP,x
    dex; bpl !gf_cm-

    // Carve 6 rooms + connect each room center to the previous with L-corridor
    stz ZP_RCNT
!gf_rm:
    // Room width 5..8, height 4..6
    jsr hw_rand; and #$03; clc; adc #5; sta ZP_T2   // rw
    jsr hw_rand; and #$01; clc; adc #4; sta ZP_T3   // rh
    // Room x in 1..(MAP_W - rw - 2), y in 1..(MAP_H - rh - 2)
!gf_rx:
    jsr hw_rand; and #$1F; inc
    cmp #30; bcs !gf_rx-
    sta ZP_T0                   // x0
!gf_ry:
    jsr hw_rand; and #$0F; inc
    cmp #11; bcs !gf_ry-
    sta ZP_T1                   // y0

    // Center = (x0 + rw/2, y0 + rh/2)
    lda ZP_T2; lsr; clc; adc ZP_T0; sta ZP_RCX
    lda ZP_T3; lsr; clc; adc ZP_T1; sta ZP_RCY

    // Carve rectangle [x0..x0+rw-1] x [y0..y0+rh-1]
    lda ZP_T1; sta ZP_CY
    lda ZP_T1; clc; adc ZP_T3; sta ZP_T4            // y_end
!cr_y:
    lda ZP_T0; sta ZP_CX
    lda ZP_T0; clc; adc ZP_T2; pha                  // x_end
!cr_x:
    lda ZP_CX; ldx ZP_CY; jsr calc_map_ptr
    ldy #$00; lda #MT_FLOOR; sta (ZP_MPTR_L),y
    inc ZP_CX
    pla; pha
    cmp ZP_CX
    bne !cr_x-
    pla
    inc ZP_CY
    lda ZP_CY; cmp ZP_T4; bcc !cr_y-

    // First room -> place player! Later rooms -> dig corridor from (PRX,PRY) to (RCX,RCY)
    lda ZP_RCNT
    bne !gf_cor+
    lda ZP_RCX; sta ZP_PX
    lda ZP_RCY; sta ZP_PY
    bra !gf_rnx+

!gf_cor:
    // Horizontal tunnel from PRX -> RCX at row PRY
    lda ZP_PRX; sta ZP_CX
    lda ZP_PRY; sta ZP_CY
!hc_l:
    lda ZP_CX; ldx ZP_CY; jsr calc_map_ptr
    ldy #$00; lda #MT_FLOOR; sta (ZP_MPTR_L),y
    lda ZP_CX; cmp ZP_RCX; beq !vc_go+
    bcc !hc_i+; dec ZP_CX; bra !hc_l-
!hc_i: inc ZP_CX; bra !hc_l-

!vc_go:
    // Vertical tunnel from PRY -> RCY at col RCX
    lda ZP_RCX; sta ZP_CX
!vc_l:
    lda ZP_CX; ldx ZP_CY; jsr calc_map_ptr
    ldy #$00; lda #MT_FLOOR; sta (ZP_MPTR_L),y
    lda ZP_CY; cmp ZP_RCY; beq !gf_rnx+
    bcc !vc_i+; dec ZP_CY; bra !vc_l-
!vc_i: inc ZP_CY; bra !vc_l-

!gf_rnx:
    lda ZP_RCX; sta ZP_PRX
    lda ZP_RCY; sta ZP_PRY
    inc ZP_RCNT
    lda ZP_RCNT
    cmp #MAX_ROOMS
    bcs !gf_pop+
    jmp !gf_rm-

!gf_pop:
    // Place Stairs (>) in last room center!
    lda ZP_PRX; ldx ZP_PRY; jsr calc_map_ptr
    ldy #$00; lda #MT_STAIRS; sta (ZP_MPTR_L),y

    // Place 4 Gold piles, 2 Healing Potions, 1 Shrine (+) on random floor tiles
    lda #4; ldx #MT_GOLD;   jsr scatter_items
    lda #2; ldx #MT_POTION; jsr scatter_items
    lda #1; ldx #MT_SHRINE; jsr scatter_items

    // Spawn 5 + min(floor, 3) monsters!
    lda ZP_FLOOR; cmp #4; bcc !sm1+; lda #3
!sm1: clc; adc #4; sta ZP_T2
    stz ZP_MIDX
!sm_lp:
    jsr find_free_floor
    ldx ZP_MIDX
    lda ZP_CX; sta MON_X,x
    lda ZP_CY; sta MON_Y,x
    // Monster type scales with floor (0..4)
    jsr hw_rand; and #$03
    clc; adc ZP_FLOOR; dec
    cmp #$05; bcc !sm_t+; lda #$04
!sm_t:
    sta MON_TYPE,x
    tay
    lda mon_hp_tbl,y
    clc; adc ZP_FLOOR
    sta MON_HP,x
    inc ZP_MIDX
    dec ZP_T2
    bne !sm_lp-
    rts

// Scatter A items of tile type X onto random empty floor cells
scatter_items:
    sta ZP_T2
    stx ZP_T0                   // ZP_T0 preserved across find_free_floor / find_monster_at
!si_l:
    jsr find_free_floor
    lda ZP_CX; ldx ZP_CY; jsr calc_map_ptr
    ldy #$00; lda ZP_T0; sta (ZP_MPTR_L),y
    dec ZP_T2
    bne !si_l-
    rts

// Pick random floor cell (ZP_CX, ZP_CY) not on player or stairs or another monster
find_free_floor:
!fff_l:
    jsr hw_rand; and #$3F; cmp #MAP_W; bcs !fff_l-
    sta ZP_CX
!fff_y:
    jsr hw_rand; and #$1F; cmp #MAP_H; bcs !fff_y-
    sta ZP_CY
    lda ZP_CX; cmp ZP_PX; bne !fff_1+
    lda ZP_CY; cmp ZP_PY; beq !fff_l-
!fff_1:
    lda ZP_CX; ldx ZP_CY; jsr map_get
    cmp #MT_FLOOR; bne !fff_l-
    lda ZP_CX; ldx ZP_CY; jsr find_monster_at
    bcs !fff_l-
    rts

// ============================================================================
// Fog of War & VT100 Map / HUD Rendering
// ============================================================================
update_visibility:
    // Demote VIS_LIT (2) -> VIS_SEEN (1)
    lda #<VIS; sta ZP_VPTR_L; lda #>VIS; sta ZP_VPTR_H
    ldx #$03; ldy #$00
!uv_dm:
    lda (ZP_VPTR_L),y
    cmp #VIS_LIT
    bne !uv_d1+
    lda #VIS_SEEN
    sta (ZP_VPTR_L),y
!uv_d1:
    iny; bne !uv_dm-
    inc ZP_VPTR_H; dex; bne !uv_dm-

    // Illuminate 9x9 torch box around (ZP_PX, ZP_PY) (radius 4!)
    lda ZP_PY; sec; sbc #$04; bpl !uv_y0+; lda #$00
!uv_y0: sta ZP_CY
    lda ZP_PY; clc; adc #$05; cmp #MAP_H; bcc !uv_y1+; lda #MAP_H
!uv_y1: sta ZP_T4

!uv_yl:
    lda ZP_PX; sec; sbc #$04; bpl !uv_x0+; lda #$00
!uv_x0: sta ZP_CX
    lda ZP_PX; clc; adc #$05; cmp #MAP_W; bcc !uv_x1+; lda #MAP_W
!uv_x1: sta ZP_T3

!uv_xl:
    lda ZP_CX; ldx ZP_CY; jsr calc_vis_ptr
    ldy #$00; lda #VIS_LIT; sta (ZP_VPTR_L),y
    inc ZP_CX; lda ZP_CX; cmp ZP_T3; bcc !uv_xl-
    inc ZP_CY; lda ZP_CY; cmp ZP_T4; bcc !uv_yl-
    rts

draw_static_frame:
    jsr hw_vt_cls
    ldx #3; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_title; ldy #>str_title; jsr hw_puts

    // Map border (cols 2..43, rows 2..21)
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    ldx #2; ldy #2; jsr hw_vt_goto
    ldx #<str_mbdr; ldy #>str_mbdr; jsr hw_puts
    ldx #2; ldy #21; jsr hw_vt_goto
    ldx #<str_mbdr; ldy #>str_mbdr; jsr hw_puts

    ldy #3
!dsf_s:
    phy
    ldx #2;  jsr hw_vt_goto; lda #'|'; jsr hw_putc
    ply; phy
    ldx #43; jsr hw_vt_goto; lda #'|'; jsr hw_putc
    ply; iny; cpy #21; bcc !dsf_s-

    // Right-side RPG Stats Panel (col 46)
    ldx #46; ldy #3; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_st_hdr; ldy #>str_st_hdr; jsr hw_puts

    ldx #46; ldy #13; jsr hw_vt_goto
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    ldx #<str_lg1; ldy #>str_lg1; jsr hw_puts
    ldx #46; ldy #14; jsr hw_vt_goto
    ldx #<str_lg2; ldy #>str_lg2; jsr hw_puts
    ldx #46; ldy #15; jsr hw_vt_goto
    ldx #<str_lg3; ldy #>str_lg3; jsr hw_puts
    ldx #46; ldy #16; jsr hw_vt_goto
    ldx #<str_lg4; ldy #>str_lg4; jsr hw_puts

    ldx #46; ldy #18; jsr hw_vt_goto
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    ldx #<str_ctl1; ldy #>str_ctl1; jsr hw_puts
    ldx #46; ldy #19; jsr hw_vt_goto
    ldx #<str_ctl2; ldy #>str_ctl2; jsr hw_puts
    ldx #46; ldy #20; jsr hw_vt_goto
    ldx #<str_ctl3; ldy #>str_ctl3; jsr hw_puts
    jmp hw_vt_reset

render_map_full:
    stz ZP_CY
!rmf_y:
    ldx #3
    lda ZP_CY; clc; adc #3; tay
    jsr hw_vt_goto
    stz ZP_CX
!rmf_x:
    // Player?
    lda ZP_CX; cmp ZP_PX; bne !rmf_m+
    lda ZP_CY; cmp ZP_PY; bne !rmf_m+
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    lda #'@'; jsr hw_putc
    jmp !rmf_nx+

!rmf_m:
    lda ZP_CX; ldx ZP_CY; jsr calc_vis_ptr
    ldy #$00; lda (ZP_VPTR_L),y
    beq !rmf_blk+
    sta ZP_T2                   // VIS_SEEN (1) or VIS_LIT (2)

    // Only show monsters when VIS_LIT!
    cmp #VIS_LIT
    bne !rmf_tl+
    lda ZP_CX; ldx ZP_CY; jsr find_monster_at
    bcc !rmf_tl+
    ldy MON_TYPE,x
    lda mon_col_tbl,y; jsr hw_vt_sgr
    lda mon_chr_tbl,y; jsr hw_putc
    bra !rmf_nx+

!rmf_blk:
    lda #' '; jsr hw_putc
    bra !rmf_nx+

!rmf_tl:
    lda ZP_CX; ldx ZP_CY; jsr map_get
    tay                         // Preserve tile ID in Y (hw_vt_sgr clobbers X!)
    lda ZP_T2
    cmp #VIS_LIT
    beq !rmf_lt+
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    bra !rmf_ch+
!rmf_lt:
    lda tile_col_tbl,y; jsr hw_vt_sgr
!rmf_ch:
    lda tile_chr_tbl,y; jsr hw_putc

!rmf_nx:
    inc ZP_CX; lda ZP_CX; cmp #MAP_W; bcs !rmf_xd+; jmp !rmf_x-
!rmf_xd:
    inc ZP_CY; lda ZP_CY; cmp #MAP_H; bcs !rmf_yd+; jmp !rmf_y-
!rmf_yd:
    jmp hw_vt_reset

update_stats:
    ldx #46; ldy #5; jsr hw_vt_goto
    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    ldx #<str_s_hp; ldy #>str_s_hp; jsr hw_puts
    lda ZP_HP; jsr hw_put_dec2
    lda #'/'; jsr hw_putc
    lda ZP_MAXHP; jsr hw_put_dec2

    ldx #46; ldy #6; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_s_lv; ldy #>str_s_lv; jsr hw_puts
    lda ZP_LVL; jsr hw_put_dec2
    ldx #<str_s_xp; ldy #>str_s_xp; jsr hw_puts
    lda ZP_XP; jsr hw_put_dec2

    ldx #46; ldy #7; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; jsr hw_vt_sgr
    ldx #<str_s_at; ldy #>str_s_at; jsr hw_puts
    lda ZP_ATK; jsr hw_put_dec2
    ldx #<str_s_df; ldy #>str_s_df; jsr hw_puts
    lda ZP_DEF; jsr hw_put_dec2

    ldx #46; ldy #8; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_s_fl; ldy #>str_s_fl; jsr hw_puts
    lda ZP_FLOOR; jsr hw_put_dec2

    ldx #46; ldy #9; jsr hw_vt_goto
    lda #ANSI_FG_BMAG; jsr hw_vt_sgr
    ldx #<str_s_pt; ldy #>str_s_pt; jsr hw_puts
    lda ZP_POTS; clc; adc #'0'; jsr hw_putc

    ldx #46; ldy #10; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_s_gd; ldy #>str_s_gd; jsr hw_puts
    lda ZP_GOLD_L; sta HW_DEC_L
    lda ZP_GOLD_H; sta HW_DEC_H
    jsr hw_put_u16_5
    jmp hw_vt_reset

set_log:
    phx; phy
    ldx #2; ldy #23; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_log_clr; ldy #>str_log_clr; jsr hw_puts
    ldx #2; ldy #23; jsr hw_vt_goto
    ply; plx
    jsr hw_puts
    jmp hw_vt_reset

update_lcd:
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd_0; ldy #>str_lcd_0; jsr hw_lcd_puts
    lda ZP_FLOOR; jsr hw_lcd_dec2
    ldx #<str_lcd_l; ldy #>str_lcd_l; jsr hw_lcd_puts
    lda ZP_LVL; jsr hw_lcd_dec2

    ldx #0; ldy #1; jsr hw_lcd_goto
    lda ZP_DEAD
    bne !ul_d+
    ldx #<str_lcd_h; ldy #>str_lcd_h; jsr hw_lcd_puts
    lda ZP_HP; jsr hw_lcd_dec2
    lda #'/'; jsr hw_lcd_putc
    lda ZP_MAXHP; jsr hw_lcd_dec2
    ldx #<str_lcd_p; ldy #>str_lcd_p; jsr hw_lcd_puts
    lda ZP_POTS; clc; adc #'0'; jmp hw_lcd_putc
!ul_d:
    ldx #<str_lcd_dead; ldy #>str_lcd_dead; jmp hw_lcd_puts

// Helpers: calc_map_ptr / calc_vis_ptr / map_get (A=x, X=y)
calc_map_ptr:
    clc; adc map_row_lo,x; sta ZP_MPTR_L
    lda map_row_hi,x; adc #$00; sta ZP_MPTR_H
    rts

calc_vis_ptr:
    clc; adc vis_row_lo,x; sta ZP_VPTR_L
    lda vis_row_hi,x; adc #$00; sta ZP_VPTR_H
    rts

map_get:
    jsr calc_map_ptr
    ldy #$00; lda (ZP_MPTR_L),y
    rts

// ============================================================================
// Tables & Strings
// ============================================================================
map_row_lo: .fill MAP_H, <(MAP + i * MAP_W)
map_row_hi: .fill MAP_H, >(MAP + i * MAP_W)
vis_row_lo: .fill MAP_H, <(VIS + i * MAP_W)
vis_row_hi: .fill MAP_H, >(VIS + i * MAP_W)

tile_chr_tbl: .byte '#', '.', '>', '$', '!', '+'
tile_col_tbl: .byte ANSI_FG_BBLU, ANSI_FG_WHT, ANSI_FG_BCYN, ANSI_FG_BYEL, ANSI_FG_BMAG, ANSI_FG_BGRN

mon_chr_tbl:  .byte 'r', 'g', 's', 'o', 'D'
mon_col_tbl:  .byte ANSI_FG_WHT, ANSI_FG_BGRN, ANSI_FG_BWHT, ANSI_FG_BYEL, ANSI_FG_BRED
mon_hp_tbl:   .byte 5, 8, 11, 15, 22
mon_atk_tbl:  .byte 2, 3, 4, 5, 7
mon_xp_tbl:   .byte 5, 7, 10, 14, 20

str_title:       .text "=== C R Y P T   O F   6 5 0 2   (VT100 ROGUELIKE) ==="; .byte 0
str_mbdr:        .text "+----------------------------------------+"; .byte 0
str_st_hdr:      .text "=== HERO STATUS ==="; .byte 0
str_s_hp:        .text "HP:     "; .byte 0
str_s_lv:        .text "LEVEL:  "; .byte 0
str_s_xp:        .text "  XP: "; .byte 0
str_s_at:        .text "ATK:    "; .byte 0
str_s_df:        .text "  DEF:"; .byte 0
str_s_fl:        .text "FLOOR:  "; .byte 0
str_s_pt:        .text "POTION: "; .byte 0
str_s_gd:        .text "GOLD:  "; .byte 0
str_lg1:         .text "@ Hero   > Stairs Down"; .byte 0
str_lg2:         .text "$ Gold   ! Heal Potion"; .byte 0
str_lg3:         .text "+ Shrine (+1 ATK/DEF)"; .byte 0
str_lg4:         .text "r/g/s/o/D Monsters"; .byte 0
str_ctl1:        .text "ARW/WASD : Move/Fight"; .byte 0
str_ctl2:        .text "H:Potion  SPC/>:Stairs"; .byte 0
str_ctl3:        .text "R:New Run  Q:Quit"; .byte 0

str_log_clr:     .text "                                                                     "; .byte 0
str_msg_welcome: .text "You enter the Crypt of 6502! Find stairs (>) to descend."; .byte 0
str_msg_desc:    .text "You descend deeper into the dungeon..."; .byte 0
str_msg_wait:    .text "You pause and listen in the dark..."; .byte 0
str_msg_gold:    .text "You scooped up a pouch of gleaming gold!"; .byte 0
str_msg_pot:     .text "Picked up a Healing Potion! (Press H to drink)"; .byte 0
str_msg_shr:     .text "Ancient Shrine blesses you! (+1 ATK, +1 DEF)"; .byte 0
str_msg_str:     .text "Stone stairs lead down! Press [SPACE] or [>] to descend."; .byte 0
str_msg_nopot:   .text "Your potion belt is empty!"; .byte 0
str_msg_heal:    .text "You drink a potion and recover health!"; .byte 0
str_msg_hit:     .text "You strike the monster!"; .byte 0
str_msg_slain:   .text "Monster slain! You gain experience!"; .byte 0
str_msg_lvlup:   .text "*** LEVEL UP! +5 MAX HP, +1 ATK, FULL HEAL! ***"; .byte 0
str_msg_hurt:    .text "A monster wounds you in combat!"; .byte 0
str_msg_dead:    .text "*** YOU HAVE FALLEN IN THE CRYPT! (R=NEW RUN, Q=QUIT) ***"; .byte 0

str_lcd_0:       .text "CRYPT F:"; .byte 0
str_lcd_l:       .text " LV:"; .byte 0
str_lcd_h:       .text "HP:"; .byte 0
str_lcd_p:       .text " POT:"; .byte 0
str_lcd_dead:    .text "** YOU DIED! ** "; .byte 0

// ============================================================================
// BSS Buffers
// ============================================================================
prog_end:
.label sav_zp   = prog_end
.label MAP      = sav_zp + 48
.label VIS      = MAP + 768                 // 3-page stride matches 768B clear/demote
.label MON_X    = VIS + 768
.label MON_Y    = MON_X + MAX_MONS
.label MON_HP   = MON_Y + MAX_MONS
.label MON_TYPE = MON_HP + MAX_MONS
.label bss_end  = MON_TYPE + MAX_MONS
