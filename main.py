#!/usr/bin/env python3
"""
Launch the Ben Eater 6502 Emulator directly with `python main.py`.
"""

import os
import sys


def _launch():
    root_dir = os.path.dirname(os.path.abspath(__file__))
    if root_dir not in sys.path:
        sys.path.insert(0, root_dir)
    from Hardware.__main__ import main

    main()


if __name__ == "__main__":
    _launch()
