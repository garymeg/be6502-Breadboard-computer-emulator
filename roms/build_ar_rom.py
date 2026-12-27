"""
Builds ar_basic.bin (32 KB System ROM) using KickAssembler v5.25 from the
native KickAssembler sources in be6502/asm/ and writes the output .bin file
into be6502/roms/:
  - asm/ar_basic.asm      Master ROM project file
  - asm/msbasic.asm       ($8000 - $A0xx) Microsoft BASIC 6502
  - asm/basic_ext.asm     ($A100 - $BFFF) Microsoft BASIC Extensions
  - asm/ar_monitor.asm    ($C000 - $DFFF) Action Replay 65C02 Monitor
  - asm/opcode_tables.asm Shared W65C02S mnemonic/opcode lookup tables
  - asm/kernal.asm        ($E000 - $FFF9) KERNAL + Fixed Jump Table ($FFC0-$FFF5)
  - Output: roms/ar_basic.bin (32,768 bytes)

Usage:
  python -B H:\be6502\roms\build_ar_rom.py
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile


def _find_toolchain():
    java_exe = os.environ.get("JAVA_EXE")
    kick_jar = os.environ.get("KICKASS_JAR")

    # Check VS Code User settings.json for configured KickAssembler paths
    appdata = os.environ.get("APPDATA", "")
    vscode_settings = os.path.join(appdata, "Code", "User", "settings.json")
    if os.path.isfile(vscode_settings):
        try:
            with open(vscode_settings, "r", encoding="utf-8") as f:
                # Strip simple // comments if present
                lines = [ln for ln in f if not ln.lstrip().startswith("//")]
                cfg = json.loads("".join(lines))
            if not java_exe and cfg.get("kickassembler.java.runtime"):
                java_exe = cfg["kickassembler.java.runtime"]
            if not kick_jar and cfg.get("kickassembler.assembler.jar"):
                kick_jar = cfg["kickassembler.assembler.jar"]
        except Exception:
            pass

    if not java_exe or not os.path.isfile(java_exe):
        java_exe = shutil.which("java") or "java"

    if not kick_jar or not os.path.isfile(kick_jar):
        candidates = [
            os.path.join(os.path.expanduser("~"), "DeveloperTools", "KickAssembler", "KickAss.jar"),
            r"C:\KickAssembler\KickAss.jar",
            r"C:\Tools\KickAssembler\KickAss.jar",
        ]
        for c in candidates:
            if os.path.isfile(c):
                kick_jar = c
                break

    if not kick_jar or not os.path.isfile(kick_jar):
        raise FileNotFoundError(
            "KickAss.jar not found. Set KICKASS_JAR env var or configure "
            "'kickassembler.assembler.jar' in VS Code settings."
        )
    return java_exe, kick_jar


def build():
    roms_dir = os.path.dirname(os.path.abspath(__file__))
    be6502_dir = os.path.dirname(roms_dir)
    asm_dir = os.path.join(be6502_dir, "asm")

    master_asm = os.path.join(asm_dir, "ar_basic.asm")
    out_bin = os.path.join(roms_dir, "ar_basic.bin")

    java_exe, kick_jar = _find_toolchain()

    # Build into a PC temp dir so KickAssembler's .sym file never consumes flash on CIRCUITPY
    with tempfile.TemporaryDirectory(prefix="be6502_kick_") as tmp_dir:
        cmd = [java_exe, "-jar", kick_jar, master_asm, "-odir", tmp_dir]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.stdout:
            print(res.stdout.rstrip())
        if res.stderr:
            print(res.stderr.rstrip(), file=sys.stderr)
        if res.returncode != 0 or "ERROR IN ASSERTION" in res.stdout:
            sys.exit(res.returncode or 1)

        tmp_bin = os.path.join(tmp_dir, "ar_basic.bin")
        with open(tmp_bin, "rb") as f:
            rom = f.read()

    assert len(rom) == 0x8000, f"Expected 32768-byte ROM, got {len(rom)} bytes"
    with open(out_bin, "wb") as f:
        f.write(rom)
    nmi = rom[0x7FFA] | (rom[0x7FFB] << 8)
    rst = rom[0x7FFC] | (rom[0x7FFD] << 8)
    irq = rom[0x7FFE] | (rom[0x7FFF] << 8)
    print(f"\nVerified {out_bin} ({len(rom)} bytes) — KickAssembler build OK")
    print(f"Vectors: NMI=${nmi:04X}, RESET=${rst:04X}, IRQ=${irq:04X}")


if __name__ == "__main__":
    build()
