"""
MOS 6581 / 8580 SID (Sound Interface Device) Replica for be6502.
Mapped at $4800-$48FF (exact Ben Eater SID register block $4800-$481F,
mirrored every 32 bytes inside $4800-$48FF).

Registers (offset = addr & 0x1F):
  Voice 1 ($00-$06), Voice 2 ($07-$0D), Voice 3 ($0E-$14):
    +0 (W): Freq Lo  (F7..F0)      freq_hz = freq_reg * clock_hz / 16777216
    +1 (W): Freq Hi  (F15..F8)
    +2 (W): PW Lo    (PW7..PW0)    12-bit pulse width (0..4095)
    +3 (W): PW Hi    (PW11..PW8)
    +4 (W): Control  b0=GATE, b1=SYNC, b2=RING, b3=TEST,
                     b4=TRI, b5=SAW, b6=PULSE, b7=NOISE
    +5 (W): Attack (hi nibble 0..15) / Decay (lo nibble 0..15)
    +6 (W): Sustain (hi nibble 0..15) / Release (lo nibble 0..15)

  Filter & Volume ($15-$18):
    $15 (W): Filter Cutoff Lo (bits 2..0)
    $16 (W): Filter Cutoff Hi (bits 10..3) -> 11-bit cutoff (0..2047)
    $17 (W): Resonance (hi nibble 0..15) | Filt Route (b0=V1, b1=V2, b2=V3, b3=Ext)
    $18 (W): Mode & Master Vol: lo=Vol(0..15), b4=LP, b5=BP, b6=HP, b7=3OFF

  Read-Only ($19-$1C):
    $19 (R): POTX ($FF)
    $1A (R): POTY ($FF)
    $1B (R): OSC3 / RANDOM (live upper 8 bits of Voice 3 oscillator)
    $1C (R): ENV3 (live 8-bit envelope level of Voice 3)

Synthesizes real-time 44.1 kHz audio via SDL2 AudioDevice + NumPy.
"""

import math
import threading

try:
    import numpy as np
except ImportError:
    np = None

# Exact MOS 6581/8580 datasheet Attack & Decay/Release times (seconds)
_ATTACK_TIMES = (
    0.002, 0.008, 0.016, 0.024,
    0.038, 0.056, 0.068, 0.080,
    0.100, 0.250, 0.500, 0.800,
    1.000, 3.000, 5.000, 8.000,
)

_DECAY_RELEASE_TIMES = (
    0.006, 0.024, 0.048, 0.072,
    0.114, 0.168, 0.204, 0.240,
    0.300, 0.750, 1.500, 2.400,
    3.000, 9.000, 15.000, 24.000,
)

# Envelope states
_ENV_IDLE = 0
_ENV_ATTACK = 1
_ENV_DECAY = 2
_ENV_SUSTAIN = 3
_ENV_RELEASE = 4


class _SIDVoice:
    __slots__ = (
        "freq_lo",
        "freq_hi",
        "pw_lo",
        "pw_hi",
        "ctrl",
        "ad",
        "sr",
        "phase",
        "lfsr",
        "noise_out",
        "env_state",
        "env_level",
        "last_osc",
        "last_msb",
    )

    def __init__(self):
        self.reset()

    def reset(self):
        self.freq_lo = 0
        self.freq_hi = 0
        self.pw_lo = 0
        self.pw_hi = 0
        self.ctrl = 0
        self.ad = 0
        self.sr = 0
        self.phase = 0.0
        self.lfsr = 0x7FFFF8
        self.noise_out = 0
        self.env_state = _ENV_IDLE
        self.env_level = 0.0
        self.last_osc = 0
        self.last_msb = 0

    def write_reg(self, reg, val):
        if reg == 0:
            self.freq_lo = val
        elif reg == 1:
            self.freq_hi = val
        elif reg == 2:
            self.pw_lo = val
        elif reg == 3:
            self.pw_hi = val & 0x0F
        elif reg == 4:
            old_gate = self.ctrl & 0x01
            new_gate = val & 0x01
            self.ctrl = val
            if val & 0x08:  # TEST bit resets oscillator & noise LFSR
                self.phase = 0.0
                self.lfsr = 0x7FFFF8
            if not old_gate and new_gate:
                self.env_state = _ENV_ATTACK
            elif old_gate and not new_gate:
                self.env_state = _ENV_RELEASE
        elif reg == 5:
            self.ad = val
        elif reg == 6:
            self.sr = val

    def _clock_noise(self, steps):
        lfsr = self.lfsr
        for _ in range(steps):
            bit0 = ((lfsr >> 22) ^ (lfsr >> 17)) & 1
            lfsr = ((lfsr << 1) | bit0) & 0x7FFFFF
        self.lfsr = lfsr
        # Extract authentic 8-bit SID noise output from LFSR taps, scaled to 12-bit
        n8 = (
            ((lfsr >> 22) & 1) << 7
            | ((lfsr >> 20) & 1) << 6
            | ((lfsr >> 16) & 1) << 5
            | ((lfsr >> 13) & 1) << 4
            | ((lfsr >> 11) & 1) << 3
            | ((lfsr >> 7) & 1) << 2
            | ((lfsr >> 4) & 1) << 1
            | ((lfsr >> 2) & 1)
        )
        self.noise_out = n8 << 4

    def step_envelope(self, dt_s):
        """Advance ADSR envelope by `dt_s` seconds, returning start & end levels (0..1)."""
        start_lvl = self.env_level
        st = self.env_state
        if st == _ENV_IDLE:
            return 0.0, 0.0

        sustain_lvl = ((self.sr >> 4) & 0x0F) / 15.0

        if st == _ENV_ATTACK:
            a_time = _ATTACK_TIMES[(self.ad >> 4) & 0x0F]
            lvl = start_lvl + (dt_s / a_time)
            if lvl >= 1.0:
                lvl = 1.0
                self.env_state = _ENV_DECAY
            self.env_level = lvl
            return start_lvl, lvl

        if st == _ENV_DECAY:
            d_time = _DECAY_RELEASE_TIMES[self.ad & 0x0F]
            # Exponential decay toward sustain level (time constant ~ d_time / 3)
            tau = d_time / 3.0
            lvl = sustain_lvl + (start_lvl - sustain_lvl) * math.exp(-dt_s / tau)
            if abs(lvl - sustain_lvl) < 0.002 or lvl <= sustain_lvl:
                lvl = sustain_lvl
                self.env_state = _ENV_SUSTAIN
            self.env_level = lvl
            return start_lvl, lvl

        if st == _ENV_SUSTAIN:
            self.env_level = sustain_lvl
            return start_lvl, sustain_lvl

        # _ENV_RELEASE
        r_time = _DECAY_RELEASE_TIMES[self.sr & 0x0F]
        tau = r_time / 3.0
        lvl = start_lvl * math.exp(-dt_s / tau)
        if lvl < 0.001:
            lvl = 0.0
            self.env_state = _ENV_IDLE
        self.env_level = lvl
        return start_lvl, lvl


class SID:
    """
    MOS 6581 / 8580 SID Sound Chip mapped at $4800-$48FF (32-byte register window).
    """

    BASE_ADDR = 0x4800
    END_ADDR = 0x48FF

    def __init__(
        self,
        clock_hz=1_000_000,
        sample_rate=44100,
        chunk_size=512,
        enable_audio=True,
    ):
        self.clock_hz = float(clock_hz)
        self.sample_rate = int(sample_rate)
        self.chunk_size = int(chunk_size)
        self.cycles_per_sample = self.clock_hz / float(self.sample_rate)

        self._lock = threading.Lock()
        self.regs = bytearray(32)
        self.voices = (_SIDVoice(), _SIDVoice(), _SIDVoice())

        # Filter & Master Volume state
        self.fc = 0
        self.res = 0
        self.filt_route = 0
        self.filt_mode = 0
        self.master_vol = 0
        self.voice3_off = False
        self._flp = 0.0
        self._fbp = 0.0

        # Headless cycle accumulator for OSC3/ENV3 updates without audio thread
        self._headless_cyc = 0
        self._paused = False

        self._audio_channel = None
        self._audio_channels = 1
        self._snd_prev = None
        self._snd_playing = None
        self._snd_queued = None
        self._audio_enabled = False
        if enable_audio and np is not None:
            self._init_audio()

    def _init_audio(self):
        try:
            import pygame

            if not pygame.mixer.get_init():
                pygame.mixer.init(
                    frequency=self.sample_rate,
                    size=-16,
                    channels=1,
                    buffer=max(self.chunk_size, 1024),
                )
            init_info = pygame.mixer.get_init()
            if not init_info:
                return
            actual_rate, _fmt, actual_ch = init_info
            self.sample_rate = int(actual_rate)
            self.cycles_per_sample = self.clock_hz / float(self.sample_rate)
            self._audio_channels = int(actual_ch)
            self._audio_channel = pygame.mixer.Channel(0)
            self._audio_enabled = True
        except Exception as e:
            print("[SID] Audio init skipped (running silent):", e)
            self._audio_channel = None
            self._audio_enabled = False

    def pump_audio(self):
        """
        Feed audio chunks to pygame.mixer safely on the main thread (called at ~60 Hz).
        Keeps strong references to active/queued Sound objects so SDL_mixer never reads freed memory.
        """
        if not self._audio_enabled or np is None:
            return
        ch = self._audio_channel
        if ch is None:
            return
        import pygame

        if not pygame.mixer.get_init():
            return

        # Keep chunk >= 2048 samples (~46 ms @ 44.1 kHz) so 60 Hz (16.6 ms) main-thread pumping never underruns
        chunk_samples = max(self.chunk_size, 2048)
        try:
            if self._paused or self.master_vol == 0:
                if ch.get_busy():
                    ch.stop()
                # Still advance Voice 3 oscillator/envelope so SID_OSC3 RNG stays live
                dt_s = chunk_samples / float(self.sample_rate)
                with self._lock:
                    if not self._paused:
                        self._render_voice(self.voices[2], None, None, chunk_samples, dt_s)
                return

            if not ch.get_busy():
                pcm = self._render_pcm_bytes(chunk_samples)
                snd = pygame.mixer.Sound(buffer=pcm)
                self._snd_prev = self._snd_playing
                self._snd_playing = snd
                ch.play(snd)
            if ch.get_queue() is None:
                pcm = self._render_pcm_bytes(chunk_samples)
                snd = pygame.mixer.Sound(buffer=pcm)
                self._snd_prev = self._snd_playing
                self._snd_playing = self._snd_queued or self._snd_playing
                self._snd_queued = snd
                ch.queue(snd)
        except Exception:
            pass

    def _render_pcm_bytes(self, n_samples):
        buf = np.empty(n_samples, dtype=np.int16)
        self._render_samples(buf)
        if self._audio_channels >= 2:
            buf = np.repeat(buf, self._audio_channels)
        return buf.tobytes()

    def reset(self):
        with self._lock:
            for i in range(32):
                self.regs[i] = 0
            for v in self.voices:
                v.reset()
            self.fc = 0
            self.res = 0
            self.filt_route = 0
            self.filt_mode = 0
            self.master_vol = 0
            self.voice3_off = False
            self._flp = 0.0
            self._fbp = 0.0

    def close(self):
        self._audio_enabled = False
        ch = self._audio_channel
        self._audio_channel = None
        if ch is not None:
            try:
                ch.stop()
            except Exception:
                pass
        self._snd_prev = None
        self._snd_playing = None
        self._snd_queued = None

    def tick(self, cycles=1):
        """
        Advance OSC3/ENV3 in headless mode (when no SDL2 audio thread is running).
        When real-time audio is active, the SDL2 callback drives oscillator/envelope state.
        """
        if self._audio_enabled or cycles <= 0:
            return
        self._headless_cyc += cycles
        if self._headless_cyc < 512:
            return
        cyc = self._headless_cyc
        self._headless_cyc = 0
        dt_s = cyc / self.clock_hz
        v3 = self.voices[2]
        freq = v3.freq_lo | (v3.freq_hi << 8)
        if not (v3.ctrl & 0x08):
            old_p = v3.phase
            new_p = old_p + freq * cyc
            if v3.ctrl & 0x80:
                bit19_steps = int(new_p // 524288.0) - int(old_p // 524288.0)
                if bit19_steps > 0:
                    v3._clock_noise(min(bit19_steps, 64))
            v3.phase = new_p % 16777216.0
        _, end_env = v3.step_envelope(dt_s)
        # Update OSC3 snapshot
        p_int = int(v3.phase)
        wf = v3.ctrl & 0xF0
        if wf == 0:
            v3.last_osc = 0
        else:
            out = 0xFFF
            if wf & 0x10:
                tri = (p_int >> 11) & 0xFFF
                if p_int & 0x800000:
                    tri ^= 0xFFF
                out &= tri
            if wf & 0x20:
                out &= (p_int >> 12) & 0xFFF
            if wf & 0x40:
                pw = v3.pw_lo | (v3.pw_hi << 8)
                out &= 0xFFF if ((p_int >> 12) & 0xFFF) >= pw else 0
            if wf & 0x80:
                out &= v3.noise_out
            v3.last_osc = (out >> 4) & 0xFF

    def read(self, addr):
        reg = addr & 0x1F
        if reg == 0x19 or reg == 0x1A:
            return 0xFF  # POTX / POTY
        if reg == 0x1B:
            return self.voices[2].last_osc & 0xFF  # OSC3 / RANDOM
        if reg == 0x1C:
            return min(255, int(self.voices[2].env_level * 255.0))  # ENV3
        # SID write-only registers return last written byte (or $00)
        return 0x00

    def write(self, addr, val):
        reg = addr & 0x1F
        val &= 0xFF
        with self._lock:
            self.regs[reg] = val
            if reg < 7:
                self.voices[0].write_reg(reg, val)
            elif reg < 14:
                self.voices[1].write_reg(reg - 7, val)
            elif reg < 21:
                self.voices[2].write_reg(reg - 14, val)
            elif reg == 0x15:
                self.fc = (self.fc & 0x7F8) | (val & 0x07)
            elif reg == 0x16:
                self.fc = (val << 3) | (self.fc & 0x07)
            elif reg == 0x17:
                self.res = (val >> 4) & 0x0F
                self.filt_route = val & 0x0F
            elif reg == 0x18:
                self.master_vol = val & 0x0F
                self.filt_mode = (val >> 4) & 0x07
                self.voice3_off = bool(val & 0x80)

    def _render_voice(self, voice, mod_phases, mod_wraps, n_samples, dt_s):
        """Render `n_samples` float32 samples (-1..+1) for one SID voice."""
        start_env, end_env = voice.step_envelope(dt_s)
        freq = voice.freq_lo | (voice.freq_hi << 8)
        ctrl = voice.ctrl
        wf = ctrl & 0xF0

        # Advance 24-bit phase accumulator
        if ctrl & 0x08:  # TEST bit freezes oscillator
            phases = np.zeros(n_samples, dtype=np.int32)
            wraps = np.zeros(n_samples, dtype=bool)
        else:
            step = freq * self.cycles_per_sample
            idx = np.arange(1, n_samples + 1, dtype=np.float64)
            raw = voice.phase + step * idx
            # Hard sync resets phase on modulating voice wrap (approximated per chunk)
            if (ctrl & 0x02) and mod_wraps is not None and np.any(mod_wraps):
                sync_idx = int(np.argmax(mod_wraps))
                raw[sync_idx:] = step * np.arange(1, n_samples - sync_idx + 1, dtype=np.float64)
            wraps = (np.floor(raw / 16777216.0) - np.floor(np.concatenate(([voice.phase], raw[:-1])) / 16777216.0)) > 0
            phases = np.mod(raw, 16777216.0).astype(np.int32)
            voice.phase = float(raw[-1] % 16777216.0)

        if wf == 0 or (start_env <= 0.0 and end_env <= 0.0 and voice is not self.voices[2]):
            if voice is self.voices[2] and wf == 0:
                voice.last_osc = 0
            return np.zeros(n_samples, dtype=np.float32), phases, wraps

        out = np.full(n_samples, 0xFFF, dtype=np.int32)

        if wf & 0x10:  # Triangle (with optional Ring Modulation)
            msb = (phases >> 23) & 1
            if (ctrl & 0x04) and mod_phases is not None:
                msb = msb ^ ((mod_phases >> 23) & 1)
            tri = (phases >> 11) & 0xFFF
            tri = np.where(msb != 0, tri ^ 0xFFF, tri)
            out &= tri

        if wf & 0x20:  # Sawtooth
            out &= (phases >> 12) & 0xFFF

        if wf & 0x40:  # Pulse (12-bit PWM)
            pw = voice.pw_lo | (voice.pw_hi << 8)
            pulse = np.where(((phases >> 12) & 0xFFF) >= pw, 0xFFF, 0)
            out &= pulse

        if wf & 0x80:  # 23-bit LFSR Noise (clocked on bit-19 rising edges)
            # Sample noise at ~16 sub-blocks per chunk for crisp retro grit in pure numpy
            n_arr = np.empty(n_samples, dtype=np.int32)
            sub = 16
            bit19_rate = max(1, int(round((freq * self.cycles_per_sample * (n_samples / sub)) / 524288.0)))
            step_len = max(1, n_samples // sub)
            pos = 0
            while pos < n_samples:
                voice._clock_noise(bit19_rate)
                end = min(n_samples, pos + step_len)
                n_arr[pos:end] = voice.noise_out
                pos = end
            out &= n_arr

        # Update OSC3 readback
        voice.last_osc = int((out[-1] >> 4) & 0xFF)

        if start_env <= 0.0 and end_env <= 0.0:
            return np.zeros(n_samples, dtype=np.float32), phases, wraps

        # Convert 12-bit unsigned (0..4095) -> centered float (-1..+1) * envelope
        env_ramp = np.linspace(start_env, end_env, n_samples, dtype=np.float32)
        samples = ((out.astype(np.float32) - 2047.5) * (1.0 / 2048.0)) * env_ramp
        return samples, phases, wraps

    def _apply_filter(self, sig):
        """Lightweight 2-pole Chamberlin State-Variable Filter (LP / BP / HP)."""
        if self.filt_mode == 0:
            return np.zeros_like(sig)
        # Map 11-bit FC (0..2047) -> 30 Hz .. 12000 Hz
        cutoff_hz = 30.0 + (self.fc / 2047.0) * 11970.0
        f = min(0.85, 2.0 * math.sin(math.pi * cutoff_hz / self.sample_rate))
        q = max(0.15, 1.0 - (self.res / 18.0))
        lp = self._flp
        bp = self._fbp
        mode = self.filt_mode
        use_lp = bool(mode & 0x01)
        use_bp = bool(mode & 0x02)
        use_hp = bool(mode & 0x04)

        out = np.empty_like(sig)
        for i in range(len(sig)):
            hp = float(sig[i]) - lp - q * bp
            bp += f * hp
            lp += f * bp
            acc = 0.0
            if use_lp:
                acc += lp
            if use_bp:
                acc += bp
            if use_hp:
                acc += hp
            out[i] = acc
        self._flp = lp
        self._fbp = bp
        return out

    def _audio_callback(self, dev, audiomemoryview):
        buf = np.frombuffer(audiomemoryview, dtype=np.int16)
        self._render_samples(buf)

    def set_paused(self, paused):
        """Silence SID output while the CPU is halted at 0% speed."""
        with self._lock:
            self._paused = bool(paused)

    def _render_samples(self, buf):
        n = len(buf)
        dt_s = n / float(self.sample_rate)

        with self._lock:
            if self._paused:
                buf[:] = 0
                return
            vol = self.master_vol
            v1, v2, v3 = self.voices
            # Render Voice 3 first so Voice 1 ring-mod/sync sees fresh V3 phase
            s3, p3, w3 = self._render_voice(v3, None, None, n, dt_s)
            s1, p1, w1 = self._render_voice(v1, p3, w3, n, dt_s)
            s2, p2, w2 = self._render_voice(v2, p1, w1, n, dt_s)

            if vol == 0:
                buf[:] = 0
                return

            route = self.filt_route
            filt_in = np.zeros(n, dtype=np.float32)
            dry = np.zeros(n, dtype=np.float32)

            if route & 0x01:
                filt_in += s1
            else:
                dry += s1

            if route & 0x02:
                filt_in += s2
            else:
                dry += s2

            if route & 0x04:
                filt_in += s3
            elif not self.voice3_off:
                dry += s3

            if route & 0x07:
                mix = dry + self._apply_filter(filt_in)
            else:
                mix = dry

            # Scale 3 voices + 4-bit master volume cleanly into 16-bit signed PCM
            gain = (vol / 15.0) * (32767.0 * 0.28)
            np.clip(mix * gain, -32767.0, 32767.0, out=mix)
            buf[:] = mix.astype(np.int16)
