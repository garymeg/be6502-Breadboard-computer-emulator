// ============================================================================
// BLACKJACK 21 — Standalone VT100 / ANSI Casino Edition for 65C02
// ============================================================================
// Hardware:   100% direct register I/O via vt100_hw.asm (ZERO ROM calls!)
// Origin:     $0301 (BASIC stub "10 CALL 781" -> machine code at $030D)
//
// Features:
//   - 52-card Fisher-Yates shuffled deck with auto-reshuffle
//   - Crisp 7x5 ANSI color-framed cards (Red H/D, Black S/C, hidden hole card)
//   - Authentic rules: Soft Aces, Natural Blackjack 3:2 payout, Double Down (D),
//     Dealer stands on 17+, $500 bankroll with adjustable bet
//   - Live HD44780 16x2 LCD + optional 6581 SID SFX
//
// Controls:
//   Betting: UP/DOWN (+/-) = Adjust Bet, SPACE/ENTER = Deal, Q = Quit
//   Playing: H = Hit, S = Stand, D = Double Down, Q = Quit
// ============================================================================

.cpu _65c02
.encoding "ascii"

.file [name="bin/blackjack.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

* = $0301 "Blackjack VT100 (BASIC Stub + Machine Code)"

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
// Game Zero-Page Variables ($28-$4F)
// ----------------------------------------------------------------------------
.label ZP_BANK_L   = $28        // 16-bit bankroll ($500 start)
.label ZP_BANK_H   = $29
.label ZP_BET_L    = $2A        // 16-bit active bet
.label ZP_BET_H    = $2B
.label ZP_DECK_POS = $2C        // Next card index (0..51)
.label ZP_PCNT     = $2D        // Player card count (0..9)
.label ZP_DCNT     = $2E        // Dealer card count (0..9)
.label ZP_PTOT     = $2F        // Player best total
.label ZP_DTOT     = $30        // Dealer best total
.label ZP_HIDE_D   = $31        // 1 = hide dealer card #1
.label ZP_CARD     = $32        // Scratch card (0..51)
.label ZP_CX       = $33        // Card draw screen col
.label ZP_CY       = $34        // Card draw screen row
.label ZP_T0       = $35
.label ZP_T1       = $36
.label ZP_T2       = $37
.label ZP_ACES     = $38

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

    lda #<500; sta ZP_BANK_L
    lda #>500; sta ZP_BANK_H
    lda #<25;  sta ZP_BET_L
    lda #>25;  sta ZP_BET_H
    jsr shuffle_deck

// ============================================================================
// Betting Phase
// ============================================================================
bet_phase:
    // If broke, auto-rebuy $500!
    lda ZP_BANK_L; ora ZP_BANK_H
    bne !bp_ok+
    lda #<500; sta ZP_BANK_L
    lda #>500; sta ZP_BANK_H
!bp_ok:
    // Clamp bet <= bankroll
    jsr clamp_bet

    stz ZP_PCNT
    stz ZP_DCNT
    jsr draw_table
    jsr show_bet_prompt
    jsr update_lcd

bet_loop:
    jsr hw_wait_key
    cmp #'Q'; beq !bp_q+
    cmp #$1B; beq !bp_q+
    cmp #KEY_UP; beq !bp_up+
    cmp #'+';    beq !bp_up+
    cmp #'W';    beq !bp_up+
    cmp #KEY_DN; beq !bp_dn+
    cmp #'-';    beq !bp_dn+
    cmp #'S';    beq !bp_dn+
    cmp #' ';    beq !bp_deal+
    cmp #$0D;    beq !bp_deal+
    cmp #$0A;    beq !bp_deal+
    bra bet_loop

!bp_q:
    jmp do_quit
!bp_up:
    clc; lda ZP_BET_L; adc #5; sta ZP_BET_L
    bcc !bu1+; inc ZP_BET_H
!bu1:
    jsr clamp_bet
    jsr hw_sfx_click
    jsr draw_bank_bet
    bra bet_loop
!bp_dn:
    lda ZP_BET_H; bne !bd_s+
    lda ZP_BET_L; cmp #10; bcc bet_loop
!bd_s:
    sec; lda ZP_BET_L; sbc #5; sta ZP_BET_L
    bcs !bd1+; dec ZP_BET_H
!bd1:
    jsr hw_sfx_click
    jsr draw_bank_bet
    bra bet_loop

!bp_deal:
    // Reshuffle if < 15 cards left
    lda ZP_DECK_POS
    cmp #37
    bcc !dl_go+
    jsr shuffle_deck
!dl_go:
    // Deduct bet from bankroll
    sec
    lda ZP_BANK_L; sbc ZP_BET_L; sta ZP_BANK_L
    lda ZP_BANK_H; sbc ZP_BET_H; sta ZP_BANK_H

    stz ZP_PCNT
    stz ZP_DCNT
    lda #$01; sta ZP_HIDE_D

    jsr deal_to_player
    jsr deal_to_dealer
    jsr deal_to_player
    jsr deal_to_dealer
    jsr hw_sfx_click

    jsr draw_table
    jsr update_lcd

    // Check immediate Natural Blackjack (21 on 2 cards)!
    jsr eval_player
    cmp #21
    bne play_phase
    jmp resolve_blackjack

// ============================================================================
// Player Decision Phase (Hit / Stand / Double)
// ============================================================================
play_phase:
    jsr show_play_prompt
play_loop:
    jsr hw_wait_key
    cmp #'Q'; beq !pl_q+
    cmp #$1B; beq !pl_q+
    cmp #'H'; beq !pl_hit+
    cmp #' '; beq !pl_hit+
    cmp #'S'; beq !pl_stand+
    cmp #$0D; beq !pl_stand+
    cmp #'D'; beq !pl_dbl+
    bra play_loop

!pl_q:
    jmp do_quit

!pl_hit:
    jsr deal_to_player
    jsr hw_sfx_click
    jsr draw_table
    jsr update_lcd
    jsr eval_player
    cmp #22
    bcs !pl_bust+
    cmp #21
    beq !pl_stand+
    bra play_phase

!pl_bust:
    stz ZP_HIDE_D
    jsr draw_table
    jsr hw_sfx_bad
    ldx #<str_res_bust; ldy #>str_res_bust
    jsr show_result_wait
    jmp bet_phase

!pl_dbl:
    // Double Down only allowed on first 2 cards and when bankroll >= bet
    lda ZP_PCNT; cmp #$02; bne play_loop
    lda ZP_BANK_H; cmp ZP_BET_H
    bcc play_loop
    bne !pd_ok+
    lda ZP_BANK_L; cmp ZP_BET_L
    bcc play_loop
!pd_ok:
    // Deduct extra bet & double ZP_BET
    sec
    lda ZP_BANK_L; sbc ZP_BET_L; sta ZP_BANK_L
    lda ZP_BANK_H; sbc ZP_BET_H; sta ZP_BANK_H
    asl ZP_BET_L; rol ZP_BET_H
    jsr deal_to_player
    jsr hw_sfx_click
    jsr draw_table
    jsr eval_player
    cmp #22
    bcs !pl_bust-
    // Fall through to dealer turn!

!pl_stand:
    stz ZP_HIDE_D
    // Dealer hits until 17+
!dlr_lp:
    jsr eval_dealer
    cmp #17
    bcs !dlr_done+
    jsr deal_to_dealer
    bra !dlr_lp-

!dlr_done:
    jsr draw_table
    jsr update_lcd

    jsr eval_dealer
    cmp #22
    bcs !win_std+               // Dealer busted!
    jsr eval_player
    cmp ZP_DTOT
    beq !push_hand+
    bcs !win_std+

    // Dealer wins
    jsr hw_sfx_bad
    ldx #<str_res_lose; ldy #>str_res_lose
    jsr show_result_wait
    jmp bet_phase

!push_hand:
    // Return original bet
    jsr add_bet_to_bank
    jsr hw_sfx_click
    ldx #<str_res_push; ldy #>str_res_push
    jsr show_result_wait
    jmp bet_phase

!win_std:
    // Pay 2x bet (original + 1x win)
    jsr add_bet_to_bank
    jsr add_bet_to_bank
    jsr hw_sfx_good
    ldx #<str_res_win; ldy #>str_res_win
    jsr show_result_wait
    jmp bet_phase

resolve_blackjack:
    stz ZP_HIDE_D
    jsr draw_table
    jsr update_lcd
    jsr eval_dealer
    cmp #21
    beq !push_hand-             // Both blackjack -> push
    // Pay 2.5x bet (original + 1.5x win -> 3:2!)
    jsr add_bet_to_bank
    jsr add_bet_to_bank
    // Add bet / 2
    lda ZP_BET_H; lsr; sta ZP_T1
    lda ZP_BET_L; ror; sta ZP_T0
    clc
    lda ZP_BANK_L; adc ZP_T0; sta ZP_BANK_L
    lda ZP_BANK_H; adc ZP_T1; sta ZP_BANK_H
    jsr hw_sfx_good
    ldx #<str_res_bj; ldy #>str_res_bj
    jsr show_result_wait
    jmp bet_phase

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
// Deck Shuffle, Deal, Hand Scoring & Bank Helpers
// ============================================================================
shuffle_deck:
    ldx #51
!sd_i:
    txa; sta DECK,x
    dex; bpl !sd_i-

    // Fisher-Yates shuffle (i = 51 down to 1)
    ldx #51
!sd_fy:
    stx ZP_T0
!sd_r:
    jsr hw_rand; and #$3F
    cmp ZP_T0; beq !sd_sw+; bcs !sd_r-
!sd_sw:
    tay                         // Y = random index 0..X
    lda DECK,x; sta ZP_T1
    lda DECK,y; sta DECK,x
    lda ZP_T1;  sta DECK,y
    dex
    bne !sd_fy-
    stz ZP_DECK_POS
    rts

deal_to_player:
    ldx ZP_DECK_POS; lda DECK,x; inc ZP_DECK_POS
    ldx ZP_PCNT; sta PHAND,x; inc ZP_PCNT
    rts

deal_to_dealer:
    ldx ZP_DECK_POS; lda DECK,x; inc ZP_DECK_POS
    ldx ZP_DCNT; sta DHAND,x; inc ZP_DCNT
    rts

eval_player:
    ldx #<PHAND; ldy #>PHAND; lda ZP_PCNT
    jsr eval_hand
    sta ZP_PTOT
    rts

eval_dealer:
    ldx #<DHAND; ldy #>DHAND; lda ZP_DCNT
    jsr eval_hand
    sta ZP_DTOT
    rts

// Evaluate hand at X(lo)/Y(hi), count A -> best total (soft Aces handled!) in A
eval_hand:
    stx HW_PTR_L; sty HW_PTR_H
    sta ZP_T2                   // Count
    stz ZP_T0                   // Total
    stz ZP_ACES                 // Ace count
    ldy #$00
!eh_lp:
    cpy ZP_T2; bcs !eh_ace+
    lda (HW_PTR_L),y
    // Rank = card % 13 (0=A, 1=2..9=10, 10=J, 11=Q, 12=K)
    jsr card_rank
    tax
    bne !eh_na+
    inc ZP_ACES
!eh_na:
    lda rank_val_tbl,x
    clc; adc ZP_T0; sta ZP_T0
    iny
    bra !eh_lp-
!eh_ace:
    lda ZP_T0
    cmp #22
    bcc !eh_dn+
    lda ZP_ACES
    beq !eh_dn+
    dec ZP_ACES
    lda ZP_T0; sec; sbc #10; sta ZP_T0
    bra !eh_ace-
!eh_dn:
    lda ZP_T0
    rts

// Return rank (0..12) in A, suit (0..3) in X for card A (0..51)
card_rank:
    ldx #$00
!cr_l:
    cmp #13
    bcc !cr_d+
    sec; sbc #13
    inx
    bra !cr_l-
!cr_d:
    rts

add_bet_to_bank:
    clc
    lda ZP_BANK_L; adc ZP_BET_L; sta ZP_BANK_L
    lda ZP_BANK_H; adc ZP_BET_H; sta ZP_BANK_H
    rts

clamp_bet:
    // Keep 5 <= bet <= min(bank, 500)
    lda ZP_BET_H; cmp ZP_BANK_H
    bcc !cb_dn+
    bne !cb_set+
    lda ZP_BET_L; cmp ZP_BANK_L
    bcc !cb_dn+
    beq !cb_dn+
!cb_set:
    lda ZP_BANK_L; sta ZP_BET_L
    lda ZP_BANK_H; sta ZP_BET_H
!cb_dn:
    rts

// ============================================================================
// VT100 Casino Table & 7x5 ANSI Card Renderer
// ============================================================================
draw_table:
    jsr hw_vt_cls

    // Title Row 1
    ldx #12; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_title; ldy #>str_title; jsr hw_puts

    jsr draw_bank_bet

    // Dealer Section (Row 5)
    ldx #6; ldy #5; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_dlr; ldy #>str_dlr; jsr hw_puts
    lda ZP_DCNT; beq !dt_p+
    lda ZP_HIDE_D; bne !dt_dh+
    jsr eval_dealer
    jsr hw_put_u8
    bra !dt_dc+
!dt_dh:
    lda #'?'; jsr hw_putc; lda #'?'; jsr hw_putc
!dt_dc:
    // Draw dealer cards starting col 6, row 6
    lda #6; sta ZP_CX
    lda #6; sta ZP_CY
    stz ZP_T2
!dt_dl:
    ldx ZP_T2; cpx ZP_DCNT; bcs !dt_p+
    cpx #$01; bne !dt_ds+
    lda ZP_HIDE_D; bne !dt_db+
!dt_ds:
    lda DHAND,x; jsr draw_card_face
    bra !dt_dn+
!dt_db:
    jsr draw_card_back
!dt_dn:
    lda ZP_CX; clc; adc #8; sta ZP_CX
    inc ZP_T2; bra !dt_dl-

!dt_p:
    // Player Section (Row 13)
    ldx #6; ldy #13; jsr hw_vt_goto
    lda #ANSI_FG_BGRN; jsr hw_vt_sgr
    ldx #<str_plr; ldy #>str_plr; jsr hw_puts
    lda ZP_PCNT; beq !dt_end+
    jsr eval_player
    jsr hw_put_u8
    lda #6; sta ZP_CX
    lda #14; sta ZP_CY
    stz ZP_T2
!dt_pl:
    ldx ZP_T2; cpx ZP_PCNT; bcs !dt_end+
    lda PHAND,x; jsr draw_card_face
    lda ZP_CX; clc; adc #8; sta ZP_CX
    inc ZP_T2; bra !dt_pl-

!dt_end:
    jmp hw_vt_reset

draw_bank_bet:
    ldx #12; ldy #3; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; jsr hw_vt_sgr
    ldx #<str_bank; ldy #>str_bank; jsr hw_puts
    lda ZP_BANK_L; sta HW_DEC_L; lda ZP_BANK_H; sta HW_DEC_H
    jsr hw_put_u16_5
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_bet; ldy #>str_bet; jsr hw_puts
    lda ZP_BET_L; sta HW_DEC_L; lda ZP_BET_H; sta HW_DEC_H
    jsr hw_put_u16_5
    jmp hw_vt_reset

// Draw 7x5 card face for card A (0..51) at (ZP_CX, ZP_CY)
draw_card_face:
    jsr card_rank               // A = rank (0..12), X = suit (0..3)
    sta ZP_T0                   // rank
    stx ZP_T1                   // suit (0=S, 1=H, 2=D, 3=C)

    // Red foreground for Hearts(1)/Diamonds(2), Black for Spades(0)/Clubs(3)
    cpx #$01; beq !dcf_r+
    cpx #$02; beq !dcf_r+
    lda #ANSI_FG_BLK; bra !dcf_c+
!dcf_r:
    lda #ANSI_FG_RED
!dcf_c:
    ldx #ANSI_BG_BWHT
    jsr hw_vt_fg_bg

    // Row 0: +-----+
    ldx ZP_CX; ldy ZP_CY; jsr hw_vt_goto
    ldx #<str_c_top; ldy #>str_c_top; jsr hw_puts

    // Row 1: |R    | (or |10   |)
    ldx ZP_CX; lda ZP_CY; inc; tay; jsr hw_vt_goto
    lda #'|'; jsr hw_putc
    ldx ZP_T0
    lda rank_ch1,x; jsr hw_putc
    lda rank_ch2,x; jsr hw_putc
    lda #' '; jsr hw_putc; jsr hw_putc; jsr hw_putc
    lda #'|'; jsr hw_putc

    // Row 2: |  S  |
    ldx ZP_CX; lda ZP_CY; clc; adc #2; tay; jsr hw_vt_goto
    lda #'|'; jsr hw_putc; lda #' '; jsr hw_putc; jsr hw_putc
    ldx ZP_T1; lda suit_ch,x; jsr hw_putc
    lda #' '; jsr hw_putc; jsr hw_putc; lda #'|'; jsr hw_putc

    // Row 3: |   R |
    ldx ZP_CX; lda ZP_CY; clc; adc #3; tay; jsr hw_vt_goto
    lda #'|'; jsr hw_putc; lda #' '; jsr hw_putc; jsr hw_putc; jsr hw_putc
    ldx ZP_T0
    lda rank_ch1,x; jsr hw_putc
    lda rank_ch2,x; jsr hw_putc
    lda #'|'; jsr hw_putc

    // Row 4: +-----+
    ldx ZP_CX; lda ZP_CY; clc; adc #4; tay; jsr hw_vt_goto
    ldx #<str_c_top; ldy #>str_c_top; jsr hw_puts
    jmp hw_vt_reset

draw_card_back:
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx ZP_CX; ldy ZP_CY; jsr hw_vt_goto
    ldx #<str_c_top; ldy #>str_c_top; jsr hw_puts
    ldx ZP_CX; lda ZP_CY; inc; tay; jsr hw_vt_goto
    ldx #<str_c_bk; ldy #>str_c_bk; jsr hw_puts
    ldx ZP_CX; lda ZP_CY; clc; adc #2; tay; jsr hw_vt_goto
    ldx #<str_c_bk; ldy #>str_c_bk; jsr hw_puts
    ldx ZP_CX; lda ZP_CY; clc; adc #3; tay; jsr hw_vt_goto
    ldx #<str_c_bk; ldy #>str_c_bk; jsr hw_puts
    ldx ZP_CX; lda ZP_CY; clc; adc #4; tay; jsr hw_vt_goto
    ldx #<str_c_top; ldy #>str_c_top; jsr hw_puts
    jmp hw_vt_reset

show_bet_prompt:
    ldx #8; ldy #22; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_p_bet; ldy #>str_p_bet; jsr hw_puts
    jmp hw_vt_reset

show_play_prompt:
    ldx #8; ldy #22; jsr hw_vt_goto
    lda #ANSI_FG_BCYN; jsr hw_vt_sgr
    ldx #<str_p_ply; ldy #>str_p_ply; jsr hw_puts
    jmp hw_vt_reset

show_result_wait:
    phx; phy
    ldx #8; ldy #21; jsr hw_vt_goto
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BYEL; jsr hw_vt_fg_bg
    ply; plx
    jsr hw_puts
    jsr hw_vt_reset
    jsr draw_bank_bet
    ldx #8; ldy #23; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; jsr hw_vt_sgr
    ldx #<str_p_nxt; ldy #>str_p_nxt; jsr hw_puts
    jsr hw_vt_reset
    jsr hw_wait_key
    cmp #'Q'; beq !srw_q+
    cmp #$1B; beq !srw_q+
    rts
!srw_q:
    pla; pla
    jmp do_quit

update_lcd:
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd_0; ldy #>str_lcd_0; jsr hw_lcd_puts
    ldx #0; ldy #1; jsr hw_lcd_goto
    lda ZP_PCNT; beq !ul_b+
    ldx #<str_lcd_y; ldy #>str_lcd_y; jsr hw_lcd_puts
    jsr eval_player; jsr hw_lcd_dec2
    ldx #<str_lcd_d; ldy #>str_lcd_d; jsr hw_lcd_puts
    lda ZP_HIDE_D; bne !ul_q+
    jsr eval_dealer; jmp hw_lcd_dec2
!ul_q:
    lda #'?'; jsr hw_lcd_putc; jmp hw_lcd_putc
!ul_b:
    ldx #<str_lcd_b; ldy #>str_lcd_b; jmp hw_lcd_puts

// ============================================================================
// Tables & Strings
// ============================================================================
rank_val_tbl: .byte 11, 2, 3, 4, 5, 6, 7, 8, 9, 10, 10, 10, 10
rank_ch1:     .text "A234567891JQK"
rank_ch2:     .text "         0   "
suit_ch:      .text "SHDC"

str_title:    .text "==========  B L A C K J A C K   2 1  (VT100)  =========="; .byte 0
str_bank:     .text "BANKROLL: $"; .byte 0
str_bet:      .text "      BET: $"; .byte 0
str_dlr:      .text "DEALER HAND: "; .byte 0
str_plr:      .text "PLAYER HAND: "; .byte 0
str_c_top:    .text "+-----+"; .byte 0
str_c_bk:     .text "|#####|"; .byte 0
str_p_bet:    .text "UP/DN (+/-): Change Bet   [SPACE/ENTER]: Deal   Q: Quit   "; .byte 0
str_p_ply:    .text "[H]: Hit   [S]: Stand   [D]: Double Down        Q: Quit   "; .byte 0
str_p_nxt:    .text "Press any key for next hand (Q to quit)..."; .byte 0

str_res_bj:   .text " *** BLACKJACK! 3:2 PAYOUT! *** "; .byte 0
str_res_win:  .text " *** YOU WIN THIS HAND! ***     "; .byte 0
str_res_push: .text " --- PUSH (BET RETURNED) ---    "; .byte 0
str_res_bust: .text " *** BUST! OVER 21! ***         "; .byte 0
str_res_lose: .text " *** DEALER WINS! ***           "; .byte 0

str_lcd_0:    .text " BLACKJACK  21  "; .byte 0
str_lcd_y:    .text "YOU:"; .byte 0
str_lcd_d:    .text "   DLR:"; .byte 0
str_lcd_b:    .text "PLACE YOUR BET! "; .byte 0

// ============================================================================
// BSS Buffers
// ============================================================================
prog_end:
.label sav_zp   = prog_end
.label DECK     = sav_zp + 48
.label PHAND    = DECK + 52
.label DHAND    = PHAND + 12
.label bss_end  = DHAND + 12
