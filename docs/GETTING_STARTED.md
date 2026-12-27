# be6502 Getting Started Guide

Quick user reference for the **Ben Eater 6502 Computer Emulator** (PC Python / Pygame) running the KickAssembler-built 32 KB System ROM ([`roms/ar_basic.bin`](../roms/ar_basic.bin)).

---

## 1. Setup & Running the Emulator (PC / Pygame)

Requirements: **Python 3.9+** and the packages listed in [`requirements.txt`](../requirements.txt) (`pygame>=2.6.0`, `numpy>=1.26.0`). All emulator hardware modules live in [`Hardware/`](../Hardware/), with [`main.py`](../main.py) in the root folder as the entry point.

### First-Time Setup with a Python Virtual Environment (`venv`)

#### Windows (PowerShell)
```powershell
cd be6502
python -m venv venv
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt
python main.py
```
* If PowerShell blocks script execution on `Activate.ps1`, run once:
  `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`
* If using **Command Prompt (`cmd.exe`)** instead of PowerShell, activate with:
  `venv\Scripts\activate.bat`

#### Linux (bash / zsh)
```bash
cd be6502
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
python main.py
```
* On Debian / Ubuntu / Mint, if `venv` or the `ROM → Load Custom ROM...` file dialog is missing, install:
  `sudo apt update && sudo apt install python3-venv python3-tk`

#### Subsequent Launches & Exiting `venv`
* Each time you open a new terminal in `be6502/`, activate the environment (`.\venv\Scripts\Activate.ps1` on Windows or `source venv/bin/activate` on Linux) and run:
  ```bash
  python main.py
  ```
  *(You can also run `python -m Hardware` from inside `be6502/`.)*
* Type `deactivate` when finished to exit the virtual environment.

Optional CLI flags: `--rom <path>`, `--stage <1..4>`, `--hz <clock_hz|0|-1>`, `--scale <int>`, `--no-vic`, `--no-sid`, `--no-lcd`, `--lcd-size <1602|2004|4002|1604|2002|0802>`, `--lcd-color <Green|Blue|Orange>`, `--lcd-mode <8bit|4bit>`, `--no-leds`, `--led-port <B|A|Both>`, `--led-color <Red|Green|Blue|Yellow|Orange|White>`, `--always-on-top`, `--no-caps-lock`, `--trace`, `--headless`.

### Four Pygame Windows (Unified Workstation Layout)
1. **VIC Video Display (Window 1 — borderless, draggable & resizable):** 40×25 16-color C64-style screen (Mode 0 default; 29×19 2× zoom in Mode 1), **`320 × 200` 16-color Hi-Res Bitmap Mode** (`VIC_CTRL` bit 6, used by BBC Logo), **all 8 Acorn BBC Micro CRTC Modes `0–7`** (`$490F`, used by BBC BASIC II), custom charset RAM, and 8 hardware sprites. Drag any edge or corner along the permanent pixel border (`16 px` default) to resize with the aspect ratio locked; click and drag anywhere inside the screen to move; double-click the border to snap to the nearest integer size.
2. **Serial Console (Window 2 — main window with menu bar):** 80-column VT100/ANSI terminal connected to the emulated W65C51N ACIA UART, automatically sized vertically to match `Screen + LCD/LEDs`. Dragging the Serial Console moves all other emulator windows along with it by the same `(dx, dy)` pixels! Top menu bar:
   * **`ROM`** → **Load Custom ROM...** (native file picker; remembers the last ROM used across restarts in `.be6502_state.json`).
   * **`Reset`** → **Soft Reset (F5)** or **Hard Reset / Reload ROM (F6)** (re-reads the active `.bin` ROM from disk—the file is never kept open or locked while running, so you can rebuild your ROM and hit Hard Reset to reload it live!).
   * **`View`** → **`[x] Screen`**, **`[x] LCD`**, **`[x] LEDs`** checkboxes, **`[ ] Always On Top`**, **`[ ] Step by Integer Scale`**, **`Screen Border: 16 px`** (cycles `8/16/24/32 px`), **`Snap to Integer Size`**, and **`Reset Defaults`** (snaps all 4 windows edge-to-edge into one seamless centered workstation on your active monitor, excluding the taskbar). All settings persist in `.be6502_state.json`.
   * **`Speed`** → Select CPU clock frequency across 3 Fast (**`4 MHz`**, **`2 MHz`**, **`1 MHz`**), 3 Med (**`100 kHz`**, **`10 kHz`**, **`1 kHz`**), 3 Slow (**`100 Hz`**, **`10 Hz`**, **`1 Hz`** — ideal for watching VIA LEDs blink!), and **`0 Hz (Halt / Step)`** (persisted in `.be6502_state.json`).
   * **`Step`** (button at the end of the menu bar) → Enabled when Speed is **`0 Hz`**; executes one 65C02 instruction per click, immediately refreshing VIC, LCD, LEDs, and showing `HALTED PC=$XXXX` in the status bar.
3. **HD44780 Character LCD (Window 3 — borderless, draggable):** Realistic 5×8 dot-matrix LCD with its own interactive bar for **Size** (`1602`, `2004`, `4002`, `1604`, `2002`, `0802`), **Color** (`Green`, `Blue`, `Orange`), **`8-BIT` / `4-BIT`** wiring toggle (8-bit: `PB0–PB7` + `PA7=E, PA6=RW, PA5=RS`; 4-bit PORTB-only: `PB0–PB3=D4–D7, PB4=RS, PB5=RW, PB6=E`, freeing all of `PORTA`), and **Hide / Show** (collapses to just the bar). Drag anywhere outside the buttons to move.
4. **VIA Breadboard LEDs (Window 4 — borderless, draggable):** Automatically matches the LCD window's height; displays 8 or 16 glowing 5mm LEDs connected to VIA output pins (`PORTB & DDRB` / `PORTA & DDRA`), defaulting to **Port B**. Top menu bar provides **Port** (`Port B`, `Port A`, or `Both` — displays **PORT A** on the left and **PORT B** on the right separated by a 1/2-LED gap with `PORT A` / `PORT B` labels above), **Color** (`Red`, `Green`, `Blue`, `Yellow`, `Orange`, `White`), and **Hide / Show**. LEDs are ordered **bit 7 → bit 0** left-to-right so setting bit 0 (`$01`) lights the rightmost LED. Drag anywhere outside the menu buttons to reposition; all View, LCD, LED options and window positions persist automatically in `.be6502_state.json`.

* **Keyboard Input:** Click **either** window to type — keystrokes go directly into the emulated ACIA RX buffer.
* **Auto Caps Lock (Windows):** Caps Lock switches **ON** automatically on startup (for Microsoft BASIC keywords) and switches **OFF** on exit (configure via `AUTO_CAPS_LOCK` in `Hardware/config.py` or `--no-caps-lock`).
* **Hotkeys:**
  * **`F5`** — Soft Reset (preserves VIC custom charset RAM `$4C00–$4FFF`, silences SID)
  * **`F6`** — Hard Reset (reloads the ROM `.bin` file from disk, clears RAM, reloads ROM charset, resets VIC/SID & CPU)
  * **`F9`** — Trigger **NMI Freeze** into Action Replay Monitor (type `G` to resume)
  * **`Ctrl+V`** / **`Shift+Insert`** — Paste clipboard text (great for pasting BASIC programs or Intel HEX files)
  * **`Ctrl+C`** — Sends Break (`$03`) to stop a running BASIC program

---

## 2. Memory Map Overview

*(See [`MEMORY_MAP.md`](./MEMORY_MAP.md) for the full byte-by-byte Hex & Decimal manual.)*

| Address Range | Size | Hardware / Use | Notes |
| :--- | :--- | :--- | :--- |
| `$0000–$00FF` | 256 B | **Zero Page** | `$00–$DE` BASIC, `$DF–$EE` BASIC Ext/Inline Asm, `$EF` BASIC `Z14`, `$F0–$F7` Monitor, `$F8–$FF` KERNAL |
| `$0100–$01FF` | 256 B | **6502 Stack** | Hardware stack |
| `$0200–$02FF` | 256 B | **Page 2 Workspace** | Input buffer, Monitor regs/step/BP, KERNAL VIC/RNG/Tape params & ZP backups |
| `$0300–$3FFF` | 15,616 B | **User RAM / BASIC** | Fixed 16 KB top (`$4000`), `15615 BYTES FREE` |
| `$4000–$47FF` | 2 KB | **VIC Screen & Color** | `$4000` Screen RAM (40×25), `$4400` Color RAM |
| `$4800–$48FF` | 256 B | **MOS 6581/8580 SID** | Replica C64 SID sound chip (`$4800–$481F`) — exact Ben Eater SID address! |
| `$4900–$4984` | 133 B | **VIC Regs & Sprites** | `$4900` Control/Regs, `$490F` BBC Modes, `$4910` 16×RGB Palette, `$4940` 8 Sprites, `$4980–$4984` VDU 5/28 |
| `$4C00–$4FFF` | 1 KB | **VIC Custom Charset** | 128 editable 8×8 glyphs (`$80–$FF`, preserved across soft reset) |
| `$5000–$5FFF` | 4 KB | **6551 ACIA (UART)** | Mirrored every 4 bytes: `$5000` Data, `$5001` Status, `$5002` Cmd, `$5003` Ctrl |
| `$6000–$7FFF` | 8 KB | **6522 VIA** | Mirrored every 16 bytes: Ports/DDR, T1/T2, SR/ACR/PCR/IFR/IER, LCD & Virtual Datasette |
| `$8000–$A005` | ~8.2 KB | **Microsoft BASIC** | `asm/msbasic.asm` — instant fixed-16 KB boot (clears screen before header) |
| `$A100–$B19F` | ~4.2 KB | **BASIC Extensions** | `asm/basic_ext.asm` — `$hex`/`%bin`, converters, `CALL`, `[asm]`, VIC/Sprite/`OLD`/`KEY`/`SOUND`/`MUTE` |
| `$B1A0–$B834` | ~1.6 KB | **ROM App Bank 1** | `asm/rom_apps_b1.asm` — Hidden utilities (`CHEDIT` `$B23D`, `DIAG` `$B543`) |
| `$C000–$DBAF` | ~7.1 KB | **Action Replay Monitor** | `asm/ar_monitor.asm` + `opcode_tables.asm` — Monitor, Debugger (`Z`/`P`), Intel HEX (`I`), CRC (`K`) |
| `$E000–$E760` | ~1.9 KB | **be6502 KERNAL** | `asm/kernal.asm` — Serial, LCD, Datasette, BASIC tape, VIC & Math helpers |
| `$E761–$F6CC` | ~3.9 KB | **ROM App Bank 2** | `asm/rom_apps_b2.asm` — Hidden games w/ SID SFX (`LIFE`, `SNAKE`, `INVADERS`, `TETRIS`) |
| `$FFAE–$FFF5` | 72 B | **KERNAL Jump Table** | 24 fixed `JMP` entry points (`$FFAE–$FFBF` VIC/Math + `$FFC0–$FFF5` original) |
| `$FFFA–$FFFF` | 6 B | **6502 Vectors** | `NMI=$C065`, `RESET=$C000`, `IRQ/BRK=$C0A3` |

---

## 3. Action Replay Monitor Commands

Commands are case-insensitive. Type `?` for help.

| Command | Description | Example |
| :--- | :--- | :--- |
| **`?`** | Show command help | `?` |
| **`B`** | Clear screen & boot Microsoft BASIC (`$8000`) | `B` |
| **`R [reg val]`** | View registers (`PC A X Y SP NV-BDIZC`) or edit (`PC`, `A`, `X`, `Y`, `SP`, `P`) | `R` / `R A 42` / `R PC 0300` |
| **`M [start] [end]`** | Hex + ASCII memory dump (repeat `M` to continue) | `M 0300 033F` |
| **`: addr data...`** *(or `>`)* | Write hex bytes and/or `"ASCII"` strings | `: 0300 A9 41 20 D2 FF 60` |
| **`D [start] [end]`** | Disassemble W65C02S + Rockwell instructions | `D 0300 0310` |
| **`A addr [instr]`** | Continuous overtype W65C02S assembler (blank Enter exits) | `A 0300 LDA #$41` |
| **`G [addr]`** | Execute at `addr` (or omit `addr` to resume after `BRK`/`NMI`/`MON`) | `G 0300` / `G` |
| **`Z [addr]`** | **Single-step debugger:** executes 1 instruction, shows regs & next disassembly (auto-steps over ROM/KERNAL `JSR` calls!) | `Z 0300`<br>`Z` |
| **`P [addr]`** | **RAM Breakpoint:** set breakpoint in `$0000–$3FFF` (omit `addr` to clear) | `P 0307`<br>`P` |
| **`I`** | **Intel HEX Loader:** paste `:LLAAAATTDD...CC` records until `:00000001FF` (with checksum verification) | `I` *(then `Ctrl+V`)* |
| **`K start end`** | **CRC-16-CCITT Checksum** over inclusive memory range | `K 8000 FFFF` |
| **`F start end val`** | Fill memory range with byte `val` | `F 0400 04FF 00` |
| **`T start end dest`** | Transfer/copy memory range (overlap-safe) | `T 0300 031F 0500` |
| **`C start end dest`** | Compare two memory ranges | `C 0300 031F 0500` |
| **`H start end pat...`** | Hunt for hex bytes or `"ASCII"` string (up to 12 bytes) | `H 8000 A000 "BASIC"` |
| **`S start end [name]`** | Save memory range to virtual Datasette tape | `S 0300 03FF "DEMO"` |
| **`L [addr]`** | Load from virtual tape (optional override address) | `L` / `L 0500` |
| **`V [addr]`** | Verify virtual tape contents against RAM | `V` |

---

## 4. Microsoft BASIC & Programmer / VIC Extensions

Type `B` at the `.` prompt — clears the screen and boots straight to `15615 BYTES FREE` and `OK`. Type `MON` or `EXIT` to clear the screen and return to the Monitor (type `G` to resume BASIC).

### Native Hex/Binary & Converters
```basic
PRINT $FF, $4C00, %10101010
>$ 19456               ' Prints $4C00
<$ "CAFE"              ' Prints 51966
>% 170                 ' Prints %10101010
<% 10101010            ' Prints 170
```

### New VIC Graphics, Sprite & Game Statements
| Command / Function | Description | Example |
| :--- | :--- | :--- |
| **`CLS`** | Clear both VIC screen and Serial Console | `CLS` |
| **`COLOR fg[, bg[, border]]`** | Set VIC foreground, optional background & border colors (`0..15`) | `COLOR 7, 0, 6` |
| **`LOCATE col, row`** | Position VIC text cursor (`0..39`, `0..24`) | `LOCATE 10, 5: PRINT "HI!"` |
| **`PLOT col, row, ch[, col]`** | Fast direct plot to VIC Screen/Color RAM (`$4000`/`$4400`) | `PLOT 20, 12, $03, 10` |
| **`SPRITE id, x, y, ch, col[, flags]`** | Configure hardware sprite `0..7` (`flags` default `1`=on; `3`=2×; `0`=off) | `SPRITE 0, 140, 90, 1, 7, 3` |
| **`MODE n`** | `MODE 0` = 40×25 (slim border), `MODE 1` = 29×19 (2× zoom) | `MODE 0` |
| **`VSYNC`** | Wait for next 60 Hz VIC VBLANK frame | `VSYNC` |
| **`KEY`** *(expression)* | Non-blocking ACIA key code (`0` if none pressed, else ASCII `1..127`) | `K = KEY : IF K = 81 THEN END` |
| **`OLD`** | Recover a BASIC program after an accidental `NEW` | `NEW : OLD : LIST` |
| **`SOUND v, f[, dur[, w]]`** | Play note on MOS 6581 SID voice `1..3`, 16-bit freq `f` (`7382` = 440 Hz A4; `0`=off), optional duration (60 Hz frames; `0`=hold), optional wave (`1`=Tri, `2`=Saw, `3`=Pulse, `4`=Noise) | `SOUND 1, 7382, 20, 3` |
| **`MUTE`** | Immediately silence all 3 MOS 6581 SID voices (`$4800–$4818`) | `MUTE` |
| **`CALL addr`** | Call 65C02 machine-code subroutine (`JSR` / returns on `RTS`) | `CALL $2000` |
| **`MON` / `EXIT`** | Clear screen and drop into Action Replay Monitor (`G` resumes) | `MON` |
| **`[ ... ]`** | BBC-style two-pass inline W65C02S assembler (uses variable `P`, `OPT`) | `[ OPT 3 : LDA #$41 : JSR $FFD2 : RTS ]` |
| **`SAVE` / `LOAD`** | Save / load BASIC programs on the Virtual Datasette (`tapes/`) | `SAVE "DEMO"` / `LOAD "DEMO"` |

---

## 5. Hidden ROM Easter Eggs (No Boot Menu!)

Six complete 65C02 games and utilities are hidden inside the 32 KB ROM. There is intentionally no boot menu — anyone who reads the docs can launch them directly from **BASIC** by typing the secret keyword, or from the **Monitor** with `G <addr>` (or BASIC `CALL $<addr>`). All six preserve your VIC settings and return cleanly when you press `Q`!

| Easter Egg | BASIC Keyword | Monitor `G` Addr | Description & Controls |
| :--- | :--- | :---: | :--- |
| **Conway's Game of Life (40×25)** | `LIFE` | **`G E88D`** | Full 40×25 toroidal cellular automaton with custom rounded cells (newborn green, surviving cyan). **`R`** random soup, **`G`** gliders, **`P`** R-Pentomino, **`SPACE`** pause, **`S`** step, **`Q`** quit. |
| **Snake** | `SNAKE` | **`G EBA4`** | 40×25 16-color arcade Snake with SID sound effects, growing tail & speed progression. **`WASD`** or **Arrow keys** steer, **`R`** restart, **`Q`** quit. |
| **Space Invaders** | `INVADERS` | **`G EE3A`** | 4×8 animated marching aliens in 4 C64 colors, 4 destructible green bunkers, SID laser/explosion/bass-march SFX, waves & lives. **`A`/`D`** or **Left/Right** move, **`SPACE`/`W`** fire, **`R`** restart, **`Q`** quit. |
| **Tetris** | `TETRIS` | **`G F226`** | 10×20 colorful C64 well, all 7 tetrominoes with rotation, line clearing, SID SFX, score & speed-up. **`A`/`D`** move, **`W`** rotate, **`S`** soft drop, **`SPACE`** hard drop, **`R`** restart, **`Q`** quit. |
| **8×8 Charset & Sprite Editor** | `CHEDIT` | **`G B23D`** | Visual pixel editor for VIC Custom Charset RAM (`$4C00–$4FFF`, glyphs `$80–$FF`) with live 1× and 2× hardware sprite preview! **`WASD`/Arrows** move, **`SPACE`** toggle pixel, **`[`/`]`** prev/next glyph, **`I`** invert, **`C`** clear, **`E`** export `: 4Cxx ...` bytes to Serial Console, **`Q`** quit (edits persist across soft reset!). |
| **Hardware Diagnostics** | `DIAG` | **`G B543`** | Self-test & VIC/SID showcase: non-destructive 16 KB RAM test (`$0300–$3EFF`), live 32 KB ROM CRC-16, VIA Timer 1 check, **MOS 6581 SID `$4800` triad & check**, 16-color palette bar, all 256 hybrid glyphs, and 8 animated sprites. Press **any key** to exit. |

---

## 6. KERNAL Jump Table (`$FFAE–$FFF5`)

All routines auto-save/restore Zero Page `$F8–$FF`. Import [`asm/be6502_kernal.asm`](../asm/be6502_kernal.asm) in KickAssembler for all constants and macros.

| Address | Routine | Calling Convention |
| :--- | :--- | :--- |
| **`$FFAE`** | `KRN_VIC_CLS` | Clear VIC screen (`$4907 = $01`) & home cursor |
| **`$FFB1`** | `KRN_VIC_PLOT` | Plot char `A`, color `Y` at `(col=X, row=K_VIC_ROW $02BC)` |
| **`$FFB4`** | `KRN_VIC_SPRITE` | Configure sprite `X` (`0–7`) from `$02B6–$02BB` |
| **`$FFB7`** | `KRN_VIC_VSYNC` | Wait for next VIC VBLANK frame (`$4904` advance) |
| **`$FFBA`** | `KRN_RAND16` | 16-bit Galois LFSR PRNG → random byte in `A` |
| **`$FFBD`** | `KRN_CRC16` | CRC-16-CCITT over `[K_START..K_END]` → `A` (lo), `X` (hi) |
| **`$FFC0`** | `KRN_LCD_INIT` | Initialize 16×2 HD44780 LCD |
| **`$FFC3`** | `KRN_LCD_CMD` | Send LCD command byte in `A` |
| **`$FFC6`** | `KRN_CHKKEY` | Non-blocking ACIA read: `C=1` + char in `A`, or `C=0` |
| **`$FFC9`** | `KRN_PUTSTR` | Print null-terminated string at `X` (lo) / `Y` (hi) to ACIA |
| **`$FFCC`** | `KRN_PUTHEX` | Print `A` as two hex digits to ACIA |
| **`$FFCF`** | `KRN_CHRIN` | Blocking read char from ACIA → `A` |
| **`$FFD2`** | `KRN_CHROUT` | Write char in `A` to ACIA (mirrors to VIC if enabled) |
| **`$FFD5`** | `KRN_TAPE_LOAD` | Load from virtual tape (`$02C0–$02DF` params; `C=1` on error) |
| **`$FFD8`** | `KRN_TAPE_SAVE` | Save `[K_START..K_END]` + `K_NAME` to virtual tape |
| **`$FFDB`** | `KRN_TAPE_VERIFY` | Verify virtual tape against RAM (`C=1` on error) |
| **`$FFDE`** | `KRN_PUTCRLF` | Print `CR` + `LF` to ACIA |
| **`$FFE1`** | `KRN_LCD_PUTCH` | Write ASCII char in `A` to LCD |
| **`$FFE4`** | `KRN_LCD_PUTSTR` | Print null-terminated string at `X` (lo) / `Y` (hi) to LCD |
| **`$FFE7`** | `KRN_LCD_CLEAR` | Clear LCD and home cursor |
| **`$FFEA`** | `KRN_LCD_GOTO` | Set LCD cursor: `X` = col (`0–15`), `Y` = row (`0–1`) |
| **`$FFED`** | `KRN_BASIC_LOAD` | Microsoft BASIC `LOAD` handler |
| **`$FFF0`** | `KRN_BASIC_SAVE` | Microsoft BASIC `SAVE` handler |
| **`$FFF3`** | `KRN_MONITOR` | Warm entry to Action Replay Monitor |

---

## 7. Rebuilding the System ROM (KickAssembler v5.25)

After editing any `.asm` file in `asm/`, rebuild [`roms/ar_basic.bin`](../roms/ar_basic.bin) with:

```powershell
python -B roms/build_ar_rom.py
```

This runs KickAssembler v5.25 on `asm/ar_basic.asm`, verifies all 8 compile-time `.assert` guards, and writes the 32,768-byte `roms/ar_basic.bin`.

---

## 8. Standalone BBC BASIC II + MOS & BBC Logo ROMs (`roms/`)

You can switch ROMs live via **`ROM → Load Custom ROM...`** (or `--rom <path>`):
* **`roms/bbc_basic.bin`** — Standalone **Acorn-Compatible MOS 1.20 + Complete Tokenized Floating-Point BBC BASIC II** ROM (118 tokens with Acorn `.` shortcuts, FP32 scientific math, `DIM` arrays, `DEF FN`/`DEF PROC`, `ON ERROR`, built-in inline 6502 assembler `[ ... ]`/`OPT`, authentic `MODE 0–7` CRTC & fonts, `ORIGIN`, `PLOT 85` filled triangles, `VDU 4/5/19/23/24/26/28/29`, 6581 SID `SOUND` + `ENVELOPE 1..4`, 60 Hz VBLANK `TIME`, and Virtual Datasette `SAVE`/`LOAD`/`CHAIN`/`*CAT`/`*VERIFY` + sequential file channels `OPENIN`/`OPENOUT`/`BGET#`/`BPUT#`/`PRINT#`/`INPUT#`/`EOF#`/`EXT#`/`PTR#`/`CLOSE#`). See [`BBC_BASIC_GUIDE.md`](./BBC_BASIC_GUIDE.md).
* **`roms/bbc_logo.bin`** — Standalone **BBC Logo** ROM featuring true **`320 × 200` 16-color Hi-Res turtle graphics**, a directional hardware turtle sprite, recursive `TO ... END` procedures, SID sound, and live LCD telemetry. See [`BBC_LOGO_GUIDE.md`](./BBC_LOGO_GUIDE.md).
