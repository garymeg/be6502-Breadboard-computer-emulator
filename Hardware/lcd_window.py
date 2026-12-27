"""
3rd Pygame SDL2 Window: Emulated HD44780 Character LCD Module.

Positioned below the VIC Video Display window, wired to the W65C22S VIA in
8-bit mode (PB0-PB7 = D0-D7, PA7 = E, PA6 = RW, PA5 = RS).

Features:
  - Authentic 5x8 dot-matrix LCD character rendering (including CGRAM $00-$07,
    display on/off, hardware underline cursor, and blinking block cursor).
  - Interactive top menu bar:
      * Size  : 1602, 2004, 4002, 1604, 2002, 0802
      * Color : Blue, Orange, Green
      * Hide  : Collapses the window down to just the menu bar (Show restores)
"""

import time
import pygame
from pygame._sdl2.video import Window, Renderer, Texture
from .lcd import LCD_PRESETS

# Ordered menu options
LCD_SIZE_ORDER = ("1602", "2004", "4002", "1604", "2002", "0802")
LCD_COLOR_ORDER = ("Green", "Blue", "Orange")

# Authentic HD44780 LCD backlight color palettes
LCD_THEMES = {
    "Green": {
        "bezel": (28, 34, 30),
        "bezel_hi": (48, 58, 50),
        "glass": (154, 198, 52),
        "dot_off": (136, 178, 44),
        "dot_on": (22, 40, 14),
        "swatch": (146, 196, 48),
    },
    "Blue": {
        "bezel": (22, 26, 36),
        "bezel_hi": (42, 50, 68),
        "glass": (18, 72, 178),
        "dot_off": (28, 86, 194),
        "dot_on": (236, 246, 255),
        "swatch": (34, 108, 224),
    },
    "Orange": {
        "bezel": (34, 26, 22),
        "bezel_hi": (58, 44, 36),
        "glass": (232, 134, 26),
        "dot_off": (208, 114, 18),
        "dot_on": (38, 18, 6),
        "swatch": (236, 140, 32),
    },
}

# Authentic 5x7 (+ 8th underline row) HD44780 ASCII font ($20..$7F), MSB bit 4 = left pixel
_HD44780_FONT = {
    0x20: (0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00),  # ' '
    0x21: (0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04, 0x00),  # '!'
    0x22: (0x0A, 0x0A, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x00),  # '"'
    0x23: (0x0A, 0x0A, 0x1F, 0x0A, 0x1F, 0x0A, 0x0A, 0x00),  # '#'
    0x24: (0x04, 0x0F, 0x14, 0x0E, 0x05, 0x1E, 0x04, 0x00),  # '$'
    0x25: (0x18, 0x19, 0x02, 0x04, 0x08, 0x13, 0x03, 0x00),  # '%'
    0x26: (0x0C, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0D, 0x00),  # '&'
    0x27: (0x0C, 0x04, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00),  # '''
    0x28: (0x02, 0x04, 0x08, 0x08, 0x08, 0x04, 0x02, 0x00),  # '('
    0x29: (0x08, 0x04, 0x02, 0x02, 0x02, 0x04, 0x08, 0x00),  # ')'
    0x2A: (0x00, 0x04, 0x15, 0x0E, 0x15, 0x04, 0x00, 0x00),  # '*'
    0x2B: (0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00, 0x00),  # '+'
    0x2C: (0x00, 0x00, 0x00, 0x00, 0x0C, 0x04, 0x08, 0x00),  # ','
    0x2D: (0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00, 0x00),  # '-'
    0x2E: (0x00, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x0C, 0x00),  # '.'
    0x2F: (0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x00, 0x00),  # '/'
    0x30: (0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E, 0x00),  # '0'
    0x31: (0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E, 0x00),  # '1'
    0x32: (0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F, 0x00),  # '2'
    0x33: (0x1F, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0E, 0x00),  # '3'
    0x34: (0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02, 0x00),  # '4'
    0x35: (0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E, 0x00),  # '5'
    0x36: (0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E, 0x00),  # '6'
    0x37: (0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08, 0x00),  # '7'
    0x38: (0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E, 0x00),  # '8'
    0x39: (0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C, 0x00),  # '9'
    0x3A: (0x00, 0x0C, 0x0C, 0x00, 0x0C, 0x0C, 0x00, 0x00),  # ':'
    0x3B: (0x00, 0x0C, 0x0C, 0x00, 0x0C, 0x04, 0x08, 0x00),  # ';'
    0x3C: (0x02, 0x04, 0x08, 0x10, 0x08, 0x04, 0x02, 0x00),  # '<'
    0x3D: (0x00, 0x00, 0x1F, 0x00, 0x1F, 0x00, 0x00, 0x00),  # '='
    0x3E: (0x08, 0x04, 0x02, 0x01, 0x02, 0x04, 0x08, 0x00),  # '>'
    0x3F: (0x0E, 0x11, 0x01, 0x02, 0x04, 0x00, 0x04, 0x00),  # '?'
    0x40: (0x0E, 0x11, 0x01, 0x0D, 0x15, 0x15, 0x0E, 0x00),  # '@'
    0x41: (0x0E, 0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x00),  # 'A'
    0x42: (0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E, 0x00),  # 'B'
    0x43: (0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E, 0x00),  # 'C'
    0x44: (0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C, 0x00),  # 'D'
    0x45: (0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F, 0x00),  # 'E'
    0x46: (0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10, 0x00),  # 'F'
    0x47: (0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F, 0x00),  # 'G'
    0x48: (0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11, 0x00),  # 'H'
    0x49: (0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E, 0x00),  # 'I'
    0x4A: (0x07, 0x02, 0x02, 0x02, 0x02, 0x12, 0x0C, 0x00),  # 'J'
    0x4B: (0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11, 0x00),  # 'K'
    0x4C: (0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F, 0x00),  # 'L'
    0x4D: (0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11, 0x00),  # 'M'
    0x4E: (0x11, 0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x00),  # 'N'
    0x4F: (0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E, 0x00),  # 'O'
    0x50: (0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10, 0x00),  # 'P'
    0x51: (0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D, 0x00),  # 'Q'
    0x52: (0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11, 0x00),  # 'R'
    0x53: (0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E, 0x00),  # 'S'
    0x54: (0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x00),  # 'T'
    0x55: (0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E, 0x00),  # 'U'
    0x56: (0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04, 0x00),  # 'V'
    0x57: (0x11, 0x11, 0x11, 0x15, 0x15, 0x15, 0x0A, 0x00),  # 'W'
    0x58: (0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11, 0x00),  # 'X'
    0x59: (0x11, 0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x00),  # 'Y'
    0x5A: (0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F, 0x00),  # 'Z'
    0x5B: (0x0E, 0x08, 0x08, 0x08, 0x08, 0x08, 0x0E, 0x00),  # '['
    0x5C: (0x00, 0x10, 0x08, 0x04, 0x02, 0x01, 0x00, 0x00),  # '\'
    0x5D: (0x0E, 0x02, 0x02, 0x02, 0x02, 0x02, 0x0E, 0x00),  # ']'
    0x5E: (0x04, 0x0A, 0x11, 0x00, 0x00, 0x00, 0x00, 0x00),  # '^'
    0x5F: (0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F, 0x00),  # '_'
    0x60: (0x08, 0x04, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00),  # '`'
    0x61: (0x00, 0x00, 0x0E, 0x01, 0x0F, 0x11, 0x0F, 0x00),  # 'a'
    0x62: (0x10, 0x10, 0x16, 0x19, 0x11, 0x11, 0x1E, 0x00),  # 'b'
    0x63: (0x00, 0x00, 0x0E, 0x10, 0x10, 0x11, 0x0E, 0x00),  # 'c'
    0x64: (0x01, 0x01, 0x0D, 0x13, 0x11, 0x11, 0x0F, 0x00),  # 'd'
    0x65: (0x00, 0x00, 0x0E, 0x11, 0x1F, 0x10, 0x0E, 0x00),  # 'e'
    0x66: (0x06, 0x09, 0x08, 0x1C, 0x08, 0x08, 0x08, 0x00),  # 'f'
    0x67: (0x00, 0x0F, 0x11, 0x11, 0x0F, 0x01, 0x0E, 0x00),  # 'g'
    0x68: (0x10, 0x10, 0x16, 0x19, 0x11, 0x11, 0x11, 0x00),  # 'h'
    0x69: (0x04, 0x00, 0x0C, 0x04, 0x04, 0x04, 0x0E, 0x00),  # 'i'
    0x6A: (0x02, 0x00, 0x06, 0x02, 0x02, 0x12, 0x0C, 0x00),  # 'j'
    0x6B: (0x10, 0x10, 0x12, 0x14, 0x18, 0x14, 0x12, 0x00),  # 'k'
    0x6C: (0x0C, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E, 0x00),  # 'l'
    0x6D: (0x00, 0x00, 0x1A, 0x15, 0x15, 0x11, 0x11, 0x00),  # 'm'
    0x6E: (0x00, 0x00, 0x16, 0x19, 0x11, 0x11, 0x11, 0x00),  # 'n'
    0x6F: (0x00, 0x00, 0x0E, 0x11, 0x11, 0x11, 0x0E, 0x00),  # 'o'
    0x70: (0x00, 0x00, 0x1E, 0x11, 0x1E, 0x10, 0x10, 0x00),  # 'p'
    0x71: (0x00, 0x00, 0x0D, 0x13, 0x0F, 0x01, 0x01, 0x00),  # 'q'
    0x72: (0x00, 0x00, 0x16, 0x19, 0x10, 0x10, 0x10, 0x00),  # 'r'
    0x73: (0x00, 0x00, 0x0E, 0x10, 0x0E, 0x01, 0x1E, 0x00),  # 's'
    0x74: (0x08, 0x08, 0x1C, 0x08, 0x08, 0x09, 0x06, 0x00),  # 't'
    0x75: (0x00, 0x00, 0x11, 0x11, 0x11, 0x13, 0x0D, 0x00),  # 'u'
    0x76: (0x00, 0x00, 0x11, 0x11, 0x11, 0x0A, 0x04, 0x00),  # 'v'
    0x77: (0x00, 0x00, 0x11, 0x11, 0x15, 0x15, 0x0A, 0x00),  # 'w'
    0x78: (0x00, 0x00, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x00),  # 'x'
    0x79: (0x00, 0x00, 0x11, 0x11, 0x0F, 0x01, 0x0E, 0x00),  # 'y'
    0x7A: (0x00, 0x00, 0x1F, 0x02, 0x04, 0x08, 0x1F, 0x00),  # 'z'
    0x7B: (0x02, 0x04, 0x04, 0x08, 0x04, 0x04, 0x02, 0x00),  # '{'
    0x7C: (0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x00),  # '|'
    0x7D: (0x08, 0x04, 0x04, 0x02, 0x04, 0x04, 0x08, 0x00),  # '}'
    0x7E: (0x00, 0x04, 0x02, 0x1F, 0x02, 0x04, 0x00, 0x00),  # '->' (HD44780 right arrow)
    0x7F: (0x00, 0x04, 0x08, 0x1F, 0x08, 0x04, 0x00, 0x00),  # '<-' (HD44780 left arrow)
    0xFF: (0x1F, 0x1F, 0x1F, 0x1F, 0x1F, 0x1F, 0x1F, 0x1F),  # Full solid block
}


class PygameLCDWindow:
    """
    3rd Pygame SDL2 window emulating an HD44780 Character LCD module with
    selectable geometry (1602/2004/4002/1604/2002/0802), backlight colors
    (Green/Blue/Orange), and Hide/Show collapse to menu bar.
    """

    MENU_H = 28
    MIN_W = 356

    def __init__(
        self,
        lcd,
        size_preset="1602",
        color_name="Green",
        collapsed=False,
        position=None,
        min_refresh_s=1.0 / 30.0,
        on_setting_changed=None,
        on_size_changed=None,
    ):
        self.lcd = lcd
        self.size_preset = size_preset if size_preset in LCD_PRESETS else "1602"
        self.color_name = color_name if color_name in LCD_THEMES else "Green"
        self.collapsed = bool(collapsed)
        self.min_refresh_s = min_refresh_s
        self._on_setting_changed = on_setting_changed
        self._on_size_changed = on_size_changed

        cols, rows = LCD_PRESETS[self.size_preset]
        self.lcd.set_geometry(cols, rows)

        self._menu_font = pygame.font.SysFont("segoeui,consolas,arial,sans-serif", 13)
        self._open_menu = None  # None, "size", or "color"
        self._hover_pos = (-1, -1)
        self._btn_size = pygame.Rect(6, 3, 96, 22)
        self._btn_color = pygame.Rect(108, 3, 104, 22)
        self._btn_mode = pygame.Rect(218, 3, 62, 22)
        self._btn_hide = pygame.Rect(292, 3, 58, 22)
        self._dropdown_items = []  # list of (pygame.Rect, kind, value)

        self._blink_on = True
        self._last_blink = time.monotonic()
        self._last_refresh = 0.0
        self._dirty = True
        self._closed = False
        self.visible = True

        win_w, win_h = self._compute_window_size()
        kwargs = {"size": (win_w, win_h), "resizable": False, "borderless": True}
        if position is not None:
            kwargs["position"] = position
        self.window = Window(self._make_title(), **kwargs)
        self.renderer = Renderer(self.window)
        self.renderer.draw_color = (20, 24, 28, 255)

        self._surface = pygame.Surface((win_w, win_h))
        self._texture = Texture.from_surface(self.renderer, self._surface)
        self._sync_button_rects(win_w)
        self.flush(force=True)

    def _make_title(self):
        wire = "4-BIT PORTB" if self.lcd.wiring_mode == "4bit" else "8-BIT PA+PB"
        return f"BE6502 HD44780 LCD ({self.size_preset} - {self.color_name} - {wire})"

    def _dot_metrics(self):
        cols = self.lcd.cols
        if cols >= 40:
            return 2, 3, 3, 4   # dot=2px, step=3px -> 15x24 cell, 3px col gap, 4px row gap
        return 3, 4, 4, 6       # dot=3px, step=4px -> 20x32 cell, 4px col gap, 6px row gap

    def expanded_height(self):
        """Return full (uncollapsed) window height for the current LCD size preset."""
        dot, step, _col_gap, row_gap = self._dot_metrics()
        cell_h = 8 * step - (step - dot)
        glass_pad_y = 10
        bezel_pad = 10
        glass_h = self.lcd.rows * cell_h + (self.lcd.rows - 1) * row_gap + glass_pad_y * 2
        return self.MENU_H + glass_h + bezel_pad * 2

    def _compute_window_size(self):
        dot, step, col_gap, row_gap = self._dot_metrics()
        cell_w = 5 * step - (step - dot)
        glass_pad_x = 12
        bezel_pad = 10

        glass_w = self.lcd.cols * cell_w + (self.lcd.cols - 1) * col_gap + glass_pad_x * 2

        full_w = max(self.MIN_W, glass_w + bezel_pad * 2)
        if self.collapsed:
            return full_w, self.MENU_H
        return full_w, self.expanded_height()

    def _sync_button_rects(self, win_w):
        self._btn_size = pygame.Rect(6, 3, 96, 22)
        self._btn_color = pygame.Rect(108, 3, 104, 22)
        self._btn_mode = pygame.Rect(218, 3, 62, 22)
        self._btn_hide = pygame.Rect(win_w - 64, 3, 58, 22)

    def _resize_window(self):
        win_w, win_h = self._compute_window_size()
        self.window.size = (win_w, win_h)
        self.window.title = self._make_title()
        self._surface = pygame.Surface((win_w, win_h))
        self._texture = Texture.from_surface(self.renderer, self._surface)
        self._sync_button_rects(win_w)
        self._dirty = True
        self.flush(force=True)

    def _save_opt(self, key, val):
        if self._on_setting_changed is not None:
            self._on_setting_changed(key, val)

    def set_size_preset(self, preset):
        if preset not in LCD_PRESETS:
            return
        self.size_preset = preset
        cols, rows = LCD_PRESETS[preset]
        self.lcd.set_geometry(cols, rows)
        self._open_menu = None
        if self.collapsed:
            self.collapsed = False
            self._save_opt("lcd_collapsed", False)
        self._save_opt("lcd_size", preset)
        self._resize_window()
        if self._on_size_changed is not None:
            self._on_size_changed(self.expanded_height())

    def set_color(self, color_name):
        if color_name not in LCD_THEMES:
            return
        self.color_name = color_name
        self._open_menu = None
        self.window.title = self._make_title()
        self._save_opt("lcd_color", color_name)
        self._dirty = True
        self.flush(force=True)

    def set_wiring_mode(self, mode):
        self.lcd.set_wiring_mode(mode)
        self._open_menu = None
        self.window.title = self._make_title()
        self._save_opt("lcd_wiring", self.lcd.wiring_mode)
        self._dirty = True
        self.flush(force=True)

    def toggle_wiring_mode(self):
        new_mode = "4bit" if self.lcd.wiring_mode == "8bit" else "8bit"
        self.set_wiring_mode(new_mode)

    def set_collapsed(self, collapsed):
        collapsed = bool(collapsed)
        if collapsed != self.collapsed:
            self.collapsed = collapsed
            self._open_menu = None
            self._save_opt("lcd_collapsed", collapsed)
            self._resize_window()

    def handle_mouse_motion(self, pos):
        self._hover_pos = pos
        if self._open_menu is not None or pos[1] <= self.MENU_H:
            self._dirty = True

    def handle_mouse_down(self, pos, button=1):
        if button != 1:
            return False

        # 1. Check active dropdown items first
        if self._open_menu is not None:
            for rect, kind, val in self._dropdown_items:
                if rect.collidepoint(pos):
                    if kind == "size":
                        self.set_size_preset(val)
                    elif kind == "color":
                        self.set_color(val)
                    return True

        # 2. Check menu bar buttons
        if self._btn_hide.collidepoint(pos):
            self.set_collapsed(not self.collapsed)
            return True

        if self._btn_mode.collidepoint(pos):
            self.toggle_wiring_mode()
            return True

        if self._btn_size.collidepoint(pos):
            if self.collapsed:
                self.collapsed = False
                self._save_opt("lcd_collapsed", False)
                self._open_menu = "size"
                self._resize_window()
            else:
                self._open_menu = None if self._open_menu == "size" else "size"
                self._dirty = True
                self.flush(force=True)
            return True

        if self._btn_color.collidepoint(pos):
            if self.collapsed:
                self.collapsed = False
                self._save_opt("lcd_collapsed", False)
                self._open_menu = "color"
                self._resize_window()
            else:
                self._open_menu = None if self._open_menu == "color" else "color"
                self._dirty = True
                self.flush(force=True)
            return True

        # Clicking elsewhere dismisses any open dropdown
        if self._open_menu is not None:
            self._open_menu = None
            self._dirty = True
            self.flush(force=True)
            return True

        return False

    def _get_glyph(self, code):
        code &= 0xFF
        if code < 0x10:
            # CGRAM custom 5x8 glyphs ($00-$07 mirrored at $08-$0F)
            off = (code & 0x07) * 8
            return self.lcd.cgram[off : off + 8]
        return _HD44780_FONT.get(code, _HD44780_FONT[0x20])

    def _draw_menu_bar(self, win_w):
        surf = self._surface
        font = self._menu_font
        hx, hy = self._hover_pos

        pygame.draw.rect(surf, (34, 39, 46), (0, 0, win_w, self.MENU_H))
        pygame.draw.line(surf, (62, 70, 82), (0, self.MENU_H - 1), (win_w, self.MENU_H - 1), 1)

        def draw_btn(rect, label, active=False, accent=False):
            hovered = rect.collidepoint(hx, hy)
            if active:
                bg = (58, 92, 138)
            elif accent:
                bg = (46, 108, 72) if hovered else (38, 88, 60)
            else:
                bg = (54, 62, 74) if hovered else (44, 50, 60)
            pygame.draw.rect(surf, bg, rect, border_radius=4)
            pygame.draw.rect(surf, (84, 94, 110), rect, 1, border_radius=4)
            txt = font.render(label, True, (232, 238, 244))
            tx = rect.x + (rect.w - txt.get_width()) // 2
            ty = rect.y + (rect.h - txt.get_height()) // 2
            surf.blit(txt, (tx, ty))

        draw_btn(self._btn_size, f"Size: {self.size_preset} v", active=(self._open_menu == "size"))
        draw_btn(self._btn_color, f"Color: {self.color_name} v", active=(self._open_menu == "color"))

        # Clickable 8-BIT (PB+PA) <-> 4-BIT (PORTB-only) wiring toggle button
        is_4bit = (self.lcd.wiring_mode == "4bit")
        draw_btn(self._btn_mode, "4-BIT" if is_4bit else "8-BIT", active=is_4bit)

        draw_btn(self._btn_hide, "Show" if self.collapsed else "Hide", accent=self.collapsed)

    def _draw_lcd_panel(self, win_w, win_h):
        surf = self._surface
        theme = LCD_THEMES[self.color_name]

        # Outer bezel
        panel_rect = pygame.Rect(0, self.MENU_H, win_w, win_h - self.MENU_H)
        pygame.draw.rect(surf, theme["bezel"], panel_rect)

        dot, step, col_gap, row_gap = self._dot_metrics()
        cell_w = 5 * step - (step - dot)
        cell_h = 8 * step - (step - dot)
        glass_pad_x = 12
        glass_pad_y = 10

        grid_w = self.lcd.cols * cell_w + (self.lcd.cols - 1) * col_gap
        grid_h = self.lcd.rows * cell_h + (self.lcd.rows - 1) * row_gap
        glass_w = grid_w + glass_pad_x * 2
        glass_h = grid_h + glass_pad_y * 2
        gx = (win_w - glass_w) // 2
        gy = self.MENU_H + (win_h - self.MENU_H - glass_h) // 2

        # Inner recessed frame & backlit LCD glass
        pygame.draw.rect(surf, theme["bezel_hi"], (gx - 3, gy - 3, glass_w + 6, glass_h + 6), border_radius=5)
        pygame.draw.rect(surf, theme["glass"], (gx, gy, glass_w, glass_h), border_radius=3)

        grid, cursor_pos = self.lcd.get_visible_grid()
        disp_on = self.lcd.display_on
        cur_on = self.lcd.cursor_on
        blk_on = self.lcd.blink_on and self._blink_on
        dot_off = theme["dot_off"]
        dot_on = theme["dot_on"]

        start_x = gx + glass_pad_x
        start_y = gy + glass_pad_y

        for r in range(self.lcd.rows):
            cy = start_y + r * (cell_h + row_gap)
            row_bytes = grid[r]
            for c in range(self.lcd.cols):
                cx = start_x + c * (cell_w + col_gap)
                is_cur = (cursor_pos == (r, c)) and disp_on
                glyph = self._get_glyph(row_bytes[c]) if disp_on else None
                for py in range(8):
                    bits = glyph[py] if glyph is not None else 0
                    if is_cur:
                        if blk_on:
                            bits = 0x1F
                        elif cur_on and py == 7:
                            bits = 0x1F
                    dy = cy + py * step
                    for px in range(5):
                        color = dot_on if (bits & (0x10 >> px)) else dot_off
                        pygame.draw.rect(surf, color, (cx + px * step, dy, dot, dot))

    def _draw_dropdown(self):
        self._dropdown_items = []
        if self._open_menu is None or self.collapsed:
            return

        surf = self._surface
        font = self._menu_font
        hx, hy = self._hover_pos

        if self._open_menu == "size":
            # 2-column x 3-row popup so it fits cleanly inside even 4002 height
            item_w, item_h, pad = 68, 22, 4
            pop_w = item_w * 2 + pad * 3
            pop_h = item_h * 3 + pad * 4
            px = self._btn_size.x
            py = self.MENU_H + 2
            pop = pygame.Rect(px, py, pop_w, pop_h)
            pygame.draw.rect(surf, (30, 35, 42), pop, border_radius=5)
            pygame.draw.rect(surf, (100, 114, 132), pop, 1, border_radius=5)
            for idx, name in enumerate(LCD_SIZE_ORDER):
                col = idx % 2
                row = idx // 2
                r = pygame.Rect(px + pad + col * (item_w + pad), py + pad + row * (item_h + pad), item_w, item_h)
                selected = (name == self.size_preset)
                hovered = r.collidepoint(hx, hy)
                bg = (58, 102, 152) if selected else ((56, 64, 76) if hovered else (40, 46, 56))
                pygame.draw.rect(surf, bg, r, border_radius=3)
                lbl = f"* {name}" if selected else name
                txt = font.render(lbl, True, (240, 245, 250))
                surf.blit(txt, (r.x + (r.w - txt.get_width()) // 2, r.y + (r.h - txt.get_height()) // 2))
                self._dropdown_items.append((r, "size", name))

        elif self._open_menu == "color":
            item_w, item_h, pad = 104, 22, 4
            pop_w = item_w + pad * 2
            pop_h = item_h * len(LCD_COLOR_ORDER) + pad * (len(LCD_COLOR_ORDER) + 1)
            px = self._btn_color.x
            py = self.MENU_H + 2
            pop = pygame.Rect(px, py, pop_w, pop_h)
            pygame.draw.rect(surf, (30, 35, 42), pop, border_radius=5)
            pygame.draw.rect(surf, (100, 114, 132), pop, 1, border_radius=5)
            for idx, cname in enumerate(LCD_COLOR_ORDER):
                r = pygame.Rect(px + pad, py + pad + idx * (item_h + pad), item_w, item_h)
                selected = (cname == self.color_name)
                hovered = r.collidepoint(hx, hy)
                bg = (58, 102, 152) if selected else ((56, 64, 76) if hovered else (40, 46, 56))
                pygame.draw.rect(surf, bg, r, border_radius=3)
                # Color preview swatch
                sw = pygame.Rect(r.x + 6, r.y + 5, 12, 12)
                pygame.draw.rect(surf, LCD_THEMES[cname]["swatch"], sw, border_radius=2)
                pygame.draw.rect(surf, (220, 226, 232), sw, 1, border_radius=2)
                lbl = f"{cname} *" if selected else cname
                txt = font.render(lbl, True, (240, 245, 250))
                surf.blit(txt, (r.x + 24, r.y + (r.h - txt.get_height()) // 2))
                self._dropdown_items.append((r, "color", cname))

    def set_visible(self, visible):
        visible = bool(visible)
        if self._closed or visible == self.visible:
            return
        self.visible = visible
        try:
            if visible:
                self.window.show()
                self._dirty = True
                self.flush(force=True)
            else:
                self._open_menu = None
                self.window.hide()
        except Exception:
            pass

    def present(self):
        if self._closed or not self.visible:
            return
        self.renderer.clear()
        self._texture.draw()
        self.renderer.present()

    def flush(self, force=False):
        if self._closed or not self.visible:
            return False

        now = time.monotonic()
        if self.lcd.blink_on and not self.collapsed:
            if (now - self._last_blink) >= 0.5:
                self._last_blink = now
                self._blink_on = not self._blink_on
                self._dirty = True

        if not self._dirty and not self.lcd.dirty:
            return False
        if not force and (now - self._last_refresh) < self.min_refresh_s:
            return False

        win_w, win_h = self._surface.get_size()
        self._draw_menu_bar(win_w)
        if not self.collapsed:
            self._draw_lcd_panel(win_w, win_h)
            self._draw_dropdown()
        else:
            self._dropdown_items = []

        self._dirty = False
        self.lcd.dirty = False
        # Subtle 1px outer border so borderless window edges stay crisp
        pygame.draw.rect(self._surface, (76, 86, 98), (0, 0, win_w, win_h), 1)
        self._texture.update(self._surface)
        self.present()
        self._last_refresh = now
        return True

    def close(self):
        if not self._closed:
            self._closed = True
            try:
                self.window.destroy()
            except Exception:
                pass
