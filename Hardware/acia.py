"""
W65C51N ACIA (Asynchronous Communications Interface Adapter / UART)
Mapped at $5000-$5FFF (registers mirrored every 4 bytes: addr & 0x03).

Registers:
  $5000 (0): Data Register (Read = RX byte, Write = TX byte)
  $5001 (1): Status Register (Read = Status & clears IRQ, Write = Programmed Reset)
  $5002 (2): Command Register (Bit 1: 0 = RX IRQ enabled, 1 = RX IRQ disabled)
  $5003 (3): Control Register

On PC Python, connects to the Pygame keyboard input queue (RX) and the
second Pygame Serial Console window (TX), with optional stdout mirroring or
custom serial-like objects for headless testing.
"""

import sys


class ACIA:
    BASE_ADDR = 0x5000
    END_ADDR = 0x5FFF

    REG_DATA = 0x00
    REG_STATUS = 0x01
    REG_COMMAND = 0x02
    REG_CONTROL = 0x03

    STATUS_RDRF = 0x08  # Bit 3: Receive Data Register Full
    STATUS_TDRE = 0x10  # Bit 4: Transmit Data Register Empty
    STATUS_IRQ = 0x80   # Bit 7: Interrupt Request occurred

    CMD_IRQ_DISABLE = 0x02  # Bit 1: 1 = RX IRQ disabled, 0 = RX IRQ enabled

    def __init__(self, serial_port=None, keyboard=None, tx_callback=None, echo_stdout=False):
        self.command = self.CMD_IRQ_DISABLE
        self.control = 0x00
        self._rx_buf = bytearray()
        self._rx_head = 0
        self._irq_flag = False
        self.tx_callback = tx_callback
        self.echo_stdout = echo_stdout
        self.serial = serial_port
        # Keyboard source defaults to serial_port (e.g. PygameHost) when not separate
        self.keyboard = keyboard if keyboard is not None else serial_port

        if serial_port is not None:
            self.port_name = getattr(serial_port, "port_name", type(serial_port).__name__)
        else:
            self.port_name = "headless"

    def is_connected(self):
        if self.serial is None:
            return True
        return getattr(self.serial, "connected", True)

    def _has_rx(self):
        return self._rx_head < len(self._rx_buf)

    def inject_rx(self, data):
        """Append raw bytes into the RX buffer (useful for keyboard input, paste, or tests)."""
        if isinstance(data, str):
            data = data.encode("latin-1", "replace")
        if data:
            self._rx_buf.extend(data)
            if (self.command & self.CMD_IRQ_DISABLE) == 0:
                self._irq_flag = True

    def poll_rx(self):
        """Read any pending keyboard/serial bytes into the ACIA RX buffer."""
        src = self.keyboard
        if src is None:
            return
        try:
            waiting = src.in_waiting
            if waiting and waiting > 0:
                data = src.read(waiting)
                if data:
                    self._rx_buf.extend(data)
                    if (self.command & self.CMD_IRQ_DISABLE) == 0:
                        self._irq_flag = True
        except Exception:
            pass

    def irq_pending(self):
        return self._irq_flag and ((self.command & self.CMD_IRQ_DISABLE) == 0)

    def _tx_byte(self, val):
        b = val & 0xFF
        if self.tx_callback is not None:
            self.tx_callback(b)
        if self.serial is not None:
            try:
                self.serial.write(bytes((b,)))
            except Exception:
                pass
            if self.echo_stdout:
                try:
                    sys.stdout.write(chr(b))
                    sys.stdout.flush()
                except Exception:
                    pass
        else:
            # Fallback to stdout when running headless without a serial window
            try:
                sys.stdout.write(chr(b))
                sys.stdout.flush()
            except Exception:
                pass

    def read(self, addr):
        reg = addr & 0x03
        if reg == self.REG_DATA:
            if self._rx_head < len(self._rx_buf):
                val = self._rx_buf[self._rx_head]
                self._rx_head += 1
                if self._rx_head >= len(self._rx_buf):
                    self._rx_buf = bytearray()
                    self._rx_head = 0
                    self._irq_flag = False
                elif self._rx_head >= 64:
                    self._rx_buf = self._rx_buf[self._rx_head:]
                    self._rx_head = 0
                return val
            return 0x00
        if reg == self.REG_STATUS:
            self.poll_rx()
            status = self.STATUS_TDRE
            if self._has_rx():
                status |= self.STATUS_RDRF
            if self._irq_flag:
                status |= self.STATUS_IRQ
                self._irq_flag = False
            return status
        if reg == self.REG_COMMAND:
            return self.command
        if reg == self.REG_CONTROL:
            return self.control
        return 0x00

    def write(self, addr, val):
        val &= 0xFF
        reg = addr & 0x03
        if reg == self.REG_DATA:
            self._tx_byte(val)
        elif reg == self.REG_STATUS:
            # Programmed reset: clears RX/IRQ and disables RX interrupts
            self._rx_buf = bytearray()
            self._rx_head = 0
            self._irq_flag = False
            self.command = self.CMD_IRQ_DISABLE
            self.control = 0x00
        elif reg == self.REG_COMMAND:
            self.command = val
            if val & self.CMD_IRQ_DISABLE:
                self._irq_flag = False
            elif self._has_rx():
                self._irq_flag = True
        elif reg == self.REG_CONTROL:
            self.control = val
