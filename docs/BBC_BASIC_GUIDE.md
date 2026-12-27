# BE6502 Acorn-Compatible MOS 1.20 + BBC BASIC II Guide (`roms/bbc_basic.bin`)

A standalone **32 KB 6502 Operating System (Acorn-compatible MOS 1.20) + Complete Tokenized Floating-Point BBC BASIC II** ROM written in pure KickAssembler ([`roms/bbc_basic.asm`](../roms/bbc_basic.asm) → [`roms/bbc_basic.bin`](../roms/bbc_basic.bin)), featuring true single-byte tokenization (`$80–$F5`, 118 tokens) with Acorn `.` keyword shortcuts (`P.`, `L.`, `R.`, `M.`, `ORI.`, `ENV.`, etc.), a **32-bit binary floating-point & scientific math engine** (`PI`, `SQR`, `INT`, `^`, `SIN`/`COS`/`TAN`/`ATN`/`ASN`/`ACS`/`LN`/`LOG`/`EXP`/`RAD`/`DEG`), a **built-in inline 6502 assembler (`[ ... ]`, `OPT`, `.label`, `EQUB`/`EQUW`/`EQUS`)**, `DIM` arrays, `DEF FN`/`DEF PROC`, `ON ERROR`, all 8 authentic BBC CRTC screen modes (`MODE 0–7`) with extended VDU (`VDU 4/5/19/23/24/26/28/29`, `ORIGIN`, `PLOT 85` filled triangles, UDGs, palette remapping), 3-voice MOS 6581 SID `SOUND` + `ENVELOPE`, 60 Hz VBLANK IRQ `TIME` clock, HD44780 LCD sign-on, VIA LED access, and full **Virtual Datasette (`tape.py`) Cassette Filing System (`SAVE`, `LOAD`, `CHAIN`, `*CAT`, `*VERIFY`, `*SAVE`, `*LOAD`, plus sequential channels `OPENIN`/`OPENOUT`/`BGET#`/`BPUT#`/`PRINT#`/`INPUT#`/`EOF#`/`EXT#`/`PTR#`/`CLOSE#`)**.

---

## 1. Loading & Quick Start

1. Click **`ROM` → `Load Custom ROM...`** in the Serial Console and select `roms/bbc_basic.bin` (or run `python main.py --rom roms/bbc_basic.bin`).
2. You'll hear the BBC-style two-tone SID startup chime, the LCD shows `BE6502 BBC MOS` / `BBC BASIC II 12K`, and the Serial Console & VIC (in `MODE 7`) print:
   ```text
   BE6502 Computer 16K
   Acorn-Compatible MOS 1.20 (VIC Hi-Res + 6581 SID + CFS Tape)

   BBC BASIC II (12K Program RAM)
   Type *HELP for OS commands, *DEMO for showcase

   >
   ```
3. Type `*DEMO` then `RUN` (or `LIST` first!) to see a built-in BBC BASIC program draw 14 concentric rainbow circles + a 12-spoke yellow star in `MODE 1` (`320 × 256`), flash the VIA LEDs, and play an ascending SID melody!

* **Break / Escape:** Press **`ESC`**, **`Ctrl+C`**, or **`F9` (NMI)** at any time to interrupt a running program cleanly (`Escape at line N`).

---

## 2. Acorn-Compatible MOS 1.20 Architecture (`$E000–$FFFF`)

### Public MOS Jump Table (`$FFD5–$FFF9`)
Machine-code programs (`CALL &addr`) can call the MOS using standard Acorn BBC Micro entry points:

| Address | Name | Function |
| :--- | :--- | :--- |
| **`$FFD5`** | `OSLOAD` | CFS Tape Load (`tape.py`, via `$02C0–$02EF` param block) |
| **`$FFD8`** | `OSSAVE` | CFS Tape Save (`tape.py`) |
| **`$FFDB`** | `OSVERIFY` | CFS Tape Verify against RAM |
| **`$FFE0`** | `OSRDCH` | Read character from keyboard (`C=1` if Escape pressed, else `C=0` + `A=char`) |
| **`$FFE3`** | `OSASCI` | Write `A` through VDU driver (expands `$0D` CR → CR+LF) |
| **`$FFE7`** | `OSNEWL` | Write CR + LF through VDU driver |
| **`$FFEE`** | `OSWRCH` | Write byte `A` to stateful **MOS VDU Driver** |
| **`$FFF1`** | `OSWORD` | `A=1` read 32-bit `TIME`, `A=2` write `TIME`, `A=7` BBC `SOUND` block |
| **`$FFF4`** | `OSBYTE` | `A=19` wait VSYNC (`*FX 19`), `A=124`/`126` clear/ack Escape, `A=129` `INKEY`, `A=134` read cursor `(X, Y)`, `A=4` set VIC border `= X` |
| **`$FFF7`** | `OSCLI` | Execute `*` command string pointed to by `X` (lo) / `Y` (hi) |

### Star (`*`) MOS Commands (`OSCLI`)
| Command | Description | Example |
| :--- | :--- | :--- |
| `*HELP` | Print MOS & BBC BASIC command summary | `*HELP` |
| `*TAPE` | Select Virtual Datasette CFS (`tapes/default.tap`) | `*TAPE` |
| `*CAT` | Read and display the file header on the virtual tape (name, start, length) | `*CAT` |
| `*VERIFY` | Verify the virtual tape contents byte-for-byte against RAM | `*VERIFY` |
| `*SAVE name start end` | Save raw memory range (hex addresses) to virtual tape | `*SAVE CODE 3E00 3E7F` |
| `*LOAD name [addr]` | Load raw binary from virtual tape (optional hex override address) | `*LOAD CODE 3E00` |
| `*FX a[, x]` | Invoke `OSBYTE` (e.g. `*FX 19` wait VSYNC, `*FX 4, 2` red border) | `*FX 4, 0` |
| `*MEMORY` | Display `PAGE`, `TOP`, and free program RAM bytes | `*MEMORY` |
| `*DEMO` | Load the built-in `MODE 1` graphics + SID + LED showcase program into `PAGE` | `*DEMO` |
| `*RESET` | Cold-restart Acorn MOS & BBC BASIC | `*RESET` |

---

## 3. BBC BASIC II Reference

### Single-Byte Tokenization & Acorn `.` Keyword Abbreviations
Every BBC BASIC line (numbered lines, `AUTO` lines, `*DEMO`, and immediate commands) is tokenized on entry into **single-byte tokens (`$80–$F5`, 118 tokens)** stored in `PAGE` (`$0800–$37FF`), saving RAM and tape space while executing via O(1) jump tables. `LIST` (`L.`) automatically detokenizes every line back into full uppercase keywords.

Just like an authentic Acorn BBC Micro, you can abbreviate any keyword with a trailing **`.`** (period) in both immediate commands and program lines:

| Shortcut | Expands To | Shortcut | Expands To | Shortcut | Expands To |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`P.`** | `PRINT` | **`F.`** | `FOR` | **`M.`** | `MODE` |
| **`L.`** | `LIST` | **`N.`** | `NEXT` | **`MOV.`** | `MOVE` |
| **`R.`** | `RUN` | **`REP.`** | `REPEAT` | **`D.`** | `DRAW` |
| **`G.`** | `GOTO` | **`U.`** | `UNTIL` | **`PL.`** | `PLOT` |
| **`GOS.`** | `GOSUB` | **`T.`** | `THEN` | **`GC.`** | `GCOL` |
| **`RET.`** | `RETURN` | **`EL.`** | `ELSE` | **`C.`** / **`COL.`** | `COLOUR` |
| **`DE.`** | `DEF` | **`STE.`** | `STEP` | **`PO.`** | `POINT` |
| **`PRO.`** | `PROC` | **`DA.`** | `DATA` | **`V.`** | `VDU` |
| **`FN.`** | `FN` | **`REA.`** | `READ` | **`S.`** / **`SO.`** | `SOUND` |
| **`ENDP.`** | `ENDPROC` | **`RES.`** | `RESTORE` | **`TI.`** | `TIME` |
| **`LOC.`** | `LOCAL` | **`SA.`** | `SAVE` | **`INK.`** | `INKEY` |
| **`DI.`** | `DIM` | **`LO.`** | `LOAD` | **`CHR.`** | `CHR$` |
| **`ER.`** | `ERROR` | **`CH.`** | `CHAIN` | **`STR.`** | `STR$` |
| **`REPO.`** | `REPORT` | **`CL.`** | `CLEAR` | **`STRI.`** | `STRING$` |
| **`TRA.`** | `TRACE` | **`CA.`** | `CALL` | **`LE.`** | `LEFT$` |
| **`OF.`** | `OFF` | **`INS.`** | `INSTR` | **`RI.`** | `RIGHT$` |
| **`I.`** | `INPUT` | **`EV.`** | `EVAL` | **`MI.`** | `MID$` |
| **`E.`** | `END` | **`US.`** | `USR` | **`LOM.`** | `LOMEM` |
| **`A.`** | `AUTO` | **`REN.`** | `RENUMBER` | **`COU.`** | `COUNT` |
| **`O.`** | `OLD` | **`TR.`** / **`FA.`** | `TRUE` / `FALSE` | **`ST.`** | `STOP` |
| **`SQ.`** | `SQR` | **`AT.`** / **`AC.`** | `ATN` / `ACS` | **`EX.`** / **`RA.`** | `EXP` / `RAD` |
| **`ORI.`** | `ORIGIN` | **`ENV.`** | `ENVELOPE` | **`CLO.`** | `CLOSE#` |
| **`OPENI.`** | `OPENIN` | **`OPENO.`** | `OPENOUT` | **`BP.`** / **`BG.`** | `BPUT#` / `BGET#` |
| **`EOF.`** | `EOF#` | **`EXT.`** | `EXT#` | **`PT.`** | `PTR#` |

* **Safe literal & identifier handling:** Text inside `"..."` quotes, `REM` / `'` comments, `*` OSCLI commands, `&hex` / `%bin` literals (e.g. `&DEF`, `&FA`), procedure/function names (`PRO.DRAW` → `PROCDRAW`, `FN.DRAW` → `FNDRAW`), and variable names (`ORDER`, `TOR`) are never corrupted by tokenization. `COLOR` is also accepted and normalized to `COLOUR`.

### Program Editing & Tape Filing (`tape.py`)
* Enter numbered lines (`1`..`32767`) to store/replace; enter a bare line number to delete it.
* `NEW`, `OLD` *(recovers after accidental `NEW`!)*, `CLEAR`, `LIST [start[, end]]`, `LISTO n` *(bit 0 = extra space, bit 1 = indent `FOR..NEXT`, bit 2 = indent `REPEAT..UNTIL`; try `LISTO 7 : LIST`!)*, `RUN`, `RENUMBER [start[, step]]` *(two-pass: automatically rewrites `GOTO`, `GOSUB`, `RESTORE`, `IF..THEN..ELSE`, and `ON..GOTO/GOSUB` line targets!)*, `AUTO [start[, step]]` *(blank Enter or `ESC` stops)*, `TRACE ON` / `TRACE OFF` / `TRACE maxline`.
* **`SAVE "NAME"`** — records the current BBC BASIC program (`PAGE..TOP`) to `tapes/default.tap` via the VIA pulse Datasette (`tape.py`).
* **`LOAD "NAME"`** *(or `LOAD`)* — loads the saved BBC BASIC program from tape into `PAGE`.
* **`CHAIN "NAME"`** — loads from tape and immediately runs it.

### Variables, Floating-Point Numbers, Arrays (`DIM`) & Indirection
* **Floating-point engine (FP32):** 4-byte binary floating point with 8-bit guard byte (~7 significant decimal digits, range $\pm 10^{\pm 38}$, exact integers up to $\pm 16,777,216$). Supports decimal literals (`3.14159`, `.5`), scientific notation (`1E6`, `1.5E-4`, `2.5E+8`), and clean BBC BASIC formatting (auto-strips trailing zeros and switches to `E` notation for very small/large numbers).
* **Resident integers:** `A%`..`Z%` (26 fast resident 16-bit signed integers at `$0440`, preserved across `NEW`/`RUN`, automatically truncate toward zero on assignment).
* **Named numeric variables:** up to 32 named 4-byte floating-point variables (`X`, `PI2`, `SCORE`, etc.; names ending in `%` like `COUNT%` auto-truncate toward zero), supporting **`LOCAL`** shadowing inside `DEF PROC` / `DEF FN` and floating-point `FOR X = 0 TO 1 STEP 0.25`.
* **Strings:** up to 24 named string variables (`A$`, `NAME$`, up to 51 chars each), supporting `+` concatenation and `=`/`<>`/`<`/`>` comparisons.
* **Arrays (`DIM`):**
  * 1D and 2D floating-point arrays: `DIM A(10)`, `DIM GRID(5, 5)` (4 bytes/element, 0-based inclusive `0..N`, bounds-checked with `Subscript` error, supports nested indexing `A(M(1,2))`, `READ A(I)`, `INPUT A(I)`).
  * 1D and 2D integer arrays: `DIM B%(10)` (2 bytes/element, auto-truncates to 16-bit signed integer).
  * 1D and 2D string arrays: `DIM NAMES$(10)`, `DIM BOARD$(3, 3)` (31 chars per element).
  * Raw heap block allocation: `DIM P% 64` allocates `65` bytes (`0..64` inclusive) from the downward-growing heap below `HIMEM` and stores the base address in `P%` (`DIM P% -1` returns current heap top).
* **Hex & Binary literals:** `&FF`, `&6000`, `%10101010`.
* **Hex Printing:** `PRINT ~&1A2B` prints `1A2B` (authentic BBC BASIC `~` prefix!).
* **Memory Indirection:**
  * `?addr` / `var?offset` reads/writes an 8-bit byte (`?&6002 = &FF : ?&6000 = %10101010` lights VIA LEDs; `P%?0 = &60`).
  * `!addr` / `var!offset` reads/writes a 16-bit little-endian word (`P%!2 = 1234`).
  * `$addr` reads/writes a CR-terminated (`$0D`) string directly in RAM (`$(P%+8) = "BBC BASIC"`).

### Structured Control Flow & Error Trapping
* `IF cond THEN stmt [ELSE stmt]` (and `IF cond THEN linenum [ELSE linenum]`)
* `FOR var = start TO limit [STEP s]` ... `NEXT [var]`
* `REPEAT` ... `UNTIL cond`
* `DEF PROCname[(p1, p2, ...)]` ... `LOCAL v1, v2` ... `ENDPROC` (supports recursion up to 8 frames!)
* **`DEF FNname[(p1, p2, ...)]`** ... `= expr` — single-line (`DEF FNsq(X) = X*X`) or multi-line user functions returning numbers or strings (`DEF FNhi$(N) = "HI" + STR$(N)`), supporting nested calls (`FNadd(FNsq(3), FNsq(4))`) and recursion (`FNfact(6)`).
* **`ON expr GOTO / GOSUB / PROC ... [ELSE stmt]`** — 1-based computed jump/call (`ON X GOSUB 100, 200, 300 ELSE PRINT "OUT"`).
* **`ON ERROR GOTO line`** / **`ON ERROR stmt`** / **`ON ERROR OFF`** — traps runtime errors and `Escape` cleanly; inspect with **`REPORT`**, **`ERR`** (BBC error code, e.g. `18` = Division by zero, `15` = Subscript, `17` = Escape), and **`ERL`** (line number).
* `GOSUB line` / `RETURN`, `GOTO line`, `END`, `STOP`, `REM` / `'`
* `DATA ...`, `READ var[, ...]`, `RESTORE [line]`
* `PRINT` (with `;`, `,`, `'`, `~`, `TAB(x)`, `TAB(x,y)`, `SPC(n)`), `INPUT ["prompt",] var`, `CALL addr`

### Operators & Functions
* **Operators (precedence low → high):** `OR`, `EOR` → `AND` → `=`, `<>`, `<`, `>`, `<=`, `>=` → `+`, `-` → `*`, `/` *(FP)*, `DIV`, `MOD` *(int)* → `^` *(power)* → unary `-`, `+`, `NOT`, `?`, `!`, `$`, `( )`
* **Scientific & Math Functions:** `PI` (`3.141593`), `SQR(x)` (`-ve root` on $x < 0$), `INT(x)` *(floor toward $-\infty$: `INT(-2.3) = -3`)*, `ABS(x)`, `SGN(x)`, `SIN(rad)`, `COS(rad)`, `TAN(rad)`, `ATN(x)`, `ASN(x)`, `ACS(x)`, `RAD(deg)`, `DEG(rad)`, `LN(x)` *(natural log)*, `LOG(x)` *(base-10 log)*, `EXP(x)` ($e^x$), `RND(1)` *(float in `[0, 1)`)*, `RND(n)` *(integer `1..n`)*
* **System & Utility Functions:** `TIME` *(60 Hz VBLANK IRQ clock; writable via `TIME=0`!)*, `GET`, `INKEY(0)`, `POINT(x, y)`, `INSTR(a$, b$[, start])`, `LEN(s$)`, `ASC(s$)`, `VAL(s$)` *(parses full floating-point & scientific strings)*, `EVAL(s$)` *(evaluates numeric or string BASIC expressions dynamically!)*, `USR(addr)` *(calls 6502 machine code with `A=A%`, `X=X%`, `Y=Y%`, `C=C%` and returns `A + 256*X`)*, `ERR`, `ERL`, `COUNT`, `PAGE`, `TOP`, `LOMEM`, `HIMEM`, `POS`, `VPOS`, `MODE`, `TRUE` (`-1`), `FALSE` (`0`)
* **String Functions:** `CHR$(n)`, `STR$(x)` *(formats floats cleanly)*, `STRING$(n, s$)`, `LEFT$(s$, n)`, `RIGHT$(s$, n)`, `MID$(s$, p[, n])`, `GET$`, `INKEY$(0)`

### Authentic BBC Micro Screen Modes (`MODE 0` – `MODE 7`) & Fonts
All 8 authentic Acorn BBC Micro CRTC modes are built directly into the VIC/CRTC chip (`$490F = $80 | mode`) with the **authentic BBC MOS 1.20 8×8 font** (Modes 0–6, including the slashed `0`, flat-top `3`, and `£` at `$60`), the tall **Mullard SAA5050 Mode 7 Teletext font**, and the authentic **BBC Micro RGB palette** (`0=Black, 1=Red, 2=Green, 3=Yellow, 4=Blue, 5=Magenta, 6=Cyan, 7=White`, plus extended `8..15`):

| Mode | Text Grid | Graphics Resolution | Colors | Font & Style |
| :---: | :---: | :---: | :---: | :--- |
| **`MODE 0`** | `80 × 32` | `640 × 256` | 2-col | Ultra-sharp 80-col BBC 8×8 font + `640×256` graphics |
| **`MODE 1`** | `40 × 32` | `320 × 256` | Color | Classic BBC games/graphics mode (`320×256` + BBC 8×8 text) |
| **`MODE 2`** | `20 × 32` | `160 × 256` | Color | Wide chunky 20-col BBC arcade mode (`160×256` stretched 2×) |
| **`MODE 3`** | `80 × 25` | *Text only* | 2-col | Crisp 80-col BBC 8×8 text with 2-scanline inter-row gaps |
| **`MODE 4`** | `40 × 32` | `320 × 256` | 2-col | 40-col 2-color graphics mode (classic *Elite* mode) |
| **`MODE 5`** | `20 × 32` | `160 × 256` | Color | Wide 20-col graphics mode (`160×256` stretched 2×) |
| **`MODE 6`** | `40 × 25` | *Text only* | 2-col | 40-col BBC 8×8 text with 2-scanline inter-row gaps |
| **`MODE 7`** | `40 × 25` | *Teletext* | 8-col | **Boot default** — tall SAA5050 Mode 7 Teletext font |

* **Mixed Text + Graphics:** Just like a real BBC Micro, `PRINT` renders text directly onto graphics Modes `0, 1, 2, 4, 5` alongside `MOVE`, `DRAW`, and `PLOT`!
* **Coordinates & `ORIGIN`:** `(0, 0)` is at **bottom-left** (`X = 0..639` in Mode 0, `0..319` in Modes 1/4, `0..159` in Modes 2/5; `Y = 0..255`). Use **`ORIGIN x, y`** *(or `VDU 29, x; y;`)* to shift the coordinate origin anywhere on screen (applied to absolute `MOVE`/`DRAW`/`PLOT` and `POINT(x, y)`).
* **`CLS`** (clear active text window), **`CLG`** (clear graphics), **`COLOUR c`** (`0..15` FG, `128..143` BG), **`GCOL m, c`** (`m=0` plot, `m=4` EOR invert; `c=0..15` FG, `128..143` live BG recolor!).
* **`MOVE x, y`**, **`DRAW x, y`**, and **`PLOT k, x, y`**:
  * `k = 0` / `k = 4`: Relative / Absolute Move cursor
  * `k = 1` / `k = 5`: Relative / Absolute Draw line
  * `k = 65` / `k = 69`: Relative / Absolute single pixel
  * `k = 81` / `k = 85` / `k = 87`: **Filled Triangle** between the previous two graphics cursor positions and `(x, y)`!
  * `k = 97` / `101`: Filled rectangle from last graphics cursor to `(x, y)`
  * `k = 145` / `153`: Circle outline of radius `x` (`1..124`) centered at last graphics cursor!
* **Extended MOS VDU Bytecode (`VDU n1, n2, ...`, supporting `;` for 16-bit words):**
  * `VDU 4` / `VDU 5`: Switch between text at text cursor (`VDU 4`) and **transparent 8×8 text & UDGs plotted directly at the graphics cursor `(GX, GY)`** (`VDU 5`)!
  * `VDU 19, l, p, r, g, b`: **Palette remapping** — remaps logical color `l` (`0..15`) to physical BBC color `p` (`0..7`), or custom 24-bit RGB `(r, g, b)` when `p >= 16`! Reset to BBC defaults on `MODE n`.
  * `VDU 23, ch, b0..b7`: **User-Defined Graphics (UDGs)** for `ch = 128..255` (written directly to VIC `$4C00–$4FFF`, usable with `PRINT CHR$(ch)` in both `VDU 4` and `VDU 5`!). `VDU 23, 1, 0;0;0;0;` hides the hardware text cursor and `VDU 23, 1, 1;0;0;0;` restores it.
  * `VDU 24, x1; y1; x2; y2;`: **Graphics clipping viewport** (clips all pixels, lines, triangles, and circles to `[x1..x2, y1..y2]`).
  * `VDU 26`: Reset graphics viewport, text window, `ORIGIN 0,0`, and `VDU 4` to mode defaults.
  * `VDU 28, l, b, r, t`: **Text window** (restricts `PRINT`, cursor wrap, scrolling, `CLS`, and `TAB(x, y)` to columns `l..r`, rows `t..b`).
  * `VDU 29, x; y;`: Set graphics `ORIGIN x, y`.
  * `VDU 30` / `VDU 31, x, y`: Home cursor / `TAB(x, y)` relative to the active text window.
* **`SOUND ch, amp, pitch, dur` & `ENVELOPE n, t, pi1, pi2, pi3, pn1, pn2, pn3, aa, ad, as, ar, ala, ald`:**
  * `ch`: `0` = Noise (SID V3), `1` = Pulse (SID V1), `2` = Sawtooth (SID V2), `3` = Triangle (SID V3)
  * `amp`: `-15..-1` (direct volume `15..1`), OR **`1..4`** to trigger **`ENVELOPE 1..4`**!
  * `ENVELOPE` maps `aa/ad/ald/ar` onto the MOS 6581 SID's hardware Attack/Decay/Sustain/Release registers and sweeps pitch across 3 programmable phases (`pi1/pn1`, `pi2/pn2`, `pi3/pn3`) at step period `t` frames!
  * `pitch`: `0..255` (4 units per semitone; `52` ≈ C3, `100` ≈ C4, `148` ≈ C5)
  * `dur`: duration in 1/20th sec (`0` = sustain without blocking)

### Built-In Inline 6502 Assembler (`[ ... ]` & `OPT`)
Just like the real Acorn BBC Micro, BBC BASIC II includes a full **6502 assembler** built directly into the interpreter:
* **Enter / exit assembly:** `[` enters assembler mode (single-line `[LDA #65:JSR &FFEE:RTS]` or multi-line `[` ... `]` inside `FOR pass%=0 TO 2 STEP 2` two-pass loops!).
* **Program counter:** Resident integer variable **`P%`** holds the current assembly address (typically allocated via `DIM code% 64 : P% = code%`).
* **Complete NMOS 6502 instruction set:** All **56 official 6502 mnemonics** and **151 opcodes** across all 13 addressing modes (Implied, Accumulator `ASL A`, Immediate `#expr`, Zero-Page, ZP,X / ZP,Y, Absolute, Abs,X / Abs,Y, Indirect `JMP (vec)`, Indexed Indirect `(zp,X)`, Indirect Indexed `(zp),Y`, and Relative branches).
* **Labels, directives & comments:**
  * `.label` defines a BASIC integer variable set to the current `P%`.
  * **`OPT n`**: bit 0 = print assembled hex listing (`OPT 1` / `OPT 3`), bit 1 = enable Pass-2 undefined-label & branch-range error checks (`OPT 2` / `OPT 3`).
  * **`EQUB expr`**, **`EQUW expr`**, **`EQUS "text"`**: emit raw bytes, 16-bit little-endian words, or ASCII strings directly into memory.
  * `\` and `;` start assembler comments; expressions can use any BASIC variable, constant, `&hex`, or function!
* **Calling assembled code:** `CALL addr` or `R% = USR(addr)` (preloads 6502 `A=A%`, `X=X%`, `Y=Y%`, `C=C%` and returns `A + 256*X`).

### Sequential Tape File Channels (`tape.py`)
Read and write structured data files (up to 255 bytes per file) directly to the Virtual Datasette (`tapes/default.tap`):
* **`F = OPENOUT("NAME")`**: Opens sequential output buffer on channel `1`.
* **`BPUT#F, byte`**: Writes a single raw byte (`0..255`).
* **`PRINT#F, expr[, expr...]`**: Writes CR-delimited strings and/or FP32 numbers.
* **`CLOSE#F`** *(or `CLOSE#0`)*: Flushes an `OPENOUT` buffer to `tape.py` as a `DATA` (`$03`) file and closes the channel.
* **`F = OPENIN("NAME")`**: Loads `"NAME"` from `tape.py` into the channel buffer and returns `1` (or `0` if not found / name mismatch).
* **`BGET#F`**: Reads and returns the next byte (`0..255`).
* **`INPUT#F, var[, var...]`**: Reads CR-delimited strings, floats, integers, or array elements.
* **`EOF#F`**: Returns `TRUE` (`-1`) at end-of-file, else `FALSE` (`0`).
* **`EXT#F`**: Returns the current file length in bytes.
* **`PTR#F`** / **`PTR#F = pos`**: Reads or seeks the current byte cursor position (`0..255`).

---

## 4. Example Programs

### Inline 6502 Two-Pass Assembler (Prints via MOS `OSWRCH`)
```basic
10 DIM code% 64
20 FOR pass%=0 TO 2 STEP 2
30   P%=code%
40   [ OPT pass%+1
50     LDX #0
60   .loop
70     LDA msg,X
80     BEQ done
90     JSR &FFEE
100    INX
110    BNE loop
120  .done
130    RTS
140  .msg
150    EQUS "HELLO 6502!"
160    EQUB 13, 10, 0
170  ]
180 NEXT pass%
190 CALL code%
```

### Filled Triangle, UDG, Graphics Text (`VDU 5`) & `ENVELOPE`
```basic
10 MODE 1 : CLG
20 ORIGIN 160, 128
30 GCOL 0, 3 : MOVE -60, -40 : MOVE 60, -40 : PLOT 85, 0, 60
40 VDU 23, 224, 24, 60, 126, 255, 126, 60, 24, 0
50 GCOL 0, 1 : VDU 5 : MOVE -24, -10 : PRINT CHR$(224);" BBC ";CHR$(224) : VDU 4
60 ENVELOPE 1, 1, 4, -2, 0, 4, 4, 0, 126, -10, 0, -10, 120, 80
70 SOUND 1, 1, 80, 10
```

### Save & Read High Scores via Sequential Tape Channels
```basic
10 F=OPENOUT("SCORES")
20 PRINT#F, "ACE", 12500, 3.14159
30 CLOSE#F
40 F=OPENIN("SCORES")
50 IF F=0 THEN PRINT "Not found" : END
60 INPUT#F, N$, S%, X
70 PRINT N$;" scored ";S%;" (x=";X;")"
80 CLOSE#F
```

### Save & Reload a Graphics Program on Virtual Tape
```basic
10 MODE 1 : CLG
20 FOR I%=1 TO 15
30   GCOL 0, I%
40   MOVE I%*18, 20 : PLOT 97, I%*18+14, 20+I%*10
50   SOUND 1, -12, 48+I%*4, 2
60 NEXT I%
SAVE "BARS"
*CAT
NEW
CHAIN "BARS"
```

### Rebuilding the ROM
```powershell
java -jar C:\Users\gmeth\DeveloperTools\KickAssembler\KickAss.jar roms\bbc_basic.asm -odir roms
```
Then press **F6 (`Reset → Hard Reset / Reload ROM`)** to reload `roms/bbc_basic.bin` live!
