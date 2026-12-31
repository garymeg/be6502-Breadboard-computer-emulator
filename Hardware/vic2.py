"""
MOS 6569-style VIC-II adapted to the BE6502 video socket.

The three new video modules are alternatives, not simultaneous devices.  They
expose read/write, tick, irq_pending, hard_reset, soft_reset, flush and
mirror_tx for a future integration.  No existing emulator file selects them.

BE6502 adaptation: $4000-$43ff screen RAM, $4400-$47ff color RAM, native
VIC-II registers at $4900-$493f (mirrored to $49ff), and $4c00-$4fff glyphs
$80-$ff.  $4800-$48ff belongs to SID.  Lower glyphs use vic.py's fixed ROM.
The optional video_read(offset) callback supplies the VIC's other 16 KB bank
addresses for bitmap and sprite data; it receives a 14-bit offset.

Raster IRQs and rendering are scanline based, not cycle accurate: there is no
CPU bus stealing, bad-line timing, light pen, fine scrolling, border effects
or analog video.  Mid-frame register changes are not preserved in the
displayed image.  The fixed BE6502 screen/charset windows deliberately replace
the C64's $d018 mapping; only the low nibble of color RAM is used.
"""

import time

from .charset import ROM_CHARSET_LOWER, ROM_CHARSET_UPPER
from .vic import DEFAULT_C64_PALETTE


class _VideoBase:
    """Shared BE6502 video-memory, reset and display-backend conventions."""

    BASE_ADDR = 0x4000
    END_ADDR = 0x4FFF
    CTRL_ZOOM_2X = 0x02
    COLS = 40
    ROWS = 25
    WIDTH = 320
    HEIGHT = 200
    LINES = 312
    FRAME_CYCLES = 19656
    PALETTE = DEFAULT_C64_PALETTE

    def __init__(self, backend=None, frame_cycles=None, min_refresh_s=1 / 50,
                 mirror_serial=True, zoom_2x=False):
        self.backend = backend
        self.frame_cycles = self.FRAME_CYCLES if frame_cycles is None else int(frame_cycles)
        if self.frame_cycles <= 0:
            raise ValueError("frame_cycles must be positive")
        self.min_refresh_s = min_refresh_s
        self.mirror_serial = mirror_serial
        self.ctrl = self.CTRL_ZOOM_2X if zoom_2x else 0
        self.screen = bytearray(1024)
        self.color = bytearray(1024)
        self.char_ram = bytearray(1024)
        self.framebuffer = bytearray(self.WIDTH * self.HEIGHT)
        self._last_refresh = 0.0
        self.hard_reset()

    def hard_reset(self):
        self.screen[:] = bytes([0x20]) * 1024
        self.color[:] = bytes([1]) * 1024
        self.char_ram[:] = ROM_CHARSET_UPPER
        self.framebuffer[:] = bytes(len(self.framebuffer))
        self._line_phase = 0
        self.raster = 0
        self.frame = 0
        self.cur_x = self.cur_y = 0
        self._reset_chip()
        self._dirty = True

    def soft_reset(self):
        self._line_phase = 0
        self.raster = 0
        self.cur_x = self.cur_y = 0
        self._reset_chip()
        self._dirty = True

    def _reset_chip(self):
        pass

    def get_glyph(self, ch):
        if ch < 0x80:
            return ROM_CHARSET_LOWER[ch * 8:ch * 8 + 8]
        offset = (ch - 0x80) * 8
        return self.char_ram[offset:offset + 8]

    def _memory_read(self, addr):
        if 0x4000 <= addr <= 0x43FF:
            return self.screen[addr - 0x4000]
        if 0x4400 <= addr <= 0x47FF:
            return self.color[addr - 0x4400]
        if 0x4C00 <= addr <= 0x4FFF:
            return self.char_ram[addr - 0x4C00]
        return 0

    def _memory_write(self, addr, value):
        if 0x4000 <= addr <= 0x43FF:
            self.screen[addr - 0x4000] = value
        elif 0x4400 <= addr <= 0x47FF:
            self.color[addr - 0x4400] = value
        elif 0x4C00 <= addr <= 0x4FFF:
            self.char_ram[addr - 0x4C00] = value
        else:
            return
        self._dirty = True

    def tick(self, cycles=1):
        if cycles <= 0:
            return
        self._line_phase += cycles * self.LINES
        while self._line_phase >= self.frame_cycles:
            self._line_phase -= self.frame_cycles
            self.raster += 1
            if self.raster == self.LINES:
                self.raster = 0
                self.frame = (self.frame + 1) & 0xFF
            self._scanline(self.raster)

    def _scanline(self, line):
        pass

    def irq_pending(self):
        return False

    def mirror_tx(self, value):
        """Optional BE6502 serial-console convenience, not a chip feature."""
        if not self.mirror_serial:
            return
        value &= 0xFF
        if value == 13:
            self.cur_x = 0
        elif value == 10:
            self.cur_y += 1
        elif value == 8:
            self.cur_x = max(0, self.cur_x - 1)
        elif value >= 32:
            self._console_write(self.cur_y * self.COLS + self.cur_x, value)
            self.cur_x += 1
            if self.cur_x >= self.COLS:
                self.cur_x = 0
                self.cur_y += 1
        if self.cur_y >= self.ROWS:
            self._console_scroll()
            self.cur_y = self.ROWS - 1
        self._dirty = True

    def _console_write(self, offset, value):
        self.screen[offset] = value

    def _console_scroll(self):
        size = self.COLS * self.ROWS
        self.screen[:size - self.COLS] = self.screen[self.COLS:size]
        self.screen[size - self.COLS:size] = b" " * self.COLS
        self.color[:size - self.COLS] = self.color[self.COLS:size]

    def _render(self):
        raise NotImplementedError

    def flush(self, force=False):
        if self.backend is None:
            return False
        now = time.monotonic()
        if not force and (not self._dirty or now - self._last_refresh < self.min_refresh_s):
            return False
        self._render()
        be = self.backend
        for index, rgb in enumerate(self.PALETTE):
            be.set_palette_color(index, rgb)
        be.set_display_enabled(True)
        be.set_bbc_active(True)
        be.draw_bbc_frame(self.framebuffer, self.WIDTH, self.HEIGHT,
                          False, 0, 0, 8, 0)
        be.refresh()
        self._last_refresh = now
        self._dirty = False
        return True


class VIC2(_VideoBase):
    """PAL 6569-style register and raster model, with BE6502 memory wiring."""

    def __init__(self, backend=None, frame_cycles=None, min_refresh_s=1 / 50,
                 mirror_serial=True, zoom_2x=False, video_read=None):
        self.video_read = video_read
        super().__init__(backend, frame_cycles, min_refresh_s, mirror_serial, zoom_2x)

    def _reset_chip(self):
        self.regs = bytearray(64)
        self.regs[0x11] = 0x1B
        self.regs[0x16] = 0x08
        self.regs[0x20] = 14
        self.regs[0x21] = 6
        self._raster_compare = 0
        self._irq_flags = 0

    def _bank_read(self, addr):
        addr &= 0x3FFF
        return (self.video_read(addr) & 0xFF) if self.video_read else 0

    def read(self, addr):
        if 0x4900 <= addr <= 0x49FF:
            reg = addr & 0x3F
            if reg == 0x11:
                return (self.regs[reg] & 0x7F) | ((self.raster >> 1) & 0x80)
            if reg == 0x12:
                return self.raster & 0xFF
            if reg == 0x19:
                return self._irq_flags | (0x80 if self.irq_pending() else 0) | 0x70
            if reg == 0x1A:
                return self.regs[reg] | 0xF0
            if reg in (0x1E, 0x1F):
                result = self.regs[reg]
                self.regs[reg] = 0
                return result
            if 0x20 <= reg <= 0x2E:
                return self.regs[reg] | 0xF0
            return self.regs[reg] if reg <= 0x2E else 0xFF
        return self._memory_read(addr)

    def write(self, addr, val):
        val &= 0xFF
        if 0x4900 <= addr <= 0x49FF:
            reg = addr & 0x3F
            if reg == 0x11:
                self._raster_compare = (self._raster_compare & 0xFF) | ((val & 0x80) << 1)
            elif reg == 0x12:
                self._raster_compare = (self._raster_compare & 0x100) | val
            elif reg == 0x19:
                self._irq_flags &= ~(val & 0x0F)
                return
            elif reg in (0x1E, 0x1F) or reg > 0x2E:
                return
            self.regs[reg] = val & (0x0F if reg in (0x1A, *range(0x20, 0x2F)) else 0xFF)
            self._dirty = True
        else:
            self._memory_write(addr, val)

    def irq_pending(self):
        return bool(self._irq_flags & self.regs[0x1A] & 0x0F)

    def _scanline(self, line):
        if line == self._raster_compare:
            self._irq_flags |= 1
        y = line - 51
        if 0 <= y < 200 and self.regs[0x11] & 0x10 and self.regs[0x15]:
            pixels, foreground = self._background_line(y)
            self._sprites_line(y, pixels, foreground, collisions=True)
        if line == 0:
            self._dirty = True

    def _background_line(self, y):
        bg = self.regs[0x21] & 15
        pixels = bytearray([bg]) * 320
        foreground = bytearray(320)
        if not self.regs[0x11] & 0x10:
            return pixels, foreground
        bitmap = bool(self.regs[0x11] & 0x20)
        extended = bool(self.regs[0x11] & 0x40)
        multi = bool(self.regs[0x16] & 0x10)
        row, gy = divmod(y, 8)
        for col in range(40):
            cell = row * 40 + col
            ch = self.screen[cell]
            fg = self.color[cell] & 15
            cell_bg = self.regs[0x21 + ((ch >> 6) if extended else 0)] & 15
            if bitmap:
                base = 0x2000 if self.regs[0x18] & 8 else 0
                bits = self._bank_read(base + cell * 8 + gy)
                colors = (bg, ch >> 4, ch & 15, fg)
            else:
                bits = self.get_glyph(ch & 0x3F if extended else ch)[gy]
                colors = (cell_bg, self.regs[0x22] & 15, self.regs[0x23] & 15, fg & 7)
            dest = col * 8
            if multi and (bitmap or (fg & 8)):
                for pair in range(4):
                    code = (bits >> (6 - pair * 2)) & 3
                    for x in (dest + pair * 2, dest + pair * 2 + 1):
                        pixels[x] = colors[code]
                        foreground[x] = int(code >= 2)
            else:
                a = (ch >> 4) if bitmap else fg
                b = (ch & 15) if bitmap else cell_bg
                for x in range(8):
                    on = bool(bits & (0x80 >> x))
                    pixels[dest + x] = a if on else b
                    foreground[dest + x] = on
        return pixels, foreground

    def _sprites_line(self, y, pixels, foreground, collisions=False):
        occupied = bytearray(320)
        for n in range(8):
            mask = 1 << n
            if not self.regs[0x15] & mask:
                continue
            sx = self.regs[n * 2] + (256 if self.regs[0x10] & mask else 0) - 24
            sy = self.regs[n * 2 + 1] - 51
            xs = 2 if self.regs[0x1D] & mask else 1
            ys = 2 if self.regs[0x17] & mask else 1
            if not sy <= y < sy + 21 * ys:
                continue
            sprite_row = (y - sy) // ys
            pointer = self.screen[0x3F8 + n] * 64 + sprite_row * 3
            data = (self._bank_read(pointer) << 16 |
                    self._bank_read(pointer + 1) << 8 |
                    self._bank_read(pointer + 2))
            multicolor = bool(self.regs[0x1C] & mask)
            colors = (0, self.regs[0x25] & 15, self.regs[0x27 + n] & 15,
                      self.regs[0x26] & 15)
            for dx in range(24 * xs):
                x = sx + dx
                if not 0 <= x < 320:
                    continue
                source_x = dx // xs
                code = ((data >> (22 - (source_x // 2) * 2)) & 3) if multicolor else (
                    (data >> (23 - source_x)) & 1)
                if not code:
                    continue
                if collisions:
                    if occupied[x]:
                        if not self.regs[0x1E]:
                            self._irq_flags |= 0x04
                        self.regs[0x1E] |= occupied[x] | mask
                    if foreground[x]:
                        if not self.regs[0x1F]:
                            self._irq_flags |= 0x02
                        self.regs[0x1F] |= mask
                if not occupied[x] and not (self.regs[0x1B] & mask and foreground[x]):
                    pixels[x] = colors[code] if multicolor else self.regs[0x27 + n] & 15
                occupied[x] |= mask

    def _render(self):
        for y in range(200):
            pixels, foreground = self._background_line(y)
            if self.regs[0x11] & 0x10:
                self._sprites_line(y, pixels, foreground)
            self.framebuffer[y * 320:(y + 1) * 320] = pixels


VICII = VIC2
