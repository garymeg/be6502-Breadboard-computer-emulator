"""
TMS9929A PAL VDP for the BE6502 video socket.

$4900 is the VRAM data port, $4901 the control/status port; both mirror
through $49ff.  Control writes use the native two-byte address/register
protocol.  VRAM is 16 KB, accessed through the data port.

The BE6502 windows are aliases into the CURRENTLY SELECTED VRAM tables:
$4000-$43ff name table (R2), $4400-$47ff color table (R3), and
$4c00-$4fff the upper 128 patterns (R4).  Overlapping tables really overlap.
In Graphics II the aliases begin at the corresponding table's base.  Initial
registers and fonts are a BE6502 convenience, not physical reset values.

Rendering and sprite evaluation are scanline/frame approximations; CPU/VDP
contention, external video, 4 KB VRAM wiring and analog output are not modeled.
This module depends on vic2.py's shared display adapter.
"""

from .charset import ROM_CHARSET_LOWER, ROM_CHARSET_UPPER
from .vic2 import _VideoBase


class TMS9929A(_VideoBase):
    WIDTH = 256
    HEIGHT = 192
    COLS = 32
    ROWS = 24
    FRAME_CYCLES = 20000
    PALETTE = (
        0x000000, 0x000000, 0x21C842, 0x5EDC78,
        0x5455ED, 0x7D76FC, 0xD4524D, 0x42EBF5,
        0xFC5554, 0xFF7978, 0xD4C154, 0xE6CE80,
        0x21B03B, 0xC95BBA, 0xCCCCCC, 0xFFFFFF,
    )

    def __init__(self, backend=None, frame_cycles=None, min_refresh_s=1 / 50,
                 mirror_serial=True, zoom_2x=False):
        self.vram = bytearray(0x4000)
        super().__init__(backend, frame_cycles, min_refresh_s, mirror_serial, zoom_2x)

    def hard_reset(self):
        super().hard_reset()
        self.vram[:] = bytes(0x4000)
        self.vram[:0x400] = b" " * 0x400
        self.vram[0x400:0x800] = bytes([0xF1]) * 0x400
        self.vram[0x800:0xC00] = ROM_CHARSET_LOWER
        self.vram[0xC00:0x1000] = ROM_CHARSET_UPPER
        self.vram[0x1B00] = 0xD0

    def _reset_chip(self):
        self.regs = bytearray([0, 0xC0, 0, 0x10, 1, 0x36, 7, 0xF1])
        self.status = 0x1F
        self.address = 0
        self.read_buffer = 0
        self._control_first = None

    def _name_base(self):
        return (self.regs[2] & 15) << 10

    def _color_base(self):
        if self.regs[0] & 2:
            return (self.regs[3] & 0x80) << 6
        return self.regs[3] << 6

    def _pattern_base(self):
        if self.regs[0] & 2:
            return (self.regs[4] & 4) << 11
        return (self.regs[4] & 7) << 11

    def _window_address(self, addr):
        if 0x4000 <= addr <= 0x43FF:
            return (self._name_base() + addr - 0x4000) & 0x3FFF
        if 0x4400 <= addr <= 0x47FF:
            return (self._color_base() + addr - 0x4400) & 0x3FFF
        if 0x4C00 <= addr <= 0x4FFF:
            return (self._pattern_base() + 0x400 + addr - 0x4C00) & 0x3FFF
        return None

    def read(self, addr):
        if 0x4900 <= addr <= 0x49FF:
            self._control_first = None
            if addr & 1:
                status = self.status
                self.status = 0x1F
                return status
            result = self.read_buffer
            self.read_buffer = self.vram[self.address]
            self.address = (self.address + 1) & 0x3FFF
            return result
        mapped = self._window_address(addr)
        return self.vram[mapped] if mapped is not None else 0

    def write(self, addr, value):
        value &= 0xFF
        if 0x4900 <= addr <= 0x49FF:
            if not addr & 1:
                self._control_first = None
                self.vram[self.address] = value
                self.read_buffer = value
                self.address = (self.address + 1) & 0x3FFF
                self._dirty = True
            elif self._control_first is None:
                self._control_first = value
            else:
                first = self._control_first
                self._control_first = None
                if value & 0x80:
                    self.regs[value & 7] = first
                else:
                    self.address = ((value & 0x3F) << 8) | first
                    if not value & 0x40:
                        self.read_buffer = self.vram[self.address]
                        self.address = (self.address + 1) & 0x3FFF
                self._dirty = True
            return
        mapped = self._window_address(addr)
        if mapped is not None:
            self.vram[mapped] = value
            self._dirty = True

    def get_glyph(self, ch):
        start = (self._pattern_base() + (ch & 0xFF) * 8) & 0x3FFF
        return bytes(self.vram[(start + row) & 0x3FFF] for row in range(8))

    def _console_write(self, offset, value):
        self.vram[(self._name_base() + offset) & 0x3FFF] = value

    def _console_scroll(self):
        base = self._name_base()
        for i in range(self.COLS * (self.ROWS - 1)):
            self.vram[(base + i) & 0x3FFF] = self.vram[(base + i + self.COLS) & 0x3FFF]
        for i in range(self.COLS * (self.ROWS - 1), self.COLS * self.ROWS):
            self.vram[(base + i) & 0x3FFF] = 0x20

    def irq_pending(self):
        return bool(self.status & 0x80 and self.regs[1] & 0x20)

    def _scanline(self, line):
        if line == 192:
            self.status |= 0x80
            self._dirty = True
        elif line < 192 and self.regs[1] & 0x40 and not self.regs[1] & 0x10:
            self._sprites_on_line(line, None)

    def _sprites_on_line(self, y, pixels):
        attr = (self.regs[5] & 0x7F) << 7
        pattern = (self.regs[6] & 7) << 11
        size = 16 if self.regs[1] & 2 else 8
        scale = 2 if self.regs[1] & 1 else 1
        occupied = bytearray(256)
        count = 0
        for index in range(32):
            off = (attr + index * 4) & 0x3FFF
            sy = self.vram[off]
            if sy == 0xD0:
                break
            sy = sy - 255 if sy >= 0xE0 else sy + 1
            if not sy <= y < sy + size * scale:
                continue
            count += 1
            if count == 5:
                if pixels is None and not self.status & 0x40:
                    self.status = (self.status & 0xE0) | 0x40 | index
                break
            sx = self.vram[(off + 1) & 0x3FFF]
            number = self.vram[(off + 2) & 0x3FFF]
            flags = self.vram[(off + 3) & 0x3FFF]
            if flags & 0x80:
                sx -= 32
            color = flags & 15
            if not color:
                continue
            if size == 16:
                number &= 0xFC
            py = (y - sy) // scale
            for dx in range(size * scale):
                x = sx + dx
                px = dx // scale
                if not 0 <= x < 256:
                    continue
                p = pattern + number * 8 + (px // 8) * 16 + py
                bits = self.vram[p & 0x3FFF]
                if bits & (0x80 >> (px & 7)):
                    if occupied[x]:
                        if pixels is None:
                            self.status |= 0x20
                    else:
                        occupied[x] = 1
                        if pixels is not None:
                            pixels[y * 256 + x] = color

    def _render(self):
        backdrop = self.regs[7] & 15
        self.framebuffer[:] = bytes([backdrop]) * len(self.framebuffer)
        if not self.regs[1] & 0x40:
            return
        text = bool(self.regs[1] & 0x10)
        multicolor = bool(self.regs[1] & 0x08)
        graphics2 = bool(self.regs[0] & 2)
        if sum((text, multicolor, graphics2)) > 1:
            return
        cols = 40 if text else 32
        name = self._name_base()
        for y in range(192):
            for col in range(cols):
                ch = self.vram[(name + (y // 8) * cols + col) & 0x3FFF]
                pattern_index = ch * 8 + (y & 7)
                if graphics2:
                    pattern_index |= (y // 64) << 11
                    pattern_mask = ((self.regs[4] & 3) << 11) | 0x7FF
                    color_mask = ((self.regs[3] & 0x7F) << 6) | 0x3F
                    p = self._pattern_base() | (pattern_index & pattern_mask)
                    c = self._color_base() | (pattern_index & color_mask)
                    bits, color = self.vram[p], self.vram[c]
                elif multicolor:
                    p = self._pattern_base() + ch * 8 + ((y & 0x1C) >> 2)
                    bits, color = 0xF0, self.vram[p & 0x3FFF]
                else:
                    bits = self.vram[(self._pattern_base() + pattern_index) & 0x3FFF]
                    color = self.regs[7] if text else self.vram[(self._color_base() + ch // 8) & 0x3FFF]
                fg = (color >> 4) or backdrop
                bg = (color & 15) or backdrop
                width = 6 if text else 8
                x0 = (8 + col * 6) if text else col * 8
                for x in range(width):
                    self.framebuffer[y * 256 + x0 + x] = fg if bits & (0x80 >> x) else bg
            if not text:
                self._sprites_on_line(y, self.framebuffer)


TMS = TMS9929A
