// ============================================================================
// vt100_hw.asm — Standalone ROM-Independent Hardware & VT100 Library (65C02)
// ============================================================================
// Zero ROM / KERNAL calls! Accesses hardware directly so programs run on any
// Ben Eater 65C02 computer regardless of ROM build.
//
// Hardware Registers:
//   - 6551 ACIA ($5000-$5003): VT100 / ANSI Serial Console I/O
//   - 6522 VIA  ($6000-$600F): HD44780 16x2 LCD + Timer 1 PRNG entropy
//   - 6581 SID  ($4800-$481C): Optional SFX + OSC3 PRNG entropy (safe if absent)
//
// Zero Page Reserved by Library: $20-$27 (8 bytes; caller saves/restores $20-$4F)
// ============================================================================

#importonce
.cpu _65c02

// ----------------------------------------------------------------------------
// Direct Hardware Register Addresses (No ROM dependencies!)
// ----------------------------------------------------------------------------
.const HW_ACIA_DATA   = $5000   // R = RX byte, W = TX byte
.const HW_ACIA_STAT   = $5001   // b3 = RDRF (RX ready), b4 = TDRE (TX empty)
.const HW_ACIA_CMD    = $5002
.const HW_ACIA_CTRL   = $5003
.const HW_ACIA_RDRF   = $08
.const HW_ACIA_TDRE   = $10

.const HW_VIA_ORB     = $6000   // Port B (LCD D0-D7)
.const HW_VIA_ORA     = $6001   // Port A (with handshake)
.const HW_VIA_DDRB    = $6002
.const HW_VIA_DDRA    = $6003
.const HW_VIA_T1CL    = $6004   // Timer 1 Counter Lo (entropy)
.const HW_VIA_T1CH    = $6005   // Timer 1 Counter Hi (entropy)
.const HW_VIA_ORA_NH  = $600F   // Port A (no handshake; PA5=RS, PA6=RW, PA7=E)
.const HW_LCD_RS      = $20
.const HW_LCD_E       = $80

.const HW_SID_BASE    = $4800   // Optional MOS 6581/8580 SID
.const HW_SID_V1_FL   = $4800
.const HW_SID_V1_FH   = $4801
.const HW_SID_V1_CTRL = $4804
.const HW_SID_V1_AD   = $4805
.const HW_SID_V1_SR   = $4806
.const HW_SID_VOL     = $4818
.const HW_SID_OSC3    = $481B   // Voice 3 oscillator (hardware RNG if present)

// Translated Virtual Key Codes returned by hw_poll_key / hw_wait_key
.const KEY_UP         = $81
.const KEY_DN         = $82
.const KEY_LT         = $83
.const KEY_RT         = $84

// Standard ANSI SGR Color Codes (Foreground 30-37, 90-97; Background 40-47, 100-107)
.const ANSI_RESET     = 0
.const ANSI_BOLD      = 1
.const ANSI_REV       = 7
.const ANSI_FG_BLK    = 30
.const ANSI_FG_RED    = 31
.const ANSI_FG_GRN    = 32
.const ANSI_FG_YEL    = 33
.const ANSI_FG_BLU    = 34
.const ANSI_FG_MAG    = 35
.const ANSI_FG_CYN    = 36
.const ANSI_FG_WHT    = 37
.const ANSI_FG_GRY    = 90
.const ANSI_FG_BRED   = 91
.const ANSI_FG_BGRN   = 92
.const ANSI_FG_BYEL   = 93
.const ANSI_FG_BBLU   = 94
.const ANSI_FG_BMAG   = 95
.const ANSI_FG_BCYN   = 96
.const ANSI_FG_BWHT   = 97

.const ANSI_BG_BLK    = 40
.const ANSI_BG_RED    = 41
.const ANSI_BG_GRN    = 42
.const ANSI_BG_YEL    = 43
.const ANSI_BG_BLU    = 44
.const ANSI_BG_MAG    = 45
.const ANSI_BG_CYN    = 46
.const ANSI_BG_WHT    = 47
.const ANSI_BG_GRY    = 100
.const ANSI_BG_BRED   = 101
.const ANSI_BG_BGRN   = 102
.const ANSI_BG_BYEL   = 103
.const ANSI_BG_BBLU   = 104
.const ANSI_BG_BMAG   = 105
.const ANSI_BG_BCYN   = 106
.const ANSI_BG_BWHT   = 107

// ----------------------------------------------------------------------------
// Library Zero-Page Scratch ($20-$27)
// ----------------------------------------------------------------------------
.label HW_PTR_L       = $20
.label HW_PTR_H       = $21
.label HW_RNG_L       = $22
.label HW_RNG_H       = $23
.label HW_TMP0        = $24
.label HW_TMP1        = $25
.label HW_DEC_L       = $26
.label HW_DEC_H       = $27

// ----------------------------------------------------------------------------
// Reusable BASIC Loader Stub Macro ($0301 -> 10 CALL 781 -> code at $030D)
// ----------------------------------------------------------------------------
.macro BasicLoaderStub() {
    basic_stub:
        .word !next_line+       // $0301-$0302: Pointer to next BASIC line ($030B)
        .word 10                // $0303-$0304: BASIC line number 10
        .byte $C5               // $0305:       CALL token
        .text " 781"            // $0306-$0309: ASCII decimal start ($030D = 781)
        .byte $00               // $030A:       End of BASIC line
    !next_line:
        .word $0000             // $030B-$030C: End of BASIC program
}

// ----------------------------------------------------------------------------
// Zero-Page Save / Restore ($20-$4F -> 48-byte buffer at X(lo)/Y(hi))
// ----------------------------------------------------------------------------
hw_save_zp:
    stx hsz_st+1
    sty hsz_st+2
    ldx #$2F
!hsz_lp:
    lda $20,x
hsz_st:
    sta $FFFF,x
    dex
    bpl !hsz_lp-
    rts

hw_rest_zp:
    stx hrz_ld+1
    sty hrz_ld+2
    ldx #$2F
!hrz_lp:
hrz_ld:
    lda $FFFF,x
    sta $20,x
    dex
    bpl !hrz_lp-
    rts

// ----------------------------------------------------------------------------
// 6551 ACIA Direct Serial I/O
// ----------------------------------------------------------------------------
// Send byte A to ACIA (preserves A, X, Y)
hw_putc:
    pha
!hpc_w:
    lda HW_ACIA_STAT
    and #HW_ACIA_TDRE
    beq !hpc_w-
    pla
    sta HW_ACIA_DATA
    rts

// Send CR+LF
hw_crlf:
    lda #$0D
    jsr hw_putc
    lda #$0A
    jmp hw_putc

// Print null-terminated string at X(lo)/Y(hi)
hw_puts:
    stx HW_PTR_L
    sty HW_PTR_H
    ldy #$00
!hps_lp:
    lda (HW_PTR_L),y
    beq !hps_dn+
    jsr hw_putc
    iny
    bne !hps_lp-
    inc HW_PTR_H
    bra !hps_lp-
!hps_dn:
    rts

// Print unsigned byte A (0..255) as decimal without leading zeros (clobbers A, X)
hw_put_u8:
    sta HW_TMP0
    ldx #$00                    // Non-zero flag
    lda HW_TMP0
    cmp #100
    bcc !pu8_t+
    ldx #'0'
!pu8_h:
    cmp #100
    bcc !pu8_ho+
    sec
    sbc #100
    inx
    bra !pu8_h-
!pu8_ho:
    pha
    txa
    jsr hw_putc
    pla
    ldx #$01                    // Printed hundreds -> must print tens
!pu8_t:
    stx HW_TMP1
    ldx #'0'
!pu8_tl:
    cmp #10
    bcc !pu8_to+
    sec
    sbc #10
    inx
    bra !pu8_tl-
!pu8_to:
    pha
    cpx #'0'
    bne !pu8_pt+
    lda HW_TMP1
    beq !pu8_o+
!pu8_pt:
    txa
    jsr hw_putc
!pu8_o:
    pla
    clc
    adc #'0'
    jmp hw_putc

// Print A (0..99) as 2-digit zero-padded decimal
hw_put_dec2:
    ldx #'0'
!pd2_l:
    cmp #10
    bcc !pd2_o+
    sec
    sbc #10
    inx
    bra !pd2_l-
!pd2_o:
    pha
    txa
    jsr hw_putc
    pla
    clc
    adc #'0'
    jmp hw_putc

// Print 16-bit HW_DEC_L/H (0..65535) right-aligned in 5 chars (space-padded)
// Entry hw_put_u16 prints without leading spaces; hw_put_u16_5 pads to 5 chars.
hw_put_u16_5:
    lda #$01
    bra !pu16_go+
hw_put_u16:
    lda #$00
!pu16_go:
    sta HW_TMP0                 // b0 = pad with spaces
    stz HW_TMP1                 // Non-zero digit printed yet?
    ldy #$00
!pu16_d:
    ldx #'0'
!pu16_s:
    lda HW_DEC_L
    sec
    sbc hw_dec16_lo,y
    pha
    lda HW_DEC_H
    sbc hw_dec16_hi,y
    bcc !pu16_nx+
    sta HW_DEC_H
    pla
    sta HW_DEC_L
    inx
    bra !pu16_s-
!pu16_nx:
    pla
    cpy #$04                    // Last digit (ones): always print!
    beq !pu16_pr+
    cpx #'0'
    bne !pu16_nz+
    lda HW_TMP1
    bne !pu16_pr+
    lda HW_TMP0
    beq !pu16_sk+
    lda #' '
    jsr hw_putc
    bra !pu16_sk+
!pu16_nz:
    inc HW_TMP1
!pu16_pr:
    txa
    jsr hw_putc
!pu16_sk:
    iny
    cpy #$05
    bcc !pu16_d-
    rts

hw_dec16_lo: .byte <10000, <1000, <100, <10, <1
hw_dec16_hi: .byte >10000, >1000, >100, >10, >1

// Non-blocking ACIA key poll: returns C=1 + key in A (Arrows=$81..$84, a-z->A-Z)
hw_poll_key:
    lda HW_ACIA_STAT
    and #HW_ACIA_RDRF
    beq !hpk_no+
    lda HW_ACIA_DATA
    cmp #$1B                    // ESC?
    bne !hpk_uc+
    // Small spin to detect VT100 escape sequence (ESC [ A/B/C/D)
    ldx #$40
!hpk_es:
    lda HW_ACIA_STAT
    and #HW_ACIA_RDRF
    bne !hpk_got2+
    dex
    bne !hpk_es-
    lda #$1B                    // Plain ESC
    sec
    rts
!hpk_got2:
    lda HW_ACIA_DATA
    cmp #'['
    bne !hpk_no+
    // Wait for final arrow byte
!hpk_w3:
    lda HW_ACIA_STAT
    and #HW_ACIA_RDRF
    beq !hpk_w3-
    lda HW_ACIA_DATA
    cmp #'A'; beq !hpk_u+
    cmp #'B'; beq !hpk_d+
    cmp #'C'; beq !hpk_r+
    cmp #'D'; beq !hpk_l+
!hpk_no:
    clc
    rts
!hpk_u: lda #KEY_UP; sec; rts
!hpk_d: lda #KEY_DN; sec; rts
!hpk_l: lda #KEY_LT; sec; rts
!hpk_r: lda #KEY_RT; sec; rts
!hpk_uc:
    cmp #'a'
    bcc !hpk_ok+
    cmp #('z' + 1)
    bcs !hpk_ok+
    and #$DF
!hpk_ok:
    sec
    rts

// Blocking key read that continuously stirs the PRNG while waiting for user input
hw_wait_key:
    jsr hw_rand
    jsr hw_poll_key
    bcc hw_wait_key
    rts

// ----------------------------------------------------------------------------
// VT100 / ANSI Terminal Control Subroutines
// ----------------------------------------------------------------------------
hw_vt_cls:
    ldx #<hw_str_cls
    ldy #>hw_str_cls
    jmp hw_puts

hw_vt_hide_cur:
    ldx #<hw_str_cur_off
    ldy #>hw_str_cur_off
    jmp hw_puts

hw_vt_show_cur:
    ldx #<hw_str_cur_on
    ldy #>hw_str_cur_on
    jmp hw_puts

hw_vt_reset:
    ldx #<hw_str_reset
    ldy #>hw_str_reset
    jmp hw_puts

// Position VT100 cursor at 1-based Row Y, Col X -> ESC[<Y>;<X>H
hw_vt_goto:
    phx
    phy
    lda #$1B; jsr hw_putc
    lda #'['; jsr hw_putc
    pla                         // Y = row
    jsr hw_put_u8
    lda #';'; jsr hw_putc
    pla                         // X = col
    jsr hw_put_u8
    lda #'H'
    jmp hw_putc

// Set single ANSI SGR attribute A -> ESC[<A>m
hw_vt_sgr:
    pha
    lda #$1B; jsr hw_putc
    lda #'['; jsr hw_putc
    pla
    jsr hw_put_u8
    lda #'m'
    jmp hw_putc

// Set Foreground A + Background X -> ESC[<A>;<X>m
hw_vt_fg_bg:
    phx
    pha
    lda #$1B; jsr hw_putc
    lda #'['; jsr hw_putc
    pla
    jsr hw_put_u8
    lda #';'; jsr hw_putc
    pla
    jsr hw_put_u8
    lda #'m'
    jmp hw_putc

hw_str_cls:     .byte $1B; .text "[0m"; .byte $1B; .text "[2J"; .byte $1B; .text "[H"; .byte 0
hw_str_cur_off: .byte $1B; .text "[?25l"; .byte 0
hw_str_cur_on:  .byte $1B; .text "[?25h"; .byte 0
hw_str_reset:   .byte $1B; .text "[0m"; .byte 0

// ----------------------------------------------------------------------------
// 16-bit Galois LFSR PRNG (Guaranteed Non-Zero, Hardware-Seeded)
// ----------------------------------------------------------------------------
hw_rng_seed:
    lda HW_VIA_T1CL
    eor HW_SID_OSC3
    eor #$5A
    ora #$01                    // Guarantee non-zero
    sta HW_RNG_L
    lda HW_VIA_T1CH
    eor #$A5
    sta HW_RNG_H
    rts

// Advance 16-bit Galois LFSR by 8 fresh bits -> uncorrelated random byte in A (preserves X, Y)
hw_rand:
    phx
    ldx #$08
!hr_lp:
    lsr HW_RNG_H
    ror HW_RNG_L
    bcc !hr_nx+
    lda HW_RNG_H
    eor #$B4                    // Polynomial $B400 (maximal 65535-period LFSR)
    sta HW_RNG_H
!hr_nx:
    dex
    bne !hr_lp-
    plx
    lda HW_RNG_L
    rts

// ----------------------------------------------------------------------------
// HD44780 16x2 LCD Direct Driver (VIA Port B + PA5/PA7, preserves PA0-PA4!)
// ----------------------------------------------------------------------------
hw_lcd_init:
    lda #$FF
    sta HW_VIA_DDRB
    lda HW_VIA_DDRA
    ora #$E0
    sta HW_VIA_DDRA
    lda #$38; jsr hw_lcd_cmd    // 8-bit, 2-line, 5x8 font
    lda #$0C; jsr hw_lcd_cmd    // Display ON, cursor OFF
    lda #$06; jsr hw_lcd_cmd    // Auto-increment
hw_lcd_clear:
    lda #$01
hw_lcd_cmd:
    pha
    sta HW_VIA_ORB
    lda HW_VIA_ORA_NH
    and #$1F
    sta HW_VIA_ORA_NH
    ora #HW_LCD_E
    sta HW_VIA_ORA_NH
    and #$1F
    sta HW_VIA_ORA_NH
    pla
    rts

hw_lcd_putc:
    pha
    sta HW_VIA_ORB
    lda HW_VIA_ORA_NH
    and #$1F
    ora #HW_LCD_RS
    sta HW_VIA_ORA_NH
    ora #HW_LCD_E
    sta HW_VIA_ORA_NH
    and #$3F
    sta HW_VIA_ORA_NH
    pla
    rts

// Position LCD cursor: X = col (0..15), Y = row (0..1)
hw_lcd_goto:
    txa
    and #$0F
    cpy #$00
    beq !hlg0+
    ora #$40
!hlg0:
    ora #$80
    jmp hw_lcd_cmd

// Print null-terminated string at X(lo)/Y(hi) to LCD (max 16 chars)
hw_lcd_puts:
    stx HW_PTR_L
    sty HW_PTR_H
    ldy #$00
!hlps_l:
    lda (HW_PTR_L),y
    beq !hlps_d+
    jsr hw_lcd_putc
    iny
    cpy #16
    bcc !hlps_l-
!hlps_d:
    rts

hw_lcd_dec2:
    ldx #'0'
!hld2_l:
    cmp #10
    bcc !hld2_o+
    sec
    sbc #10
    inx
    bra !hld2_l-
!hld2_o:
    pha
    txa
    jsr hw_lcd_putc
    pla
    clc
    adc #'0'
    jmp hw_lcd_putc

// ----------------------------------------------------------------------------
// Optional 6581 SID Sound Effects (Self-Contained, Safe if SID Absent)
// ----------------------------------------------------------------------------
hw_sid_init:
    jsr hw_sid_silence
    lda #$0F
    sta HW_SID_VOL
    rts

hw_sid_silence:
    ldx #$18
!hss_l:
    stz HW_SID_BASE,x
    dex
    bpl !hss_l-
    rts

// Play short SID chirp: A = freq_hi, X = waveform ($11=tri, $21=saw, $41=pls)
hw_sfx_tone:
    stz HW_SID_V1_FL
    sta HW_SID_V1_FH
    lda #$04; sta HW_SID_V1_AD
    lda #$04; sta HW_SID_V1_SR
    txa
    and #$FE
    sta HW_SID_V1_CTRL          // Ensure clean rising gate edge
    stx HW_SID_V1_CTRL          // Gate ON (ADSR decays cleanly to 0!)
    rts

hw_sfx_click:
    lda #$22; ldx #$11; jmp hw_sfx_tone
hw_sfx_good:
    lda #$34; ldx #$11; jmp hw_sfx_tone
hw_sfx_bad:
    lda #$07; ldx #$21; jmp hw_sfx_tone
