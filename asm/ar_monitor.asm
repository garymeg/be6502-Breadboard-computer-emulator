// ============================================================================
// Action Replay / Final Cartridge Style 65C02 Monitor for be6502
// Placed at $C000-$FFFF alongside Microsoft BASIC ($8000-$A0C5).
//
// Commands:
//   ?                       Help
//   B                       Boot Microsoft BASIC ($8000)
//   R [reg val]             Display or modify registers (PC, A, X, Y, SP, P)
//   M [start] [end]         Memory hex + ASCII dump
//   : addr b1 [b2|"str"...] Write hex bytes / ASCII strings to memory
//   > addr b1 [b2|"str"...] Alias for :
//   D [start] [end]         Disassemble W65C02S instructions
//   A addr [instruction]    Assemble W65C02S instruction(s)
//   G [addr]                Go / Execute (or resume from BRK/NMI freeze)
//   F start end val         Fill memory range
//   T start end dest        Transfer / Copy memory range
//   C start end dest        Compare memory ranges
//   H start end b1|"str"    Hunt / Search memory
// ============================================================================

.label ACIA_DATA = $5000
.label ACIA_STATUS = $5001
.label ACIA_CMD = $5002
.label ACIA_CTRL = $5003

.label BASIC_COLD = $8000

// Zero-page scratch (saved/restored on freeze/G)
.label PTR_L = $F0
.label PTR_H = $F1
.label PTR2_L = $F2
.label PTR2_H = $F3
.label ZP_T0 = $F4
.label ZP_T1 = $F5
.label ZP_T2 = $F6
.label ZP_T3 = $F7

// Page 2 RAM layout (above $0200 input buffer, below BASIC $0300)
.label INBUF = $0200  // 128-byte input buffer ($0200-$027F)

.label SAV_PC_L = $0280
.label SAV_PC_H = $0281
.label SAV_A = $0282
.label SAV_X = $0283
.label SAV_Y = $0284
.label SAV_SP = $0285
.label SAV_P = $0286
.label FREEZE_FLG = $0287  // 0 = normal, 1 = came from BRK/NMI

.label CUR_L = $0288
.label CUR_H = $0289
.label END_L = $028A
.label END_H = $028B
.label DST_L = $028C
.label DST_H = $028D

.label TMP0 = $028E
.label TMP1 = $028F
.label TMP2 = $0290
.label TMP3 = $0291
.label TMP4 = $0292
.label TMP5 = $0293
.label IN_IDX = $0294
.label HUNT_LEN = $0295
.label ASM_MODE = $0296  // 0 = command prompt, 1 = interactive asm
.label ASM_OVER = $0297  // 1 = emit ESC[K before CRLF (overtype line)

.label ASM_M0 = $0298
.label ASM_M1 = $0299
.label ASM_M2 = $029A
.label ASM_MIDX = $029B
.label ASM_OPMODE = $029C
.label ASM_VALL = $029D
.label ASM_VALH = $029E
.label ASM_HASVAL = $029F

.label HUNT_BUF = $02A0  // 12-byte pattern buffer ($02A0-$02AB)
.label STEP_CNT = $02AC  // Single-step active BRK patch count (0..2)
.label STEP_A0L = $02AD  // Patch slot 0 addr lo
.label STEP_A0H = $02AE  // Patch slot 0 addr hi
.label STEP_B0  = $02AF  // Patch slot 0 original byte
.label STEP_A1L = $02B0  // Patch slot 1 addr lo
.label STEP_A1H = $02B1  // Patch slot 1 addr hi
.label STEP_B1  = $02B2  // Patch slot 1 original byte
.label BP_ACT   = $02B3  // Breakpoint: 0=off, 1=armed, 2=patched
.label BP_ADDRL = $02B4  // Breakpoint addr lo
.label BP_ADDRH = $02B5  // Breakpoint addr hi
.label BP_ORIG  = $02BD  // Breakpoint original byte (spare Page-2 slot)
.label ZP_SAVE = $02F0  // Saved $F0-$F7 ($02F0-$02F7)

// Addressing mode constants (must match build_ar_rom.py)
.label MODE_IMP = 0
.label MODE_ACC = 1
.label MODE_IMM = 2
.label MODE_ZP = 3
.label MODE_ZPX = 4
.label MODE_ZPY = 5
.label MODE_ABS = 6
.label MODE_ABX = 7
.label MODE_ABY = 8
.label MODE_IND = 9
.label MODE_IZX = 10
.label MODE_IZY = 11
.label MODE_IZP = 12
.label MODE_IAX = 13
.label MODE_REL = 14

    * = $C000 "Action Replay 65C02 Monitor"

// ============================================================================
// Reset & Interrupt Handlers
// ============================================================================
MON_RESET:
    sei
    cld
    ldx #$FF
    txs

    lda #$1F  // 8-N-1, 19200 baud
    sta ACIA_CTRL
    lda #$0B  // No parity, no echo, no IRQs
    sta ACIA_CMD

    stz SAV_A
    stz SAV_X
    stz SAV_Y
    lda #$FF
    sta SAV_SP
    lda #$20
    sta SAV_P
    lda #$00
    sta SAV_PC_L
    sta CUR_L
    lda #$03
    sta SAV_PC_H
    sta CUR_H
    stz FREEZE_FLG
    stz ASM_MODE
    stz ASM_OVER
    stz STEP_CNT
    stz BP_ACT

    lda #<STR_BANNER
    sta PTR2_L
    lda #>STR_BANNER
    sta PTR2_H
    jsr MON_PUTSTR
    jsr PUTCRLF
    jsr SHOW_REGS
    jmp MON_LOOP

MON_CLS:
    lda #$01
    sta $4907        // VIC_CMD_CLS: clear VIC video screen (no-op if unmapped)
    lda #<STR_CLS
    sta PTR2_L
    lda #>STR_CLS
    sta PTR2_H
    jmp MON_PUTSTR

MON_NMI:
    sta SAV_A
    stx SAV_X
    sty SAV_Y
    pla
    sta SAV_P
    pla
    sta SAV_PC_L
    pla
    sta SAV_PC_H
    tsx
    stx SAV_SP
    jsr SAVE_ZP
    lda #$01
    sta FREEZE_FLG
    stz ASM_MODE
    stz ASM_OVER
    jsr MON_CLS
    lda #<STR_BANNER
    sta PTR2_L
    lda #>STR_BANNER
    sta PTR2_H
    jsr MON_PUTSTR
    jsr PUTCRLF
    jsr SHOW_REGS
    jmp MON_LOOP

MON_IRQ:
    sta SAV_A
    stx SAV_X
    sty SAV_Y
    pla
    sta SAV_P
    pla
    sta SAV_PC_L
    pla
    sta SAV_PC_H
    tsx
    stx SAV_SP
    jsr SAVE_ZP

    // If BRK (B flag $10 set in saved P), adjust PC back by 2 to point at BRK
    lda SAV_P
    and #$10
    beq IRQ_CONT
    sec
    lda SAV_PC_L
    sbc #$02
    sta SAV_PC_L
    lda SAV_PC_H
    sbc #$00
    sta SAV_PC_H
IRQ_CONT:
    lda #$01
    sta FREEZE_FLG
    stz ASM_MODE
    stz ASM_OVER
    // Restore any active user breakpoint patch
    lda BP_ACT
    cmp #$02
    bne IRQ_NO_BP
    lda BP_ADDRL
    sta PTR_L
    lda BP_ADDRH
    sta PTR_H
    lda BP_ORIG
    sta (PTR_L)
    lda #$01
    sta BP_ACT
IRQ_NO_BP:
    // Check if we arrived from Single-Step (Z)
    lda STEP_CNT
    beq IRQ_NORMAL
    jsr STEP_RESTORE
    jsr SHOW_REGS
    lda SAV_PC_L
    sta PTR_L
    lda SAV_PC_H
    sta PTR_H
    jsr DIS_ONE_LINE
    jmp MON_LOOP
IRQ_NORMAL:
    // Check if we hit an armed user breakpoint (P)
    lda BP_ACT
    beq IRQ_STD_BRK
    lda SAV_PC_L
    cmp BP_ADDRL
    bne IRQ_STD_BRK
    lda SAV_PC_H
    cmp BP_ADDRH
    bne IRQ_STD_BRK
    lda #<STR_BP_HIT
    sta PTR2_L
    lda #>STR_BP_HIT
    sta PTR2_H
    jsr MON_PUTSTR
    jsr SHOW_REGS
    lda SAV_PC_L
    sta PTR_L
    lda SAV_PC_H
    sta PTR_H
    jsr DIS_ONE_LINE
    jmp MON_LOOP
IRQ_STD_BRK:
    jsr MON_CLS
    lda #<STR_BANNER
    sta PTR2_L
    lda #>STR_BANNER
    sta PTR2_H
    jsr MON_PUTSTR
    jsr PUTCRLF
    jsr SHOW_REGS
    jmp MON_LOOP

// Entry when returning to Monitor from Microsoft BASIC (MON / EXIT).
// Captures caller state so 'G' resumes BASIC cleanly; clears screen & prints regs.
MON_FROM_BASIC:
    sta SAV_A
    stx SAV_X
    sty SAV_Y
    php
    pla
    sta SAV_P
    // Pop JSR return address (target - 1) and add 1 for RTI resume via G
    pla
    clc
    adc #$01
    sta SAV_PC_L
    pla
    adc #$00
    sta SAV_PC_H
    tsx
    stx SAV_SP
    jsr SAVE_ZP
    lda #$01
    sta FREEZE_FLG
    stz ASM_MODE
    stz ASM_OVER
    jsr MON_CLS
    lda #<STR_BANNER
    sta PTR2_L
    lda #>STR_BANNER
    sta PTR2_H
    jsr MON_PUTSTR
    jsr PUTCRLF
    jsr SHOW_REGS
    jmp MON_LOOP

// Return point when user program called via G <addr> executes RTS
MON_RTS_RET:
    sta SAV_A
    stx SAV_X
    sty SAV_Y
    php
    pla
    sta SAV_P
    tsx
    stx SAV_SP
    jsr SAVE_ZP
    stz FREEZE_FLG
    stz ASM_MODE
    stz ASM_OVER
    jsr STEP_RESTORE
    jsr BP_RESTORE
    lda #<STR_RTS
    sta PTR2_L
    lda #>STR_RTS
    sta PTR2_H
    jsr MON_PUTSTR
    jsr SHOW_REGS
    jmp MON_LOOP

SAVE_ZP:
    ldx #$07
SZP_L:
    lda $F0,x
    sta ZP_SAVE,x
    dex
    bpl SZP_L
    rts

RESTORE_ZP:
    ldx #$07
RZP_L:
    lda ZP_SAVE,x
    sta $F0,x
    dex
    bpl RZP_L
    rts

// ============================================================================
// Main Command Loop
// ============================================================================
MON_LOOP:
    lda ASM_MODE
    beq ML_PROMPT
    // Interactive assembler prompt: ".A XXXX "
    lda #'.'
    jsr PUTCH
    lda #'A'
    jsr PUTCH
    jsr PUTSP
    lda CUR_H
    jsr PUTHEX
    lda CUR_L
    jsr PUTHEX
    jsr PUTSP
    jsr GETLINE
    ldx #$00
    jsr SKIP_SP
    lda INBUF,x
    bne ML_ASM_LINE
    jsr PUTLF
    stz ASM_MODE  // Empty line exits interactive assembler
    bra MON_LOOP
ML_ASM_LINE:
    jsr ASM_DO_LINE
    bra MON_LOOP

ML_PROMPT:
    lda #'.'
    jsr PUTCH
    jsr GETLINE
    ldx #$00
    jsr SKIP_SP
    lda INBUF,x
    bne MLP_CMD
    jsr PUTLF
    bra MON_LOOP
MLP_CMD:
    jsr UPCASE
    inx
    cmp #'A'
    beq DO_ASM_DIRECT
    pha
    jsr PUTLF
    pla

    cmp #'?'
    beq DO_HELP
    cmp #'B'
    beq DO_BASIC
    cmp #'R'
    beq DO_REGS
    cmp #'M'
    beq DO_MEM
    cmp #':'
    beq DO_WRITE
    cmp #'>'
    beq DO_WRITE
    cmp #'D'
    beq DO_DIS
    cmp #'G'
    beq DO_GO
    cmp #'F'
    beq DO_FILL
    cmp #'T'
    beq DO_TRANS
    cmp #'C'
    beq DO_COMP
    cmp #'H'
    beq DO_HUNT
    cmp #'S'
    beq DO_SAVE
    cmp #'L'
    beq DO_LOAD
    cmp #'V'
    beq DO_VERIFY
    cmp #'Z'
    beq DO_STEP
    cmp #'P'
    beq DO_BP
    cmp #'I'
    beq DO_IHEX
    cmp #'K'
    beq DO_CRC

    jsr PRINT_ERR
    jmp MON_LOOP

DO_ASM_DIRECT:
    jmp DO_ASM

DO_HELP:
    lda #<STR_HELP
    sta PTR2_L
    lda #>STR_HELP
    sta PTR2_H
    jsr MON_PUTSTR
    jmp MON_LOOP

DO_BASIC:
    jmp BASIC_COLD

DO_REGS:
    jsr CMD_REGS
    jmp MON_LOOP

DO_MEM:
    jsr CMD_MEM
    jmp MON_LOOP

DO_WRITE:
    jsr CMD_WRITE
    jmp MON_LOOP

DO_DIS:
    jsr CMD_DIS
    jmp MON_LOOP

DO_ASM:
    jsr CMD_ASM
    jmp MON_LOOP

DO_GO:
    jmp CMD_GO

DO_FILL:
    jsr CMD_FILL
    jmp MON_LOOP

DO_TRANS:
    jsr CMD_TRANS
    jmp MON_LOOP

DO_COMP:
    jsr CMD_COMP
    jmp MON_LOOP

DO_HUNT:
    jsr CMD_HUNT
    jmp MON_LOOP

DO_SAVE:
    jsr CMD_SAVE
    jmp MON_LOOP

DO_LOAD:
    jsr CMD_LOAD
    jmp MON_LOOP

DO_VERIFY:
    jsr CMD_VERIFY
    jmp MON_LOOP

DO_STEP:
    jmp CMD_STEP

DO_BP:
    jsr CMD_BP
    jmp MON_LOOP

DO_IHEX:
    jsr CMD_IHEX
    jmp MON_LOOP

DO_CRC:
    jsr CMD_CRC
    jmp MON_LOOP

// ============================================================================
// Serial & Formatting Helpers
// ============================================================================
GETCH:
    lda ACIA_STATUS
    and #$08
    beq GETCH
    lda ACIA_DATA
    rts

PUTCH:
    pha
PUTCH_W:
    lda ACIA_STATUS
    and #$10
    beq PUTCH_W
    pla
    sta ACIA_DATA
    rts

PUTCRLF:
    lda #$0D
    jsr PUTCH
PUTLF:
    lda #$0A
    jmp PUTCH

PUT_CLREOL:
    lda #$1B
    jsr PUTCH
    lda #'['
    jsr PUTCH
    lda #'K'
    jmp PUTCH

PUTSP:
    lda #' '
    jmp PUTCH

PUTHEX:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr PUTHEX_NIB
    pla
PUTHEX_NIB:
    and #$0F
    ora #$30
    cmp #$3A
    bcc PHN_OUT
    adc #$06
PHN_OUT:
    jmp PUTCH

MON_PUTSTR:
    ldy #$00
PS_LOOP:
    lda (PTR2_L),y
    beq PS_DONE
    jsr PUTCH
    iny
    bne PS_LOOP
    inc PTR2_H
    bra PS_LOOP
PS_DONE:
    rts

ASM_PRINT_ERR:
    jsr PUTLF
PRINT_ERR:
    lda #<STR_ERR
    sta PTR2_L
    lda #>STR_ERR
    sta PTR2_H
    jmp MON_PUTSTR

// Read line into INBUF ($0200), null-terminated
GETLINE:
    ldy #$00
GL_NEXT:
    jsr GETCH
    cmp #$0D  // CR
    beq GL_DONE
    cmp #$0A  // LF
    beq GL_DONE
    cmp #$08  // Backspace
    beq GL_BS
    cmp #$7F  // DEL
    beq GL_BS
    cmp #$20
    bcc GL_NEXT  // Ignore other control chars
    cpy #$7E
    bcs GL_NEXT  // Buffer full
    sta INBUF,y
    jsr PUTCH
    iny
    bra GL_NEXT
GL_BS:
    cpy #$00
    beq GL_NEXT
    dey
    lda #$08
    jsr PUTCH
    jsr PUTSP
    lda #$08
    jsr PUTCH
    bra GL_NEXT
GL_DONE:
    lda #$00
    sta INBUF,y
    lda #$0D  // CR only (caller emits LF or overtypes line)
    jmp PUTCH

UPCASE:
    cmp #'a'
    bcc UC_DONE
    cmp #'z'+1
    bcs UC_DONE
    and #$DF
UC_DONE:
    rts

SKIP_SP:
    lda INBUF,x
    cmp #' '
    bne SS_DONE
    inx
    bra SKIP_SP
SS_DONE:
    rts

// Parse 1-4 hex digits at INBUF,X -> TMP0 (lo), TMP1 (hi).
// Returns C=1 if >=1 digit parsed, C=0 if no hex digits.
PARSE_HEX:
    jsr SKIP_SP
    stz TMP0
    stz TMP1
    stz TMP2  // Digit count
PH_LOOP:
    lda INBUF,x
    jsr UPCASE
    cmp #'0'
    bcc PH_END
    cmp #'9'+1
    bcc PH_DIG
    cmp #'A'
    bcc PH_END
    cmp #'F'+1
    bcs PH_END
    sec
    sbc #$07  // 'A'..'F' -> $3A..$3F
PH_DIG:
    and #$0F
    ldy #$04
PH_SH:
    asl TMP0
    rol TMP1
    dey
    bne PH_SH
    ora TMP0
    sta TMP0
    inc TMP2
    inx
    bra PH_LOOP
PH_END:
    lda TMP2
    beq PH_NONE
    sec
    rts
PH_NONE:
    clc
    rts

// Helper: copy TMP0/1 -> PTR_L/H
TMP_TO_PTR:
    lda TMP0
    sta PTR_L
    lda TMP1
    sta PTR_H
    rts

// Helper: copy CUR_L/H -> PTR_L/H
CUR_TO_PTR:
    lda CUR_L
    sta PTR_L
    lda CUR_H
    sta PTR_H
    rts

// Helper: copy PTR_L/H -> CUR_L/H
PTR_TO_CUR:
    lda PTR_L
    sta CUR_L
    lda PTR_H
    sta CUR_H
    rts

// Helper: increment PTR_L/H
INC_PTR:
    inc PTR_L
    bne IP_DONE
    inc PTR_H
IP_DONE:
    rts

// Helper: compare PTR <= END (returns C=1 if PTR <= END, C=0 if PTR > END)
PTR_LE_END:
    lda END_H
    cmp PTR_H
    bcc PLE_NO
    bne PLE_YES
    lda END_L
    cmp PTR_L
    bcc PLE_NO
PLE_YES:
    sec
    rts
PLE_NO:
    clc
    rts

// ============================================================================
// R: Display / Modify Registers
// ============================================================================
CMD_REGS:
    jsr SKIP_SP
    lda INBUF,x
    bne CR_NOT_EMPTY
    jmp SHOW_REGS
CR_NOT_EMPTY:
    jsr UPCASE
    cmp #'P'
    beq CR_P_OR_PC
    cmp #'A'
    beq CR_A
    cmp #'X'
    beq CR_X
    cmp #'Y'
    beq CR_Y
    cmp #'S'
    beq CR_SP
    jmp PRINT_ERR

CR_P_OR_PC:
    inx
    lda INBUF,x
    jsr UPCASE
    cmp #'C'
    beq CR_PC
    jsr PARSE_HEX
    bcc CR_ERR
    lda TMP0
    sta SAV_P
    bra SHOW_REGS
CR_PC:
    inx
    jsr PARSE_HEX
    bcc CR_ERR
    lda TMP0
    sta SAV_PC_L
    lda TMP1
    sta SAV_PC_H
    bra SHOW_REGS
CR_A:
    inx
    jsr PARSE_HEX
    bcc CR_ERR
    lda TMP0
    sta SAV_A
    bra SHOW_REGS
CR_X:
    inx
    jsr PARSE_HEX
    bcc CR_ERR
    lda TMP0
    sta SAV_X
    bra SHOW_REGS
CR_Y:
    inx
    jsr PARSE_HEX
    bcc CR_ERR
    lda TMP0
    sta SAV_Y
    bra SHOW_REGS
CR_SP:
    inx
    lda INBUF,x
    jsr UPCASE
    cmp #'P'
    bne CR_SP_V
    inx
CR_SP_V:
    jsr PARSE_HEX
    bcc CR_ERR
    lda TMP0
    sta SAV_SP
    bra SHOW_REGS
CR_ERR:
    jmp PRINT_ERR

SHOW_REGS:
    lda #<STR_REG_HDR
    sta PTR2_L
    lda #>STR_REG_HDR
    sta PTR2_H
    jsr MON_PUTSTR

    lda SAV_PC_H
    jsr PUTHEX
    lda SAV_PC_L
    jsr PUTHEX
    jsr PUTSP

    lda SAV_A
    jsr PUTHEX
    jsr PUTSP

    lda SAV_X
    jsr PUTHEX
    jsr PUTSP

    lda SAV_Y
    jsr PUTHEX
    jsr PUTSP

    lda SAV_SP
    jsr PUTHEX
    jsr PUTSP

    // Print NV-BDIZC
    ldx #$00
    lda SAV_P
    sta TMP0
SR_FLG:
    asl TMP0
    bcc SR_OFF
    lda STR_FLAGS,x
    bra SR_OUT
SR_OFF:
    lda #'.'
SR_OUT:
    jsr PUTCH
    inx
    cpx #$08
    bne SR_FLG
    jmp PUTCRLF

// ============================================================================
// M [start] [end]: Memory Hex + ASCII Dump
// ============================================================================
CMD_MEM:
    jsr PARSE_HEX
    bcc CM_NOSTART
    lda TMP0
    sta CUR_L
    lda TMP1
    sta CUR_H
CM_NOSTART:
    jsr PARSE_HEX
    bcs CM_HASEND
    // Default end = min(CUR + $7F, $FFFF) (128 bytes)
    clc
    lda CUR_L
    adc #$7F
    sta END_L
    lda CUR_H
    adc #$00
    sta END_H
    bcc CM_START
    lda #$FF
    sta END_L
    sta END_H
    bra CM_START
CM_HASEND:
    lda TMP0
    sta END_L
    lda TMP1
    sta END_H
CM_START:
    jsr CUR_TO_PTR
CM_LINE:
    jsr PTR_LE_END
    bcc CM_DONE

    // Print "XXXX: "
    lda PTR_H
    jsr PUTHEX
    lda PTR_L
    jsr PUTHEX
    lda #':'
    jsr PUTCH
    jsr PUTSP

    // Print 16 hex bytes
    ldy #$00
CM_HEX:
    lda (PTR_L),y
    jsr PUTHEX
    jsr PUTSP
    cpy #$07
    bne CM_H2
    jsr PUTSP
CM_H2:
    iny
    cpy #$10
    bne CM_HEX

    // Print "|................|"
    lda #'|'
    jsr PUTCH
    ldy #$00
CM_ASC:
    lda (PTR_L),y
    cmp #$20
    bcc CM_DOT
    cmp #$7F
    bcc CM_ACH
CM_DOT:
    lda #'.'
CM_ACH:
    jsr PUTCH
    iny
    cpy #$10
    bne CM_ASC
    lda #'|'
    jsr PUTCH
    jsr PUTCRLF

    // Advance PTR by 16
    clc
    lda PTR_L
    adc #$10
    sta PTR_L
    lda PTR_H
    adc #$00
    sta PTR_H
    // Stop if wrapped past $FFFF
    bcc CM_LINE
    lda END_H
    cmp #$FF
    beq CM_DONE_NOW
    bra CM_LINE
CM_DONE:
    jsr PTR_TO_CUR
CM_DONE_NOW:
    rts

// ============================================================================
// : / > addr b1 [b2 | "string" ...]: Write Memory
// ============================================================================
CMD_WRITE:
    jsr PARSE_HEX
    bcs CW_ADDR_OK
    jmp PRINT_ERR
CW_ADDR_OK:
    jsr TMP_TO_PTR
CW_NEXT:
    jsr SKIP_SP
    lda INBUF,x
    beq CW_DONE
    cmp #'"'
    beq CW_STR
    jsr PARSE_HEX
    bcc CW_ERR
    lda TMP0
    ldy #$00
    sta (PTR_L),y
    jsr INC_PTR
    bra CW_NEXT
CW_STR:
    inx
CW_SLOOP:
    lda INBUF,x
    beq CW_DONE
    inx
    cmp #'"'
    beq CW_NEXT
    ldy #$00
    sta (PTR_L),y
    jsr INC_PTR
    bra CW_SLOOP
CW_ERR:
    jmp PRINT_ERR
CW_DONE:
    jsr PTR_TO_CUR
    rts

// ============================================================================
// F start end val: Fill Memory
// ============================================================================
CMD_FILL:
    jsr PARSE_HEX
    bcc CF_ERR
    jsr TMP_TO_PTR
    jsr PARSE_HEX
    bcc CF_ERR
    lda TMP0
    sta END_L
    lda TMP1
    sta END_H
    jsr PARSE_HEX
    bcc CF_ERR
    lda TMP0
    sta TMP3  // Fill byte
CF_LOOP:
    lda TMP3
    ldy #$00
    sta (PTR_L),y
    lda PTR_L
    cmp END_L
    bne CF_NEXT
    lda PTR_H
    cmp END_H
    beq CF_DONE
CF_NEXT:
    jsr INC_PTR
    bra CF_LOOP
CF_DONE:
    rts
CF_ERR:
    jmp PRINT_ERR

// ============================================================================
// T start end dest: Transfer / Copy Memory (handles overlap)
// ============================================================================
CMD_TRANS:
    jsr PARSE_HEX
    bcc CF_ERR
    jsr TMP_TO_PTR  // PTR = src start
    jsr PARSE_HEX
    bcc CF_ERR
    lda TMP0
    sta END_L
    lda TMP1
    sta END_H
    jsr PARSE_HEX
    bcc CF_ERR
    lda TMP0
    sta PTR2_L
    lda TMP1
    sta PTR2_H  // PTR2 = dest

    // Calculate length = END - PTR
    sec
    lda END_L
    sbc PTR_L
    sta TMP4  // len_lo
    lda END_H
    sbc PTR_H
    sta TMP5  // len_hi
    bcc CT_ERR  // end < start

    // If dest > src, copy backwards to handle overlap
    lda PTR_H
    cmp PTR2_H
    bcc CT_BACK
    bne CT_FWD
    lda PTR_L
    cmp PTR2_L
    bcc CT_BACK

CT_FWD:
    ldy #$00
    lda (PTR_L),y
    sta (PTR2_L),y
    lda PTR_L
    cmp END_L
    bne CT_FN
    lda PTR_H
    cmp END_H
    beq CT_DONE
CT_FN:
    jsr INC_PTR
    inc PTR2_L
    bne CT_FWD
    inc PTR2_H
    bra CT_FWD

CT_BACK:
    // PTR = END, PTR2 = dest + len
    lda END_L
    sta PTR_L
    lda END_H
    sta PTR_H
    clc
    lda PTR2_L
    adc TMP4
    sta PTR2_L
    lda PTR2_H
    adc TMP5
    sta PTR2_H
    // Save original start in TMP0/1
    // (Recalculate start = END - len? Better: use END_L/H as start? No, save start!)
    // Actually TMP4/5 is len, so decrement TMP4/5 down to 0!
CT_BLOOP:
    ldy #$00
    lda (PTR_L),y
    sta (PTR2_L),y
    lda TMP4
    ora TMP5
    beq CT_DONE
    lda TMP4
    bne CT_BDEC
    dec TMP5
CT_BDEC:
    dec TMP4
    lda PTR_L
    bne CT_B1
    dec PTR_H
CT_B1:
    dec PTR_L
    lda PTR2_L
    bne CT_B2
    dec PTR2_H
CT_B2:
    dec PTR2_L
    bra CT_BLOOP
CT_DONE:
    rts
CT_ERR:
    jmp PRINT_ERR

// ============================================================================
// C start end dest: Compare Memory
// ============================================================================
CMD_COMP:
    jsr PARSE_HEX
    bcc CC_ERR
    jsr TMP_TO_PTR
    jsr PARSE_HEX
    bcc CC_ERR
    lda TMP0
    sta END_L
    lda TMP1
    sta END_H
    jsr PARSE_HEX
    bcc CC_ERR
    lda TMP0
    sta PTR2_L
    lda TMP1
    sta PTR2_H
CC_LOOP:
    ldy #$00
    lda (PTR_L),y
    cmp (PTR2_L),y
    beq CC_SAME
    pha
    lda PTR_H
    jsr PUTHEX
    lda PTR_L
    jsr PUTHEX
    lda #':'
    jsr PUTCH
    jsr PUTSP
    pla
    jsr PUTHEX
    lda #'!'
    jsr PUTCH
    ldy #$00
    lda (PTR2_L),y
    jsr PUTHEX
    jsr PUTCRLF
CC_SAME:
    lda PTR_L
    cmp END_L
    bne CC_NEXT
    lda PTR_H
    cmp END_H
    beq CC_DONE
CC_NEXT:
    jsr INC_PTR
    inc PTR2_L
    bne CC_LOOP
    inc PTR2_H
    bra CC_LOOP
CC_DONE:
    rts
CC_ERR:
    jmp PRINT_ERR

// ============================================================================
// H start end pattern: Hunt / Search Memory
// ============================================================================
CMD_HUNT:
    jsr PARSE_HEX
    bcc CC_ERR
    jsr TMP_TO_PTR
    jsr PARSE_HEX
    bcc CC_ERR
    lda TMP0
    sta END_L
    lda TMP1
    sta END_H

    stz HUNT_LEN
CH_PARSE:
    jsr SKIP_SP
    lda INBUF,x
    beq CH_SEARCH
    cmp #'"'
    beq CH_STR
    jsr PARSE_HEX
    bcc CC_ERR
    ldy HUNT_LEN
    cpy #$0C
    bcs CH_SEARCH
    lda TMP0
    sta HUNT_BUF,y
    inc HUNT_LEN
    bra CH_PARSE
CH_STR:
    inx
CH_SLOOP:
    lda INBUF,x
    beq CH_SEARCH
    inx
    cmp #'"'
    beq CH_PARSE
    ldy HUNT_LEN
    cpy #$0C
    bcs CH_SLOOP
    sta HUNT_BUF,y
    inc HUNT_LEN
    bra CH_SLOOP

CH_SEARCH:
    lda HUNT_LEN
    beq CH_ERR
CH_LOOP:
    ldy #$00
CH_CMP:
    lda (PTR_L),y
    cmp HUNT_BUF,y
    bne CH_NEXT
    iny
    cpy HUNT_LEN
    bne CH_CMP
    // Match found!
    lda PTR_H
    jsr PUTHEX
    lda PTR_L
    jsr PUTHEX
    jsr PUTCRLF
CH_NEXT:
    lda PTR_L
    cmp END_L
    bne CH_ADV
    lda PTR_H
    cmp END_H
    beq CH_DONE
CH_ADV:
    jsr INC_PTR
    bra CH_LOOP
CH_DONE:
    rts
CH_ERR:
    jmp PRINT_ERR

// ============================================================================
// S start end [name]: Save Memory Range to Virtual Tape
// L [name] [addr]:    Load from Virtual Tape (optional filename & override addr)
// V [name] [addr]:    Verify Virtual Tape against RAM
// ============================================================================
MON_CLEAR_NAME:
    lda #$00
    ldy #$0F
MCN_LP:
    sta K_NAME,y
    dey
    bpl MCN_LP
    rts

// Parse optional quoted ("NAME") or bare (NAME) filename into K_NAME ($02D0-$02DF)
MON_READ_NAME:
    jsr SKIP_SP
    lda INBUF,x
    beq MRN_DONE
    cmp #'"'
    bne MRN_BARE
    inx
    ldy #$00
MRN_QL:
    lda INBUF,x
    beq MRN_DONE
    inx
    cmp #'"'
    beq MRN_DONE
    cpy #$0F
    bcs MRN_QL
    sta K_NAME,y
    iny
    bra MRN_QL
MRN_BARE:
    ldy #$00
MRN_BL:
    lda INBUF,x
    beq MRN_DONE
    cmp #' '
    beq MRN_DONE
    inx
    cpy #$0F
    bcs MRN_BL
    sta K_NAME,y
    iny
    bra MRN_BL
MRN_DONE:
    rts

// Parse optional [name] and/or [addr] in either order for L / V commands
MON_PARSE_LV_ARGS:
    stz K_FLAGS
    jsr MON_CLEAR_NAME
    jsr SKIP_SP
    lda INBUF,x
    beq MPLV_DONE
    cmp #'"'
    beq MPLV_NAME_FIRST
    // Try parsing a standalone 1-4 digit hex address first
    phx
    jsr PARSE_HEX
    bcc MPLV_NOT_ADDR
    lda TMP2
    cmp #$05
    bcs MPLV_NOT_ADDR
    lda INBUF,x
    beq MPLV_IS_ADDR
    cmp #' '
    bne MPLV_NOT_ADDR
MPLV_IS_ADDR:
    pla  // Discard saved X
    lda TMP0
    sta K_START_L
    lda TMP1
    sta K_START_H
    lda #$01  // Override load address
    sta K_FLAGS
    jmp MON_READ_NAME  // Optional trailing filename (e.g. L 0500 "HELLO")
MPLV_NOT_ADDR:
    plx  // Restore X -> treat token as bare filename (e.g. L CODEBREAKER)
MPLV_NAME_FIRST:
    jsr MON_READ_NAME
    jsr PARSE_HEX
    bcc MPLV_DONE
    lda TMP0
    sta K_START_L
    lda TMP1
    sta K_START_H
    lda #$01
    sta K_FLAGS
MPLV_DONE:
    rts

CMD_SAVE:
    jsr PARSE_HEX
    bcc CS_ERR
    lda TMP0
    sta K_START_L
    lda TMP1
    sta K_START_H
    jsr PARSE_HEX
    bcc CS_ERR
    lda TMP0
    sta K_END_L
    lda TMP1
    sta K_END_H
    jsr MON_CLEAR_NAME
    jsr MON_READ_NAME
    lda #$01  // BIN file type
    sta K_FTYPE
    ldx #<KSTR_SAVING
    ldy #>KSTR_SAVING
    jsr KRN_PUTSTR
    jsr KRN_TAPE_SAVE
    ldx #<KSTR_SAVED
    ldy #>KSTR_SAVED
    jmp KRN_PUTSTR
CS_ERR:
    jmp PRINT_ERR

CMD_LOAD:
    jsr MON_PARSE_LV_ARGS
    ldx #<KSTR_LOADING
    ldy #>KSTR_LOADING
    jsr KRN_PUTSTR
    jsr KRN_TAPE_LOAD
    bcs CL_ERR
    jmp K_PRINT_FOUND
CL_ERR:
    jmp K_PRINT_TAPE_ERR

CMD_VERIFY:
    jsr MON_PARSE_LV_ARGS
    ldx #<KSTR_LOADING
    ldy #>KSTR_LOADING
    jsr KRN_PUTSTR
    jsr KRN_TAPE_VER
    bcs CV_ERR
    jsr K_PRINT_FOUND
    ldx #<STR_VER_OK
    ldy #>STR_VER_OK
    jmp KRN_PUTSTR
CV_ERR:
    jmp K_PRINT_TAPE_ERR

// ============================================================================
// G [addr]: Go / Execute
// ============================================================================
CMD_GO:
    jsr PARSE_HEX
    bcs CG_ADDR
    // No address: resume from SAV_PC (via RTI if frozen, or JMP)
    lda FREEZE_FLG
    beq CG_JMP
    jsr BP_INSTALL
    jsr RESTORE_ZP
    ldx SAV_SP
    txs
    lda SAV_PC_H
    pha
    lda SAV_PC_L
    pha
    lda SAV_P
    pha
    lda SAV_A
    ldx SAV_X
    ldy SAV_Y
    rti

CG_ADDR:
    lda TMP0
    sta SAV_PC_L
    lda TMP1
    sta SAV_PC_H
CG_JMP:
    jsr BP_INSTALL
    stz FREEZE_FLG
    jsr RESTORE_ZP
    ldx SAV_SP
    txs
    // Push MON_RTS_RET - 1 so RTS returns to monitor
    lda #>(MON_RTS_RET - 1)
    pha
    lda #<(MON_RTS_RET - 1)
    pha
    lda SAV_P
    pha
    lda SAV_A
    ldx SAV_X
    ldy SAV_Y
    plp
    jmp (SAV_PC_L)

// ============================================================================
// D [start] [end]: Disassembler
// ============================================================================
CMD_DIS:
    jsr PARSE_HEX
    bcc CD_NOSTART
    lda TMP0
    sta CUR_L
    lda TMP1
    sta CUR_H
CD_NOSTART:
    jsr PARSE_HEX
    bcs CD_HASEND
    // Default: 16 instructions
    jsr CUR_TO_PTR
    lda #$10
    sta TMP4
CD_CNT_LOOP:
    jsr DIS_ONE_LINE
    dec TMP4
    bne CD_CNT_LOOP
    jsr PTR_TO_CUR
    rts
CD_HASEND:
    lda TMP0
    sta END_L
    lda TMP1
    sta END_H
    jsr CUR_TO_PTR
CD_RANGE_LOOP:
    jsr PTR_LE_END
    bcc CD_DONE
    jsr DIS_ONE_LINE
    bcs CD_DONE_NOW
    bra CD_RANGE_LOOP
CD_DONE:
    jsr PTR_TO_CUR
CD_DONE_NOW:
    rts

// Disassemble 1 instruction at PTR_L/H, advancing PTR_L/H
DIS_ONE_LINE:
    lda ASM_OVER
    beq DOL_ADDR
    lda #'.'
    jsr PUTCH
    lda #'A'
    jsr PUTCH
    jsr PUTSP
DOL_ADDR:
    lda PTR_H
    jsr PUTHEX
    lda PTR_L
    jsr PUTHEX
    lda #':'
    jsr PUTCH
    jsr PUTSP

    ldy #$00
    lda (PTR_L),y
    tax  // X = opcode
    // Check W65C02S Rockwell bit ops: $x7 (RMB/SMB) and $xF (BBR/BBS)
    and #$0F
    cmp #$07
    bne DOL_CHK_BB
    jmp DOL_ROCK_MB
DOL_CHK_BB:
    cmp #$0F
    bne DOL_STD_OP
    jmp DOL_ROCK_BB
DOL_STD_OP:
    lda OP_MODE,x
    sta ZP_T0  // ZP_T0 = mode
    lda OP_MNEM,x
    sta ZP_T1  // ZP_T1 = mnem idx

    // Determine length (1, 2, or 3)
    lda ZP_T0
    cmp #MODE_IMP
    beq DOL_LEN1
    cmp #MODE_ACC
    beq DOL_LEN1
    cmp #MODE_ABS
    beq DOL_LEN3
    cmp #MODE_ABX
    beq DOL_LEN3
    cmp #MODE_ABY
    beq DOL_LEN3
    cmp #MODE_IND
    beq DOL_LEN3
    cmp #MODE_IAX
    beq DOL_LEN3
    lda #$02
    bra DOL_PRBYTES
DOL_LEN1:
    lda #$01
    bra DOL_PRBYTES
DOL_LEN3:
    lda #$03
DOL_PRBYTES:
    sta ZP_T2  // ZP_T2 = instruction length

    // Print 1..3 hex bytes padded to 9 chars
    ldy #$00
DOL_PB_L:
    lda (PTR_L),y
    jsr PUTHEX
    jsr PUTSP
    iny
    cpy ZP_T2
    bne DOL_PB_L
DOL_PAD:
    cpy #$03
    beq DOL_MNEM
    jsr PUTSP
    jsr PUTSP
    jsr PUTSP
    iny
    bra DOL_PAD

DOL_MNEM:
    jsr PUTSP
    // Multiply ZP_T1 by 3 -> offset in MNEM_TBL
    lda ZP_T1
    asl
    clc
    adc ZP_T1
    tax
    lda MNEM_TBL,x
    jsr PUTCH
    lda MNEM_TBL+1,x
    jsr PUTCH
    lda MNEM_TBL+2,x
    jsr PUTCH

    lda ZP_T0
    bne DOL_HAS_OP
    jmp DOL_END_LINE  // MODE_IMP -> no operand
DOL_HAS_OP:
    jsr PUTSP

    lda ZP_T0
    cmp #MODE_ACC
    bne DOL_CHK_IMM
    lda #'A'
    jsr PUTCH
    jmp DOL_END_LINE

DOL_CHK_IMM:
    cmp #MODE_IMM
    bne DOL_CHK_ZP
    lda #'#'
    jsr PUTCH
    lda #'$'
    jsr PUTCH
    ldy #$01
    lda (PTR_L),y
    jsr PUTHEX
    jmp DOL_END_LINE

DOL_CHK_ZP:
    cmp #MODE_ZP
    bne DOL_CHK_ZPX
    lda #'$'
    jsr PUTCH
    ldy #$01
    lda (PTR_L),y
    jsr PUTHEX
    jmp DOL_END_LINE

DOL_CHK_ZPX:
    cmp #MODE_ZPX
    bne DOL_CHK_ZPY
    lda #'$'
    jsr PUTCH
    ldy #$01
    lda (PTR_L),y
    jsr PUTHEX
    jsr PUT_COMMAX
    jmp DOL_END_LINE

DOL_CHK_ZPY:
    cmp #MODE_ZPY
    bne DOL_CHK_ABS
    lda #'$'
    jsr PUTCH
    ldy #$01
    lda (PTR_L),y
    jsr PUTHEX
    jsr PUT_COMMAY
    jmp DOL_END_LINE

DOL_CHK_ABS:
    cmp #MODE_ABS
    bne DOL_CHK_ABX
    jsr PUT_ABS
    jmp DOL_END_LINE

DOL_CHK_ABX:
    cmp #MODE_ABX
    bne DOL_CHK_ABY
    jsr PUT_ABS
    jsr PUT_COMMAX
    jmp DOL_END_LINE

DOL_CHK_ABY:
    cmp #MODE_ABY
    bne DOL_CHK_IND
    jsr PUT_ABS
    jsr PUT_COMMAY
    jmp DOL_END_LINE

DOL_CHK_IND:
    cmp #MODE_IND
    bne DOL_CHK_IZX
    lda #'('
    jsr PUTCH
    jsr PUT_ABS
    lda #')'
    jsr PUTCH
    jmp DOL_END_LINE

DOL_CHK_IZX:
    cmp #MODE_IZX
    bne DOL_CHK_IZY
    lda #'('
    jsr PUTCH
    lda #'$'
    jsr PUTCH
    ldy #$01
    lda (PTR_L),y
    jsr PUTHEX
    jsr PUT_COMMAX
    lda #')'
    jsr PUTCH
    jmp DOL_END_LINE

DOL_CHK_IZY:
    cmp #MODE_IZY
    bne DOL_CHK_IZP
    lda #'('
    jsr PUTCH
    lda #'$'
    jsr PUTCH
    ldy #$01
    lda (PTR_L),y
    jsr PUTHEX
    lda #')'
    jsr PUTCH
    jsr PUT_COMMAY
    bra DOL_END_LINE

DOL_CHK_IZP:
    cmp #MODE_IZP
    bne DOL_CHK_IAX
    lda #'('
    jsr PUTCH
    lda #'$'
    jsr PUTCH
    ldy #$01
    lda (PTR_L),y
    jsr PUTHEX
    lda #')'
    jsr PUTCH
    bra DOL_END_LINE

DOL_CHK_IAX:
    cmp #MODE_IAX
    bne DOL_REL
    lda #'('
    jsr PUTCH
    jsr PUT_ABS
    jsr PUT_COMMAX
    lda #')'
    jsr PUTCH
    bra DOL_END_LINE

DOL_REL:
    // Target = PTR + 2 + signed(op1)
    ldy #$01
    lda (PTR_L),y
    sta ZP_T3
    lda #$00
    bit ZP_T3
    bpl DOL_REL_POS
    lda #$FF
DOL_REL_POS:
    pha  // Sign-ext high byte
    clc
    lda PTR_L
    adc #$02
    tay
    lda PTR_H
    adc #$00
    tax  // X:Y = PTR + 2
    clc
    tya
    adc ZP_T3
    tay
    stx TMP0
    pla  // Sign-ext high byte (does not affect C)
    adc TMP0  // Add high byte of (PTR + 2) + carry
    pha  // Target Hi
    lda #'$'
    jsr PUTCH
    pla
    jsr PUTHEX
    tya
    jsr PUTHEX

DOL_END_LINE:
    lda ASM_OVER
    beq DOL_NO_CLR
    stz ASM_OVER
    jsr PUT_CLREOL
DOL_NO_CLR:
    jsr PUTCRLF
    clc
    lda PTR_L
    adc ZP_T2
    sta PTR_L
    lda PTR_H
    adc #$00
    sta PTR_H
    rts

// Disassemble RMB0-7 / SMB0-7 ($x7: 2 bytes, zp)
DOL_ROCK_MB:
    stx ZP_T0  // Save opcode
    lda #$02
    sta ZP_T2
    ldy #$00
    lda (PTR_L),y
    jsr PUTHEX
    jsr PUTSP
    iny
    lda (PTR_L),y
    jsr PUTHEX
    jsr PUTSP
    jsr PUTSP
    jsr PUTSP
    jsr PUTSP
    jsr PUTSP
    lda #'R'
    bit ZP_T0
    bpl DOL_RMB_CH
    lda #'S'
DOL_RMB_CH:
    jsr PUTCH
    lda #'M'
    jsr PUTCH
    lda #'B'
    jsr PUTCH
    lda ZP_T0
    lsr
    lsr
    lsr
    lsr
    and #$07
    ora #'0'
    jsr PUTCH
    jsr PUTSP
    lda #'$'
    jsr PUTCH
    ldy #$01
    lda (PTR_L),y
    jsr PUTHEX
    jmp DOL_END_LINE

// Disassemble BBR0-7 / BBS0-7 ($xF: 3 bytes, zp,rel)
DOL_ROCK_BB:
    stx ZP_T0  // Save opcode
    lda #$03
    sta ZP_T2
    ldy #$00
DOL_BB_PB:
    lda (PTR_L),y
    jsr PUTHEX
    jsr PUTSP
    iny
    cpy #$03
    bne DOL_BB_PB
    jsr PUTSP
    lda #'B'
    jsr PUTCH
    lda #'B'
    jsr PUTCH
    lda #'R'
    bit ZP_T0
    bpl DOL_BBR_CH
    lda #'S'
DOL_BBR_CH:
    jsr PUTCH
    lda ZP_T0
    lsr
    lsr
    lsr
    lsr
    and #$07
    ora #'0'
    jsr PUTCH
    jsr PUTSP
    lda #'$'
    jsr PUTCH
    ldy #$01
    lda (PTR_L),y
    jsr PUTHEX
    lda #','
    jsr PUTCH
    // Target = PTR + 3 + signed(op2)
    ldy #$02
    lda (PTR_L),y
    sta ZP_T3
    lda #$00
    bit ZP_T3
    bpl DOL_BBR_POS
    lda #$FF
DOL_BBR_POS:
    pha
    clc
    lda PTR_L
    adc #$03
    tay
    lda PTR_H
    adc #$00
    tax
    clc
    tya
    adc ZP_T3
    tay
    stx TMP0
    pla
    adc TMP0
    pha
    lda #'$'
    jsr PUTCH
    pla
    jsr PUTHEX
    tya
    jsr PUTHEX
    jmp DOL_END_LINE

PUT_ABS:
    lda #'$'
    jsr PUTCH
    ldy #$02
    lda (PTR_L),y
    jsr PUTHEX
    ldy #$01
    lda (PTR_L),y
    jmp PUTHEX

PUT_COMMAX:
    lda #','
    jsr PUTCH
    lda #'X'
    jmp PUTCH

PUT_COMMAY:
    lda #','
    jsr PUTCH
    lda #'Y'
    jmp PUTCH

// ============================================================================
// A addr [instruction]: Interactive / One-shot W65C02S Assembler
// ============================================================================
CMD_ASM:
    jsr SKIP_SP
    lda INBUF,x
    bne CA_HAS_ARG
    jsr PUTLF
    stz ASM_MODE
    rts
CA_HAS_ARG:
    jsr PARSE_HEX
    bcs CA_ADDR
    jmp ASM_PRINT_ERR
CA_ADDR:
    lda TMP0
    sta CUR_L
    lda TMP1
    sta CUR_H
    jsr SKIP_SP
    lda INBUF,x
    bne CA_ONESHOT
    jsr PUTLF
    lda #$01
    sta ASM_MODE
    rts
CA_ONESHOT:
    jmp ASM_DO_LINE

ASM_DO_LINE:
    jsr SKIP_SP
    ldy #$00
ADL2_M:
    lda INBUF,x
    beq ADL2_ERR
    jsr UPCASE
    cmp #'A'
    bcc ADL2_ERR
    cmp #'Z'+1
    bcs ADL2_ERR
    sta ASM_M0,y
    inx
    iny
    cpy #$03
    bne ADL2_M
    lda INBUF,x
    beq ADL2_OK
    cmp #' '
    beq ADL2_OK
    // Check 4-char Rockwell bit mnemonics: RMB0-7, SMB0-7, BBR0-7, BBS0-7
    cmp #'0'
    bcc ADL2_ERR_0
    cmp #'8'
    bcs ADL2_ERR_0
    jmp ADL2_ROCKWELL
ADL2_ERR_0:
    jmp ASM_PRINT_ERR
ADL2_OK:
    stx IN_IDX
    // Handle INA / DEA aliases -> INC / DEC with ACC mode
    lda ASM_M0
    cmp #'I'
    bne ADL2_CHK_DEA
    lda ASM_M1
    cmp #'N'
    bne ADL2_LOOKUP
    lda ASM_M2
    cmp #'A'
    bne ADL2_LOOKUP
    lda #'C'
    sta ASM_M2
    bra ADL2_FORCE_ACC
ADL2_CHK_DEA:
    cmp #'D'
    bne ADL2_LOOKUP
    lda ASM_M1
    cmp #'E'
    bne ADL2_LOOKUP
    lda ASM_M2
    cmp #'A'
    bne ADL2_LOOKUP
    lda #'C'
    sta ASM_M2
ADL2_FORCE_ACC:
    lda #MODE_ACC
    sta ASM_OPMODE
    stz ASM_HASVAL
    jsr FIND_MNEM
    bcc ADL2_ERR
    jmp ADL2_EMIT

ADL2_ERR:
    jmp ASM_PRINT_ERR

ADL2_LOOKUP:
    jsr FIND_MNEM
    bcc ADL2_ERR

    // Parse operand at IN_IDX
    ldx IN_IDX
    jsr SKIP_SP
    lda INBUF,x
    bne ADL2_HAS_OP
    // No operand -> MODE_IMP (or MODE_ACC if opcode exists for ACC)
    lda #MODE_IMP
    sta ASM_OPMODE
    stz ASM_HASVAL
    jsr FIND_OPCODE
    bcc ADL2_TRY_ACC
    jmp ADL2_EMIT
ADL2_TRY_ACC:
    lda #MODE_ACC
    sta ASM_OPMODE
    jsr FIND_OPCODE
    bcc ADL2_ERR
    jmp ADL2_EMIT

ADL2_HAS_OP:
    // Check 'A' accumulator
    jsr UPCASE
    cmp #'A'
    bne ADL2_CHK_IMM
    lda INBUF+1,x
    beq ADL2_ACC
    cmp #' '
    beq ADL2_ACC
    bra ADL2_CHK_IMM
ADL2_ACC:
    lda #MODE_ACC
    sta ASM_OPMODE
    stz ASM_HASVAL
    jmp ADL2_EMIT

ADL2_CHK_IMM:
    lda INBUF,x
    cmp #'#'
    bne ADL2_CHK_IND
    inx
    lda INBUF,x
    cmp #'$'
    bne ADL2_IMM_H
    inx
ADL2_IMM_H:
    jsr PARSE_HEX
    bcc ADL2_ERR
    lda TMP0
    sta ASM_VALL
    stz ASM_VALH
    lda #MODE_IMM
    sta ASM_OPMODE
    lda #$01
    sta ASM_HASVAL
    jmp ADL2_EMIT

ADL2_CHK_IND:
    cmp #'('
    beq ADL2_IS_IND
    jmp ADL2_DIRECT
ADL2_IS_IND:
    inx
    jsr SKIP_SP
    lda INBUF,x
    cmp #'$'
    bne ADL2_IND_H
    inx
ADL2_IND_H:
    jsr PARSE_HEX
    bcs ADL2_IND_OK
    jmp ASM_PRINT_ERR
ADL2_IND_OK:
    lda TMP0
    sta ASM_VALL
    lda TMP1
    sta ASM_VALH
    lda #$01
    sta ASM_HASVAL
    jsr SKIP_SP
    lda INBUF,x
    cmp #','
    beq ADL2_IND_X
    cmp #')'
    beq ADL2_IND_RPAR
    jmp ASM_PRINT_ERR
ADL2_IND_RPAR:
    inx
    jsr SKIP_SP
    lda INBUF,x
    cmp #','
    beq ADL2_IND_Y
    cmp #$00
    beq ADL2_IND_PLAIN
    jmp ASM_PRINT_ERR
ADL2_IND_PLAIN:
    // Plain (expr) -> IND (JMP) or IZP
    lda #MODE_IND
    sta ASM_OPMODE
    jsr FIND_OPCODE
    bcs ADL2_EMIT_J
    lda #MODE_IZP
    sta ASM_OPMODE
    bra ADL2_EMIT_J
ADL2_IND_X:
    inx
    jsr SKIP_SP
    lda INBUF,x
    jsr UPCASE
    cmp #'X'
    bne ADL2_ERR_J
    inx
    jsr SKIP_SP
    lda INBUF,x
    cmp #')'
    bne ADL2_ERR_J
    inx
    jsr SKIP_SP
    lda INBUF,x
    bne ADL2_ERR_J
    // (expr,X) -> IAX (JMP) or IZX
    lda #MODE_IAX
    sta ASM_OPMODE
    jsr FIND_OPCODE
    bcs ADL2_EMIT_J
    lda #MODE_IZX
    sta ASM_OPMODE
    bra ADL2_EMIT_J
ADL2_IND_Y:
    inx
    jsr SKIP_SP
    lda INBUF,x
    jsr UPCASE
    cmp #'Y'
    bne ADL2_ERR_J
    inx
    jsr SKIP_SP
    lda INBUF,x
    bne ADL2_ERR_J
    lda #MODE_IZY
    sta ASM_OPMODE
ADL2_EMIT_J:
    jmp ADL2_EMIT
ADL2_ERR_J:
    jmp ASM_PRINT_ERR

ADL2_DIRECT:
    cmp #'$'
    bne ADL2_DIR_H
    inx
ADL2_DIR_H:
    jsr PARSE_HEX
    bcc ADL2_ERR_J
    lda TMP0
    sta ASM_VALL
    lda TMP1
    sta ASM_VALH
    lda #$01
    sta ASM_HASVAL
    jsr SKIP_SP
    lda INBUF,x
    cmp #','
    beq ADL2_IDX

    // Check if branch (MODE_REL)
    lda #MODE_REL
    sta ASM_OPMODE
    jsr FIND_OPCODE
    bcs ADL2_REL

    // If <= $FF try ZP first, else ABS
    lda ASM_VALH
    bne ADL2_ABS
    lda #MODE_ZP
    sta ASM_OPMODE
    jsr FIND_OPCODE
    bcs ADL2_EMIT
ADL2_ABS:
    lda #MODE_ABS
    sta ASM_OPMODE
    bra ADL2_EMIT

ADL2_IDX:
    inx
    jsr SKIP_SP
    lda INBUF,x
    jsr UPCASE
    cmp #'X'
    beq ADL2_IDX_X
    cmp #'Y'
    bne ADL2_ERR_J
    lda ASM_VALH
    bne ADL2_ABY
    lda #MODE_ZPY
    sta ASM_OPMODE
    jsr FIND_OPCODE
    bcs ADL2_EMIT
ADL2_ABY:
    lda #MODE_ABY
    sta ASM_OPMODE
    bra ADL2_EMIT
ADL2_IDX_X:
    lda ASM_VALH
    bne ADL2_ABX
    lda #MODE_ZPX
    sta ASM_OPMODE
    jsr FIND_OPCODE
    bcs ADL2_EMIT
ADL2_ABX:
    lda #MODE_ABX
    sta ASM_OPMODE
    bra ADL2_EMIT

ADL2_REL:
    // Compute offset = target - (CUR + 2)
    clc
    lda CUR_L
    adc #$02
    sta TMP2
    lda CUR_H
    adc #$00
    sta TMP3
    sec
    lda ASM_VALL
    sbc TMP2
    sta ASM_VALL
    lda ASM_VALH
    sbc TMP3
    // Check range: $00 (if rel < $80) or $FF (if rel >= $80)
    beq ADL2_REL_POS
    cmp #$FF
    bne ADL2_ERR_R
    lda ASM_VALL
    bpl ADL2_ERR_R
    bra ADL2_EMIT
ADL2_REL_POS:
    lda ASM_VALL
    bpl ADL2_EMIT
ADL2_ERR_R:
    jmp ASM_PRINT_ERR

ADL2_EMIT:
    jsr FIND_OPCODE
    bcc ADL2_ERR_R
    pha  // Save opcode across CUR_TO_PTR
    jsr CUR_TO_PTR
    pla
    ldy #$00
    sta (PTR_L),y
    lda ASM_OPMODE
    cmp #MODE_IMP
    beq ADL2_E1
    cmp #MODE_ACC
    beq ADL2_E1
    cmp #MODE_ABS
    beq ADL2_E3
    cmp #MODE_ABX
    beq ADL2_E3
    cmp #MODE_ABY
    beq ADL2_E3
    cmp #MODE_IND
    beq ADL2_E3
    cmp #MODE_IAX
    beq ADL2_E3
    // 2-byte instruction
    iny
    lda ASM_VALL
    sta (PTR_L),y
    bra ADL2_PR
ADL2_E3:
    iny
    lda ASM_VALL
    sta (PTR_L),y
    iny
    lda ASM_VALH
    sta (PTR_L),y
ADL2_E1:
ADL2_PR:
    lda #$01
    sta ASM_OVER
    sta ASM_MODE
    jsr DIS_ONE_LINE
    jsr PTR_TO_CUR
    rts

ADL2_RW_ERR1:
    jmp ASM_PRINT_ERR

// Assemble W65C02S Rockwell RMB0-7 / SMB0-7 / BBR0-7 / BBS0-7
// On entry: INBUF,X points at bit digit '0'..'7', ASM_M0..M2 holds first 3 chars
ADL2_ROCKWELL:
    and #$07
    asl
    asl
    asl
    asl
    sta TMP5  // TMP5 = bit << 4
    inx
    lda INBUF,x
    cmp #' '
    bne ADL2_RW_ERR1
    jsr SKIP_SP
    // Parse first operand: $zp
    lda INBUF,x
    cmp #'$'
    bne ADL2_RW_ZP
    inx
ADL2_RW_ZP:
    jsr PARSE_HEX
    bcc ADL2_RW_ERR1
    lda TMP1
    bne ADL2_RW_ERR1  // Must be zero-page ($00-$FF)
    lda TMP0
    sta ASM_VALL

    // Match RMB / SMB
    lda ASM_M1
    cmp #'M'
    bne ADL2_RW_CHK_BB
    lda ASM_M2
    cmp #'B'
    bne ADL2_RW_ERR1
    lda ASM_M0
    cmp #'R'
    beq ADL2_RW_RMB
    cmp #'S'
    bne ADL2_RW_ERR1
    lda #$87
    bra ADL2_RW_EMIT2
ADL2_RW_RMB:
    lda #$07
ADL2_RW_EMIT2:
    ora TMP5
    sta TMP5
    jsr SKIP_SP
    lda INBUF,x
    bne ADL2_RW_ERR1
    jsr CUR_TO_PTR
    ldy #$00
    lda TMP5
    sta (PTR_L),y
    iny
    lda ASM_VALL
    sta (PTR_L),y
    bra ADL2_PR

ADL2_RW_CHK_BB:
    cmp #'B'
    bne ADL2_RW_ERR1
    lda ASM_M0
    cmp #'B'
    bne ADL2_RW_ERR1
    lda ASM_M2
    cmp #'R'
    beq ADL2_RW_BBR
    cmp #'S'
    bne ADL2_RW_ERR
    lda #$8F
    bra ADL2_RW_BB_OP
ADL2_RW_BBR:
    lda #$0F
ADL2_RW_BB_OP:
    ora TMP5
    sta TMP5
    // Expect ',' then target address
    jsr SKIP_SP
    lda INBUF,x
    cmp #','
    bne ADL2_RW_ERR
    inx
    jsr SKIP_SP
    lda INBUF,x
    cmp #'$'
    bne ADL2_RW_TGT
    inx
ADL2_RW_TGT:
    jsr PARSE_HEX
    bcc ADL2_RW_ERR
    lda TMP0
    sta TMP4  // target lo
    lda TMP1
    sta ASM_VALH  // target hi
    jsr SKIP_SP
    lda INBUF,x
    bne ADL2_RW_ERR
    // rel = target - (CUR + 3)
    clc
    lda CUR_L
    adc #$03
    sta TMP2
    lda CUR_H
    adc #$00
    sta TMP3
    sec
    lda TMP4
    sbc TMP2
    sta TMP4
    lda ASM_VALH
    sbc TMP3
    beq ADL2_RW_POS
    cmp #$FF
    bne ADL2_RW_ERR
    lda TMP4
    bpl ADL2_RW_ERR
    bra ADL2_RW_EMIT3
ADL2_RW_POS:
    lda TMP4
    bpl ADL2_RW_EMIT3
ADL2_RW_ERR:
    jmp ASM_PRINT_ERR
ADL2_RW_EMIT3:
    jsr CUR_TO_PTR
    ldy #$00
    lda TMP5
    sta (PTR_L),y
    iny
    lda ASM_VALL
    sta (PTR_L),y
    iny
    lda TMP4
    sta (PTR_L),y
    jmp ADL2_PR

// Find ASM_M0..M2 in MNEM_TBL -> ASM_MIDX, C=1 if found
FIND_MNEM:
    ldy #$00  // mnem index
    ldx #$00  // table offset
FM_LOOP:
    cpy #NUM_MNEMS
    bcs FM_NO
    lda MNEM_TBL,x
    cmp ASM_M0
    bne FM_NEXT
    lda MNEM_TBL+1,x
    cmp ASM_M1
    bne FM_NEXT
    lda MNEM_TBL+2,x
    cmp ASM_M2
    beq FM_YES
FM_NEXT:
    inx
    inx
    inx
    iny
    bra FM_LOOP
FM_YES:
    sty ASM_MIDX
    sec
    rts
FM_NO:
    clc
    rts

// Find opcode for (ASM_MIDX, ASM_OPMODE) -> A=opcode, C=1 if found
FIND_OPCODE:
    ldx #$00
FO_LOOP:
    lda OP_MNEM,x
    cmp ASM_MIDX
    bne FO_NEXT
    lda OP_MODE,x
    cmp ASM_OPMODE
    beq FO_YES
FO_NEXT:
    inx
    bne FO_LOOP
    clc
    rts
FO_YES:
    txa
    sec
    rts

// ============================================================================
// P [addr]: Set or clear RAM Breakpoint
// ============================================================================
// Restore patched breakpoint byte (leaves BP armed as BP_ACT=1)
BP_RESTORE:
    lda BP_ACT
    cmp #$02
    bne BPR_DONE
    lda BP_ADDRL
    sta PTR_L
    lda BP_ADDRH
    sta PTR_H
    lda BP_ORIG
    sta (PTR_L)
    lda #$01
    sta BP_ACT
BPR_DONE:
    rts

BP_INSTALL:
    lda BP_ACT
    cmp #$01
    bne BPI_DONE
    // Do not patch if already sitting on breakpoint PC
    lda BP_ADDRL
    cmp SAV_PC_L
    bne BPI_DO
    lda BP_ADDRH
    cmp SAV_PC_H
    beq BPI_DONE
BPI_DO:
    lda BP_ADDRL
    sta PTR_L
    lda BP_ADDRH
    sta PTR_H
    lda (PTR_L)
    sta BP_ORIG
    lda #$00
    sta (PTR_L)
    lda #$02
    sta BP_ACT
BPI_DONE:
    rts

CMD_BP:
    jsr PARSE_HEX
    bcc CBP_CLEAR
    lda TMP1
    cmp #$40
    bcs CBP_ERR       // Breakpoints require RAM ($0000-$3FFF)
    lda TMP0
    sta BP_ADDRL
    lda TMP1
    sta BP_ADDRH
    lda #$01
    sta BP_ACT
    lda #<STR_BP_SET
    sta PTR2_L
    lda #>STR_BP_SET
    sta PTR2_H
    jsr MON_PUTSTR
    lda BP_ADDRH
    jsr PUTHEX
    lda BP_ADDRL
    jsr PUTHEX
    jmp PUTCRLF
CBP_CLEAR:
    stz BP_ACT
    lda #<STR_BP_OFF
    sta PTR2_L
    lda #>STR_BP_OFF
    sta PTR2_H
    jmp MON_PUTSTR
CBP_ERR:
    jmp PRINT_ERR

// ============================================================================
// Z [addr]: Single-Step 65C02 Debugger (BRK-patch stepper)
// ============================================================================
STEP_RESTORE:
    lda STEP_CNT
    beq SR_DONE
    cmp #$02
    bcc SR_SLOT0
    lda STEP_A1L
    sta PTR_L
    lda STEP_A1H
    sta PTR_H
    lda STEP_B1
    sta (PTR_L)
SR_SLOT0:
    lda STEP_A0L
    sta PTR_L
    lda STEP_A0H
    sta PTR_H
    lda STEP_B0
    sta (PTR_L)
    stz STEP_CNT
SR_DONE:
    rts

// Patch BRK ($00) at TMP0/TMP1 into next free step slot (ignores non-RAM >= $4000)
STEP_PATCH_TMP:
    lda TMP1
    cmp #$40
    bcs SPT_SKIP
    lda STEP_CNT
    bne SPT_S1
    lda TMP0
    sta STEP_A0L
    sta PTR2_L
    lda TMP1
    sta STEP_A0H
    sta PTR2_H
    lda (PTR2_L)
    sta STEP_B0
    lda #$00
    sta (PTR2_L)
    inc STEP_CNT
    rts
SPT_S1:
    // Avoid double-patching identical address
    lda TMP0
    cmp STEP_A0L
    bne SPT_S1_DO
    lda TMP1
    cmp STEP_A0H
    beq SPT_SKIP
SPT_S1_DO:
    lda TMP0
    sta STEP_A1L
    sta PTR2_L
    lda TMP1
    sta STEP_A1H
    sta PTR2_H
    lda (PTR2_L)
    sta STEP_B1
    lda #$00
    sta (PTR2_L)
    inc STEP_CNT
SPT_SKIP:
    rts

// Return length (1..3) of opcode in A -> A
STEP_OPLEN:
    pha
    and #$0F
    cmp #$07
    beq SOL_2
    cmp #$0F
    beq SOL_3
    pla
    tax
    lda OP_MODE,x
    cmp #MODE_IMP
    beq SOL_1A
    cmp #MODE_ACC
    beq SOL_1A
    cmp #MODE_ABS
    beq SOL_3A
    cmp #MODE_ABX
    beq SOL_3A
    cmp #MODE_ABY
    beq SOL_3A
    cmp #MODE_IND
    beq SOL_3A
    cmp #MODE_IAX
    beq SOL_3A
    lda #$02
    rts
SOL_2:
    pla
    lda #$02
    rts
SOL_3:
    pla
SOL_3A:
    lda #$03
    rts
SOL_1A:
    lda #$01
    rts

CMD_STEP:
    jsr PARSE_HEX
    bcc CS_USE_PC
    lda TMP0
    sta SAV_PC_L
    lda TMP1
    sta SAV_PC_H
CS_USE_PC:
    stz STEP_CNT
    lda SAV_PC_L
    sta PTR_L
    lda SAV_PC_H
    sta PTR_H
    ldy #$00
    lda (PTR_L),y
    sta TMP5           // TMP5 = opcode

    // Handle BRK ($00) directly without executing
    beq CS_IS_BRK

    // Compute fallthrough address = SAV_PC + len -> TMP2/TMP3
    jsr STEP_OPLEN
    clc
    adc SAV_PC_L
    sta TMP2
    lda SAV_PC_H
    adc #$00
    sta TMP3

    lda TMP5
    // JMP abs ($4C)
    cmp #$4C
    bne !s1+
    jmp CS_JMP_ABS
!s1:
    // JSR abs ($20): step INTO if target < $4000, else step OVER (ROM/KERNAL)
    cmp #$20
    bne !s2+
    jmp CS_JSR
!s2:
    // JMP (ind) ($6C)
    cmp #$6C
    bne !s3+
    jmp CS_JMP_IND
!s3:
    // JMP (abs,X) ($7C)
    cmp #$7C
    bne !s4+
    jmp CS_JMP_IAX
!s4:
    // RTS ($60)
    cmp #$60
    bne !s5+
    jmp CS_RTS
!s5:
    // RTI ($40)
    cmp #$40
    bne !s6+
    jmp CS_RTI
!s6:
    // BRA ($80)
    cmp #$80
    bne !s7+
    jmp CS_BRANCH2
!s7:
    // Standard 2-byte branches: (op & $1F) == $10
    and #$1F
    cmp #$10
    bne !s8+
    jmp CS_BRANCH2
!s8:
    // Rockwell BBR/BBS: (op & $0F) == $0F (3 bytes, rel offset at byte 2)
    lda TMP5
    and #$0F
    cmp #$0F
    bne CS_PATCH_FALL
    jmp CS_BRANCH3

    // Default sequential instruction: patch fallthrough
CS_PATCH_FALL:
    lda TMP2
    sta TMP0
    lda TMP3
    sta TMP1
    jsr STEP_PATCH_TMP
    jmp CS_RUN

CS_IS_BRK:
    clc
    lda SAV_PC_L
    adc #$02
    sta SAV_PC_L
    bcc CS_BRK_S
    inc SAV_PC_H
CS_BRK_S:
    jsr SHOW_REGS
    lda SAV_PC_L
    sta PTR_L
    lda SAV_PC_H
    sta PTR_H
    jsr DIS_ONE_LINE
    jmp MON_LOOP

CS_JSR:
    ldy #$02
    lda (PTR_L),y
    cmp #$40
    bcs CS_PATCH_FALL   // Target in ROM/IO -> step OVER!
CS_JMP_ABS:
    ldy #$01
    lda (PTR_L),y
    sta TMP0
    iny
    lda (PTR_L),y
    sta TMP1
    jsr STEP_PATCH_TMP
    jmp CS_RUN

CS_JMP_IND:
    ldy #$01
    lda (PTR_L),y
    sta PTR2_L
    iny
    lda (PTR_L),y
    sta PTR2_H
    ldy #$00
    lda (PTR2_L),y
    sta TMP0
    iny
    lda (PTR2_L),y
    sta TMP1
    jsr STEP_PATCH_TMP
    jmp CS_RUN

CS_JMP_IAX:
    ldy #$01
    clc
    lda (PTR_L),y
    adc SAV_X
    sta PTR2_L
    iny
    lda (PTR_L),y
    adc #$00
    sta PTR2_H
    ldy #$00
    lda (PTR2_L),y
    sta TMP0
    iny
    lda (PTR2_L),y
    sta TMP1
    jsr STEP_PATCH_TMP
    jmp CS_RUN

CS_RTS:
    ldx SAV_SP
    inx
    lda $0100,x
    clc
    adc #$01
    sta TMP0
    inx
    lda $0100,x
    adc #$00
    sta TMP1
    jsr STEP_PATCH_TMP
    jmp CS_RUN

CS_RTI:
    ldx SAV_SP
    inx
    inx                 // skip saved P
    lda $0100,x
    sta TMP0
    inx
    lda $0100,x
    sta TMP1
    jsr STEP_PATCH_TMP
    jmp CS_RUN

CS_BRANCH2:
    ldy #$01
    bra CS_BR_COMMON
CS_BRANCH3:
    ldy #$02
CS_BR_COMMON:
    // Patch fallthrough (TMP2/TMP3)
    lda TMP2
    sta TMP0
    lda TMP3
    sta TMP1
    jsr STEP_PATCH_TMP
    // Compute signed branch target = fallthrough + (PTR),Y
    lda (PTR_L),y
    sta TMP4
    clc
    adc TMP2
    sta TMP0
    lda TMP3
    ldx TMP4
    bpl CS_BR_POS
    dec
CS_BR_POS:
    adc #$00
    sta TMP1
    jsr STEP_PATCH_TMP

CS_RUN:
    lda STEP_CNT
    bne CS_EXEC
    jsr PRINT_ERR       // Target not in patchable RAM
    jmp MON_LOOP
CS_EXEC:
    jsr RESTORE_ZP
    ldx SAV_SP
    txs
    lda SAV_PC_H
    pha
    lda SAV_PC_L
    pha
    lda SAV_P
    pha
    lda SAV_A
    ldx SAV_X
    ldy SAV_Y
    rti

// ============================================================================
// I: Intel HEX Loader (paste :LLAAAATTDD...CC records until EOF :00000001FF)
// ============================================================================
IHEX_NIB:
    jsr UPCASE
    sec
    sbc #'0'
    bcc IHN_NO
    cmp #$0A
    bcc IHN_OK
    sbc #$07
    cmp #$0A
    bcc IHN_NO
    cmp #$10
    bcs IHN_NO
IHN_OK:
    sec
    rts
IHN_NO:
    clc
    rts

IHEX_BYTE:
    lda INBUF,x
    jsr IHEX_NIB
    bcc IHB_ERR
    asl
    asl
    asl
    asl
    sta TMP4
    inx
    lda INBUF,x
    jsr IHEX_NIB
    bcc IHB_ERR
    ora TMP4
    inx
    pha
    clc
    adc TMP5            // Running checksum sum
    sta TMP5
    pla
    sec
    rts
IHB_ERR:
    clc
    rts

CMD_IHEX:
    lda #<STR_IHEX
    sta PTR2_L
    lda #>STR_IHEX
    sta PTR2_H
    jsr MON_PUTSTR
    stz TMP2            // Total bytes loaded lo
    stz TMP3            // Total bytes loaded hi
CIH_LINE:
    jsr GETLINE
    jsr PUTLF
    ldx #$00
    jsr SKIP_SP
    lda INBUF,x
    bne !c1+
    jmp CIH_DONE        // Blank line finishes
!c1:
    cmp #':'
    beq !c2+
    jmp CIH_ERR
!c2:
    inx
    stz TMP5            // Checksum accumulator
    jsr IHEX_BYTE
    bcs !c3+
    jmp CIH_ERR
!c3:
    sta END_L           // Byte count LL
    jsr IHEX_BYTE
    bcs !c4+
    jmp CIH_ERR
!c4:
    sta PTR_H           // Addr hi
    jsr IHEX_BYTE
    bcs !c5+
    jmp CIH_ERR
!c5:
    sta PTR_L           // Addr lo
    jsr IHEX_BYTE
    bcs !c6+
    jmp CIH_ERR
!c6:
    sta END_H           // Record type TT
    cmp #$01
    beq CIH_EOF
    cmp #$00
    bne CIH_SKIP_REC    // Ignore non-data records (e.g. 02/04) after verifying csum
    ldy #$00
CIH_DATA:
    cpy END_L
    beq CIH_CSUM
    jsr IHEX_BYTE
    bcc CIH_ERR
    sta (PTR_L),y
    iny
    inc TMP2
    bne CIH_DATA
    inc TMP3
    bra CIH_DATA
CIH_SKIP_REC:
    ldy END_L
CIH_SKP_L:
    beq CIH_CSUM
    jsr IHEX_BYTE
    bcc CIH_ERR
    dey
    bra CIH_SKP_L
CIH_CSUM:
    jsr IHEX_BYTE
    bcc CIH_ERR
    lda TMP5
    bne CIH_CSUM_ERR
    jmp CIH_LINE
CIH_EOF:
    jsr IHEX_BYTE       // Read EOF checksum
    bcc CIH_ERR
    lda TMP5
    bne CIH_CSUM_ERR
CIH_DONE:
    lda #<STR_IHEX_OK
    sta PTR2_L
    lda #>STR_IHEX_OK
    sta PTR2_H
    jsr MON_PUTSTR
    lda TMP3
    jsr PUTHEX
    lda TMP2
    jsr PUTHEX
    jmp PUTCRLF
CIH_CSUM_ERR:
    lda #<STR_CSUM
    sta PTR2_L
    lda #>STR_CSUM
    sta PTR2_H
    jmp MON_PUTSTR
CIH_ERR:
    jmp PRINT_ERR

// ============================================================================
// K start end: CRC-16-CCITT Checksum (via KERNAL K_CRC16)
// ============================================================================
CMD_CRC:
    jsr PARSE_HEX
    bcc CCRC_ERR
    lda TMP0
    sta K_START_L
    lda TMP1
    sta K_START_H
    jsr PARSE_HEX
    bcc CCRC_ERR
    lda TMP0
    sta K_END_L
    lda TMP1
    sta K_END_H
    jsr K_CRC16
    pha
    phx
    lda #<STR_CRC16
    sta PTR2_L
    lda #>STR_CRC16
    sta PTR2_H
    jsr MON_PUTSTR
    pla
    jsr PUTHEX
    pla
    jsr PUTHEX
    jmp PUTCRLF
CCRC_ERR:
    jmp PRINT_ERR

// ============================================================================
// Strings
// ============================================================================
STR_CLS:
        .byte $1B
    .text "[2J"
        .byte $1B
    .text "[H"
        .byte 0

STR_BANNER:
        .byte $0D, $0A
    .text "ACTION REPLAY 65C02 MONITOR"
        .byte $0D, $0A
    .text "? FOR HELP  |  B FOR BASIC"
        .byte $0D, $0A, 0

STR_NMI:
        .byte $0D, $0A
    .text "*NMI FREEZE*"
        .byte $0D, $0A, 0

STR_BRK:
        .byte $0D, $0A
    .text "*BRK*"
        .byte $0D, $0A, 0

STR_RTS:
        .byte $0D, $0A
    .text "*RTS*"
        .byte $0D, $0A, 0

STR_ERR:
    .text "?ERR"
        .byte $0D, $0A, 0

STR_REG_HDR:
    .text "PC   A  X  Y  SP NV-BDIZC"
        .byte $0D, $0A, 0

STR_FLAGS:
    .text "NV-BDIZC"

STR_HELP:
    .text "M [start] [end]      Memory dump"
        .byte $0D, $0A
    .text ": addr b1|"
    .byte $22
    .text "str"
    .byte $22
    .text "...   Write memory"
        .byte $0D, $0A
    .text "D [start] [end]      Disassemble"
        .byte $0D, $0A
    .text "A addr [instr]       Assemble (empty=exit)"
        .byte $0D, $0A
    .text "R [reg val]          Registers (PC/A/X/Y/SP/P)"
        .byte $0D, $0A
    .text "G [addr]             Go / Resume"
        .byte $0D, $0A
    .text "F start end val      Fill memory"
        .byte $0D, $0A
    .text "T start end dest     Transfer/copy"
        .byte $0D, $0A
    .text "C start end dest     Compare"
        .byte $0D, $0A
    .text "H start end pat...   Hunt/search"
        .byte $0D, $0A
    .text "S start end [name]   Save to virtual tape"
        .byte $0D, $0A
    .text "L [name] [addr]      Load from virtual tape"
        .byte $0D, $0A
    .text "V [name] [addr]      Verify tape against RAM"
        .byte $0D, $0A
    .text "Z [addr]             Single-step instruction"
        .byte $0D, $0A
    .text "P [addr]             Set/clear RAM breakpoint"
        .byte $0D, $0A
    .text "I                    Intel HEX loader"
        .byte $0D, $0A
    .text "K start end          CRC-16 checksum"
        .byte $0D, $0A
    .text "B                    Boot MS BASIC ($8000)"
        .byte $0D, $0A, 0

STR_VER_OK:
    .text "VERIFY OK"
        .byte $0D, $0A, 0

STR_BP_SET:
    .text "BP $"
        .byte 0
STR_BP_OFF:
    .text "BP OFF"
        .byte $0D, $0A, 0
STR_BP_HIT:
        .byte $0D, $0A
    .text "*BP*"
        .byte $0D, $0A, 0
STR_IHEX:
    .text "INTEL HEX:"
        .byte $0D, $0A, 0
STR_IHEX_OK:
    .text "LOADED $"
        .byte 0
STR_CSUM:
    .text "?CSUM"
        .byte $0D, $0A, 0
STR_CRC16:
    .text "CRC16: $"
        .byte 0

// Note: ASM_DO_LINE is redirected to ASM_DO_LINE2 via patch or direct label.
