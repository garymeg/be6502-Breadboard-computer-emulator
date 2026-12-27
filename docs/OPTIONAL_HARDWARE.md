# be6502 — Optional & Configurable Hardware Guide

On PC Python / Pygame, every optional peripheral below is emulated in software (`Hardware/*.py`) and can be enabled, disabled, or tuned independently in [`Hardware/config.py`](../Hardware/config.py) (or via CLI flags in [`main.py`](../main.py)).

---

## 1. VIC / CRTC Video Chip (`$4000–$47FF`, `$4900–$4984`, `$4C00–$4FFF`) — Pygame Window 1

Adds a memory-mapped 16-color **VIC / CRTC video chip** (`vic.py`, `pygame_display.py`, `charset.py`) with a hybrid 256-glyph ROM/RAM charset (`$4C00–$4FFF`), **true `320 × 200` 16-color Hi-Res Bitmap Mode** (`VIC_CTRL` bit 6 = `$40`, `$490A–$490E`), **all 8 authentic Acorn BBC Micro CRTC Modes (`0..7`, `$490F = $80 | mode`)** with **BBC MOS 1.20 8×8** & **Mode 7 SAA5050 Teletext** fonts (`640×256`, `320×256`, `160×256`, `80×25`, `40×25`), `VDU 5` transparent graphics text (`$4980`), `VDU 28` text windows (`$4981–$4984`), 8 hardware sprites (`$4940–$497F`), VBLANK IRQ, and live serial-to-screen mirroring. The borderless display window supports aspect-ratio-locked edge/corner resizing with a permanent pixel border (`8/16/24/32 px`). Setting `ENABLE_VIC = False` (or passing `--no-vic`) cleanly unmaps VIC while leaving the SID chip at `$4800` independent.

### Configuration (`Hardware/config.py`)
```python
ENABLE_VIC = True
VIC_ENABLE_DISPLAY = True
VIC_MIRROR_SERIAL = True     # Live mirror of ACIA serial output to VIC window
VIC_ZOOM_2X = False          # False = 40x25 (default); True = 29x19 2x zoom
VIC_WINDOW_SCALE = 2         # Default scale factor (freely resizable!)
VIC_BORDER_PX = 16           # Permanent pixel border around playfield (8/16/24/32)
VIC_INTEGER_SCALE = False    # False = smooth aspect-locked expand; True = integer steps
VIC_FRAME_CYCLES = 16667     # ~60 Hz VBLANK at 1 MHz
VIC_REFRESH_INTERVAL = 1.0 / 60.0
```

### Quick Test (BASIC)
```basic
CLS
COLOR 7, 0, 2           : REM Yellow text, Black BG, Red border
PLOT 20, 12, $03, 10    : REM Light-red heart at center of 40x25 screen
SPRITE 0, 140, 80, 1, 7, 3 : REM Yellow 2x smiley hardware sprite
```

---

## 1b. MOS 6581 / 8580 SID Sound Chip (`$4800–$481F`) — Real-Time SDL2 Audio

Replica **Commodore 64 SID** (`sid.py`) mapped to Ben Eater's exact **`$4800–$481F`** address (mirrored every 32 B in `$4800–$48FF`). Features 3 voices (Triangle, Sawtooth, 12-bit Pulse PWM, 23-bit LFSR Noise, combined waveforms, Ring Modulation, Hard Sync), authentic 16-rate ADSR envelopes, 2-pole resonant State-Variable Filter (LP/BP/HP), 4-bit Master Volume, and live `OSC3`/`ENV3` readback at `$481B`/`$481C` synthesized at 44.1 kHz via `pygame.mixer` + NumPy.

### Configuration (`Hardware/config.py`)
```python
ENABLE_SID = True
SID_ENABLE_AUDIO = True
SID_CLOCK_HZ = 1_000_000     # 1 MHz Ben Eater clock
SID_SAMPLE_RATE = 44100
```

### Quick Test (BASIC)
```basic
SOUND 1, 7382, 20, 3    : REM Play 440 Hz A4 square wave on Voice 1 for 20 frames
SOUND 2, 9295, 20, 1    : REM Play C#5 triangle wave on Voice 2
MUTE                    : REM Silence all 3 SID voices
```

---

## 2. Emulated VT100 Serial Console (ACIA 6551, `$5000–$5FFF`) — Pygame Window 2

Opens the main resizable Pygame SDL2 window emulating an 80-column VT100/ANSI terminal connected to the W65C51N ACIA. Its height automatically expands with extra crisp rows to match the combined height of `Screen + LCD/LEDs`, dragging the Console moves all companion windows along with it by the same `(dx, dy)` offset, and **`View → Reset Defaults`** aligns all 4 windows flush into one centered workstation on your active monitor. Keyboard input from **any** Pygame window is routed into the ACIA RX queue.

### Configuration (`Hardware/config.py`)
```python
ENABLE_SERIAL_WINDOW = True
SERIAL_COLS = 80
SERIAL_ROWS = 25
SERIAL_FONT_SIZE = 16
SERIAL_ECHO_STDOUT = False
AUTO_CAPS_LOCK = True        # Auto-enables Windows Caps Lock on start & disables on exit
```

---

## 3. HD44780 Character LCD Display (`lcd.py`, `lcd_window.py`) — Pygame Window 3

Opens a compact 3rd Pygame SDL2 window positioned directly below the VIC Video Display, supporting **live-switchable 8-bit and 4-bit VIA wiring** right from the menu bar:

* **8-bit Mode (`8-BIT`, default — matches early Ben Eater build & be6502 KERNAL):**
  * `VIA PORTB` (`PB0–PB7`) = Data `D0–D7`
  * `VIA PORTA` `PA7` = `E`, `PA6` = `RW`, `PA5` = `RS`
* **4-bit PORTB-Only Mode (`4-BIT` — Ben Eater 4-bit wiring, frees all of `PORTA`!):**
  * `VIA PORTB` `PB0–PB3` = Data `D4–D7` (`PB0=D4` .. `PB3=D7`, busy flag readback on `PB3`)
  * `VIA PORTB` `PB4` = `RS`, `PB5` = `RW`, `PB6` = `E` (`PORTA` completely disconnected from LCD)
  * Handles Ben Eater's single-nibble `$02` 4-bit init sequence as well as standard 2-nibble commands.
* **Interactive Top Menu Bar:**
  * **`Size`** — Switch live between **`1602`** (16×2), **`2004`** (20×4), **`4002`** (40×2), **`1604`** (16×4), **`2002`** (20×2), and **`0802`** (8×2) with authentic HD44780 DDRAM row mapping and 5×8 dot-matrix rendering (including custom CGRAM `$00–$07` and hardware underline/blink cursor).
  * **`Color`** — Switch backlight between **`Green`**, **`Blue`**, and **`Orange`**.
  * **`8-BIT` / `4-BIT`** — Click to toggle live between 8-bit (`PB+PA`) and 4-bit (`PORTB`-only) VIA wiring.
  * **`Hide` / `Show`** — Collapses the LCD window down to just its 28 px menu bar (`Show` brings it right back).
* **Configuration (`config.py`):** `ENABLE_LCD_WINDOW = True`, `LCD_SIZE = "1602"`, `LCD_COLOR = "Green"`, `LCD_WIRING = "8bit"`. Also mirrored in the Serial Console status bar (`LCD: ...`).

### Quick Test (Monitor or BASIC)
```basic
CALL $FFC0              : REM KRN_LCD_INIT (8-bit, 2-line, clear)
```

---

## 3b. VIA Breadboard LEDs (`led_window.py`) — Pygame Window 4

Opens a borderless, draggable 4th Pygame SDL2 window (height automatically synced to match the LCD window) showing glowing 5mm breadboard LEDs wired directly to the W65C22S VIA output pins (`PORTB & DDRB` and/or `PORTA & DDRA`):

* **Port Selection (`Port B` / `Port A` / `Both`):**
  * Defaults to **Port B** (`$6000` / `DDRB $6002`).
  * Selecting **`Both`** displays **PORT A on the left** and **PORT B on the right**, separated by an extra **1/2-LED diameter gap** with **`PORT A ($XX)`** and **`PORT B ($XX)`** labels above each bank.
* **Bit Order (`7 → 0`):** MSB on the left (`7`) to LSB on the right (`0`), so writing `$01` to `PORTB` switches the rightmost LED ON and `$80` switches the leftmost LED ON.
* **Color Selector:** Switch live between **`Red`**, **`Green`**, **`Blue`**, **`Yellow`**, **`Orange`**, and **`White`**.
* **Hide / Show & Persistence:** Collapse to its 28 px menu bar with `Hide`/`Show` or toggle full visibility from Serial Console **`View → LEDs`**. Port mode, color, collapsed state, visibility, and dragged position persist automatically in `.be6502_state.json`.
* **Configuration (`config.py`):** `ENABLE_LED_WINDOW = True`, `LED_PORT = "B"`, `LED_COLOR = "Red"`.

### Quick Test (BASIC)
```basic
POKE $6002, $FF         : REM DDRB = all outputs
POKE $6000, $01         : REM Light rightmost LED (bit 0) on Port B
POKE $6000, $AA         : REM Alternating pattern 10101010 on Port B
```

---

## 4. Virtual Pulse-Width Datasette (`tape.py`)

A period-correct Commodore-style cassette deck wired internally to the 6522 VIA's free lower Port A pins (`PA0–PA3`) + `CA1` — zero pin overlap with the HD44780 LCD.

| VIA Pin | Direction | Signal | Function |
| :--- | :---: | :--- | :--- |
| **`PA0`** | Output | `MOTOR` | `1` = run motor, `0` = stop (commits `.tap` recording & auto-rewinds) |
| **`PA1`** | Output | `WRITE` | Rising edge (`0→1`) records elapsed 6502 cycles (`180`/`380`/`640` cycles) |
| **`PA2`** | Output | `REC` | `1` = Record, `0` = Play |
| **`PA3`** | Input | `SENSE` | `0` = tape ready, `1` = no tape / end-of-tape |
| **`CA1`** | Input | `READ` | Falling edge per replayed flux pulse (measured via VIA Timer 1) |

* **Storage:** Writes `.tap` v1 pulse files into `tapes/` on disk (`TAPE_DIR` in `config.py`).
* **Usage:** Monitor `S start end [name]`, `L [addr]`, `V [addr]`, and BASIC `SAVE "NAME"` / `LOAD`.

---

## 5. Historical CircuitPython Pico Wiring Reference

`be6502` originated on a Pimoroni Pico Plus 2 W (`rp2350b`, CircuitPython 11) before being converted to full PC Python / Pygame. For reference, the original hardware pinout was:

* **ST7796S 480×320 SPI TFT:** `SCK=GP14`, `MOSI=GP15`, `MISO=GP8`, `CS=GP13`, `DC=GP11`, `RST=GP12`.
* **Physical VIA GPIO (LEDs / HD44780 LCD):** `PB0–PB7 = GP2–GP9`, `E (PA7) = GP10`, `RW (PA6) = GP11`, `RS (PA5) = GP12`.
* **Spare Board Peripherals:** Rotary encoder (`GP3–GP5`), piezo buzzer (`GP22`), I2C1 (`GP26`/`GP27`).
