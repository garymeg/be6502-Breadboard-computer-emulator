"""
4th Pygame SDL2 Window: Borderless 8/16-LED VIA Port Monitor.

Displays realistic glowing 5mm breadboard LEDs wired to the W65C22S VIA:
  - Port B ($6000 / DDRB $6002) — default
  - Port A ($6001 / DDRA $6003)
  - Both   (PORT A on the left, PORT B on the right, separated by a 1/2-LED gap)

Bit order is MSB -> LSB (bit 7 on the left, bit 0 on the right), so setting
bit 0 ($01) switches the rightmost LED of that port ON.

Features:
  - Borderless, draggable anywhere outside the top menu bar buttons.
  - Top menu bar: Port (Port B / Port A / Both), Color (Red / Green / Blue /
    Yellow / Orange / White), and Hide / Show collapse to menu bar.
  - All options and window position persist via on_setting_changed.
"""

import time
import pygame
from pygame._sdl2.video import Window, Renderer, Texture

LED_PORT_ORDER = ("B", "A", "Both")
LED_PORT_LABELS = {"B": "Port B", "A": "Port A", "Both": "Both"}

LED_COLOR_ORDER = ("Red", "Green", "Blue", "Yellow", "Orange", "White")

# Realistic LED color definitions: off dome, lit core, lit glow halo, specular tint
LED_THEMES = {
    "Red": {
        "off": (58, 16, 16),
        "rim": (90, 26, 26),
        "glow": (180, 24, 24),
        "on": (255, 48, 48),
        "spec": (255, 195, 195),
        "swatch": (235, 46, 46),
    },
    "Green": {
        "off": (16, 54, 22),
        "rim": (28, 86, 36),
        "glow": (28, 165, 58),
        "on": (64, 255, 104),
        "spec": (210, 255, 220),
        "swatch": (56, 225, 92),
    },
    "Blue": {
        "off": (16, 28, 66),
        "rim": (28, 48, 102),
        "glow": (36, 98, 210),
        "on": (76, 168, 255),
        "spec": (214, 236, 255),
        "swatch": (64, 148, 255),
    },
    "Yellow": {
        "off": (58, 52, 14),
        "rim": (92, 82, 24),
        "glow": (195, 172, 22),
        "on": (255, 236, 56),
        "spec": (255, 252, 204),
        "swatch": (245, 222, 48),
    },
    "Orange": {
        "off": (62, 32, 12),
        "rim": (98, 52, 22),
        "glow": (205, 98, 18),
        "on": (255, 148, 36),
        "spec": (255, 224, 188),
        "swatch": (248, 138, 32),
    },
    "White": {
        "off": (48, 52, 58),
        "rim": (78, 84, 92),
        "glow": (172, 184, 198),
        "on": (245, 250, 255),
        "spec": (255, 255, 255),
        "swatch": (236, 242, 248),
    },
}


class PygameLEDWindow:
    """
    Borderless 4th Pygame SDL2 window displaying 8 or 16 LEDs on VIA Port B / Port A.
    """

    MENU_H = 28
    MIN_W = 290
    LED_DIAM = 24       # 24px LED diameter (1/2 LED gap between ports = 12px!)
    LED_GAP = 8         # Spacing between adjacent LEDs within a port
    PORT_EXTRA_GAP = 12 # Exact 1/2 LED diameter extra gap separating Port B & Port A
    PANEL_PAD_X = 16
    PANEL_H = 86        # Label row + LEDs + bit numbers (7..0)

    def __init__(
        self,
        via,
        port_mode="B",
        color_name="Red",
        collapsed=False,
        position=None,
        target_height=None,
        min_refresh_s=1.0 / 60.0,
        on_setting_changed=None,
    ):
        self.via = via
        self.port_mode = port_mode if port_mode in LED_PORT_ORDER else "B"
        self.color_name = color_name if color_name in LED_THEMES else "Red"
        self.collapsed = bool(collapsed)
        self._target_height = int(target_height) if target_height is not None else 136
        self.min_refresh_s = min_refresh_s
        self._on_setting_changed = on_setting_changed

        self._menu_font = pygame.font.SysFont("segoeui,consolas,arial,sans-serif", 13)
        self._label_font = pygame.font.SysFont("consolas,couriernew,monospace", 13, bold=True)
        self._bit_font = pygame.font.SysFont("consolas,couriernew,monospace", 11)

        self._open_menu = None  # None, "port", or "color"
        self._hover_pos = (-1, -1)
        self._btn_port = pygame.Rect(6, 3, 98, 22)
        self._btn_color = pygame.Rect(110, 3, 108, 22)
        self._btn_hide = pygame.Rect(226, 3, 58, 22)
        self._dropdown_items = []

        self._last_portb = -1
        self._last_porta = -1
        self._last_refresh = 0.0
        self._dirty = True
        self._closed = False
        self.visible = True

        win_w, win_h = self._compute_window_size()
        kwargs = {"size": (win_w, win_h), "resizable": False, "borderless": True}
        if position is not None:
            kwargs["position"] = position
        self.window = Window(self._make_title(), **kwargs)
        self.renderer = Renderer(self.window)
        self.renderer.draw_color = (20, 24, 28, 255)

        self._surface = pygame.Surface((win_w, win_h))
        self._texture = Texture.from_surface(self.renderer, self._surface)
        self._sync_button_rects(win_w)
        self.flush(force=True)

    def _make_title(self):
        return f"BE6502 VIA LEDs ({LED_PORT_LABELS[self.port_mode]} - {self.color_name})"

    def _bank_width(self):
        # 8 LEDs of diameter LED_DIAM with 7 gaps of LED_GAP
        return 8 * self.LED_DIAM + 7 * self.LED_GAP

    def _compute_window_size(self):
        bw = self._bank_width()
        if self.port_mode == "Both":
            # Port A (left) + (LED_GAP + 1/2 LED diameter gap) + Port B (right)
            total_leds_w = bw * 2 + self.LED_GAP + self.PORT_EXTRA_GAP
        else:
            total_leds_w = bw
        full_w = max(self.MIN_W, total_leds_w + self.PANEL_PAD_X * 2)
        if self.collapsed:
            return full_w, self.MENU_H
        full_h = max(self.MENU_H + self.PANEL_H, self._target_height)
        return full_w, full_h

    def set_target_height(self, height):
        """Match LED window height to LCD window height without changing LED width."""
        new_h = max(self.MENU_H + self.PANEL_H, int(height))
        if new_h != self._target_height:
            self._target_height = new_h
            if not self.collapsed:
                self._resize_window()

    def _sync_button_rects(self, win_w):
        self._btn_port = pygame.Rect(6, 3, 98, 22)
        self._btn_color = pygame.Rect(110, 3, 108, 22)
        self._btn_hide = pygame.Rect(win_w - 64, 3, 58, 22)

    def _save_opt(self, key, val):
        if self._on_setting_changed is not None:
            self._on_setting_changed(key, val)

    def _resize_window(self):
        win_w, win_h = self._compute_window_size()
        self.window.size = (win_w, win_h)
        self.window.title = self._make_title()
        self._surface = pygame.Surface((win_w, win_h))
        self._texture = Texture.from_surface(self.renderer, self._surface)
        self._sync_button_rects(win_w)
        self._dirty = True
        self.flush(force=True)

    def set_port_mode(self, mode):
        if mode not in LED_PORT_ORDER:
            return
        self.port_mode = mode
        self._open_menu = None
        if self.collapsed:
            self.collapsed = False
            self._save_opt("led_collapsed", False)
        self._save_opt("led_port", mode)
        self._resize_window()

    def set_color(self, color_name):
        if color_name not in LED_THEMES:
            return
        self.color_name = color_name
        self._open_menu = None
        self.window.title = self._make_title()
        self._save_opt("led_color", color_name)
        self._dirty = True
        self.flush(force=True)

    def set_collapsed(self, collapsed):
        collapsed = bool(collapsed)
        if collapsed != self.collapsed:
            self.collapsed = collapsed
            self._open_menu = None
            self._save_opt("led_collapsed", collapsed)
            self._resize_window()

    def set_visible(self, visible):
        visible = bool(visible)
        if self._closed or visible == self.visible:
            return
        self.visible = visible
        try:
            if visible:
                self.window.show()
                self._dirty = True
                self.flush(force=True)
            else:
                self._open_menu = None
                self.window.hide()
        except Exception:
            pass

    def handle_mouse_motion(self, pos):
        self._hover_pos = pos
        if self._open_menu is not None or pos[1] <= self.MENU_H:
            self._dirty = True

    def handle_mouse_down(self, pos, button=1):
        if button != 1:
            return False

        # 1. Check open dropdown items
        if self._open_menu is not None:
            for rect, kind, val in self._dropdown_items:
                if rect.collidepoint(pos):
                    if kind == "port":
                        self.set_port_mode(val)
                    elif kind == "color":
                        self.set_color(val)
                    return True

        # 2. Check menu bar buttons
        if self._btn_hide.collidepoint(pos):
            self.set_collapsed(not self.collapsed)
            return True

        if self._btn_port.collidepoint(pos):
            if self.collapsed:
                self.collapsed = False
                self._save_opt("led_collapsed", False)
                self._open_menu = "port"
                self._resize_window()
            else:
                self._open_menu = None if self._open_menu == "port" else "port"
                self._dirty = True
                self.flush(force=True)
            return True

        if self._btn_color.collidepoint(pos):
            if self.collapsed:
                self.collapsed = False
                self._save_opt("led_collapsed", False)
                self._open_menu = "color"
                self._resize_window()
            else:
                self._open_menu = None if self._open_menu == "color" else "color"
                self._dirty = True
                self.flush(force=True)
            return True

        # Clicking outside dismisses open dropdown; otherwise returns False so host can drag window!
        if self._open_menu is not None:
            self._open_menu = None
            self._dirty = True
            self.flush(force=True)
            return True

        return False

    def _draw_menu_bar(self, win_w):
        surf = self._surface
        font = self._menu_font
        hx, hy = self._hover_pos

        pygame.draw.rect(surf, (34, 39, 46), (0, 0, win_w, self.MENU_H))
        pygame.draw.line(surf, (62, 70, 82), (0, self.MENU_H - 1), (win_w, self.MENU_H - 1), 1)

        def draw_btn(rect, label, active=False, accent=False):
            hovered = rect.collidepoint(hx, hy)
            if active:
                bg = (58, 92, 138)
            elif accent:
                bg = (46, 108, 72) if hovered else (38, 88, 60)
            else:
                bg = (54, 62, 74) if hovered else (44, 50, 60)
            pygame.draw.rect(surf, bg, rect, border_radius=4)
            pygame.draw.rect(surf, (84, 94, 110), rect, 1, border_radius=4)
            txt = font.render(label, True, (232, 238, 244))
            surf.blit(txt, (rect.x + (rect.w - txt.get_width()) // 2, rect.y + (rect.h - txt.get_height()) // 2))

        draw_btn(self._btn_port, f"{LED_PORT_LABELS[self.port_mode]} v", active=(self._open_menu == "port"))
        draw_btn(self._btn_color, f"Color: {self.color_name} v", active=(self._open_menu == "color"))
        draw_btn(self._btn_hide, "Show" if self.collapsed else "Hide", accent=self.collapsed)

    def _draw_led(self, cx, cy, is_on, theme):
        surf = self._surface
        r = self.LED_DIAM // 2
        # Dark recessed bezel ring around LED
        pygame.draw.circle(surf, (16, 18, 22), (cx, cy), r + 2)
        if is_on:
            # Soft outer glow ring + bright lit dome + specular shine
            pygame.draw.circle(surf, theme["glow"], (cx, cy), r + 1)
            pygame.draw.circle(surf, theme["on"], (cx, cy), r - 2)
            pygame.draw.circle(surf, theme["spec"], (cx - r // 3, cy - r // 3), max(2, r // 4))
        else:
            pygame.draw.circle(surf, theme["rim"], (cx, cy), r)
            pygame.draw.circle(surf, theme["off"], (cx, cy), r - 2)
            pygame.draw.circle(surf, theme["rim"], (cx - r // 3, cy - r // 3), max(2, r // 5))

    def _draw_bank(self, start_x, title, byte_val, theme, win_h):
        surf = self._surface
        bw = self._bank_width()
        panel_h = max(self.PANEL_H, win_h - self.MENU_H)
        # Vertically center the 74px bank (label + 24px LEDs + bit numbers) inside the panel
        top_y = self.MENU_H + (panel_h - 74) // 2

        # Label above bank: e.g. "PORT B ($AA)"
        lbl = self._label_font.render(f"{title} (${byte_val:02X})", True, (186, 200, 214))
        surf.blit(lbl, (start_x + (bw - lbl.get_width()) // 2, top_y))

        # 8 LEDs ordered bit 7 (leftmost) -> bit 0 (rightmost)
        led_cy = top_y + 38
        r = self.LED_DIAM // 2
        for idx in range(8):
            bit = 7 - idx
            cx = start_x + idx * (self.LED_DIAM + self.LED_GAP) + r
            is_on = bool((byte_val >> bit) & 1)
            self._draw_led(cx, led_cy, is_on, theme)
            # Bit number below LED (7..0)
            btxt = self._bit_font.render(str(bit), True, (124, 138, 152))
            surf.blit(btxt, (cx - btxt.get_width() // 2, led_cy + r + 5))

    def _draw_panel(self, win_w, win_h, pb_val, pa_val):
        surf = self._surface
        theme = LED_THEMES[self.color_name]

        # Dark breadboard / PCB background
        pygame.draw.rect(surf, (24, 28, 34), (0, self.MENU_H, win_w, win_h - self.MENU_H))

        bw = self._bank_width()
        if self.port_mode == "Both":
            total_w = bw * 2 + self.LED_GAP + self.PORT_EXTRA_GAP
            x0 = (win_w - total_w) // 2
            # Port A on LEFT, Port B on RIGHT, separated by 1/2-LED extra gap
            self._draw_bank(x0, "PORT A", pa_val, theme, win_h)
            port_b_x = x0 + bw + self.LED_GAP + self.PORT_EXTRA_GAP
            # Subtle vertical divider centered in the gap
            div_x = x0 + bw + (self.LED_GAP + self.PORT_EXTRA_GAP) // 2
            pygame.draw.line(surf, (46, 54, 64), (div_x, self.MENU_H + 10), (div_x, win_h - 10), 1)
            self._draw_bank(port_b_x, "PORT B", pb_val, theme, win_h)
        elif self.port_mode == "A":
            x0 = (win_w - bw) // 2
            self._draw_bank(x0, "PORT A", pa_val, theme, win_h)
        else:
            x0 = (win_w - bw) // 2
            self._draw_bank(x0, "PORT B", pb_val, theme, win_h)

    def _draw_dropdown(self):
        self._dropdown_items = []
        if self._open_menu is None or self.collapsed:
            return

        surf = self._surface
        font = self._menu_font
        hx, hy = self._hover_pos

        if self._open_menu == "port":
            item_w, item_h, pad = 96, 22, 4
            pop_w = item_w + pad * 2
            pop_h = item_h * len(LED_PORT_ORDER) + pad * (len(LED_PORT_ORDER) + 1)
            px = self._btn_port.x
            py = self.MENU_H + 2
            pop = pygame.Rect(px, py, pop_w, pop_h)
            pygame.draw.rect(surf, (30, 35, 42), pop, border_radius=5)
            pygame.draw.rect(surf, (100, 114, 132), pop, 1, border_radius=5)
            for idx, mode in enumerate(LED_PORT_ORDER):
                r = pygame.Rect(px + pad, py + pad + idx * (item_h + pad), item_w, item_h)
                selected = (mode == self.port_mode)
                hovered = r.collidepoint(hx, hy)
                bg = (58, 102, 152) if selected else ((56, 64, 76) if hovered else (40, 46, 56))
                pygame.draw.rect(surf, bg, r, border_radius=3)
                lbl = f"* {LED_PORT_LABELS[mode]}" if selected else LED_PORT_LABELS[mode]
                txt = font.render(lbl, True, (240, 245, 250))
                surf.blit(txt, (r.x + 8, r.y + (r.h - txt.get_height()) // 2))
                self._dropdown_items.append((r, "port", mode))

        elif self._open_menu == "color":
            # 2 columns x 3 rows so all 6 colors fit neatly inside the 86px panel height!
            item_w, item_h, pad = 84, 22, 4
            pop_w = item_w * 2 + pad * 3
            pop_h = item_h * 3 + pad * 4
            px = min(self._btn_color.x, self._surface.get_width() - pop_w - 4)
            py = self.MENU_H + 2
            pop = pygame.Rect(px, py, pop_w, pop_h)
            pygame.draw.rect(surf, (30, 35, 42), pop, border_radius=5)
            pygame.draw.rect(surf, (100, 114, 132), pop, 1, border_radius=5)
            for idx, cname in enumerate(LED_COLOR_ORDER):
                col = idx % 2
                row = idx // 2
                r = pygame.Rect(px + pad + col * (item_w + pad), py + pad + row * (item_h + pad), item_w, item_h)
                selected = (cname == self.color_name)
                hovered = r.collidepoint(hx, hy)
                bg = (58, 102, 152) if selected else ((56, 64, 76) if hovered else (40, 46, 56))
                pygame.draw.rect(surf, bg, r, border_radius=3)
                pygame.draw.circle(surf, LED_THEMES[cname]["swatch"], (r.x + 11, r.y + r.h // 2), 5)
                lbl = f"{cname}*" if selected else cname
                txt = font.render(lbl, True, (240, 245, 250))
                surf.blit(txt, (r.x + 21, r.y + (r.h - txt.get_height()) // 2))
                self._dropdown_items.append((r, "color", cname))

    def present(self):
        if self._closed or not self.visible:
            return
        self.renderer.clear()
        self._texture.draw()
        self.renderer.present()

    def flush(self, force=False):
        if self._closed or not self.visible:
            return False

        pb_val = self.via.get_led_portb() if self.via is not None else 0
        pa_val = self.via.get_led_porta() if self.via is not None else 0
        if pb_val != self._last_portb or pa_val != self._last_porta:
            self._last_portb = pb_val
            self._last_porta = pa_val
            self._dirty = True

        if not self._dirty:
            return False
        now = time.monotonic()
        if not force and (now - self._last_refresh) < self.min_refresh_s:
            return False

        win_w, win_h = self._surface.get_size()
        self._draw_menu_bar(win_w)
        if not self.collapsed:
            self._draw_panel(win_w, win_h, pb_val, pa_val)
            self._draw_dropdown()
        else:
            self._dropdown_items = []

        self._dirty = False
        # Subtle 1px outer border so borderless window edges stay crisp
        pygame.draw.rect(self._surface, (76, 86, 98), (0, 0, win_w, win_h), 1)
        self._texture.update(self._surface)
        self.present()
        self._last_refresh = now
        return True

    def close(self):
        if not self._closed:
            self._closed = True
            try:
                self.window.destroy()
            except Exception:
                pass
