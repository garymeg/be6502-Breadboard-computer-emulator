"""
Configuration for the Ben Eater 6502 Computer Emulator (PC Python / Pygame).

Stages match Ben Eater's 6502 video series:
  1: NOP sled (data bus hardwired to $EA, address bus counting up)
  2: ROM + VIA (blinking LEDs on PORTB $6000)
  3: RAM + VIA + LCD (stack, subroutines, HD44780 16x2 LCD)
  4: Full build with 6551 ACIA UART over Pygame Serial Console & Keyboard
"""

import json
import os

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Combined Action Replay 65C02 Monitor and Microsoft BASIC 32 KB ROM (default fallback)
ROM_PATH = os.path.join(BASE_DIR, "roms", "ar_basic.bin")

# Persistent user settings (remembers last ROM, View toggles, LCD size/color/wiring/collapse, etc.)
STATE_FILE = os.path.join(BASE_DIR, ".be6502_state.json")


def load_state():
    """Load persistent UI/hardware settings dict from STATE_FILE."""
    try:
        with open(STATE_FILE, "r", encoding="utf-8") as f:
            data = json.load(f)
        if isinstance(data, dict):
            return data
    except Exception:
        pass
    return {}


def save_state(updates):
    """Merge `updates` dict into STATE_FILE and persist cleanly."""
    if not updates:
        return
    try:
        data = load_state()
        data.update(updates)
        with open(STATE_FILE, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2, sort_keys=True)
    except Exception:
        pass


def get_setting(key, default=None):
    """Read a single persisted user setting, returning `default` if unset."""
    return load_state().get(key, default)


def set_setting(key, value):
    """Persist a single user setting immediately to STATE_FILE."""
    save_state({key: value})


def get_last_rom_path():
    """Return the last ROM path used if it still exists on disk, else default ROM_PATH."""
    saved = get_setting("last_rom")
    if saved and os.path.isfile(saved):
        return saved
    return ROM_PATH


def save_last_rom_path(path):
    """Persist the most recently selected ROM path for future launches."""
    if path:
        set_setting("last_rom", os.path.abspath(path))

# Hardware stage (1..4). Stage 4 enables all chips including ACIA UART.
STAGE = 4

# Optional debug trace output to host console
TRACE_CPU = False
PRINT_LCD_TO_CONSOLE = False

# Emulated CPU clock frequency in Hz (1_000_000 = authentic 1 MHz Ben Eater 6502).
# 3 Fast (MHz) + 3 Medium (kHz) + 3 Slow (Hz) + 0 Hz (Halt / Single-Step)
CPU_SPEED_PRESETS_HZ = (
    4_000_000,  # 4 MHz (Fast)
    2_000_000,  # 2 MHz (Fast)
    1_000_000,  # 1 MHz (Fast - default)
    100_000,    # 100 kHz (Med)
    10_000,     # 10 kHz (Med)
    1_000,      # 1 kHz (Med)
    100,        # 100 Hz (Slow)
    10,         # 10 Hz (Slow)
    1,          # 1 Hz (Slow)
    0,          # 0 Hz (Halt / Single-Step)
)
TARGET_CPU_HZ = 1_000_000

# Optional per-instruction delay in seconds (normally 0.0; use TARGET_CPU_HZ for pacing)
CLOCK_DELAY = 0.0

# How often (in CPU steps) to poll ACIA keyboard input inside a frame slice
IO_POLL_INTERVAL = 256

# Virtual Datasette tape drive settings (attached to VIA PA0-PA3 + CA1)
TAPE_DIR = os.path.join(BASE_DIR, "tapes")
DEFAULT_TAPE = "default.tap"
TAPE_VERBOSE = True

# Optional memory-mapped VIC / CRTC Video Chip ($4000-$47FF, $4900-$497F, $4C00-$4FFF)
# Set ENABLE_VIC = False to unmap VIC (leaves SID at $4800 independent).
ENABLE_VIC = True
VIC_ENABLE_DISPLAY = True
VIC_MIRROR_SERIAL = True     # Reflect ACIA serial output on VIC screen (CTRL bit 5)
VIC_ZOOM_2X = False          # False = 40x25 @ 1x (slim border); True = 29x19 @ 2x zoom
VIC_FRAME_CYCLES = 16667     # ~60 Hz VBLANK at 1 MHz
VIC_REFRESH_INTERVAL = 1.0 / 60.0
VIC_WINDOW_SCALE = 2         # 2x = 640x512 playfield + permanent border (resizable!)
VIC_BORDER_PX = 16           # Permanent pixel border around VIC playfield (8/16/24/32)
VIC_INTEGER_SCALE = False    # False = smooth aspect-locked expand; True = step by integer multiples

# Optional MOS 6581/8580 SID Sound Chip ($4800-$481F, exact Ben Eater address)
ENABLE_SID = True
SID_ENABLE_AUDIO = True
SID_CLOCK_HZ = 1_000_000     # 1 MHz Ben Eater clock
SID_SAMPLE_RATE = 44100

# Second Pygame window emulating the VT100/ANSI Serial Console (ACIA 6551)
ENABLE_SERIAL_WINDOW = True
SERIAL_COLS = 80
SERIAL_ROWS = 25
SERIAL_FONT_SIZE = 16
SERIAL_ECHO_STDOUT = False

# Automatically switch OS Caps Lock ON when starting the emulator and OFF on exit (Windows)
AUTO_CAPS_LOCK = True

# Keep all Pygame emulator windows Always On Top (toggled via View -> Always On Top)
ALWAYS_ON_TOP = False

# 3rd Pygame window emulating the HD44780 Character LCD
ENABLE_LCD_WINDOW = True
LCD_SIZE = "1602"            # Presets: "1602", "2004", "4002", "1604", "2002", "0802"
LCD_COLOR = "Green"          # Backlight themes: "Green", "Blue", "Orange"
LCD_WIRING = "8bit"          # "8bit" (PB0-7 + PA7/6/5) or "4bit" (PORTB-only: PB0-3=D4-7, PB4=RS, PB5=RW, PB6=E)

# 4th Pygame window emulating 8/16 breadboard LEDs on VIA Port B / Port A
ENABLE_LED_WINDOW = True
LED_PORT = "B"               # "B", "A", or "Both" (Port A on left, Port B on right)
LED_COLOR = "Red"            # "Red", "Green", "Blue", "Yellow", "Orange", "White"
