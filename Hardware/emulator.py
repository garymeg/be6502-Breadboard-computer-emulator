"""
Ben Eater 6502 Computer Emulator Runner (PC Python / Pygame).
Assembles the modular hardware components onto the Bus, opens the Pygame
VIC Video window and Pygame Serial Console window, routes Pygame keyboard
input into the emulated W65C51N ACIA, and runs the W65C02S CPU.
"""

import os
import time
from . import config
from .ram import RAM
from .rom import ROM
from .lcd import HD44780LCD
from .tape import VirtualTapeDrive
from .via import VIA
from .acia import ACIA
from .vic import VIC, DEFAULT_C64_PALETTE
from .sid import SID
from .bus import Bus
from .cpu import W65C02S


class BenEater6502:
    def __init__(
        self,
        rom_path=None,
        stage=None,
        enable_vic=None,
        enable_sid=None,
        enable_display=None,
        enable_serial_window=None,
        enable_lcd_window=None,
        lcd_size=None,
        lcd_color=None,
        lcd_wiring=None,
        enable_led_window=None,
        led_port=None,
        led_color=None,
        always_on_top=None,
        auto_caps_lock=None,
        headless=False,
        trace=None,
        print_lcd=None,
        target_hz=None,
        clock_delay=None,
        serial_port=None,
    ):
        self.stage = config.STAGE if stage is None else stage
        if rom_path is None:
            self.rom_path = config.get_last_rom_path()
        else:
            self.rom_path = rom_path
            if os.path.isfile(rom_path):
                config.save_last_rom_path(rom_path)
        self.trace = config.TRACE_CPU if trace is None else trace
        self.clock_delay = config.CLOCK_DELAY if clock_delay is None else clock_delay
        lcd_console = config.PRINT_LCD_TO_CONSOLE if print_lcd is None else print_lcd
        use_vic = getattr(config, "ENABLE_VIC", True) if enable_vic is None else enable_vic
        use_sid = getattr(config, "ENABLE_SID", True) if enable_sid is None else enable_sid
        use_vic_display = (
            getattr(config, "VIC_ENABLE_DISPLAY", True)
            if enable_display is None
            else enable_display
        )
        use_serial_win = (
            getattr(config, "ENABLE_SERIAL_WINDOW", True)
            if enable_serial_window is None
            else enable_serial_window
        )
        use_lcd_win = (
            getattr(config, "ENABLE_LCD_WINDOW", True)
            if enable_lcd_window is None
            else enable_lcd_window
        )
        use_led_win = (
            getattr(config, "ENABLE_LED_WINDOW", True)
            if enable_led_window is None
            else enable_led_window
        )
        state = config.load_state()
        if lcd_size is None:
            lcd_sz = state.get("lcd_size", getattr(config, "LCD_SIZE", "1602"))
        else:
            lcd_sz = lcd_size
            config.set_setting("lcd_size", lcd_sz)
        if lcd_color is None:
            lcd_col = state.get("lcd_color", getattr(config, "LCD_COLOR", "Green"))
        else:
            lcd_col = lcd_color
            config.set_setting("lcd_color", lcd_col)
        if lcd_wiring is None:
            lcd_wire = state.get("lcd_wiring", getattr(config, "LCD_WIRING", "8bit"))
        else:
            lcd_wire = lcd_wiring
            config.set_setting("lcd_wiring", lcd_wire)
        if led_port is None:
            led_pt = state.get("led_port", getattr(config, "LED_PORT", "B"))
        else:
            led_pt = led_port
            config.set_setting("led_port", led_pt)
        if led_color is None:
            led_col = state.get("led_color", getattr(config, "LED_COLOR", "Red"))
        else:
            led_col = led_color
            config.set_setting("led_color", led_col)
        speed_presets = getattr(
            config,
            "CPU_SPEED_PRESETS_HZ",
            (4_000_000, 2_000_000, 1_000_000, 100_000, 10_000, 1_000, 100, 10, 1, 0),
        )
        if target_hz is None:
            saved_hz = state.get("cpu_speed_hz", getattr(config, "TARGET_CPU_HZ", 1_000_000))
            self.target_hz = int(saved_hz) if isinstance(saved_hz, (int, float)) else 1_000_000
        else:
            self.target_hz = int(target_hz)
            if self.target_hz in speed_presets:
                config.set_setting("cpu_speed_hz", self.target_hz)
        self._speed_changed = False
        lcd_collapsed = bool(state.get("lcd_collapsed", False))
        led_collapsed = bool(state.get("led_collapsed", False))
        view_screen = bool(state.get("view_screen", True))
        view_lcd = bool(state.get("view_lcd", True))
        view_leds = bool(state.get("view_leds", True))
        if always_on_top is None:
            view_on_top = bool(state.get("view_always_on_top", getattr(config, "ALWAYS_ON_TOP", False)))
        else:
            view_on_top = bool(always_on_top)
            config.set_setting("view_always_on_top", view_on_top)
        saved_vic_pos = state.get("vic_pos")
        saved_vic_size = state.get("vic_size")
        saved_vic_border_px = int(state.get("vic_border_px", getattr(config, "VIC_BORDER_PX", 16)))
        saved_vic_int_scale = bool(state.get("vic_integer_scale", getattr(config, "VIC_INTEGER_SCALE", False)))
        saved_serial_pos = state.get("serial_pos")
        saved_lcd_pos = state.get("lcd_pos")
        saved_led_pos = state.get("led_pos")
        use_caps_lock = (
            getattr(config, "AUTO_CAPS_LOCK", True)
            if auto_caps_lock is None
            else auto_caps_lock
        )

        self.ram = RAM() if self.stage >= 3 else None
        self.rom = ROM(self.rom_path) if self.stage >= 2 else None
        from .lcd import LCD_PRESETS
        cols, rows = LCD_PRESETS.get(lcd_sz, (16, 2))
        self.lcd = HD44780LCD(cols=cols, rows=rows, wiring_mode=lcd_wire, print_to_console=lcd_console) if self.stage >= 3 else None
        self.tape = (
            VirtualTapeDrive(
                tape_dir=config.TAPE_DIR,
                default_tape=config.DEFAULT_TAPE,
                verbose=config.TAPE_VERBOSE,
                ram=self.ram,
            )
            if self.stage >= 3
            else None
        )
        self.via = VIA(lcd=self.lcd, tape=self.tape) if self.stage >= 2 else None

        # Create Pygame multi-window host unless running headless
        self.host = None
        want_vic_win = (not headless) and use_vic and self.stage >= 3 and use_vic_display
        want_serial_win = (not headless) and self.stage >= 4 and use_serial_win and serial_port is None
        want_lcd_win = (not headless) and self.stage >= 3 and use_lcd_win and self.lcd is not None
        want_led_win = (not headless) and self.stage >= 2 and use_led_win and self.via is not None

        if want_vic_win or want_serial_win or want_lcd_win or want_led_win:
            from .pygame_display import PygameHost

            self.host = PygameHost(
                enable_vic_window=want_vic_win,
                vic_palette=DEFAULT_C64_PALETTE if want_vic_win else None,
                vic_scale=getattr(config, "VIC_WINDOW_SCALE", 2),
                vic_pos=saved_vic_pos,
                vic_size=saved_vic_size,
                vic_border_px=saved_vic_border_px,
                vic_integer_scale=saved_vic_int_scale,
                serial_cols=getattr(config, "SERIAL_COLS", 80),
                serial_rows=getattr(config, "SERIAL_ROWS", 25),
                serial_font_size=getattr(config, "SERIAL_FONT_SIZE", 16),
                serial_pos=saved_serial_pos,
                lcd=self.lcd,
                enable_lcd_window=want_lcd_win,
                lcd_size=lcd_sz,
                lcd_color=lcd_col,
                lcd_collapsed=lcd_collapsed,
                lcd_pos=saved_lcd_pos,
                via=self.via,
                enable_led_window=want_led_win,
                led_port=led_pt,
                led_color=led_col,
                led_collapsed=led_collapsed,
                led_pos=saved_led_pos,
                screen_visible=view_screen,
                lcd_visible=view_lcd,
                leds_visible=view_leds,
                always_on_top=view_on_top,
                rom_path=self.rom_path,
                cpu_speed_hz=self.target_hz,
                speed_presets_hz=speed_presets,
                auto_caps_lock=use_caps_lock,
                on_soft_reset=self.soft_reset,
                on_hard_reset=self.hard_reset,
                on_load_rom=self.load_rom,
                on_speed_change=self.set_cpu_speed_hz,
                on_single_step=self.single_step,
                on_setting_changed=config.set_setting,
                on_nmi=self.nmi,
            )

        if use_vic and self.stage >= 3:
            backend = self.host.vic_backend if self.host is not None else None
            self.vic = VIC(
                backend=backend,
                frame_cycles=getattr(config, "VIC_FRAME_CYCLES", 16667),
                min_refresh_s=getattr(config, "VIC_REFRESH_INTERVAL", 1.0 / 60.0),
                mirror_serial=getattr(config, "VIC_MIRROR_SERIAL", True),
                zoom_2x=getattr(config, "VIC_ZOOM_2X", False),
            )
        else:
            self.vic = None

        if use_sid and self.stage >= 3:
            self.sid = SID(
                clock_hz=getattr(config, "SID_CLOCK_HZ", 1_000_000),
                sample_rate=getattr(config, "SID_SAMPLE_RATE", 44100),
                enable_audio=(not headless) and getattr(config, "SID_ENABLE_AUDIO", True),
            )
            self.sid.set_paused(self.target_hz == 0)
        else:
            self.sid = None

        acia_port = serial_port if serial_port is not None else self.host
        self.acia = (
            ACIA(
                serial_port=acia_port,
                keyboard=acia_port,
                tx_callback=(self.vic.mirror_tx if self.vic is not None else None),
                echo_stdout=getattr(config, "SERIAL_ECHO_STDOUT", False),
            )
            if self.stage >= 4
            else None
        )

        self.bus = Bus(
            ram=self.ram,
            rom=self.rom,
            via=self.via,
            acia=self.acia,
            vic=self.vic,
            sid=self.sid,
            nop_sled=(self.stage == 1),
        )
        self.cpu = W65C02S(self.bus)
        self.cpu.reset()

    def set_cpu_speed_hz(self, hz):
        """Set CPU clock speed in Hz (0 = halted/single-step, <0 = unthrottled)."""
        self.target_hz = int(hz)
        self._speed_changed = True
        if self.sid is not None:
            self.sid.set_paused(self.target_hz == 0)
        if self.host is not None:
            self.host.serial_console.set_cpu_speed_hz(self.target_hz)
            self._update_lcd_status()
            self.host.flush(force=True)

    def single_step(self):
        """Execute a single 65C02 instruction when CPU speed is set to 0 Hz."""
        if self.target_hz != 0 or self.cpu.stopped:
            return 0
        if self.acia is not None:
            self.acia.poll_rx()
        cyc = self.step()
        self._update_lcd_status()
        if self.vic is not None:
            self.vic.flush(force=True)
        if self.host is not None:
            self.host.flush(force=True)
        return cyc

    def soft_reset(self):
        """Soft-reset the 6502 CPU while preserving VIC Custom Charset RAM ($4C00-$4FFF)."""
        if self.vic is not None:
            self.vic.soft_reset()
        if self.sid is not None:
            self.sid.reset()
            self.sid.set_paused(self.target_hz == 0)
        self.cpu.reset()
        self._speed_changed = True
        self._update_lcd_status()
        if self.host is not None:
            self.host.flush(force=True)

    def hard_reset(self, reload_rom=True):
        """
        Hard-reset RAM, VIA, VIC (reloads ROM charset), SID, Serial Console, and CPU.
        When reload_rom=True (default), re-reads the ROM .bin from disk so edited ROMs
        take effect immediately without restarting Python.
        """
        if reload_rom and self.rom is not None and self.rom.filepath:
            try:
                self.rom.reload()
                print(f"[ROM] Reloaded {os.path.basename(self.rom.filepath)} ({len(self.rom.data)} B)")
            except OSError as e:
                print(f"[ROM] Reload failed (keeping previous ROM in memory): {e}")
        if self.ram is not None:
            self.ram.clear()
        if self.via is not None:
            self.via.reset()
        if self.lcd is not None:
            self.lcd.clear()
        if self.sid is not None:
            self.sid.reset()
            self.sid.set_paused(self.target_hz == 0)
        if self.host is not None:
            self.host.serial_console.clear()
        if self.vic is not None:
            self.vic.hard_reset()
        self.cpu.reset()
        self._speed_changed = True
        self._update_lcd_status()
        if self.host is not None:
            self.host.flush(force=True)

    def load_rom(self, filepath):
        """Load a custom ROM .bin file, remember it as the last ROM used, and hard-reset."""
        if not filepath or self.rom is None:
            return False
        try:
            self.rom.load_bin(filepath)
        except OSError as e:
            print(f"[ROM] Failed to load {filepath}: {e}")
            return False
        self.rom_path = filepath
        config.save_last_rom_path(filepath)
        if self.host is not None:
            self.host.set_rom_path(filepath)
        print(f"[ROM] Loaded custom ROM: {filepath}")
        self.hard_reset(reload_rom=False)
        return True

    def nmi(self):
        """Assert NMI on the W65C02S (triggers Action Replay Monitor freeze)."""
        self.cpu.nmi()

    def close(self):
        """Shut down SID audio and Pygame windows cleanly."""
        if self.sid is not None:
            self.sid.close()
        if self.host is not None:
            self.host.close()
            self.host = None

    def _format_trace(self):
        addr = self.bus.last_addr
        data = self.bus.last_data
        rw = self.bus.last_rw
        return (
            "{:016b}  {:08b}  {}  ${:04X}  {:02X}  "
            "PC=${:04X} A=${:02X} X=${:02X} Y=${:02X} SP=${:02X} P=${:02X}"
        ).format(
            addr, data, rw, addr, data,
            self.cpu.pc, self.cpu.a, self.cpu.x, self.cpu.y, self.cpu.sp, self.cpu.p
        )

    def step(self):
        cycles = self.cpu.step()
        tick_cyc = cycles if cycles > 0 else 1
        if self.via is not None:
            self.via.tick(tick_cyc)
            if self.via.irq_pending():
                self.cpu.irq()
        if self.vic is not None:
            self.vic.tick(tick_cyc)
            if self.vic.irq_pending():
                self.cpu.irq()
        if self.sid is not None:
            self.sid.tick(tick_cyc)
        if self.acia is not None and self.acia.irq_pending():
            self.cpu.irq()
        if self.trace:
            print(self._format_trace())
        return tick_cyc

    def _update_lcd_status(self):
        if self.host is None:
            return
        parts = []
        if self.target_hz == 0:
            parts.append("HALTED PC=${:04X}".format(self.cpu.pc))
        elif 0 < self.target_hz <= 100:
            parts.append("{} Hz PC=${:04X}".format(self.target_hz, self.cpu.pc))
        if self.lcd is not None:
            lines = self.lcd.get_lines()
            text = " / ".join(ln.strip() for ln in lines[:2] if ln.strip())
            if text:
                parts.append("LCD: " + text)
        self.host.serial_console.set_status_extra("  |  ".join(parts))

    def run(self, max_steps=0):
        print("=== Ben Eater 6502 Emulator (PC / Pygame) ===")
        print("Stage      :", self.stage)
        print("ROM        :", self.rom_path if self.rom else "None (NOP sled)")
        print("Reset PC   : ${:04X}".format(self.cpu.pc))
        if self.acia:
            hint = " (type in either Pygame window)" if self.host is not None else ""
            print("ACIA Serial:", self.acia.port_name + hint)
        if self.vic is not None:
            if self.vic.backend is not None:
                vic_mode = "Pygame 29x19 2x" if (self.vic.ctrl & self.vic.CTRL_ZOOM_2X) else "Pygame 40x25"
            else:
                vic_mode = "Headless"
            print("VIC Video  : $4000-$47FF, $4900-$497F, $4C00-$4FFF (" + vic_mode + ")")
        if self.sid is not None:
            sid_mode = "SDL2 44.1kHz Audio" if self.sid._audio_enabled else "Silent/Headless"
            print("SID Sound  : $4800-$481F MOS 6581/8580 (" + sid_mode + ")")
        if self.lcd is not None:
            if self.host is not None and self.host.lcd_window is not None:
                lw = self.host.lcd_window
                wire_desc = "4-bit PORTB-only PB0-6" if self.lcd.wiring_mode == "4bit" else "8-bit VIA PB0-7 + PA7/6/5"
                lcd_mode = f"Pygame {lw.size_preset} {lw.color_name} ({wire_desc})"
            else:
                lcd_mode = f"{self.lcd.cols}x{self.lcd.rows} (Headless)"
            print("HD44780 LCD: " + lcd_mode)
        if self.via is not None and self.host is not None and self.host.led_window is not None:
            ledw = self.host.led_window
            print(f"VIA LEDs   : Pygame Port {ledw.port_mode} ({ledw.color_name}, bits 7..0)")
        print("Memory Map : RAM $0000-$3FFF | VIC+SID $4000-$4FFF | ACIA $5000-$5FFF | VIA $6000-$7FFF | ROM $8000-$FFFF")
        if self.target_hz < 0:
            hz_label = "Unthrottled"
        elif self.target_hz == 0:
            hz_label = "0 Hz (Halted / Single-Step)"
        else:
            hz_label = "{:,} Hz".format(self.target_hz)
        print("CPU Clock  :", hz_label)
        print("Hotkeys    : F5 = Soft Reset | F6 = Hard Reset | F9 = NMI Freeze | Ctrl+V = Paste")

        steps = 0
        poll_interval = config.IO_POLL_INTERVAL
        frame_dt = 1.0 / 60.0

        try:
            if self.host is None:
                # Headless fast loop (tests / scripting)
                while not self.cpu.stopped:
                    self.step()
                    steps += 1
                    if max_steps and steps >= max_steps:
                        break
                    if steps % poll_interval == 0:
                        if self.acia is not None:
                            self.acia.poll_rx()
                        if self.vic is not None:
                            self.vic.flush(force=False)
                    if self.clock_delay > 0:
                        time.sleep(self.clock_delay)
            else:
                # Interactive 60 FPS Pygame frame loop with fractional cycle pacing
                # so even 1 Hz / 10 Hz / 100 Hz slow clocks tick accurately!
                next_frame = time.monotonic()
                cycle_budget = 0.0
                while not self.cpu.stopped:
                    if not self.host.poll_events(force=True):
                        break

                    if self.acia is not None:
                        self.acia.poll_rx()

                    if self._speed_changed:
                        self._speed_changed = False
                        cycle_budget = 0.0

                    hz = self.target_hz
                    if hz != 0:
                        slice_deadline = time.monotonic() + (frame_dt * 0.85)
                        if hz > 0:
                            frame_add = hz * frame_dt
                            cycle_budget = min(cycle_budget + frame_add, max(16.0, frame_add * 2.0))

                        while not self.cpu.stopped and self.target_hz != 0 and not self._speed_changed:
                            if hz > 0 and cycle_budget < 1.0:
                                break

                            cyc = self.step()
                            steps += 1
                            if hz > 0:
                                cycle_budget -= cyc

                            if max_steps and steps >= max_steps:
                                break

                            if steps % poll_interval == 0:
                                if not self.host.poll_events(force=False):
                                    break
                                if self.acia is not None:
                                    self.acia.poll_rx()

                            if self.clock_delay > 0:
                                time.sleep(self.clock_delay)

                            if time.monotonic() >= slice_deadline:
                                break

                    if self.host.quit_requested or (max_steps and steps >= max_steps):
                        break

                    self._update_lcd_status()
                    if self.sid is not None:
                        self.sid.pump_audio()
                    if self.vic is not None:
                        self.vic.flush(force=False)
                    self.host.flush(force=False)

                    if hz >= 0:
                        next_frame += frame_dt
                        now = time.monotonic()
                        sleep_s = next_frame - now
                        if sleep_s > 0:
                            time.sleep(sleep_s)
                        elif sleep_s < -0.1:
                            # Resync after debugger pause or window drag
                            next_frame = now
        finally:
            self.close()


def run(**kwargs):
    emu = BenEater6502(**kwargs)
    try:
        emu.run()
    except KeyboardInterrupt:
        print("\n6502 Emulator stopped.")
    finally:
        emu.close()
    return emu
