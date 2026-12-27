// ============================================================================
// be6502 Complete 32 KB System ROM — Master KickAssembler Build File
//
// Build directly with KickAssembler v5.25 (or run: python -B ../roms/build_ar_rom.py):
//   java -jar KickAss.jar ar_basic.asm -odir ../roms
//
// Memory Map:
//   $8000 - $A0xx : Microsoft BASIC 6502        (msbasic.asm)
//   $A100 - $BFFF : Microsoft BASIC Extensions  (basic_ext.asm)
//   $C000 - $DFFF : Action Replay 65C02 Monitor (ar_monitor.asm + opcode_tables.asm)
//   $E000 - $FFF9 : be6502 KERNAL + Jump Table  (kernal.asm)
//   $FFFA - $FFFF : 65C02 Hardware Vectors      (NMI, RESET, IRQ/BRK)
// ============================================================================

.cpu _65c02
.encoding "ascii"

.file [name="ar_basic.bin", type="bin", segments="ROM"]
.segmentdef ROM [start=$8000, min=$8000, max=$FFFF, fill, fillByte=$EA]
.segment ROM

#import "msbasic.asm"
#import "ar_monitor.asm"
#import "opcode_tables.asm"
#import "kernal.asm"
#import "basic_ext.asm"
#import "rom_apps_b1.asm"

* = KRN_END "ROM Easter-Egg Games"
#import "rom_apps_b2.asm"

* = $FFFA "Hardware Vectors"
    .word MON_NMI
    .word MON_RESET
    .word MON_IRQ

// Compile-time region & Zero-Page safety assertions
.assert "msbasic.asm overflowed into basic_ext ($A100)", MSBASIC_END <= $A100, true
.assert "basic_ext + Bank1 overflowed into Monitor ($C000)", B1_END <= $C000, true
.assert "ar_monitor.asm overflowed into KERNAL ($E000)", (OP_MODE + 256) <= $E000, true
.assert "kernal + Bank2 overflowed into Jump Table ($FFAE)", B2_END <= $FFAE, true
.assert "TXTPTR ZP constant mismatch", TXTPTR == <(GENERIC_TXTPTR - GENERIC_CHRGET + CHRGET), true
.assert "CHRGOT ZP constant mismatch", CHRGOT == <(GENERIC_CHRGOT - GENERIC_CHRGET + CHRGET), true
.assert "CHRGOT2 ZP constant mismatch", CHRGOT2 == <(GENERIC_CHRGOT2 - GENERIC_CHRGET + CHRGET), true
.assert "RNDSEED ZP constant mismatch", RNDSEED == <(GENERIC_RNDSEED - GENERIC_CHRGET + CHRGET), true
