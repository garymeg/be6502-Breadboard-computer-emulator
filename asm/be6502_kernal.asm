// ============================================================================
// be6502 KERNAL & Hardware Definitions for KickAssembler
// ============================================================================
// Usage in your own KickAssembler program:
//
//   #import "be6502_kernal.asm"
//   * = USER_RAM "Main"
//   main:
//       jsr KRN_LCD_INIT
//       :LcdPrintStr(msg)
//       :PrintStr(msg)
//       jsr KRN_PUTCRLF
//       rts                     // Returns cleanly to Monitor when run via G 0300
//   msg:
//       .text "HELLO BE6502!"
//       .byte 0
// ============================================================================

#importonce
.cpu _65c02

// ----------------------------------------------------------------------------
// Memory Map Constants
// ----------------------------------------------------------------------------
.const ZP_START        = $0000  // Zero Page ($0000-$00FF; KERNAL preserves $F8-$FF)
.const STACK_START     = $0100  // Hardware Stack ($0100-$01FF)
.const MON_SCRATCH     = $0200  // Monitor / KERNAL Page 2 workspace ($0200-$02FF)
.const USER_RAM        = $0300  // Free User RAM ($0300-$3FFF, ~15.25 KB)
.const RAM_END         = $3FFF

.const BASIC_START     = $8000  // Microsoft BASIC cold start
.const MON_START       = $C000  // Action Replay 65C02 Monitor
.const KERNAL_START    = $E000  // be6502 KERNAL implementation

// ----------------------------------------------------------------------------
// Optional BE6502 VIC / CRTC Video Chip ($4000-$47FF, $4900-$497F, $4C00-$4FFF)
// ----------------------------------------------------------------------------
.const VIC_SCREEN      = $4000  // 40x25 Screen RAM ($4000-$43E7; bit7=0 ROM, 1 RAM)
.const VIC_COLOR       = $4400  // 40x25 Color RAM  ($4400-$47E7; lo=FG, hi=BG)
.const VIC_CTRL        = $4900  // b0=EN, b1=2x(29x19), b2=VBL_IRQ, b3=CUR_EN, b4=BLINK, b5=MIRROR_SER
.const VIC_BORDER      = $4901  // Border color index (0..15)
.const VIC_BGCOL       = $4902  // Default background / clear color (0..15)
.const VIC_STATUS      = $4903  // R: b7=VBLANK IRQ (read clears), b0=in VBLANK
.const VIC_FRAME       = $4904  // R: Free-running frame counter (0..255)
.const VIC_CUR_X       = $4905  // Hardware cursor X (0..39)
.const VIC_CUR_Y       = $4906  // Hardware cursor Y (0..24)
.const VIC_CMD         = $4907  // W: 1=CLS, 2=SCROLL, 3=ROM_HI, 4=ROM_LO, 5=INV_LO, 6=REDRAW
.const VIC_FGCOL       = $4908  // Default foreground color (0..15)
.const VIC_PUTCH       = $4909  // W: Print ASCII char at (CUR_X, CUR_Y) w/ wrap & scroll
.const VIC_PALETTE     = $4910  // 16 x 3B RGB888 palette ($4910-$493F)
.const VIC_SPRITES     = $4940  // 8 x 8B hardware sprites ($4940-$497F)
.const VIC_CHARRAM     = $4C00  // Custom Charset RAM ($4C00-$4FFF; 128 x 8B, $80-$FF)

// ----------------------------------------------------------------------------
// Optional MOS 6581 / 8580 SID Sound Chip ($4800-$481F, exact Ben Eater addr)
// ----------------------------------------------------------------------------
.const SID_BASE        = $4800
.const SID_V1_FREQL    = $4800  // Voice 1 Freq Lo
.const SID_V1_FREQH    = $4801  // Voice 1 Freq Hi
.const SID_V1_PWL      = $4802  // Voice 1 Pulse Width Lo
.const SID_V1_PWH      = $4803  // Voice 1 Pulse Width Hi (bits 3..0)
.const SID_V1_CTRL     = $4804  // b0=GATE, b1=SYNC, b2=RING, b3=TEST, b4=TRI, b5=SAW, b6=PLS, b7=NOISE
.const SID_V1_AD       = $4805  // Attack (hi) / Decay (lo)
.const SID_V1_SR       = $4806  // Sustain (hi) / Release (lo)
.const SID_V2_FREQL    = $4807
.const SID_V2_FREQH    = $4808
.const SID_V2_PWL      = $4809
.const SID_V2_PWH      = $480A
.const SID_V2_CTRL     = $480B
.const SID_V2_AD       = $480C
.const SID_V2_SR       = $480D
.const SID_V3_FREQL    = $480E
.const SID_V3_FREQH    = $480F
.const SID_V3_PWL      = $4810
.const SID_V3_PWH      = $4811
.const SID_V3_CTRL     = $4812
.const SID_V3_AD       = $4813
.const SID_V3_SR       = $4814
.const SID_FC_LO       = $4815  // Filter Cutoff Lo (bits 2..0)
.const SID_FC_HI       = $4816  // Filter Cutoff Hi (bits 10..3)
.const SID_RES_FILT    = $4817  // Resonance (hi) | Filt Route (b0=V1, b1=V2, b2=V3, b3=Ext)
.const SID_MODE_VOL    = $4818  // b0-3=Master Vol, b4=LP, b5=BP, b6=HP, b7=3OFF
.const SID_POTX        = $4819  // R: Paddle X ($FF)
.const SID_POTY        = $481A  // R: Paddle Y ($FF)
.const SID_OSC3        = $481B  // R: Voice 3 Oscillator upper 8 bits (Hardware RNG!)
.const SID_ENV3        = $481C  // R: Voice 3 Envelope level (0..255)

// VIC Sprite field offsets (add to VIC_SPRITES + sprite_index * 8)
.const SPR_X_LO        = 0
.const SPR_X_HI        = 1
.const SPR_Y           = 2
.const SPR_GLYPH       = 3      // $00-$7F ROM or $80-$FF Custom Charset RAM
.const SPR_COLOR       = 4      // Foreground color (0..15; 0 pixels transparent)
.const SPR_FLAGS       = 5      // b0=EN, b1=2x, b2=FLIP_H, b3=FLIP_V

// VIC_CMD command values
.const VIC_CMD_CLS     = $01
.const VIC_CMD_SCROLL  = $02
.const VIC_CMD_ROM_HI  = $03    // Copy default upper-128 graphics ROM -> $4C00-$4FFF
.const VIC_CMD_ROM_LO  = $04    // Copy lower-128 ASCII ROM -> $4C00-$4FFF
.const VIC_CMD_INV_LO  = $05    // Copy inverted lower-128 ASCII ROM -> $4C00-$4FFF
.const VIC_CMD_REDRAW  = $06

// Classic Commodore 64 default palette indices
.const COL_BLACK       = 0
.const COL_WHITE       = 1
.const COL_RED         = 2
.const COL_CYAN        = 3
.const COL_PURPLE      = 4
.const COL_GREEN       = 5
.const COL_BLUE        = 6
.const COL_YELLOW      = 7
.const COL_ORANGE      = 8
.const COL_BROWN       = 9
.const COL_LTRED       = 10
.const COL_DKGREY      = 11
.const COL_MDGREY      = 12
.const COL_LTGREEN     = 13
.const COL_LTBLUE      = 14
.const COL_LTGREY      = 15

// ----------------------------------------------------------------------------
// 6551 ACIA (UART) Hardware Registers ($5000-$5FFF, mirrored every 4 bytes)
// ----------------------------------------------------------------------------
.const ACIA_DATA       = $5000  // Read = RX byte, Write = TX byte
.const ACIA_STATUS     = $5001  // Read = Status (clears IRQ), Write = Soft Reset
.const ACIA_CMD        = $5002  // Command Register (Bit 1: 0=RX IRQ on, 1=off)
.const ACIA_CTRL       = $5003  // Control Register

.const ACIA_RDRF       = $08    // Bit 3: Receive Data Register Full
.const ACIA_TDRE       = $10    // Bit 4: Transmit Data Register Empty
.const ACIA_IRQ        = $80    // Bit 7: Interrupt Request occurred

// ----------------------------------------------------------------------------
// 6522 VIA Hardware Registers ($6000-$7FFF, mirrored every 16 bytes)
// ----------------------------------------------------------------------------
.const VIA_ORB         = $6000  // Port B Output/Input (LCD D0-D7)
.const VIA_ORA         = $6001  // Port A Output/Input (with CA1/CA2 handshake)
.const VIA_DDRB        = $6002  // Data Direction B
.const VIA_DDRA        = $6003  // Data Direction A
.const VIA_T1CL        = $6004  // Timer 1 Counter Low (R) / Latch Low (W)
.const VIA_T1CH        = $6005  // Timer 1 Counter High (W loads & starts)
.const VIA_T1LL        = $6006  // Timer 1 Latch Low
.const VIA_T1LH        = $6007  // Timer 1 Latch High
.const VIA_T2CL        = $6008  // Timer 2 Counter Low (R) / Latch Low (W)
.const VIA_T2CH        = $6009  // Timer 2 Counter High (W loads & starts)
.const VIA_SR          = $600A  // Shift Register
.const VIA_ACR         = $600B  // Auxiliary Control Register
.const VIA_PCR         = $600C  // Peripheral Control Register
.const VIA_IFR         = $600D  // Interrupt Flag Register
.const VIA_IER         = $600E  // Interrupt Enable Register
.const VIA_ORA_NH      = $600F  // Port A Output/Input (no handshake)

// VIA Port A bit assignments
.const TAPE_MOTOR      = $01    // PA0 (out): 1 = motor ON, 0 = stop & auto-rewind
.const TAPE_WRITE      = $02    // PA1 (out): rising edge writes pulse to .tap
.const TAPE_REC        = $04    // PA2 (out): 1 = record, 0 = playback
.const TAPE_SENSE      = $08    // PA3 (in) : 0 = tape ready, 1 = no tape / EOT
.const LCD_RS          = $20    // PA5 (out): LCD Register Select (0=cmd, 1=data)
.const LCD_RW          = $40    // PA6 (out): LCD Read/Write
.const LCD_E           = $80    // PA7 (out): LCD Enable strobe

// ----------------------------------------------------------------------------
// Fixed KERNAL Jump Table ($FFAE-$FFF5)
// All public routines preserve Zero Page $F8-$FF automatically.
// ----------------------------------------------------------------------------
.const KRN_VIC_CLS     = $FFAE  // Clear VIC screen & home cursor
.const KRN_VIC_PLOT    = $FFB1  // Plot char A, color Y at (col=X, row=K_VIC_ROW)
.const KRN_VIC_SPRITE  = $FFB4  // Configure sprite X (0..7) from K_SPR_XL..FLG
.const KRN_VIC_VSYNC   = $FFB7  // Wait for next VIC VBLANK frame ($4904 change)
.const KRN_RAND16      = $FFBA  // 16-bit Galois LFSR PRNG -> random byte in A
.const KRN_CRC16       = $FFBD  // CRC-16-CCITT over [K_START..K_END] -> A(lo), X(hi)
.const KRN_LCD_INIT    = $FFC0  // Init 16x2 HD44780 LCD (8-bit, 2-line, clear)
.const KRN_LCD_CMD     = $FFC3  // Send LCD command byte in A
.const KRN_CHKKEY      = $FFC6  // Non-blocking ACIA key check: C=1 + A, else C=0
.const KRN_PUTSTR      = $FFC9  // Print null-term string at X(lo)/Y(hi) to ACIA
.const KRN_PUTHEX      = $FFCC  // Print A as 2 uppercase hex digits to ACIA
.const KRN_CHRIN       = $FFCF  // Blocking read char from ACIA -> A
.const KRN_CHROUT      = $FFD2  // Write char in A to ACIA
.const KRN_TAPE_LOAD   = $FFD5  // Load from virtual tape (C=0 OK, C=1 error)
.const KRN_TAPE_SAVE   = $FFD8  // Save [K_START..K_END] to virtual tape
.const KRN_TAPE_VERIFY = $FFDB  // Verify virtual tape vs RAM (C=0 OK, C=1 error)
.const KRN_PUTCRLF     = $FFDE  // Print CR + LF to ACIA
.const KRN_LCD_PUTCH   = $FFE1  // Print ASCII char in A to HD44780 LCD
.const KRN_LCD_PUTSTR  = $FFE4  // Print null-term string at X(lo)/Y(hi) to LCD
.const KRN_LCD_CLEAR   = $FFE7  // Clear LCD and home cursor
.const KRN_LCD_GOTO    = $FFEA  // Set LCD cursor: X=col (0..15), Y=row (0..1)
.const KRN_BASIC_LOAD  = $FFED  // Microsoft BASIC LOAD entry
.const KRN_BASIC_SAVE  = $FFF0  // Microsoft BASIC SAVE entry
.const KRN_MONITOR     = $FFF3  // Warm entry to Action Replay Monitor

// ----------------------------------------------------------------------------
// KERNAL Shared VIC / Math / Tape Parameters ($02B6-$02EF)
// ----------------------------------------------------------------------------
.const K_SPR_XL        = $02B6  // Sprite X low
.const K_SPR_XH        = $02B7  // Sprite X high (bit 0)
.const K_SPR_Y         = $02B8  // Sprite Y
.const K_SPR_CH        = $02B9  // Sprite glyph ($00-$FF)
.const K_SPR_COL       = $02BA  // Sprite color (0..15)
.const K_SPR_FLG       = $02BB  // Sprite flags (b0=EN, b1=2x, b2=FH, b3=FV)
.const K_VIC_ROW       = $02BC  // Row (0..24) for KRN_VIC_PLOT
.const K_RNG_L         = $02BE  // 16-bit PRNG state low
.const K_RNG_H         = $02BF  // 16-bit PRNG state high
.const K_START_L       = $02C0  // Start addr lo (SAVE in / LOAD override or out)
.const K_START_H       = $02C1  // Start addr hi
.const K_END_L         = $02C2  // Inclusive end addr lo (SAVE in / LOAD out)
.const K_END_H         = $02C3  // Inclusive end addr hi
.const K_FTYPE         = $02C4  // File type: K_FTYPE_BIN or K_FTYPE_BASIC
.const K_FLAGS         = $02C5  // Bit 0: override load addr; Bit 1: verify mode
.const K_ERR           = $02C6  // Last tape status/error code
.const K_LEN_L         = $02C7  // Byte length lo
.const K_LEN_H         = $02C8  // Byte length hi
.const K_HDR_TYPE      = $02C9  // Readback: file type from tape header
.const K_HDR_ST_L      = $02CA  // Readback: saved start addr lo
.const K_HDR_ST_H      = $02CB  // Readback: saved start addr hi
.const K_HDR_LN_L      = $02CC  // Readback: saved length lo
.const K_HDR_LN_H      = $02CD  // Readback: saved length hi
.const K_NAME          = $02D0  // 16-byte null-padded filename to write ($02D0-$02DF)
.const K_HDR_NAME      = $02E0  // 16-byte null-term filename read back ($02E0-$02EF)

// File types, flags, and error codes
.const K_FTYPE_BIN     = $01
.const K_FTYPE_BASIC   = $02

.const K_FLG_OVERRIDE  = $01    // Load to K_START instead of header's address
.const K_FLG_VERIFY    = $02    // Compare tape against RAM without writing

.const K_ERR_OK        = $00
.const K_ERR_NOTAPE    = $01    // No tape loaded / PA3 high
.const K_ERR_SYNC      = $02    // Sync lost or unexpected end-of-tape
.const K_ERR_CRC       = $03    // Header or data checksum mismatch
.const K_ERR_VERIFY    = $04    // RAM differs from tape during verify

// ----------------------------------------------------------------------------
// Convenience Macros
// ----------------------------------------------------------------------------

// Print a null-terminated string to ACIA serial terminal
.macro PrintStr(addr) {
    ldx #<addr
    ldy #>addr
    jsr KRN_PUTSTR
}

// Print a null-terminated string to the HD44780 LCD
.macro LcdPrintStr(addr) {
    ldx #<addr
    ldy #>addr
    jsr KRN_LCD_PUTSTR
}

// Move HD44780 LCD cursor to (col 0..15, row 0..1)
.macro LcdGoto(col, row) {
    ldx #col
    ldy #row
    jsr KRN_LCD_GOTO
}

// Save inclusive memory range [startAddr..endAddr] to virtual tape as BIN
.macro TapeSave(startAddr, endAddr) {
    lda #<startAddr
    sta K_START_L
    lda #>startAddr
    sta K_START_H
    lda #<endAddr
    sta K_END_L
    lda #>endAddr
    sta K_END_H
    lda #K_FTYPE_BIN
    sta K_FTYPE
    jsr KRN_TAPE_SAVE
}

// Load from virtual tape into its original saved address (C=1 on error)
.macro TapeLoadAuto() {
    stz K_FLAGS
    jsr KRN_TAPE_LOAD
}

// Load from virtual tape into a specific target address (C=1 on error)
.macro TapeLoadAt(destAddr) {
    lda #<destAddr
    sta K_START_L
    lda #>destAddr
    sta K_START_H
    lda #K_FLG_OVERRIDE
    sta K_FLAGS
    jsr KRN_TAPE_LOAD
}
