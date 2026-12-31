.file [name="%o.bin", type="bin", segments="ROM"]

.segmentdef ROM [min=$8000, max=$ffff, fill, fillByte=$ea]
.segment ROM
.encoding "ascii"

// ============================================================================
// BE6502 ACORN-COMPATIBLE MOS 1.20 + BBC BASIC II (Standalone 32 KB ROM)
// ============================================================================
// Written in pure 6502 KickAssembler (runs on both 6502 and W65C02S).
//
// Architecture:
//   $8000-$DFFF : BBC BASIC II Interpreter & Structured Programming Language
//                 - True single-byte tokenization ($80-$CD) + Acorn '.' shortcuts
//                   (P., L., R., M., F., N., REP., U., PRO., ENDP., SA., LO., etc.)
//                 - Authentic BBC line storage ($0D, hi, lo, len, tokens, $00)
//                 - Resident integer vars A%-Z%, named vars with LOCAL scoping,
//                   string vars A$/NAME$, ?addr and !addr indirection
//                 - &hex and %binary literals, ~hex PRINT formatting
//                 - IF..THEN..ELSE, FOR..TO..STEP..NEXT, REPEAT..UNTIL,
//                   DEF PROC..ENDPROC (with args & recursion), GOSUB/RETURN,
//                   DATA/READ/RESTORE, SAVE/LOAD/CHAIN, LIST/OLD/RENUMBER/AUTO
//                 - BBC Graphics: MODE 0/1/2 (320x200 16-col Hi-Res) & MODE 7
//                   (40x25 Text), CLS, CLG, COLOUR, GCOL, MOVE, DRAW, PLOT,
//                   VDU, POINT(x,y), SOUND (3-voice 6581 SID)
//                 - Star (*) OS commands routed via MOS OSCLI ($FFF7)
//
//   $E000-$FFF9 : Acorn-Compatible Machine Operating System (MOS 1.20)
//                 - VDU Bytecode Driver (OSWRCH $FFEE) for VIC + Serial Console
//                 - 60 Hz VBLANK IRQ clock (TIME) & F9/ESC/Ctrl+C Escape handler
//                 - MOS 6581 SID 3-voice + Noise Sound Driver (OSWORD A=7)
//                 - HD44780 LCD Status Driver (VIA PORTB + PA5-PA7)
//                 - Cassette Filing System (CFS) hooked directly to Python
//                   VirtualTapeDrive (tape.py) over VIA PA0-PA3 + CA1 + T1!
//                 - Authentic MOS Jump Table ($FFD5-$FFF7) + Coldstart Vectors
// ============================================================================

// ============================================================================
// HARDWARE MEMORY MAP CONSTANTS
// ============================================================================
.const VIC_SCREEN = $4000       // $4000-$43E7: 40x25 Screen RAM
.const VIC_COLOR  = $4400       // $4400-$47E7: 40x25 Color RAM
.const VIC_CTRL   = $4900       // b0=EN b1=2X b2=IRQ b3=CUR b4=BLINK b5=MIR b6=HIRES
.const VIC_BORDER = $4901       // Border color (0..15)
.const VIC_BGCOL  = $4902       // Background color (0..15)
.const VIC_STATUS = $4903       // b7=VBLANK IRQ (read clears), b0=in VBLANK
.const VIC_FRAME  = $4904       // 60 Hz frame counter
.const VIC_CUR_X  = $4905       // Text cursor X (0..39)
.const VIC_CUR_Y  = $4906       // Text cursor Y (0..24)
.const VIC_CMD    = $4907       // $01=CLS/CLG, $07=Clear HiRes, $08=Recolor BG
.const VIC_FGCOL  = $4908       // Text foreground color (0..15)
.const VIC_PUTCH  = $4909       // Hardware console print
.const VIC_GFX_XL = $490A       // Hi-Res X low (0..255)
.const VIC_GFX_XH = $490B       // Hi-Res X high bit (0..1 -> 0..319)
.const VIC_GFX_Y  = $490C       // Hi-Res Y (0..199)
.const VIC_GFX_PX = $490D       // Hi-Res pixel color R/W (0..15)
.const VIC_GFX_CT = $490E       // Hi-Res auto-increment control
.const VIC_BBC_MD = $490F       // Acorn BBC CRTC Mode reg: $80 | mode (0..7)
.const VIC_PALETTE= $4910       // 48 B: 16 x RGB888 palette (VDU 19)
.const VIC_BBC_GCH= $4980       // Write ch -> transparent 8x8 glyph at (GX,GY) (VDU 5)
.const VIC_TWIN_L = $4981       // BBC text window left column   (VDU 28)
.const VIC_TWIN_B = $4982       // BBC text window bottom row    (VDU 28)
.const VIC_TWIN_R = $4983       // BBC text window right column  (VDU 28)
.const VIC_TWIN_T = $4984       // BBC text window top row       (VDU 28)
.const VIC_CHARRAM= $4C00       // 1024 B: Custom UDGs $80..$FF  (VDU 23)

.const SID_BASE   = $4800       // MOS 6581/8580 SID ($4800-$481F)
.const SID_VOL    = $4818

.const ACIA_DATA  = $5000       // W65C51N ACIA UART
.const ACIA_STAT  = $5001       // b3=RDRF, b4=TDRE
.const ACIA_CMD   = $5002
.const ACIA_CTRL  = $5003

.const VIA_ORB    = $6000       // W65C22S VIA
.const VIA_ORA    = $6001
.const VIA_DDRB   = $6002
.const VIA_DDRA   = $6003
.const VIA_T1CL   = $6004
.const VIA_T1CH   = $6005
.const VIA_ACR    = $600B
.const VIA_PCR    = $600C
.const VIA_IFR    = $600D
.const VIA_IER    = $600E
.const VIA_ORA_NH = $600F

// VIA PORTA pin assignments (zero overlap between LCD and Virtual Datasette)
.const LCD_E      = $80         // PA7: HD44780 Enable
.const LCD_RW     = $40         // PA6: HD44780 Read/Write
.const LCD_RS     = $20         // PA5: HD44780 Register Select
.const TAPE_MOTOR = $01         // PA0: Datasette Motor (1=run, 0=stop/rewind)
.const TAPE_WRITE = $02         // PA1: Datasette Write (rising edge records pulse)
.const TAPE_REC   = $04         // PA2: Datasette Mode (1=record, 0=playback)
.const TAPE_SENSE = $08         // PA3: Datasette Sense input (0=ready, 1=EOT/empty)

// Pulse Timer 1 countdown values matching tape.py (180 / 380 / 640 CPU cycles)
.const TAPE_T_S_LO = $9C        // SHORT (0 bit):  ~180 cycles
.const TAPE_T_S_HI = $00
.const TAPE_T_M_LO = $64        // MEDIUM (1 bit): ~380 cycles
.const TAPE_T_M_HI = $01
.const TAPE_T_L_LO = $68        // LONG (SYNC):    ~640 cycles
.const TAPE_T_L_HI = $02

// ============================================================================
// ZERO PAGE ALLOCATION ($00-$7F BASIC, $E0-$FF MOS)
// ============================================================================
// --- BBC BASIC Interpreter Zero Page ($00-$6F) ---
.const IP_L       = $00         // Current statement text pointer
.const IP_H       = $01
.const PTR_L      = $02         // General 16-bit pointer 1
.const PTR_H      = $03
.const PTR2_L     = $04         // General 16-bit pointer 2
.const PTR2_H     = $05
.const A_L        = $06         // 16-bit signed expression accumulator A
.const A_H        = $07
.const B_L        = $08         // 16-bit signed operand B
.const B_H        = $09
.const C_L        = $0A         // 16-bit math scratch C (and DIV remainder)
.const C_H        = $0B
.const SIGN_TMP   = $0C         // Sign scratch for MUL/DIV
.const TMP1       = $0D
.const TMP2       = $0E
.const TMP3       = $0F
.const TMP4       = $10

.const PAGE_L     = $12         // Start of BBC BASIC program ($0800)
.const PAGE_H     = $13
.const TOP_L      = $14         // End of BBC BASIC program (points to $0D,$FF)
.const TOP_H      = $15
.const HIMEM_L    = $16         // Top of program memory ($3800)
.const HIMEM_H    = $17
.const CURLIN_L   = $18         // Pointer to current executing line record
.const CURLIN_H   = $19
.const LINENO_L   = $1A         // Current executing line number (0 = direct)
.const LINENO_H   = $1B
.const DATA_L     = $1C         // Current READ/DATA pointer
.const DATA_H     = $1D
.const DATA_LN_L  = $1E         // Current DATA line record pointer
.const DATA_LN_H  = $1F

.const RUN_MODE   = $20         // 0 = immediate/REPL, 1 = running program
.const ERR_FLAG   = $21         // Nonzero = runtime/syntax error occurred
.const JUMPED     = $22         // Set by GOTO/GOSUB/PROC/NEXT/UNTIL when IP changed
.const FOR_SP     = $23         // FOR..NEXT stack depth (0..7)
.const REP_SP     = $24         // REPEAT..UNTIL stack depth (0..7)
.const GOSUB_SP   = $25         // GOSUB..RETURN stack depth (0..7)
.const PROC_SP    = $26         // PROC..ENDPROC stack depth (0..7)
.const VAR_CNT    = $27         // Active named integer variable count (0..31)
.const STR_CNT    = $28         // Active named string variable count (0..23)
.const TOK_LEN    = $29         // Length of last read token
.const PRINT_HEX  = $2A         // Nonzero = PRINT ~ hex mode active
.const PRINT_NL   = $2B         // Nonzero = emit newline at end of PRINT
.const ARG_CNT    = $2C         // Temp argument counter for PROC/PLOT/SOUND
.const EXPR_IS_S  = $2D         // 1 if last evaluated expression was a string (in STRBUF)
.const STR_LEN    = $2E         // Length of string in STRBUF
.const AUTO_ON    = $2F         // 1 if AUTO line-numbering mode is active

.const LVAL_TYPE  = $30         // Assignment target: 0=int, 1=byte ?, 2=word !, 3=str, 4=$addr, 5=arr str
.const LVAL_L     = $31         // Assignment target address lo
.const LVAL_H     = $32         // Assignment target address hi
.const HEAP_L     = $33         // Dynamic heap pointer (grows downward from HIMEM)
.const HEAP_H     = $34
.const ARR_HEAD_L = $35         // Linked list head of DIM arrays (0 = none)
.const ARR_HEAD_H = $36
.const FN_DEPTH   = $37         // Active DEF FN nesting depth
.const FN_RET     = $38         // Set to 1 by '=expr' inside DEF FN
.const ON_ERR_ON  = $39         // 1 if ON ERROR handler is active
.const ON_ERR_IPL = $3A         // ON ERROR handler IP
.const ON_ERR_IPH = $3B
.const ON_ERR_LNL = $3C         // ON ERROR handler CURLIN
.const ON_ERR_LNH = $3D
.const ERR_NUM    = $3E         // Last BBC error number (ERR)
.const ERR_LINE_L = $3F         // Last error line number (ERL)
.const ERR_LINE_H = $40
.const ERR_MSG_L  = $41         // Pointer to last error message string (REPORT)
.const ERR_MSG_H  = $42
.const TRACE_LIML = $43         // TRACE max line number (0 = OFF)
.const TRACE_LIMH = $44
.const LISTO_FLG  = $45         // LISTO bitmask (b0=space, b1=FOR, b2=REPEAT)
.const PR_COUNT   = $46         // COUNT: chars printed since last newline
.const ARR_PTR_L  = $47         // Scratch pointer for array descriptor / element
.const ARR_PTR_H  = $48
.const REN_ST_L   = $49         // RENUMBER start line
.const REN_ST_H   = $4A
.const REN_SP_L   = $4B         // RENUMBER step
.const REN_SP_H   = $4C
.const IND_FOR    = $4D         // LISTO current FOR indent depth
.const IND_REP    = $4E         // LISTO current REPEAT indent depth
.const REN_CHG    = $4F         // RENUMBER line-changed flag

// --- FP32 Floating-Point Engine Zero Page ($50-$78) ---
// Packed 4-byte float: [exp, (sgn&$80)|(m2&$7F), m1, m0]
//   exp = 0 -> 0.0; exp = $01..$FF -> (-1)^sgn * (0.1mmm...)_2 * 2^(exp-128)
.const FAC_EXP    = $50         // Primary float accumulator (6 bytes unpacked)
.const FAC_M2     = $51         // Mantissa MSB (bit 7 = 1 when normalized)
.const FAC_M1     = $52
.const FAC_M0     = $53
.const FAC_R      = $54         // Guard / rounding byte (32-bit internal precision)
.const FAC_SGN    = $55         // $00 = positive, $80 = negative

.const ARG_EXP    = $56         // Secondary float operand (6 bytes unpacked)
.const ARG_M2     = $57
.const ARG_M1     = $58
.const ARG_M0     = $59
.const ARG_R      = $5A
.const ARG_SGN    = $5B

.const FP_T0      = $5C         // FP scratch bytes
.const FP_T1      = $5D
.const FP_T2      = $5E
.const FP_T3      = $5F
.const FP_P0      = $60         // 32-bit product / quotient accumulator
.const FP_P1      = $61
.const FP_P2      = $62
.const FP_P3      = $63
.const FP_CNT     = $64
.const FP_SGN     = $65
.const FP_PTR_L   = $66         // Dedicated pointer for FP_LOAD / FP_STORE / FP_POLY
.const FP_PTR_H   = $67
.const FP_TMP     = $68         // 4-byte packed FP scratch 1 ($68-$6B)
.const FP_TMP2    = $6C         // 4-byte packed FP scratch 2 ($6C-$6F)
.const FP_TMP3    = $70         // 4-byte packed FP scratch 3 ($70-$73)
.const FP_TMP4    = $74         // 4-byte packed FP scratch 4 ($74-$77)
.const FP_SP      = $78         // FP expression stack depth (0..31 -> $3E00-$3E7F)

// --- Phase B: Inline 6502 Assembler Zero Page ($79-$7F) ---
.const ASM_MODE   = $79         // 1 = inside [ ... ] 6502 assembler block
.const ASM_OPT    = $7A         // OPT flags: b0=list output, b1=report pass-2 errors
.const ASM_OPC    = $7B         // Resolved 6502 opcode byte
.const ASM_AM     = $7C         // Addressing mode (0..12)
.const ASM_LEN    = $7D         // Instruction length (1..3)
.const ASM_VAL_L  = $7E         // Evaluated 16-bit operand lo
.const ASM_VAL_H  = $7F         // Evaluated 16-bit operand hi

// --- Phase D1: Extended BBC VDU, Viewport, Origin & Triangle ($80-$96) ---
.const G_PX_L     = $80         // Previous graphics cursor X lo (PLOT 85 triangle)
.const G_PX_H     = $81         // Previous graphics cursor X hi
.const G_PY       = $82         // Previous graphics cursor Y
.const G_ORGX_L   = $83         // Graphics ORIGIN X lo (VDU 29)
.const G_ORGX_H   = $84         // Graphics ORIGIN X hi
.const G_ORGY_L   = $85         // Graphics ORIGIN Y lo
.const G_ORGY_H   = $86         // Graphics ORIGIN Y hi
.const G_WX0_L    = $87         // Graphics viewport min X lo (VDU 24)
.const G_WX0_H    = $88         // Graphics viewport min X hi
.const G_WY0      = $89         // Graphics viewport min Y
.const G_WX1_L    = $8A         // Graphics viewport max X lo
.const G_WX1_H    = $8B         // Graphics viewport max X hi
.const G_WY1      = $8C         // Graphics viewport max Y
.const VDU5_ON    = $8D         // 1 = VDU 5 (text at graphics cursor), 0 = VDU 4
.const TRI_X0_L   = $8E         // Triangle vertex 0 (sorted by Y)
.const TRI_X0_H   = $8F
.const TRI_Y0     = $90
.const TRI_X1_L   = $91         // Triangle vertex 1
.const TRI_X1_H   = $92
.const TRI_Y1     = $93
.const TRI_X2_L   = $94         // Triangle vertex 2
.const TRI_X2_H   = $95
.const TRI_Y2     = $96

// --- Phase D2: Virtual Datasette Sequential File Channel ($97-$9A) ---
.const FILE_MODE  = $97         // 0=closed, 1=OPENIN (read), 2=OPENOUT (write)
.const FILE_PTR   = $98         // Current byte offset 0..255 (PTR#)
.const FILE_EXT   = $99         // Current file length 0..255 (EXT#)
.const FILE_TMP   = $9A         // File channel scratch

// --- Acorn MOS 1.20 Zero Page ($E0-$FF) ---
.const MOS_ESC    = $E0         // Bit 7 ($80) = Escape condition pending
.const MOS_UNGET  = $E1         // 1-byte type-ahead buffer (prevents paste char loss)
.const MOS_MODE   = $E2         // Current screen mode (0/1/2 = HiRes, 7 = Text)
.const VDU_CMD    = $E3         // Active multi-byte VDU command code
.const VDU_NEED   = $E4         // Remaining VDU parameter bytes expected
.const VDU_IDX    = $E5         // Current VDU parameter queue index
.const GX_L       = $E6         // Graphics cursor X lo (0..319)
.const GX_H       = $E7         // Graphics cursor X hi (0..1)
.const GY         = $E8         // Graphics cursor Y (0..199, BBC 0=bottom)
.const GCOL_ACT   = $E9         // GCOL action (0=plot, 4=invert)
.const GCOL_FG    = $EA         // Graphics foreground color (0..15)
.const GCOL_BG    = $EB         // Graphics background color (0..15)
.const TXT_FG     = $EC         // Text foreground color (0..15)
.const TXT_BG     = $ED         // Text background color (0..15)
.const MOS_P1_L   = $EE         // MOS general pointer 1
.const MOS_P1_H   = $EF
.const MOS_T0     = $F0         // MOS scratch
.const MOS_T1     = $F1
.const MOS_T2     = $F2
.const MOS_T3     = $F3
.const BBC_MAXX_L = $F4         // Active BBC mode max X (639, 319, or 159)
.const BBC_MAXX_H = $F5
.const BBC_MAXY   = $F6         // Active BBC mode max Y (255 in gfx modes)
.const K_PTR_L    = $F8         // Tape/CFS pointer (saved/restored in $02F8-$02FF)
.const K_PTR_H    = $F9
.const K_CNT_L    = $FA
.const K_CNT_H    = $FB
.const K_CRC_L    = $FC
.const K_CRC_H    = $FD
.const K_T0       = $FE
.const K_T1       = $FF

// ============================================================================
// RAM LAYOUT ($0200-$3FFF, 16 KB)
// ============================================================================
.const VDU_Q      = $0200       // 16 B: VDU command parameter queue
.const OS_TIME    = $0210       //  4 B: 32-bit 60 Hz VBLANK tick counter (TIME)
.const OS_RNG_L   = $0214       //  2 B: 16-bit LFSR random seed
.const OS_RNG_H   = $0215
.const OLD_BYTE   = $0216       //  1 B: Saved PAGE+1 byte for OLD recovery
.const AUTO_NUM_L = $0218       //  2 B: Next AUTO line number
.const AUTO_NUM_H = $0219
.const AUTO_STP_L = $021A       //  2 B: AUTO line step
.const AUTO_STP_H = $021B

// MOS Bresenham / Circle / Rect drawing scratch ($0220-$023F)
.const G_X0_L     = $0220
.const G_X0_H     = $0221
.const G_Y0       = $0222
.const G_X1_L     = $0223
.const G_X1_H     = $0224
.const G_Y1       = $0225
.const G_DX_L     = $0226
.const G_DX_H     = $0227
.const G_DY       = $0228
.const G_SX_L     = $0229
.const G_SX_H     = $022A
.const G_SY       = $022B
.const G_ERR_L    = $022C
.const G_ERR_H    = $022D
.const G_E2_L     = $022E
.const G_E2_H     = $022F
.const G_TMP0     = $0230
.const G_TMP1     = $0231
.const G_TMP2     = $0232
.const G_TMP3     = $0233

// MOS OSWORD Sound parameter block ($0240-$0247) & EVAL buffer ($0250-$02AF)
.const SND_BLK    = $0240       // +0..1 ch, +2..3 amp, +4..5 pitch, +6..7 dur
.const EVALBUF    = $0250       // 96 B: Tokenized staging buffer for EVAL(s$)

// MOS Cassette Filing System parameter block ($02C0-$02FF — compatible with kernal.asm!)
.const K_START_L  = $02C0
.const K_START_H  = $02C1
.const K_END_L    = $02C2
.const K_END_H    = $02C3
.const K_FTYPE    = $02C4       // $01 = BIN, $02 = BBC BASIC
.const K_FLAGS    = $02C5       // b0=override addr, b1=verify, b2=header-only (*CAT)
.const K_ERR      = $02C6       // 0=OK, 1=NO TAPE, 2=SYNC/EOT, 3=CRC, 4=VERIFY
.const K_LEN_L    = $02C7
.const K_LEN_H    = $02C8
.const K_HDR_TYPE = $02C9
.const K_HDR_ST_L = $02CA
.const K_HDR_ST_H = $02CB
.const K_HDR_LN_L = $02CC
.const K_HDR_LN_H = $02CD
.const K_BITBUF   = $02CE
.const K_HAS_BIT  = $02CF
.const K_NAME     = $02D0       // 16 B filename to save
.const K_HDR_NAME = $02E0       // 16 B filename read from tape
.const K_BLK_NUM  = $02F0       // Active tape block counter (1 block = 1 page)
.const K_BLK_OFF  = $02F1       // Byte offset within current block (0..255)
.const K_ZP_SAVE  = $02F8       // 8 B ZP $F8-$FF backup

// BASIC Buffers & Runtime Stacks ($0300-$07FF)
.const LINEBUF    = $0300       // 128 B: Keyboard input / tokenized immediate line buffer
.const TOKBUF     = $0380       //  64 B: Uppercased identifier buffer
.const STRBUF     = $03C0       //  64 B: Primary string evaluation buffer
.const STRBUF2    = $0400       //  64 B: Secondary string evaluation buffer
.const TOKLINE    = $03C0       // 128 B: Tokenizer staging buffer (aliases STRBUF+STRBUF2)
.const RES_INTS   = $0440       //  52 B: Resident integer variables A%..Z% (26 x 2 B)
.const ASM_PC_L   = RES_INTS+30 // P% low byte (resident integer P% for inline assembler!)
.const ASM_PC_H   = RES_INTS+31 // P% high byte
.const REP_STACK  = $0480       //  64 B: 8 REPEAT frames x 8 B (ip_l, ip_h, lin_l, lin_h)
.const GOSUB_STK  = $04C0       //  64 B: 8 GOSUB frames  x 8 B (ip_l, ip_h, lin_l, lin_h)
.const FOR_STACK  = $0500       // 128 B: 8 FOR frames x 16 B:
                                //   +0..1 var_ptr, +2..5 limit (FP32), +6..9 step (FP32),
                                //   +10..11 body_ip, +12..13 body_line, +14 var_kind (0=FP32,1=int16)
.const PROC_STACK = $0580       // 128 B: 8 PROC frames x 16 B:
                                //   +0..1 ret_ip, +2..3 ret_line,
                                //   +4 var_cnt, +5 for_sp, +6 rep_sp, +7 gosub_sp
.const VAR_TABLE  = $0600       // 512 B: 32 named numeric vars x 16 B (+0..11 name, +12..15 FP32)
.const PROG_START = $0800       // 12 KB: BBC BASIC program storage ($0800-$37FF)
.const PROG_END   = $3800       // HIMEM ($3800)
.const STR_TABLE  = $3800       // 1536 B: 24 string vars x 64 B (+0..11 name, +12..63 text)
.const FP_STK     = $3E00       // 128 B: 32-deep FP32 expression stack (32 x 4 B)
.const ARGBUF     = $3E80       //  32 B: Temp PROC/FN FP32 argument values (up to 4 x 4 B)
.const ENV_TABLE  = $3EA0       //  64 B: 4 BBC ENVELOPE slots x 16 B ($3EA0-$3EDF)
.const FILE_BUF   = $3EE0       // 256 B: Sequential tape file buffer ($3EE0-$3FDF)
.const FILE_NAME  = $3FE0       //  16 B: Active sequential tape filename ($3FE0-$3FEF)
.const TRI_SCR    = $3FF0       //  16 B: Triangle scanline & 24/8 lerp scratch ($3FF0-$3FFF)

.const MAX_FOR    = 8
.const MAX_REP    = 8
.const MAX_GOSUB  = 8
.const MAX_PROC   = 8
.const MAX_VARS   = 32
.const MAX_STRS   = 24
.const MAX_ARGS   = 4

// ============================================================================
// BBC BASIC II SINGLE-BYTE TOKENS ($80-$DF, 96 tokens)
// Ordered so authentic Acorn '.' abbreviations resolve unambiguously:
//   P.=PRINT, L.=LIST, R.=RUN, M.=MODE, MOV.=MOVE, G.=GOTO, GOS.=GOSUB,
//   GC.=GCOL, F.=FOR, N.=NEXT, REP.=REPEAT, U.=UNTIL, RET.=RETURN, D.=DRAW,
//   DE.=DEF, DA.=DATA, E.=END, ENDP.=ENDPROC, I.=INPUT, C./COL.=COLOUR,
//   CL.=CLEAR, CA.=CALL, CH.=CHAIN, PL.=PLOT, S./SO.=SOUND, SA.=SAVE,
//   LO.=LOAD, LOC.=LOCAL, REN.=RENUMBER, A.=AUTO, V.=VDU, ST.=STOP,
//   REA.=READ, RES.=RESTORE, DI.=DIM, ER.=ERROR, REPO.=REPORT, TR.=TRACE,
//   PRO.=PROC, FN.=FN, T.=THEN, EL.=ELSE, STE.=STEP, AN.=AND, TA.=TAB,
//   OF.=OFF, TI.=TIME, INK.=INKEY, PO.=POINT, PA.=PAGE, HI.=HIMEM,
//   VP.=VPOS, TRU.=TRUE, FA.=FALSE, CHR.=CHR$, STR.=STR$, LE.=LEFT$,
//   RI.=RIGHT$, MI.=MID$, INS.=INSTR, STRI.=STRING$, EV.=EVAL, US.=USR,
//   LOM.=LOMEM, COU.=COUNT
// ============================================================================
// --- Statement Tokens ($80-$AC: 45 entries in STMT_JUMP_TBL) ---
.const TOK_PRINT    = $80
.const TOK_LIST     = $81
.const TOK_RUN      = $82
.const TOK_MODE     = $83       // Also a function (PRINT MODE)
.const TOK_MOVE     = $84
.const TOK_GOTO     = $85
.const TOK_GOSUB    = $86
.const TOK_GCOL     = $87
.const TOK_FOR      = $88
.const TOK_NEXT     = $89
.const TOK_REPEAT   = $8A
.const TOK_UNTIL    = $8B
.const TOK_RETURN   = $8C
.const TOK_DRAW     = $8D
.const TOK_DEF      = $8E
.const TOK_DATA     = $8F
.const TOK_END      = $90
.const TOK_ENDPROC  = $91
.const TOK_INPUT    = $92
.const TOK_IF       = $93
.const TOK_COLOUR   = $94
.const TOK_CLEAR    = $95
.const TOK_CLS      = $96
.const TOK_CLG      = $97
.const TOK_CALL     = $98
.const TOK_CHAIN    = $99
.const TOK_PLOT     = $9A
.const TOK_SOUND    = $9B
.const TOK_SAVE     = $9C
.const TOK_LOAD     = $9D
.const TOK_LOCAL    = $9E
.const TOK_NEW      = $9F
.const TOK_OLD      = $A0
.const TOK_RENUMBER = $A1
.const TOK_AUTO     = $A2
.const TOK_VDU      = $A3
.const TOK_STOP     = $A4
.const TOK_REM      = $A5
.const TOK_READ     = $A6
.const TOK_RESTORE  = $A7
.const TOK_DIM      = $A8
.const TOK_ON       = $A9
.const TOK_ERROR    = $AA
.const TOK_REPORT   = $AB
.const TOK_LISTO    = $AC

// --- Prefix Tokens ($AD-$AE: PROC & FN) ---
.const TOK_PROC     = $AD
.const TOK_FN       = $AE

// --- Clause & Operator Tokens ($AF-$BB: 13 entries) ---
.const TOK_THEN     = $AF
.const TOK_ELSE     = $B0
.const TOK_TO       = $B1
.const TOK_STEP     = $B2
.const TOK_OR       = $B3
.const TOK_EOR      = $B4
.const TOK_AND      = $B5
.const TOK_NOT      = $B6
.const TOK_DIV      = $B7
.const TOK_MOD      = $B8
.const TOK_TAB      = $B9
.const TOK_SPC      = $BA
.const TOK_OFF      = $BB

// --- Built-In Function Tokens ($BC-$DD: 34 entries in FUNC_JUMP_TBL) ---
.const TOK_ABS      = $BC
.const TOK_SGN      = $BD
.const TOK_RND      = $BE
.const TOK_TIME     = $BF       // Also pseudo-variable (TIME = 0)
.const TOK_SIN      = $C0
.const TOK_COS      = $C1
.const TOK_GET      = $C2
.const TOK_INKEY    = $C3
.const TOK_POINT    = $C4
.const TOK_PAGE     = $C5
.const TOK_TOP      = $C6
.const TOK_HIMEM    = $C7
.const TOK_POS      = $C8
.const TOK_VPOS     = $C9
.const TOK_TRUE     = $CA
.const TOK_FALSE    = $CB
.const TOK_LEFTS    = $CC       // Before LEN & LET so LE. = LEFT$!
.const TOK_ASC      = $CD
.const TOK_VAL      = $CE
.const TOK_CHRS     = $CF
.const TOK_STRS     = $D0       // Before STRING$ so STR. = STR$!
.const TOK_FN_LEN   = $D1
.const TOK_RIGHTS   = $D2
.const TOK_MIDS     = $D3
.const TOK_ERR      = $D4
.const TOK_ERL      = $D5
.const TOK_INSTR    = $D6
.const TOK_STRINGS  = $D7
.const TOK_GETS     = $D8
.const TOK_INKEYS   = $D9
.const TOK_EVAL     = $DA
.const TOK_USR      = $DB
.const TOK_LOMEM    = $DC
.const TOK_COUNT_FN = $DD
// --- FP32 Scientific Math Function Tokens ($DE-$E9: 12 entries) ---
.const TOK_PI       = $DE
.const TOK_INT      = $DF
.const TOK_SQR      = $E0
.const TOK_TAN      = $E1
.const TOK_ATN      = $E2
.const TOK_ASN      = $E3
.const TOK_ACS      = $E4
.const TOK_LN       = $E5
.const TOK_LOG      = $E6
.const TOK_EXP      = $E7
.const TOK_RAD      = $E8
.const TOK_DEG      = $E9

// --- Late Statement Tokens ($EA-$EF: after LEFT$/LEN, THEN/TRUE, OR!) ---
.const TOK_LET      = $EA
.const TOK_TRACE    = $EB       // After THEN/TRUE so T.=THEN, TR.=TRUE, TRA.=TRACE!
.const TOK_ORIGIN   = $EC       // ORIGIN x, y (after OR so OR.=OR, ORI.=ORIGIN!)
.const TOK_ENVELOPE = $ED       // ENVELOPE n,t,pi1..ald (ENV.=ENVELOPE!)
.const TOK_BPUT     = $EE       // BPUT#ch, byte (B./BP.=BPUT#!)
.const TOK_CLOSE    = $EF       // CLOSE#ch (CLO.=CLOSE#!)

// --- Phase D2 Late Function Tokens ($F0-$F5) ---
.const TOK_OPENIN   = $F0       // OPENIN(name$) (OP./OPENI.=OPENIN!)
.const TOK_OPENOUT  = $F1       // OPENOUT(name$) (OPENO.=OPENOUT!)
.const TOK_BGET     = $F2       // BGET#ch (BG.=BGET#!)
.const TOK_EOF      = $F3       // EOF#ch (EOF.=EOF#!)
.const TOK_EXT      = $F4       // EXT#ch (EXT.=EXT#!)
.const TOK_PTR      = $F5       // PTR#ch (PT.=PTR#, also lvalue PTR#ch=pos!)

.const TOK_COUNT    = 118       // Total tokens $80..$F5 inclusive

// ============================================================================
// PART 1: BBC BASIC II INTERPRETER ($8000)
// ============================================================================
.pc=$8000 "BBC BASIC II"

BASIC_COLD:
        // Initialize PAGE, HIMEM, empty program at $0800
        lda #<PROG_START
        sta PAGE_L
        lda #>PROG_START
        sta PAGE_H
        lda #<PROG_END
        sta HIMEM_L
        lda #>PROG_END
        sta HIMEM_H
        lda #$ff
        sta OLD_BYTE
        lda #$00
        sta AUTO_ON
        sta LISTO_FLG
        sta TRACE_LIML
        sta TRACE_LIMH
        sta ERR_NUM
        sta ERR_LINE_L
        sta ERR_LINE_H
        sta FILE_MODE
        sta FILE_PTR
        sta FILE_EXT
        sta ENV_TABLE+13
        sta ENV_TABLE+29
        sta ENV_TABLE+45
        sta ENV_TABLE+61
        lda #<STR_ERR_NONE
        sta ERR_MSG_L
        lda #>STR_ERR_NONE
        sta ERR_MSG_H
        lda #$00

        // Clear resident integer variables A%-Z% on cold start only
        ldx #51
!clr_res:
        sta RES_INTS,x
        dex
        bpl !clr_res-

        jsr DO_NEW_INTERNAL
        jsr CLEAR_VARS

        // Print BBC BASIC II sign-on banner
        lda #<STR_BASIC_SIGNON
        ldx #>STR_BASIC_SIGNON
        jsr PRINT_STR

// ----------------------------------------------------------------------------
// BBC BASIC IMMEDIATE / REPL LOOP (">")
// ----------------------------------------------------------------------------
BASIC_REPL:
        lda #$00
        sta RUN_MODE
        sta ERR_FLAG
        sta FOR_SP
        sta REP_SP
        sta GOSUB_SP
        sta PROC_SP
        sta FN_DEPTH
        sta FN_RET
        sta ON_ERR_ON
        sta FP_SP
        sta ASM_MODE
        sta ASM_OPT
        sta LINENO_L
        sta LINENO_H

        // Acknowledge any pending Escape cleanly
        lda #126
        jsr OSBYTE

        // Handle AUTO line-numbering prompt or standard ">" prompt
        lda AUTO_ON
        beq !repl_std+
        lda AUTO_NUM_L
        sta A_L
        lda AUTO_NUM_H
        sta A_H
        jsr PRINT_LINE5
        lda #' '
        jsr OSWRCH
        jmp !repl_read+
!repl_std:
        lda #'>'
        jsr OSWRCH

!repl_read:
        jsr BASIC_READLINE
        bcs !repl_esc+          // Escape pressed -> cancel AUTO / print "Escape"

        // If AUTO mode is active and user entered non-empty text, tokenize & store line
        lda AUTO_ON
        beq !repl_norm+
        lda LINEBUF
        beq !repl_stop_auto+
        lda #<LINEBUF
        sta IP_L
        lda #>LINEBUF
        sta IP_H
        jsr SKIP_WS
        jsr TOKENIZE_LINE
        lda AUTO_NUM_L
        sta A_L
        lda AUTO_NUM_H
        sta A_H
        jsr EDIT_LINE_A
        // Advance AUTO_NUM += AUTO_STP
        lda AUTO_NUM_L
        clc
        adc AUTO_STP_L
        sta AUTO_NUM_L
        lda AUTO_NUM_H
        adc AUTO_STP_H
        sta AUTO_NUM_H
        jmp BASIC_REPL
!repl_stop_auto:
        lda #$00
        sta AUTO_ON
        jmp BASIC_REPL

!repl_esc:
        lda #$00
        sta AUTO_ON
        lda #<STR_ESCAPE
        ldx #>STR_ESCAPE
        jsr PRINT_STR
        jmp BASIC_REPL

!repl_norm:
        lda #<LINEBUF
        sta IP_L
        lda #>LINEBUF
        sta IP_H
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        bne !repl_nb+
        jmp BASIC_REPL          // Blank line
!repl_nb:

        // Star (*) OS command? Dispatch directly to MOS OSCLI ($FFF7)!
        cmp #'*'
        bne !repl_chknum+
        jsr INC_IP
        ldx IP_L
        ldy IP_H
        jsr OSCLI
        jmp BASIC_REPL

!repl_chknum:
        // Leading digit -> tokenize & store / replace / delete numbered program line
        cmp #'0'
        bcc !repl_exec+
        cmp #('9' + 1)
        bcs !repl_exec+
        jsr PARSE_UINT
        lda ERR_FLAG
        beq !repl_ed+
        jmp BASIC_REPL
!repl_ed:
        jsr SKIP_WS
        lda A_L
        pha
        lda A_H
        pha
        jsr TOKENIZE_LINE
        pla
        sta A_H
        pla
        sta A_L
        jsr EDIT_LINE_A
        jmp BASIC_REPL

!repl_exec:
        // Tokenize immediate line (supports P., L., R., M., etc.) & execute!
        jsr TOKENIZE_LINE
        jsr EXEC_LINE
        jmp BASIC_REPL

// ----------------------------------------------------------------------------
// BBC BASIC II SINGLE-BYTE TOKENIZER & DETOKENIZER ($80-$CD)
// ----------------------------------------------------------------------------
// Tokenize NUL-terminated ASCII at IP_L/IP_H into TOKLINE ($03C0), copy result
// back into LINEBUF ($0300), and leave IP_L/IP_H pointing at LINEBUF.
TOKENIZE_LINE:
        jsr TOKENIZE_RAW
        ldx #$00
!tl_cp:
        lda TOKLINE,x
        sta LINEBUF,x
        beq !tl_cpdone+
        inx
        jmp !tl_cp-
!tl_cpdone:
        lda #<LINEBUF
        sta IP_L
        lda #>LINEBUF
        sta IP_H
        rts

// Tokenize NUL-terminated ASCII at IP_L/IP_H into EVALBUF ($0250) without touching LINEBUF!
TOKENIZE_TO_EVAL:
        jsr TOKENIZE_RAW
        ldx #$00
!tte_cp:
        lda TOKLINE,x
        sta EVALBUF,x
        beq !tte_dn+
        inx
        cpx #95
        bcc !tte_cp-
        lda #$00
        sta EVALBUF,x
!tte_dn:
        lda #<EVALBUF
        sta IP_L
        lda #>EVALBUF
        sta IP_H
        rts

// Core tokenizer: ASCII at IP_L/IP_H -> NUL-terminated tokenized bytes in TOKLINE ($03C0).
// Preserves: A_L/H (clobbers only PTR, TMP1..TMP4, IP, A, X, Y).
//   TMP1 = output index into TOKLINE (0..124)
//   TMP2 = at_stmt_start flag (1 = start of statement, 0 = mid-statement)
//   TMP3 = candidate token index (0..TOK_COUNT; TOK_COUNT = "COLOR" alias)
//   TMP4 = scratch keyword char
TOKENIZE_RAW:
        lda #$00
        sta TMP1
        lda #$01
        sta TMP2                // Start of line = start of statement
!tl_lp:
        ldy #$00
        lda (IP_L),y
        bne !tl_more+
        jmp !tl_done+
!tl_more:
        // Whitespace: copy verbatim without altering at_stmt_start
        cmp #' '
        beq !tl_ws+
        cmp #$09
        beq !tl_ws+
        // Statement separator ':' -> copy & set at_stmt_start = 1
        cmp #':'
        beq !tl_colon+
        // Quoted string literal "..." -> copy verbatim
        cmp #'"'
        beq !tl_quote+
        // Star (*) OSCLI command at statement start -> copy rest of line verbatim!
        cmp #'*'
        beq !tl_star+
        // Apostrophe (') comment at statement start -> copy rest of line verbatim!
        cmp #$27
        bne !tl_nap+
        jmp !tl_apos+
!tl_nap:
        // Backslash (\) inline assembler comment -> copy rest of line verbatim!
        cmp #'\\'
        bne !tl_nbs+
        jmp !tl_bslash+
!tl_nbs:
        // Assembler label (.ident): if '.' followed by letter, copy verbatim!
        cmp #'.'
        bne !tl_nal+
        jmp !tl_asmlbl+
!tl_nal:
        // Hex literal &xxxx -> copy '&' + hex digits verbatim (protects &DEF etc.)
        cmp #'&'
        bne !tl_nhex+
        jmp !tl_hex+
!tl_nhex:
        // Binary literal %0101 -> copy '%' + binary digits verbatim
        cmp #'%'
        bne !tl_nbin+
        jmp !tl_bin+
!tl_nbin:
        // Numeric literal (0-9): copy entire int/decimal/scientific literal (e.g. 1.5E-3) verbatim!
        cmp #'0'
        bcc !tl_nnum+
        cmp #('9' + 1)
        bcs !tl_nnum+
        jmp !tl_num+
!tl_nnum:
        // ASCII letter A-Z / a-z -> attempt keyword / dot-abbreviation match!
        jsr IS_ALPHA_CH
        bcc !tl_nword+
        jmp !tl_word+
!tl_nword:
        // Any other punctuation / digit -> copy verbatim, mid-statement
        jsr TL_PUT_A
        lda #$00
        sta TMP2
        jsr INC_IP
        jmp !tl_lp-

!tl_ws:
        jsr TL_PUT_A
        jsr INC_IP
        jmp !tl_lp-

!tl_colon:
        jsr TL_PUT_A
        lda #$01
        sta TMP2
        jsr INC_IP
        jmp !tl_lp-

!tl_quote:
        lda #$00
        sta TMP2
        lda #'"'
        jsr TL_PUT_A
        jsr INC_IP
!tl_qlp:
        ldy #$00
        lda (IP_L),y
        beq !tl_dj1+
        jsr TL_PUT_A
        jsr INC_IP
        cmp #'"'
        bne !tl_qlp-
        jmp !tl_lp-
!tl_dj1:
        jmp !tl_done+

!tl_star:
        lda TMP2
        beq !tl_st1+
        jmp !tl_rest+           // At statement start -> *OSCLI command!
!tl_st1:
        lda #'*'
        jsr TL_PUT_A
        jsr INC_IP
        jmp !tl_lp-

!tl_apos:
        lda TMP2
        beq !tl_ap1+
        jmp !tl_rest+           // At statement start -> ' REM comment!
!tl_ap1:
        lda #$27
        jsr TL_PUT_A
        jsr INC_IP
        jmp !tl_lp-

!tl_bslash:
        jmp !tl_rest+           // '\' inline assembler comment -> copy rest verbatim!

!tl_asmlbl:
        ldy #$01
        lda (IP_L),y
        jsr IS_ALPHA_CH
        bcs !tl_al_cp+
        // Not a label (e.g. .5 decimal) -> emit '.' normally
        lda #'.'
        jsr TL_PUT_A
        lda #$00
        sta TMP2
        jsr INC_IP
        jmp !tl_lp-
!tl_al_cp:
        lda #$00
        sta TMP2
        lda #'.'
        jsr TL_PUT_A
        jsr INC_IP
!tl_allp:
        ldy #$00
        lda (IP_L),y
        jsr IS_IDENT_CH
        bcc !tl_alj+
        jsr TL_PUT_A
        jsr INC_IP
        cmp #'%'
        beq !tl_alj+
        cmp #'$'
        beq !tl_alj+
        jmp !tl_allp-
!tl_alj:
        jmp !tl_lp-

!tl_hex:
        lda #$00
        sta TMP2
        lda #'&'
        jsr TL_PUT_A
        jsr INC_IP
!tl_hlp:
        ldy #$00
        lda (IP_L),y
        jsr IS_HEX_CH
        bcc !tl_lj0+
        jsr TL_PUT_A
        jsr INC_IP
        jmp !tl_hlp-

!tl_bin:
        lda #$00
        sta TMP2
        lda #'%'
        jsr TL_PUT_A
        jsr INC_IP
!tl_blp:
        ldy #$00
        lda (IP_L),y
        cmp #'0'
        beq !tl_bput+
        cmp #'1'
        bne !tl_lj0+
!tl_bput:
        jsr TL_PUT_A
        jsr INC_IP
        jmp !tl_blp-
!tl_lj0:
        jmp !tl_lp-
!tl_num:
        // Copy numeric literal: digits, optional '.' + digits, optional 'E'/'e' [+/-] digits
        lda #$00
        sta TMP2
!tl_nl1:
        ldy #$00
        lda (IP_L),y
        cmp #'.'
        beq !tl_np+
        cmp #'0'
        bcc !tl_ne+
        cmp #('9' + 1)
        bcs !tl_ne+
!tl_np: jsr TL_PUT_A
        jsr INC_IP
        jmp !tl_nl1-
!tl_ne:
        // Check scientific notation 'E' / 'e' followed by optional +/- and digit
        cmp #'E'
        beq !tl_nexp+
        cmp #'e'
        bne !tl_lj1+
!tl_nexp:
        ldy #$01
        lda (IP_L),y
        cmp #'+'
        beq !tl_ne2+
        cmp #'-'
        beq !tl_ne2+
        cmp #'0'
        bcc !tl_lj1+
        cmp #('9' + 1)
        bcs !tl_lj1+
        jmp !tl_nec+
!tl_ne2:
        iny
        lda (IP_L),y
        cmp #'0'
        bcc !tl_lj1+
        cmp #('9' + 1)
        bcs !tl_lj1+
!tl_nec:
        // Copy 'E' + optional sign + exponent digits verbatim
        ldy #$00
        lda (IP_L),y
        jsr TL_PUT_A
        jsr INC_IP
        ldy #$00
        lda (IP_L),y
        cmp #'+'
        beq !tl_nes+
        cmp #'-'
        bne !tl_ned+
!tl_nes:
        jsr TL_PUT_A
        jsr INC_IP
!tl_ned:
        ldy #$00
        lda (IP_L),y
        cmp #'0'
        bcc !tl_lj1+
        cmp #('9' + 1)
        bcs !tl_lj1+
        jsr TL_PUT_A
        jsr INC_IP
        jmp !tl_ned-
!tl_lj1:
        jmp !tl_lp-

!tl_rest:
        // Copy remainder of line verbatim (for REM, ', and *OSCLI)
        ldy #$00
        lda (IP_L),y
        bne !tl_r1+
        jmp !tl_done+
!tl_r1: jsr TL_PUT_A
        jsr INC_IP
        jmp !tl_rest-

!tl_word:
        // Scan TOKEN_TEXT_TBL[0..TOK_COUNT-1] + alias KW_COLOR (index TOK_COUNT)
        lda #$00
        sta TMP3
!tl_try:
        lda TMP3
        cmp #TOK_COUNT
        beq !tl_alias+
        asl
        tax
        lda TOKEN_TEXT_TBL,x
        sta PTR_L
        lda TOKEN_TEXT_TBL+1,x
        sta PTR_H
        jmp !tl_cmp0+
!tl_alias:
        lda #<KW_COLOR
        sta PTR_L
        lda #>KW_COLOR
        sta PTR_H

!tl_cmp0:
        ldy #$00
!tl_cmp:
        lda (PTR_L),y
        beq !tl_kwend+          // Reached NUL of keyword string -> check boundary!
        sta TMP4
        lda (IP_L),y
        cmp #'.'
        beq !tl_dot+            // Potential BBC '.' abbreviation!
        jsr TO_UPPER
        cmp TMP4
        bne !tl_nextkw+
        iny
        jmp !tl_cmp-

!tl_dot:
        // Dot abbreviation requires >= 1 matched prefix chars and real table entry
        cpy #$00
        beq !tl_nextkw+
        lda TMP3
        cmp #TOK_COUNT
        beq !tl_nextkw+
        iny                     // Consume the '.' as well!
        jmp !tl_emit+

!tl_kwend:
        // Full keyword matched (Y chars)!
        lda (IP_L),y
        cmp #'.'
        bne !tl_chkproc+
        iny                     // Optional trailing '.' after full keyword (e.g. PRINT.)
        jmp !tl_emit+
!tl_chkproc:
        // TOK_PROC and TOK_FN match as prefixes even when attached to name (PROCSTAR, FNadd)!
        lda TMP3
        cmp #(TOK_PROC - $80)
        beq !tl_emit+
        cmp #(TOK_FN - $80)
        beq !tl_emit+
        // String functions ending in '$' and file ops ending in '#' match directly!
        dey
        lda (PTR_L),y
        iny
        cmp #'$'
        beq !tl_emit+
        cmp #'#'
        beq !tl_emit+
        // Otherwise require non-identifier boundary (protects ORDER, PRINTX, TO$, etc.)
        lda (IP_L),y
        jsr IS_IDENT_CH
        bcc !tl_emit+

!tl_nextkw:
        inc TMP3
        lda TMP3
        cmp #(TOK_COUNT + 1)
        bcc !tl_try-

        // No keyword matched -> copy entire identifier verbatim (protects TOR, AEND, etc.)
        lda #$00
        sta TMP2
!tl_idlp:
        ldy #$00
        lda (IP_L),y
        jsr IS_IDENT_CH
        bcc !tl_lj2+
        jsr TL_PUT_A
        jsr INC_IP
        cmp #'%'
        beq !tl_lj2+
        cmp #'$'
        beq !tl_lj2+
        jmp !tl_idlp-
!tl_lj2:
        jmp !tl_lp-

!tl_emit:
        // Advance IP by Y consumed source bytes
        tya
        clc
        adc IP_L
        sta IP_L
        bcc !tl_e1+
        inc IP_H
!tl_e1:
        // Convert TMP3 -> token byte ($80..$CD; alias TOK_COUNT -> TOK_COLOUR)
        lda TMP3
        cmp #TOK_COUNT
        bne !tl_e2+
        lda #(TOK_COLOUR - $80)
!tl_e2:
        clc
        adc #$80
        jsr TL_PUT_A            // Preserves A!

        // Post-token handling:
        cmp #TOK_REM
        bne !tl_nrem+
        jmp !tl_rest-           // REM -> copy rest of line verbatim!
!tl_nrem:
        cmp #TOK_THEN
        beq !tl_stmt1+
        cmp #TOK_ELSE
        beq !tl_stmt1+
        cmp #TOK_PROC
        beq !tl_procname+
        cmp #TOK_FN
        beq !tl_procname+
        lda #$00
        sta TMP2
        jmp !tl_lp-

!tl_stmt1:
        lda #$01
        sta TMP2                // Statement can start right after THEN / ELSE
        jmp !tl_lp-

!tl_procname:
        // Copy attached procedure/function name verbatim so PRO.DRAW / FNEND work!
        lda #$00
        sta TMP2
!tl_pnl:
        ldy #$00
        lda (IP_L),y
        jsr IS_IDENT_CH
        bcc !tl_lj2-
        jsr TL_PUT_A
        jsr INC_IP
        cmp #'$'
        beq !tl_lj2-            // Allow string DEF FNname$!
        jmp !tl_pnl-

!tl_done:
        // Terminate TOKLINE and return (wrapper copies into LINEBUF or EVALBUF)
        ldx TMP1
        lda #$00
        sta TOKLINE,x
        rts

// Append byte A to TOKLINE[TMP1] if room (< 124). Preserves A and Y.
TL_PUT_A:
        ldx TMP1
        cpx #124
        bcs !tlp_r+
        sta TOKLINE,x
        inc TMP1
!tlp_r: rts

// C=1 iff A is ASCII letter A-Z or a-z (preserves A)
IS_ALPHA_CH:
        cmp #'A'
        bcc !iac_n+
        cmp #('Z' + 1)
        bcc !iac_y+
        cmp #'a'
        bcc !iac_n+
        cmp #('z' + 1)
        bcc !iac_y+
!iac_n: clc
        rts
!iac_y: sec
        rts

// C=1 iff A is hex digit 0-9, A-F, a-f (preserves A)
IS_HEX_CH:
        cmp #'0'
        bcc !ihc_n+
        cmp #('9' + 1)
        bcc !ihc_y+
        cmp #'A'
        bcc !ihc_n+
        cmp #('F' + 1)
        bcc !ihc_y+
        cmp #'a'
        bcc !ihc_n+
        cmp #('f' + 1)
        bcc !ihc_y+
!ihc_n: clc
        rts
!ihc_y: sec
        rts

// Detokenize & print NUL-terminated tokenized string at A_L/A_H via OSASCI.
// Preserves PTR2, B, C, IP (uses A_L/H as cursor and PTR_L/H inside PRINT_STR).
PRINT_DETOK_STR:
        ldy #$00
        lda (A_L),y
        beq !pds_done+
        bmi !pds_tok+
        jsr OSASCI
        jmp !pds_nxt+
!pds_tok:
        sec
        sbc #$80
        cmp #TOK_COUNT
        bcs !pds_nxt+
        asl
        tax
        lda TOKEN_TEXT_TBL,x
        pha
        lda TOKEN_TEXT_TBL+1,x
        tax
        pla
        jsr PRINT_STR
!pds_nxt:
        inc A_L
        bne PRINT_DETOK_STR
        inc A_H
        jmp PRINT_DETOK_STR
!pds_done:
        rts

// ----------------------------------------------------------------------------
// PROGRAM LINE STORAGE ENGINE ($0D, hi, lo, len, ASCII..., $00 ... $0D, $FF)
// ----------------------------------------------------------------------------
DO_NEW_INTERNAL:
        ldy #$00
        lda #$0d
        sta (PAGE_L),y
        iny
        lda #$ff
        sta (PAGE_L),y
        lda PAGE_L
        sta TOP_L
        lda PAGE_H
        sta TOP_H
        rts

// Recompute TOP by scanning from PAGE until $0D,$FF
RECOMPUTE_TOP:
        lda PAGE_L
        sta PTR_L
        lda PAGE_H
        sta PTR_H
!rt_lp:
        ldy #$01
        lda (PTR_L),y
        cmp #$ff
        beq !rt_done+
        ldy #$03
        lda (PTR_L),y
        beq !rt_done+           // Safety guard against corrupted zero len
        clc
        adc PTR_L
        sta PTR_L
        bcc !rt_lp-
        inc PTR_H
        jmp !rt_lp-
!rt_done:
        lda PTR_L
        sta TOP_L
        lda PTR_H
        sta TOP_H
        rts

// Find line number in A_L/A_H.
// Returns PTR_L/H pointing to matching line (C=1) or first line > A (C=0).
FIND_LINE:
        lda PAGE_L
        sta PTR_L
        lda PAGE_H
        sta PTR_H
!fl_lp:
        ldy #$01
        lda (PTR_L),y
        cmp #$ff
        beq !fl_not+            // End of program
        // Compare stored line (hi=[+1], lo=[+2]) with target (A_H, A_L)
        cmp A_H
        bcc !fl_next+           // stored_hi < target_hi -> keep going
        bne !fl_not+            // stored_hi > target_hi -> insert here
        iny
        lda (PTR_L),y
        cmp A_L
        bcc !fl_next+           // stored_lo < target_lo
        beq !fl_found+          // exact match!
        jmp !fl_not+            // stored_lo > target_lo -> insert here
!fl_next:
        ldy #$03
        lda (PTR_L),y
        clc
        adc PTR_L
        sta PTR_L
        bcc !fl_lp-
        inc PTR_H
        jmp !fl_lp-
!fl_found:
        sec
        rts
!fl_not:
        clc
        rts

// Insert, replace, or delete line number A_L/A_H with text starting at IP_L/H
EDIT_LINE_A:
        // Reject line 0 or > 32767
        lda A_H
        bmi !el_bad+
        ora A_L
        bne !el_ok+
!el_bad:
        lda #<STR_ERR_LINE
        ldx #>STR_ERR_LINE
        jmp RAISE_ERR
!el_ok:
        // Save target line number in LINENO_L/H temporarily
        lda A_L
        sta LINENO_L
        lda A_H
        sta LINENO_H

        // Find position in program
        jsr FIND_LINE
        bcc !el_nodel+

        // Existing line found at PTR: delete it by shifting tail down by rec_len
        ldy #$03
        lda (PTR_L),y
        sta TMP1                // old_len
        // PTR2 = PTR + old_len (source), PTR = dest
        lda PTR_L
        clc
        adc TMP1
        sta PTR2_L
        lda PTR_H
        adc #$00
        sta PTR2_H

        // Copy through TOP + 1 (includes $0D,$FF sentinel)
        ldy #$00
!el_dl:
        lda (PTR2_L),y
        sta (PTR_L),y
        lda PTR2_L
        cmp TOP_L
        bne !el_di+
        lda PTR2_H
        cmp TOP_H
        beq !el_d2+
!el_di:
        inc PTR_L
        bne !el_d1+
        inc PTR_H
!el_d1:
        inc PTR2_L
        bne !el_dl-
        inc PTR2_H
        jmp !el_dl-
!el_d2:
        // Copy final $FF byte at TOP+1
        iny
        lda (PTR2_L),y
        sta (PTR_L),y
        // Update TOP -= old_len
        lda TOP_L
        sec
        sbc TMP1
        sta TOP_L
        lda TOP_H
        sbc #$00
        sta TOP_H

        // Refind insert point (PTR was clobbered by copy)
        lda LINENO_L
        sta A_L
        lda LINENO_H
        sta A_H
        jsr FIND_LINE

!el_nodel:
        // Check if text at IP is empty (delete-only)
        ldy #$00
        lda (IP_L),y
        bne !el_ins+
        rts
!el_ins:

        // Measure text length -> TMP2, new record length = text_len + 5 -> TMP1
        ldy #$00
!el_len:
        lda (IP_L),y
        beq !el_lgot+
        iny
        cpy #120
        bcc !el_len-
!el_lgot:
        sty TMP2                // text_len
        tya
        clc
        adc #$05                // $0D + hi + lo + len + text + $00
        sta TMP1                // new_len

        // Check against dynamic HEAP (<= HIMEM): TOP + new_len + 2 < HEAP
        lda TOP_L
        clc
        adc TMP1
        sta C_L
        lda TOP_H
        adc #$00
        sta C_H
        cmp HEAP_H
        bcc !el_room+
        lda #<STR_ERR_NOROOM
        ldx #>STR_ERR_NOROOM
        jmp RAISE_ERR

!el_room:
        // Shift tail [PTR .. TOP+1] UP by new_len (copy backward from TOP+1 down to PTR)
        // PTR2 = TOP + 1 (source), C = TOP + 1 + new_len (dest)
        lda TOP_L
        clc
        adc #$01
        sta PTR2_L
        lda TOP_H
        adc #$00
        sta PTR2_H

        lda PTR2_L
        clc
        adc TMP1
        sta C_L
        lda PTR2_H
        adc #$00
        sta C_H

        ldy #$00
!el_up:
        lda (PTR2_L),y
        sta (C_L),y
        lda PTR2_L
        cmp PTR_L
        bne !el_udec+
        lda PTR2_H
        cmp PTR_H
        beq !el_write+
!el_udec:
        lda PTR2_L
        bne !el_u1+
        dec PTR2_H
!el_u1: dec PTR2_L
        lda C_L
        bne !el_u2+
        dec C_H
!el_u2: dec C_L
        jmp !el_up-

!el_write:
        // Write new record at PTR: $0D, hi, lo, new_len, text..., $00
        ldy #$00
        lda #$0d
        sta (PTR_L),y
        iny
        lda LINENO_H
        sta (PTR_L),y
        iny
        lda LINENO_L
        sta (PTR_L),y
        iny
        lda TMP1
        sta (PTR_L),y

        // Copy text bytes (TMP2 bytes) to PTR + 4
        ldx #$00
!el_cp:
        cpx TMP2
        beq !el_nul+
        txa
        tay
        lda (IP_L),y
        pha
        txa
        clc
        adc #$04
        tay
        pla
        sta (PTR_L),y
        inx
        jmp !el_cp-
!el_nul:
        txa
        clc
        adc #$04
        tay
        lda #$00
        sta (PTR_L),y

        // Advance TOP += new_len
        lda TOP_L
        clc
        adc TMP1
        sta TOP_L
        lda TOP_H
        adc #$00
        sta TOP_H
!el_done:
        rts

// ----------------------------------------------------------------------------
// BASIC STATEMENT EXECUTOR & PROGRAM RUNNER
// ----------------------------------------------------------------------------
// Execute all colon-separated statements on the line starting at IP_L/IP_H.
!exl_r1:
        rts
EXEC_LINE:
!exl_lp:
        lda ERR_FLAG
        bne !exl_r1-
        jsr CHK_ESCAPE
        bcs !exl_r1-

        // If inside [ ... ] 6502 inline assembler block, dispatch to assembler!
        lda ASM_MODE
        beq !exl_bas+
        jsr ASM_EXEC_LINE
        lda ASM_MODE
        bne !exl_r1-            // Still in assembler mode -> end of line
        jmp !exl_after+         // Exited ']' -> continue any BASIC after ']'!
!exl_bas:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !exl_r1-            // End of line ($00)
        cmp #'['                // Enter inline 6502 assembler!
        beq !exl_enter_asm+
        cmp #':'
        beq !exl_col+
        cmp #TOK_ELSE
        beq !exl_r1-            // Stop before ELSE (handled by STMT_IF)
        cmp #$27                // Single quote ' = REM comment
        beq !exl_r1-
        cmp #'*'                // Inline *OSCLI star command!
        beq !exl_star+
        cmp #TOK_PROC           // Procedure call (PROCname)
        beq !exl_proc+
        cmp #'='                // =expr (DEF FN return!)
        beq !exl_fnret+
        cmp #TOK_LET            // Late statements ($EA..$EF): LET, TRACE, ORIGIN, ENVELOPE, BPUT#, CLOSE#
        bcc !exl_std+
        cmp #(TOK_CLOSE + 1)
        bcc !exl_late+
!exl_std:
        // O(1) Statement Token Dispatch ($80..$AC)!
        cmp #TOK_PRINT
        bcc !exl_asj+           // ASCII identifier, '?', '!', '$' -> implicit assignment
        cmp #(TOK_LISTO + 1)
        bcc !exl_stgo+
!exl_asj:
        jmp !exl_assign+        // TOK_TIME / TOK_PTR or invalid token -> DO_ASSIGN
!exl_stgo:
        sec
        sbc #TOK_PRINT
        asl
        tax
        lda STMT_JUMP_TBL,x
        sta PTR_L
        lda STMT_JUMP_TBL+1,x
        sta PTR_H
        jsr INC_IP              // Consume statement token byte
        lda #$00
        sta JUMPED
        jsr CALL_PTR
        jmp !exl_after+

!exl_late:
        sec
        sbc #TOK_LET
        asl
        tax
        lda LATE_STMT_TBL,x
        sta PTR_L
        lda LATE_STMT_TBL+1,x
        sta PTR_H
        jsr INC_IP
        lda #$00
        sta JUMPED
        jsr CALL_PTR
        jmp !exl_after+

!exl_fnret:
        jsr INC_IP              // Consume '='
        jsr STMT_FNRET
        jmp !exl_after+

!exl_col:
        jsr INC_IP
        jmp !exl_lp-

!exl_enter_asm:
        jsr INC_IP              // Consume '['
        lda #$01
        sta ASM_MODE
        jsr ASM_EXEC_LINE
        lda ASM_MODE
        bne !exl_ret+           // Multi-line [ ... ] stays in ASM_MODE
        jmp !exl_after+

!exl_star:
        jsr INC_IP
        ldx IP_L
        ldy IP_H
        jsr OSCLI
        // Star command consumes rest of line
        rts

!exl_proc:
        jsr INC_IP              // Consume TOK_PROC
        jsr READ_WORD           // Read procedure name (without PROC prefix)
        lda TOK_LEN
        bne !exl_pgo+
        lda #<STR_ERR_NOPROC
        ldx #>STR_ERR_NOPROC
        jmp RAISE_ERR
!exl_pgo:
        lda #$00
        sta JUMPED
        jsr DO_CALL_PROC
        jmp !exl_after+

!exl_let:
        jsr INC_IP              // Consume TOK_LET
!exl_assign:
        lda #$00
        sta JUMPED
        jsr DO_ASSIGN

!exl_after:
        lda ERR_FLAG
        bne !exl_ret+
        lda JUMPED
        bne !exl_ret+           // Flow control changed CURLIN/IP -> return to runner
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #':'
        beq !exl_col-
        // Stop at TOK_ELSE (handled by IF) or end of line
        rts
!exl_ret:
        rts

CALL_PTR:
        jmp (PTR_L)

// Main Program Runner: starts at CURLIN_L/H, IP_L/H and runs until END/error/Escape/FN_RET
!rl_stop0:
        rts
RUN_LOOP:
!rl_lp:
        lda ERR_FLAG
        beq !rl_ok0+
        jmp !rl_chkerr+
!rl_ok0:
        lda FN_RET
        bne !rl_stop0-
        lda RUN_MODE
        beq !rl_stop0-
        jsr CHK_ESCAPE
        bcs !rl_stop0-

        // Check end of program ($0D,$FF)
        ldy #$01
        lda (CURLIN_L),y
        cmp #$ff
        bne !rl_hasln+
        jmp !rl_end+
!rl_hasln:
        sta LINENO_H
        iny
        lda (CURLIN_L),y
        sta LINENO_L

        // TRACE ON / TRACE limit: print [lineno] if LINENO <= TRACE_LIM
        lda TRACE_LIML
        ora TRACE_LIMH
        beq !rl_notr+
        lda TRACE_LIML
        sec
        sbc LINENO_L
        lda TRACE_LIMH
        sbc LINENO_H
        bcc !rl_notr+
        lda #'['
        jsr OSWRCH
        lda LINENO_L
        sta A_L
        lda LINENO_H
        sta A_H
        jsr PRINT_DEC16
        lda #']'
        jsr OSWRCH
!rl_notr:

        lda #$00
        sta JUMPED
        jsr EXEC_LINE
        lda ERR_FLAG
        bne !rl_chkerr+
        lda FN_RET
        bne !rl_stop+
        lda RUN_MODE
        beq !rl_stop+
        lda JUMPED
        bne !rl_lp-             // Statement already updated CURLIN & IP!

        // Advance CURLIN to next line record (+rec_len)
        ldy #$03
        lda (CURLIN_L),y
        clc
        adc CURLIN_L
        sta CURLIN_L
        bcc !rl_n1+
        inc CURLIN_H
!rl_n1:
        // Set IP = CURLIN + 4
        lda CURLIN_L
        clc
        adc #$04
        sta IP_L
        lda CURLIN_H
        adc #$00
        sta IP_H
        jmp !rl_lp-

!rl_chkerr:
        // ERR_FLAG == $80 means trapped by ON ERROR!
        cmp #$80
        bne !rl_stop+
        // If inside a nested DEF FN, let DO_CALL_FN unwind first until top-level RUN_LOOP!
        lda FN_DEPTH
        bne !rl_stop+
        lda #$00
        sta ERR_FLAG
        sta FOR_SP
        sta REP_SP
        sta GOSUB_SP
        sta PROC_SP
        sta FN_RET
        sta FP_SP
        sta ASM_MODE
        lda ON_ERR_IPL
        sta IP_L
        lda ON_ERR_IPH
        sta IP_H
        lda ON_ERR_LNL
        sta CURLIN_L
        lda ON_ERR_LNH
        sta CURLIN_H
        lda #$01
        sta RUN_MODE
        sta JUMPED
        jmp !rl_lp-

!rl_end:
        lda #$00
        sta RUN_MODE
!rl_stop:
        rts

// Check MOS Escape flag ($E0 bit 7) or ESC/Ctrl+C keystroke; print "Escape" on break
CHK_ESCAPE:
        lda MOS_ESC
        bmi !ce_brk+
        lda MOS_UNGET
        bne !ce_no+
        lda ACIA_STAT
        and #$08
        beq !ce_no+
        lda ACIA_DATA
        cmp #$1b                // ESC
        beq !ce_brk+
        cmp #$03                // Ctrl+C
        beq !ce_brk+
        sta MOS_UNGET           // Save type-ahead / pasted char!
!ce_no:
        clc
        rts
!ce_brk:
        lda #$00
        sta MOS_ESC
        sta MOS_UNGET
        // Record Escape (BBC Error 17) for ERR/ERL/REPORT & ON ERROR!
        lda #17
        sta ERR_NUM
        lda #<STR_ESCAPE_MSG
        sta ERR_MSG_L
        lda #>STR_ESCAPE_MSG
        sta ERR_MSG_H
        lda LINENO_L
        sta ERR_LINE_L
        lda LINENO_H
        sta ERR_LINE_H
        lda ON_ERR_ON
        beq !ce_fatal+
        lda RUN_MODE
        beq !ce_fatal+
        lda #$80
        sta ERR_FLAG            // Trap Escape with ON ERROR!
        sec
        rts
!ce_fatal:
        lda #$00
        sta RUN_MODE
        lda #$01
        sta ERR_FLAG
        lda #<STR_ESCAPE
        ldx #>STR_ESCAPE
        jsr PRINT_STR
        lda LINENO_L
        ora LINENO_H
        beq !ce_ret+
        jsr PRINT_AT_LINE
!ce_ret:
        sec
        rts

// Default error entry point (BBC error 16 = Mistake / generic)
RAISE_ERR:
        ldy #16
// Record BBC error code Y, msg ptr A(lo)/X(hi), ERL=LINENO.
// If ON ERROR is active while running, set ERR_FLAG=$80 silently so RUN_LOOP traps it!
RAISE_ERR_CODE:
        sty ERR_NUM
        sta ERR_MSG_L
        stx ERR_MSG_H
        lda LINENO_L
        sta ERR_LINE_L
        lda LINENO_H
        sta ERR_LINE_H
        lda ON_ERR_ON
        beq !re_print+
        lda RUN_MODE
        beq !re_print+
        lda #$80
        sta ERR_FLAG
        rts
!re_print:
        lda ERR_MSG_L
        ldx ERR_MSG_H
        jsr PRINT_STR
        lda RUN_MODE
        beq !re_nl+
        lda LINENO_L
        ora LINENO_H
        beq !re_nl+
        jsr PRINT_AT_LINE
        jmp !re_set+
!re_nl:
        jsr OSNEWL
!re_set:
        lda #$01
        sta ERR_FLAG
        lda #$00
        sta RUN_MODE
        rts

PRINT_AT_LINE:
        lda #<STR_AT_LINE
        ldx #>STR_AT_LINE
        jsr PRINT_STR
        lda LINENO_L
        sta A_L
        lda LINENO_H
        sta A_H
        jsr PRINT_DEC16
        jmp OSNEWL

// ----------------------------------------------------------------------------
// CLEAR VARIABLES & VARIABLE STORAGE (Resident A%-Z%, Named Ints, Strings)
// ----------------------------------------------------------------------------
CLEAR_VARS:
        lda #$00
        sta VAR_CNT
        sta STR_CNT
        sta FOR_SP
        sta REP_SP
        sta GOSUB_SP
        sta PROC_SP
        sta FN_DEPTH
        sta FN_RET
        sta ON_ERR_ON
        sta FP_SP
        sta ASM_MODE
        sta ASM_OPT
        sta ARR_HEAD_L
        sta ARR_HEAD_H
        // Reset dynamic DIM heap to HIMEM ($3800)
        lda HIMEM_L
        sta HEAP_L
        lda HIMEM_H
        sta HEAP_H
        // Reset DATA pointer to start of program
        jmp DO_RESTORE_START

// ----------------------------------------------------------------------------
// DYNAMIC HEAP & DIM ARRAY ENGINE (1D/2D Int & String Arrays + DIM P% size)
// Heap grows downward from HIMEM ($3800) toward TOP.
// Array descriptor header (19 bytes) followed immediately by element data:
//   +0..1: next_ptr (0=end), +2..13: name (11 chars+NUL),
//   +14: flags (b7=string array, b0=2D), +15..16: dim1_cnt, +17..18: dim2_cnt
// ----------------------------------------------------------------------------
// Allocate A_L/A_H bytes downward from HEAP -> returns zeroed PTR_L/H.
HEAP_ALLOC:
        // new_heap = HEAP - A
        lda HEAP_L
        sec
        sbc A_L
        sta PTR_L
        lda HEAP_H
        sbc A_H
        sta PTR_H
        bcc !ha_oom+            // Underflow below $0000
        // Require new_heap >= TOP + 32
        lda TOP_L
        clc
        adc #32
        sta C_L
        lda TOP_H
        adc #$00
        sta C_H
        lda PTR_L
        sec
        sbc C_L
        lda PTR_H
        sbc C_H
        bcc !ha_oom+

        // Commit new HEAP
        lda PTR_L
        sta HEAP_L
        lda PTR_H
        sta HEAP_H

        // Zero-fill A_L/A_H bytes at PTR_L/H (preserving PTR_L/H)
        lda PTR_L
        sta PTR2_L
        lda PTR_H
        sta PTR2_H
        lda A_L
        sta C_L
        lda A_H
        sta C_H
        ldy #$00
!ha_zl:
        lda C_L
        ora C_H
        beq !ha_done+
        lda #$00
        sta (PTR2_L),y
        inc PTR2_L
        bne !ha_z1+
        inc PTR2_H
!ha_z1:
        lda C_L
        bne !ha_z2+
        dec C_H
!ha_z2:
        dec C_L
        jmp !ha_zl-
!ha_done:
        rts
!ha_oom:
        ldy #0                  // BBC Error 0: No room
        lda #<STR_ERR_NOROOM
        ldx #>STR_ERR_NOROOM
        jmp RAISE_ERR_CODE

// Find array named in TOKBUF in ARR_HEAD linked list -> ARR_PTR_L/H (C=1) or C=0
ARRAY_FIND:
        lda ARR_HEAD_L
        sta ARR_PTR_L
        lda ARR_HEAD_H
        sta ARR_PTR_H
!af_lp:
        lda ARR_PTR_L
        ora ARR_PTR_H
        beq !af_no+
        // Point PTR at ARR_PTR + 2 (name field) and compare with TOKBUF
        lda ARR_PTR_L
        clc
        adc #$02
        sta PTR_L
        lda ARR_PTR_H
        adc #$00
        sta PTR_H
        jsr CMP_TOK
        beq !af_yes+
        // Follow next_ptr at +0..1
        ldy #$00
        lda (ARR_PTR_L),y
        tax
        iny
        lda (ARR_PTR_L),y
        stx ARR_PTR_L
        sta ARR_PTR_H
        jmp !af_lp-
!af_yes:
        sec
        rts
!af_no:
        clc
        rts

// Resolve array element access: TOKBUF holds name, IP points to '('.
// Parses (i) or (i,j), checks bounds, returns element address in PTR_L/H,
// and C=0 for 16-bit integer array or C=1 for 32-byte string array.
// Re-entrant (supports nested A(B(2)) and M(A(1), B(2))!).
RESOLVE_ARRAY_ELEM:
        jsr ARRAY_FIND
        bcs !rae_fnd+
        ldy #14                 // BBC Error 14: No array
        lda #<STR_ERR_NOARR
        ldx #>STR_ERR_NOARR
        jmp RAISE_ERR_CODE
!rae_fnd:
        // Save ARR_PTR on 6502 stack BEFORE evaluating subscript expressions!
        lda ARR_PTR_L
        pha
        lda ARR_PTR_H
        pha
        jsr INC_IP              // Consume '('
        jsr EVAL_INT            // idx1 -> A_L/H
        lda ERR_FLAG
        beq !rae_i1ok+
        jmp !rae_err2+
!rae_i1ok:
        lda A_L
        pha                     // Push idx1 lo
        lda A_H
        pha                     // Push idx1 hi

        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        beq !rae_2d+
        // 1D access: expect ')', idx2 = 0, got_2d = 0
        lda #')'
        jsr EXPECT_CHAR
        lda ERR_FLAG
        beq !rae_1dok+
        jmp !rae_err4+
!rae_1dok:
        lda #$00
        sta A_L
        sta A_H
        pha                     // got_2d = 0
        jmp !rae_calc+

!rae_2d:
        jsr INC_IP              // Consume ','
        jsr EVAL_INT            // idx2 -> A_L/H
        lda ERR_FLAG
        beq !rae_2d1+
        jmp !rae_err4+
!rae_2d1:
        lda #')'
        jsr EXPECT_CHAR
        lda ERR_FLAG
        beq !rae_2d2+
        jmp !rae_err4+
!rae_2d2:
        lda #$01
        pha                     // got_2d = 1

!rae_calc:
        // Stack: [got_2d, idx1_h, idx1_l, arr_h, arr_l]; A = idx2
        pla
        sta TMP4                // got_2d (0 or 1)
        pla
        sta B_H                 // idx1 hi
        pla
        sta B_L                 // idx1 lo
        pla
        sta ARR_PTR_H
        pla
        sta ARR_PTR_L

        // Verify 1D vs 2D matches array flags bit 0
        ldy #14
        lda (ARR_PTR_L),y
        and #$01
        cmp TMP4
        beq !rae_b1+
        jmp !rae_sub+
!rae_b1:
        // Bounds check 1: unsigned idx1 (B) < dim1_cnt (+15..16)
        ldy #15
        lda B_L
        sec
        sbc (ARR_PTR_L),y
        iny
        lda B_H
        sbc (ARR_PTR_L),y
        bcc !rae_b2+
        jmp !rae_sub+
!rae_b2:
        // Bounds check 2: unsigned idx2 (A) < dim2_cnt (+17..18)
        ldy #17
        lda A_L
        sec
        sbc (ARR_PTR_L),y
        iny
        lda A_H
        sbc (ARR_PTR_L),y
        bcc !rae_b3+
        jmp !rae_sub+
!rae_b3:

        // Compute linear index = idx1 * dim2_cnt + idx2
        lda A_L
        pha                     // Save idx2 lo
        lda A_H
        pha                     // Save idx2 hi
        lda B_L
        sta A_L
        lda B_H
        sta A_H                 // A = idx1
        ldy #17
        lda (ARR_PTR_L),y
        sta B_L
        iny
        lda (ARR_PTR_L),y
        sta B_H                 // B = dim2_cnt
        jsr MUL16               // A = idx1 * dim2_cnt
        pla
        sta B_H
        pla
        sta B_L                 // B = idx2
        lda A_L
        clc
        adc B_L
        sta A_L
        lda A_H
        adc B_H
        sta A_H                 // A = linear element index

        // Multiply by elem_size: b7=1 -> 32 B string, b6=1 -> 2 B int%, else 4 B FP32!
        ldy #14
        lda (ARR_PTR_L),y
        bmi !rae_str+
        and #$40
        bne !rae_i16+
        // 4-byte FP32 array element (* 4)
        asl A_L
        rol A_H
        asl A_L
        rol A_H
        lda #$00                // TMP2 = 0 (4-byte FP32)
        sta TMP2
        jmp !rae_addb+
!rae_i16:
        // 2-byte integer % array element (* 2)
        asl A_L
        rol A_H
        lda #$01                // TMP2 = 1 (2-byte int16)
        sta TMP2
!rae_addb:
        lda ARR_PTR_L
        clc
        adc #19
        sta PTR_L
        lda ARR_PTR_H
        adc #$00
        sta PTR_H
        lda PTR_L
        clc
        adc A_L
        sta PTR_L
        lda PTR_H
        adc A_H
        sta PTR_H
        clc                     // C=0 -> numeric array element (TMP2: 0=FP32, 1=int16)
        rts

!rae_str:
        // * 32 (5 left shifts)
        ldx #$05
!rae_s5:
        asl A_L
        rol A_H
        dex
        bne !rae_s5-
        lda ARR_PTR_L
        clc
        adc #19
        sta PTR_L
        lda ARR_PTR_H
        adc #$00
        sta PTR_H
        lda PTR_L
        clc
        adc A_L
        sta PTR_L
        lda PTR_H
        adc A_H
        sta PTR_H
        sec                     // C=1 -> string array element (32 B)
        rts

!rae_err4:
        pla
        pla
!rae_err2:
        pla
        pla
        rts
!rae_sub:
        ldy #15                 // BBC Error 15: Subscript
        lda #<STR_ERR_SUB
        ldx #>STR_ERR_SUB
        jmp RAISE_ERR_CODE

// DIM A(10), M(3,4), N$(10), P% 100
STMT_DIM:
!dim_lp:
        jsr READ_WORD
        lda TOK_LEN
        bne !dim_go+
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR
!dim_go:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'('
        beq !dim_arr+

        // Memory block allocation: DIM var size (allocates size + 1 bytes on heap!)
        jsr INTVAR_GET_OR_CREATE
        lda ERR_FLAG
        bne !dim_r+
        lda TMP2
        pha                     // Push var kind (1=resident int16, 0=FP32)
        lda PTR_L
        pha
        lda PTR_H
        pha
        jsr EVAL_INT
        lda ERR_FLAG
        beq !dim_mgo+
        pla
        pla
        pla
!dim_r: rts
!dim_mgo:
        lda A_H
        bmi !dim_mcur+          // Negative size (e.g. DIM P% -1) -> return current HEAP!
        // Allocate size + 1 bytes (authentic BBC BASIC 0..size inclusive!)
        inc A_L
        bne !dim_ma+
        inc A_H
!dim_ma:
        jsr HEAP_ALLOC
        lda ERR_FLAG
        beq !dim_mst+
        pla
        pla
        pla
        rts
!dim_mcur:
        lda HEAP_L
        sta PTR_L
        lda HEAP_H
        sta PTR_H
!dim_mst:
        // Store allocated base address (PTR_L/H) into variable (int16 or FP32!)
        lda PTR_L
        sta A_L
        lda PTR_H
        sta A_H
        pla
        sta PTR_H
        pla
        sta PTR_L
        pla                     // var kind
        beq !dim_mf+
        ldy #$00
        lda A_L
        sta (PTR_L),y
        iny
        lda A_H
        sta (PTR_L),y
        jmp !dim_next+
!dim_mf:
        jsr UINT16_TO_F
        lda PTR_L
        ldx PTR_H
        jsr FP_STORE_FAC
        jmp !dim_next+

!dim_arr:
        // Copy array name TOKBUF -> STRBUF2 (12 B) while evaluating dims
        ldx #$00
!da_cn: lda TOKBUF,x
        sta STRBUF2,x
        beq !da_cn2+
        inx
        cpx #11
        bcc !da_cn-
        lda #$00
        sta STRBUF2,x
!da_cn2:
        // Save array type flags: $80 = string ($), $40 = int16 (%), $00 = FP32 real!
        jsr TOK_IS_STR
        bne !da_ci+
        lda #$80
        jmp !da_svf+
!da_ci: jsr TOK_IS_INT
        bne !da_ns+
        lda #$40
        jmp !da_svf+
!da_ns: lda #$00
!da_svf:
        pha                     // Stack: [flags_base]

        jsr INC_IP              // Consume '('
        jsr EVAL_INT            // max1
        lda ERR_FLAG
        beq !da_ok1+
        jmp !da_e1+
!da_ok1:
        lda A_H
        bpl !da_ok1p+
        jmp !da_bad+
!da_ok1p:
        // dim1_cnt = max1 + 1
        inc A_L
        bne !da_d1+
        inc A_H
!da_d1:
        lda A_L
        pha                     // Stack: [dim1_l, flags_base]
        lda A_H
        pha                     // Stack: [dim1_h, dim1_l, flags_base]

        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        beq !da_2d+
        lda #')'
        jsr EXPECT_CHAR
        lda ERR_FLAG
        beq !da_1dok+
        jmp !da_e3+
!da_1dok:
        lda #$01
        sta B_L
        lda #$00
        sta B_H                 // dim2_cnt = 1
        sta TMP4                // is_2d = 0
        jmp !da_alloc+

!da_2d:
        jsr INC_IP
        jsr EVAL_INT            // max2
        lda ERR_FLAG
        beq !da_2d1+
        jmp !da_e3+
!da_2d1:
        lda A_H
        bpl !da_2d2+
        jmp !da_bad3+
!da_2d2:
        inc A_L
        bne !da_d2+
        inc A_H
!da_d2:
        lda A_L
        sta B_L
        lda A_H
        sta B_H                 // B = dim2_cnt
        lda #')'
        jsr EXPECT_CHAR
        lda ERR_FLAG
        beq !da_2d3+
        jmp !da_e3+
!da_2d3:
        lda #$01
        sta TMP4                // is_2d = 1

!da_alloc:
        // Pop dim1_cnt into A, keep dim2_cnt in B, save both + flags for header
        pla
        sta A_H
        pla
        sta A_L                 // A = dim1_cnt
        pla
        ora TMP4                // flags = is_str | is_2d
        pha                     // Stack: [flags]
        lda A_L
        pha
        lda A_H
        pha                     // Stack: [dim1_h, dim1_l, flags]
        lda B_L
        pha
        lda B_H
        pha                     // Stack: [dim2_h, dim2_l, dim1_h, dim1_l, flags]

        jsr MUL16               // A = total elements (dim1_cnt * dim2_cnt)
        // Multiply by elem_size: $80=32 B string, $40=2 B int%, $00=4 B FP32!
        tsx
        lda $0105,x             // Peek flags
        bmi !da_m32+
        and #$40
        bne !da_m2+
        asl A_L
        rol A_H                 // * 2
!da_m2: asl A_L
        rol A_H                 // * 4 (or * 2 for int%)
        jmp !da_addh+
!da_m32:
        ldx #$05
!da_s5: asl A_L
        rol A_H
        dex
        bne !da_s5-
!da_addh:
        // Add 19-byte descriptor header
        lda A_L
        clc
        adc #19
        sta A_L
        lda A_H
        adc #$00
        sta A_H
        jsr HEAP_ALLOC          // PTR_L/H = allocated zeroed block!
        lda ERR_FLAG
        bne !da_e5+

        // Populate 19-byte descriptor header at (PTR)
        ldy #$00
        lda ARR_HEAD_L
        sta (PTR_L),y
        iny
        lda ARR_HEAD_H
        sta (PTR_L),y

        // Copy name from STRBUF2 into +2..13
        ldx #$00
        ldy #$02
!da_wn: lda STRBUF2,x
        sta (PTR_L),y
        beq !da_wh+
        inx
        iny
        cpx #11
        bcc !da_wn-
        lda #$00
        sta (PTR_L),y
!da_wh:
        // Pop dim2, dim1, flags from stack
        ldy #18
        pla
        sta (PTR_L),y           // dim2_cnt hi
        dey
        pla
        sta (PTR_L),y           // dim2_cnt lo
        dey
        pla
        sta (PTR_L),y           // dim1_cnt hi
        dey
        pla
        sta (PTR_L),y           // dim1_cnt lo
        dey
        pla
        sta (PTR_L),y           // flags

        // Link new array at head of ARR_HEAD
        lda PTR_L
        sta ARR_HEAD_L
        lda PTR_H
        sta ARR_HEAD_H

!dim_next:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !dim_done+
        jsr INC_IP
        jmp !dim_lp-
!dim_done:
        rts

!da_e5: pla
        pla
!da_e3: pla
        pla
!da_e1: pla
        rts
!da_bad3:
        pla
        pla
!da_bad:
        pla
        ldy #10                 // Bad DIM
        lda #<STR_ERR_DIM
        ldx #>STR_ERR_DIM
        jmp RAISE_ERR_CODE

// Look up numeric variable name in TOKBUF.
// Supports resident A%..Z% ($0440 + idx*2, TMP2=1) and named FP32 vars in VAR_TABLE ($0600, TMP2=0).
// Returns C=1 and value pointer in PTR_L/H (+ TMP2), or C=0 if not found.
INTVAR_FIND:
        // Check resident 2-char integer A%..Z%
        lda TOK_LEN
        cmp #$02
        bne !ivf_named+
        lda TOKBUF+1
        cmp #'%'
        bne !ivf_named+
        lda TOKBUF
        cmp #'A'
        bcc !ivf_named+
        cmp #('Z' + 1)
        bcs !ivf_named+
        sec
        sbc #'A'
        asl
        clc
        adc #<RES_INTS
        sta PTR_L
        lda #>RES_INTS
        adc #$00
        sta PTR_H
        lda #$01                // TMP2 = 1 -> 2-byte resident integer
        sta TMP2
        sec
        rts

!ivf_named:
        lda VAR_CNT
        beq !ivf_no+
        sec
        sbc #$01
        sta TMP3                // Search top-down so LOCAL shadows globals!
!ivf_lp:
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
        beq !ivf_yes+
        lda TMP3
        beq !ivf_no+
        dec TMP3
        jmp !ivf_lp-
!ivf_yes:
        // Point PTR directly at 4-byte FP32 value bytes (+12..+15)
        lda PTR_L
        clc
        adc #12
        sta PTR_L
        bcc !ivf_ok+
        inc PTR_H
!ivf_ok:
        lda #$00                // TMP2 = 0 -> 4-byte FP32 variable
        sta TMP2
        sec
        rts
!ivf_no:
        clc
        rts

// Push new named FP32 variable (name in TOKBUF, value=0.0) -> PTR_L/H, TMP2=0
INTVAR_PUSH:
        lda VAR_CNT
        cmp #MAX_VARS
        bcc !ivp_ok+
        lda #<STR_ERR_VARS
        ldx #>STR_ERR_VARS
        jmp RAISE_ERR
!ivp_ok:
        asl
        asl
        asl
        asl
        sta PTR_L
        lda VAR_CNT
        lsr
        lsr
        lsr
        lsr
        clc
        adc #>VAR_TABLE
        sta PTR_H

        ldy #$00
!ivp_nm:
        lda TOKBUF,y
        sta (PTR_L),y
        beq !ivp_z+
        iny
        cpy #11
        bcc !ivp_nm-
        lda #$00
        sta (PTR_L),y
!ivp_z:
        ldy #12
        lda #$00
        sta (PTR_L),y
        iny
        sta (PTR_L),y
        iny
        sta (PTR_L),y
        iny
        sta (PTR_L),y
        inc VAR_CNT
        lda PTR_L
        clc
        adc #12
        sta PTR_L
        bcc !ivp_r+
        inc PTR_H
!ivp_r:
        lda #$00
        sta TMP2                // 4-byte FP32
        rts

// Check if TOKBUF ends with '%' (integer variable/array). Z=1 if yes.
TOK_IS_INT:
        ldx TOK_LEN
        beq !tii_no+
        dex
        lda TOKBUF,x
        cmp #'%'
        rts
!tii_no:
        lda #$01
        rts

// Load numeric value at PTR_L/H into FAC (TMP2=1 -> 2-byte int16, TMP2=0 -> 4-byte FP32)
VAR_LOAD_FAC:
        lda TMP2
        bne !vlf_i16+
        lda PTR_L
        ldx PTR_H
        jmp FP_LOAD_FAC
!vlf_i16:
        ldy #$00
        lda (PTR_L),y
        sta A_L
        iny
        lda (PTR_L),y
        sta A_H
        jmp INT16_TO_F

// Find or create integer variable named in TOKBUF -> value ptr in PTR_L/H
INTVAR_GET_OR_CREATE:
        jsr INTVAR_FIND
        bcs !ivg_r+
        jmp INTVAR_PUSH
!ivg_r: rts

// Find or create string variable named in TOKBUF -> text ptr (+12) in PTR_L/H
STRVAR_FIND_OR_CREATE:
        lda #$00
        sta TMP3
!svf_lp:
        lda TMP3
        cmp STR_CNT
        beq !svf_new+
        // PTR = STR_TABLE + idx * 64
        jsr CALC_STR_PTR
        jsr CMP_TOK
        beq !svf_found+
        inc TMP3
        jmp !svf_lp-
!svf_new:
        lda STR_CNT
        cmp #MAX_STRS
        bcc !svf_mk+
        lda #<STR_ERR_VARS
        ldx #>STR_ERR_VARS
        jmp RAISE_ERR
!svf_mk:
        sta TMP3
        jsr CALC_STR_PTR
        ldy #$00
!svf_nm:
        lda TOKBUF,y
        sta (PTR_L),y
        beq !svf_clr+
        iny
        cpy #11
        bcc !svf_nm-
        lda #$00
        sta (PTR_L),y
!svf_clr:
        ldy #12
        lda #$00
        sta (PTR_L),y
        inc STR_CNT
!svf_found:
        lda PTR_L
        clc
        adc #12
        sta PTR_L
        bcc !svf_r+
        inc PTR_H
!svf_r:
        rts

// Compute PTR = STR_TABLE ($3800) + TMP3 * 64
CALC_STR_PTR:
        lda TMP3
        and #$03                // low 2 bits -> *64 -> $00, $40, $80, $C0
        asl
        asl
        asl
        asl
        asl
        asl
        sta PTR_L
        lda TMP3
        lsr
        lsr
        clc
        adc #>STR_TABLE
        sta PTR_H
        rts

// ----------------------------------------------------------------------------
// LEXER & INPUT HELPERS
// ----------------------------------------------------------------------------
TO_UPPER:
        cmp #'a'
        bcc !tu_r+
        cmp #('z' + 1)
        bcs !tu_r+
        and #$df
!tu_r:  rts

INC_IP:
        inc IP_L
        bne !iip_r+
        inc IP_H
!iip_r: rts

SKIP_WS:
        ldy #$00
!sw_lp:
        lda (IP_L),y
        cmp #' '
        beq !sw_a+
        cmp #$09
        beq !sw_a+
        rts
!sw_a:
        jsr INC_IP
        jmp !sw_lp-

// Identifier char: A-Z, a-z, 0-9, _, %, $
IS_IDENT_CH:
        cmp #'$'
        beq !ic_y+
        cmp #'%'
        beq !ic_y+
        cmp #'0'
        bcc !ic_n+
        cmp #('9' + 1)
        bcc !ic_y+
        cmp #'A'
        bcc !ic_n+
        cmp #('Z' + 1)
        bcc !ic_y+
        cmp #'_'
        beq !ic_y+
        cmp #'a'
        bcc !ic_n+
        cmp #('z' + 1)
        bcc !ic_y+
!ic_n:  clc
        rts
!ic_y:  sec
        rts

// Read uppercase identifier/keyword into TOKBUF ($0380), length in TOK_LEN
READ_WORD:
        jsr SKIP_WS
        ldx #$00
        ldy #$00
!rw_lp:
        lda (IP_L),y
        jsr IS_IDENT_CH
        bcc !rw_done+
        jsr TO_UPPER
        cpx #30
        bcs !rw_sk+
        sta TOKBUF,x
        inx
!rw_sk:
        jsr INC_IP
        // Stop immediately after trailing '%' or '$' suffix
        cmp #'%'
        beq !rw_done+
        cmp #'$'
        beq !rw_done+
        jmp !rw_lp-
!rw_done:
        lda #$00
        sta TOKBUF,x
        stx TOK_LEN
        rts

// Compare TOKBUF with NUL-terminated string at PTR_L/H. Z=1 if equal.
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
!ct_eq: lda #$00
        rts
!ct_ne: lda #$01
        rts

// Check if TOKBUF ends with '$' (string variable/function). Z=1 if yes.
TOK_IS_STR:
        ldx TOK_LEN
        beq !tis_no+
        dex
        lda TOKBUF,x
        cmp #'$'
        rts
!tis_no:
        lda #$01
        rts

// Parse unsigned decimal integer from IP -> A_L/A_H
PARSE_UINT:
        jsr SKIP_WS
        lda #$00
        sta A_L
        sta A_H
        ldy #$00
        lda (IP_L),y
        cmp #'0'
        bcc !pu_err+
        cmp #('9' + 1)
        bcs !pu_err+
!pu_lp:
        ldy #$00
        lda (IP_L),y
        cmp #'0'
        bcc !pu_done+
        cmp #('9' + 1)
        bcs !pu_done+
        sec
        sbc #'0'
        pha
        // A = A * 10
        lda A_L
        asl
        sta C_L
        lda A_H
        rol
        sta C_H
        lda C_L
        asl
        sta B_L
        lda C_H
        rol
        sta B_H
        asl B_L
        rol B_H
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
        bcc !pu_nc+
        inc A_H
!pu_nc:
        jsr INC_IP
        jmp !pu_lp-
!pu_done:
        rts
!pu_err:
        lda #<STR_ERR_NUM
        ldx #>STR_ERR_NUM
        jmp RAISE_ERR

// Parse hex literal after '&' -> A_L/A_H
PARSE_HEX:
        lda #$00
        sta A_L
        sta A_H
        ldx #$00                // digit count
!ph_lp:
        ldy #$00
        lda (IP_L),y
        jsr TO_UPPER
        cmp #'0'
        bcc !ph_done+
        cmp #('9' + 1)
        bcc !ph_d+
        cmp #'A'
        bcc !ph_done+
        cmp #('F' + 1)
        bcs !ph_done+
        sec
        sbc #('A' - 10)
        jmp !ph_sh+
!ph_d:
        sec
        sbc #'0'
!ph_sh:
        pha
        asl A_L
        rol A_H
        asl A_L
        rol A_H
        asl A_L
        rol A_H
        asl A_L
        rol A_H
        pla
        ora A_L
        sta A_L
        inx
        jsr INC_IP
        jmp !ph_lp-
!ph_done:
        cpx #$00
        bne !ph_ok+
        lda #<STR_ERR_NUM
        ldx #>STR_ERR_NUM
        jmp RAISE_ERR
!ph_ok: rts

// Parse binary literal after '%' -> A_L/A_H
PARSE_BIN:
        lda #$00
        sta A_L
        sta A_H
        ldx #$00
!pb_lp:
        ldy #$00
        lda (IP_L),y
        cmp #'0'
        beq !pb_0+
        cmp #'1'
        beq !pb_1+
        jmp !pb_done+
!pb_0:
        clc
        jmp !pb_sh+
!pb_1:
        sec
!pb_sh:
        rol A_L
        rol A_H
        inx
        jsr INC_IP
        jmp !pb_lp-
!pb_done:
        cpx #$00
        bne !pb_ok+
        lda #<STR_ERR_NUM
        ldx #>STR_ERR_NUM
        jmp RAISE_ERR
!pb_ok: rts

// Expect character in A (skipping leading whitespace); raises Syntax Error if missing
EXPECT_CHAR:
        pha
        jsr SKIP_WS
        pla
        ldy #$00
        cmp (IP_L),y
        bne !exc_err+
        jmp INC_IP
!exc_err:
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR

// Read a line into LINEBUF ($0300) via MOS OSRDCH ($FFE0) / OSWRCH ($FFEE).
// Returns C=1 if Escape was pressed, C=0 on normal CR.
BASIC_READLINE:
        ldx #$00
!brl_lp:
        jsr OSRDCH
        bcs !brl_esc+
        cmp #$0d                // CR
        beq !brl_done+
        cmp #$0a                // Ignore LF
        beq !brl_lp-
        cmp #$08                // Backspace
        beq !brl_bs+
        cmp #$7f                // Delete
        beq !brl_bs+
        cmp #$20
        bcc !brl_lp-
        cmp #$7f
        bcs !brl_lp-
        cpx #124
        bcs !brl_lp-
        sta LINEBUF,x
        inx
        jsr OSWRCH
        jmp !brl_lp-
!brl_bs:
        cpx #$00
        beq !brl_lp-
        dex
        lda #$08
        jsr OSWRCH
        lda #' '
        jsr OSWRCH
        lda #$08
        jsr OSWRCH
        jmp !brl_lp-
!brl_esc:
        lda #$00
        sta LINEBUF
        jsr OSNEWL
        sec
        rts
!brl_done:
        lda #$00
        sta LINEBUF,x
        jsr OSNEWL
        clc
        rts

// ----------------------------------------------------------------------------
// 16-BIT SIGNED ARITHMETIC & PRINTING
// ----------------------------------------------------------------------------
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

MUL16:
        lda A_H
        eor B_H
        sta SIGN_TMP
        lda A_H
        bpl !m1+
        jsr NEG16_A
!m1:    lda B_H
        bpl !m2+
        jsr NEG16_B
!m2:    lda #$00
        sta C_L
        sta C_H
        ldx #16
!m3:    lsr B_H
        ror B_L
        bcc !m4+
        lda C_L
        clc
        adc A_L
        sta C_L
        lda C_H
        adc A_H
        sta C_H
!m4:    asl A_L
        rol A_H
        dex
        bne !m3-
        lda C_L
        sta A_L
        lda C_H
        sta A_H
        lda SIGN_TMP
        bpl !m5+
        jmp NEG16_A
!m5:    rts

// Signed 16/16 divide: A = A / B, remainder in C_L/C_H
DIV16:
        lda B_L
        ora B_H
        bne !d0+
        ldy #18                 // BBC Error 18: Division by zero
        lda #<STR_ERR_DIV0
        ldx #>STR_ERR_DIV0
        jmp RAISE_ERR_CODE
!d0:    lda A_H
        sta TMP4
        eor B_H
        sta SIGN_TMP
        lda A_H
        bpl !d1+
        jsr NEG16_A
!d1:    lda B_H
        bpl !d2+
        jsr NEG16_B
!d2:    lda #$00
        sta C_L
        sta C_H
        ldx #16
!d3:    asl A_L
        rol A_H
        rol C_L
        rol C_H
        lda C_L
        sec
        sbc B_L
        tay
        lda C_H
        sbc B_H
        bcc !d4+
        sta C_H
        sty C_L
        inc A_L
!d4:    dex
        bne !d3-
        lda SIGN_TMP
        bpl !d5+
        jsr NEG16_A
!d5:    lda TMP4
        bpl !d6+
        lda #$00
        sec
        sbc C_L
        sta C_L
        lda #$00
        sbc C_H
        sta C_H
!d6:    rts

// Print NUL-terminated string at A(lo)/X(hi) via OSASCI ($FFE3)
PRINT_STR:
        sta PTR_L
        stx PTR_H
        ldy #$00
!ps_lp:
        lda (PTR_L),y
        beq !ps_r+
        jsr OSASCI
        iny
        bne !ps_lp-
        inc PTR_H
        jmp !ps_lp-
!ps_r:  rts

// Print signed 16-bit number A_L/A_H in decimal
PRINT_DEC16:
        lda A_H
        bpl !pd_pos+
        lda #'-'
        jsr OSWRCH
        jsr NEG16_A
!pd_pos:
        lda #$00
        sta TMP3                // Leading zero flag
        ldx #$00
!pd_d:  lda #$00
        sta TMP4
!pd_s:  lda A_L
        sec
        sbc DEC_LO,x
        sta TMP1
        lda A_H
        sbc DEC_HI,x
        bcc !pd_e+
        sta A_H
        lda TMP1
        sta A_L
        inc TMP4
        jmp !pd_s-
!pd_e:  lda TMP4
        bne !pd_o+
        lda TMP3
        bne !pd_o+
        cpx #$04
        bne !pd_n+
!pd_o:  lda #$01
        sta TMP3
        lda TMP4
        ora #'0'
        jsr OSWRCH
!pd_n:  inx
        cpx #$05
        bne !pd_d-
        rts

// Print right-aligned 5-char line number (for LIST and AUTO)
PRINT_LINE5:
        lda #$00
        sta TMP3
        ldx #$00
!pl_d:  lda #$00
        sta TMP4
!pl_s:  lda A_L
        sec
        sbc DEC_LO,x
        sta TMP1
        lda A_H
        sbc DEC_HI,x
        bcc !pl_e+
        sta A_H
        lda TMP1
        sta A_L
        inc TMP4
        jmp !pl_s-
!pl_e:  lda TMP4
        bne !pl_o+
        lda TMP3
        bne !pl_o+
        cpx #$04
        beq !pl_o+
        lda #' '
        jsr OSWRCH
        jmp !pl_n+
!pl_o:  lda #$01
        sta TMP3
        lda TMP4
        ora #'0'
        jsr OSWRCH
!pl_n:  inx
        cpx #$05
        bne !pl_d-
        rts

// Print 16-bit hex in A_L/A_H (for BBC BASIC PRINT ~expr and *CAT)
PRINT_HEX16:
        lda A_H
        jsr PRINT_HEX8
        lda A_L
PRINT_HEX8:
        pha
        lsr
        lsr
        lsr
        lsr
        jsr !phn+
        pla
!phn:   and #$0f
        ora #'0'
        cmp #$3a
        bcc !pho+
        adc #$06
!pho:   jmp OSWRCH

DEC_LO: .byte <10000, <1000, <100, <10, <1
DEC_HI: .byte >10000, >1000, >100, >10, >1

// ----------------------------------------------------------------------------
// EXPRESSION EVALUATOR (FP32 Floating-Point & Strings, Single-Byte Tokenized)
// Precedence: OR/EOR -> AND -> Cmp (= <> < > <= >=) -> +/- -> * / DIV MOD -> ^ -> Unary/Atom
// ----------------------------------------------------------------------------
// Evaluate numeric expression -> FP32 in FAC (errors if string!)
EVAL_NUM:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !en_r+
        lda EXPR_IS_S
        beq !en_r+
        lda #<STR_ERR_TYPE
        ldx #>STR_ERR_TYPE
        jmp RAISE_ERR
!en_r:  rts

// Evaluate numeric expression -> truncated signed 16-bit integer in A_L/A_H
EVAL_INT:
        jsr EVAL_NUM
        lda ERR_FLAG
        bne !ei_r+
        jmp F_TO_INT16
!ei_r:  rts

// Evaluate string expression -> NUL-terminated string in STRBUF, length in STR_LEN
EVAL_STR:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !es_r+
        lda EXPR_IS_S
        bne !es_r+
        lda #<STR_ERR_TYPE
        ldx #>STR_ERR_TYPE
        jmp RAISE_ERR
!es_r:  rts

// Top-level expression (numeric FP32 in FAC, or string in STRBUF): OR / EOR
EVAL_EXPR:
        lda #$00
        sta EXPR_IS_S
        jsr EVAL_AND
        lda ERR_FLAG
        bne !ee_r+
        lda EXPR_IS_S
        bne !ee_r+
!ee_lp:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_OR
        beq !ee_or+
        cmp #TOK_EOR
        beq !ee_eor+
!ee_r:  rts
!ee_or:
        jsr INC_IP
        lda #$01
        jmp !ee_bin+
!ee_eor:
        jsr INC_IP
        lda #$02
!ee_bin:
        pha
        jsr F_TO_INT16          // Bitwise ops convert LHS to 16-bit int
        lda A_L
        pha
        lda A_H
        pha
        jsr EVAL_AND
        lda ERR_FLAG
        beq !ee_ok+
        pla
        pla
        pla
        rts
!ee_ok:
        jsr F_TO_INT16          // RHS -> B_L/B_H
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        pla
        sta A_H
        pla
        sta A_L
        pla
        tax
        cpx #$02
        beq !ee_doeor+
        lda A_L
        ora B_L
        sta A_L
        lda A_H
        ora B_H
        sta A_H
        jsr INT16_TO_F
        jmp !ee_lp-
!ee_doeor:
        lda A_L
        eor B_L
        sta A_L
        lda A_H
        eor B_H
        sta A_H
        jsr INT16_TO_F
        jmp !ee_lp-

// AND precedence (bitwise 16-bit)
EVAL_AND:
        jsr EVAL_CMP
        lda ERR_FLAG
        bne !ea_r+
        lda EXPR_IS_S
        bne !ea_r+
!ea_lp:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_AND
        bne !ea_r+
        jsr INC_IP
        jsr F_TO_INT16
        lda A_L
        pha
        lda A_H
        pha
        jsr EVAL_CMP
        lda ERR_FLAG
        beq !ea_ok+
        pla
        pla
        rts
!ea_ok:
        jsr F_TO_INT16
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        pla
        sta A_H
        pla
        sta A_L
        lda A_L
        and B_L
        sta A_L
        lda A_H
        and B_H
        sta A_H
        jsr INT16_TO_F
        jmp !ea_lp-
!ea_r:  rts

// Comparison precedence: = <> < > <= >=  (BBC BASIC: TRUE = -1 [$FFFF], FALSE = 0)
EVAL_CMP:
        jsr EVAL_ADD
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
        rts
!ec_eq: jsr INC_IP
        lda #$01
        jmp !ec_rhs+
!ec_lt: jsr INC_IP
        lda (IP_L),y
        cmp #'>'
        beq !ec_ne+
        cmp #'='
        beq !ec_le+
        lda #$02
        jmp !ec_rhs+
!ec_ne: jsr INC_IP
        lda #$04
        jmp !ec_rhs+
!ec_le: jsr INC_IP
        lda #$05
        jmp !ec_rhs+
!ec_gt: jsr INC_IP
        lda (IP_L),y
        cmp #'='
        beq !ec_ge+
        lda #$03
        jmp !ec_rhs+
!ec_ge: jsr INC_IP
        lda #$06
!ec_rhs:
        pha                     // save op
        lda EXPR_IS_S
        beq !ec_num+
        // String comparison: copy STRBUF -> STRBUF2, eval RHS string
        ldx #$00
!ec_cs: lda STRBUF,x
        sta STRBUF2,x
        beq !ec_cs2+
        inx
        jmp !ec_cs-
!ec_cs2:
        jsr EVAL_ADD
        pla
        tax                     // op
        lda ERR_FLAG
        beq !ec_scmp+
        rts
!ec_scmp:
        lda #$00
        sta EXPR_IS_S           // Comparison result is numeric (-1 / 0)
        // Lexicographical compare STRBUF2 vs STRBUF
        ldy #$00
!ec_sl: lda STRBUF2,y
        cmp STRBUF,y
        bne !ec_sd+
        cmp #$00
        beq !ec_seq+
        iny
        jmp !ec_sl-
!ec_seq:
        lda #$00                // equal -> TMP4=0, TMP3=0
        sta TMP4
        sta TMP3
        jmp !ec_evalop+
!ec_sd:
        lda #$01
        sta TMP4                // not equal
        bcc !ec_slt+
        lda #$00                // >
        sta TMP3
        jmp !ec_evalop+
!ec_slt:
        lda #$80                // <
        sta TMP3
        jmp !ec_evalop+

!ec_num:
        jsr FP_PUSH             // Push LHS float onto FP_STK
        jsr EVAL_ADD            // Eval RHS float into FAC
        pla
        tax                     // op (1..6)
        lda ERR_FLAG
        beq !ec_ncmp+
        dec FP_SP
        rts
!ec_ncmp:
        jsr FP_POP_ARG          // ARG = LHS, FAC = RHS
        jsr FP_CMP              // A = $FF (<), $00 (==), $01 (>)
        sta TMP4                // 0 iff equal
        and #$80
        sta TMP3                // $80 iff ARG < FAC

!ec_evalop:
        cpx #$01
        beq !eo_eq+
        cpx #$02
        beq !eo_lt+
        cpx #$03
        beq !eo_gt+
        cpx #$04
        beq !eo_ne+
        cpx #$05
        beq !eo_le+
        // >=
        lda TMP3
        bpl !ec_true+
        jmp !ec_false+
!eo_eq: lda TMP4
        beq !ec_true+
        jmp !ec_false+
!eo_ne: lda TMP4
        bne !ec_true+
        jmp !ec_false+
!eo_lt: lda TMP3
        bmi !ec_true+
        jmp !ec_false+
!eo_le: lda TMP4
        beq !ec_true+
        lda TMP3
        bmi !ec_true+
        jmp !ec_false+
!eo_gt: lda TMP4
        beq !ec_false+
        lda TMP3
        bpl !ec_true+
!ec_false:
        jmp FP_ZERO             // FALSE = 0.0
!ec_true:
        // Authentic BBC BASIC TRUE = -1.0!
        lda #<FP_C_MONE
        ldx #>FP_C_MONE
        jmp FP_LOAD_FAC

// Additive precedence: + and - (FP32 addition/subtraction + string concatenation)
EVAL_ADD:
        jsr EVAL_MUL
        lda ERR_FLAG
        beq !ead_lp+
        rts
!ead_lp:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'+'
        beq !ead_plus+
        cmp #'-'
        beq !ead_minus+
        rts
!ead_plus:
        jsr INC_IP
        lda EXPR_IS_S
        bne !ead_scat+
        jsr FP_PUSH
        jsr EVAL_MUL
        lda ERR_FLAG
        beq !ead_do+
        dec FP_SP
        rts
!ead_do:
        jsr FP_POP_ARG
        jsr FP_ADD
        lda ERR_FLAG
        bne !ead_r+
        jmp !ead_lp-

!ead_scat:
        // Save STRBUF -> STRBUF2, eval next string, append STRBUF onto STRBUF2 -> STRBUF
        ldx #$00
!es_c1: lda STRBUF,x
        sta STRBUF2,x
        beq !es_c2+
        inx
        jmp !es_c1-
!es_c2:
        txa
        pha                     // save len1
        jsr EVAL_MUL
        pla
        tax                     // len1
        lda ERR_FLAG
        bne !ead_r+
        ldy #$00
!es_c3: lda STRBUF,y
        beq !es_c4+
        cpx #62
        bcs !es_c4+
        sta STRBUF2,x
        inx
        iny
        jmp !es_c3-
!es_c4:
        lda #$00
        sta STRBUF2,x
        stx STR_LEN
        // Copy result back into STRBUF
        ldx #$00
!es_c5: lda STRBUF2,x
        sta STRBUF,x
        beq !es_c6+
        inx
        jmp !es_c5-
!es_c6:
        lda #$01
        sta EXPR_IS_S
        jmp !ead_lp-

!ead_minus:
        lda EXPR_IS_S
        bne !ead_r+
        jsr INC_IP
        jsr FP_PUSH
        jsr EVAL_MUL
        lda ERR_FLAG
        beq !ead_sub+
        dec FP_SP
        rts
!ead_sub:
        jsr FP_POP_ARG
        jsr FP_SUB
        lda ERR_FLAG
        bne !ead_r+
        jmp !ead_lp-
!ead_r: rts

// Multiplicative precedence: *, / (FP32), DIV, MOD (integer)
EVAL_MUL:
        jsr EVAL_POW
        lda ERR_FLAG
        bne !em_r+
        lda EXPR_IS_S
        bne !em_r+
!em_lp:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'*'
        beq !em_mul+
        cmp #'/'
        beq !em_fdiv+
        cmp #TOK_DIV
        beq !em_idiv+
        cmp #TOK_MOD
        beq !em_imod+
!em_r:  rts
!em_mul:
        jsr INC_IP
        lda #$01
        jmp !em_do+
!em_fdiv:
        jsr INC_IP
        lda #$02
        jmp !em_do+
!em_idiv:
        jsr INC_IP
        lda #$03
        jmp !em_do+
!em_imod:
        jsr INC_IP
        lda #$04
!em_do:
        pha
        jsr FP_PUSH
        jsr EVAL_POW
        pla
        tax
        lda ERR_FLAG
        beq !em_ok+
        dec FP_SP
        rts
!em_ok:
        cpx #$01
        beq !em_fm+
        cpx #$02
        beq !em_fd+
        // Integer DIV / MOD: convert both to signed 16-bit ints!
        txa
        pha
        jsr F_TO_INT16
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        jsr FP_POP_FAC
        jsr F_TO_INT16
        jsr DIV16
        pla
        tax
        lda ERR_FLAG
        bne !em_r-
        cpx #$04
        bne !em_iq+
        lda C_L                 // MOD = remainder
        sta A_L
        lda C_H
        sta A_H
!em_iq: jsr INT16_TO_F
        jmp !em_lp-
!em_fm: jsr FP_POP_ARG
        jsr FP_MUL
        lda ERR_FLAG
        bne !em_r-
        jmp !em_lp-
!em_fd: jsr FP_POP_ARG
        jsr FP_DIV
        lda ERR_FLAG
        bne !em_r-
        jmp !em_lp-

// Exponentiation precedence: ^ (binds tighter than * and /!)
EVAL_POW:
        jsr EVAL_UNARY
        lda ERR_FLAG
        bne !epw_r+
        lda EXPR_IS_S
        bne !epw_r+
!epw_lp:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'^'
        bne !epw_r+
        jsr INC_IP
        jsr FP_PUSH
        jsr EVAL_UNARY
        lda ERR_FLAG
        beq !epw_do+
        dec FP_SP
        rts
!epw_do:
        jsr FP_POP_ARG
        jsr FP_POW
        lda ERR_FLAG
        bne !epw_r+
        jmp !epw_lp-
!epw_r: rts

// Unary & Primary Atom: - + NOT ?addr !addr $addr &hex %bin "str" (expr) num FN func var arr
EVAL_UNARY:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        bpl !eu_asc+
        jmp !eu_tok+            // Single-byte token ($80..$EB)!
!eu_asc:
        cmp #'-'
        beq !eu_neg+
        cmp #'+'
        beq !eu_pos+
        cmp #'?'
        beq !eu_peekb+
        cmp #'!'
        beq !eu_peekw+
        cmp #'$'
        bne !eu_c0+
        jmp !eu_peeks+
!eu_c0: cmp #'&'
        bne !eu_cb+
        jmp !eu_hex+
!eu_cb: cmp #'%'
        bne !eu_cq+
        jmp !eu_bin+
!eu_cq: cmp #'"'
        bne !eu_c1+
        jmp !eu_str+
!eu_c1: cmp #'('
        bne !eu_c2+
        jmp !eu_par+
!eu_c2: cmp #'.'                // Leading decimal point (.5, .25)
        beq !eu_num+
        cmp #'0'
        bcc !eu_w+
        cmp #('9' + 1)
        bcs !eu_w+
!eu_num:
        lda #$00
        sta EXPR_IS_S
        jmp PARSE_NUM
!eu_w:  jmp EVAL_WORD_ATOM

!eu_neg:
        jsr INC_IP
        jsr EVAL_UNARY
        jmp FP_NEG
!eu_pos:
        jsr INC_IP
        jmp EVAL_UNARY
!eu_peekb:
        // BBC BASIC ?addr -> read 8-bit byte from memory
        jsr INC_IP
        jsr EVAL_UNARY
        lda ERR_FLAG
        bne !eu_r+
        jsr F_TO_INT16
        lda A_L
        sta PTR_L
        lda A_H
        sta PTR_H
        ldy #$00
        lda (PTR_L),y
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F
!eu_r:  rts
!eu_peekw:
        // BBC BASIC !addr -> read 16-bit little-endian word from memory
        jsr INC_IP
        jsr EVAL_UNARY
        lda ERR_FLAG
        bne !eu_r-
        jsr F_TO_INT16
        lda A_L
        sta PTR_L
        lda A_H
        sta PTR_H
        ldy #$00
        lda (PTR_L),y
        sta A_L
        iny
        lda (PTR_L),y
        sta A_H
        lda #$00
        sta EXPR_IS_S
        jmp INT16_TO_F
!eu_hex:
        jsr INC_IP
        lda #$00
        sta EXPR_IS_S
        jsr PARSE_HEX
        lda ERR_FLAG
        bne !eu_r-
        jmp UINT16_TO_F
!eu_bin:
        jsr INC_IP
        lda #$00
        sta EXPR_IS_S
        jsr PARSE_BIN
        lda ERR_FLAG
        bne !eu_r-
        jmp UINT16_TO_F
!eu_par:
        jsr INC_IP
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !eu_r-
        lda #')'
        jmp EXPECT_CHAR
!eu_str:
        // String literal "..."
        jsr INC_IP
        ldx #$00
        ldy #$00
!esl:   lda (IP_L),y
        beq !esd+
        cmp #'"'
        beq !esq+
        cpx #62
        bcs !essk+
        sta STRBUF,x
        inx
!essk:  jsr INC_IP
        jmp !esl-
!esq:   jsr INC_IP
!esd:   lda #$00
        sta STRBUF,x
        stx STR_LEN
        lda #$01
        sta EXPR_IS_S
        rts

!eu_peeks:
        // BBC BASIC $addr -> read CR-terminated (or NUL-terminated) string from memory!
        jsr INC_IP
        jsr EVAL_UNARY
        lda ERR_FLAG
        bne !eu_ps_r+
        jsr F_TO_INT16
        lda A_L
        sta PTR_L
        lda A_H
        sta PTR_H
        ldy #$00
!eu_psl:
        lda (PTR_L),y
        beq !eu_psd+
        cmp #$0d
        beq !eu_psd+
        sta STRBUF,y
        iny
        cpy #62
        bcc !eu_psl-
!eu_psd:
        lda #$00
        sta STRBUF,y
        sty STR_LEN
        lda #$01
        sta EXPR_IS_S
!eu_ps_r:
        rts

!eu_tok:
        cmp #TOK_NOT
        beq !eu_not+
        cmp #TOK_MODE
        beq !eu_mode+
        cmp #TOK_FN
        beq !eu_fn+
        // O(1) Built-in Function Token Dispatch ($BC..$E9 & $F0..$F5)!
        cmp #TOK_OPENIN
        bcc !eu_fstd+
        cmp #(TOK_PTR + 1)
        bcs !eu_badtok+
        sec
        sbc #TOK_OPENIN
        asl
        tax
        lda LATE_FUNC_TBL,x
        sta PTR_L
        lda LATE_FUNC_TBL+1,x
        sta PTR_H
        jsr INC_IP
        jmp (PTR_L)
!eu_fstd:
        cmp #TOK_ABS
        bcc !eu_badtok+
        cmp #(TOK_DEG + 1)
        bcs !eu_badtok+
        sec
        sbc #TOK_ABS
        asl
        tax
        lda FUNC_JUMP_TBL,x
        sta PTR_L
        lda FUNC_JUMP_TBL+1,x
        sta PTR_H
        jsr INC_IP              // Consume function token byte
        jmp (PTR_L)

!eu_fn:
        jsr INC_IP              // Consume TOK_FN
        jmp DO_CALL_FN

!eu_not:
        jsr INC_IP
        jsr EVAL_UNARY
        lda ERR_FLAG
        bne !eu_ps_r-
        jsr F_TO_INT16
        lda A_L
        eor #$ff
        sta A_L
        lda A_H
        eor #$ff
        sta A_H
        jmp INT16_TO_F

!eu_mode:
        jsr INC_IP
        jmp FN_MODE

!eu_badtok:
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR

// Word atom: array element A(i[,j]), offset indirection P%?off / P%!off, or scalar var
EVAL_WORD_ATOM:
        jsr READ_WORD
        lda TOK_LEN
        bne !ewf_chk+
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR
!ewf_chk:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'('
        beq !ewf_arr+
        cmp #'?'
        beq !ewf_offb+
        cmp #'!'
        beq !ewf_offw+
        jmp !ewf_var+

!ewf_arr:
        jsr RESOLVE_ARRAY_ELEM
        lda ERR_FLAG
        bne !ewf_r1+
        bcs !ewf_arr_s+
        // Numeric array element at (PTR) (TMP2: 0=4-byte FP32, 1=2-byte int16)
        lda #$00
        sta EXPR_IS_S
        jmp VAR_LOAD_FAC
!ewf_r1:
        rts
!ewf_arr_s:
        // String array element at (PTR) (up to 31 chars)
        ldy #$00
!ewf_as:
        lda (PTR_L),y
        sta STRBUF,y
        beq !ewf_asd+
        iny
        cpy #31
        bcc !ewf_as-
        lda #$00
        sta STRBUF,y
!ewf_asd:
        sty STR_LEN
        lda #$01
        sta EXPR_IS_S
        rts

!ewf_offb:
        lda #$00
        pha                     // 0 = byte '?'
        jmp !ewf_off+
!ewf_offw:
        lda #$01
        pha                     // 1 = word '!'
!ewf_off:
        jsr INC_IP              // Consume '?' or '!'
        jsr INTVAR_FIND
        bcs !ewf_ob1+
        lda #$00
        pha
        pha
        jmp !ewf_ob2+
!ewf_ob1:
        jsr VAR_LOAD_FAC
        jsr F_TO_INT16
        lda A_L
        pha                     // base lo
        lda A_H
        pha                     // base hi
!ewf_ob2:
        jsr EVAL_UNARY          // offset -> FAC
        lda ERR_FLAG
        beq !ewf_ob2ok+
        pla
        pla
        pla
        rts
!ewf_ob2ok:
        jsr F_TO_INT16
        pla
        sta B_H                 // base hi
        pla
        sta B_L                 // base lo
        pla
        tax                     // 0=byte, 1=word
        lda B_L
        clc
        adc A_L
        sta PTR_L
        lda B_H
        adc A_H
        sta PTR_H
        ldy #$00
        lda (PTR_L),y
        sta A_L
        cpx #$00
        beq !ewf_ob3+
        iny
        lda (PTR_L),y
        sta A_H
        lda #$00
        sta EXPR_IS_S
        jmp INT16_TO_F
!ewf_ob3:
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

!ewf_var:
        // Variable lookup: string ($ suffix) or numeric (FP32 / resident int16)
        jsr TOK_IS_STR
        bne !ewf_int+
        jsr STRVAR_FIND_OR_CREATE
        lda ERR_FLAG
        bne !ewf_r+
        ldy #$00
!ewf_cs:
        lda (PTR_L),y
        sta STRBUF,y
        beq !ewf_cd+
        iny
        cpy #51
        bcc !ewf_cs-
        lda #$00
        sta STRBUF,y
!ewf_cd:
        sty STR_LEN
        lda #$01
        sta EXPR_IS_S
!ewf_r: rts

!ewf_int:
        jsr INTVAR_FIND
        bcs !ewf_iv+
        // Undefined numeric variable defaults to 0.0
        lda #$00
        sta EXPR_IS_S
        jmp FP_ZERO
!ewf_iv:
        lda #$00
        sta EXPR_IS_S
        jmp VAR_LOAD_FAC

// ============================================================================
// BUILT-IN BBC BASIC II FUNCTIONS (FP32 & Strings)
// ============================================================================
// Helper: parse "( expr )" -> FP32 in FAC
EVAL_PAREN_NUM:
        lda #'('
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !epn_r+
        jsr EVAL_NUM
        lda ERR_FLAG
        bne !epn_r+
        lda #')'
        jmp EXPECT_CHAR
!epn_r: rts

// Helper: parse "( expr )" -> signed 16-bit in A_L/A_H
EVAL_PAREN_INT:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r-
        jmp F_TO_INT16

FN_PI:
        lda #<FP_C_PI
        ldx #>FP_C_PI
        lda #$00
        sta EXPR_IS_S
        lda #<FP_C_PI
        jmp FP_LOAD_FAC

FN_INT:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r-
        jmp F_INT

FN_SQR:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r-
        jmp FP_SQR

FN_SIN:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r-
        jmp FP_SIN

FN_COS:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r-
        jmp FP_COS

FN_TAN:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r-
        jmp FP_TAN

FN_ATN:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r-
        jmp FP_ATN

FN_ASN:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r-
        jmp FP_ASN

FN_ACS:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r-
        jmp FP_ACS

FN_LN:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r-
        jmp FP_LN

FN_LOG:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r-
        jmp FP_LOG

!epn_r2: rts
FN_EXP:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r2-
        jmp FP_EXP

FN_RAD:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r2-
        jmp FP_RAD

FN_DEG:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !epn_r2-
        jmp FP_DEG

FN_ABS:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !fa_r+
        jmp FP_ABS
!fa_r:  rts

FN_SGN:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !fa_r-
        lda FAC_EXP
        beq !fa_r-              // 0.0 -> 0.0
        lda FAC_SGN
        bmi !fs_neg+
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jmp FP_LOAD_FAC
!fs_neg:
        lda #<FP_C_MONE
        ldx #>FP_C_MONE
        jmp FP_LOAD_FAC

// RND(n): RND(1) -> float [0,1); RND(n>1) -> int 1..n; RND / RND(0) -> 15-bit int
FN_RND:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'('
        bne !fr_raw+
        jsr EVAL_PAREN_INT
        lda ERR_FLAG
        bne !fr_r+
        lda A_H
        bmi !fr_raw+
        bne !fr_int+
        lda A_L
        beq !fr_raw+
        cmp #$01
        bne !fr_int+
        // RND(1) -> float in [0.0, 1.0)!
        jsr MOS_RAND16
        jsr UINT16_TO_F
        lda #<FP_C_INV32768
        ldx #>FP_C_INV32768
        jsr FP_LOAD_ARG
        jmp FP_MUL
!fr_int:
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        jsr MOS_RAND16
        jsr DIV16
        lda C_L
        clc
        adc #$01
        sta A_L
        lda C_H
        adc #$00
        sta A_H
        jmp INT16_TO_F
!fr_raw:
        jsr MOS_RAND16
        jmp UINT16_TO_F
!fr_r:  rts

// TIME: returns lower 16 bits of 60 Hz OS_TIME counter (updated by VIC VBLANK IRQ)
FN_TIME:
        lda OS_TIME
        sta A_L
        lda OS_TIME+1
        sta A_H
        lda #$00
        sta EXPR_IS_S
        jmp UINT16_TO_F

// GET: blocking read single character from keyboard -> ASCII code
FN_GET:
        jsr OSRDCH
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

// INKEY(n): non-blocking keyboard scan via MOS OSBYTE 129 (-1 if no key pressed)
FN_INKEY:
        jsr EVAL_PAREN_INT
        lda ERR_FLAG
        bne !fi_r+
        lda #129
        ldx #$00
        ldy #$00
        jsr OSBYTE              // Returns C=0 & X=char, or C=1 if no key
        bcs !fi_none+
        stx A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F
!fi_none:
        lda #$00
        sta EXPR_IS_S
        lda #<FP_C_MONE
        ldx #>FP_C_MONE
        jmp FP_LOAD_FAC
!fi_r:  rts

// POINT(x, y): read pixel color (0..15) at BBC coordinates (0..BBC_MAXX, 0..BBC_MAXY)
FN_POINT:
        lda #'('
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !fi_r-
        jsr EVAL_INT
        lda ERR_FLAG
        bne !fi_r-
        lda A_L
        pha
        lda A_H
        pha
        lda #','
        jsr EXPECT_CHAR
        lda ERR_FLAG
        beq !fp_y+
        pla
        pla
        rts
!fp_y:  jsr EVAL_INT
        lda ERR_FLAG
        beq !fp_cl+
        pla
        pla
        rts
!fp_cl: lda #')'
        jsr EXPECT_CHAR
        pla
        sta B_H                 // X hi
        pla
        sta B_L                 // X lo
        lda ERR_FLAG
        bne !fi_r-
        // Apply graphics ORIGIN (G_ORGX, G_ORGY)
        lda B_L
        clc
        adc G_ORGX_L
        sta B_L
        lda B_H
        adc G_ORGX_H
        sta B_H
        lda A_L
        clc
        adc G_ORGY_L
        sta A_L
        // Screen Y = BBC_MAXY - (y + ORGY) (BBC Y=0 is bottom!)
        lda BBC_MAXY
        sec
        sbc A_L
        sta VIC_GFX_Y
        lda B_L
        sta VIC_GFX_XL
        lda B_H
        sta VIC_GFX_XH
        lda VIC_GFX_PX
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

FN_PAGE:
        lda PAGE_L
        sta A_L
        lda PAGE_H
        sta A_H
        lda #$00
        sta EXPR_IS_S
        jmp UINT16_TO_F

FN_TOP:
        lda TOP_L
        clc
        adc #$02                // Authentic BBC TOP = address after $0D,$FF
        sta A_L
        lda TOP_H
        adc #$00
        sta A_H
        lda #$00
        sta EXPR_IS_S
        jmp UINT16_TO_F

FN_HIMEM:
        lda HIMEM_L
        sta A_L
        lda HIMEM_H
        sta A_H
        lda #$00
        sta EXPR_IS_S
        jmp UINT16_TO_F

FN_POS:
        lda VIC_CUR_X
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

FN_VPOS:
        lda VIC_CUR_Y
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

FN_MODE:
        lda MOS_MODE
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

FN_TRUE:
        lda #$00
        sta EXPR_IS_S
        lda #<FP_C_MONE
        ldx #>FP_C_MONE
        jmp FP_LOAD_FAC

FN_FALSE:
        lda #$00
        sta EXPR_IS_S
        jmp FP_ZERO

FN_LEN:
        lda #'('
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !fln_r+
        jsr EVAL_STR
        lda ERR_FLAG
        bne !fln_r+
        lda #')'
        jsr EXPECT_CHAR
        lda STR_LEN
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F
!fln_r: rts

FN_ASC:
        lda #'('
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !fln_r-
        jsr EVAL_STR
        lda ERR_FLAG
        bne !fln_r-
        lda #')'
        jsr EXPECT_CHAR
        lda STRBUF
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

FN_VAL:
        lda #'('
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !fln_r-
        jsr EVAL_STR
        lda ERR_FLAG
        bne !fln_r-
        lda #')'
        jsr EXPECT_CHAR
        // Temporarily point IP at STRBUF and parse full FP32 number/expression!
        lda IP_L
        pha
        lda IP_H
        pha
        lda #<STRBUF
        sta IP_L
        lda #>STRBUF
        sta IP_H
        jsr EVAL_NUM
        pla
        sta IP_H
        pla
        sta IP_L
        lda #$00
        sta EXPR_IS_S
        rts

FN_CHRS:
        jsr EVAL_PAREN_INT
        lda ERR_FLAG
        bne !fln_r-
        lda A_L
        sta STRBUF
        lda #$00
        sta STRBUF+1
        lda #$01
        sta STR_LEN
        sta EXPR_IS_S
        rts

FN_STRS:
        jsr EVAL_PAREN_NUM
        lda ERR_FLAG
        bne !fln_r-
        jsr F_TO_STR
        lda #$01
        sta EXPR_IS_S
        rts

// LEFT$(s$, n)
FN_LEFTS:
        lda #'('
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !fsr_r+
        jsr EVAL_STR
        lda ERR_FLAG
        bne !fsr_r+
        // Save STRBUF -> STRBUF2
        ldx #$00
!fls_c: lda STRBUF,x
        sta STRBUF2,x
        beq !fls_n+
        inx
        jmp !fls_c-
!fls_n: txa
        pha                     // save len
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_INT
        lda #')'
        jsr EXPECT_CHAR
        pla
        sta TMP1                // original len
        lda ERR_FLAG
        bne !fsr_r+
        lda A_H
        bmi !fls_z+
        bne !fls_all+
        lda A_L
        cmp TMP1
        bcc !fls_cut+
!fls_all:
        lda TMP1
!fls_cut:
        tax
        lda #$00
        sta STRBUF2,x
        stx STR_LEN
        // Copy back to STRBUF
        ldx #$00
!fls_b: lda STRBUF2,x
        sta STRBUF,x
        beq !fls_ok+
        inx
        jmp !fls_b-
!fls_z: lda #$00
        sta STRBUF
        sta STR_LEN
!fls_ok:
        lda #$01
        sta EXPR_IS_S
!fsr_r: rts

// RIGHT$(s$, n)
FN_RIGHTS:
        lda #'('
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !fsr_r-
        jsr EVAL_STR
        lda ERR_FLAG
        bne !fsr_r-
        ldx #$00
!frs_c: lda STRBUF,x
        sta STRBUF2,x
        beq !frs_n+
        inx
        jmp !frs_c-
!frs_n: txa
        pha
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_INT
        lda #')'
        jsr EXPECT_CHAR
        pla
        sta TMP1                // orig len
        lda ERR_FLAG
        bne !fsr_r-
        lda A_H
        bmi !fls_z-
        bne !frs_0+
        lda TMP1
        sec
        sbc A_L
        bcs !frs_cp+
!frs_0: lda #$00
!frs_cp:
        tax                     // start index
        ldy #$00
!frs_l: lda STRBUF2,x
        sta STRBUF,y
        beq !frs_d+
        inx
        iny
        jmp !frs_l-
!frs_d: sty STR_LEN
        lda #$01
        sta EXPR_IS_S
        rts

// MID$(s$, start [, len])
FN_MIDS:
        lda #'('
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !fsr_r-
        jsr EVAL_STR
        lda ERR_FLAG
        bne !fsr_r-
        ldx #$00
!fms_c: lda STRBUF,x
        sta STRBUF2,x
        beq !fms_n+
        inx
        jmp !fms_c-
!fms_n: txa
        pha                     // orig len
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_INT
        lda A_L
        pha                     // start (1-based)
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !fms_all+
        jsr INC_IP
        jsr EVAL_INT
        lda A_L
        jmp !fms_cl+
!fms_all:
        lda #62
!fms_cl:
        pha                     // count
        lda #')'
        jsr EXPECT_CHAR
        pla
        sta TMP2                // count
        pla
        sta TMP3                // start (1-based)
        pla
        sta TMP1                // orig len
        lda ERR_FLAG
        bne !fms_r+
        lda TMP3
        beq !fms_z+
        sec
        sbc #$01
        cmp TMP1
        bcs !fms_z+
        tax
        ldy #$00
!fms_l: cpy TMP2
        beq !fms_e+
        lda STRBUF2,x
        beq !fms_e+
        sta STRBUF,y
        inx
        iny
        jmp !fms_l-
!fms_e: lda #$00
        sta STRBUF,y
        sty STR_LEN
        lda #$01
        sta EXPR_IS_S
!fms_r: rts
!fms_z: lda #$00
        sta STRBUF
        sta STR_LEN
        lda #$01
        sta EXPR_IS_S
        rts

// ERR: last BBC BASIC error number
FN_ERR:
        lda ERR_NUM
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

// ERL: line number of last BBC BASIC error
FN_ERL:
        lda ERR_LINE_L
        sta A_L
        lda ERR_LINE_H
        sta A_H
        lda #$00
        sta EXPR_IS_S
        jmp UINT16_TO_F

// LOMEM: start of variable/heap area (TOP + 2)
FN_LOMEM:
        jmp FN_TOP

// COUNT: characters printed since last CR / CLS
FN_COUNT:
        lda PR_COUNT
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

// GET$: blocking single-character read -> 1-char string
FN_GETS:
        jsr OSRDCH
        sta STRBUF
        lda #$00
        sta STRBUF+1
        lda #$01
        sta STR_LEN
        sta EXPR_IS_S
        rts

// INKEY$(n): non-blocking single-character scan -> 1-char string or ""
FN_INKEYS:
        jsr EVAL_PAREN_INT
        lda ERR_FLAG
        bne !fiks_r+
        lda #129
        ldx #$00
        ldy #$00
        jsr OSBYTE
        bcs !fiks_emp+
        stx STRBUF
        lda #$00
        sta STRBUF+1
        lda #$01
        sta STR_LEN
        sta EXPR_IS_S
!fiks_r:
        rts
!fiks_emp:
        lda #$00
        sta STRBUF
        sta STR_LEN
        lda #$01
        sta EXPR_IS_S
        rts

// STRING$(n, s$): repeat s$ n times (clamped to 62 chars)
FN_STRINGS:
        lda #'('
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !fiks_r-
        jsr EVAL_INT            // repeat count
        lda ERR_FLAG
        bne !fiks_r-
        lda A_H
        bmi !fst_zcnt+
        bne !fst_cap+
        lda A_L
        jmp !fst_sv+
!fst_cap:
        lda #62
        jmp !fst_sv+
!fst_zcnt:
        lda #$00
!fst_sv:
        pha                     // Push count (0..62)
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_STR
        lda ERR_FLAG
        beq !fst_cl+
        pla
        rts
!fst_cl:
        lda #')'
        jsr EXPECT_CHAR
        pla
        sta TMP1                // repeat count
        lda ERR_FLAG
        bne !fiks_r-
        // Copy pattern STRBUF -> STRBUF2
        ldx #$00
!fst_cp:
        lda STRBUF,x
        sta STRBUF2,x
        beq !fst_go+
        inx
        jmp !fst_cp-
!fst_go:
        ldx #$00                // dest index in STRBUF
        lda TMP1
        beq !fst_done+
!fst_rl:
        ldy #$00
!fst_il:
        lda STRBUF2,y
        beq !fst_nxt+
        cpx #62
        bcs !fst_done+
        sta STRBUF,x
        inx
        iny
        jmp !fst_il-
!fst_nxt:
        dec TMP1
        bne !fst_rl-
!fst_done:
        lda #$00
        sta STRBUF,x
        stx STR_LEN
        lda #$01
        sta EXPR_IS_S
        rts

// INSTR(a$, b$ [, start]): 1-based position of b$ in a$, or 0 if not found
FN_INSTR:
        lda #'('
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !fin_r+
        jsr EVAL_STR
        lda ERR_FLAG
        bne !fin_r+
        // Copy haystack a$ -> EVALBUF (up to 62 chars)
        ldx #$00
!fin_c1:
        lda STRBUF,x
        sta EVALBUF,x
        beq !fin_c1d+
        inx
        jmp !fin_c1-
!fin_c1d:
        txa
        pha                     // Push len(a$)
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_STR
        lda ERR_FLAG
        beq !fin_c2+
        pla
!fin_r: rts
!fin_c2:
        // Copy needle b$ -> STRBUF2
        ldx #$00
!fin_c2l:
        lda STRBUF,x
        sta STRBUF2,x
        beq !fin_c2d+
        inx
        jmp !fin_c2l-
!fin_c2d:
        // Optional 3rd arg: 1-based start
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !fin_s1+
        jsr INC_IP
        jsr EVAL_INT
        lda ERR_FLAG
        beq !fin_sg+
        pla
        rts
!fin_sg:
        lda A_H
        bmi !fin_s1+
        bne !fin_nfpop+
        lda A_L
        bne !fin_cl+
!fin_s1:
        lda #$01
!fin_cl:
        pha                     // Push 1-based start
        lda #')'
        jsr EXPECT_CHAR
        pla
        sta TMP1                // 1-based start
        pla
        sta TMP2                // len(a$)
        lda ERR_FLAG
        bne !fin_r-

        // Empty needle -> returns start if start <= len(a$)+1, else 0
        lda STRBUF2
        bne !fin_srch+
        lda TMP1
        sec
        sbc #$01
        cmp TMP2
        beq !fin_retst+
        bcs !fin_zero+
!fin_retst:
        lda TMP1
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

!fin_srch:
        dec TMP1                // Convert to 0-based index i
!fin_ol:
        ldx TMP1
        cpx TMP2
        bcs !fin_zero+
        ldy #$00
!fin_il:
        lda STRBUF2,y
        beq !fin_hit+           // Reached end of needle -> match at TMP1 + 1!
        cmp EVALBUF,x
        bne !fin_no+
        inx
        iny
        jmp !fin_il-
!fin_no:
        inc TMP1
        jmp !fin_ol-

!fin_hit:
        lda TMP1
        clc
        adc #$01
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F
!fin_nfpop:
        lda #')'
        jsr EXPECT_CHAR
        pla
!fin_zero:
        lda #$00
        sta EXPR_IS_S
        jmp FP_ZERO

// EVAL(s$): dynamically tokenize & evaluate any BBC BASIC expression string!
FN_EVAL:
        lda #'('
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !fev_r+
        jsr EVAL_STR
        lda ERR_FLAG
        bne !fev_r+
        lda #')'
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !fev_r+
        // Copy expression string STRBUF -> EVALBUF
        ldx #$00
!fev_cp:
        lda STRBUF,x
        sta EVALBUF,x
        beq !fev_go+
        inx
        jmp !fev_cp-
!fev_go:
        // Save caller IP on stack, tokenize EVALBUF in place, evaluate, restore IP!
        lda IP_L
        pha
        lda IP_H
        pha
        lda #<EVALBUF
        sta IP_L
        lda #>EVALBUF
        sta IP_H
        jsr TOKENIZE_TO_EVAL
        jsr EVAL_EXPR
        pla
        sta IP_H
        pla
        sta IP_L
!fev_r: rts

// USR(addr): call 6502 machine code with A=A%, X=X%, Y=Y%, C=C% bit 0; returns A + 256*X!
FN_USR:
        jsr EVAL_PAREN_INT
        lda ERR_FLAG
        bne !fev_r-
        lda A_L
        sta PTR_L
        lda A_H
        sta PTR_H
        // Preload Carry from C%, Y from Y%, X from X%, A from A%
        lda RES_INTS+4          // C% lo
        lsr
        ldy RES_INTS+48         // Y% lo
        ldx RES_INTS+46         // X% lo
        lda RES_INTS+0          // A% lo
        jsr CALL_PTR
        sta A_L
        stx A_H
        lda #$00
        sta EXPR_IS_S
        jmp INT16_TO_F

// ============================================================================
// BBC BASIC II STATEMENTS
// ============================================================================

// Assignment: [LET] var = expr | arr(i[,j]) = expr | ?addr / !addr / $addr / var?off / var!off | TIME = expr
STMT_LET:
DO_ASSIGN:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'?'
        beq !as_byte+
        cmp #'!'
        beq !as_word+
        cmp #'$'
        beq !as_saddr+
        cmp #TOK_TIME
        beq !as_time+
        cmp #TOK_PTR
        bne !as_var0+
        jmp DO_ASSIGN_PTR
!as_var0:

        // Read variable / array name
        jsr READ_WORD
        lda TOK_LEN
        beq !as_syn+
        jmp !as_chkpost+
!as_syn:
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR

!as_time:
        // Special pseudo-variable: TIME = expr
        jsr INC_IP
        lda #'='
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !as_r+
        jsr EVAL_INT
        lda ERR_FLAG
        bne !as_r+
        sei
        lda A_L
        sta OS_TIME
        lda A_H
        sta OS_TIME+1
        lda #$00
        sta OS_TIME+2
        sta OS_TIME+3
        cli
!as_r:  rts

!as_byte:
        jsr INC_IP
        jsr EVAL_UNARY
        lda ERR_FLAG
        bne !as_r-
        jsr F_TO_INT16
        lda #$01
        sta LVAL_TYPE
        lda A_L
        sta LVAL_L
        lda A_H
        sta LVAL_H
        jmp !as_eq+

!as_word:
        jsr INC_IP
        jsr EVAL_UNARY
        lda ERR_FLAG
        bne !as_r-
        jsr F_TO_INT16
        lda #$02
        sta LVAL_TYPE
        lda A_L
        sta LVAL_L
        lda A_H
        sta LVAL_H
        jmp !as_eq+

!as_saddr:
        // $addr = str$ (writes CR-terminated string to RAM!)
        jsr INC_IP
        jsr EVAL_UNARY
        lda ERR_FLAG
        bne !as_r-
        jsr F_TO_INT16
        lda #$04
        sta LVAL_TYPE
        lda A_L
        sta LVAL_L
        lda A_H
        sta LVAL_H
        jmp !as_eq+

!as_chkpost:
        // Check for array element A(i[,j]), or offset indirection P%?off / P%!off
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'('
        beq !as_arr+
        cmp #'?'
        beq !as_offb+
        cmp #'!'
        beq !as_offw+
        jmp !as_var+

!as_arr:
        jsr RESOLVE_ARRAY_ELEM
        lda ERR_FLAG
        bne !as_r-
        lda PTR_L
        sta LVAL_L
        lda PTR_H
        sta LVAL_H
        bcs !as_arr_s+
        lda TMP2
        bne !as_arr_i16+
        lda #$00                // 0 = 4-byte FP32 array slot
        sta LVAL_TYPE
        jmp !as_eq+
!as_arr_i16:
        lda #$06                // 6 = 2-byte int16 array slot
        sta LVAL_TYPE
        jmp !as_eq+
!as_arr_s:
        lda #$05                // 5 = 32-byte string array slot
        sta LVAL_TYPE
        jmp !as_eq+

!as_offb:
        lda #$01
        pha                     // LVAL_TYPE = 1 (byte)
        jmp !as_off+
!as_offw:
        lda #$02
        pha                     // LVAL_TYPE = 2 (word)
!as_off:
        jsr INC_IP
        jsr INTVAR_FIND
        bcs !as_ob1+
        lda #$00
        pha
        pha
        jmp !as_ob2+
!as_ob1:
        jsr VAR_LOAD_FAC
        jsr F_TO_INT16
        lda A_L
        pha
        lda A_H
        pha
!as_ob2:
        jsr EVAL_UNARY          // offset -> FAC
        lda ERR_FLAG
        beq !as_ob2ok+
        pla
        pla
        pla
        rts
!as_ob2ok:
        jsr F_TO_INT16
        pla
        sta B_H
        pla
        sta B_L
        pla
        sta LVAL_TYPE
        lda B_L
        clc
        adc A_L
        sta LVAL_L
        lda B_H
        adc A_H
        sta LVAL_H
        jmp !as_eq+

!as_var:
        jsr TOK_IS_STR
        beq !as_str+
        jsr INTVAR_GET_OR_CREATE
        lda ERR_FLAG
        bne !as_r2+
        lda PTR_L
        sta LVAL_L
        lda PTR_H
        sta LVAL_H
        lda TMP2
        bne !as_res_i+
        jsr TOK_IS_INT
        beq !as_tr_f+
        lda #$00                // 0 = 4-byte FP32 variable
        sta LVAL_TYPE
        jmp !as_eq+
!as_tr_f:
        lda #$07                // 7 = named % variable (truncate FP32!)
        sta LVAL_TYPE
        jmp !as_eq+
!as_res_i:
        lda #$06                // 6 = 2-byte resident integer A%..Z%
        sta LVAL_TYPE
        jmp !as_eq+

!as_str:
        jsr STRVAR_FIND_OR_CREATE
        lda ERR_FLAG
        bne !as_r2+
        lda #$03
        sta LVAL_TYPE
        lda PTR_L
        sta LVAL_L
        lda PTR_H
        sta LVAL_H
        jmp !as_eq+
!as_r2: rts

!as_eq:
        lda LVAL_TYPE
        pha
        lda LVAL_L
        pha
        lda LVAL_H
        pha
        lda #'='
        jsr EXPECT_CHAR
        lda ERR_FLAG
        beq !as_ev+
        jmp !as_poperr+
!as_ev:
        jsr EVAL_EXPR
        lda ERR_FLAG
        beq !as_pop+
        jmp !as_poperr+
!as_pop:
        pla
        sta PTR_H
        pla
        sta PTR_L
        pla
        cmp #$03
        beq !as_st_str+
        cmp #$04
        beq !as_st_saddr+
        cmp #$05
        beq !as_st_arrs+
        // Numeric target: ensure expression was numeric
        ldx EXPR_IS_S
        beq !as_numok+
        jmp !as_typeerr+
!as_numok:
        cmp #$00
        beq !as_st_fp+
        cmp #$07
        beq !as_st_fpt+
        cmp #$01
        beq !as_st_b+
        // 2-byte integer (6 = resident A%..Z% / % array, or 2 = !addr word POKE)
        jsr F_TO_INT16
        ldy #$00
        lda A_L
        sta (PTR_L),y
        iny
        lda A_H
        sta (PTR_L),y
        rts
!as_st_fpt:
        jsr F_TRUNC
!as_st_fp:
        lda PTR_L
        ldx PTR_H
        jmp FP_STORE_FAC
!as_st_b:
        jsr F_TO_INT16
        ldy #$00
        lda A_L
        sta (PTR_L),y
        rts
!as_st_saddr:
        // $addr = str$: write string bytes terminated by CR ($0D) (authentic BBC!)
        ldx EXPR_IS_S
        beq !as_typeerr+
        ldy #$00
!as_sac:
        lda STRBUF,y
        beq !as_sacr+
        sta (PTR_L),y
        iny
        cpy #62
        bcc !as_sac-
!as_sacr:
        lda #$0d
        sta (PTR_L),y
        rts
!as_st_arrs:
        // String array slot (max 31 chars + NUL)
        ldx EXPR_IS_S
        beq !as_typeerr+
        ldy #$00
!as_arc:
        lda STRBUF,y
        sta (PTR_L),y
        beq !as_sdone+
        iny
        cpy #31
        bcc !as_arc-
        lda #$00
        sta (PTR_L),y
        rts
!as_st_str:
        ldx EXPR_IS_S
        beq !as_typeerr+
        ldy #$00
!as_scp:
        lda STRBUF,y
        sta (PTR_L),y
        beq !as_sdone+
        iny
        cpy #51
        bcc !as_scp-
        lda #$00
        sta (PTR_L),y
!as_sdone:
        rts
!as_poperr:
        pla
        pla
        pla
        rts
!as_typeerr:
        lda #<STR_ERR_TYPE
        ldx #>STR_ERR_TYPE
        jmp RAISE_ERR

// PRINT: supports ; , ' (newline), ~ (hex!), TAB(x) / TAB(x,y), SPC(n), strings & ints
// Also handles PRINT#ch, expr [, expr ...] for sequential tape files!
STMT_PRINT:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'#'
        bne !pr_scr+
        jsr INC_IP
        jmp STMT_PRINT_FILE
!pr_scr:
        lda #$00
        sta PRINT_HEX
        lda #$01
        sta PRINT_NL
!pr_lp:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !pr_ej+
        cmp #':'
        beq !pr_ej+
        cmp #TOK_ELSE
        bne !pr_ce+
!pr_ej: jmp !pr_end+
!pr_ce:
        cmp #';'
        beq !pr_semi+
        cmp #','
        beq !pr_comma+
        cmp #'~'
        beq !pr_hex+
        cmp #$27                // ' = newline in BBC BASIC PRINT!
        beq !pr_apos+
        cmp #TOK_TAB
        beq !pr_tabj+
        cmp #TOK_SPC
        beq !pr_spcj+
        jmp !pr_ev+

!pr_tabj:
        jsr INC_IP
        jmp !pr_tab+
!pr_spcj:
        jsr INC_IP
        jmp !pr_spc+

!pr_ev:
        // Evaluate expression and print it
        lda #$01
        sta PRINT_NL
        jsr EVAL_EXPR
        lda ERR_FLAG
        beq !pr_ok+
        rts
!pr_ok:
        lda EXPR_IS_S
        bne !pr_outstr+
        lda PRINT_HEX
        bne !pr_outhex+
        jsr F_TO_STR
        jmp !pr_outstr+
!pr_outhex:
        jsr F_TO_INT16
        jsr PRINT_HEX16
        jmp !pr_lp-
!pr_outstr:
        lda #<STRBUF
        ldx #>STRBUF
        jsr PRINT_STR
        jmp !pr_lp-

!pr_semi:
        jsr INC_IP
        lda #$00
        sta PRINT_NL
        sta PRINT_HEX
        jmp !pr_lp-
!pr_comma:
        jsr INC_IP
        lda #$00
        sta PRINT_NL
        sta PRINT_HEX
        lda #$09                // Tab stop
        jsr OSWRCH
        jmp !pr_lp-
!pr_hex:
        jsr INC_IP
        lda #$01
        sta PRINT_HEX
        jmp !pr_lp-
!pr_apos:
        jsr INC_IP
        jsr OSNEWL
        lda #$00
        sta PRINT_NL
        jmp !pr_lp-
!pr_tab:
        lda #'('
        jsr EXPECT_CHAR
        jsr EVAL_INT
        lda ERR_FLAG
        bne !pr_ret+
        lda A_L
        pha                     // X
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        beq !pr_tabxy+
        lda #')'
        jsr EXPECT_CHAR
        pla
        // TAB(x): space out to column X
        sta TMP1
!pt_sp: lda VIC_CUR_X
        cmp TMP1
        bcc !pt_go+
        jmp !pr_lp-
!pt_go:
        lda #' '
        jsr OSWRCH
        jmp !pt_sp-
!pr_tabxy:
        jsr INC_IP
        jsr EVAL_INT
        lda #')'
        jsr EXPECT_CHAR
        pla
        tax                     // X col
        ldy A_L                 // Y row
        lda ERR_FLAG
        bne !pr_ret+
        // Emit BBC VDU 31, X, Y!
        lda #31
        jsr OSWRCH
        txa
        jsr OSWRCH
        tya
        jsr OSWRCH
        lda #$00
        sta PRINT_NL
        jmp !pr_lp-

!pr_spc:
        jsr EVAL_PAREN_INT
        lda ERR_FLAG
        bne !pr_ret+
        ldx A_L
        bne !ps_sp+
        jmp !pr_lp-
!ps_sp: lda #' '
        jsr OSWRCH
        dex
        bne !ps_sp-
        lda #$00
        sta PRINT_NL
        jmp !pr_lp-

!pr_end:
        lda PRINT_NL
        beq !pr_ret+
        jmp OSNEWL
!pr_ret:
        rts

// INPUT ["prompt" [;|,]] var   (and INPUT#ch, var [, var ...] for tape files!)
!in_r0: rts
STMT_INPUT:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'#'
        bne !in_scr+
        jsr INC_IP
        jmp STMT_INPUT_FILE
!in_scr:
        cmp #'"'
        bne !in_q+
        jsr EVAL_STR
        lda ERR_FLAG
        bne !in_r0-
        lda #<STRBUF
        ldx #>STRBUF
        jsr PRINT_STR
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #';'
        beq !in_sc+
        cmp #','
        bne !in_var+
        jsr INC_IP
        jmp !in_var+
!in_sc: jsr INC_IP
!in_q:  lda #'?'
        jsr OSWRCH
        lda #' '
        jsr OSWRCH
!in_var:
        jsr READ_WORD
        lda TOK_LEN
        bne !in_go+
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR
!in_go:
        // Resolve scalar or array element target FIRST (while IP is intact!)
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'('
        beq !in_arr+
        jsr TOK_IS_STR
        beq !in_strv+
        jsr INTVAR_GET_OR_CREATE
        lda TMP2
        bne !in_ri16+
        lda #$00                // 0 = 4-byte FP32 target
        sta LVAL_TYPE
        jmp !in_gotp+
!in_ri16:
        lda #$03                // 3 = 2-byte resident int16 target
        sta LVAL_TYPE
        jmp !in_gotp+
!in_strv:
        jsr STRVAR_FIND_OR_CREATE
        lda #$01                // 1 = string target (51 B)
        sta LVAL_TYPE
        jmp !in_gotp+
!in_arr:
        jsr RESOLVE_ARRAY_ELEM
        lda ERR_FLAG
        bne !in_r+
        bcs !in_arrs+
        lda TMP2
        bne !in_ri16-
        lda #$00                // 0 = 4-byte FP32 array element
        sta LVAL_TYPE
        jmp !in_gotp+
!in_arrs:
        lda #$02                // 2 = string array element (31 B)
        sta LVAL_TYPE
!in_gotp:
        lda ERR_FLAG
        bne !in_r+
        // Save IP, target ptr, and LVAL_TYPE while reading keyboard line into LINEBUF
        lda IP_L
        pha
        lda IP_H
        pha
        lda PTR_L
        pha
        lda PTR_H
        pha
        lda LVAL_TYPE
        pha
        jsr BASIC_READLINE
        bcs !in_esc2+
        pla
        sta LVAL_TYPE
        cmp #$01
        beq !in_dostr+
        cmp #$02
        beq !in_dostr+
        // Numeric input: tokenize & evaluate full FP32 expression in LINEBUF
        lda #<LINEBUF
        sta IP_L
        lda #>LINEBUF
        sta IP_H
        jsr TOKENIZE_LINE
        jsr EVAL_NUM
        pla
        sta PTR_H
        pla
        sta PTR_L
        pla
        sta IP_H
        pla
        sta IP_L
        lda ERR_FLAG
        bne !in_r+
        lda LVAL_TYPE
        bne !in_wri16+
        lda PTR_L
        ldx PTR_H
        jmp FP_STORE_FAC
!in_wri16:
        jsr F_TO_INT16
        ldy #$00
        lda A_L
        sta (PTR_L),y
        iny
        lda A_H
        sta (PTR_L),y
!in_r:  rts
!in_dostr:
        // String input (1 = 51 B scalar, 2 = 31 B array)
        pla
        sta PTR_H
        pla
        sta PTR_L
        pla
        sta IP_H
        pla
        sta IP_L
        lda LVAL_TYPE
        cmp #$02
        beq !in_s31+
        lda #51
        jmp !in_scp+
!in_s31:
        lda #31
!in_scp:
        sta TMP1
        ldy #$00
!in_sc2:
        lda LINEBUF,y
        sta (PTR_L),y
        beq !in_r-
        iny
        cpy TMP1
        bcc !in_sc2-
        lda #$00
        sta (PTR_L),y
        rts
!in_esc2:
        pla                     // Discard LVAL_TYPE before falling into !in_esc
!in_esc:
        pla
        pla
        pla
        sta IP_H
        pla
        sta IP_L
        lda #$01
        sta ERR_FLAG
        lda #$00
        sta RUN_MODE
        lda #<STR_ESCAPE
        ldx #>STR_ESCAPE
        jmp PRINT_STR

// IF cond [THEN] stmt [ELSE stmt]  (supports IF cond THEN linenum!)
STMT_IF:
        jsr EVAL_NUM
        lda ERR_FLAG
        beq !if_ok+
        rts
!if_ok:
        lda FAC_EXP             // 0 = false, nonzero = true!
        pha                     // Save truthiness (0=false, !=0=true)
        // Optional THEN token
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_THEN
        bne !if_nth+
        jsr INC_IP
!if_nth:
        pla
        beq !if_false+

        // TRUE branch: check if target is a line number (GOTO)
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'0'
        bcc !if_stmt+
        cmp #('9' + 1)
        bcs !if_stmt+
        jmp STMT_GOTO
!if_stmt:
        // Execute statements until TOK_ELSE or end of line
        jsr EXEC_LINE
        lda JUMPED
        bne !if_done+           // Don't skip destination line if TRUE branch jumped!
        // Skip any trailing ELSE clause on this line!
        jmp SKIP_TO_EOL

!if_false:
        // Scan forward on current line for TOK_ELSE (respecting quotes & REM)
!if_scan:
        ldy #$00
        lda (IP_L),y
        beq !if_done+
        cmp #TOK_REM
        beq !if_done+
        cmp #'"'
        beq !if_skq+
        cmp #TOK_ELSE
        beq !if_got_else+
        jsr INC_IP
        jmp !if_scan-
!if_skq:
        jsr INC_IP
!if_ql: ldy #$00
        lda (IP_L),y
        beq !if_done+
        jsr INC_IP
        cmp #'"'
        bne !if_ql-
        jmp !if_scan-
!if_got_else:
        jsr INC_IP              // Consume TOK_ELSE
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'0'
        bcc !if_estmt+
        cmp #('9' + 1)
        bcs !if_estmt+
        jmp STMT_GOTO
!if_estmt:
        jmp EXEC_LINE
!if_done:
        rts

SKIP_TO_EOL:
        ldy #$00
!ste_l: lda (IP_L),y
        beq !ste_r+
        jsr INC_IP
        jmp !ste_l-
!ste_r: rts

// GOTO line
STMT_GOTO:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !gt_r+
        jsr FIND_LINE
        bcc !gt_err+
        lda PTR_L
        sta CURLIN_L
        clc
        adc #$04
        sta IP_L
        lda PTR_H
        sta CURLIN_H
        adc #$00
        sta IP_H
        lda #$01
        sta JUMPED
        sta RUN_MODE
!gt_r:  rts
!gt_err:
        ldy #41                 // BBC Error 41: No such line
        lda #<STR_ERR_NOLINE
        ldx #>STR_ERR_NOLINE
        jmp RAISE_ERR_CODE

// GOSUB line
STMT_GOSUB:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !gt_r-
        lda GOSUB_SP
        cmp #MAX_GOSUB
        bcc !gs_ok+
        lda #<STR_ERR_STACK
        ldx #>STR_ERR_STACK
        jmp RAISE_ERR
!gs_ok:
        asl
        asl
        asl
        tax
        lda IP_L
        sta GOSUB_STK+0,x
        lda IP_H
        sta GOSUB_STK+1,x
        lda CURLIN_L
        sta GOSUB_STK+2,x
        lda CURLIN_H
        sta GOSUB_STK+3,x
        inc GOSUB_SP
        jsr FIND_LINE
        bcc !gt_err-
        lda PTR_L
        sta CURLIN_L
        clc
        adc #$04
        sta IP_L
        lda PTR_H
        sta CURLIN_H
        adc #$00
        sta IP_H
        lda #$01
        sta JUMPED
        rts

// RETURN
STMT_RETURN:
        lda GOSUB_SP
        bne !ret_ok+
        lda #<STR_ERR_RET
        ldx #>STR_ERR_RET
        jmp RAISE_ERR
!ret_ok:
        dec GOSUB_SP
        lda GOSUB_SP
        asl
        asl
        asl
        tax
        lda GOSUB_STK+0,x
        sta IP_L
        lda GOSUB_STK+1,x
        sta IP_H
        lda GOSUB_STK+2,x
        sta CURLIN_L
        lda GOSUB_STK+3,x
        sta CURLIN_H
        rts

// FOR var = start TO limit [STEP step]  (Full FP32 + Resident Integer A%..Z%!)
// FOR_STACK frame (16 B): +0..1 var_ptr, +2..5 limit (FP32), +6..9 step (FP32),
//                         +10..11 body_ip, +12..13 body_line, +14 var_kind (0=FP32,1=int16)
STMT_FOR:
        jsr READ_WORD
        lda TOK_LEN
        bne !for_v+
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR
!for_v:
        jsr INTVAR_GET_OR_CREATE
        lda ERR_FLAG
        beq !for_eq+
        rts
!for_eq:
        lda TMP2
        pha                     // var_kind (0=FP32, 1=int16)
        lda PTR_L
        pha                     // var_ptr lo
        lda PTR_H
        pha                     // var_ptr hi
        lda #'='
        jsr EXPECT_CHAR
        jsr EVAL_NUM            // start -> FAC
        lda ERR_FLAG
        bne !for_e3+
        jsr FP_PUSH             // FP_STK: start
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_TO
        beq !for_lim+
        dec FP_SP
        pla
        pla
        pla
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR
!for_e3:
        pla
        pla
        pla
        rts
!for_lim:
        jsr INC_IP              // Consume TOK_TO
        jsr EVAL_NUM            // limit -> FAC
        lda ERR_FLAG
        bne !for_e3s1+
        jsr FP_PUSH             // FP_STK: limit, start
        // Optional TOK_STEP (default = 1.0)
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_STEP
        beq !for_st+
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jsr FP_LOAD_FAC
        jmp !for_push+
!for_st:
        jsr INC_IP              // Consume TOK_STEP
        jsr EVAL_NUM
        lda ERR_FLAG
        beq !for_push+
        dec FP_SP
!for_e3s1:
        dec FP_SP
        jmp !for_e3-

!for_push:
        // FAC = step; FP_STK = [limit, start]; 6502 stack = [var_h, var_l, var_kind]
        lda FOR_SP
        cmp #MAX_FOR
        bcc !for_ok+
        dec FP_SP
        dec FP_SP
        pla
        pla
        pla
        lda #<STR_ERR_STACK
        ldx #>STR_ERR_STACK
        jmp RAISE_ERR
!for_ok:
        asl
        asl
        asl
        asl
        tax
        // Compute frame base pointer in PTR2 = FOR_STACK + X
        txa
        clc
        adc #<FOR_STACK
        sta PTR2_L
        lda #>FOR_STACK
        adc #$00
        sta PTR2_H

        // Store step (+6..9)
        lda PTR2_L
        clc
        adc #$06
        ldx PTR2_H
        jsr FP_STORE_FAC

        // Pop limit from FP_STK & store (+2..5)
        jsr FP_POP_FAC
        lda PTR2_L
        clc
        adc #$02
        ldx PTR2_H
        jsr FP_STORE_FAC

        // Pop var_ptr & var_kind from 6502 stack, store into frame (+0..1, +14)
        ldy #$01
        pla
        sta (PTR2_L),y          // var_ptr hi
        sta PTR_H
        dey
        pla
        sta (PTR2_L),y          // var_ptr lo
        sta PTR_L
        ldy #14
        pla
        sta (PTR2_L),y          // var_kind (0=FP32, 1=int16)
        sta TMP2

        // Pop start from FP_STK and initialize loop variable!
        jsr FP_POP_FAC
        lda TMP2
        bne !for_i16+
        lda PTR_L
        ldx PTR_H
        jsr FP_STORE_FAC
        jmp !for_svip+
!for_i16:
        jsr F_TO_INT16
        ldy #$00
        lda A_L
        sta (PTR_L),y
        iny
        lda A_H
        sta (PTR_L),y

!for_svip:
        // Save loop body resume IP (+10..11) & CURLIN (+12..13)
        ldy #10
        lda IP_L
        sta (PTR2_L),y
        iny
        lda IP_H
        sta (PTR2_L),y
        iny
        lda CURLIN_L
        sta (PTR2_L),y
        iny
        lda CURLIN_H
        sta (PTR2_L),y
        inc FOR_SP
!for_r: rts

// NEXT [var]  (Full FP32 + Resident Integer!)
STMT_NEXT:
        // Consume optional variable name
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        jsr IS_IDENT_CH
        bcc !nxt_go+
        jsr READ_WORD
!nxt_go:
        lda FOR_SP
        bne !nxt_ok+
        lda #<STR_ERR_NEXT
        ldx #>STR_ERR_NEXT
        jmp RAISE_ERR
!nxt_ok:
        sec
        sbc #$01
        asl
        asl
        asl
        asl
        clc
        adc #<FOR_STACK
        sta PTR2_L
        lda #>FOR_STACK
        adc #$00
        sta PTR2_H

        // Load loop var into FAC
        ldy #$00
        lda (PTR2_L),y
        sta PTR_L
        iny
        lda (PTR2_L),y
        sta PTR_H
        ldy #14
        lda (PTR2_L),y
        sta TMP2                // var_kind
        jsr VAR_LOAD_FAC

        // Add step (+6..9) to FAC
        lda PTR2_L
        clc
        adc #$06
        ldx PTR2_H
        jsr FP_LOAD_ARG
        jsr FP_ADD

        // Store updated loop var back (FP32 or int16)
        lda TMP2
        bne !nxt_wi16+
        lda PTR_L
        ldx PTR_H
        jsr FP_STORE_FAC
        jmp !nxt_cmp+
!nxt_wi16:
        jsr F_TO_INT16
        ldy #$00
        lda A_L
        sta (PTR_L),y
        iny
        lda A_H
        sta (PTR_L),y

!nxt_cmp:
        // Compare ARG = limit (+2..5) vs FAC = new_var
        lda PTR2_L
        clc
        adc #$02
        ldx PTR2_H
        jsr FP_LOAD_ARG
        jsr FP_CMP              // A = $FF (limit<var), 0 (limit==var), 1 (limit>var)
        sta TMP1
        // Check sign bit of step (packed byte +7 bit 7)
        ldy #$07
        lda (PTR2_L),y
        bmi !nxt_neg+
        // Positive step: continue while var <= limit (i.e. limit >= var -> TMP1 >= 0)
        lda TMP1
        bmi !nxt_done+
        jmp !nxt_loop+
!nxt_neg:
        // Negative step: continue while var >= limit (i.e. limit <= var -> TMP1 <= 0)
        lda TMP1
        beq !nxt_loop+
        bpl !nxt_done+
!nxt_loop:
        ldy #10
        lda (PTR2_L),y
        sta IP_L
        iny
        lda (PTR2_L),y
        sta IP_H
        iny
        lda (PTR2_L),y
        sta CURLIN_L
        iny
        lda (PTR2_L),y
        sta CURLIN_H
        lda #$01
        sta JUMPED
        rts
!nxt_done:
        dec FOR_SP
        rts

// REPEAT
STMT_REPEAT:
        lda REP_SP
        cmp #MAX_REP
        bcc !rep_ok+
        lda #<STR_ERR_STACK
        ldx #>STR_ERR_STACK
        jmp RAISE_ERR
!rep_ok:
        asl
        asl
        asl
        tax
        lda IP_L
        sta REP_STACK+0,x
        lda IP_H
        sta REP_STACK+1,x
        lda CURLIN_L
        sta REP_STACK+2,x
        lda CURLIN_H
        sta REP_STACK+3,x
        inc REP_SP
        rts

// UNTIL cond
STMT_UNTIL:
        jsr EVAL_NUM
        lda ERR_FLAG
        beq !unt_ok+
        rts
!unt_ok:
        lda REP_SP
        bne !unt_has+
        lda #<STR_ERR_UNTIL
        ldx #>STR_ERR_UNTIL
        jmp RAISE_ERR
!unt_has:
        lda FAC_EXP             // 0 = false, nonzero = true!
        bne !unt_done+          // Condition true -> exit REPEAT loop
        lda REP_SP
        sec
        sbc #$01
        asl
        asl
        asl
        tax
        lda REP_STACK+0,x
        sta IP_L
        lda REP_STACK+1,x
        sta IP_H
        lda REP_STACK+2,x
        sta CURLIN_L
        lda REP_STACK+3,x
        sta CURLIN_H
        lda #$01
        sta JUMPED
        rts
!unt_done:
        dec REP_SP
        rts

// DEF PROCname[(p1,p2,...)] — skipped when encountered inline during normal execution
STMT_DEF:
        jmp SKIP_TO_EOL

// =expr inside DEF FN: evaluate return value & unwind inner RUN_LOOP!
STMT_FNRET:
        lda FN_DEPTH
        bne !fnr_ok+
        ldy #7                  // BBC Error 7: No FN
        lda #<STR_ERR_NOFN
        ldx #>STR_ERR_NOFN
        jmp RAISE_ERR_CODE
!fnr_ok:
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !fnr_r+
        lda #$01
        sta FN_RET
        sta JUMPED
!fnr_r: rts

// Call user-defined function: FNname[(arg1, arg2, ...)]
// Fully re-entrant: supports nested FNadd(FNsq(3), FNsq(4)) & deep recursion!
DO_CALL_FN:
        lda PROC_SP
        cmp #MAX_PROC
        bcc !cf_rd+
        lda #<STR_ERR_STACK
        ldx #>STR_ERR_STACK
        jmp RAISE_ERR
!cf_rd:
        jsr READ_WORD           // Function name (without FN prefix) in TOKBUF
        lda TOK_LEN
        bne !cf_find+
        ldy #29                 // BBC Error 29: No such FN
        lda #<STR_ERR_NOFN2
        ldx #>STR_ERR_NOFN2
        jmp RAISE_ERR_CODE

!cf_find:
        // Save caller IP & CURLIN on stack while scanning PAGE for DEF FN<TOKBUF>
        lda IP_L
        pha
        lda IP_H
        pha
        lda CURLIN_L
        pha
        lda CURLIN_H
        pha

        // Copy TOKBUF -> ARGBUF? No, scan using STRBUF2? Wait: STRBUF2 might be in use by + concat!
        // Instead copy TOKBUF (<=12 chars) right onto the 6502 stack? Even simpler:
        // Keep TOKBUF intact by comparing directly against (IP_L),y without calling READ_WORD!
        lda PAGE_L
        sta CURLIN_L
        lda PAGE_H
        sta CURLIN_H
!cf_sc:
        ldy #$01
        lda (CURLIN_L),y
        cmp #$ff
        beq !cf_nf+
        lda CURLIN_L
        clc
        adc #$04
        sta IP_L
        lda CURLIN_H
        adc #$00
        sta IP_H
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_DEF
        bne !cf_nxt+
        jsr INC_IP
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_FN
        bne !cf_nxt+
        jsr INC_IP
        // Direct case-insensitive compare (IP_L),y vs TOKBUF (preserves STRBUF/STRBUF2!)
        ldy #$00
!cf_cmp:
        lda TOKBUF,y
        beq !cf_cmpe+
        sta TMP1
        lda (IP_L),y
        jsr TO_UPPER
        cmp TMP1
        bne !cf_nxt+
        iny
        jmp !cf_cmp-
!cf_cmpe:
        // Ensure next char in DEF FNname is NOT an identifier char
        lda (IP_L),y
        jsr IS_IDENT_CH
        bcs !cf_nxt+
        // Matched! Advance IP past function name -> def_ip in IP_L/H, def_curlin in CURLIN_L/H!
        tya
        clc
        adc IP_L
        sta PTR_L
        lda IP_H
        adc #$00
        sta PTR_H
        lda CURLIN_L
        sta PTR2_L
        lda CURLIN_H
        sta PTR2_H
        jmp !cf_gotdef+

!cf_nxt:
        ldy #$03
        lda (CURLIN_L),y
        clc
        adc CURLIN_L
        sta CURLIN_L
        bcc !cf_sc-
        inc CURLIN_H
        jmp !cf_sc-

!cf_nf:
        pla
        sta CURLIN_H
        pla
        sta CURLIN_L
        pla
        sta IP_H
        pla
        sta IP_L
        ldy #29
        lda #<STR_ERR_NOFN2
        ldx #>STR_ERR_NOFN2
        jmp RAISE_ERR_CODE

!cf_gotdef:
        // Restore caller CURLIN & IP from stack, then push def_curlin (PTR2) & def_ip (PTR)!
        pla
        sta CURLIN_H
        pla
        sta CURLIN_L
        pla
        sta IP_H
        pla
        sta IP_L

        lda PTR2_L
        pha                     // def_curlin lo
        lda PTR2_H
        pha                     // def_curlin hi
        lda PTR_L
        pha                     // def_ip lo
        lda PTR_H
        pha                     // def_ip hi

        // Evaluate optional (arg1, arg2, ...) pushing each 4-byte FP32 onto FP_STK!
        lda #$00
        sta ARG_CNT
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'('
        bne !cf_pushframe+
        jsr INC_IP
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #')'
        beq !cf_acl0+
!cf_alp:
        lda ARG_CNT
        pha                     // Preserve our local ARG_CNT across recursive EVAL_NUM!
        jsr EVAL_NUM
        pla
        sta ARG_CNT
        lda ERR_FLAG
        beq !cf_aok+
        jmp !cf_argerr+
!cf_aok:
        jsr FP_PUSH             // Push 4-byte FP32 arg onto FP_STK!
        inc ARG_CNT
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !cf_acl+
        jsr INC_IP
        jmp !cf_alp-
!cf_acl0:
        jsr INC_IP
        jmp !cf_pushframe+
!cf_acl:
        lda #')'
        jsr EXPECT_CHAR
        lda ERR_FLAG
        beq !cf_pushframe+
        jmp !cf_argerr+

!cf_pushframe:
        // Pop ARG_CNT evaluated 4-byte FP32 args in reverse order into ARGBUF[0..ARG_CNT-1]
        lda ARG_CNT
        beq !cf_popdef+
        sta TMP4
!cf_pa: dec TMP4
        jsr FP_POP_FAC
        lda TMP4
        asl
        asl
        clc
        adc #<ARGBUF
        pha
        lda #>ARGBUF
        adc #$00
        tax
        pla
        jsr FP_STORE_FAC
        lda TMP4
        bne !cf_pa-

!cf_popdef:
        // Pop def_ip & def_curlin into PTR / PTR2
        pla
        sta PTR_H               // def_ip hi
        pla
        sta PTR_L               // def_ip lo
        pla
        sta PTR2_H              // def_curlin hi
        pla
        sta PTR2_L              // def_curlin lo

        // Push caller frame onto PROC_STACK[PROC_SP]
        lda PROC_SP
        asl
        asl
        asl
        asl
        tax
        lda IP_L
        sta PROC_STACK+0,x
        lda IP_H
        sta PROC_STACK+1,x
        lda CURLIN_L
        sta PROC_STACK+2,x
        lda CURLIN_H
        sta PROC_STACK+3,x
        lda VAR_CNT
        sta PROC_STACK+4,x
        lda FOR_SP
        sta PROC_STACK+5,x
        lda REP_SP
        sta PROC_STACK+6,x
        lda GOSUB_SP
        sta PROC_STACK+7,x
        lda RUN_MODE
        sta PROC_STACK+8,x
        lda LINENO_L
        sta PROC_STACK+9,x
        lda LINENO_H
        sta PROC_STACK+10,x
        inc PROC_SP
        inc FN_DEPTH

        // Switch execution context to DEF FN line & bind formal params from ARGBUF
        lda PTR2_L
        sta CURLIN_L
        lda PTR2_H
        sta CURLIN_H
        lda PTR_L
        sta IP_L
        lda PTR_H
        sta IP_H

        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'('
        bne !cf_body+
        jsr INC_IP
        lda #$00
        sta TMP4                // param index
!cf_blp:
        jsr READ_WORD
        lda TOK_LEN
        beq !cf_bcl+
        jsr INTVAR_PUSH
        lda ERR_FLAG
        beq !cf_bp1+
        jmp !cf_unwind+
!cf_bp1:
        lda TMP4
        cmp ARG_CNT
        bcs !cf_b0+
        asl
        asl
        tax
        ldy #$00
        lda ARGBUF+0,x
        sta (PTR_L),y
        iny
        lda ARGBUF+1,x
        sta (PTR_L),y
        iny
        lda ARGBUF+2,x
        sta (PTR_L),y
        iny
        lda ARGBUF+3,x
        sta (PTR_L),y
!cf_b0: inc TMP4
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !cf_bcl+
        jsr INC_IP
        jmp !cf_blp-
!cf_bcl:
        lda #')'
        jsr EXPECT_CHAR
        lda ERR_FLAG
        bne !cf_unwind+

!cf_body:
        // Enter function body: single-line '=expr' or ':stmt' or next line!
        lda #$00
        sta FN_RET
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'='
        beq !cf_inline+
        cmp #':'
        bne !cf_nxtln+
        jsr INC_IP
        jmp !cf_run+
!cf_inline:
        // Fast path for single-line DEF FNsq(X) = X*X! Update LINENO for accurate ERL!
        ldy #$01
        lda (CURLIN_L),y
        sta LINENO_H
        iny
        lda (CURLIN_L),y
        sta LINENO_L
        jsr INC_IP
        jsr STMT_FNRET
        jmp !cf_unwind+
!cf_nxtln:
        ldy #$03
        lda (CURLIN_L),y
        clc
        adc CURLIN_L
        sta CURLIN_L
        bcc !cf_s1+
        inc CURLIN_H
!cf_s1: lda CURLIN_L
        clc
        adc #$04
        sta IP_L
        lda CURLIN_H
        adc #$00
        sta IP_H
!cf_run:
        lda #$01
        sta RUN_MODE
        jsr RUN_LOOP

!cf_unwind:
        lda #$00
        sta FN_RET
        dec FN_DEPTH
        dec PROC_SP
        lda PROC_SP
        asl
        asl
        asl
        asl
        tax
        lda PROC_STACK+0,x
        sta IP_L
        lda PROC_STACK+1,x
        sta IP_H
        lda PROC_STACK+2,x
        sta CURLIN_L
        lda PROC_STACK+3,x
        sta CURLIN_H
        lda PROC_STACK+4,x
        sta VAR_CNT
        lda PROC_STACK+5,x
        sta FOR_SP
        lda PROC_STACK+6,x
        sta REP_SP
        lda PROC_STACK+7,x
        sta GOSUB_SP
        lda PROC_STACK+8,x
        sta RUN_MODE
        lda PROC_STACK+9,x
        sta LINENO_L
        lda PROC_STACK+10,x
        sta LINENO_H
        // Reset JUMPED so caller statement keeps evaluating its expression!
        lda #$00
        sta JUMPED
        rts

!cf_argerr:
        // Discard ARG_CNT pushed FP32 args from FP_STK + 4 def ptr bytes from 6502 stack!
        lda FP_SP
        sec
        sbc ARG_CNT
        sta FP_SP
        pla
        pla
        pla
        pla
        rts

// ----------------------------------------------------------------------------
// ON ERROR / ON x GOTO|GOSUB|PROC, REPORT, TRACE, LISTO, ERROR
// ----------------------------------------------------------------------------
STMT_ERROR:
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR

STMT_REPORT:
        lda ERR_MSG_L
        ldx ERR_MSG_H
        jmp PRINT_STR

STMT_TRACE:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_OFF
        beq !tr_off+
        cmp #TOK_ON
        beq !tr_on+
        jsr EVAL_INT
        lda ERR_FLAG
        bne !tr_r+
        lda A_L
        sta TRACE_LIML
        lda A_H
        sta TRACE_LIMH
!tr_r:  rts
!tr_off:
        jsr INC_IP
        lda #$00
        sta TRACE_LIML
        sta TRACE_LIMH
        rts
!tr_on:
        jsr INC_IP
        lda #$ff
        sta TRACE_LIML
        lda #$7f
        sta TRACE_LIMH
        rts

STMT_LISTO:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !tr_r-
        lda A_L
        and #$07
        sta LISTO_FLG
        rts

// ON ERROR [OFF | stmt]  OR  ON expr GOTO/GOSUB/PROC item1, item2, ... [ELSE stmt]
STMT_ON:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_ERROR
        bne !on_expr+
        // ON ERROR OFF  or  ON ERROR <handler statements>
        jsr INC_IP
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_OFF
        beq !on_eoff+
        lda IP_L
        sta ON_ERR_IPL
        lda IP_H
        sta ON_ERR_IPH
        lda CURLIN_L
        sta ON_ERR_LNL
        lda CURLIN_H
        sta ON_ERR_LNH
        lda #$01
        sta ON_ERR_ON
        jmp SKIP_TO_EOL
!on_eoff:
        jsr INC_IP
        lda #$00
        sta ON_ERR_ON
        rts

!on_expr:
        jsr EVAL_INT            // 1-based selector in A_L/A_H
        lda ERR_FLAG
        beq !on_ok+
        rts
!on_ok:
        lda A_H
        bne !on_neg0+           // < 0 or >= 256 -> out of range
        lda A_L
        beq !on_neg0+           // 0 -> out of range
        pha                     // Push selector (1..255)
        jmp !on_kind+
!on_neg0:
        lda #$00
        pha                     // 0 signals out-of-range (still check ELSE!)

!on_kind:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_GOTO
        beq !on_kg+
        cmp #TOK_GOSUB
        beq !on_ks+
        cmp #TOK_PROC
        beq !on_kp+
        pla
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR
!on_kg: jsr INC_IP
        lda #$01                // 1 = GOTO
        jmp !on_walk+
!on_ks: jsr INC_IP
        lda #$02                // 2 = GOSUB
        jmp !on_walk+
!on_kp: lda #$03                // 3 = PROC (leave TOK_PROC for item)

!on_walk:
        sta TMP4                // kind (1=GOTO, 2=GOSUB, 3=PROC)
        pla
        sta TMP3                // target index (1..255, or 0 if out of range)
        bne !on_w1+
        jmp !on_oor+
!on_w1:
        ldx #$01                // current item index = 1
!on_lp:
        cpx TMP3
        beq !on_hit+
        // Skip current item up to ',', stopping at ':', TOK_ELSE, or $00
        txa
        pha
        jsr ON_SKIP_ITEM
        pla
        tax
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        beq !on_nxt+
        jmp !on_oor+
!on_nxt:
        jsr INC_IP
        inx
        jmp !on_lp-

!on_hit:
        lda TMP4
        cmp #$01
        beq !on_do_goto+
        cmp #$02
        beq !on_do_gosub+
        // 3 = PROC: expect TOK_PROC, read name & args, skip rest of ON list, then call!
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_PROC
        bne !on_syn+
        jsr INC_IP
        jsr READ_WORD
        lda TOK_LEN
        beq !on_syn+
        jmp DO_CALL_PROC_ON

!on_do_goto:
        jmp STMT_GOTO

!on_do_gosub:
        // Evaluate target line FIRST, skip rest of ON list, THEN push GOSUB return IP!
        jsr EVAL_INT
        lda ERR_FLAG
        bne !on_r+
        lda A_L
        pha
        lda A_H
        pha
        jsr ON_SKIP_REST
        pla
        sta A_H
        pla
        sta A_L
        lda GOSUB_SP
        cmp #MAX_GOSUB
        bcc !ogs_ok+
        lda #<STR_ERR_STACK
        ldx #>STR_ERR_STACK
        jmp RAISE_ERR
!ogs_ok:
        asl
        asl
        asl
        tax
        lda IP_L
        sta GOSUB_STK+0,x
        lda IP_H
        sta GOSUB_STK+1,x
        lda CURLIN_L
        sta GOSUB_STK+2,x
        lda CURLIN_H
        sta GOSUB_STK+3,x
        inc GOSUB_SP
        jsr FIND_LINE
        bcc !ogs_nl+
        lda PTR_L
        sta CURLIN_L
        clc
        adc #$04
        sta IP_L
        lda PTR_H
        sta CURLIN_H
        adc #$00
        sta IP_H
        lda #$01
        sta JUMPED
!on_r:  rts
!ogs_nl:
        ldy #41
        lda #<STR_ERR_NOLINE
        ldx #>STR_ERR_NOLINE
        jmp RAISE_ERR_CODE
!on_syn:
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR

!on_oor:
        // Scan forward for TOK_ELSE on this line; if absent, raise ON range (err 40)!
        jsr ON_FIND_ELSE
        bcc !on_rerr+
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'0'
        bcc !on_es+
        cmp #('9' + 1)
        bcs !on_es+
        jmp STMT_GOTO
!on_es: jmp EXEC_LINE
!on_rerr:
        ldy #40                 // BBC Error 40: ON range
        lda #<STR_ERR_ONRNG
        ldx #>STR_ERR_ONRNG
        jmp RAISE_ERR_CODE

// Skip one item in an ON list (respecting nested parens & quotes) until ',', ':', TOK_ELSE, $00
ON_SKIP_ITEM:
        lda #$00
        sta TMP1                // paren depth
!osi_l: ldy #$00
        lda (IP_L),y
        beq !osi_r+
        cmp #'"'
        beq !osi_q+
        cmp #'('
        beq !osi_po+
        cmp #')'
        beq !osi_pc+
        ldx TMP1
        bne !osi_adv+
        cmp #','
        beq !osi_r+
        cmp #':'
        beq !osi_r+
        cmp #TOK_ELSE
        beq !osi_r+
!osi_adv:
        jsr INC_IP
        jmp !osi_l-
!osi_po:
        inc TMP1
        jmp !osi_adv-
!osi_pc:
        lda TMP1
        beq !osi_adv-
        dec TMP1
        jmp !osi_adv-
!osi_q: jsr INC_IP
!osi_ql:
        ldy #$00
        lda (IP_L),y
        beq !osi_r+
        jsr INC_IP
        cmp #'"'
        bne !osi_ql-
        jmp !osi_l-
!osi_r: rts

// Skip remainder of ON list (and optional ELSE clause!) up to ':' (outside ELSE) or $00
ON_SKIP_REST:
!osr_l: ldy #$00
        lda (IP_L),y
        beq !osr_r+
        cmp #TOK_ELSE
        beq !osr_eol+
        cmp #':'
        beq !osr_r+
        cmp #'"'
        beq !osr_q+
        jsr INC_IP
        jmp !osr_l-
!osr_q: jsr INC_IP
!osr_ql:
        ldy #$00
        lda (IP_L),y
        beq !osr_r+
        jsr INC_IP
        cmp #'"'
        bne !osr_ql-
        jmp !osr_l-
!osr_eol:
        jmp SKIP_TO_EOL
!osr_r: rts

// Scan for TOK_ELSE on current line (returns C=1 and IP after TOK_ELSE, or C=0)
ON_FIND_ELSE:
!ofe_l: ldy #$00
        lda (IP_L),y
        beq !ofe_no+
        cmp #TOK_REM
        beq !ofe_no+
        cmp #'"'
        beq !ofe_q+
        cmp #TOK_ELSE
        beq !ofe_yes+
        jsr INC_IP
        jmp !ofe_l-
!ofe_q: jsr INC_IP
!ofe_ql:
        ldy #$00
        lda (IP_L),y
        beq !ofe_no+
        jsr INC_IP
        cmp #'"'
        bne !ofe_ql-
        jmp !ofe_l-
!ofe_yes:
        jsr INC_IP
        sec
        rts
!ofe_no:
        clc
        rts

// Entry point for ON n PROCname: skip remaining ON items before pushing caller IP!
DO_CALL_PROC_ON:
        lda #$01
        sta TMP2                // Flag: called from ON
        jmp !cp_entry+

// Call user procedure: TOKBUF holds proc name (without PROC prefix)
DO_CALL_PROC:
        lda #$00
        sta TMP2                // Flag: normal PROC call
!cp_entry:
        lda TMP2
        pha                     // Save ON-flag on stack across arg eval
        lda PROC_SP
        cmp #MAX_PROC
        bcc !cp_ok+
        pla
        lda #<STR_ERR_STACK
        ldx #>STR_ERR_STACK
        jmp RAISE_ERR
!cp_ok:
        // Save procedure name in STRBUF2 while evaluating optional (arg1, arg2, ...)
        ldx #$00
!cp_nm: lda TOKBUF,x
        sta STRBUF2,x
        beq !cp_args+
        inx
        jmp !cp_nm-
!cp_args:
        lda #$00
        sta ARG_CNT
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'('
        bne !cp_postarg+
        jsr INC_IP
!cp_alp:
        jsr EVAL_NUM
        lda ERR_FLAG
        beq !cp_as+
        pla
        rts
!cp_as: lda ARG_CNT
        cmp #MAX_ARGS
        bcs !cp_ac+
        asl
        asl
        clc
        adc #<ARGBUF
        pha
        lda #>ARGBUF
        adc #$00
        tax
        pla
        jsr FP_STORE_FAC
        inc ARG_CNT
!cp_ac: jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !cp_acl+
        jsr INC_IP
        jmp !cp_alp-
!cp_acl:
        lda #')'
        jsr EXPECT_CHAR
        lda ERR_FLAG
        beq !cp_postarg+
        pla
        rts

!cp_postarg:
        pla                     // Check ON-flag: if called from ON, skip rest of ON clause!
        beq !cp_find+
        jsr ON_SKIP_REST

!cp_find:
        // Push caller frame onto PROC_STACK[PROC_SP]
        lda PROC_SP
        asl
        asl
        asl
        asl
        tax
        lda IP_L
        sta PROC_STACK+0,x
        lda IP_H
        sta PROC_STACK+1,x
        lda CURLIN_L
        sta PROC_STACK+2,x
        lda CURLIN_H
        sta PROC_STACK+3,x
        lda VAR_CNT
        sta PROC_STACK+4,x
        lda FOR_SP
        sta PROC_STACK+5,x
        lda REP_SP
        sta PROC_STACK+6,x
        lda GOSUB_SP
        sta PROC_STACK+7,x
        inc PROC_SP

        // Scan program from PAGE for TOK_DEF + TOK_PROC + <STRBUF2>
        lda PAGE_L
        sta CURLIN_L
        lda PAGE_H
        sta CURLIN_H
!cp_sc:
        ldy #$01
        lda (CURLIN_L),y
        cmp #$ff
        beq !cp_nf+
        lda CURLIN_L
        clc
        adc #$04
        sta IP_L
        lda CURLIN_H
        adc #$00
        sta IP_H
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_DEF
        bne !cp_nxt+
        jsr INC_IP
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_PROC
        bne !cp_nxt+
        jsr INC_IP
        jsr READ_WORD
        lda #<STRBUF2
        sta PTR_L
        lda #>STRBUF2
        sta PTR_H
        jsr CMP_TOK
        beq !cp_found+
!cp_nxt:
        ldy #$03
        lda (CURLIN_L),y
        clc
        adc CURLIN_L
        sta CURLIN_L
        bcc !cp_sc-
        inc CURLIN_H
        jmp !cp_sc-

!cp_nf:
        dec PROC_SP
        lda #<STR_ERR_NOPROC
        ldx #>STR_ERR_NOPROC
        jmp RAISE_ERR

!cp_found:
        // Bind formal parameters (p1, p2, ...) as LOCAL integer variables!
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'('
        bne !cp_enter+
        jsr INC_IP
        lda #$00
        sta TMP4                // param index
!cp_blp:
        jsr READ_WORD
        lda TOK_LEN
        beq !cp_bcl+
        jsr INTVAR_PUSH
        lda ERR_FLAG
        bne !cp_err+
        lda TMP4
        cmp ARG_CNT
        bcs !cp_b0+
        asl
        asl
        tax
        ldy #$00
        lda ARGBUF+0,x
        sta (PTR_L),y
        iny
        lda ARGBUF+1,x
        sta (PTR_L),y
        iny
        lda ARGBUF+2,x
        sta (PTR_L),y
        iny
        lda ARGBUF+3,x
        sta (PTR_L),y
!cp_b0: inc TMP4
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !cp_bcl+
        jsr INC_IP
        jmp !cp_blp-
!cp_bcl:
        lda #')'
        jsr EXPECT_CHAR
!cp_enter:
        // Jump to start of body (next statement on DEF line, or next line)
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #':'
        bne !cp_nxtln+
        jsr INC_IP
        jmp !cp_go+
!cp_nxtln:
        ldy #$03
        lda (CURLIN_L),y
        clc
        adc CURLIN_L
        sta CURLIN_L
        bcc !cp_s1+
        inc CURLIN_H
!cp_s1: lda CURLIN_L
        clc
        adc #$04
        sta IP_L
        lda CURLIN_H
        adc #$00
        sta IP_H
!cp_go:
        lda #$01
        sta JUMPED
        // If called directly from immediate ">" prompt, start RUN_LOOP!
        lda RUN_MODE
        bne !cp_err+
        lda #$01
        sta RUN_MODE
        jmp RUN_LOOP
!cp_err:
        rts

// ENDPROC: unwind local variables and return to caller
STMT_ENDPROC:
        lda PROC_SP
        bne !ep_ok+
        lda #<STR_ERR_ENDP
        ldx #>STR_ERR_ENDP
        jmp RAISE_ERR
!ep_ok:
        dec PROC_SP
        lda PROC_SP
        asl
        asl
        asl
        asl
        tax
        lda PROC_STACK+0,x
        sta IP_L
        lda PROC_STACK+1,x
        sta IP_H
        lda PROC_STACK+2,x
        sta CURLIN_L
        lda PROC_STACK+3,x
        sta CURLIN_H
        lda PROC_STACK+4,x
        sta VAR_CNT
        lda PROC_STACK+5,x
        sta FOR_SP
        lda PROC_STACK+6,x
        sta REP_SP
        lda PROC_STACK+7,x
        sta GOSUB_SP
        // If caller was immediate mode (CURLIN == 0), stop RUN_LOOP cleanly
        lda CURLIN_L
        ora CURLIN_H
        bne !ep_r+
        lda #$00
        sta RUN_MODE
!ep_r:  rts

// LOCAL v1, v2, ... (pushes shadowing 0-initialized variables for current PROC)
STMT_LOCAL:
!loc_lp:
        jsr READ_WORD
        lda TOK_LEN
        beq !loc_r+
        jsr INTVAR_PUSH
        lda ERR_FLAG
        bne !loc_r+
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !loc_r+
        jsr INC_IP
        jmp !loc_lp-
!loc_r: rts

STMT_END:
STMT_STOP:
        lda #$00
        sta RUN_MODE
        rts

STMT_REM:
STMT_DATA:
        jmp SKIP_TO_EOL

// RESTORE [line]
STMT_RESTORE:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'0'
        bcc DO_RESTORE_START
        cmp #('9' + 1)
        bcs DO_RESTORE_START
        jsr EVAL_INT
        lda ERR_FLAG
        bne !loc_r-
        jsr FIND_LINE
        lda PTR_L
        sta DATA_LN_L
        lda PTR_H
        sta DATA_LN_H
        lda #$00
        sta DATA_L
        sta DATA_H
        rts

DO_RESTORE_START:
        lda PAGE_L
        sta DATA_LN_L
        lda PAGE_H
        sta DATA_LN_H
        lda #$00
        sta DATA_L
        sta DATA_H
        rts

// READ var [, var ...]
STMT_READ:
!rd_lp:
        jsr READ_WORD
        lda TOK_LEN
        bne !rd_v+
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR
!rd_v:
        // Support both scalar vars and array elements READ A(I) / READ N$(I)!
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'('
        beq !rd_arr+
        jsr TOK_IS_STR
        beq !rd_vs+
        jsr INTVAR_GET_OR_CREATE
        lda TMP2
        bne !rd_vi16+
        lda #$00                // 0 = 4-byte FP32 target
        jmp !rd_gotp+
!rd_vi16:
        lda #$02                // 2 = 2-byte resident int16 target
        jmp !rd_gotp+
!rd_vs: jsr STRVAR_FIND_OR_CREATE
        lda #$01                // 1 = string target
        jmp !rd_gotp+
!rd_arr:
        jsr RESOLVE_ARRAY_ELEM
        bcs !rd_ars+
        lda TMP2
        bne !rd_vi16-
        lda #$00                // 0 = 4-byte FP32 array element
        jmp !rd_gotp+
!rd_ars:
        lda #$01                // 1 = string array element
!rd_gotp:
        pha                     // Push target kind (0=FP32, 1=str, 2=int16)
        lda ERR_FLAG
        beq !rd_sv+
        pla
        rts
!rd_sv:
        // Save target ptr + IP while reading next DATA item
        lda PTR_L
        pha
        lda PTR_H
        pha
        lda IP_L
        pha
        lda IP_H
        pha

        // Find next DATA value if DATA_L/H is 0 or at EOL
!rd_find:
        lda DATA_L
        ora DATA_H
        beq !rd_scan+
        lda DATA_L
        sta IP_L
        lda DATA_H
        sta IP_H
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !rd_advln+
        cmp #','
        bne !rd_have+
        jsr INC_IP
        jmp !rd_have+
!rd_advln:
        ldy #$03
        lda (DATA_LN_L),y
        clc
        adc DATA_LN_L
        sta DATA_LN_L
        bcc !rd_scan+
        inc DATA_LN_H
!rd_scan:
        ldy #$01
        lda (DATA_LN_L),y
        cmp #$ff
        beq !rd_ood+
        lda DATA_LN_L
        clc
        adc #$04
        sta IP_L
        lda DATA_LN_H
        adc #$00
        sta IP_H
!rd_sc_stmt:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #TOK_DATA
        bne !rd_sk_col+
        jsr INC_IP              // Consume TOK_DATA
        jmp !rd_have+
        // Scan forward on this line to next ':' (skipping quoted strings & stopping at REM)
!rd_sk_col:
        ldy #$00
        lda (IP_L),y
        beq !rd_advln-
        cmp #TOK_REM
        beq !rd_advln-
        cmp #':'
        beq !rd_got_col+
        cmp #'"'
        beq !rd_sk_q+
        jsr INC_IP
        jmp !rd_sk_col-
!rd_sk_q:
        jsr INC_IP
!rd_ql: ldy #$00
        lda (IP_L),y
        beq !rd_advln-
        jsr INC_IP
        cmp #'"'
        bne !rd_ql-
        jmp !rd_sk_col-
!rd_got_col:
        jsr INC_IP
        jmp !rd_sc_stmt-
!rd_ood:
        pla
        sta IP_H
        pla
        sta IP_L
        pla
        pla
        pla                     // Discard target kind
        lda #<STR_ERR_DATA
        ldx #>STR_ERR_DATA
        jmp RAISE_ERR

!rd_have:
        jsr EVAL_EXPR
        lda IP_L
        sta DATA_L
        lda IP_H
        sta DATA_H
        pla
        sta IP_H
        pla
        sta IP_L
        pla
        sta PTR_H
        pla
        sta PTR_L
        pla                     // target kind (0=FP32, 1=str, 2=int16)
        cmp #$01
        beq !rd_wr_s+
        cmp #$02
        beq !rd_wr_i16+
        // Store 4-byte FP32
        lda PTR_L
        ldx PTR_H
        jsr FP_STORE_FAC
        jmp !rd_more+
!rd_wr_i16:
        jsr F_TO_INT16
        ldy #$00
        lda A_L
        sta (PTR_L),y
        iny
        lda A_H
        sta (PTR_L),y
        jmp !rd_more+
!rd_wr_s:
        ldy #$00
!rd_sc: lda STRBUF,y
        sta (PTR_L),y
        beq !rd_more+
        iny
        cpy #51
        bcc !rd_sc-
        lda #$00
        sta (PTR_L),y
!rd_more:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !rd_r+
        jsr INC_IP
        jmp !rd_lp-
!rd_r:  rts

// ----------------------------------------------------------------------------
// PROGRAM MANAGEMENT: NEW, OLD, CLEAR, LIST, RUN, RENUMBER, AUTO, CALL
// ----------------------------------------------------------------------------
STMT_NEW:
        // Save first line's high byte for OLD recovery!
        ldy #$01
        lda (PAGE_L),y
        cmp #$ff
        beq !nw_cl+
        sta OLD_BYTE
!nw_cl: jsr DO_NEW_INTERNAL
        jmp CLEAR_VARS

STMT_OLD:
        lda OLD_BYTE
        cmp #$ff
        beq !old_r+
        ldy #$01
        sta (PAGE_L),y
        jmp RECOMPUTE_TOP
!old_r: rts

STMT_CLEAR:
        jmp CLEAR_VARS

STMT_RUN:
        jsr CLEAR_VARS
        lda PAGE_L
        sta CURLIN_L
        clc
        adc #$04
        sta IP_L
        lda PAGE_H
        sta CURLIN_H
        adc #$00
        sta IP_H
        lda #$01
        sta RUN_MODE
        sta JUMPED
        jmp RUN_LOOP

// LIST [start [, end]]
STMT_LIST:
        lda #$00
        sta B_L                 // start = 0
        sta B_H
        lda #$ff
        sta C_L                 // end = 32767
        lda #$7f
        sta C_H

        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !ls_go+
        cmp #':'
        beq !ls_go+
        cmp #','
        beq !ls_endp+
        jsr EVAL_INT
        lda ERR_FLAG
        beq !ls_s1+
        rts
!ls_s1:
        lda A_L
        sta B_L
        sta C_L
        lda A_H
        sta B_H
        sta C_H
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !ls_go+
!ls_endp:
        jsr INC_IP
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !ls_hi+
        cmp #':'
        beq !ls_hi+
        jsr EVAL_INT
        lda ERR_FLAG
        beq !ls_s2+
        rts
!ls_s2:
        lda A_L
        sta C_L
        lda A_H
        sta C_H
        jmp !ls_go+
!ls_hi: lda #$ff
        sta C_L
        lda #$7f
        sta C_H

!ls_go:
        lda #$00
        sta IND_FOR
        sta IND_REP
        lda PAGE_L
        sta PTR2_L
        lda PAGE_H
        sta PTR2_H
        jmp !ls_lp+
!ls_r0: rts
!ls_lp:
        jsr CHK_ESCAPE
        bcs !ls_r0-
        ldy #$01
        lda (PTR2_L),y
        cmp #$ff
        beq !ls_r0-
        sta A_H
        iny
        lda (PTR2_L),y
        sta A_L

        // Skip if line < start (B)
        lda A_L
        sec
        sbc B_L
        lda A_H
        sbc B_H
        bcs !ls_c2+
        jmp !ls_nxt+
!ls_c2:
        // Stop if line > end (C)
        lda C_L
        sec
        sbc A_L
        lda C_H
        sbc A_H
        bcc !ls_r0-

        // Print 5-char line number + space (+ optional LISTO bit 0 space)
        jsr PRINT_LINE5
        lda #' '
        jsr OSWRCH
        lda LISTO_FLG
        and #$01
        beq !ls_no0+
        lda #' '
        jsr OSWRCH
!ls_no0:
        // Point A_L/A_H at tokenized line text (PTR2 + 4)
        lda PTR2_L
        clc
        adc #$04
        sta A_L
        lda PTR2_H
        adc #$00
        sta A_H

        // LISTO bits 1 & 2: auto-indent FOR..NEXT and REPEAT..UNTIL!
        lda LISTO_FLG
        and #$06
        beq !ls_pr+

        // Skip existing leading spaces on the line when auto-indenting
!ls_sks:
        ldy #$00
        lda (A_L),y
        cmp #' '
        bne !ls_chkdec+
        inc A_L
        bne !ls_sks-
        inc A_H
        jmp !ls_sks-

!ls_chkdec:
        // If line starts with NEXT or UNTIL, decrement indent BEFORE printing!
        cmp #TOK_NEXT
        bne !ls_cdu+
        lda LISTO_FLG
        and #$02
        beq !ls_doind+
        lda IND_FOR
        beq !ls_doind+
        dec IND_FOR
        jmp !ls_doind+
!ls_cdu:
        cmp #TOK_UNTIL
        bne !ls_doind+
        lda LISTO_FLG
        and #$04
        beq !ls_doind+
        lda IND_REP
        beq !ls_doind+
        dec IND_REP

!ls_doind:
        // Print 2 * (IND_FOR + IND_REP) spaces
        lda IND_FOR
        clc
        adc IND_REP
        asl
        tax
        beq !ls_pr+
!ls_isp:
        lda #' '
        jsr OSWRCH
        dex
        bne !ls_isp-

!ls_pr:
        // Save start of line text to update post-line FOR/REPEAT indent counts
        lda A_L
        pha
        lda A_H
        pha
        jsr PRINT_DETOK_STR
        jsr OSNEWL
        pla
        sta PTR_H
        pla
        sta PTR_L

        // Update IND_FOR / IND_REP based on tokens in this line (skipping quotes & REM)
        lda LISTO_FLG
        and #$06
        beq !ls_nxt+
        ldy #$00
!ls_sc: lda (PTR_L),y
        beq !ls_nxt+
        cmp #TOK_REM
        beq !ls_nxt+
        cmp #'"'
        beq !ls_sq+
        cmp #TOK_FOR
        beq !ls_ifor+
        cmp #TOK_NEXT
        beq !ls_dfor+
        cmp #TOK_REPEAT
        beq !ls_irep+
        cmp #TOK_UNTIL
        beq !ls_drep+
!ls_sn: iny
        bne !ls_sc-
        jmp !ls_nxt+
!ls_sq: iny
        lda (PTR_L),y
        beq !ls_nxt+
        cmp #'"'
        bne !ls_sq-
        jmp !ls_sn-
!ls_ifor:
        lda LISTO_FLG
        and #$02
        beq !ls_sn-
        inc IND_FOR
        jmp !ls_sn-
!ls_dfor:
        cpy #$00                // Leading NEXT already decremented above!
        beq !ls_sn-
        lda LISTO_FLG
        and #$02
        beq !ls_sn-
        lda IND_FOR
        beq !ls_sn-
        dec IND_FOR
        jmp !ls_sn-
!ls_irep:
        lda LISTO_FLG
        and #$04
        beq !ls_sn-
        inc IND_REP
        jmp !ls_sn-
!ls_drep:
        cpy #$00                // Leading UNTIL already decremented above!
        beq !ls_sn-
        lda LISTO_FLG
        and #$04
        beq !ls_sn-
        lda IND_REP
        beq !ls_sn-
        dec IND_REP
        jmp !ls_sn-

!ls_nxt:
        ldy #$03
        lda (PTR2_L),y
        clc
        adc PTR2_L
        sta PTR2_L
        bcc !ls_l1+
        inc PTR2_H
!ls_l1: jmp !ls_lp-
!ls_r:  rts

// Smart Two-Pass RENUMBER [start [, step]] (defaults: 10, 10)
// Pass 1: Rewrites line-number targets after GOTO, GOSUB, RESTORE, THEN, ELSE, & ON..GOTO/GOSUB!
// Pass 2: Updates every line record's header line number to start + index * step!
!rn_r0: rts
STMT_RENUMBER:
        lda #10
        sta REN_ST_L
        sta REN_SP_L
        lda #0
        sta REN_ST_H
        sta REN_SP_H
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !rn_go+
        cmp #':'
        beq !rn_go+
        jsr EVAL_INT
        lda ERR_FLAG
        bne !rn_r0-
        lda A_L
        sta REN_ST_L
        lda A_H
        sta REN_ST_H
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !rn_go+
        jsr INC_IP
        jsr EVAL_INT
        lda ERR_FLAG
        bne !rn_r0-
        lda A_L
        sta REN_SP_L
        lda A_H
        sta REN_SP_H

!rn_go:
        // Save caller IP across Pass 1 (which uses IP/LINEBUF for EDIT_LINE_A)
        lda IP_L
        pha
        lda IP_H
        pha

        // --- PASS 1: Rewrite GOTO/GOSUB/RESTORE/THEN/ELSE line references ---
        lda PAGE_L
        sta CURLIN_L
        lda PAGE_H
        sta CURLIN_H
!rn_p1:
        ldy #$01
        lda (CURLIN_L),y
        cmp #$ff
        bne !rn_p1a+
        jmp !rn_p2+
!rn_p1a:
        sta LINENO_H
        iny
        lda (CURLIN_L),y
        sta LINENO_L

        // Point IP at tokenized line body (CURLIN + 4), build rewritten line in TOKLINE
        lda CURLIN_L
        clc
        adc #$04
        sta IP_L
        lda CURLIN_H
        adc #$00
        sta IP_H
        lda #$00
        sta TMP1                // TOKLINE output length
        sta REN_CHG             // Changed flag

!rn_scan:
        ldy #$00
        lda (IP_L),y
        bne !rn_sc1+
        jmp !rn_eol+
!rn_sc1:
        cmp #TOK_REM
        beq !rn_rest+
        cmp #'"'
        beq !rn_quote+
        cmp #TOK_GOTO
        beq !rn_refm+           // Multi-target (supports ON..GOTO a, b, c)
        cmp #TOK_GOSUB
        beq !rn_refm+           // Multi-target (supports ON..GOSUB a, b, c)
        cmp #TOK_RESTORE
        beq !rn_refs+           // Single target
        cmp #TOK_THEN
        beq !rn_refs+           // Single target (IF..THEN linenum)
        cmp #TOK_ELSE
        beq !rn_refs+           // Single target (IF..ELSE linenum)
        jsr TL_PUT_A
        jsr INC_IP
        jmp !rn_scan-

!rn_rest:
        // Copy REM and rest of line verbatim
        ldy #$00
        lda (IP_L),y
        bne !rn_r1+
        jmp !rn_eol+
!rn_r1: jsr TL_PUT_A
        jsr INC_IP
        jmp !rn_rest-

!rn_quote:
        jsr TL_PUT_A
        jsr INC_IP
!rn_ql: ldy #$00
        lda (IP_L),y
        bne !rn_q1+
        jmp !rn_eol+
!rn_q1: jsr TL_PUT_A
        jsr INC_IP
        cmp #'"'
        bne !rn_ql-
        jmp !rn_scan-

!rn_refm:
        jsr TL_PUT_A
        jsr INC_IP
        lda #$01                // Allow comma-separated targets
        sta TMP2
        jmp !rn_reflp+
!rn_refs:
        jsr TL_PUT_A
        jsr INC_IP
        lda #$00                // Single target only
        sta TMP2
        jmp !rn_reflp+
!rn_sj: jmp !rn_scan-

!rn_reflp:
        // Copy any spaces between keyword and line number
!rn_ws: ldy #$00
        lda (IP_L),y
        cmp #' '
        bne !rn_chkdig+
        jsr TL_PUT_A
        jsr INC_IP
        jmp !rn_ws-
!rn_chkdig:
        cmp #'0'
        bcc !rn_sj-
        cmp #('9' + 1)
        bcs !rn_sj-
        // Parse old decimal target line number -> A_L/A_H
        jsr PARSE_UINT
        lda ERR_FLAG
        beq !rn_uok+
        jmp !rn_p1err+
!rn_uok:
        // Map old line number A -> new line number A (C=1 if found)
        jsr REN_MAP_LINE
        bcc !rn_wrnum+          // Not found -> preserve original number
        lda #$01
        sta REN_CHG
!rn_wrnum:
        jsr REN_PUT_DEC16
        // If multi-target (GOTO/GOSUB), check for ',' followed by another line number!
        lda TMP2
        beq !rn_sj-
!rn_cws:
        ldy #$00
        lda (IP_L),y
        cmp #' '
        bne !rn_cc+
        jsr TL_PUT_A
        jsr INC_IP
        jmp !rn_cws-
!rn_cc: cmp #','
        bne !rn_sj-
        jsr TL_PUT_A
        jsr INC_IP
        jmp !rn_reflp-

!rn_eol:
        lda REN_CHG
        beq !rn_next+
        // Terminate TOKLINE, copy to LINEBUF, update line in place via EDIT_LINE_A!
        ldx TMP1
        lda #$00
        sta TOKLINE,x
        ldx #$00
!rn_cp: lda TOKLINE,x
        sta LINEBUF,x
        beq !rn_ed+
        inx
        jmp !rn_cp-
!rn_ed:
        lda #<LINEBUF
        sta IP_L
        lda #>LINEBUF
        sta IP_H
        lda LINENO_L
        sta A_L
        lda LINENO_H
        sta A_H
        jsr EDIT_LINE_A
        lda ERR_FLAG
        bne !rn_p1err+
        // Re-locate CURLIN (EDIT_LINE_A may have shifted program memory!)
        lda LINENO_L
        sta A_L
        lda LINENO_H
        sta A_H
        jsr FIND_LINE
        lda PTR_L
        sta CURLIN_L
        lda PTR_H
        sta CURLIN_H

!rn_next:
        ldy #$03
        lda (CURLIN_L),y
        clc
        adc CURLIN_L
        sta CURLIN_L
        bcc !rn_n1+
        inc CURLIN_H
!rn_n1: jmp !rn_p1-

!rn_p1err:
        pla
        sta IP_H
        pla
        sta IP_L
!rn_r:  rts

!rn_p2:
        // --- PASS 2: Rewrite all line headers to REN_ST + k * REN_SP ---
        lda REN_ST_L
        sta B_L
        lda REN_ST_H
        sta B_H
        lda PAGE_L
        sta PTR_L
        lda PAGE_H
        sta PTR_H
!rn_lp: ldy #$01
        lda (PTR_L),y
        cmp #$ff
        beq !rn_done+
        lda B_H
        sta (PTR_L),y
        iny
        lda B_L
        sta (PTR_L),y
        lda B_L
        clc
        adc REN_SP_L
        sta B_L
        lda B_H
        adc REN_SP_H
        sta B_H
        ldy #$03
        lda (PTR_L),y
        clc
        adc PTR_L
        sta PTR_L
        bcc !rn_lp-
        inc PTR_H
        jmp !rn_lp-
!rn_done:
        pla
        sta IP_H
        pla
        sta IP_L
        rts

// Map old line number in A_L/A_H -> new line number in A_L/A_H (C=1 if found, C=0 if not)
REN_MAP_LINE:
        lda PAGE_L
        sta PTR_L
        lda PAGE_H
        sta PTR_H
        lda REN_ST_L
        sta B_L
        lda REN_ST_H
        sta B_H
!rml_l: ldy #$01
        lda (PTR_L),y
        cmp #$ff
        beq !rml_no+
        cmp A_H
        bne !rml_n+
        iny
        lda (PTR_L),y
        cmp A_L
        beq !rml_yes+
!rml_n: lda B_L
        clc
        adc REN_SP_L
        sta B_L
        lda B_H
        adc REN_SP_H
        sta B_H
        ldy #$03
        lda (PTR_L),y
        clc
        adc PTR_L
        sta PTR_L
        bcc !rml_l-
        inc PTR_H
        jmp !rml_l-
!rml_yes:
        lda B_L
        sta A_L
        lda B_H
        sta A_H
        sec
        rts
!rml_no:
        clc
        rts

// Append unsigned 16-bit decimal A_L/A_H into TOKLINE[TMP1] (preserves TMP2!)
REN_PUT_DEC16:
        lda #$00
        sta TMP3                // Leading zero flag
        ldx #$00
!rpd_d: lda #$00
        sta TMP4
!rpd_s: lda A_L
        sec
        sbc DEC_LO,x
        sta C_L
        lda A_H
        sbc DEC_HI,x
        bcc !rpd_e+
        sta A_H
        lda C_L
        sta A_L
        inc TMP4
        jmp !rpd_s-
!rpd_e: lda TMP4
        bne !rpd_o+
        lda TMP3
        bne !rpd_o+
        cpx #$04
        bne !rpd_n+
!rpd_o: lda #$01
        sta TMP3
        lda TMP4
        ora #'0'
        stx C_L                 // Preserve digit index X across TL_PUT_A!
        jsr TL_PUT_A
        ldx C_L
!rpd_n: inx
        cpx #$05
        bne !rpd_d-
        rts

// AUTO [start [, step]] (defaults: 10, 10; press ESC or blank Enter to stop)
STMT_AUTO:
        lda #10
        sta AUTO_NUM_L
        sta AUTO_STP_L
        lda #0
        sta AUTO_NUM_H
        sta AUTO_STP_H
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !au_on+
        jsr EVAL_INT
        lda A_L
        sta AUTO_NUM_L
        lda A_H
        sta AUTO_NUM_H
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !au_on+
        jsr INC_IP
        jsr EVAL_INT
        lda A_L
        sta AUTO_STP_L
        lda A_H
        sta AUTO_STP_H
!au_on: lda #$01
        sta AUTO_ON
        rts

STMT_CALL:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !cl_r+
        lda A_L
        sta PTR_L
        lda A_H
        sta PTR_H
        jmp (PTR_L)
!cl_r:  rts

// ----------------------------------------------------------------------------
// BBC GRAPHICS & SOUND STATEMENTS (Routed cleanly through MOS VDU & OSWORD!)
// ----------------------------------------------------------------------------
STMT_MODE:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !gr_r+
        lda #22
        jsr OSWRCH
        lda A_L
        jmp OSWRCH
!gr_r:  rts

STMT_CLS:
        lda #12
        jmp OSWRCH

STMT_CLG:
        lda #16
        jmp OSWRCH

STMT_COLOUR:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !gr_r-
        lda #17
        jsr OSWRCH
        lda A_L
        jmp OSWRCH

STMT_GCOL:
        jsr EVAL_INT            // mode (0=plot, 4=invert)
        lda ERR_FLAG
        bne !gr_r-
        lda A_L
        pha
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_INT            // color (0..15 FG, 128..143 BG)
        pla
        tax
        lda ERR_FLAG
        bne !gr_r-
        lda #18
        jsr OSWRCH
        txa
        jsr OSWRCH
        lda A_L
        jmp OSWRCH

// MOVE x, y -> VDU 25, 4, xl, xh, yl, yh
STMT_MOVE:
        lda #$04
        jmp DO_PLOT_K

// DRAW x, y -> VDU 25, 5, xl, xh, yl, yh
STMT_DRAW:
        lda #$05
        jmp DO_PLOT_K

// PLOT k, x, y -> VDU 25, k, xl, xh, yl, yh
STMT_PLOT:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !gr_r-
        lda A_L
        pha
        lda #','
        jsr EXPECT_CHAR
        pla
        ldx ERR_FLAG
        bne !gr_r-
DO_PLOT_K:
        pha                     // save k
        jsr EVAL_INT            // x
        lda A_L
        pha
        lda A_H
        pha
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_INT            // y
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        pla
        sta C_H                 // x_hi
        pla
        sta C_L                 // x_lo
        pla                     // k
        ldx ERR_FLAG
        beq !dp_go+
        rts
!dp_go:
        tax
        lda #25
        jsr OSWRCH
        txa
        jsr OSWRCH
        lda C_L
        jsr OSWRCH
        lda C_H
        jsr OSWRCH
        lda B_L
        jsr OSWRCH
        lda B_H
        jmp OSWRCH

// VDU n1, n2, ... (supports ';' for 16-bit word output like authentic BBC BASIC!)
STMT_VDU:
!vd_lp:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !vd_r+
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #';'
        beq !vd_word+
        lda A_L
        jsr OSWRCH
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !vd_r+
        jsr INC_IP
        jmp !vd_lp-
!vd_word:
        jsr INC_IP
        lda A_L
        jsr OSWRCH
        lda A_H
        jsr OSWRCH
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !vd_r+
        cmp #':'
        beq !vd_r+
        cmp #TOK_ELSE
        beq !vd_r+
        jmp !vd_lp-
!vd_r:  rts

// SOUND ch, amp, pitch, dur -> MOS OSWORD A=7, XY=SND_BLK ($0240)
STMT_SOUND:
        jsr EVAL_INT            // ch (0=Noise, 1..3=SID Voices 1..3)
        lda ERR_FLAG
        bne !vd_r-
        lda A_L
        sta SND_BLK+0
        lda A_H
        sta SND_BLK+1
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_INT            // amp (-15..-1)
        lda ERR_FLAG
        bne !vd_r-
        lda A_L
        sta SND_BLK+2
        lda A_H
        sta SND_BLK+3
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_INT            // pitch (0..255)
        lda ERR_FLAG
        bne !vd_r-
        lda A_L
        sta SND_BLK+4
        lda A_H
        sta SND_BLK+5
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_INT            // duration (1/20th sec; 0=sustain)
        lda ERR_FLAG
        bne !vd_r-
        lda A_L
        sta SND_BLK+6
        lda A_H
        sta SND_BLK+7

        lda #$07                // OSWORD 7 = BBC SOUND!
        ldx #<SND_BLK
        ldy #>SND_BLK
        jmp OSWORD

// ----------------------------------------------------------------------------
// BASIC TAPE FILING STATEMENTS: SAVE "NAME", LOAD "NAME", CHAIN "NAME"
// Hooks directly into MOS Cassette Filing System ($FFD8 / $FFD5 -> tape.py)!
// ----------------------------------------------------------------------------
// Copy optional string expression into K_NAME ($02D0, 16 B zero-padded)
PARSE_TAPE_NAME:
        ldx #$00
        lda #$00
!ptn_z: sta K_NAME,x
        inx
        cpx #16
        bne !ptn_z-
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !ptn_def+
        cmp #':'
        beq !ptn_def+
        jsr EVAL_STR
        lda ERR_FLAG
        bne !ptn_r+
        ldx #$00
!ptn_c: lda STRBUF,x
        beq !ptn_r+
        jsr TO_UPPER
        sta K_NAME,x
        inx
        cpx #15
        bcc !ptn_c-
!ptn_r: rts
!ptn_def:
        lda #'B'
        sta K_NAME+0
        lda #'A'
        sta K_NAME+1
        lda #'S'
        sta K_NAME+2
        lda #'I'
        sta K_NAME+3
        lda #'C'
        sta K_NAME+4
        rts

STMT_SAVE:
        jsr PARSE_TAPE_NAME
        lda ERR_FLAG
        bne !ptn_r-
        lda #<STR_SAVING
        ldx #>STR_SAVING
        jsr PRINT_STR
        lda #<K_NAME
        ldx #>K_NAME
        jsr PRINT_STR
        jsr OSNEWL

        lda PAGE_L
        sta K_START_L
        lda PAGE_H
        sta K_START_H
        // Save inclusive through TOP + 1 (includes $0D, $FF end marker!)
        lda TOP_L
        clc
        adc #$01
        sta K_END_L
        lda TOP_H
        adc #$00
        sta K_END_H
        lda #$02                // FTYPE = $02 (BBC BASIC)
        sta K_FTYPE
        jsr MOS_TAPE_SAVE
        lda #<STR_SAVED_OK
        ldx #>STR_SAVED_OK
        jsr PRINT_STR
        lda K_LEN_L
        sta A_L
        lda K_LEN_H
        sta A_H
        jsr PRINT_DEC16
        lda #<STR_BYTES
        ldx #>STR_BYTES
        jmp PRINT_STR

STMT_LOAD:
        lda #$00
        pha                     // chain flag = 0
        jmp DO_BASIC_LOAD

STMT_CHAIN:
        lda #$01
        pha                     // chain flag = 1

DO_BASIC_LOAD:
        jsr PARSE_TAPE_NAME
        lda ERR_FLAG
        beq !bl_go+
        pla
        rts
!bl_go:
        lda #<STR_LOADING
        ldx #>STR_LOADING
        jsr PRINT_STR
        // Load into PAGE ($0800) with override flag (bit 0 = 1)
        lda PAGE_L
        sta K_START_L
        lda PAGE_H
        sta K_START_H
        lda #$01
        sta K_FLAGS
        jsr MOS_TAPE_LOAD
        bcc !bl_ok+
        pla
        jmp PRINT_TAPE_ERR
!bl_ok:
        jsr RECOMPUTE_TOP
        jsr CLEAR_VARS
        lda #<STR_LOADED_OK
        ldx #>STR_LOADED_OK
        jsr PRINT_STR
        lda #<K_HDR_NAME
        ldx #>K_HDR_NAME
        jsr PRINT_STR
        lda #' '
        jsr OSWRCH
        lda #'('
        jsr OSWRCH
        lda K_HDR_LN_L
        sta A_L
        lda K_HDR_LN_H
        sta A_H
        jsr PRINT_DEC16
        lda #<STR_BYTES_CL
        ldx #>STR_BYTES_CL
        jsr PRINT_STR

        pla                     // Check CHAIN flag
        beq !bl_done+
        jmp STMT_RUN
!bl_done:
        rts

// ============================================================================
// BASIC SINGLE-BYTE TOKEN TABLES ($80-$DF) & O(1) JUMP TABLES
// ============================================================================
// Token text table indexed by (token - $80): MUST match TOK_* constants 1-to-1!
TOKEN_TEXT_TBL:
        // $80..$AC: Statements (45 entries)
        .word KW_PRINT, KW_LIST, KW_RUN, KW_MODE, KW_MOVE, KW_GOTO, KW_GOSUB, KW_GCOL
        .word KW_FOR, KW_NEXT, KW_REPEAT, KW_UNTIL, KW_RETURN, KW_DRAW, KW_DEF, KW_DATA
        .word KW_END, KW_ENDPROC, KW_INPUT, KW_IF, KW_COLOUR, KW_CLEAR, KW_CLS, KW_CLG
        .word KW_CALL, KW_CHAIN, KW_PLOT, KW_SOUND, KW_SAVE, KW_LOAD, KW_LOCAL, KW_NEW
        .word KW_OLD, KW_RENUMBER, KW_AUTO, KW_VDU, KW_STOP, KW_REM, KW_READ, KW_RESTORE
        .word KW_DIM, KW_ON, KW_ERROR, KW_REPORT, KW_LISTO
        // $AD..$AE: Prefix tokens (PROC & FN)
        .word KW_PROC, KW_FN
        // $AF..$BB: Clauses & Operators (13 entries)
        .word KW_THEN, KW_ELSE, KW_TO, KW_STEP, KW_OR, KW_EOR, KW_AND, KW_NOT
        .word KW_DIV, KW_MOD, KW_TAB, KW_SPC, KW_OFF
        // $BC..$E9: Built-in Functions (46 entries; LEFT$ before LEN, STR$ before STRING$!)
        .word KW_ABS, KW_SGN, KW_RND, KW_TIME, KW_SIN, KW_COS, KW_GET, KW_INKEY
        .word KW_POINT, KW_PAGE, KW_TOP, KW_HIMEM, KW_POS, KW_VPOS, KW_TRUE, KW_FALSE
        .word KW_LEFTS, KW_ASC, KW_VAL, KW_CHRS, KW_STRS, KW_LEN, KW_RIGHTS, KW_MIDS
        .word KW_ERR, KW_ERL, KW_INSTR, KW_STRINGS, KW_GETS, KW_INKEYS, KW_EVAL, KW_USR
        .word KW_LOMEM, KW_COUNT
        .word KW_PI, KW_INT, KW_SQR, KW_TAN, KW_ATN, KW_ASN, KW_ACS, KW_LN
        .word KW_LOG, KW_EXP, KW_RAD, KW_DEG
        // $EA..$EF: Late Statements (LET, TRACE, ORIGIN, ENVELOPE, BPUT#, CLOSE#)
        .word KW_LET, KW_TRACE, KW_ORIGIN, KW_ENVELOPE, KW_BPUT, KW_CLOSE
        // $F0..$F5: Phase D2 Late Functions (OPENIN, OPENOUT, BGET#, EOF#, EXT#, PTR#)
        .word KW_OPENIN, KW_OPENOUT, KW_BGET, KW_EOF, KW_EXT, KW_PTR

// O(1) Statement Jump Table indexed by (token - $80) for $80..$AC (45 entries)
STMT_JUMP_TBL:
        .word STMT_PRINT, STMT_LIST, STMT_RUN, STMT_MODE, STMT_MOVE, STMT_GOTO, STMT_GOSUB, STMT_GCOL
        .word STMT_FOR, STMT_NEXT, STMT_REPEAT, STMT_UNTIL, STMT_RETURN, STMT_DRAW, STMT_DEF, STMT_DATA
        .word STMT_END, STMT_ENDPROC, STMT_INPUT, STMT_IF, STMT_COLOUR, STMT_CLEAR, STMT_CLS, STMT_CLG
        .word STMT_CALL, STMT_CHAIN, STMT_PLOT, STMT_SOUND, STMT_SAVE, STMT_LOAD, STMT_LOCAL, STMT_NEW
        .word STMT_OLD, STMT_RENUMBER, STMT_AUTO, STMT_VDU, STMT_STOP, STMT_REM, STMT_READ, STMT_RESTORE
        .word STMT_DIM, STMT_ON, STMT_ERROR, STMT_REPORT, STMT_LISTO

// O(1) Late Statement Jump Table indexed by (token - $EA) for $EA..$EF (6 entries)
LATE_STMT_TBL:
        .word STMT_LET, STMT_TRACE, STMT_ORIGIN, STMT_ENVELOPE, STMT_BPUT, STMT_CLOSE

// O(1) Built-in Function Jump Table indexed by (token - $BC) for $BC..$E9 (46 entries)
FUNC_JUMP_TBL:
        .word FN_ABS, FN_SGN, FN_RND, FN_TIME, FN_SIN, FN_COS, FN_GET, FN_INKEY
        .word FN_POINT, FN_PAGE, FN_TOP, FN_HIMEM, FN_POS, FN_VPOS, FN_TRUE, FN_FALSE
        .word FN_LEFTS, FN_ASC, FN_VAL, FN_CHRS, FN_STRS, FN_LEN, FN_RIGHTS, FN_MIDS
        .word FN_ERR, FN_ERL, FN_INSTR, FN_STRINGS, FN_GETS, FN_INKEYS, FN_EVAL, FN_USR
        .word FN_LOMEM, FN_COUNT
        .word FN_PI, FN_INT, FN_SQR, FN_TAN, FN_ATN, FN_ASN, FN_ACS, FN_LN
        .word FN_LOG, FN_EXP, FN_RAD, FN_DEG

// O(1) Late Function Jump Table indexed by (token - $F0) for $F0..$F5 (6 entries)
LATE_FUNC_TBL:
        .word FN_OPENIN, FN_OPENOUT, FN_BGET, FN_EOF, FN_EXT, FN_PTR

// Keywords
KW_PRINT:       .text "PRINT"       ; .byte 0
KW_INPUT:       .text "INPUT"       ; .byte 0
KW_LET:         .text "LET"         ; .byte 0
KW_IF:          .text "IF"          ; .byte 0
KW_THEN:        .text "THEN"        ; .byte 0
KW_ELSE:        .text "ELSE"        ; .byte 0
KW_GOTO:        .text "GOTO"        ; .byte 0
KW_GOSUB:       .text "GOSUB"       ; .byte 0
KW_RETURN:      .text "RETURN"      ; .byte 0
KW_FOR:         .text "FOR"         ; .byte 0
KW_TO:          .text "TO"          ; .byte 0
KW_STEP:        .text "STEP"        ; .byte 0
KW_NEXT:        .text "NEXT"        ; .byte 0
KW_REPEAT:      .text "REPEAT"      ; .byte 0
KW_UNTIL:       .text "UNTIL"       ; .byte 0
KW_DEF:         .text "DEF"         ; .byte 0
KW_PROC:        .text "PROC"        ; .byte 0
KW_ENDPROC:     .text "ENDPROC"     ; .byte 0
KW_LOCAL:       .text "LOCAL"       ; .byte 0
KW_END:         .text "END"         ; .byte 0
KW_STOP:        .text "STOP"        ; .byte 0
KW_REM:         .text "REM"         ; .byte 0
KW_DATA:        .text "DATA"        ; .byte 0
KW_READ:        .text "READ"        ; .byte 0
KW_RESTORE:     .text "RESTORE"     ; .byte 0
KW_NEW:         .text "NEW"         ; .byte 0
KW_OLD:         .text "OLD"         ; .byte 0
KW_CLEAR:       .text "CLEAR"       ; .byte 0
KW_LIST:        .text "LIST"        ; .byte 0
KW_RUN:         .text "RUN"         ; .byte 0
KW_RENUMBER:    .text "RENUMBER"    ; .byte 0
KW_AUTO:        .text "AUTO"        ; .byte 0
KW_CALL:        .text "CALL"        ; .byte 0
KW_MODE:        .text "MODE"        ; .byte 0
KW_CLS:         .text "CLS"         ; .byte 0
KW_CLG:         .text "CLG"         ; .byte 0
KW_COLOUR:      .text "COLOUR"      ; .byte 0
KW_COLOR:       .text "COLOR"       ; .byte 0
KW_GCOL:        .text "GCOL"        ; .byte 0
KW_MOVE:        .text "MOVE"        ; .byte 0
KW_DRAW:        .text "DRAW"        ; .byte 0
KW_PLOT:        .text "PLOT"        ; .byte 0
KW_VDU:         .text "VDU"         ; .byte 0
KW_SOUND:       .text "SOUND"       ; .byte 0
KW_SAVE:        .text "SAVE"        ; .byte 0
KW_LOAD:        .text "LOAD"        ; .byte 0
KW_CHAIN:       .text "CHAIN"       ; .byte 0
KW_OR:          .text "OR"          ; .byte 0
KW_EOR:         .text "EOR"         ; .byte 0
KW_AND:         .text "AND"         ; .byte 0
KW_NOT:         .text "NOT"         ; .byte 0
KW_DIV:         .text "DIV"         ; .byte 0
KW_MOD:         .text "MOD"         ; .byte 0
KW_TAB:         .text "TAB"         ; .byte 0
KW_SPC:         .text "SPC"         ; .byte 0
KW_ABS:         .text "ABS"         ; .byte 0
KW_SGN:         .text "SGN"         ; .byte 0
KW_RND:         .text "RND"         ; .byte 0
KW_TIME:        .text "TIME"        ; .byte 0
KW_SIN:         .text "SIN"         ; .byte 0
KW_COS:         .text "COS"         ; .byte 0
KW_GET:         .text "GET"         ; .byte 0
KW_INKEY:       .text "INKEY"       ; .byte 0
KW_POINT:       .text "POINT"       ; .byte 0
KW_PAGE:        .text "PAGE"        ; .byte 0
KW_TOP:         .text "TOP"         ; .byte 0
KW_HIMEM:       .text "HIMEM"       ; .byte 0
KW_POS:         .text "POS"         ; .byte 0
KW_VPOS:        .text "VPOS"        ; .byte 0
KW_TRUE:        .text "TRUE"        ; .byte 0
KW_FALSE:       .text "FALSE"       ; .byte 0
KW_LEN:         .text "LEN"         ; .byte 0
KW_ASC:         .text "ASC"         ; .byte 0
KW_VAL:         .text "VAL"         ; .byte 0
KW_CHRS:        .text "CHR$"        ; .byte 0
KW_STRS:        .text "STR$"        ; .byte 0
KW_LEFTS:       .text "LEFT$"       ; .byte 0
KW_RIGHTS:      .text "RIGHT$"      ; .byte 0
KW_MIDS:        .text "MID$"        ; .byte 0
KW_DIM:         .text "DIM"         ; .byte 0
KW_ON:          .text "ON"          ; .byte 0
KW_ERROR:       .text "ERROR"       ; .byte 0
KW_REPORT:      .text "REPORT"      ; .byte 0
KW_TRACE:       .text "TRACE"       ; .byte 0
KW_LISTO:       .text "LISTO"       ; .byte 0
KW_FN:          .text "FN"          ; .byte 0
KW_OFF:         .text "OFF"         ; .byte 0
KW_ERR:         .text "ERR"         ; .byte 0
KW_ERL:         .text "ERL"         ; .byte 0
KW_INSTR:       .text "INSTR"       ; .byte 0
KW_STRINGS:     .text "STRING$"     ; .byte 0
KW_GETS:        .text "GET$"        ; .byte 0
KW_INKEYS:      .text "INKEY$"      ; .byte 0
KW_EVAL:        .text "EVAL"        ; .byte 0
KW_USR:         .text "USR"         ; .byte 0
KW_LOMEM:       .text "LOMEM"       ; .byte 0
KW_COUNT:       .text "COUNT"       ; .byte 0
KW_PI:          .text "PI"          ; .byte 0
KW_INT:         .text "INT"         ; .byte 0
KW_SQR:         .text "SQR"         ; .byte 0
KW_TAN:         .text "TAN"         ; .byte 0
KW_ATN:         .text "ATN"         ; .byte 0
KW_ASN:         .text "ASN"         ; .byte 0
KW_ACS:         .text "ACS"         ; .byte 0
KW_LN:          .text "LN"          ; .byte 0
KW_LOG:         .text "LOG"         ; .byte 0
KW_EXP:         .text "EXP"         ; .byte 0
KW_RAD:         .text "RAD"         ; .byte 0
KW_DEG:         .text "DEG"         ; .byte 0
KW_ORIGIN:      .text "ORIGIN"      ; .byte 0
KW_ENVELOPE:    .text "ENVELOPE"    ; .byte 0
KW_BPUT:        .text "BPUT#"       ; .byte 0
KW_CLOSE:       .text "CLOSE#"      ; .byte 0
KW_OPENIN:      .text "OPENIN"      ; .byte 0
KW_OPENOUT:     .text "OPENOUT"     ; .byte 0
KW_BGET:        .text "BGET#"       ; .byte 0
KW_EOF:         .text "EOF#"        ; .byte 0
KW_EXT:         .text "EXT#"        ; .byte 0
KW_PTR:         .text "PTR#"        ; .byte 0

// BASIC Sign-on & Messages
STR_BASIC_SIGNON:
        .text "BBC BASIC II (12K Program RAM)"
        .byte $0d
        .text "Type *HELP for OS commands, *DEMO for showcase"
        .byte $0d, $0d, 0

STR_ESCAPE:     .text "Escape"          ; .byte $0d, 0
STR_ESCAPE_MSG: .text "Escape"          ; .byte 0
STR_ERR_NONE:   .text "BE6502 BBC BASIC II" ; .byte 0
STR_AT_LINE:    .text " at line "       ; .byte 0
STR_ERR_SYNTAX: .text "Mistake"         ; .byte 0
STR_ERR_NUM:    .text "Bad number"      ; .byte 0
STR_ERR_TYPE:   .text "Type mismatch"   ; .byte 0
STR_ERR_DIV0:   .text "Division by zero"; .byte 0
STR_ERR_LINE:   .text "Bad line"        ; .byte 0
STR_ERR_NOLINE: .text "No such line"    ; .byte 0
STR_ERR_NOROOM: .text "No room"         ; .byte 0
STR_ERR_VARS:   .text "Too many vars"   ; .byte 0
STR_ERR_STACK:  .text "Too deep"        ; .byte 0
STR_ERR_RET:    .text "No GOSUB"        ; .byte 0
STR_ERR_NEXT:   .text "No FOR"          ; .byte 0
STR_ERR_UNTIL:  .text "No REPEAT"       ; .byte 0
STR_ERR_NOPROC: .text "No such PROC"    ; .byte 0
STR_ERR_ENDP:   .text "No PROC"         ; .byte 0
STR_ERR_DATA:   .text "Out of DATA"     ; .byte 0
STR_ERR_NOARR:  .text "No array"        ; .byte 0
STR_ERR_SUB:    .text "Subscript"       ; .byte 0
STR_ERR_DIM:    .text "Bad DIM"         ; .byte 0
STR_ERR_NOFN:   .text "No FN"           ; .byte 0
STR_ERR_NOFN2:  .text "No such FN"      ; .byte 0
STR_ERR_ONRNG:  .text "ON range"        ; .byte 0
STR_ERR_TOOBIG: .text "Too big"         ; .byte 0
STR_ERR_SQR:    .text "-ve root"        ; .byte 0
STR_ERR_LOG:    .text "Log range"       ; .byte 0
STR_ERR_RANGE:  .text "Out of range"    ; .byte 0
STR_ERR_CHAN:   .text "Channel"         ; .byte 0
STR_ERR_ENV:    .text "Bad ENVELOPE"    ; .byte 0
STR_SAVING:     .text "Saving to tape: "; .byte 0
STR_SAVED_OK:   .text "Saved ("         ; .byte 0
STR_BYTES:      .text " bytes)"         ; .byte $0d, 0
STR_LOADING:    .text "Searching tape..." ; .byte $0d, 0
STR_LOADED_OK:  .text "Loaded: "        ; .byte 0
STR_BYTES_CL:   .text " bytes)"         ; .byte $0d, 0

// Built-in *DEMO BBC BASIC program (installed into PAGE by *DEMO)
// Demonstrates MODE 1 (320x200), GCOL, MOVE, DRAW, PLOT 145 (circle), DEF PROC,
// FOR..NEXT, REPEAT..UNTIL, SOUND (MOS 6581 SID), and VIA LEDs (?&6000)!
.macro DEMO_LINE(num, txt) {
        .var raw = txt
        .byte $0d, >num, <num, raw.size() + 5
        .text txt
        .byte 0
}
DEMO_PROGRAM:
        DEMO_LINE(10,  "REM BE6502 BBC BASIC II - MODE 1 (320x256) DEMO")
        DEMO_LINE(20,  "MODE 1:CLG:?&6002=&FF")
        DEMO_LINE(30,  "FOR C%=1 TO 14")
        DEMO_LINE(40,  "  GCOL 0,C%:?&6000=C%")
        DEMO_LINE(50,  "  MOVE 160,128:PLOT 145,C%*7,0")
        DEMO_LINE(60,  "  SOUND 1,-12,48+C%*4,2")
        DEMO_LINE(70,  "NEXT C%")
        DEMO_LINE(80,  "PROCSTAR(160,128,95)")
DEMO_L90:
        .byte $0d, >90, <90, (DEMO_L90E - DEMO_L90)
        .text "PRINT " ; .byte $22 ; .text "DEMO DONE! TRY MODE 0..7 OR LIST" ; .byte $22, 0
DEMO_L90E:
        DEMO_LINE(100, "END")
        DEMO_LINE(200, "DEF PROCSTAR(CX,CY,R)")
        DEMO_LINE(210, "  LOCAL A%,I%")
        DEMO_LINE(220, "  GCOL 0,3")
        DEMO_LINE(230, "  FOR I%=0 TO 11")
        DEMO_LINE(240, "    A%=I%*30")
        DEMO_LINE(250, "    MOVE CX,CY:DRAW CX+COS(RAD(A%))*R,CY+SIN(RAD(A%))*R")
        DEMO_LINE(260, "  NEXT I%")
        DEMO_LINE(270, "ENDPROC")
        .byte $0d, $ff
DEMO_PROGRAM_END:

// ============================================================================
// PART 1B: FP32 FLOATING-POINT ENGINE & SCIENTIFIC MATH LIBRARY
// ============================================================================
// Packed 4-byte float macro (exact 24-bit IEEE/Acorn/MS binary float!):
//   v = 0 -> 00 00 00 00
//   v != 0 -> [e+128, sgn | ((m>>16)&$7F), (m>>8)&$FF, m&$FF]
//   where |v| = (m / 2^24) * 2^e, m in [$800000..$FFFFFF]
.macro FP32(v) {
    .if (v == 0) {
        .byte 0, 0, 0, 0
    } else {
        .var sgn = 0
        .var av = v
        .if (v < 0) {
            .eval sgn = $80
            .eval av = -v
        }
        .var e = floor(log(av) / log(2)) + 1
        .var m = round((av / pow(2, e)) * 16777216)
        .if (m >= 16777216) {
            .eval m = floor(m / 2)
            .eval e = e + 1
        }
        .if (m < 8388608) {
            .eval m = m * 2
            .eval e = e - 1
        }
        .byte (e + 128) & $ff
        .byte sgn | ((floor(m / 65536)) & $7f)
        .byte (floor(m / 256)) & $ff
        .byte m & $ff
    }
}

// --- FP32 Constants ---
FP_C_ZERO:      FP32(0)
FP_C_HALF:      FP32(0.5)
FP_C_ONE:       FP32(1.0)
FP_C_MONE:      FP32(-1.0)
FP_C_TWO:       FP32(2.0)
FP_C_TEN:       FP32(10.0)
FP_C_1E6:       FP32(1000000.0)
FP_C_1E7:       FP32(10000000.0)
FP_C_PI:        FP32(3.14159265358979)
FP_C_HALFPI:    FP32(1.57079632679490)
FP_C_TWOPI:     FP32(6.28318530717959)
FP_C_INV2PI:    FP32(0.15915494309190)
FP_C_PI6:       FP32(0.52359877559830)
FP_C_QUART:     FP32(0.25)
FP_C_DEG2RAD:   FP32(0.01745329251994)
FP_C_RAD2DEG:   FP32(57.2957795130823)
FP_C_LN2:       FP32(0.69314718055995)
FP_C_INV_LN2:   FP32(1.44269504088896)
FP_C_INV_LN10:  FP32(0.43429448190325)
FP_C_SQRT05:    FP32(0.70710678118655)
FP_C_SQRT3:     FP32(1.73205080756888)
FP_C_TAN15:     FP32(0.26794919243112)
FP_C_88:        FP32(88.0)
FP_C_M88:       FP32(-88.0)
FP_C_INV32768:  FP32(0.000030517578125) // 1 / 32768 for RND(1)

// Polynomial tables (count, c_n, c_{n-1}, ..., c_0) for Horner FP_POLY:
// SIN(r) = r * P(r^2), 6 terms up to r^11/11! (exact to 24 bits on [0, pi/2]!)
FP_POLY_SIN:
        .byte 6
        FP32(-1.0 / 39916800.0)
        FP32( 1.0 / 362880.0)
        FP32(-1.0 / 5040.0)
        FP32( 1.0 / 120.0)
        FP32(-1.0 / 6.0)
        FP32( 1.0)

// EXP(r) = P(r), 8 terms up to r^7/7! (exact to 24 bits on [-0.35, +0.35]!)
FP_POLY_EXP:
        .byte 8
        FP32(1.0 / 5040.0)
        FP32(1.0 / 720.0)
        FP32(1.0 / 120.0)
        FP32(1.0 / 24.0)
        FP32(1.0 / 6.0)
        FP32(1.0 / 2.0)
        FP32(1.0)
        FP32(1.0)

// LN(m) = 2*t * P(t^2), 5 terms up to t^8/9 (exact to 24 bits on |t| <= 0.172!)
FP_POLY_LN:
        .byte 5
        FP32(1.0 / 9.0)
        FP32(1.0 / 7.0)
        FP32(1.0 / 5.0)
        FP32(1.0 / 3.0)
        FP32(1.0)

// ATN(t) = t * P(t^2), 6 terms up to t^10/11 (exact to 24 bits on |t| <= 0.268!)
FP_POLY_ATN:
        .byte 6
        FP32(-1.0 / 11.0)
        FP32( 1.0 / 9.0)
        FP32(-1.0 / 7.0)
        FP32( 1.0 / 5.0)
        FP32(-1.0 / 3.0)
        FP32( 1.0)

// 24-bit decimal subtraction tables for F_TO_STR (1000000 down to 1)
FP_D24_HI: .byte floor(1000000/65536), floor(100000/65536), 0, 0, 0, 0, 0
FP_D24_MD: .byte (floor(1000000/256))&$ff, (floor(100000/256))&$ff, >10000, >1000, >100, >10, >1
FP_D24_LO: .byte 1000000&$ff, 100000&$ff, <10000, <1000, <100, <10, <1

// --- Basic FAC / ARG Load, Store, Stack & Manipulation ---
FP_ZERO:
        lda #$00
        sta FAC_EXP
        sta FAC_M2
        sta FAC_M1
        sta FAC_M0
        sta FAC_R
        sta FAC_SGN
        rts

FP_NEG:
        lda FAC_EXP
        beq !fpn_r+
        lda FAC_SGN
        eor #$80
        sta FAC_SGN
!fpn_r: rts

FP_ABS:
        lda #$00
        sta FAC_SGN
        rts

FP_FAC_TO_ARG:
        ldx #$05
!f2a:   lda FAC_EXP,x
        sta ARG_EXP,x
        dex
        bpl !f2a-
        rts

FP_ARG_TO_FAC:
        ldx #$05
!a2f:   lda ARG_EXP,x
        sta FAC_EXP,x
        dex
        bpl !a2f-
        rts

FP_SWAP:
        ldx #$05
!fsw:   lda FAC_EXP,x
        ldy ARG_EXP,x
        sta ARG_EXP,x
        tya
        sta FAC_EXP,x
        dex
        bpl !fsw-
        rts

// Load packed 4-byte float at A(lo)/X(hi) into FAC
FP_LOAD_FAC:
        sta FP_PTR_L
        stx FP_PTR_H
FP_LOAD_FAC_PTR:
        ldy #$00
        lda (FP_PTR_L),y
        beq FP_ZERO
        sta FAC_EXP
        iny
        lda (FP_PTR_L),y
        pha
        and #$80
        sta FAC_SGN
        pla
        ora #$80                // Restore implicit leading 1
        sta FAC_M2
        iny
        lda (FP_PTR_L),y
        sta FAC_M1
        iny
        lda (FP_PTR_L),y
        sta FAC_M0
        lda #$00
        sta FAC_R
        rts

// Load packed 4-byte float at A(lo)/X(hi) into ARG
FP_LOAD_ARG:
        sta FP_PTR_L
        stx FP_PTR_H
FP_LOAD_ARG_PTR:
        ldy #$00
        lda (FP_PTR_L),y
        bne !fla_nz+
        sta ARG_EXP
        sta ARG_M2
        sta ARG_M1
        sta ARG_M0
        sta ARG_R
        sta ARG_SGN
        rts
!fla_nz:
        sta ARG_EXP
        iny
        lda (FP_PTR_L),y
        pha
        and #$80
        sta ARG_SGN
        pla
        ora #$80
        sta ARG_M2
        iny
        lda (FP_PTR_L),y
        sta ARG_M1
        iny
        lda (FP_PTR_L),y
        sta ARG_M0
        lda #$00
        sta ARG_R
        rts

// Store packed 4-byte float from FAC into A(lo)/X(hi)
FP_STORE_FAC:
        sta FP_PTR_L
        stx FP_PTR_H
FP_STORE_FAC_PTR:
        ldy #$00
        lda FAC_EXP
        bne !fsf_nz+
        sta (FP_PTR_L),y
        iny
        sta (FP_PTR_L),y
        iny
        sta (FP_PTR_L),y
        iny
        sta (FP_PTR_L),y
        rts
!fsf_nz:
        sta (FP_PTR_L),y
        iny
        lda FAC_M2
        and #$7f
        ora FAC_SGN
        sta (FP_PTR_L),y
        iny
        lda FAC_M1
        sta (FP_PTR_L),y
        iny
        lda FAC_M0
        sta (FP_PTR_L),y
        rts

// Push packed FAC onto FP_STK ($3E00, 32 entries x 4 B)
FP_PUSH:
        lda FP_SP
        cmp #32
        bcc !fpu_ok+
        lda #<STR_ERR_STACK
        ldx #>STR_ERR_STACK
        jmp RAISE_ERR
!fpu_ok:
        asl
        asl
        clc
        adc #<FP_STK
        sta FP_PTR_L
        lda #>FP_STK
        adc #$00
        sta FP_PTR_H
        inc FP_SP
        jmp FP_STORE_FAC_PTR

// Pop top of FP_STK into ARG
FP_POP_ARG:
        dec FP_SP
        lda FP_SP
        asl
        asl
        clc
        adc #<FP_STK
        sta FP_PTR_L
        lda #>FP_STK
        adc #$00
        sta FP_PTR_H
        jmp FP_LOAD_ARG_PTR

// Pop top of FP_STK into FAC
FP_POP_FAC:
        dec FP_SP
        lda FP_SP
        asl
        asl
        clc
        adc #<FP_STK
        sta FP_PTR_L
        lda #>FP_STK
        adc #$00
        sta FP_PTR_H
        jmp FP_LOAD_FAC_PTR

// --- Normalization, Rounding & Overflow ---
FP_OVERFLOW:
        ldy #20                 // BBC Error 20: Too big
        lda #<STR_ERR_TOOBIG
        ldx #>STR_ERR_TOOBIG
        jmp RAISE_ERR_CODE

FP_NORM:
        lda FAC_M2
        ora FAC_M1
        ora FAC_M0
        ora FAC_R
        bne !fn_lp+
        jmp FP_ZERO
!fn_lp:
        lda FAC_M2
        bmi FP_ROUND            // Bit 7 set -> normalized!
        asl FAC_R
        rol FAC_M0
        rol FAC_M1
        rol FAC_M2
        dec FAC_EXP
        bne !fn_lp-
        jmp FP_ZERO             // Underflow to 0.0

FP_ROUND:
        lda FAC_R
        bpl !fr_done+           // Guard bit < $80 -> no round up
        inc FAC_M0
        bne !fr_done+
        inc FAC_M1
        bne !fr_done+
        inc FAC_M2
        bne !fr_done+
        // Carry out of M2 ($FFFFFF -> $1000000): result is exact $800000 with EXP+1!
        lda #$80
        sta FAC_M2
        inc FAC_EXP
        bne !fr_done+
        jmp FP_OVERFLOW
!fr_done:
        lda #$00
        sta FAC_R
        rts

// --- Integer <-> FP32 Conversions ---
// Signed 16-bit A_L/A_H -> FAC
INT16_TO_F:
        lda A_L
        ora A_H
        bne !i2f_nz+
        jmp FP_ZERO
!i2f_nz:
        lda A_H
        and #$80
        sta FAC_SGN
        bpl !i2f_p+
        jsr NEG16_A
!i2f_p:
        lda #$90                // 16 + 128
        sta FAC_EXP
        lda A_H
        sta FAC_M2
        lda A_L
        sta FAC_M1
        lda #$00
        sta FAC_M0
        sta FAC_R
        jmp FP_NORM

// Unsigned 16-bit A_L/A_H -> FAC (for PAGE/TOP/HIMEM/TIME/&hex)
UINT16_TO_F:
        lda A_L
        ora A_H
        bne !u2f_nz+
        jmp FP_ZERO
!u2f_nz:
        lda #$00
        sta FAC_SGN
        sta FAC_M0
        sta FAC_R
        lda #$90
        sta FAC_EXP
        lda A_H
        sta FAC_M2
        lda A_L
        sta FAC_M1
        jmp FP_NORM

// FAC -> truncated signed 16-bit in A_L/A_H (preserves unsigned $8000..$FFFF too)
F_TO_INT16:
        lda FAC_EXP
        beq !f2i_z+
        cmp #$81
        bcc !f2i_z+             // |x| < 1.0 -> 0
        cmp #$91
        bcs !f2i_big+           // |x| >= 65536
        lda #$90
        sec
        sbc FAC_EXP
        tax                     // shift count 0..15
        lda FAC_M2
        sta A_H
        lda FAC_M1
        sta A_L
        cpx #$00
        beq !f2i_sgn+
!f2i_sh:
        lsr A_H
        ror A_L
        dex
        bne !f2i_sh-
!f2i_sgn:
        lda FAC_SGN
        bpl !f2i_r+
        jmp NEG16_A
!f2i_r: rts
!f2i_z:
        lda #$00
        sta A_L
        sta A_H
        rts
!f2i_big:
        // Low 16 bits for values up to 2^24 (shift M2:M1:M0 left by EXP-$90)
        sec
        sbc #$90
        cmp #$08
        bcs !f2i_clamp+
        tax
        lda FAC_M2
        sta A_H
        lda FAC_M1
        sta A_L
        lda FAC_M0
        sta FP_T0
!f2i_bl:
        asl FP_T0
        rol A_L
        rol A_H
        dex
        bne !f2i_bl-
        jmp !f2i_sgn-
!f2i_clamp:
        lda #$ff
        sta A_L
        lda #$7f
        sta A_H
        jmp !f2i_sgn-

// F_TRUNC: truncate FAC toward zero (clears fractional bits; sets FP_T3!=0 if any bit cleared)
F_TRUNC:
        lda #$00
        sta FP_T3
        sta FAC_R
        lda FAC_EXP
        beq !ft_r+
        cmp #$81
        bcc !ft_lt1+
        cmp #$98
        bcs !ft_r+              // Already >= 2^24 -> exact integer!
        // Clear lowest ($98 - FAC_EXP) bits (1..23) of M2:M1:M0
        lda #$98
        sec
        sbc FAC_EXP
        sta FP_CNT
        // Shift right FP_CNT times into FP_T3 (ORing discarded bits), then shift left FP_CNT!
        tax
!ft_sr:
        lsr FAC_M2
        ror FAC_M1
        ror FAC_M0
        bcc !ft_nc+
        inc FP_T3               // Record nonzero fractional bit!
!ft_nc: dex
        bne !ft_sr-
        ldx FP_CNT
!ft_sl:
        asl FAC_M0
        rol FAC_M1
        rol FAC_M2
        dex
        bne !ft_sl-
!ft_r:  rts
!ft_lt1:
        lda #$01
        sta FP_T3
        jmp FP_ZERO

// F_INT: authentic BBC BASIC INT(x) = floor(x) toward -infinity!
F_INT:
        lda FAC_EXP
        beq !fi_r+
        lda FAC_SGN
        bpl F_TRUNC             // Positive -> floor == truncate!
        jsr F_TRUNC
        lda FP_T3
        beq !fi_r+              // Exact negative integer -> done!
        // Negative with nonzero fraction -> subtract 1.0!
        lda #<FP_C_MONE
        ldx #>FP_C_MONE
        jsr FP_LOAD_ARG
        jmp FP_ADD
!fi_r:  rts

// --- Core FP32 Arithmetic: ADD, SUB, MUL, DIV, CMP ---
// FP_SUB: FAC = ARG - FAC
FP_SUB:
        jsr FP_NEG
        // Fall through into FP_ADD!

// FP_ADD: FAC = ARG + FAC
FP_ADD:
        lda ARG_EXP
        bne !fa_c2+
        rts                     // ARG == 0 -> result is FAC
!fa_c2:
        lda FAC_EXP
        bne !fa_go+
        jmp FP_ARG_TO_FAC       // FAC == 0 -> result is ARG
!fa_go:
        // Ensure FAC_EXP >= ARG_EXP (swap if FAC_EXP < ARG_EXP)
        lda FAC_EXP
        cmp ARG_EXP
        bcs !fa_aln+
        jsr FP_SWAP
!fa_aln:
        lda FAC_EXP
        sec
        sbc ARG_EXP
        cmp #25
        bcs !fa_ret+            // ARG too small to affect FAC
        tax
        lda #$00
        sta ARG_R
        sta FAC_R
        cpx #$00
        beq !fa_op+
!fa_sh:
        lsr ARG_M2
        ror ARG_M1
        ror ARG_M0
        ror ARG_R
        dex
        bne !fa_sh-
!fa_op:
        lda FAC_SGN
        eor ARG_SGN
        bmi !fa_sub+

        // Same signs: add magnitudes (32-bit M2:M1:M0:R)
        lda FAC_R
        clc
        adc ARG_R
        sta FAC_R
        lda FAC_M0
        adc ARG_M0
        sta FAC_M0
        lda FAC_M1
        adc ARG_M1
        sta FAC_M1
        lda FAC_M2
        adc ARG_M2
        sta FAC_M2
        bcc !fa_rnd+
        ror FAC_M2
        ror FAC_M1
        ror FAC_M0
        ror FAC_R
        inc FAC_EXP
        bne !fa_rnd+
        jmp FP_OVERFLOW
!fa_rnd:
        jmp FP_ROUND
!fa_ret:
        rts

!fa_sub:
        // Opposite signs: ensure |FAC| >= |ARG| (compare M2:M1:M0:R)
        lda FAC_M2
        cmp ARG_M2
        bne !fas_c+
        lda FAC_M1
        cmp ARG_M1
        bne !fas_c+
        lda FAC_M0
        cmp ARG_M0
        bne !fas_c+
        lda FAC_R
        cmp ARG_R
!fas_c:
        bcs !fas_do+
        jsr FP_SWAP
!fas_do:
        lda FAC_R
        sec
        sbc ARG_R
        sta FAC_R
        lda FAC_M0
        sbc ARG_M0
        sta FAC_M0
        lda FAC_M1
        sbc ARG_M1
        sta FAC_M1
        lda FAC_M2
        sbc ARG_M2
        sta FAC_M2
        jmp FP_NORM

// FP_MUL: FAC = ARG * FAC
FP_MUL:
        lda FAC_EXP
        beq !fm_z+
        lda ARG_EXP
        beq !fm_z+
        // Sign
        lda FAC_SGN
        eor ARG_SGN
        sta FAC_SGN
        // 16-bit exponent = FAC_EXP + ARG_EXP - 128
        lda #$00
        sta FP_T1
        lda FAC_EXP
        clc
        adc ARG_EXP
        bcc !fm_e1+
        inc FP_T1
!fm_e1:
        sec
        sbc #$80
        sta FP_T0
        lda FP_T1
        sbc #$00
        bmi !fm_z+              // Underflow!
        bne !fm_ov+             // Overflow!
        lda FP_T0
        beq !fm_z+
        sta FAC_EXP

        // 24x24 -> upper 32-bit multiply in FP_P3:P2:P1:P0
        lda #$00
        sta FP_P0
        sta FP_P1
        sta FP_P2
        sta FP_P3
        ldx #24
!fm_lp:
        lsr ARG_M2
        ror ARG_M1
        ror ARG_M0
        bcc !fm_sh+
        lda FP_P1
        clc
        adc FAC_M0
        sta FP_P1
        lda FP_P2
        adc FAC_M1
        sta FP_P2
        lda FP_P3
        adc FAC_M2
        sta FP_P3
!fm_sh:
        ror FP_P3
        ror FP_P2
        ror FP_P1
        ror FP_P0
        dex
        bne !fm_lp-

        lda FP_P3
        sta FAC_M2
        lda FP_P2
        sta FAC_M1
        lda FP_P1
        sta FAC_M0
        lda FP_P0
        sta FAC_R
        jmp FP_NORM
!fm_z:  jmp FP_ZERO
!fm_ov: jmp FP_OVERFLOW

// FP_DIV: FAC = ARG / FAC
FP_DIV:
        lda FAC_EXP
        bne !fd_nz+
        ldy #18                 // BBC Error 18: Division by zero
        lda #<STR_ERR_DIV0
        ldx #>STR_ERR_DIV0
        jmp RAISE_ERR_CODE
!fd_nz:
        lda ARG_EXP
        beq !fm_z-
        // Result sign
        lda FAC_SGN
        eor ARG_SGN
        sta FAC_SGN
        // 16-bit exp = ARG_EXP - FAC_EXP + 128
        lda #$00
        sta FP_T1
        lda ARG_EXP
        sec
        sbc FAC_EXP
        bcs !fd_e1+
        dec FP_T1
!fd_e1:
        clc
        adc #$80
        sta FP_T0
        bcc !fd_e2+
        inc FP_T1
!fd_e2:
        // Initialize quotient FP_P2:P1:P0 = 0, remainder extra bit FP_T2 = 0
        lda #$00
        sta FP_P0
        sta FP_P1
        sta FP_P2
        sta FP_T2

        // Initial check: is ARG_M >= FAC_M?
        lda ARG_M0
        sec
        sbc FAC_M0
        lda ARG_M1
        sbc FAC_M1
        lda ARG_M2
        sbc FAC_M2
        bcc !fd_lt+
        // ARG_M >= FAC_M -> subtract, exp += 1, first quotient bit = 1, 23 more mantissa bits
        lda ARG_M0
        sec
        sbc FAC_M0
        sta ARG_M0
        lda ARG_M1
        sbc FAC_M1
        sta ARG_M1
        lda ARG_M2
        sbc FAC_M2
        sta ARG_M2
        inc FP_T0
        bne !fd_e3+
        inc FP_T1
!fd_e3:
        lda #$01
        sta FP_P0
        lda #23
        sta FP_CNT
        jmp !fd_echeck+
!fd_lt:
        lda #24
        sta FP_CNT

!fd_echeck:
        // Check exponent range
        lda FP_T1
        bmi !fm_z-              // Underflow
        bne !fm_ov-             // Overflow
        lda FP_T0
        beq !fm_z-
        sta FAC_EXP

        // Produce remaining mantissa bits into FP_P2:P1:P0
!fd_lp:
        asl ARG_M0
        rol ARG_M1
        rol ARG_M2
        rol FP_T2
        // Trial subtract (FP_T2:ARG_M2:M1:M0) - (0:FAC_M2:M1:M0)
        lda ARG_M0
        sec
        sbc FAC_M0
        sta FP_T3               // temp lo
        lda ARG_M1
        sbc FAC_M1
        pha
        lda ARG_M2
        sbc FAC_M2
        tax
        lda FP_T2
        sbc #$00
        bcc !fd_b0+
        // >= divisor: commit remainder & shift 1 into quotient
        sta FP_T2
        stx ARG_M2
        pla
        sta ARG_M1
        lda FP_T3
        sta ARG_M0
        sec
        jmp !fd_shq+
!fd_b0:
        pla
        clc
!fd_shq:
        rol FP_P0
        rol FP_P1
        rol FP_P2
        dec FP_CNT
        bne !fd_lp-

        // 25th bit (guard bit for clean rounding!)
        asl ARG_M0
        rol ARG_M1
        rol ARG_M2
        rol FP_T2
        lda ARG_M0
        sec
        sbc FAC_M0
        lda ARG_M1
        sbc FAC_M1
        lda ARG_M2
        sbc FAC_M2
        lda FP_T2
        sbc #$00
        lda #$00
        ror                     // C -> bit 7 ($80 if >= half, else $00)
        sta FAC_R

        lda FP_P2
        sta FAC_M2
        lda FP_P1
        sta FAC_M1
        lda FP_P0
        sta FAC_M0
        jmp FP_ROUND

// FP_CMP: compare ARG vs FAC.
// Returns A = $00 (ARG==FAC), $01 (ARG>FAC), $FF (ARG<FAC). Sets N and Z flags!
FP_CMP:
        lda ARG_EXP
        bne !fc_an+
        // ARG == 0
        lda FAC_EXP
        beq !fc_eq+
        lda FAC_SGN
        bmi !fc_gt+             // 0 > negative
        jmp !fc_lt+             // 0 < positive
!fc_an:
        lda FAC_EXP
        bne !fc_bn+
        // FAC == 0, ARG != 0
        lda ARG_SGN
        bmi !fc_lt+
        jmp !fc_gt+
!fc_bn:
        // Both nonzero: check signs
        lda ARG_SGN
        eor FAC_SGN
        bpl !fc_same+
        lda ARG_SGN
        bmi !fc_lt+             // neg < pos
        jmp !fc_gt+             // pos > neg
!fc_same:
        // Same sign: compare magnitude (EXP, M2, M1, M0)
        lda ARG_EXP
        cmp FAC_EXP
        bne !fc_mag+
        lda ARG_M2
        cmp FAC_M2
        bne !fc_mag+
        lda ARG_M1
        cmp FAC_M1
        bne !fc_mag+
        lda ARG_M0
        cmp FAC_M0
        beq !fc_eq+
!fc_mag:
        // C=1 means |ARG| > |FAC|, C=0 means |ARG| < |FAC|
        bcs !fc_agt+
        // |ARG| < |FAC|
        lda ARG_SGN
        bmi !fc_gt+             // If both negative, smaller mag is GREATER!
        jmp !fc_lt+
!fc_agt:
        lda ARG_SGN
        bmi !fc_lt+
!fc_gt: lda #$01
        rts
!fc_eq: lda #$00
        rts
!fc_lt: lda #$ff
        rts

// --- FP32 Decimal Parsing & Formatting ---
// PARSE_NUM: Parse int / decimal / scientific literal at IP -> FAC
PARSE_NUM:
        jsr SKIP_WS
        jsr FP_ZERO
        lda #$00
        sta FP_T0               // saw_dot
        sta FP_T1               // frac_digits
        sta FP_T2               // digit_count
!pn_lp:
        ldy #$00
        lda (IP_L),y
        cmp #'.'
        beq !pn_dot+
        cmp #'0'
        bcc !pn_exp+
        cmp #('9' + 1)
        bcs !pn_exp+
        // Digit d = A - '0'
        sec
        sbc #'0'
        pha
        inc FP_T2
        lda FP_T0
        beq !pn_mul+
        inc FP_T1               // frac_digits++
!pn_mul:
        // Save FP_T0..T2 across FP_MUL/FP_ADD (FP_MUL clobbers FP_T0..T1!)
        lda FP_T0
        pha
        lda FP_T1
        pha
        lda FP_T2
        pha
        // FAC = FAC * 10.0 + digit
        lda #<FP_C_TEN
        ldx #>FP_C_TEN
        jsr FP_LOAD_ARG
        jsr FP_MUL
        // Retrieve digit at SP+4 (pushed before T0,T1,T2)
        tsx
        lda $0104,x
        beq !pn_zadd+
        sta A_L
        lda #$00
        sta A_H
        jsr FP_PUSH
        jsr INT16_TO_F
        jsr FP_POP_ARG
        jsr FP_ADD
!pn_zadd:
        pla
        sta FP_T2
        pla
        sta FP_T1
        pla
        sta FP_T0
        pla                     // Discard digit
        jsr INC_IP
        jmp !pn_lp-

!pn_dot:
        lda FP_T0
        bne !pn_exp+            // Second dot stops number
        lda #$01
        sta FP_T0
        jsr INC_IP
        jmp !pn_lp-

!pn_exp:
        lda FP_T2
        bne !pn_chke+
        lda #<STR_ERR_NUM
        ldx #>STR_ERR_NUM
        jmp RAISE_ERR
!pn_chke:
        // Check for optional scientific notation 'E'/'e' [+|-] digits
        lda #$00
        sta FP_T3               // exp_val = 0
        sta FP_SGN              // exp_sgn = 0 (positive)
        ldy #$00
        lda (IP_L),y
        cmp #'E'
        beq !pn_ge+
        cmp #'e'
        bne !pn_scale+
!pn_ge:
        // Peek ahead: valid exponent needs optional +/- followed by digit
        ldy #$01
        lda (IP_L),y
        cmp #'+'
        beq !pn_es2+
        cmp #'-'
        beq !pn_es2+
        cmp #'0'
        bcc !pn_scale+
        cmp #('9' + 1)
        bcs !pn_scale+
        jmp !pn_ec+
!pn_es2:
        iny
        lda (IP_L),y
        cmp #'0'
        bcc !pn_scale+
        cmp #('9' + 1)
        bcs !pn_scale+
!pn_ec:
        jsr INC_IP              // Consume 'E'/'e'
        ldy #$00
        lda (IP_L),y
        cmp #'+'
        beq !pn_ep+
        cmp #'-'
        bne !pn_ed+
        lda #$80
        sta FP_SGN
!pn_ep: jsr INC_IP
!pn_ed:
        ldy #$00
        lda (IP_L),y
        cmp #'0'
        bcc !pn_esgn+
        cmp #('9' + 1)
        bcs !pn_esgn+
        sec
        sbc #'0'
        sta FP_T0
        // exp_val = exp_val * 10 + digit (clamp to 60)
        lda FP_T3
        cmp #6
        bcs !pn_esk+
        asl
        sta FP_T2
        asl
        asl
        clc
        adc FP_T2
        adc FP_T0
        sta FP_T3
!pn_esk:
        jsr INC_IP
        jmp !pn_ed-

!pn_esgn:
        lda FP_SGN
        bpl !pn_scale+
        lda #$00
        sec
        sbc FP_T3
        sta FP_T3               // Signed 8-bit exp_val

!pn_scale:
        // net_exp (signed 8-bit) = FP_T3 - FP_T1 (frac_digits)
        lda FP_T3
        sec
        sbc FP_T1
        beq !pn_done+
        bmi !pn_div10+
        // Multiply by 10.0 A times
        sta FP_CNT
!pn_m10:
        lda FP_CNT
        pha
        lda #<FP_C_TEN
        ldx #>FP_C_TEN
        jsr FP_LOAD_ARG
        jsr FP_MUL
        pla
        sta FP_CNT
        lda ERR_FLAG
        bne !pn_done+
        dec FP_CNT
        bne !pn_m10-
!pn_done:
        rts
!pn_div10:
        eor #$ff
        clc
        adc #$01
        sta FP_CNT
!pn_d10:
        lda FP_CNT
        pha
        jsr FP_FAC_TO_ARG
        lda #<FP_C_TEN
        ldx #>FP_C_TEN
        jsr FP_LOAD_FAC
        jsr FP_DIV
        pla
        sta FP_CNT
        lda ERR_FLAG
        bne !pn_done-
        dec FP_CNT
        bne !pn_d10-
        rts

// F_TO_STR: Format FAC into clean BBC BASIC ASCII string in STRBUF (length in STR_LEN)
F_TO_STR:
        lda FAC_EXP
        bne !fs_nz+
        lda #'0'
        sta STRBUF
        lda #$00
        sta STRBUF+1
        lda #$01
        sta STR_LEN
        rts
!fs_nz:
        // Save sign & work with |FAC|
        lda FAC_SGN
        pha                     // Push original sign
        lda #$00
        sta FAC_SGN
        lda #$06
        sta FP_SGN              // dec_exp = 6 (signed 8-bit)

        // Scale FAC into [1000000.0, 10000000.0)
!fs_hi:
        lda #<FP_C_1E7
        ldx #>FP_C_1E7
        jsr FP_LOAD_ARG
        jsr FP_CMP              // ARG (1e7) vs FAC
        beq !fs_div+            // 1e7 == FAC -> divide by 10
        bpl !fs_lo+             // 1e7 > FAC -> < 1e7, check lower bound!
!fs_div:
        lda FP_SGN
        pha
        jsr FP_FAC_TO_ARG
        lda #<FP_C_TEN
        ldx #>FP_C_TEN
        jsr FP_LOAD_FAC
        jsr FP_DIV
        pla
        sta FP_SGN
        inc FP_SGN
        jmp !fs_hi-

!fs_lo:
        lda #<FP_C_1E6
        ldx #>FP_C_1E6
        jsr FP_LOAD_ARG
        jsr FP_CMP              // ARG (1e6) vs FAC
        beq !fs_rnd+            // 1e6 == FAC -> in range!
        bmi !fs_rnd+            // 1e6 < FAC -> in range!
        lda FP_SGN
        pha
        lda #<FP_C_TEN
        ldx #>FP_C_TEN
        jsr FP_LOAD_ARG
        jsr FP_MUL
        pla
        sta FP_SGN
        dec FP_SGN
        jmp !fs_lo-

!fs_rnd:
        // Round to nearest integer (+0.5) ONLY when FAC_EXP < $98 (i.e. < 2^23, has frac bits).
        // When FAC_EXP >= $98 (>= 8388608), FAC is already an integer; adding 0.5 would round up!
        lda FAC_EXP
        cmp #$98
        bcs !fs_dig0+
        lda FP_SGN
        pha
        lda #<FP_C_HALF
        ldx #>FP_C_HALF
        jsr FP_LOAD_ARG
        jsr FP_ADD
        // Re-check if rounding pushed FAC >= 10000000.0!
        lda #<FP_C_1E7
        ldx #>FP_C_1E7
        jsr FP_LOAD_ARG
        jsr FP_CMP
        beq !fs_rov+
        bpl !fs_rok+
!fs_rov:
        jsr FP_FAC_TO_ARG
        lda #<FP_C_TEN
        ldx #>FP_C_TEN
        jsr FP_LOAD_FAC
        jsr FP_DIV
        pla
        clc
        adc #$01
        pha
!fs_rok:
        pla
        sta FP_SGN              // Final signed dec_exp!

!fs_dig0:
        // Extract 24-bit integer N = floor(FAC) into FP_P2:P1:P0
        lda FAC_M2
        sta FP_P2
        lda FAC_M1
        sta FP_P1
        lda FAC_M0
        sta FP_P0
        lda #$98
        sec
        sbc FAC_EXP
        tax
        beq !fs_dig+
!fs_sh:
        lsr FP_P2
        ror FP_P1
        ror FP_P0
        dex
        bne !fs_sh-

!fs_dig:
        // Convert 24-bit FP_P2:P1:P0 into 7 ASCII digits in FP_TMP[0..6] (preserves STRBUF2!)
        ldx #$00
!fs_dl:
        lda #'0'
        sta FP_T0
!fs_ds:
        lda FP_P0
        sec
        sbc FP_D24_LO,x
        sta FP_T1
        lda FP_P1
        sbc FP_D24_MD,x
        sta FP_T2
        lda FP_P2
        sbc FP_D24_HI,x
        bcc !fs_de+
        sta FP_P2
        lda FP_T2
        sta FP_P1
        lda FP_T1
        sta FP_P0
        inc FP_T0
        jmp !fs_ds-
!fs_de:
        lda FP_T0
        sta FP_TMP,x
        inx
        cpx #$07
        bne !fs_dl-

        // Strip trailing '0's -> sig_len in FP_T0 (1..7)
        ldx #$06
!fs_st:
        lda FP_TMP,x
        cmp #'0'
        bne !fs_sg+
        cpx #$00
        beq !fs_sg+
        dex
        jmp !fs_st-
!fs_sg:
        inx
        stx FP_T0               // sig_len (1..7)

        // Start building output in STRBUF (index Y)
        ldy #$00
        pla                     // Pop original sign
        bpl !fs_pos+
        lda #'-'
        sta STRBUF,y
        iny
!fs_pos:
        // Decide format based on signed dec_exp (FP_SGN):
        //   0 <= dec_exp <= 6  -> fixed >= 1
        //  -2 <= dec_exp < 0   -> fixed 0.xxx
        //   otherwise          -> scientific d.dddE+/-ee
        lda FP_SGN
        bmi !fs_negexp+
        cmp #$07
        bcs !fs_sci+

        // Fixed >= 1: emit FP_TMP[0..dec_exp], then optional '.' + remaining sig digits
        tax                     // dec_exp (0..6)
        stx FP_T1
        ldx #$00
!fs_f1:
        lda FP_TMP,x
        sta STRBUF,y
        iny
        cpx FP_T1
        beq !fs_f1d+
        inx
        jmp !fs_f1-
!fs_f1d:
        inx                     // Next digit index = dec_exp + 1
        cpx FP_T0
        bcc !fs_f1dot+
        jmp !fs_fin+            // No fractional digits needed!
!fs_f1dot:
        lda #'.'
        sta STRBUF,y
        iny
!fs_f2:
        lda FP_TMP,x
        sta STRBUF,y
        iny
        inx
        cpx FP_T0
        bcc !fs_f2-
        jmp !fs_fin+

!fs_negexp:
        // Check if dec_exp >= -2 ($FE or $FF)
        cmp #$fe
        bcc !fs_sci+
        lda #'0'
        sta STRBUF,y
        iny
        lda #'.'
        sta STRBUF,y
        iny
        lda FP_SGN
        cmp #$fe
        bne !fs_nz0+
        lda #'0'
        sta STRBUF,y
        iny
!fs_nz0:
        ldx #$00
!fs_f3:
        lda FP_TMP,x
        sta STRBUF,y
        iny
        inx
        cpx FP_T0
        bcc !fs_f3-
        jmp !fs_fin+

!fs_sci:
        // Scientific: d[0], optional '.' + d[1..sig_len-1], 'E', [-], |dec_exp|
        lda FP_TMP
        sta STRBUF,y
        iny
        lda FP_T0
        cmp #$02
        bcc !fs_se+
        lda #'.'
        sta STRBUF,y
        iny
        ldx #$01
!fs_sl:
        lda FP_TMP,x
        sta STRBUF,y
        iny
        inx
        cpx FP_T0
        bcc !fs_sl-
!fs_se:
        lda #'E'
        sta STRBUF,y
        iny
        lda FP_SGN
        bpl !fs_ep+
        eor #$ff
        clc
        adc #$01
        pha
        lda #'-'
        sta STRBUF,y
        iny
        pla
!fs_ep:
        // Emit 1 or 2 decimal digits of |dec_exp| (0..38)
        ldx #$00
!fs_e10:
        cmp #10
        bcc !fs_eo+
        sec
        sbc #10
        inx
        jmp !fs_e10-
!fs_eo:
        pha
        txa
        beq !fs_e1+
        ora #'0'
        sta STRBUF,y
        iny
!fs_e1:
        pla
        ora #'0'
        sta STRBUF,y
        iny

!fs_fin:
        lda #$00
        sta STRBUF,y
        sty STR_LEN
        rts

// --- Shared Horner Polynomial Evaluator ---
// FP_POLY: Evaluate polynomial at A(lo)/X(hi) at x = FAC!
// Table format: .byte count, FP32(c_n), FP32(c_{n-1}), ..., FP32(c_0)
// Saves x on FP_STK; returns P(x) in FAC!
FP_POLY:
        // Save table ptr A(lo)/X(hi) across FP_PUSH (FP_PUSH uses FP_PTR_L/H!)
        pha
        txa
        pha
        jsr FP_PUSH             // FP_STK top = x
        pla
        sta FP_PTR_H
        pla
        sta FP_PTR_L
        ldy #$00
        lda (FP_PTR_L),y        // count
        tax
        // Advance table ptr +1 to first coefficient c_n
        inc FP_PTR_L
        bne !fpl_1+
        inc FP_PTR_H
!fpl_1:
        // Load c_n into FAC
        txa
        pha                     // Push remaining count
        lda FP_PTR_L
        pha
        lda FP_PTR_H
        pha
        jsr FP_LOAD_FAC_PTR
        pla
        sta FP_PTR_H
        pla
        sta FP_PTR_L
        pla
        tax
        dex
        beq !fpl_done+
!fpl_lp:
        // Advance table ptr += 4
        lda FP_PTR_L
        clc
        adc #$04
        sta FP_PTR_L
        bcc !fpl_2+
        inc FP_PTR_H
!fpl_2:
        txa
        pha
        lda FP_PTR_L
        pha
        lda FP_PTR_H
        pha
        // Peek x from FP_STK top into ARG, FAC = FAC * x
        dec FP_SP
        jsr FP_POP_ARG_PEEK
        jsr FP_MUL
        // Load next coeff into ARG and add!
        tsx
        lda $0101,x             // FP_PTR_H
        sta FP_PTR_H
        lda $0102,x             // FP_PTR_L
        sta FP_PTR_L
        jsr FP_LOAD_ARG_PTR
        jsr FP_ADD
        pla
        sta FP_PTR_H
        pla
        sta FP_PTR_L
        pla
        tax
        dex
        bne !fpl_lp-
!fpl_done:
        dec FP_SP               // Discard x from FP_STK
        rts

// Helper: load FP_STK[FP_SP] (already decremented then re-incremented) into ARG
FP_POP_ARG_PEEK:
        lda FP_SP
        asl
        asl
        clc
        adc #<FP_STK
        sta FP_PTR_L
        lda #>FP_STK
        adc #$00
        sta FP_PTR_H
        inc FP_SP
        jmp FP_LOAD_ARG_PTR

// --- Scientific Math Functions (SQR, LN, LOG, EXP, SIN, COS, TAN, ATN, ASN, ACS, RAD, DEG, POW) ---
// FP_SQR: SQR(x) via exponent halving + 4 Newton-Raphson iterations
FP_SQR:
        lda FAC_EXP
        bne !fsq_nz+
        rts                     // SQR(0) = 0
!fsq_nz:
        lda FAC_SGN
        bpl !fsq_pos+
        ldy #21                 // BBC Error 21: -ve root
        lda #<STR_ERR_SQR
        ldx #>STR_ERR_SQR
        jmp RAISE_ERR_CODE
!fsq_pos:
        // Save x in FP_TMP
        lda #<FP_TMP
        ldx #>FP_TMP
        jsr FP_STORE_FAC
        // Initial guess y0: halve unbiased exponent ((EXP - $80) >> 1) + $80 + 1
        lda FAC_EXP
        sec
        sbc #$80
        cmp #$80                // Sign-extend for arithmetic shift right!
        ror
        clc
        adc #$81
        sta FAC_EXP
        // 4 Newton-Raphson steps: y = 0.5 * (y + x / y)
        lda #$04
!fsq_lp:
        pha
        // Save y in FP_TMP2
        lda #<FP_TMP2
        ldx #>FP_TMP2
        jsr FP_STORE_FAC
        // ARG = x, FAC = y -> FAC = x / y
        lda #<FP_TMP
        ldx #>FP_TMP
        jsr FP_LOAD_ARG
        jsr FP_DIV
        // FAC = y + x / y
        lda #<FP_TMP2
        ldx #>FP_TMP2
        jsr FP_LOAD_ARG
        jsr FP_ADD
        // Divide by 2 (decrement exponent!)
        dec FAC_EXP
        pla
        sec
        sbc #$01
        bne !fsq_lp-
        rts

// FP_LN: LN(x) = ln(m) + e * ln(2), with m in [sqrt(0.5), sqrt(2)]
FP_LN:
        lda FAC_EXP
        beq !fln_e0+
        lda FAC_SGN
        bpl !fln_p0+
!fln_e0:
        jmp !fln_err+
!fln_p0:
        // Extract unbiased exponent e = FAC_EXP - $80 (signed 8-bit)
        lda FAC_EXP
        sec
        sbc #$80
        pha                     // Push signed e
        lda #$80
        sta FAC_EXP             // Now m in [0.5, 1.0)
        // If m < sqrt(0.5), double m (exp=$81) and decrement e!
        lda #<FP_C_SQRT05
        ldx #>FP_C_SQRT05
        jsr FP_LOAD_ARG
        jsr FP_CMP              // sqrt(0.5) vs m
        bmi !fln_ok+            // sqrt(0.5) < m -> OK
        beq !fln_ok+
        inc FAC_EXP             // m *= 2
        pla
        sec
        sbc #$01
        pha
!fln_ok:
        // Save m in FP_TMP; compute t = (m - 1) / (m + 1)
        lda #<FP_TMP
        ldx #>FP_TMP
        jsr FP_STORE_FAC
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jsr FP_LOAD_ARG
        jsr FP_ADD              // m + 1
        jsr FP_PUSH             // FP_STK: m + 1
        lda #<FP_TMP
        ldx #>FP_TMP
        jsr FP_LOAD_ARG         // ARG = m
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jsr FP_LOAD_FAC         // FAC = 1
        jsr FP_SUB              // m - 1
        jsr FP_SWAP             // ARG = m - 1
        jsr FP_POP_FAC          // FAC = m + 1
        jsr FP_DIV              // FAC = t = (m - 1) / (m + 1)
        jsr FP_PUSH             // FP_STK: t
        // Compute t^2
        jsr FP_FAC_TO_ARG
        jsr FP_MUL              // FAC = t^2
        // Evaluate P(t^2) = 1 + t^2/3 + t^4/5 + t^6/7 + t^8/9
        lda #<FP_POLY_LN
        ldx #>FP_POLY_LN
        jsr FP_POLY
        // Multiply by 2 * t
        jsr FP_POP_ARG          // ARG = t
        jsr FP_MUL
        lda FAC_EXP
        beq !fln_ae+
        inc FAC_EXP             // * 2!
!fln_ae:
        // Add e * ln(2)
        jsr FP_PUSH             // FP_STK: ln(m)
        pla                     // Pop signed 8-bit e
        sta A_L
        bmi !fln_en+
        lda #$00
        jmp !fln_ef+
!fln_en:
        lda #$ff
!fln_ef:
        sta A_H
        jsr INT16_TO_F          // FAC = float(e)
        lda #<FP_C_LN2
        ldx #>FP_C_LN2
        jsr FP_LOAD_ARG
        jsr FP_MUL              // e * ln(2)
        jsr FP_POP_ARG          // ARG = ln(m)
        jmp FP_ADD
!fln_err:
        ldy #22                 // BBC Error 22: Log range
        lda #<STR_ERR_LOG
        ldx #>STR_ERR_LOG
        jmp RAISE_ERR_CODE

// FP_LOG: LOG10(x) = LN(x) * (1 / LN(10))
FP_LOG:
        jsr FP_LN
        lda ERR_FLAG
        bne !flg_r+
        lda #<FP_C_INV_LN10
        ldx #>FP_C_INV_LN10
        jsr FP_LOAD_ARG
        jmp FP_MUL
!flg_r: rts

// FP_EXP: EXP(x) = 2^k * exp(r), where k = round(x / ln2), |r| <= 0.347
FP_EXP:
        // Check x > 88 -> overflow; x < -88 -> 0.0
        lda #<FP_C_88
        ldx #>FP_C_88
        jsr FP_LOAD_ARG
        jsr FP_CMP              // 88 vs x
        bpl !fex_lo+
        jmp FP_OVERFLOW
!fex_lo:
        lda #<FP_C_M88
        ldx #>FP_C_M88
        jsr FP_LOAD_ARG
        jsr FP_CMP              // -88 vs x
        bmi !fex_go+
        jmp FP_ZERO
!fex_go:
        jsr FP_PUSH             // FP_STK: x
        // k = floor(x / ln(2) + 0.5)
        lda #<FP_C_INV_LN2
        ldx #>FP_C_INV_LN2
        jsr FP_LOAD_ARG
        jsr FP_MUL
        lda #<FP_C_HALF
        ldx #>FP_C_HALF
        jsr FP_LOAD_ARG
        jsr FP_ADD
        jsr F_INT               // FAC = float(k)
        jsr F_TO_INT16
        lda A_L
        pha                     // Push signed 8-bit k
        // r = x - k * ln(2)
        lda #<FP_C_LN2
        ldx #>FP_C_LN2
        jsr FP_LOAD_ARG
        jsr FP_MUL              // FAC = k * ln(2)
        jsr FP_POP_ARG          // ARG = x
        jsr FP_SUB              // FAC = r = x - k * ln(2)
        // Evaluate exp(r) via 8-term Horner polynomial
        lda #<FP_POLY_EXP
        ldx #>FP_POLY_EXP
        jsr FP_POLY
        // Scale exponent by +k (signed 8-bit)!
        pla
        ldx FAC_EXP
        beq !fex_done+
        clc
        adc FAC_EXP
        sta FAC_EXP
!fex_done:
        rts

// FP_COS: COS(x) = SIN(x + PI/2)
FP_COS:
        lda #<FP_C_HALFPI
        ldx #>FP_C_HALFPI
        jsr FP_LOAD_ARG
        jsr FP_ADD
        // Fall through into FP_SIN!

// FP_SIN: SIN(x) (radians) via modulo-2pi folding to [0, pi/2] + 6-term odd polynomial
FP_SIN:
        lda FAC_EXP
        bne !fsi_go+
        rts
!fsi_go:
        // u = x / (2*pi)
        lda #<FP_C_INV2PI
        ldx #>FP_C_INV2PI
        jsr FP_LOAD_ARG
        jsr FP_MUL
        // u = u - floor(u) -> u in [0, 1)
        jsr FP_PUSH             // FP_STK: u
        jsr F_INT               // floor(u)
        jsr FP_POP_ARG          // ARG = u
        jsr FP_SUB              // FAC = frac(u) in [0, 1)

        // Track output sign (0 = +, $80 = -) on 6502 stack
        lda #$00
        pha
        // If u >= 0.5: flip sign & u = u - 0.5
        lda #<FP_C_HALF
        ldx #>FP_C_HALF
        jsr FP_LOAD_ARG
        jsr FP_CMP              // 0.5 vs u
        beq !fsi_h+
        bpl !fsi_q+             // 0.5 > u -> u < 0.5
!fsi_h:
        pla
        eor #$80
        pha
        jsr FP_SWAP             // ARG = u, FAC = 0.5
        jsr FP_SUB              // u = u - 0.5 (now in [0, 0.5))
!fsi_q:
        // If u > 0.25: u = 0.5 - u (now in [0, 0.25])
        lda #<FP_C_QUART
        ldx #>FP_C_QUART
        jsr FP_LOAD_ARG
        jsr FP_CMP              // 0.25 vs u
        bpl !fsi_r+             // 0.25 >= u
        lda #<FP_C_HALF
        ldx #>FP_C_HALF
        jsr FP_LOAD_ARG
        jsr FP_SUB              // FAC = 0.5 - u
!fsi_r:
        // r = u * 2*pi (now r in [0, pi/2])
        lda #<FP_C_TWOPI
        ldx #>FP_C_TWOPI
        jsr FP_LOAD_ARG
        jsr FP_MUL
        jsr FP_PUSH             // FP_STK: r
        jsr FP_FAC_TO_ARG
        jsr FP_MUL              // FAC = r^2
        lda #<FP_POLY_SIN
        ldx #>FP_POLY_SIN
        jsr FP_POLY
        jsr FP_POP_ARG          // ARG = r
        jsr FP_MUL              // FAC = r * P(r^2)
        pla
        beq !fsi_done+
        jsr FP_NEG
!fsi_done:
        rts

// FP_TAN: TAN(x) = SIN(x) / COS(x)
FP_TAN:
        jsr FP_PUSH             // FP_STK: x
        jsr FP_SIN
        jsr FP_PUSH             // FP_STK: sin(x), x
        // Load x (below sin(x)) into FAC
        lda FP_SP
        sec
        sbc #$02
        asl
        asl
        clc
        adc #<FP_STK
        sta FP_PTR_L
        lda #>FP_STK
        adc #$00
        sta FP_PTR_H
        jsr FP_LOAD_FAC_PTR
        jsr FP_COS
        jsr FP_POP_ARG          // ARG = sin(x)
        dec FP_SP               // Discard x
        jmp FP_DIV

// FP_ATN: ATN(x) via range reduction to [0, tan(pi/12)] + 6-term odd polynomial
FP_ATN:
        lda FAC_EXP
        bne !fat_go+
        rts
!fat_go:
        // Save sign & flags (b7 = neg, b0 = recip (>1), b1 = shift (>tan15))
        lda FAC_SGN
        and #$80
        pha                     // Push flags
        lda #$00
        sta FAC_SGN             // |x|

        // If |x| > 1.0: x = 1 / x, set bit 0
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jsr FP_LOAD_ARG
        jsr FP_CMP              // 1.0 vs |x|
        bpl !fat_c2+
        pla
        ora #$01
        pha
        jsr FP_DIV              // 1.0 / |x|
!fat_c2:
        // If x > tan(15 deg): x = (sqrt(3)*x - 1) / (x + sqrt(3)), set bit 1
        lda #<FP_C_TAN15
        ldx #>FP_C_TAN15
        jsr FP_LOAD_ARG
        jsr FP_CMP              // tan15 vs x
        bpl !fat_poly+
        pla
        ora #$02
        pha
        jsr FP_PUSH             // FP_STK: x
        lda #<FP_C_SQRT3
        ldx #>FP_C_SQRT3
        jsr FP_LOAD_ARG
        jsr FP_ADD              // x + sqrt(3)
        jsr FP_PUSH             // FP_STK: denom, x
        // Compute num = sqrt(3)*x - 1
        lda FP_SP
        sec
        sbc #$02
        asl
        asl
        clc
        adc #<FP_STK
        sta FP_PTR_L
        lda #>FP_STK
        adc #$00
        sta FP_PTR_H
        jsr FP_LOAD_FAC_PTR     // FAC = x
        lda #<FP_C_SQRT3
        ldx #>FP_C_SQRT3
        jsr FP_LOAD_ARG
        jsr FP_MUL              // sqrt(3)*x
        jsr FP_SWAP             // ARG = sqrt(3)*x
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jsr FP_LOAD_FAC
        jsr FP_SUB              // FAC = sqrt(3)*x - 1
        jsr FP_SWAP             // ARG = num
        jsr FP_POP_FAC          // FAC = denom
        dec FP_SP               // Discard old x
        jsr FP_DIV              // FAC = t

!fat_poly:
        jsr FP_PUSH             // FP_STK: t
        jsr FP_FAC_TO_ARG
        jsr FP_MUL              // t^2
        lda #<FP_POLY_ATN
        ldx #>FP_POLY_ATN
        jsr FP_POLY
        jsr FP_POP_ARG          // ARG = t
        jsr FP_MUL              // FAC = atn(t)

        // Undo shift (+ pi/6 if bit 1 set)
        pla
        pha
        and #$02
        beq !fat_ur+
        lda #<FP_C_PI6
        ldx #>FP_C_PI6
        jsr FP_LOAD_ARG
        jsr FP_ADD
!fat_ur:
        // Undo recip (pi/2 - res if bit 0 set)
        pla
        pha
        and #$01
        beq !fat_us+
        lda #<FP_C_HALFPI
        ldx #>FP_C_HALFPI
        jsr FP_LOAD_ARG
        jsr FP_SUB
!fat_us:
        // Restore sign (bit 7)
        pla
        bpl !fat_r+
        jsr FP_NEG
!fat_r: rts

// FP_ASN: ASN(x) = ATN(x / SQR(1 - x^2))
FP_ASN:
        jsr FP_PUSH             // FP_STK: x
        // Check |x| <= 1.0
        lda #$00
        sta FAC_SGN
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jsr FP_LOAD_ARG
        jsr FP_CMP              // 1.0 vs |x|
        bmi !fas_err+           // |x| > 1.0 -> error!
        beq !fas_one+           // |x| == 1.0 -> +-pi/2
        // Compute SQR(1 - x^2)
        jsr FP_FAC_TO_ARG
        jsr FP_MUL              // x^2
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jsr FP_LOAD_ARG
        jsr FP_SUB              // 1 - x^2
        jsr FP_SQR              // SQR(1 - x^2)
        jsr FP_POP_ARG          // ARG = x
        jsr FP_DIV              // x / SQR(1 - x^2)
        jmp FP_ATN
!fas_one:
        jsr FP_POP_FAC          // Get original x for sign
        lda FAC_SGN
        pha
        lda #<FP_C_HALFPI
        ldx #>FP_C_HALFPI
        jsr FP_LOAD_FAC
        pla
        bpl !fas_r+
        jsr FP_NEG
!fas_r: rts
!fas_err:
        dec FP_SP
        ldy #21
        lda #<STR_ERR_RANGE
        ldx #>STR_ERR_RANGE
        jmp RAISE_ERR_CODE

// FP_ACS: ACS(x) = PI/2 - ASN(x)
FP_ACS:
        jsr FP_ASN
        lda ERR_FLAG
        bne !fas_r-
        lda #<FP_C_HALFPI
        ldx #>FP_C_HALFPI
        jsr FP_LOAD_ARG
        jmp FP_SUB

FP_RAD:
        lda #<FP_C_DEG2RAD
        ldx #>FP_C_DEG2RAD
        jsr FP_LOAD_ARG
        jmp FP_MUL

FP_DEG:
        lda #<FP_C_RAD2DEG
        ldx #>FP_C_RAD2DEG
        jsr FP_LOAD_ARG
        jmp FP_MUL

// FP_POW: FAC = ARG ^ FAC (supports integer fast-path for negative bases + EXP(b*LN(a))!)
FP_POW:
        // If exponent == 0 -> 1.0
        lda FAC_EXP
        bne !fpw_c1+
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jmp FP_LOAD_FAC
!fpw_c1:
        // If base == 0 -> 0.0 (if exp > 0) else error
        lda ARG_EXP
        bne !fpw_c2+
        lda FAC_SGN
        bmi !fpw_zerr+
        jmp FP_ZERO
!fpw_zerr:
        ldy #18
        lda #<STR_ERR_DIV0
        ldx #>STR_ERR_DIV0
        jmp RAISE_ERR_CODE
!fpw_c2:
        // Save base (ARG) and exp (FAC) on FP_STK
        jsr FP_PUSH             // FP_STK: exp
        jsr FP_ARG_TO_FAC
        jsr FP_PUSH             // FP_STK: base, exp

        // Check if exp is a small integer (-32..+32) for exact fast path (handles negative base!)
        lda FP_SP
        sec
        sbc #$02
        asl
        asl
        clc
        adc #<FP_STK
        sta FP_PTR_L
        lda #>FP_STK
        adc #$00
        sta FP_PTR_H
        jsr FP_LOAD_FAC_PTR     // FAC = exp
        jsr F_TRUNC
        lda FP_T3
        bne !fpw_real+          // Non-integer exponent -> use EXP(b * LN(a))
        jsr F_TO_INT16
        lda A_H
        beq !fpw_ip+
        cmp #$ff
        bne !fpw_real+
        lda A_L
        cmp #($100 - 32)
        bcc !fpw_real+
        // Negative integer exponent (-32..-1)
        eor #$ff
        clc
        adc #$01
        pha                     // Push |n|
        lda #$80
        pha                     // Push neg flag
        jmp !fpw_iloop+
!fpw_ip:
        lda A_L
        cmp #33
        bcs !fpw_real+
        pha                     // Push n (1..32)
        lda #$00
        pha                     // Push pos flag

!fpw_iloop:
        // Pop base into FP_TMP, discard exp from FP_STK
        jsr FP_POP_FAC
        dec FP_SP
        lda #<FP_TMP
        ldx #>FP_TMP
        jsr FP_STORE_FAC
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jsr FP_LOAD_FAC         // acc = 1.0
        pla                     // neg flag
        tax
        pla                     // count |n|
        tay
        txa
        pha                     // Re-push neg flag
        tya
        pha                     // Re-push count
!fpw_ml:
        lda #<FP_TMP
        ldx #>FP_TMP
        jsr FP_LOAD_ARG
        jsr FP_MUL
        lda ERR_FLAG
        bne !fpw_ie+
        pla
        sec
        sbc #$01
        beq !fpw_id+
        pha
        jmp !fpw_ml-
!fpw_id:
        pla                     // neg flag
        bpl !fpw_r+
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jsr FP_LOAD_ARG
        jmp FP_DIV              // 1.0 / acc
!fpw_ie:
        pla
        pla
!fpw_r: rts

!fpw_real:
        // General real power: EXP(exp * LN(base))
        jsr FP_POP_FAC          // FAC = base
        jsr FP_LN
        lda ERR_FLAG
        bne !fpw_re+
        jsr FP_POP_ARG          // ARG = exp
        jsr FP_MUL
        lda ERR_FLAG
        bne !fpw_r-
        jmp FP_EXP
!fpw_re:
        dec FP_SP
        rts

// ============================================================================
// PART 1C: BUILT-IN INLINE 6502 ASSEMBLER ([ ... ] & OPT)
// Authentic Acorn BBC BASIC II inline assembler:
//   - All 56 NMOS 6502 mnemonics & all 151 official opcodes (13 addr modes)
//   - Program counter in P% (RES_INTS+30..31); labels via .label
//   - Directives: OPT expr (b0=list, b1=pass2 errs), EQUB, EQUW, EQUS
//   - Comments: \ or ;  |  Single-line & multi-line [ ... ] blocks
// ============================================================================
// Addressing mode IDs:
.const AM_IMP = 0               // Implied (RTS, CLC, INX, ...)
.const AM_ACC = 1               // Accumulator (ASL A, LSR A, ROL A, ROR A)
.const AM_IMM = 2               // Immediate (#expr)
.const AM_IND = 3               // Indirect ((abs)) - JMP (addr)
.const AM_IZX = 4               // Indexed Indirect ((zp,X))
.const AM_IZY = 5               // Indirect Indexed ((zp),Y)
.const AM_ZP  = 6               // Zero Page (zp)
.const AM_ZPX = 7               // Zero Page,X (zp,X)
.const AM_ZPY = 8               // Zero Page,Y (zp,Y)
.const AM_ABS = 9               // Absolute (abs)
.const AM_ABX = 10              // Absolute,X (abs,X)
.const AM_ABY = 11              // Absolute,Y (abs,Y)
.const AM_REL = 12              // Relative branch (BEQ..BVS)

// Execute inline assembler statements on current line until EOL or ']'
ASM_EXEC_LINE:
!ax_lp:
        lda ERR_FLAG
        bne !ax_r+
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !ax_r+              // EOL -> stay in ASM_MODE=1 for next line
        cmp #':'
        beq !ax_col+
        cmp #']'
        beq !ax_exit+
        cmp #'\\'               // '\' comment
        beq !ax_com+
        cmp #';'                // ';' comment
        beq !ax_com+
        cmp #'.'                // Label definition (.label)
        beq !ax_lbl+

        // Handle tokenized AND / EOR mnemonics cleanly!
        cmp #TOK_AND
        bne !ax_na+
        jmp !ax_tok_and+
!ax_na: cmp #TOK_EOR
        bne !ax_ne+
        jmp !ax_tok_eor+
!ax_ne:

        // Read identifier/mnemonic/directive into TOKBUF
        jsr READ_WORD
        lda TOK_LEN
        beq !ax_b0+
        jmp !ax_chkdir+
!ax_b0:
        lda #<STR_ERR_ASM
        ldx #>STR_ERR_ASM
        jmp RAISE_ERR

!ax_col:
        jsr INC_IP
        jmp !ax_lp-
!ax_exit:
        jsr INC_IP              // Consume ']'
        lda #$00
        sta ASM_MODE
!ax_r:  rts
!ax_com:
        jmp SKIP_TO_EOL

!ax_lbl:
        // .label -> assign current P% to BASIC variable 'label'!
        jsr INC_IP              // Consume '.'
        jsr READ_WORD
        lda TOK_LEN
        bne !ax_lgo+
        lda #<STR_ERR_ASM
        ldx #>STR_ERR_ASM
        jmp RAISE_ERR
!ax_lgo:
        jsr INTVAR_GET_OR_CREATE
        lda ERR_FLAG
        bne !ax_r-
        lda ASM_PC_L
        sta A_L
        lda ASM_PC_H
        sta A_H
        lda TMP2
        bne !ax_li16+
        jsr UINT16_TO_F
        lda PTR_L
        ldx PTR_H
        jsr FP_STORE_FAC
        jmp !ax_llist+
!ax_li16:
        ldy #$00
        lda A_L
        sta (PTR_L),y
        iny
        lda A_H
        sta (PTR_L),y
!ax_llist:
        lda ASM_OPT
        and #$01
        bne !ax_ll1+
        jmp !ax_lp-
!ax_ll1:
        // Print "PPPP   .LABEL" when OPT bit 0 (listing) is on!
        lda ASM_PC_L
        sta A_L
        lda ASM_PC_H
        sta A_H
        jsr PRINT_HEX16
        lda #' '
        jsr OSWRCH
        lda #'.'
        jsr OSWRCH
        lda #<TOKBUF
        ldx #>TOKBUF
        jsr PRINT_STR
        jsr OSNEWL
        jmp !ax_lp-

!ax_tok_and:
        jsr INC_IP
        lda #'A'
        sta TOKBUF+0
        lda #'N'
        sta TOKBUF+1
        lda #'D'
        sta TOKBUF+2
        lda #$00
        sta TOKBUF+3
        lda #$03
        sta TOK_LEN
        jmp !ax_mnem+

!ax_tok_eor:
        jsr INC_IP
        lda #'E'
        sta TOKBUF+0
        lda #'O'
        sta TOKBUF+1
        lda #'R'
        sta TOKBUF+2
        lda #$00
        sta TOKBUF+3
        lda #$03
        sta TOK_LEN
        jmp !ax_mnem+

!ax_chkdir:
        // Check assembler directives: OPT, EQUB, EQUW, EQUS
        lda #<KW_ASM_OPT
        sta PTR_L
        lda #>KW_ASM_OPT
        sta PTR_H
        jsr CMP_TOK
        beq !ax_opt+
        lda #<KW_ASM_EQUB
        sta PTR_L
        lda #>KW_ASM_EQUB
        sta PTR_H
        jsr CMP_TOK
        beq !ax_equb+
        lda #<KW_ASM_EQUW
        sta PTR_L
        lda #>KW_ASM_EQUW
        sta PTR_H
        jsr CMP_TOK
        beq !ax_equw+
        lda #<KW_ASM_EQUS
        sta PTR_L
        lda #>KW_ASM_EQUS
        sta PTR_H
        jsr CMP_TOK
        beq !ax_equs+
        jmp !ax_mnem+

!ax_opt:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !ax_r1+
        lda A_L
        sta ASM_OPT
        jmp !ax_lp-
!ax_r1: rts

!ax_equb:
!ax_eblp:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !ax_r1-
        lda A_L
        jsr ASM_EMIT
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !ax_lj+
        jsr INC_IP
        jmp !ax_eblp-

!ax_equw:
!ax_ewlp:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !ax_r1-
        lda A_L
        jsr ASM_EMIT
        lda A_H
        jsr ASM_EMIT
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !ax_lj+
        jsr INC_IP
        jmp !ax_ewlp-

!ax_equs:
        jsr EVAL_STR
        lda ERR_FLAG
        bne !ax_r1-
        ldx #$00
!ax_esl:
        lda STRBUF,x
        beq !ax_lj+
        stx TMP4
        jsr ASM_EMIT
        ldx TMP4
        inx
        jmp !ax_esl-
!ax_lj: jmp !ax_lp-

!ax_mnem:
        // Verify 3-letter mnemonic and find it in ASM_MNEM_TBL (56 x 5 B)
        lda TOK_LEN
        cmp #$03
        bne !ax_bad+
        lda #<ASM_MNEM_TBL
        sta PTR2_L
        lda #>ASM_MNEM_TBL
        sta PTR2_H
        ldx #56
!ax_ms:
        ldy #$00
        lda (PTR2_L),y
        cmp TOKBUF+0
        bne !ax_mn+
        iny
        lda (PTR2_L),y
        cmp TOKBUF+1
        bne !ax_mn+
        iny
        lda (PTR2_L),y
        cmp TOKBUF+2
        beq !ax_mhit+
!ax_mn:
        lda PTR2_L
        clc
        adc #$05
        sta PTR2_L
        bcc !ax_m1+
        inc PTR2_H
!ax_m1: dex
        bne !ax_ms-
!ax_bad:
        lda #<STR_ERR_ASM
        ldx #>STR_ERR_ASM
        jmp RAISE_ERR

!ax_mhit:
        // Load pointer to (mode, opcode)...,$FF list into ARR_PTR_L/H (safe across EVAL!)
        ldy #$03
        lda (PTR2_L),y
        sta ARR_PTR_L
        iny
        lda (PTR2_L),y
        sta ARR_PTR_H

        // Save starting P% for OPT listing
        lda ASM_PC_L
        pha
        lda ASM_PC_H
        pha

        // Check if this mnemonic is a RELATIVE branch (first mode in list == AM_REL)
        ldy #$00
        lda (ARR_PTR_L),y
        cmp #AM_REL
        bne !ax_nonrel+
        // Relative branch: evaluate target address, compute offset = target - (P% + 2)!
        iny
        lda (ARR_PTR_L),y
        sta ASM_OPC
        jsr EVAL_INT
        lda ERR_FLAG
        bne !ax_poperr+
        // offset = A - (ASM_PC + 2)
        lda ASM_PC_L
        clc
        adc #$02
        sta B_L
        lda ASM_PC_H
        adc #$00
        sta B_H
        lda A_L
        sec
        sbc B_L
        sta ASM_VAL_L
        lda A_H
        sbc B_H
        sta ASM_VAL_H
        // Range check: -128..+127 (hi==0 & lo<128, OR hi==$FF & lo>=128)
        lda ASM_VAL_H
        beq !ax_rp+
        cmp #$ff
        bne !ax_roor+
        lda ASM_VAL_L
        bmi !ax_rok+
        jmp !ax_roor+
!ax_rp: lda ASM_VAL_L
        bpl !ax_rok+
!ax_roor:
        // On Pass 1 (OPT bit 1 == 0), tolerate forward ref with offset 0!
        lda ASM_OPT
        and #$02
        beq !ax_r0+
        pla
        pla
        ldy #1
        lda #<STR_ERR_RANGE
        ldx #>STR_ERR_RANGE
        jmp RAISE_ERR_CODE
!ax_r0: lda #$00
        sta ASM_VAL_L
!ax_rok:
        lda #$02
        sta ASM_LEN
        jmp !ax_emit_inst+

!ax_poperr:
        pla
        pla
        rts

!ax_nonrel:
        // Parse operand & determine addressing mode -> ASM_AM, ASM_VAL_L/H
        jsr ASM_PARSE_OPERAND
        lda ERR_FLAG
        bne !ax_poperr-

        // Look up ASM_AM in mnemonic's (mode, opcode) list at (ARR_PTR)
        lda ASM_AM
        jsr ASM_FIND_MODE
        bcs !ax_gotopc+
        // Automatic fallback rules:
        //   IMP -> ACC (allows bare ASL/LSR/ROL/ROR!)
        //   ZP  -> ABS, ZPX -> ABX, ZPY -> ABY (when mnemonic has no ZP form)
        //   IND -> ZP/ABS (e.g. LDA (10) where parens were arithmetic!)
        lda ASM_AM
        cmp #AM_IMP
        bne !ax_fb1+
        lda #AM_ACC
        jsr ASM_FIND_MODE
        bcs !ax_gotopc+
        jmp !ax_badmode+
!ax_fb1:
        cmp #AM_ZP
        bne !ax_fb2+
        lda #AM_ABS
        jsr ASM_FIND_MODE
        bcs !ax_gotopc+
        jmp !ax_badmode+
!ax_fb2:
        cmp #AM_ZPX
        bne !ax_fb3+
        lda #AM_ABX
        jsr ASM_FIND_MODE
        bcs !ax_gotopc+
        jmp !ax_badmode+
!ax_fb3:
        cmp #AM_ZPY
        bne !ax_badmode+
        lda #AM_ABY
        jsr ASM_FIND_MODE
        bcs !ax_gotopc+
!ax_badmode:
        pla
        pla
        lda #<STR_ERR_ASM
        ldx #>STR_ERR_ASM
        jmp RAISE_ERR

!ax_gotopc:
        sta ASM_OPC
        // Instruction length from resolved mode (stored in ASM_AM by ASM_FIND_MODE):
        //   IMP/ACC = 1; IMM/IZX/IZY/ZP/ZPX/ZPY/REL = 2; IND/ABS/ABX/ABY = 3
        ldx ASM_AM
        lda ASM_MODE_LEN,x
        sta ASM_LEN

!ax_emit_inst:
        // Emit 1..3 instruction bytes at P% (ASM_PC_L/H)
        lda ASM_OPC
        jsr ASM_EMIT
        lda ASM_LEN
        cmp #$02
        bcc !ax_list+
        lda ASM_VAL_L
        jsr ASM_EMIT
        lda ASM_LEN
        cmp #$03
        bcc !ax_list+
        lda ASM_VAL_H
        jsr ASM_EMIT

!ax_list:
        // Pop starting address; if OPT bit 0 set, print listing line!
        pla
        sta B_H
        pla
        sta B_L
        lda ASM_OPT
        and #$01
        beq !ax_next+
        lda B_L
        sta A_L
        lda B_H
        sta A_H
        jsr PRINT_HEX16
        lda #' '
        jsr OSWRCH
        lda ASM_OPC
        jsr PRINT_HEX8
        lda #' '
        jsr OSWRCH
        lda ASM_LEN
        cmp #$02
        bcc !ax_lnl+
        lda ASM_VAL_L
        jsr PRINT_HEX8
        lda #' '
        jsr OSWRCH
        lda ASM_LEN
        cmp #$03
        bcc !ax_lnl+
        lda ASM_VAL_H
        jsr PRINT_HEX8
!ax_lnl:
        jsr OSNEWL
!ax_next:
        jmp !ax_lp-

// Emit single byte A to address in P% (ASM_PC_L/H = $045E/$045F) and increment P%
ASM_EMIT:
        pha
        lda ASM_PC_L
        sta PTR_L
        lda ASM_PC_H
        sta PTR_H
        pla
        ldy #$00
        sta (PTR_L),y
        inc ASM_PC_L
        bne !ae_r+
        inc ASM_PC_H
!ae_r:  rts

// Look up mode A in (ARR_PTR) list of (mode, opcode)..., $FF.
// Returns C=1, A=opcode, ASM_AM=matched mode; or C=0 if not found.
ASM_FIND_MODE:
        sta TMP1
        ldy #$00
!afm_l: lda (ARR_PTR_L),y
        cmp #$ff
        beq !afm_no+
        cmp TMP1
        beq !afm_y+
        iny
        iny
        jmp !afm_l-
!afm_y: sta ASM_AM
        iny
        lda (ARR_PTR_L),y
        sec
        rts
!afm_no:
        clc
        rts

// Check if byte A terminates an assembler operand ($00, ':', ']', '\', ';')
ASM_IS_EOS:
        cmp #$00
        beq !aie_y+
        cmp #':'
        beq !aie_y+
        cmp #']'
        beq !aie_y+
        cmp #'\\'
        beq !aie_y+
        cmp #';'
        beq !aie_y+
        clc
        rts
!aie_y: sec
        rts

// Parse operand after 6502 mnemonic -> ASM_AM, ASM_VAL_L/H
ASM_PARSE_OPERAND:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        jsr ASM_IS_EOS
        bcc !apo_c1+
        lda #AM_IMP
        sta ASM_AM
        rts
!apo_c1:
        // Check Accumulator 'A' / 'a' followed immediately by whitespace or EOS!
        jsr TO_UPPER
        cmp #'A'
        bne !apo_imm+
        ldy #$01
        lda (IP_L),y
        cmp #' '
        beq !apo_acc+
        jsr ASM_IS_EOS
        bcc !apo_imm+
!apo_acc:
        jsr INC_IP
        lda #AM_ACC
        sta ASM_AM
        rts

!apo_imm:
        ldy #$00
        lda (IP_L),y
        cmp #'#'
        bne !apo_ind+
        jsr INC_IP
        jsr EVAL_INT
        lda ERR_FLAG
        bne !apo_r+
        lda A_L
        sta ASM_VAL_L
        lda #$00
        sta ASM_VAL_H
        lda #AM_IMM
        sta ASM_AM
!apo_r: rts

!apo_ind:
        cmp #'('
        beq !apo_i1+
        jmp !apo_expr+
!apo_i1:
        // Save IP in case '(' starts an arithmetic expression like (BASE+2)*2!
        lda IP_L
        pha
        lda IP_H
        pha
        jsr INC_IP              // Consume '('
        jsr EVAL_INT
        lda ERR_FLAG
        bne !apo_ipe+
        lda A_L
        sta ASM_VAL_L
        lda A_H
        sta ASM_VAL_H
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        beq !apo_izx+
        cmp #')'
        bne !apo_rew+
        jsr INC_IP              // Consume ')'
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        beq !apo_izy+
        jsr ASM_IS_EOS
        bcc !apo_rew+           // More expression after ')' -> rewind!
        // Plain (addr) -> IND (JMP (addr))!
        pla
        pla
        lda #AM_IND
        sta ASM_AM
        rts
!apo_izx:
        jsr INC_IP              // Consume ','
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        jsr TO_UPPER
        cmp #'X'
        bne !apo_rew+
        jsr INC_IP
        lda #')'
        jsr EXPECT_CHAR
        pla
        pla
        lda #AM_IZX
        sta ASM_AM
        rts
!apo_izy:
        jsr INC_IP              // Consume ','
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        jsr TO_UPPER
        cmp #'Y'
        bne !apo_rew+
        jsr INC_IP
        pla
        pla
        lda #AM_IZY
        sta ASM_AM
        rts
!apo_ipe:
        pla
        pla
        rts
!apo_rew:
        pla
        sta IP_H
        pla
        sta IP_L

!apo_expr:
        // Remember if expression starts with ASCII letter (protects Pass-1 forward labels from ZP!)
        ldy #$00
        lda (IP_L),y
        jsr IS_ALPHA_CH
        lda #$00
        rol                     // 1 if started with letter, 0 otherwise
        pha
        jsr EVAL_INT
        pla
        sta TMP4                // 1 = started with letter
        lda ERR_FLAG
        bne !apo_r2+
        lda A_L
        sta ASM_VAL_L
        lda A_H
        sta ASM_VAL_H
        // Pass-1 forward-ref guard: if value==0, started with letter, and Pass 1 (OPT b1==0),
        // force ABS (3-byte) so Pass 1 & Pass 2 instruction sizes always match!
        lda A_L
        ora A_H
        bne !apo_chkxy+
        lda TMP4
        beq !apo_chkxy+
        lda ASM_OPT
        and #$02
        bne !apo_chkxy+
        lda #$01                // Force hi != 0 -> ABS/ABX/ABY!
        sta TMP3
        jmp !apo_xy2+
!apo_chkxy:
        lda ASM_VAL_H
        sta TMP3                // 0 -> ZP candidate, !=0 -> ABS
!apo_xy2:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !apo_plain+
        jsr INC_IP
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        jsr TO_UPPER
        cmp #'X'
        beq !apo_x+
        cmp #'Y'
        beq !apo_y+
        lda #<STR_ERR_ASM
        ldx #>STR_ERR_ASM
        jmp RAISE_ERR
!apo_x: jsr INC_IP
        lda TMP3
        bne !apo_abx+
        lda #AM_ZPX
        sta ASM_AM
        rts
!apo_abx:
        lda #AM_ABX
        sta ASM_AM
        rts
!apo_y: jsr INC_IP
        lda TMP3
        bne !apo_aby+
        lda #AM_ZPY
        sta ASM_AM
        rts
!apo_aby:
        lda #AM_ABY
        sta ASM_AM
        rts
!apo_plain:
        lda TMP3
        bne !apo_abs+
        lda #AM_ZP
        sta ASM_AM
        rts
!apo_abs:
        lda #AM_ABS
        sta ASM_AM
!apo_r2:
        rts

// Instruction byte length indexed by AM_* (0..12)
ASM_MODE_LEN:
        .byte 1, 1, 2, 3, 2, 2, 2, 2, 2, 3, 3, 3, 2

// Assembler directive keywords & error
KW_ASM_OPT:     .text "OPT"  ; .byte 0
KW_ASM_EQUB:    .text "EQUB" ; .byte 0
KW_ASM_EQUW:    .text "EQUW" ; .byte 0
KW_ASM_EQUS:    .text "EQUS" ; .byte 0
STR_ERR_ASM:    .text "Bad assembler" ; .byte 0

// 56 Official NMOS 6502 Mnemonics (5 bytes each: 3 ASCII chars + ptr to opcode list)
ASM_MNEM_TBL:
        .text "ADC" ; .word AOP_ADC
        .text "AND" ; .word AOP_AND
        .text "ASL" ; .word AOP_ASL
        .text "BCC" ; .word AOP_BCC
        .text "BCS" ; .word AOP_BCS
        .text "BEQ" ; .word AOP_BEQ
        .text "BIT" ; .word AOP_BIT
        .text "BMI" ; .word AOP_BMI
        .text "BNE" ; .word AOP_BNE
        .text "BPL" ; .word AOP_BPL
        .text "BRK" ; .word AOP_BRK
        .text "BVC" ; .word AOP_BVC
        .text "BVS" ; .word AOP_BVS
        .text "CLC" ; .word AOP_CLC
        .text "CLD" ; .word AOP_CLD
        .text "CLI" ; .word AOP_CLI
        .text "CLV" ; .word AOP_CLV
        .text "CMP" ; .word AOP_CMP
        .text "CPX" ; .word AOP_CPX
        .text "CPY" ; .word AOP_CPY
        .text "DEC" ; .word AOP_DEC
        .text "DEX" ; .word AOP_DEX
        .text "DEY" ; .word AOP_DEY
        .text "EOR" ; .word AOP_EOR
        .text "INC" ; .word AOP_INC
        .text "INX" ; .word AOP_INX
        .text "INY" ; .word AOP_INY
        .text "JMP" ; .word AOP_JMP
        .text "JSR" ; .word AOP_JSR
        .text "LDA" ; .word AOP_LDA
        .text "LDX" ; .word AOP_LDX
        .text "LDY" ; .word AOP_LDY
        .text "LSR" ; .word AOP_LSR
        .text "NOP" ; .word AOP_NOP
        .text "ORA" ; .word AOP_ORA
        .text "PHA" ; .word AOP_PHA
        .text "PHP" ; .word AOP_PHP
        .text "PLA" ; .word AOP_PLA
        .text "PLP" ; .word AOP_PLP
        .text "ROL" ; .word AOP_ROL
        .text "ROR" ; .word AOP_ROR
        .text "RTI" ; .word AOP_RTI
        .text "RTS" ; .word AOP_RTS
        .text "SBC" ; .word AOP_SBC
        .text "SEC" ; .word AOP_SEC
        .text "SED" ; .word AOP_SED
        .text "SEI" ; .word AOP_SEI
        .text "STA" ; .word AOP_STA
        .text "STX" ; .word AOP_STX
        .text "STY" ; .word AOP_STY
        .text "TAX" ; .word AOP_TAX
        .text "TAY" ; .word AOP_TAY
        .text "TSX" ; .word AOP_TSX
        .text "TXA" ; .word AOP_TXA
        .text "TXS" ; .word AOP_TXS
        .text "TYA" ; .word AOP_TYA

// Complete 151 NMOS 6502 Opcode Lists (mode, opcode)..., $FF
AOP_ADC: .byte AM_IMM,$69, AM_ZP,$65, AM_ZPX,$75, AM_ABS,$6D, AM_ABX,$7D, AM_ABY,$79, AM_IZX,$61, AM_IZY,$71, $FF
AOP_AND: .byte AM_IMM,$29, AM_ZP,$25, AM_ZPX,$35, AM_ABS,$2D, AM_ABX,$3D, AM_ABY,$39, AM_IZX,$21, AM_IZY,$31, $FF
AOP_ASL: .byte AM_ACC,$0A, AM_ZP,$06, AM_ZPX,$16, AM_ABS,$0E, AM_ABX,$1E, $FF
AOP_BCC: .byte AM_REL,$90, $FF
AOP_BCS: .byte AM_REL,$B0, $FF
AOP_BEQ: .byte AM_REL,$F0, $FF
AOP_BIT: .byte AM_ZP,$24, AM_ABS,$2C, $FF
AOP_BMI: .byte AM_REL,$30, $FF
AOP_BNE: .byte AM_REL,$D0, $FF
AOP_BPL: .byte AM_REL,$10, $FF
AOP_BRK: .byte AM_IMP,$00, $FF
AOP_BVC: .byte AM_REL,$50, $FF
AOP_BVS: .byte AM_REL,$70, $FF
AOP_CLC: .byte AM_IMP,$18, $FF
AOP_CLD: .byte AM_IMP,$D8, $FF
AOP_CLI: .byte AM_IMP,$58, $FF
AOP_CLV: .byte AM_IMP,$B8, $FF
AOP_CMP: .byte AM_IMM,$C9, AM_ZP,$C5, AM_ZPX,$D5, AM_ABS,$CD, AM_ABX,$DD, AM_ABY,$D9, AM_IZX,$C1, AM_IZY,$D1, $FF
AOP_CPX: .byte AM_IMM,$E0, AM_ZP,$E4, AM_ABS,$EC, $FF
AOP_CPY: .byte AM_IMM,$C0, AM_ZP,$C4, AM_ABS,$CC, $FF
AOP_DEC: .byte AM_ZP,$C6, AM_ZPX,$D6, AM_ABS,$CE, AM_ABX,$DE, $FF
AOP_DEX: .byte AM_IMP,$CA, $FF
AOP_DEY: .byte AM_IMP,$88, $FF
AOP_EOR: .byte AM_IMM,$49, AM_ZP,$45, AM_ZPX,$55, AM_ABS,$4D, AM_ABX,$5D, AM_ABY,$59, AM_IZX,$41, AM_IZY,$51, $FF
AOP_INC: .byte AM_ZP,$E6, AM_ZPX,$F6, AM_ABS,$EE, AM_ABX,$FE, $FF
AOP_INX: .byte AM_IMP,$E8, $FF
AOP_INY: .byte AM_IMP,$C8, $FF
AOP_JMP: .byte AM_ABS,$4C, AM_IND,$6C, $FF
AOP_JSR: .byte AM_ABS,$20, $FF
AOP_LDA: .byte AM_IMM,$A9, AM_ZP,$A5, AM_ZPX,$B5, AM_ABS,$AD, AM_ABX,$BD, AM_ABY,$B9, AM_IZX,$A1, AM_IZY,$B1, $FF
AOP_LDX: .byte AM_IMM,$A2, AM_ZP,$A6, AM_ZPY,$B6, AM_ABS,$AE, AM_ABY,$BE, $FF
AOP_LDY: .byte AM_IMM,$A0, AM_ZP,$A4, AM_ZPX,$B4, AM_ABS,$AC, AM_ABX,$BC, $FF
AOP_LSR: .byte AM_ACC,$4A, AM_ZP,$46, AM_ZPX,$56, AM_ABS,$4E, AM_ABX,$5E, $FF
AOP_NOP: .byte AM_IMP,$EA, $FF
AOP_ORA: .byte AM_IMM,$09, AM_ZP,$05, AM_ZPX,$15, AM_ABS,$0D, AM_ABX,$1D, AM_ABY,$19, AM_IZX,$01, AM_IZY,$11, $FF
AOP_PHA: .byte AM_IMP,$48, $FF
AOP_PHP: .byte AM_IMP,$08, $FF
AOP_PLA: .byte AM_IMP,$68, $FF
AOP_PLP: .byte AM_IMP,$28, $FF
AOP_ROL: .byte AM_ACC,$2A, AM_ZP,$26, AM_ZPX,$36, AM_ABS,$2E, AM_ABX,$3E, $FF
AOP_ROR: .byte AM_ACC,$6A, AM_ZP,$66, AM_ZPX,$76, AM_ABS,$6E, AM_ABX,$7E, $FF
AOP_RTI: .byte AM_IMP,$40, $FF
AOP_RTS: .byte AM_IMP,$60, $FF
AOP_SBC: .byte AM_IMM,$E9, AM_ZP,$E5, AM_ZPX,$F5, AM_ABS,$ED, AM_ABX,$FD, AM_ABY,$F9, AM_IZX,$E1, AM_IZY,$F1, $FF
AOP_SEC: .byte AM_IMP,$38, $FF
AOP_SED: .byte AM_IMP,$F8, $FF
AOP_SEI: .byte AM_IMP,$78, $FF
AOP_STA: .byte AM_ZP,$85, AM_ZPX,$95, AM_ABS,$8D, AM_ABX,$9D, AM_ABY,$99, AM_IZX,$81, AM_IZY,$91, $FF
AOP_STX: .byte AM_ZP,$86, AM_ZPY,$96, AM_ABS,$8E, $FF
AOP_STY: .byte AM_ZP,$84, AM_ZPX,$94, AM_ABS,$8C, $FF
AOP_TAX: .byte AM_IMP,$AA, $FF
AOP_TAY: .byte AM_IMP,$A8, $FF
AOP_TSX: .byte AM_IMP,$BA, $FF
AOP_TXA: .byte AM_IMP,$8A, $FF
AOP_TXS: .byte AM_IMP,$9A, $FF
AOP_TYA: .byte AM_IMP,$98, $FF

// ============================================================================
// PART 1D: PHASE D1 (ORIGIN, ENVELOPE) & PHASE D2 (SEQUENTIAL TAPE CHANNELS)
// ============================================================================

// ORIGIN x, y -> emits BBC VDU 29, xl, xh, yl, yh
STMT_ORIGIN:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !org_r+
        lda A_L
        pha
        lda A_H
        pha
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_INT
        lda A_L
        sta B_L
        lda A_H
        sta B_H
        pla
        sta C_H
        pla
        sta C_L
        lda ERR_FLAG
        bne !org_r+
        lda #29
        jsr OSWRCH
        lda C_L
        jsr OSWRCH
        lda C_H
        jsr OSWRCH
        lda B_L
        jsr OSWRCH
        lda B_H
        jmp OSWRCH
!org_r: rts

// ENVELOPE n, t, pi1, pi2, pi3, pn1, pn2, pn3, aa, ad, as, ar, ala, ald
// Stores 13 envelope parameters into ENV_TABLE + (n-1)*16 (n = 1..4)
STMT_ENVELOPE:
        jsr EVAL_INT            // n (1..4)
        lda ERR_FLAG
        bne !org_r-
        lda A_H
        bne !env_bad+
        lda A_L
        beq !env_bad+
        cmp #$05
        bcs !env_bad+
        sec
        sbc #$01                // 0..3
        asl
        asl
        asl
        asl                     // (n-1) * 16
        clc
        adc #<ENV_TABLE
        sta PTR_L
        lda #>ENV_TABLE
        adc #$00
        sta PTR_H
        lda #$00
        sta TMP1                // Param index 0..12
!env_lp:
        lda PTR_L
        pha
        lda PTR_H
        pha
        lda TMP1
        pha
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_INT
        pla
        sta TMP1
        pla
        sta PTR_H
        pla
        sta PTR_L
        lda ERR_FLAG
        bne !org_r-
        ldy TMP1
        lda A_L
        sta (PTR_L),y
        inc TMP1
        lda TMP1
        cmp #13
        bcc !env_lp-
        ldy #13
        lda #$01                // Mark envelope slot as defined
        sta (PTR_L),y
        rts
!env_bad:
        lda #<STR_ERR_ENV
        ldx #>STR_ERR_ENV
        jmp RAISE_ERR

// ----------------------------------------------------------------------------
// PHASE D2: VIRTUAL DATASETTE SEQUENTIAL FILE CHANNELS (tape.py)
//   OPENOUT(name$), OPENIN(name$), BPUT#ch, b, BGET#ch,
//   PRINT#ch, expr..., INPUT#ch, var..., EOF#ch, EXT#ch, PTR#ch [= pos], CLOSE#ch
// ----------------------------------------------------------------------------
// Helper: parse filename string into FILE_NAME ($3FE0, 16 B uppercased zero-padded)
FILE_PARSE_NAME:
        ldx #$00
        lda #$00
!fpn_z: sta FILE_NAME,x
        inx
        cpx #16
        bne !fpn_z-
        jsr EVAL_STR
        lda ERR_FLAG
        bne !fpn_r+
        ldx #$00
!fpn_c: lda STRBUF,x
        beq !fpn_r+
        jsr TO_UPPER
        sta FILE_NAME,x
        inx
        cpx #15
        bcc !fpn_c-
!fpn_r: rts

// Helper: verify channel expression == 1 and FILE_MODE matches required mode (A: 0=any open, 1=in, 2=out)
FILE_CHK_CH:
        pha                     // Required mode
        jsr EVAL_UNARY
        lda ERR_FLAG
        beq !fcc_ok+
        pla
        rts
!fcc_ok:
        jsr F_TO_INT16
        pla
        sta FILE_TMP
        lda A_H
        bne !fcc_err+
        lda A_L
        cmp #$01
        bne !fcc_err+
        lda FILE_MODE
        beq !fcc_err+
        ldx FILE_TMP
        beq !fcc_done+          // 0 = any open mode (1 or 2)
        cmp FILE_TMP
        bne !fcc_err+
!fcc_done:
        rts
!fcc_err:
        lda #<STR_ERR_CHAN
        ldx #>STR_ERR_CHAN
        jmp RAISE_ERR

// OPENOUT(name$): open sequential output buffer on channel 1
FN_OPENOUT:
        jsr FILE_PARSE_NAME
        lda ERR_FLAG
        bne !foo_r+
        lda #$02
        sta FILE_MODE
        lda #$00
        sta FILE_PTR
        sta FILE_EXT
        sta EXPR_IS_S
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jmp FP_LOAD_FAC
!foo_r: rts

// OPENIN(name$): load file from tape.py into FILE_BUF; return 1 if found, 0 if not!
FN_OPENIN:
        jsr FILE_PARSE_NAME
        lda ERR_FLAG
        bne !foo_r-
        lda #<FILE_BUF
        sta K_START_L
        lda #>FILE_BUF
        sta K_START_H
        lda #$01                // Override load address -> FILE_BUF
        sta K_FLAGS
        jsr MOS_TAPE_LOAD
        bcs !foi_notf+
        // If FILE_NAME is non-empty, verify it matches K_HDR_NAME (case-insensitive)
        lda FILE_NAME
        beq !foi_ok+
        ldx #$00
!foi_cmp:
        lda FILE_NAME,x
        beq !foi_end+
        sta TMP1
        lda K_HDR_NAME,x
        jsr TO_UPPER
        cmp TMP1
        bne !foi_notf+
        inx
        cpx #15
        bcc !foi_cmp-
        jmp !foi_ok+
!foi_end:
        lda K_HDR_NAME,x
        bne !foi_notf+
!foi_ok:
        lda #$01
        sta FILE_MODE
        lda #$00
        sta FILE_PTR
        lda K_HDR_LN_H
        beq !foi_len+
        lda #$ff
        jmp !foi_sl+
!foi_len:
        lda K_HDR_LN_L
!foi_sl:
        sta FILE_EXT
        lda #$00
        sta EXPR_IS_S
        lda #<FP_C_ONE
        ldx #>FP_C_ONE
        jmp FP_LOAD_FAC
!foi_notf:
        lda #$00
        sta FILE_MODE
        sta FILE_PTR
        sta FILE_EXT
        sta EXPR_IS_S
        jmp FP_ZERO

// Append byte A to FILE_BUF[FILE_PTR++] and advance FILE_EXT if needed
FILE_PUT_BYTE:
        ldx FILE_PTR
        cpx #$ff
        bcs !fpb_r+
        sta FILE_BUF,x
        inc FILE_PTR
        lda FILE_PTR
        cmp FILE_EXT
        bcc !fpb_r+
        sta FILE_EXT
!fpb_r: rts

// BPUT#ch, byte
STMT_BPUT:
        lda #$02                // Must be open for output
        jsr FILE_CHK_CH
        lda ERR_FLAG
        bne !fpb_r-
        lda #','
        jsr EXPECT_CHAR
        jsr EVAL_INT
        lda ERR_FLAG
        bne !fpb_r-
        lda A_L
        jmp FILE_PUT_BYTE

// PRINT#ch, expr [, expr ...]
STMT_PRINT_FILE:
        lda #$02                // Must be open for output
        jsr FILE_CHK_CH
        lda ERR_FLAG
        bne !fpb_r-
!spf_lp:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !spf_r+
        jsr INC_IP
        jsr EVAL_EXPR
        lda ERR_FLAG
        bne !spf_r+
        lda EXPR_IS_S
        bne !spf_wstr+
        jsr F_TO_STR
!spf_wstr:
        ldy #$00
!spf_cl:
        lda STRBUF,y
        beq !spf_cr+
        jsr FILE_PUT_BYTE
        iny
        jmp !spf_cl-
!spf_cr:
        lda #$0d                // CR record delimiter
        jsr FILE_PUT_BYTE
        jmp !spf_lp-
!spf_r: rts

// INPUT#ch, var [, var ...]
STMT_INPUT_FILE:
        lda #$01                // Must be open for input
        jsr FILE_CHK_CH
        lda ERR_FLAG
        bne !spf_r-
!sif_lp:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !spf_r-
        jsr INC_IP
        // Read target variable or array element
        jsr READ_WORD
        lda TOK_LEN
        bne !sif_res+
        lda #<STR_ERR_SYNTAX
        ldx #>STR_ERR_SYNTAX
        jmp RAISE_ERR
!sif_res:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'('
        beq !sif_arr+
        jsr TOK_IS_STR
        beq !sif_strv+
        jsr INTVAR_GET_OR_CREATE
        lda TMP2
        bne !sif_ri16+
        lda #$00                // 0 = FP32 scalar/array
        sta LVAL_TYPE
        jmp !sif_rd+
!sif_ri16:
        lda #$03                // 3 = resident int16
        sta LVAL_TYPE
        jmp !sif_rd+
!sif_strv:
        jsr STRVAR_FIND_OR_CREATE
        lda #$01                // 1 = 51 B string scalar
        sta LVAL_TYPE
        jmp !sif_rd+
!sif_arr:
        jsr RESOLVE_ARRAY_ELEM
        lda ERR_FLAG
        bne !spf_r-
        bcs !sif_arrs+
        lda TMP2
        bne !sif_ri16-
        lda #$00
        sta LVAL_TYPE
        jmp !sif_rd+
!sif_arrs:
        lda #$02                // 2 = 31 B string array elem
        sta LVAL_TYPE
!sif_rd:
        lda ERR_FLAG
        bne !spf_r-
        // Read CR-delimited record from FILE_BUF into STRBUF
        ldy #$00
!sif_gl:
        lda FILE_PTR
        cmp FILE_EXT
        bcs !sif_gd+
        tax
        lda FILE_BUF,x
        inc FILE_PTR
        cmp #$0d
        beq !sif_gd+
        cpy #62
        bcs !sif_gl-
        sta STRBUF,y
        iny
        jmp !sif_gl-
!sif_gd:
        lda #$00
        sta STRBUF,y
        sty STR_LEN
        lda LVAL_TYPE
        cmp #$01
        beq !sif_ws+
        cmp #$02
        beq !sif_ws+
        // Numeric record: parse FP32 directly from STRBUF preserving IP & PTR
        lda IP_L
        pha
        lda IP_H
        pha
        lda PTR_L
        pha
        lda PTR_H
        pha
        lda LVAL_TYPE
        pha
        lda #<STRBUF
        sta IP_L
        lda #>STRBUF
        sta IP_H
        jsr EVAL_NUM
        pla
        sta LVAL_TYPE
        pla
        sta PTR_H
        pla
        sta PTR_L
        pla
        sta IP_H
        pla
        sta IP_L
        lda ERR_FLAG
        bne !sif_r+
        lda LVAL_TYPE
        bne !sif_wi16+
        lda PTR_L
        ldx PTR_H
        jsr FP_STORE_FAC
        jmp !sif_lp-
!sif_wi16:
        jsr F_TO_INT16
        ldy #$00
        lda A_L
        sta (PTR_L),y
        iny
        lda A_H
        sta (PTR_L),y
        jmp !sif_lp-
!sif_ws:
        lda LVAL_TYPE
        cmp #$02
        beq !sif_s31+
        lda #51
        jmp !sif_sc+
!sif_s31:
        lda #31
!sif_sc:
        sta TMP1
        ldy #$00
!sif_sl:
        lda STRBUF,y
        sta (PTR_L),y
        beq !sif_n+
        iny
        cpy TMP1
        bcc !sif_sl-
        lda #$00
        sta (PTR_L),y
!sif_n: jmp !sif_lp-
!sif_r: rts

// CLOSE#ch (CLOSE#0 closes all open channels!)
STMT_CLOSE:
        jsr EVAL_INT
        lda ERR_FLAG
        bne !sif_r-
        lda A_H
        bne !scl_r+
        lda A_L
        beq !scl_do+            // CLOSE#0 = close all
        cmp #$01
        bne !scl_r+
!scl_do:
        lda FILE_MODE
        cmp #$02                // Was open for OPENOUT -> flush to tape.py!
        bne !scl_clr+
        // Copy FILE_NAME -> K_NAME
        ldx #$00
!scl_nm:
        lda FILE_NAME,x
        sta K_NAME,x
        inx
        cpx #16
        bne !scl_nm-
        lda #<FILE_BUF
        sta K_START_L
        lda #>FILE_BUF
        sta K_START_H
        // Ensure at least 1 byte if empty, else FILE_BUF + FILE_EXT - 1
        lda FILE_EXT
        bne !scl_nz+
        lda #$00
        sta FILE_BUF
        lda #$01
!scl_nz:
        sec
        sbc #$01
        clc
        adc #<FILE_BUF
        sta K_END_L
        lda #>FILE_BUF
        adc #$00
        sta K_END_H
        lda #$03                // FTYPE = $03 (BBC DATA file)
        sta K_FTYPE
        jsr MOS_TAPE_SAVE
!scl_clr:
        lda #$00
        sta FILE_MODE
        sta FILE_PTR
        sta FILE_EXT
!scl_r: rts

// BGET#ch -> next byte (0..255)
FN_BGET:
        lda #$00                // Any open channel
        jsr FILE_CHK_CH
        lda ERR_FLAG
        bne !scl_r-
        lda FILE_PTR
        cmp FILE_EXT
        bcs !fbg_eof+
        tax
        lda FILE_BUF,x
        inc FILE_PTR
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F
!fbg_eof:
        lda #$00
        sta EXPR_IS_S
        jmp FP_ZERO

// EOF#ch -> TRUE (-1) if FILE_PTR >= FILE_EXT, else FALSE (0)
FN_EOF:
        lda #$00
        jsr FILE_CHK_CH
        lda ERR_FLAG
        bne !scl_r-
        lda #$00
        sta EXPR_IS_S
        lda FILE_PTR
        cmp FILE_EXT
        bcs !feof_t+
        jmp FP_ZERO
!feof_t:
        lda #<FP_C_MONE
        ldx #>FP_C_MONE
        jmp FP_LOAD_FAC

// EXT#ch -> current file length (0..255)
FN_EXT:
        lda #$00
        jsr FILE_CHK_CH
        lda ERR_FLAG
        bne !scl_r-
        lda FILE_EXT
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

// PTR#ch -> current file byte offset (0..255)
FN_PTR:
        lda #$00
        jsr FILE_CHK_CH
        lda ERR_FLAG
        bne !scl_r-
        lda FILE_PTR
        sta A_L
        lda #$00
        sta A_H
        sta EXPR_IS_S
        jmp UINT16_TO_F

// Assignment: PTR#ch = pos
DO_ASSIGN_PTR:
        jsr INC_IP              // Consume TOK_PTR
        lda #$00
        jsr FILE_CHK_CH
        lda ERR_FLAG
        bne !dap_r+
        lda #'='
        jsr EXPECT_CHAR
        jsr EVAL_INT
        lda ERR_FLAG
        bne !dap_r+
        lda A_L
        sta FILE_PTR
!dap_r: rts

// ============================================================================
// PART 2: ACORN-COMPATIBLE MOS 1.20 ($E000 - $FFFF)
// ============================================================================
.pc=$e000 "Acorn-Compatible MOS 1.20"

MOS_RESET:
        sei
        cld
        ldx #$ff
        txs

        // Zero entire Zero Page ($00-$FF)
        lda #$00
        tax
!mzp:   sta $00,x
        inx
        bne !mzp-

        // Clear OS_TIME ($0210..$0213) and seed PRNG ($0214..$0215)
        sta OS_TIME+0
        sta OS_TIME+1
        sta OS_TIME+2
        sta OS_TIME+3
        lda #$a5
        sta OS_RNG_L
        lda #$5a
        sta OS_RNG_H

        // Initialize ACIA 6551 UART ($5000)
        lda #$00
        sta ACIA_STAT
        lda #$0b                // No parity, no echo, no RX IRQ, DTR/RTS on
        sta ACIA_CMD
        lda #$1f                // 19200 baud, 8N1, internal clock
        sta ACIA_CTRL

        // Initialize MOS 6581 SID ($4800) silent
        jsr MOS_SID_SILENCE

        // Initialize HD44780 LCD ($6000) & display MOS sign-on
        jsr MOS_LCD_INIT
        lda #<STR_LCD_L1
        ldx #>STR_LCD_L1
        jsr MOS_LCD_PRINT
        lda #$c0
        jsr MOS_LCD_CMD
        lda #<STR_LCD_L2
        ldx #>STR_LCD_L2
        jsr MOS_LCD_PRINT

        // Initialize VIC in authentic Acorn BBC MODE 7 (40x25 SAA5050 Teletext!)
        lda #$00
        sta VIC_BORDER          // Authentic BBC Micro black border (*FX 4,c changes it)
        lda #$07
        jsr MOS_SET_BBC_MODE

        // Clear Serial Console via VT100 ESC[2J ESC[H
        lda #<STR_VT_CLS
        ldx #>STR_VT_CLS
        jsr MOS_SER_STR

        // Enable 6502 IRQs so VIC 60 Hz VBLANK drives OS_TIME!
        cli

        // Iconic BBC Micro startup "boo-beep" two-tone chime on SID!
        lda #<3700
        ldx #>3700
        ldy #5
        jsr MOS_SID_TONE
        lda #<7382
        ldx #>7382
        ldy #7
        jsr MOS_SID_TONE

        // Print Acorn MOS banner
        lda #<STR_MOS_BANNER
        ldx #>STR_MOS_BANNER
        jsr PRINT_STR

        // Enter Language ROM: BBC BASIC II!
        jmp BASIC_COLD

// ----------------------------------------------------------------------------
// MOS INTERRUPT HANDLERS (NMI = Escape / F9, IRQ = 60 Hz VBLANK TIME Clock)
// ----------------------------------------------------------------------------
MOS_NMI:
        pha
        lda #$80
        sta MOS_ESC             // Signal BBC Escape condition
        pla
        rti

MOS_IRQ:
        pha
        lda VIC_STATUS          // Reading VIC_STATUS clears VIC VBLANK IRQ bit 7
        bpl !irq_r+
        // Increment 32-bit 60 Hz OS_TIME counter
        inc OS_TIME+0
        bne !irq_r+
        inc OS_TIME+1
        bne !irq_r+
        inc OS_TIME+2
        bne !irq_r+
        inc OS_TIME+3
!irq_r: pla
        rti

// ----------------------------------------------------------------------------
// LOW-LEVEL ACIA SERIAL OUTPUT & KEYBOARD INPUT (OSRDCH $FFE0)
// ----------------------------------------------------------------------------
MOS_SER_OUT:
        pha
!mso_w: lda ACIA_STAT
        and #$10
        beq !mso_w-
        pla
        sta ACIA_DATA
        rts

MOS_SER_STR:
        sta MOS_P1_L
        stx MOS_P1_H
        ldy #$00
!mss_l: lda (MOS_P1_L),y
        beq !mss_r+
        jsr MOS_SER_OUT
        iny
        bne !mss_l-
        inc MOS_P1_H
        jmp !mss_l-
!mss_r: rts

// OSRDCH ($FFE0): Wait for character from ACIA. Returns C=1 on Escape, C=0 + A=char.
MOS_OSRDCH:
        lda MOS_ESC
        bmi !rd_esc+
        lda MOS_UNGET
        beq !rd_wait+
        ldx #$00
        stx MOS_UNGET
        clc
        rts
!rd_wait:
        lda MOS_ESC
        bmi !rd_esc+
        lda ACIA_STAT
        and #$08
        beq !rd_wait-
        lda ACIA_DATA
        cmp #$1b                // ESC key
        beq !rd_esc+
        cmp #$03                // Ctrl+C
        beq !rd_esc+
        clc
        rts
!rd_esc:
        lda #$80
        sta MOS_ESC
        lda #$1b
        sec
        rts

// OSNEWL ($FFE7): Output CR + LF
MOS_OSNEWL:
        lda #$0d
        jsr MOS_OSWRCH
        lda #$0a
        jmp MOS_OSWRCH

// OSASCI ($FFE3): Output char A, expanding CR ($0D) to CR + LF
MOS_OSASCI:
        cmp #$0d
        beq MOS_OSNEWL
        // Fall through into MOS_OSWRCH!

// ----------------------------------------------------------------------------
// MOS VDU BYTECODE DRIVER (OSWRCH $FFEE)
// Supports BBC VDU 4, 5, 7, 12, 16, 17, 18, 19, 22, 23, 24, 25 (PLOT),
//                  26, 28, 29, 30, 31 (TAB x,y)
// ----------------------------------------------------------------------------
MOS_OSWRCH:
        pha
        txa
        pha
        tya
        pha
        // Retrieve original A from stack (SP+3)
        tsx
        lda $0103,x

        // Are we collecting parameter bytes for a multi-byte VDU sequence?
        ldx VDU_NEED
        beq !vdu_top+
        ldx VDU_IDX
        sta VDU_Q,x
        inc VDU_IDX
        dec VDU_NEED
        bne !vdu_dj+
        jsr MOS_VDU_EXEC
!vdu_dj:
        jmp !vdu_done+

!vdu_top:
        cmp #32
        bcs !vdu_txtj+          // Printable ASCII & UDGs ($20..$FF)
        cmp #4                  // VDU 4: Text at text cursor
        beq !vdu_4+
        cmp #5                  // VDU 5: Text at graphics cursor
        beq !vdu_5+
        cmp #7                  // VDU 7: Bell (SID beep)
        beq !vdu_7j+
        cmp #8                  // BS
        beq !vdu_txtj+
        cmp #9                  // TAB
        beq !vdu_txtj+
        cmp #10                 // LF
        beq !vdu_txtj+
        cmp #12                 // VDU 12: CLS
        beq !vdu_12j+
        cmp #13                 // CR
        beq !vdu_txtj+
        cmp #16                 // VDU 16: CLG (clear graphics)
        beq !vdu_16j+
        cmp #17                 // VDU 17, c: COLOUR (1 param)
        beq !vdu_1pj+
        cmp #18                 // VDU 18, m, c: GCOL (2 params)
        beq !vdu_2pj+
        cmp #19                 // VDU 19, l, p, r, g, b: Palette (5 params)
        beq !vdu_5pj+
        cmp #22                 // VDU 22, m: MODE (1 param)
        beq !vdu_1pj+
        cmp #23                 // VDU 23, ch, b0..b7: UDG / cursor (9 params)
        beq !vdu_9pj+
        cmp #24                 // VDU 24, x1;y1;x2;y2;: Graphics window (8 params)
        beq !vdu_8pj+
        cmp #25                 // VDU 25, k, xl, xh, yl, yh: PLOT (5 params)
        beq !vdu_5pj+
        cmp #26                 // VDU 26: Reset default windows & ORIGIN
        beq !vdu_26j+
        cmp #28                 // VDU 28, l, b, r, t: Text window (4 params)
        beq !vdu_4pj+
        cmp #29                 // VDU 29, xl, xh, yl, yh: Graphics ORIGIN (4 params)
        beq !vdu_4pj+
        cmp #30                 // VDU 30: Home text cursor
        beq !vdu_30j+
        cmp #31                 // VDU 31, x, y: TAB(x, y) (2 params)
        bne !vdu_dj-
!vdu_2pj: jmp !vdu_2p+
!vdu_1pj: jmp !vdu_1p+
!vdu_4pj: jmp !vdu_4p+
!vdu_5pj: jmp !vdu_5p+
!vdu_8pj: jmp !vdu_8p+
!vdu_9pj: jmp !vdu_9p+
!vdu_txtj: jmp !vdu_txt+
!vdu_7j:  jmp !vdu_7+
!vdu_12j: jmp !vdu_12+
!vdu_16j: jmp !vdu_16+
!vdu_26j: jmp !vdu_26+
!vdu_30j: jmp !vdu_30+

!vdu_4:
        lda #$00
        sta VDU5_ON
        jmp !vdu_done+
!vdu_5:
        lda #$01
        sta VDU5_ON
        jmp !vdu_done+

!vdu_txt:
        // In VDU 5 mode, render text transparently at graphics cursor (GX, GY)!
        ldx VDU5_ON
        beq !vdu_t4+
        cmp #$20
        bcs !vdu_5ch+
        cmp #$0d                // VDU 5 CR: GX = viewport left (G_WX0)
        beq !vdu_5cr+
        cmp #$0a                // VDU 5 LF: GY -= 8
        beq !vdu_5lf+
        cmp #$08                // VDU 5 BS: GX -= 8
        beq !vdu_5bs+
        jmp !vdu_done+
!vdu_5ch:
        sta MOS_T0
        lda GX_L
        sta VIC_GFX_XL
        lda GX_H
        sta VIC_GFX_XH
        lda BBC_MAXY
        sec
        sbc GY
        sta VIC_GFX_Y
        lda GCOL_FG
        sta VIC_FGCOL
        lda MOS_T0
        sta VIC_BBC_GCH         // Plot transparent 8x8 BBC/UDG glyph at (GX, GY)!
        lda TXT_FG
        sta VIC_FGCOL
        lda GX_L
        clc
        adc #$08
        sta GX_L
        bcc !vdu_5r+
        inc GX_H
!vdu_5r:
        jmp !vdu_done+
!vdu_5cr:
        lda G_WX0_L
        sta GX_L
        lda G_WX0_H
        sta GX_H
        jmp !vdu_done+
!vdu_5lf:
        lda GY
        sec
        sbc #$08
        bcs !vdu_5lf1+
        lda #$00
!vdu_5lf1:
        sta GY
        jmp !vdu_done+
!vdu_5bs:
        lda GX_L
        sec
        sbc #$08
        sta GX_L
        bcs !vdu_5r-
        dec GX_H
        jmp !vdu_done+

!vdu_t4:
        cmp #$20
        bcc !vdu_crchk+
        inc PR_COUNT            // Track COUNT (chars printed since newline)
        jmp !vdu_out+
!vdu_crchk:
        cmp #$0d
        bne !vdu_out+
        lda #$00
        sta PR_COUNT
        lda #$0d
!vdu_out:
        jsr MOS_SER_OUT
        jmp !vdu_done+

!vdu_7:
        lda #<7382
        ldx #>7382
        ldy #8
        jsr MOS_SID_TONE
        jmp !vdu_done+

!vdu_12:
        // CLS: Clear Serial Console + BBC CRTC text window & home cursor
        lda #$00
        sta PR_COUNT
        lda #<STR_VT_CLS
        ldx #>STR_VT_CLS
        jsr MOS_SER_STR
        lda TXT_BG
        sta VIC_BGCOL
        lda TXT_FG
        sta VIC_FGCOL
        lda #$01
        sta VIC_CMD
        jmp !vdu_done+

!vdu_16:
        // CLG: Clear BBC graphics bitmap to GCOL_BG
        lda GCOL_BG
        sta VIC_BGCOL
        lda #$07                // VIC CMD_CLEAR_HIRES
        sta VIC_CMD
        jmp !vdu_done+

!vdu_26:
        // VDU 26: Reset graphics & text windows, ORIGIN 0,0, VDU 4, home cursor
        jsr MOS_RESET_WINDOWS
        jmp !vdu_done+

!vdu_30:
        lda VIC_TWIN_L
        sta VIC_CUR_X
        lda VIC_TWIN_T
        sta VIC_CUR_Y
        lda #<STR_VT_HOME
        ldx #>STR_VT_HOME
        jsr MOS_SER_STR
        jmp !vdu_done+

!vdu_1p:
        ldx #$01
        jmp !vdu_setp+
!vdu_2p:
        ldx #$02
        jmp !vdu_setp+
!vdu_4p:
        ldx #$04
        jmp !vdu_setp+
!vdu_5p:
        ldx #$05
        jmp !vdu_setp+
!vdu_8p:
        ldx #$08
        jmp !vdu_setp+
!vdu_9p:
        ldx #$09
!vdu_setp:
        sta VDU_CMD
        stx VDU_NEED
        lda #$00
        sta VDU_IDX

!vdu_done:
        pla
        tay
        pla
        tax
        pla
        rts

// Reset graphics viewport, text window, ORIGIN (0,0), and VDU 4
MOS_RESET_WINDOWS:
        lda #$00
        sta G_ORGX_L
        sta G_ORGX_H
        sta G_ORGY_L
        sta G_ORGY_H
        sta G_WX0_L
        sta G_WX0_H
        sta G_WY0
        sta VDU5_ON
        sta VIC_TWIN_L
        sta VIC_TWIN_T
        sta VIC_CUR_X
        sta VIC_CUR_Y
        lda BBC_MAXX_L
        sta G_WX1_L
        lda BBC_MAXX_H
        sta G_WX1_H
        lda BBC_MAXY
        sta G_WY1
        ldx MOS_MODE
        lda BBC_MODE_MAXCOL,x
        sta VIC_TWIN_R
        lda BBC_MODE_MAXROW,x
        sta VIC_TWIN_B
        rts

// Dispatch completed multi-byte VDU command
MOS_VDU_EXEC:
        lda VDU_CMD
        cmp #17
        beq !ve_17+
        cmp #18
        beq !ve_18+
        cmp #19
        beq !ve_19j+
        cmp #22
        beq !ve_22j+
        cmp #23
        beq !ve_23j+
        cmp #24
        beq !ve_24j+
        cmp #25
        beq !ve_25j+
        cmp #28
        beq !ve_28j+
        cmp #29
        beq !ve_29j+
        cmp #31
        beq !ve_31j+
        rts
!ve_19j: jmp !ve_19+
!ve_22j: jmp !ve_22+
!ve_23j: jmp !ve_23+
!ve_24j: jmp !ve_24+
!ve_25j: jmp !ve_25+
!ve_28j: jmp !ve_28+
!ve_29j: jmp !ve_29+
!ve_31j: jmp !ve_31+

!ve_17: // VDU 17, c -> COLOUR c (0..15 FG, 128..143 BG)
        lda VDU_Q+0
        bmi !ve_17bg+
        and #$0f
        sta TXT_FG
        sta VIC_FGCOL
        rts
!ve_17bg:
        and #$0f
        sta TXT_BG
        sta VIC_BGCOL
        rts

!ve_18: // VDU 18, m, c -> GCOL m, c
        lda VDU_Q+0
        and #$07
        sta GCOL_ACT
        lda VDU_Q+1
        bmi !ve_18bg+
        and #$0f
        sta GCOL_FG
        rts
!ve_18bg:
        and #$0f
        sta GCOL_BG
        sta VIC_BGCOL
        lda #$08                // VIC CMD_RECOLOR_BG (live recolor Hi-Res BG!)
        sta VIC_CMD
        rts

!ve_19: // VDU 19, l, p, r, g, b -> Palette remap logical color l to physical color p (or RGB if p>=16)
        lda VDU_Q+0
        and #$0f
        sta MOS_T0
        asl
        clc
        adc MOS_T0              // l * 3 (0..45)
        tax
        lda VDU_Q+1
        cmp #16
        bcs !ve_19rgb+
        and #$07                // BBC physical color 0..7
        tay
        lda BBC_PAL_R,y
        sta VIC_PALETTE+0,x
        lda BBC_PAL_G,y
        sta VIC_PALETTE+1,x
        lda BBC_PAL_B,y
        sta VIC_PALETTE+2,x
        rts
!ve_19rgb:
        // Extension: p >= 16 sets exact 24-bit RGB from (r, g, b)!
        lda VDU_Q+2
        sta VIC_PALETTE+0,x
        lda VDU_Q+3
        sta VIC_PALETTE+1,x
        lda VDU_Q+4
        sta VIC_PALETTE+2,x
        rts

!ve_22: // VDU 22, m -> Authentic Acorn BBC Screen Modes 0..7!
        lda VDU_Q+0
MOS_SET_BBC_MODE:
        and #$07
        sta MOS_MODE
        tax
        // Load mode's exact graphics bounds (MODE 0=640x256, 1/4=320x256, 2/5=160x256)
        lda BBC_MODE_MAXX_L,x
        sta BBC_MAXX_L
        lda BBC_MODE_MAXX_H,x
        sta BBC_MAXX_H
        lda BBC_MODE_MAXY,x
        sta BBC_MAXY

        // Authentic BBC default colors: White (7) on Black (0)
        lda #$00
        sta TXT_BG
        sta GCOL_BG
        sta GCOL_ACT
        sta VIC_BGCOL
        sta VIC_GFX_CT
        lda #$07
        sta TXT_FG
        sta GCOL_FG
        sta VIC_FGCOL

        // Activate BBC CRTC Mode (sets authentic BBC 8x8 or Mode 7 SAA5050 font & palette!)
        lda MOS_MODE
        ora #$80
        sta VIC_BBC_MD
        // Display ON | VBLANK IRQ ON | Cursor ON | Blink ON | Serial Mirror ON
        lda #$3d
        sta VIC_CTRL
        lda #$00
        sta GX_L
        sta GX_H
        sta GY
        sta G_PX_L
        sta G_PX_H
        sta G_PY
        jmp MOS_RESET_WINDOWS

BBC_MODE_MAXX_L: .byte <639, <319, <159, <639, <319, <159, <319, <319
BBC_MODE_MAXX_H: .byte >639, >319, >159, >639, >319, >159, >319, >319
BBC_MODE_MAXY:   .byte  255,  255,  255,  249,  255,  255,  249,  249
BBC_MODE_MAXCOL: .byte   79,   39,   19,   79,   39,   19,   39,   39
BBC_MODE_MAXROW: .byte   31,   31,   31,   24,   31,   31,   24,   24
BBC_PAL_R:       .byte $00, $ff, $00, $ff, $00, $ff, $00, $ff
BBC_PAL_G:       .byte $00, $00, $ff, $ff, $00, $00, $ff, $ff
BBC_PAL_B:       .byte $00, $00, $00, $00, $ff, $ff, $ff, $ff

!ve_23: // VDU 23, ch, b0..b7 -> Define 8x8 UDG (ch=128..255 -> $4C00..$4FFF) or cursor (ch=1)
        lda VDU_Q+0
        cmp #$01
        beq !ve_23cur+
        bpl !ve_23r+            // ch < 128 -> ignore
        sec
        sbc #$80                // 0..127
        sta MOS_T0
        asl
        asl
        asl                     // (ch & $1F) << 3 -> low byte
        sta MOS_P1_L
        lda MOS_T0
        lsr
        lsr
        lsr
        lsr
        lsr                     // (ch - $80) >> 5 (0..3)
        clc
        adc #>VIC_CHARRAM       // $4C..$4F
        sta MOS_P1_H
        ldy #$00
!ve_23l:
        lda VDU_Q+1,y
        sta (MOS_P1_L),y
        iny
        cpy #$08
        bcc !ve_23l-
!ve_23r:
        rts
!ve_23cur:
        // VDU 23, 1, 0;0;0;0; hides cursor, VDU 23, 1, 1;0;0;0; shows cursor
        lda VDU_Q+1
        beq !ve_23off+
        lda VIC_CTRL
        ora #$08
        sta VIC_CTRL
        rts
!ve_23off:
        lda VIC_CTRL
        and #$f7
        sta VIC_CTRL
        rts

!ve_24: // VDU 24, x1l,x1h, y1l,y1h, x2l,x2h, y2l,y2h -> Graphics viewport
        // Clamp (x1, y1) -> G_WX0, G_WY0
        lda VDU_Q+0
        sta MOS_T0
        lda VDU_Q+1
        sta MOS_T1
        jsr MOS_CLAMP_X_PAIR
        lda MOS_T0
        sta G_WX0_L
        lda MOS_T1
        sta G_WX0_H
        lda VDU_Q+2
        ldx VDU_Q+3
        jsr MOS_CLAMP_Y_PAIR
        sta G_WY0
        // Clamp (x2, y2) -> G_WX1, G_WY1
        lda VDU_Q+4
        sta MOS_T0
        lda VDU_Q+5
        sta MOS_T1
        jsr MOS_CLAMP_X_PAIR
        lda MOS_T0
        sta G_WX1_L
        lda MOS_T1
        sta G_WX1_H
        lda VDU_Q+6
        ldx VDU_Q+7
        jsr MOS_CLAMP_Y_PAIR
        sta G_WY1
        rts

!ve_25: // VDU 25, k, xl, xh, yl, yh -> PLOT k, x, y
        jmp MOS_DO_PLOT

!ve_28: // VDU 28, l, b, r, t -> Text window & home cursor to (l, t)
        lda VDU_Q+0
        sta VIC_TWIN_L
        sta VIC_CUR_X
        lda VDU_Q+1
        sta VIC_TWIN_B
        lda VDU_Q+2
        sta VIC_TWIN_R
        lda VDU_Q+3
        sta VIC_TWIN_T
        sta VIC_CUR_Y
        rts

!ve_29: // VDU 29, xl, xh, yl, yh -> Graphics ORIGIN (x, y)
        lda VDU_Q+0
        sta G_ORGX_L
        lda VDU_Q+1
        sta G_ORGX_H
        lda VDU_Q+2
        sta G_ORGY_L
        lda VDU_Q+3
        sta G_ORGY_H
        rts

!ve_31: // VDU 31, x, y -> TAB(x, y) relative to active text window
        lda VDU_Q+0
        clc
        adc VIC_TWIN_L
        sta VIC_CUR_X
        lda VDU_Q+1
        clc
        adc VIC_TWIN_T
        sta VIC_CUR_Y
        // Also emit VT100 ESC[row+1;col+1H to Serial Console
        lda #$1b
        jsr MOS_SER_OUT
        lda #'['
        jsr MOS_SER_OUT
        lda VIC_CUR_Y
        clc
        adc #$01
        jsr MOS_SER_DEC8
        lda #';'
        jsr MOS_SER_OUT
        lda VIC_CUR_X
        clc
        adc #$01
        jsr MOS_SER_DEC8
        lda #'H'
        jmp MOS_SER_OUT

// Helper: clamp signed 16-bit (MOS_T0, MOS_T1) to [0..BBC_MAXX]
MOS_CLAMP_X_PAIR:
        lda MOS_T1
        bmi !cxp_0+
        lda BBC_MAXX_L
        sec
        sbc MOS_T0
        lda BBC_MAXX_H
        sbc MOS_T1
        bcc !cxp_hi+
        rts
!cxp_hi:
        lda BBC_MAXX_L
        sta MOS_T0
        lda BBC_MAXX_H
        sta MOS_T1
        rts
!cxp_0: lda #$00
        sta MOS_T0
        sta MOS_T1
        rts

// Helper: clamp signed 16-bit (A=lo, X=hi) to [0..BBC_MAXY] -> A
MOS_CLAMP_Y_PAIR:
        cpx #$00
        bmi !cyp_0+
        bne !cyp_hi+
        cmp BBC_MAXY
        bcc !cyp_ok+
        beq !cyp_ok+
!cyp_hi:
        lda BBC_MAXY
!cyp_ok:
        rts
!cyp_0: lda #$00
        rts

// Print unsigned byte A (0..99) in decimal to Serial Console (for VT100 TAB)
MOS_SER_DEC8:
        ldx #$00
!sd8_l: cmp #10
        bcc !sd8_o+
        sec
        sbc #10
        inx
        jmp !sd8_l-
!sd8_o: pha
        txa
        beq !sd8_u+
        ora #'0'
        jsr MOS_SER_OUT
!sd8_u: pla
        ora #'0'
        jmp MOS_SER_OUT

// ----------------------------------------------------------------------------
// MOS BBC CRTC GRAPHICS ENGINE (MODE 0: 640x256, 1/4: 320x256, 2/5: 160x256)
// BBC Micro coordinate space: X = 0..BBC_MAXX (left->right), Y = 0..255 (bottom->top)
// ----------------------------------------------------------------------------
// Plot single pixel at BBC coords (G_X0_L/H, G_Y0) clipped to VDU 24 viewport [G_WX0..G_WX1, G_WY0..G_WY1]
MOS_PLOT_BBC:
        // Clip X: G_WX0 <= G_X0 <= G_WX1 (and G_X0 >= 0)
        lda G_X0_H
        bmi !mpb_r+
        lda G_X0_L
        sec
        sbc G_WX0_L
        lda G_X0_H
        sbc G_WX0_H
        bcc !mpb_r+             // G_X0 < G_WX0
        lda G_WX1_L
        sec
        sbc G_X0_L
        lda G_WX1_H
        sbc G_X0_H
        bcc !mpb_r+             // G_X0 > G_WX1
        // Clip Y: G_WY0 <= G_Y0 <= G_WY1
        lda G_Y0
        cmp G_WY0
        bcc !mpb_r+             // G_Y0 < G_WY0
        lda G_WY1
        cmp G_Y0
        bcc !mpb_r+             // G_Y0 > G_WY1
        // Convert BBC Y (0=bottom) -> CRTC screen Y = BBC_MAXY - G_Y0
        lda BBC_MAXY
        sec
        sbc G_Y0
        sta VIC_GFX_Y
        lda G_X0_L
        sta VIC_GFX_XL
        lda G_X0_H
        sta VIC_GFX_XH
        lda GCOL_ACT
        cmp #$04                // GCOL 4 = EOR invert mode!
        beq !mpb_eor+
        lda GCOL_FG
        sta VIC_GFX_PX
!mpb_r: rts
!mpb_eor:
        lda VIC_GFX_PX
        eor GCOL_FG
        and #$0f
        sta VIC_GFX_PX
        rts

// Save old (GX, GY) -> (G_PX, G_PY), then set (GX, GY) = (G_X1, G_Y1)
MOS_ADV_GCURS:
        lda GX_L
        sta G_PX_L
        lda GX_H
        sta G_PX_H
        lda GY
        sta G_PY
        lda G_X1_L
        sta GX_L
        lda G_X1_H
        sta GX_H
        lda G_Y1
        sta GY
        rts

// Clamp signed 16-bit VDU_Q+1/+2 -> G_X1_L/H (0..BBC_MAXX) and VDU_Q+3/+4 -> G_Y1 (0..BBC_MAXY)
MOS_CLAMP_XY:
        lda VDU_Q+2
        bmi !mcx_0+
        // Check if VDU_Q+1/+2 > BBC_MAXX_L/H
        lda BBC_MAXX_L
        sec
        sbc VDU_Q+1
        lda BBC_MAXX_H
        sbc VDU_Q+2
        bcc !mcx_hi+
        lda VDU_Q+1
        sta G_X1_L
        lda VDU_Q+2
        sta G_X1_H
        jmp !mcy+
!mcx_hi:
        lda BBC_MAXX_L
        sta G_X1_L
        lda BBC_MAXX_H
        sta G_X1_H
        jmp !mcy+
!mcx_0: lda #$00
        sta G_X1_L
        sta G_X1_H

!mcy:   lda VDU_Q+4
        bmi !mcy_0+
        bne !mcy_hi+
        lda BBC_MAXY
        cmp VDU_Q+3
        bcc !mcy_hi+
        lda VDU_Q+3
        sta G_Y1
        rts
!mcy_hi:
        lda BBC_MAXY
        sta G_Y1
        rts
!mcy_0: lda #$00
        sta G_Y1
        rts

// Execute VDU 25, k, xl, xh, yl, yh (relative, absolute+ORIGIN, lines, points, triangles, rects, circles)
MOS_DO_PLOT:
        lda VDU_Q+0
        cmp #145                // Circle outline of radius X centered at (GX, GY)!
        beq !mp_cj+
        cmp #153
        bne !mp_nc+
!mp_cj: jmp MOS_DRAW_CIRCLE
!mp_nc:

        // Relative PLOT codes (0=rel MOVE, 1=rel DRAW, 65=rel POINT, 81=rel TRIANGLE) add (GX, GY)
        cmp #0
        beq !mp_rel+
        cmp #1
        beq !mp_rel+
        cmp #65
        beq !mp_rel+
        cmp #81
        beq !mp_rel+
        // Absolute PLOT codes add graphics ORIGIN (G_ORGX, G_ORGY)
        lda VDU_Q+1
        clc
        adc G_ORGX_L
        sta VDU_Q+1
        lda VDU_Q+2
        adc G_ORGX_H
        sta VDU_Q+2
        lda VDU_Q+3
        clc
        adc G_ORGY_L
        sta VDU_Q+3
        lda VDU_Q+4
        adc G_ORGY_H
        sta VDU_Q+4
        jmp !mp_cl+
!mp_rel:
        lda VDU_Q+1
        clc
        adc GX_L
        sta VDU_Q+1
        lda VDU_Q+2
        adc GX_H
        sta VDU_Q+2
        lda VDU_Q+3
        clc
        adc GY
        sta VDU_Q+3
        lda VDU_Q+4
        adc #$00
        sta VDU_Q+4
!mp_cl:
        jsr MOS_CLAMP_XY
        lda VDU_Q+0
        cmp #0                  // Relative MOVE
        beq !mp_move+
        cmp #4                  // Absolute MOVE
        beq !mp_move+
        cmp #1                  // Relative DRAW
        beq !mp_draw+
        cmp #5                  // Absolute DRAW
        beq !mp_draw+
        cmp #65                 // Relative Point
        beq !mp_pt+
        cmp #69                 // Absolute Point
        beq !mp_pt+
        cmp #81                 // Relative Filled Triangle
        beq !mp_tri+
        cmp #85                 // Absolute Filled Triangle
        beq !mp_tri+
        cmp #87                 // Filled Triangle (BG/FG)
        beq !mp_tri+
        cmp #97                 // Filled rectangle from (GX,GY) to (X1,Y1)
        beq !mp_rect+
        cmp #101
        beq !mp_rect+
        jmp !mp_draw+

!mp_move:
        jmp MOS_ADV_GCURS

!mp_pt:
        lda G_X1_L
        sta G_X0_L
        lda G_X1_H
        sta G_X0_H
        lda G_Y1
        sta G_Y0
        jsr MOS_PLOT_BBC
        jmp MOS_ADV_GCURS

!mp_tri:
        jmp MOS_DRAW_TRI

!mp_rect:
        jmp MOS_DRAW_RECT

!mp_circ:
        jmp MOS_DRAW_CIRCLE

!mp_draw:
        // 16-bit Bresenham line from (GX, GY) to (G_X1, G_Y1)
        lda GX_L
        sta G_X0_L
        lda GX_H
        sta G_X0_H
        lda GY
        sta G_Y0

        // dx = |x1 - x0|, sx = +-1
        lda G_X1_L
        sec
        sbc G_X0_L
        sta G_DX_L
        lda G_X1_H
        sbc G_X0_H
        sta G_DX_H
        bpl !md_xp+
        lda #$00
        sec
        sbc G_DX_L
        sta G_DX_L
        lda #$00
        sbc G_DX_H
        sta G_DX_H
        lda #$ff
        sta G_SX_L
        sta G_SX_H
        jmp !md_dy+
!md_xp: lda #$01
        sta G_SX_L
        lda #$00
        sta G_SX_H

!md_dy: // dy = |y1 - y0|, sy = +-1
        lda G_Y1
        sec
        sbc G_Y0
        bcs !md_yp+
        eor #$ff
        clc
        adc #$01
        sta G_DY
        lda #$ff
        sta G_SY
        jmp !md_err+
!md_yp: sta G_DY
        lda #$01
        sta G_SY

!md_err:
        lda G_DX_L
        sec
        sbc G_DY
        sta G_ERR_L
        lda G_DX_H
        sbc #$00
        sta G_ERR_H

!md_lp:
        jsr MOS_PLOT_BBC
        lda G_X0_L
        cmp G_X1_L
        bne !md_st+
        lda G_X0_H
        cmp G_X1_H
        bne !md_st+
        lda G_Y0
        cmp G_Y1
        beq !md_fin+
!md_st:
        lda G_ERR_L
        asl
        sta G_E2_L
        lda G_ERR_H
        rol
        sta G_E2_H

        // If e2 + dy > 0 -> err -= dy; x0 += sx
        lda G_E2_L
        clc
        adc G_DY
        sta MOS_T0
        lda G_E2_H
        adc #$00
        bmi !md_cy+
        ora MOS_T0
        beq !md_cy+
        lda G_ERR_L
        sec
        sbc G_DY
        sta G_ERR_L
        lda G_ERR_H
        sbc #$00
        sta G_ERR_H
        lda G_X0_L
        clc
        adc G_SX_L
        sta G_X0_L
        lda G_X0_H
        adc G_SX_H
        sta G_X0_H
!md_cy:
        // If e2 - dx < 0 -> err += dx; y0 += sy
        lda G_E2_L
        sec
        sbc G_DX_L
        lda G_E2_H
        sbc G_DX_H
        bpl !md_lp-
        lda G_ERR_L
        clc
        adc G_DX_L
        sta G_ERR_L
        lda G_ERR_H
        adc G_DX_H
        sta G_ERR_H
        lda G_Y0
        clc
        adc G_SY
        sta G_Y0
        jmp !md_lp-

!md_fin:
        jmp MOS_ADV_GCURS

// Filled Triangle (PLOT 81 / 85 / 87) between (G_PX,G_PY), (GX,GY), and (G_X1,G_Y1)
// Exact scanline rasterizer using 16x8/8 integer edge interpolation (TRI_LERP).
MOS_DRAW_TRI:
        lda G_PX_L
        sta TRI_X0_L
        lda G_PX_H
        sta TRI_X0_H
        lda G_PY
        sta TRI_Y0
        lda GX_L
        sta TRI_X1_L
        lda GX_H
        sta TRI_X1_H
        lda GY
        sta TRI_Y1
        lda G_X1_L
        sta TRI_X2_L
        lda G_X1_H
        sta TRI_X2_H
        lda G_Y1
        sta TRI_Y2

        // Sort 3 vertices by Y ascending: TRI_Y0 <= TRI_Y1 <= TRI_Y2
        lda TRI_Y1
        cmp TRI_Y0
        bcs !ts_1+
        jsr !ts_sw01+
!ts_1:  lda TRI_Y2
        cmp TRI_Y1
        bcs !ts_2+
        jsr !ts_sw12+
!ts_2:  lda TRI_Y1
        cmp TRI_Y0
        bcs !ts_go+
        jsr !ts_sw01+

!ts_go:
        lda TRI_Y0
        sta G_Y0                // Current scanline y = TRI_Y0 .. TRI_Y2
!ts_yl:
        // Long edge xa = lerp(V0 -> V2, y - Y0, Y2 - Y0) -> TRI_SCR+8/+9
        lda TRI_X0_L
        sta TRI_SCR+12
        lda TRI_X0_H
        sta TRI_SCR+13
        lda TRI_X2_L
        sta TRI_SCR+14
        lda TRI_X2_H
        sta TRI_SCR+15
        lda G_Y0
        sec
        sbc TRI_Y0
        sta TRI_SCR+2           // num
        lda TRI_Y2
        sec
        sbc TRI_Y0
        sta TRI_SCR+7           // den
        jsr TRI_LERP
        lda TRI_SCR+3
        sta TRI_SCR+8           // xa lo
        lda TRI_SCR+4
        sta TRI_SCR+9           // xa hi

        // Short edge xb: if y < TRI_Y1 -> V0..V1, else V1..V2 -> TRI_SCR+10/+11
        lda G_Y0
        cmp TRI_Y1
        bcs !ts_bot+
        lda TRI_X0_L
        sta TRI_SCR+12
        lda TRI_X0_H
        sta TRI_SCR+13
        lda TRI_X1_L
        sta TRI_SCR+14
        lda TRI_X1_H
        sta TRI_SCR+15
        lda G_Y0
        sec
        sbc TRI_Y0
        sta TRI_SCR+2
        lda TRI_Y1
        sec
        sbc TRI_Y0
        sta TRI_SCR+7
        jmp !ts_lb+
!ts_bot:
        lda TRI_X1_L
        sta TRI_SCR+12
        lda TRI_X1_H
        sta TRI_SCR+13
        lda TRI_X2_L
        sta TRI_SCR+14
        lda TRI_X2_H
        sta TRI_SCR+15
        lda G_Y0
        sec
        sbc TRI_Y1
        sta TRI_SCR+2
        lda TRI_Y2
        sec
        sbc TRI_Y1
        sta TRI_SCR+7
!ts_lb:
        jsr TRI_LERP
        lda TRI_SCR+3
        sta TRI_SCR+10          // xb lo
        lda TRI_SCR+4
        sta TRI_SCR+11          // xb hi

        // Ensure xa <= xb (swap if xa > xb)
        lda TRI_SCR+8
        sec
        sbc TRI_SCR+10
        lda TRI_SCR+9
        sbc TRI_SCR+11
        bcc !ts_sp+
        lda TRI_SCR+8
        ldx TRI_SCR+10
        sta TRI_SCR+10
        stx TRI_SCR+8
        lda TRI_SCR+9
        ldx TRI_SCR+11
        sta TRI_SCR+11
        stx TRI_SCR+9
!ts_sp:
        // Draw horizontal span x = xa .. xb at scanline G_Y0
        lda TRI_SCR+8
        sta G_X0_L
        lda TRI_SCR+9
        sta G_X0_H
!ts_xl:
        jsr MOS_PLOT_BBC
        lda G_X0_L
        cmp TRI_SCR+10
        bne !ts_xi+
        lda G_X0_H
        cmp TRI_SCR+11
        beq !ts_yn+
!ts_xi: inc G_X0_L
        bne !ts_xl-
        inc G_X0_H
        jmp !ts_xl-
!ts_yn:
        lda G_Y0
        cmp TRI_Y2
        beq !ts_done+
        inc G_Y0
        jmp !ts_yl-
!ts_done:
        jmp MOS_ADV_GCURS

!ts_sw01:
        lda TRI_X0_L ; ldx TRI_X1_L ; sta TRI_X1_L ; stx TRI_X0_L
        lda TRI_X0_H ; ldx TRI_X1_H ; sta TRI_X1_H ; stx TRI_X0_H
        lda TRI_Y0   ; ldx TRI_Y1   ; sta TRI_Y1   ; stx TRI_Y0
        rts
!ts_sw12:
        lda TRI_X1_L ; ldx TRI_X2_L ; sta TRI_X2_L ; stx TRI_X1_L
        lda TRI_X1_H ; ldx TRI_X2_H ; sta TRI_X2_H ; stx TRI_X1_H
        lda TRI_Y1   ; ldx TRI_Y2   ; sta TRI_Y2   ; stx TRI_Y1
        rts

// Exact integer edge interpolation:
//   Inputs:  x0 = TRI_SCR+12/+13, x1 = TRI_SCR+14/+15, num = TRI_SCR+2, den = TRI_SCR+7
//   Output:  TRI_SCR+3/+4 = x0 + (x1 - x0) * num / den  (or x0 if den == 0)
TRI_LERP:
        lda TRI_SCR+7
        bne !tlp_go+
        lda TRI_SCR+12
        sta TRI_SCR+3
        lda TRI_SCR+13
        sta TRI_SCR+4
        rts
!tlp_go:
        // dx = x1 - x0 (signed 16-bit); sign in TRI_SCR+6, |dx| in TRI_SCR+0/+1
        lda #$00
        sta TRI_SCR+6
        lda TRI_SCR+14
        sec
        sbc TRI_SCR+12
        sta TRI_SCR+0
        lda TRI_SCR+15
        sbc TRI_SCR+13
        sta TRI_SCR+1
        bpl !tlp_mul+
        lda #$80
        sta TRI_SCR+6
        lda #$00
        sec
        sbc TRI_SCR+0
        sta TRI_SCR+0
        lda #$00
        sbc TRI_SCR+1
        sta TRI_SCR+1
!tlp_mul:
        // 16-bit |dx| (SCR+0/1) * 8-bit num (SCR+2) -> 24-bit unsigned (SCR+3/4/5)
        lda #$00
        sta TRI_SCR+3
        sta TRI_SCR+4
        sta TRI_SCR+5
        ldx #$08
!tlp_ml:
        asl TRI_SCR+3
        rol TRI_SCR+4
        rol TRI_SCR+5
        asl TRI_SCR+2
        bcc !tlp_mn+
        lda TRI_SCR+3
        clc
        adc TRI_SCR+0
        sta TRI_SCR+3
        lda TRI_SCR+4
        adc TRI_SCR+1
        sta TRI_SCR+4
        bcc !tlp_mn+
        inc TRI_SCR+5
!tlp_mn:
        dex
        bne !tlp_ml-

        // 24-bit (SCR+5, SCR+4, SCR+3) / 8-bit den (SCR+7) -> quotient in (SCR+4, SCR+3)
        lda #$00                // 8-bit remainder
        ldx #24
!tlp_dl:
        asl TRI_SCR+3
        rol TRI_SCR+4
        rol TRI_SCR+5
        rol
        bcs !tlp_ds+
        cmp TRI_SCR+7
        bcc !tlp_dn+
!tlp_ds:
        sbc TRI_SCR+7
        inc TRI_SCR+3
!tlp_dn:
        dex
        bne !tlp_dl-

        // Apply sign: result = x0 +- quotient
        bit TRI_SCR+6
        bmi !tlp_sub+
        lda TRI_SCR+12
        clc
        adc TRI_SCR+3
        sta TRI_SCR+3
        lda TRI_SCR+13
        adc TRI_SCR+4
        sta TRI_SCR+4
        rts
!tlp_sub:
        lda TRI_SCR+12
        sec
        sbc TRI_SCR+3
        sta TRI_SCR+3
        lda TRI_SCR+13
        sbc TRI_SCR+4
        sta TRI_SCR+4
        rts

// Filled rectangle from (GX, GY) to (G_X1, G_Y1)
MOS_DRAW_RECT:
        // Ensure Xmin in G_DX_L/H, Xmax in G_SX_L/H
        lda GX_L
        sec
        sbc G_X1_L
        lda GX_H
        sbc G_X1_H
        bcc !mr_x1+
        lda G_X1_L
        sta G_DX_L
        lda G_X1_H
        sta G_DX_H
        lda GX_L
        sta G_SX_L
        lda GX_H
        sta G_SX_H
        jmp !mr_y+
!mr_x1: lda GX_L
        sta G_DX_L
        lda GX_H
        sta G_DX_H
        lda G_X1_L
        sta G_SX_L
        lda G_X1_H
        sta G_SX_H
!mr_y:  lda GY
        cmp G_Y1
        bcc !mr_y1+
        lda G_Y1
        sta G_DY                // Ymin
        lda GY
        sta G_SY                // Ymax
        jmp !mr_go+
!mr_y1: lda GY
        sta G_DY
        lda G_Y1
        sta G_SY
!mr_go:
        lda G_DY
        sta G_Y0
!mr_yl: lda G_DX_L
        sta G_X0_L
        lda G_DX_H
        sta G_X0_H
!mr_xl: jsr MOS_PLOT_BBC
        lda G_X0_L
        cmp G_SX_L
        bne !mr_xi+
        lda G_X0_H
        cmp G_SX_H
        beq !mr_yn+
!mr_xi: inc G_X0_L
        bne !mr_xl-
        inc G_X0_H
        jmp !mr_xl-
!mr_yn: lda G_Y0
        cmp G_SY
        beq !mr_done+
        inc G_Y0
        jmp !mr_yl-
!mr_done:
        jmp MOS_ADV_GCURS

// Midpoint Circle centered at (GX, GY) with radius R = VDU_Q+1 (1..99)
MOS_DRAW_CIRCLE:
        lda VDU_Q+1
        bne !mc_go+
        rts
!mc_go:
        cmp #125
        bcc !mc_ok+
        lda #124
!mc_ok:
        sta G_TMP0              // x = R
        lda #$00
        sta G_TMP1              // y = 0
        // err = 1 - R (signed 16-bit)
        lda #$01
        sec
        sbc G_TMP0
        sta G_ERR_L
        lda #$00
        sbc #$00
        sta G_ERR_H

!mc_lp:
        // Plot all 8 symmetric octant points around (GX, GY)
        lda G_TMP0
        ldx G_TMP1
        jsr !mc_oct4+
        lda G_TMP1
        ldx G_TMP0
        jsr !mc_oct4+

        inc G_TMP1              // y++
        lda G_ERR_H
        bpl !mc_decx+
        // err < 0 -> err += 2*y + 1
        lda G_TMP1
        asl
        clc
        adc #$01
        clc
        adc G_ERR_L
        sta G_ERR_L
        bcc !mc_chk+
        inc G_ERR_H
        jmp !mc_chk+
!mc_decx:
        dec G_TMP0              // x--
        // err += 2*(y - x) + 1
        lda G_TMP1
        sec
        sbc G_TMP0
        asl
        sta G_E2_L
        lda #$00
        sbc #$00
        rol
        // Simpler exact 16-bit: err += 2*y + 1 - 2*x
        lda G_TMP1
        asl
        clc
        adc #$01
        clc
        adc G_ERR_L
        sta G_ERR_L
        lda G_ERR_H
        adc #$00
        sta G_ERR_H
        lda G_TMP0
        asl
        sta MOS_T0
        lda G_ERR_L
        sec
        sbc MOS_T0
        sta G_ERR_L
        lda G_ERR_H
        sbc #$00
        sta G_ERR_H

!mc_chk:
        lda G_TMP0
        cmp G_TMP1
        bcs !mc_lp-
!mc_done:
        rts

// Plot 4 sign combinations (GX +- A, GY +- X)
!mc_oct4:
        sta G_TMP2              // dx (0..99)
        stx G_TMP3              // dy (0..99)
        // (+dx, +dy)
        lda GX_L
        clc
        adc G_TMP2
        sta G_X0_L
        lda GX_H
        adc #$00
        sta G_X0_H
        lda GY
        clc
        adc G_TMP3
        sta G_Y0
        jsr MOS_PLOT_BBC
        // (+dx, -dy)
        lda GY
        sec
        sbc G_TMP3
        bcc !mo_2+
        sta G_Y0
        jsr MOS_PLOT_BBC
!mo_2:  // (-dx, +dy)
        lda GX_L
        sec
        sbc G_TMP2
        sta G_X0_L
        lda GX_H
        sbc #$00
        sta G_X0_H
        bmi !mo_r+
        lda GY
        clc
        adc G_TMP3
        sta G_Y0
        jsr MOS_PLOT_BBC
        // (-dx, -dy)
        lda GY
        sec
        sbc G_TMP3
        bcc !mo_r+
        sta G_Y0
        jmp MOS_PLOT_BBC
!mo_r:  rts

// ----------------------------------------------------------------------------
// MOS 6581 SID SOUND DRIVER (OSWORD A=7 & BEEP)
// ----------------------------------------------------------------------------
MOS_SID_SILENCE:
        ldx #$18
        lda #$00
!ms_s:  sta SID_BASE,x
        dex
        bpl !ms_s-
        rts

// Simple pulse tone on Voice 1: A=freq_lo, X=freq_hi, Y=frames
MOS_SID_TONE:
        sta SID_BASE+0
        stx SID_BASE+1
        lda #$00
        sta SID_BASE+2
        lda #$08
        sta SID_BASE+3
        lda #$09
        sta SID_BASE+5
        lda #$a4
        sta SID_BASE+6
        lda #$0c
        sta SID_VOL
        lda #$41                // Pulse + Gate
        sta SID_BASE+4
        tya
        jsr MOS_WAIT_FRAMES
        lda #$40
        sta SID_BASE+4
        rts

MOS_WAIT_FRAMES:
        tax
        beq !mwf_r+
!mwf_l: lda VIC_FRAME
!mwf_s: cmp VIC_FRAME
        beq !mwf_s-
        dex
        bne !mwf_l-
!mwf_r: rts

// BBC OSWORD A=7: SOUND ch, amp, pitch, dur (parameter block at MOS_P1_L/H)
// ch: 0=Noise(V3), 1=V1 Pulse, 2=V2 Saw, 3=V3 Tri
// amp: -15..-1 (direct volume) OR +1..+4 (BBC ENVELOPE 1..4 with ADSR + 3-phase pitch sweep!)
MOS_OSWORD_SOUND:
        ldy #$00
        lda (MOS_P1_L),y
        and #$03
        sta MOS_T0              // Channel 0..3
        ldy #$02
        lda (MOS_P1_L),y
        sta MOS_T3              // Signed amp (-15..-1 or 1..4)
        ldy #$04
        lda (MOS_P1_L),y
        sta G_TMP0              // Pitch (0..255)
        ldy #$06
        lda (MOS_P1_L),y
        sta G_TMP1              // Duration (1/20th sec)

        // Voice register base offset: ch1->0, ch2->7, ch3/ch0->14
        lda MOS_T0
        beq !msw_v0+
        cmp #$01
        beq !msw_v1+
        cmp #$02
        beq !msw_v2+
        ldx #14                 // Voice 3 Triangle
        lda #$11
        jmp !msw_vc+
!msw_v0:
        ldx #14                 // Voice 3 Noise
        lda #$81
        jmp !msw_vc+
!msw_v1:
        ldx #0                  // Voice 1 Pulse
        lda #$41
        jmp !msw_vc+
!msw_v2:
        ldx #7                  // Voice 2 Sawtooth
        lda #$21
!msw_vc:
        sta G_TMP2              // Save waveform + gate byte
        stx G_TMP3              // Save SID voice offset (0, 7, or 14)

        // Load initial pitch into SID voice registers
        lda G_TMP0
        jsr MOS_SID_SET_PITCH
        ldx G_TMP3
        lda #$00
        sta SID_BASE+2,x
        lda #$08
        sta SID_BASE+3,x

        // Check if amp is positive ENVELOPE (1..4) or negative direct volume (-15..-1)
        lda MOS_T3
        bmi !msw_dir+
        beq !msw_donej+
        cmp #$05
        bcs !msw_dir+
        // Look up ENV_TABLE + (amp - 1)*16 in MOS_P1_L/H
        sec
        sbc #$01
        asl
        asl
        asl
        asl
        clc
        adc #<ENV_TABLE
        sta MOS_P1_L
        lda #>ENV_TABLE
        adc #$00
        sta MOS_P1_H
        ldy #13
        lda (MOS_P1_L),y
        bne !msw_env+           // Valid defined envelope!
!msw_dir:
        // Direct volume mode (-15..-1 -> volume 1..15)
        lda MOS_T3
        bpl !msw_dv+
        eor #$ff
        clc
        adc #$01
!msw_dv:
        and #$0f
        sta SID_VOL
        ldx G_TMP3
        lda #$08                // Fast attack, short decay
        sta SID_BASE+5,x
        lda #$b4                // Sustain 11, release 4
        sta SID_BASE+6,x
        lda G_TMP2
        sta SID_BASE+4,x        // Gate ON!

        lda G_TMP1
        beq !msw_donej+
        jsr MOS_WAIT_FRAMES
        lda G_TMP1
        jsr MOS_WAIT_FRAMES
        lda G_TMP1
        jsr MOS_WAIT_FRAMES
        ldx G_TMP3
        lda SID_BASE+4,x
        and #$fe                // Gate OFF!
        sta SID_BASE+4,x
!msw_donej:
        rts

!msw_env:
        // Map BBC ENVELOPE ADSR -> SID Attack/Decay/Sustain/Release registers!
        lda #$0f
        sta SID_VOL
        ldy #$07                // aa (attack rate)
        lda (MOS_P1_L),y
        jsr MOS_ENV_RATE
        asl
        asl
        asl
        asl
        sta MOS_T1              // Attack hi nibble
        ldy #$08                // ad (decay rate)
        lda (MOS_P1_L),y
        jsr MOS_ENV_RATE
        ora MOS_T1
        ldx G_TMP3
        sta SID_BASE+5,x        // SID AD register
        ldy #12                 // ald (sustain level 0..126 -> 0..15)
        lda (MOS_P1_L),y
        lsr
        lsr
        lsr
        and #$0f
        asl
        asl
        asl
        asl
        sta MOS_T1              // Sustain hi nibble
        ldy #10                 // ar (release rate)
        lda (MOS_P1_L),y
        jsr MOS_ENV_RATE
        ora MOS_T1
        ldx G_TMP3
        sta SID_BASE+6,x        // SID SR register
        lda G_TMP2
        sta SID_BASE+4,x        // Gate ON!

        // Total remaining frames = min(255, dur * 3); if dur == 0 return sustaining
        lda G_TMP1
        beq !msw_donej-
        cmp #85
        bcc !me_f3+
        lda #255
        jmp !me_fok+
!me_f3: asl
        clc
        adc G_TMP1
!me_fok:
        sta G_DX_L              // Remaining frames
        ldy #$00                // t = step length (frames, bit 7 = no-repeat flag)
        lda (MOS_P1_L),y
        and #$7f
        bne !me_t1+
        lda #$01
!me_t1: sta G_DX_H              // Step duration in frames
        lda #$00
        sta G_DY                // Current pitch phase (0=pn1, 1=pn2, 2=pn3)
        ldy #$04
        lda (MOS_P1_L),y
        sta G_SY                // Steps remaining in current phase

!me_loop:
        lda G_DX_L
        beq !me_off+
        // Wait min(G_DX_H, G_DX_L) frames
        cmp G_DX_H
        bcs !me_wf+
        sta G_DX_H
!me_wf: lda G_DX_H
        jsr MOS_WAIT_FRAMES
        lda G_DX_L
        sec
        sbc G_DX_H
        sta G_DX_L
        beq !me_off+

        // Advance pitch phase & apply pi1/pi2/pi3 step
!me_chkph:
        lda G_SY
        bne !me_step+
        inc G_DY
        lda G_DY
        cmp #$03
        bcc !me_loadph+
        // Repeat pitch section unless bit 7 of t is set
        ldy #$00
        lda (MOS_P1_L),y
        bmi !me_loop-
        lda #$00
        sta G_DY
!me_loadph:
        lda G_DY
        clc
        adc #$04                // offset 4=pn1, 5=pn2, 6=pn3
        tay
        lda (MOS_P1_L),y
        sta G_SY
        beq !me_loop-
!me_step:
        dec G_SY
        lda G_DY
        clc
        adc #$01                // offset 1=pi1, 2=pi2, 3=pi3
        tay
        lda (MOS_P1_L),y        // Signed pitch increment
        clc
        adc G_TMP0
        sta G_TMP0
        jsr MOS_SID_SET_PITCH
        jmp !me_loop-

!me_off:
        ldx G_TMP3
        lda SID_BASE+4,x
        and #$fe                // Gate OFF!
        sta SID_BASE+4,x
        rts

// Convert BBC pitch byte A (0..255) -> SID_BASE+0/1,x (voice offset in G_TMP3)
MOS_SID_SET_PITCH:
        lsr
        lsr
        and #$3f
        tay
        ldx G_TMP3
        lda SID_PITCH_LO,y
        sta SID_BASE+0,x
        lda SID_PITCH_HI,y
        sta SID_BASE+1,x
        rts

// Convert signed BBC ENVELOPE rate A (-127..+127) -> SID 4-bit rate nibble (0=fast..15=slow)
MOS_ENV_RATE:
        bpl !mer_p+
        eor #$ff
        clc
        adc #$01
!mer_p: lsr
        lsr
        cmp #15
        bcc !mer_inv+
        lda #15
!mer_inv:
        eor #$0f                // Invert: high BBC rate -> low (fast) SID nibble
        and #$0f
        rts

// ----------------------------------------------------------------------------
// MOS OSBYTE ($FFF4) & OSWORD ($FFF1) & PRNG
// ----------------------------------------------------------------------------
MOS_OSBYTE:
        cmp #19                 // *FX 19: Wait for VSYNC
        beq !ob_19+
        cmp #124                // Clear Escape condition
        beq !ob_124+
        cmp #126                // Acknowledge Escape condition
        beq !ob_124+
        cmp #129                // INKEY non-blocking read
        beq !ob_129+
        cmp #134                // Read text cursor (X, Y)
        beq !ob_134+
        cmp #4                  // Extension: set VIC border color = X
        beq !ob_4+
        rts
!ob_19: lda #$01
        jmp MOS_WAIT_FRAMES
!ob_124:
        lda #$00
        sta MOS_ESC
        rts
!ob_129:
        lda MOS_UNGET
        beq !ob_poll+
        tax
        lda #$00
        sta MOS_UNGET
        clc
        rts
!ob_poll:
        lda ACIA_STAT
        and #$08
        beq !ob_none+
        lda ACIA_DATA
        tax
        clc
        rts
!ob_none:
        sec
        rts
!ob_134:
        ldx VIC_CUR_X
        ldy VIC_CUR_Y
        rts
!ob_4:  txa
        and #$0f
        sta VIC_BORDER
        rts

MOS_OSWORD:
        stx MOS_P1_L
        sty MOS_P1_H
        cmp #$01                // Read TIME -> 4 bytes at (MOS_P1)
        beq !ow_1+
        cmp #$02                // Write TIME <- 4 bytes at (MOS_P1)
        beq !ow_2+
        cmp #$07                // BBC SOUND block
        bne !ow_r+
        jmp MOS_OSWORD_SOUND
!ow_r:  rts
!ow_1:  ldy #$03
!ow1l:  lda OS_TIME,y
        sta (MOS_P1_L),y
        dey
        bpl !ow1l-
        rts
!ow_2:  sei
        ldy #$03
!ow2l:  lda (MOS_P1_L),y
        sta OS_TIME,y
        dey
        bpl !ow2l-
        cli
        rts

// 16-bit Galois LFSR PRNG -> 15-bit positive random in A_L/A_H
MOS_RAND16:
        ldx #$08
!mr_l:  lsr OS_RNG_H
        ror OS_RNG_L
        bcc !mr_nc+
        lda OS_RNG_H
        eor #$b4
        sta OS_RNG_H
!mr_nc: dex
        bne !mr_l-
        lda OS_RNG_L
        sta A_L
        lda OS_RNG_H
        and #$7f
        sta A_H
        lda #$00
        sta EXPR_IS_S
        rts

// ----------------------------------------------------------------------------
// HD44780 LCD DRIVER (Preserves VIA PA0-PA4 for Virtual Datasette!)
// ----------------------------------------------------------------------------
MOS_LCD_INIT:
        lda #$ff
        sta VIA_DDRB
        lda VIA_DDRA
        ora #$e0
        sta VIA_DDRA
        lda #$38
        jsr MOS_LCD_CMD
        lda #$0c
        jsr MOS_LCD_CMD
        lda #$06
        jsr MOS_LCD_CMD
        lda #$01
        // fall through
MOS_LCD_CMD:
        pha
        sta VIA_ORB
        lda VIA_ORA_NH
        and #$1f
        sta VIA_ORA_NH
        ora #LCD_E
        sta VIA_ORA_NH
        and #$1f
        sta VIA_ORA_NH
        pla
        rts

MOS_LCD_PUTCH:
        pha
        sta VIA_ORB
        lda VIA_ORA_NH
        and #$1f
        ora #LCD_RS
        sta VIA_ORA_NH
        ora #LCD_E
        sta VIA_ORA_NH
        and #$3f
        sta VIA_ORA_NH
        pla
        rts

MOS_LCD_PRINT:
        sta MOS_P1_L
        stx MOS_P1_H
        ldy #$00
!mlp_l: lda (MOS_P1_L),y
        beq !mlp_r+
        jsr MOS_LCD_PUTCH
        iny
        bne !mlp_l-
!mlp_r: rts

// ----------------------------------------------------------------------------
// MOS OSCLI ($FFF7): STAR (*) OPERATING SYSTEM COMMANDS
// *HELP, *TAPE, *CAT, *SAVE, *LOAD, *VERIFY, *FX, *MEMORY, *DEMO, *RESET
// ----------------------------------------------------------------------------
MOS_OSCLI:
        stx IP_L
        sty IP_H
        jsr READ_WORD
        lda TOK_LEN
        bne !cli_go+
        rts
!cli_go:
        // *HELP
        lda #<KW_STAR_HELP
        sta PTR_L
        lda #>KW_STAR_HELP
        sta PTR_H
        jsr CMP_TOK
        bne !c_tape+
        lda #<STR_MOS_HELP
        ldx #>STR_MOS_HELP
        jmp PRINT_STR

!c_tape:
        lda #<KW_STAR_TAPE
        sta PTR_L
        lda #>KW_STAR_TAPE
        sta PTR_H
        jsr CMP_TOK
        bne !c_cat+
        lda #<STR_TAPE_SEL
        ldx #>STR_TAPE_SEL
        jmp PRINT_STR

!c_cat:
        lda #<KW_STAR_CAT
        sta PTR_L
        lda #>KW_STAR_CAT
        sta PTR_H
        jsr CMP_TOK
        bne !c_save+
        // Peek tape header only (K_FLAGS bit 2 = 1)
        lda #$04
        sta K_FLAGS
        jsr MOS_TAPE_LOAD
        bcc !cat_ok+
        jmp PRINT_TAPE_ERR
!cat_ok:
        lda #<STR_CAT_HDR
        ldx #>STR_CAT_HDR
        jsr PRINT_STR
        lda #<K_HDR_NAME
        ldx #>K_HDR_NAME
        jsr PRINT_STR
        lda #<STR_CAT_ST
        ldx #>STR_CAT_ST
        jsr PRINT_STR
        lda K_HDR_ST_L
        sta A_L
        lda K_HDR_ST_H
        sta A_H
        jsr PRINT_HEX16
        lda #<STR_CAT_LN
        ldx #>STR_CAT_LN
        jsr PRINT_STR
        lda K_HDR_LN_L
        sta A_L
        lda K_HDR_LN_H
        sta A_H
        jsr PRINT_HEX16
        jmp OSNEWL

!c_save:
        // *SAVE name start end  (hex addresses)
        lda #<KW_SAVE
        sta PTR_L
        lda #>KW_SAVE
        sta PTR_H
        jsr CMP_TOK
        bne !c_load+
        jsr CLI_READ_NAME
        jsr CLI_PARSE_HEX
        lda A_L
        sta K_START_L
        lda A_H
        sta K_START_H
        jsr CLI_PARSE_HEX
        lda A_L
        sta K_END_L
        lda A_H
        sta K_END_H
        lda #$01                // FTYPE = $01 (BIN)
        sta K_FTYPE
        jsr MOS_TAPE_SAVE
        lda #<STR_SAVED_OK
        ldx #>STR_SAVED_OK
        jsr PRINT_STR
        lda K_LEN_L
        sta A_L
        lda K_LEN_H
        sta A_H
        jsr PRINT_DEC16
        lda #<STR_BYTES
        ldx #>STR_BYTES
        jmp PRINT_STR

!c_load:
        // *LOAD [name [hex_addr]]
        lda #<KW_LOAD
        sta PTR_L
        lda #>KW_LOAD
        sta PTR_H
        jsr CMP_TOK
        bne !c_ver+
        jsr CLI_READ_NAME
        lda #$00
        sta K_FLAGS
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        beq !cl_go+
        jsr CLI_PARSE_HEX
        lda A_L
        sta K_START_L
        lda A_H
        sta K_START_H
        lda #$01                // Override load address
        sta K_FLAGS
!cl_go: jsr MOS_TAPE_LOAD
        bcc !cl_ok+
        jmp PRINT_TAPE_ERR
!cl_ok: lda #<STR_LOADED_OK
        ldx #>STR_LOADED_OK
        jsr PRINT_STR
        lda #<K_HDR_NAME
        ldx #>K_HDR_NAME
        jsr PRINT_STR
        jmp OSNEWL

!c_ver:
        lda #<KW_STAR_VER
        sta PTR_L
        lda #>KW_STAR_VER
        sta PTR_H
        jsr CMP_TOK
        bne !c_fx+
        lda #$00
        sta K_FLAGS
        jsr MOS_TAPE_VERIFY
        bcc !cv_ok+
        jmp PRINT_TAPE_ERR
!cv_ok: lda #<STR_VER_OK
        ldx #>STR_VER_OK
        jmp PRINT_STR

!c_fx:
        lda #<KW_STAR_FX
        sta PTR_L
        lda #>KW_STAR_FX
        sta PTR_H
        jsr CMP_TOK
        bne !c_mem+
        jsr EVAL_INT
        lda A_L
        pha
        lda #$00
        sta A_L
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #','
        bne !cfx_go+
        jsr INC_IP
        jsr EVAL_INT
!cfx_go:
        ldx A_L
        pla
        ldy #$00
        jmp OSBYTE

!c_mem:
        lda #<KW_STAR_MEM
        sta PTR_L
        lda #>KW_STAR_MEM
        sta PTR_H
        jsr CMP_TOK
        bne !c_demo+
        lda #<STR_MEM_P
        ldx #>STR_MEM_P
        jsr PRINT_STR
        lda PAGE_L
        sta A_L
        lda PAGE_H
        sta A_H
        jsr PRINT_HEX16
        lda #<STR_MEM_T
        ldx #>STR_MEM_T
        jsr PRINT_STR
        lda TOP_L
        clc
        adc #$02
        sta A_L
        lda TOP_H
        adc #$00
        sta A_H
        jsr PRINT_HEX16
        lda #<STR_MEM_F
        ldx #>STR_MEM_F
        jsr PRINT_STR
        lda HIMEM_L
        sec
        sbc TOP_L
        sta A_L
        lda HIMEM_H
        sbc TOP_H
        sta A_H
        jsr PRINT_DEC16
        lda #<STR_BYTES
        ldx #>STR_BYTES
        jmp PRINT_STR

!c_demo:
        lda #<KW_STAR_DEMO
        sta PTR_L
        lda #>KW_STAR_DEMO
        sta PTR_H
        jsr CMP_TOK
        bne !c_rst+
        // Tokenize & install built-in DEMO_PROGRAM lines into PAGE ($0800)!
        jsr DO_NEW_INTERNAL
        jsr CLEAR_VARS
        lda #<DEMO_PROGRAM
        sta CURLIN_L
        lda #>DEMO_PROGRAM
        sta CURLIN_H
!cd_lp:
        ldy #$01
        lda (CURLIN_L),y
        cmp #$ff
        beq !cd_done+
        // Point IP at ASCII line text (CURLIN + 4) and tokenize into LINEBUF
        lda CURLIN_L
        clc
        adc #$04
        sta IP_L
        lda CURLIN_H
        adc #$00
        sta IP_H
        jsr TOKENIZE_LINE
        // Load line number into A_L/A_H and insert tokenized line into PAGE
        ldy #$01
        lda (CURLIN_L),y
        sta A_H
        iny
        lda (CURLIN_L),y
        sta A_L
        jsr EDIT_LINE_A
        // Advance CURLIN to next ROM demo line record
        ldy #$03
        lda (CURLIN_L),y
        clc
        adc CURLIN_L
        sta CURLIN_L
        bcc !cd_lp-
        inc CURLIN_H
        jmp !cd_lp-
!cd_done:
        jsr CLEAR_VARS
        lda #<STR_DEMO_RDY
        ldx #>STR_DEMO_RDY
        jmp PRINT_STR

!c_rst:
        lda #<KW_STAR_RST
        sta PTR_L
        lda #>KW_STAR_RST
        sta PTR_H
        jsr CMP_TOK
        bne !c_bad+
        jmp MOS_RESET

!c_bad:
        lda #<STR_BAD_CMD
        ldx #>STR_BAD_CMD
        jmp PRINT_STR

CLI_READ_NAME:
        ldx #$00
        lda #$00
!crn_z: sta K_NAME,x
        inx
        cpx #16
        bne !crn_z-
        jsr READ_WORD
        ldx #$00
!crn_c: lda TOKBUF,x
        beq !crn_r+
        sta K_NAME,x
        inx
        cpx #15
        bcc !crn_c-
!crn_r: rts

CLI_PARSE_HEX:
        jsr SKIP_WS
        ldy #$00
        lda (IP_L),y
        cmp #'&'
        bne !cph_g+
        jsr INC_IP
!cph_g: jmp PARSE_HEX

PRINT_TAPE_ERR:
        lda K_ERR
        cmp #$01
        beq !pte_1+
        cmp #$03
        beq !pte_3+
        cmp #$04
        beq !pte_4+
        lda #<STR_TERR_SYNC
        ldx #>STR_TERR_SYNC
        jmp PRINT_STR
!pte_1: lda #<STR_TERR_NO
        ldx #>STR_TERR_NO
        jmp PRINT_STR
!pte_3: lda #<STR_TERR_CRC
        ldx #>STR_TERR_CRC
        jmp PRINT_STR
!pte_4: lda #<STR_TERR_VER
        ldx #>STR_TERR_VER
        jmp PRINT_STR

// ============================================================================
// MOS CASSETTE FILING SYSTEM (CFS) — VIA PA0-PA3 + CA1 + Timer 1 -> tape.py
// Pure 6502 implementation matching VirtualTapeDrive (.tap v1) cycle-for-cycle!
// ============================================================================
MOS_SAVE_KZP:
        ldx #$07
!skz:   lda K_PTR_L,x
        sta K_ZP_SAVE,x
        dex
        bpl !skz-
        rts

MOS_REST_KZP:
        php
        ldx #$07
!rkz:   lda K_ZP_SAVE,x
        sta K_PTR_L,x
        dex
        bpl !rkz-
        plp
        rts

TAPE_CRC_INIT:
        lda #$00
        sta K_CRC_L
        sta K_CRC_H
        rts

TAPE_CRC_ADD:
        sta K_T1
        clc
        adc K_CRC_L
        sta K_CRC_L
        adc K_CRC_H
        eor K_T1
        sta K_CRC_H
        lda K_T1
        rts

TAPE_INIT_PINS:
        lda VIA_DDRA
        and #$f0
        ora #$07                // PA0-PA2 output, PA3 input (preserve PA4-PA7 LCD!)
        sta VIA_DDRA
        rts

TAPE_STOP:
        lda VIA_ORA_NH
        and #$f0
        sta VIA_ORA_NH
        rts

TAPE_EMIT_EDGE:
        lda VIA_ORA_NH
        and #$f0
        ora #(TAPE_MOTOR | TAPE_REC | TAPE_WRITE)
        sta VIA_ORA_NH
        and #($ff - TAPE_WRITE)
        sta VIA_ORA_NH
        rts

TAPE_WR_WAIT_ARM:
        lda VIA_IFR
        and #$40
        beq TAPE_WR_WAIT_ARM
        jsr TAPE_EMIT_EDGE
        stx VIA_T1CL
        sty VIA_T1CH
        rts

TAPE_WR_SHORT:
        ldx #TAPE_T_S_LO
        ldy #TAPE_T_S_HI
        jmp TAPE_WR_WAIT_ARM

TAPE_WR_MED:
        ldx #TAPE_T_M_LO
        ldy #TAPE_T_M_HI
        jmp TAPE_WR_WAIT_ARM

TAPE_WR_LONG:
        ldx #TAPE_T_L_LO
        ldy #TAPE_T_L_HI
        jmp TAPE_WR_WAIT_ARM

TAPE_WR_BYTE:
        jsr TAPE_CRC_ADD
        sta K_T0
        lda #$08
        sta K_T1
!twb_l: asl K_T0
        bcs !twb_1+
        jsr TAPE_WR_SHORT
        jmp !twb_n+
!twb_1: jsr TAPE_WR_MED
!twb_n: dec K_T1
        bne !twb_l-
        rts

// MOS_TAPE_SAVE ($FFD8): Save [K_START..K_END] + K_FTYPE + K_NAME to tape.py
MOS_TAPE_SAVE:
        sei                     // Keep pulse widths cycle-exact
        jsr MOS_SAVE_KZP
        lda #$00
        sta K_ERR

        // Compute length = (K_END - K_START) + 1
        sec
        lda K_END_L
        sbc K_START_L
        sta K_LEN_L
        lda K_END_H
        sbc K_START_H
        sta K_LEN_H
        inc K_LEN_L
        bne !ts_l1+
        inc K_LEN_H
!ts_l1:
        jsr TAPE_INIT_PINS
        lda VIA_ACR
        and #$3f                // Timer 1 one-shot mode
        sta VIA_ACR
        lda VIA_ORA_NH
        and #$f0
        ora #(TAPE_MOTOR | TAPE_REC)
        sta VIA_ORA_NH

        // Anchor edge + 32 SHORT leader pulses
        jsr TAPE_EMIT_EDGE
        lda #TAPE_T_S_LO
        sta VIA_T1CL
        lda #TAPE_T_S_HI
        sta VIA_T1CH

        lda #31
        sta K_CNT_L
!ts_ld: jsr TAPE_WR_SHORT
        dec K_CNT_L
        bne !ts_ld-

        // 4 LONG sync pulses + $A5 $5A magic
        lda #$04
        sta K_CNT_L
!ts_sy: jsr TAPE_WR_LONG
        dec K_CNT_L
        bne !ts_sy-

        lda #$a5
        jsr TAPE_WR_BYTE
        lda #$5a
        jsr TAPE_WR_BYTE

        // 21-byte Header + 2-byte Header CRC
        jsr TAPE_CRC_INIT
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

        lda #$00
        sta K_CNT_L
!ts_nm: ldx K_CNT_L
        lda K_NAME,x
        jsr TAPE_WR_BYTE
        inc K_CNT_L
        lda K_CNT_L
        cmp #$10
        bne !ts_nm-

        lda K_CRC_H
        pha
        lda K_CRC_L
        jsr TAPE_WR_BYTE
        pla
        jsr TAPE_WR_BYTE

        // Mid-sync: 2 LONG pulses
        jsr TAPE_WR_LONG
        jsr TAPE_WR_LONG

        // Data stream [K_START .. K_START + K_LEN - 1]
        jsr TAPE_CRC_INIT
        jsr TAPE_BLK_INIT
        lda K_START_L
        sta K_PTR_L
        lda K_START_H
        sta K_PTR_H
        lda K_LEN_L
        sta K_CNT_L
        lda K_LEN_H
        sta K_CNT_H
!ts_dt: lda K_CNT_L
        ora K_CNT_H
        beq !ts_dd+
        ldy #$00
        lda (K_PTR_L),y
        jsr TAPE_WR_BYTE
        jsr TAPE_BLK_STEP
        inc K_PTR_L
        bne !ts_d1+
        inc K_PTR_H
!ts_d1: lda K_CNT_L
        bne !ts_d2+
        dec K_CNT_H
!ts_d2: dec K_CNT_L
        jmp !ts_dt-

!ts_dd: // 2-byte Data CRC + 4 SHORT trailer pulses
        lda K_CRC_H
        pha
        lda K_CRC_L
        jsr TAPE_WR_BYTE
        pla
        jsr TAPE_WR_BYTE

        lda #$04
        sta K_CNT_L
!ts_tr: jsr TAPE_WR_SHORT
        dec K_CNT_L
        bne !ts_tr-

!ts_fn: lda VIA_IFR
        and #$40
        beq !ts_fn-
        jsr TAPE_EMIT_EDGE
        jsr TAPE_STOP           // Commits .tap to disk & rewinds!
        jsr TAPE_BLK_FINISH
        clc
        jsr MOS_REST_KZP
        cli
        rts

// Tape Page Block Counter ("BLOCK :- $xx\r", 1 block = 1 page = 256 bytes)
TAPE_BLK_INIT:
        lda #$00
        sta K_BLK_NUM
        sta K_BLK_OFF
        rts

TAPE_BLK_STEP:
        ldx K_BLK_OFF
        cpx #13
        bcs !tbs_a+
        cpx #10
        bcc !tbs_p+
        beq !tbs_h+
        cpx #11
        beq !tbs_l+
        lda #$0d                // Index 12: CR only while transferring
        jmp !tbs_o+
!tbs_p: lda STR_TAPE_BLK,x
        jmp !tbs_o+
!tbs_h: lda K_BLK_NUM
        lsr
        lsr
        lsr
        lsr
        tax
        lda STR_TAPE_HEX,x
        jmp !tbs_o+
!tbs_l: lda K_BLK_NUM
        and #$0f
        tax
        lda STR_TAPE_HEX,x
!tbs_o: sta ACIA_DATA
!tbs_a: inc K_BLK_OFF
        bne !tbs_d+
        inc K_BLK_NUM
!tbs_d: rts

TAPE_BLK_FINISH:
        lda K_BLK_OFF
        beq !tbf_c+
        cmp #13
        bcs !tbf_l+
!tbf_f: jsr TAPE_BLK_STEP
        lda K_BLK_OFF
        cmp #13
        bcc !tbf_f-
!tbf_l: lda #$0a                // LF only when finished loading/saving
        jmp MOS_SER_OUT
!tbf_c: lda K_BLK_NUM
        bne !tbf_l-
        rts

STR_TAPE_BLK:
        .text "BLOCK :- $"
STR_TAPE_HEX:
        .text "0123456789ABCDEF"
<<<<<<< HEAD
=======
STR_TAPE_FND:
        .text "Found: "
        .byte 0
STR_TAPE_LDG:
        .text "Loading..."
        .byte $0d, $0a, 0
>>>>>>> UpdateBasic

// Pulse Reader helpers
TAPE_RD_PULSE:
!trp_w: lda VIA_IFR
        and #$02                // IFR_CA1
        bne !trp_g+
        lda VIA_ORA_NH
        and #TAPE_SENSE         // PA3=1 -> EOT/no tape
        beq !trp_w-
        sec
        rts
!trp_g: lda VIA_T1CL
        lda VIA_T1CH
        eor #$ff                // elapsed_hi: 0=SHORT, 1=MED, >=2=LONG
        ldy #$ff
        sty VIA_T1CL
        sty VIA_T1CH
        ldy VIA_ORA             // Clear IFR_CA1
        clc
        rts

TAPE_WAIT_SYNC:
        lda #$02
        jmp !tws_s+
TAPE_WAIT_SYNC1:
        lda #$01
!tws_s: sta K_T1
        lda #$00
        sta K_T0
!tws_l: jsr TAPE_RD_PULSE
        bcs !tws_e+
        cmp #$02
        bcc !tws_nl+
        inc K_T0
        jmp !tws_l-
!tws_nl:
        ldy K_T0
        cpy K_T1
        bcs !tws_ok+
        lda #$00
        sta K_T0
        jmp !tws_l-
!tws_ok:
        sta K_BITBUF
        lda #$01
        sta K_HAS_BIT
        clc
        rts
!tws_e: sec
        rts

TAPE_RD_BYTE:
        lda #$00
        sta K_T0
        lda #$08
        sta K_T1
!trb_l: lda K_HAS_BIT
        beq !trb_f+
        lda #$00
        sta K_HAS_BIT
        lda K_BITBUF
        jmp !trb_g+
!trb_f: jsr TAPE_RD_PULSE
        bcs !trb_e+
!trb_g: cmp #$02
        bcs !trb_e+
        lsr
        rol K_T0
        dec K_T1
        bne !trb_l-
        lda K_T0
        clc
        rts
!trb_e: sec
        rts

// MOS_TAPE_VERIFY ($FFDB) & MOS_TAPE_LOAD ($FFD5)
MOS_TAPE_VERIFY:
        lda K_FLAGS
        ora #$02
        sta K_FLAGS
        jmp TAPE_READ_CORE

MOS_TAPE_LOAD:
        lda K_FLAGS
        and #$fd
        sta K_FLAGS

TAPE_READ_CORE:
        sei
        jsr MOS_SAVE_KZP
        lda #$00
        sta K_ERR
        sta K_HAS_BIT
        jsr TAPE_BLK_INIT

        jsr TAPE_INIT_PINS
        lda VIA_ORA_NH
        and #TAPE_SENSE
        beq !tl_has+
        lda #$01                // ERR 1: NO TAPE
        sta K_ERR
        sec
        jsr MOS_REST_KZP
        cli
        rts

!tl_has:
        lda VIA_PCR
        and #$fe                // CA1 falling edge
        sta VIA_PCR
        lda VIA_ACR
        and #$3f
        ora #$40                // T1 free-running
        sta VIA_ACR
        lda VIA_ORA             // Clear stale CA1 flag

        // Start playback motor (PA0=1, PA2=0)
        lda VIA_ORA_NH
        and #$f0
        ora #TAPE_MOTOR
        sta VIA_ORA_NH
        lda #$ff
        sta VIA_T1CL
        sta VIA_T1CH

        // Discard anchor pulse + wait sync + verify $A5 $5A
        jsr TAPE_RD_PULSE
        bcs !tl_es+
        jsr TAPE_WAIT_SYNC
        bcs !tl_es+
        jsr TAPE_RD_BYTE
        bcs !tl_es+
        cmp #$a5
        bne !tl_es+
        jsr TAPE_RD_BYTE
        bcs !tl_es+
        cmp #$5a
        beq !tl_hdr+
!tl_es: jmp !tl_err_sync+

!tl_hdr:
        jsr TAPE_CRC_INIT
        jsr TAPE_RD_BYTE
        bcs !tl_es-
        jsr TAPE_CRC_ADD
        sta K_HDR_TYPE
        jsr TAPE_RD_BYTE
        bcs !tl_es-
        jsr TAPE_CRC_ADD
        sta K_HDR_ST_L
        jsr TAPE_RD_BYTE
        bcs !tl_es-
        jsr TAPE_CRC_ADD
        sta K_HDR_ST_H
        jsr TAPE_RD_BYTE
        bcs !tl_es-
        jsr TAPE_CRC_ADD
        sta K_HDR_LN_L
        jsr TAPE_RD_BYTE
        bcs !tl_es-
        jsr TAPE_CRC_ADD
        sta K_HDR_LN_H

        lda #$00
        sta K_CNT_L
!tl_nm: jsr TAPE_RD_BYTE
        bcs !tl_es-
        jsr TAPE_CRC_ADD
        ldx K_CNT_L
        sta K_HDR_NAME,x
        inc K_CNT_L
        lda K_CNT_L
        cmp #$10
        bne !tl_nm-
        lda #$00
        sta K_HDR_NAME+15

        // Verify 2-byte header CRC
        lda K_CRC_L
        sta K_CNT_L
        lda K_CRC_H
        sta K_CNT_H
        jsr TAPE_RD_BYTE
        bcs !tl_es-
        cmp K_CNT_L
        bne !tl_ec+
        jsr TAPE_RD_BYTE
        bcs !tl_es-
        cmp K_CNT_H
        beq !tl_cat_chk+
!tl_ec: jmp !tl_err_crc+

!tl_cat_chk:
        // If K_FLAGS bit 2 is set (*CAT header-only peek), stop motor & succeed!
        lda K_FLAGS
        and #$04
        beq !tl_mid+
        jsr TAPE_STOP
        clc
        jsr MOS_REST_KZP
        cli
        rts

!tl_mid:
        // Print "Found: <name>\r\n" quickly (< 400 cyc, before Mid-Sync LONG #1 @ 640!)
        ldx #$00
!tl_pf: lda STR_TAPE_FND,x
        beq !tl_pn0+
        sta ACIA_DATA
        inx
        jmp !tl_pf-
!tl_pn0:
        ldx #$00
!tl_pn: lda K_HDR_NAME,x
        beq !tl_pcr+
        sta ACIA_DATA
        inx
        jmp !tl_pn-
!tl_pcr:
        lda #$0d
        sta ACIA_DATA
        lda #$0a
        sta ACIA_DATA

        // Catch Mid-Sync LONG #1 pulse
        jsr TAPE_RD_PULSE
        bcs !tl_ms_err+
        cmp #$02
        bcc !tl_ms_err+

        // Print "Loading...\r\n" (< 180 cyc, before Mid-Sync LONG #2 @ 640!)
        ldx #$00
!tl_pl: lda STR_TAPE_LDG,x
        beq !tl_pld+
        sta ACIA_DATA
        inx
        jmp !tl_pl-
!tl_pld:
        jsr TAPE_WAIT_SYNC1
        bcc !tl_m1+
!tl_ms_err:
        jmp !tl_err_sync+
!tl_m1:

        // Destination pointer: override (K_FLAGS bit 0) or header start
        lda K_FLAGS
        and #$01
        bne !tl_ov+
        lda K_HDR_ST_L
        sta K_START_L
        lda K_HDR_ST_H
        sta K_START_H
!tl_ov: lda K_START_L
        sta K_PTR_L
        lda K_START_H
        sta K_PTR_H
        lda K_HDR_LN_L
        sta K_CNT_L
        sta K_LEN_L
        lda K_HDR_LN_H
        sta K_CNT_H
        sta K_LEN_H

        jsr TAPE_CRC_INIT
!tl_dl: lda K_CNT_L
        ora K_CNT_H
        beq !tl_dc+
        jsr TAPE_RD_BYTE
        bcs !tl_err_sync+
        jsr TAPE_CRC_ADD
        ldy #$00
        tax
        lda K_FLAGS
        and #$02                // Verify mode?
        bne !tl_ver+
        txa
        sta (K_PTR_L),y
        jmp !tl_dn+
!tl_ver:
        txa
        cmp (K_PTR_L),y
        bne !tl_err_ver+
!tl_dn: jsr TAPE_BLK_STEP
        inc K_PTR_L
        bne !tl_d1+
        inc K_PTR_H
!tl_d1: lda K_CNT_L
        bne !tl_d2+
        dec K_CNT_H
!tl_d2: dec K_CNT_L
        jmp !tl_dl-

!tl_dc: lda K_CRC_L
        sta K_CNT_L
        lda K_CRC_H
        sta K_CNT_H
        jsr TAPE_RD_BYTE
        bcs !tl_err_sync+
        cmp K_CNT_L
        bne !tl_err_crc+
        jsr TAPE_RD_BYTE
        bcs !tl_err_sync+
        cmp K_CNT_H
        bne !tl_err_crc+

        jsr TAPE_STOP
        jsr TAPE_BLK_FINISH
        clc
        jsr MOS_REST_KZP
        cli
        rts

!tl_err_sync:
        lda #$02
        jmp !tl_fail+
!tl_err_crc:
        lda #$03
        jmp !tl_fail+
!tl_err_ver:
        lda #$04
!tl_fail:
        sta K_ERR
        jsr TAPE_STOP
        jsr TAPE_BLK_FINISH
        sec
        jsr MOS_REST_KZP
        cli
        rts

// ============================================================================
// MOS DATA & TABLES
// ============================================================================
// 64-entry musical SID pitch table: pitch/4 -> 16-bit SID frequency (C2..D#7)
// Formula: freq_hz = 65.4064 * 2^(i/12), sid_reg = round(freq_hz * 16.777216)
SID_PITCH_LO: .fill 64, <round(65.4064 * pow(2.0, i / 12.0) * 16.777216)
SID_PITCH_HI: .fill 64, >round(65.4064 * pow(2.0, i / 12.0) * 16.777216)

KW_STAR_HELP:   .text "HELP"    ; .byte 0
KW_STAR_TAPE:   .text "TAPE"    ; .byte 0
KW_STAR_CAT:    .text "CAT"     ; .byte 0
KW_STAR_VER:    .text "VERIFY"  ; .byte 0
KW_STAR_FX:     .text "FX"      ; .byte 0
KW_STAR_MEM:    .text "MEMORY"  ; .byte 0
KW_STAR_DEMO:   .text "DEMO"    ; .byte 0
KW_STAR_RST:    .text "RESET"   ; .byte 0

STR_VT_CLS:     .byte $1b ; .text "[2J" ; .byte $1b ; .text "[H" ; .byte 0
STR_VT_HOME:    .byte $1b ; .text "[H" ; .byte 0
STR_LCD_L1:     .text "BE6502 BBC MOS  " ; .byte 0
STR_LCD_L2:     .text "BBC BASIC II 12K" ; .byte 0

STR_MOS_BANNER:
        .text "BE6502 Computer 16K"
        .byte $0d
        .text "Acorn-Compatible MOS 1.20 (VIC Hi-Res + 6581 SID + CFS Tape)"
        .byte $0d, $0d, 0

STR_MOS_HELP:
        .text "MOS *COMMANDS: *HELP  *TAPE  *CAT  *VERIFY  *MEMORY  *DEMO  *RESET"
        .byte $0d
        .text "  *SAVE name start end   *LOAD name [addr]   *FX 19 (VSYNC) / *FX 4,c"
        .byte $0d
        .text "BBC BASIC II: FP32 Math (SIN/COS/TAN/ATN/ASN/ACS/SQR/LN/LOG/EXP/PI)"
        .byte $0d
        .text "  DIM  DEF FN/PROC  ON GOTO/ERROR  EVAL  USR  [ 6502 ASM / OPT ]"
        .byte $0d
        .text "  MODE 0..7  ORIGIN  PLOT 0/1/4/5/69/85/97/145  VDU 4/5/19/23/24/26/28/29"
        .byte $0d
        .text "  SOUND & ENVELOPE (6581 SID)  OPENIN/OPENOUT/BGET#/BPUT#/PRINT#/INPUT#"
        .byte $0d, 0

STR_TAPE_SEL:   .text "CFS Virtual Datasette active (tapes/default.tap)" ; .byte $0d, 0
STR_CAT_HDR:    .text "TAPE: "          ; .byte 0
STR_CAT_ST:     .text "  START:&"       ; .byte 0
STR_CAT_LN:     .text "  LEN:&"         ; .byte 0
STR_VER_OK:     .text "Verify OK"       ; .byte $0d, 0
STR_MEM_P:      .text "PAGE=&"          ; .byte 0
STR_MEM_T:      .text "  TOP=&"         ; .byte 0
STR_MEM_F:      .text "  FREE="         ; .byte 0
STR_DEMO_RDY:   .text "Demo loaded! Type RUN or LIST." ; .byte $0d, 0
STR_BAD_CMD:    .text "Bad command"     ; .byte $0d, 0
STR_TERR_NO:    .text "Tape error: No tape / empty" ; .byte $0d, 0
STR_TERR_SYNC:  .text "Tape error: Sync / EOT"      ; .byte $0d, 0
STR_TERR_CRC:   .text "Tape error: Checksum"        ; .byte $0d, 0
STR_TERR_VER:   .text "Tape error: Verify mismatch" ; .byte $0d, 0

// ============================================================================
// AUTHENTIC ACORN BBC MICRO MOS JUMP TABLE ($FFD5 - $FFF9)
// ============================================================================
.pc=$ffd5 "Acorn MOS Jump Table"
OSLOAD:         jmp MOS_TAPE_LOAD       // $FFD5: CFS Tape Load (BE6502 compatible!)
OSSAVE:         jmp MOS_TAPE_SAVE       // $FFD8: CFS Tape Save (BE6502 compatible!)
OSVERIFY:       jmp MOS_TAPE_VERIFY     // $FFDB: CFS Tape Verify
                nop ; nop               // $FFDE-$FFDF padding
OSRDCH:         jmp MOS_OSRDCH          // $FFE0: Read char from keyboard (C=1 on ESC)
OSASCI:         jmp MOS_OSASCI          // $FFE3: Write char (expands CR -> CR+LF)
                nop                     // $FFE6 padding
OSNEWL:         jmp MOS_OSNEWL          // $FFE7: Write CR + LF
                nop ; nop ; nop ; nop   // $FFEA-$FFED (OSWRCR slot)
OSWRCH:         jmp MOS_OSWRCH          // $FFEE: Write char through VDU driver
OSWORD:         jmp MOS_OSWORD          // $FFF1: OSWORD (A=1/2 TIME, A=7 SOUND)
OSBYTE:         jmp MOS_OSBYTE          // $FFF4: OSBYTE (*FX calls, INKEY, VSYNC)
OSCLI:          jmp MOS_OSCLI           // $FFF7: Execute * OS command string

// ============================================================================
// 6502 COLDSTART & INTERRUPT VECTORS ($FFFA - $FFFF)
// ============================================================================
.pc=$fffa "Coldstart Vectors"
.word MOS_NMI           // $FFFA-$FFFB: NMI (F9 -> Escape)
.word MOS_RESET         // $FFFC-$FFFD: RESET (Coldstart Acorn MOS + BBC BASIC)
.word MOS_IRQ           // $FFFE-$FFFF: IRQ (60 Hz VIC VBLANK -> OS_TIME)
