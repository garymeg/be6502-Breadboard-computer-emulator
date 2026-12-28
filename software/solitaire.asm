// ============================================================================
// KLONDIKE SOLITAIRE (65C02 VT100/ANSI Edition)
// ============================================================================
// Option 8c — 100% ROM-Independent (Zero KERNAL / BASIC / Monitor calls!)
// Uses shared hardware library: software/vt100_hw.asm
//
// Features:
//   - Standard 52-card Klondike Solitaire (Draw-1 with Stock recycle)
//   - 4 Suit Foundations (S, H, C, D) + 7 Tableau columns with face-down cards
//   - Smart column-to-column stack transfer: automatically locates the unique
//     legal face-up run in source column that attaches to destination column
//   - Instant Auto-Foundation sweep ([A]), direct Foundation send ([F]),
//     and crisp color-coded playing cards on 80x25 VT100
//   - Live HD44780 16x2 LCD status + optional 6581 SID sound effects
//   - Includes Microsoft BASIC loader stub at $0301 (10 CALL 781)
//
// Controls:
//   D / SPACE : Draw from Stock (recycles Waste when Stock empty)
//   W         : Select Waste top card as source
//   1 - 7     : Select Tableau column (1st press = source, 2nd = destination)
//   F         : Send selected card (or Waste if none selected) to Foundation
//   A         : Auto-move all eligible top cards to Foundations
//   ESC       : Cancel current selection
//   R         : Deal new shuffled game
//   Q         : Quit cleanly back to BASIC / Monitor
// ============================================================================

.cpu _65c02
.encoding "ascii"
.file [name="bin/solitaire.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

* = $0301 "Klondike Solitaire (BASIC Stub + Machine Code)"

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
.label ZP_SEL_SRC   = $28       // 0=none, 1..7=tableau col 0..6, 8=waste
.label ZP_MOVES_L   = $29
.label ZP_MOVES_H   = $2A
.label ZP_WON       = $2B
.label ZP_MSG       = $2C       // Status message ID
.label ZP_SRC_COL   = $2D       // 0..6
.label ZP_DST_COL   = $2E       // 0..6
.label ZP_SRC_OFF   = $2F       // Base offset in tab_cards (col * 20)
.label ZP_DST_OFF   = $30       // Base offset in tab_cards (col * 20)
.label ZP_TMP0      = $31
.label ZP_TMP1      = $32
.label ZP_TMP2      = $33
.label ZP_TMP3      = $34
.label ZP_CARD      = $35
.label ZP_RANK      = $36       // 0..12 (0=A .. 12=K)
.label ZP_SUIT      = $37       // 0=S(blk), 1=H(red), 2=C(blk), 3=D(red)
.label ZP_ROW       = $38
.label ZP_COL       = $39
.label ZP_IDX       = $3A
.label ZP_CNT       = $3B
.label ZP_FOUND_TOT = $3C       // 0..52
.label ZP_DRANK     = $3D
.label ZP_DSUIT     = $3E
.label ZP_MOVED     = $3F
.label ZP_KEY       = $40
.label ZP_VIS_START = $41

.const TAB_STRIDE   = 20        // Max cards per tableau column (6 down + 13 up = 19)
.const FACE_UP      = $80
.const MAX_VIS_ROWS = 14        // Rows 8..21 on 80x25 terminal

// Message IDs
.const MSG_READY    = 0
.const MSG_SEL_W    = 1
.const MSG_SEL_C    = 2
.const MSG_ILLEGAL  = 3
.const MSG_DRAWN    = 4
.const MSG_RECYCLE  = 5
.const MSG_EMPTYSTK = 6
.const MSG_MOVED    = 7
.const MSG_TO_FND   = 8
.const MSG_AUTO_OK  = 9
.const MSG_AUTO_NO  = 10
.const MSG_WIN      = 11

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

    jsr new_deal
    jsr draw_static_frame

game_loop:
    jsr draw_board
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
    jsr new_deal
    jmp game_loop
!not_r:
    lda ZP_WON
    beq !playing+
    jmp game_loop               // Won state: only R or Q active
!playing:
    lda ZP_KEY
    cmp #$1B                    // ESC cancels selection
    bne !not_esc+
    stz ZP_SEL_SRC
    lda #MSG_READY
    sta ZP_MSG
    jsr hw_sfx_click
    jmp game_loop
!not_esc:
    cmp #'D'
    beq !do_draw+
    cmp #' '
    beq !do_draw+
    bra !not_draw+
!do_draw:
    stz ZP_SEL_SRC
    jsr action_draw
    jmp game_loop
!not_draw:
    cmp #'W'
    bne !not_w+
    jsr action_waste
    jmp game_loop
!not_w:
    cmp #'F'
    bne !not_f+
    jsr action_foundation
    jmp game_loop
!not_f:
    cmp #'A'
    bne !not_a+
    stz ZP_SEL_SRC
    jsr action_auto_fnd
    jmp game_loop
!not_a:
    cmp #'1'
    bcc !bad_key+
    cmp #'8'
    bcs !bad_key+
    sec
    sbc #'1'                    // A = 0..6
    jsr action_column
!bad_key:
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
// Card Helpers
// ============================================================================
// Split card ID (bits 0..5, 0..51) in A -> ZP_SUIT (0..3), ZP_RANK (0..12)
card_split:
    and #$7F
    ldx #$00
!cs_lp:
    cmp #13
    bcc !cs_dn+
    sec
    sbc #13
    inx
    bra !cs_lp-
!cs_dn:
    sta ZP_RANK
    stx ZP_SUIT
    rts

// Increment 16-bit move counter
inc_moves:
    inc ZP_MOVES_L
    bne !im_dn+
    inc ZP_MOVES_H
!im_dn:
    rts

// Recompute ZP_FOUND_TOT and set ZP_WON if == 52
check_win:
    lda FOUND+0
    clc
    adc FOUND+1
    adc FOUND+2
    adc FOUND+3
    sta ZP_FOUND_TOT
    cmp #52
    bne !cw_no+
    lda #$01
    sta ZP_WON
    lda #MSG_WIN
    sta ZP_MSG
    jsr hw_sfx_good
!cw_no:
    rts

// ============================================================================
// Deal New Shuffled Klondike Game
// ============================================================================
new_deal:
    stz ZP_SEL_SRC
    stz ZP_MOVES_L
    stz ZP_MOVES_H
    stz ZP_WON
    stz ZP_FOUND_TOT
    lda #MSG_READY
    sta ZP_MSG

    // Clear foundations & lengths
    ldx #$03
!nd_f:
    stz FOUND,x
    dex
    bpl !nd_f-
    ldx #$06
!nd_t:
    stz TAB_LEN,x
    dex
    bpl !nd_t-
    stz STOCK_LEN
    stz WASTE_LEN

    // Init deck 0..51
    ldx #51
!nd_i:
    txa
    sta DECK,x
    dex
    bpl !nd_i-

    // Fisher-Yates shuffle (i = 51 down to 1)
    ldx #51
!nd_sh:
    stx ZP_TMP0
    // Pick j in 0..i via rejection sampling
    txa
    inc                         // limit = i + 1 (2..52)
    sta ZP_TMP1
!nd_rn:
    jsr hw_rand
    and #$3F                    // 0..63
    cmp ZP_TMP1
    bcs !nd_rn-
    tay                         // Y = j
    ldx ZP_TMP0                 // X = i
    lda DECK,x
    pha
    lda DECK,y
    sta DECK,x
    pla
    sta DECK,y
    dex
    bne !nd_sh-

    // Deal 28 cards to 7 tableau columns (col c gets c+1 cards, top face-up)
    stz ZP_IDX                  // Next index in DECK (0..51)
    stz ZP_COL                  // col 0..6
!nd_c:
    ldx ZP_COL
    lda col_base,x
    sta ZP_DST_OFF
    lda #$00
    sta ZP_ROW                  // card index in col: 0..col
!nd_r:
    ldy ZP_IDX
    lda DECK,y
    inc ZP_IDX
    ldy ZP_ROW
    cpy ZP_COL                  // Last card in this column?
    bne !nd_dn+
    ora #FACE_UP                // Top card is face-up!
!nd_dn:
    pha
    tya
    clc
    adc ZP_DST_OFF
    tax
    pla
    sta TAB_CARDS,x
    inc ZP_ROW
    lda ZP_ROW
    ldx ZP_COL
    cpx ZP_ROW                  // continue while row <= col
    bcs !nd_r-

    // Store TAB_LEN[col] = col + 1
    ldx ZP_COL
    txa
    inc
    sta TAB_LEN,x

    inc ZP_COL
    lda ZP_COL
    cmp #$07
    bcc !nd_c-

    // Remaining 24 cards (indices 28..51) go into STOCK (face-down)
    ldx #$00
!nd_s:
    ldy ZP_IDX
    lda DECK,y
    sta STOCK,x
    inc ZP_IDX
    inx
    cpx #24
    bcc !nd_s-
    lda #24
    sta STOCK_LEN
    rts

// ============================================================================
// Action: Draw from Stock / Recycle Waste
// ============================================================================
action_draw:
    lda STOCK_LEN
    beq !ad_rec+
    dec STOCK_LEN
    ldx STOCK_LEN
    lda STOCK,x
    ora #FACE_UP
    ldy WASTE_LEN
    sta WASTE,y
    inc WASTE_LEN
    jsr inc_moves
    lda #MSG_DRAWN
    sta ZP_MSG
    jsr hw_sfx_click
    rts
!ad_rec:
    lda WASTE_LEN
    bne !ad_do_r+
    lda #MSG_EMPTYSTK
    sta ZP_MSG
    jsr hw_sfx_bad
    rts
!ad_do_r:
    // Move Waste back to Stock in reversed order (so next draw is bottom of waste)
    ldx #$00
!ad_rl:
    dec WASTE_LEN
    ldy WASTE_LEN
    lda WASTE,y
    and #$7F
    sta STOCK,x
    inx
    lda WASTE_LEN
    bne !ad_rl-
    stx STOCK_LEN
    jsr inc_moves
    lda #MSG_RECYCLE
    sta ZP_MSG
    jsr hw_sfx_click
    rts

// ============================================================================
// Action: Select Waste (W)
// ============================================================================
action_waste:
    lda ZP_SEL_SRC
    cmp #$08
    bne !aw_sel+
    stz ZP_SEL_SRC
    lda #MSG_READY
    sta ZP_MSG
    jsr hw_sfx_click
    rts
!aw_sel:
    lda WASTE_LEN
    bne !aw_ok+
    lda #MSG_ILLEGAL
    sta ZP_MSG
    jsr hw_sfx_bad
    rts
!aw_ok:
    lda #$08
    sta ZP_SEL_SRC
    lda #MSG_SEL_W
    sta ZP_MSG
    jsr hw_sfx_click
    rts

// ============================================================================
// Helper: Can card A (raw, face-up bit ignored) go onto its Foundation?
// Returns C=1 if yes (with ZP_SUIT & ZP_RANK set), C=0 if no.
// ============================================================================
can_go_fnd:
    jsr card_split
    ldx ZP_SUIT
    lda FOUND,x                 // Needed rank = FOUND[suit] (0 for Ace .. 12 for K)
    cmp ZP_RANK
    beq !cgf_y+
    clc
    rts
!cgf_y:
    sec
    rts

// ============================================================================
// Helper: Flip top card of tableau column X face-up if column non-empty
// ============================================================================
flip_col_top:
    lda TAB_LEN,x
    beq !fct_dn+
    dec
    clc
    adc col_base,x
    tay
    lda TAB_CARDS,y
    ora #FACE_UP
    sta TAB_CARDS,y
!fct_dn:
    rts

// ============================================================================
// Action: Send Selected Card (or Waste) to Foundation (F)
// ============================================================================
action_foundation:
    lda ZP_SEL_SRC
    beq !af_try_w+              // Nothing selected -> try Waste top!
    cmp #$08
    beq !af_try_w+
    // Selected tableau column 1..7 -> col = SEL_SRC - 1
    sec
    sbc #$01
    sta ZP_SRC_COL
    tax
    lda TAB_LEN,x
    beq !af_fail+
    dec
    clc
    adc col_base,x
    tay
    lda TAB_CARDS,y
    jsr can_go_fnd
    bcc !af_fail+
    // Commit move from tableau col to foundation
    ldx ZP_SUIT
    inc FOUND,x
    ldx ZP_SRC_COL
    dec TAB_LEN,x
    jsr flip_col_top
    stz ZP_SEL_SRC
    jsr inc_moves
    lda #MSG_TO_FND
    sta ZP_MSG
    jsr hw_sfx_good
    jmp check_win

!af_try_w:
    lda WASTE_LEN
    beq !af_fail+
    tax
    dex
    lda WASTE,x
    jsr can_go_fnd
    bcc !af_fail+
    ldx ZP_SUIT
    inc FOUND,x
    dec WASTE_LEN
    stz ZP_SEL_SRC
    jsr inc_moves
    lda #MSG_TO_FND
    sta ZP_MSG
    jsr hw_sfx_good
    jmp check_win

!af_fail:
    stz ZP_SEL_SRC
    lda #MSG_ILLEGAL
    sta ZP_MSG
    jsr hw_sfx_bad
    rts

// ============================================================================
// Action: Auto-Foundation Sweep (A)
// Repeatedly moves any eligible top card from Waste or Tableau to Foundations
// ============================================================================
action_auto_fnd:
    stz ZP_CNT                  // Total cards moved in this sweep
!aaf_pass:
    stz ZP_MOVED
    // 1. Check Waste top
    lda WASTE_LEN
    beq !aaf_tabs+
    tax
    dex
    lda WASTE,x
    jsr can_go_fnd
    bcc !aaf_tabs+
    ldx ZP_SUIT
    inc FOUND,x
    dec WASTE_LEN
    jsr inc_moves
    inc ZP_MOVED
    inc ZP_CNT

!aaf_tabs:
    stz ZP_COL
!aaf_cl:
    ldx ZP_COL
    lda TAB_LEN,x
    beq !aaf_cn+
    dec
    clc
    adc col_base,x
    tay
    lda TAB_CARDS,y
    jsr can_go_fnd
    bcc !aaf_cn+
    ldx ZP_SUIT
    inc FOUND,x
    ldx ZP_COL
    dec TAB_LEN,x
    jsr flip_col_top
    jsr inc_moves
    inc ZP_MOVED
    inc ZP_CNT
!aaf_cn:
    inc ZP_COL
    lda ZP_COL
    cmp #$07
    bcc !aaf_cl-

    lda ZP_MOVED
    bne !aaf_pass-              // Keep sweeping while progress made!

    lda ZP_CNT
    beq !aaf_none+
    lda #MSG_AUTO_OK
    sta ZP_MSG
    jsr hw_sfx_good
    jmp check_win
!aaf_none:
    lda #MSG_AUTO_NO
    sta ZP_MSG
    jsr hw_sfx_bad
    rts

// ============================================================================
// Helper: Can card A (ZP_RANK/ZP_SUIT after card_split) land on Tableau Col Y?
// Returns C=1 if legal, C=0 if illegal.
// ============================================================================
can_land_on_col:
    phy
    jsr card_split              // ZP_RANK, ZP_SUIT of moving card
    ply
    lda TAB_LEN,y
    bne !cloc_ne+
    // Empty destination column -> ONLY a King (rank == 12) can land!
    lda ZP_RANK
    cmp #12
    beq !cloc_yes+
    clc
    rts
!cloc_ne:
    // Inspect top card of destination column Y
    dec
    clc
    adc col_base,y
    tax
    lda TAB_CARDS,x
    // Save moving rank/suit
    pha
    lda ZP_RANK; sta ZP_TMP2
    lda ZP_SUIT; sta ZP_TMP3
    pla
    jsr card_split              // Now ZP_RANK/ZP_SUIT = dest top card
    // Moving rank (ZP_TMP2) must == dest rank (ZP_RANK) - 1
    lda ZP_TMP2
    inc
    cmp ZP_RANK
    bne !cloc_no+
    // Colors must alternate: (moving suit ^ dest suit) & 1 == 1
    lda ZP_TMP3
    eor ZP_SUIT
    and #$01
    beq !cloc_no+
!cloc_yes:
    sec
    rts
!cloc_no:
    clc
    rts

// ============================================================================
// Action: Column 0..6 pressed (A = 0..6)
// ============================================================================
action_column:
    sta ZP_DST_COL
    lda ZP_SEL_SRC
    bne !ac_has_src+
    // No source selected yet -> select this column if non-empty
    ldx ZP_DST_COL
    lda TAB_LEN,x
    bne !ac_sel_ok+
    lda #MSG_ILLEGAL
    sta ZP_MSG
    jsr hw_sfx_bad
    rts
!ac_sel_ok:
    lda ZP_DST_COL
    inc                         // 1..7
    sta ZP_SEL_SRC
    lda #MSG_SEL_C
    sta ZP_MSG
    jsr hw_sfx_click
    rts

!ac_has_src:
    cmp #$08
    beq !ac_from_w+
    // Source is tableau column (SEL_SRC - 1)
    sec
    sbc #$01
    sta ZP_SRC_COL
    cmp ZP_DST_COL
    bne !ac_t2t+
    // Same column pressed twice -> deselect
    stz ZP_SEL_SRC
    lda #MSG_READY
    sta ZP_MSG
    jsr hw_sfx_click
    rts

// --- Move from Waste to Tableau column ZP_DST_COL ---
!ac_from_w:
    lda WASTE_LEN
    bne !ac_fw1+
    jmp !ac_fail+
!ac_fw1:
    tax
    dex
    lda WASTE,x
    sta ZP_CARD
    ldy ZP_DST_COL
    jsr can_land_on_col
    bcs !ac_fw2+
    jmp !ac_fail+
!ac_fw2:
    // Check overflow (TAB_LEN < TAB_STRIDE)
    ldx ZP_DST_COL
    lda TAB_LEN,x
    cmp #TAB_STRIDE
    bcc !ac_fw3+
    jmp !ac_fail+
!ac_fw3:
    clc
    adc col_base,x
    tay
    lda ZP_CARD
    ora #FACE_UP
    sta TAB_CARDS,y
    inc TAB_LEN,x
    dec WASTE_LEN
    stz ZP_SEL_SRC
    jsr inc_moves
    lda #MSG_MOVED
    sta ZP_MSG
    jsr hw_sfx_good
    rts

// --- Move sub-stack from Tableau ZP_SRC_COL to Tableau ZP_DST_COL ---
!ac_t2t:
    ldx ZP_SRC_COL
    lda col_base,x
    sta ZP_SRC_OFF
    lda TAB_LEN,x
    sta ZP_TMP0                 // src_len
    bne !ac_t2t1+
    jmp !ac_fail+
!ac_t2t1:

    // Scan idx = 0 .. src_len-1 for first face-up card that can legally land on DST
    stz ZP_IDX
!ac_scan:
    lda ZP_IDX
    cmp ZP_TMP0
    bcc !ac_sc1+
    jmp !ac_fail+               // No legal split found
!ac_sc1:
    clc
    adc ZP_SRC_OFF
    tax
    lda TAB_CARDS,x
    bpl !ac_next+               // Face-down -> skip
    ldy ZP_DST_COL
    jsr can_land_on_col
    bcs !ac_found+
!ac_next:
    inc ZP_IDX
    bra !ac_scan-

!ac_found:
    // Moving count = src_len - ZP_IDX
    lda ZP_TMP0
    sec
    sbc ZP_IDX
    sta ZP_CNT                  // number of cards to copy
    // Check destination capacity
    ldx ZP_DST_COL
    lda TAB_LEN,x
    clc
    adc ZP_CNT
    cmp #(TAB_STRIDE + 1)
    bcs !ac_fail+

    // Copy ZP_CNT cards from src[ZP_IDX..] to dst[dst_len..]
    lda col_base,x
    clc
    adc TAB_LEN,x
    sta ZP_DST_OFF              // Write pointer offset in TAB_CARDS
    lda ZP_SRC_OFF
    clc
    adc ZP_IDX
    sta ZP_TMP1                 // Read pointer offset in TAB_CARDS

    ldy #$00
!ac_cpy:
    cpy ZP_CNT
    bcs !ac_cpy_dn+
    ldx ZP_TMP1
    lda TAB_CARDS,x
    inc ZP_TMP1
    ldx ZP_DST_OFF
    sta TAB_CARDS,x
    inc ZP_DST_OFF
    iny
    bra !ac_cpy-
!ac_cpy_dn:
    // Update TAB_LEN[dst] += ZP_CNT
    ldx ZP_DST_COL
    lda TAB_LEN,x
    clc
    adc ZP_CNT
    sta TAB_LEN,x
    // Update TAB_LEN[src] = ZP_IDX and flip newly exposed top card
    ldx ZP_SRC_COL
    lda ZP_IDX
    sta TAB_LEN,x
    jsr flip_col_top

    stz ZP_SEL_SRC
    jsr inc_moves
    lda #MSG_MOVED
    sta ZP_MSG
    jsr hw_sfx_good
    rts

!ac_fail:
    stz ZP_SEL_SRC
    lda #MSG_ILLEGAL
    sta ZP_MSG
    jsr hw_sfx_bad
    rts

// ============================================================================
// VT100 Rendering
// ============================================================================
draw_static_frame:
    jsr hw_vt_cls
    // Header line (Row 1)
    ldx #1; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BWHT; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    ldx #<str_hdr; ldy #>str_hdr; jsr hw_puts
    jsr hw_vt_reset

    // Labels above top slots (Row 3)
    ldx #4; ldy #3; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; jsr hw_vt_sgr
    ldx #<str_top_lbl; ldy #>str_top_lbl; jsr hw_puts
    jsr hw_vt_reset

    // Controls footer (Row 25)
    ldx #1; ldy #25; jsr hw_vt_goto
    lda #ANSI_FG_BLK; ldx #ANSI_BG_WHT; jsr hw_vt_fg_bg
    ldx #<str_ctl; ldy #>str_ctl; jsr hw_puts
    jsr hw_vt_reset
    rts

// Render a 5-char face-up card for card ID in A (0..51) at current cursor
// Format: " 10H " or "  AS " with White BG + Red/Black FG
print_card_up:
    jsr card_split
    lda ZP_SUIT
    and #$01
    beq !pcu_blk+
    lda #ANSI_FG_RED
    bra !pcu_c+
!pcu_blk:
    lda #ANSI_FG_BLK
!pcu_c:
    ldx #ANSI_BG_WHT
    jsr hw_vt_fg_bg

    lda #' '; jsr hw_putc
    ldx ZP_RANK
    cpx #$09                    // Rank 9 == "10"
    beq !pcu_10+
    lda #' '; jsr hw_putc
    lda rank_ch,x
    jsr hw_putc
    bra !pcu_st+
!pcu_10:
    lda #'1'; jsr hw_putc
    lda #'0'; jsr hw_putc
!pcu_st:
    ldx ZP_SUIT
    lda suit_ch,x
    jsr hw_putc
    lda #' '; jsr hw_putc
    jmp hw_vt_reset

// Render a 5-char face-down card back "[###]" in White on Blue
print_card_dn:
    lda #ANSI_FG_BWHT
    ldx #ANSI_BG_BLU
    jsr hw_vt_fg_bg
    ldx #<str_back; ldy #>str_back; jsr hw_puts
    jmp hw_vt_reset

// Render a 5-char empty slot ". . ." in Dark Grey on Black
print_slot_empty:
    lda #ANSI_FG_GRY
    ldx #ANSI_BG_BLK
    jsr hw_vt_fg_bg
    ldx #<str_empty; ldy #>str_empty; jsr hw_puts
    jmp hw_vt_reset

draw_board:
    // --- Update Header Stats (Row 1) ---
    ldx #42; ldy #1; jsr hw_vt_goto
    lda #ANSI_FG_BYEL; ldx #ANSI_BG_BLU; jsr hw_vt_fg_bg
    lda ZP_MOVES_L; sta HW_DEC_L
    lda ZP_MOVES_H; sta HW_DEC_H
    jsr hw_put_u16_5

    ldx #61; ldy #1; jsr hw_vt_goto
    lda ZP_FOUND_TOT
    jsr hw_put_dec2
    jsr hw_vt_reset

    // --- Row 4: Stock, Waste, and 4 Foundations ---
    // Stock at Col 4
    ldx #4; ldy #4; jsr hw_vt_goto
    lda STOCK_LEN
    beq !db_stke+
    jsr print_card_dn
    lda #' '; jsr hw_putc
    lda #ANSI_FG_WHT; jsr hw_vt_sgr
    lda STOCK_LEN
    jsr hw_put_dec2
    bra !db_wst+
!db_stke:
    lda #ANSI_FG_BCYN; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
    ldx #<str_recyc; ldy #>str_recyc; jsr hw_puts
    jsr hw_vt_reset
    lda #' '; jsr hw_putc
    lda #'0'; jsr hw_putc
    lda #'0'; jsr hw_putc

!db_wst:
    // Waste at Col 16 (highlight label if selected)
    ldx #16; ldy #3; jsr hw_vt_goto
    lda ZP_SEL_SRC
    cmp #$08
    bne !db_wn+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BYEL; jsr hw_vt_fg_bg
    bra !db_wl+
!db_wn:
    lda #ANSI_FG_BYEL; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
!db_wl:
    ldx #<str_w_lbl; ldy #>str_w_lbl; jsr hw_puts
    jsr hw_vt_reset

    ldx #16; ldy #4; jsr hw_vt_goto
    lda WASTE_LEN
    beq !db_we+
    tax
    dex
    lda WASTE,x
    jsr print_card_up
    bra !db_fnds+
!db_we:
    jsr print_slot_empty

!db_fnds:
    // 4 Foundations at cols 34, 44, 54, 64
    stz ZP_COL
!db_fl:
    ldx ZP_COL
    lda fnd_x,x
    tax
    ldy #4
    jsr hw_vt_goto
    ldx ZP_COL
    lda FOUND,x
    beq !db_fe+
    // Card ID = suit * 13 + (count - 1)
    dec
    clc
    adc suit_mul13,x
    jsr print_card_up
    bra !db_fn+
!db_fe:
    // Empty foundation with suit letter hint
    lda ZP_COL
    and #$01
    beq !db_feb+
    lda #ANSI_FG_RED
    bra !db_fec+
!db_feb:
    lda #ANSI_FG_WHT
!db_fec:
    ldx #ANSI_BG_BLK
    jsr hw_vt_fg_bg
    lda #'['; jsr hw_putc
    lda #' '; jsr hw_putc
    ldx ZP_COL
    lda suit_ch,x
    jsr hw_putc
    lda #' '; jsr hw_putc
    lda #']'; jsr hw_putc
    jsr hw_vt_reset
!db_fn:
    inc ZP_COL
    lda ZP_COL
    cmp #$04
    bcc !db_fl-

    // --- Row 6: Column Headers [1]..[7] ---
    stz ZP_COL
!db_hl:
    ldx ZP_COL
    lda tab_x,x
    tax
    ldy #6
    jsr hw_vt_goto
    lda ZP_COL
    inc
    cmp ZP_SEL_SRC
    bne !db_hn+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BYEL; jsr hw_vt_fg_bg
    bra !db_hp+
!db_hn:
    lda #ANSI_FG_BCYN; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
!db_hp:
    lda #' '; jsr hw_putc
    lda #'['; jsr hw_putc
    lda ZP_COL
    clc
    adc #'1'
    jsr hw_putc
    lda #']'; jsr hw_putc
    lda #' '; jsr hw_putc
    jsr hw_vt_reset
    inc ZP_COL
    lda ZP_COL
    cmp #$07
    bcc !db_hl-

    // --- Rows 8..21: 7 Tableau Columns (up to MAX_VIS_ROWS visible cards) ---
    stz ZP_COL
!db_tc:
    ldx ZP_COL
    lda TAB_LEN,x
    sta ZP_CNT
    // If TAB_LEN > MAX_VIS_ROWS, scroll start = TAB_LEN - MAX_VIS_ROWS
    sec
    sbc #MAX_VIS_ROWS
    bcs !db_vs+
    lda #$00
!db_vs:
    sta ZP_VIS_START
    lda col_base,x
    sta ZP_SRC_OFF

    stz ZP_ROW                  // 0 .. MAX_VIS_ROWS-1
!db_tr:
    ldx ZP_COL
    lda tab_x,x
    tax
    lda ZP_ROW
    clc
    adc #8                      // Screen row 8..21
    tay
    jsr hw_vt_goto

    lda ZP_VIS_START
    clc
    adc ZP_ROW
    cmp ZP_CNT
    bcc !db_hasc+
    // Empty row below column
    lda ZP_ROW
    bne !db_spc+
    // Completely empty column: show empty slot on row 0
    jsr print_slot_empty
    bra !db_trn+
!db_spc:
    ldx #<str_5sp; ldy #>str_5sp; jsr hw_puts
    bra !db_trn+
!db_hasc:
    clc
    adc ZP_SRC_OFF
    tax
    lda TAB_CARDS,x
    bmi !db_up+
    jsr print_card_dn
    bra !db_trn+
!db_up:
    jsr print_card_up
!db_trn:
    inc ZP_ROW
    lda ZP_ROW
    cmp #MAX_VIS_ROWS
    bcc !db_tr-

    inc ZP_COL
    lda ZP_COL
    cmp #$07
    bcc !db_tc-

    // --- Row 23: Status Message Bar ---
    ldx #2; ldy #23; jsr hw_vt_goto
    lda ZP_MSG
    cmp #MSG_WIN
    bne !db_m1+
    lda #ANSI_FG_BLK; ldx #ANSI_BG_BGRN; jsr hw_vt_fg_bg
    bra !db_mp+
!db_m1:
    cmp #MSG_ILLEGAL
    beq !db_mr+
    cmp #MSG_EMPTYSTK
    beq !db_mr+
    cmp #MSG_AUTO_NO
    beq !db_mr+
    lda #ANSI_FG_BYEL; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
    bra !db_mp+
!db_mr:
    lda #ANSI_FG_BRED; ldx #ANSI_BG_BLK; jsr hw_vt_fg_bg
!db_mp:
    ldx ZP_MSG
    lda msg_lo,x
    pha
    lda msg_hi,x
    tay
    pla
    tax
    jsr hw_puts
    jmp hw_vt_reset

// ============================================================================
// HD44780 16x2 LCD Status Update
// ============================================================================
update_lcd:
    ldx #0; ldy #0; jsr hw_lcd_goto
    ldx #<str_lcd0; ldy #>str_lcd0; jsr hw_lcd_puts
    lda ZP_MOVES_L
    cmp #100
    bcc !ul_m+
    lda #99
!ul_m:
    jsr hw_lcd_dec2

    ldx #0; ldy #1; jsr hw_lcd_goto
    ldx #<str_lcd1; ldy #>str_lcd1; jsr hw_lcd_puts
    lda ZP_FOUND_TOT
    jsr hw_lcd_dec2
    lda #'/'; jsr hw_lcd_putc
    lda #'5'; jsr hw_lcd_putc
    lda #'2'; jsr hw_lcd_putc
    rts

// ============================================================================
// Tables & Strings
// ============================================================================
col_base:   .byte 0, 20, 40, 60, 80, 100, 120
tab_x:      .byte 4, 14, 24, 34, 44, 54, 64
fnd_x:      .byte 34, 44, 54, 64
suit_mul13: .byte 0, 13, 26, 39
rank_ch:    .text "A23456789TJQK"
suit_ch:    .text "SHCD"

str_hdr:    .text "  KLONDIKE SOLITAIRE (6502)      MOVES:         FOUND:  /52      [R]New [Q]Quit "; .byte 0
str_top_lbl:.text "[D] STOCK   [W] WASTE         [F] FOUNDATIONS:  S         H         C         D"; .byte 0
str_w_lbl:  .text "[W] WASTE"; .byte 0
str_back:   .text "[###]"; .byte 0
str_empty:  .text "[   ]"; .byte 0
str_recyc:  .text "[ O ]"; .byte 0
str_5sp:    .text "     "; .byte 0
str_ctl:    .text " [D/SPC]Draw  [W]Waste  [1-7]Move Col  [F]Foundation  [A]Auto-Fnd  [R]Deal [Q] "; .byte 0

str_lcd0:   .text "SOLITAIRE MV:"; .byte 0
str_lcd1:   .text "FOUND: "; .byte 0

msg_lo:
    .byte <m0,<m1,<m2,<m3,<m4,<m5,<m6,<m7,<m8,<m9,<m10,<m11
msg_hi:
    .byte >m0,>m1,>m2,>m3,>m4,>m5,>m6,>m7,>m8,>m9,>m10,>m11

m0:  .text "Ready! Pick source [1-7] or [W], [D/SPC] Draw, [A] Auto-Foundation.         "; .byte 0
m1:  .text "WASTE selected -> Press destination [1-7], [F] Foundation, or [ESC] cancel. "; .byte 0
m2:  .text "COLUMN selected -> Press destination [1-7], [F] Foundation, or [ESC] cancel."; .byte 0
m3:  .text "Illegal move! Tableau needs descending rank & alternating color (K on empty)"; .byte 0
m4:  .text "Drew card from Stock to Waste.                                              "; .byte 0
m5:  .text "Recycled Waste pile back into Stock!                                        "; .byte 0
m6:  .text "Both Stock and Waste are empty!                                             "; .byte 0
m7:  .text "Move completed!                                                             "; .byte 0
m8:  .text "Moved card to Foundation!                                                   "; .byte 0
m9:  .text "Auto-moved eligible card(s) up to Foundations!                              "; .byte 0
m10: .text "No top cards currently eligible for Foundations.                            "; .byte 0
m11: .text "  *** CONGRATULATIONS! YOU WON KLONDIKE SOLITAIRE! Press [R] to Play Again ***"; .byte 0

// ============================================================================
// BSS Buffers (Zero-initialized / uninitialized RAM below $4000)
// ============================================================================
prog_end:
.label sav_zp     = prog_end
.label DECK       = sav_zp + 48
.label STOCK      = DECK + 52
.label WASTE      = STOCK + 24
.label FOUND      = WASTE + 24
.label TAB_LEN    = FOUND + 4
.label STOCK_LEN  = TAB_LEN + 7
.label WASTE_LEN  = STOCK_LEN + 1
.label TAB_CARDS  = WASTE_LEN + 1          // 7 * 20 = 140 bytes
.label bss_end    = TAB_CARDS + 140
