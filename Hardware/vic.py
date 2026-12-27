"""
BE6502 VIC / CRTC Memory-Mapped Video Chip ($4000-$4FFF, 4 KB).

Drops cleanly into the unused $4000-$4FFF slot of Ben Eater's 6502 memory map
with zero modifications to RAM, ACIA, VIA, LCD, Tape, BASIC, or Monitor.

Memory Map ($4000-$4FFF):
  $4000-$43E7 (1000 B): 40x25 Screen RAM (bit 7=0 -> fixed ROM; bit 7=1 -> RAM)
  $43E8-$43FF (  24 B): Spare Screen RAM
  $4400-$47E7 (1000 B): 40x25 Color RAM (lo nibble = FG 0-15, hi nibble = BG 0-15)
  $47E8-$47FF (  24 B): Spare Color RAM
  $4800-$48FF ( 256 B): MOS 6581 SID Sound Chip ($4800-$481F, handled by sid.py)
  $4900-$490F (  16 B): VIC Control, Cursor, Status, Frame, Blitter, PutChar & Hi-Res GFX Regs
  $4910-$493F (  48 B): 16-Color Programmable RGB888 Palette (3 bytes/color)
  $4940-$497F (  64 B): 8 Hardware Sprites (8 bytes each)
  $4C00-$4FFF (1024 B): Custom Charset RAM (128 x 8B glyphs for chars $80-$FF)

Hi-Res Bitmap Mode (CTRL bit 6 = $40):
  - Internal 320x200 16-color framebuffer (64,000 pixels, 1 byte/pixel, zero attribute clash).
  - Controlled via $490A (GFX_XL), $490B (GFX_XH), $490C (GFX_Y), $490D (GFX_PIX R/W),
    and $490E (GFX_CTRL auto-increment: 0=none, 1=inc X, 2=inc Y).
  - Hardware Sprites 0-7 composite cleanly on top of the 320x200 bitmap!

Hybrid Charset Behavior:
  - Characters $00-$7F ALWAYS decode from internal ROM_CHARSET_LOWER so ASCII
    text can never be corrupted.
  - Characters $80-$FF decode from Custom Charset RAM ($4C00-$4FFF).
  - Hard boot / power-on copies ROM_CHARSET_UPPER into $4C00-$4FFF so all 256
    glyphs are usable immediately.
  - Soft reset (soft_reset()) preserves $4C00-$4FFF (and screen/color RAM).
"""

import time
from .charset import (
    ROM_CHARSET_LOWER,
    ROM_CHARSET_UPPER,
    BBC_MICRO_PALETTE,
    BBC_FONT_8X8,
    BBC_TELETEXT_FONT,
)

# Authentic Acorn BBC Micro CRTC Mode Specifications (enabled via $490F = $80 | mode):
# mode: (pix_w, pix_h, cols, rows, cell_h, is_gfx, is_mono, teletext)
BBC_MODE_SPECS = {
    0: (640, 256, 80, 32,  8, True,  True,  False),  # 80x32 text, 640x256 2-col hi-res
    1: (320, 256, 40, 32,  8, True,  False, False),  # 40x32 text, 320x256 4/16-col graphics
    2: (160, 256, 20, 32,  8, True,  False, False),  # 20x32 text, 160x256 wide 8/16-col
    3: (640, 250, 80, 25, 10, False, True,  False),  # 80x25 spaced text (2px gaps), 2-col
    4: (320, 256, 40, 32,  8, True,  True,  False),  # 40x32 text, 320x256 2-col graphics
    5: (160, 256, 20, 32,  8, True,  False, False),  # 20x32 text, 160x256 wide 4/16-col
    6: (320, 250, 40, 25, 10, False, True,  False),  # 40x25 spaced text (2px gaps), 2-col
    7: (320, 250, 40, 25, 10, False, False, True),   # 40x25 SAA5050 Teletext, 8-col
}

# Classic Commodore 64 (Colodore) 16-color default palette
DEFAULT_C64_PALETTE = (
    0x000000,  #  0: Black
    0xFFFFFF,  #  1: White
    0x813338,  #  2: Red
    0x75CEC8,  #  3: Cyan
    0x8E3C97,  #  4: Purple
    0x56AC4D,  #  5: Green
    0x2E2C9B,  #  6: Blue
    0xEDF171,  #  7: Yellow
    0x8E5029,  #  8: Orange
    0x553800,  #  9: Brown
    0xC46C71,  # 10: Light Red
    0x4A4A4A,  # 11: Dark Grey
    0x7B7B7B,  # 12: Medium Grey
    0xA9FF9F,  # 13: Light Green
    0x706DEB,  # 14: Light Blue
    0xB2B2B2,  # 15: Light Grey
)


class VIC:
    BASE_ADDR = 0x4000
    END_ADDR = 0x4FFF

    COLS = 40
    ROWS = 25
    SCREEN_BYTES = COLS * ROWS  # 1000
    HIRES_W = 320
    HIRES_H = 200
    HIRES_BYTES = HIRES_W * HIRES_H  # 64000

    # Register offsets (relative to $4000)
    OFF_SCREEN   = 0x000
    OFF_COLOR    = 0x400
    OFF_CTRL     = 0x900
    OFF_BORDER   = 0x901
    OFF_BGCOL    = 0x902
    OFF_STATUS   = 0x903
    OFF_FRAME    = 0x904
    OFF_CUR_X    = 0x905
    OFF_CUR_Y    = 0x906
    OFF_CMD      = 0x907
    OFF_FGCOL    = 0x908
    OFF_PUTCH    = 0x909
    OFF_GFX_XL   = 0x90A
    OFF_GFX_XH   = 0x90B
    OFF_GFX_Y    = 0x90C
    OFF_GFX_PIX  = 0x90D
    OFF_GFX_CTRL = 0x90E
    OFF_BBC_MODE = 0x90F  # Bit 7 = enable BBC CRTC mode; bits 2..0 = BBC Mode 0..7
    OFF_PALETTE  = 0x910
    OFF_SPRITES  = 0x940
    OFF_BBC_GCH  = 0x980  # Write ch to plot transparent 8x8 glyph at (gfx_x, gfx_y) (VDU 5)
    OFF_TWIN_L   = 0x981  # BBC text window left column   (VDU 28)
    OFF_TWIN_B   = 0x982  # BBC text window bottom row    (VDU 28)
    OFF_TWIN_R   = 0x983  # BBC text window right column  (VDU 28)
    OFF_TWIN_T   = 0x984  # BBC text window top row       (VDU 28)
    OFF_CHAR_RAM = 0xC00

    # CTRL register bits
    CTRL_ENABLE     = 0x01  # Display enabled
    CTRL_ZOOM_2X    = 0x02  # 0 = 40x25 (1x, slim border), 1 = 29x19 (2x, 8px border)
    CTRL_VBLANK_IRQ = 0x04  # Assert CPU IRQ on VBLANK
    CTRL_CUR_EN     = 0x08  # Show hardware text cursor
    CTRL_CUR_BLINK  = 0x10  # Blink hardware text cursor
    CTRL_MIRROR_SER = 0x20  # Mirror ACIA serial TX output to VIC console (PUTCH)
    CTRL_HIRES      = 0x40  # 1 = 320x200 16-color Hi-Res Bitmap Mode (0 = Text/Tile)

    # STATUS register bits
    STATUS_IN_VBLANK = 0x01
    STATUS_IRQ       = 0x80

    # CMD register values ($4907)
    CMD_CLEAR           = 0x01
    CMD_SCROLL_UP       = 0x02
    CMD_LOAD_UPPER_ROM  = 0x03
    CMD_LOAD_LOWER_ROM  = 0x04
    CMD_LOAD_INVERT_ROM = 0x05
    CMD_REDRAW          = 0x06
    CMD_CLEAR_HIRES     = 0x07
    CMD_RECOLOR_BG      = 0x08

    def __init__(
        self,
        backend=None,
        frame_cycles=16667,
        min_refresh_s=0.05,
        mirror_serial=True,
        zoom_2x=False,
    ):
        self.backend = backend
        self.frame_cycles = frame_cycles
        self.min_refresh_s = min_refresh_s
        self.mirror_serial_default = mirror_serial
        self.zoom_2x_default = zoom_2x

        # 4 KB backing memories + internal 320x200 Hi-Res 16-color VRAM
        self.screen = bytearray(1024)
        self.color = bytearray(1024)
        self.char_ram = bytearray(1024)  # $4C00-$4FFF (chars $80-$FF)
        self.hires_fb = bytearray(self.HIRES_BYTES)
        self._hires_bg = 0
        self.gfx_x = 0
        self.gfx_y = 0
        self.gfx_ctrl = 0
        self._hires_dirty = False
        # Acorn BBC Micro CRTC Mode 0..7 state ($490F)
        self.bbc_mode_reg = 0
        self.bbc_active = False
        self.bbc_mode = 7
        self.bbc_w = 320
        self.bbc_h = 250
        self.bbc_cols = 40
        self.bbc_rows = 25
        self.bbc_cell_h = 10
        self.bbc_is_gfx = False
        self.bbc_is_mono = False
        self.bbc_teletext = True
        self.bbc_fb = bytearray()
        self._bbc_bg = 0
        self._bbc_dirty = False
        self.bbc_tw_l = 0
        self.bbc_tw_b = 24
        self.bbc_tw_r = 39
        self.bbc_tw_t = 0
        self.palette_bytes = bytearray(48)
        self.palette_rgb = [0] * 16
        self.sprites = bytearray(64)     # 8 sprites x 8 bytes

        # Registers
        self.ctrl = (
            self.CTRL_ENABLE
            | self.CTRL_CUR_EN
            | self.CTRL_CUR_BLINK
            | (self.CTRL_ZOOM_2X if zoom_2x else 0)
            | (self.CTRL_MIRROR_SER if mirror_serial else 0)
        )
        self.border_col = 14
        self.bg_col = 6
        self.fg_col = 14
        self.cur_x = 0
        self.cur_y = 0
        self.gfx_x = 0
        self.gfx_y = 0
        self.gfx_ctrl = 0
        self._hires_bg = 0
        self.hires_fb[:] = bytes((0,)) * self.HIRES_BYTES
        self._hires_dirty = False
        self.bbc_mode_reg = 0
        self.bbc_active = False
        self._bbc_dirty = False
        self.frame = 0
        self._vblank_irq_flag = False
        self._in_vblank = False
        self._cycle_accum = 0
        now = time.monotonic()
        self._last_refresh = now
        self._last_blink = now
        self._esc_state = 0

        # Dirty tracking for fast incremental display updates
        self._full_redraw = True
        self._needs_refresh = False
        self._dirty_cells = set()
        self._dirty_glyphs = set()
        self._dirty_sprites = 0xFF
        self._dirty_palette = 0xFFFF
        self._border_dirty = True
        self._ctrl_dirty = True
        self._cursor_dirty = True
        self._cursor_blink_on = True

        self.hard_reset()

    def hard_reset(self):
        """Power-on / hard reset: copies upper-128 ROM glyphs into $4C00-$4FFF and clears screen."""
        # Copy upper-128 graphics ROM into programmable Charset RAM ($4C00-$4FFF)
        self.char_ram[:] = ROM_CHARSET_UPPER

        # Initialize default C64 16-color palette
        for i, rgb in enumerate(DEFAULT_C64_PALETTE):
            self.palette_rgb[i] = rgb
            b = i * 3
            self.palette_bytes[b] = (rgb >> 16) & 0xFF
            self.palette_bytes[b + 1] = (rgb >> 8) & 0xFF
            self.palette_bytes[b + 2] = rgb & 0xFF

        for i in range(64):
            self.sprites[i] = 0

        self.ctrl = (
            self.CTRL_ENABLE
            | self.CTRL_CUR_EN
            | self.CTRL_CUR_BLINK
            | (self.CTRL_ZOOM_2X if self.zoom_2x_default else 0)
            | (self.CTRL_MIRROR_SER if self.mirror_serial_default else 0)
        )
        self.border_col = 14
        self.bg_col = 6
        self.fg_col = 14
        self.cur_x = 0
        self.cur_y = 0
        self.gfx_x = 0
        self.gfx_y = 0
        self.gfx_ctrl = 0
        self._hires_bg = 0
        self.hires_fb[:] = bytes((0,)) * self.HIRES_BYTES
        self._hires_dirty = False
        self.bbc_mode_reg = 0
        self.bbc_active = False
        self._bbc_dirty = False
        if self.backend is not None and hasattr(self.backend, "set_bbc_active"):
            self.backend.set_bbc_active(False)
        self.frame = 0
        self._vblank_irq_flag = False
        self._in_vblank = False
        self._cycle_accum = 0
        self._esc_state = 0

        self.clear_screen()

        self._dirty_palette = 0xFFFF
        self._dirty_sprites = 0xFF
        self._border_dirty = True
        self._ctrl_dirty = True
        self._cursor_dirty = True
        self._full_redraw = True
        self.flush(force=True)

    def soft_reset(self):
        """
        6502 soft reset: clears pending VBLANK IRQ and hides sprites,
        but intentionally PRESERVES Custom Charset RAM ($4C00-$4FFF) and Screen/Color RAM.
        """
        self._vblank_irq_flag = False
        self._in_vblank = False
        self.ctrl &= ~self.CTRL_VBLANK_IRQ

    def get_glyph(self, ch):
        """
        Hybrid character decoder:
          bit 7 = 0 ($00-$7F): fixed internal ROM_CHARSET_LOWER
          bit 7 = 1 ($80-$FF): programmable Custom Charset RAM ($4C00-$4FFF)
        """
        ch &= 0xFF
        if ch < 0x80:
            off = ch * 8
            return ROM_CHARSET_LOWER[off : off + 8]
        off = (ch - 0x80) * 8
        return self.char_ram[off : off + 8]

    def _load_palette(self, palette_rgb):
        for i, rgb in enumerate(palette_rgb[:16]):
            self.palette_rgb[i] = rgb
            b = i * 3
            self.palette_bytes[b] = (rgb >> 16) & 0xFF
            self.palette_bytes[b + 1] = (rgb >> 8) & 0xFF
            self.palette_bytes[b + 2] = rgb & 0xFF
        self._dirty_palette = 0xFFFF
        self._border_dirty = True
        self._dirty_sprites = 0xFF
        self._cursor_dirty = True

    def _bbc_map_col(self, col_idx):
        c = col_idx & 0x0F
        if self.bbc_is_mono:
            return 7 if c != 0 else 0
        return c

    def _set_bbc_mode_reg(self, val):
        val &= 0xFF
        was_active = self.bbc_active
        self.bbc_mode_reg = val
        if not (val & 0x80):
            if was_active:
                self.bbc_active = False
                self._load_palette(DEFAULT_C64_PALETTE)
                if self.backend is not None and hasattr(self.backend, "set_bbc_active"):
                    self.backend.set_bbc_active(False)
                self._full_redraw = True
                self._hires_dirty = True
            return

        mode = val & 0x07
        w, h, cols, rows, cell_h, is_gfx, is_mono, teletext = BBC_MODE_SPECS[mode]
        self.bbc_active = True
        self.bbc_mode = mode
        self.bbc_w = w
        self.bbc_h = h
        self.bbc_cols = cols
        self.bbc_rows = rows
        self.bbc_cell_h = cell_h
        self.bbc_is_gfx = is_gfx
        self.bbc_is_mono = is_mono
        self.bbc_teletext = teletext
        self.bbc_tw_l = 0
        self.bbc_tw_t = 0
        self.bbc_tw_r = cols - 1
        self.bbc_tw_b = rows - 1
        self._load_palette(BBC_MICRO_PALETTE)
        bg = self._bbc_map_col(self.bg_col)
        self._bbc_bg = bg
        self.bbc_fb = bytearray(bytes((bg,)) * (w * h))
        self.cur_x = 0
        self.cur_y = 0
        self._bbc_dirty = True
        self._cursor_dirty = True

    def _bbc_draw_gfx_char(self, ch, fg_idx):
        """Plot transparent 8x8 BBC/UDG glyph at pixel (gfx_x, gfx_y) for VDU 5."""
        if not self.bbc_active or not self.bbc_is_gfx:
            return
        ch &= 0xFF
        fg = self._bbc_map_col(fg_idx)
        if ch < 0x80:
            off = ch * 8
            glyph = BBC_FONT_8X8[off : off + 8]
        else:
            off = (ch - 0x80) * 8
            glyph = self.char_ram[off : off + 8]
        fb = self.bbc_fb
        w = self.bbc_w
        h = self.bbc_h
        gx = self.gfx_x
        gy = self.gfx_y
        for r in range(8):
            py = gy + r
            if 0 <= py < h:
                bits = glyph[r]
                row_base = py * w
                for bit in range(8):
                    if bits & (0x80 >> bit):
                        px = gx + bit
                        if 0 <= px < w:
                            fb[row_base + px] = fg
        self._bbc_dirty = True

    def _bbc_draw_char(self, col, row, ch, fg_idx, bg_idx):
        if not self.bbc_active:
            return
        if col < 0 or col >= self.bbc_cols or row < 0 or row >= self.bbc_rows:
            return
        ch &= 0xFF
        fg = self._bbc_map_col(fg_idx)
        bg = self._bbc_map_col(bg_idx)
        px = col * 8
        py = row * self.bbc_cell_h
        fb = self.bbc_fb
        w = self.bbc_w

        if self.bbc_teletext:
            code = ch if ch < 0x80 else 0x20
            off = code * 10
            glyph = BBC_TELETEXT_FONT[off : off + 10]
            for r in range(10):
                bits = glyph[r]
                base = (py + r) * w + px
                fb[base]     = fg if (bits & 0x80) else bg
                fb[base + 1] = fg if (bits & 0x40) else bg
                fb[base + 2] = fg if (bits & 0x20) else bg
                fb[base + 3] = fg if (bits & 0x10) else bg
                fb[base + 4] = fg if (bits & 0x08) else bg
                fb[base + 5] = fg if (bits & 0x04) else bg
                fb[base + 6] = fg if (bits & 0x02) else bg
                fb[base + 7] = fg if (bits & 0x01) else bg
        else:
            if ch < 0x80:
                off = ch * 8
                glyph = BBC_FONT_8X8[off : off + 8]
            else:
                off = (ch - 0x80) * 8
                glyph = self.char_ram[off : off + 8]
            for r in range(8):
                bits = glyph[r]
                base = (py + r) * w + px
                fb[base]     = fg if (bits & 0x80) else bg
                fb[base + 1] = fg if (bits & 0x40) else bg
                fb[base + 2] = fg if (bits & 0x20) else bg
                fb[base + 3] = fg if (bits & 0x10) else bg
                fb[base + 4] = fg if (bits & 0x08) else bg
                fb[base + 5] = fg if (bits & 0x04) else bg
                fb[base + 6] = fg if (bits & 0x02) else bg
                fb[base + 7] = fg if (bits & 0x01) else bg
            # Authentic 2-scanline inter-row gap in BBC Modes 3 & 6
            for r in range(8, self.bbc_cell_h):
                base = (py + r) * w + px
                fb[base : base + 8] = bytes((bg,)) * 8
        self._bbc_dirty = True

    def _bbc_scroll_up(self):
        bg = self._bbc_map_col(self.bg_col)
        if (
            self.bbc_tw_l == 0
            and self.bbc_tw_t == 0
            and self.bbc_tw_r == self.bbc_cols - 1
            and self.bbc_tw_b == self.bbc_rows - 1
        ):
            row_bytes = self.bbc_w * self.bbc_cell_h
            total = self.bbc_w * self.bbc_h
            keep = total - row_bytes
            self.bbc_fb[0:keep] = self.bbc_fb[row_bytes:total]
            self.bbc_fb[keep:total] = bytes((bg,)) * row_bytes
        else:
            x0 = self.bbc_tw_l * 8
            x1 = (self.bbc_tw_r + 1) * 8
            y0 = self.bbc_tw_t * self.bbc_cell_h
            y1 = (self.bbc_tw_b + 1) * self.bbc_cell_h
            ch_h = self.bbc_cell_h
            w = self.bbc_w
            fb = self.bbc_fb
            span = x1 - x0
            blank = bytes((bg,)) * span
            for py in range(y0, y1 - ch_h):
                dst = py * w + x0
                src = (py + ch_h) * w + x0
                fb[dst : dst + span] = fb[src : src + span]
            for py in range(max(y0, y1 - ch_h), y1):
                dst = py * w + x0
                fb[dst : dst + span] = blank
        self._bbc_dirty = True

    def clear_bbc(self, color_idx=None, home_cursor=True):
        if not self.bbc_active:
            return
        bg = self._bbc_map_col(self.bg_col if color_idx is None else color_idx)
        if (
            home_cursor
            and (
                self.bbc_tw_l != 0
                or self.bbc_tw_t != 0
                or self.bbc_tw_r != self.bbc_cols - 1
                or self.bbc_tw_b != self.bbc_rows - 1
            )
        ):
            x0 = self.bbc_tw_l * 8
            x1 = (self.bbc_tw_r + 1) * 8
            y0 = self.bbc_tw_t * self.bbc_cell_h
            y1 = (self.bbc_tw_b + 1) * self.bbc_cell_h
            w = self.bbc_w
            blank = bytes((bg,)) * (x1 - x0)
            for py in range(y0, min(y1, self.bbc_h)):
                dst = py * w + x0
                self.bbc_fb[dst : dst + (x1 - x0)] = blank
            self.cur_x = self.bbc_tw_l
            self.cur_y = self.bbc_tw_t
            self._cursor_dirty = True
            self._bbc_dirty = True
            return
        self._bbc_bg = bg
        self.bbc_fb[:] = bytes((bg,)) * (self.bbc_w * self.bbc_h)
        if home_cursor:
            self.cur_x = self.bbc_tw_l
            self.cur_y = self.bbc_tw_t
            self._cursor_dirty = True
        self._bbc_dirty = True

    def clear_screen(self):
        if self.bbc_active:
            self.clear_bbc(home_cursor=True)
            return
        attr = ((self.bg_col & 0x0F) << 4) | (self.fg_col & 0x0F)
        for i in range(self.SCREEN_BYTES):
            self.screen[i] = 0x20
            self.color[i] = attr
        self.cur_x = 0
        self.cur_y = 0
        self._dirty_cells.clear()
        self._full_redraw = True
        self._cursor_dirty = True

    def scroll_up(self):
        if self.bbc_active:
            self._bbc_scroll_up()
            return
        cols = self.COLS
        max_rows = 19 if (self.ctrl & self.CTRL_ZOOM_2X) else self.ROWS
        total = max_rows * cols
        limit = (max_rows - 1) * cols
        self.screen[0:limit] = self.screen[cols:total]
        self.color[0:limit] = self.color[cols:total]
        attr = ((self.bg_col & 0x0F) << 4) | (self.fg_col & 0x0F)
        for i in range(limit, total):
            self.screen[i] = 0x20
            self.color[i] = attr
        if (
            self.backend is not None
            and not self._full_redraw
            and not self._dirty_cells
            and not self._dirty_glyphs
        ):
            if not self.backend.scroll_up(self.bg_col, max_rows):
                self._full_redraw = True
            else:
                self._needs_refresh = True
        else:
            self._dirty_cells.clear()
            self._full_redraw = True

    def mirror_tx(self, val):
        """ACIA TX mirror hook: echoes serial output to VIC when CTRL bit 5 is set."""
        if self.ctrl & self.CTRL_MIRROR_SER:
            self.put_char(val)

    def put_char(self, val):
        """Hardware console print ($4909): prints char at (cur_x, cur_y) with VT100 ESC[K."""
        val &= 0xFF
        if self.bbc_active:
            min_col = self.bbc_tw_l
            max_cols = self.bbc_tw_r + 1
            min_row = self.bbc_tw_t
            max_rows = self.bbc_tw_b + 1
        else:
            min_col = 0
            max_cols = 29 if (self.ctrl & self.CTRL_ZOOM_2X) else self.COLS
            min_row = 0
            max_rows = 19 if (self.ctrl & self.CTRL_ZOOM_2X) else self.ROWS

        # Handle ANSI/VT100 escape sequences (e.g. ESC[K clear-to-EOL from .A overtype)
        if self._esc_state == 1:
            if val == 0x5B:  # '['
                self._esc_state = 2
            else:
                self._esc_state = 0
            return
        if self._esc_state == 2:
            if 0x40 <= val <= 0x7E:
                self._esc_state = 0
                if val == 0x4B:  # 'K' -> Clear from cursor to end of line
                    if self.bbc_active:
                        for c in range(self.cur_x, max_cols):
                            self._bbc_draw_char(c, self.cur_y, 0x20, self.fg_col, self.bg_col)
                    else:
                        attr = ((self.bg_col & 0x0F) << 4) | (self.fg_col & 0x0F)
                        row_base = self.cur_y * self.COLS
                        for c in range(self.cur_x, max_cols):
                            idx = row_base + c
                            if self.screen[idx] != 0x20 or self.color[idx] != attr:
                                self.screen[idx] = 0x20
                                self.color[idx] = attr
                                if not self._full_redraw:
                                    self._dirty_cells.add(idx)
                elif val == 0x4A:  # 'J' -> Clear screen (ESC[2J)
                    self.clear_screen()
                elif val == 0x48:  # 'H' -> Home cursor (ESC[H)
                    self.cur_x = 0
                    self.cur_y = 0
                    self._cursor_dirty = True
            return

        if val == 0x1B:  # ESC
            self._esc_state = 1
            return
        if val == 0x00 or val == 0x07:  # Ignore NUL / BEL
            return
        if val == 0x0C:  # Form feed -> clear screen
            self.clear_screen()
            return
        if val == 0x0D:  # CR
            self.cur_x = min_col
            self._cursor_dirty = True
            return
        if val == 0x0A:  # LF
            self.cur_y += 1
            if self.cur_y >= max_rows:
                self.cur_y = max_rows - 1
                self.scroll_up()
            self._cursor_dirty = True
            return
        if val == 0x08:  # Non-destructive backspace (Monitor sends BS, ' ', BS)
            if self.cur_x > min_col:
                self.cur_x -= 1
                self._cursor_dirty = True
            return
        if val == 0x09:  # TAB (8-col stop)
            next_tab = (self.cur_x + 8) & ~7
            if next_tab >= max_cols:
                self.cur_x = min_col
                self.cur_y += 1
                if self.cur_y >= max_rows:
                    self.cur_y = max_rows - 1
                    self.scroll_up()
            else:
                self.cur_x = next_tab
            self._cursor_dirty = True
            return

        if self.bbc_active:
            self._bbc_draw_char(self.cur_x, self.cur_y, val, self.fg_col, self.bg_col)
        else:
            idx = self.cur_y * self.COLS + self.cur_x
            attr = ((self.bg_col & 0x0F) << 4) | (self.fg_col & 0x0F)
            self.screen[idx] = val
            self.color[idx] = attr
            if not self._full_redraw:
                self._dirty_cells.add(idx)

        self.cur_x += 1
        if self.cur_x >= max_cols:
            self.cur_x = min_col
            self.cur_y += 1
            if self.cur_y >= max_rows:
                self.cur_y = max_rows - 1
                self.scroll_up()
        self._cursor_dirty = True

    def clear_hires(self, color_idx=None):
        """Fill the entire 320x200 Hi-Res bitmap with `color_idx` (default: bg_col)."""
        bg = (self.bg_col if color_idx is None else color_idx) & 0x0F
        self._hires_bg = bg
        self.hires_fb[:] = bytes((bg,)) * self.HIRES_BYTES
        self._hires_dirty = True

    def recolor_hires_bg(self):
        """Replace every pixel matching the previous background with the new bg_col."""
        if self.bbc_active:
            old_bg = self._bbc_bg & 0x0F
            new_bg = self._bbc_map_col(self.bg_col)
            if old_bg == new_bg:
                return
            fb = self.bbc_fb
            for i in range(len(fb)):
                if fb[i] == old_bg:
                    fb[i] = new_bg
            self._bbc_bg = new_bg
            self._bbc_dirty = True
            return
        old_bg = self._hires_bg & 0x0F
        new_bg = self.bg_col & 0x0F
        if old_bg == new_bg:
            return
        fb = self.hires_fb
        for i in range(self.HIRES_BYTES):
            if fb[i] == old_bg:
                fb[i] = new_bg
        self._hires_bg = new_bg
        self._hires_dirty = True

    def _gfx_auto_step(self):
        mode = self.gfx_ctrl & 0x03
        gw = self.bbc_w if self.bbc_active else self.HIRES_W
        gh = self.bbc_h if self.bbc_active else self.HIRES_H
        if mode == 1:
            self.gfx_x += 1
            if self.gfx_x >= gw:
                self.gfx_x = 0
                self.gfx_y = (self.gfx_y + 1) % gh
        elif mode == 2:
            self.gfx_y += 1
            if self.gfx_y >= gh:
                self.gfx_y = 0

    def _exec_cmd(self, cmd):
        if cmd == self.CMD_CLEAR:
            if self.bbc_active:
                self.clear_bbc(home_cursor=True)
            elif self.ctrl & self.CTRL_HIRES:
                self.clear_hires()
            else:
                self.clear_screen()
        elif cmd == self.CMD_SCROLL_UP:
            self.scroll_up()
        elif cmd == self.CMD_LOAD_UPPER_ROM:
            self.char_ram[:] = ROM_CHARSET_UPPER
            self._full_redraw = True
            self._dirty_sprites = 0xFF
        elif cmd == self.CMD_LOAD_LOWER_ROM:
            self.char_ram[:] = ROM_CHARSET_LOWER
            self._full_redraw = True
            self._dirty_sprites = 0xFF
        elif cmd == self.CMD_LOAD_INVERT_ROM:
            for i in range(1024):
                self.char_ram[i] = ROM_CHARSET_LOWER[i] ^ 0xFF
            self._full_redraw = True
            self._dirty_sprites = 0xFF
        elif cmd == self.CMD_REDRAW:
            self._full_redraw = True
            self._hires_dirty = True
            self._bbc_dirty = True
            self._dirty_sprites = 0xFF
            self._border_dirty = True
        elif cmd == self.CMD_CLEAR_HIRES:
            if self.bbc_active:
                self.clear_bbc(home_cursor=False)
            else:
                self.clear_hires()
        elif cmd == self.CMD_RECOLOR_BG:
            self.recolor_hires_bg()

    def irq_pending(self):
        return self._vblank_irq_flag and ((self.ctrl & self.CTRL_VBLANK_IRQ) != 0)

    def tick(self, cycles=1):
        """Advance VIC frame counter by `cycles` 6502 CPU cycles."""
        if cycles <= 0:
            return
        self._cycle_accum += cycles
        # Short VBLANK active window at the top of each frame
        self._in_vblank = self._cycle_accum < 500
        if self._cycle_accum >= self.frame_cycles:
            self._cycle_accum -= self.frame_cycles
            self.frame = (self.frame + 1) & 0xFF
            self._in_vblank = True
            if self.ctrl & self.CTRL_VBLANK_IRQ:
                self._vblank_irq_flag = True
            self.flush(force=False)

    def read(self, addr):
        off = addr & 0x0FFF
        if off < 0x400:
            return self.screen[off]
        if off < 0x800:
            return self.color[off - 0x400]
        if off >= 0xC00:
            return self.char_ram[off - 0xC00]

        if off == self.OFF_CTRL:
            return self.ctrl
        if off == self.OFF_BORDER:
            return self.border_col
        if off == self.OFF_BGCOL:
            return self.bg_col
        if off == self.OFF_STATUS:
            st = (self.STATUS_IRQ if self._vblank_irq_flag else 0) | (
                self.STATUS_IN_VBLANK if self._in_vblank else 0
            )
            self._vblank_irq_flag = False
            return st
        if off == self.OFF_FRAME:
            return self.frame
        if off == self.OFF_CUR_X:
            return self.cur_x
        if off == self.OFF_CUR_Y:
            return self.cur_y
        if off == self.OFF_FGCOL:
            return self.fg_col
        if off == self.OFF_GFX_XL:
            return self.gfx_x & 0xFF
        if off == self.OFF_GFX_XH:
            return (self.gfx_x >> 8) & 0x03
        if off == self.OFF_GFX_Y:
            return self.gfx_y & 0xFF
        if off == self.OFF_GFX_PIX:
            if self.bbc_active:
                if 0 <= self.gfx_x < self.bbc_w and 0 <= self.gfx_y < self.bbc_h:
                    pix = self.bbc_fb[self.gfx_y * self.bbc_w + self.gfx_x]
                else:
                    pix = 0
            elif 0 <= self.gfx_x < self.HIRES_W and 0 <= self.gfx_y < self.HIRES_H:
                pix = self.hires_fb[self.gfx_y * self.HIRES_W + self.gfx_x]
            else:
                pix = 0
            self._gfx_auto_step()
            return pix
        if off == self.OFF_GFX_CTRL:
            return self.gfx_ctrl
        if off == self.OFF_BBC_MODE:
            return self.bbc_mode_reg
        if self.OFF_PALETTE <= off < self.OFF_PALETTE + 48:
            return self.palette_bytes[off - self.OFF_PALETTE]
        if self.OFF_SPRITES <= off < self.OFF_SPRITES + 64:
            return self.sprites[off - self.OFF_SPRITES]
        if off == self.OFF_TWIN_L:
            return self.bbc_tw_l
        if off == self.OFF_TWIN_B:
            return self.bbc_tw_b
        if off == self.OFF_TWIN_R:
            return self.bbc_tw_r
        if off == self.OFF_TWIN_T:
            return self.bbc_tw_t
        return 0x00

    def write(self, addr, val):
        off = addr & 0x0FFF
        val &= 0xFF

        if off < 0x400:
            if self.screen[off] != val:
                self.screen[off] = val
                if off < self.SCREEN_BYTES and not self._full_redraw:
                    self._dirty_cells.add(off)
            return

        if off < 0x800:
            idx = off - 0x400
            if self.color[idx] != val:
                self.color[idx] = val
                if idx < self.SCREEN_BYTES and not self._full_redraw:
                    self._dirty_cells.add(idx)
            return

        if off >= 0xC00:
            idx = off - 0xC00
            if self.char_ram[idx] != val:
                self.char_ram[idx] = val
                glyph_code = 0x80 + (idx >> 3)
                self._dirty_glyphs.add(glyph_code)
            return

        if off == self.OFF_CTRL:
            if (self.ctrl ^ val) & self.CTRL_HIRES:
                self._full_redraw = True
                self._hires_dirty = True
            self.ctrl = val
            if not (val & self.CTRL_VBLANK_IRQ):
                self._vblank_irq_flag = False
            self._ctrl_dirty = True
            self._cursor_dirty = True
        elif off == self.OFF_BORDER:
            self.border_col = val & 0x0F
            self._border_dirty = True
        elif off == self.OFF_BGCOL:
            self.bg_col = val & 0x0F
        elif off == self.OFF_CUR_X:
            max_c = self.bbc_cols if self.bbc_active else self.COLS
            self.cur_x = val % max_c
            self._cursor_dirty = True
        elif off == self.OFF_CUR_Y:
            max_r = self.bbc_rows if self.bbc_active else self.ROWS
            self.cur_y = val % max_r
            self._cursor_dirty = True
        elif off == self.OFF_CMD:
            self._exec_cmd(val)
        elif off == self.OFF_FGCOL:
            self.fg_col = val & 0x0F
            self._cursor_dirty = True
        elif off == self.OFF_PUTCH:
            self.put_char(val)
        elif off == self.OFF_GFX_XL:
            self.gfx_x = (self.gfx_x & 0x0300) | val
        elif off == self.OFF_GFX_XH:
            self.gfx_x = ((val & 0x03) << 8) | (self.gfx_x & 0xFF)
        elif off == self.OFF_GFX_Y:
            self.gfx_y = val
        elif off == self.OFF_GFX_PIX:
            if self.bbc_active:
                if self.bbc_is_gfx and 0 <= self.gfx_x < self.bbc_w and 0 <= self.gfx_y < self.bbc_h:
                    idx = self.gfx_y * self.bbc_w + self.gfx_x
                    c = self._bbc_map_col(val)
                    if self.bbc_fb[idx] != c:
                        self.bbc_fb[idx] = c
                        self._bbc_dirty = True
            elif 0 <= self.gfx_x < self.HIRES_W and 0 <= self.gfx_y < self.HIRES_H:
                idx = self.gfx_y * self.HIRES_W + self.gfx_x
                c = val & 0x0F
                if self.hires_fb[idx] != c:
                    self.hires_fb[idx] = c
                    self._hires_dirty = True
            self._gfx_auto_step()
        elif off == self.OFF_GFX_CTRL:
            self.gfx_ctrl = val & 0x03
        elif off == self.OFF_BBC_MODE:
            self._set_bbc_mode_reg(val)
        elif self.OFF_PALETTE <= off < self.OFF_PALETTE + 48:
            p_off = off - self.OFF_PALETTE
            self.palette_bytes[p_off] = val
            ci = p_off // 3
            b = ci * 3
            rgb = (
                (self.palette_bytes[b] << 16)
                | (self.palette_bytes[b + 1] << 8)
                | self.palette_bytes[b + 2]
            )
            self.palette_rgb[ci] = rgb
            self._dirty_palette |= (1 << ci)
            if ci == self.border_col:
                self._border_dirty = True
            self._dirty_sprites = 0xFF
            self._cursor_dirty = True
        elif self.OFF_SPRITES <= off < self.OFF_SPRITES + 64:
            s_off = off - self.OFF_SPRITES
            if self.sprites[s_off] != val:
                self.sprites[s_off] = val
                self._dirty_sprites |= (1 << (s_off >> 3))
        elif off == self.OFF_BBC_GCH:
            self._bbc_draw_gfx_char(val, self.fg_col)
        elif off == self.OFF_TWIN_L:
            if self.bbc_active:
                self.bbc_tw_l = min(val, self.bbc_cols - 1)
        elif off == self.OFF_TWIN_B:
            if self.bbc_active:
                self.bbc_tw_b = min(val, self.bbc_rows - 1)
        elif off == self.OFF_TWIN_R:
            if self.bbc_active:
                self.bbc_tw_r = min(val, self.bbc_cols - 1)
        elif off == self.OFF_TWIN_T:
            if self.bbc_active:
                self.bbc_tw_t = min(val, self.bbc_rows - 1)

    def flush(self, force=False):
        """Flush any dirty screen/charset/sprite/palette updates to the display backend."""
        be = self.backend
        if be is None:
            return False

        now = time.monotonic()
        if not force and (now - self._last_refresh) < self.min_refresh_s:
            return False

        # Wall-clock 2 Hz cursor blink toggle (smooth even while 6502 polls ACIA)
        if (self.ctrl & self.CTRL_CUR_EN) and (self.ctrl & self.CTRL_CUR_BLINK):
            if (now - self._last_blink) >= 0.5:
                self._last_blink = now
                self._cursor_blink_on = not self._cursor_blink_on
                self._cursor_dirty = True

        # Expand any modified custom RAM glyphs ($80-$FF) into affected cells & sprites
        if self._dirty_glyphs:
            dg = self._dirty_glyphs
            if not self._full_redraw:
                scr = self.screen
                dc = self._dirty_cells
                for idx in range(self.SCREEN_BYTES):
                    if scr[idx] in dg:
                        dc.add(idx)
            for s in range(8):
                if self.sprites[s * 8 + 3] in dg:
                    self._dirty_sprites |= (1 << s)
            dg.clear()

        changed = self._needs_refresh
        self._needs_refresh = False

        if self._dirty_palette:
            for ci in range(16):
                if self._dirty_palette & (1 << ci):
                    be.set_palette_color(ci, self.palette_rgb[ci])
            self._dirty_palette = 0
            changed = True

        if self._border_dirty:
            be.set_border_color(self.palette_rgb[self.border_col])
            self._border_dirty = False
            changed = True

        if self._ctrl_dirty:
            be.set_display_enabled((self.ctrl & self.CTRL_ENABLE) != 0)
            be.set_zoom_mode((self.ctrl & self.CTRL_ZOOM_2X) != 0)
            self._ctrl_dirty = False
            changed = True

        if self.bbc_active:
            if self._full_redraw or self._bbc_dirty or self._cursor_dirty or changed:
                cur_vis = bool(self.ctrl & self.CTRL_CUR_EN) and (
                    self._cursor_blink_on or not (self.ctrl & self.CTRL_CUR_BLINK)
                )
                be.draw_bbc_frame(
                    self.bbc_fb,
                    self.bbc_w,
                    self.bbc_h,
                    cur_vis,
                    self.cur_x,
                    self.cur_y,
                    self.bbc_cell_h,
                    self.palette_rgb[self._bbc_map_col(self.fg_col)],
                )
                self._full_redraw = False
                self._bbc_dirty = False
                self._cursor_dirty = False
                self._dirty_cells.clear()
                changed = True
        elif self.ctrl & self.CTRL_HIRES:
            if self._full_redraw or self._hires_dirty:
                be.draw_hires_buffer(self.hires_fb)
                self._full_redraw = False
                self._hires_dirty = False
                self._dirty_cells.clear()
                changed = True
        elif self._full_redraw:
            scr = self.screen
            col_ram = self.color
            for idx in range(self.SCREEN_BYTES):
                ch = scr[idx]
                attr = col_ram[idx]
                be.draw_cell(
                    idx % self.COLS,
                    idx // self.COLS,
                    self.get_glyph(ch),
                    attr & 0x0F,
                    (attr >> 4) & 0x0F,
                )
            self._full_redraw = False
            self._dirty_cells.clear()
            changed = True
        elif self._dirty_cells:
            scr = self.screen
            col_ram = self.color
            for idx in self._dirty_cells:
                ch = scr[idx]
                attr = col_ram[idx]
                be.draw_cell(
                    idx % self.COLS,
                    idx // self.COLS,
                    self.get_glyph(ch),
                    attr & 0x0F,
                    (attr >> 4) & 0x0F,
                )
            self._dirty_cells.clear()
            changed = True

        if self._cursor_dirty:
            vis = bool(self.ctrl & self.CTRL_CUR_EN) and (
                self._cursor_blink_on or not (self.ctrl & self.CTRL_CUR_BLINK)
            )
            be.update_cursor(vis, self.cur_x, self.cur_y, self.palette_rgb[self.fg_col])
            self._cursor_dirty = False
            changed = True

        if self._dirty_sprites:
            for s in range(8):
                if self._dirty_sprites & (1 << s):
                    b = s * 8
                    x = self.sprites[b] | ((self.sprites[b + 1] & 0x01) << 8)
                    y = self.sprites[b + 2]
                    glyph = self.sprites[b + 3]
                    c_idx = self.sprites[b + 4] & 0x0F
                    flags = self.sprites[b + 5]
                    be.update_sprite(
                        s,
                        bool(flags & 0x01),
                        x,
                        y,
                        bool(flags & 0x02),
                        bool(flags & 0x04),
                        bool(flags & 0x08),
                        self.get_glyph(glyph),
                        self.palette_rgb[c_idx],
                    )
            self._dirty_sprites = 0
            changed = True

        if changed:
            be.refresh()
            self._last_refresh = now
        return changed

    def get_text_lines(self):
        """Return 25 ASCII strings representing the 40x25 Screen RAM (for REPL/tests)."""
        lines = []
        for row in range(self.ROWS):
            base = row * self.COLS
            chars = []
            for col in range(self.COLS):
                b = self.screen[base + col]
                chars.append(chr(b) if 0x20 <= b <= 0x7E else "?")
            lines.append("".join(chars))
        return lines

    def render_text(self):
        """Render a boxed 40x25 text snapshot for debugging without a display."""
        border = "+" + ("-" * self.COLS) + "+"
        body = ["|" + line + "|" for line in self.get_text_lines()]
        return "\n".join([border] + body + [border])
