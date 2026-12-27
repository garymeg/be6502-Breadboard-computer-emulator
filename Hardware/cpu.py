"""
W65C02S CPU Emulator.
Implements all standard 6502 instructions plus W65C02S CMOS extensions
(BRA, PHX, PHY, PLX, PLY, STZ, INA, DEA, TRB, TSB, BIT imm/zpx/abx,
JMP (abs,X), (zp) indirect, RMB/SMB/BBR/BBS, WAI, STP) with an O(1)
256-entry opcode dispatch table and accurate W65C02S cycle timing.
"""

FLAG_C = 0x01  # Carry
FLAG_Z = 0x02  # Zero
FLAG_I = 0x04  # Interrupt Disable
FLAG_D = 0x08  # Decimal Mode
FLAG_B = 0x10  # Break
FLAG_U = 0x20  # Unused (always 1)
FLAG_V = 0x40  # Overflow
FLAG_N = 0x80  # Negative

# Base W65C02S cycle counts for all 256 opcodes.
# Dynamic extra cycles (taken branches, page crosses, decimal mode) are added at runtime.
_CYCLES = bytes((
    # 0  1  2  3  4  5  6  7  8  9  A  B  C  D  E  F
    7, 6, 2, 1, 5, 3, 5, 5, 3, 2, 2, 1, 6, 4, 6, 5,  # 00-0F
    2, 5, 5, 1, 5, 4, 6, 5, 2, 4, 2, 1, 6, 4, 6, 5,  # 10-1F
    6, 6, 2, 1, 3, 3, 5, 5, 4, 2, 2, 1, 4, 4, 6, 5,  # 20-2F
    2, 5, 5, 1, 4, 4, 6, 5, 2, 4, 2, 1, 4, 4, 6, 5,  # 30-3F
    6, 6, 2, 1, 3, 3, 5, 5, 3, 2, 2, 1, 3, 4, 6, 5,  # 40-4F
    2, 5, 5, 1, 4, 4, 6, 5, 2, 4, 3, 1, 8, 4, 6, 5,  # 50-5F
    6, 6, 2, 1, 3, 3, 5, 5, 4, 2, 2, 1, 6, 4, 6, 5,  # 60-6F
    2, 5, 5, 1, 4, 4, 6, 5, 2, 4, 4, 1, 6, 4, 6, 5,  # 70-7F
    2, 6, 2, 1, 3, 3, 3, 5, 2, 2, 2, 1, 4, 4, 4, 5,  # 80-8F (BRA=2+1 in _branch)
    2, 6, 5, 1, 4, 4, 4, 5, 2, 5, 2, 1, 4, 5, 5, 5,  # 90-9F
    2, 6, 2, 1, 3, 3, 3, 5, 2, 2, 2, 1, 4, 4, 4, 5,  # A0-AF
    2, 5, 5, 1, 4, 4, 4, 5, 2, 4, 2, 1, 4, 4, 4, 5,  # B0-BF
    2, 6, 2, 1, 3, 3, 5, 5, 2, 2, 2, 3, 4, 4, 6, 5,  # C0-CF
    2, 5, 5, 1, 4, 4, 6, 5, 2, 4, 3, 3, 4, 4, 7, 5,  # D0-DF
    2, 6, 2, 1, 3, 3, 5, 5, 2, 2, 2, 1, 4, 4, 6, 5,  # E0-EF
    2, 5, 5, 1, 4, 4, 6, 5, 2, 4, 4, 1, 4, 4, 7, 5,  # F0-FF
))


class W65C02S:
    def __init__(self, bus):
        self.bus = bus
        self.a = 0x00
        self.x = 0x00
        self.y = 0x00
        self.sp = 0xFD
        self.pc = 0x0000
        self.p = FLAG_U | FLAG_I
        self.cycles = 0
        self.stopped = False
        self.waiting = False
        self._extra_cycles = 0

    def _read(self, addr):
        return self.bus.read(addr & 0xFFFF)

    def _write(self, addr, val):
        self.bus.write(addr & 0xFFFF, val & 0xFF)

    def _read16(self, addr):
        bus_read = self.bus.read
        lo = bus_read(addr & 0xFFFF)
        hi = bus_read((addr + 1) & 0xFFFF)
        return lo | (hi << 8)

    def _fetch(self):
        pc = self.pc
        val = self.bus.read(pc)
        self.pc = (pc + 1) & 0xFFFF
        return val

    def _fetch16(self):
        bus_read = self.bus.read
        pc = self.pc
        lo = bus_read(pc)
        pc = (pc + 1) & 0xFFFF
        hi = bus_read(pc)
        self.pc = (pc + 1) & 0xFFFF
        return lo | (hi << 8)

    def _push(self, val):
        sp = self.sp
        self.bus.write(0x0100 | sp, val & 0xFF)
        self.sp = (sp - 1) & 0xFF

    def _pull(self):
        sp = (self.sp + 1) & 0xFF
        self.sp = sp
        return self.bus.read(0x0100 | sp)

    def _set_nz(self, val):
        val &= 0xFF
        self.p = (self.p & ~(FLAG_N | FLAG_Z)) | (FLAG_Z if val == 0 else 0) | (val & FLAG_N)
        return val

    def reset(self):
        self.a = 0x00
        self.x = 0x00
        self.y = 0x00
        self.sp = 0xFD
        self.p = FLAG_U | FLAG_I
        self.pc = self._read16(0xFFFC)
        self.stopped = False
        self.waiting = False
        self.cycles = 0
        self._extra_cycles = 0

    def nmi(self):
        self.waiting = False
        self._push((self.pc >> 8) & 0xFF)
        self._push(self.pc & 0xFF)
        self._push((self.p & ~FLAG_B) | FLAG_U)
        self.p = (self.p | FLAG_I) & ~FLAG_D
        self.pc = self._read16(0xFFFA)
        self.cycles += 7

    def irq(self):
        self.waiting = False
        if self.p & FLAG_I:
            return
        self._push((self.pc >> 8) & 0xFF)
        self._push(self.pc & 0xFF)
        self._push((self.p & ~FLAG_B) | FLAG_U)
        self.p = (self.p | FLAG_I) & ~FLAG_D
        self.pc = self._read16(0xFFFE)
        self.cycles += 7

    def _branch(self, cond):
        offset = self._fetch()
        if cond:
            if offset & 0x80:
                offset -= 0x100
            old_pc = self.pc
            new_pc = (old_pc + offset) & 0xFFFF
            self.pc = new_pc
            self._extra_cycles += 2 if ((old_pc ^ new_pc) & 0xFF00) else 1

    def _adc(self, val):
        c = 1 if (self.p & FLAG_C) else 0
        if self.p & FLAG_D:
            self._extra_cycles += 1
            lo = (self.a & 0x0F) + (val & 0x0F) + c
            if lo > 9:
                lo += 6
            hi = (self.a >> 4) + (val >> 4) + (1 if lo > 0x0F else 0)
            res_no_hi_fix = ((hi & 0x0F) << 4) | (lo & 0x0F)
            v = (~(self.a ^ val) & (self.a ^ res_no_hi_fix) & 0x80) != 0
            if hi > 9:
                hi += 6
            new_c = hi > 0x0F
            self.a = ((hi & 0x0F) << 4) | (lo & 0x0F)
            self.p = (self.p & ~(FLAG_C | FLAG_V)) | (FLAG_C if new_c else 0) | (FLAG_V if v else 0)
            self._set_nz(self.a)
        else:
            res = self.a + val + c
            v = (~(self.a ^ val) & (self.a ^ res) & 0x80) != 0
            self.p = (self.p & ~(FLAG_C | FLAG_V)) | (FLAG_C if res > 0xFF else 0) | (FLAG_V if v else 0)
            self.a = self._set_nz(res)

    def _sbc(self, val):
        c = 1 if (self.p & FLAG_C) else 0
        if self.p & FLAG_D:
            self._extra_cycles += 1
            lo = (self.a & 0x0F) - (val & 0x0F) - (1 - c)
            borrow = 0
            if lo < 0:
                lo = (lo - 6) & 0x0F
                borrow = 1
            hi = (self.a >> 4) - (val >> 4) - borrow
            if hi < 0:
                hi = (hi - 6) & 0x0F
                new_c = False
            else:
                new_c = True
            bin_res = self.a - val - (1 - c)
            v = ((self.a ^ val) & (self.a ^ bin_res) & 0x80) != 0
            self.a = ((hi & 0x0F) << 4) | (lo & 0x0F)
            self.p = (self.p & ~(FLAG_C | FLAG_V)) | (FLAG_C if new_c else 0) | (FLAG_V if v else 0)
            self._set_nz(self.a)
        else:
            self._adc(val ^ 0xFF)

    def _cmp(self, reg, val):
        diff = reg - val
        self.p = (self.p & ~FLAG_C) | (FLAG_C if reg >= val else 0)
        self._set_nz(diff)

    def _bit(self, val, imm=False):
        z_zero = (self.a & val) == 0
        if imm:
            self.p = (self.p & ~FLAG_Z) | (FLAG_Z if z_zero else 0)
        else:
            self.p = (self.p & ~(FLAG_N | FLAG_V | FLAG_Z)) | (val & (FLAG_N | FLAG_V)) | (FLAG_Z if z_zero else 0)

    def _asl_val(self, val):
        self.p = (self.p & ~FLAG_C) | (FLAG_C if (val & 0x80) else 0)
        return self._set_nz(val << 1)

    def _lsr_val(self, val):
        self.p = (self.p & ~FLAG_C) | (FLAG_C if (val & 0x01) else 0)
        return self._set_nz(val >> 1)

    def _rol_val(self, val):
        c = 1 if (self.p & FLAG_C) else 0
        self.p = (self.p & ~FLAG_C) | (FLAG_C if (val & 0x80) else 0)
        return self._set_nz((val << 1) | c)

    def _ror_val(self, val):
        c = 0x80 if (self.p & FLAG_C) else 0
        self.p = (self.p & ~FLAG_C) | (FLAG_C if (val & 0x01) else 0)
        return self._set_nz((val >> 1) | c)

    # Addressing mode resolvers
    def _addr_zp(self):
        return self._fetch()

    def _addr_zpx(self):
        return (self._fetch() + self.x) & 0xFF

    def _addr_zpy(self):
        return (self._fetch() + self.y) & 0xFF

    def _addr_abs(self):
        return self._fetch16()

    def _addr_abx(self):
        return (self._fetch16() + self.x) & 0xFFFF

    def _addr_abx_r(self):
        base = self._fetch16()
        addr = (base + self.x) & 0xFFFF
        if (base ^ addr) & 0xFF00:
            self._extra_cycles += 1
        return addr

    def _addr_aby(self):
        return (self._fetch16() + self.y) & 0xFFFF

    def _addr_aby_r(self):
        base = self._fetch16()
        addr = (base + self.y) & 0xFFFF
        if (base ^ addr) & 0xFF00:
            self._extra_cycles += 1
        return addr

    def _addr_izx(self):
        zp = (self._fetch() + self.x) & 0xFF
        bus_read = self.bus.read
        return bus_read(zp) | (bus_read((zp + 1) & 0xFF) << 8)

    def _addr_izy(self):
        zp = self._fetch()
        bus_read = self.bus.read
        base = bus_read(zp) | (bus_read((zp + 1) & 0xFF) << 8)
        return (base + self.y) & 0xFFFF

    def _addr_izy_r(self):
        zp = self._fetch()
        bus_read = self.bus.read
        base = bus_read(zp) | (bus_read((zp + 1) & 0xFF) << 8)
        addr = (base + self.y) & 0xFFFF
        if (base ^ addr) & 0xFF00:
            self._extra_cycles += 1
        return addr

    def _addr_izp(self):
        zp = self._fetch()
        bus_read = self.bus.read
        return bus_read(zp) | (bus_read((zp + 1) & 0xFF) << 8)

    def step(self):
        if self.stopped or self.waiting:
            return 0

        self._extra_cycles = 0
        op = self._fetch()
        _DISPATCH[op](self)
        cyc = _CYCLES[op] + self._extra_cycles
        self.cycles += cyc
        return cyc


# ---------------------------------------------------------------------------
# Opcode handlers (top-level functions for fast O(1) tuple dispatch)
# ---------------------------------------------------------------------------
def _op_nop1(c):
    pass

def _op_nop2(c):
    c._fetch()

def _op_nop3(c):
    c._fetch16()

# LDA
def _op_lda_imm(c): c.a = c._set_nz(c._fetch())
def _op_lda_zp(c):  c.a = c._set_nz(c.bus.read(c._addr_zp()))
def _op_lda_zpx(c): c.a = c._set_nz(c.bus.read(c._addr_zpx()))
def _op_lda_abs(c): c.a = c._set_nz(c.bus.read(c._addr_abs()))
def _op_lda_abx(c): c.a = c._set_nz(c.bus.read(c._addr_abx_r()))
def _op_lda_aby(c): c.a = c._set_nz(c.bus.read(c._addr_aby_r()))
def _op_lda_izx(c): c.a = c._set_nz(c.bus.read(c._addr_izx()))
def _op_lda_izy(c): c.a = c._set_nz(c.bus.read(c._addr_izy_r()))
def _op_lda_izp(c): c.a = c._set_nz(c.bus.read(c._addr_izp()))

# LDX
def _op_ldx_imm(c): c.x = c._set_nz(c._fetch())
def _op_ldx_zp(c):  c.x = c._set_nz(c.bus.read(c._addr_zp()))
def _op_ldx_zpy(c): c.x = c._set_nz(c.bus.read(c._addr_zpy()))
def _op_ldx_abs(c): c.x = c._set_nz(c.bus.read(c._addr_abs()))
def _op_ldx_aby(c): c.x = c._set_nz(c.bus.read(c._addr_aby_r()))

# LDY
def _op_ldy_imm(c): c.y = c._set_nz(c._fetch())
def _op_ldy_zp(c):  c.y = c._set_nz(c.bus.read(c._addr_zp()))
def _op_ldy_zpx(c): c.y = c._set_nz(c.bus.read(c._addr_zpx()))
def _op_ldy_abs(c): c.y = c._set_nz(c.bus.read(c._addr_abs()))
def _op_ldy_abx(c): c.y = c._set_nz(c.bus.read(c._addr_abx_r()))

# STA
def _op_sta_zp(c):  c.bus.write(c._addr_zp(), c.a)
def _op_sta_zpx(c): c.bus.write(c._addr_zpx(), c.a)
def _op_sta_abs(c): c.bus.write(c._addr_abs(), c.a)
def _op_sta_abx(c): c.bus.write(c._addr_abx(), c.a)
def _op_sta_aby(c): c.bus.write(c._addr_aby(), c.a)
def _op_sta_izx(c): c.bus.write(c._addr_izx(), c.a)
def _op_sta_izy(c): c.bus.write(c._addr_izy(), c.a)
def _op_sta_izp(c): c.bus.write(c._addr_izp(), c.a)

# STX / STY / STZ
def _op_stx_zp(c):  c.bus.write(c._addr_zp(), c.x)
def _op_stx_zpy(c): c.bus.write(c._addr_zpy(), c.x)
def _op_stx_abs(c): c.bus.write(c._addr_abs(), c.x)

def _op_sty_zp(c):  c.bus.write(c._addr_zp(), c.y)
def _op_sty_zpx(c): c.bus.write(c._addr_zpx(), c.y)
def _op_sty_abs(c): c.bus.write(c._addr_abs(), c.y)

def _op_stz_zp(c):  c.bus.write(c._addr_zp(), 0)
def _op_stz_zpx(c): c.bus.write(c._addr_zpx(), 0)
def _op_stz_abs(c): c.bus.write(c._addr_abs(), 0)
def _op_stz_abx(c): c.bus.write(c._addr_abx(), 0)

# Transfers
def _op_tax(c): c.x = c._set_nz(c.a)
def _op_tay(c): c.y = c._set_nz(c.a)
def _op_txa(c): c.a = c._set_nz(c.x)
def _op_tya(c): c.a = c._set_nz(c.y)
def _op_tsx(c): c.x = c._set_nz(c.sp)
def _op_txs(c): c.sp = c.x

# Stack
def _op_pha(c): c._push(c.a)
def _op_pla(c): c.a = c._set_nz(c._pull())
def _op_php(c): c._push(c.p | FLAG_B | FLAG_U)
def _op_plp(c): c.p = (c._pull() & ~FLAG_B) | FLAG_U
def _op_phx(c): c._push(c.x)
def _op_plx(c): c.x = c._set_nz(c._pull())
def _op_phy(c): c._push(c.y)
def _op_ply(c): c.y = c._set_nz(c._pull())

# AND
def _op_and_imm(c): c.a = c._set_nz(c.a & c._fetch())
def _op_and_zp(c):  c.a = c._set_nz(c.a & c.bus.read(c._addr_zp()))
def _op_and_zpx(c): c.a = c._set_nz(c.a & c.bus.read(c._addr_zpx()))
def _op_and_abs(c): c.a = c._set_nz(c.a & c.bus.read(c._addr_abs()))
def _op_and_abx(c): c.a = c._set_nz(c.a & c.bus.read(c._addr_abx_r()))
def _op_and_aby(c): c.a = c._set_nz(c.a & c.bus.read(c._addr_aby_r()))
def _op_and_izx(c): c.a = c._set_nz(c.a & c.bus.read(c._addr_izx()))
def _op_and_izy(c): c.a = c._set_nz(c.a & c.bus.read(c._addr_izy_r()))
def _op_and_izp(c): c.a = c._set_nz(c.a & c.bus.read(c._addr_izp()))

# ORA
def _op_ora_imm(c): c.a = c._set_nz(c.a | c._fetch())
def _op_ora_zp(c):  c.a = c._set_nz(c.a | c.bus.read(c._addr_zp()))
def _op_ora_zpx(c): c.a = c._set_nz(c.a | c.bus.read(c._addr_zpx()))
def _op_ora_abs(c): c.a = c._set_nz(c.a | c.bus.read(c._addr_abs()))
def _op_ora_abx(c): c.a = c._set_nz(c.a | c.bus.read(c._addr_abx_r()))
def _op_ora_aby(c): c.a = c._set_nz(c.a | c.bus.read(c._addr_aby_r()))
def _op_ora_izx(c): c.a = c._set_nz(c.a | c.bus.read(c._addr_izx()))
def _op_ora_izy(c): c.a = c._set_nz(c.a | c.bus.read(c._addr_izy_r()))
def _op_ora_izp(c): c.a = c._set_nz(c.a | c.bus.read(c._addr_izp()))

# EOR
def _op_eor_imm(c): c.a = c._set_nz(c.a ^ c._fetch())
def _op_eor_zp(c):  c.a = c._set_nz(c.a ^ c.bus.read(c._addr_zp()))
def _op_eor_zpx(c): c.a = c._set_nz(c.a ^ c.bus.read(c._addr_zpx()))
def _op_eor_abs(c): c.a = c._set_nz(c.a ^ c.bus.read(c._addr_abs()))
def _op_eor_abx(c): c.a = c._set_nz(c.a ^ c.bus.read(c._addr_abx_r()))
def _op_eor_aby(c): c.a = c._set_nz(c.a ^ c.bus.read(c._addr_aby_r()))
def _op_eor_izx(c): c.a = c._set_nz(c.a ^ c.bus.read(c._addr_izx()))
def _op_eor_izy(c): c.a = c._set_nz(c.a ^ c.bus.read(c._addr_izy_r()))
def _op_eor_izp(c): c.a = c._set_nz(c.a ^ c.bus.read(c._addr_izp()))

# BIT / TSB / TRB
def _op_bit_imm(c): c._bit(c._fetch(), imm=True)
def _op_bit_zp(c):  c._bit(c.bus.read(c._addr_zp()))
def _op_bit_zpx(c): c._bit(c.bus.read(c._addr_zpx()))
def _op_bit_abs(c): c._bit(c.bus.read(c._addr_abs()))
def _op_bit_abx(c): c._bit(c.bus.read(c._addr_abx_r()))

def _op_tsb_zp(c):
    addr = c._addr_zp()
    v = c.bus.read(addr)
    c.p = (c.p & ~FLAG_Z) | (FLAG_Z if (c.a & v) == 0 else 0)
    c.bus.write(addr, v | c.a)

def _op_tsb_abs(c):
    addr = c._addr_abs()
    v = c.bus.read(addr)
    c.p = (c.p & ~FLAG_Z) | (FLAG_Z if (c.a & v) == 0 else 0)
    c.bus.write(addr, v | c.a)

def _op_trb_zp(c):
    addr = c._addr_zp()
    v = c.bus.read(addr)
    c.p = (c.p & ~FLAG_Z) | (FLAG_Z if (c.a & v) == 0 else 0)
    c.bus.write(addr, v & (~c.a & 0xFF))

def _op_trb_abs(c):
    addr = c._addr_abs()
    v = c.bus.read(addr)
    c.p = (c.p & ~FLAG_Z) | (FLAG_Z if (c.a & v) == 0 else 0)
    c.bus.write(addr, v & (~c.a & 0xFF))

# ADC
def _op_adc_imm(c): c._adc(c._fetch())
def _op_adc_zp(c):  c._adc(c.bus.read(c._addr_zp()))
def _op_adc_zpx(c): c._adc(c.bus.read(c._addr_zpx()))
def _op_adc_abs(c): c._adc(c.bus.read(c._addr_abs()))
def _op_adc_abx(c): c._adc(c.bus.read(c._addr_abx_r()))
def _op_adc_aby(c): c._adc(c.bus.read(c._addr_aby_r()))
def _op_adc_izx(c): c._adc(c.bus.read(c._addr_izx()))
def _op_adc_izy(c): c._adc(c.bus.read(c._addr_izy_r()))
def _op_adc_izp(c): c._adc(c.bus.read(c._addr_izp()))

# SBC
def _op_sbc_imm(c): c._sbc(c._fetch())
def _op_sbc_zp(c):  c._sbc(c.bus.read(c._addr_zp()))
def _op_sbc_zpx(c): c._sbc(c.bus.read(c._addr_zpx()))
def _op_sbc_abs(c): c._sbc(c.bus.read(c._addr_abs()))
def _op_sbc_abx(c): c._sbc(c.bus.read(c._addr_abx_r()))
def _op_sbc_aby(c): c._sbc(c.bus.read(c._addr_aby_r()))
def _op_sbc_izx(c): c._sbc(c.bus.read(c._addr_izx()))
def _op_sbc_izy(c): c._sbc(c.bus.read(c._addr_izy_r()))
def _op_sbc_izp(c): c._sbc(c.bus.read(c._addr_izp()))

# CMP / CPX / CPY
def _op_cmp_imm(c): c._cmp(c.a, c._fetch())
def _op_cmp_zp(c):  c._cmp(c.a, c.bus.read(c._addr_zp()))
def _op_cmp_zpx(c): c._cmp(c.a, c.bus.read(c._addr_zpx()))
def _op_cmp_abs(c): c._cmp(c.a, c.bus.read(c._addr_abs()))
def _op_cmp_abx(c): c._cmp(c.a, c.bus.read(c._addr_abx_r()))
def _op_cmp_aby(c): c._cmp(c.a, c.bus.read(c._addr_aby_r()))
def _op_cmp_izx(c): c._cmp(c.a, c.bus.read(c._addr_izx()))
def _op_cmp_izy(c): c._cmp(c.a, c.bus.read(c._addr_izy_r()))
def _op_cmp_izp(c): c._cmp(c.a, c.bus.read(c._addr_izp()))

def _op_cpx_imm(c): c._cmp(c.x, c._fetch())
def _op_cpx_zp(c):  c._cmp(c.x, c.bus.read(c._addr_zp()))
def _op_cpx_abs(c): c._cmp(c.x, c.bus.read(c._addr_abs()))

def _op_cpy_imm(c): c._cmp(c.y, c._fetch())
def _op_cpy_zp(c):  c._cmp(c.y, c.bus.read(c._addr_zp()))
def _op_cpy_abs(c): c._cmp(c.y, c.bus.read(c._addr_abs()))

# INC / DEC
def _op_ina(c): c.a = c._set_nz(c.a + 1)
def _op_dea(c): c.a = c._set_nz(c.a - 1)
def _op_inx(c): c.x = c._set_nz(c.x + 1)
def _op_dex(c): c.x = c._set_nz(c.x - 1)
def _op_iny(c): c.y = c._set_nz(c.y + 1)
def _op_dey(c): c.y = c._set_nz(c.y - 1)

def _op_inc_zp(c):
    addr = c._addr_zp()
    c.bus.write(addr, c._set_nz(c.bus.read(addr) + 1))

def _op_inc_zpx(c):
    addr = c._addr_zpx()
    c.bus.write(addr, c._set_nz(c.bus.read(addr) + 1))

def _op_inc_abs(c):
    addr = c._addr_abs()
    c.bus.write(addr, c._set_nz(c.bus.read(addr) + 1))

def _op_inc_abx(c):
    addr = c._addr_abx()
    c.bus.write(addr, c._set_nz(c.bus.read(addr) + 1))

def _op_dec_zp(c):
    addr = c._addr_zp()
    c.bus.write(addr, c._set_nz(c.bus.read(addr) - 1))

def _op_dec_zpx(c):
    addr = c._addr_zpx()
    c.bus.write(addr, c._set_nz(c.bus.read(addr) - 1))

def _op_dec_abs(c):
    addr = c._addr_abs()
    c.bus.write(addr, c._set_nz(c.bus.read(addr) - 1))

def _op_dec_abx(c):
    addr = c._addr_abx()
    c.bus.write(addr, c._set_nz(c.bus.read(addr) - 1))

# Shifts & Rotates
def _op_asl_a(c):   c.a = c._asl_val(c.a)
def _op_asl_zp(c):  a = c._addr_zp();    c.bus.write(a, c._asl_val(c.bus.read(a)))
def _op_asl_zpx(c): a = c._addr_zpx();   c.bus.write(a, c._asl_val(c.bus.read(a)))
def _op_asl_abs(c): a = c._addr_abs();   c.bus.write(a, c._asl_val(c.bus.read(a)))
def _op_asl_abx(c): a = c._addr_abx_r(); c.bus.write(a, c._asl_val(c.bus.read(a)))

def _op_lsr_a(c):   c.a = c._lsr_val(c.a)
def _op_lsr_zp(c):  a = c._addr_zp();    c.bus.write(a, c._lsr_val(c.bus.read(a)))
def _op_lsr_zpx(c): a = c._addr_zpx();   c.bus.write(a, c._lsr_val(c.bus.read(a)))
def _op_lsr_abs(c): a = c._addr_abs();   c.bus.write(a, c._lsr_val(c.bus.read(a)))
def _op_lsr_abx(c): a = c._addr_abx_r(); c.bus.write(a, c._lsr_val(c.bus.read(a)))

def _op_rol_a(c):   c.a = c._rol_val(c.a)
def _op_rol_zp(c):  a = c._addr_zp();    c.bus.write(a, c._rol_val(c.bus.read(a)))
def _op_rol_zpx(c): a = c._addr_zpx();   c.bus.write(a, c._rol_val(c.bus.read(a)))
def _op_rol_abs(c): a = c._addr_abs();   c.bus.write(a, c._rol_val(c.bus.read(a)))
def _op_rol_abx(c): a = c._addr_abx_r(); c.bus.write(a, c._rol_val(c.bus.read(a)))

def _op_ror_a(c):   c.a = c._ror_val(c.a)
def _op_ror_zp(c):  a = c._addr_zp();    c.bus.write(a, c._ror_val(c.bus.read(a)))
def _op_ror_zpx(c): a = c._addr_zpx();   c.bus.write(a, c._ror_val(c.bus.read(a)))
def _op_ror_abs(c): a = c._addr_abs();   c.bus.write(a, c._ror_val(c.bus.read(a)))
def _op_ror_abx(c): a = c._addr_abx_r(); c.bus.write(a, c._ror_val(c.bus.read(a)))

# Branches
def _op_bcc(c): c._branch((c.p & FLAG_C) == 0)
def _op_bcs(c): c._branch((c.p & FLAG_C) != 0)
def _op_beq(c): c._branch((c.p & FLAG_Z) != 0)
def _op_bne(c): c._branch((c.p & FLAG_Z) == 0)
def _op_bmi(c): c._branch((c.p & FLAG_N) != 0)
def _op_bpl(c): c._branch((c.p & FLAG_N) == 0)
def _op_bvc(c): c._branch((c.p & FLAG_V) == 0)
def _op_bvs(c): c._branch((c.p & FLAG_V) != 0)
def _op_bra(c): c._branch(True)

# Jumps, Subroutines, Interrupts
def _op_jmp_abs(c): c.pc = c._fetch16()
def _op_jmp_ind(c): c.pc = c._read16(c._fetch16())
def _op_jmp_iax(c): c.pc = c._read16((c._fetch16() + c.x) & 0xFFFF)

def _op_jsr(c):
    target = c._fetch16()
    ret = (c.pc - 1) & 0xFFFF
    c._push((ret >> 8) & 0xFF)
    c._push(ret & 0xFF)
    c.pc = target

def _op_rts(c):
    lo = c._pull()
    hi = c._pull()
    c.pc = ((lo | (hi << 8)) + 1) & 0xFFFF

def _op_rti(c):
    c.p = (c._pull() & ~FLAG_B) | FLAG_U
    lo = c._pull()
    hi = c._pull()
    c.pc = lo | (hi << 8)

def _op_brk(c):
    c.pc = (c.pc + 1) & 0xFFFF
    c._push((c.pc >> 8) & 0xFF)
    c._push(c.pc & 0xFF)
    c._push(c.p | FLAG_B | FLAG_U)
    c.p = (c.p | FLAG_I) & ~FLAG_D
    c.pc = c._read16(0xFFFE)

# Flags & Power Control
def _op_clc(c): c.p &= ~FLAG_C
def _op_sec(c): c.p |= FLAG_C
def _op_cli(c): c.p &= ~FLAG_I
def _op_sei(c): c.p |= FLAG_I
def _op_clv(c): c.p &= ~FLAG_V
def _op_cld(c): c.p &= ~FLAG_D
def _op_sed(c): c.p |= FLAG_D
def _op_wai(c): c.waiting = True
def _op_stp(c): c.stopped = True


# Rockwell W65C02S bit manipulation helpers
def _make_rmb(mask):
    inv = (~mask) & 0xFF
    def _fn(c):
        a = c._addr_zp()
        c.bus.write(a, c.bus.read(a) & inv)
    return _fn

def _make_smb(mask):
    def _fn(c):
        a = c._addr_zp()
        c.bus.write(a, c.bus.read(a) | mask)
    return _fn

def _make_bbr(mask):
    def _fn(c):
        v = c.bus.read(c._addr_zp())
        offset = c._fetch()
        if (v & mask) == 0:
            if offset & 0x80:
                offset -= 0x100
            old_pc = c.pc
            new_pc = (old_pc + offset) & 0xFFFF
            c.pc = new_pc
            if (old_pc ^ new_pc) & 0xFF00:
                c._extra_cycles += 1
    return _fn

def _make_bbs(mask):
    def _fn(c):
        v = c.bus.read(c._addr_zp())
        offset = c._fetch()
        if (v & mask) != 0:
            if offset & 0x80:
                offset -= 0x100
            old_pc = c.pc
            new_pc = (old_pc + offset) & 0xFFFF
            c.pc = new_pc
            if (old_pc ^ new_pc) & 0xFF00:
                c._extra_cycles += 1
    return _fn


def _build_dispatch():
    tbl = [_op_nop1] * 256

    # Multi-byte W65C02S NOPs
    for op in (0x02, 0x22, 0x42, 0x62, 0x82, 0xC2, 0xE2, 0x44, 0x54, 0xD4, 0xF4):
        tbl[op] = _op_nop2
    for op in (0x5C, 0xDC, 0xFC):
        tbl[op] = _op_nop3

    # Rockwell bit operations
    for bit in range(8):
        mask = 1 << bit
        tbl[(bit << 4) | 0x07] = _make_rmb(mask)
        tbl[(bit << 4) | 0x87] = _make_smb(mask)
        tbl[(bit << 4) | 0x0F] = _make_bbr(mask)
        tbl[(bit << 4) | 0x8F] = _make_bbs(mask)

    ops = {
        # LDA
        0xA9: _op_lda_imm, 0xA5: _op_lda_zp,  0xB5: _op_lda_zpx,
        0xAD: _op_lda_abs, 0xBD: _op_lda_abx, 0xB9: _op_lda_aby,
        0xA1: _op_lda_izx, 0xB1: _op_lda_izy, 0xB2: _op_lda_izp,
        # LDX
        0xA2: _op_ldx_imm, 0xA6: _op_ldx_zp,  0xB6: _op_ldx_zpy,
        0xAE: _op_ldx_abs, 0xBE: _op_ldx_aby,
        # LDY
        0xA0: _op_ldy_imm, 0xA4: _op_ldy_zp,  0xB4: _op_ldy_zpx,
        0xAC: _op_ldy_abs, 0xBC: _op_ldy_abx,
        # STA
        0x85: _op_sta_zp,  0x95: _op_sta_zpx, 0x8D: _op_sta_abs,
        0x9D: _op_sta_abx, 0x99: _op_sta_aby, 0x81: _op_sta_izx,
        0x91: _op_sta_izy, 0x92: _op_sta_izp,
        # STX / STY / STZ
        0x86: _op_stx_zp,  0x96: _op_stx_zpy, 0x8E: _op_stx_abs,
        0x84: _op_sty_zp,  0x94: _op_sty_zpx, 0x8C: _op_sty_abs,
        0x64: _op_stz_zp,  0x74: _op_stz_zpx, 0x9C: _op_stz_abs, 0x9E: _op_stz_abx,
        # Transfers
        0xAA: _op_tax, 0xA8: _op_tay, 0x8A: _op_txa,
        0x98: _op_tya, 0xBA: _op_tsx, 0x9A: _op_txs,
        # Stack
        0x48: _op_pha, 0x68: _op_pla, 0x08: _op_php, 0x28: _op_plp,
        0xDA: _op_phx, 0xFA: _op_plx, 0x5A: _op_phy, 0x7A: _op_ply,
        # AND
        0x29: _op_and_imm, 0x25: _op_and_zp,  0x35: _op_and_zpx,
        0x2D: _op_and_abs, 0x3D: _op_and_abx, 0x39: _op_and_aby,
        0x21: _op_and_izx, 0x31: _op_and_izy, 0x32: _op_and_izp,
        # ORA
        0x09: _op_ora_imm, 0x05: _op_ora_zp,  0x15: _op_ora_zpx,
        0x0D: _op_ora_abs, 0x1D: _op_ora_abx, 0x19: _op_ora_aby,
        0x01: _op_ora_izx, 0x11: _op_ora_izy, 0x12: _op_ora_izp,
        # EOR
        0x49: _op_eor_imm, 0x45: _op_eor_zp,  0x55: _op_eor_zpx,
        0x4D: _op_eor_abs, 0x5D: _op_eor_abx, 0x59: _op_eor_aby,
        0x41: _op_eor_izx, 0x51: _op_eor_izy, 0x52: _op_eor_izp,
        # BIT / TSB / TRB
        0x89: _op_bit_imm, 0x24: _op_bit_zp,  0x34: _op_bit_zpx,
        0x2C: _op_bit_abs, 0x3C: _op_bit_abx,
        0x04: _op_tsb_zp,  0x0C: _op_tsb_abs,
        0x14: _op_trb_zp,  0x1C: _op_trb_abs,
        # ADC
        0x69: _op_adc_imm, 0x65: _op_adc_zp,  0x75: _op_adc_zpx,
        0x6D: _op_adc_abs, 0x7D: _op_adc_abx, 0x79: _op_adc_aby,
        0x61: _op_adc_izx, 0x71: _op_adc_izy, 0x72: _op_adc_izp,
        # SBC
        0xE9: _op_sbc_imm, 0xE5: _op_sbc_zp,  0xF5: _op_sbc_zpx,
        0xED: _op_sbc_abs, 0xFD: _op_sbc_abx, 0xF9: _op_sbc_aby,
        0xE1: _op_sbc_izx, 0xF1: _op_sbc_izy, 0xF2: _op_sbc_izp,
        # CMP / CPX / CPY
        0xC9: _op_cmp_imm, 0xC5: _op_cmp_zp,  0xD5: _op_cmp_zpx,
        0xCD: _op_cmp_abs, 0xDD: _op_cmp_abx, 0xD9: _op_cmp_aby,
        0xC1: _op_cmp_izx, 0xD1: _op_cmp_izy, 0xD2: _op_cmp_izp,
        0xE0: _op_cpx_imm, 0xE4: _op_cpx_zp,  0xEC: _op_cpx_abs,
        0xC0: _op_cpy_imm, 0xC4: _op_cpy_zp,  0xCC: _op_cpy_abs,
        # INC / DEC
        0x1A: _op_ina, 0x3A: _op_dea, 0xE8: _op_inx, 0xCA: _op_dex,
        0xC8: _op_iny, 0x88: _op_dey,
        0xE6: _op_inc_zp,  0xF6: _op_inc_zpx, 0xEE: _op_inc_abs, 0xFE: _op_inc_abx,
        0xC6: _op_dec_zp,  0xD6: _op_dec_zpx, 0xCE: _op_dec_abs, 0xDE: _op_dec_abx,
        # Shifts & Rotates
        0x0A: _op_asl_a, 0x06: _op_asl_zp, 0x16: _op_asl_zpx, 0x0E: _op_asl_abs, 0x1E: _op_asl_abx,
        0x4A: _op_lsr_a, 0x46: _op_lsr_zp, 0x56: _op_lsr_zpx, 0x4E: _op_lsr_abs, 0x5E: _op_lsr_abx,
        0x2A: _op_rol_a, 0x26: _op_rol_zp, 0x36: _op_rol_zpx, 0x2E: _op_rol_abs, 0x3E: _op_rol_abx,
        0x6A: _op_ror_a, 0x66: _op_ror_zp, 0x76: _op_ror_zpx, 0x6E: _op_ror_abs, 0x7E: _op_ror_abx,
        # Branches
        0x90: _op_bcc, 0xB0: _op_bcs, 0xF0: _op_beq, 0xD0: _op_bne,
        0x30: _op_bmi, 0x10: _op_bpl, 0x50: _op_bvc, 0x70: _op_bvs,
        0x80: _op_bra,
        # Jumps / Subroutines / Interrupts
        0x4C: _op_jmp_abs, 0x6C: _op_jmp_ind, 0x7C: _op_jmp_iax,
        0x20: _op_jsr, 0x60: _op_rts, 0x40: _op_rti, 0x00: _op_brk,
        # Flags & Control
        0x18: _op_clc, 0x38: _op_sec, 0x58: _op_cli, 0x78: _op_sei,
        0xB8: _op_clv, 0xD8: _op_cld, 0xF8: _op_sed,
        0xCB: _op_wai, 0xDB: _op_stp,
    }
    for op, fn in ops.items():
        tbl[op] = fn
    return tuple(tbl)


_DISPATCH = _build_dispatch()
