"""
Convert a raw 6502 .bin file into an Action Replay Monitor hex loader (.txt).

Usage:
  python tools/bin2mon.py <input.bin> [start_hex] [--go <addr_hex> | --save <NAME>] [-o <output.txt>]

Examples:
  python tools/bin2mon.py build/codebreaker.bin 0301 --go 030D
  python tools/bin2mon.py build/codebreaker.bin 0301 --save CODEBREAKER
  python tools/bin2mon.py software/prism_lab.bin 0300 --go 0300
"""

import argparse
from pathlib import Path


def main():
    p = argparse.ArgumentParser(description="Convert .bin to Action Replay Monitor loader .txt")
    p.add_argument("input", help="Path to input .bin file")
    p.add_argument("start", nargs="?", default="0301", help="Start address in hex (default: 0301)")
    p.add_argument("--go", dest="go_addr", default=None, help="Append 'G <addr>' at end (hex)")
    p.add_argument("--save", dest="save_name", default=None, help="Append 'S <start> <end> <NAME>' at end")
    p.add_argument("-o", "--output", default=None, help="Output .txt path (default: <stem>_monitor.txt)")
    args = p.parse_args()

    in_path = Path(args.input)
    data = in_path.read_bytes()
    start = int(args.start, 16)
    end = start + len(data) - 1

    out_path = Path(args.output) if args.output else in_path.with_name(f"{in_path.stem}_monitor.txt")

    lines = []
    for off in range(0, len(data), 16):
        chunk = data[off:off + 16]
        hex_bytes = " ".join(f"{b:02X}" for b in chunk)
        lines.append(f": {start + off:04X} {hex_bytes}")

    if args.save_name:
        lines.append(f"S {start:04X} {end:04X} {args.save_name.upper()}")
    if args.go_addr:
        lines.append(f"G {int(args.go_addr, 16):04X}")

    out_path.write_text("\n".join(lines) + "\n", encoding="ascii")
    print(f"Wrote {out_path} ({len(data)} bytes, ${start:04X}-${end:04X}, {len(lines)} lines)")


if __name__ == "__main__":
    main()
