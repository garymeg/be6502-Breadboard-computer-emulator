"""
CLI entry point for `python main.py` (or `python -m Hardware`).
"""

import argparse
from . import config
from .emulator import run


def main(argv=None):
    parser = argparse.ArgumentParser(
        prog="be6502",
        description="Ben Eater 6502 Computer Emulator (Pygame VIC Display + Serial Console)",
    )
    parser.add_argument("--rom", default=None, help="Path to 6502 .bin ROM (default: ar_basic.bin)")
    parser.add_argument("--stage", type=int, choices=(1, 2, 3, 4), default=None, help="Hardware stage 1..4")
    parser.add_argument(
        "--hz",
        type=int,
        default=None,
        help="CPU clock in Hz (0 = halted/step, -1 = unthrottled, default: {})".format(config.TARGET_CPU_HZ),
    )
    parser.add_argument("--scale", type=int, default=None, help="VIC window scale factor (default: 2)")
    parser.add_argument("--no-vic", action="store_true", help="Disable VIC video chip")
    parser.add_argument("--no-sid", action="store_true", help="Disable MOS 6581 SID sound chip ($4800-$481F)")
    parser.add_argument("--no-lcd", action="store_true", help="Disable 3rd Pygame HD44780 LCD window")
    parser.add_argument("--lcd-size", default=None, choices=("1602", "2004", "4002", "1604", "2002", "0802"), help="Initial LCD size preset (default: 1602)")
    parser.add_argument("--lcd-color", default=None, choices=("Green", "Blue", "Orange"), help="Initial LCD backlight color (default: Green)")
    parser.add_argument("--lcd-mode", default=None, choices=("8bit", "4bit"), help="Initial LCD VIA wiring: 8bit (PB+PA) or 4bit (PORTB-only)")
    parser.add_argument("--no-leds", action="store_true", help="Disable 4th Pygame VIA LED window")
    parser.add_argument("--led-port", default=None, choices=("B", "A", "Both"), help="Initial LED port display: B, A, or Both (default: B)")
    parser.add_argument("--led-color", default=None, choices=("Red", "Green", "Blue", "Yellow", "Orange", "White"), help="Initial LED color (default: Red)")
    parser.add_argument("--always-on-top", action="store_true", help="Keep all emulator windows Always On Top")
    parser.add_argument("--no-caps-lock", action="store_true", help="Do not toggle OS Caps Lock on start/exit")
    parser.add_argument("--trace", action="store_true", help="Print CPU instruction trace")
    parser.add_argument("--headless", action="store_true", help="Run without Pygame windows")
    args = parser.parse_args(argv)

    if args.scale is not None:
        config.VIC_WINDOW_SCALE = max(1, args.scale)

    run(
        rom_path=args.rom,
        stage=args.stage,
        enable_vic=(False if args.no_vic else None),
        enable_sid=(False if args.no_sid else None),
        enable_lcd_window=(False if args.no_lcd else None),
        lcd_size=args.lcd_size,
        lcd_color=args.lcd_color,
        lcd_wiring=args.lcd_mode,
        enable_led_window=(False if args.no_leds else None),
        led_port=args.led_port,
        led_color=args.led_color,
        always_on_top=(True if args.always_on_top else None),
        auto_caps_lock=(False if args.no_caps_lock else None),
        headless=args.headless,
        trace=(True if args.trace else None),
        target_hz=args.hz,
    )


if __name__ == "__main__":
    main()
