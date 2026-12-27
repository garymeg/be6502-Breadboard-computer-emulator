"""
62256 32 KB SRAM (mapped as 16 KB at $0000-$3FFF in Ben Eater's 6502).
Includes Zero Page ($0000-$00FF) and Stack ($0100-$01FF).
"""


class RAM:
    BASE_ADDR = 0x0000
    SIZE = 0x4000  # 16 KB ($0000 - $3FFF)

    def __init__(self, size=SIZE):
        self.size = size
        self.data = bytearray(size)

    def read(self, addr):
        return self.data[addr & 0x3FFF]

    def write(self, addr, val):
        self.data[addr & 0x3FFF] = val & 0xFF

    def clear(self):
        for i in range(self.size):
            self.data[i] = 0
