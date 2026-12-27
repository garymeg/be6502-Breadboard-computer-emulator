.file [name="%o.bin", type="bin", segments="ROM"]

.segmentdef ROM [min=$8000, max=$ffff, fill, fillByte=$ea]
.segment ROM
.encoding "ascii"

// ============================================================================
// BE6502 BBC LOGO V1.1 (Standalone 32 KB ROM for Ben Eater 6502 + VIC + SID)
// ============================================================================
// Serial Console (ACIA $5000): Interactive BBC Logo "? " prompt & output
// VIC Video Display ($4000)  : True 320x200 16-color Hi-Res Bitmap + Sprite 0
// MOS 6581 SID ($4800)       : BEEP / TONE sound effects
// HD44780 LCD ($6000)        : Live Turtle telemetry (X, Y, Heading, Pen)
//
// Controls:
//   Type commands in either window; press Ctrl+C, ESC, or F9 (NMI) to break.
//   Type HELP for command list, or DEMO for a 320x200 rainbow turtle showcase!
// ============================================================================

// --- Hardware Registers ---
.const VIC_SCREEN = $4000       // $4000-$43E7: 40x25 Screen RAM
.const VIC_COLOR  = $4400       // $4400-$47E7: 40x25 Color RAM
.const VIC_CTRL   = $4900       // b0=EN b1=2X b2=IRQ b3=CUR b4=BLINK b5=MIR b6=HIRES
.const VIC_BORDER = $4901
.const VIC_BGCOL  = $4902
.const VIC_STATUS = $4903
.const VIC_FRAME  = $4904
.const VIC_CMD    = $4907       // $01=Clear, $07=Clear HiRes, $08=Recolor BG
.const VIC_GFX_XL = $490A       // Hi-Res X low byte (0..255)
.const VIC_GFX_XH = $490B       // Hi-Res X high bit (0..1 -> 0..319)
.const VIC_GFX_Y  = $490C       // Hi-Res Y (0..199)
.const VIC_GFX_PX = $490D       // Hi-Res Pixel color R/W (0..15)
.const VIC_GFX_CT = $490E       // Hi-Res auto-increment control (0=none)
.const VIC_SPR0   = $4940       // Sprite 0: Xlo, Xhi, Y, Glyph, Color, Flags
.const VIC_CHR    = $4C00       // $4C00-$4FFF: Custom Charset RAM ($80-$FF)

.const SID_BASE   = $4800       // MOS 6581/8580 SID ($4800-$481F)
.const SID_V1_FL  = $4800
.const SID_V1_FH  = $4801
.const SID_V1_PWL = $4802
.const SID_V1_PWH = $4803
.const SID_V1_CTL = $4804
.const SID_V1_AD  = $4805
.const SID_V1_SR  = $4806
.const SID_VOL    = $4818

.const ACIA_DATA  = $5000
.const ACIA_STAT  = $5001
.const ACIA_CMD   = $5002
.const ACIA_CTRL  = $5003

.const VIA_PORTB  = $6000
.const VIA_PORTA  = $6001
.const VIA_DDRB   = $6002
.const VIA_DDRA   = $6003
.const LCD_E      = %10000000   // PA7
.const LCD_RW     = %01000000   // PA6
.const LCD_RS     = %00100000   // PA5

// --- Zero Page ($00-$7F) ---
.const IP_L       = $00         // Current execution text pointer
.const IP_H       = $01
.const PTR_L      = $02         // General pointer 1
.const PTR_H      = $03
.const PTR2_L     = $04         // General pointer 2
.const PTR2_H     = $05
.const SCR_L      = $06         // VIC Screen RAM pointer
.const SCR_H      = $07
.const COL_L      = $08         // VIC Color RAM pointer
.const COL_H      = $09

.const A_L        = $0A         // 16-bit signed accumulator A
.const A_H        = $0B
.const B_L        = $0C         // 16-bit signed operand B
.const B_H        = $0D
.const C_L        = $0E         // 16-bit scratch C
.const C_H        = $0F
.const D_L        = $10         // 16-bit scratch D
.const D_H        = $11
.const SIGN_TMP   = $12
.const TMP1       = $13
.const TMP2       = $14
.const TMP3       = $15
.const TMP4       = $16

// Turtle state (320x200 Hi-Res fixed point: X = 16.8 in 0..319, Y = 8.8 in 0..199)
// Center = (160.5, 100.5) -> TX_F=$80, TX_L=$A0, TX_H=$00, TY_F=$80, TY_L=$64
.const TX_F       = $20         // Fractional X (0..255)
.const TX_L       = $21         // Integer X lo (0..255)
.const TX_H       = $22         // Integer X hi (0..1; signed during wrap checks)
.const TY_F       = $23         // Fractional Y (0..255)
.const TY_L       = $24         // Integer Y (0..199)
.const THEAD_L    = $25         // Heading 0..359 degrees (0 = North, clockwise)
.const THEAD_H    = $26
.const DX_L       = $27         // Step delta X (signed 8.8 + sign ext DX_S)
.const DX_H       = $28
.const DX_S       = $29
.const DY_L       = $2A         // Step delta Y (signed 8.8 + sign ext DY_S)
.const DY_H       = $2B
.const DY_S       = $2C
.const PEN_STATE  = $2D         // 0=Up, 1=Down, 2=Erase
.const PEN_COL    = $2E         // 0..15
.const BG_COL     = $2F         // 0..15

// Interpreter runtime state
.const ERR_FLAG   = $30         // Nonzero = error occurred
.const STOP_FLAG  = $31         // Nonzero = STOP executed in procedure
.const BRK_FLAG   = $32         // Set by NMI (F9) to break loops
.const REP_DEPTH  = $33         // Active REPEAT nesting depth (0..7)
.const CALL_DEPTH = $34         // Active TO procedure call depth (0..15)
.const VAR_COUNT  = $35         // Active variable slots (0..47)
.const PROC_END_L = $36         // End of procedure heap ($0800..$3EFF)
.const PROC_END_H = $37
.const RNG_L      = $38         // 16-bit LFSR PRNG seed
.const RNG_H      = $39
.const TOK_LEN    = $3A
.const IN_LEN     = $3B
.const ARG_CNT    = $3C         // Temp argument count
.const CUR_PROC_L = $3D         // Found procedure record pointer
.const CUR_PROC_H = $3E
.const CMD_IDX    = $3F

// 16-bit Bresenham line drawing scratch + display flags
.const L_X0_L     = $40
.const L_X0_H     = $41
.const L_Y0       = $42
.const L_X1_L     = $43
.const L_X1_H     = $44
.const L_Y1       = $45
.const L_DX_L     = $46
.const L_DX_H     = $47
.const L_DY       = $48
.const L_SX_L     = $49
.const L_SX_H     = $4A
.const L_SY       = $4B
.const L_ERR_L    = $4C
.const L_ERR_H    = $4D
.const STEP_L     = $4E
.const STEP_H     = $4F
.const BORDER_COL = $50         // 0..15
.const TURTLE_VIS = $51         // 0=Hidden, 1=Visible
.const WRAP_MODE  = $52         // 1=Wrap, 0=Fence
.const UNGET_CH   = $53         // 1-byte type-ahead buffer so CHKBRK never drops pasted chars

// --- RAM Layout ($0200-$3FFF) ---
.const LINEBUF    = $0200       // 256 B: Serial input line buffer
.const TOKBUF     = $0300       //  64 B: Current uppercased token
.const NAMEBUF    = $0340       //  32 B: Temp procedure/variable name
.const ARGBUF     = $0360       //  32 B: Temp evaluated args (up to 4 x 2B) + scratch
.const REP_STACK  = $0380       // 128 B: 8 REPEAT frames x 16 B
                                //   +0..1 rem, +2..3 iter, +4..5 body, +6..7 after
.const CALL_STACK = $0400       // 256 B: 16 call frames x 16 B
                                //   +0..1 saved IP, +2 saved VAR_COUNT, +3 saved REP_DEPTH
.const VAR_TABLE  = $0500       // 768 B: 48 variables x 16 B
                                //   +0..11 uppercase name (NUL-term), +12..13 value
.const PROC_MEM   = $0800       // ~13.7 KB: User procedure heap ($0800-$3EFF)
.const PROC_LIMIT = $3E00       // Safe upper limit for procedure definitions

.const MAX_REP    = 8
.const MAX_CALL   = 16
.const MAX_VARS   = 48
.const MAX_PARAMS = 4

// ============================================================================
// COLD START & INITIALIZATION
// ============================================================================
.pc=$8000 "BBC Logo ROM"

COLD_START:
        sei
        cld
        ldx #$ff
        txs

        // Clear zero page $00-$7F
        lda #$00
        tax
!clr_zp:
        sta $00,x
        inx
        cpx #$80
        bne !clr_zp-

        // Seed 16-bit PRNG
        lda #$a5
        sta RNG_L
        lda #$5a
        sta RNG_H

        // Empty procedure heap ($0800)
        lda #<PROC_MEM
        sta PROC_END_L
        lda #>PROC_MEM
        sta PROC_END_H
        lda #$00
        sta PROC_MEM
        sta PROC_MEM+1

        jsr ACIA_INIT
        jsr SID_SILENCE
        jsr LCD_INIT
        jsr VIC_INIT

        // Startup chime on SID
        lda #<3700
        ldx #>3700
        ldy #6
        jsr SID_BEEP_FREQ
        lda #<5550
        ldx #>5550
        ldy #8
        jsr SID_BEEP_FREQ

        // Clear Serial Console (VT100) and print BBC Logo banner
        lda #<STR_BANNER
        ldx #>STR_BANNER
        jsr PRINT_STR

// ============================================================================
// MAIN REPL LOOP
// ============================================================================
MAIN_LOOP:
        lda #$00
        sta ERR_FLAG
        sta STOP_FLAG
        sta BRK_FLAG
        sta REP_DEPTH
        sta CALL_DEPTH

        jsr LCD_UPDATE_STATUS

        lda #'?'
        jsr CHROUT
        lda #' '
        jsr CHROUT

        jsr READLINE
        lda LINEBUF
        beq MAIN_LOOP

        lda #<LINEBUF
        sta IP_L
        lda #>LINEBUF
        sta IP_H
        jsr EXEC_STREAM
        jmp MAIN_LOOP

// ============================================================================
// ACIA 6551 SERIAL I/O
// ============================================================================
ACIA_INIT:
        lda #$00
        sta ACIA_STAT           // Programmed reset
        lda #$0b                // No parity, no echo, no RX IRQ, DTR/RTS on
        sta ACIA_CMD
        lda #$1f                // 19200 baud, 8N1, internal clock
        sta ACIA_CTRL
        rts

CHROUT:
        pha
!wait_tx:
        lda ACIA_STAT
        and #$10
        beq !wait_tx-
        pla
        sta ACIA_DATA
        rts

CHRIN:
        lda UNGET_CH
        beq !wait_rx+
        ldx #$00
        stx UNGET_CH
        rts
!wait_rx:
        lda ACIA_STAT
        and #$08
        beq !wait_rx-
        lda ACIA_DATA
        rts

// Check for Break (F9 NMI, Ctrl+C, or ESC). Returns C=1 if aborted.
// Any non-break character read from ACIA is saved in UNGET_CH so pasted lines
// never lose their first character!
CHKBRK:
        lda BRK_FLAG
        bne !do_brk+
        lda UNGET_CH
        bne !no_brk+            // Already holding a normal type-ahead char
        lda ACIA_STAT
        and #$08
        beq !no_brk+
        lda ACIA_DATA
        cmp #$03                // Ctrl+C
        beq !do_brk+
        cmp #$1b                // ESC
        beq !do_brk+
        sta UNGET_CH            // Preserve pasted/type-ahead char for next CHRIN!
!no_brk:
        clc
        rts
!do_brk:
        lda #$00
        sta BRK_FLAG
        sta UNGET_CH
        lda #$01
        sta ERR_FLAG
        lda #<STR_STOPPED
        ldx #>STR_STOPPED
        jsr PRINT_STR
        sec
        rts

PRINT_CRLF:
        lda #$0d
        jsr CHROUT
        lda #$0a
        jmp CHROUT

// Print NUL-terminated string at A (lo), X (hi)
PRINT_STR:
        sta PTR_L
        stx PTR_H
        ldy #$00
!ps_lp:
        lda (PTR_L),y
        beq !ps_done+
        jsr CHROUT
        iny
        bne !ps_lp-
        inc PTR_H
        jmp !ps_lp-
!ps_done:
        rts

// Read a line into LINEBUF ($0200), echo to serial, handle backspace
READLINE:
        ldx #$00
!rl_lp:
        jsr CHRIN
        cmp #$0d                // CR finishes line
        beq !rl_done+
        cmp #$0a                // Ignore LF
        beq !rl_lp-
        cmp #$08                // Backspace
        beq !rl_bs+
        cmp #$7f                // Delete
        beq !rl_bs+
        cmp #$03                // Ctrl+C cancels line
        beq !rl_cancel+
        cmp #$20
        bcc !rl_lp-
        cmp #$7f
        bcs !rl_lp-
        cpx #250
        bcs !rl_lp-
        sta LINEBUF,x
        inx
        jsr CHROUT
        jmp !rl_lp-
!rl_bs:
        cpx #$00
        beq !rl_lp-
        dex
        lda #$08
        jsr CHROUT
        lda #' '
        jsr CHROUT
        lda #$08
        jsr CHROUT
        jmp !rl_lp-
!rl_cancel:
        lda #$00
        sta LINEBUF
        jsr PRINT_CRLF
        rts
!rl_done:
        lda #$00
        sta LINEBUF,x
        stx IN_LEN
        jsr PRINT_CRLF
        rts

// Print signed 16-bit number in A_L/A_H
PRINT_DEC16:
        lda A_H
        bpl !pd_pos+
        lda #'-'
        jsr CHROUT
        jsr NEG16_A
!pd_pos:
        // Convert unsigned 16-bit A_L/A_H to decimal via repeated subtraction
        lda #$00
        sta TMP3                // Leading-zero flag
        ldx #$00
!pd_digit:
        lda #$00
        sta TMP4                // Digit count
!pd_sub:
        lda A_L
        sec
        sbc DEC_TBL_LO,x
        sta TMP1
        lda A_H
        sbc DEC_TBL_HI,x
        bcc !pd_emit+
        sta A_H
        lda TMP1
        sta A_L
        inc TMP4
        jmp !pd_sub-
!pd_emit:
        lda TMP4
        bne !pd_out+
        lda TMP3
        bne !pd_out+
        cpx #$04                // Always emit units digit
        bne !pd_next+
!pd_out:
        lda #$01
        sta TMP3
        lda TMP4
        ora #'0'
        jsr CHROUT
!pd_next:
        inx
        cpx #$05
        bne !pd_digit-
        rts

DEC_TBL_LO: .byte <10000, <1000, <100, <10, <1
DEC_TBL_HI: .byte >10000, >1000, >100, >10, >1

// ============================================================================
// MOS 6581 SID SOUND HELPERS ($4800-$481F)
// ============================================================================
SID_SILENCE:
        ldx #$18
        lda #$00
!ss_lp:
        sta SID_BASE,x
        dex
        bpl !ss_lp-
        rts

// Play pulse note: A=freq_lo, X=freq_hi, Y=duration in 60Hz frames
SID_BEEP_FREQ:
        sta SID_V1_FL
        stx SID_V1_FH
        lda #$00
        sta SID_V1_PWL
        lda #$08
        sta SID_V1_PWH          // 50% duty cycle square wave
        lda #$09                // Fast attack, short decay
        sta SID_V1_AD
        lda #$a4                // Sustain 10, release 4
        sta SID_V1_SR
        lda #$0c                // Master volume 12
        sta SID_VOL
        lda #$41                // Pulse + Gate ON
        sta SID_V1_CTL
        tya
        jsr WAIT_FRAMES_A
        lda #$40                // Gate OFF (release)
        sta SID_V1_CTL
        rts

// Wait A video frames (60 Hz VSYNC via VIC_FRAME)
WAIT_FRAMES_A:
        tax
        beq !wf_done+
!wf_lp:
        lda VIC_FRAME
!wf_spin:
        cmp VIC_FRAME
        beq !wf_spin-
        dex
        bne !wf_lp-
!wf_done:
        rts

// ============================================================================
// HD44780 LCD LIVE TELEMETRY (8-bit VIA: PB0-7 Data, PA7=E, PA6=RW, PA5=RS)
// ============================================================================
LCD_INIT:
        lda #$ff
        sta VIA_DDRB
        lda #$e0
        sta VIA_DDRA
        lda #%00111000          // 8-bit, 2-line, 5x8
        jsr LCD_CMD
        lda #%00001100          // Display on, cursor off
        jsr LCD_CMD
        lda #%00000110          // Entry mode: increment
        jsr LCD_CMD
        lda #%00000001          // Clear display
        jmp LCD_CMD

LCD_CMD:
        sta VIA_PORTB
        lda #$00
        sta VIA_PORTA
        lda #LCD_E
        sta VIA_PORTA
        lda #$00
        sta VIA_PORTA
        rts

LCD_DATA:
        sta VIA_PORTB
        lda #LCD_RS
        sta VIA_PORTA
        lda #(LCD_RS | LCD_E)
        sta VIA_PORTA
        lda #LCD_RS
        sta VIA_PORTA
        rts

// Print NUL-terminated string at A(lo), X(hi) to LCD
LCD_PRINT_STR:
        sta PTR_L
        stx PTR_H
        ldy #$00
!lps_lp:
        lda (PTR_L),y
        beq !lps_done+
        jsr LCD_DATA
        iny
        bne !lps_lp-
!lps_done:
        rts

// Print unsigned 2-digit or 3-digit value in A to LCD (TMP1=0 -> 2 digits, 1 -> 3 digits)
LCD_PRINT_NUM:
        sta TMP2
        lda TMP1
        beq !lpn_tens+
        ldx #'0'
!lpn_100:
        lda TMP2
        cmp #100
        bcc !lpn_100d+
        sec
        sbc #100
        sta TMP2
        inx
        jmp !lpn_100-
!lpn_100d:
        txa
        jsr LCD_DATA
!lpn_tens:
        ldx #'0'
!lpn_10:
        lda TMP2
        cmp #10
        bcc !lpn_10d+
        sec
        sbc #10
        sta TMP2
        inx
        jmp !lpn_10-
!lpn_10d:
        txa
        jsr LCD_DATA
        lda TMP2
        ora #'0'
        jmp LCD_DATA

// Update LCD with live Turtle coordinates, heading, pen & color
LCD_UPDATE_STATUS:
        // Line 1 ($80): "BBC LOGO  H:000 "
        lda #$80
        jsr LCD_CMD
        lda #<STR_LCD_L1
        ldx #>STR_LCD_L1
        jsr LCD_PRINT_STR
        // Print 3-digit heading (0..359)
        lda THEAD_L
        sta A_L
        lda THEAD_H
        sta A_H
        ldx #'0'
!lh_100:
        lda A_L
        sec
        sbc #100
        sta TMP1
        lda A_H
        sbc #0
        bcc !lh_100d+
        sta A_H
        lda TMP1
        sta A_L
        inx
        jmp !lh_100-
!lh_100d:
        txa
        jsr LCD_DATA
        lda #$00
        sta TMP1
        lda A_L
        jsr LCD_PRINT_NUM
        lda #' '
        jsr LCD_DATA

        // Line 2 ($C0): "X:+000Y:+000C:01" (exact 16 chars for 320x200 coords)
        lda #$c0
        jsr LCD_CMD
        lda #'X'
        jsr LCD_DATA
        lda #':'
        jsr LCD_DATA
        // Signed Logo X = TX - 160 (-160..+159)
        lda TX_L
        sec
        sbc #160
        sta A_L
        lda TX_H
        sbc #0
        sta A_H
        bpl !lx_pos+
        jsr NEG16_A
        lda #'-'
        jmp !lx_sgn+
!lx_pos:
        lda #'+'
!lx_sgn:
        jsr LCD_DATA
        lda #$01
        sta TMP1                // 3 digits (000..160)
        lda A_L
        jsr LCD_PRINT_NUM

        lda #'Y'
        jsr LCD_DATA
        lda #':'
        jsr LCD_DATA
        // Signed Logo Y = 100 - TY_L (-99..+100)
        lda #100
        sec
        sbc TY_L
        sta A_L
        lda #0
        sbc #0
        sta A_H
        bpl !ly_pos+
        jsr NEG16_A
        lda #'-'
        jmp !ly_sgn+
!ly_pos:
        lda #'+'
!ly_sgn:
        jsr LCD_DATA
        lda #$01
        sta TMP1                // 3 digits (000..100)
        lda A_L
        jsr LCD_PRINT_NUM

        lda PEN_STATE
        beq !lp_up+
        cmp #$02
        beq !lp_er+
        lda #'C'
        jmp !lp_ch+
!lp_up:
        lda #'U'
        jmp !lp_ch+
!lp_er:
        lda #'E'
!lp_ch:
        jsr LCD_DATA
        lda #':'
        jsr LCD_DATA
        lda #$00
        sta TMP1
        lda PEN_COL
        jmp LCD_PRINT_NUM

// ============================================================================
// VIC 320x200 16-COLOR HI-RES TURTLE GRAPHICS ENGINE + SPRITE 0 TURTLE
// ============================================================================
VIC_INIT:
        // Display ON + Hi-Res 320x200 16-color Bitmap Mode ($41), cursor OFF, mirror OFF
        lda #$41
        sta VIC_CTRL
        lda #$00
        sta VIC_GFX_CT          // Manual X/Y addressing
        lda #$06                // Blue border
        sta BORDER_COL
        sta VIC_BORDER
        lda #$00                // Black background
        sta BG_COL
        sta VIC_BGCOL
        lda #$01                // White pen
        sta PEN_COL
        lda #$01                // Pen down, turtle visible, wrap mode ON
        sta PEN_STATE
        sta TURTLE_VIS
        sta WRAP_MODE

        // Install 8 directional turtle glyphs into Custom Charset RAM ($90-$97 -> $4C80-$4CBF)
        ldx #$00
!cp_spr:
        lda TURTLE_GLYPHS,x
        sta VIC_CHR + ($90 - $80) * 8,x
        inx
        cpx #64
        bne !cp_spr-

        // Disable sprites 1..7
        ldx #8
        lda #$00
!clr_sp:
        sta VIC_SPR0,x
        inx
        cpx #64
        bne !clr_sp-

        jmp DO_CS

// Clear 320x200 Hi-Res canvas to BG_COL without moving turtle
DO_CLEAN:
        lda BG_COL
        sta VIC_BGCOL
        lda #$01                // VIC CMD_CLEAR (clears 320x200 bitmap in Hi-Res mode)
        sta VIC_CMD
        rts

// Clear screen AND reset turtle to center (0, 0) = pixel (160.5, 100.5), heading 0 (North)
DO_CS:
        jsr DO_CLEAN
        lda #$80                // .5 sub-pixel centering
        sta TX_F
        sta TY_F
        lda #160
        sta TX_L
        lda #0
        sta TX_H
        lda #100
        sta TY_L
        lda #$00
        sta THEAD_L
        sta THEAD_H
        jmp UPDATE_TURTLE_SPRITE

// Update Hardware Sprite 0 to sit centered on current 320x200 turtle pixel & heading
UPDATE_TURTLE_SPRITE:
        // Sprite X = TX - 4 (clamped to 0..312)
        lda TX_L
        sec
        sbc #$04
        sta TMP1
        lda TX_H
        sbc #$00
        sta TMP2
        bpl !ux_chkhi+
        lda #$00
        sta TMP1
        sta TMP2
        jmp !ux_st+
!ux_chkhi:
        beq !ux_st+             // hi == 0 -> always <= 255
        lda TMP1
        cmp #(312 - 256)        // 56 -> 312
        bcc !ux_st+
        lda #(312 - 256)
        sta TMP1
!ux_st:
        lda TMP1
        sta VIC_SPR0+0          // X lo
        lda TMP2
        sta VIC_SPR0+1          // X hi

        // Sprite Y = TY_L - 4 (clamped to 0..192)
        lda TY_L
        sec
        sbc #$04
        bcs !uy_ok+
        lda #$00
!uy_ok:
        cmp #192
        bcc !uy_st+
        lda #192
!uy_st:
        sta VIC_SPR0+2          // Y

        // Quantize heading (0..359) to 8 compass directions: ((heading + 22) mod 360) / 45
        lda THEAD_L
        clc
        adc #22
        sta TMP1
        lda THEAD_H
        adc #0
        sta TMP2
        // If >= 360, subtract 360
        lda TMP1
        sec
        sbc #<360
        tax
        lda TMP2
        sbc #>360
        bcc !uh_div+
        stx TMP1
        sta TMP2
!uh_div:
        ldy #$00
!uh_lp:
        lda TMP1
        sec
        sbc #45
        tax
        lda TMP2
        sbc #0
        bcc !uh_done+
        stx TMP1
        sta TMP2
        iny
        jmp !uh_lp-
!uh_done:
        tya
        and #$07
        clc
        adc #$90                // Custom turtle glyph $90..$97
        sta VIC_SPR0+3
        lda #13                 // Light Green turtle (visible on almost any BG)
        cmp BG_COL
        bne !uc_ok+
        lda #1                  // Fallback White if BG is Light Green
!uc_ok:
        sta VIC_SPR0+4
        lda TURTLE_VIS
        and #$01
        sta VIC_SPR0+5          // Enable flag (1x scale)
        rts

// Plot 320x200 Hi-Res pixel at (A = X_lo, X = X_hi, Y = Y) according to PEN_STATE
PLOT_HIRES:
        sta VIC_GFX_XL
        stx VIC_GFX_XH
        sty VIC_GFX_Y
        lda PEN_STATE
        beq !ph_ret+
        cmp #$02
        beq !ph_erase+
        lda PEN_COL
        sta VIC_GFX_PX
        rts
!ph_erase:
        lda BG_COL
        sta VIC_GFX_PX
!ph_ret:
        rts

// Recolor background pixels in Hi-Res bitmap when BG_COL changes
UPDATE_ALL_BG:
        lda BG_COL
        sta VIC_BGCOL
        lda #$08                // VIC CMD_RECOLOR_BG
        sta VIC_CMD
        jmp UPDATE_TURTLE_SPRITE

// ============================================================================
// TURTLE TRIGONOMETRY & MOVEMENT
// ============================================================================
// Compute signed 8.8 sin(A_L/A_H degrees 0..359) -> result in A_L/A_H
CALC_SIN:
        // Check quadrant of angle in A_L/A_H (0..359)
        lda A_H
        bne !cs_ge256+
        lda A_L
        cmp #91
        bcc !cs_q1+             // 0..90
        cmp #181
        bcc !cs_q2+             // 91..180
        // 181..255 -> Q3: -sin(deg - 180)
        sec
        sbc #180
        tax
        lda SIN_LO,x
        sta A_L
        lda SIN_HI,x
        sta A_H
        jmp NEG16_A
!cs_q1:
        tax
        lda SIN_LO,x
        sta A_L
        lda SIN_HI,x
        sta A_H
        rts
!cs_q2:
        // 91..180 -> +sin(180 - deg)
        lda #180
        sec
        sbc A_L
        tax
        lda SIN_LO,x
        sta A_L
        lda SIN_HI,x
        sta A_H
        rts
!cs_ge256:
        // 256..359: check <= 270 vs 271..359
        lda A_L
        cmp #(271 - 256)        // 15 -> 271
        bcs !cs_q4+
        // 256..270 -> Q3: -sin(deg - 180)
        lda A_L
        clc
        adc #(256 - 180)        // +76 -> 76..90
        tax
        lda SIN_LO,x
        sta A_L
        lda SIN_HI,x
        sta A_H
        jmp NEG16_A
!cs_q4:
        // 271..359 -> Q4: -sin(360 - deg)
        lda #<360
        sec
        sbc A_L
        tax                     // 360 - deg is in 1..89
        lda SIN_LO,x
        sta A_L
        lda SIN_HI,x
        sta A_H
        jmp NEG16_A

// Compute step deltas DX (8.8 = +sin(THEAD)) and DY (8.8 = -cos(THEAD))
COMPUTE_DX_DY:
        lda THEAD_L
        sta A_L
        lda THEAD_H
        sta A_H
        jsr CALC_SIN
        lda A_L
        sta DX_L
        lda A_H
        sta DX_H

        // cos(deg) = sin((deg + 90) mod 360), then DY = -cos(deg)
        lda THEAD_L
        clc
        adc #90
        sta A_L
        lda THEAD_H
        adc #0
        sta A_H
        lda A_L
        sec
        sbc #<360
        tax
        lda A_H
        sbc #>360
        bcc !cd_cos+
        stx A_L
        sta A_H
!cd_cos:
        jsr CALC_SIN
        jsr NEG16_A
        lda A_L
        sta DY_L
        lda A_H
        sta DY_H
        rts

// Move turtle forward by signed 16-bit distance in A_L/A_H (320x200 Hi-Res)
TURTLE_FD:
        lda A_L
        sta STEP_L
        lda A_H
        sta STEP_H
        jsr COMPUTE_DX_DY

        // If STEP < 0, negate STEP, DX, DY
        lda STEP_H
        bpl !tf_sgnext+
        lda #$00
        sec
        sbc STEP_L
        sta STEP_L
        lda #$00
        sbc STEP_H
        sta STEP_H

        lda #$00
        sec
        sbc DX_L
        sta DX_L
        lda #$00
        sbc DX_H
        sta DX_H

        lda #$00
        sec
        sbc DY_L
        sta DY_L
        lda #$00
        sbc DY_H
        sta DY_H

!tf_sgnext:
        // Sign-extend DX_H -> DX_S and DY_H -> DY_S for 24-bit X & 16-bit Y adds
        lda #$00
        ldx DX_H
        bpl !tf_dxs+
        lda #$ff
!tf_dxs:
        sta DX_S

        lda #$00
        ldx DY_H
        bpl !tf_dys+
        lda #$ff
!tf_dys:
        sta DY_S

        // Plot starting pixel
        lda TX_L
        ldx TX_H
        ldy TY_L
        jsr PLOT_HIRES

        // Step loop
!tf_lp:
        lda STEP_L
        ora STEP_H
        bne !tf_step+
        jmp UPDATE_TURTLE_SPRITE
!tf_step:
        // Decrement 16-bit STEP
        lda STEP_L
        bne !tf_dec+
        dec STEP_H
!tf_dec:
        dec STEP_L

        // 24-bit TX += DX (16.8 fixed point, bounds 0..319)
        lda TX_F
        clc
        adc DX_L
        sta TX_F
        lda TX_L
        adc DX_H
        sta TX_L
        lda TX_H
        adc DX_S
        sta TX_H
        bmi !tf_xneg+
        beq !tf_xok+            // hi == 0 -> 0..255 always < 320
        cmp #$02
        bcs !tf_xover+
        lda TX_L
        cmp #<320               // 64 -> 320
        bcc !tf_xok+
!tf_xover:
        // X >= 320
        lda WRAP_MODE
        beq !tf_xclamp_hi+
        lda TX_L
        sec
        sbc #<320
        sta TX_L
        lda TX_H
        sbc #>320
        sta TX_H
        jmp !tf_xok+
!tf_xclamp_hi:
        lda #<319
        sta TX_L
        lda #>319
        sta TX_H
        lda #$80
        sta TX_F
        jmp !tf_xok+
!tf_xneg:
        lda WRAP_MODE
        beq !tf_xclamp_lo+
        lda TX_L
        clc
        adc #<320
        sta TX_L
        lda TX_H
        adc #>320
        sta TX_H
        jmp !tf_xok+
!tf_xclamp_lo:
        lda #$00
        sta TX_L
        sta TX_H
        lda #$80
        sta TX_F

!tf_xok:
        // 16-bit signed Y check: (TY_L, 0) + (DY_H, DY_S) with frac carry -> bounds 0..199
        lda TY_F
        clc
        adc DY_L
        sta TY_F
        lda TY_L
        adc DY_H
        sta TY_L
        lda #$00
        adc DY_S                // Signed high byte of new Y: -1, 0, or +1
        bmi !tf_yneg+
        bne !tf_yover+          // >= 256 -> definitely >= 200
        lda TY_L
        cmp #200
        bcc !tf_yok+
!tf_yover:
        lda WRAP_MODE
        beq !tf_yclamp_hi+
        lda TY_L
        sec
        sbc #200
        sta TY_L
        jmp !tf_yok+
!tf_yclamp_hi:
        lda #199
        sta TY_L
        lda #$80
        sta TY_F
        jmp !tf_yok+
!tf_yneg:
        lda WRAP_MODE
        beq !tf_yclamp_lo+
        lda TY_L
        clc
        adc #200
        sta TY_L
        jmp !tf_yok+
!tf_yclamp_lo:
        lda #0
        sta TY_L
        lda #$80
        sta TY_F

!tf_yok:
        lda TX_L
        ldx TX_H
        ldy TY_L
        jsr PLOT_HIRES
        jmp !tf_lp-

// Move turtle to 320x200 pixel (L_X1_L/H 0..319, L_Y1 0..199) using 16-bit Bresenham line
TURTLE_MOVETO:
        lda TX_L
        sta L_X0_L
        lda TX_H
        sta L_X0_H
        lda TY_L
        sta L_Y0

        // If pen up, jump directly
        lda PEN_STATE
        bne !tm_line+
        lda L_X1_L
        sta TX_L
        lda L_X1_H
        sta TX_H
        lda L_Y1
        sta TY_L
        lda #$80
        sta TX_F
        sta TY_F
        jmp UPDATE_TURTLE_SPRITE

!tm_line:
        // Compute 16-bit dx = |x1 - x0|, sx = +-1
        lda L_X1_L
        sec
        sbc L_X0_L
        sta L_DX_L
        lda L_X1_H
        sbc L_X0_H
        sta L_DX_H
        bpl !tm_xpos+
        lda #$00
        sec
        sbc L_DX_L
        sta L_DX_L
        lda #$00
        sbc L_DX_H
        sta L_DX_H
        lda #$ff                // sx = -1
        sta L_SX_L
        sta L_SX_H
        jmp !tm_dy+
!tm_xpos:
        lda #$01                // sx = +1
        sta L_SX_L
        lda #$00
        sta L_SX_H

!tm_dy:
        // Compute 8-bit dy = |y1 - y0| (0..199), sy = +-1
        lda L_Y1
        sec
        sbc L_Y0
        bcs !tm_ypos+
        eor #$ff
        clc
        adc #1
        sta L_DY
        lda #$ff                // sy = -1
        sta L_SY
        jmp !tm_err+
!tm_ypos:
        sta L_DY
        lda #$01                // sy = +1
        sta L_SY

!tm_err:
        // err = dx - dy (signed 16-bit)
        lda L_DX_L
        sec
        sbc L_DY
        sta L_ERR_L
        lda L_DX_H
        sbc #$00
        sta L_ERR_H

!tm_lp:
        lda L_X0_L
        ldx L_X0_H
        ldy L_Y0
        jsr PLOT_HIRES

        lda L_X0_L
        cmp L_X1_L
        bne !tm_step+
        lda L_X0_H
        cmp L_X1_H
        bne !tm_step+
        lda L_Y0
        cmp L_Y1
        beq !tm_done+

!tm_step:
        // e2 = err * 2 (signed 16-bit)
        lda L_ERR_L
        asl
        sta C_L
        lda L_ERR_H
        rol
        sta C_H

        // If e2 > -dy (i.e. e2 + dy > 0):
        lda C_L
        clc
        adc L_DY
        sta TMP1
        lda C_H
        adc #$00
        bmi !tm_chky+
        ora TMP1
        beq !tm_chky+
        // err -= dy; x0 += sx
        lda L_ERR_L
        sec
        sbc L_DY
        sta L_ERR_L
        lda L_ERR_H
        sbc #$00
        sta L_ERR_H
        lda L_X0_L
        clc
        adc L_SX_L
        sta L_X0_L
        lda L_X0_H
        adc L_SX_H
        sta L_X0_H

!tm_chky:
        // If e2 < dx (signed: e2 - dx < 0)
        lda C_L
        sec
        sbc L_DX_L
        lda C_H
        sbc L_DX_H
        bpl !tm_lp-
        // err += dx; y0 += sy
        lda L_ERR_L
        clc
        adc L_DX_L
        sta L_ERR_L
        lda L_ERR_H
        adc L_DX_H
        sta L_ERR_H
        lda L_Y0
        clc
        adc L_SY
        sta L_Y0
        jmp !tm_lp-

!tm_done:
        lda L_X1_L
        sta TX_L
        lda L_X1_H
        sta TX_H
        lda L_Y1
        sta TY_L
        lda #$80
        sta TX_F
        sta TY_F
        jmp UPDATE_TURTLE_SPRITE

// ============================================================================
// 16-BIT SIGNED ARITHMETIC & PRNG
// ============================================================================
NEG16_A:
        lda #$00
        sec
        sbc A_L
        sta A_L
        lda #$00
        sbc A_H
        sta A_H
        rts

NEG16_B:
        lda #$00
        sec
        sbc B_L
        sta B_L
        lda #$00
        sbc B_H
        sta B_H
        rts

// Signed 16x16 multiply: A = A * B
MUL16:
        lda A_H
        eor B_H
        sta SIGN_TMP
        lda A_H
        bpl !m16_ap+
        jsr NEG16_A
!m16_ap:
        lda B_H
        bpl !m16_bp+
        jsr NEG16_B
!m16_bp:
        lda #$00
        sta C_L
        sta C_H
        ldx #16
!m16_lp:
        lsr B_H
        ror B_L
        bcc !m16_no+
        lda C_L
        clc
        adc A_L
        sta C_L
        lda C_H
        adc A_H
        sta C_H
!m16_no:
        asl A_L
        rol A_H
        dex
        bne !m16_lp-
        lda C_L
        sta A_L
        lda C_H
        sta A_H
        lda SIGN_TMP
        bpl !m16_done+
        jmp NEG16_A
!m16_done:
        rts

// Signed 16/16 divide: A = A / B, remainder in C_L/C_H (sets ERR_FLAG on div by 0)
DIV16:
        lda B_L
        ora B_H
        bne !d16_ok+
        lda #<STR_ERR_DIV0
        ldx #>STR_ERR_DIV0
        jmp RAISE_ERROR
!d16_ok:
        lda A_H
        sta TMP4                // Dividend sign (for remainder)
        eor B_H
        sta SIGN_TMP            // Quotient sign
        lda A_H
        bpl !d16_ap+
        jsr NEG16_A
!d16_ap:
        lda B_H
        bpl !d16_bp+
        jsr NEG16_B
!d16_bp:
        lda #$00
        sta C_L
        sta C_H
        ldx #16
!d16_lp:
        asl A_L
        rol A_H
        rol C_L
        rol C_H
        lda C_L
        sec
        sbc B_L
        tay
        lda C_H
        sbc B_H
        bcc !d16_skip+
        sta C_H
        sty C_L
        inc A_L
!d16_skip:
        dex
        bne !d16_lp-
        lda SIGN_TMP
        bpl !d16_rem+
        jsr NEG16_A
!d16_rem:
        lda TMP4
        bpl !d16_done+
        lda #$00
        sec
        sbc C_L
        sta C_L
        lda #$00
        sbc C_H
        sta C_H
!d16_done:
        rts

// Normalize signed 16-bit angle in A_L/A_H to 0..359 in A_L/A_H
MOD360:
        lda #<360
        sta B_L
        lda #>360
        sta B_H
        jsr DIV16
        lda C_L
        sta A_L
        lda C_H
        sta A_H
        bpl !m360_ok+
        lda A_L
        clc
        adc #<360
        sta A_L
        lda A_H
        adc #>360
        sta A_H
!m360_ok:
        rts

// 16-bit Galois LFSR PRNG -> 15-bit positive random in A_L/A_H
RAND16:
        ldx #8
!r16_lp:
        lsr RNG_H
        ror RNG_L
        bcc !r16_nc+
        lda RNG_H
        eor #$b4
        sta RNG_H
!r16_nc:
        dex
        bne !r16_lp-
        lda RNG_L
        sta A_L
        lda RNG_H
        and #$7f
        sta A_H
        rts

// ============================================================================
// LEXER & TOKENIZER HELPERS
// ============================================================================
// Uppercase A in place
TO_UPPER:
        cmp #'a'
        bcc !tu_ret+
        cmp #('z' + 1)
        bcs !tu_ret+
        and #$df
!tu_ret:
        rts

// Advance IP by 1
INC_IP:
        inc IP_L
        bne !iip_r+
        inc IP_H
!iip_r:
        rts

// Skip spaces, tabs, CR, LF, and ';' comments
SKIP_WS:
        ldy #$00
!sw_lp:
        lda (IP_L),y
        cmp #' '
        beq !sw_adv+
        cmp #$09
        beq !sw_adv+
        cmp #$0d
        beq !sw_adv+
        cmp #$0a
        beq !sw_adv+
        cmp #';'
        beq !sw_cmt+
        rts
!sw_adv:
        jsr INC_IP
        jmp !sw_lp-
!sw_cmt:
        jsr INC_IP
        lda (IP_L),y
        beq !sw_done+
        cmp #$0d
        beq !sw_adv-
        cmp #$0a
        beq !sw_adv-
        jmp !sw_cmt-
!sw_done:
        rts

// Check if A is identifier character (A-Z, a-z, 0-9, _, ?)
IS_WORD_CH:
        cmp #'0'
        bcc !iw_no+
        cmp #('9' + 1)
        bcc !iw_yes+
        cmp #'?'
        beq !iw_yes+
        cmp #'A'
        bcc !iw_no+
        cmp #('Z' + 1)
        bcc !iw_yes+
        cmp #'_'
        beq !iw_yes+
        cmp #'a'
        bcc !iw_no+
        cmp #('z' + 1)
        bcc !iw_yes+
!iw_no:
        clc
        rts
!iw_yes:
        sec
        rts

// Read an uppercase word into TOKBUF ($0300), length in TOK_LEN
READ_WORD:
        jsr SKIP_WS
        ldx #$00
        ldy #$00
!rw_lp:
        lda (IP_L),y
        jsr IS_WORD_CH
        bcc !rw_done+
        jsr TO_UPPER
        cpx #30
        bcs !rw_skip+
        sta TOKBUF,x
        inx
!rw_skip:
        jsr INC_IP
        jmp !rw_lp-
!rw_done:
        lda #$00
        sta TOKBUF,x
        stx TOK_LEN
        rts

// Compare TOKBUF with NUL-terminated string at PTR_L/PTR_H. Z=1 if equal.
CMP_TOK:
        ldy #$00
!ct_lp:
        lda TOKBUF,y
        cmp (PTR_L),y
        bne !ct_ne+
        cmp #$00
        beq !ct_eq+
        iny
        jmp !ct_lp-
!ct_eq:
        lda #$00                // Z=1
        rts
!ct_ne:
        lda #$01                // Z=0
        rts

RAISE_ERROR:
        jsr PRINT_STR
        jsr PRINT_CRLF
        lda #$01
        sta ERR_FLAG
        rts

// ============================================================================
// VARIABLES (Dynamic Scoped Stack at VAR_TABLE $0500, 48 x 16 B)
// ============================================================================
// Find variable named in TOKBUF (searches from top down for local shadowing).
// Returns C=1 and pointer in PTR_L/PTR_H if found, C=0 if not found.
VAR_FIND:
        lda VAR_COUNT
        beq !vf_no+
        sec
        sbc #$01
        sta TMP3                // index = VAR_COUNT - 1 .. 0
!vf_lp:
        // PTR = VAR_TABLE + index * 16
        lda TMP3
        asl
        asl
        asl
        asl
        sta PTR_L
        lda TMP3
        lsr
        lsr
        lsr
        lsr
        clc
        adc #>VAR_TABLE
        sta PTR_H
        jsr CMP_TOK
        beq !vf_yes+
        lda TMP3
        beq !vf_no+
        dec TMP3
        jmp !vf_lp-
!vf_yes:
        sec
        rts
!vf_no:
        clc
        rts

// Push new variable (name in TOKBUF, value in A_L/A_H) onto VAR_TABLE
VAR_PUSH:
        lda VAR_COUNT
        cmp #MAX_VARS
        bcc !vp_ok+
        lda #<STR_ERR_VARS
        ldx #>STR_ERR_VARS
        jmp RAISE_ERROR
!vp_ok:
        asl
        asl
        asl
        asl
        sta PTR_L
        lda VAR_COUNT
        lsr
        lsr
        lsr
        lsr
        clc
        adc #>VAR_TABLE
        sta PTR_H

        ldy #$00
!vp_nm:
        lda TOKBUF,y
        sta (PTR_L),y
        beq !vp_val+
        iny
        cpy #11
        bcc !vp_nm-
        lda #$00
        sta (PTR_L),y
!vp_val:
        ldy #12
        lda A_L
        sta (PTR_L),y
        iny
        lda A_H
        sta (PTR_L),y
        inc VAR_COUNT
        rts

// Set existing variable (name in TOKBUF, value in A_L/A_H), or push new global
VAR_SET:
        lda A_L
        pha
        lda A_H
        pha
        jsr VAR_FIND
        bcc !vs_new+
        pla
        ldy #13
        sta (PTR_L),y
        pla
        ldy #12
        sta (PTR_L),y
        rts
!vs_new:
        pla
        sta A_H
        pla
        sta A_L
        jmp VAR_PUSH

// ============================================================================
// EXPRESSION PARSER (Signed 16-bit, + - * /, (), :VAR, Reporters, Conditions)
// ============================================================================
// Evaluate conditional expression: expr [= | <> | < | > | <= | >= expr]
// Returns A_L/A_H = 1 (true) or 0 (false)
EVAL_COND:
        jsr EVAL_EXPR
        lda ERR_FLAG
        beq !ec_chk+
        rts
!ec_chk:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'='
        beq !ec_eq+
        cmp #'<'
        beq !ec_lt+
        cmp #'>'
        beq !ec_gt+
        // No comparison operator: truthy if nonzero
        lda A_L
        ora A_H
        bne !ec_nz+
        jmp !ec_false+
!ec_nz:
        jmp !ec_true+

!ec_eq:
        jsr INC_IP
        lda #$01                // op 1: ==
        jmp !ec_rhs+
!ec_lt:
        jsr INC_IP
        lda (IP_L),y
        cmp #'>'
        beq !ec_ne+
        cmp #'='
        beq !ec_le+
        lda #$02                // op 2: <
        jmp !ec_rhs+
!ec_ne:
        jsr INC_IP
        lda #$04                // op 4: <>
        jmp !ec_rhs+
!ec_le:
        jsr INC_IP
        lda #$05                // op 5: <=
        jmp !ec_rhs+
!ec_gt:
        jsr INC_IP
        lda (IP_L),y
        cmp #'='
        beq !ec_ge+
        lda #$03                // op 3: >
        jmp !ec_rhs+
!ec_ge:
        jsr INC_IP
        lda #$06                // op 6: >=

!ec_rhs:
        pha                     // Save op
        lda A_L
        pha
        lda A_H
        pha
        jsr EVAL_EXPR
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        pla
        sta A_H
        pla
        sta A_L
        pla                     // Restore op
        tax
        lda ERR_FLAG
        beq !ec_cmp+
        rts

!ec_cmp:
        // Compare signed A vs B -> compute A - B
        lda A_L
        sec
        sbc B_L
        sta TMP1
        lda A_H
        sbc B_H
        sta TMP2
        // Signed less-than flag: N ^ V -> check via standard signed compare
        bvc !ec_nov+
        eor #$80
!ec_nov:
        // Now bit 7 of A is 1 iff signed(A) < signed(B)!
        // TMP1|TMP2 == 0 iff A == B
        sta TMP3                // bit 7 = (A < B)
        lda TMP1
        ora TMP2
        sta TMP4                // 0 iff (A == B)

        cpx #$01                // ==
        beq !op_eq+
        cpx #$02                // <
        beq !op_lt+
        cpx #$03                // >
        beq !op_gt+
        cpx #$04                // <>
        beq !op_ne+
        cpx #$05                // <=
        beq !op_le+
        // op 6: >=  (not <)
        lda TMP3
        bpl !ec_true+
        jmp !ec_false+
!op_eq:
        lda TMP4
        beq !ec_true+
        jmp !ec_false+
!op_ne:
        lda TMP4
        bne !ec_true+
        jmp !ec_false+
!op_lt:
        lda TMP3
        bmi !ec_true+
        jmp !ec_false+
!op_le:
        lda TMP4
        beq !ec_true+
        lda TMP3
        bmi !ec_true+
        jmp !ec_false+
!op_gt:
        lda TMP4
        beq !ec_false+
        lda TMP3
        bpl !ec_true+
!ec_false:
        lda #$00
        sta A_L
        sta A_H
        rts
!ec_true:
        lda #$01
        sta A_L
        lda #$00
        sta A_H
        rts

// EVAL_EXPR: term (('+' | '-') term)*
// Official Logo whitespace rule: "A -B" (space before '-', NO space after '-')
// starts a separate negative argument, whereas "A - B" or "A-B" is subtraction!
EVAL_EXPR:
        jsr EVAL_TERM
        lda ERR_FLAG
        beq !ee_lp+
        rts
!ee_lp:
        // Check if whitespace precedes operator
        ldy #$00
        lda (IP_L),y
        cmp #' '
        beq !ee_had_ws+
        cmp #$09
        beq !ee_had_ws+
        lda #$00
        jmp !ee_ws_st+
!ee_had_ws:
        lda #$01
!ee_ws_st:
        pha                     // Remember had_ws
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'+'
        beq !ee_add+
        cmp #'-'
        beq !ee_chk_sub+
        pla                     // Discard had_ws
        rts

!ee_chk_sub:
        pla                     // Restore had_ws
        beq !ee_sub+            // No space before '-' -> definitely binary subtraction
        // Space before '-': check char right after '-'
        ldy #$01
        lda (IP_L),y
        cmp #' '
        beq !ee_sub+            // Space after '-' -> binary subtraction ("10 - 5")
        cmp #$09
        beq !ee_sub+
        // Space before '-' AND non-space after '-' -> unary minus of NEXT argument!
        rts

!ee_add:
        pla                     // Discard had_ws
        jsr INC_IP
        lda A_L
        pha
        lda A_H
        pha
        jsr EVAL_TERM
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        pla
        sta A_H
        pla
        sta A_L
        lda ERR_FLAG
        bne !ee_ret+
        lda A_L
        clc
        adc B_L
        sta A_L
        lda A_H
        adc B_H
        sta A_H
        jmp !ee_lp-

!ee_sub:
        jsr INC_IP
        lda A_L
        pha
        lda A_H
        pha
        jsr EVAL_TERM
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        pla
        sta A_H
        pla
        sta A_L
        lda ERR_FLAG
        bne !ee_ret+
        lda A_L
        sec
        sbc B_L
        sta A_L
        lda A_H
        sbc B_H
        sta A_H
        jmp !ee_lp-
!ee_ret:
        rts

// EVAL_TERM: factor (('*' | '/') factor)*
// Preserves trailing whitespace when next token is not '*' or '/' so EVAL_EXPR
// can distinguish "0 -85" (two args) from "0-85" or "0 - 85" (subtraction).
EVAL_TERM:
        jsr EVAL_FACTOR
        lda ERR_FLAG
        beq !et_lp+
        rts
!et_lp:
        lda IP_L
        pha
        lda IP_H
        pha
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'*'
        beq !et_mul+
        cmp #'/'
        beq !et_div+
        pla
        sta IP_H
        pla
        sta IP_L
        rts
!et_mul:
        pla
        pla
        jsr INC_IP
        lda A_L
        pha
        lda A_H
        pha
        jsr EVAL_FACTOR
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        pla
        sta A_H
        pla
        sta A_L
        lda ERR_FLAG
        bne !et_ret+
        jsr MUL16
        jmp !et_lp-
!et_div:
        pla
        pla
        jsr INC_IP
        lda A_L
        pha
        lda A_H
        pha
        jsr EVAL_FACTOR
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        pla
        sta A_H
        pla
        sta A_L
        lda ERR_FLAG
        bne !et_ret+
        jsr DIV16
        lda ERR_FLAG
        bne !et_ret+
        jmp !et_lp-
!et_ret:
        rts

// EVAL_FACTOR: unary -/+ | (expr) | number | :var | reporter
EVAL_FACTOR:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'-'
        beq !ef_neg+
        cmp #'+'
        beq !ef_pos+
        cmp #'('
        beq !ef_paren+
        cmp #':'
        beq !ef_var+
        cmp #'0'
        bcc !ef_wjmp+
        cmp #('9' + 1)
        bcc !ef_num+
!ef_wjmp:
        jmp !ef_word+

!ef_neg:
        jsr INC_IP
        jsr EVAL_FACTOR
        jmp NEG16_A

!ef_pos:
        jsr INC_IP
        jmp EVAL_FACTOR

!ef_paren:
        jsr INC_IP
        jsr EVAL_EXPR
        lda ERR_FLAG
        beq !ef_pchk+
        rts
!ef_pchk:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #')'
        bne !ef_badp+
        jmp INC_IP
!ef_badp:
        lda #<STR_ERR_PAREN
        ldx #>STR_ERR_PAREN
        jmp RAISE_ERROR

!ef_var:
        jsr INC_IP
        jsr READ_WORD
        lda TOK_LEN
        bne !ef_vf+
        jmp !ef_badnum+
!ef_vf:
        jsr VAR_FIND
        bcc !ef_novar+
        ldy #12
        lda (PTR_L),y
        sta A_L
        iny
        lda (PTR_L),y
        sta A_H
        rts
!ef_novar:
        lda #<STR_ERR_NOVAR
        ldx #>STR_ERR_NOVAR
        jsr PRINT_STR
        lda #<TOKBUF
        ldx #>TOKBUF
        jmp RAISE_ERROR

!ef_num:
        lda #$00
        sta A_L
        sta A_H
!ef_nlp:
        ldy #$00
        lda (IP_L),y
        cmp #'0'
        bcc !ef_ret+
        cmp #('9' + 1)
        bcs !ef_ret+
        sec
        sbc #'0'
        pha
        // A = A * 10
        lda A_L
        asl
        sta C_L
        lda A_H
        rol
        sta C_H                 // C = A * 2
        lda C_L
        asl
        sta B_L
        lda C_H
        rol
        sta B_H
        asl B_L
        rol B_H                 // B = A * 8
        lda C_L
        clc
        adc B_L
        sta A_L
        lda C_H
        adc B_H
        sta A_H
        pla
        clc
        adc A_L
        sta A_L
        bcc !ef_nc+
        inc A_H
!ef_nc:
        jsr INC_IP
        jmp !ef_nlp-
!ef_ret:
        rts

!ef_word:
        jsr READ_WORD
        lda TOK_LEN
        bne !ef_wgo+
        jmp !ef_badnum+
!ef_wgo:

        // Reporter: XCOR (-160..+159)
        lda #<KW_XCOR
        sta PTR_L
        lda #>KW_XCOR
        sta PTR_H
        jsr CMP_TOK
        bne !chk_yc+
        lda TX_L
        sec
        sbc #160
        sta A_L
        lda TX_H
        sbc #0
        sta A_H
        rts

!chk_yc:
        // Reporter: YCOR (-99..+100)
        lda #<KW_YCOR
        sta PTR_L
        lda #>KW_YCOR
        sta PTR_H
        jsr CMP_TOK
        bne !chk_hd+
        lda #100
        sec
        sbc TY_L
        sta A_L
        lda #$00
        sbc #$00
        sta A_H
        rts

!chk_hd:
        // Reporter: HEADING (0..359)
        lda #<KW_HEADING
        sta PTR_L
        lda #>KW_HEADING
        sta PTR_H
        jsr CMP_TOK
        bne !chk_pix+
        lda THEAD_L
        sta A_L
        lda THEAD_H
        sta A_H
        rts

!chk_pix:
        // Reporter: PIXEL (color 0..15 currently under the turtle on 320x200 bitmap)
        lda #<KW_PIXEL
        sta PTR_L
        lda #>KW_PIXEL
        sta PTR_H
        jsr CMP_TOK
        bne !chk_rc+
        lda TX_L
        sta VIC_GFX_XL
        lda TX_H
        sta VIC_GFX_XH
        lda TY_L
        sta VIC_GFX_Y
        lda VIC_GFX_PX
        sta A_L
        lda #$00
        sta A_H
        rts

!chk_rc:
        // Reporter: REPCOUNT (1-based iteration of innermost REPEAT)
        lda #<KW_REPCOUNT
        sta PTR_L
        lda #>KW_REPCOUNT
        sta PTR_H
        jsr CMP_TOK
        bne !chk_rnd+
        lda REP_DEPTH
        bne !rc_has+
        lda #$00
        sta A_L
        sta A_H
        rts
!rc_has:
        sec
        sbc #$01
        asl
        asl
        asl
        asl
        tax
        lda REP_STACK+2,x
        sta A_L
        lda REP_STACK+3,x
        sta A_H
        rts

!chk_rnd:
        // Reporter: RANDOM n -> 0 .. n-1
        lda #<KW_RANDOM
        sta PTR_L
        lda #>KW_RANDOM
        sta PTR_H
        jsr CMP_TOK
        bne !ef_badnum+
        jsr EVAL_FACTOR
        lda ERR_FLAG
        beq !rnd_go+
        rts
!rnd_go:
        lda A_H
        bmi !rnd_zero+
        lda A_L
        ora A_H
        beq !rnd_zero+
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        jsr RAND16
        jsr DIV16               // Remainder C_L/C_H in 0..B-1
        lda C_L
        sta A_L
        lda C_H
        sta A_H
        rts
!rnd_zero:
        lda #$00
        sta A_L
        sta A_H
        rts

!ef_badnum:
        lda #<STR_ERR_NUM
        ldx #>STR_ERR_NUM
        jmp RAISE_ERROR

// ============================================================================
// PROCEDURE HEAP MANAGEMENT ($0800 .. PROC_END)
// Record format:
//   +0..1: total record size in bytes (0 = end sentinel)
//   +2..17: NUL-terminated uppercase procedure name (16 B)
//   +18: param count (0..4)
//   +19..(19+16*n-1): param names (16 B each, NUL-terminated)
//   +rest: NUL-terminated ASCII body
// ============================================================================
// Search procedure table for uppercase name in TOKBUF.
// Returns C=1 and record pointer in CUR_PROC_L/H if found, C=0 if not found.
PROC_FIND:
        lda #<PROC_MEM
        sta CUR_PROC_L
        lda #>PROC_MEM
        sta CUR_PROC_H
!pf_lp:
        ldy #$00
        lda (CUR_PROC_L),y
        sta TMP1
        iny
        lda (CUR_PROC_L),y
        sta TMP2
        ora TMP1
        beq !pf_no+             // Size 0 = end of table

        // PTR = CUR_PROC + 2 (name field)
        lda CUR_PROC_L
        clc
        adc #$02
        sta PTR_L
        lda CUR_PROC_H
        adc #$00
        sta PTR_H
        jsr CMP_TOK
        beq !pf_yes+

        // Advance CUR_PROC += size
        lda CUR_PROC_L
        clc
        adc TMP1
        sta CUR_PROC_L
        lda CUR_PROC_H
        adc TMP2
        sta CUR_PROC_H
        jmp !pf_lp-
!pf_yes:
        sec
        rts
!pf_no:
        clc
        rts

// Delete procedure at CUR_PROC_L/H by compacting heap down
PROC_DELETE:
        ldy #$00
        lda (CUR_PROC_L),y
        sta C_L                 // record size lo
        iny
        lda (CUR_PROC_L),y
        sta C_H                 // record size hi

        // SRC (PTR2) = CUR_PROC + size, DST (PTR) = CUR_PROC
        lda CUR_PROC_L
        sta PTR_L
        clc
        adc C_L
        sta PTR2_L
        lda CUR_PROC_H
        sta PTR_H
        adc C_H
        sta PTR2_H

        // Copy until PTR2 > PROC_END (+2 sentinel bytes)
        ldy #$00
!pd_lp:
        lda (PTR2_L),y
        sta (PTR_L),y
        lda PTR2_L
        cmp PROC_END_L
        bne !pd_inc+
        lda PTR2_H
        cmp PROC_END_H
        beq !pd_fin+
!pd_inc:
        inc PTR_L
        bne !pd_n1+
        inc PTR_H
!pd_n1:
        inc PTR2_L
        bne !pd_lp-
        inc PTR2_H
        jmp !pd_lp-
!pd_fin:
        // Update PROC_END -= size and write 2-byte zero sentinel
        lda PROC_END_L
        sec
        sbc C_L
        sta PROC_END_L
        lda PROC_END_H
        sbc C_H
        sta PROC_END_H
        ldy #$00
        lda #$00
        sta (PROC_END_L),y
        iny
        sta (PROC_END_L),y
        rts

// ============================================================================
// MAIN COMMAND STREAM EXECUTOR (IP_L/IP_H)
// Stops cleanly on NUL ($00), ']', ERR_FLAG, or STOP_FLAG.
// ============================================================================
EXEC_STREAM:
!ex_lp:
        lda ERR_FLAG
        bne !ex_done+
        lda STOP_FLAG
        bne !ex_done+
        jsr CHKBRK
        bcs !ex_done+

        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !ex_done+           // End of line/procedure
        cmp #']'
        beq !ex_done+           // End of REPEAT / IF block

        jsr READ_WORD
        lda TOK_LEN
        bne !ex_dispatch+
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERROR

!ex_dispatch:
        // Search built-in command table
        lda #<CMD_TABLE
        sta PTR2_L
        lda #>CMD_TABLE
        sta PTR2_H
!ex_tbl:
        ldy #$00
        lda (PTR2_L),y
        sta PTR_L
        iny
        lda (PTR2_L),y
        sta PTR_H
        ora PTR_L
        beq !ex_user_proc+      // End of built-in table ($0000) -> try user procedures!
        jsr CMP_TOK
        beq !ex_found_cmd+
        // Next entry (+4 bytes)
        lda PTR2_L
        clc
        adc #$04
        sta PTR2_L
        bcc !ex_tbl-
        inc PTR2_H
        jmp !ex_tbl-

!ex_found_cmd:
        ldy #$02
        lda (PTR2_L),y
        sta PTR_L
        iny
        lda (PTR2_L),y
        sta PTR_H
        jsr CALL_PTR
        jmp !ex_lp-

!ex_user_proc:
        jsr PROC_FIND
        bcs !ex_call_proc+
        lda #<STR_ERR_UNKNOWN
        ldx #>STR_ERR_UNKNOWN
        jsr PRINT_STR
        lda #<TOKBUF
        ldx #>TOKBUF
        jmp RAISE_ERROR

!ex_call_proc:
        jsr EXEC_USER_PROC
        jmp !ex_lp-

!ex_done:
        rts

CALL_PTR:
        jmp (PTR_L)

// Execute user-defined procedure at CUR_PROC_L/H
EXEC_USER_PROC:
        lda CALL_DEPTH
        cmp #MAX_CALL
        bcc !up_ok+
        lda #<STR_ERR_STACK
        ldx #>STR_ERR_STACK
        jmp RAISE_ERROR
!up_ok:
        // Save CUR_PROC on stack (nested calls may overwrite CUR_PROC)
        lda CUR_PROC_L
        pha
        lda CUR_PROC_H
        pha

        // Read param count (+18)
        ldy #18
        lda (CUR_PROC_L),y
        sta ARG_CNT
        pha                     // Save param count

        // Evaluate all arguments in caller's scope into ARGBUF
        lda #$00
        sta TMP3                // arg index 0..ARG_CNT-1
!up_ev:
        lda TMP3
        cmp ARG_CNT
        beq !up_ev_done+
        pha                     // Save arg index
        // Note: EVAL_EXPR may call other reporters/etc., save CUR_PROC safely!
        jsr EVAL_EXPR
        pla
        sta TMP3
        lda ERR_FLAG
        bne !up_ev_err+
        asl                     // index * 2
        tax
        lda A_L
        sta ARGBUF,x
        lda A_H
        sta ARGBUF+1,x
        inc TMP3
        jmp !up_ev-

!up_ev_err:
        pla                     // param count
        pla                     // CUR_PROC_H
        pla                     // CUR_PROC_L
        rts

!up_ev_done:
        pla                     // param count
        sta ARG_CNT
        pla
        sta CUR_PROC_H
        pla
        sta CUR_PROC_L

        // Push call frame onto CALL_STACK[CALL_DEPTH]
        lda CALL_DEPTH
        asl
        asl
        asl
        asl
        tax
        lda IP_L
        sta CALL_STACK+0,x
        lda IP_H
        sta CALL_STACK+1,x
        lda VAR_COUNT
        sta CALL_STACK+2,x
        lda REP_DEPTH
        sta CALL_STACK+3,x
        inc CALL_DEPTH

        // Push local parameter bindings onto VAR_TABLE
        // Param names start at CUR_PROC + 19 (16 B each)
        lda CUR_PROC_L
        clc
        adc #19
        sta PTR2_L
        lda CUR_PROC_H
        adc #$00
        sta PTR2_H

        lda #$00
        sta TMP3
!up_bind:
        lda TMP3
        cmp ARG_CNT
        beq !up_run+
        // Copy param name into TOKBUF
        ldy #$00
!up_cpnm:
        lda (PTR2_L),y
        sta TOKBUF,y
        beq !up_cpv+
        iny
        cpy #15
        bcc !up_cpnm-
        lda #$00
        sta TOKBUF,y
!up_cpv:
        lda TMP3
        asl
        tax
        lda ARGBUF,x
        sta A_L
        lda ARGBUF+1,x
        sta A_H
        lda TMP3
        pha
        lda PTR2_L
        pha
        lda PTR2_H
        pha
        jsr VAR_PUSH
        pla
        sta PTR2_H
        pla
        sta PTR2_L
        pla
        sta TMP3
        lda ERR_FLAG
        bne !up_unwind+
        // Advance PTR2 += 16
        lda PTR2_L
        clc
        adc #16
        sta PTR2_L
        bcc !up_nb+
        inc PTR2_H
!up_nb:
        inc TMP3
        jmp !up_bind-

!up_run:
        // PTR2 now points directly to the NUL-terminated procedure body!
        lda PTR2_L
        sta IP_L
        lda PTR2_H
        sta IP_H
        jsr EXEC_STREAM
        // Clear STOP_FLAG so caller continues normally
        lda #$00
        sta STOP_FLAG

!up_unwind:
        dec CALL_DEPTH
        lda CALL_DEPTH
        asl
        asl
        asl
        asl
        tax
        lda CALL_STACK+0,x
        sta IP_L
        lda CALL_STACK+1,x
        sta IP_H
        lda CALL_STACK+2,x
        sta VAR_COUNT
        lda CALL_STACK+3,x
        sta REP_DEPTH
        rts

// ============================================================================
// BUILT-IN BBC LOGO COMMANDS
// ============================================================================

CMD_FD:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !r+
        jmp TURTLE_FD
!r:     rts

CMD_BK:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !r-
        jsr NEG16_A
        jmp TURTLE_FD

CMD_RT:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !r-
        lda A_L
        clc
        adc THEAD_L
        sta A_L
        lda A_H
        adc THEAD_H
        sta A_H
        jsr MOD360
        lda A_L
        sta THEAD_L
        lda A_H
        sta THEAD_H
        jmp UPDATE_TURTLE_SPRITE

CMD_LT:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !r-
        lda THEAD_L
        sec
        sbc A_L
        sta A_L
        lda THEAD_H
        sbc A_H
        sta A_H
        jsr MOD360
        lda A_L
        sta THEAD_L
        lda A_H
        sta THEAD_H
        jmp UPDATE_TURTLE_SPRITE

CMD_SETH:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !r-
        jsr MOD360
        lda A_L
        sta THEAD_L
        lda A_H
        sta THEAD_H
        jmp UPDATE_TURTLE_SPRITE

CMD_HOME:
        lda #160
        sta L_X1_L
        lda #0
        sta L_X1_H
        lda #100
        sta L_Y1
        lda #$00
        sta THEAD_L
        sta THEAD_H
        jmp TURTLE_MOVETO

// Convert signed Logo X (-160..+159) in A_L/A_H -> clamped screen X (0..319) in L_X1_L/H
CLAMP_LOGO_X:
        lda A_L
        clc
        adc #160
        sta L_X1_L
        lda A_H
        adc #0
        sta L_X1_H
        bmi !clx_0+
        beq !clx_ok+            // hi == 0 -> 0..255 always <= 319
        cmp #$02
        bcs !clx_319+
        lda L_X1_L
        cmp #<320
        bcc !clx_ok+
!clx_319:
        lda #<319
        sta L_X1_L
        lda #>319
        sta L_X1_H
        rts
!clx_0:
        lda #0
        sta L_X1_L
        sta L_X1_H
!clx_ok:
        rts

// Convert signed Logo Y (-99..+100) in A_L/A_H -> clamped screen Y (0..199) in A
CLAMP_LOGO_Y:
        lda #100
        sec
        sbc A_L
        sta A_L
        lda #0
        sbc A_H
        sta A_H
        bmi !cly_0+
        bne !cly_199+
        lda A_L
        cmp #200
        bcc !cly_ok+
!cly_199:
        lda #199
        rts
!cly_0:
        lda #0
!cly_ok:
        rts

CMD_SETXY:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !sxy_r+
        jsr CLAMP_LOGO_X
        lda L_X1_L
        pha
        lda L_X1_H
        pha
        jsr EVAL_EXPR
        pla
        sta L_X1_H
        pla
        sta L_X1_L
        lda ERR_FLAG
        bne !sxy_r+
        jsr CLAMP_LOGO_Y
        sta L_Y1
        jmp TURTLE_MOVETO
!sxy_r: rts

CMD_SETPOS:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'['
        bne !sp_err+
        jsr INC_IP
        jsr CMD_SETXY
        lda ERR_FLAG
        bne !sxy_r-
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #']'
        bne !sp_err+
        jmp INC_IP
!sp_err:
        lda #<STR_ERR_BRACK
        ldx #>STR_ERR_BRACK
        jmp RAISE_ERROR

CMD_SETX:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !sxy_r-
        jsr CLAMP_LOGO_X
        lda TY_L
        sta L_Y1
        jmp TURTLE_MOVETO

CMD_SETY:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !sxy_r-
        jsr CLAMP_LOGO_Y
        sta L_Y1
        lda TX_L
        sta L_X1_L
        lda TX_H
        sta L_X1_H
        jmp TURTLE_MOVETO

CMD_PU:
        lda #$00
        sta PEN_STATE
        rts

CMD_PD:
        lda #$01
        sta PEN_STATE
        rts

CMD_PE:
        lda #$02
        sta PEN_STATE
        rts

CMD_PC:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !pc_r+
        lda A_L
        and #$0f
        sta PEN_COL
!pc_r:  rts

CMD_BG:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !pc_r-
        lda A_L
        and #$0f
        sta BG_COL
        jmp UPDATE_ALL_BG

CMD_BORDER:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !pc_r-
        lda A_L
        and #$0f
        sta BORDER_COL
        sta VIC_BORDER
        rts

CMD_ST:
        lda #$01
        sta TURTLE_VIS
        jmp UPDATE_TURTLE_SPRITE

CMD_HT:
        lda #$00
        sta TURTLE_VIS
        jmp UPDATE_TURTLE_SPRITE

CMD_CS:
        jmp DO_CS

CMD_CLEAN:
        jmp DO_CLEAN

CMD_WRAP:
        lda #$01
        sta WRAP_MODE
        rts

CMD_FENCE:
        lda #$00
        sta WRAP_MODE
        rts

CMD_STOP:
        lda #$01
        sta STOP_FLAG
        rts

CMD_WAIT:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !w_r+
        lda A_H
        bmi !w_r+
!w_lp:
        lda A_L
        ora A_H
        beq !w_r+
        jsr CHKBRK
        bcs !w_r+
        lda #$01
        jsr WAIT_FRAMES_A
        lda A_L
        bne !w_d+
        dec A_H
!w_d:   dec A_L
        jmp !w_lp-
!w_r:   rts

// Scan from '[' at IP to matching ']'.
// Returns: PTR_L/H = first byte inside '[', PTR2_L/H = first byte after ']'.
SCAN_BLOCK:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'['
        beq !sb_open+
        lda #<STR_ERR_BRACK
        ldx #>STR_ERR_BRACK
        jmp RAISE_ERROR
!sb_open:
        jsr INC_IP
        lda IP_L
        sta PTR_L
        sta PTR2_L
        lda IP_H
        sta PTR_H
        sta PTR2_H

        ldx #$01                // bracket depth
        ldy #$00
!sb_lp:
        lda (PTR2_L),y
        bne !sb_ch+
        lda #<STR_ERR_RBRACK
        ldx #>STR_ERR_RBRACK
        jmp RAISE_ERROR
!sb_ch:
        cmp #'['
        bne !sb_c2+
        inx
        jmp !sb_nxt+
!sb_c2:
        cmp #']'
        bne !sb_nxt+
        dex
        beq !sb_found+
!sb_nxt:
        inc PTR2_L
        bne !sb_lp-
        inc PTR2_H
        jmp !sb_lp-
!sb_found:
        // Advance PTR2 past closing ']'
        inc PTR2_L
        bne !sb_ok+
        inc PTR2_H
!sb_ok:
        rts

CMD_REPEAT:
        jsr EVAL_EXPR
        lda ERR_FLAG
        beq !rp_go+
        rts
!rp_go:
        // Save repeat count
        lda A_L
        pha
        lda A_H
        pha

        jsr SCAN_BLOCK
        lda ERR_FLAG
        beq !rp_blk+
        pla
        pla
        rts
!rp_blk:
        pla
        sta A_H
        pla
        sta A_L

        // If count <= 0, skip block cleanly
        lda A_H
        bmi !rp_skip+
        ora A_L
        beq !rp_skip+

        lda REP_DEPTH
        cmp #MAX_REP
        bcc !rp_push+
        lda #<STR_ERR_REP
        ldx #>STR_ERR_REP
        jmp RAISE_ERROR

!rp_skip:
        lda PTR2_L
        sta IP_L
        lda PTR2_H
        sta IP_H
        rts

!rp_push:
        asl
        asl
        asl
        asl
        tax
        lda A_L
        sta REP_STACK+0,x       // remaining lo
        lda A_H
        sta REP_STACK+1,x       // remaining hi
        lda #$01
        sta REP_STACK+2,x       // iter = 1
        lda #$00
        sta REP_STACK+3,x
        lda PTR_L
        sta REP_STACK+4,x       // body ptr
        lda PTR_H
        sta REP_STACK+5,x
        lda PTR2_L
        sta REP_STACK+6,x       // after ptr
        lda PTR2_H
        sta REP_STACK+7,x
        inc REP_DEPTH

!rp_iter:
        // Reload current frame index
        lda REP_DEPTH
        sec
        sbc #$01
        asl
        asl
        asl
        asl
        tax
        lda REP_STACK+4,x
        sta IP_L
        lda REP_STACK+5,x
        sta IP_H
        jsr EXEC_STREAM

        lda ERR_FLAG
        bne !rp_pop+
        lda STOP_FLAG
        bne !rp_pop+

        // Reload frame, increment iter, decrement remaining
        lda REP_DEPTH
        sec
        sbc #$01
        asl
        asl
        asl
        asl
        tax
        inc REP_STACK+2,x
        bne !rp_ni+
        inc REP_STACK+3,x
!rp_ni:
        lda REP_STACK+0,x
        bne !rp_dr+
        dec REP_STACK+1,x
!rp_dr:
        dec REP_STACK+0,x
        lda REP_STACK+0,x
        ora REP_STACK+1,x
        bne !rp_iter-

!rp_pop:
        dec REP_DEPTH
        lda REP_DEPTH
        asl
        asl
        asl
        asl
        tax
        lda REP_STACK+6,x
        sta IP_L
        lda REP_STACK+7,x
        sta IP_H
        rts

CMD_IF:
        jsr EVAL_COND
        lda ERR_FLAG
        beq !if_go+
        rts
!if_go:
        lda A_L
        pha
        jsr SCAN_BLOCK
        lda ERR_FLAG
        beq !if_blk+
        pla
        rts
!if_blk:
        pla
        beq !if_skip+           // Condition false -> skip block
        // Save after_ptr on stack, run body_ptr
        lda PTR2_L
        pha
        lda PTR2_H
        pha
        lda PTR_L
        sta IP_L
        lda PTR_H
        sta IP_H
        jsr EXEC_STREAM
        pla
        sta IP_H
        pla
        sta IP_L
        rts
!if_skip:
        lda PTR2_L
        sta IP_L
        lda PTR2_H
        sta IP_H
        rts

// MAKE "NAME expr
CMD_MAKE:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'"'
        bne !mk_err+
        jsr INC_IP
        jsr READ_WORD
        lda TOK_LEN
        beq !mk_err+
        // Save variable name into NAMEBUF while evaluating expr
        ldx #$00
!mk_cp:
        lda TOKBUF,x
        sta NAMEBUF,x
        beq !mk_ev+
        inx
        cpx #15
        bcc !mk_cp-
        lda #$00
        sta NAMEBUF,x
!mk_ev:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !mk_r+
        // Copy NAMEBUF back to TOKBUF and store
        ldx #$00
!mk_cp2:
        lda NAMEBUF,x
        sta TOKBUF,x
        beq !mk_st+
        inx
        jmp !mk_cp2-
!mk_st:
        jmp VAR_SET
!mk_err:
        lda #<STR_ERR_QUOTE
        ldx #>STR_ERR_QUOTE
        jmp RAISE_ERROR
!mk_r:  rts

// PRINT / PR: supports [text list], "word, or numeric expression
CMD_PRINT:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'['
        beq !pr_list+
        cmp #'"'
        beq !pr_word+
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !pr_r+
        jsr PRINT_DEC16
        jmp PRINT_CRLF
!pr_word:
        jsr INC_IP
!pr_wlp:
        lda (IP_L),y
        beq !pr_nl+
        cmp #' '
        beq !pr_nl+
        cmp #$09
        beq !pr_nl+
        cmp #']'
        beq !pr_nl+
        jsr CHROUT
        jsr INC_IP
        jmp !pr_wlp-
!pr_list:
        jsr SCAN_BLOCK
        lda ERR_FLAG
        bne !pr_r+
        // Print from PTR until closing ']' (PTR2 - 1)
        lda PTR2_L
        sec
        sbc #$01
        sta C_L
        lda PTR2_H
        sbc #$00
        sta C_H
        ldy #$00
!pr_llp:
        lda PTR_L
        cmp C_L
        bne !pr_lo+
        lda PTR_H
        cmp C_H
        beq !pr_ldone+
!pr_lo:
        lda (PTR_L),y
        jsr CHROUT
        inc PTR_L
        bne !pr_llp-
        inc PTR_H
        jmp !pr_llp-
!pr_ldone:
        lda PTR2_L
        sta IP_L
        lda PTR2_H
        sta IP_H
!pr_nl:
        jmp PRINT_CRLF
!pr_r:  rts

// TO name [:p1 :p2 ...] (multi-line until END)
CMD_TO:
        lda CALL_DEPTH
        beq !to_ok+
        lda #<STR_ERR_TO
        ldx #>STR_ERR_TO
        jmp RAISE_ERROR
!to_ok:
        jsr READ_WORD
        lda TOK_LEN
        bne !to_nm+
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERROR
!to_nm:
        // Save procedure name in NAMEBUF
        ldx #$00
!to_cn:
        lda TOKBUF,x
        sta NAMEBUF,x
        beq !to_del+
        inx
        cpx #15
        bcc !to_cn-
        lda #$00
        sta NAMEBUF,x
!to_del:
        // If already defined, delete old copy first
        jsr PROC_FIND
        bcc !to_new+
        jsr PROC_DELETE
!to_new:
        // Check heap space
        lda PROC_END_H
        cmp #>PROC_LIMIT
        bcc !to_hdr+
        lda #<STR_ERR_MEM
        ldx #>STR_ERR_MEM
        jmp RAISE_ERROR

!to_hdr:
        // Build new record directly at PROC_END!
        lda PROC_END_L
        sta PTR_L
        lda PROC_END_H
        sta PTR_H

        // Write 16-byte name at +2..+17
        ldy #$02
        ldx #$00
!to_wnm:
        lda NAMEBUF,x
        sta (PTR_L),y
        beq !to_padnm+
        iny
        inx
        cpx #15
        bcc !to_wnm-
!to_padnm:
        lda #$00
!to_pnlp:
        cpy #18
        bcs !to_params+
        sta (PTR_L),y
        iny
        jmp !to_pnlp-

!to_params:
        // Parse 0..4 parameters starting with ':'
        lda #$00
        sta ARG_CNT
        // PTR2 = write cursor starting at PROC_END + 19
        lda PROC_END_L
        clc
        adc #19
        sta PTR2_L
        lda PROC_END_H
        adc #$00
        sta PTR2_H

!to_plp:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #':'
        bne !to_pdone+
        lda ARG_CNT
        cmp #MAX_PARAMS
        bcs !to_pdone+
        jsr INC_IP
        jsr READ_WORD
        lda TOK_LEN
        beq !to_pdone+
        // Write 16-byte param name at PTR2
        ldy #$00
!to_wp:
        lda TOKBUF,y
        sta (PTR2_L),y
        beq !to_wppad+
        iny
        cpy #15
        bcc !to_wp-
!to_wppad:
        lda #$00
!to_wppl:
        cpy #16
        bcs !to_wpnxt+
        sta (PTR2_L),y
        iny
        jmp !to_wppl-
!to_wpnxt:
        lda PTR2_L
        clc
        adc #16
        sta PTR2_L
        bcc !to_pinc+
        inc PTR2_H
!to_pinc:
        inc ARG_CNT
        jmp !to_plp-

!to_pdone:
        // Store param count at PROC_END + 18
        ldy #18
        lda ARG_CNT
        sta (PTR_L),y

        // Now read body lines with "> " prompt until user enters "END"
!to_body_lp:
        lda #'>'
        jsr CHROUT
        lda #' '
        jsr CHROUT

        // Save PTR2 (write cursor) while READLINE reads into LINEBUF
        lda PTR2_L
        pha
        lda PTR2_H
        pha
        jsr READLINE
        pla
        sta PTR2_H
        pla
        sta PTR2_L

        // Check if line is just "END"
        lda #<LINEBUF
        sta IP_L
        lda #>LINEBUF
        sta IP_H
        jsr READ_WORD
        lda #<KW_END
        sta PTR_L
        lda #>KW_END
        sta PTR_H
        jsr CMP_TOK
        beq !to_finish+

        // Append LINEBUF + space to body at PTR2
        ldx #$00
        ldy #$00
!to_app:
        lda LINEBUF,x
        beq !to_app_sp+
        sta (PTR2_L),y
        inc PTR2_L
        bne !to_a1+
        inc PTR2_H
!to_a1:
        lda PTR2_H
        cmp #>PROC_LIMIT
        bcs !to_oom+
        inx
        jmp !to_app-
!to_app_sp:
        lda #' '
        sta (PTR2_L),y
        inc PTR2_L
        bne !to_body_lp-
        inc PTR2_H
        jmp !to_body_lp-

!to_oom:
        lda #<STR_ERR_MEM
        ldx #>STR_ERR_MEM
        jmp RAISE_ERROR

!to_finish:
        // NUL-terminate body
        ldy #$00
        lda #$00
        sta (PTR2_L),y
        inc PTR2_L
        bne !to_sz+
        inc PTR2_H
!to_sz:
        // Record size = PTR2 - PROC_END
        lda PTR2_L
        sec
        sbc PROC_END_L
        sta C_L
        lda PTR2_H
        sbc PROC_END_H
        sta C_H

        // Write 2-byte record size at PROC_END
        ldy #$00
        lda C_L
        sta (PROC_END_L),y
        iny
        lda C_H
        sta (PROC_END_L),y

        // Update PROC_END = PTR2 and write new 0 sentinel
        lda PTR2_L
        sta PROC_END_L
        lda PTR2_H
        sta PROC_END_H
        ldy #$00
        lda #$00
        sta (PROC_END_L),y
        iny
        sta (PROC_END_L),y

        // Print "<NAME> DEFINED"
        lda #<NAMEBUF
        ldx #>NAMEBUF
        jsr PRINT_STR
        lda #<STR_DEFINED
        ldx #>STR_DEFINED
        jsr PRINT_STR

        // Consume remainder of original line so REPL returns to "? "
        lda #$00
        sta LINEBUF
        lda #<LINEBUF
        sta IP_L
        lda #>LINEBUF
        sta IP_H
        rts

// Print title of procedure at CUR_PROC_L/H: "TO NAME :P1 :P2"
PRINT_PROC_TITLE:
        lda #<STR_TO_PFX
        ldx #>STR_TO_PFX
        jsr PRINT_STR
        lda CUR_PROC_L
        clc
        adc #$02
        tax
        lda CUR_PROC_H
        adc #$00
        tay
        txa
        pha
        tya
        tax
        pla
        jsr PRINT_STR

        ldy #18
        lda (CUR_PROC_L),y
        sta ARG_CNT
        lda CUR_PROC_L
        clc
        adc #19
        sta PTR2_L
        lda CUR_PROC_H
        adc #$00
        sta PTR2_H

        lda #$00
        sta TMP3
!ppt_lp:
        lda TMP3
        cmp ARG_CNT
        beq !ppt_nl+
        lda #' '
        jsr CHROUT
        lda #':'
        jsr CHROUT
        lda PTR2_L
        ldx PTR2_H
        jsr PRINT_STR
        lda PTR2_L
        clc
        adc #16
        sta PTR2_L
        bcc !ppt_ni+
        inc PTR2_H
!ppt_ni:
        inc TMP3
        jmp !ppt_lp-
!ppt_nl:
        jmp PRINT_CRLF

// POTS: Print Out Titles of all defined procedures
CMD_POTS:
        lda #<PROC_MEM
        sta CUR_PROC_L
        lda #>PROC_MEM
        sta CUR_PROC_H
!pots_lp:
        ldy #$00
        lda (CUR_PROC_L),y
        sta C_L
        iny
        lda (CUR_PROC_L),y
        sta C_H
        ora C_L
        beq !pots_done+
        lda C_L
        pha
        lda C_H
        pha
        jsr PRINT_PROC_TITLE
        pla
        sta C_H
        pla
        sta C_L
        lda CUR_PROC_L
        clc
        adc C_L
        sta CUR_PROC_L
        lda CUR_PROC_H
        adc C_H
        sta CUR_PROC_H
        jmp !pots_lp-
!pots_done:
        rts

// Print full definition of procedure at CUR_PROC_L/H
PRINT_PROC_FULL:
        jsr PRINT_PROC_TITLE    // Leaves PTR2 pointing right at body!
        lda #' '
        jsr CHROUT
        lda #' '
        jsr CHROUT
        lda PTR2_L
        ldx PTR2_H
        jsr PRINT_STR
        jsr PRINT_CRLF
        lda #<KW_END
        ldx #>KW_END
        jsr PRINT_STR
        jmp PRINT_CRLF

// PO name: Print Out one procedure
CMD_PO:
        jsr READ_WORD
        lda TOK_LEN
        beq !po_err+
        jsr PROC_FIND
        bcc !po_nf+
        jmp PRINT_PROC_FULL
!po_nf:
        lda #<STR_ERR_UNKNOWN
        ldx #>STR_ERR_UNKNOWN
        jsr PRINT_STR
        lda #<TOKBUF
        ldx #>TOKBUF
        jmp RAISE_ERROR
!po_err:
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERROR

// POALL: Print Out all procedures
CMD_POALL:
        lda #<PROC_MEM
        sta CUR_PROC_L
        lda #>PROC_MEM
        sta CUR_PROC_H
!poa_lp:
        ldy #$00
        lda (CUR_PROC_L),y
        sta C_L
        iny
        lda (CUR_PROC_L),y
        sta C_H
        ora C_L
        beq !poa_done+
        lda C_L
        pha
        lda C_H
        pha
        jsr PRINT_PROC_FULL
        pla
        sta C_H
        pla
        sta C_L
        lda CUR_PROC_L
        clc
        adc C_L
        sta CUR_PROC_L
        lda CUR_PROC_H
        adc C_H
        sta CUR_PROC_H
        jmp !poa_lp-
!poa_done:
        rts

// ERASE name
CMD_ERASE:
        jsr READ_WORD
        lda TOK_LEN
        beq !po_err-
        jsr PROC_FIND
        bcc !po_nf-
        jmp PROC_DELETE

// ERALL: Erase all procedures and global variables
CMD_ERALL:
        lda #<PROC_MEM
        sta PROC_END_L
        lda #>PROC_MEM
        sta PROC_END_H
        lda #$00
        sta PROC_MEM
        sta PROC_MEM+1
        sta VAR_COUNT
        rts

// BEEP: Classic BBC Micro style beep on SID
CMD_BEEP:
        lda #<7382              // 440 Hz A4
        ldx #>7382
        ldy #12
        jmp SID_BEEP_FREQ

// TONE freq dur: Play SID square wave (freq = 16-bit SID reg, dur = frames)
CMD_TONE:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !tn_r+
        lda A_L
        pha
        lda A_H
        pha
        jsr EVAL_EXPR
        pla
        tax
        pla
        ldy ERR_FLAG
        bne !tn_r+
        ldy A_L
        jmp SID_BEEP_FREQ
!tn_r:  rts

// DEMO: Built-in colorful BBC Logo turtle spirograph showcase
CMD_DEMO:
        lda IP_L
        pha
        lda IP_H
        pha
        lda #<STR_DEMO_CODE
        sta IP_L
        lda #>STR_DEMO_CODE
        sta IP_H
        jsr EXEC_STREAM
        pla
        sta IP_H
        pla
        sta IP_L
        rts

CMD_HELP:
        lda #<STR_HELP
        ldx #>STR_HELP
        jmp PRINT_STR

CMD_BYE:
        jmp COLD_START

// ============================================================================
// INTERRUPT VECTORS (NMI = Break, IRQ = RTI)
// ============================================================================
NMI_VEC:
        pha
        lda #$01
        sta BRK_FLAG
        pla
IRQ_VEC:
        rti

// ============================================================================
// TABLES & DATA IN ROM
// ============================================================================

// Quadrant pixel bitmasks for 2x2 sub-cells ($80-$8F): TL=1, TR=2, BL=4, BR=8
QUAD_MASKS:
        .byte $01, $02, $04, $08

// 25 row start addresses in VIC Screen RAM ($4000 + row * 40)
ROW_LO: .fill 25, <($4000 + i * 40)
ROW_HI: .fill 25, >($4000 + i * 40)

// Exact 91-entry quarter-wave sine table: round(sin(deg) * 256) for 0..90 deg
SIN_LO: .fill 91, <round(sin(toRadians(i)) * 256)
SIN_HI: .fill 91, >round(sin(toRadians(i)) * 256)

// 8 crisp directional BBC Logo triangular turtle sprites ($90..$97)
TURTLE_GLYPHS:
        // $90: North (0 deg)
        .byte %00011000
        .byte %00111100
        .byte %00100100
        .byte %01100110
        .byte %01000010
        .byte %11000011
        .byte %11111111
        .byte %00000000
        // $91: North-East (45 deg)
        .byte %00011111
        .byte %00110011
        .byte %01100011
        .byte %11000101
        .byte %01100101
        .byte %00111010
        .byte %00011100
        .byte %00000000
        // $92: East (90 deg)
        .byte %11000000
        .byte %11110000
        .byte %10011100
        .byte %10000111
        .byte %10000111
        .byte %10011100
        .byte %11110000
        .byte %11000000
        // $93: South-East (135 deg)
        .byte %00000000
        .byte %00011100
        .byte %00111010
        .byte %01100101
        .byte %11000101
        .byte %01100011
        .byte %00110011
        .byte %00011111
        // $94: South (180 deg)
        .byte %00000000
        .byte %11111111
        .byte %11000011
        .byte %01000010
        .byte %01100110
        .byte %00100100
        .byte %00111100
        .byte %00011000
        // $95: South-West (225 deg)
        .byte %00000000
        .byte %00111000
        .byte %01011100
        .byte %10100110
        .byte %10100011
        .byte %11000110
        .byte %11001100
        .byte %11111000
        // $96: West (270 deg)
        .byte %00000011
        .byte %00001111
        .byte %00111001
        .byte %11100001
        .byte %11100001
        .byte %00111001
        .byte %00001111
        .byte %00000011
        // $97: North-West (315 deg)
        .byte %11111000
        .byte %11001100
        .byte %11000110
        .byte %10100011
        .byte %10100110
        .byte %01011100
        .byte %00111000
        .byte %00000000

// Built-in Command Dispatch Table: .word name_ptr, handler_ptr (0-terminated)
CMD_TABLE:
        .word KW_FD, CMD_FD
        .word KW_FORWARD, CMD_FD
        .word KW_BK, CMD_BK
        .word KW_BACK, CMD_BK
        .word KW_RT, CMD_RT
        .word KW_RIGHT, CMD_RT
        .word KW_LT, CMD_LT
        .word KW_LEFT, CMD_LT
        .word KW_HOME, CMD_HOME
        .word KW_SETXY, CMD_SETXY
        .word KW_SETPOS, CMD_SETPOS
        .word KW_SETX, CMD_SETX
        .word KW_SETY, CMD_SETY
        .word KW_SETH, CMD_SETH
        .word KW_SETHEADING, CMD_SETH
        .word KW_PU, CMD_PU
        .word KW_PENUP, CMD_PU
        .word KW_PD, CMD_PD
        .word KW_PENDOWN, CMD_PD
        .word KW_PE, CMD_PE
        .word KW_PENERASE, CMD_PE
        .word KW_PC, CMD_PC
        .word KW_SETPC, CMD_PC
        .word KW_PENCOLOUR, CMD_PC
        .word KW_PENCOLOR, CMD_PC
        .word KW_BG, CMD_BG
        .word KW_SETBG, CMD_BG
        .word KW_SETBACKG, CMD_BG
        .word KW_BORDER, CMD_BORDER
        .word KW_ST, CMD_ST
        .word KW_SHOWTURTLE, CMD_ST
        .word KW_HT, CMD_HT
        .word KW_HIDETURTLE, CMD_HT
        .word KW_CS, CMD_CS
        .word KW_CLEARSCREEN, CMD_CS
        .word KW_CLEAN, CMD_CLEAN
        .word KW_CG, CMD_CLEAN
        .word KW_WRAP, CMD_WRAP
        .word KW_FENCE, CMD_FENCE
        .word KW_REPEAT, CMD_REPEAT
        .word KW_IF, CMD_IF
        .word KW_STOP, CMD_STOP
        .word KW_WAIT, CMD_WAIT
        .word KW_MAKE, CMD_MAKE
        .word KW_PR, CMD_PRINT
        .word KW_PRINT, CMD_PRINT
        .word KW_TO, CMD_TO
        .word KW_POTS, CMD_POTS
        .word KW_PO, CMD_PO
        .word KW_POALL, CMD_POALL
        .word KW_ERASE, CMD_ERASE
        .word KW_ERALL, CMD_ERALL
        .word KW_BEEP, CMD_BEEP
        .word KW_TONE, CMD_TONE
        .word KW_DEMO, CMD_DEMO
        .word KW_HELP, CMD_HELP
        .word KW_BYE, CMD_BYE
        .word KW_RESET, CMD_BYE
        .word $0000

// Keywords
KW_FD:          .text "FD"          ; .byte 0
KW_FORWARD:     .text "FORWARD"     ; .byte 0
KW_BK:          .text "BK"          ; .byte 0
KW_BACK:        .text "BACK"        ; .byte 0
KW_RT:          .text "RT"          ; .byte 0
KW_RIGHT:       .text "RIGHT"       ; .byte 0
KW_LT:          .text "LT"          ; .byte 0
KW_LEFT:        .text "LEFT"        ; .byte 0
KW_HOME:        .text "HOME"        ; .byte 0
KW_SETXY:       .text "SETXY"       ; .byte 0
KW_SETPOS:      .text "SETPOS"      ; .byte 0
KW_SETX:        .text "SETX"        ; .byte 0
KW_SETY:        .text "SETY"        ; .byte 0
KW_SETH:        .text "SETH"        ; .byte 0
KW_SETHEADING:  .text "SETHEADING"  ; .byte 0
KW_PU:          .text "PU"          ; .byte 0
KW_PENUP:       .text "PENUP"       ; .byte 0
KW_PD:          .text "PD"          ; .byte 0
KW_PENDOWN:     .text "PENDOWN"     ; .byte 0
KW_PE:          .text "PE"          ; .byte 0
KW_PENERASE:    .text "PENERASE"    ; .byte 0
KW_PC:          .text "PC"          ; .byte 0
KW_SETPC:       .text "SETPC"       ; .byte 0
KW_PENCOLOUR:   .text "PENCOLOUR"   ; .byte 0
KW_PENCOLOR:    .text "PENCOLOR"    ; .byte 0
KW_BG:          .text "BG"          ; .byte 0
KW_SETBG:       .text "SETBG"       ; .byte 0
KW_SETBACKG:    .text "SETBACKGROUND" ; .byte 0
KW_BORDER:      .text "BORDER"      ; .byte 0
KW_ST:          .text "ST"          ; .byte 0
KW_SHOWTURTLE:  .text "SHOWTURTLE"  ; .byte 0
KW_HT:          .text "HT"          ; .byte 0
KW_HIDETURTLE:  .text "HIDETURTLE"  ; .byte 0
KW_CS:          .text "CS"          ; .byte 0
KW_CLEARSCREEN: .text "CLEARSCREEN" ; .byte 0
KW_CLEAN:       .text "CLEAN"       ; .byte 0
KW_CG:          .text "CG"          ; .byte 0
KW_WRAP:        .text "WRAP"        ; .byte 0
KW_FENCE:       .text "FENCE"       ; .byte 0
KW_REPEAT:      .text "REPEAT"      ; .byte 0
KW_IF:          .text "IF"          ; .byte 0
KW_STOP:        .text "STOP"        ; .byte 0
KW_WAIT:        .text "WAIT"        ; .byte 0
KW_MAKE:        .text "MAKE"        ; .byte 0
KW_PR:          .text "PR"          ; .byte 0
KW_PRINT:       .text "PRINT"       ; .byte 0
KW_TO:          .text "TO"          ; .byte 0
KW_END:         .text "END"         ; .byte 0
KW_POTS:        .text "POTS"        ; .byte 0
KW_PO:          .text "PO"          ; .byte 0
KW_POALL:       .text "POALL"       ; .byte 0
KW_ERASE:       .text "ERASE"       ; .byte 0
KW_ERALL:       .text "ERALL"       ; .byte 0
KW_BEEP:        .text "BEEP"        ; .byte 0
KW_TONE:        .text "TONE"        ; .byte 0
KW_DEMO:        .text "DEMO"        ; .byte 0
KW_HELP:        .text "HELP"        ; .byte 0
KW_BYE:         .text "BYE"         ; .byte 0
KW_RESET:       .text "RESET"       ; .byte 0

// Reporter keywords
KW_XCOR:        .text "XCOR"        ; .byte 0
KW_YCOR:        .text "YCOR"        ; .byte 0
KW_HEADING:     .text "HEADING"     ; .byte 0
KW_PIXEL:       .text "PIXEL"       ; .byte 0
KW_REPCOUNT:    .text "REPCOUNT"    ; .byte 0
KW_RANDOM:      .text "RANDOM"      ; .byte 0

// Built-in DEMO Logo script (320x200 16-color 36-petal rainbow spirograph + golden star + SID chime)
STR_DEMO_CODE:
        .text "CS PD BG 0 BORDER 6 REPEAT 36 [ PC (REPCOUNT / 3) + 2 REPEAT 4 [ FD 54 RT 90 ] RT 10 ] "
        .text "PC 7 REPEAT 5 [ FD 86 RT 144 ] PU HOME PD PC 1 BEEP"
        .byte 0

STR_LCD_L1:
        .text "BBC LOGO  H:"
        .byte 0

STR_TO_PFX:
        .text "TO "
        .byte 0

STR_DEFINED:
        .text " DEFINED"
        .byte $0d, $0a, 0

STR_STOPPED:
        .byte $0d, $0a
        .text "STOPPED"
        .byte $0d, $0a, 0

STR_ERR_UNKNOWN:
        .text "I DON'T KNOW HOW TO "
        .byte 0

STR_ERR_NOVAR:
        .text "NO VALUE FOR :"
        .byte 0

STR_ERR_SYNTAX:
        .text "SYNTAX ERROR"
        .byte 0

STR_ERR_NUM:
        .text "EXPECTED NUMBER"
        .byte 0

STR_ERR_DIV0:
        .text "DIVIDE BY ZERO"
        .byte 0

STR_ERR_PAREN:
        .text "MISSING )"
        .byte 0

STR_ERR_BRACK:
        .text "EXPECTED ["
        .byte 0

STR_ERR_RBRACK:
        .text "MISSING ]"
        .byte 0

STR_ERR_REP:
        .text "REPEAT TOO DEEP"
        .byte 0

STR_ERR_STACK:
        .text "PROCEDURE STACK FULL"
        .byte 0

STR_ERR_VARS:
        .text "TOO MANY VARIABLES"
        .byte 0

STR_ERR_QUOTE:
        .text "EXPECTED "
        .byte $22
        .text "NAME"
        .byte 0

STR_ERR_TO:
        .text "CANNOT USE TO HERE"
        .byte 0

STR_ERR_MEM:
        .text "OUT OF MEMORY"
        .byte 0

STR_BANNER:
        .byte $1b
        .text "[2J"
        .byte $1b
        .text "[H"
        .text "BE6502 BBC LOGO V1.1"
        .byte $0d, $0a
        .text "16K RAM - 320x200 16-COL HI-RES TURTLE + 6581 SID"
        .byte $0d, $0a
        .text "TYPE HELP FOR COMMANDS, DEMO FOR SHOWCASE"
        .byte $0d, $0a, $0d, $0a, 0

STR_HELP:
        .text "TURTLE: FD n  BK n  RT n  LT n  HOME  SETXY x y  SETX n  SETY n  SETH n"
        .byte $0d, $0a
        .text "PEN:    PU  PD  PE  PC 0..15  BG 0..15  BORDER 0..15  ST  HT  CS  CLEAN"
        .byte $0d, $0a
        .text "MODE:   WRAP  FENCE  WAIT n  BEEP  TONE freq dur  DEMO  RESET"
        .byte $0d, $0a
        .text "FLOW:   REPEAT n [ ... ]  IF cond [ ... ]  STOP  MAKE "
        .byte $22
        .text "X expr  PRINT x"
        .byte $0d, $0a
        .text "PROCS:  TO name :p1 .. END   POTS   PO name   POALL   ERASE name  ERALL"
        .byte $0d, $0a
        .text "MATH:   + - * / ( )  = <> < > <= >=  :VAR  XCOR  YCOR  HEADING  PIXEL"
        .byte $0d, $0a
        .text "        REPCOUNT  RANDOM n   (320x200 CANVAS | BREAK: CTRL+C/ESC/F9)"
        .byte $0d, $0a, 0

// ============================================================================
// 6502 COLDSTART & INTERRUPT VECTORS ($FFFA-$FFFF)
// ============================================================================
.pc=$fffa "Coldstart Vectors"
.word NMI_VEC           // $FFFA-$FFFB: NMI (F9 Break)
.word COLD_START        // $FFFC-$FFFD: RESET (Coldstart)
.word IRQ_VEC           // $FFFE-$FFFF: IRQ / BRK
