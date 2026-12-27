# be6502 — Technical Architecture Reference

Complete low-level reference for the `be6502` PC Python / Pygame emulator (Hardware layer) and KickAssembler-built 32 KB System ROM (`roms/ar_basic.bin`, Software layer).

---

## 1. File Inventory

### Runtime Hardware Layer (PC Python 3 + Pygame SDL2 — `main.py` & `Hardware/`)
| Path | Role |
| :--- | :--- |
| `main.py` / `Hardware/__main__.py` | Direct CLI launcher (`python main.py` or `python -m Hardware` with `--rom`, `--stage`, `--hz`, `--scale`, `--no-vic`, `--no-sid`, `--no-lcd`, `--lcd-size`, `--lcd-color`, `--lcd-mode`, `--no-leds`, `--led-port`, `--led-color`, `--always-on-top`, `--no-caps-lock`, `--trace`, `--headless`) |
| `requirements.txt` | Python dependencies (`pygame>=2.6.0`, `numpy>=1.26.0`) |
| `Hardware/__init__.py` | Exports `BenEater6502`, `run` |
| `Hardware/config.py` | Stage, ROM path (resolving `BASE_DIR` to project root), persistent `.be6502_state.json` helpers, 1 MHz CPU clock pacing (`TARGET_CPU_HZ`), VIC/SID/LCD/LED defaults, Serial Console & `AUTO_CAPS_LOCK` config |
| `Hardware/emulator.py` | Instantiates chips, attaches to `Bus`, wires `PygameHost` + `ACIA -> VIC` mirroring & IRQs, runs 60 FPS frame-paced main loop |
| `Hardware/pygame_display.py` | Unified 4-window SDL2 host (`PygameVICBackend` borderless aspect-locked resizable display with permanent pixel border & native BBC/VIC texture upload, `PygameSerialConsole` 80-col dynamic-height VT100/ANSI terminal with `ROM`/`Reset`/`View`/`Speed`/`Step` menu bar & `Reset Defaults` 1-window alignment, live companion-window movement tracking via `SDL_AddEventWatch`, `PygameHost` keyboard → ACIA translation, paced `Ctrl+V` paste, `F5`/`F6`/`F9` hotkeys, Windows auto Caps Lock) |
| `Hardware/bus.py` | 6502 16-bit address decoder (`$0000–$3FFF` RAM, `$4000–$47FF`/`$4900–$4984`/`$4C00–$4FFF` VIC, `$4800–$48FF` MOS 6581 SID, `$5000–$5FFF` ACIA, `$6000–$7FFF` VIA, `$8000–$FFFF` ROM) |
| `Hardware/sid.py` | MOS 6581/8580 SID sound chip replica at `$4800–$481F` (3 voices, Tri/Saw/Pulse PWM/23-bit LFSR Noise, Ring Mod, Hard Sync, 16-rate ADSR, 2-pole SVF Filter, `OSC3`/`ENV3` readback, 44.1 kHz `pygame.mixer` + NumPy audio) |
| `Hardware/cpu.py` | W65C02S CPU with 256-entry O(1) `_DISPATCH` & `_CYCLES` tables + dynamic extra cycles |
| `Hardware/ram.py` | 16 KB 62256 SRAM (`$0000–$3FFF`) |
| `Hardware/rom.py` | 32 KB 28C256 EEPROM loader (`$8000–$FFFF`) with unlocked `reload()` / `load_bin()` |
| `Hardware/acia.py` | W65C51N UART reading Pygame keyboard queue (RX + RX IRQ) and transmitting to the Pygame Serial Console window + `tx_callback` for VIC serial mirroring |
| `Hardware/via.py` | W65C22S VIA (Ports A/B, T1/T2, SR, CA/CB edges, ACR latching, IRQ, plus `get_led_portb()` / `get_led_porta()`) |
| `Hardware/lcd.py` | HD44780 Character LCD controller (8-bit on VIA `PB0–PB7` + `PA7/6/5`, or 4-bit PORTB-only `PB0–3=D4–7, PB4=RS, PB5=RW, PB6=E`; multi-size DDRAM `1602/2004/4002/1604/2002/0802`, 64 B CGRAM `$00–$07`, cursor/blink, display shift) |
| `Hardware/lcd_window.py` | Borderless draggable 3rd Pygame SDL2 window rendering 5×8 dot-matrix LCD with interactive Size (`1602/2004/4002/1604/2002/0802`), Color (`Green/Blue/Orange`), `8-BIT`/`4-BIT` wiring toggle, and Hide/Show collapse |
| `Hardware/led_window.py` | Borderless draggable 4th Pygame SDL2 window (height automatically synced to `lcd_window.py`) rendering 8 or 16 glowing 5mm LEDs on VIA `PORTB`/`PORTA` (`Port B`, `Port A`, or `Both` with Port A left / Port B right separated by a 1/2-LED gap), bit 7→0 order, 6 LED colors, and Hide/Show collapse |
| `Hardware/tape.py` | Virtual Pulse-Width Datasette (`.tap` v1) on VIA `PA0–PA3` + `CA1` |
| `Hardware/charset.py` | Hybrid 256-glyph 8×8 Character ROM (128 lower ASCII + 128 upper graphics) plus authentic **BBC Micro MOS 1.20 8×8 font**, **SAA5050 Mode 7 Teletext 8×10 font**, and **BBC Micro RGB palette** |
| `Hardware/vic.py` | Optional memory-mapped VIC/CRTC video chip (`$4000–$47FF`, `$4900–$4984`, `$4C00–$4FFF`) with hybrid charset, `320 × 200` 16-color Hi-Res Bitmap Mode (`$490A–$490E`), **Acorn BBC CRTC Modes `0..7` & Fonts (`$490F`)**, `VDU 5` transparent graphics glyph plot (`$4980`), `VDU 28` text windows (`$4981–$4984`), `VIC_PUTCH` + VT100 `ESC[K]`/`ESC[2J]`/`ESC[H]`, serial mirroring, and blinking cursor |
| `roms/ar_basic.bin` | Active 32 KB System ROM (built from `asm/*.asm`, ~83% full: 27,142 / 32,768 B) |
| `roms/bbc_basic.asm` / `.bin` | Standalone 32 KB **Acorn-Compatible MOS 1.20 (`$E000–$F8EF` + `$FFD5–$FFFF`) + Complete BBC BASIC II (`$8000–$D57C`)** ROM (118 tokens, FP32 scientific math, `DIM`/`DEF FN`/`ON ERROR`, inline 6502 assembler `[ ... ]`/`OPT`, `MODE 0–7`, `ORIGIN`, `PLOT 85`, `VDU 4/5/19/23/24/26/28/29`, SID `SOUND` + `ENVELOPE 1..4`, 60 Hz IRQ `TIME`, and Virtual Datasette CFS + sequential file channels) |
| `roms/bbc_logo.asm` / `.bin` | Standalone 32 KB BBC Logo ROM (KickAssembler) with `320 × 200` 16-color Hi-Res turtle graphics, Sprite 0 turtle, recursive `TO ... END` procedures, SID sound, and live LCD telemetry |

### Software Sources (Native KickAssembler v5.25 — `asm/`)
| Path | Role |
| :--- | :--- |
| `asm/ar_basic.asm` | Master KickAssembler build file (`.cpu _65c02`, `.encoding "ascii"`, `#import`s all modules, 8 compile-time `.assert` guards) |
| `asm/msbasic.asm` | Microsoft BASIC 6502 (`$8000–$A005`): fixed 16 KB instant boot with `MON_CLS` screen clear, `Z14=$EF`, symbolic KERNAL & BASIC Ext hooks |
| `asm/basic_ext.asm` | Microsoft BASIC Extensions (`$A100–$B19F`): `$hex`/`%bin`, `>$`/`<$`/`>%`/`<%`, `CALL`, `MON`/`EXIT`, BBC `[ ... ]` two-pass inline assembler, `CLS`, `COLOR`, `LOCATE`, `PLOT`, `SPRITE`, `MODE`, `VSYNC`, `OLD`, `KEY`, `SOUND`, `MUTE`, plus Easter-egg app launchers |
| `asm/rom_apps_b1.asm` | ROM App Bank 1 (`$B1A0–$B834`): Hidden Easter-Egg utilities — 8×8 Charset & Sprite Editor (`ROM_CHEDIT` `$B23D`) and Hardware Diagnostics (`ROM_DIAG` `$B543`) |
| `asm/ar_monitor.asm` | Action Replay 65C02 Monitor (`$C000–$DBAF` incl. opcode tables): commands `?`, `B`, `R`, `M`, `:`, `>`, `D`, `A`, `G`, `F`, `T`, `C`, `H`, `S`, `L`, `V`, plus Single-Step (`Z`), Breakpoint (`P`), Intel HEX Loader (`I`), and CRC-16 (`K`) |
| `asm/opcode_tables.asm` | Shared W65C02S mnemonic/opcode/mode lookup tables (`MNEM_TBL`, `OP_MNEM`, `OP_MODE`) used by Monitor & BASIC inline assembler |
| `asm/kernal.asm` | `be6502` KERNAL (`$E000–$E760` + Extended Jump Table `$FFAE–$FFF5`): Serial, HD44780 LCD, Pulse-Width Datasette, BASIC `LOAD`/`SAVE`, plus shared VIC/Math helpers (`VIC_CLS`, `VIC_PLOT`, `VIC_SPRITE`, `VIC_VSYNC`, `RAND16`, `CRC16`) |
| `asm/rom_apps_b2.asm` | ROM App Bank 2 (`$E761–$F6CC`): Hidden Easter-Egg games w/ SID SFX — 40×25 Conway's Game of Life (`ROM_LIFE` `$E88D`), Snake (`ROM_SNAKE` `$EBA4`), Space Invaders (`ROM_INVADERS` `$EE3A`), and Tetris (`ROM_TETRIS` `$F226`) |
| `asm/be6502_kernal.asm` | KickAssembler include file (`#importonce`, `.cpu _65c02`) for external user 6502 programs |

### Host Build Runner, Archive & Docs
| Path | Role |
| :--- | :--- |
| `roms/build_ar_rom.py` | Invokes KickAssembler v5.25 on `asm/ar_basic.asm` → `roms/ar_basic.bin` and verifies size, vectors & `.assert`s |
| `roms/backup/` | Archived legacy files (`asm65c02.py`, `Wozmon.asm`, `wozmon.bin`, `wozmon_basic.bin`, `hello_uart.*`, `msbasic-source.zip`, `BASIC.txt`) |
| `docs/` | `MEMORY_MAP.md`, `ARCHITECTURE.md`, `HANDOFF.md`, `GETTING_STARTED.md`, `BBC_BASIC_GUIDE.md`, `BBC_LOGO_GUIDE.md`, `OPTIONAL_HARDWARE.md`, `CONVERSATION_BACKUP.md` |

---

## 2. System Memory Map (`$0000–$FFFF`)

*(See `docs/MEMORY_MAP.md` for the complete byte-by-byte hex & decimal manual.)*

| Range | Size | Hardware / Mapping |
| :--- | ---: | :--- |
| `$0000–$00FF` | 256 B | **Zero Page** (`$00–$DE` MS BASIC; `$DF–$EE` BASIC Extensions/inline asm; `$EF` relocated BASIC `Z14`; `$F0–$F7` Monitor scratch saved to `$02F0`; `$F8–$FF` KERNAL scratch saved to `$02F8`) |
| `$0100–$01FF` | 256 B | **6502 Hardware Stack** |
| `$0200–$027F` | 128 B | Monitor `INBUF` (also reused by `basic_ext.asm` for detokenized asm lines & converter text) |
| `$0280–$029F` | 32 B | Monitor saved registers (`SAV_*`), `CUR`/`END`/`DST`, `ASM_MODE`, `ASM_OVER`, assembler scratch |
| `$02A0–$02AB` | 12 B | Monitor Hunt pattern buffer (`HUNT_BUF`) |
| `$02AC–$02B5` | 10 B | Monitor Single-Step (`STEP_CNT`, `STEP_A0/B0`, `STEP_A1/B1`) & Breakpoint (`BP_ACT`, `BP_ADDR`) |
| `$02B6–$02BF` | 10 B | KERNAL VIC Sprite params (`K_SPR_*`), `K_VIC_ROW`, `BP_ORIG` (`$02BD`), and 16-bit PRNG (`K_RNG_L/H`) |
| `$02C0–$02EF` | 48 B | KERNAL tape parameters (`K_START`, `K_END`, `K_FTYPE`, `K_FLAGS`, `K_ERR`, `K_LEN`, `K_HDR_*`, `K_NAME`, `K_HDR_NAME`) |
| `$02F0–$02FF` | 16 B | ZP backups: `$02F0–$02F7` Monitor `$F0–$F7`, `$02F8–$02FF` KERNAL `$F8–$FF` |
| `$0300–$3FFF` | 15,616 B | **User RAM / Microsoft BASIC** (`TXTTAB=$0301`, fixed `MEMSIZ=$4000`, `15615 BYTES FREE`; ROM Easter-egg apps use high RAM `$2800–$3F93` so typical BASIC programs stay intact) |
| `$4000–$47FF` | 2,048 B | **VIC Screen (`$4000`) & Color (`$4400`) RAM** |
| `$4800–$48FF` | 256 B | **MOS 6581/8580 SID Sound Chip** (`$4800–$481F`, exact Ben Eater SID address) |
| `$4900–$4984` | 133 B | **VIC Registers (`$4900`), BBC Mode (`$490F`), Palette (`$4910`), 8 Sprites (`$4940`), VDU 5/28 (`$4980–$4984`)** |
| `$4C00–$4FFF` | 1,024 B | **VIC Custom Charset RAM (`$80–$FF`)** (preserved across soft reset) |
| `$5000–$5FFF` | 4,096 B | **W65C51N ACIA** (mirrored every 4 B: `$5000` Data, `$5001` Status, `$5002` Cmd, `$5003` Ctrl) |
| `$6000–$7FFF` | 8,192 B | **W65C22S VIA** (mirrored every 16 B: `$6000–$600F`) |
| `$8000–$A005` | 8,198 B | **Microsoft BASIC 6502** (`msbasic.asm`, 250 B free before `$A100`) |
| `$A100–$B19F` | 4,256 B | **BASIC Extensions** (`basic_ext.asm`) |
| `$B1A0–$B834` | 1,685 B | **ROM App Bank 1** (`rom_apps_b1.asm`: `ROM_CHEDIT` `$B23D`, `ROM_DIAG` `$B543`; 1,995 B free to `$C000`) |
| `$C000–$DBAF` | 7,088 B | **Action Replay 65C02 Monitor** + shared opcode tables (`ar_monitor.asm` + `opcode_tables.asm`, 1,104 B free to `$E000`) |
| `$E000–$E760` | 1,889 B | **be6502 KERNAL** (`kernal.asm`: Serial, LCD, Tape, VIC & Math helpers) |
| `$E761–$F6CC` | 3,948 B | **ROM App Bank 2** (`rom_apps_b2.asm`: `ROM_LIFE` `$E88D`, `ROM_SNAKE` `$EBA4`, `ROM_INVADERS` `$EE3A`, `ROM_TETRIS` `$F226`; 2,273 B free to `$FFAE`) |
| `$FFAE–$FFBF` | 18 B | **Extended KERNAL Jump Table** (6 × 3-byte `JMP` entries: VIC + PRNG + CRC-16) |
| `$FFC0–$FFF5` | 54 B | **Original KERNAL Jump Table** (18 × 3-byte `JMP` entries — unchanged addresses) |
| `$FFFA–$FFFF` | 6 B | **6502 Vectors:** `NMI=$C065`, `RESET=$C000`, `IRQ/BRK=$C0A3` |

---

## 3. VIC / CRTC Video Chip (`$4000–$47FF`, `$4900–$497F`, `$4C00–$4FFF`) & Four Pygame Windows

* **Hybrid 256-Glyph Character ROM/RAM:**
  * Glyphs `$00–$7F` read from fixed `ROM_CHARSET_LOWER` (never lost on crash/overwrite).
  * Glyphs `$80–$FF` read from `$4C00–$4FFF` (128 × 8 B RAM), pre-loaded from `ROM_CHARSET_UPPER` on hard boot and preserved across `soft_reset()`.
* **Display Modes (Pygame SDL2 Window 1 — borderless, draggable & aspect-locked resizable):**
  * Permanent pixel-width border (`VIC_BORDER_PX = 16`, cyclable `8/16/24/32 px`) drawn in window pixels around a single-stage native texture upload (no intermediate fractional scaling); drag any edge/corner to resize locked to the active mode's aspect ratio, or enable `View → Step by Integer Scale`.
  * **Mode 0 (`VIC_CTRL` bit 1 = 0, bit 6 = 0, PC default via `VIC_ZOOM_2X = False`):** 40×25 characters (`320 × 200` playfield).
  * **Mode 1 (`VIC_CTRL` bit 1 = 1, bit 6 = 0):** 29×19 characters (`232 × 152` zoomed playfield).
  * **Hi-Res Bitmap Mode (`VIC_CTRL` bit 6 = 1):** True **`320 × 200` 16-color** pixel-per-pixel bitmap (64,000 pixels, zero attribute clash) addressed via `$490A/$490B` (`GFX_X`), `$490C` (`GFX_Y`), `$490D` (`GFX_PIX` R/W), `$490E` (`GFX_CTRL` auto-increment), and `$4907` (`$01`/`$07` clear, `$08` live BG recolor), with all 8 Hardware Sprites still composited on top. Used by `roms/bbc_logo.bin`.
  * **Acorn BBC CRTC Modes `0–7` (`$490F = $80 | mode`):** Full authentic BBC Micro screen modes (`Mode 0` 640×256 80×32, `Mode 1`/`4` 320×256 40×32, `Mode 2`/`5` 160×256 20×32, `Mode 3` 80×25 spaced, `Mode 6` 40×25 spaced, `Mode 7` 40×25 SAA5050 Teletext) with authentic BBC MOS 1.20 8×8 & SAA5050 8×10 fonts, BBC RGB palette, `VDU 5` transparent graphics text (`$4980`), `VDU 28` text windows (`$4981–$4984`), and unified mixed text + graphics. Used by `roms/bbc_basic.bin`.
* **Serial Console (Pygame SDL2 Window 2 — 80-col Dynamic-Height VT100/ANSI Terminal):**
  * Connected directly to the emulated `W65C51N ACIA`. Keyboard events from **any** Pygame window feed into `ACIA` RX.
  * Automatically expands vertically to match `Screen + LCD/LEDs` height by adding crisp 1:1 terminal rows, and dragging the Serial Console moves all 3 companion windows by the exact same `(dx, dy)` offset live.
  * Supports `CR`, `LF`, `BS`, `TAB`, `FF`, `ESC[K]`, `ESC[2J]`, `ESC[H]`, cursor arrows, ANSI SGR colors, paced `Ctrl+V` clipboard paste, `F5` soft reset, `F6` hard reset, `F9` NMI freeze, and optional Windows auto Caps Lock (`AUTO_CAPS_LOCK = True`).
  * Top menu bar provides **`ROM → Load Custom ROM...`**, **`Reset → Soft / Hard Reset (Reload ROM)`**, **`View → Screen / LCD / LEDs / Always On Top / Step by Integer Scale / Screen Border / Snap to Integer Size / Reset Defaults`**, **`Speed → 4/2/1 MHz, 100/10/1 kHz, 100/10/1 Hz, 0 Hz`**, and a **`Step`** single-step button enabled at `0 Hz`.
* **HD44780 LCD (Window 3) & VIA Breadboard LEDs (Window 4):**
  * Both are borderless and draggable anywhere outside their menu bar controls, with LED height automatically synced to the LCD window height; all View toggles, VIC size/border/scale, LCD options, LED port/color/collapse options, and window positions save automatically in `.be6502_state.json`.
* **Live Serial Mirroring (`VIC_CTRL` bit 5 = 1, default via `VIC_MIRROR_SERIAL = True`):**
  * Every byte transmitted to `ACIA_DATA` (`$5000`) is mirrored via `tx_callback` into `vic.mirror_tx()` / `VIC_PUTCH` (`$4909`), handling `CR`, `LF`, non-destructive `BS`, VT100 `ESC[K]` / `ESC[2J]` / `ESC[H]`, and automatic scrolling with a blinking cursor.
  * Switching between Monitor and BASIC (`B` or `MON`/`EXIT`) automatically clears both the VIC screen (`$4907 = $01` + `ESC[2J]`) and Serial Console before printing each header.

---

## 4. 6522 VIA Pin Allocation (Zero Overlap)

| VIA Pin | Direction | Attached Device | Function |
| :--- | :---: | :--- | :--- |
| `PB0–PB7` | Out/In | HD44780 LCD | Data bus `D0–D7` (in 4-bit PORTB-only mode: `PB0–PB3` = `D4–D7`, `PB4` = `RS`, `PB5` = `RW`, `PB6` = `E`) |
| `PA7` | Out | HD44780 LCD | `E` (Enable strobe) |
| `PA6` | Out | HD44780 LCD | `RW` (`0` = Write, `1` = Read busy/counter) |
| `PA5` | Out | HD44780 LCD | `RS` (`0` = Command, `1` = Data) |
| `PA4` | — | *Free* | Unused |
| `PA3` | In | Virtual Datasette | `SENSE` (`0` = tape ready, `1` = no tape / end-of-tape) |
| `PA2` | Out | Virtual Datasette | `REC` (`1` = Record, `0` = Play) |
| `PA1` | Out | Virtual Datasette | `WRITE` (rising edge `0→1` records elapsed 6502 cycles) |
| `PA0` | Out | Virtual Datasette | `MOTOR` (`1` = running, `0` = stop, commit recording & auto-rewind) |
| `CA1` | In | Virtual Datasette | `READ` (falling edge generated per replayed flux pulse) |

---

## 5. Virtual Datasette Protocol & `.tap` v1 Format

* **Pulse Widths (6502 CPU Cycles):** `SHORT` (`0` bit) ~180 cycles (`elapsed_hi == 0`), `MEDIUM` (`1` bit) ~380 cycles (`elapsed_hi == 1`), `LONG` (`SYNC`) ~640 cycles (`elapsed_hi >= 2`). Classified on playback via `lda VIA_T1CH; eor #$FF`.
* **Frame Format (MSB-first):** 32 `SHORT` leader + 4 `LONG` sync + `$A5 $5A` + 21-byte header (`type`, `start`, `len`, `name[16]`) + 16-bit header checksum + 2 `LONG` mid-sync + `len` data bytes + 16-bit data checksum + 4 `SHORT` trailer.
* **Binary `.tap` v1 File:** `b"BE6502-TAPE\x00"`, version `1`, resolution `4` cycles/unit, 2 reserved bytes, followed by pulse stream (`1..255` = `byte * 4` cycles; `0` = 24-bit LE cycle count). Stored in `tapes/` on disk.

---

## 6. Symbolic Cross-Module ROM Linking (KickAssembler v5.25)

Because `asm/ar_basic.asm` imports all modules in one KickAssembler assembly pass:
* `msbasic.asm` references `KRN_BAS_LOAD`, `KRN_BAS_SAVE`, `MON_CLS`, `BEX_EXEC_STMT`, and `BEX_FRM_ELEM` symbolically.
* `basic_ext.asm` references `msbasic.asm` internals, Monitor `MON_FROM_BASIC`/`MON_CLS`, shared opcode tables, KERNAL VIC helpers (`K_VIC_PLOT`, `K_VIC_SPRITE`, `K_VIC_VSYNC`, `K_CHKKEY`), and the 6 ROM app entries (`ROM_LIFE`, `ROM_SNAKE`, `ROM_INVADERS`, `ROM_TETRIS`, `ROM_CHEDIT`, `ROM_DIAG`) symbolically.
* `ar_monitor.asm` references `K_CRC16` and `K_START_*`/`K_END_*` symbolically.
* `kernal.asm` references `msbasic.asm` (`TXTTAB`, `VARTAB`, `CHRGOT`, `TXTPTR`, `RELINK_LINES`, `CLEARC`) and Monitor (`MON_LOOP`, `ACIA_*`) symbolically.
* 8 compile-time `.assert` guards in `ar_basic.asm` prevent region overlaps and verify Zero-Page `CHRGET` offsets (`TXTPTR=$C9`, `CHRGOT=$C8`, `CHRGOT2=$CF`, `RNDSEED=$DA`).
