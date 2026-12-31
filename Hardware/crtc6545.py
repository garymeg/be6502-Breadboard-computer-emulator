"""
6545-style CRTC with a BE6502 character/color generator.

$4900 selects R0-R17; $4901 accesses the selected register.  The two ports
mirror through $49ff.  $4000-$43ff and $4400-$47ff are character and attribute
RAM; $4c00-$4fff contains glyphs $80-$ff as in vic.py.  The video generator
wraps its memory address over the 1 KB windows.  The attribute low/high
nibbles select foreground/background colors.

The 6545 generates addresses and timing, not pixels or colors.  The attached
8-pixel glyph generator is a BE6502-specific approximation, not an emulation
of a BBC Micro video ULA.  Horizontal character-clock timing, vertical total
adjust, start/cursor addresses and light-pen latching are modeled; interlace,
sync waveforms and sub-character timing are not.  Registers start with usable
40x25 values as a BE6502 convenience rather than real power-on state.
"""

from .vic2 import _VideoBase


class CRTC6545(_VideoBase):
    _MASKS = (
        0xFF, 0xFF, 0xFF, 0xFF, 0x7F, 0x1F, 0x7F, 0x7F, 0xF3,
        0x1F, 0x7F, 0x1F, 0x3F, 0xFF, 0x3F, 0xFF, 0x3F, 0xFF,
    )

    def _reset_chip(self):
        self.regs = bytearray([63, 40, 50, 0x24, 38, 0, 25, 30, 0, 7,
                               6, 7, 0, 0, 0, 0, 0, 0])
        self.selected = 0
        self._pen_latched = False
        self._char_cycles = 0

    def read(self, addr):
        if 0x4900 <= addr <= 0x49FF:
            if not addr & 1:
                displayed = self.regs[6] * (self.regs[9] + 1)
                return (0x20 if self.raster >= displayed else 0) | (0x40 if self._pen_latched else 0)
            if 12 <= self.selected <= 17:
                val = self.regs[self.selected]
                if self.selected in (16, 17):
                    self._pen_latched = False
                return val
            return 0
        return self._memory_read(addr)

    def write(self, addr, value):
        value &= 0xFF
        if 0x4900 <= addr <= 0x49FF:
            if not addr & 1:
                self.selected = value & 0x1F
            elif self.selected < 16:
                self.regs[self.selected] = value & self._MASKS[self.selected]
                self._dirty = True
        else:
            self._memory_write(addr, value)

    def tick(self, cycles=1):
        if cycles <= 0:
            return
        self._char_cycles += cycles
        clocks_per_line = self.regs[0] + 1
        total_lines = (self.regs[4] + 1) * (self.regs[9] + 1) + self.regs[5]
        while self._char_cycles >= clocks_per_line:
            self._char_cycles -= clocks_per_line
            self.raster += 1
            if self.raster >= total_lines:
                self.raster = 0
                self.frame = (self.frame + 1) & 0xFF
                self._dirty = True

    def latch_light_pen(self, column=0):
        """Latch the current character address at a specified horizontal column."""
        column = max(0, min(int(column), self.regs[0]))
        row = self.raster // (self.regs[9] + 1)
        start = (self.regs[12] << 8) | self.regs[13]
        address = (start + row * self.regs[1] + column) & 0x3FFF
        self.regs[16] = address >> 8
        self.regs[17] = address & 0xFF
        self._pen_latched = True

    def _render(self):
        cols = self.regs[1]
        rows = self.regs[6]
        height = self.regs[9] + 1
        # A programmed zero-size display is represented as a blank pixel.
        self.WIDTH = max(8, cols * 8)
        self.HEIGHT = max(1, rows * height)
        self.framebuffer = bytearray(self.WIDTH * self.HEIGHT)
        start = (self.regs[12] << 8) | self.regs[13]
        cursor = (self.regs[14] << 8) | self.regs[15]
        cursor_mode = (self.regs[10] >> 5) & 3
        visible = cursor_mode == 0 or (cursor_mode == 2 and not self.frame & 0x10) or (
            cursor_mode == 3 and not self.frame & 0x20)
        for row in range(rows):
            for col in range(cols):
                address = (start + row * cols + col) & 0x3FFF
                off = address & 0x3FF
                glyph = self.get_glyph(self.screen[off])
                fg = self.color[off] & 15
                bg = self.color[off] >> 4
                for gy in range(height):
                    bits = glyph[gy] if gy < 8 else 0
                    if (visible and address == cursor
                            and (self.regs[10] & 0x1F) <= gy <= self.regs[11]):
                        bits = 0xFF
                    dest = (row * height + gy) * self.WIDTH + col * 8
                    for x in range(8):
                        self.framebuffer[dest + x] = fg if bits & (0x80 >> x) else bg


CRTC = CRTC6545
