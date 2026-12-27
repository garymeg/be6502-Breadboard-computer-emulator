# be6502 — Project Handoff & Context Refresh

> **Purpose:** Drop-in context document for resuming work in a new chat session or onboarding onto the `be6502` PC Python / Pygame emulator and its three 32 KB KickAssembler ROMs.  
> **Snapshot Date:** 2026-12-27

---

## 1. Quick Context for AI / Developer Refresh

`be6502` is a modular, cycle-accurate **Ben Eater 6502 (W65C02S) computer emulator** running natively on **PC Python 3 + Pygame 2.x + NumPy** (converted from the original CircuitPython Pico Plus 2 W build), paired with **three standalone 32 KB ROMs** built 100% from native **KickAssembler v5.25** sources (`roms/ar_basic.bin`, `roms/bbc_basic.bin`, and `roms/bbc_logo.bin`).

### Architectural Split
* **Hardware = PC Python + Pygame SDL2** (`main.py` + `Hardware/*.py`) — W65C02S CPU, Bus, 16 KB RAM, 32 KB ROM, **MOS 6581/8580 SID (`$4800–$481F`)**, VIC/CRTC (`$4000–$47FF`, `$4900–$4984`, `$4C00–$4FFF`), 6551 ACIA, 6522 VIA, HD44780 LCD (8-bit & 4-bit), Virtual Datasette (`Hardware/tape.py`), and unified 4-window Pygame host (`Hardware/pygame_display.py`, `Hardware/lcd_window.py`, `Hardware/led_window.py`).
* **Software = Native KickAssembler v5.25 `.asm` files** (`asm/*.asm` → `roms/ar_basic.bin`; `roms/bbc_basic.asm` → `roms/bbc_basic.bin`; `roms/bbc_logo.asm` → `roms/bbc_logo.bin`).

---

## 2. Running & Rebuilding Checklist

1. **Run the Emulator:**
   ```powershell
   python -m venv venv
   .\venv\Scripts\Activate.ps1     # Linux: source venv/bin/activate
   pip install -r requirements.txt
   python main.py
   ```
   *(Or `python -m Hardware` from inside `be6502/`. Dependencies listed in `requirements.txt`.)*
   * Opens four synchronized SDL2 windows in a **gapless, unified centered workstation** (`View → Reset Defaults` re-aligns on whichever monitor the Serial Console currently occupies, excluding the taskbar; dragging the Serial Console moves all 3 companion windows together by the exact same `(dx, dy)` pixels):
     1. **VIC Video Display** — Borderless, draggable, aspect-ratio-locked resizable window with permanent pixel border (`8/16/24/32 px`, default `16 px`), native C64/VIC modes, `320 × 200` Hi-Res, and all 8 authentic Acorn BBC CRTC Modes `0–7`.
     2. **Serial Console (ACIA 6551)** — Main 80-col VT100/ANSI terminal sized vertically to match `Screen + LCD/LEDs`, with `ROM`, `Reset`, `View`, `Speed` (`4/2/1 MHz`, `100/10/1 kHz`, `100/10/1 Hz`, `0 Hz`), and `Step` menu bar + status bar.
     3. **HD44780 Character LCD** — Borderless, draggable 5×8 dot-matrix LCD with `Size`, `Color`, `8-BIT`/`4-BIT` VIA wiring toggle, and `Hide`/`Show`.
     4. **VIA Breadboard LEDs** — Borderless, draggable 8/16-LED monitor (height synced to LCD) with `Port B`/`Port A`/`Both`, 6 colors, and `Hide`/`Show`.
   * Typing in **any** window feeds the emulated ACIA RX queue.
   * On Windows, Caps Lock automatically turns **ON** on startup (`AUTO_CAPS_LOCK = True`) and turns **OFF** on exit (`close()` + `atexit`).
   * Hotkeys: `F5` Soft Reset, `F6` Hard Reset (reloads unlocked ROM `.bin` from disk), `F9` NMI Freeze, `Ctrl+V` paced Paste, `Ctrl+C` Break.
2. **Rebuild ROMs (KickAssembler v5.25 + Java):**
   * Default System ROM (`roms/ar_basic.bin`):
     ```powershell
     python -B roms/build_ar_rom.py
     ```
   * Acorn MOS 1.20 + BBC BASIC II (`roms/bbc_basic.bin`):
     ```powershell
     java -jar C:\Users\gmeth\DeveloperTools\KickAssembler\KickAss.jar roms\bbc_basic.asm -o roms\bbc_basic.bin
     ```
   * BBC Logo (`roms/bbc_logo.bin`):
     ```powershell
     java -jar C:\Users\gmeth\DeveloperTools\KickAssembler\KickAss.jar roms\bbc_logo.asm -o roms\bbc_logo.bin
     ```

---

## 3. Exact Current Project State (All Completed & Verified)

### Hardware Layer (PC Python / Pygame — `main.py` + `Hardware/*.py`)
* **Unified 4-Window Pygame Host (`pygame_display.py`, `lcd_window.py`, `led_window.py`):**
  * `PygameVICBackend`: Native single-stage texture upload (zero double fractional scaling), aspect-locked edge/corner resizing, permanent pixel border (`8/16/24/32 px`), optional integer-scale stepping, 8 hardware sprites, underline cursor, `320×200` Hi-Res, and Acorn BBC Modes `0–7` (`$490F`) + `VDU 5` (`$4980`) + `VDU 28` (`$4981–$4984`).
  * `PygameSerialConsole`: 80-col dynamic-height VT100/ANSI terminal (`ROM`/`Reset`/`View`/`Speed`/`Step` menu bar, blinking cursor, status bar).
  * `PygameHost`: Live `SDL_AddEventWatch` companion-window movement tracking, per-monitor `SDL_GetDisplayUsableBounds` centering, persistent `.be6502_state.json`, paced `Ctrl+V` paste, `F5`/`F6`/`F9` hotkeys, Windows auto Caps Lock.
* **W65C02S CPU, Bus, RAM, ROM (`cpu.py`, `bus.py`, `ram.py`, `rom.py`):** O(1) 256-entry dispatch, exact W65C02S cycles, selectable `4 MHz .. 1 Hz` + `0 Hz` single-step pacing.
* **MOS 6581/8580 SID (`sid.py`):** Mapped at Ben Eater's exact `$4800–$481F`, 44.1 kHz `pygame.mixer` + NumPy synthesis.
* **6551 ACIA, 6522 VIA, LCD, Virtual Datasette (`acia.py`, `via.py`, `lcd.py`, `tape.py`):** Clean PC Python, tapes persist as `.tap` v1 files in `tapes/`.

### Software Layer — Three 32 KB KickAssembler ROMs
1. **`roms/ar_basic.bin`** (`asm/*.asm`, 27,142 / 32,768 B = 82.8% full, 8/8 `.assert`s passing):
   * Microsoft BASIC 6502 (`$8000–$A005`) + Programmer/VIC/SID/Inline-Asm Extensions (`$A100–$B19F`) + Action Replay Monitor w/ `Z` Single-Step, `P` Breakpoint, `I` Intel HEX, `K` CRC-16 (`$C000–$DBAF`) + 24-entry KERNAL (`$E000–$E760`, `$FFAE–$FFF5`) + 6 hidden Easter-egg ROM apps (`LIFE`, `SNAKE`, `INVADERS`, `TETRIS`, `CHEDIT`, `DIAG`).
2. **`roms/bbc_basic.bin`** (`roms/bbc_basic.asm`, 28,312 / 32,768 B = 86.4% full, 4,456 B free):
   * **Complete Tokenized Floating-Point BBC BASIC II (`$8000–$D57C`):** 118 single-byte tokens (`$80–$F5`) with Acorn `.` shortcuts, FP32 scientific math (`PI`, `SQR`, `INT`, `^`, `SIN`/`COS`/`TAN`/`ATN`/`ASN`/`ACS`/`LN`/`LOG`/`EXP`/`RAD`/`DEG`, `RND(1)`), 1D/2D `DIM` arrays & raw heap blocks, `DEF PROC`/`DEF FN`, `ON GOTO/GOSUB/PROC`, `ON ERROR`/`REPORT`/`ERR`/`ERL`, `EVAL`/`USR`/`INSTR`/`STRING$`, two-pass `RENUMBER`, `LISTO`, `TRACE`, **built-in inline 6502 assembler (`[ ... ]`, `OPT`, `.label`, `EQUB`/`EQUW`/`EQUS`, all 56 mnemonics / 151 opcodes)**, and **sequential tape channels (`OPENIN`/`OPENOUT`/`BGET#`/`BPUT#`/`PRINT#`/`INPUT#`/`EOF#`/`EXT#`/`PTR#`/`CLOSE#`)**.
   * **Acorn-Compatible MOS 1.20 (`$E000–$F8EF`, `$FFD5–$FFFF`):** Authentic `MODE 0–7` CRTC & fonts, `ORIGIN` (`VDU 29`), relative & absolute `PLOT` incl. `PLOT 85` filled triangles & circles, `VDU 4/5/19/23/24/26/28/29` (graphics text, palette remap, UDGs, cursor control, viewports, text windows), 3-voice + noise 6581 SID `SOUND` + `ENVELOPE 1..4`, 60 Hz VBLANK `TIME`, `*DEMO`, and Virtual Datasette CFS (`tape.py`).
3. **`roms/bbc_logo.bin`** (`roms/bbc_logo.asm`, 32 KB):
   * Standalone BBC Logo interpreter with `320 × 200` 16-color Hi-Res turtle graphics, 8-direction hardware turtle sprite, recursive `TO ... END` procedures, SID sound, and live LCD telemetry.

---

## 4. Docs in `docs/`

| File | Contents |
| :--- | :--- |
| `HANDOFF.md` | This handoff & quick context refresh |
| `ARCHITECTURE.md` | Full PC/Pygame hardware & KickAssembler ROM architecture |
| `MEMORY_MAP.md` | Complete byte-by-byte 64 KB memory map manual (`$0000–$FFFF`, Hex + Decimal) |
| `GETTING_STARTED.md` | User manual (PC launch, unified 4-window layout, hotkeys, Monitor, BASIC + VIC extensions, Hidden Easter Eggs, KERNAL) |
| `BBC_BASIC_GUIDE.md` | Complete Acorn MOS 1.20 + BBC BASIC II manual (`roms/bbc_basic.bin`) |
| `BBC_LOGO_GUIDE.md` | Complete BBC Logo turtle graphics manual (`roms/bbc_logo.bin`) |
| `OPTIONAL_HARDWARE.md` | Configurable virtual hardware peripherals & historical Pico wiring reference |
| `CONVERSATION_BACKUP.md` | Historical milestone archive |
