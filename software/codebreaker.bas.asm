// ============================================================================
// CODEBREAKER (Mastermind) — 65C02 VIC Color Edition for be6502
// ============================================================================
// Target:     be6502 (W65C02S + VIC 40x25 Video Chip $4000-$4FFF + SID + ACIA)
// Assembler:  KickAssembler v5.25 (.cpu _65c02)
// Origin:     $0300 (User RAM — returns cleanly to Action Replay Monitor on Q)
//
// Features:
//   - 4 Difficulty Levels (repeats/double-ups allowed, uniformly random):
//       1: Easy   — 4 of 4 numbers (1-4)
//       2: Medium — 8 of 4 numbers (1-4)
//       3: Hard   — 4 of 8 numbers (1-8)
//       4: Expert — 8 of 8 numbers (1-8)
//   - 20 tries all visible simultaneously on the 40x25 VIC screen
//   - Distinct vivid color for each number (1-8) with custom GFX peg tiles
//   - Filled Green circle = correct number in correct place (G)
//   - Filled Red circle   = correct number in wrong place   (R)
//   - Result circles grouped (Greens first, then Reds; never positional)
//   - No mark shown for incorrect guesses
//   - Game ends revealing the secret code aligned directly beneath your guesses
//   - Optional SID sound effects (silenced cleanly on exit)
//
// Controls:
//   Menu:  1-4 = Select Difficulty, Q / ESC = Quit to Monitor
//   Game:  1-4 or 1-8 = Enter digit, BACKSPACE = Undo, ENTER = Submit guess
//          N = New Game (Menu), Q / ESC = Quit to Monitor
//   End:   ENTER / SPACE / N = Menu, R = Quick Replay, Q / ESC = Quit
//
// Build (PC):
//   java -jar KickAss.jar codebreaker.asm -odir .
// Run in Monitor:
//   Paste codebreaker_monitor.txt into terminal, or run: G 0300
// ============================================================================

.cpu _65c02
.encoding "ascii"

#import "../asm/be6502_kernal.asm"

.file [name="codebreaker.bas.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

//-----------------------------------------------------------------------------
// Basic Stub
//
* = $0301 "BASIC Stub + Machine Code"

basic_stub:
    .word next_line             // $0301-$0302: Pointer to next BASIC line ($030B)
    .word 10                    // $0303-$0304: BASIC line number 10
    .byte $C5                   // $0305:       CALL token
    .text " "                   // $0306:       Optional space
    .text "781"    // $0307-$0309: Auto-computes "781" ($030D)
    .byte $00                   // $030A:       End of BASIC line
next_line:
    .word $0000                 // $030B-$030C: End of BASIC program

//-----------------------------------------------------------------------------
// End of BASIC Stub start of user code
//-----------------------------------------------------------------------------

start:                          // $030D — Your 65C02 assembly begins here!

// ----------------------------------------------------------------------------
// Display & Game Constants
// ----------------------------------------------------------------------------
.const MAX_TRIES   = 20         // 20 tries (rows 2..21 on 40x25 VIC screen)
.const BOARD_ROW0  = 2          // Screen row for Try 01
.const GUESS_COL0  = 6          // First guess digit column (step = 2 -> 6..20)
.const RES_COL0    = 24         // First result circle column (step = 2 -> 24..38)
.const VIC_MODE_40 = $01        // CTRL: Enable ($01), 40x25 1x, cursor & mirror OFF

// Custom GFX Character Codes ($80-$83 uploaded to VIC_CHARRAM $4C00-$4C1F)
.const GFX_CIRCLE  = $80        // 6x6 filled circle (Green/Red result peg)
.const GFX_HOLE    = $81        // Hollow peg socket (empty active slot)
.const GFX_CURSOR  = $82        // Highlighted input cursor socket
.const GFX_DOT     = $83        // Subtle 2x2 dot (future row placeholder)

// Built-in VIC Upper/Lower ROM Graphic Characters ($90-$FF untouched)
.const CH_ARROW    = $10        // Right pointer triangle (►)
.const CH_VLINE    = $91        // Single vertical bar (│)
.const CH_DHLINE   = $A0        // Double horizontal bar (═)
.const CH_DVLINE   = $A1        // Double vertical bar (║)
.const CH_DTL      = $A2        // Double top-left corner (╔)
.const CH_DTR      = $A3        // Double top-right corner (╗)
.const CH_DBL      = $A4        // Double bottom-left corner (╚)
.const CH_DBR      = $A5        // Double bottom-right corner (╝)
.const CH_DLT      = $A6        // Double left-T (╠)
.const CH_DRT      = $A7        // Double right-T (╣)
.const CH_DBT      = $A9        // Double bottom-T (╩)
.const CH_LOCK     = $CC        // Padlock icon (hidden secret code)
.const CH_STAR     = $CF        // Starburst icon (title / win)

// Color Constants (with our high-contrast saved/restored VIC palette)
.const COL_FRAME   = COL_LTBLUE
.const COL_DIV     = COL_DKGREY
.const COL_PEG_G   = COL_LTGREEN // Vivid neon green for exact match circle
.const COL_PEG_R   = COL_RED     // Vivid bright red for wrong-position circle

// ----------------------------------------------------------------------------
// Zero-Page Variables ($20-$39 — saved/restored cleanly on entry/exit)
// ----------------------------------------------------------------------------
.label ZP_PTR_L    = $20        // General string/data pointer
.label ZP_PTR_H    = $21
.label ZP_SCR_L    = $22        // Current VIC_SCREEN row pointer
.label ZP_SCR_H    = $23
.label ZP_COL_L    = $24        // Current VIC_COLOR row pointer
.label ZP_COL_H    = $25
.label ZP_RNG_L    = $26        // 16-bit Galois LFSR PRNG state
.label ZP_RNG_H    = $27

.label ZP_DIFF     = $28        // Difficulty 0..3 (0=4/4, 1=8/4, 2=4/8, 3=8/8)
.label ZP_CODE_LEN = $29        // Secret code length (4 or 8)
.label ZP_NUM_COLS = $2A        // Number of valid colors/digits (4 or 8)
.label ZP_NUM_MASK = $2B        // Bitmask for uniform RNG (3 or 7)
.label ZP_TRY      = $2C        // Current try index (0..19)
.label ZP_POS      = $2D        // Current digit input position (0..CODE_LEN)
.label ZP_GREENS   = $2E        // Exact matches (G) for latest guess
.label ZP_REDS     = $2F        // Wrong-position matches (R) for latest guess

.label ZP_ROW      = $30        // Helper row (0..24)
.label ZP_COL      = $31        // Helper col (0..39)
.label ZP_ATTR     = $32        // Helper color attribute ((bg<<4)|fg)
.label ZP_TMP0     = $33        // Temp scratch 0
.label ZP_TMP1     = $34        // Temp scratch 1
.label ZP_TMP2     = $35        // Temp scratch 2
.label ZP_STATE    = $36        // 0 = playing, 1 = won, 2 = lost
.label ZP_BLINK    = $37        // Blink phase counter for active cursor
.label ZP_LAST_FR  = $38        // Last observed VIC_FRAME for blink timing

// ============================================================================
// Entry Point ($030D)
// ============================================================================
.pc = $030D "Codebreaker"

main:
    // Save Zero Page $20-$3F so Monitor/BASIC stay completely intact
    ldx #$1F
!sv_zp:
    lda $20,x
    sta sav_zp,x
    dex
    bpl !sv_zp-

    // Save VIC registers & 48-byte RGB palette
    lda VIC_CTRL
    sta sav_ctrl
    lda VIC_BORDER
    sta sav_border
    lda VIC_BGCOL
    sta sav_bg
    lda VIC_FGCOL
    sta sav_fg

    ldx #47
!sv_pal:
    lda VIC_PALETTE,x
    sta sav_palette,x
    dex
    bpl !sv_pal-

    // Print startup message to serial console before disabling VIC mirror
    :PrintStr(str_ser_start)

    // Hide any active hardware sprites
    jsr hide_sprites

    // Configure VIC for 40x25 full-color graphics mode (cursor & mirror OFF)
    lda #COL_BLUE
    sta VIC_BORDER
    lda #COL_BLACK
    sta VIC_BGCOL
    lda #COL_WHITE
    sta VIC_FGCOL
    lda #VIC_MODE_40
    sta VIC_CTRL

    // Load vivid high-contrast 16-color palette
    ldx #47
!ld_pal:
    lda game_palette,x
    sta VIC_PALETTE,x
    dex
    bpl !ld_pal-

    // Restore upper-128 ROM first so box-drawing/padlock/star glyphs are valid,
    // then upload our 4 custom peg/socket glyphs ($80-$83) to VIC_CHARRAM
    lda #VIC_CMD_ROM_HI
    sta VIC_CMD
    ldx #31
!ld_chr:
    lda custom_glyphs,x
    sta VIC_CHARRAM,x
    dex
    bpl !ld_chr-

    // Initialize SID master volume (quietly ready for SFX)
    jsr sid_init

    // Initial RNG seed from hardware timers/frame counter (guaranteed non-zero)
    lda VIC_FRAME
    eor VIA_T1CL
    ora #$01
    sta ZP_RNG_L
    lda #$A5
    eor VIA_T1CH
    eor SID_OSC3
    sta ZP_RNG_H

// ----------------------------------------------------------------------------
// Title & Difficulty Selection Menu
// ----------------------------------------------------------------------------
show_menu:
    jsr draw_menu_screen

menu_loop:
    // Continuously stir PRNG while waiting for user -> true human-timing entropy!
    jsr next_rng
    jsr poll_key
    bcc menu_loop

    cmp #'Q'
    beq do_quit
    cmp #$1B                    // ESC
    beq do_quit

    cmp #'1'
    bcc menu_loop
    cmp #'5'
    bcs menu_loop

    // Selected difficulty 0..3
    sec
    sbc #'1'
    sta ZP_DIFF

    // Mix fresh hardware timing entropy into RNG right on keypress
    lda VIC_FRAME
    eor VIA_T1CL
    eor ZP_RNG_L
    ora #$01
    sta ZP_RNG_L
    lda VIA_T1CH
    eor ZP_RNG_H
    sta ZP_RNG_H

    jsr sfx_select
    bra start_game

// ----------------------------------------------------------------------------
// Clean Exit Back to Action Replay Monitor
// ----------------------------------------------------------------------------
do_quit:
    jsr sid_silence
    jsr hide_sprites

    // Restore original VIC palette & upper-128 charset ROM
    ldx #47
!rs_pal:
    lda sav_palette,x
    sta VIC_PALETTE,x
    dex
    bpl !rs_pal-

    lda #VIC_CMD_ROM_HI
    sta VIC_CMD

    lda sav_border
    sta VIC_BORDER
    lda sav_bg
    sta VIC_BGCOL
    lda sav_fg
    sta VIC_FGCOL
    lda sav_ctrl
    sta VIC_CTRL
    lda #VIC_CMD_CLS
    sta VIC_CMD

    // Restore Zero Page $20-$3F
    ldx #$1F
!rs_zp:
    lda sav_zp,x
    sta $20,x
    dex
    bpl !rs_zp-

    :PrintStr(str_ser_bye)
    rts

// ----------------------------------------------------------------------------
// Start New Round at Selected Difficulty (ZP_DIFF = 0..3)
// ----------------------------------------------------------------------------
start_game:
    ldx ZP_DIFF
    lda diff_len_tbl,x
    sta ZP_CODE_LEN
    lda diff_cols_tbl,x
    sta ZP_NUM_COLS
    dec                         // NUM_COLS - 1 = 3 or 7
    sta ZP_NUM_MASK

    stz ZP_TRY
    stz ZP_POS
    stz ZP_STATE
    stz ZP_BLINK
    lda VIC_FRAME
    sta ZP_LAST_FR

    jsr generate_secret
    jsr draw_game_board
    jsr draw_active_row
    jsr update_status_bar

// ----------------------------------------------------------------------------
// Main Gameplay Input Loop
// ----------------------------------------------------------------------------
game_loop:
    // Stir RNG continuously during play as well
    jsr next_rng

    // Blink active cursor slot gently (~2 Hz based on VIC_FRAME)
    lda ZP_STATE
    bne !skip_blink+
    lda ZP_POS
    cmp ZP_CODE_LEN
    bcs !skip_blink+
    lda VIC_FRAME
    sec
    sbc ZP_LAST_FR
    cmp #18
    bcc !skip_blink+
    lda VIC_FRAME
    sta ZP_LAST_FR
    lda ZP_BLINK
    eor #$01
    sta ZP_BLINK
    jsr draw_cursor_slot
!skip_blink:

    jsr poll_key
    bcc game_loop

    // Global shortcuts active in both playing and end-of-game states
    cmp #'Q'
    beq !go_quit+
    cmp #$1B                    // Plain ESC
    beq !go_quit+

    // Branch if game already ended (Won or Lost)
    ldx ZP_STATE
    bne handle_end_key

    // Playing-state keys
    cmp #'N'
    beq !go_menu+
    cmp #$08                    // Backspace
    beq !do_bs+
    cmp #$7F                    // DEL (PuTTY/Unix backspace)
    beq !do_bs+
    cmp #$0D                    // CR (Enter)
    beq !do_enter+
    cmp #$0A                    // LF
    beq !do_enter+

    // Check digit key '1' .. ('0' + ZP_NUM_COLS)
    cmp #'1'
    bcc !cont_loop+
    sec
    sbc #'0'                    // A = 1..9
    cmp ZP_NUM_COLS
    beq !valid_dig+
    bcs !cont_loop+             // Ignore digits > ZP_NUM_COLS
!valid_dig:
    // Only accept if current try is not yet full
    ldx ZP_POS
    cpx ZP_CODE_LEN
    bcs !cont_loop+
    sta guess_buf,x
    pha
    inc ZP_POS
    stz ZP_BLINK
    jsr draw_active_row
    jsr update_status_bar
    pla
    jsr sfx_digit
!cont_loop:
    jmp game_loop

!go_quit:
    jmp do_quit

!go_menu:
    jmp show_menu

!do_bs:
    lda ZP_POS
    beq !cont_loop-             // Already at start of row
    dec ZP_POS
    stz ZP_BLINK
    jsr draw_active_row
    jsr update_status_bar
    jsr sfx_undo
    jmp game_loop

!do_enter:
    lda ZP_POS
    cmp ZP_CODE_LEN
    bcc !cont_loop-             // Must fill all digits first
    jsr submit_guess
    jmp game_loop

// ----------------------------------------------------------------------------
// End-of-Game Key Handler (ZP_STATE != 0)
// ----------------------------------------------------------------------------
handle_end_key:
    cmp #$0D                    // ENTER -> Menu
    beq !end_menu+
    cmp #$0A
    beq !end_menu+
    cmp #' '                    // SPACE -> Menu
    beq !end_menu+
    cmp #'N'                    // N -> Menu
    beq !end_menu+
    cmp #'R'                    // R -> Quick replay same difficulty
    beq !end_replay+
    jmp game_loop

!end_menu:
    jsr sfx_select
    jmp show_menu

!end_replay:
    jsr sfx_select
    jmp start_game

// ============================================================================
// Submit Current Guess, Score It, Draw Result Circles & Check Win / Loss
// ============================================================================
submit_guess:
    // Evaluate guess -> ZP_GREENS, ZP_REDS
    jsr evaluate_guess

    // Draw final locked guess row (clears cursor, dims try number) and results
    jsr draw_completed_row

    // Check for WIN (ZP_GREENS == ZP_CODE_LEN)
    lda ZP_GREENS
    cmp ZP_CODE_LEN
    beq !player_won+

    // Advance to next try
    inc ZP_TRY
    lda ZP_TRY
    cmp #MAX_TRIES
    bcs !player_lost+

    // Prepare next try row
    stz ZP_POS
    stz ZP_BLINK
    jsr draw_header_try
    jsr draw_active_row
    jsr update_status_bar
    jsr sfx_submit
    rts

!player_won:
    lda #$01
    sta ZP_STATE
    jsr reveal_secret_code
    jsr draw_end_badge
    jsr update_status_bar
    jsr sfx_win
    rts

!player_lost:
    lda #$02
    sta ZP_STATE
    jsr reveal_secret_code
    jsr draw_end_badge
    jsr update_status_bar
    jsr sfx_lose
    rts

// ============================================================================
// Mastermind Scoring Algorithm (Handles Arbitrary Duplicates Accurately!)
//   Input:  secret_code[0..CODE_LEN-1], guess_buf[0..CODE_LEN-1]
//   Output: ZP_GREENS = exact matches (correct number & position)
//           ZP_REDS   = color-only matches (correct number, wrong position)
// ============================================================================
evaluate_guess:
    stz ZP_GREENS
    stz ZP_REDS

    // Clear used-slot marker arrays
    ldx ZP_CODE_LEN
    dex
!clr:
    stz sec_used,x
    stz gue_used,x
    dex
    bpl !clr-

    // Pass 1: Count exact matches (Green) and mark both slots consumed
    ldx ZP_CODE_LEN
    dex
!p1:
    lda guess_buf,x
    cmp secret_code,x
    bne !p1_nxt+
    inc ZP_GREENS
    lda #$01
    sta sec_used,x
    sta gue_used,x
!p1_nxt:
    dex
    bpl !p1-

    // Pass 2: For each unmatched guess slot, find first unmatched secret slot
    ldx #$00
!p2_outer:
    lda gue_used,x
    bne !p2_next_i+
    lda guess_buf,x
    sta ZP_TMP0
    ldy #$00
!p2_inner:
    lda sec_used,y
    bne !p2_next_j+
    lda secret_code,y
    cmp ZP_TMP0
    bne !p2_next_j+
    // Match in wrong position (Red)! Consume both slots and stop inner loop
    inc ZP_REDS
    lda #$01
    sta sec_used,y
    sta gue_used,x
    bra !p2_next_i+
!p2_next_j:
    iny
    cpy ZP_CODE_LEN
    bcc !p2_inner-
!p2_next_i:
    inx
    cpx ZP_CODE_LEN
    bcc !p2_outer-
    rts

// ============================================================================
// Random Secret Code Generator (Uniform 1..NUM_COLS, Repeats Allowed)
// ============================================================================
generate_secret:
    ldx #$00
!gs_loop:
    // Step LFSR multiple times for crisp independence between consecutive slots
    jsr next_rng
    jsr next_rng
    and ZP_NUM_MASK             // 0..3 or 0..7 (exact power-of-2 mask, zero bias)
    inc                         // 1..4 or 1..8
    sta secret_code,x
    inx
    cpx ZP_CODE_LEN
    bcc !gs_loop-
    rts

// 16-bit Galois LFSR PRNG (polynomial $B400) -> returns pseudo-random byte in A
next_rng:
    lsr ZP_RNG_H
    ror ZP_RNG_L
    bcc !no_xor+
    lda ZP_RNG_H
    eor #$B4
    sta ZP_RNG_H
!no_xor:
    lda ZP_RNG_L
    rts

// ============================================================================
// Keyboard Polling (Non-blocking; normalizes a-z -> A-Z, filters ANSI arrows)
// Returns: C=1 + key in A, or C=0 if no key available
// ============================================================================
poll_key:
    jsr KRN_CHKKEY
    bcc !pk_none+
    cmp #$1B
    bne !pk_case+
    // Check if ESC starts an ANSI CSI escape sequence (e.g. arrow keys ESC [ A)
    jsr KRN_CHKKEY
    bcc !pk_esc+                // Plain ESC key
    cmp #'['
    bne !pk_none+
    // Consume CSI parameter/final byte until $40-$7E
!pk_csi:
    jsr KRN_CHRIN
    cmp #$40
    bcc !pk_csi-
    cmp #$7F
    bcs !pk_csi-
!pk_none:
    clc
    rts
!pk_esc:
    lda #$1B
    sec
    rts
!pk_case:
    cmp #'a'
    bcc !pk_ok+
    cmp #'z' + 1
    bcs !pk_ok+
    and #$DF                    // Uppercase a-z
!pk_ok:
    sec
    rts

// ============================================================================
// Screen Rendering — Menu Screen
// ============================================================================
draw_menu_screen:
    lda #VIC_CMD_CLS
    sta VIC_CMD

    // Draw outer double-line frame (rows 0..24, cols 0..39)
    lda #COL_FRAME
    sta ZP_ATTR

    // Row 0: ╔══...══╗
    lda #0
    jsr set_row_ptrs
    lda #CH_DTL
    ldy #0
    jsr plot_y
    lda #CH_DHLINE
    ldy #1
!m_top:
    jsr plot_y
    iny
    cpy #39
    bcc !m_top-
    lda #CH_DTR
    jsr plot_y

    // Rows 1..23: ║   ...   ║
    lda #1
    sta ZP_ROW
!m_mid:
    lda ZP_ROW
    jsr set_row_ptrs
    lda #CH_DVLINE
    ldy #0
    jsr plot_y
    ldy #39
    jsr plot_y
    inc ZP_ROW
    lda ZP_ROW
    cmp #24
    bcc !m_mid-

    // Row 24: ╚══...══╝
    lda #24
    jsr set_row_ptrs
    lda #CH_DBL
    ldy #0
    jsr plot_y
    lda #CH_DHLINE
    ldy #1
!m_bot:
    jsr plot_y
    iny
    cpy #39
    bcc !m_bot-
    lda #CH_DBR
    jsr plot_y

    // Horizontal dividers at Row 5 and Row 16
    lda #5
    jsr draw_menu_divider
    lda #16
    jsr draw_menu_divider

    // Title Banner (Rows 2 & 3)
    lda #2
    jsr set_row_ptrs
    lda #COL_YELLOW
    sta ZP_ATTR
    ldy #6
    lda #CH_STAR
    jsr plot_y
    ldy #32
    lda #CH_STAR
    jsr plot_y

    lda #COL_WHITE
    sta ZP_ATTR
    ldx #<str_title
    ldy #>str_title
    lda #9
    jsr draw_str_at

    lda #3
    jsr set_row_ptrs
    lda #COL_CYAN
    sta ZP_ATTR
    ldx #<str_subtitle
    ldy #>str_subtitle
    lda #9
    jsr draw_str_at

    // Difficulty Options (Rows 7..14)
    lda #7
    jsr set_row_ptrs
    lda #COL_LTGREY
    sta ZP_ATTR
    ldx #<str_sel_diff
    ldy #>str_sel_diff
    lda #7
    jsr draw_str_at

    lda #9
    jsr set_row_ptrs
    lda #COL_LTGREEN
    sta ZP_ATTR
    ldx #<str_opt1
    ldy #>str_opt1
    lda #5
    jsr draw_str_at

    lda #10
    jsr set_row_ptrs
    lda #COL_CYAN
    sta ZP_ATTR
    ldx #<str_opt2
    ldy #>str_opt2
    lda #5
    jsr draw_str_at

    lda #11
    jsr set_row_ptrs
    lda #COL_YELLOW
    sta ZP_ATTR
    ldx #<str_opt3
    ldy #>str_opt3
    lda #5
    jsr draw_str_at

    lda #12
    jsr set_row_ptrs
    lda #COL_ORANGE
    sta ZP_ATTR
    ldx #<str_opt4
    ldy #>str_opt4
    lda #5
    jsr draw_str_at

    lda #14
    jsr set_row_ptrs
    lda #COL_LTRED
    sta ZP_ATTR
    ldx #<str_optq
    ldy #>str_optq
    lda #5
    jsr draw_str_at

    // Color Key Showcase (Row 17): "COLOURS:  1  2  3  4  5  6  7  8"
    lda #17
    jsr set_row_ptrs
    lda #COL_LTGREY
    sta ZP_ATTR
    ldx #<str_colours
    ldy #>str_colours
    lda #3
    jsr draw_str_at

    ldx #1                      // Digit 1..8
    ldy #13                     // Start column
!m_cols:
    lda digit_colors,x
    sta ZP_ATTR
    txa
    clc
    adc #'0'
    jsr plot_y
    iny
    iny
    iny
    inx
    cpx #9
    bcc !m_cols-

    // Scoring Legend (Rows 19..22)
    lda #19
    jsr set_row_ptrs
    lda #COL_PEG_G
    sta ZP_ATTR
    ldy #3
    lda #GFX_CIRCLE
    jsr plot_y
    lda #COL_LTGREEN
    sta ZP_ATTR
    ldx #<str_leg_g
    ldy #>str_leg_g
    lda #5
    jsr draw_str_at

    lda #20
    jsr set_row_ptrs
    lda #COL_PEG_R
    sta ZP_ATTR
    ldy #3
    lda #GFX_CIRCLE
    jsr plot_y
    lda #COL_LTRED
    sta ZP_ATTR
    ldx #<str_leg_r
    ldy #>str_leg_r
    lda #5
    jsr draw_str_at

    lda #21
    jsr set_row_ptrs
    lda #COL_MDGREY
    sta ZP_ATTR
    ldx #<str_leg_none
    ldy #>str_leg_none
    lda #3
    jsr draw_str_at

    lda #22
    jsr set_row_ptrs
    lda #COL_WHITE
    sta ZP_ATTR
    ldx #<str_leg_rules
    ldy #>str_leg_rules
    lda #3
    jsr draw_str_at
    rts

// Draw horizontal menu divider ╠═══...═══╣ at row A
draw_menu_divider:
    jsr set_row_ptrs
    lda #COL_FRAME
    sta ZP_ATTR
    lda #CH_DLT
    ldy #0
    jsr plot_y
    lda #CH_DHLINE
    ldy #1
!dmd:
    jsr plot_y
    iny
    cpy #39
    bcc !dmd-
    lda #CH_DRT
    jsr plot_y
    rts

// ============================================================================
// Screen Rendering — 40x25 Game Board (All 20 Tries Visible Simultaneously!)
// ============================================================================
draw_game_board:
    lda #VIC_CMD_CLS
    sta VIC_CMD

    // --- Row 0: Top Title Bar: ╔═ CODEBREAKER ═══ X OF Y ═══ TRY 01 ═╗ ---
    lda #0
    jsr set_row_ptrs
    lda #COL_FRAME
    sta ZP_ATTR
    lda #CH_DTL
    ldy #0
    jsr plot_y
    lda #CH_DHLINE
    ldy #1
!gb_r0:
    jsr plot_y
    iny
    cpy #39
    bcc !gb_r0-
    lda #CH_DTR
    jsr plot_y

    lda #COL_WHITE
    sta ZP_ATTR
    ldx #<str_hdr_title
    ldy #>str_hdr_title
    lda #2
    jsr draw_str_at

    // Difficulty label (" 4 OF 4 ", etc.)
    ldx ZP_DIFF
    lda diff_str_lo,x
    pha
    lda diff_str_hi,x
    tay
    pla
    tax
    lda #COL_CYAN
    sta ZP_ATTR
    lda #18
    jsr draw_str_at

    jsr draw_header_try

    // --- Row 1: Column Headers: ║ NO│ GUESS           │ RESULT  ●G  ●R ║ ---
    lda #1
    jsr set_row_ptrs
    lda #COL_FRAME
    sta ZP_ATTR
    lda #CH_DVLINE
    ldy #0
    jsr plot_y
    ldy #39
    jsr plot_y

    lda #COL_DIV
    sta ZP_ATTR
    lda #CH_VLINE
    ldy #4
    jsr plot_y
    ldy #22
    jsr plot_y

    lda #COL_LTGREY
    sta ZP_ATTR
    ldx #<str_col_no
    ldy #>str_col_no
    lda #2
    jsr draw_str_at
    ldx #<str_col_guess
    ldy #>str_col_guess
    lda #6
    jsr draw_str_at
    ldx #<str_col_res
    ldy #>str_col_res
    lda #24
    jsr draw_str_at

    // Draw Green & Red legend circles right inside Row 1 header!
    lda #COL_PEG_G
    sta ZP_ATTR
    ldy #32
    lda #GFX_CIRCLE
    jsr plot_y
    lda #COL_LTGREEN
    sta ZP_ATTR
    ldy #33
    lda #'G'
    jsr plot_y

    lda #COL_PEG_R
    sta ZP_ATTR
    ldy #36
    lda #GFX_CIRCLE
    jsr plot_y
    lda #COL_LTRED
    sta ZP_ATTR
    ldy #37
    lda #'R'
    jsr plot_y

    // --- Rows 2..21: 20 Try Rows (01..20) with future placeholder dots ---
    stz ZP_TMP1                 // try index 0..19
!gb_try_row:
    lda ZP_TMP1
    clc
    adc #BOARD_ROW0
    jsr set_row_ptrs

    // Outer double borders
    lda #COL_FRAME
    sta ZP_ATTR
    lda #CH_DVLINE
    ldy #0
    jsr plot_y
    ldy #39
    jsr plot_y

    // Inner single vertical dividers
    lda #COL_DIV
    sta ZP_ATTR
    lda #CH_VLINE
    ldy #4
    jsr plot_y
    ldy #22
    jsr plot_y

    // Try number 01..20 (dim grey until active)
    lda #COL_DKGREY
    sta ZP_ATTR
    lda ZP_TMP1
    inc                         // 1..20
    ldy #2
    jsr print_dec2

    // Subtle dot placeholders for each guess column
    lda #COL_DKGREY
    sta ZP_ATTR
    ldx #$00
    ldy #GUESS_COL0
!gb_dots:
    lda #GFX_DOT
    jsr plot_y
    iny
    iny
    inx
    cpx ZP_CODE_LEN
    bcc !gb_dots-

    inc ZP_TMP1
    lda ZP_TMP1
    cmp #MAX_TRIES
    bcc !gb_try_row-

    // --- Row 22: Secret Code Row + Active Color Palette Reference ---
    lda #22
    jsr set_row_ptrs
    lda #COL_FRAME
    sta ZP_ATTR
    lda #CH_DVLINE
    ldy #0
    jsr plot_y
    ldy #39
    jsr plot_y

    lda #COL_DIV
    sta ZP_ATTR
    lda #CH_VLINE
    ldy #4
    jsr plot_y
    ldy #22
    jsr plot_y

    lda #COL_YELLOW
    sta ZP_ATTR
    ldx #<str_key_lbl
    ldy #>str_key_lbl
    lda #1
    jsr draw_str_at

    // Draw hidden padlock icons under each guess slot
    lda #COL_MDGREY
    sta ZP_ATTR
    ldx #$00
    ldy #GUESS_COL0
!gb_locks:
    lda #CH_LOCK
    jsr plot_y
    iny
    iny
    inx
    cpx ZP_CODE_LEN
    bcc !gb_locks-

    // Draw valid number-color legend on right half of Row 22 (cols 24,26,...)
    ldx #1
    ldy #RES_COL0
!gb_palkey:
    lda digit_colors,x
    sta ZP_ATTR
    txa
    clc
    adc #'0'
    jsr plot_y
    iny
    iny
    inx
    txa
    cmp ZP_NUM_COLS
    beq !gb_palkey-
    bcc !gb_palkey-

    // --- Row 23: Bottom Double Frame Border: ╚═══╩══════...══════╩══════...╝ ---
    lda #23
    jsr set_row_ptrs
    lda #COL_FRAME
    sta ZP_ATTR
    lda #CH_DBL
    ldy #0
    jsr plot_y
    lda #CH_DHLINE
    ldy #1
!gb_r23:
    jsr plot_y
    iny
    cpy #39
    bcc !gb_r23-
    lda #CH_DBR
    jsr plot_y

    lda #CH_DBT
    ldy #4
    jsr plot_y
    ldy #22
    jsr plot_y
    rts

// Update " TRY 01 " in Row 0 header
draw_header_try:
    lda #0
    jsr set_row_ptrs
    lda #COL_YELLOW
    sta ZP_ATTR
    ldx #<str_hdr_try
    ldy #>str_hdr_try
    lda #29
    jsr draw_str_at
    lda ZP_TRY
    inc                         // 1..20
    ldy #34
    jsr print_dec2
    rts

// Redraw the active try row (pointer arrow, highlighted try #, digits & cursor)
draw_active_row:
    lda ZP_TRY
    clc
    adc #BOARD_ROW0
    jsr set_row_ptrs

    // Yellow arrow indicator at col 1
    lda #COL_YELLOW
    sta ZP_ATTR
    ldy #1
    lda #CH_ARROW
    jsr plot_y

    // Bright white try number at cols 2..3
    lda #COL_WHITE
    sta ZP_ATTR
    lda ZP_TRY
    inc
    ldy #2
    jsr print_dec2

    // Draw all CODE_LEN guess slots
    ldx #$00
    ldy #GUESS_COL0
!dar_lp:
    cpx ZP_POS
    bcc !dar_dig+
    beq !dar_cur+
    // Unfilled slot after cursor -> hollow peg socket
    lda #COL_DKGREY
    sta ZP_ATTR
    lda #GFX_HOLE
    jsr plot_y
    bra !dar_nxt+
!dar_cur:
    // Current input cursor slot
    lda #COL_YELLOW
    sta ZP_ATTR
    lda #GFX_CURSOR
    jsr plot_y
    bra !dar_nxt+
!dar_dig:
    // Entered guess digit in its distinct vivid color
    lda guess_buf,x
    phx
    tax
    lda digit_colors,x
    sta ZP_ATTR
    txa
    clc
    adc #'0'
    plx
    jsr plot_y
!dar_nxt:
    iny
    iny
    inx
    cpx ZP_CODE_LEN
    bcc !dar_lp-
    rts

// Toggle/redraw just the current blinking cursor slot
draw_cursor_slot:
    lda ZP_TRY
    clc
    adc #BOARD_ROW0
    jsr set_row_ptrs

    // Column = GUESS_COL0 + ZP_POS * 2
    lda ZP_POS
    asl
    clc
    adc #GUESS_COL0
    tay

    lda ZP_BLINK
    bne !dcs_dim+
    lda #COL_YELLOW
    sta ZP_ATTR
    lda #GFX_CURSOR
    jsr plot_y
    rts
!dcs_dim:
    lda #COL_MDGREY
    sta ZP_ATTR
    lda #GFX_HOLE
    jsr plot_y
    rts

// Finalize current try row: clear arrow, dim try #, draw guess & result circles
draw_completed_row:
    lda ZP_TRY
    clc
    adc #BOARD_ROW0
    jsr set_row_ptrs

    // Clear active arrow
    lda #COL_BLACK
    sta ZP_ATTR
    ldy #1
    lda #' '
    jsr plot_y

    // Medium grey try number for completed row
    lda #COL_MDGREY
    sta ZP_ATTR
    lda ZP_TRY
    inc
    ldy #2
    jsr print_dec2

    // Ensure all entered guess digits are drawn cleanly in their colors
    ldx #$00
    ldy #GUESS_COL0
!dcr_dig:
    lda guess_buf,x
    phx
    tax
    lda digit_colors,x
    sta ZP_ATTR
    txa
    clc
    adc #'0'
    plx
    jsr plot_y
    iny
    iny
    inx
    cpx ZP_CODE_LEN
    bcc !dcr_dig-

    // Draw result filled circles on the SAME line: Greens first, then Reds!
    // (Never positional; incorrect guesses get no mark!)
    ldy #RES_COL0

    // Green filled circles (correct color & correct place)
    ldx ZP_GREENS
    beq !dcr_reds+
    lda #COL_PEG_G
    sta ZP_ATTR
!dcr_g:
    lda #GFX_CIRCLE
    jsr plot_y
    iny
    iny
    dex
    bne !dcr_g-

!dcr_reds:
    // Red filled circles (correct color, wrong place)
    ldx ZP_REDS
    beq !dcr_done+
    lda #COL_PEG_R
    sta ZP_ATTR
!dcr_r:
    lda #GFX_CIRCLE
    jsr plot_y
    iny
    iny
    dex
    bne !dcr_r-

!dcr_done:
    rts

// Reveal the secret code on Row 22 directly aligned under the guess columns!
reveal_secret_code:
    lda #22
    jsr set_row_ptrs

    ldx #$00
    ldy #GUESS_COL0
!rsc_lp:
    lda secret_code,x
    phx
    tax
    lda digit_colors,x
    sta ZP_ATTR
    txa
    clc
    adc #'0'
    plx
    jsr plot_y
    iny
    iny
    inx
    cpx ZP_CODE_LEN
    bcc !rsc_lp-
    rts

// Draw WIN / GAME OVER badge on right side of Row 22
draw_end_badge:
    lda #22
    jsr set_row_ptrs

    // Clear right half of Row 22 (cols 23..38)
    lda #COL_BLACK
    sta ZP_ATTR
    lda #' '
    ldy #23
!deb_clr:
    jsr plot_y
    iny
    cpy #39
    bcc !deb_clr-

    lda ZP_STATE
    cmp #$01
    bne !deb_lose+

    // WIN badge: ★ CRACKED! ★
    lda #COL_YELLOW
    sta ZP_ATTR
    ldy #24
    lda #CH_STAR
    jsr plot_y
    ldy #35
    lda #CH_STAR
    jsr plot_y
    lda #COL_LTGREEN
    sta ZP_ATTR
    ldx #<str_badge_win
    ldy #>str_badge_win
    lda #26
    jsr draw_str_at
    rts

!deb_lose:
    lda #COL_RED
    sta ZP_ATTR
    ldx #<str_badge_lose
    ldy #>str_badge_lose
    lda #25
    jsr draw_str_at
    rts

// Update Row 24 status / prompt bar
update_status_bar:
    lda #24
    jsr set_row_ptrs

    // Clear full row 24
    lda #COL_BLACK
    sta ZP_ATTR
    lda #' '
    ldy #0
!usb_clr:
    jsr plot_y
    iny
    cpy #40
    bcc !usb_clr-

    lda ZP_STATE
    cmp #$01
    beq !usb_win+
    cmp #$02
    beq !usb_lose+

    // Playing state: check if ready for ENTER
    lda ZP_POS
    cmp ZP_CODE_LEN
    bcs !usb_enter+

    // Prompt for 1-4 or 1-8 keys
    lda #COL_LTGREY
    sta ZP_ATTR
    lda ZP_NUM_COLS
    cmp #4
    bne !usb_k8+
    ldx #<str_st_play4
    ldy #>str_st_play4
    bra !usb_pr+
!usb_k8:
    ldx #<str_st_play8
    ldy #>str_st_play8
!usb_pr:
    lda #1
    jsr draw_str_at
    rts

!usb_enter:
    lda #COL_YELLOW
    sta ZP_ATTR
    ldx #<str_st_enter
    ldy #>str_st_enter
    lda #1
    jsr draw_str_at
    rts

!usb_win:
    lda #COL_LTGREEN
    sta ZP_ATTR
    ldx #<str_st_win
    ldy #>str_st_win
    lda #1
    jsr draw_str_at
    // Print winning try count (01..20) at col 12
    lda #COL_YELLOW
    sta ZP_ATTR
    lda ZP_TRY
    inc
    ldy #12
    jsr print_dec2
    rts

!usb_lose:
    lda #COL_LTRED
    sta ZP_ATTR
    ldx #<str_st_lose
    ldy #>str_st_lose
    lda #1
    jsr draw_str_at
    rts

// ============================================================================
// Low-Level VIC Screen Helpers
// ============================================================================

// Set ZP_SCR_L/H and ZP_COL_L/H for row A (0..24); preserves Y
set_row_ptrs:
    tax
    lda row_scr_lo,x
    sta ZP_SCR_L
    lda row_scr_hi,x
    sta ZP_SCR_H
    lda row_col_lo,x
    sta ZP_COL_L
    lda row_col_hi,x
    sta ZP_COL_H
    rts

// Plot char A at current row, column Y, using ZP_ATTR; preserves A, X, Y
plot_y:
    sta (ZP_SCR_L),y
    pha
    lda ZP_ATTR
    sta (ZP_COL_L),y
    pla
    rts

// Draw null-terminated string X(lo)/Y(hi) at current row, starting col A, ZP_ATTR
draw_str_at:
    stx ZP_PTR_L
    sty ZP_PTR_H
    sta ZP_COL
    ldy #$00
!dsa_lp:
    lda (ZP_PTR_L),y
    beq !dsa_done+
    phy
    ldy ZP_COL
    sta (ZP_SCR_L),y
    lda ZP_ATTR
    sta (ZP_COL_L),y
    inc ZP_COL
    ply
    iny
    bne !dsa_lp-
!dsa_done:
    rts

// Print 2-digit zero-padded decimal (A = 0..99) at current row, col Y, ZP_ATTR
print_dec2:
    ldx #'0'
!pd_sub:
    cmp #10
    bcc !pd_out+
    sec
    sbc #10
    inx
    bra !pd_sub-
!pd_out:
    pha
    txa
    jsr plot_y
    iny
    pla
    clc
    adc #'0'
    jsr plot_y
    rts

// Hide all 8 VIC hardware sprites cleanly
hide_sprites:
    ldx #$00
!hs_lp:
    stz VIC_SPRITES + SPR_FLAGS,x
    txa
    clc
    adc #$08
    tax
    cpx #$40
    bcc !hs_lp-
    rts

// ============================================================================
// Optional MOS 6581 SID Sound Effects ($4800-$4818; harmless if SID disabled)
// ============================================================================
sid_init:
    jsr sid_silence
    lda #$0B                    // Moderate volume (11/15)
    sta SID_MODE_VOL
    // Set Voice 3 to Noise silently so SID_OSC3 provides extra hardware entropy
    lda #$FF
    sta SID_V3_FREQH
    lda #$80                    // Noise waveform, gate off (still oscillates)
    sta SID_V3_CTRL
    rts

sid_silence:
    stz SID_V1_CTRL
    stz SID_V2_CTRL
    stz SID_V3_CTRL
    stz SID_MODE_VOL
    rts

// Play a short triangle/pulse tone on Voice 1: A = freq hi, X = freq lo, Y = frames
sid_tone:
    stx SID_V1_FREQL
    sta SID_V1_FREQH
    lda #$08                    // Pulse width ~50%
    sta SID_V1_PWH
    stz SID_V1_PWL
    lda #$05                    // Fast attack, short decay
    sta SID_V1_AD
    lda #$64                    // Medium sustain, quick release
    sta SID_V1_SR
    lda #$11                    // Triangle wave + Gate ON
    sta SID_V1_CTRL
!st_wait:
    jsr KRN_VIC_VSYNC
    dey
    bne !st_wait-
    lda #$10                    // Gate OFF (release)
    sta SID_V1_CTRL
    rts

// Digit press blip (A = 1..8)
sfx_digit:
    tax
    lda note_hi_tbl,x
    pha
    lda note_lo_tbl,x
    tax
    pla
    ldy #2
    jmp sid_tone

// Menu selection chime
sfx_select:
    lda #$22
    ldx #$4B
    ldy #3
    jmp sid_tone

// Backspace / undo tick
sfx_undo:
    lda #$0E
    ldx #$00
    ldy #2
    jmp sid_tone

// Guess submitted sound (brighter if any greens!)
sfx_submit:
    lda ZP_GREENS
    beq !ss_low+
    lda #$2C
    ldx #$00
    ldy #3
    jsr sid_tone
    lda #$36
    ldx #$00
    ldy #3
    jmp sid_tone
!ss_low:
    lda #$16
    ldx #$00
    ldy #3
    jmp sid_tone

// Win fanfare (C5 - E5 - G5 - C6)
sfx_win:
    lda #$22; ldx #$4B; ldy #4; jsr sid_tone
    lda #$2B; ldx #$34; ldy #4; jsr sid_tone
    lda #$33; ldx #$61; ldy #4; jsr sid_tone
    lda #$44; ldx #$96; ldy #10; jmp sid_tone

// Loss descending tones (G4 - E4 - C4)
sfx_lose:
    lda #$19; ldx #$B0; ldy #6; jsr sid_tone
    lda #$15; ldx #$9A; ldy #6; jsr sid_tone
    lda #$11; ldx #$25; ldy #12; jmp sid_tone

// ============================================================================
// Tables, Custom GFX Bitmaps, Palette & Strings
// ============================================================================

// Fast VIC row start address lookup tables (rows 0..24, stride = 40)
row_scr_lo: .fill 25, <(VIC_SCREEN + i * 40)
row_scr_hi: .fill 25, >(VIC_SCREEN + i * 40)
row_col_lo: .fill 25, <(VIC_COLOR + i * 40)
row_col_hi: .fill 25, >(VIC_COLOR + i * 40)

// Difficulty parameters (0=4of4, 1=8of4, 2=4of8, 3=8of8)
diff_len_tbl:  .byte 4, 8, 4, 8
diff_cols_tbl: .byte 4, 4, 8, 8
diff_str_lo:   .byte <str_d0, <str_d1, <str_d2, <str_d3
diff_str_hi:   .byte >str_d0, >str_d1, >str_d2, >str_d3

// Distinct high-contrast colors for numbers 1..8 (index 0 unused)
digit_colors:
    .byte COL_WHITE             // 0 (unused)
    .byte COL_RED               // 1: Bright Red
    .byte COL_GREEN             // 2: Bright Green
    .byte COL_LTBLUE            // 3: Sky Blue
    .byte COL_YELLOW            // 4: Bright Yellow
    .byte COL_CYAN              // 5: Electric Cyan
    .byte COL_PURPLE            // 6: Bright Purple/Magenta
    .byte COL_ORANGE            // 7: Vivid Orange
    .byte COL_WHITE             // 8: Pure White

// Musical scale frequencies (C4..C5) for digit keys 1..8 (SID 1 MHz clock)
note_lo_tbl: .byte $00, $25, $37, $9A, $C8, $B0, $CF, $96, $4B
note_hi_tbl: .byte $00, $11, $13, $15, $16, $19, $1C, $20, $22

// Vivid 16-color RGB888 palette (saved/restored cleanly on exit)
game_palette:
    .byte $00, $00, $00         //  0: Black (board background)
    .byte $FF, $FF, $FF         //  1: White (digit 8)
    .byte $FF, $34, $34         //  2: Vivid Red (digit 1 & Red result circle)
    .byte $28, $F0, $F0         //  3: Electric Cyan (digit 5)
    .byte $DF, $50, $FF         //  4: Bright Purple (digit 6)
    .byte $28, $E0, $50         //  5: Rich Green (digit 2)
    .byte $18, $28, $68         //  6: Deep Royal Blue (screen border)
    .byte $FF, $EC, $30         //  7: Bright Yellow (digit 4)
    .byte $FF, $88, $18         //  8: Vivid Orange (digit 7)
    .byte $66, $44, $22         //  9: Brown
    .byte $FF, $78, $90         // 10: Light Red / Coral
    .byte $40, $46, $56         // 11: Dark Grey (peg holes & dots)
    .byte $80, $86, $98         // 12: Medium Grey (completed try numbers)
    .byte $40, $FF, $66         // 13: Neon Green (Green result circle)
    .byte $50, $94, $FF         // 14: Sky Blue (digit 3 & frame border)
    .byte $C8, $CE, $DC         // 15: Light Grey (UI text)

// Custom 8x8 GFX character bitmaps ($80-$83 -> uploaded to VIC_CHARRAM $4C00)
custom_glyphs:
    // $80 GFX_CIRCLE: 6x6 centered filled circle (clean gap between rows!)
    .byte %00000000
    .byte %00111100
    .byte %01111110
    .byte %01111110
    .byte %01111110
    .byte %01111110
    .byte %00111100
    .byte %00000000

    // $81 GFX_HOLE: hollow circular peg socket
    .byte %00000000
    .byte %00111100
    .byte %01000010
    .byte %01000010
    .byte %01000010
    .byte %01000010
    .byte %00111100
    .byte %00000000

    // $82 GFX_CURSOR: active input cursor socket (ring + center dot)
    .byte %00000000
    .byte %00111100
    .byte %01000010
    .byte %01011010
    .byte %01011010
    .byte %01000010
    .byte %00111100
    .byte %00000000

    // $83 GFX_DOT: subtle 2x2 center placeholder dot for future try rows
    .byte %00000000
    .byte %00000000
    .byte %00000000
    .byte %00011000
    .byte %00011000
    .byte %00000000
    .byte %00000000
    .byte %00000000

// Menu & UI Strings
str_title:      .text "C O D E B R E A K E R"
                .byte 0
str_subtitle:   .text "65C02 MASTERMIND GAME"
                .byte 0
str_sel_diff:   .text "SELECT DIFFICULTY LEVEL:"
                .byte 0
str_opt1:       .text "[1] EASY   : 4 OF 4  (1-4)"
                .byte 0
str_opt2:       .text "[2] MEDIUM : 8 OF 4  (1-4)"
                .byte 0
str_opt3:       .text "[3] HARD   : 4 OF 8  (1-8)"
                .byte 0
str_opt4:       .text "[4] EXPERT : 8 OF 8  (1-8)"
                .byte 0
str_optq:       .text "[Q] QUIT TO MONITOR"
                .byte 0
str_colours:    .text "COLOURS:"
                .byte 0
str_leg_g:      .text "= RIGHT COLOUR, RIGHT PLACE (G)"
                .byte 0
str_leg_r:      .text "= RIGHT COLOUR, WRONG PLACE (R)"
                .byte 0
str_leg_none:   .text "(NO MARK FOR AN INCORRECT GUESS)"
                .byte 0
str_leg_rules:  .text "20 TRYS TO CRACK - REPEATS ALLOWED"
                .byte 0

str_hdr_title:  .text " CODEBREAKER "
                .byte 0
str_d0:         .text " 4 OF 4 "
                .byte 0
str_d1:         .text " 8 OF 4 "
                .byte 0
str_d2:         .text " 4 OF 8 "
                .byte 0
str_d3:         .text " 8 OF 8 "
                .byte 0
str_hdr_try:    .text " TRY 01 "
                .byte 0

str_col_no:     .text "NO"
                .byte 0
str_col_guess:  .text "GUESS"
                .byte 0
str_col_res:    .text "RESULT"
                .byte 0
str_key_lbl:    .text "KEY"
                .byte 0

str_badge_win:  .text "CRACKED!"
                .byte 0
str_badge_lose: .text "GAME OVER!"
                .byte 0

str_st_play4:   .text "[1-4]NUM [BS]UNDO [N]EW [Q]UIT"
                .byte 0
str_st_play8:   .text "[1-8]NUM [BS]UNDO [N]EW [Q]UIT"
                .byte 0
str_st_enter:   .text "PRESS [ENTER] TO CHECK   ([BS] UNDO)"
                .byte 0
str_st_win:     .text "CRACKED IN 00 TRYS! [ENT]MENU [R]EPLAY"
                .byte 0
str_st_lose:    .text "OUT OF TRYS! CODE SHOWN [ENT]MENU [R]"
                .byte 0

str_ser_start:  .byte $0D, $0A
                .text "CODEBREAKER ($0300) - PLAY ON VIC SCREEN"
                .byte $0D, $0A
                .text "KEYS: 1-8 GUESS, BS UNDO, ENTER CHECK, N NEW, Q QUIT"
                .byte $0D, $0A, 0

str_ser_bye:    .byte $0D, $0A
                .text "CODEBREAKER EXITED."
                .byte $0D, $0A, 0

// ============================================================================
// Runtime RAM Buffers (Unemitted BSS right after program end in User RAM)
// ============================================================================
bss_start:
.label secret_code = bss_start + 0      // 8 bytes: generated secret code (1..8)
.label guess_buf   = bss_start + 8      // 8 bytes: current try's guess (1..8)
.label sec_used    = bss_start + 16     // 8 bytes: scoring scratch (secret flags)
.label gue_used    = bss_start + 24     // 8 bytes: scoring scratch (guess flags)
.label sav_zp      = bss_start + 32     // 32 bytes: saved Zero Page $20-$3F
.label sav_ctrl    = bss_start + 64     // 1 byte: saved VIC_CTRL
.label sav_border  = bss_start + 65     // 1 byte: saved VIC_BORDER
.label sav_bg      = bss_start + 66     // 1 byte: saved VIC_BGCOL
.label sav_fg      = bss_start + 67     // 1 byte: saved VIC_FGCOL
.label sav_palette = bss_start + 68     // 48 bytes: saved VIC_PALETTE ($4910-$493F)
