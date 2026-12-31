"""
W65C22S VIA (Versatile Interface Adapter) mapped at $6000-$7FFF.
Registers mirror every 16 bytes (addr & 0x0F).

Implements:
  - Port A & Port B with DDRA/DDRB direction control
  - Optional HD44780 16x2 LCD attachment on PORTB + PORTA (E/RW/RS)
  - Optional Virtual Datasette tape drive on PA0-PA3 + CA1
  - Optional Virtual Atari/C64 Joystick on PA0-PA4 (active-low: b0=N/Up,
    b1=S/Down, b2=W/Left, b3=E/Right, b4=Fire; automatically yields PA0-PA3
    to Tape whenever DDRA sets PA0-PA2 as tape outputs)
  - Timer 1 (one-shot, free-running, PB7 output toggle)
  - Timer 2 (one-shot timed & PB6 pulse-counting)
  - Shift Register (SR) with 8-bit shift timing
  - PCR handshake edge detection (CA1/CA2/CB1/CB2) & ACR input latching
  - IFR / IER interrupt flags, bit-7 set/clear semantics, and IRQ signaling
"""


class VIA:
    BASE_ADDR = 0x6000
    END_ADDR = 0x7FFF

    # Register offsets
    REG_ORB = 0x00     # Port B Output/Input
    REG_ORA = 0x01     # Port A Output/Input (with handshake)
    REG_DDRB = 0x02    # Data Direction B
    REG_DDRA = 0x03    # Data Direction A
    REG_T1CL = 0x04    # Timer 1 Counter Low (read) / Latch Low (write)
    REG_T1CH = 0x05    # Timer 1 Counter High (write loads & starts)
    REG_T1LL = 0x06    # Timer 1 Latch Low
    REG_T1LH = 0x07    # Timer 1 Latch High
    REG_T2CL = 0x08    # Timer 2 Counter Low (read) / Latch Low (write)
    REG_T2CH = 0x09    # Timer 2 Counter High (write loads & starts)
    REG_SR = 0x0A      # Shift Register
    REG_ACR = 0x0B     # Auxiliary Control Register
    REG_PCR = 0x0C     # Peripheral Control Register
    REG_IFR = 0x0D     # Interrupt Flag Register
    REG_IER = 0x0E     # Interrupt Enable Register
    REG_ORA_NH = 0x0F  # Port A Output/Input (no handshake)

    # IFR / IER bit masks
    IFR_CA2 = 0x01
    IFR_CA1 = 0x02
    IFR_SR = 0x04
    IFR_CB2 = 0x08
    IFR_CB1 = 0x10
    IFR_T2 = 0x20
    IFR_T1 = 0x40
    IFR_IRQ = 0x80

    def __init__(self, lcd=None, tape=None):
        self.lcd = lcd
        self.tape = tape
        self._lcd_read_val = 0x00

        # Port output latches and external input pin states
        self.ora = 0x00
        self.orb = 0x00
        self.ddra = 0x00
        self.ddrb = 0x00
        self.input_a = 0xFF
        self.input_b = 0xFF
        self.latch_a = 0xFF
        self.latch_b = 0xFF

        # Virtual Atari/C64 Joystick on PA0-PA4 (active-low: 1=released, 0=pressed)
        #   b0=Up(N), b1=Down(S), b2=Left(W), b3=Right(E), b4=Fire
        self.joystick_enabled = True
        self.joystick_a = 0x1F

        # Timer 1 state
        self.t1_counter = 0xFFFF
        self.t1_latch_lo = 0xFF
        self.t1_latch_hi = 0xFF
        self.t1_active = False
        self.t1_pb7_state = 1

        # Timer 2 state
        self.t2_counter = 0xFFFF
        self.t2_latch_lo = 0xFF
        self.t2_active = False

        # Control & Interrupt registers
        self.acr = 0x00
        self.pcr = 0x00
        self.ifr = 0x00
        self.ier = 0x00

        # Shift register state
        self.sr = 0x00
        self.sr_bits_left = 0

        # Control line states for edge detection
        self._ca1 = 1
        self._ca2 = 1
        self._cb1 = 1
        self._cb2 = 1
        self._prev_pb6 = 1

    def reset(self):
        self.ora = 0x00
        self.orb = 0x00
        self.ddra = 0x00
        self.ddrb = 0x00
        self.acr = 0x00
        self.pcr = 0x00
        self.ifr = 0x00
        self.ier = 0x00
        self.sr = 0x00
        self.sr_bits_left = 0
        self.t1_active = False
        self.t2_active = False
        self.t1_pb7_state = 1

    def _read_ext_b(self):
        return self.latch_b if (self.acr & 0x02) else self.input_b

    def _read_ext_a(self):
        ext = self.latch_a if (self.acr & 0x01) else self.input_a
        # When not in Tape output mode (DDRA PA0-PA2 == 0x07), PA0-PA4 read the
        # active-low virtual joystick without clobbering PA3 tape SENSE or PA5-PA7 LCD.
        if self.joystick_enabled and (self.ddra & 0x07) != 0x07:
            ext = (ext & 0xE0) | (self.joystick_a & 0x1F)
        return ext

    def set_joystick(self, mask):
        """Set active-low 5-bit joystick state on PA0-PA4 (1=released, 0=pressed)."""
        self.joystick_a = mask & 0x1F

    def irq_pending(self):
        return (self.ifr & self.ier & 0x7F) != 0

    def _effective_orb(self):
        val = self.orb
        if self.acr & 0x80:
            if self.t1_pb7_state:
                val |= 0x80
            else:
                val &= 0x7F
        return val

    def get_led_portb(self):
        """Return 8-bit driven output level on PORTB (only output pins drive LEDs HIGH)."""
        return self._effective_orb() & self.ddrb

    def get_led_porta(self):
        """Return 8-bit driven output level on PORTA (only output pins drive LEDs HIGH)."""
        return self.ora & self.ddra

    def set_input_a(self, val):
        self.input_a = val & 0xFF

    def set_input_a_bit(self, bit, level):
        if level:
            self.input_a |= (1 << bit)
        else:
            self.input_a &= ~(1 << bit)

    def set_input_b(self, val):
        val &= 0xFF
        pb6 = (val >> 6) & 1
        if (self.acr & 0x20) and self._prev_pb6 == 1 and pb6 == 0 and self.t2_active:
            self._step_t2(1)
        self._prev_pb6 = pb6
        self.input_b = val

    def set_ca1(self, level):
        level = 1 if level else 0
        if level != self._ca1:
            rising = (self.pcr & 0x01) != 0
            if (rising and level == 1) or (not rising and level == 0):
                self.ifr |= self.IFR_CA1
                if self.acr & 0x01:
                    self.latch_a = self.input_a
            self._ca1 = level

    def set_ca2(self, level):
        level = 1 if level else 0
        ca2_ctrl = (self.pcr >> 1) & 0x07
        if ca2_ctrl < 4 and level != self._ca2:
            rising = (ca2_ctrl & 0x02) != 0
            if (rising and level == 1) or (not rising and level == 0):
                self.ifr |= self.IFR_CA2
        self._ca2 = level

    def set_cb1(self, level):
        level = 1 if level else 0
        if level != self._cb1:
            rising = (self.pcr & 0x10) != 0
            if (rising and level == 1) or (not rising and level == 0):
                self.ifr |= self.IFR_CB1
                if self.acr & 0x02:
                    self.latch_b = self.input_b
            self._cb1 = level

    def set_cb2(self, level):
        level = 1 if level else 0
        cb2_ctrl = (self.pcr >> 5) & 0x07
        if cb2_ctrl < 4 and level != self._cb2:
            rising = (cb2_ctrl & 0x02) != 0
            if (rising and level == 1) or (not rising and level == 0):
                self.ifr |= self.IFR_CB2
        self._cb2 = level

    def _step_t1(self, cycles):
        if not self.t1_active:
            self.t1_counter = (self.t1_counter - cycles) & 0xFFFF
            return
        self.t1_counter -= cycles
        if self.t1_counter < 0:
            self.ifr |= self.IFR_T1
            if self.acr & 0x40:
                latch = (self.t1_latch_hi << 8) | self.t1_latch_lo
                if self.acr & 0x80:
                    self.t1_pb7_state ^= 1
                if latch == 0:
                    self.t1_counter = 0
                else:
                    self.t1_counter = (latch + 1 + self.t1_counter) & 0xFFFF
            else:
                if self.acr & 0x80:
                    self.t1_pb7_state = 1
                self.t1_active = False
                self.t1_counter &= 0xFFFF

    def _step_t2(self, cycles):
        if not self.t2_active:
            self.t2_counter = (self.t2_counter - cycles) & 0xFFFF
            return
        self.t2_counter -= cycles
        if self.t2_counter < 0:
            self.ifr |= self.IFR_T2
            self.t2_active = False
            self.t2_counter &= 0xFFFF

    def tick(self, cycles=1):
        """Advance VIA timers, shift register, and attached tape drive."""
        if cycles <= 0:
            return
        self._step_t1(cycles)
        if not (self.acr & 0x20):
            self._step_t2(cycles)
        if self.sr_bits_left > 0:
            sr_mode = (self.acr >> 2) & 0x07
            if sr_mode != 0:
                self.sr_bits_left -= cycles
                if self.sr_bits_left <= 0:
                    self.sr_bits_left = 0
                    self.ifr |= self.IFR_SR
        if self.tape is not None:
            self.tape.tick(cycles, self)

    def read(self, addr):
        reg = addr & 0x0F

        if reg == self.REG_ORB:
            cb2_ind = ((self.pcr >> 5) & 0x07) in (1, 3)
            self.ifr &= ~(self.IFR_CB1 | (0 if cb2_ind else self.IFR_CB2))
            ext_b = self._read_ext_b()
            out_b = self._effective_orb()
            if self.lcd is not None:
                if self.lcd.wiring_mode == "4bit":
                    if (out_b >> 5) & 1:  # PB5 = RW == 1
                        return (out_b & self.ddrb) | ((self._lcd_read_val & 0x0F) & (~self.ddrb & 0xFF))
                elif (self.ora >> 6) & 1:  # PA6 = RW == 1 (8-bit mode)
                    return self._lcd_read_val & 0xFF
            return (out_b & self.ddrb) | (ext_b & (~self.ddrb & 0xFF))

        if reg == self.REG_ORA:
            ca2_ind = ((self.pcr >> 1) & 0x07) in (1, 3)
            self.ifr &= ~(self.IFR_CA1 | (0 if ca2_ind else self.IFR_CA2))
            ext_a = self._read_ext_a()
            return (self.ora & self.ddra) | (ext_a & (~self.ddra & 0xFF))

        if reg == self.REG_ORA_NH:
            ext_a = self._read_ext_a()
            return (self.ora & self.ddra) | (ext_a & (~self.ddra & 0xFF))

        if reg == self.REG_DDRB:
            return self.ddrb
        if reg == self.REG_DDRA:
            return self.ddra

        if reg == self.REG_T1CL:
            self.ifr &= ~self.IFR_T1
            return self.t1_counter & 0xFF
        if reg == self.REG_T1CH:
            return (self.t1_counter >> 8) & 0xFF
        if reg == self.REG_T1LL:
            return self.t1_latch_lo
        if reg == self.REG_T1LH:
            return self.t1_latch_hi

        if reg == self.REG_T2CL:
            self.ifr &= ~self.IFR_T2
            return self.t2_counter & 0xFF
        if reg == self.REG_T2CH:
            return (self.t2_counter >> 8) & 0xFF

        if reg == self.REG_SR:
            self.ifr &= ~self.IFR_SR
            if (self.acr >> 2) & 0x07:
                self.sr_bits_left = 8
            return self.sr

        if reg == self.REG_ACR:
            return self.acr
        if reg == self.REG_PCR:
            return self.pcr

        if reg == self.REG_IFR:
            val = self.ifr & 0x7F
            if (val & self.ier) != 0:
                val |= self.IFR_IRQ
            return val

        if reg == self.REG_IER:
            return (self.ier & 0x7F) | 0x80

        return 0x00

    def write(self, addr, val):
        val &= 0xFF
        reg = addr & 0x0F

        if reg == self.REG_ORB:
            cb2_ind = ((self.pcr >> 5) & 0x07) in (1, 3)
            self.ifr &= ~(self.IFR_CB1 | (0 if cb2_ind else self.IFR_CB2))
            self.orb = val
            if self.lcd is not None and self.lcd.wiring_mode == "4bit":
                res = self.lcd.update_portb_4bit(self._effective_orb())
                if res is not None:
                    self._lcd_read_val = res

        elif reg == self.REG_ORA:
            ca2_ind = ((self.pcr >> 1) & 0x07) in (1, 3)
            self.ifr &= ~(self.IFR_CA1 | (0 if ca2_ind else self.IFR_CA2))
            self.ora = val
            if self.lcd is not None and self.lcd.wiring_mode == "8bit":
                res = self.lcd.update_signals(val, self._effective_orb())
                if res is not None:
                    self._lcd_read_val = res
            if self.tape is not None:
                self.tape.update_pins(val, self)

        elif reg == self.REG_ORA_NH:
            self.ora = val
            if self.lcd is not None and self.lcd.wiring_mode == "8bit":
                res = self.lcd.update_signals(val, self._effective_orb())
                if res is not None:
                    self._lcd_read_val = res
            if self.tape is not None:
                self.tape.update_pins(val, self)

        elif reg == self.REG_DDRB:
            self.ddrb = val

        elif reg == self.REG_DDRA:
            self.ddra = val
            # When 6502 initializes tape pins (PA0-2 out, PA3 in), sync virtual tape from K_NAME ($02D0)
            if self.tape is not None and not self.tape.motor and (val & 0x0F) == 0x07:
                self.tape.sync_from_name(self)

        elif reg == self.REG_T1CL or reg == self.REG_T1LL:
            self.t1_latch_lo = val

        elif reg == self.REG_T1CH:
            self.t1_latch_hi = val
            self.t1_counter = (val << 8) | self.t1_latch_lo
            self.ifr &= ~self.IFR_T1
            self.t1_active = True
            if self.acr & 0x80:
                self.t1_pb7_state = 0

        elif reg == self.REG_T1LH:
            self.t1_latch_hi = val
            self.ifr &= ~self.IFR_T1

        elif reg == self.REG_T2CL:
            self.t2_latch_lo = val

        elif reg == self.REG_T2CH:
            self.t2_counter = (val << 8) | self.t2_latch_lo
            self.ifr &= ~self.IFR_T2
            self.t2_active = True

        elif reg == self.REG_SR:
            self.sr = val
            self.ifr &= ~self.IFR_SR
            if (self.acr >> 2) & 0x07:
                self.sr_bits_left = 8

        elif reg == self.REG_ACR:
            self.acr = val

        elif reg == self.REG_PCR:
            self.pcr = val

        elif reg == self.REG_IFR:
            self.ifr &= ~(val & 0x7F)

        elif reg == self.REG_IER:
            if val & 0x80:
                self.ier |= (val & 0x7F)
            else:
                self.ier &= ~(val & 0x7F)
