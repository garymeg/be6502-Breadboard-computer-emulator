// ============================================================================
// be6502 KERNAL ($E000 - $FFF9)
// Period-correct 65C02 system ROM with fixed Jump Table at $FFC0-$FFF5:
//   - 6551 ACIA Serial I/O       ($FFC6, $FFC9, $FFCC, $FFCF, $FFD2, $FFDE)
//   - 6522 VIA Pulse Datasette   ($FFD5 LOAD, $FFD8 SAVE, $FFDB VERIFY)
//   - HD44780 16x2 LCD Driver    ($FFC0, $FFC3, $FFE1, $FFE4, $FFE7, $FFEA)
//   - Microsoft BASIC Tape Hooks ($FFED BASIC_LOAD, $FFF0 BASIC_SAVE)
//   - Monitor Warm Entry         ($FFF3)
//
// All public routines save & restore Zero Page $F8-$FF into $02F8-$02FF so
// user programs and Microsoft BASIC can call the KERNAL safely.
// ============================================================================

// VIA Registers ($6000-$600F)
.label VIA_ORB = $6000
.label VIA_ORA = $6001
.label VIA_DDRB = $6002
.label VIA_DDRA = $6003
.label VIA_T1CL = $6004
.label VIA_T1CH = $6005
.label VIA_T1LL = $6006
.label VIA_T1LH = $6007
.label VIA_ACR = $600B
.label VIA_PCR = $600C
.label VIA_IFR = $600D
.label VIA_IER = $600E
.label VIA_ORA_NH = $600F

// LCD control bits on VIA PORTA (bits 7, 6, 5)
.label LCD_E = $80
.label LCD_RW = $40
.label LCD_RS = $20

// Tape control bits on VIA PORTA (bits 0..3; CA1 = pulse read)
.label TAPE_MOTOR = $01
.label TAPE_WRITE = $02
.label TAPE_REC = $04
.label TAPE_SENSE = $08

// Pulse Timer 1 countdown values (edge-to-edge ~ 180, 380, 640 CPU cycles)
// Read classification uses elapsed_hi = (~T1CH): 0=SHORT, 1=MEDIUM, >=2=LONG
.label TAPE_T_S_LO = $9C  // ~156 + ~24 overhead = ~180 cycles (bucket 0..255)
.label TAPE_T_S_HI = $00
.label TAPE_T_M_LO = $64  // ~356 + ~24 overhead = ~380 cycles (bucket 256..511)
.label TAPE_T_M_HI = $01
.label TAPE_T_L_LO = $68  // ~616 + ~24 overhead = ~640 cycles (bucket 512..767)
.label TAPE_T_L_HI = $02

// KERNAL Zero Page scratch ($F8-$FF, saved/restored to $02F8-$02FF)
.label K_PTR_L = $F8
.label K_PTR_H = $F9
.label K_CNT_L = $FA
.label K_CNT_H = $FB
.label K_CRC_L = $FC
.label K_CRC_H = $FD
.label K_T0 = $FE
.label K_T1 = $FF

// KERNAL Page 2 Parameter & Buffer Block ($02C0-$02EF, below BASIC $0300)
.label K_START_L = $02C0  // Start address (SAVE input / LOAD override or output)
.label K_START_H = $02C1
.label K_END_L = $02C2  // Inclusive end address (SAVE input / LOAD output)
.label K_END_H = $02C3
.label K_FTYPE = $02C4  // File type: $01 = BIN, $02 = BASIC
.label K_FLAGS = $02C5  // Bit 0: 1=override load addr; Bit 1: 1=verify only
.label K_ERR = $02C6  // Status: 0=OK, 1=NO TAPE, 2=SYNC/EOT, 3=CRC, 4=VERIFY
.label K_LEN_L = $02C7  // Transfer length (16-bit)
.label K_LEN_H = $02C8
.label K_HDR_TYPE = $02C9  // Header readback: file type
.label K_HDR_ST_L = $02CA  // Header readback: saved start lo
.label K_HDR_ST_H = $02CB  // Header readback: saved start hi
.label K_HDR_LN_L = $02CC  // Header readback: saved len lo
.label K_HDR_LN_H = $02CD  // Header readback: saved len hi
.label K_BITBUF = $02CE  // Pre-fetched first bit / scratch
.label K_HAS_BIT = $02CF  // 1 if K_BITBUF holds bit 7 of next byte
.label K_NAME = $02D0  // 16-byte filename to write ($02D0-$02DF)
.label K_HDR_NAME = $02E0  // 16-byte filename read from tape ($02E0-$02EF)
.label K_ZP_SAVE = $02F8  // Saved $F8-$FF ($02F8-$02FF)

// Shared VIC / Math Page 2 Parameter Block ($02B6-$02BF)
.label K_SPR_XL  = $02B6  // Sprite X low (also scratch K_BLK_NUM during tape I/O)
.label K_SPR_XH  = $02B7  // Sprite X high (also scratch K_BLK_OFF during tape I/O)
.label K_BLK_NUM = $02B6  // Active tape block counter (1 block = 1 page = 256 B)
.label K_BLK_OFF = $02B7  // Byte offset within current block (0..255)
.label K_SPR_Y   = $02B8  // Sprite Y
.label K_SPR_CH  = $02B9  // Sprite glyph ($00-$FF)
.label K_SPR_COL = $02BA  // Sprite color (0..15)
.label K_SPR_FLG = $02BB  // Sprite flags (b0=EN, b1=2x, b2=FH, b3=FV)
.label K_VIC_ROW = $02BC  // Row (0..24) for K_VIC_PLOT
.label K_RNG_L   = $02BE  // 16-bit Galois LFSR PRNG state low
.label K_RNG_H   = $02BF  // 16-bit Galois LFSR PRNG state high

// VIC Registers used by KERNAL helpers (relocated to $4900 so SID lives at $4800)
.label K_VIC_FRAME = $4904
.label K_VIC_CUR_X = $4905
.label K_VIC_CUR_Y = $4906
.label K_VIC_CMD   = $4907
.label K_VIC_SPR   = $4940

// Microsoft BASIC ROM / Zero Page hooks (linked symbolically from msbasic.asm)
.label BAS_TXTTAB = TXTTAB
.label BAS_VARTAB = VARTAB
.label BAS_CHRGOT = CHRGOT
.label BAS_TXTPTR = TXTPTR
.label BAS_FIXLNKS = RELINK_LINES
.label BAS_CLEARC = CLEARC

// Jump table addresses (for internal/monitor convenience)
.label KRN_LCD_INIT = $FFC0
.label KRN_LCD_CMD = $FFC3
.label KRN_CHKKEY = $FFC6
.label KRN_PUTSTR = $FFC9
.label KRN_PUTHEX = $FFCC
.label KRN_CHRIN = $FFCF
.label KRN_CHROUT = $FFD2
.label KRN_TAPE_LOAD = $FFD5
.label KRN_TAPE_SAVE = $FFD8
.label KRN_TAPE_VER = $FFDB
.label KRN_PUTCRLF = $FFDE
.label KRN_LCD_PUTCH = $FFE1
.label KRN_LCD_PUTSTR = $FFE4
.label KRN_LCD_CLEAR = $FFE7
.label KRN_LCD_GOTO = $FFEA
.label KRN_BAS_LOAD = $FFED
.label KRN_BAS_SAVE = $FFF0

    * = $E000 "be6502 KERNAL"

// ============================================================================
// Zero-Page Save / Restore Helpers (preserves A and Carry)
// ============================================================================
K_SAVE_ZP:
    pha
    phx
    ldx #$07
KSZ_L:
    lda $F8,x
    sta K_ZP_SAVE,x
    dex
    bpl KSZ_L
    plx
    pla
    rts

K_REST_ZP:
    php
    pha
    phx
    ldx #$07
KRZ_L:
    lda K_ZP_SAVE,x
    sta $F8,x
    dex
    bpl KRZ_L
    plx
    pla
    plp
    rts

// ============================================================================
// 6551 ACIA Serial I/O Routines
// ============================================================================
K_CHKKEY:
    lda ACIA_STATUS
    and #$08
    beq KCK_NO
    lda ACIA_DATA
    sec
    rts
KCK_NO:
    clc
    rts

K_CHRIN:
    lda ACIA_STATUS
    and #$08
    beq K_CHRIN
    lda ACIA_DATA
    rts

K_CHROUT:
    pha
KCO_W:
    lda ACIA_STATUS
    and #$10
    beq KCO_W
    pla
    sta ACIA_DATA
    rts

K_PUTCRLF:
    lda #$0D
    jsr K_CHROUT
    lda #$0A
    jmp K_CHROUT

K_PUTHEX:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr KPH_NIB
    pla
KPH_NIB:
    and #$0F
    ora #$30
    cmp #$3A
    bcc KPH_OUT
    adc #$06
KPH_OUT:
    jmp K_CHROUT

// Print null-terminated string at X(lo)/Y(hi) to ACIA
K_PUTSTR:
    jsr K_SAVE_ZP
    stx K_PTR_L
    sty K_PTR_H
    ldy #$00
KPS_L:
    lda (K_PTR_L),y
    beq KPS_D
    jsr K_CHROUT
    iny
    bne KPS_L
    inc K_PTR_H
    bra KPS_L
KPS_D:
    jmp K_REST_ZP

// ============================================================================
// HD44780 16x2 LCD Driver (VIA PORTB = data, PA7=E, PA6=RW, PA5=RS)
// Preserves VIA PA0-PA4 (tape control bits) on every access.
// ============================================================================
K_LCD_INIT:
    lda #$FF
    sta VIA_DDRB
    lda VIA_DDRA
    ora #$E0
    sta VIA_DDRA
    lda #$38  // 8-bit, 2-line, 5x8 font
    jsr K_LCD_CMD
    lda #$0C  // Display ON, cursor OFF
    jsr K_LCD_CMD
    lda #$06  // Entry mode: increment
    jsr K_LCD_CMD
    lda #$01  // Clear display
    jmp K_LCD_CMD

K_LCD_CLEAR:
    lda #$01
    // Fall through to K_LCD_CMD

K_LCD_CMD:
    pha
    sta VIA_ORB
    lda VIA_ORA_NH
    and #$1F  // RS=0, RW=0, E=0 (keep PA0-PA4)
    sta VIA_ORA_NH
    ora #LCD_E  // E=1
    sta VIA_ORA_NH
    and #$1F  // E=0
    sta VIA_ORA_NH
    pla
    rts

K_LCD_PUTCH:
    pha
    sta VIA_ORB
    lda VIA_ORA_NH
    and #$1F
    ora #LCD_RS  // RS=1, RW=0, E=0
    sta VIA_ORA_NH
    ora #LCD_E  // RS=1, E=1
    sta VIA_ORA_NH
    and #$3F  // RS=1, E=0
    sta VIA_ORA_NH
    pla
    rts

// Print null-terminated string at X(lo)/Y(hi) to LCD
K_LCD_PUTSTR:
    jsr K_SAVE_ZP
    stx K_PTR_L
    sty K_PTR_H
    ldy #$00
KLPS_L:
    lda (K_PTR_L),y
    beq KLPS_D
    jsr K_LCD_PUTCH
    iny
    bne KLPS_L
    inc K_PTR_H
    bra KLPS_L
KLPS_D:
    jmp K_REST_ZP

// Position LCD cursor: X = column (0..15), Y = row (0..1)
K_LCD_GOTO:
    txa
    and #$0F
    cpy #$00
    beq KLG_R0
    ora #$40
KLG_R0:
    ora #$80
    jmp K_LCD_CMD

// ============================================================================
// Checksum Helpers (16-bit Fletcher-style additive + XOR)
// ============================================================================
K_CRC_INIT:
    stz K_CRC_L
    stz K_CRC_H
    rts

// Clean CRC update using K_T1 (preserves A, X, Y)
K_CRC_ADD:
    sta K_T1
    clc
    adc K_CRC_L
    sta K_CRC_L
    adc K_CRC_H
    eor K_T1
    sta K_CRC_H
    lda K_T1
    rts

// ============================================================================
// Virtual Datasette Low-Level Pulse I/O (VIA PA0-PA3 + CA1 + Timer 1)
// ============================================================================

// Configure VIA PA0-PA2 as outputs, PA3 as input (preserve PA4-PA7 for LCD)
TAPE_INIT_PINS:
    lda VIA_DDRA
    and #$F0
    ora #$07
    sta VIA_DDRA
    rts

// Stop tape motor & clear REC/WRITE (preserve PA4-PA7)
TAPE_STOP:
    lda VIA_ORA_NH
    and #$F0
    sta VIA_ORA_NH
    rts

// Toggle PA1 HIGH then LOW while keeping MOTOR=1, REC=1 (and PA4-PA7 intact)
TAPE_EMIT_EDGE:
    lda VIA_ORA_NH
    and #$F0
    ora #(TAPE_MOTOR | TAPE_REC | TAPE_WRITE)
    sta VIA_ORA_NH
    and #($FF - TAPE_WRITE)
    sta VIA_ORA_NH
    rts

// Wait for previous Timer 1 countdown, emit edge, then arm T1 for X(lo)/Y(hi)
TAPE_WR_WAIT_ARM:
    lda VIA_IFR
    and #$40
    beq TAPE_WR_WAIT_ARM
    jsr TAPE_EMIT_EDGE
    stx VIA_T1CL
    sty VIA_T1CH  // Clears IFR_T1 and starts countdown
    rts

// Write one SHORT (0) pulse (180 cycles)
TAPE_WR_SHORT:
    ldx #TAPE_T_S_LO
    ldy #TAPE_T_S_HI
    bra TAPE_WR_WAIT_ARM

// Write one MEDIUM (1) pulse (380 cycles)
TAPE_WR_MED:
    ldx #TAPE_T_M_LO
    ldy #TAPE_T_M_HI
    bra TAPE_WR_WAIT_ARM

// Write one LONG (SYNC) pulse (640 cycles)
TAPE_WR_LONG:
    ldx #TAPE_T_L_LO
    ldy #TAPE_T_L_HI
    bra TAPE_WR_WAIT_ARM

// Write byte in A (MSB first, 8 pulses) and fold into checksum
TAPE_WR_BYTE:
    jsr K_CRC_ADD
    sta K_T0
    lda #$08
    sta K_T1  // Bit counter
TWB_L:
    asl K_T0
    bcs TWB_1
    jsr TAPE_WR_SHORT
    bra TWB_N
TWB_1:
    jsr TAPE_WR_MED
TWB_N:
    dec K_T1
    bne TWB_L
    rts

// ============================================================================
// K_TAPE_SAVE ($FFD8): Save [K_START..K_END] + K_FTYPE + K_NAME to tape
// Returns: C=0, K_ERR=0 on success
// ============================================================================
K_TAPE_SAVE:
    jsr K_SAVE_ZP
    stz K_ERR

    // Compute length = (K_END - K_START) + 1
    sec
    lda K_END_L
    sbc K_START_L
    sta K_LEN_L
    lda K_END_H
    sbc K_START_H
    sta K_LEN_H
    inc K_LEN_L
    bne KTS_LEN_OK
    inc K_LEN_H
KTS_LEN_OK:

    // Configure VIA: T1 one-shot mode, PA0-PA2 output, Motor+Rec ON
    jsr TAPE_INIT_PINS
    lda VIA_ACR
    and #$3F  // T1 one-shot, PB7 normal
    sta VIA_ACR
    lda VIA_ORA_NH
    and #$F0
    ora #(TAPE_MOTOR | TAPE_REC)
    sta VIA_ORA_NH

    // Emit anchor edge and arm first SHORT leader pulse
    jsr TAPE_EMIT_EDGE
    lda #TAPE_T_S_LO
    sta VIA_T1CL
    lda #TAPE_T_S_HI
    sta VIA_T1CH

    // Leader: 31 more SHORT pulses (32 total)
    lda #31
    sta K_CNT_L
KTS_LDR:
    jsr TAPE_WR_SHORT
    dec K_CNT_L
    bne KTS_LDR

    // 4 LONG sync pulses
    lda #$04
    sta K_CNT_L
KTS_SYNC:
    jsr TAPE_WR_LONG
    dec K_CNT_L
    bne KTS_SYNC

    // Sync bytes: $A5, $5A
    lda #$A5
    jsr TAPE_WR_BYTE
    lda #$5A
    jsr TAPE_WR_BYTE

    // Header (21 bytes) with header checksum
    jsr K_CRC_INIT
    lda K_FTYPE
    jsr TAPE_WR_BYTE
    lda K_START_L
    jsr TAPE_WR_BYTE
    lda K_START_H
    jsr TAPE_WR_BYTE
    lda K_LEN_L
    jsr TAPE_WR_BYTE
    lda K_LEN_H
    jsr TAPE_WR_BYTE

    stz K_CNT_L
KTS_NM:
    ldx K_CNT_L
    lda K_NAME,x
    jsr TAPE_WR_BYTE
    inc K_CNT_L
    lda K_CNT_L
    cmp #$10
    bne KTS_NM

    // Write 2-byte header checksum (save CRC before TAPE_WR_BYTE modifies it)
    lda K_CRC_L
    pha
    lda K_CRC_H
    pha
    plx  // X = CRC_H
    pla  // A = CRC_L
    phx
    jsr TAPE_WR_BYTE
    pla
    jsr TAPE_WR_BYTE

    // Mid-sync: 2 LONG pulses
    jsr TAPE_WR_LONG
    jsr TAPE_WR_LONG

    // Stream data bytes [K_START .. K_START + K_LEN - 1]
    jsr K_CRC_INIT
    jsr TAPE_BLK_INIT
    lda K_START_L
    sta K_PTR_L
    lda K_START_H
    sta K_PTR_H
    lda K_LEN_L
    sta K_CNT_L
    lda K_LEN_H
    sta K_CNT_H

KTS_DATA:
    lda K_CNT_L
    ora K_CNT_H
    beq KTS_DATA_DONE
    ldy #$00
    lda (K_PTR_L),y
    jsr TAPE_WR_BYTE
    jsr TAPE_BLK_STEP
    inc K_PTR_L
    bne KTS_D1
    inc K_PTR_H
KTS_D1:
    lda K_CNT_L
    bne KTS_D2
    dec K_CNT_H
KTS_D2:
    dec K_CNT_L
    bra KTS_DATA

KTS_DATA_DONE:
    // Write 2-byte data checksum
    lda K_CRC_L
    pha
    lda K_CRC_H
    pha
    plx
    pla
    phx
    jsr TAPE_WR_BYTE
    pla
    jsr TAPE_WR_BYTE

    // 4 SHORT trailer pulses
    lda #$04
    sta K_CNT_L
KTS_TRL:
    jsr TAPE_WR_SHORT
    dec K_CNT_L
    bne KTS_TRL

    // Wait final T1, emit closing edge, stop motor (commits .tap + rewinds)
KTS_FIN:
    lda VIA_IFR
    and #$40
    beq KTS_FIN
    jsr TAPE_EMIT_EDGE
    jsr TAPE_STOP
    jsr TAPE_BLK_FINISH

    clc
    jmp K_REST_ZP

// ============================================================================
// Tape Page Block Counter ("BLOCK :- $xx\r", 1 block = 1 page = 256 bytes)
// Fast 1-char-per-byte streaming (<= 61 cycles worst case) so pulse widths
// remain 100% cycle-exact during both SAVE and LOAD.
// ============================================================================
TAPE_BLK_INIT:
    stz K_BLK_NUM
    stz K_BLK_OFF
    rts

TAPE_BLK_STEP:
    ldx K_BLK_OFF
    cpx #13
    bcs TBS_ADV
    cpx #10
    bcc TBS_PFX
    beq TBS_HI
    cpx #11
    beq TBS_LO
    lda #$0D                    // Index 12: CR only (no LF while transferring)
    bra TBS_OUT
TBS_PFX:
    lda KSTR_BLOCK,x            // Index 0..9: "BLOCK :- $"
    bra TBS_OUT
TBS_HI:
    lda K_BLK_NUM
    lsr
    lsr
    lsr
    lsr
    tax
    lda KSTR_HEX,x
    bra TBS_OUT
TBS_LO:
    lda K_BLK_NUM
    and #$0F
    tax
    lda KSTR_HEX,x
TBS_OUT:
    sta ACIA_DATA
TBS_ADV:
    inc K_BLK_OFF
    bne TBS_DONE
    inc K_BLK_NUM
TBS_DONE:
    rts

// Flush remaining chars if final block < 13 bytes, then emit LF ($0A)
TAPE_BLK_FINISH:
    lda K_BLK_OFF
    beq TBF_CHK_LF
    cmp #13
    bcs TBF_LF
TBF_FL:
    jsr TAPE_BLK_STEP
    lda K_BLK_OFF
    cmp #13
    bcc TBF_FL
TBF_LF:
    lda #$0A                    // LF only when finished loading/saving
    jmp K_CHROUT
TBF_CHK_LF:
    lda K_BLK_NUM
    bne TBF_LF
    rts

// ============================================================================
// Virtual Datasette Pulse Reader
// ============================================================================

// Wait for next CA1 pulse and classify duration via (~T1CH):
//   Returns C=0, A=0 (SHORT), A=1 (MEDIUM), A>=2 (LONG)
//   Returns C=1 if end-of-tape (PA3=1)
TAPE_RD_PULSE:
TRP_W:
    lda VIA_IFR
    and #$02  // IFR_CA1
    bne TRP_GOT
    lda VIA_ORA_NH
    and #TAPE_SENSE  // PA3=1 means EOT / no tape
    beq TRP_W
    sec
    rts
TRP_GOT:
    lda VIA_T1CL  // Read T1CL first
    lda VIA_T1CH  // High byte of remaining countdown
    eor #$FF  // elapsed_hi = (~T1CH): 0=<256, 1=256..511, >=2=512+
    ldy #$FF
    sty VIA_T1CL
    sty VIA_T1CH  // Reload T1 = $FFFF immediately
    ldy VIA_ORA  // Clear IFR_CA1 via Port A handshake read
    clc
    rts

// Wait for >=2 consecutive LONG pulses (or >=1 via TAPE_WAIT_SYNC1), then
// capture the first non-LONG pulse into K_BITBUF (K_HAS_BIT=1).
TAPE_WAIT_SYNC:
    lda #$02
    bra TWS_START
TAPE_WAIT_SYNC1:
    lda #$01
TWS_START:
    sta K_T1  // Minimum required LONG pulses
    stz K_T0  // Consecutive LONG count
TWS_L:
    jsr TAPE_RD_PULSE
    bcs TWS_EOT
    cmp #$02
    bcc TWS_NON_LONG
    inc K_T0
    bra TWS_L
TWS_NON_LONG:
    ldy K_T0
    cpy K_T1
    bcs TWS_OK  // Had enough LONG pulses; A is bit 7 of next byte!
    stz K_T0  // False alarm (leader SHORTs), keep hunting
    bra TWS_L
TWS_OK:
    sta K_BITBUF
    lda #$01
    sta K_HAS_BIT
    clc
    rts
TWS_EOT:
    sec
    rts

// Read 1 byte (MSB first, 8 pulses) -> A, C=0 on OK, C=1 on EOT/unexpected LONG
TAPE_RD_BYTE:
    stz K_T0  // Byte accumulator
    lda #$08
    sta K_T1  // Bit counter
TRB_L:
    lda K_HAS_BIT
    beq TRB_FETCH
    stz K_HAS_BIT
    lda K_BITBUF
    bra TRB_GOT
TRB_FETCH:
    jsr TAPE_RD_PULSE
    bcs TRB_ERR
TRB_GOT:
    cmp #$02
    bcs TRB_ERR  // Unexpected LONG pulse inside byte
    lsr  // Bit 0 -> Carry (0=SHORT, 1=MEDIUM)
    rol K_T0  // Shift into MSB-first byte
    dec K_T1
    bne TRB_L
    lda K_T0
    clc
    rts
TRB_ERR:
    sec
    rts

// ============================================================================
// K_TAPE_LOAD ($FFD5) & K_TAPE_VERIFY ($FFDB)
// ============================================================================
K_TAPE_VERIFY:
    lda K_FLAGS
    ora #$02  // Verify mode
    sta K_FLAGS
    bra K_TAPE_READ_CORE

K_TAPE_LOAD:
    lda K_FLAGS
    and #$FD  // Load mode (clear verify bit)
    sta K_FLAGS

K_TAPE_READ_CORE:
    jsr K_SAVE_ZP
    stz K_ERR
    stz K_HAS_BIT
    jsr TAPE_BLK_INIT

    // Configure VIA pins & check TAPE_SENSE (PA3) before starting motor
    jsr TAPE_INIT_PINS
    lda VIA_ORA_NH
    and #TAPE_SENSE
    beq KTL_HAS_TAPE
    lda #$01  // ERR 1: NO TAPE
    sta K_ERR
    sec
    jmp K_REST_ZP

KTL_HAS_TAPE:
    // CA1 falling edge (PCR bit 0 = 0), T1 free-running (ACR bit 6 = 1)
    lda VIA_PCR
    and #$FE
    sta VIA_PCR
    lda VIA_ACR
    and #$3F
    ora #$40
    sta VIA_ACR
    lda VIA_ORA  // Clear stale IFR_CA1

    // Start playback motor (PA0=1, PA2=0), arm T1=$FFFF
    lda VIA_ORA_NH
    and #$F0
    ora #TAPE_MOTOR
    sta VIA_ORA_NH
    lda #$FF
    sta VIA_T1CL
    sta VIA_T1CH

    // Discard lead-in anchor pulse
    jsr TAPE_RD_PULSE
    bcc KTL_ANCHOR_OK
    jmp KTL_ERR_SYNC
KTL_ANCHOR_OK:

    // Wait for leader LONG sync pulses
    jsr TAPE_WAIT_SYNC
    bcc KTL_SYNC1
    jmp KTL_ERR_SYNC
KTL_SYNC1:
    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC_J
    cmp #$A5
    bne KTL_ERR_SYNC_J
    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC_J
    cmp #$5A
    beq KTL_HDR
KTL_ERR_SYNC_J:
    jmp KTL_ERR_SYNC

KTL_HDR:
    // Read 21 header bytes + verify header CRC
    jsr K_CRC_INIT
    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC_J
    jsr K_CRC_ADD
    sta K_HDR_TYPE

    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC_J
    jsr K_CRC_ADD
    sta K_HDR_ST_L

    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC_J
    jsr K_CRC_ADD
    sta K_HDR_ST_H

    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC_J
    jsr K_CRC_ADD
    sta K_HDR_LN_L

    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC_J
    jsr K_CRC_ADD
    sta K_HDR_LN_H

    stz K_CNT_L
KTL_HNM:
    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC_J
    jsr K_CRC_ADD
    ldx K_CNT_L
    sta K_HDR_NAME,x
    inc K_CNT_L
    lda K_CNT_L
    cmp #$10
    bne KTL_HNM
    stz K_HDR_NAME+15  // Guarantee null termination

    // Verify 2-byte header CRC
    lda K_CRC_L
    sta K_CNT_L  // Expected CRC_L
    lda K_CRC_H
    sta K_CNT_H  // Expected CRC_H
    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC_J
    cmp K_CNT_L
    bne KTL_ERR_CRC_J
    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC_J
    cmp K_CNT_H
    beq KTL_MID_SYNC
KTL_ERR_CRC_J:
    jmp KTL_ERR_CRC

KTL_MID_SYNC:
    // Determine destination start & inclusive end address right from header!
    lda K_FLAGS
    and #$01
    bne KTL_USE_OV
    lda K_HDR_ST_L
    sta K_START_L
    lda K_HDR_ST_H
    sta K_START_H
KTL_USE_OV:
    // Compute inclusive K_END = K_START + K_HDR_LN - 1
    clc
    lda K_START_L
    adc K_HDR_LN_L
    sta K_END_L
    lda K_START_H
    adc K_HDR_LN_H
    sta K_END_H
    sec
    lda K_END_L
    sbc #$01
    sta K_END_L
    lda K_END_H
    sbc #$00
    sta K_END_H

    // Print "FOUND <name> ($xxxx-$yyyy)\r\n" quickly (< 500 cyc, before LONG #1 @ 640!)
    jsr K_FAST_PRINT_FOUND

    // Catch Mid-Sync LONG #1 pulse (arrives at 640 cycles)
    jsr TAPE_RD_PULSE
    bcs KTL_ERR_SYNC_J2
    cmp #$02
    bcc KTL_ERR_SYNC_J2

    // Print "LOADING...\r\n" or "VERIFYING...\r\n" (< 210 cyc, before LONG #2 @ 640!)
    lda K_FLAGS
    and #$02
    bne KTL_PR_VER
    ldx #$00
KTL_PR_LD:
    lda KSTR_LOADING,x
    beq KTL_PR_DN
    sta ACIA_DATA
    inx
    bra KTL_PR_LD
KTL_PR_VER:
    ldx #$00
KTL_PR_VL:
    lda KSTR_VERIFYING,x
    beq KTL_PR_DN
    sta ACIA_DATA
    inx
    bra KTL_PR_VL
KTL_PR_DN:

    // Catch Mid-Sync LONG #2 + first bit of data byte 0
    jsr TAPE_WAIT_SYNC1
    bcc KTL_START_DATA
KTL_ERR_SYNC_J2:
    jmp KTL_ERR_SYNC

KTL_START_DATA:
    lda K_START_L
    sta K_PTR_L
    lda K_START_H
    sta K_PTR_H
    lda K_HDR_LN_L
    sta K_LEN_L
    sta K_CNT_L
    lda K_HDR_LN_H
    sta K_LEN_H
    sta K_CNT_H
    lda K_HDR_TYPE
    sta K_FTYPE

    jsr K_CRC_INIT

KTL_DATA:
    lda K_CNT_L
    ora K_CNT_H
    beq KTL_DATA_CRC
    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC
    jsr K_CRC_ADD
    ldy #$00
    pha
    lda K_FLAGS
    and #$02
    bne KTL_VER_CMP
    pla
    sta (K_PTR_L),y
    bra KTL_D_ADV
KTL_VER_CMP:
    pla
    cmp (K_PTR_L),y
    beq KTL_D_ADV
    lda #$04  // ERR 4: VERIFY MISMATCH
    sta K_ERR
KTL_D_ADV:
    jsr TAPE_BLK_STEP
    inc K_PTR_L
    bne KTL_D1
    inc K_PTR_H
KTL_D1:
    lda K_CNT_L
    bne KTL_D2
    dec K_CNT_H
KTL_D2:
    dec K_CNT_L
    bra KTL_DATA

KTL_DATA_CRC:
    lda K_CRC_L
    sta K_CNT_L
    lda K_CRC_H
    sta K_CNT_H
    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC
    cmp K_CNT_L
    bne KTL_ERR_CRC
    jsr TAPE_RD_BYTE
    bcs KTL_ERR_SYNC
    cmp K_CNT_H
    bne KTL_ERR_CRC

    // Success! Stop motor (auto-rewinds) and compute inclusive K_END = K_PTR - 1
    jsr TAPE_STOP
    jsr TAPE_BLK_FINISH
    sec
    lda K_PTR_L
    sbc #$01
    sta K_END_L
    lda K_PTR_H
    sbc #$00
    sta K_END_H

    lda K_ERR
    bne KTL_FAIL
    clc
    jmp K_REST_ZP

KTL_ERR_SYNC:
    lda #$02
    sta K_ERR
    bra KTL_STOP_FAIL
KTL_ERR_CRC:
    lda #$03
    sta K_ERR
KTL_STOP_FAIL:
    jsr TAPE_STOP
    jsr TAPE_BLK_FINISH
KTL_FAIL:
    sec
    jmp K_REST_ZP

// ============================================================================
// Microsoft BASIC Tape Integration (SAVE ["NAME"] / LOAD ["NAME"])
// ============================================================================

// Parse optional "NAME" from BASIC TXTPTR into K_NAME ($02D0-$02DF)
// Returns C=1 if a quoted filename was parsed, C=0 if no filename was supplied
K_BAS_PARSE_OPT_NAME:
    // Clear K_NAME to 0
    ldx #$0F
KBPN_CLR:
    stz K_NAME,x
    dex
    bpl KBPN_CLR

    jsr BAS_CHRGOT
    cmp #'"'
    bne KBPN_NONE
    // Advance TXTPTR past opening quote
    inc BAS_TXTPTR
    bne KBPN_R
    inc BAS_TXTPTR+1
KBPN_R:
    ldx #$00
KBPN_LOOP:
    ldy #$00
    lda (BAS_TXTPTR),y
    beq KBPN_GOT
    inc BAS_TXTPTR
    bne KBPN_N1
    inc BAS_TXTPTR+1
KBPN_N1:
    cmp #'"'
    beq KBPN_GOT
    cpx #$0F
    bcs KBPN_LOOP
    sta K_NAME,x
    inx
    bra KBPN_LOOP
KBPN_GOT:
    sec
    rts
KBPN_NONE:
    clc
    rts

// Parse optional "NAME" for SAVE, defaulting to "BASIC" when omitted
K_BAS_PARSE_NAME:
    jsr K_BAS_PARSE_OPT_NAME
    bcs KBPN_DONE
    // Default name "BASIC"
    ldx #$00
KBPN_DL:
    lda KSTR_BAS_DEF,x
    beq KBPN_DONE
    sta K_NAME,x
    inx
    bra KBPN_DL
KBPN_DONE:
    rts

// Print tape status info: "FOUND <name> ($xxxx-$yyyy)\r\n" or error
K_PRINT_TAPE_ERR:
    lda K_ERR
    cmp #$01
    beq KPTE_NO
    cmp #$03
    beq KPTE_CRC
    cmp #$04
    beq KPTE_VER
    ldx #<KSTR_ERR_LD
    ldy #>KSTR_ERR_LD
    jmp K_PUTSTR
KPTE_NO:
    ldx #<KSTR_ERR_NT
    ldy #>KSTR_ERR_NT
    jmp K_PUTSTR
KPTE_CRC:
    ldx #<KSTR_ERR_CRC
    ldy #>KSTR_ERR_CRC
    jmp K_PUTSTR
KPTE_VER:
    ldx #<KSTR_ERR_VER
    ldy #>KSTR_ERR_VER
    jmp K_PUTSTR

// Fast cycle-tight header printout (< 485 cyc) between Header CRC & Mid-Sync LONG #1:
//   "FOUND <name> ($xxxx-$yyyy)\r\n"
K_FAST_PRINT_FOUND:
    ldx #$00
KFPF_F:
    lda KSTR_FOUND,x
    beq KFPF_N0
    sta ACIA_DATA
    inx
    bra KFPF_F
KFPF_N0:
    lda K_HDR_NAME
    beq KFPF_ADR
    ldx #$00
KFPF_N:
    lda K_HDR_NAME,x
    beq KFPF_SP
    sta ACIA_DATA
    inx
    bra KFPF_N
KFPF_SP:
    lda #' '
    sta ACIA_DATA
KFPF_ADR:
    lda #'('
    sta ACIA_DATA
    lda #'$'
    sta ACIA_DATA
    lda K_START_H
    jsr K_FAST_HEX
    lda K_START_L
    jsr K_FAST_HEX
    lda #'-'
    sta ACIA_DATA
    lda #'$'
    sta ACIA_DATA
    lda K_END_H
    jsr K_FAST_HEX
    lda K_END_L
    jsr K_FAST_HEX
    lda #')'
    sta ACIA_DATA
    lda #$0D
    sta ACIA_DATA
    lda #$0A
    sta ACIA_DATA
    rts

K_FAST_HEX:
    pha
    lsr
    lsr
    lsr
    lsr
    tax
    lda KSTR_HEX,x
    sta ACIA_DATA
    pla
    and #$0F
    tax
    lda KSTR_HEX,x
    sta ACIA_DATA
    rts

K_PRINT_FOUND:
    ldx #<KSTR_FOUND
    ldy #>KSTR_FOUND
    jsr K_PUTSTR
    lda K_HDR_NAME
    beq KPF_ADDR
    ldx #<K_HDR_NAME
    ldy #>K_HDR_NAME
    jsr K_PUTSTR
    lda #' '
    jsr K_CHROUT
KPF_ADDR:
    lda #'('
    jsr K_CHROUT
    lda #'$'
    jsr K_CHROUT
    lda K_START_H
    jsr K_PUTHEX
    lda K_START_L
    jsr K_PUTHEX
    lda #'-'
    jsr K_CHROUT
    lda #'$'
    jsr K_CHROUT
    lda K_END_H
    jsr K_PUTHEX
    lda K_END_L
    jsr K_PUTHEX
    lda #')'
    jsr K_CHROUT
    jmp K_PUTCRLF

// BASIC SAVE command handler (patched into BASIC TOKEN_ADDRESS_TABLE at $8029)
K_BASIC_SAVE:
    jsr K_BAS_PARSE_NAME
    // Start = TXTTAB ($7A/$7B), End = VARTAB ($7C/$7D) - 1
    lda BAS_TXTTAB
    sta K_START_L
    lda BAS_TXTTAB+1
    sta K_START_H
    sec
    lda BAS_VARTAB
    sbc #$01
    sta K_END_L
    lda BAS_VARTAB+1
    sbc #$00
    sta K_END_H
    lda #$02  // File type = BASIC
    sta K_FTYPE

    ldx #<KSTR_SAVING
    ldy #>KSTR_SAVING
    jsr K_PUTSTR
    jsr K_TAPE_SAVE
    ldx #<KSTR_SAVED
    ldy #>KSTR_SAVED
    jsr K_PUTSTR
    jmp BAS_CHRGOT  // Sync BASIC parser to current TXTPTR and RTS

// BASIC LOAD command handler (patched into BASIC TOKEN_ADDRESS_TABLE at $8027)
K_BASIC_LOAD:
    jsr K_BAS_PARSE_OPT_NAME
    // Load directly into TXTTAB ($7A/$7B) with override flag = 1
    lda BAS_TXTTAB
    sta K_START_L
    lda BAS_TXTTAB+1
    sta K_START_H
    lda #$01
    sta K_FLAGS

    ldx #<KSTR_SEARCHING
    ldy #>KSTR_SEARCHING
    jsr K_PUTSTR
    jsr K_TAPE_LOAD
    bcc KBL_OK
    jsr K_PRINT_TAPE_ERR
    jmp BAS_CHRGOT
KBL_OK:
    // Update VARTAB = K_END + 1 = TXTTAB + K_LEN
    clc
    lda K_END_L
    adc #$01
    sta BAS_VARTAB
    lda K_END_H
    adc #$00
    sta BAS_VARTAB+1
    jsr K_SAFE_RELINK  // Relink BASIC lines safely (never hangs on raw binaries!)
    jmp BAS_CLEARC  // Reset ARYTAB/STREND/FRETOP & return to BASIC prompt

// Safe bounded BASIC line relinker:
// Only relinks if loaded data starts with a plausible BASIC link pointer
// (high byte in [TXTTAB_H .. VARTAB_H]), and stops safely if any line lacks a
// $00 terminator within 250 bytes or reaches VARTAB (prevents hang on raw bins).
K_SAFE_RELINK:
    jsr K_SAVE_ZP
    lda BAS_TXTTAB
    sta K_PTR_L
    lda BAS_TXTTAB+1
    sta K_PTR_H
    // Validate first link high byte is within loaded RAM [TXTTAB_H .. VARTAB_H]
    ldy #$01
    lda (K_PTR_L),y
    beq KSR_DONE        // Empty BASIC program ($00, $00)
    cmp BAS_TXTTAB+1
    bcc KSR_DONE        // Link points below TXTTAB -> raw binary, skip relink
    cmp BAS_VARTAB+1
    beq KSR_LOOP
    bcs KSR_DONE        // Link points past VARTAB -> raw binary, skip relink
KSR_LOOP:
    // Stop if K_PTR >= BAS_VARTAB
    lda K_PTR_H
    cmp BAS_VARTAB+1
    bcc KSR_CHK_END
    bne KSR_DONE
    lda K_PTR_L
    cmp BAS_VARTAB
    bcs KSR_DONE
KSR_CHK_END:
    ldy #$01
    lda (K_PTR_L),y
    beq KSR_DONE        // Reached $00, $00 end-of-BASIC-program marker!
    // Scan from offset 4 for $00 end-of-line marker (bounded to Y <= $FD)
    ldy #$04
KSR_SCAN:
    iny
    beq KSR_DONE        // Wrapped 256 bytes without $00 -> raw binary, abort!
    lda (K_PTR_L),y
    bne KSR_SCAN
    // Next line address = K_PTR + Y + 1
    iny
    beq KSR_DONE
    tya
    clc
    adc K_PTR_L
    tax
    lda K_PTR_H
    adc #$00
    // Store relinked next-line pointer at (K_PTR)+0, (K_PTR)+1
    pha
    ldy #$00
    txa
    sta (K_PTR_L),y
    pla
    iny
    sta (K_PTR_L),y
    stx K_PTR_L
    sta K_PTR_H
    bra KSR_LOOP
KSR_DONE:
    jmp K_REST_ZP

// ============================================================================
// KERNAL Strings
// ============================================================================
KSTR_BAS_DEF:
    .text "BASIC"
    .byte 0
KSTR_SAVING:
    .text "SAVING..."
        .byte $0D, $0A, 0
KSTR_SAVED:
    .text "SAVED"
        .byte $0D, $0A, 0
KSTR_SEARCHING:
    .text "SEARCHING..."
        .byte $0D, $0A, 0
KSTR_LOADING:
    .text "LOADING..."
        .byte $0D, $0A, 0
KSTR_VERIFYING:
    .text "VERIFYING..."
        .byte $0D, $0A, 0
KSTR_FOUND:
    .text "FOUND "
    .byte 0
KSTR_BLOCK:
    .text "BLOCK :- $"
KSTR_HEX:
    .text "0123456789ABCDEF"
KSTR_ERR_NT:
    .text "?NO TAPE"
        .byte $0D, $0A, 0
KSTR_ERR_LD:
    .text "?LOAD ERR"
        .byte $0D, $0A, 0
KSTR_ERR_CRC:
    .text "?CHECKSUM ERR"
        .byte $0D, $0A, 0
KSTR_ERR_VER:
    .text "?VERIFY ERR"
        .byte $0D, $0A, 0

// ============================================================================
// Shared VIC Video & Math Helpers ($FFAE-$FFBF Jump Table Targets)
// ============================================================================

// 40-column row offset lookup tables (row * 40 for row = 0..24)
K_ROW_LO:
    .for (var r = 0; r < 25; r++) .byte <(r * 40)
K_ROW_HI:
    .for (var r = 0; r < 25; r++) .byte >(r * 40)

// K_VIC_CLS ($FFAE): Clear VIC screen & home cursor
K_VIC_CLS:
    lda #$01
    sta K_VIC_CMD
    stz K_VIC_CUR_X
    stz K_VIC_CUR_Y
    rts

// K_VIC_PLOT ($FFB1): Plot char A with color Y at (col=X, row=K_VIC_ROW)
// Preserves A, X, Y and Zero Page $F8-$FF.
K_VIC_PLOT:
    cpx #40
    bcs KVP_DONE
    pha
    phx
    phy
    lda K_VIC_ROW
    cmp #25
    bcs KVP_RET
    jsr K_SAVE_ZP
    sty K_T0        // color attr
    stx K_T1        // col
    tax             // X = row
    clc
    lda K_T1
    adc K_ROW_LO,x
    sta K_PTR_L
    lda K_ROW_HI,x
    adc #$40        // $4000 VIC Screen RAM
    sta K_PTR_H
    // Original A is at stack+3 (Y=$0101,X; X=$0102,X; A=$0103,X)
    tsx
    lda $0103,x
    sta (K_PTR_L)
    // Color RAM is +$0400 ($4400)
    lda K_PTR_H
    clc
    adc #$04
    sta K_PTR_H
    lda K_T0
    sta (K_PTR_L)
    jsr K_REST_ZP
KVP_RET:
    ply
    plx
    pla
KVP_DONE:
    rts

// K_VIC_SPRITE ($FFB4): Configure sprite X (0..7) from K_SPR_XL..K_SPR_FLG ($02B6-$02BB)
K_VIC_SPRITE:
    pha
    phx
    phy
    txa
    and #$07
    asl
    asl
    asl
    tax
    ldy #$00
KVSP_L:
    lda K_SPR_XL,y
    sta K_VIC_SPR,x
    inx
    iny
    cpy #$06
    bcc KVSP_L
    ply
    plx
    pla
    rts

// K_VIC_VSYNC ($FFB7): Wait for VIC frame counter ($4904) to advance (safe timeout if VIC off)
K_VIC_VSYNC:
    pha
    phx
    phy
    lda K_VIC_FRAME
    ldx #$00
    ldy #$60        // ~24,576 iterations safety bound
KVVS_W:
    cmp K_VIC_FRAME
    bne KVVS_D
    dex
    bne KVVS_W
    dey
    bne KVVS_W
KVVS_D:
    ply
    plx
    pla
    rts

// K_RAND16 ($FFBA): 16-bit Galois LFSR PRNG -> uniform random byte in A
K_RAND16:
    phx
    lda K_RNG_L
    ora K_RNG_H
    bne KR16_GO
    // Auto-seed from VIA Timer 1 & VIC Frame counter
    lda VIA_T1CL
    eor K_VIC_FRAME
    ora #$01
    sta K_RNG_L
    lda VIA_T1CH
    eor #$A5
    sta K_RNG_H
KR16_GO:
    ldx #$08
KR16_L:
    lsr K_RNG_H
    ror K_RNG_L
    bcc KR16_NC
    lda K_RNG_H
    eor #$B4
    sta K_RNG_H
KR16_NC:
    dex
    bne KR16_L
    lda K_RNG_L
    plx
    rts

// K_CRC16 ($FFBD): CRC-16-CCITT (init $FFFF, poly $1021) over [K_START..K_END] inclusive.
// Returns CRC low in A, CRC high in X (and stores in K_LEN_L/H).
K_CRC16:
    jsr K_SAVE_ZP
    lda K_START_L
    sta K_PTR_L
    lda K_START_H
    sta K_PTR_H
    lda #$FF
    sta K_CRC_L
    sta K_CRC_H
KCRC_BYTE:
    lda (K_PTR_L)
    eor K_CRC_H
    sta K_CRC_H
    ldx #$08
KCRC_BIT:
    asl K_CRC_L
    rol K_CRC_H
    bcc KCRC_NOXOR
    lda K_CRC_H
    eor #$10
    sta K_CRC_H
    lda K_CRC_L
    eor #$21
    sta K_CRC_L
KCRC_NOXOR:
    dex
    bne KCRC_BIT
    // Check if K_PTR == K_END
    lda K_PTR_L
    cmp K_END_L
    bne KCRC_NEXT
    lda K_PTR_H
    cmp K_END_H
    beq KCRC_DONE
KCRC_NEXT:
    inc K_PTR_L
    bne KCRC_BYTE
    inc K_PTR_H
    bra KCRC_BYTE
KCRC_DONE:
    lda K_CRC_L
    sta K_LEN_L
    lda K_CRC_H
    sta K_LEN_H
    jsr K_REST_ZP
    lda K_LEN_L
    ldx K_LEN_H
    rts
KRN_END:

// ============================================================================
// Extended KERNAL Jump Table ($FFAE - $FFBF)
// ============================================================================
    * = $FFAE "KERNAL Extended Jump Table"
    jmp K_VIC_CLS     // $FFAE: Clear VIC screen & home cursor
    jmp K_VIC_PLOT    // $FFB1: Plot char A, color Y at (X, K_VIC_ROW)
    jmp K_VIC_SPRITE  // $FFB4: Configure sprite X (0..7) from $02B6-$02BB
    jmp K_VIC_VSYNC   // $FFB7: Wait for next VIC VBLANK frame
    jmp K_RAND16      // $FFBA: 16-bit PRNG -> random byte in A
    jmp K_CRC16       // $FFBD: CRC-16-CCITT over [K_START..K_END] -> A(lo), X(hi)

// ============================================================================
// Fixed KERNAL Jump Table ($FFC0 - $FFF5)
// Stable entry points callable from any 6502 program, Monitor, or BASIC.
// ============================================================================
    * = $FFC0 "KERNAL Jump Table"
    jmp K_LCD_INIT  // $FFC0: Init 16x2 HD44780 LCD
    jmp K_LCD_CMD  // $FFC3: Send LCD command in A
    jmp K_CHKKEY  // $FFC6: Non-blocking key check (C=1 + A)
    jmp K_PUTSTR  // $FFC9: Print null-term string X(lo)/Y(hi) to ACIA
    jmp K_PUTHEX  // $FFCC: Print A as 2 hex digits to ACIA
    jmp K_CHRIN  // $FFCF: Blocking read char from ACIA -> A
    jmp K_CHROUT  // $FFD2: Write char in A to ACIA
    jmp K_TAPE_LOAD  // $FFD5: Load from virtual Datasette
    jmp K_TAPE_SAVE  // $FFD8: Save to virtual Datasette
    jmp K_TAPE_VERIFY  // $FFDB: Verify virtual Datasette vs RAM
    jmp K_PUTCRLF  // $FFDE: Print CR+LF to ACIA
    jmp K_LCD_PUTCH  // $FFE1: Print ASCII char in A to LCD
    jmp K_LCD_PUTSTR  // $FFE4: Print null-term string X(lo)/Y(hi) to LCD
    jmp K_LCD_CLEAR  // $FFE7: Clear LCD & home cursor
    jmp K_LCD_GOTO  // $FFEA: Set LCD cursor X=col(0-15), Y=row(0-1)
    jmp K_BASIC_LOAD  // $FFED: Microsoft BASIC LOAD handler
    jmp K_BASIC_SAVE  // $FFF0: Microsoft BASIC SAVE handler
    jmp MON_LOOP  // $FFF3: Warm entry to Action Replay Monitor
