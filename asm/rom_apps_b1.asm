// ============================================================================
// be6502 ROM App Bank 1 (placed after basic_ext.asm, before $C000)
// Hidden Easter-Egg ROM Utilities (no boot menu — documented in docs/):
//   1. ROM_CHEDIT : Interactive 8x8 VIC Custom Charset & Sprite Editor
//   2. ROM_DIAG   : Hardware Diagnostics / Self-Test (RAM, ROM CRC, VIA, VIC)
//
// Both apps save & restore Zero Page $20-$2F and VIC registers on entry/exit,
// returning cleanly via RTS to either Monitor or Microsoft BASIC.
// ============================================================================

// Shared App Zero-Page Workspace ($20-$2F, saved/restored to stack or $3F80)
.label APP_ZP_SAVE = $3F80  // 16 bytes at top of RAM (above typical BASIC)

.label APP_SAV_CTRL = $3F90
.label APP_SAV_BDR  = $3F91
.label APP_SAV_BG   = $3F92
.label APP_SAV_FG   = $3F93

// Shared entry/exit helpers for ROM apps (preserves ZP $20-$2F & VIC state)
APP_ENTER:
    ldx #$0F
!sv:
    lda $20,x
    sta APP_ZP_SAVE,x
    dex
    bpl !sv-
    lda $4900
    sta APP_SAV_CTRL
    lda $4901
    sta APP_SAV_BDR
    lda $4902
    sta APP_SAV_BG
    lda $4908
    sta APP_SAV_FG
    // Hide all 8 sprites cleanly
    jsr APP_HIDE_SPRITES
    rts

APP_HIDE_SPRITES:
    ldx #$00
!hs:
    stz $4945,x
    txa
    clc
    adc #$08
    tax
    cpx #$40
    bcc !hs-
    rts

APP_SILENCE_SID:
    stz $4804
    stz $480B
    stz $4812
    rts

APP_EXIT:
    jsr APP_SILENCE_SID
    jsr APP_HIDE_SPRITES
    lda APP_SAV_BDR
    sta $4901
    lda APP_SAV_BG
    sta $4902
    lda APP_SAV_FG
    sta $4908
    lda APP_SAV_CTRL
    sta $4900
    jsr MON_CLS
    ldx #$0F
!rs:
    lda APP_ZP_SAVE,x
    sta $20,x
    dex
    bpl !rs-
    rts

// Helper: draw null-terminated string ($2C/$2D) at col=$2E, row=K_VIC_ROW, color=$2F
APP_DRAW_STR:
    ldy #$00
!lp:
    lda ($2C),y
    beq !dn+
    phy
    ldx $2E
    ldy $2F
    jsr K_VIC_PLOT
    inc $2E
    ply
    iny
    bne !lp-
!dn:
    rts

// Draw byte A as 2 hex digits onto VIC at col=$2E, row=K_VIC_ROW, color=$2F
APP_DRAW_HEX:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr !nib+
    pla
!nib:
    and #$0F
    ora #$30
    cmp #$3A
    bcc !ok+
    adc #$06
!ok:
    ldx $2E
    ldy $2F
    jsr K_VIC_PLOT
    inc $2E
    rts

// ============================================================================
// 1. ROM_CHEDIT: Interactive 8x8 Custom Charset & Sprite Editor ($4C00-$4FFF)
//    ZP: $20=glyph(0..127), $21=cx(0..7), $22=cy(0..7), $23/$24=glyph_ptr,
//        $25=row_tmp, $26=col_tmp, $27=byte_tmp, $28=mask_tmp
// ============================================================================
.label CE_GLYPH = $20
.label CE_CX    = $21
.label CE_CY    = $22
.label CE_PTRL  = $23
.label CE_PTRH  = $24
.label CE_ROW   = $25
.label CE_COL   = $26
.label CE_BYTE  = $27
.label CE_MASK  = $28

ROM_CHEDIT:
    jsr APP_ENTER
    // Set Mode 0 (40x25), black BG, blue border, cursor & mirror OFF
    lda #$06
    sta $4901
    stz $4902
    lda #$0E
    sta $4908
    lda #$01
    sta $4900
    jsr K_VIC_CLS

    stz CE_GLYPH        // Start at glyph $80 (index 0)
    stz CE_CX
    stz CE_CY

    // Static header & instructions
    lda #$01
    sta K_VIC_ROW
    lda #$02
    sta $2E
    lda #$07            // Yellow on black
    sta $2F
    lda #<STR_CE_HDR
    sta $2C
    lda #>STR_CE_HDR
    sta $2D
    jsr APP_DRAW_STR

    lda #21
    sta K_VIC_ROW
    lda #$02
    sta $2E
    lda #$0F            // Light grey
    sta $2F
    lda #<STR_CE_HLP1
    sta $2C
    lda #>STR_CE_HLP1
    sta $2D
    jsr APP_DRAW_STR

    lda #22
    sta K_VIC_ROW
    lda #$02
    sta $2E
    lda #<STR_CE_HLP2
    sta $2C
    lda #>STR_CE_HLP2
    sta $2D
    jsr APP_DRAW_STR

CE_REDRAW:
    // Compute glyph RAM address = $4C00 + CE_GLYPH * 8 -> CE_PTRL/H
    lda CE_GLYPH
    stz CE_PTRH
    asl
    rol CE_PTRH
    asl
    rol CE_PTRH
    asl
    rol CE_PTRH
    sta CE_PTRL
    lda CE_PTRH
    clc
    adc #$4C
    sta CE_PTRH

    // Show glyph ID & address on row 3
    lda #$03
    sta K_VIC_ROW
    lda #$02
    sta $2E
    lda #$03            // Cyan
    sta $2F
    lda #<STR_CE_GL
    sta $2C
    lda #>STR_CE_GL
    sta $2D
    jsr APP_DRAW_STR
    lda CE_GLYPH
    ora #$80
    jsr APP_DRAW_HEX
    lda #$0D
    sta $2E
    lda #'$'
    ldx $2E
    ldy $2F
    jsr K_VIC_PLOT
    inc $2E
    lda CE_PTRH
    jsr APP_DRAW_HEX
    lda CE_PTRL
    jsr APP_DRAW_HEX

    // Draw 8x8 pixel grid at rows 5..12, cols 4..27 (3 chars wide per pixel!)
    stz CE_ROW
CE_GR_ROW:
    lda CE_ROW
    clc
    adc #$05
    sta K_VIC_ROW
    ldy CE_ROW
    lda (CE_PTRL),y
    sta CE_BYTE
    lda #$80
    sta CE_MASK
    stz CE_COL
CE_GR_COL:
    // Screen col = 4 + CE_COL * 3
    lda CE_COL
    asl
    clc
    adc CE_COL
    adc #$04
    sta $2E

    // Determine if cursor is on this cell
    lda CE_COL
    cmp CE_CX
    bne CE_NO_CUR
    lda CE_ROW
    cmp CE_CY
    bne CE_NO_CUR
    // Cursor cell: yellow brackets [ ]
    ldx $2E
    ldy #$07
    lda #'['
    jsr K_VIC_PLOT
    inc $2E
    lda CE_BYTE
    and CE_MASK
    beq CE_C_OFF
    lda #$8F            // Solid block
    ldy #$0D            // Bright green
    bra CE_C_MID
CE_C_OFF:
    lda #'.'
    ldy #$07
CE_C_MID:
    ldx $2E
    jsr K_VIC_PLOT
    inc $2E
    ldx $2E
    ldy #$07
    lda #']'
    jsr K_VIC_PLOT
    bra CE_NEXT_COL

CE_NO_CUR:
    ldx $2E
    ldy #$0B
    lda #' '
    jsr K_VIC_PLOT
    inc $2E
    lda CE_BYTE
    and CE_MASK
    beq CE_N_OFF
    lda #$8F
    ldy #$03            // Cyan filled pixel
    bra CE_N_MID
CE_N_OFF:
    lda #'.'
    ldy #$0B            // Dark grey empty pixel
CE_N_MID:
    ldx $2E
    jsr K_VIC_PLOT
    inc $2E
    ldx $2E
    ldy #$0B
    lda #' '
    jsr K_VIC_PLOT

CE_NEXT_COL:
    lsr CE_MASK
    inc CE_COL
    lda CE_COL
    cmp #$08
    bcc CE_GR_COL
    inc CE_ROW
    lda CE_ROW
    cmp #$08
    bcs !gr_dn+
    jmp CE_GR_ROW
!gr_dn:

    // Live 1x preview at (32, 7) and 2x Sprite 0 preview at pixel (256, 76)
    lda #$07
    sta K_VIC_ROW
    ldx #32
    ldy #$01
    lda CE_GLYPH
    ora #$80
    jsr K_VIC_PLOT

    // Configure Sprite 0 as 2x live preview (x=252, y=80)
    lda #252
    sta K_SPR_XL
    stz K_SPR_XH
    lda #80
    sta K_SPR_Y
    lda CE_GLYPH
    ora #$80
    sta K_SPR_CH
    lda #$0D            // Bright green
    sta K_SPR_COL
    lda #$03            // Enabled + 2x scale
    sta K_SPR_FLG
    ldx #$00
    jsr K_VIC_SPRITE

    // Display 8 raw hex bytes on row 15
    lda #15
    sta K_VIC_ROW
    lda #$04
    sta $2E
    lda #$01            // White
    sta $2F
    ldy #$00
CE_HEX_L:
    phy
    lda (CE_PTRL),y
    jsr APP_DRAW_HEX
    inc $2E             // space
    ply
    iny
    cpy #$08
    bcc CE_HEX_L

    // Wait for key
CE_WAIT:
    jsr K_CHRIN
    // Normalize lowercase -> uppercase
    cmp #'a'
    bcc CE_KEY
    cmp #'z'+1
    bcs CE_KEY
    and #$DF
CE_KEY:
    cmp #'Q'
    bne !k1+
    jmp CE_QUIT
!k1:
    cmp #$1B            // ESC (also check VT100 arrow keys!)
    beq CE_ESC
    cmp #'W'
    beq CE_UP
    cmp #'S'
    beq CE_DOWN
    cmp #'A'
    beq CE_LEFT
    cmp #'D'
    beq CE_RIGHT
    cmp #' '
    beq CE_TOGGLE
    cmp #'['
    beq CE_PREV
    cmp #']'
    beq CE_NEXT
    cmp #'I'
    bne !k2+
    jmp CE_INV
!k2:
    cmp #'C'
    bne !k3+
    jmp CE_CLR
!k3:
    cmp #'E'
    bne !k4+
    jmp CE_EXPORT
!k4:
    bra CE_WAIT

CE_ESC:
    // Check if VT100 arrow sequence ESC [ A/B/C/D arrived
    jsr K_CHKKEY
    bcs !es1+
    jmp CE_QUIT         // Plain ESC quits
!es1:
    cmp #'['
    bne CE_WAIT
    jsr K_CHRIN
    cmp #'A'
    beq CE_UP
    cmp #'B'
    beq CE_DOWN
    cmp #'C'
    beq CE_RIGHT
    cmp #'D'
    beq CE_LEFT
    bra CE_WAIT

CE_UP:
    lda CE_CY
    dec
    and #$07
    sta CE_CY
    jmp CE_REDRAW
CE_DOWN:
    lda CE_CY
    inc
    and #$07
    sta CE_CY
    jmp CE_REDRAW
CE_LEFT:
    lda CE_CX
    dec
    and #$07
    sta CE_CX
    jmp CE_REDRAW
CE_RIGHT:
    lda CE_CX
    inc
    and #$07
    sta CE_CX
    jmp CE_REDRAW

CE_TOGGLE:
    lda #$80
    ldx CE_CX
    beq CE_T_DO
CE_T_SH:
    lsr
    dex
    bne CE_T_SH
CE_T_DO:
    ldy CE_CY
    eor (CE_PTRL),y
    sta (CE_PTRL),y
    jmp CE_REDRAW

CE_PREV:
    lda CE_GLYPH
    dec
    and #$7F
    sta CE_GLYPH
    jmp CE_REDRAW
CE_NEXT:
    lda CE_GLYPH
    inc
    and #$7F
    sta CE_GLYPH
    jmp CE_REDRAW

CE_INV:
    ldy #$07
CE_INV_L:
    lda (CE_PTRL),y
    eor #$FF
    sta (CE_PTRL),y
    dey
    bpl CE_INV_L
    jmp CE_REDRAW

CE_CLR:
    ldy #$07
    lda #$00
CE_CLR_L:
    sta (CE_PTRL),y
    dey
    bpl CE_CLR_L
    jmp CE_REDRAW

CE_EXPORT:
    // Print ": 48xx b0 b1 ... b7" to Serial Console
    lda #':'
    jsr K_CHROUT
    lda #' '
    jsr K_CHROUT
    lda CE_PTRH
    jsr K_PUTHEX
    lda CE_PTRL
    jsr K_PUTHEX
    ldy #$00
CE_EXP_L:
    lda #' '
    jsr K_CHROUT
    lda (CE_PTRL),y
    jsr K_PUTHEX
    iny
    cpy #$08
    bcc CE_EXP_L
    jsr K_PUTCRLF
    jmp CE_REDRAW

CE_QUIT:
    jmp APP_EXIT

STR_CE_HDR:
    .text "BE6502 VIC 8X8 CHARSET EDITOR"
    .byte 0
STR_CE_GL:
    .text "GLYPH $"
    .byte 0
STR_CE_HLP1:
    .text "WASD/ARROWS:MOVE SPC:BIT [/]:GLYPH"
    .byte 0
STR_CE_HLP2:
    .text "I:INVERT C:CLEAR E:EXPORT Q:QUIT"
    .byte 0

// ============================================================================
// 2. ROM_DIAG: Hardware Self-Test & VIC Showcase (RAM, ROM CRC, VIA, 256 Chars, 8 Sprites)
// ============================================================================
ROM_DIAG:
    jsr APP_ENTER
    lda #$0B            // Dark grey border
    sta $4901
    stz $4902           // Black BG
    lda #$01            // White FG
    sta $4908
    lda #$01            // Mode 0 (40x25), cursor & mirror OFF
    sta $4900
    jsr K_VIC_CLS

    // Title
    lda #$01
    sta K_VIC_ROW
    lda #$02
    sta $2E
    lda #$07            // Yellow
    sta $2F
    lda #<STR_DG_HDR
    sta $2C
    lda #>STR_DG_HDR
    sta $2D
    jsr APP_DRAW_STR

    // --- Test 1: Non-destructive RAM test $0300-$3EFF ---
    lda #$03
    sta K_VIC_ROW
    lda #$02
    sta $2E
    lda #$0F
    sta $2F
    lda #<STR_DG_RAM
    sta $2C
    lda #>STR_DG_RAM
    sta $2D
    jsr APP_DRAW_STR

    stz $20
    lda #$03
    sta $21
    stz $22             // error count
DG_RAM_P:
    ldy #$00
DG_RAM_B:
    lda ($20),y
    tax                 // X = original byte
    eor #$FF
    sta ($20),y
    cmp ($20),y
    beq DG_RAM_OKB
    inc $22
DG_RAM_OKB:
    txa
    sta ($20),y         // Restore original byte!
    iny
    bne DG_RAM_B
    inc $21
    lda $21
    cmp #$3F            // Stop before $3F00 (APP_ZP_SAVE lives at $3F80)
    bcc DG_RAM_P

    lda $22
    bne DG_RAM_FAIL
    lda #$0D            // Bright green
    sta $2F
    lda #<STR_DG_OK
    sta $2C
    lda #>STR_DG_OK
    sta $2D
    bra DG_RAM_PR
DG_RAM_FAIL:
    lda #$02            // Red
    sta $2F
    lda #<STR_DG_FAIL
    sta $2C
    lda #>STR_DG_FAIL
    sta $2D
DG_RAM_PR:
    jsr APP_DRAW_STR

    // --- Test 2: ROM CRC-16 ($8000-$FFFF) ---
    lda #$04
    sta K_VIC_ROW
    lda #$02
    sta $2E
    lda #$0F
    sta $2F
    lda #<STR_DG_ROM
    sta $2C
    lda #>STR_DG_ROM
    sta $2D
    jsr APP_DRAW_STR

    stz K_START_L
    lda #$80
    sta K_START_H
    lda #$FF
    sta K_END_L
    sta K_END_H
    jsr K_CRC16         // A=lo, X=hi
    pha
    txa
    ldx #$03            // Cyan
    stx $2F
    jsr APP_DRAW_HEX
    pla
    jsr APP_DRAW_HEX

    // --- Test 3: VIA 6522 Timer 1 Countdown ---
    lda #$05
    sta K_VIC_ROW
    lda #$02
    sta $2E
    lda #$0F
    sta $2F
    lda #<STR_DG_VIA
    sta $2C
    lda #>STR_DG_VIA
    sta $2D
    jsr APP_DRAW_STR

    lda #$40
    sta $6004           // VIA_T1CL
    lda #$02
    sta $6005           // VIA_T1CH (starts T1 at $0240)
    ldx #$40            // ~320 cycles -> T1CH drops cleanly to $01
DG_VIA_W:
    dex
    bne DG_VIA_W
    lda $6005
    cmp #$02
    bcc DG_VIA_OK
    lda #$02
    sta $2F
    lda #<STR_DG_FAIL
    sta $2C
    lda #>STR_DG_FAIL
    sta $2D
    bra DG_VIA_PR
DG_VIA_OK:
    lda #$0D
    sta $2F
    lda #<STR_DG_OK
    sta $2C
    lda #>STR_DG_OK
    sta $2D
DG_VIA_PR:
    jsr APP_DRAW_STR

    // --- Test 3b: MOS 6581 SID ($4800-$481F) Arpeggio & OSC3 Check ---
    lda #$06
    sta K_VIC_ROW
    lda #$02
    sta $2E
    lda #$0F
    sta $2F
    lda #<STR_DG_SID
    sta $2C
    lda #>STR_DG_SID
    sta $2D
    jsr APP_DRAW_STR
    // Play a quick C-E-G triad across Voices 1..3 + verify POTX ($4819) == $FF
    lda #$0F
    sta $4818
    lda #$10            // C4 (~262 Hz -> $1125 at 1 MHz)
    sta $4800
    lda #$11
    sta $4801
    stz $4802
    lda #$08
    sta $4803
    lda #$08
    sta $4805
    lda #$08
    sta $4806
    lda #$41            // V1 Pulse gate ON
    sta $4804
    lda #$8A            // E4 (~330 Hz -> $158A)
    sta $4807
    lda #$15
    sta $4808
    lda #$08
    sta $480C
    lda #$08
    sta $480D
    lda #$11            // V2 Triangle gate ON
    sta $480B
    lda #$90            // G4 (~392 Hz -> $1990)
    sta $480E
    lda #$19
    sta $480F
    lda #$08
    sta $4813
    lda #$08
    sta $4814
    lda #$11            // V3 Triangle gate ON
    sta $4812
    lda $4819           // POTX should read $FF when SID is present
    cmp #$FF
    bne DG_SID_NO
    lda #$0D
    sta $2F
    lda #<STR_DG_OK
    sta $2C
    lda #>STR_DG_OK
    sta $2D
    bra DG_SID_PR
DG_SID_NO:
    lda #$02
    sta $2F
    lda #<STR_DG_FAIL
    sta $2C
    lda #>STR_DG_FAIL
    sta $2D
DG_SID_PR:
    jsr APP_DRAW_STR

    // --- Test 4: VIC 16-Color Palette Bar (row 8) ---
    lda #$08
    sta K_VIC_ROW
    ldx #$00
DG_PAL_L:
    txa
    asl
    clc
    adc #$04
    sta $2E
    txa
    asl
    asl
    asl
    asl
    ora #$01            // White hex digit on color X background
    cpx #$01
    bne DG_PAL_C
    lda #$10            // Black digit on White background
DG_PAL_C:
    tay
    phx
    txa
    ora #$30
    cmp #$3A
    bcc DG_PAL_D
    adc #$06
DG_PAL_D:
    ldx $2E
    jsr K_VIC_PLOT
    inx
    lda #' '
    jsr K_VIC_PLOT
    plx
    inx
    cpx #$10
    bcc DG_PAL_L

    // --- Test 5: All 256 Hybrid Glyphs ($00-$FF in 32x8 block, rows 10..17) ---
    stz $20             // glyph 0..255
    lda #$0A
    sta $21             // row 10..17
DG_GL_R:
    lda $21
    sta K_VIC_ROW
    ldx #$04            // start col 4
DG_GL_C:
    lda $20
    ldy #$0E            // Light blue for ROM ($00-$7F)
    bpl DG_GL_P
    ldy #$0D            // Light green for Custom RAM ($80-$FF)
DG_GL_P:
    jsr K_VIC_PLOT
    inc $20
    inx
    cpx #36
    bcc DG_GL_C
    inc $21
    lda $21
    cmp #18
    bcc DG_GL_R

    // Footer prompt
    lda #23
    sta K_VIC_ROW
    lda #$06
    sta $2E
    lda #$07
    sta $2F
    lda #<STR_DG_KEY
    sta $2C
    lda #>STR_DG_KEY
    sta $2D
    jsr APP_DRAW_STR

    // --- Test 6: Animate all 8 VIC Hardware Sprites until any key pressed ---
    // Use $20..$27 = sprite X (0..255), $28 = phase
    ldx #$07
DG_SP_I:
    txa
    asl
    asl
    asl
    asl
    asl
    sta $20,x
    dex
    bpl DG_SP_I

DG_ANIM:
    jsr K_VIC_VSYNC
    ldx #$00
DG_SP_L:
    lda $20,x
    clc
    adc #$02
    sta $20,x
    sta K_SPR_XL
    stz K_SPR_XH
    // Y = 148 + (x & 3)*8
    txa
    and #$03
    asl
    asl
    asl
    clc
    adc #148
    sta K_SPR_Y
    txa
    clc
    adc #$01            // Glyphs $01..$08 (smiley, heart, diamond, club, spade...)
    sta K_SPR_CH
    txa
    clc
    adc #$02            // Colors 2..9
    sta K_SPR_COL
    lda #$03            // Enabled + 2x scale
    sta K_SPR_FLG
    jsr K_VIC_SPRITE
    inx
    cpx #$08
    bcc DG_SP_L

    jsr K_CHKKEY
    bcc DG_ANIM
    jmp APP_EXIT

STR_DG_HDR:
    .text "BE6502 HARDWARE DIAGNOSTICS"
    .byte 0
STR_DG_RAM:
    .text "RAM $0300-$3EFF : "
    .byte 0
STR_DG_ROM:
    .text "ROM CRC-16      : $"
    .byte 0
STR_DG_VIA:
    .text "VIA 6522 TIMER1 : "
    .byte 0
STR_DG_SID:
    .text "SID 6581 $4800  : "
    .byte 0
STR_DG_OK:
    .text "PASS"
    .byte 0
STR_DG_FAIL:
    .text "FAIL"
    .byte 0
STR_DG_KEY:
    .text "PRESS ANY KEY TO EXIT"
    .byte 0
B1_END:
