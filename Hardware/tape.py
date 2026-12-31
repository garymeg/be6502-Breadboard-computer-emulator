"""
Virtual Commodore-style Pulse-Width Datasette for the Ben Eater 6502 Emulator.

Attached to the W65C22S VIA (non-overlapping with HD44780 LCD on PORTB & PA5-PA7):
  PA0 (out): MOTOR  (1 = motor running, 0 = stopped / auto-rewind)
  PA1 (out): WRITE  (rising edge 0->1 records a pulse of elapsed 6502 cycles)
  PA2 (out): REC    (1 = record mode, 0 = playback mode)
  PA3 (in) : SENSE  (0 = tape present & data available, 1 = no tape / end-of-tape)
  CA1 (in) : READ   (falling edge triggered on each replayed magnetic flux pulse)

Runs strictly in emulated 6502 CPU cycle time (ticked via VIA.tick), making
pulse-width timing 100% deterministic at any host speed.

.tap File Format (v1):
  Bytes 0..11 : b"BE6502-TAPE\\x00"
  Byte  12    : version = 1
  Byte  13    : resolution = 4 (cycles per tick)
  Bytes 14..15: reserved (0, 0)
  Bytes 16..  : pulse stream:
                  1..255 -> pulse duration = byte * 4 cycles
                  0      -> extended 24-bit LE cycle count in next 3 bytes
"""

import os
import re

TAP_MAGIC = b"BE6502-TAPE\x00"
TAP_VERSION = 1
TAP_RES = 4  # 4 CPU cycles per byte unit (180->45, 380->95, 640->160)
K_NAME_ADDR = 0x02D0  # Shared 16-byte null-padded KERNAL/MOS filename buffer
K_NAME_LEN = 16


def _sanitize_tape_name(raw_name):
    """Convert a 6502 tape filename (e.g. 'HELLO', 'MY GAME') into a safe '<name>.tap' filename."""
    if not raw_name:
        return None
    name = raw_name.strip().lower()
    if name.endswith(".tap"):
        name = name[:-4].strip()
    # Replace whitespace/unsafe chars with '_' and keep only portable filename characters
    name = re.sub(r"[^a-z0-9._-]+", "_", name)
    name = name.strip("._-")
    if not name or name in (".", ".."):
        return None
    return name + ".tap"


class VirtualTapeDrive:
    def __init__(self, tape_dir="tapes", default_tape="default.tap", verbose=True, ram=None):
        self.tape_dir = tape_dir
        self.default_tape = default_tape
        self.verbose = verbose
        self.ram = ram
        self._ram_tapes = {}
        self.current_name = default_tape

        # Active cassette pulse list (list of cycle durations)
        self._pulses = []
        self._play_idx = 0
        self._play_countdown = 0
        self._play_anchored = False

        # Recording state
        self._rec_pulses = []
        self._cycles_since_edge = 0
        self._has_first_edge = False

        # VIA pin state
        self.motor = 0
        self.rec = 0
        self._prev_write = 0
        self._matched_by_fallback = False

        # Pre-load default tape from disk if present
        self._load_if_exists(default_tape)

    def read_requested_name(self):
        """Read and sanitize the 6502 KERNAL/MOS filename at K_NAME ($02D0-$02DF), or None if empty."""
        if self.ram is None:
            return None
        chars = []
        for i in range(K_NAME_LEN):
            b = self.ram.read(K_NAME_ADDR + i)
            if b == 0:
                break
            if 0x20 <= b <= 0x7E:
                chars.append(chr(b))
        return _sanitize_tape_name("".join(chars))

    def _tape_exists(self, name):
        """Return True if a .tap file exists in RAM cache or on disk."""
        if not name.endswith(".tap"):
            name = name + ".tap"
        if name in self._ram_tapes:
            return True
        return os.path.isfile(self._tape_path(name))

    def _find_prefix_match(self, prefix):
        """Return the first .tap filename whose stem starts with `prefix` (case-insensitive), or None."""
        pfx = prefix.lower()
        for cand in self.list_tapes():
            stem = cand[:-4].lower() if cand.lower().endswith(".tap") else cand.lower()
            if stem.startswith(pfx):
                return cand
        return None

    def sync_from_name(self, via=None):
        """
        Auto-insert a '.tap' matching K_NAME ($02D0-$02DF) before SAVE/LOAD/VERIFY:
          1. Blank filename: pick the first available .tap file encountered.
          2. Exact filename match: insert '<name>.tap'.
          3. Partial filename: prefix-match start of available .tap filenames
             (e.g. LOAD "he" -> hello.tap).
          4. Otherwise select '<name>.tap' as new/empty (for SAVE or ?NO TAPE on LOAD).
        Called when the 6502 configures VIA DDRA for tape I/O (PA0-2 out, PA3 in).
        """
        req = self.read_requested_name()
        self._matched_by_fallback = False

        if req:
            target = req
            if not self._tape_exists(req):
                prefix = req[:-4] if req.lower().endswith(".tap") else req
                matched = self._find_prefix_match(prefix)
                if matched:
                    target = matched
                    self._matched_by_fallback = True

            if target != self.current_name or not self._pulses:
                prev = self.current_name
                found = self.insert(target)
                if self.verbose and target != prev:
                    if self._matched_by_fallback:
                        print("[TAPE] Matched '{}' -> {} ({} pulses)".format(
                            req[:-4], target, len(self._pulses)))
                    elif found:
                        print("[TAPE] Inserted {} ({} pulses)".format(target, len(self._pulses)))
                    else:
                        print("[TAPE] Selected {} (new / empty)".format(target))
            else:
                self.rewind()
        else:
            # Blank filename: load the first available .tap file encountered
            available = self.list_tapes()
            if available:
                first_tap = available[0]
                self._matched_by_fallback = True
                if first_tap != self.current_name or not self._pulses:
                    prev = self.current_name
                    self.insert(first_tap)
                    if self.verbose and first_tap != prev:
                        print("[TAPE] Auto-loaded first tape: {} ({} pulses)".format(
                            first_tap, len(self._pulses)))
                else:
                    self.rewind()
            else:
                self._pulses = []
                self.current_name = self.default_tape
                self._matched_by_fallback = True
                self.rewind()

        if via is not None:
            via.set_input_a_bit(3, self.sense_bit())

    def _tape_path(self, name):
        if not name.endswith(".tap"):
            name = name + ".tap"
        if self.tape_dir:
            return os.path.join(self.tape_dir, name)
        return name

    def _encode_tap(self, pulses):
        out = bytearray(TAP_MAGIC)
        out.append(TAP_VERSION)
        out.append(TAP_RES)
        out.append(0)
        out.append(0)
        for cyc in pulses:
            if cyc <= 0:
                continue
            units = (cyc + (TAP_RES // 2)) // TAP_RES
            if 1 <= units <= 255:
                out.append(units)
            else:
                out.append(0)
                out.append(cyc & 0xFF)
                out.append((cyc >> 8) & 0xFF)
                out.append((cyc >> 16) & 0xFF)
        return bytes(out)

    def _decode_tap(self, raw):
        if len(raw) < 16 or raw[:12] != TAP_MAGIC:
            return []
        res = raw[13] if raw[13] > 0 else TAP_RES
        pulses = []
        i = 16
        n = len(raw)
        while i < n:
            b = raw[i]
            i += 1
            if b != 0:
                pulses.append(b * res)
            else:
                if i + 3 > n:
                    break
                cyc = raw[i] | (raw[i + 1] << 8) | (raw[i + 2] << 16)
                i += 3
                pulses.append(cyc)
        return pulses

    def _load_if_exists(self, name):
        if name in self._ram_tapes:
            self._pulses = self._decode_tap(self._ram_tapes[name])
            self.rewind()
            return True
        path = self._tape_path(name)
        try:
            with open(path, "rb") as f:
                raw = f.read()
            self._ram_tapes[name] = raw
            self._pulses = self._decode_tap(raw)
            self.rewind()
            return True
        except OSError:
            return False

    def _persist_tape(self, name, raw):
        self._ram_tapes[name] = raw
        path = self._tape_path(name)
        try:
            if self.tape_dir:
                os.makedirs(self.tape_dir, exist_ok=True)
            with open(path, "wb") as f:
                f.write(raw)
            if self.verbose:
                print("[TAPE] Saved {} ({} pulses, {} B) to disk".format(name, len(self._pulses), len(raw)))
            return True
        except OSError:
            if self.verbose:
                print("[TAPE] Saved {} ({} pulses, {} B) to RAM (disk read-only)".format(name, len(self._pulses), len(raw)))
            return False

    def insert(self, name):
        """Select/insert a virtual cassette by name and rewind it. Returns True if tape data exists."""
        if not name.endswith(".tap"):
            name = name + ".tap"
        self.current_name = name
        self._pulses = []
        found = self._load_if_exists(name)
        self.rewind()
        return found

    def rewind(self):
        """Rewind the current cassette to the beginning."""
        self._play_idx = 0
        self._play_anchored = False
        self._play_countdown = self._pulses[0] if self._pulses else 0

    def list_tapes(self):
        """Return sorted list of available .tap names in RAM and flash."""
        names = set(self._ram_tapes.keys())
        if self.tape_dir:
            try:
                for fn in os.listdir(self.tape_dir):
                    if fn.endswith(".tap"):
                        names.add(fn)
            except OSError:
                pass
        return sorted(names)

    def has_data(self):
        """True if tape has pulses remaining for playback (or is recording)."""
        if self.rec:
            return True
        return self._play_idx < len(self._pulses)

    def sense_bit(self):
        """PA3 input state: 0 = tape ready/data available, 1 = no tape / EOT."""
        return 0 if self.has_data() else 1

    def update_pins(self, porta, via=None):
        """Called whenever VIA PORTA output changes."""
        new_motor = porta & 0x01
        new_write = (porta >> 1) & 0x01
        new_rec = (porta >> 2) & 0x01

        # Motor starting (0 -> 1)
        if not self.motor and new_motor:
            self.motor = 1
            self.rec = new_rec
            self._prev_write = new_write
            if self.rec:
                self._rec_pulses = []
                self._cycles_since_edge = 0
                self._has_first_edge = False
            else:
                self.rewind()
                # Small lead-in delay before first CA1 edge so 6502 can arm T1
                if self._pulses:
                    self._play_countdown = 120

        # Motor stopping (1 -> 0)
        elif self.motor and not new_motor:
            if self.rec and self._rec_pulses:
                req = self.read_requested_name()
                if req:
                    self.current_name = req
                elif self._matched_by_fallback or not self.current_name:
                    self.current_name = self.default_tape
                self._matched_by_fallback = False
                self._pulses = self._rec_pulses
                raw = self._encode_tap(self._pulses)
                self._persist_tape(self.current_name, raw)
                self._rec_pulses = []
            self.motor = 0
            self.rec = 0
            self._has_first_edge = False
            self.rewind()

        # While motor is running in record mode, capture rising edges on PA1
        elif self.motor:
            self.rec = new_rec
            if self.rec and self._prev_write == 0 and new_write == 1:
                if self._has_first_edge:
                    self._rec_pulses.append(self._cycles_since_edge)
                else:
                    self._has_first_edge = True
                self._cycles_since_edge = 0

        self._prev_write = new_write
        if via is not None:
            via.set_input_a_bit(3, self.sense_bit())

    def tick(self, cycles, via):
        """Advance tape transport by `cycles` 6502 CPU cycles."""
        if not self.motor:
            via.set_input_a_bit(3, self.sense_bit())
            return

        if self.rec:
            if self._has_first_edge:
                self._cycles_since_edge += cycles
            via.set_input_a_bit(3, 0)
            return

        # Playback mode: first emit a lead-in anchor CA1 edge, then replay every pulse 1:1
        if not self._play_anchored:
            if not self._pulses:
                via.set_input_a_bit(3, 1)
                return
            self._play_countdown -= cycles
            if self._play_countdown <= 0:
                via.set_ca1(1)
                via.set_ca1(0)
                via.set_ca1(1)
                self._play_anchored = True
                self._play_idx = 0
                self._play_countdown = self._pulses[0]
            via.set_input_a_bit(3, 0)
            return

        if self._play_idx < len(self._pulses):
            self._play_countdown -= cycles
            if self._play_countdown <= 0:
                # Generate falling edge on VIA CA1 (1 -> 0 -> 1)
                via.set_ca1(1)
                via.set_ca1(0)
                via.set_ca1(1)
                self._play_idx += 1
                if self._play_idx < len(self._pulses):
                    self._play_countdown += self._pulses[self._play_idx]
                    if self._play_countdown < 1:
                        self._play_countdown = 1
                else:
                    self._play_countdown = 80
            via.set_input_a_bit(3, 0)
        else:
            if self._play_countdown > 0:
                self._play_countdown -= cycles
                via.set_input_a_bit(3, 0)
            else:
                via.set_input_a_bit(3, 1)
