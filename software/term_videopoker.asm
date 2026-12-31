// ============================================================================
// VIDEO POKER (Jacks or Better) — Standalone VT100 / ANSI Edition for 65C02
// ============================================================================
// Hardware:   100% direct register I/O via vt100_hw.asm (ZERO ROM calls!)
// Origin:     $0301 (BASIC stub "10 CALL 781" -> machine code at $030D)
//
// Features:
//   - Authentic 9/6 Jacks or Better paytable (Royal Flush 250x down to J+ 1x)
//   - 5 big color-coded ANSI cards with glowing [ HELD ] badges underneath
//   - Exact 5-card evaluator (Royal, Str Flush, 4-Kind, Full House, Flush,
//     Straight incl. A-2-3-4-5 & 10-J-Q-K-A, 3-Kind, 2 Pair, Jacks or Better)
//   - Adjustable 1-5 credit bet, 100 starting credits (auto-rebuy when broke)
//   - Live HD44780 16x2 LCD + optional 6581 SID SFX
//
// Controls:
//   1-5 = Toggle HOLD on cards 1..5   LEFT/RIGHT + H = Select/Hold
//   B / UP/DN = Bet 1-5   SPACE / ENTER / D = Deal / Draw   Q / ESC = Quit
// ============================================================================

.cpu _65c02
.encoding "ascii"

.file [name="bin/videopoker.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

* = $0301 "Video Poker VT100 (BASIC Stub + Machine Code)"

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
// Hand Rank IDs (0 = No Win .. 9 = Royal Flush)
// ----------------------------------------------------------------------------
.const HR_NONE     = 0
.const HR_JOB      = 1          // Jacks or Better (1x)
.const HR_2PAIR    = 2          // Two Pair (2x)
.const HR_3KIND    = 3          // Three of a Kind (3x)
.const HR_STR      = 4          // Straight (4x)
.const HR_FLUSH    = 5          // Flush (6x)
.const HR_FULL     = 6          // Full House (9x)
.const HR_4KIND    = 7          // Four of a Kind (25x)
.const HR_SFLUSH   = 8          // Straight Flush (50x)
.const HR_ROYAL    = 9          // Royal Flush (250x)

// ----------------------------------------------------------------------------
// Game Zero-Page Variables ($28-$4F)
// ----------------------------------------------------------------------------
.label ZP_CRED_L   = $28        // 16-bit credit balance
.label ZP_CRED_H   = $29
.label ZP_BET      = $2A        // Bet (1..5 credits)
.label ZP_PHASE    = $2B        // 0 = Ready to Deal, 1 = Holding/Draw
.label ZP_CUR      = $2C        // Selected card cursor (0..4)
.label ZP_DECK_POS = $2D
.label ZP_RANK_ID  = $2E        // Last evaluated hand rank (0..9)
.label ZP_WIN_L    = $2F        // Last win payout lo/hi
.label ZP_WIN_H    = $30
.label ZP_CX       = $31
.label ZP_CY       = $32
.label ZP_T0       = $33
.label ZP_T1       = $34
.label ZP_T2       = $35
.label ZP_T3       = $36
.label ZP_FLUSH    = $37
.label ZP_STR      = $38
.label ZP_ROYAL    = $39
.label ZP_PAIRS    = $3A
.label ZP_TRIPS    = $3B
.label ZP_QUADS    = $3C
.label ZP_HI_PAIR  = $3D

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

    lda #<100; sta ZP_CRED_L
    lda #>100; sta ZP_CRED_H
    lda #$05;  sta ZP_BET
    stz ZP_PHASE
    stz ZP_CUR
    stz ZP_RANK_ID
    stz ZP_WIN_L; stz ZP_WIN_H

    jsr draw_static_table
    jsr draw_backs_all
    jsr update_hud
    jsr update_lcd

// ============================================================================
// Main Loop
// ============================================================================
game_loop:
    jsr hw_wait_key
    cmp #'Q'; beq !gl_q+
    cmp #$1B; beq !gl_q+

    pha
    lda ZP_PHASE
    beq !phase0+
    pla
    jmp hold_keys
!phase0:
    pla

    // Phase 0: Adjust Bet or Deal
    cmp #'B';    beq !ch_bet+
    cmp #KEY_UP; beq !ch_bet+
    cmp #'+';    beq !ch_bet+
    cmp #KEY_DN; beq !dn_bet+
    cmp #'-';    beq !dn_bet+
    cmp #' ';    beq !do_deal+
    cmp #$0D;    beq !do_deal+
    cmp #$0A;    beq !do_deal+
    cmp #'D';    beq !do_deal+
    bra game_loop

!gl_q:
    jmp do_quit

!ch_bet:
    inc ZP_BET
    lda ZP_BET; cmp #6; bcc !cb1+; lda #1; sta ZP_BET
!cb1:
    jsr hw_sfx_click
    jsr update_hud
    bra game_loop

!dn_bet:
    dec ZP_BET
    bne !db1+; lda #5; sta ZP_BET
!db1:
    jsr hw_sfx_click
    jsr update_hud
    bra game_loop

!do_deal:
    // Auto-rebuy 100 credits if broke!
    lda ZP_CRED_L; ora ZP_CRED_H
    bne !dd_c+
    lda #<100; sta ZP_CRED_L
    lda #>100; sta ZP_CRED_H
!dd_c:
    // Clamp bet <= credits
    lda ZP_CRED_H; bne !dd_ok+
    lda ZP_CRED_L; cmp ZP_BET; bcs !dd_ok+
    sta ZP_BET
!dd_ok:
    sec
    lda ZP_CRED_L; sbc ZP_BET; sta ZP_CRED_L
    bcs !dd_1+; dec ZP_CRED_H
!dd_1:
    jsr shuffle_deck
    ldx #$00
!dd_5:
    lda DECK,x; sta HAND,x
    stz HELD,x
    inx; cpx #5; bcc !dd_5-
    lda #5; sta ZP_DECK_POS
    lda #$01; sta ZP_PHASE
    stz ZP_CUR
    stz ZP_WIN_L; stz ZP_WIN_H

    jsr eval_poker_hand
    jsr hw_sfx_click
    jsr draw_all_cards
    jsr update_hud
    jsr update_lcd
    jmp game_loop

// Phase 1: Toggle HOLD (1-5 or Left/Right + H) or Draw (SPACE/ENTER/D)
hold_keys:
    cmp #'1'; bcc !hk_n+
    cmp #'6'; bcs !hk_n+
    sec; sbc #'1'
    sta ZP_CUR
    tax
    lda HELD,x; eor #$01; sta HELD,x
    jsr hw_sfx_click
    jsr draw_all_cards
    jmp game_loop

!hk_n:
    cmp #KEY_LT; beq !hk_l+
    cmp #'A';    beq !hk_l+
    cmp #KEY_RT; beq !hk_r+
    cmp #'D';    beq !do_draw+
    cmp #'H';    beq !hk_tg+
    cmp #' ';    beq !do_draw+
    cmp #$0D;    beq !do_draw+
    cmp #$0A;    beq !do_draw+
    jmp game_loop

!hk_l:
    lda ZP_CUR; bne !hl1+; lda #5
!hl1: dec; sta ZP_CUR
    jsr draw_all_cards
    jmp game_loop

!hk_r:
    lda ZP_CUR; inc; cmp #5; bcc !hr1+; lda #0
!hr1: sta ZP_CUR
    jsr draw_all_cards
    jmp game_loop

!hk_tg:
    ldx ZP_CUR
    lda HELD,x; eor #$01; sta HELD,x
    jsr hw_sfx_click
    jsr draw_all_cards
    jmp game_loop

!do_draw:
    // Replace all unheld cards from DECK
    ldx #$00
!dr_lp:
    lda HELD,x
    bne !dr_nx+
    ldy ZP_DECK_POS
    lda DECK,y
    sta HAND,x
    inc ZP_DECK_POS
!dr_nx:
    inx; cpx #5; bcc !dr_lp-

    stz ZP_PHASE
    jsr eval_poker_hand

    // Compute payout = pay_mult[rank] * ZP_BET (16-bit)
    stz ZP_WIN_L; stz ZP_WIN_H
    ldx ZP_RANK_ID
    beq !dr_lose+
    lda pay_tbl,x               // 1..250
    sta ZP_T0
    ldy ZP_BET
!dr_mul:
    clc
    lda ZP_WIN_L; adc ZP_T0; sta ZP_WIN_L
    bcc !dm1+; inc ZP_WIN_H
!dm1:
    dey; bne !dr_mul-

    // Credit winnings!
    clc
    lda ZP_CRED_L; adc ZP_WIN_L; sta ZP_CRED_L
    lda ZP_CRED_H; adc ZP_WIN_H; sta ZP_CRED_H
    jsr hw_sfx_good
    bra !dr_sh+
!dr_lose:
    jsr hw_sfx_bad
!dr_sh:
    jsr draw_all_cards
    jsr update_hud
    jsr update_lcd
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
// Deck Shuffle & Exact 5-Card Jacks-or-Better Hand Evaluator
// ============================================================================
shuffle_deck:
    ldx #51
!sd_i: txa; sta DECK,x; dex; bpl !sd_i-
    ldx #51
!sd_f:
    stx ZP_T0
!sd_r:
    jsr hw_rand; and #$3F
    cmp ZP_T0; beq !sd_s+; bcs !sd_r-
!sd_s:
    tay
    lda DECK,x; sta ZP_T1
    lda DECK,y; sta DECK,x
    lda ZP_T1;  sta DECK,y
    dex; bne !sd_f-
    rts

card_rank:
    ldx #$00
!cr_l:
    cmp #13; bcc !cr_d+
    sec; sbc #13; inx; bra !cr_l-
!cr_d:
    rts

eval_poker_hand:
    // Clear rank histogram RCNT[13]
    ldx #12
!ep_c: stz RCNT,x; dex; bpl !ep_c-

    stz ZP_PAIRS; stz ZP_TRIPS; stz ZP_QUADS; stz ZP_HI_PAIR
    lda #$01; sta ZP_FLUSH
    stz ZP_STR; stz ZP_ROYAL

    // Populate RCNT & check Flush
    lda HAND; jsr card_rank; stx ZP_T2      // Suit of card 0
    ldy #$00
!ep_h:
    lda HAND,y
    jsr card_rank                           // A=rank (0..12), X=suit (0..3)
    cpx ZP_T2; beq !ep_s1+
    stz ZP_FLUSH
!ep_s1:
    tax
    inc RCNT,x
    iny; cpy #5; bcc !ep_h-

    // Analyze histogram: count pairs, trips, quads, high pairs (A=0, J=10, Q=11, K=12)
    ldx #$00
!ep_a:
    lda RCNT,x
    cmp #$02; bne !ep_3+
    inc ZP_PAIRS
    cpx #$00; beq !ep_hp+
    cpx #10;  bcc !ep_nx+
!ep_hp:
    lda #$01; sta ZP_HI_PAIR
    bra !ep_nx+
!ep_3:
    cmp #$03; bne !ep_4+
    inc ZP_TRIPS; bra !ep_nx+
!ep_4:
    cmp #$04; bne !ep_nx+
    inc ZP_QUADS
!ep_nx:
    inx; cpx #13; bcc !ep_a-

    // Check Straight (only possible if 5 distinct ranks: pairs==trips==quads==0)
    lda ZP_PAIRS; ora ZP_TRIPS; ora ZP_QUADS
    bne !ep_cls+

    // Check 10-J-Q-K-A Royal Straight: RCNT[9]&[10]&[11]&[12]&[0] == 1
    lda RCNT+0; and RCNT+9; and RCNT+10; and RCNT+11; and RCNT+12
    beq !ep_nstr+
    lda #$01; sta ZP_STR; sta ZP_ROYAL
    bra !ep_cls+

!ep_nstr:
    // Check 5 consecutive 1s starting at X = 0..8
    ldx #$00
!ep_sl:
    lda RCNT,x; and RCNT+1,x; and RCNT+2,x; and RCNT+3,x; and RCNT+4,x
    beq !ep_sn+
    lda #$01; sta ZP_STR
    bra !ep_cls+
!ep_sn:
    inx; cpx #9; bcc !ep_sl-

!ep_cls:
    lda ZP_FLUSH; beq !ec_nf+
    lda ZP_ROYAL; beq !ec_sf+
    lda #HR_ROYAL; bra !ec_st+
!ec_sf:
    lda ZP_STR; beq !ec_fl+
    lda #HR_SFLUSH; bra !ec_st+
!ec_fl:
    lda #HR_FLUSH; bra !ec_st+

!ec_nf:
    lda ZP_QUADS; beq !ec_fh+
    lda #HR_4KIND; bra !ec_st+
!ec_fh:
    lda ZP_TRIPS; beq !ec_st2+
    lda ZP_PAIRS; beq !ec_3k+
    lda #HR_FULL; bra !ec_st+
!ec_3k:
    lda #HR_3KIND; bra !ec_st+
!ec_st2:
    lda ZP_STR; beq !ec_2p+
    lda #HR_STR; bra !ec_st+
!ec_2p:
    lda ZP_PAIRS
    cmp #$02; bne !ec_1p+
    lda #HR_2PAIR; bra !ec_st+
!ec_1p:
    cmp #$01; bne !ec_no+
    lda ZP_HI_PAIR; beq !ec_no+
    lda #HR_JOB; bra !ec_st+
!ec_no:
    lda #HR_NONE
!ec_st:
    sta ZP_RANK_ID
    rts

// ============================================================================
// VT100 Table, Paytable, Cards & LCD
// ============================================================================
draw_static_table:
    jsr hw_vt_cls
    ldx #12; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_title; ldy #>str_title; jsr hw_puts

    // Compact 9/6 Paytable Box (rows 3..7)
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #8; ldy #3; jsr hw_vt_goto; ldx #<str_pt_bdr; ldy #>str_pt_bdr; jsr hw_puts
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #8; ldy #4; jsr hw_vt_goto; ldx #<str_pt_1; ldy #>str_pt_1; jsr hw_puts
    lda #ANSI_FG_BWHT; jsr hw_vt_sgr
    ldx #8; ldy #5; jsr hw_vt_goto; ldx #<str_pt_2; ldy #>str_pt_2; jsr hw_puts
    ldx #8; ldy #6; jsr hw_vt_goto; ldx #<str_pt_3; ldy #>str_pt_3; jsr hw_puts
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #8; ldy #7; jsr hw_vt_goto; ldx #<str_pt_bdr; ldy #>str_pt_bdr; jsr hw_puts

    // Controls Row 24
    ldx #4; ldy #24; jsr hw_vt_goto
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    ldx #<str_ctl; ldy #>str_ctl; jsr hw_puts
    jmp hw_vt_reset

draw_backs_all:
    lda #13; sta ZP_CX
    lda #11; sta ZP_CY
    ldx #5
!dba_l:
    phx
    jsr draw_card_back
    lda ZP_CX; clc; adc #11; sta ZP_CX
    plx; dex; bne !dba_l-
    rts

draw_all_cards:
    lda #13; sta ZP_CX
    lda #11; sta ZP_CY
    stz ZP_T3                   // Card index 0..4
!dac_l:
    ldx ZP_T3
    lda HAND,x
    jsr draw_card_face

    // Draw [ HELD ] badge or slot number (1..5) on row 17
    ldx ZP_CX; ldy #17; jsr hw_vt_goto
    ldx ZP_T3
    lda HELD,x
    beq !dac_nh+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BYEL; jsr hw_vt_fg_bg
    ldx #<str_held; ldy #>str_held; jsr hw_puts
    jsr hw_vt_reset
    bra !dac_cur+
!dac_nh:
    lda #ANSI_FG_GRY; jsr hw_vt_sgr
    lda #' '; jsr hw_putc; jsr hw_putc; lda #'['; jsr hw_putc
    lda ZP_T3; clc; adc #'1'; jsr hw_putc
    lda #']'; jsr hw_putc; lda #' '; jsr hw_putc; jsr hw_putc
    jsr hw_vt_reset

!dac_cur:
    // Cursor arrow under active card on row 18 during Hold phase
    ldx ZP_CX; ldy #18; jsr hw_vt_goto
    lda ZP_PHASE; beq !dac_nc+
    lda ZP_T3; cmp ZP_CUR; bne !dac_nc+
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_arr; ldy #>str_arr; jsr hw_puts
    jsr hw_vt_reset
    bra !dac_nx+
!dac_nc:
    ldx #<str_7sp; ldy #>str_7sp; jsr hw_puts
!dac_nx:
    lda ZP_CX; clc; adc #11; sta ZP_CX
    inc ZP_T3; lda ZP_T3; cmp #5; bcs !dac_dn+; jmp !dac_l-
!dac_dn:
    rts

draw_card_face:
    jsr card_rank
    sta ZP_T0; stx ZP_T1
    cpx #$01; beq !dcf_r+
    cpx #$02; beq !dcf_r+
    lda #ANSI_FG_BLK; bra !dcf_c+
!dcf_r: lda #ANSI_FG_RED
!dcf_c:
    ldx #ANSI_BG_BWHT; jsr hw_vt_fg_bg

    ldx ZP_CX; ldy ZP_CY; jsr hw_vt_goto
    ldx #<str_c_top; ldy #>str_c_top; jsr hw_puts
    ldx ZP_CX; lda ZP_CY; inc; tay; jsr hw_vt_goto
    lda #'|'; jsr hw_putc
    ldx ZP_T0; lda rank_ch1,x; jsr hw_putc; lda rank_ch2,x; jsr hw_putc
    lda #' '; jsr hw_putc; jsr hw_putc; jsr hw_putc; lda #'|'; jsr hw_putc
    ldx ZP_CX; lda ZP_CY; clc; adc #2; tay; jsr hw_vt_goto
    lda #'|'; jsr hw_putc; lda #' '; jsr hw_putc; jsr hw_putc
    ldx ZP_T1; lda suit_ch,x; jsr hw_putc
    lda #' '; jsr hw_putc; jsr hw_putc; lda #'|'; jsr hw_putc
    ldx ZP_CX; lda ZP_CY; clc; adc #3; tay; jsr hw_vt_goto
    lda #'|'; jsr hw_putc; lda #' '; jsr hw_putc; jsr hw_putc; jsr hw_putc
    ldx ZP_T0; lda rank_ch1,x; jsr hw_putc; lda rank_ch2,x; jsr hw_putc
    lda #'|'; jsr hw_putc
    ldx ZP_CX; lda ZP_CY; clc; adc #4; tay; jsr hw_vt_goto
    ldx #<str_c_top; ldy #>str_c_top; jsr hw_puts
    jmp hw_vt_reset

draw_card_back:
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx ZP_CX; ldy ZP_CY; jsr hw_vt_goto; ldx #<str_c_top; ldy #>str_c_top; jsr hw_puts
    ldx ZP_CX; lda ZP_CY; inc; tay; jsr hw_vt_goto; ldx #<str_c_bk; ldy #>str_c_bk; jsr hw_puts
    ldx ZP_CX; lda ZP_CY; clc; adc #2; tay; jsr hw_vt_goto; ldx #<str_c_bk; ldy #>str_c_bk; jsr hw_puts
    ldx ZP_CX; lda ZP_CY; clc; adc #3; tay; jsr hw_vt_goto; ldx #<str_c_bk; ldy #>str_c_bk; jsr hw_puts
    ldx ZP_CX; lda ZP_CY; clc; adc #4; tay; jsr hw_vt_goto; ldx #<str_c_top; ldy #>str_c_top; jsr hw_puts
    jmp hw_vt_reset

update_hud:
    ldx #12; ldy #9; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; jsr hw_vt_sgr
    ldx #<str_cred; ldy #>str_cred; jsr hw_puts
    lda ZP_CRED_L; sta HW_DEC_L; lda ZP_CRED_H; sta HW_DEC_H
    jsr hw_put_u16_5

    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_bet; ldy #>str_bet; jsr hw_puts
    lda ZP_BET; clc; adc #'0'; jsr hw_putc

    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    ldx #<str_win; ldy #>str_win; jsr hw_puts
    lda ZP_WIN_L; sta HW_DEC_L; lda ZP_WIN_H; sta HW_DEC_H
    jsr hw_put_u16_5

    // Hand Result Banner on Row 20
    ldx #16; ldy #20; jsr hw_vt_goto
    jsr hw_vt_reset
    ldx #<str_clr44; ldy #>str_clr44; jsr hw_puts

    ldx #22; ldy #20; jsr hw_vt_goto
    lda ZP_PHASE
    beq !uh_p0+
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_msg_hold; ldy #>str_msg_hold; jsr hw_puts
    jmp hw_vt_reset
!uh_p0:
    ldx ZP_RANK_ID
    beq !uh_dl+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BGRN; jsr hw_vt_fg_bg
    ldx ZP_RANK_ID
    lda hname_lo,x; pha; lda hname_hi,x; tay; pla; tax
    jsr hw_puts
    jmp hw_vt_reset
!uh_dl:
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_msg_deal; ldy #>str_msg_deal; jsr hw_puts
    jmp hw_vt_reset

update_lcd:
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd_0; ldy #>str_lcd_0; jsr hw_lcd_puts
    ldx #0; ldy #1; jsr hw_lcd_goto
    ldx #<str_lcd_1; ldy #>str_lcd_1; jsr hw_lcd_puts
    lda ZP_CRED_L; sta HW_DEC_L; lda ZP_CRED_H; sta HW_DEC_H
    // Print 5-digit credits to LCD
    stz HW_TMP1; ldy #$00
!ul5:
    ldx #'0'
!ul5s:
    lda HW_DEC_L; sec; sbc hw_dec16_lo,y; pha
    lda HW_DEC_H; sbc hw_dec16_hi,y
    bcc !ul5n+
    sta HW_DEC_H; pla; sta HW_DEC_L; inx; bra !ul5s-
!ul5n:
    pla; cpy #4; beq !ul5p+
    cpx #'0'; bne !ul5z+
    lda HW_TMP1; bne !ul5p+
    lda #' '; jsr hw_lcd_putc; bra !ul5k+
!ul5z: inc HW_TMP1
!ul5p: txa; jsr hw_lcd_putc
!ul5k: iny; cpy #5; bcc !ul5-
    rts

// ============================================================================
// Tables & Strings
// ============================================================================
pay_tbl:  .byte 0, 1, 2, 3, 4, 6, 9, 25, 50, 250
rank_ch1: .text "A234567891JQK"
rank_ch2: .text "         0   "
suit_ch:  .text "SHDC"

hname_lo: .byte <hn0,<hn1,<hn2,<hn3,<hn4,<hn5,<hn6,<hn7,<hn8,<hn9
hname_hi: .byte >hn0,>hn1,>hn2,>hn3,>hn4,>hn5,>hn6,>hn7,>hn8,>hn9
hn0: .text "         NO WIN - TRY AGAIN!         "; .byte 0
hn1: .text "  *** JACKS OR BETTER! (1x WIN) ***  "; .byte 0
hn2: .text "     *** TWO PAIR! (2x WIN) ***      "; .byte 0
hn3: .text "  *** THREE OF A KIND! (3x WIN) ***  "; .byte 0
hn4: .text "     *** STRAIGHT! (4x WIN) ***      "; .byte 0
hn5: .text "       *** FLUSH! (6x WIN) ***       "; .byte 0
hn6: .text "    *** FULL HOUSE! (9x WIN) ***     "; .byte 0
hn7: .text "  *** FOUR OF A KIND! (25x WIN) ***  "; .byte 0
hn8: .text "  *** STRAIGHT FLUSH! (50x WIN) ***  "; .byte 0
hn9: .text "   *** ROYAL FLUSH! (250x WIN!) ***  "; .byte 0

str_title:    .text "======= V I D E O   P O K E R  (JACKS OR BETTER) ======="; .byte 0
str_pt_bdr:   .text "+------------------------------------------------------------+"; .byte 0
str_pt_1:     .text "| ROYAL FLUSH 250x | STR FLUSH  50x | 4 OF A KIND   25x      |"; .byte 0
str_pt_2:     .text "| FULL HOUSE    9x | FLUSH       6x | STRAIGHT       4x      |"; .byte 0
str_pt_3:     .text "| 3 OF A KIND   3x | TWO PAIR    2x | JACKS+         1x      |"; .byte 0
str_cred:     .text "CREDITS: "; .byte 0
str_bet:      .text "      BET: "; .byte 0
str_win:      .text "      WIN: "; .byte 0
str_c_top:    .text "+-----+"; .byte 0
str_c_bk:     .text "|#####|"; .byte 0
str_held:     .text "[HELD ]"; .byte 0
str_arr:      .text "  ^^^  "; .byte 0
str_7sp:      .text "       "; .byte 0
str_clr44:    .text "                                                 "; .byte 0
str_msg_hold: .text "Press 1-5 to HOLD cards, [SPACE/ENTER] to DRAW!"; .byte 0
str_msg_deal: .text "Press [B] for Bet 1-5, [SPACE/ENTER] to DEAL!  "; .byte 0
str_ctl:      .text "1-5:Hold  ARW+H:Select/Hold  B:Bet(1-5)  SPACE/ENTER:Deal/Draw  Q:Quit"; .byte 0

str_lcd_0:    .text "VIDEO POKER 9/6 "; .byte 0
str_lcd_1:    .text "CREDITS:   "; .byte 0

// ============================================================================
// BSS Buffers
// ============================================================================
prog_end:
.label sav_zp   = prog_end
.label DECK     = sav_zp + 48
.label HAND     = DECK + 52
.label HELD     = HAND + 5
.label RCNT     = HELD + 5
.label bss_end  = RCNT + 13
