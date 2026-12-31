# be6502 — Ben Eater 6502 Computer Emulator (PC Python / Pygame)

A modular, cycle-accurate **Ben Eater 6502 (W65C02S)** computer emulator written in **PC Python 3 + Pygame 2.x** (unified 4-window SDL2 workstation), paired with three standalone **32 KB ROMs** built 100% from native **KickAssembler v5.25** sources (`ar_basic.bin`, `bbc_basic.bin`, and `bbc_logo.bin`).

* **Hardware Layer (`main.py` + `Hardware/*.py`):** Emulated W65C02S CPU, memory, bus, four synchronized Pygame SDL2 windows (resizable VIC/CRTC Video Display, VT100 Serial Console, HD44780 Character LCD, and VIA Breadboard LEDs), Pygame keyboard → ACIA routing, MOS 6581/8580 SID audio, and Virtual Datasette (`Hardware/tape.py`).
* **Software Layer (`asm/*.asm` → `roms/ar_basic.bin` + `roms/bbc_basic.bin` + `roms/bbc_logo.bin`):** Default ROM packs Microsoft BASIC 6502 with VIC/Sprite/Game & inline-assembler extensions, an Action Replay–style 65C02 Monitor with single-step debugger/breakpoints/Intel HEX/CRC-16, a 24-entry KERNAL, and **6 hidden Easter-egg ROM apps** — plus full **Acorn MOS 1.20 + BBC BASIC II** and **BBC Logo** ROMs switchable live from the `ROM` menu.

---

## Quick Start

Requires **Python 3** with dependencies from [`requirements.txt`](./requirements.txt) (`pygame` and `numpy`). Using a virtual environment (`venv`) is recommended:

### Windows (PowerShell)
```powershell
python -m venv venv
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt
python main.py
```
*(In Command Prompt `cmd.exe`, activate with `venv\Scripts\activate.bat`.)*

### Linux / macOS
```bash
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
python main.py
```
*(See [`docs/GETTING_STARTED.md`](./docs/GETTING_STARTED.md) for troubleshooting, CLI flags, and full manuals.)*

Four Pygame windows open cleanly together as a **unified, gapless workstation** (click **`View → Reset Defaults`** at any time to re-snap all 4 windows centered on your current monitor, and drag the Serial Console title bar to move all 4 windows together!):
1. **VIC Video Display (borderless, draggable & resizable)** — Aspect-ratio-locked edge/corner resizing with a permanent pixel border (`8/16/24/32 px`, default `16 px`), 40×25 16-color C64-style text screen (Mode 0 default; 29×19 2× zoom in Mode 1), **true `320 × 200` 16-color Hi-Res Bitmap Mode** (`VIC_CTRL` bit 6), **all 8 Acorn BBC Micro CRTC Modes (`0–7`, `$490F`)** with authentic **BBC MOS 1.20 8×8** & **Mode 7 SAA5050 Teletext** fonts, `VDU 5` graphics text & `VDU 28` text windows (`$4980–$4984`), custom charset RAM (`$4C00–$4FFF`), and 8 hardware sprites.
2. **Serial Console (ACIA 6551 — main window)** — 80-column VT100/ANSI phosphor terminal automatically sized to match the combined height of Screen + LCD/LEDs, with a top menu bar (**`ROM`** custom `.bin` picker remembering last ROM used, **`Reset`** Soft / Hard Reset hot-reloading the unlocked ROM from disk (no need to close and reload emulator after editing/rebuilding rom just hard reset), **`View`** `Screen` / `LCD` / `LEDs` / `Always On Top` / `Step by Integer Scale` / `Screen Border` / `Snap to Integer Size` / `Reset Defaults`, **`Speed`** CPU clock selector with `4/2/1 MHz`, `100/10/1 kHz`, `100/10/1 Hz`, and `0 Hz` Halt, and a **`Step`** single-step button active at `0 Hz`) + bottom hotkey/LCD/PC status bar. Moving the Serial Console moves all other windows with it by the same `(dx, dy)` offset.
3. **HD44780 Character LCD (borderless, draggable)** — 5×8 dot-matrix LCD with bar for **Size** (`1602`/`2004`/`4002`/`1604`/`2002`/`0802`), **Color** (`Green`/`Blue`/`Orange`), **`8-BIT`/`4-BIT`** VIA wiring toggle (8-bit `PB+PA` or 4-bit `PORTB`-only `PB0–3=D4–7, PB4=RS, PB5=RW, PB6=E` freeing `PORTA`), and **Hide/Show** collapse.
4. **VIA Breadboard LEDs (borderless, draggable)** — Matches the LCD window's height automatically; displays 8 or 16 glowing 5mm LEDs wired to VIA **Port B** (default), **Port A**, or **Both** (**PORT A** on the left, **PORT B** on the right, separated by a 1/2-LED gap) in **bit 7 → 0** order (bit 0 = rightmost LED), with **Color** selector (`Red`/`Green`/`Blue`/`Yellow`/`Orange`/`White`) and **Hide/Show** collapse. All window positions, sizes & options persist in `.be6502_state.json`.
5. **MOS 6581/8580 SID Audio (`$4800–$481F`)** — Real-time 44.1 kHz 3-voice + filter C64 SID replica at Ben Eater's exact SID address.

* **Type in either window** to send input directly into the emulated W65C51N ACIA.
* **Auto Caps Lock (Windows):** Turns Caps Lock ON on start and OFF on exit (`--no-caps-lock` or `AUTO_CAPS_LOCK = False` to disable).
* **Hotkeys:** `F5` Soft Reset (keeps custom charset) · `F6` Hard Reset · `F9` NMI Freeze · `Ctrl+V` Paste · `Ctrl+C` BASIC Break.

---

## Emulated Hardware & Chips

| Chip / Peripheral | Address Range | Module | Description |
| :--- | :--- | :--- | :--- |
| **W65C02S CPU** | — | [`Hardware/cpu.py`](./Hardware/cpu.py) | Full W65C02S CMOS + Rockwell `RMB`/`SMB`/`BBR`/`BBS`, O(1) 256-entry dispatch, 1 MHz default pacing |
| **62256 SRAM** | `$0000–$3FFF` | [`Hardware/ram.py`](./Hardware/ram.py) | 16 KB static RAM (`15615 BYTES FREE` in BASIC) |
| **28C256 EEPROM** | `$8000–$FFFF` | [`Hardware/rom.py`](./Hardware/rom.py) | 32 KB ROM loaded from [`roms/ar_basic.bin`](./roms/ar_basic.bin) |
| **W65C51N ACIA** | `$5000–$5FFF` | [`Hardware/acia.py`](./Hardware/acia.py) | Reads Pygame keyboard queue (RX + RX IRQ) and renders to the Pygame Serial Console window (TX) |
| **W65C22S VIA** | `$6000–$7FFF` | [`Hardware/via.py`](./Hardware/via.py) | Ports A/B, Timers T1/T2, Shift Register, CA/CB handshaking, ACR latching, IRQ |
| **HD44780 Character LCD** | VIA `PB0–7` + `PA7/6/5` (or 4-bit `PB0–6`) | [`Hardware/lcd.py`](./Hardware/lcd.py), [`Hardware/lcd_window.py`](./Hardware/lcd_window.py) | 8-bit & 4-bit LCD rendered in a borderless 3rd Pygame window with Size (`1602/2004/4002/...`), Color (`Green/Blue/Orange`), `8-BIT`/`4-BIT`, and Hide/Show menu |
| **VIA Breadboard LEDs** | VIA `PORTB` (`$6000`) / `PORTA` (`$6001`) | [`Hardware/led_window.py`](./Hardware/led_window.py) | Borderless 4th Pygame window with 8 or 16 LEDs (`Port B`, `Port A`, or `Both` with Port A left / Port B right separated by a 1/2-LED gap), bit 7→0 order, and 6 LED colors |
| **VIC / CRTC Video** *(Optional)* | `$4000–$47FF`, `$4900–$4984`, `$4C00–$4FFF` | [`Hardware/vic.py`](./Hardware/vic.py), [`Hardware/pygame_display.py`](./Hardware/pygame_display.py), [`Hardware/charset.py`](./Hardware/charset.py) | 16-color video chip with hybrid 256-glyph ROM/RAM charset, 40×25 Mode 0, 29×19 Mode 1, **`320 × 200` 16-color Hi-Res Bitmap Mode** (`$490A–$490E`), **Acorn BBC Modes 0–7** (`$490F`, `$4980–$4984`), 8 hardware sprites, VBLANK IRQ, and serial mirroring (`--no-vic` unmaps) |
| **MOS 6581/8580 SID** *(Optional)* | `$4800–$48FF` (`$4800–$481F`) | [`Hardware/sid.py`](./Hardware/sid.py) | Replica C64 SID at Ben Eater's exact `$4800` address (3 voices, Tri/Saw/PWM/Noise, Ring Mod, Sync, ADSR, Resonant Filter, `OSC3`/`ENV3`, 44.1 kHz SDL2 audio; `--no-sid` unmaps) |
| **Virtual Datasette** *(Optional)* | VIA `PA0–3` + `CA1` | [`Hardware/tape.py`](./Hardware/tape.py) | Cycle-accurate `.tap` v1 pulse-width cassette drive stored in `tapes/` |

---

## LCD Arcade Games

These games use the existing VIC display, serial keyboard and a **4-bit
PORTB-wired 16×2 LCD**. Select `4-BIT` in the LCD window before starting.
Paste a monitor file into the Action Replay monitor; its final `G 030D`
starts the game. Each source also includes the default Microsoft BASIC
`10 CALL 781` loader at `$0301` for programs loaded into BASIC.

| Game | Source | Binary | Monitor paste | Controls | LCD |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Maze Chase | [ASM](./software/maze_chase.asm) | [BIN](./software/bin/maze_chase.bin) | [MON](./software/mon/maze_chase.mon) | WASD | Lives, dots left |
| Brick Breaker | [ASM](./software/brick_breaker.asm) | [BIN](./software/bin/brick_breaker.bin) | [MON](./software/mon/brick_breaker.mon) | A/D | Lives, bricks broken |
| Asteroid Run | [ASM](./software/asteroid_run.asm) | [BIN](./software/bin/asteroid_run.bin) | [MON](./software/mon/asteroid_run.mon) | A/D, Space | Lives, hits |
| Checkers | [ASM](./software/checkers.asm) | [BIN](./software/bin/checkers.bin) | [MON](./software/mon/checkers.mon) | WASD, Space select, C cancel | Human/CPU pieces |
| Reversi | [ASM](./software/reversi.asm) | [BIN](./software/bin/reversi.bin) | [MON](./software/mon/reversi.mon) | WASD, Space place | Human/CPU pieces |
| River Dash | [ASM](./software/river_dash.asm) | [BIN](./software/bin/river_dash.bin) | [MON](./software/mon/river_dash.mon) | WASD | Lives, crossings |
| Sonar Search | [ASM](./software/sonar_search.asm) | [BIN](./software/bin/sonar_search.bin) | [MON](./software/mon/sonar_search.mon) | WASD, F fire | Shots, target range |

All seven use `R` to restart and `Q` to exit. Maze Chase and Sonar Search are
turn-based; Brick Breaker, Asteroid Run and River Dash use the VIC frame clock.
Checkers enforces captures and chains; repetition draws are not modeled.
Shared hardware support is in [`game_lcd_hw.asm`](./software/game_lcd_hw.asm).

### Building software

From the `software` folder, run `python build -f checkers.asm` (the `.asm`
extension is optional), or `python build -a` to try every `.asm` file.
The latter reports failures for shared includes as well as broken programs and
returns a nonzero exit code if any fail. Successful builds replace matching
files in `software/bin` and `software/mon`. Monitor loaders save the assembled
range to virtual tape using the binary filename without its extension; the
monitor retains at most 15 characters of the name. BASIC-stub programs then
run automatically; for other programs, consult the source for the entry point
and enter the appropriate `G` command separately. ROM images cannot normally
be loaded into ROM by pasting monitor commands.

Java and KickAssembler are required. Set `KICKASS_JAR` to the jar path if it
is not found automatically; `JAVA_EXE` can select a Java executable.

---

## Packed 32 KB System ROM (`roms/ar_basic.bin`, ~83% Full)

Built cleanly from native **KickAssembler v5.25** sources (`python -B roms/build_ar_rom.py`):

* **Microsoft BASIC 6502 (`$8000–$A005`, [`asm/msbasic.asm`](./asm/msbasic.asm)):** Instant fixed-16 KB boot (clears screen before printing header), relocated `Z14 = $EF`, symbolic KERNAL & BASIC Extension hooks.
* **BASIC Extensions (`$A100–$B19F`, [`asm/basic_ext.asm`](./asm/basic_ext.asm)):**
  * `$hex` & `%bin` literals, `>$`/`<$`/`>%`/`<%` converters, `CALL addr`, `MON`/`EXIT` (clears screen & resumes via `G`), BBC-style two-pass `[ ... ]` inline W65C02S assembler, and `SAVE`/`LOAD`.
  * **VIC, SID & Game Commands:** `CLS`, `COLOR fg[, bg[, border]]`, `LOCATE x, y`, `PLOT x, y, ch[, col]`, `SPRITE id, x, y, ch, col[, flags]`, `MODE 0|1`, `VSYNC`, `OLD`, `KEY`, **`SOUND voice, freq[, dur[, wave]]`**, and **`MUTE`**.
* **Action Replay 65C02 Monitor (`$C000–$DBAF`, [`asm/ar_monitor.asm`](./asm/ar_monitor.asm)):**
  * `?`, `B`, `R`, `M`, `:`, `>`, `D`, continuous overtype `A`, `G`, `F`, `T`, `C`, `H`, tape `S`/`L`/`V`.
  * **Power-User Upgrades:** **`Z [addr]`** Single-Step Debugger (handles branches/jumps & auto-steps over ROM/KERNAL `JSR` calls), **`P [addr]`** RAM Breakpoint, **`I`** Intel HEX Loader, and **`K start end`** CRC-16 Checksum.
* **be6502 KERNAL (`$E000–$E760` + Jump Table `$FFAE–$FFF5`, [`asm/kernal.asm`](./asm/kernal.asm)):** 18 original entry points (`$FFC0–$FFF5`) plus 6 new VIC/Math entry points (`$FFAE–$FFBF`: `KRN_VIC_CLS`, `KRN_VIC_PLOT`, `KRN_VIC_SPRITE`, `KRN_VIC_VSYNC`, `KRN_RAND16`, `KRN_CRC16`).
* **6 Hidden ROM Easter Eggs** ([`asm/rom_apps_b1.asm`](./asm/rom_apps_b1.asm) & [`asm/rom_apps_b2.asm`](./asm/rom_apps_b2.asm)) — *No boot menu!* Launch from BASIC by keyword or from Monitor via `G <addr>`:
  * `LIFE` (`G E88D`) — 40×25 Toroidal Conway's Game of Life
  * `SNAKE` (`G EBA4`) — 40×25 16-Color Snake (with SID SFX)
  * `INVADERS` (`G EE3A`) — 40×25 Space Invaders (with SID laser/explosion/bass SFX)
  * `TETRIS` (`G F226`) — 40×25 C64 Tetris (with SID SFX)
  * `CHEDIT` (`G B23D`) — Interactive 8×8 VIC Custom Charset & Sprite Editor (`$4C00–$4FFF`)
  * `DIAG` (`G B543`) — Hardware Diagnostics & 256-Glyph / 8-Sprite / SID `$4800` Showcase

---

## Standalone Alternative ROMs (`roms/`)

Use **`ROM → Load Custom ROM...`** on the Serial Console menu bar (or `--rom <path>`) to swap ROMs live:
* **`roms/ar_basic.bin`** — Default 32 KB System ROM (MS BASIC + Action Replay Monitor + KERNAL + 6 Easter-egg apps).
* **`roms/bbc_basic.bin`** ([`roms/bbc_basic.asm`](./roms/bbc_basic.asm)) — Standalone 32 KB **Acorn-Compatible MOS 1.20 + Complete Tokenized Floating-Point BBC BASIC II** ROM (118 tokens with Acorn `.` shortcuts, FP32 scientific math `SIN`/`COS`/`TAN`/`ATN`/`ASN`/`ACS`/`SQR`/`LN`/`LOG`/`EXP`/`PI`/`^`, `DIM` arrays, `DEF FN`/`DEF PROC`, `ON ERROR`, built-in inline 6502 assembler `[ ... ]` & `OPT`, authentic `MODE 0–7` CRTC & fonts, `ORIGIN`, `PLOT 85` filled triangles, `VDU 4/5/19/23/24/26/28/29` UDGs/palette/windows, 6581 SID `SOUND` + `ENVELOPE 1..4`, 60 Hz VBLANK `TIME`, and Virtual Datasette `SAVE`/`LOAD`/`CHAIN`/`*CAT`/`*VERIFY` + sequential channels `OPENIN`/`OPENOUT`/`BGET#`/`BPUT#`/`PRINT#`/`INPUT#`/`EOF#`/`EXT#`/`PTR#`/`CLOSE#`). See [`docs/BBC_BASIC_GUIDE.md`](./docs/BBC_BASIC_GUIDE.md).
* **`roms/bbc_logo.bin`** ([`roms/bbc_logo.asm`](./roms/bbc_logo.asm)) — Standalone 32 KB **BBC Logo** interpreter with true **`320 × 200` 16-color Hi-Res turtle graphics**, 8-direction hardware turtle sprite, nested `REPEAT`, `IF`, recursive `TO ... END` procedures, expressions, SID sound, and live LCD telemetry. See [`docs/BBC_LOGO_GUIDE.md`](./docs/BBC_LOGO_GUIDE.md).

---
## Included Games (`Software`,`Software/mon`) 

Some games are included in both `.asm` (Kick assembly) format in `software` and in the `software/mon` subdirectory the `.mon` file is a text of the assembled binary file that can be either copy and pasted or drag and droped into either window when the ActionReplay type monitor is active. 
the `.mon` files auto save a tape version into the `Tapes` folder and can then be loaded and run from basic (tapes are auto loaded into virtual tape drive when load command is run and auto generated when save command is run this is built into the emulator not the ROM

Games Prefixed with `Term.` are terminal based games and "Should" run on a VT100 terminal (untested as i dont have one) 
games prefixed with `c.` are AI(claude) generated games for this build (very basic B+W colour scheme)
games without a prefix are AI games (Google Antigravity Neon) generated and are actually good

---
## Documentation

* [`docs/GETTING_STARTED.md`](./docs/GETTING_STARTED.md) — Full user manual, Monitor/BASIC commands, Hidden ROM Easter Eggs & KERNAL Jump Table
* [`docs/BBC_BASIC_GUIDE.md`](./docs/BBC_BASIC_GUIDE.md) — Complete **Acorn MOS 1.20 + BBC BASIC II** (`roms/bbc_basic.bin`) guide, MOS API & Virtual Tape filing manual
* [`docs/BBC_LOGO_GUIDE.md`](./docs/BBC_LOGO_GUIDE.md) — Complete **BBC Logo** (`roms/bbc_logo.bin`) user manual, command reference & turtle graphics examples
* [`docs/MEMORY_MAP.md`](./docs/MEMORY_MAP.md) — Complete byte-by-byte 64 KB memory map manual (Hex & Decimal)
* [`docs/ARCHITECTURE.md`](./docs/ARCHITECTURE.md) — PC/Pygame hardware & KickAssembler ROM architecture
* [`docs/OPTIONAL_HARDWARE.md`](./docs/OPTIONAL_HARDWARE.md) — Virtual peripherals & configuration reference
