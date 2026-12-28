// ============================================================================
// be6502 Microsoft BASIC Extensions ($A100 - $BFFF)
//
// Adds BBC-style & Programmer Extensions directly into Microsoft BASIC:
//   1. Native Hex & Binary Literals in ANY expression:
//        $xx / $xxxx      (e.g., PRINT $4C01, POKE $4000, $41, A = $FF + 1)
//        %xxxxxxxx        (e.g., PRINT %10101010, POKE $4C00, %00111011)
//   2. Decimal <-> Hex & Decimal <-> Binary Converters (Statement & Expression):
//        >$ expr          Decimal -> Hex string ("$FF" / "$4000")
//        <$ hex_or_str    Hex -> Decimal (0..65535)
//        >% expr          Decimal -> Binary string ("%10101010" / 16-bit)
//        <% bin_or_str    Binary -> Decimal (0..65535)
//   3. Machine-Code Execution:
//        CALL addr        Calls subroutine at addr via JSR (returns on RTS)
//   4. BBC-Style Two-Pass Inline 65C02 Assembler:
//        [ ... ]          Assembles at BASIC variable P (updates P on ']')
//        OPT n            b0 = listing, b1 = pass 2 / report errors
//        .LABEL           Sets BASIC variable LABEL = current P
//        EQUB / EQUW / EQUS / EQUZ (aliases: .BYTE/.WORD/.ASCII/.ASCIIZ)
//        Full W65C02S + Rockwell RMB/SMB/BBR/BBS + BASIC variable expressions
//
// Zero-Page Workspace: $DF-$EE (16 bytes inside free user ZP $DF-$EF).
// Line Detokenize Buffer: $0200-$027F (INBUF, idle while BASIC runs).
// ============================================================================

// Microsoft BASIC ROM & Zero-Page symbols (linked symbolically from msbasic.asm)
.label B_LINNUM = LINNUM  // 16-bit result of GETADR (lo/hi)
.label B_VALTYP = VALTYP  // $00=numeric, $FF=string
.label B_INDEX = INDEX  // 16-bit string data pointer after GETSTR
.label B_TXTTAB = TXTTAB
.label B_VARTAB = VARTAB
.label B_ARYTAB = ARYTAB
.label B_CURLIN = CURLIN
.label B_VARPNT = VARPNT
.label B_FORPNT = FORPNT
.label B_FAC = FAC  // 5-byte FAC ($B0-$B4), FAC+1=$B1, FAC+2=$B2
.label B_CHRGET = CHRGET
.label B_CHRGOT = CHRGOT
.label B_TXTPTR = TXTPTR

.label B_TOKEN_TBL = TOKEN_NAME_TABLE  // Keyword name table (tokens $80+, last char bit7=1)
.label B_EXEC_STMT = EXECUTE_STATEMENT  // Statement dispatcher
.label B_STROUT = STROUT  // Print null-term string at A(lo)/Y(hi)
.label B_FRMNUM = FRMNUM  // Evaluate numeric expr -> FAC
.label B_CHKNUM = CHKNUM  // Require numeric FAC
.label B_FRMEVL = FRMEVL  // Evaluate expr -> FAC / string
.label B_FRM_ELEM = FRM_ELEMENT  // Evaluate primary element
.label B_FRM_CONT = FRM_ELEMENT_CONT  // Resume FRM_ELEMENT after ISLETC
.label B_SYNERR = SYNERR  // ?SYNTAX ERROR (LDX #$10; JMP ERROR)
.label B_PTRGET = PTRGET  // Lookup/create BASIC var at TXTPTR -> A(lo)/Y(hi)
.label B_ISLETC = ISLETC  // Carry=1 if A is 'A'..'Z'
.label B_STRINI = STRSPA  // Alloc string len A -> ptr in ($B1/$B2)
.label B_PUTNEW = PUTNEW  // Push string descriptor from ($B0-$B2), VALTYP=$FF
.label B_LEN_HELPER = GETSTR  // Pop string -> A=Y=len, ($71/$72)=data ptr
.label B_GETADR = GETADR  // Unsigned FAC (0..65535) -> $11/$12, A=hi, Y=lo
.label B_LOAD_FAC = LOAD_FAC_FROM_YA  // Load 5-byte float from A(lo)/Y(hi) into FAC
.label B_STORE_FAC = SETFOR  // Store 5-byte FAC into (FORPNT) $98/$99
.label B_FLOAT2 = FLOAT2  // Normalize unsigned 16-bit ($B1=hi,$B2=lo,X=$90,C=1)
.label B_LINPRT = LINPRT  // Print unsigned 16-bit int A(hi)/X(lo) as decimal

// BASIC Token constants
.label TOK_ON = $90  // "ON" (MS BASIC tokenizes "MON" -> 'M' + $90!)
.label TOK_IF = $8A  // "IF" (MS BASIC tokenizes "LIFE" -> 'L' + $8A + 'E'!)
.label TOK_OR = $A9  // "OR" (MS BASIC tokenizes "COLOR" -> 'C','O','L' + $A9!)
.label TOK_DEF = $94  // "DEF" (all hex digits!)
.label TOK_GREATER = TOKEN_GREATER  // ">" ($AA)
.label TOK_LESS = TOKEN_GREATER + 2  // "<" ($AC)

.label B_CHKCOM = CHKCOM
.label B_GETBYT = GETBYT
.label B_PARCHK = PARCHK
.label B_RELINK = RELINK_LINES
.label B_CLEARC = CLEARC
.label B_OUTDO  = OUTDO

// Tokenized Extension Keywords ($C5-$DA, right after MS BASIC TOKEN_GO = $C4)
.label EXT_TOK_BASE = $C5
.label TOK_CALL     = $C5
.label TOK_MON      = $C6
.label TOK_EXIT     = $C7
.label TOK_CLS      = $C8
.label TOK_COLOR    = $C9
.label TOK_LOCATE   = $CA
.label TOK_PLOT     = $CB
.label TOK_SPRITE   = $CC
.label TOK_MODE     = $CD
.label TOK_VSYNC    = $CE
.label TOK_OLD      = $CF
.label TOK_SOUND    = $D0
.label TOK_MUTE     = $D1
.label TOK_LIFE     = $D2
.label TOK_SNAKE    = $D3
.label TOK_INVADERS = $D4
.label TOK_TETRIS   = $D5
.label TOK_CHEDIT   = $D6
.label TOK_DIAG     = $D7
.label NUM_EXT_STMTS = 19       // $C5..$D7 dispatched via O(1) BEX_CMD_JMPTBL
.label TOK_KEY      = $D8
.label TOK_HEXSTR   = $D9
.label TOK_BINSTR   = $DA

// BASIC Extension Zero-Page Workspace ($DF-$EE, unused by BASIC/Monitor/KERNAL)
.label BEX_P_L = $DF  // Inline assembler PC low
.label BEX_P_H = $E0  // Inline assembler PC high
.label BEX_OPT = $E1  // OPT flags (b0=list, b1=pass2/errors)
.label BEX_PTR_L = $E2  // Scratch pointer low
.label BEX_PTR_H = $E3  // Scratch pointer high
.label BEX_VAL_L = $E4  // Parsed 16-bit value low
.label BEX_VAL_H = $E5  // Parsed 16-bit value high
.label BEX_T0 = $E6  // Scratch 0 (digit count / temp)
.label BEX_T1 = $E7  // Scratch 1 (undef flag / temp)
.label BEX_T2 = $E8  // Scratch 2 (sign / temp)
.label BEX_T3 = $E9  // Scratch 3 (bit mask / temp)
.label BEX_M0 = $EA  // Mnemonic char 0
.label BEX_M1 = $EB  // Mnemonic char 1
.label BEX_M2 = $EC  // Mnemonic char 2
.label BEX_MIDX = $ED  // Matched mnemonic index
.label BEX_MODE = $EE  // Addressing mode ID

// Reuse Monitor's INBUF ($0200-$027F) for detokenized asm lines & converter text
.label BEX_BUF = $0200
.label BEX_VARNAME = $0278  // Tiny 4-byte buffer for "P\0" / label lookup

    * = $A100 "BASIC Extensions"

// ============================================================================
// 1. BASIC Statement Dispatcher Hook (patched at NEWSTT2 $86A5)
//    On entry: A = first non-space byte of statement at (TXTPTR), Z set if 0.
//    O(1) jump-table dispatch for all tokenized extension statements ($C5-$D7),
//    plus '\' instant number converter, '[' inline asm, and '>$'/'<$' helpers.
// ============================================================================
BEX_EXEC_STMT:
    beq BEX_PASS_STMT
    cmp #EXT_TOK_BASE
    bcc BES_CHK_SYM
    sec
    sbc #EXT_TOK_BASE
    cmp #NUM_EXT_STMTS
    bcs BEX_PASS_STMT           // $D8+ are functions, not statements
    asl
    tax
    phx
    jsr B_CHRGET                // Advance TXTPTR past 1-byte token & skip spaces
    plx
    jmp (BEX_CMD_JMPTBL,x)

BES_CHK_SYM:
    cmp #$5C                    // '\' Instant Number Converter (\10, \$10, \%00000110)
    bne BES_CHK_ASM
    jmp BEX_STMT_CONV
BES_CHK_ASM:
    cmp #'['
    bne BES_CHK_GT
    jmp BEX_INLINE_ASM
BES_CHK_GT:
    cmp #TOK_GREATER
    bne BES_CHK_LT
    jmp BEX_STMT_GT
BES_CHK_LT:
    cmp #TOK_LESS
    bne BEX_PASS_STMT
    jmp BEX_STMT_LT
BEX_PASS_STMT:
    sec                         // EXECUTE_STATEMENT requires C=1 (and preserves Z!)
    jmp B_EXEC_STMT

// O(1) Jump Table for Tokenized Extension Statements ($C5-$D7)
BEX_CMD_JMPTBL:
    .word BEX_CMD_CALL          // $C5: CALL
    .word BEX_CMD_MON           // $C6: MON
    .word BEX_CMD_MON           // $C7: EXIT
    .word BEX_CMD_CLS           // $C8: CLS
    .word BEX_CMD_COLOR         // $C9: COLOR
    .word BEX_CMD_LOCATE        // $CA: LOCATE
    .word BEX_CMD_PLOT          // $CB: PLOT
    .word BEX_CMD_SPRITE        // $CC: SPRITE
    .word BEX_CMD_MODE          // $CD: MODE
    .word BEX_CMD_VSYNC         // $CE: VSYNC
    .word BEX_CMD_OLD           // $CF: OLD
    .word BEX_CMD_SOUND         // $D0: SOUND
    .word BEX_CMD_MUTE          // $D1: MUTE
    .word BEX_CMD_LIFE          // $D2: LIFE
    .word BEX_CMD_SNAKE         // $D3: SNAKE
    .word BEX_CMD_INVADERS      // $D4: INVADERS
    .word BEX_CMD_TETRIS        // $D5: TETRIS
    .word BEX_CMD_CHEDIT        // $D6: CHEDIT
    .word BEX_CMD_DIAG          // $D7: DIAG

// --- CALL addr: Execute machine-code subroutine via JSR ---
BEX_CMD_CALL:
    jsr B_FRMNUM                // Evaluate address expression -> FAC
    jsr B_GETADR                // Convert unsigned 0..65535 -> $11/$12 (B_LINNUM)
    jsr BEX_DO_CALL             // Call user machine code; returns here on RTS
    jmp B_CHRGOT                // Resync BASIC parser and return to NEWSTT

BEX_DO_CALL:
    jmp (B_LINNUM)

// --- MON / EXIT: Enter Action Replay Monitor (G resumes BASIC) ---
BEX_CMD_MON:
    jsr MON_FROM_BASIC
    jmp B_CHRGOT

// ============================================================================
// 2. BASIC Expression Primary Hook (patched at FRM_ELEMENT $8C85)
//    On entry: A = non-digit char at (TXTPTR).
// ============================================================================
BEX_FRM_ELEM:
    cmp #'$'
    bne BFE_CHK_BIN
    jmp BEX_EVAL_HEX_LIT
BFE_CHK_BIN:
    cmp #'%'
    bne BFE_CHK_GT
    jmp BEX_EVAL_BIN_LIT
BFE_CHK_GT:
    cmp #TOK_GREATER
    bne BFE_CHK_LT
    jmp BEX_EVAL_GT
BFE_CHK_LT:
    cmp #TOK_LESS
    bne BFE_CHK_KEY
    jmp BEX_EVAL_LT
BFE_CHK_KEY:
    cmp #TOK_KEY
    bne BFE_CHK_HEXF
    jmp BEX_EVAL_KEY
BFE_CHK_HEXF:
    cmp #TOK_HEXSTR
    bne BFE_CHK_BINF
    jmp BEX_EVAL_HEXSTR
BFE_CHK_BINF:
    cmp #TOK_BINSTR
    bne BFE_NORM
    jmp BEX_EVAL_BINSTR
BFE_NORM:
    jsr B_ISLETC
    jmp B_FRM_CONT

// ============================================================================
// Shared Helpers: Case, Alnum, U16 <-> FAC, Hex/Bin Parsers & Formatters
// ============================================================================
BEX_UPCASE:
    cmp #'a'
    bcc BUC_D
    cmp #'z'+1
    bcs BUC_D
    and #$DF
BUC_D:
    rts

// Returns C=1 if A is '0'..'9', 'A'..'Z', or 'a'..'z'
BEX_ISALNUM:
    jsr BEX_UPCASE
    cmp #'0'
    bcc BIA_NO
    cmp #'9'+1
    bcc BIA_YES
    cmp #'A'
    bcc BIA_NO
    cmp #'Z'+1
    bcc BIA_YES
BIA_NO:
    clc
    rts
BIA_YES:
    sec
    rts

// Convert unsigned 16-bit BEX_VAL_L/H into BASIC FAC (0..65535)
BEX_U16_TO_FAC:
    lda BEX_VAL_H
    sta B_FAC+1
    lda BEX_VAL_L
    sta B_FAC+2
    ldx #$90
    sec
    jmp B_FLOAT2

// Decrement TXTPTR by 1 (so B_FRM_ELEM's initial CHRGET lands on current char)
BEX_DEC_TXTPTR:
    lda B_TXTPTR
    bne BDT_N
    dec B_TXTPTR+1
BDT_N:
    dec B_TXTPTR
    rts

// Advance TXTPTR by 1
BEX_INC_TXTPTR:
    inc B_TXTPTR
    bne BIT_D
    inc B_TXTPTR+1
BIT_D:
    rts

// Shift 4-bit hex nibble in A (0..15) into BEX_VAL_L/H
BEX_PUSH_HEXNIB:
    ldy #$04
BPH_L:
    asl BEX_VAL_L
    rol BEX_VAL_H
    dey
    bne BPH_L
    ora BEX_VAL_L
    sta BEX_VAL_L
    inc BEX_T0
    rts

// Convert ASCII char in A -> hex nibble (0..15), C=1 if valid hex, C=0 if not
BEX_CHAR_TO_HEX:
    jsr BEX_UPCASE
    cmp #'0'
    bcc BCTH_NO
    cmp #'9'+1
    bcc BCTH_DIG
    cmp #'A'
    bcc BCTH_NO
    cmp #'F'+1
    bcs BCTH_NO
    sec
    sbc #$07
BCTH_DIG:
    and #$0F
    sec
    rts
BCTH_NO:
    clc
    rts

// Parse 1..4 hex digits from (TXTPTR) -> BEX_VAL_L/H (handles TOK_DEF = "DEF"!)
// Returns C=1 if >=1 digit parsed, C=0 if none. Leaves TXTPTR after last digit.
BEX_PARSE_HEX_TXTPTR:
    stz BEX_VAL_L
    stz BEX_VAL_H
    stz BEX_T0
BPHT_L:
    ldy #$00
    lda (B_TXTPTR),y
    cmp #TOK_DEF  // MS BASIC tokenizes "DEF" -> $94!
    bne BPHT_CH
    // Feed $D, $E, $F
    lda #$0D
    jsr BEX_PUSH_HEXNIB
    lda #$0E
    jsr BEX_PUSH_HEXNIB
    lda #$0F
    jsr BEX_PUSH_HEXNIB
    jsr BEX_INC_TXTPTR
    bra BPHT_L
BPHT_CH:
    jsr BEX_CHAR_TO_HEX
    bcc BPHT_END
    jsr BEX_PUSH_HEXNIB
    jsr BEX_INC_TXTPTR
    bra BPHT_L
BPHT_END:
    lda BEX_T0
    beq BPHT_NONE
    sec
    rts
BPHT_NONE:
    clc
    rts

// Parse 1..16 binary digits ('0'/'1') from (TXTPTR) -> BEX_VAL_L/H
BEX_PARSE_BIN_TXTPTR:
    stz BEX_VAL_L
    stz BEX_VAL_H
    stz BEX_T0
BPBT_L:
    ldy #$00
    lda (B_TXTPTR),y
    cmp #'0'
    beq BPBT_0
    cmp #'1'
    bne BPBT_END
    sec
    bra BPBT_SH
BPBT_0:
    clc
BPBT_SH:
    rol BEX_VAL_L
    rol BEX_VAL_H
    inc BEX_T0
    jsr BEX_INC_TXTPTR
    bra BPBT_L
BPBT_END:
    lda BEX_T0
    beq BPBT_NONE
    sec
    rts
BPBT_NONE:
    clc
    rts

// Native $xxxx / $xx literal in BASIC expression
BEX_EVAL_HEX_LIT:
    jsr BEX_INC_TXTPTR  // Skip '$'
    jsr BEX_PARSE_HEX_TXTPTR
    bcs BEHL_OK
    jmp B_SYNERR
BEHL_OK:
    jsr BEX_U16_TO_FAC
    jmp B_CHRGOT

// Native %xxxxxxxx literal in BASIC expression
BEX_EVAL_BIN_LIT:
    jsr BEX_INC_TXTPTR  // Skip '%'
    jsr BEX_PARSE_BIN_TXTPTR
    bcs BEBL_OK
    jmp B_SYNERR
BEBL_OK:
    jsr BEX_U16_TO_FAC
    jmp B_CHRGOT

// Format BEX_VAL_L/H into BEX_BUF as "$XX" (8-bit if hi==0) or "$XXXX" (16-bit)
// BEX_FMT_HEX16 always formats all 4 hex digits ("$XXXX"). Returns length in A.
BEX_FMT_HEX:
    ldx #$00
    lda #'$'
    sta BEX_BUF,x
    inx
    lda BEX_VAL_H
    beq BFH_LO
    jsr BEX_PUT_HEX_BUF
BFH_LO:
    lda BEX_VAL_L
    jsr BEX_PUT_HEX_BUF
    stz BEX_BUF,x
    txa
    rts

BEX_FMT_HEX16:
    ldx #$00
    lda #'$'
    sta BEX_BUF,x
    inx
    lda BEX_VAL_H
    jsr BEX_PUT_HEX_BUF
    bra BFH_LO

BEX_PUT_HEX_BUF:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr BEX_NIB_ASC
    sta BEX_BUF,x
    inx
    pla
    and #$0F
    jsr BEX_NIB_ASC
    sta BEX_BUF,x
    inx
    rts

BEX_NIB_ASC:
    ora #$30
    cmp #$3A
    bcc BNA_D
    adc #$06
BNA_D:
    rts

// Format BEX_VAL_L/H into BEX_BUF as "%XXXXXXXX" (8-bit) or "%XXXXXXXXXXXXXXXX" (16-bit)
// BEX_FMT_BIN16 always formats all 16 binary bits. Returns length in A.
BEX_FMT_BIN:
    ldx #$00
    lda #'%'
    sta BEX_BUF,x
    inx
    lda BEX_VAL_H
    beq BFB_LO
    jsr BEX_PUT_BIN_BUF
BFB_LO:
    lda BEX_VAL_L
    jsr BEX_PUT_BIN_BUF
    stz BEX_BUF,x
    txa
    rts

BEX_FMT_BIN16:
    ldx #$00
    lda #'%'
    sta BEX_BUF,x
    inx
    lda BEX_VAL_H
    jsr BEX_PUT_BIN_BUF
    bra BFB_LO

BEX_PUT_BIN_BUF:
    sta BEX_T0
    ldy #$08
BPBB_L:
    asl BEX_T0
    lda #'0'
    adc #$00
    sta BEX_BUF,x
    inx
    dey
    bne BPBB_L
    rts

// Return BEX_BUF (length in A) as a new BASIC string descriptor via STRINI+PUTNEW
BEX_RETURN_BUF_STR:
    pha  // Save length
    jsr B_STRINI  // Allocates A bytes, ptr in ($B1/$B2)
    pla
    tay
    beq BRBS_D
    dey
BRBS_L:
    lda BEX_BUF,y
    sta ($B1),y
    dey
    bpl BRBS_L
BRBS_D:
    jmp B_PUTNEW

// Parse hex string from ($71/$72) of length A (skips optional leading '$')
BEX_PARSE_HEX_STR:
    sta BEX_T1  // Length
    stz BEX_VAL_L
    stz BEX_VAL_H
    stz BEX_T0
    ldy #$00
BPHS_L:
    cpy BEX_T1
    bcs BPHS_END
    lda (B_INDEX),y
    iny
    cmp #' '
    beq BPHS_L
    cmp #'$'
    beq BPHS_L
    jsr BEX_CHAR_TO_HEX
    bcc BPHS_END
    phy
    jsr BEX_PUSH_HEXNIB
    ply
    bra BPHS_L
BPHS_END:
    lda BEX_T0
    beq BPHS_NO
    sec
    rts
BPHS_NO:
    clc
    rts

// Parse binary string from ($71/$72) of length A (skips optional leading '%')
BEX_PARSE_BIN_STR:
    sta BEX_T1
    stz BEX_VAL_L
    stz BEX_VAL_H
    stz BEX_T0
    ldy #$00
BPBS_L:
    cpy BEX_T1
    bcs BPBS_END
    lda (B_INDEX),y
    iny
    cmp #' '
    beq BPBS_L
    cmp #'%'
    beq BPBS_L
    cmp #'0'
    beq BPBS_0
    cmp #'1'
    bne BPBS_END
    sec
    bra BPBS_SH
BPBS_0:
    clc
BPBS_SH:
    rol BEX_VAL_L
    rol BEX_VAL_H
    inc BEX_T0
    bra BPBS_L
BPBS_END:
    lda BEX_T0
    beq BPBS_NO
    sec
    rts
BPBS_NO:
    clc
    rts

// ============================================================================
// 3. Converters: \10 / \$10 / \%00000110, HEX$(), BIN$(), >$, <$, >%, <%
// ============================================================================

// Instant Number Converter Statement: \10  |  \$10  |  \%00000110 (8 & 16-bit!)
// Displays the OTHER two bases:
//   \10          -> $0A  %00001010       (\4096 -> $1000  %0001000000000000)
//   \$10         -> 16  %00010000        (\$1234 -> 4660  %0001001000110100)
//   \%00000110   -> 6  $06               (\%0001000000000110 -> 4102  $1006)
BEX_STMT_CONV:
    jsr B_CHRGET                // Skip '\' (and any spaces)
    cmp #'$'
    beq BSC_HEX
    cmp #'%'
    beq BSC_BIN

    // Decimal / expression -> print HEX and BIN
    jsr B_FRMNUM
    jsr B_GETADR                // A = hi, Y = lo
    sty BEX_VAL_L
    sta BEX_VAL_H
    jsr BEX_FMT_HEX
    jsr BEX_PRINT_BUF
    jsr BEX_PRINT_2SP
    jsr BEX_FMT_BIN
    jsr BEX_PRINT_BUF
    jsr KRN_PUTCRLF
    jmp B_CHRGOT

BSC_HEX:
    jsr BEX_INC_TXTPTR          // Skip '$'
    jsr BEX_PARSE_HEX_TXTPTR    // -> BEX_VAL_L/H, BEX_T0 = digit count
    bcs BSC_HEX_OK
    jmp B_SYNERR
BSC_HEX_OK:
    lda BEX_T0
    pha                         // >2 hex digits forces 16-bit binary output
    lda BEX_VAL_H
    ldx BEX_VAL_L
    jsr B_LINPRT
    jsr BEX_PRINT_2SP
    pla
    cmp #$03
    bcs BSC_H16
    jsr BEX_FMT_BIN
    bra BSC_HP
BSC_H16:
    jsr BEX_FMT_BIN16
BSC_HP:
    jsr BEX_PRINT_BUF
    jsr KRN_PUTCRLF
    jmp B_CHRGOT

BSC_BIN:
    jsr BEX_INC_TXTPTR          // Skip '%'
    jsr BEX_PARSE_BIN_TXTPTR    // -> BEX_VAL_L/H, BEX_T0 = bit count
    bcs BSC_BIN_OK
    jmp B_SYNERR
BSC_BIN_OK:
    lda BEX_T0
    pha                         // >8 binary digits forces 16-bit hex output
    lda BEX_VAL_H
    ldx BEX_VAL_L
    jsr B_LINPRT
    jsr BEX_PRINT_2SP
    pla
    cmp #$09
    bcs BSC_B16
    jsr BEX_FMT_HEX
    bra BSC_BP
BSC_B16:
    jsr BEX_FMT_HEX16
BSC_BP:
    jsr BEX_PRINT_BUF
    jsr KRN_PUTCRLF
    jmp B_CHRGOT

BEX_PRINT_BUF:
    lda #<BEX_BUF
    ldy #>BEX_BUF
    jmp B_STROUT

BEX_PRINT_2SP:
    lda #' '
    jsr B_OUTDO
    lda #' '
    jmp B_OUTDO

// Tokenized Function: HEX$(expr) -> "$XX" (8-bit) or "$XXXX" (16-bit)
BEX_EVAL_HEXSTR:
    jsr B_CHRGET                // Advance past TOK_HEXSTR ($D9)
    jsr B_PARCHK                // Parse (expr) -> FAC
    jsr B_CHKNUM
    jsr B_GETADR                // A = hi, Y = lo
    sty BEX_VAL_L
    sta BEX_VAL_H
    jsr BEX_FMT_HEX
    jmp BEX_RETURN_BUF_STR

// Tokenized Function: BIN$(expr) -> "%XXXXXXXX" (8-bit) or "%XXXXXXXXXXXXXXXX"
BEX_EVAL_BINSTR:
    jsr B_CHRGET                // Advance past TOK_BINSTR ($DA)
    jsr B_PARCHK                // Parse (expr) -> FAC
    jsr B_CHKNUM
    jsr B_GETADR                // A = hi, Y = lo
    sty BEX_VAL_L
    sta BEX_VAL_H
    jsr BEX_FMT_BIN
    jmp BEX_RETURN_BUF_STR

// Statement: >$ expr  or  >% expr
BEX_STMT_GT:
    jsr B_CHRGET
    cmp #'$'
    beq BSG_HEX
    cmp #'%'
    beq BSG_BIN
    jmp B_SYNERR
BSG_HEX:
    jsr B_CHRGET
    jsr B_FRMNUM
    jsr B_GETADR
    sty BEX_VAL_L
    sta BEX_VAL_H
    jsr BEX_FMT_HEX
    bra BSG_PRINT
BSG_BIN:
    jsr B_CHRGET
    jsr B_FRMNUM
    jsr B_GETADR
    sty BEX_VAL_L
    sta BEX_VAL_H
    jsr BEX_FMT_BIN
BSG_PRINT:
    lda #<BEX_BUF
    ldy #>BEX_BUF
    jsr B_STROUT
    jsr KRN_PUTCRLF
    jmp B_CHRGOT

// Statement: <$ hex_or_str  or  <% bin_or_str
BEX_STMT_LT:
    jsr B_CHRGET
    cmp #'$'
    beq BSL_HEX
    cmp #'%'
    beq BSL_BIN
    jmp B_SYNERR
BSL_HEX:
    jsr B_CHRGET
    jsr BEX_READ_HEX_ARG
    bra BSL_PRINT
BSL_BIN:
    jsr B_CHRGET
    jsr BEX_READ_BIN_ARG
BSL_PRINT:
    lda BEX_VAL_H
    ldx BEX_VAL_L
    jsr B_LINPRT
    jsr KRN_PUTCRLF
    jmp B_CHRGOT

// Read hex arg for <$: accepts string expr ("FF" / A$), $FF, or bare FF
BEX_READ_HEX_ARG:
    cmp #'"'
    beq BRHA_STR
    cmp #'$'
    bne BRHA_TRY_RAW
    jsr BEX_INC_TXTPTR
    bra BRHA_RAW
BRHA_TRY_RAW:
    // Check if a BASIC string variable (letter + optional alnum + '$')
    jsr BEX_LOOKS_STRVAR
    bcs BRHA_STR
BRHA_RAW:
    jsr BEX_PARSE_HEX_TXTPTR
    bcs BRHA_OK
    jmp B_SYNERR
BRHA_OK:
    jmp B_CHRGOT
BRHA_STR:
    jsr BEX_DEC_TXTPTR
    jsr B_FRM_ELEM
    jsr B_LEN_HELPER
    jsr BEX_PARSE_HEX_STR
    bcs BRHA_SDONE
    jmp B_SYNERR
BRHA_SDONE:
    jmp B_CHRGOT

// Read binary arg for <%: accepts string expr ("1010" / B$), %1010, or bare 1010
BEX_READ_BIN_ARG:
    cmp #'"'
    beq BRBA_STR
    cmp #'%'
    bne BRBA_TRY_RAW
    jsr BEX_INC_TXTPTR
    bra BRBA_RAW
BRBA_TRY_RAW:
    jsr BEX_LOOKS_STRVAR
    bcs BRBA_STR
BRBA_RAW:
    jsr BEX_PARSE_BIN_TXTPTR
    bcs BRBA_OK
    jmp B_SYNERR
BRBA_OK:
    jmp B_CHRGOT
BRBA_STR:
    jsr BEX_DEC_TXTPTR
    jsr B_FRM_ELEM
    jsr B_LEN_HELPER
    jsr BEX_PARSE_BIN_STR
    bcs BRBA_SDONE
    jmp B_SYNERR
BRBA_SDONE:
    jmp B_CHRGOT

// Returns C=1 if (TXTPTR) starts a string variable (e.g. A$, H1$) or '('
BEX_LOOKS_STRVAR:
    ldy #$00
    lda (B_TXTPTR),y
    cmp #'('
    beq BLSV_YES
    jsr BEX_UPCASE
    cmp #'A'
    bcc BLSV_NO
    cmp #'Z'+1
    bcs BLSV_NO
BLSV_L:
    iny
    lda (B_TXTPTR),y
    cmp #'$'
    beq BLSV_YES
    jsr BEX_ISALNUM
    bcs BLSV_L
BLSV_NO:
    clc
    rts
BLSV_YES:
    sec
    rts

// Expression: >$ elem  or  >% elem  -> returns BASIC string ("$FF" / "%10101010")
BEX_EVAL_GT:
    jsr B_CHRGET
    cmp #'$'
    beq BEG_HEX
    cmp #'%'
    beq BEG_BIN
    jmp B_SYNERR
BEG_HEX:
    jsr B_FRM_ELEM
    jsr B_CHKNUM
    jsr B_GETADR
    sty BEX_VAL_L
    sta BEX_VAL_H
    jsr BEX_FMT_HEX
    jmp BEX_RETURN_BUF_STR
BEG_BIN:
    jsr B_FRM_ELEM
    jsr B_CHKNUM
    jsr B_GETADR
    sty BEX_VAL_L
    sta BEX_VAL_H
    jsr BEX_FMT_BIN
    jmp BEX_RETURN_BUF_STR

// Expression: <$ elem  or  <% elem  -> returns unsigned 16-bit number in FAC
BEX_EVAL_LT:
    jsr B_CHRGET
    cmp #'$'
    beq BEL_HEX
    cmp #'%'
    beq BEL_BIN
    jmp B_SYNERR
BEL_HEX:
    jsr B_CHRGET
    jsr BEX_READ_HEX_ARG
    jsr BEX_U16_TO_FAC
    jmp B_CHRGOT
BEL_BIN:
    jsr B_CHRGET
    jsr BEX_READ_BIN_ARG
    jsr BEX_U16_TO_FAC
    jmp B_CHRGOT

// ============================================================================
// 4. BBC-Style Two-Pass Inline 65C02 Assembler ([ ... ])
// ============================================================================

// Read BASIC numeric variable P -> BEX_P_L/H
BEX_LOAD_P:
    lda #'P'
    sta BEX_VARNAME
    stz BEX_VARNAME+1
    jsr BEX_GET_VAR_BY_BUF
    bcs BLP_OK
    stz BEX_P_L
    stz BEX_P_H
    rts
BLP_OK:
    lda BEX_VAL_L
    sta BEX_P_L
    lda BEX_VAL_H
    sta BEX_P_H
    rts

// Write BEX_P_L/H -> BASIC numeric variable P (creates P if needed)
BEX_SAVE_P:
    lda #'P'
    sta BEX_VARNAME
    stz BEX_VARNAME+1
    lda BEX_P_L
    sta BEX_VAL_L
    lda BEX_P_H
    sta BEX_VAL_H
    jmp BEX_SET_VAR_BY_BUF

// Look up numeric variable named in BEX_VARNAME (null-term) in VARTAB..ARYTAB
// (does NOT create missing variables, so pass-1 forward refs stay undefined!).
// Returns C=1 + value in BEX_VAL_L/H if found, C=0 if not found.
BEX_GET_VAR_BY_BUF:
    lda BEX_VARNAME
    jsr BEX_UPCASE
    and #$7F
    sta BEX_T2  // Name byte 0
    lda BEX_VARNAME+1
    beq BGV_C2
    jsr BEX_UPCASE
    and #$7F
BGV_C2:
    sta BEX_T3  // Name byte 1 (0 if 1-char)

    lda B_VARTAB
    sta BEX_PTR_L
    lda B_VARTAB+1
    sta BEX_PTR_H
BGV_LOOP:
    lda BEX_PTR_H
    cmp B_ARYTAB+1
    bcc BGV_CHK
    bne BGV_NOTFOUND
    lda BEX_PTR_L
    cmp B_ARYTAB
    bcs BGV_NOTFOUND
BGV_CHK:
    ldy #$00
    lda (BEX_PTR_L),y
    cmp BEX_T2
    bne BGV_NEXT
    iny
    lda (BEX_PTR_L),y
    cmp BEX_T3
    beq BGV_FOUND
BGV_NEXT:
    clc
    lda BEX_PTR_L
    adc #$07  // 7 bytes per simple variable in MS BASIC
    sta BEX_PTR_L
    bcc BGV_LOOP
    inc BEX_PTR_H
    bra BGV_LOOP
BGV_NOTFOUND:
    clc
    rts
BGV_FOUND:
    // Pointer to 5-byte float = BEX_PTR + 2
    clc
    lda BEX_PTR_L
    adc #$02
    ldy BEX_PTR_H
    bcc BGV_LD
    iny
BGV_LD:
    jsr B_LOAD_FAC
    jsr B_GETADR
    sty BEX_VAL_L
    sta BEX_VAL_H
    sec
    rts

// Assign BEX_VAL_L/H to BASIC variable named in BEX_VARNAME (creates via PTRGET)
BEX_SET_VAR_BY_BUF:
    // Save TXTPTR on stack
    lda B_TXTPTR
    pha
    lda B_TXTPTR+1
    pha

    lda #<BEX_VARNAME
    sta B_TXTPTR
    lda #>BEX_VARNAME
    sta B_TXTPTR+1
    jsr B_CHRGOT
    jsr B_PTRGET  // A(lo)/Y(hi) -> pointer to 5-byte float
    sta B_FORPNT
    sty B_FORPNT+1
    jsr BEX_U16_TO_FAC
    jsr B_STORE_FAC

    // Restore TXTPTR
    pla
    sta B_TXTPTR+1
    pla
    sta B_TXTPTR
    rts

// Entry point when BASIC encounters '['
BEX_INLINE_ASM:
    jsr BEX_INC_TXTPTR  // Skip '['
    jsr BEX_LOAD_P  // Load P -> BEX_P_L/H
    lda #$02
    sta BEX_OPT  // Default OPT = 2 (report errors, no listing)

BIA_NEXT_STMT:
    // Skip spaces at TXTPTR
    ldy #$00
    lda (B_TXTPTR),y
    cmp #' '
    bne BIA_CHK_END
    jsr BEX_INC_TXTPTR
    bra BIA_NEXT_STMT

BIA_CHK_END:
    cmp #']'
    beq BIA_EXIT
    cmp #':'
    bne BIA_CHK_EOL
    jsr BEX_INC_TXTPTR
    bra BIA_NEXT_STMT

BIA_CHK_EOL:
    cmp #$00
    bne BIA_DO_STMT
    // End of current BASIC line -> advance to next BASIC line in program!
    jsr BEX_INC_TXTPTR  // Now at next_lo
    ldy #$00
    lda (B_TXTPTR),y
    iny
    ora (B_TXTPTR),y
    bne BIA_NEXT_LINE
    // Reached end of BASIC program without closing ']'
    jsr BEX_SAVE_P
    jmp B_SYNERR

BIA_NEXT_LINE:
    // Copy new line number to CURLIN ($88/$89) and skip 4-byte line header
    ldy #$02
    lda (B_TXTPTR),y
    sta B_CURLIN
    iny
    lda (B_TXTPTR),y
    sta B_CURLIN+1
    clc
    lda B_TXTPTR
    adc #$04
    sta B_TXTPTR
    bcc BIA_NEXT_STMT
    inc B_TXTPTR+1
    bra BIA_NEXT_STMT

BIA_EXIT:
    jsr BEX_INC_TXTPTR  // Skip ']'
    jsr BEX_SAVE_P  // Write updated P back to BASIC variable P
    jmp B_CHRGOT

BDS_TERM_TOP:
    jmp BDS_TERM

// Detokenize one assembly statement from (TXTPTR) into BEX_BUF ($0200-$0277)
BIA_DO_STMT:
    ldx #$00  // Output index in BEX_BUF
    stz BEX_T0  // Quote state: 0=none, else quote char ('"' or "'")
BDS_LOOP:
    ldy #$00
    lda (B_TXTPTR),y
    beq BDS_TERM_TOP  // End of BASIC line
    ldy BEX_T0
    bne BDS_IN_STR
    // Outside string: stop on ':', ']', or comment (';' or '\')
    cmp #':'
    beq BDS_TERM_TOP
    cmp #']'
    beq BDS_TERM_TOP
    cmp #';'
    beq BDS_SKIP_CMT
    cmp #$5C  // '\' (BBC BASIC asm comment)
    beq BDS_SKIP_CMT
    cmp #'"'
    beq BDS_OPEN_Q
    cmp #$27  // "'"
    beq BDS_OPEN_Q
    // Check if BASIC token (>= $80) -> detokenize via B_TOKEN_TBL!
    cmp #$80
    bcs BDS_DETOK
    bra BDS_STORE

BDS_OPEN_Q:
    sta BEX_T0
    bra BDS_STORE

BDS_IN_STR:
    cmp BEX_T0
    bne BDS_STORE
    stz BEX_T0
    bra BDS_STORE

BDS_SKIP_CMT:
    // Skip comment to ':' or ']' or end of BASIC line ($00)
    jsr BEX_INC_TXTPTR
    ldy #$00
    lda (B_TXTPTR),y
    beq BDS_TERM
    cmp #']'
    beq BDS_TERM
    bra BDS_SKIP_CMT

BDS_DETOK:
    // Expand BASIC token A ($80-$C4 via B_TOKEN_TBL, $C5-$DA via BEX_TOK_NAMES)
    cmp #EXT_TOK_BASE
    bcs BDS_DETOK_EXT
    sec
    sbc #$80
    sta BEX_T1  // Token countdown
    lda #<B_TOKEN_TBL
    sta BEX_PTR_L
    lda #>B_TOKEN_TBL
    sta BEX_PTR_H
    bra BDT_FIND_GO
BDS_DETOK_EXT:
    sec
    sbc #EXT_TOK_BASE
    sta BEX_T1
    lda #<BEX_TOK_NAMES
    sta BEX_PTR_L
    lda #>BEX_TOK_NAMES
    sta BEX_PTR_H
BDT_FIND_GO:
    ldy #$00
BDT_FIND:
    lda BEX_T1
    beq BDT_COPY
BDT_SKIP:
    lda (BEX_PTR_L),y
    php
    inc BEX_PTR_L
    bne BDT_S1
    inc BEX_PTR_H
BDT_S1:
    plp
    bpl BDT_SKIP
    dec BEX_T1
    bra BDT_FIND
BDT_COPY:
    lda (BEX_PTR_L),y
    pha
    and #$7F
    cpx #$76
    bcs BDT_C1
    sta BEX_BUF,x
    inx
BDT_C1:
    inc BEX_PTR_L
    bne BDT_C2
    inc BEX_PTR_H
BDT_C2:
    pla
    bpl BDT_COPY
    jsr BEX_INC_TXTPTR
    jmp BDS_LOOP

BDS_STORE:
    cpx #$76
    bcs BDS_S1
    sta BEX_BUF,x
    inx
BDS_S1:
    jsr BEX_INC_TXTPTR
    jmp BDS_LOOP

BDS_TERM:
    stz BEX_BUF,x
    jsr BEX_ASM_ONE_STMT
    jmp BIA_NEXT_STMT

// ============================================================================
// Assemble Single Detokenized Statement in BEX_BUF ($0200, null-terminated)
// ============================================================================
BEX_SKIP_SP:
    lda BEX_BUF,x
    cmp #' '
    bne BSS_D
    inx
    bra BEX_SKIP_SP
BSS_D:
    rts

BEX_ASM_ERR:
    // On Pass 1 ((BEX_OPT & 2) == 0), ignore undefined/branch-range errors
    lda BEX_OPT
    and #$02
    bne BAE_FATAL
    rts
BAE_FATAL:
    jsr BEX_SAVE_P
    jmp B_SYNERR

BEX_ASM_ONE_STMT:
    ldx #$00
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    bne BAOS_GO
    rts
BAOS_GO:
    // Check for ".LABEL" (or ".BYTE"/".WORD"/".ASCII"/".ASCIIZ"/".TEXT")
    cmp #'.'
    bne BAOS_NO_DOT
    // Peek after '.': if BYTE/WORD/ASCII/TEXT -> directive, else BBC .LABEL!
    inx
    jsr BEX_CHK_DOT_DIR
    bcc BAOS_LABEL
    jmp BEX_ASM_DIR

BAOS_LABEL:
    // Read label name into BEX_VARNAME (1st two alnum chars used by MS BASIC)
    ldy #$00
    stz BEX_VARNAME
    stz BEX_VARNAME+1
    stz BEX_VARNAME+2
BLBL_L:
    lda BEX_BUF,x
    jsr BEX_ISALNUM
    bcc BLBL_DONE
    cpy #$02
    bcs BLBL_SKIP
    jsr BEX_UPCASE
    sta BEX_VARNAME,y
    iny
BLBL_SKIP:
    inx
    bra BLBL_L
BLBL_DONE:
    lda BEX_BUF,x
    cmp #':'  // Allow optional trailing ':' after .LABEL
    bne BLBL_SET
    inx
BLBL_SET:
    lda BEX_VARNAME
    bne BLBL_OK
    jmp B_SYNERR
BLBL_OK:
    phx  // Preserve X across BASIC PTRGET/STORE
    lda BEX_P_L
    sta BEX_VAL_L
    lda BEX_P_H
    sta BEX_VAL_H
    jsr BEX_SET_VAR_BY_BUF
    plx
    // Continue if an instruction follows .LABEL on the same line!
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    bne BAOS_NO_DOT
    rts

BAOS_NO_DOT:
    // Check OPT / EQUB / EQUW / EQUS / EQUZ / DB / DW / DCB / DCW
    jsr BEX_CHK_WORD_DIR
    bcc BAOS_INSTR
    jmp BEX_ASM_DIR

BAOS_INSTR:
    // Parse 3-char mnemonic into BEX_M0..M2
    ldy #$00
BAI_M:
    lda BEX_BUF,x
    beq BAI_SYN
    jsr BEX_UPCASE
    cmp #'A'
    bcc BAI_SYN
    cmp #'Z'+1
    bcs BAI_SYN
    sta BEX_M0,y
    inx
    iny
    cpy #$03
    bne BAI_M

    // Check 4th char: end, space, or Rockwell bit digit '0'..'7'
    lda BEX_BUF,x
    beq BAI_MOK
    cmp #' '
    beq BAI_MOK
    cmp #'0'
    bcc BAI_SYN
    cmp #'8'
    bcs BAI_SYN
    jmp BEX_ASM_ROCKWELL
BAI_SYN:
    jsr BEX_SAVE_P
    jmp B_SYNERR

BAI_MOK:
    // Handle INA / DEA aliases -> INC / DEC ACC
    lda BEX_M0
    cmp #'I'
    bne BAI_CHK_DEA
    lda BEX_M1
    cmp #'N'
    bne BAI_FIND
    lda BEX_M2
    cmp #'A'
    bne BAI_FIND
    lda #'C'
    sta BEX_M2
    bra BAI_FORCE_ACC
BAI_CHK_DEA:
    cmp #'D'
    bne BAI_FIND
    lda BEX_M1
    cmp #'E'
    bne BAI_FIND
    lda BEX_M2
    cmp #'A'
    bne BAI_FIND
    lda #'C'
    sta BEX_M2
BAI_FORCE_ACC:
    lda #MODE_ACC
    sta BEX_MODE
    jsr BEX_FIND_MNEM
    bcc BAI_SYN
    jmp BEX_EMIT_INSTR

BAI_FIND:
    jsr BEX_FIND_MNEM
    bcc BAI_SYN

    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    bne BAI_HAS_OP
    // No operand -> IMP or ACC
    lda #MODE_IMP
    sta BEX_MODE
    jsr BEX_FIND_OPCODE
    bcs BAI_EMIT_J
    lda #MODE_ACC
    sta BEX_MODE
    jsr BEX_FIND_OPCODE
    bcc BAI_SYN
BAI_EMIT_J:
    jmp BEX_EMIT_INSTR

BAI_HAS_OP:
    // Check Accumulator 'A'
    jsr BEX_UPCASE
    cmp #'A'
    bne BAI_CHK_IMM
    lda BEX_BUF+1,x
    beq BAI_ACC
    cmp #' '
    beq BAI_ACC
    bra BAI_CHK_IMM
BAI_ACC:
    lda #MODE_ACC
    sta BEX_MODE
    jmp BEX_EMIT_INSTR

BAI_CHK_IMM:
    lda BEX_BUF,x
    cmp #'#'
    bne BAI_CHK_IND
    inx
    jsr BEX_ASM_EVAL
    bcs BAI_IMM_OK
    jmp BEX_ASM_ERR
BAI_IMM_OK:
    lda #MODE_IMM
    sta BEX_MODE
    jmp BEX_EMIT_INSTR

BAI_CHK_IND:
    cmp #'('
    beq BAI_IS_IND
    jmp BAI_DIRECT
BAI_IS_IND:
    inx
    jsr BEX_ASM_EVAL
    bcs BAI_IND_OK
    jmp BEX_ASM_ERR
BAI_IND_OK:
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    cmp #','
    beq BAI_IND_X
    cmp #')'
    beq BAI_IND_RP
    jmp BAI_SYN
BAI_IND_RP:
    inx
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    cmp #','
    beq BAI_IND_Y
    cmp #$00
    beq BAI_IND_PLAIN
    jmp BAI_SYN
BAI_IND_PLAIN:
    lda #MODE_IND
    sta BEX_MODE
    jsr BEX_FIND_OPCODE
    bcs BAI_EMIT_J2
    lda #MODE_IZP
    sta BEX_MODE
    bra BAI_EMIT_J2
BAI_IND_X:
    inx
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    jsr BEX_UPCASE
    cmp #'X'
    bne BAI_SYN_J
    inx
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    cmp #')'
    bne BAI_SYN_J
    lda #MODE_IAX
    sta BEX_MODE
    jsr BEX_FIND_OPCODE
    bcs BAI_EMIT_J2
    lda #MODE_IZX
    sta BEX_MODE
    bra BAI_EMIT_J2
BAI_IND_Y:
    inx
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    jsr BEX_UPCASE
    cmp #'Y'
    bne BAI_SYN_J
    lda #MODE_IZY
    sta BEX_MODE
BAI_EMIT_J2:
    jmp BEX_EMIT_INSTR
BAI_SYN_J:
    jmp BAI_SYN

BAI_DIRECT:
    jsr BEX_ASM_EVAL
    bcs BAI_DIR_OK
    jmp BEX_ASM_ERR
BAI_DIR_OK:
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    cmp #','
    beq BAI_IDX

    // Branch (MODE_REL)?
    lda #MODE_REL
    sta BEX_MODE
    jsr BEX_FIND_OPCODE
    bcs BAI_REL

    // If defined (BEX_T1 == 0) and <= $FF, try ZP first, else ABS
    lda BEX_T1
    bne BAI_ABS  // Forward ref on pass 1 -> force 3-byte ABS!
    lda BEX_VAL_H
    bne BAI_ABS
    lda #MODE_ZP
    sta BEX_MODE
    jsr BEX_FIND_OPCODE
    bcs BAI_EMIT_J2
BAI_ABS:
    lda #MODE_ABS
    sta BEX_MODE
    jmp BEX_EMIT_INSTR

BAI_IDX:
    inx
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    jsr BEX_UPCASE
    cmp #'X'
    beq BAI_IDX_X
    cmp #'Y'
    bne BAI_SYN_J
    lda BEX_T1
    bne BAI_ABY
    lda BEX_VAL_H
    bne BAI_ABY
    lda #MODE_ZPY
    sta BEX_MODE
    jsr BEX_FIND_OPCODE
    bcs BEX_EMIT_INSTR
BAI_ABY:
    lda #MODE_ABY
    sta BEX_MODE
    bra BEX_EMIT_INSTR
BAI_IDX_X:
    lda BEX_T1
    bne BAI_ABX
    lda BEX_VAL_H
    bne BAI_ABX
    lda #MODE_ZPX
    sta BEX_MODE
    jsr BEX_FIND_OPCODE
    bcs BEX_EMIT_INSTR
BAI_ABX:
    lda #MODE_ABX
    sta BEX_MODE
    bra BEX_EMIT_INSTR

BAI_REL:
    // If forward ref undefined on pass 1, emit offset 0
    lda BEX_T1
    beq BAI_REL_CALC
    stz BEX_VAL_L
    bra BEX_EMIT_INSTR
BAI_REL_CALC:
    // rel = target - (BEX_P + 2)
    clc
    lda BEX_P_L
    adc #$02
    sta BEX_T2
    lda BEX_P_H
    adc #$00
    sta BEX_T3
    sec
    lda BEX_VAL_L
    sbc BEX_T2
    sta BEX_VAL_L
    lda BEX_VAL_H
    sbc BEX_T3
    beq BAI_REL_POS
    cmp #$FF
    bne BAI_REL_ERR
    lda BEX_VAL_L
    bpl BAI_REL_ERR
    bra BEX_EMIT_INSTR
BAI_REL_POS:
    lda BEX_VAL_L
    bpl BEX_EMIT_INSTR
BAI_REL_ERR:
    // Branch out of range -> ignore on pass 1, error on pass 2
    lda BEX_OPT
    and #$02
    bne BAI_REL_FATAL
    stz BEX_VAL_L
    bra BEX_EMIT_INSTR
BAI_REL_FATAL:
    jmp BAI_SYN

// Emit instruction at (BEX_P_L/H), print listing if OPT bit 0 set, advance BEX_P
BEX_EMIT_INSTR:
    jsr BEX_FIND_OPCODE
    bcs BEI_OK
    jmp BAI_SYN
BEI_OK:
    // Save starting PC for listing
    ldy BEX_P_L
    sty PTR_L
    ldy BEX_P_H
    sty PTR_H

    jsr BEX_EMIT_BYTE  // Emit opcode
    lda BEX_MODE
    cmp #MODE_IMP
    beq BEI_LIST
    cmp #MODE_ACC
    beq BEI_LIST
    cmp #MODE_ABS
    beq BEI_3
    cmp #MODE_ABX
    beq BEI_3
    cmp #MODE_ABY
    beq BEI_3
    cmp #MODE_IND
    beq BEI_3
    cmp #MODE_IAX
    beq BEI_3
    // 2-byte instruction
    lda BEX_VAL_L
    jsr BEX_EMIT_BYTE
    bra BEI_LIST
BEI_3:
    lda BEX_VAL_L
    jsr BEX_EMIT_BYTE
    lda BEX_VAL_H
    jsr BEX_EMIT_BYTE

BEI_LIST:
    lda BEX_OPT
    and #$01
    beq BEI_DONE
    // Reuse Monitor's DIS_ONE_LINE (PTR_L/H already set to start PC!)
    stz ASM_OVER
    jsr DIS_ONE_LINE
BEI_DONE:
    rts

// Emit 1 byte in A to (BEX_P_L/H) and increment BEX_P
BEX_EMIT_BYTE:
    ldy #$00
    sta (BEX_P_L),y
    inc BEX_P_L
    bne BEB_D
    inc BEX_P_H
BEB_D:
    rts

// ============================================================================
// Rockwell RMB0-7 / SMB0-7 / BBR0-7 / BBS0-7 in Inline Assembler
// ============================================================================
BEX_ASM_ROCKWELL:
    and #$07
    asl
    asl
    asl
    asl
    sta BEX_MODE  // bit << 4
    inx
    jsr BEX_SKIP_SP
    jsr BEX_ASM_EVAL
    bcs BAR_ZP
    jmp BEX_ASM_ERR
BAR_ZP:
    lda BEX_VAL_L
    pha  // Save zp byte
    lda BEX_M1
    cmp #'M'
    bne BAR_CHK_BB
    lda BEX_M2
    cmp #'B'
    bne BAR_ERR_POP
    lda BEX_M0
    cmp #'R'
    beq BAR_RMB
    cmp #'S'
    bne BAR_ERR_POP
    lda #$87
    bra BAR_EMIT2
BAR_RMB:
    lda #$07
BAR_EMIT2:
    ora BEX_MODE
    ldy BEX_P_L
    sty PTR_L
    ldy BEX_P_H
    sty PTR_H
    jsr BEX_EMIT_BYTE
    pla
    jsr BEX_EMIT_BYTE
    jmp BEI_LIST

BAR_ERR_POP:
    pla
    jmp BAI_SYN

BAR_CHK_BB:
    cmp #'B'
    bne BAR_ERR_POP
    lda BEX_M0
    cmp #'B'
    bne BAR_ERR_POP
    lda BEX_M2
    cmp #'R'
    beq BAR_BBR
    cmp #'S'
    bne BAR_ERR_POP
    lda #$8F
    bra BAR_BB_OP
BAR_BBR:
    lda #$0F
BAR_BB_OP:
    ora BEX_MODE
    sta BEX_MODE  // Full opcode
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    cmp #','
    bne BAR_ERR_POP
    inx
    jsr BEX_ASM_EVAL
    bcs BAR_BB_TGT
    pla
    jmp BEX_ASM_ERR
BAR_BB_TGT:
    lda BEX_T1
    beq BAR_BB_CALC
    stz BEX_VAL_L
    bra BAR_BB_EMIT
BAR_BB_CALC:
    clc
    lda BEX_P_L
    adc #$03
    sta BEX_T2
    lda BEX_P_H
    adc #$00
    sta BEX_T3
    sec
    lda BEX_VAL_L
    sbc BEX_T2
    sta BEX_VAL_L
    lda BEX_VAL_H
    sbc BEX_T3
    beq BAR_BB_POS
    cmp #$FF
    bne BAR_BB_OOR
    lda BEX_VAL_L
    bpl BAR_BB_OOR
    bra BAR_BB_EMIT
BAR_BB_POS:
    lda BEX_VAL_L
    bpl BAR_BB_EMIT
BAR_BB_OOR:
    lda BEX_OPT
    and #$02
    bne BAR_ERR_POP
    stz BEX_VAL_L
BAR_BB_EMIT:
    ldy BEX_P_L
    sty PTR_L
    ldy BEX_P_H
    sty PTR_H
    lda BEX_MODE
    jsr BEX_EMIT_BYTE
    pla  // zp
    jsr BEX_EMIT_BYTE
    lda BEX_VAL_L  // rel
    jsr BEX_EMIT_BYTE
    jmp BEI_LIST

// ============================================================================
// Directives: OPT, EQUB/.BYTE/DB, EQUW/.WORD/DW, EQUS/.ASCII/.TEXT, EQUZ/.ASCIIZ
// Directive IDs: 1=OPT, 2=EQUB, 3=EQUW, 4=EQUS, 5=EQUZ
// ============================================================================
BEX_CHK_DOT_DIR:
    stx BEX_T0
    jsr BEX_MATCH_BYTE
    bcs BCDD_YES
    ldx BEX_T0
    jsr BEX_MATCH_WORD
    bcs BCDD_YES
    ldx BEX_T0
    jsr BEX_MATCH_ASCIIZ
    bcs BCDD_YES
    ldx BEX_T0
    jsr BEX_MATCH_ASCII
    bcs BCDD_YES
    ldx BEX_T0
    jsr BEX_MATCH_TEXT
    bcs BCDD_YES
    ldx BEX_T0
    clc
    rts
BCDD_YES:
    sec
    rts

BEX_CHK_WORD_DIR:
    stx BEX_T0
    jsr BEX_MATCH_OPT
    bcs BCDD_YES
    ldx BEX_T0
    jsr BEX_MATCH_EQUB
    bcs BCDD_YES
    ldx BEX_T0
    jsr BEX_MATCH_EQUW
    bcs BCDD_YES
    ldx BEX_T0
    jsr BEX_MATCH_EQUS
    bcs BCDD_YES
    ldx BEX_T0
    jsr BEX_MATCH_EQUZ
    bcs BCDD_YES
    ldx BEX_T0
    jsr BEX_MATCH_DB
    bcs BCDD_YES
    ldx BEX_T0
    jsr BEX_MATCH_DW
    bcs BCDD_YES
    ldx BEX_T0
    clc
    rts

// Match keyword string at BEX_PTR_L/H (null-term) at BEX_BUF,X followed by space/0
BEX_MATCH_KW:
    ldy #$00
BMK_L:
    lda (BEX_PTR_L),y
    beq BMK_END
    lda BEX_BUF,x
    jsr BEX_UPCASE
    cmp (BEX_PTR_L),y
    bne BMK_NO
    inx
    iny
    bra BMK_L
BMK_END:
    lda BEX_BUF,x
    beq BMK_YES
    cmp #' '
    beq BMK_YES
BMK_NO:
    clc
    rts
BMK_YES:
    sec
    rts

BEX_MATCH_OPT:
    lda #<KW_OPT
    sta BEX_PTR_L
    lda #>KW_OPT
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N
    lda #$01
BMO_N:
    rts
BEX_MATCH_EQUB:
    lda #<KW_EQUB
    sta BEX_PTR_L
    lda #>KW_EQUB
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N
    lda #$02
    rts
BEX_MATCH_DB:
    lda #<KW_DB
    sta BEX_PTR_L
    lda #>KW_DB
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N
    lda #$02
    rts
BEX_MATCH_BYTE:
    lda #<KW_BYTE
    sta BEX_PTR_L
    lda #>KW_BYTE
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N
    lda #$02
    rts
BEX_MATCH_EQUW:
    lda #<KW_EQUW
    sta BEX_PTR_L
    lda #>KW_EQUW
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N
    lda #$03
    rts
BEX_MATCH_DW:
    lda #<KW_DW
    sta BEX_PTR_L
    lda #>KW_DW
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N
    lda #$03
    rts
BEX_MATCH_WORD:
    lda #<KW_WORD
    sta BEX_PTR_L
    lda #>KW_WORD
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N
    lda #$03
    rts
BEX_MATCH_EQUS:
    lda #<KW_EQUS
    sta BEX_PTR_L
    lda #>KW_EQUS
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N2
    lda #$04
BMO_N2:
    rts
BEX_MATCH_ASCII:
    lda #<KW_ASCII
    sta BEX_PTR_L
    lda #>KW_ASCII
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N2
    lda #$04
    rts
BEX_MATCH_TEXT:
    lda #<KW_TEXT
    sta BEX_PTR_L
    lda #>KW_TEXT
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N2
    lda #$04
    rts
BEX_MATCH_EQUZ:
    lda #<KW_EQUZ
    sta BEX_PTR_L
    lda #>KW_EQUZ
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N2
    lda #$05
    rts
BEX_MATCH_ASCIIZ:
    lda #<KW_ASCIIZ
    sta BEX_PTR_L
    lda #>KW_ASCIIZ
    sta BEX_PTR_H
    jsr BEX_MATCH_KW
    bcc BMO_N2
    lda #$05
    rts

// Execute directive A (1=OPT, 2=EQUB, 3=EQUW, 4=EQUS, 5=EQUZ)
BEX_ASM_DIR:
    sta BEX_MODE
    cmp #$01
    bne BAD_DATA
    // OPT expr
    jsr BEX_ASM_EVAL
    bcs BAD_OPT_OK
    jmp BAI_SYN
BAD_OPT_OK:
    lda BEX_VAL_L
    sta BEX_OPT
    rts

BAD_DATA:
    // Print address prefix if OPT bit 0 (listing) is set
    lda BEX_OPT
    and #$01
    beq BAD_LOOP
    lda BEX_P_H
    jsr PUTHEX
    lda BEX_P_L
    jsr PUTHEX
    lda #':'
    jsr PUTCH

BAD_LOOP:
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    beq BAD_END
    cmp #'"'
    beq BAD_STR
    // Numeric item (EQUB/EQUS/EQUZ -> 1 byte, EQUW -> 2 bytes)
    jsr BEX_ASM_EVAL
    bcs BAD_NUM_OK
    jmp BEX_ASM_ERR
BAD_NUM_OK:
    lda BEX_VAL_L
    jsr BEX_EMIT_LIST_B
    lda BEX_MODE
    cmp #$03  // EQUW?
    bne BAD_NEXT
    lda BEX_VAL_H
    jsr BEX_EMIT_LIST_B
    bra BAD_NEXT

BAD_STR:
    inx
BAD_SL:
    lda BEX_BUF,x
    beq BAD_END
    inx
    cmp #'"'
    beq BAD_NEXT
    jsr BEX_EMIT_LIST_B
    bra BAD_SL

BAD_NEXT:
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    cmp #','
    bne BAD_END
    inx
    bra BAD_LOOP

BAD_END:
    lda BEX_MODE
    cmp #$05  // EQUZ / .ASCIIZ -> append $00
    bne BAD_FIN
    lda #$00
    jsr BEX_EMIT_LIST_B
BAD_FIN:
    lda BEX_OPT
    and #$01
    beq BAD_RET
    jsr PUTCRLF
BAD_RET:
    rts

BEX_EMIT_LIST_B:
    pha
    jsr BEX_EMIT_BYTE
    lda BEX_OPT
    and #$01
    beq BELB_N
    jsr PUTSP
    pla
    jmp PUTHEX
BELB_N:
    pla
    rts

// ============================================================================
// Inline Assembler Expression Evaluator (at BEX_BUF,X -> BEX_VAL_L/H)
// Supports: <expr (lo), >expr (hi), $hex, %bin, 'c', decimal, * (PC),
//           BASIC variables (VARTAB), and binary + / - operators.
// Sets BEX_T1 = 1 if any undefined forward reference was encountered.
// Returns C=1 on success, C=0 on error (or undefined on pass 2).
// ============================================================================
BEX_ASM_EVAL:
    jsr BEX_SKIP_SP
    stz BEX_T1  // Undef flag = 0
    lda BEX_BUF,x
    cmp #'<'
    beq BAE_LO
    cmp #'>'
    beq BAE_HI
    jmp BEX_EVAL_SUM
BAE_LO:
    inx
    jsr BEX_EVAL_SUM
    bcc BAE_FAIL
    stz BEX_VAL_H
    sec
    rts
BAE_HI:
    inx
    jsr BEX_EVAL_SUM
    bcc BAE_FAIL
    lda BEX_VAL_H
    sta BEX_VAL_L
    stz BEX_VAL_H
    sec
    rts
BAE_FAIL:
    clc
    rts

BEX_EVAL_SUM:
    jsr BEX_EVAL_TERM
    bcc BAE_FAIL
BES_OP_LOOP:
    jsr BEX_SKIP_SP
    lda BEX_BUF,x
    cmp #'+'
    beq BES_ADD
    cmp #'-'
    beq BES_SUB
    // If undef encountered and Pass 2 (OPT & 2), fail!
    lda BEX_T1
    beq BES_OK
    lda BEX_OPT
    and #$02
    bne BAE_FAIL
BES_OK:
    sec
    rts

BES_ADD:
    inx
    lda BEX_VAL_L
    pha
    lda BEX_VAL_H
    pha
    jsr BEX_EVAL_TERM
    bcc BES_POP2_FAIL
    pla
    sta BEX_T3
    pla
    clc
    adc BEX_VAL_L
    sta BEX_VAL_L
    lda BEX_T3
    adc BEX_VAL_H
    sta BEX_VAL_H
    bra BES_OP_LOOP

BES_SUB:
    inx
    lda BEX_VAL_L
    pha
    lda BEX_VAL_H
    pha
    jsr BEX_EVAL_TERM
    bcc BES_POP2_FAIL
    pla
    sta BEX_T3
    pla
    sec
    sbc BEX_VAL_L
    sta BEX_VAL_L
    lda BEX_T3
    sbc BEX_VAL_H
    sta BEX_VAL_H
    bra BES_OP_LOOP

BES_POP2_FAIL:
    pla
    pla
    clc
    rts

BEX_EVAL_TERM:
    jsr BEX_SKIP_SP
    stz BEX_VAL_L
    stz BEX_VAL_H
    lda BEX_BUF,x
    beq BET_FAIL
    cmp #'$'
    beq BET_HEX
    cmp #'%'
    beq BET_BIN
    cmp #'*'
    beq BET_PC
    cmp #$27  // "'" char literal
    beq BET_CHR
    cmp #'0'
    bcc BET_FAIL
    cmp #'9'+1
    bcc BET_DEC
    jsr BEX_UPCASE
    cmp #'A'
    bcc BET_FAIL
    cmp #'Z'+1
    bcs BET_FAIL
    jmp BET_VAR
BET_FAIL:
    clc
    rts

BET_PC:
    inx
    lda BEX_P_L
    sta BEX_VAL_L
    lda BEX_P_H
    sta BEX_VAL_H
    sec
    rts

BET_CHR:
    inx
    lda BEX_BUF,x
    beq BET_FAIL
    sta BEX_VAL_L
    inx
    lda BEX_BUF,x
    cmp #$27
    bne BET_CHR_OK
    inx
BET_CHR_OK:
    sec
    rts

BET_HEX:
    inx
    stz BEX_T0
BETH_L:
    lda BEX_BUF,x
    jsr BEX_CHAR_TO_HEX
    bcc BETH_D
    jsr BEX_PUSH_HEXNIB
    inx
    bra BETH_L
BETH_D:
    lda BEX_T0
    beq BET_FAIL
    sec
    rts

BET_BIN:
    inx
    stz BEX_T0
BETB_L:
    lda BEX_BUF,x
    cmp #'0'
    beq BETB_0
    cmp #'1'
    bne BETB_D
    sec
    bra BETB_SH
BETB_0:
    clc
BETB_SH:
    rol BEX_VAL_L
    rol BEX_VAL_H
    inc BEX_T0
    inx
    bra BETB_L
BETB_D:
    lda BEX_T0
    beq BET_FAIL
    sec
    rts

BET_DEC:
    stz BEX_T0
BETD_L:
    lda BEX_BUF,x
    cmp #'0'
    bcc BETD_D
    cmp #'9'+1
    bcs BETD_D
    and #$0F
    pha
    // BEX_VAL = BEX_VAL * 10 = (val * 2) + (val * 8)
    asl BEX_VAL_L
    rol BEX_VAL_H
    lda BEX_VAL_L
    sta BEX_T2
    lda BEX_VAL_H
    sta BEX_T3
    asl BEX_VAL_L
    rol BEX_VAL_H
    asl BEX_VAL_L
    rol BEX_VAL_H
    clc
    lda BEX_VAL_L
    adc BEX_T2
    sta BEX_VAL_L
    lda BEX_VAL_H
    adc BEX_T3
    sta BEX_VAL_H
    pla
    clc
    adc BEX_VAL_L
    sta BEX_VAL_L
    bcc BETD_NC
    inc BEX_VAL_H
BETD_NC:
    inc BEX_T0
    inx
    bra BETD_L
BETD_D:
    lda BEX_T0
    bne BETD_OK
    clc
    rts
BETD_OK:
    sec
    rts

BET_VAR:
    // Copy BASIC variable name (first 2 alnum chars) into BEX_VARNAME
    ldy #$00
    stz BEX_VARNAME
    stz BEX_VARNAME+1
    stz BEX_VARNAME+2
BETV_L:
    lda BEX_BUF,x
    jsr BEX_ISALNUM
    bcc BETV_LK
    cpy #$02
    bcs BETV_SK
    jsr BEX_UPCASE
    sta BEX_VARNAME,y
    iny
BETV_SK:
    inx
    bra BETV_L
BETV_LK:
    // Special case: bare "P" uses live BEX_P_L/H!
    lda BEX_VARNAME
    cmp #'P'
    bne BETV_BASIC
    lda BEX_VARNAME+1
    bne BETV_BASIC
    lda BEX_P_L
    sta BEX_VAL_L
    lda BEX_P_H
    sta BEX_VAL_H
    sec
    rts
BETV_BASIC:
    phx
    lda BEX_T1  // Preserve undef flag
    pha
    jsr BEX_GET_VAR_BY_BUF
    bcs BETV_FOUND
    // Not defined yet -> set undef flag, return 0
    pla
    lda #$01
    sta BEX_T1
    stz BEX_VAL_L
    stz BEX_VAL_H
    plx
    sec
    rts
BETV_FOUND:
    pla
    sta BEX_T1
    plx
    sec
    rts

// ============================================================================
// Mnemonic & Opcode Lookup (reuses Monitor's MNEM_TBL / OP_MNEM / OP_MODE!)
// ============================================================================
BEX_FIND_MNEM:
    phx
    ldy #$00
    ldx #$00
BFM_L:
    cpy #NUM_MNEMS
    bcs BFM_NO
    lda MNEM_TBL,x
    cmp BEX_M0
    bne BFM_N
    lda MNEM_TBL+1,x
    cmp BEX_M1
    bne BFM_N
    lda MNEM_TBL+2,x
    cmp BEX_M2
    beq BFM_YES
BFM_N:
    inx
    inx
    inx
    iny
    bra BFM_L
BFM_YES:
    sty BEX_MIDX
    plx
    sec
    rts
BFM_NO:
    plx
    clc
    rts

BEX_FIND_OPCODE:
    phx
    ldx #$00
BFO_L:
    lda OP_MNEM,x
    cmp BEX_MIDX
    bne BFO_N
    lda OP_MODE,x
    cmp BEX_MODE
    beq BFO_YES
BFO_N:
    inx
    bne BFO_L
    plx
    clc
    rts
BFO_YES:
    txa
    plx
    sec
    rts

// ============================================================================
// Directive Keywords
// ============================================================================
KW_OPT:
.text "OPT"
.byte 0
KW_EQUB:
.text "EQUB"
.byte 0
KW_DB:
.text "DB"
.byte 0
KW_BYTE:
.text "BYTE"
.byte 0
KW_EQUW:
.text "EQUW"
.byte 0
KW_DW:
.text "DW"
.byte 0
KW_WORD:
.text "WORD"
.byte 0
KW_EQUS:
.text "EQUS"
.byte 0
KW_ASCII:
.text "ASCII"
.byte 0
KW_TEXT:
.text "TEXT"
.byte 0
KW_EQUZ:
.text "EQUZ"
.byte 0
KW_ASCIIZ:
.text "ASCIIZ"
.byte 0

// ============================================================================
// 5. Table-Driven BASIC VIC, Sprite, Game & Easter-Egg Extensions
// ============================================================================
// ============================================================================
// 7. Extension Tokenizer Hook (L248C), LIST Detokenizer (L25E8) & Token Table
// ============================================================================

// Called from PARSE_INPUT_LINE (L248C):
//   1. Copies $xxxx hex literals verbatim (so $DEF is never mangled to TOK_DEF)
//   2. Tokenizes extension keywords ($C5-$DA) case-insensitively w/ boundary
//   3. Falls back cleanly to standard MS BASIC cruncher (L248C_ORIG, $80-$C4)
BEX_CRUNCH_HOOK:
    lda INPUTBUFFERX,x
    cmp #'$'
    bne BCH_TRY_EXT
    lda INPUTBUFFERX+1,x
    jsr BEX_CHAR_TO_HEX
    bcc BCH_TRY_EXT
    // Copy '$' + all immediately following hex digits verbatim
    lda #'$'
    iny
    sta INPUTBUFFER-5,y
    inx
BCH_HEX_LP:
    lda INPUTBUFFERX,x
    jsr BEX_CHAR_TO_HEX
    bcc BCH_HEX_DN
    lda INPUTBUFFERX,x
    iny
    sta INPUTBUFFER-5,y
    inx
    bra BCH_HEX_LP
BCH_HEX_DN:
    jmp L246C

BCH_TRY_EXT:
    sty STRNG2                  // Save output write offset Y
    stx TXTPTR                  // Save input read offset X
    lda #EXT_TOK_BASE           // Start at $C5
    sta BEX_T0
    lda #<BEX_TOK_NAMES
    sta BEX_PTR_L
    lda #>BEX_TOK_NAMES
    sta BEX_PTR_H

BCH_NEXT_KW:
    ldy #$00
    lda (BEX_PTR_L),y
    beq BCH_NO_MATCH
    ldx TXTPTR
BCH_CMP_LP:
    lda (BEX_PTR_L),y
    sta BEX_T1                  // Raw table byte (bit 7 = end of keyword)
    and #$7F
    sta BEX_T2                  // Expected uppercase char
    lda INPUTBUFFERX,x
    jsr BEX_UPCASE
    cmp BEX_T2
    bne BCH_SKIP_KW
    bit BEX_T1
    bmi BCH_CHK_BOUND
    inx
    iny
    bra BCH_CMP_LP

BCH_CHK_BOUND:
    // Keywords ending in '$' (HEX$, BIN$) need no trailing boundary check
    lda BEX_T2
    cmp #'$'
    beq BCH_MATCHED
    // Alphabetic keywords require next char NOT to be alphanumeric or '$'
    lda INPUTBUFFERX+1,x
    cmp #'$'
    beq BCH_SKIP_KW
    jsr BEX_ISALNUM
    bcs BCH_SKIP_KW

BCH_MATCHED:
    // X points to last char of matched keyword (L24AC will INX past it)
    lda BEX_T0
    jmp L24AA

BCH_SKIP_KW:
    ldy #$00
BCH_SK_LP:
    lda (BEX_PTR_L),y
    php
    inc BEX_PTR_L
    bne BCH_SK1
    inc BEX_PTR_H
BCH_SK1:
    plp
    bpl BCH_SK_LP
    inc BEX_T0
    bra BCH_NEXT_KW

BCH_NO_MATCH:
    ldx TXTPTR
    ldy STRNG2
    jmp L248C_ORIG

// Called from LIST (L25E8) when token byte A >= EXT_TOK_BASE ($C5)
BEX_LIST_DETOK:
    sty FORPNT
    sec
    sbc #EXT_TOK_BASE
    tax                         // X = 0-based index into BEX_TOK_NAMES
    lda #<BEX_TOK_NAMES
    sta BEX_PTR_L
    lda #>BEX_TOK_NAMES
    sta BEX_PTR_H
    ldy #$00
BLD_FIND:
    txa
    beq BLD_PRINT
BLD_SKIP:
    lda (BEX_PTR_L),y
    php
    inc BEX_PTR_L
    bne BLD_S1
    inc BEX_PTR_H
BLD_S1:
    plp
    bpl BLD_SKIP
    dex
    bra BLD_FIND
BLD_PRINT:
    lda (BEX_PTR_L),y
    bmi BLD_LAST
    jsr B_OUTDO
    inc BEX_PTR_L
    bne BLD_PRINT
    inc BEX_PTR_H
    bra BLD_PRINT
BLD_LAST:
    jmp L25CA                   // Masks bit 7, prints last char, restores Y

// Extension Token Name Table ($C5-$DA; bit 7 set on last char, $00 terminated)
BEX_TOK_NAMES:
    .text "CAL";    .byte 'L' | $80     // $C5 CALL
    .text "MO";     .byte 'N' | $80     // $C6 MON
    .text "EXI";    .byte 'T' | $80     // $C7 EXIT
    .text "CL";     .byte 'S' | $80     // $C8 CLS
    .text "COLO";   .byte 'R' | $80     // $C9 COLOR
    .text "LOCAT";  .byte 'E' | $80     // $CA LOCATE
    .text "PLO";    .byte 'T' | $80     // $CB PLOT
    .text "SPRIT";  .byte 'E' | $80     // $CC SPRITE
    .text "MOD";    .byte 'E' | $80     // $CD MODE
    .text "VSYN";   .byte 'C' | $80     // $CE VSYNC
    .text "OL";     .byte 'D' | $80     // $CF OLD
    .text "SOUN";   .byte 'D' | $80     // $D0 SOUND
    .text "MUT";    .byte 'E' | $80     // $D1 MUTE
    .text "LIF";    .byte 'E' | $80     // $D2 LIFE
    .text "SNAK";   .byte 'E' | $80     // $D3 SNAKE
    .text "INVADER";.byte 'S' | $80     // $D4 INVADERS
    .text "TETRI";  .byte 'S' | $80     // $D5 TETRIS
    .text "CHEDI";  .byte 'T' | $80     // $D6 CHEDIT
    .text "DIA";    .byte 'G' | $80     // $D7 DIAG
    .text "KE";     .byte 'Y' | $80     // $D8 KEY
    .text "HEX";    .byte '$' | $80     // $D9 HEX$
    .text "BIN";    .byte '$' | $80     // $DA BIN$
    .byte $00                           // End of table

// --- CLS: Clear VIC + Serial Console ---
BEX_CMD_CLS:
    jsr MON_CLS
    jmp B_CHRGOT

// --- COLOR fg[, bg[, border]] ---
BEX_CMD_COLOR:
    jsr B_GETBYT
    txa
    and #$0F
    sta $4908          // VIC_FGCOL
    jsr B_CHRGOT
    cmp #','
    bne BCC_DONE
    jsr B_CHRGET
    jsr B_GETBYT
    txa
    and #$0F
    sta $4902          // VIC_BGCOL
    jsr B_CHRGOT
    cmp #','
    bne BCC_DONE
    jsr B_CHRGET
    jsr B_GETBYT
    txa
    and #$0F
    sta $4901          // VIC_BORDER
BCC_DONE:
    jmp B_CHRGOT

// --- LOCATE col, row ---
BEX_CMD_LOCATE:
    jsr B_GETBYT
    stx $4905          // VIC_CUR_X
    jsr B_CHKCOM
    jsr B_GETBYT
    stx $4906          // VIC_CUR_Y
    jmp B_CHRGOT

// --- PLOT col, row, ch[, color] ---
BEX_CMD_PLOT:
    jsr B_GETBYT
    stx BEX_T0         // col
    jsr B_CHKCOM
    jsr B_GETBYT
    stx K_VIC_ROW      // row
    jsr B_CHKCOM
    jsr B_GETBYT
    stx BEX_T1         // ch
    // Optional 4th arg: color attr (default = (VIC_BGCOL<<4)|VIC_FGCOL)
    jsr B_CHRGOT
    cmp #','
    bne BCP_DEFCOL
    jsr B_CHRGET
    jsr B_GETBYT
    txa
    bra BCP_DRAW
BCP_DEFCOL:
    lda $4902
    asl
    asl
    asl
    asl
    ora $4908
BCP_DRAW:
    tay                // Y = color attr
    ldx BEX_T0         // X = col
    lda BEX_T1         // A = char
    jsr K_VIC_PLOT
    jmp B_CHRGOT

// --- SPRITE id, x, y, ch, col[, flags] ---
BEX_CMD_SPRITE:
    jsr B_GETBYT
    stx BEX_T0         // sprite id (0..7)
    jsr B_CHKCOM
    jsr B_FRMNUM
    jsr B_GETADR       // 16-bit X -> B_LINNUM (A=hi, Y=lo)
    sty K_SPR_XL
    sta K_SPR_XH
    jsr B_CHKCOM
    jsr B_GETBYT
    stx K_SPR_Y
    jsr B_CHKCOM
    jsr B_GETBYT
    stx K_SPR_CH
    jsr B_CHKCOM
    jsr B_GETBYT
    stx K_SPR_COL
    lda #$01           // Default flags = enabled (1x)
    sta K_SPR_FLG
    jsr B_CHRGOT
    cmp #','
    bne BCSP_GO
    jsr B_CHRGET
    jsr B_GETBYT
    stx K_SPR_FLG
BCSP_GO:
    ldx BEX_T0
    jsr K_VIC_SPRITE
    jmp B_CHRGOT

// --- MODE n (0 = 40x25, nonzero = 29x19 2x zoom) ---
BEX_CMD_MODE:
    jsr B_GETBYT
    lda $4900
    cpx #$00
    beq BCM_M0
    ora #$02
    bra BCM_SET
BCM_M0:
    and #$FD
BCM_SET:
    sta $4900
    jmp B_CHRGOT

// --- VSYNC: Wait for next VIC frame ---
BEX_CMD_VSYNC:
    jsr K_VIC_VSYNC
    jmp B_CHRGOT

// --- OLD: Recover BASIC program after NEW ---
BEX_CMD_OLD:
    ldy #$01
    lda #$01
    sta (B_TXTTAB),y
    jsr B_RELINK
    clc
    lda B_INDEX
    adc #$02
    sta B_VARTAB
    lda B_INDEX+1
    adc #$00
    sta B_VARTAB+1
    jmp B_CLEARC

// --- SOUND voice(1..3), freq(0..65535)[, dur_frames[, wave(1=Tri,2=Saw,3=Pulse,4=Noise)]] ---
BEX_CMD_SOUND:
    jsr B_GETBYT       // X = voice (1..3; 0 treated as 1)
    txa
    beq BCS_V0
    dec
BCS_V0:
    cmp #$03
    bcc BCS_VOK
    lda #$02
BCS_VOK:
    // Voice register offset = voice * 7 (0, 7, or 14) -> BEX_T0
    sta BEX_T0
    asl
    asl
    asl                // * 8
    sec
    sbc BEX_T0         // * 7
    sta BEX_T0
    // Frequency (16-bit)
    jsr B_CHKCOM
    jsr B_FRMNUM
    jsr B_GETADR       // A = hi, Y = lo
    sty BEX_VAL_L
    sta BEX_VAL_H
    // Optional duration (default 0 = hold note)
    stz BEX_T1
    lda #$40           // Default waveform = Pulse ($40)
    sta BEX_T2
    jsr B_CHRGOT
    cmp #','
    bne BCS_PLAY
    jsr B_CHRGET
    jsr B_GETBYT
    stx BEX_T1         // dur frames
    jsr B_CHRGOT
    cmp #','
    bne BCS_PLAY
    jsr B_CHRGET
    jsr B_GETBYT       // wave: 1=Tri($10), 2=Saw($20), 3=Pulse($40), 4=Noise($80), or raw $10..$F0
    txa
    cmp #$10
    bcs BCS_WRAW
    cmp #$01
    beq BCS_W1
    cmp #$02
    beq BCS_W2
    cmp #$04
    beq BCS_W4
    lda #$40
    bra BCS_WRAW
BCS_W1:
    lda #$10
    bra BCS_WRAW
BCS_W2:
    lda #$20
    bra BCS_WRAW
BCS_W4:
    lda #$80
BCS_WRAW:
    and #$F0
    sta BEX_T2
BCS_PLAY:
    ldx BEX_T0
    lda BEX_VAL_L
    ora BEX_VAL_H
    bne BCS_ON
    // Freq = 0 -> release / mute this voice
    stz $4804,x
    jmp B_CHRGOT
BCS_ON:
    lda #$0F           // Master volume = 15
    sta $4818
    lda BEX_VAL_L
    sta $4800,x
    lda BEX_VAL_H
    sta $4801,x
    stz $4802,x        // PW = $0800 (50% square)
    lda #$08
    sta $4803,x
    lda #$08           // Attack=0 (2ms), Decay=8 (300ms)
    sta $4805,x
    lda #$A8           // Sustain=10, Release=8 (300ms)
    sta $4806,x
    lda BEX_T2
    ora #$01           // Gate ON
    sta $4804,x
    // If duration > 0, wait dur frames via VSYNC then release gate
    ldy BEX_T1
    beq BCS_DONE
BCS_WAIT:
    jsr K_VIC_VSYNC
    dey
    bne BCS_WAIT
    ldx BEX_T0
    lda BEX_T2         // Gate OFF (release)
    sta $4804,x
BCS_DONE:
    jmp B_CHRGOT

// --- MUTE: Silence all 3 SID voices ($4800-$4818) ---
BEX_CMD_MUTE:
    ldx #$18
BCM_SIL:
    stz $4800,x
    dex
    bpl BCM_SIL
    jmp B_CHRGOT

// --- KEY tokenized expression function ($D8): non-blocking ACIA key (0 if none) ---
BEX_EVAL_KEY:
    jsr B_CHRGET                // Advance past TOK_KEY ($D8)
    jsr K_CHKKEY
    bcs BEK_GOT
    lda #$00
BEK_GOT:
    sta BEX_VAL_L
    stz BEX_VAL_H
    jsr BEX_U16_TO_FAC
    jmp B_CHRGOT

// --- Easter-Egg ROM App Launchers (from BASIC) ---
BEX_CMD_LIFE:
    jsr ROM_LIFE
    jmp B_CHRGOT

BEX_CMD_SNAKE:
    jsr ROM_SNAKE
    jmp B_CHRGOT

BEX_CMD_INVADERS:
    jsr ROM_INVADERS
    jmp B_CHRGOT

BEX_CMD_TETRIS:
    jsr ROM_TETRIS
    jmp B_CHRGOT

BEX_CMD_CHEDIT:
    jsr ROM_CHEDIT
    jmp B_CHRGOT

BEX_CMD_DIAG:
    jsr ROM_DIAG
    jmp B_CHRGOT
BEX_END:
