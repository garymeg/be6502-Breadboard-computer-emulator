"""
HD44780 Character LCD Controller attached to the W65C22S VIA.

Supports two selectable hardware wiring modes (switchable live via the LCD
window's 8-BIT / 4-BIT menu button):

  1. 8-bit mode ("8bit", default — Ben Eater early build & be6502 KERNAL):
       VIA PORTB (PB0-PB7): Data bus D0-D7
       VIA PORTA bit 7 (PA7): E  (Enable strobe)
       VIA PORTA bit 6 (PA6): RW (0 = Write, 1 = Read)
       VIA PORTA bit 5 (PA5): RS (0 = Command/Status, 1 = Data)

  2. 4-bit PORTB-only mode ("4bit" — Ben Eater 4-bit mode, frees all of PORTA):
       VIA PORTB bits 0-3 (PB0-PB3): Data bus D4-D7 (PB0=D4 .. PB3=D7)
       VIA PORTB bit 4 (PB4): RS (Register Select)
       VIA PORTB bit 5 (PB5): RW (Read/Write)
       VIA PORTB bit 6 (PB6): E  (Enable strobe)
       VIA PORTA: Completely free / disconnected from LCD!

Supports standard HD44780 geometries: 1602, 2004, 4002, 1604, 2002, 0802,
full 128-byte DDRAM with authentic row offsets, 64-byte CGRAM (8 custom 5x8
characters $00-$07), hardware underline/blink cursor, and display shifting.
"""

# Authentic HD44780 DDRAM starting addresses per row for each geometry
LCD_PRESETS = {
    "1602": (16, 2),
    "2004": (20, 4),
    "4002": (40, 2),
    "1604": (16, 4),
    "2002": (20, 2),
    "0802": (8, 2),
}


def _row_offsets(cols, rows):
    if rows == 1:
        return (0x00,)
    if rows == 2:
        return (0x00, 0x40)
    # 4-row HD44780 modules wrap rows 2 & 3 directly after rows 0 & 1
    return (0x00, 0x40, cols, 0x40 + cols)


class HD44780LCD:
    def __init__(self, cols=16, rows=2, wiring_mode="8bit", print_to_console=True):
        self.cols = cols
        self.rows = rows
        self._offsets = _row_offsets(cols, rows)

        self.ddram = bytearray(b" " * 128)
        self.cgram = bytearray(64)       # 8 custom 5x8 characters ($00-$07)
        self.cursor = 0                  # DDRAM address counter (0..127)
        self.cgram_addr = 0              # CGRAM address counter (0..63)
        self.in_cgram = False
        self.increment = True
        self.auto_shift = False
        self.display_shift = 0
        self.display_on = True
        self.cursor_on = False
        self.blink_on = False

        self.wiring_mode = "4bit" if wiring_mode == "4bit" else "8bit"
        self.four_bit = (self.wiring_mode == "4bit")
        self._awaiting_4bit_init = self.four_bit
        self._nibble_high = None
        self._read_low_nibble = False
        self.prev_e = 0
        self.print_to_console = print_to_console
        self._last_rendered = ""
        self.dirty = True

    def set_wiring_mode(self, mode):
        """Switch physical VIA wiring between '8bit' (PB+PA) and '4bit' (PORTB-only)."""
        mode = "4bit" if mode == "4bit" else "8bit"
        self.wiring_mode = mode
        self.four_bit = (mode == "4bit")
        self._awaiting_4bit_init = self.four_bit
        self._nibble_high = None
        self._read_low_nibble = False
        self.prev_e = 0
        self.dirty = True

    def set_geometry(self, cols, rows):
        cols = max(8, min(40, int(cols)))
        rows = max(1, min(4, int(rows)))
        if cols != self.cols or rows != self.rows:
            self.cols = cols
            self.rows = rows
            self._offsets = _row_offsets(cols, rows)
            self.dirty = True

    def clear(self):
        for i in range(128):
            self.ddram[i] = 0x20  # ASCII space
        self.cursor = 0
        self.display_shift = 0
        self.in_cgram = False
        self.dirty = True

    def get_visible_grid(self):
        """
        Return (grid_rows, cursor_pos) where:
          - grid_rows: list of `rows` bytearrays of length `cols`
          - cursor_pos: (row, col) if DDRAM cursor is currently visible, else None
        """
        grid = []
        cursor_pos = None
        shift = self.display_shift
        for r, base in enumerate(self._offsets):
            row_bytes = bytearray(self.cols)
            for c in range(self.cols):
                if self.rows <= 2:
                    # Standard 2-line 40-byte-per-line wrap for display shift
                    line_base = 0x00 if base < 0x40 else 0x40
                    addr = line_base + ((base - line_base + c + shift) % 40)
                else:
                    addr = (base + c) & 0x7F
                row_bytes[c] = self.ddram[addr]
                if not self.in_cgram and addr == (self.cursor & 0x7F):
                    cursor_pos = (r, c)
            grid.append(row_bytes)
        return grid, cursor_pos

    def get_lines(self):
        """Return tuple of ASCII strings for all visible LCD rows."""
        grid, _ = self.get_visible_grid()
        lines = []
        for row_bytes in grid:
            chars = [chr(b) if 0x20 <= b <= 0x7E else " " for b in row_bytes]
            lines.append("".join(chars))
        return tuple(lines)

    def render_text(self):
        lines = self.get_lines()
        bar = "+" + ("-" * self.cols) + "+"
        body = ["|" + ln + "|" for ln in lines]
        return "\n".join([bar] + body + [bar])

    def _notify(self):
        self.dirty = True
        if self.print_to_console:
            rendered = self.render_text()
            if rendered != self._last_rendered:
                self._last_rendered = rendered
                print("[LCD]\n" + rendered)

    def update_signals(self, porta, portb, rw_callback=None):
        """
        Called when VIA PORTA changes.
        Wiring: PB0-PB7 = D0-D7, PA7 = E, PA6 = RW, PA5 = RS.
        Returns an integer value if RW=1 and E=1 (status/data read), else None.
        """
        e = (porta >> 7) & 1
        rw = (porta >> 6) & 1
        rs = (porta >> 5) & 1

        read_val = None
        if rw == 1 and e == 1:
            if rs == 0:
                # Status read: Bit 7 = Busy flag (0 = ready), bits 6..0 = address counter
                ac = (self.cgram_addr & 0x3F) if self.in_cgram else (self.cursor & 0x7F)
                if self.four_bit:
                    if self.prev_e == 0:
                        if not self._read_low_nibble:
                            read_val = ac & 0x70
                            self._read_low_nibble = True
                        else:
                            read_val = (ac & 0x0F) << 4
                            self._read_low_nibble = False
                    else:
                        read_val = ((ac & 0x0F) << 4) if self._read_low_nibble else (ac & 0x70)
                else:
                    read_val = ac & 0x7F
            else:
                # Data read from DDRAM or CGRAM
                if self.in_cgram:
                    read_val = self.cgram[self.cgram_addr & 0x3F]
                    if self.prev_e == 0:
                        self.cgram_addr = (self.cgram_addr + (1 if self.increment else -1)) & 0x3F
                else:
                    read_val = self.ddram[self.cursor & 0x7F]
                    if self.prev_e == 0:
                        self.cursor = (self.cursor + (1 if self.increment else -1)) & 0x7F
            self.prev_e = e
            return read_val

        # Latch data/command on rising edge of E (0 -> 1)
        if self.prev_e == 0 and e == 1 and rw == 0:
            self._read_low_nibble = False
            if self.four_bit:
                if self._nibble_high is None:
                    self._nibble_high = portb & 0xF0
                else:
                    val = self._nibble_high | ((portb >> 4) & 0x0F)
                    self._nibble_high = None
                    if rs == 0:
                        self._execute_command(val)
                    else:
                        self._write_data(val)
            else:
                if rs == 0:
                    self._execute_command(portb & 0xFF)
                else:
                    self._write_data(portb & 0xFF)

        self.prev_e = e
        return read_val

    def update_portb_4bit(self, portb):
        """
        Called when VIA PORTB changes while wiring_mode == '4bit' (PORTB-only).
        Wiring: PB6 = E, PB5 = RW, PB4 = RS, PB3..PB0 = D7..D4 (PORTA free!).
        Returns nibble on bits 0..3 if RW=1 and E=1, else None.
        """
        e = (portb >> 6) & 1
        rw = (portb >> 5) & 1
        rs = (portb >> 4) & 1
        nib = portb & 0x0F

        read_val = None
        if rw == 1 and e == 1:
            if rs == 0:
                ac = (self.cgram_addr & 0x3F) if self.in_cgram else (self.cursor & 0x7F)
                # Busy flag (D7 -> PB3) is always 0 (ready); return AC6..AC4 then AC3..AC0
                if self.prev_e == 0:
                    if not self._read_low_nibble:
                        read_val = (ac >> 4) & 0x07
                        self._read_low_nibble = True
                    else:
                        read_val = ac & 0x0F
                        self._read_low_nibble = False
                else:
                    read_val = (ac & 0x0F) if self._read_low_nibble else ((ac >> 4) & 0x07)
            else:
                byte_val = self.cgram[self.cgram_addr & 0x3F] if self.in_cgram else self.ddram[self.cursor & 0x7F]
                if self.prev_e == 0:
                    if not self._read_low_nibble:
                        read_val = (byte_val >> 4) & 0x0F
                        self._read_low_nibble = True
                    else:
                        read_val = byte_val & 0x0F
                        self._read_low_nibble = False
                        if self.in_cgram:
                            self.cgram_addr = (self.cgram_addr + (1 if self.increment else -1)) & 0x3F
                        else:
                            self.cursor = (self.cursor + (1 if self.increment else -1)) & 0x7F
                else:
                    read_val = (byte_val & 0x0F) if self._read_low_nibble else ((byte_val >> 4) & 0x0F)
            self.prev_e = e
            return read_val

        # Latch 4-bit nibble on rising edge of E (PB6: 0 -> 1)
        if self.prev_e == 0 and e == 1 and rw == 0:
            self._read_low_nibble = False
            if self._awaiting_4bit_init and rs == 0:
                if nib == 0x03:
                    # Standard HD44780 8-bit reset pulse (0x30) during 4-bit init
                    self.prev_e = e
                    return None
                if nib == 0x02:
                    # Single-nibble 0x20 "Set 4-bit interface" (Ben Eater init!)
                    self._awaiting_4bit_init = False
                    self._nibble_high = None
                    self.prev_e = e
                    return None
                # Non-init command: sync directly into 2-nibble mode
                self._awaiting_4bit_init = False
            elif self._awaiting_4bit_init:
                self._awaiting_4bit_init = False

            if self._nibble_high is None:
                self._nibble_high = (nib << 4) & 0xF0
            else:
                val = self._nibble_high | nib
                self._nibble_high = None
                if rs == 0:
                    self._execute_command(val)
                else:
                    self._write_data(val)

        self.prev_e = e
        return read_val

    def _execute_command(self, cmd):
        if cmd == 0x01:
            # Clear display
            self.clear()
            self._notify()
        elif (cmd & 0xFE) == 0x02:
            # Return home
            self.cursor = 0
            self.display_shift = 0
            self.in_cgram = False
            self.dirty = True
        elif (cmd & 0xFC) == 0x04:
            # Entry mode set: bit 1 = I/D, bit 0 = S (display shift)
            self.increment = bool(cmd & 0x02)
            self.auto_shift = bool(cmd & 0x01)
        elif (cmd & 0xF8) == 0x08:
            # Display on/off control: bit 2 = D, bit 1 = C, bit 0 = B
            self.display_on = bool(cmd & 0x04)
            self.cursor_on = bool(cmd & 0x02)
            self.blink_on = bool(cmd & 0x01)
            self.dirty = True
        elif (cmd & 0xF0) == 0x10:
            # Cursor or display shift: bit 3 = S/C, bit 2 = R/L
            shift_disp = bool(cmd & 0x08)
            right = bool(cmd & 0x04)
            if shift_disp:
                self.display_shift = (self.display_shift + (-1 if right else 1)) % 40
            else:
                self.cursor = (self.cursor + (1 if right else -1)) & 0x7F
            self.dirty = True
        elif (cmd & 0xE0) == 0x20:
            # Function set: bit 4 (DL) = 1 for 8-bit, 0 for 4-bit
            if self.wiring_mode == "4bit":
                self.four_bit = True
            else:
                self.four_bit = (cmd & 0x10) == 0
            self._nibble_high = None
            self._read_low_nibble = False
        elif (cmd & 0xC0) == 0x40:
            # Set CGRAM address (0..63)
            self.cgram_addr = cmd & 0x3F
            self.in_cgram = True
        elif cmd & 0x80:
            # Set DDRAM address (0..127)
            self.cursor = cmd & 0x7F
            self.in_cgram = False
            self.dirty = True

    def _write_data(self, val):
        val &= 0xFF
        if self.in_cgram:
            self.cgram[self.cgram_addr & 0x3F] = val & 0x1F
            self.cgram_addr = (self.cgram_addr + (1 if self.increment else -1)) & 0x3F
            self.dirty = True
            return

        self.ddram[self.cursor & 0x7F] = val
        if self.increment:
            self.cursor = (self.cursor + 1) & 0x7F
            if self.auto_shift:
                self.display_shift = (self.display_shift + 1) % 40
        else:
            self.cursor = (self.cursor - 1) & 0x7F
            if self.auto_shift:
                self.display_shift = (self.display_shift - 1) % 40
        self._notify()
