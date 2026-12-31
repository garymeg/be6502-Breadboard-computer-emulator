# Mapping the BE6502 — Complete Memory Map Manual

Complete byte-for-byte memory map of the **BE6502** computer (`$0000–$FFFF`, decimal `0–65535`), covering Zero Page, Stack, Monitor/KERNAL workspace, User RAM, VIC Video Chip, 6551 ACIA, 6522 VIA, Microsoft BASIC, Action Replay Monitor, KERNAL Jump Table, and 6502 Vectors.

> **Tip for BASIC users:** The main address tables give both **Hex (`$xxxx`)** for assembly/monitor and **Decimal** for `PEEK()` / `POKE`.

This map describes the **emulator's** address decoding and peripherals, not necessarily
the wiring of a physical Ben Eater computer. Video, SID, joystick and tape are
emulated additions; check your own address decoder and wiring before using this
map on hardware. If an optional device is absent, its bus reads return `$00`
and writes have no effect. The ROM and software-specific RAM allocations below
describe the default Action Replay/BASIC ROM; other loaded ROMs can differ.

**Start here:** `$4000` is the first **screen character**, not a video register.
The video control registers start at `$4900`; `$490F` selects BBC modes. For
example, write `$80` for BBC mode 0 or `$81` for mode 1. `$00` at `$490F`
returns to standard VIC mode. The normal VIC screen size is selected separately
by bit 1 of `$4900`.

---

## 1. Master 64 KB Overview (`$0000–$FFFF`)

| Hex Range | Decimal Range | Size | Block | Description |
| :--- | :--- | ---: | :--- | :--- |
| **`$0000–$00FF`** | `0–255` | 256 B | **Zero Page** | Fast 8-bit addressed RAM (BASIC vars, input buffer, `CHRGET`, free user ZP, Monitor & KERNAL scratch) |
| **`$0100–$01FF`** | `256–511` | 256 B | **Hardware Stack** | 6502 CPU stack (`SP` grows downward from `$01FF` to `$0100`) |
| **`$0200–$02FF`** | `512–767` | 256 B | **Page 2 Workspace** | Action Replay Monitor input buffer, saved CPU registers, Hunt buffer, KERNAL tape params & ZP backups |
| **`$0300–$3FFF`** | `768–16383` | 15,616 B | **User RAM / BASIC** | Free RAM for machine-code programs and Microsoft BASIC program/variable/string storage |
| **`$4000–$47FF`** | `16384–18431` | 2,048 B | **VIC Screen & Color RAM** | 40×25 Screen RAM (`$4000–$43E7`) & Color RAM (`$4400–$47E7`) |
| **`$4800–$48FF`** | `18432–18687` | 256 B | **MOS 6581/8580 SID** | Replica C64 SID sound chip (`$4800–$481F`, mirrored every 32 B) — **exact Ben Eater SID address** |
| **`$4900–$4984`** | `18688–18820` | 133 B | **VIC Registers / Palette / Sprites** | Control and graphics (`$4900–$490F`), palette (`$4910–$493F`), sprites (`$4940–$497F`), BBC graphics text/window (`$4980–$4984`) |
| **`$4985–$4BFF`** | `18821–19455` | 635 B | *Reserved* | Unmapped expansion space (reads `$00`) |
| **`$4C00–$4FFF`** | `19456–20479` | 1,024 B | **VIC Custom Charset RAM** | 128 editable 8×8 glyphs (`$80–$FF`, 8 B each; preserved across soft reset) |
| **`$5000–$5FFF`** | `20480–24575` | 4,096 B | **6551 ACIA (UART)** | Serial I/O (Pygame keyboard RX + second Pygame Serial Console window TX), 4 registers mirrored every 4 bytes |
| **`$6000–$7FFF`** | `24576–32767` | 8,192 B | **6522 VIA** | Parallel I/O, Timers T1/T2, Shift Register, HD44780 LCD & Virtual Datasette; mirrored every 16 bytes |
| **`$8000–$A005`** | `32768–40965` | 8,198 B | **Microsoft BASIC ROM** | Pure-ASM Microsoft BASIC (`msbasic.asm`: fixed 16 KB boot w/ `MON_CLS`, `LOAD`/`SAVE`, `NEWSTT2`, `FRM_ELEMENT` hooks, `Z14=$EF`) |
| **`$A006–$A0FF`** | `40966–41215` | 250 B | **Free ROM** | Unused space between Microsoft BASIC and BASIC Extensions (`$EA` fill) |
| **`$A100–$B19F`** | `41216–45471` | 4,256 B | **BASIC Extensions ROM** | `$hex`/`%bin`, `>$`/`<$`/`>%`/`<%`, `CALL`, `MON`/`EXIT`, `[asm]`, `CLS`, `COLOR`, `LOCATE`, `PLOT`, `SPRITE`, `MODE`, `VSYNC`, `OLD`, `KEY`, `SOUND`, `MUTE` |
| **`$B1A0–$B834`** | `45472–47156` | 1,685 B | **ROM App Bank 1** | Hidden Easter-Egg utilities (`rom_apps_b1.asm`: `ROM_CHEDIT` `$B23D`, `ROM_DIAG` `$B543`) |
| **`$B835–$BFFF`** | `47157–49151` | 1,995 B | **Free ROM** | Unused ROM space (`$EA` fill) |
| **`$C000–$DBAF`** | `49152–56239` | 7,088 B | **Action Replay Monitor** | Interactive monitor, W65C02S asm/disasm, tape, Single-Step (`Z`), Breakpoint (`P`), Intel HEX (`I`), CRC-16 (`K`) |
| **`$DBB0–$DFFF`** | `56240–57343` | 1,104 B | **Free ROM** | Unused ROM space (`$EA` fill) |
| **`$E000–$E760`** | `57344–59232` | 1,889 B | **be6502 KERNAL ROM** | Serial, HD44780 LCD, Virtual Datasette, BASIC `LOAD`/`SAVE`, plus VIC/PRNG/CRC-16 helpers |
| **`$E761–$F6CC`** | `59233–63180` | 3,948 B | **ROM App Bank 2** | Hidden Easter-Egg games w/ SID SFX (`rom_apps_b2.asm`: `ROM_LIFE` `$E88D`, `ROM_SNAKE` `$EBA4`, `ROM_INVADERS` `$EE3A`, `ROM_TETRIS` `$F226`) |
| **`$F6CD–$FFAD`** | `63181–65453` | 2,273 B | **Free ROM** | Unused ROM space (`$EA` fill) |
| **`$FFAE–$FFBF`** | `65454–65471` | 18 B | **Extended KERNAL Table** | 6 fixed 3-byte `JMP` entries (`KRN_VIC_CLS`, `KRN_VIC_PLOT`, `KRN_VIC_SPRITE`, `KRN_VIC_VSYNC`, `KRN_RAND16`, `KRN_CRC16`) |
| **`$FFC0–$FFF5`** | `65472–65525` | 54 B | **KERNAL Jump Table** | 18 original fixed 3-byte `JMP` entry points (unchanged addresses) |
| **`$FFF6–$FFF9`** | `65526–65529` | 4 B | **Free ROM** | Reserved padding before vectors |
| **`$FFFA–$FFFF`** | `65530–65535` | 6 B | **6502 Vectors** | Hardware `NMI` (`$C065`), `RESET` (`$C000`), and `IRQ/BRK` (`$C0A3`) vectors |

---

## 2. Zero Page (`$0000–$00FF` / `0–255`)

Every single Zero Page byte (`$00–$FF`), grouped by pointers, buffers, and structs. When Microsoft BASIC is not running, `$00–$EF` is completely free for machine-code programs.

### BASIC Vectors & Line Input (`$00–$64`)

| Hex | Dec | Size | Symbol | Description |
| :--- | :--- | ---: | :--- | :--- |
| `$00–$02` | `0–2` | 3 B | `GORESTART` | `JMP $8348` — BASIC warm restart entry |
| `$03–$05` | `3–5` | 3 B | `GOSTROUT` | `JMP $8972` — BASIC null-terminated string print vector |
| `$06–$07` | `6–7` | 2 B | `GOAYINT` | Pointer (`$8F0C`) to BASIC float-to-16-bit-integer routine |
| `$08–$09` | `8–9` | 2 B | `GOGIVEAYF` | Pointer (`$90DF`) to BASIC 16-bit-integer-to-float routine |
| `$0A–$0C` | `10–12` | 3 B | `USR` | `JMP` instruction for BASIC `USR(x)` function (`POKE 11,lo: POKE 12,hi` to hook machine code) |
| `$0D` | `13` | 1 B | `Z15` | BASIC terminal column / print counter |
| `$0E` | `14` | 1 B | `POSX` | Current horizontal cursor column (`POS(0)`) |
| `$0F` | `15` | 1 B | `Z17` | BASIC terminal width limit (default `72` / `$48`) |
| `$10` | `16` | 1 B | `Z18` | BASIC comma-tab right margin (default `56` / `$38`) |
| `$11–$12` | `17–18` | 2 B | `LINNUM` / `TXPSV` | Current parsed 16-bit BASIC line number / saved text pointer |
| `$13–$5A` | `19–90` | 72 B | `INPUTBUFFER` | BASIC keyboard line input & tokenization buffer |
| `$5B` | `91` | 1 B | `CHARAC` | Temporary search character during BASIC parsing |
| `$5C` | `92` | 1 B | `ENDCHR` | String-end delimiter character (typically `"` `$22`) |
| `$5D` | `93` | 1 B | `EOLPNTR` | Index into `INPUTBUFFER` during tokenization |
| `$5E` | `94` | 1 B | `DIMFLG` | Flag distinguishing `DIM` allocation from variable lookup |
| `$5F–$60` | `95–96` | 2 B | `VALTYP` | Data type flag (`$00` = numeric, `$FF` = string) + subtype |
| `$61` | `97` | 1 B | `DATAFLG` | Tokenization flag for `DATA` / quoted text |
| `$62` | `98` | 1 B | `SUBFLG` | Subscript / `FN` evaluation flag |
| `$63` | `99` | 1 B | `INPUTFLG` | Input mode (`$00` = `INPUT`, `$40` = `GET`, `$98` = `READ`) |
| `$64` | `100` | 1 B | `CPRMASK` | Relational operator mask (`<`, `=`, `>`) |

### BASIC Pointers, Variables & Floating-Point Engine (`$65–$DE`)

| Hex | Dec | Size | Symbol | Description |
| :--- | :--- | ---: | :--- | :--- |
| `$65` | `101` | 1 B | `TEMPPT` | Pointer to next free slot in temporary string descriptor stack |
| `$66–$67` | `102–103` | 2 B | `LASTPT` | Address of most recently allocated temporary string descriptor |
| `$68–$70` | `104–112` | 9 B | `TEMPST` | Temporary string descriptor stack (3 × 3-byte descriptors) |
| `$71–$72` | `113–114` | 2 B | `INDEX` | General-purpose 16-bit utility pointer (used by `FIX_LINKS`, etc.) |
| `$73–$74` | `115–116` | 2 B | `DEST` | Secondary 16-bit pointer (string/memory copy destination) |
| `$75–$79` | `117–121` | 5 B | `RESULT` | 5-byte floating-point multiplication/division scratch |
| `$7A–$7B` | `122–123` | 2 B | `TXTTAB` | **Start of BASIC program text** (default `$0301`) |
| `$7C–$7D` | `124–125` | 2 B | `VARTAB` | **Start of BASIC simple variables** (= byte right after program end) |
| `$7E–$7F` | `126–127` | 2 B | `ARYTAB` | **Start of BASIC array storage** |
| `$80–$81` | `128–129` | 2 B | `STREND` | **End of BASIC arrays** (bottom of free BASIC RAM) |
| `$82–$83` | `130–131` | 2 B | `FRETOP` | **Bottom of BASIC string heap** (grows downward from `MEMSIZ`) |
| `$84–$85` | `132–133` | 2 B | `FRESPC` | Temporary pointer for string allocation |
| `$86–$87` | `134–135` | 2 B | `MEMSIZ` | **Top of BASIC RAM** (fixed at `$4000` on boot — 16 KB RAM) |
| `$88–$89` | `136–137` | 2 B | `CURLIN` | Currently executing BASIC line number (`$FFxx` = direct mode) |
| `$8A–$8B` | `138–139` | 2 B | `OLDLIN` | Previous BASIC line number (for `CONT`) |
| `$8C–$8D` | `140–141` | 2 B | `OLDTEXT` | Saved `TXTPTR` for `CONT` |
| `$8E–$8F` | `142–143` | 2 B | `Z8C` | Current `DATA` line number |
| `$90–$91` | `144–145` | 2 B | `DATPTR` | Pointer to next item for `READ` |
| `$92–$93` | `146–147` | 2 B | `INPTR` | Pointer to current `INPUT` / `READ` data buffer |
| `$94–$95` | `148–149` | 2 B | `VARNAM` | Current 2-character BASIC variable name |
| `$96–$97` | `150–151` | 2 B | `VARPNT` | Pointer to current variable's value in RAM |
| `$98–$99` | `152–153` | 2 B | `FORPNT` | Pointer to `FOR` loop variable / `LET` target |
| `$9A–$9B` | `154–155` | 2 B | `LASTOP` | Operator precedence / saved pointer during expression eval |
| `$9C` | `156` | 1 B | `CPRTYP` | Comparison type flag |
| `$9D–$9E` | `157–158` | 2 B | `FNCNAM` / `TEMP3` | `DEF FN` function pointer / temporary pointer |
| `$9F–$A1` | `159–161` | 3 B | `DSCPTR` | String descriptor pointer / scratch |
| `$A2–$A3` | `162–163` | 2 B | `DSCLEN` / `JMPADRS` | String length / indirect `JMP` target (`JMP ($00A3)`) |
| `$A4` | `164` | 1 B | `Z52` | Garbage collection / expression scratch |
| `$A5` | `165` | 1 B | `ARGEXTENSION` | Floating-point `ARG` rounding extension byte |
| `$A6` | `166` | 1 B | `TEMP1` | General 1-byte scratch |
| `$A7–$A8` | `167–168` | 2 B | `HIGHDS` | Block-transfer destination pointer (`BLTU`) |
| `$A9–$AA` | `169–170` | 2 B | `HIGHTR` | Block-transfer source pointer (`BLTU`) |
| `$AB` | `171` | 1 B | `TEMP2` | General 1-byte scratch |
| `$AC` | `172` | 1 B | `INDX` / `TMPEXP` | Array index / temporary exponent |
| `$AD` | `173` | 1 B | `EXPON` | ASCII-to-float decimal exponent |
| `$AE` | `174` | 1 B | `LOWTR` | Pointer/index scratch |
| `$AF` | `175` | 1 B | `EXPSGN` | Exponent sign flag |
| `$B0–$B4` | `176–180` | 5 B | `FAC` | **Floating-Point Accumulator #1** (1-byte exponent + 4-byte mantissa) |
| `$B5` | `181` | 1 B | `FACSIGN` | Sign byte of `FAC` (`$00` = positive, `$FF` = negative) |
| `$B6` | `182` | 1 B | `SERLEN` | Polynomial series term counter (`SIN`/`COS`/`ATN`/`EXP`/`LOG`) |
| `$B7` | `183` | 1 B | `SHIFTSIGNEXT` | Sign-extension / shift-out byte for `FAC` |
| `$B8–$BC` | `184–188` | 5 B | `ARG` | **Floating-Point Accumulator #2** (1-byte exponent + 4-byte mantissa) |
| `$BD` | `189` | 1 B | `ARGSIGN` | Sign byte of `ARG` |
| `$BE–$BF` | `190–191` | 2 B | `STRNG1` / `SGNCPR` | String utility pointer 1 / sign comparison result |
| `$C0–$C1` | `192–193` | 2 B | `STRNG2` | String utility pointer 2 |
| `$C2–$D9` | `194–217` | 24 B | `CHRGET` | Self-modifying BASIC character-fetch routine (`CHRGOT=$C8`, **`TXTPTR=$C9–$CA`**, `CHRGOT2=$CF`) |
| `$DA–$DE` | `218–222` | 5 B | `RNDSEED` | 5-byte floating-point random number seed (`RND`) |

### Free User Zero Page, Monitor & KERNAL Scratch (`$DF–$FF`)

| Hex | Dec | Size | Symbol | Description |
| :--- | :--- | ---: | :--- | :--- |
| **`$DF–$E0`** | `223–224` | 2 B | `BEX_P_L / BEX_P_H` | Inline assembler active 16-bit PC (synced with BASIC variable `P`) |
| **`$E1`** | `225` | 1 B | `BEX_OPT` | Inline assembler `OPT` flags (bit 0 = listing, bit 1 = pass 2 / errors) |
| **`$E2–$EE`** | `226–238` | 13 B | `BEX_*` | BASIC Extensions & inline assembler scratch (`BEX_PTR`, `BEX_VAL`, `BEX_T0..T3`, `BEX_M0..M2`, `BEX_MIDX`, `BEX_MODE`) |
| **`$EF`** | `239` | 1 B | `Z14` | BASIC Ctrl-O output-suppress flag *(relocated from `$65` to fix upstream `w65c816sxb` collision with `TEMPPT`)* |
| `$F0–$F1` | `240–241` | 2 B | `PTR_L / PTR_H` | Monitor primary 16-bit pointer *(saved to `$02F0–$02F1` on freeze, restored on `G`)* |
| `$F2–$F3` | `242–243` | 2 B | `PTR2_L / PTR2_H` | Monitor secondary 16-bit pointer *(saved/restored via `$02F2–$02F3`)* |
| `$F4–$F7` | `244–247` | 4 B | `ZP_T0..ZP_T3` | Monitor disassembler/parser temp bytes *(saved/restored via `$02F4–$02F7`)* |
| `$F8–$F9` | `248–249` | 2 B | `K_PTR_L / K_PTR_H` | KERNAL 16-bit data/string pointer *(auto-saved/restored via `$02F8–$02F9`)* |
| `$FA–$FB` | `250–251` | 2 B | `K_CNT_L / K_CNT_H` | KERNAL 16-bit byte counter *(auto-saved/restored via `$02FA–$02FB`)* |
| `$FC–$FD` | `252–253` | 2 B | `K_CRC_L / K_CRC_H` | KERNAL 16-bit tape checksum *(auto-saved/restored via `$02FC–$02FD`)* |
| `$FE–$FF` | `254–255` | 2 B | `K_T0 / K_T1` | KERNAL bit-shift & pulse temp bytes *(auto-saved/restored via `$02FE–$02FF`)* |

---

## 3. Hardware Stack (`$0100–$01FF` / `256–511`)

| Hex | Dec | Size | Description |
| :--- | :--- | ---: | :--- |
| `$0100–$01FF` | `256–511` | 256 B | 6502 hardware stack (`PHA`/`PLA`, `JSR`/`RTS`, `BRK`/`IRQ`/`NMI`/`RTI`). Monitor resets `SP = $FF`; BASIC initializes `SP = $FC` and stores `FOR`/`GOSUB` frames here. |

---

## 4. Page 2: Monitor & KERNAL Workspace (`$0200–$02FF` / `512–767`)

| Hex | Dec | Size | Symbol | Description |
| :--- | :--- | ---: | :--- | :--- |
| `$0200–$027F` | `512–639` | 128 B | `INBUF` | Monitor command-line input buffer (null-terminated) |
| `$0280–$0281` | `640–641` | 2 B | `SAV_PC_L / H` | Saved Program Counter (captured on `BRK`/`NMI`, edited by `R PC`) |
| `$0282` | `642` | 1 B | `SAV_A` | Saved Accumulator (`A`) |
| `$0283` | `643` | 1 B | `SAV_X` | Saved X Index (`X`) |
| `$0284` | `644` | 1 B | `SAV_Y` | Saved Y Index (`Y`) |
| `$0285` | `645` | 1 B | `SAV_SP` | Saved Stack Pointer (`SP`) |
| `$0286` | `646` | 1 B | `SAV_P` | Saved Processor Status (`NV-BDIZC`) |
| `$0287` | `647` | 1 B | `FREEZE_FLG` | `0` = normal, `1` = frozen via `BRK`/`NMI` (`G` resumes via `RTI`) |
| `$0288–$0289` | `648–649` | 2 B | `CUR_L / H` | Monitor current address cursor (used by `M`, `D`, `A`) |
| `$028A–$028B` | `650–651` | 2 B | `END_L / H` | Monitor end address parameter |
| `$028C–$028D` | `652–653` | 2 B | `DST_L / H` | Monitor destination address scratch |
| `$028E–$0293` | `654–659` | 6 B | `TMP0..TMP5` | Monitor command/hex-parser scratch bytes |
| `$0294` | `660` | 1 B | `IN_IDX` | Saved `INBUF` index during resident assembly |
| `$0295` | `661` | 1 B | `HUNT_LEN` | Length of current `H` search pattern (`1–12`) |
| `$0296` | `662` | 1 B | `ASM_MODE` | `0` = `.` command prompt, `1` = continuous `.A XXXX ` assembler mode |
| `$0297` | `663` | 1 B | `ASM_OVER` | `1` = prefix `.A ` and emit `ESC[K]` on next `DIS_ONE_LINE` |
| `$0298–$029A` | `664–666` | 3 B | `ASM_M0..M2` | Parsed 3-character mnemonic buffer |
| `$029B` | `667` | 1 B | `ASM_MIDX` | Matched mnemonic table index |
| `$029C` | `668` | 1 B | `ASM_OPMODE` | Parsed addressing mode ID (`0–14`) |
| `$029D–$029E` | `669–670` | 2 B | `ASM_VALL / H` | Parsed operand value (16-bit) |
| `$029F` | `671` | 1 B | `ASM_HASVAL` | `1` if instruction includes an operand |
| `$02A0–$02AB` | `672–683` | 12 B | `HUNT_BUF` | Pattern buffer for Monitor `H` (Hunt) command |
| `$02AC` | `684` | 1 B | `STEP_CNT` | Single-step (`Z`) active `BRK` patch count (`0–2`) |
| `$02AD–$02AF` | `685–687` | 3 B | `STEP_A0L/H, B0` | Single-step patch slot 0 address & original byte |
| `$02B0–$02B2` | `688–690` | 3 B | `STEP_A1L/H, B1` | Single-step patch slot 1 address & original byte (for branch target) |
| `$02B3–$02B5` | `691–693` | 3 B | `BP_ACT, BP_ADDR` | Breakpoint (`P`) state (`0`=off, `1`=armed, `2`=patched) & 16-bit RAM address |
| `$02B6–$02BB` | `694–699` | 6 B | `K_SPR_XL..FLG` | KERNAL `KRN_VIC_SPRITE` (`$FFB4`) 6-byte sprite parameter block |
| `$02BC` | `700` | 1 B | `K_VIC_ROW` | KERNAL `KRN_VIC_PLOT` (`$FFB1`) row coordinate (`0–24`) |
| `$02BD` | `701` | 1 B | `BP_ORIG` | Breakpoint (`P`) saved original opcode byte |
| `$02BE–$02BF` | `702–703` | 2 B | `K_RNG_L / H` | KERNAL `KRN_RAND16` (`$FFBA`) 16-bit Galois LFSR PRNG state |
| `$02C0–$02C1` | `704–705` | 2 B | `K_START_L / H` | KERNAL tape start address (`SAVE` input / `LOAD` override or output) |
| `$02C2–$02C3` | `706–707` | 2 B | `K_END_L / H` | KERNAL tape inclusive end address (`SAVE` input / `LOAD` output) |
| `$02C4` | `708` | 1 B | `K_FTYPE` | Tape file type (`$01` = BIN, `$02` = BASIC) |
| `$02C5` | `709` | 1 B | `K_FLAGS` | Tape flags: bit 0 = override load addr (`K_START`), bit 1 = verify only |
| `$02C6` | `710` | 1 B | `K_ERR` | Tape status: `0`=OK, `1`=NO TAPE, `2`=SYNC/EOT, `3`=CHECKSUM, `4`=VERIFY MISMATCH |
| `$02C7–$02C8` | `711–712` | 2 B | `K_LEN_L / H` | Tape transfer byte count (`END - START + 1`) |
| `$02C9` | `713` | 1 B | `K_HDR_TYPE` | Readback: file type from tape header |
| `$02CA–$02CB` | `714–715` | 2 B | `K_HDR_ST_L / H` | Readback: original saved start address from tape header |
| `$02CC–$02CD` | `716–717` | 2 B | `K_HDR_LN_L / H` | Readback: saved byte length from tape header |
| `$02CE` | `718` | 1 B | `K_BITBUF` | Pre-fetched first bit after sync pulse |
| `$02CF` | `719` | 1 B | `K_HAS_BIT` | `1` if `K_BITBUF` holds bit 7 of next byte |
| `$02D0–$02DF` | `720–735` | 16 B | `K_NAME` | Null-padded filename written by `TAPE_SAVE` |
| `$02E0–$02EF` | `736–751` | 16 B | `K_HDR_NAME` | Null-terminated filename read back by `TAPE_LOAD` / `TAPE_VERIFY` |
| `$02F0–$02F7` | `752–759` | 8 B | `ZP_SAVE` | Monitor backup of Zero Page `$F0–$F7` |
| `$02F8–$02FF` | `760–767` | 8 B | `K_ZP_SAVE` | KERNAL backup of Zero Page `$F8–$FF` |

---

## 5. User RAM & Microsoft BASIC (`$0300–$3FFF` / `768–16383`)

| Hex | Dec | Size | Description |
| :--- | :--- | ---: | :--- |
| `$0300` | `768` | 1 B | Leading `$00` sentinel required immediately before BASIC `TXTTAB` |
| `$0301–$3FFF` | `769–16383` | 15,615 B | **Free User RAM.** In machine code, `$0300–$3FFF` (15,616 B) is all yours. In Microsoft BASIC: tokenized program grows upward from `TXTTAB` (`$0301`), followed by simple variables (`VARTAB`), arrays (`ARYTAB..STREND`), free space, and string storage growing downward from `MEMSIZ` (`$4000`). |

---

## 6. VIC / CRTC Video Chip (`$4000–$47FF`, `$4900–$497F`, `$4C00–$4FFF`) & MOS 6581 SID (`$4800–$48FF`)

Optional plug-in video & sound chips (`ENABLE_VIC = True` and `ENABLE_SID = True` in `config.py`). VIC drives Pygame Window 1 in **Mode 0 (`40×25` @ 1× with slim 336×224 border — PC default)** or **Mode 1 (`29×19` @ 2× = 16×16 px chars, 8 px border)**, while the replica **MOS 6581/8580 SID** sits at Ben Eater's exact **`$4800–$481F`** address.

The standard VIC zoom settings above are distinct from the BBC modes selected
at `$490F`. In BBC mode the display uses an internal framebuffer; the normal
40-column screen RAM formula below is not a map of that framebuffer.

### Video Memory Banks (`$4000–$47FF` & `$4C00–$4FFF`)

| Hex | Dec | Size | Symbol | Description |
| :--- | :--- | ---: | :--- | :--- |
| **`$4000–$43E7`** | `16384–17383` | 1,000 B | `VIC_SCREEN` | **40×25 Screen RAM** (`addr = $4000 + row * 40 + col`). Values **`$00–$7F`** (bit 7 = 0) ALWAYS render from the fixed internal 128-glyph ASCII ROM. Values **`$80–$FF`** (bit 7 = 1) render from Custom Charset RAM (`$4C00–$4FFF`). |
| `$43E8–$43FF` | `17384–17407` | 24 B | *Spare* | Unused screen RAM scratchpad (R/W) |
| **`$4400–$47E7`** | `17408–18407` | 1,000 B | `VIC_COLOR` | **40×25 Color RAM** (`addr = $4400 + row * 40 + col`). **Low nibble (`bits 0–3`)** = Foreground color (`0–15`); **High nibble (`bits 4–7`)** = Background color (`0–15`). Example: `$67` (`103`) = Yellow on Blue. |
| `$47E8–$47FF` | `18408–18431` | 24 B | *Spare* | Unused color RAM scratchpad (R/W) |
| **`$4C00–$4FFF`** | `19456–20479` | 1,024 B | `VIC_CHARRAM` | **Custom Charset RAM (`$80–$FF`)** — 128 editable 8×8 glyphs, 8 bytes/glyph (`addr = $4C00 + (char - $80) * 8`, bit 7 = leftmost pixel). Hard boot copies default upper-128 graphics ROM here. **Preserved across soft reset!** |

### MOS 6581 / 8580 SID Sound Chip (`$4800–$48FF`, mirrored every 32 B)

Matches Ben Eater's exact `$4800–$481F` SID wiring (`freq_hz = freq_reg * 1,000,000 / 16,777,216`; 44.1 kHz real-time SDL2 synthesis).

| Hex | Dec | Symbol | R/W | Description |
| :--- | :--- | :--- | :---: | :--- |
| **`$4800–$4806`** | `18432–18438` | `SID_V1_*` | W | **Voice 1:** `+0` Freq Lo, `+1` Freq Hi, `+2` PW Lo, `+3` PW Hi (bits 3..0), `+4` Control (b0=Gate, b1=Sync, b2=Ring, b3=Test, b4=Tri, b5=Saw, b6=Pulse, b7=Noise), `+5` Attack/Decay, `+6` Sustain/Release |
| **`$4807–$480D`** | `18439–18445` | `SID_V2_*` | W | **Voice 2:** Same 7-register layout as Voice 1 |
| **`$480E–$4814`** | `18446–18452` | `SID_V3_*` | W | **Voice 3:** Same 7-register layout as Voice 1 |
| **`$4815–$4816`** | `18453–18454` | `SID_FC_LO/HI` | W | **11-bit Filter Cutoff** (`$4815` bits 2..0 = FC2..0; `$4816` = FC10..3; ~30 Hz – 12 kHz) |
| **`$4817`** | `18455` | `SID_RES_FILT` | W | **Resonance** (hi nibble `0–15`) & **Filter Routing** (b0=V1, b1=V2, b2=V3, b3=Ext) |
| **`$4818`** | `18456` | `SID_MODE_VOL` | W | **Master Volume** (lo nibble `0–15`), b4=`LP`, b5=`BP`, b6=`HP`, b7=`3OFF` (mute V3 direct) |
| **`$4819–$481A`** | `18457–18458` | `SID_POTX/Y` | R | Paddle A/D converters (read `$FF`) |
| **`$481B`** | `18459` | `SID_OSC3` | R | **Voice 3 Oscillator** upper 8 bits (classic C64 hardware random generator with V3 = Noise!) |
| **`$481C`** | `18460` | `SID_ENV3` | R | **Voice 3 Envelope** live 8-bit level (`0–255`) |
| **`$481D–$481F`** | `18461–18463` | — | — | Unused; reads return `$00`, writes have no sound effect. |

Each voice has the same seven registers. Addresses in this table are the first
unmirrored copy; add `$20`, `$40`, etc. for mirrors within `$4800–$48FF`.

| Voice 1 | Voice 2 | Voice 3 | Register | Meaning |
| :--- | :--- | :--- | :--- | :--- |
| `$4800` | `$4807` | `$480E` | Frequency low | Low byte of 16-bit oscillator frequency. |
| `$4801` | `$4808` | `$480F` | Frequency high | High byte; frequency in Hz = 16-bit value × SID clock / 16,777,216. Default clock is 1 MHz. |
| `$4802` | `$4809` | `$4810` | Pulse width low | Low 8 bits of the 12-bit pulse-width value. |
| `$4803` | `$480A` | `$4811` | Pulse width high | Low nibble supplies pulse-width bits 8–11. |
| `$4804` | `$480B` | `$4812` | Control | Bits 0–7: gate, sync, ring modulation, test, triangle, sawtooth, pulse, noise. Set gate to start the envelope; clear it to release. |
| `$4805` | `$480C` | `$4813` | Attack / decay | High nibble selects attack rate; low nibble selects decay rate. |
| `$4806` | `$480D` | `$4814` | Sustain / release | High nibble selects sustain level; low nibble selects release rate. |

Voice and filter registers are write-only in the emulator: reads return `$00`.
Paddle, oscillator and envelope reads are listed separately above.

### VIC Control, Palette & Sprite Registers (`$4900–$497F`)

| Hex | Dec | Size | Symbol | R/W | Description |
| :--- | :--- | ---: | :--- | :---: | :--- |
| **`$4900`** | `18688` | 1 B | `VIC_CTRL` | R/W | **Control Register** (default `$39` / `57` / `0b00111001` in Mode 0):<br>• Bit 0 (`$01`): Display Enable (`1` = on)<br>• Bit 1 (`$02`): Zoom (`0` = 40×25 @ 1×; `1` = 29×19 @ 2×)<br>• Bit 2 (`$04`): VBLANK IRQ Enable (`1` = assert CPU IRQ each frame)<br>• Bit 3 (`$08`): Hardware Cursor Enable<br>• Bit 4 (`$10`): Hardware Cursor Blink<br>• Bit 5 (`$20`): Mirror ACIA Serial TX to VIC console (`1` = on; clear to `0` for games/Logo)<br>• Bit 6 (`$40`): **Hi-Res Bitmap Mode** (`1` = `320 × 200` 16-color pixel-per-pixel bitmap; `0` = Text/Tile mode) |
| **`$4901`** | `18689` | 1 B | `VIC_BORDER` | R/W | **Border color index (`0–15`)**, default `14` (Light Blue) |
| **`$4902`** | `18690` | 1 B | `VIC_BGCOL` | R/W | **Default background color (`0–15`)** used by `CLS`/`SCROLL`/`PUTCH`, default `6` (Blue) |
| **`$4903`** | `18691` | 1 B | `VIC_STATUS` | R | **Status Register:** Bit 7 (`$80`) = VBLANK IRQ occurred (**reading clears Bit 7**); Bit 0 (`$01`) = currently in VBLANK |
| **`$4904`** | `18692` | 1 B | `VIC_FRAME` | R | **Frame Counter (`0–255`)**, increments every `VIC_FRAME_CYCLES` (`16667` CPU cycles) |
| **`$4905`** | `18693` | 1 B | `VIC_CUR_X` | R/W | Hardware console cursor column. In standard VIC mode writes wrap modulo 40; BBC mode uses its selected column count. |
| **`$4906`** | `18694` | 1 B | `VIC_CUR_Y` | R/W | Hardware console cursor row. In standard VIC mode writes wrap modulo 25; BBC mode uses its selected row count. |
| **`$4907`** | `18695` | 1 B | `VIC_CMD` | W | **Hardware Command Register:**<br>• `$01`: Clear screen and home text cursor; in hi-res mode clear bitmap to `BGCOL`<br>• `$02`: Scroll screen & color RAM up 1 row<br>• `$03`: Reload default upper-128 graphics ROM → `$4C00–$4FFF`<br>• `$04`: Copy lower-128 ASCII ROM → `$4C00–$4FFF`<br>• `$05`: Copy inverted lower-128 ASCII ROM → `$4C00–$4FFF`<br>• `$06`: Force full display redraw<br>• `$07`: Clear bitmap to `BGCOL` (BBC framebuffer when BBC mode is active)<br>• `$08`: Recolor background pixels to new `BGCOL` |
| **`$4908`** | `18696` | 1 B | `VIC_FGCOL` | R/W | **Default foreground color (`0–15`)** used by `CLS`/`PUTCH`/cursor, default `14` (Light Blue) |
| **`$4909`** | `18697` | 1 B | `VIC_PUTCH` | W | **Hardware Console Print:** prints byte at `(CUR_X, CUR_Y)` with auto-wrap, auto-scroll, CR/LF/BS/FF, and VT100 `ESC[K]`/`ESC[2J]`/`ESC[H]` |
| **`$490A`** | `18698` | 1 B | `VIC_GFX_XL` | R/W | **Hi-Res / BBC Bitmap X Low Byte (`0–255`)** |
| **`$490B`** | `18699` | 1 B | `VIC_GFX_XH` | R/W | **Hi-Res / BBC Bitmap X High Bits (`0–3` → up to `639` in BBC `MODE 0`)** |
| **`$490C`** | `18700` | 1 B | `VIC_GFX_Y` | R/W | **Hi-Res / BBC Bitmap Y (`0–255`)** |
| **`$490D`** | `18701` | 1 B | `VIC_GFX_PIX` | R/W | **Hi-Res / BBC Bitmap Pixel (`0–15`):** Write plots palette color at `(GFX_X, GFX_Y)`; Read returns color at `(GFX_X, GFX_Y)` |
| **`$490E`** | `18702` | 1 B | `VIC_GFX_CTRL` | R/W | **Hi-Res Auto-Increment:** `0` = manual, `1` = auto-increment X (wraps to next Y), `2` = auto-increment Y on `$490D` R/W |
| **`$490F`** | `18703` | 1 B | `VIC_BBC_MODE` | R/W | **Acorn BBC Micro CRTC Mode Register:** `$00` = standard VIC mode (C64 palette & charset). Writing `$80 \| m` (`m = 0..7`) switches to **BBC Screen Mode `m`** with authentic BBC RGB palette (`0–7`), **BBC MOS 1.20 8×8 font** (`Modes 0–6`, incl. `£` at `$60`), and **SAA5050 8×10 Teletext font** (`Mode 7`):<br>• `0`: `640×256` (`80×32`, 2-col)<br>• `1`: `320×256` (`40×32`, color)<br>• `2`: `160×256` (`20×32`, wide color)<br>• `3`: `640×250` (`80×25`, 2px-gap text)<br>• `4`: `320×256` (`40×32`, 2-col)<br>• `5`: `160×256` (`20×32`, wide color)<br>• `6`: `320×250` (`40×25`, 2px-gap text)<br>• `7`: `320×250` (`40×25`, SAA5050 Teletext) |
| **`$4910–$493F`** | `18704–18751` | 48 B | `VIC_PALETTE` | R/W | **16-Color RGB888 Palette** (`$4910 + color*3` = R, `+1` = G, `+2` = B). Defaults to C64 Colodore palette. |
| **`$4940–$497F`** | `18752–18815` | 64 B | `VIC_SPRITES` | R/W | **8 Hardware Sprites** (`base = $4940 + n * 8`, `n = 0..7`): `+0` X_lo, `+1` X_hi, `+2` Y, `+3` GLYPH, `+4` COLOR, `+5` FLAGS (b0=EN, b1=2×, b2=FlipH, b3=FlipV) |
| **`$4980`** | `18816` | 1 B | `VIC_BBC_GCH` | W | **BBC Graphics Text (`VDU 5`):** Write char `ch` (`0–$7F` BBC 8×8 font, `$80–$FF` custom UDG from `$4C00`) to plot transparently at `(GFX_X, GFX_Y)` using `FGCOL` |
| **`$4981–$4984`** | `18817–18820` | 4 B | `VIC_TWIN_L/B/R/T` | R/W | **BBC Text Window (`VDU 28`):** Left col (`$4981`), Bottom row (`$4982`), Right col (`$4983`), Top row (`$4984`); clips `PUTCH` wrapping, scrolling, and `CLS` |
| `$4985–$4BFF` | `18821–19455` | 635 B | *Reserved* | — | Unmapped expansion space (reads `$00`) |

**Sprite layout:** For sprite `n` from 0 to 7, use base `$4940 + 8*n`.

| Offset | Meaning |
| :--- | :--- |
| `+0` | X position, low 8 bits |
| `+1` | X position, bit 8 in bit 0 |
| `+2` | Y position |
| `+3` | Character/glyph number used as the sprite image |
| `+4` | Color index in bits 0–3 |
| `+5` | Flags: bit 0 enable, bit 1 double size, bit 2 flip horizontally, bit 3 flip vertically |
| `+6–+7` | Reserved storage; not used by the renderer |

The default VIC color indices are: 0 black, 1 white, 2 red, 3 cyan,
4 purple, 5 green, 6 blue, 7 yellow, 8 orange, 9 brown, 10 light red,
11 dark grey, 12 medium grey, 13 light green, 14 light blue and 15 light grey.
Palette values can be changed through `$4910–$493F`; BBC mode loads a different
palette.

---

## 7. W65C51N ACIA — Serial UART (`$5000–$5FFF` / `20480–24575`)

Registers mirror every 4 bytes (`addr & $03`). Connected to the Pygame keyboard queue (RX from either window) and the second Pygame Serial Console window (TX), optionally mirrored to VIC when `VIC_CTRL` bit 5 = `1`.

| Hex | Dec | Symbol | R/W | Description |
| :--- | :--- | :--- | :---: | :--- |
| **`$5000`** | `20480` | `ACIA_DATA` | R / W | **Read:** pop next received byte from RX buffer (`$00` if empty). **Write:** transmit to the configured serial output (and mirror to VIC if enabled). |
| **`$5001`** | `20481` | `ACIA_STATUS` | R / W | **Read:** Status register (and **clears Bit 7 IRQ**):<br>• Bit 3 (`$08`): `RDRF` — Receive Data Register Full (key ready)<br>• Bit 4 (`$10`): `TDRE` — Transmit Data Register Empty (always `1`)<br>• Bit 7 (`$80`): `IRQ` — RX interrupt occurred<br>**Write:** Programmed soft reset (clears RX buffer & IRQ, sets `ACIA_CMD = $02`, `ACIA_CTRL = $00`). |
| **`$5002`** | `20482` | `ACIA_CMD` | R / W | **Command Register** (reset default `$02`):<br>• Bit 1 (`$02`): `0` = RX IRQ enabled (asserts CPU IRQ when byte arrives), `1` = RX IRQ disabled (`$0B` used by Monitor/BASIC). |
| **`$5003`** | `20483` | `ACIA_CTRL` | R / W | **Control Register** (stored for compatibility; Monitor writes `$1F` = 19200 8N1). |

---

## 8. W65C22S VIA — Versatile Interface Adapter (`$6000–$7FFF` / `24576–32767`)

Registers mirror every 16 bytes (`addr & $0F`). Drives both the **HD44780 16×2 LCD** and the **Virtual Pulse-Width Datasette** without pin overlap.

| Hex | Dec | Symbol | R/W | Description |
| :--- | :--- | :--- | :---: | :--- |
| **`$6000`** | `24576` | `VIA_ORB` | R / W | **Port B** (`PB0–PB7` = LCD Data Bus `D0–D7` in 8-bit wiring; reading/writing clears `IFR_CB1` & non-independent `IFR_CB2`) |
| **`$6001`** | `24577` | `VIA_ORA` | R / W | **Port A (with handshake)** — clears `IFR_CA1` & non-independent `IFR_CA2`:<br>• `PA0` (`$01`, out): Tape `MOTOR` (`1`=on, `0`=stop/commit/rewind)<br>• `PA1` (`$02`, out): Tape `WRITE` (rising edge records pulse)<br>• `PA2` (`$04`, out): Tape `REC` (`1`=record, `0`=play)<br>• `PA3` (`$08`, in): Tape `SENSE` (`0`=ready, `1`=no tape/EOT)<br>• `PA0–PA4`: Joystick up, down, left, right, fire (active low) when joystick input is selected; see wiring note below<br>• `PA5` (`$20`, out): LCD `RS` (`0`=cmd, `1`=data)<br>• `PA6` (`$40`, out): LCD `RW` (`0`=write, `1`=read)<br>• `PA7` (`$80`, out): LCD `E` (enable strobe) |
| **`$6002`** | `24578` | `VIA_DDRB` | R / W | Port B Data Direction (`1` = output, `0` = input) |
| **`$6003`** | `24579` | `VIA_DDRA` | R / W | Port A Data Direction (`1` = output, `0` = input) |
| **`$6004`** | `24580` | `VIA_T1CL` | R / W | **Read:** Timer 1 Counter Low (clears `IFR_T1`). **Write:** Timer 1 Latch Low. |
| **`$6005`** | `24581` | `VIA_T1CH` | R / W | **Read:** Timer 1 Counter High. **Write:** Latch High, loads `T1C = latch`, clears `IFR_T1`, starts T1. |
| **`$6006`** | `24582` | `VIA_T1LL` | R / W | Timer 1 Latch Low |
| **`$6007`** | `24583` | `VIA_T1LH` | R / W | Timer 1 Latch High (write clears `IFR_T1`) |
| **`$6008`** | `24584` | `VIA_T2CL` | R / W | **Read:** Timer 2 Counter Low (clears `IFR_T2`). **Write:** Timer 2 Latch Low. |
| **`$6009`** | `24585` | `VIA_T2CH` | R / W | **Read:** Timer 2 Counter High. **Write:** Loads `T2C`, clears `IFR_T2`, starts T2. |
| **`$600A`** | `24586` | `VIA_SR` | R / W | 8-bit Shift Register (clears `IFR_SR`, starts 8-cycle shift when enabled in `ACR`) |
| **`$600B`** | `24587` | `VIA_ACR` | R / W | **Auxiliary Control:** b0=PA latch, b1=PB latch, b2–4=SR mode, b5=T2 PB6 pulse count, b6=T1 free-run, b7=T1 PB7 toggle |
| **`$600C`** | `24588` | `VIA_PCR` | R / W | **Peripheral Control:** b0=CA1 edge (`0`=falling for Tape Read, `1`=rising), b1–3=CA2, b4=CB1, b5–7=CB2 |
| **`$600D`** | `24589` | `VIA_IFR` | R / W | **Interrupt Flag:** b0=CA2, b1=CA1 (Tape pulse), b2=SR, b3=CB2, b4=CB1, b5=T2, b6=T1, b7=Any enabled IRQ. Write 1-bits to clear. |
| **`$600E`** | `24590` | `VIA_IER` | R / W | **Interrupt Enable:** Write with bit 7=`1` to enable masked bits, bit 7=`0` to disable. Reads with bit 7=`1`. |
| **`$600F`** | `24591` | `VIA_ORA_NH` | R / W | Port A Output/Input **without** clearing `CA1`/`CA2` interrupt flags |

**Wiring and shared pins:** The LCD does not have a separate CPU address: it
is controlled through the VIA. The table shows default 8-bit LCD wiring. In
4-bit LCD wiring, PB0–PB3 carry LCD D4–D7, PB4 is RS, PB5 is RW, and PB6 is E;
the LCD does not use Port A. The virtual joystick shares PA0–PA4 with the tape
pins. When enabled, joystick inputs are used unless DDRA bits 0–2 are all set
as outputs; tape reads use CA1. Set the direction registers for the chosen
peripheral before accessing the port.

### HD44780 LCD registers

These are selected by the LCD's RS and RW pins, **not** by separate 6502
addresses. Transfer a byte over the VIA data pins and strobe E; in 4-bit mode
transfer the high nibble first and then the low nibble.

| RS | RW | LCD operation |
| :---: | :---: | :--- |
| 0 | 0 | Write an instruction, e.g. `$01` clear display, `$02` home, or `$80 \| address` select DDRAM address. |
| 0 | 1 | Read status: bit 7 busy (always 0 in this emulator), bits 0–6 address counter. |
| 1 | 0 | Write character data to the selected DDRAM or CGRAM address. |
| 1 | 1 | Read data from the selected DDRAM or CGRAM address. |

### Quick examples

These examples use decimal addresses for BASIC `POKE` and assume the video
device is enabled. Screen writes are intended for standard VIC text mode.

```basic
POKE 16384,65:POKE 17408,103
```

Writes `A` at the top-left screen cell (`$4000`) with yellow foreground and blue
background (`$4400 = $67`). Screen and color RAM are independent.

```basic
POKE 18703,129
```

Selects BBC mode 1 (`$490F = $81`); use `POKE 18703,0` to return to standard
VIC mode. Changing modes resets the BBC framebuffer and cursor.

```basic
POKE 18689,2
```

Sets the border color to red (`$4901 = 2`).

---

## 9. System ROM (`$8000–$FFFF` / `32768–65535`)

Loaded from `roms/ar_basic.bin` (read-only to the 6502; writes are ignored). Built 100% from native **KickAssembler v5.25** `.asm` sources in `asm/` (`ar_basic.asm` importing `msbasic.asm`, `ar_monitor.asm`, `opcode_tables.asm`, `kernal.asm`, `basic_ext.asm`, `rom_apps_b1.asm`, `rom_apps_b2.asm`) via `python -B roms/build_ar_rom.py`.

### Microsoft BASIC & Extensions (`$8000–$BFFF`)

| Hex | Dec | Size | Description |
| :--- | :--- | ---: | :--- |
| `$8000–$8002` | `32768–32770` | 3 B | Cold start vector (`JMP COLD_START`) |
| `$8003–$803E` | `32771–32830` | 60 B | Statement `TOKEN_ADDRESS_TABLE`; `LOAD` → `KRN_BAS_LOAD` (`$FFED`), `SAVE` → `KRN_BAS_SAVE` (`$FFF0`) |
| `$8087–$8257` | `32903–33367` | 465 B | BASIC keyword name table (`TOKEN_NAME_TABLE`) & operator/function tables |
| `$8258–$A005` | `33368–40965` | 7,598 B | BASIC interpreter core (`NEWSTT2` → `BEX_EXEC_STMT`; `FRM_ELEMENT` → `BEX_FRM_ELEM`; `COLD_START` clears screen via `MON_CLS` & fixed `$4000` instant boot; `Z14 = $EF`) |
| `$A006–$A0FF` | `40966–41215` | 250 B | **Free ROM** (`$EA` fill) |
| `$A100–$B19F` | `41216–45471` | 4,256 B | **BASIC Extensions (`basic_ext.asm`)** — `$hex`/`%bin`, `>$`/`<$`/`>%`/`<%`, `CALL`, `MON`/`EXIT`, `[asm]`, `CLS`, `COLOR`, `LOCATE`, `PLOT`, `SPRITE`, `MODE`, `VSYNC`, `OLD`, `KEY`, `SOUND`, `MUTE`, plus hidden Easter-egg launchers |
| `$B1A0–$B834` | `45472–47156` | 1,685 B | **ROM App Bank 1 (`rom_apps_b1.asm`)** — Shared app helpers + Hidden Easter-Egg utilities:<br>• **`$B23D`** (`45629`): `ROM_CHEDIT` — Interactive 8×8 VIC Charset & Sprite Editor (`CHEDIT`)<br>• **`$B543`** (`46403`): `ROM_DIAG` — Hardware Diagnostics & VIC/SID Showcase (`DIAG`) |
| `$B835–$BFFF` | `47157–49151` | 1,995 B | **Free ROM** (`$EA` fill) |

### Action Replay 65C02 Monitor (`$C000–$DBAF`)

| Hex | Dec | Description |
| :--- | :--- | :--- |
| `$C000` | `49152` | `MON_RESET` — Hardware reset entry (initializes ACIA & Monitor state, prints banner) |
| `$C065` | `49253` | `MON_NMI` — NMI Freeze handler (clears screen via `MON_CLS`, prints banner & regs) |
| `$C0A3` | `49315` | `MON_IRQ` — IRQ / `BRK` / Single-Step (`Z`) / Breakpoint (`P`) handler |
| `$C137` | `49463` | `MON_FROM_BASIC` — Warm return from BASIC `MON`/`EXIT` (clears screen, prints banner & regs; `G` resumes) |
| `$C000–$DBAF` | `49152–56239` | Full Monitor command loop (`?`, `B`, `R`, `M`, `:`, `>`, `F`, `T`, `C`, `H`, `S`, `L`, `V`, `G`, `D`, `A`, `Z`, `P`, `I`, `K`), W65C02S + Rockwell disassembler/assembler, strings, and shared opcode tables |
| `$DBB0–$DFFF` | `56240–57343` | **Free ROM** (`$EA` fill) |

### be6502 KERNAL (`$E000–$E760`), Hidden Games (`$E761–$F6CC`) & Jump Table (`$FFAE–$FFF5`)

All public KERNAL routines preserve Zero Page `$F8–$FF` automatically.

| Hex | Dec | Symbol | Calling Convention / Contents |
| :--- | :--- | :--- | :--- |
| `$E000–$E760` | `57344–59232` | *KERNAL Code* | Serial, HD44780 LCD, Pulse-Width Datasette, BASIC `LOAD`/`SAVE`, plus VIC/PRNG/CRC-16 helpers |
| `$E761–$F6CC` | `59233–63180` | **ROM App Bank 2** | Hidden Easter-Egg Games w/ SID SFX (`rom_apps_b2.asm`):<br>• **`$E88D`** (`59533`): `ROM_LIFE` — 40×25 Toroidal Conway's Game of Life (`LIFE`)<br>• **`$EBA4`** (`60324`): `ROM_SNAKE` — 40×25 16-Color Snake (`SNAKE`)<br>• **`$EE3A`** (`60986`): `ROM_INVADERS` — 40×25 Space Invaders (`INVADERS`)<br>• **`$F226`** (`61990`): `ROM_TETRIS` — 40×25 C64 Tetris (`TETRIS`) |
| `$F6CD–$FFAD` | `63181–65453` | **Free ROM** | 2,273 B free (`$EA` fill) |
| **`$FFAE`** | `65454` | `KRN_VIC_CLS` | Clear VIC screen (`$4907 = $01`) & home cursor |
| **`$FFB1`** | `65457` | `KRN_VIC_PLOT` | Plot char `A`, color `Y` at `(col=X, row=K_VIC_ROW $02BC)` |
| **`$FFB4`** | `65460` | `KRN_VIC_SPRITE` | Configure sprite `X` (`0–7`) from `$02B6–$02BB` |
| **`$FFB7`** | `65463` | `KRN_VIC_VSYNC` | Wait for next VIC VBLANK frame (`$4904` advance) |
| **`$FFBA`** | `65466` | `KRN_RAND16` | 16-bit Galois LFSR PRNG → uniform random byte in `A` |
| **`$FFBD`** | `65469` | `KRN_CRC16` | CRC-16-CCITT over `[K_START..K_END]` → `A` (lo), `X` (hi) |
| **`$FFC0`** | `65472` | `KRN_LCD_INIT` | Init 16×2 HD44780 LCD (8-bit, 2-line, clear) |
| **`$FFC3`** | `65475` | `KRN_LCD_CMD` | Send LCD command byte in `A` |
| **`$FFC6`** | `65478` | `KRN_CHKKEY` | Non-blocking ACIA read: `C=1` + byte in `A`, or `C=0` |
| **`$FFC9`** | `65481` | `KRN_PUTSTR` | Print null-terminated string at `X` (lo) / `Y` (hi) to ACIA |
| **`$FFCC`** | `65484` | `KRN_PUTHEX` | Print `A` as two uppercase hex digits to ACIA |
| **`$FFCF`** | `65487` | `KRN_CHRIN` | Blocking read byte from ACIA → `A` |
| **`$FFD2`** | `65490` | `KRN_CHROUT` | Write byte in `A` to ACIA (mirrors to VIC if `VIC_CTRL` b5=1) |
| **`$FFD5`** | `65493` | `KRN_TAPE_LOAD` | Load from Virtual Datasette (`$02C0–$02DF` params; `C=1` on error) |
| **`$FFD8`** | `65496` | `KRN_TAPE_SAVE` | Save `[K_START..K_END]` + `K_NAME` to Virtual Datasette |
| **`$FFDB`** | `65499` | `KRN_TAPE_VERIFY` | Verify Virtual Datasette against RAM (`C=1` on error/mismatch) |
| **`$FFDE`** | `65502` | `KRN_PUTCRLF` | Print `CR` (`$0D`) + `LF` (`$0A`) to ACIA |
| **`$FFE1`** | `65505` | `KRN_LCD_PUTCH` | Print ASCII byte in `A` to HD44780 LCD |
| **`$FFE4`** | `65508` | `KRN_LCD_PUTSTR` | Print null-terminated string at `X` (lo) / `Y` (hi) to LCD |
| **`$FFE7`** | `65511` | `KRN_LCD_CLEAR` | Clear HD44780 LCD and home cursor |
| **`$FFEA`** | `65514` | `KRN_LCD_GOTO` | Position LCD cursor: `X` = col (`0–15`), `Y` = row (`0–1`) |
| **`$FFED`** | `65517` | `KRN_BASIC_LOAD` | Microsoft BASIC `LOAD` handler |
| **`$FFF0`** | `65520` | `KRN_BASIC_SAVE` | Microsoft BASIC `SAVE` handler |
| **`$FFF3`** | `65523` | `KRN_MONITOR` | Warm entry to Action Replay Monitor (`MON_LOOP`) |

### 6502 Hardware Vectors (`$FFFA–$FFFF`)

| Hex | Dec | Vector | Value | Target |
| :--- | :--- | :--- | :--- | :--- |
| **`$FFFA–$FFFB`** | `65530–65531` | **NMI** | `$C065` | `MON_NMI` (Action Replay Freeze) |
| **`$FFFC–$FFFD`** | `65532–65533` | **RESET** | `$C000` | `MON_RESET` (System Boot) |
| **`$FFFE–$FFFF`** | `65534–65535` | **IRQ / BRK** | `$C0A3` | `MON_IRQ` (Single-Step / Breakpoint / Hardware IRQ Handler) |
