"""
System Bus & 74HC00 Address Decoding for the Ben Eater 6502 Computer.

Memory Map:
  $0000 - $3FFF (16 KB): 62256 RAM
  $4000 - $47FF ( 2 KB): Optional VIC Screen ($4000) & Color ($4400) RAM
  $4800 - $48FF (256 B): Optional MOS 6581/8580 SID Sound Chip ($4800-$481F)
  $4900 - $497F (128 B): Optional VIC Regs ($4900), Palette ($4910), Sprites ($4940)
  $4C00 - $4FFF ( 1 KB): Optional VIC Custom Charset RAM ($80-$FF)
  $5000 - $5FFF ( 4 KB): W65C51N ACIA (UART) - mirrored every 4 bytes
  $6000 - $7FFF ( 8 KB): W65C22S VIA        - mirrored every 16 bytes
  $8000 - $FFFF (32 KB): 28C256 EEPROM (ROM)
"""


class Bus:
    def __init__(self, ram=None, rom=None, via=None, acia=None, vic=None, sid=None, nop_sled=False):
        self.ram = ram
        self.rom = rom
        self.via = via
        self.acia = acia
        self.vic = vic
        self.sid = sid
        self.nop_sled = nop_sled

        self.last_addr = 0x0000
        self.last_data = 0x00
        self.last_rw = "r"

    def read(self, addr):
        addr &= 0xFFFF
        if self.nop_sled:
            val = 0xEA
        elif addr >= 0x8000:
            rom = self.rom
            val = rom.data[addr & 0x7FFF] if rom is not None else 0xEA
        elif addr < 0x4000:
            ram = self.ram
            val = ram.data[addr] if ram is not None else 0x00
        elif addr >= 0x6000:
            via = self.via
            val = via.read(addr) if via is not None else 0x00
        elif addr >= 0x5000:
            acia = self.acia
            val = acia.read(addr) if acia is not None else 0x00
        elif 0x4800 <= addr < 0x4900:
            sid = self.sid
            val = sid.read(addr) if sid is not None else 0x00
        else:
            vic = self.vic
            val = vic.read(addr) if vic is not None else 0x00

        self.last_addr = addr
        self.last_data = val
        self.last_rw = "r"
        return val

    def write(self, addr, val):
        addr &= 0xFFFF
        val &= 0xFF
        self.last_addr = addr
        self.last_data = val
        self.last_rw = "w"

        if self.nop_sled:
            return
        if addr < 0x4000:
            ram = self.ram
            if ram is not None:
                ram.data[addr] = val
        elif addr >= 0x8000:
            rom = self.rom
            if rom is not None:
                rom.write(addr, val)
        elif addr >= 0x6000:
            via = self.via
            if via is not None:
                via.write(addr, val)
        elif addr >= 0x5000:
            acia = self.acia
            if acia is not None:
                acia.write(addr, val)
        elif 0x4800 <= addr < 0x4900:
            sid = self.sid
            if sid is not None:
                sid.write(addr, val)
        else:
            vic = self.vic
            if vic is not None:
                vic.write(addr, val)
