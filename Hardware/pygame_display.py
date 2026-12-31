"""
Pygame Dual-Window Display, VT100 Serial Console, and Keyboard Host for be6502.

Uses SDL2 multi-window support (`pygame._sdl2.video`) to present:
  1. VIC Video Window  - 480x320 emulated VIC/CRTC display (Mode 0 40x25 1x &
                         Mode 1 29x19 2x zoom, 16-color programmable palette,
                         custom charset RAM, underline cursor, 8 sprites).
  2. Serial Console    - 80x25 VT100/ANSI serial terminal window connected to
                         the emulated W65C51N ACIA UART.

Keyboard input from EITHER Pygame window is routed directly into the emulated
W65C51N ACIA RX queue (with Ctrl+V clipboard paste, F5 soft reset, F6 hard
reset, and F9 NMI freeze).
"""

import atexit
import collections
import os
import sys
import time
import pygame
from pygame._sdl2.video import Window, Renderer, Texture


def _get_global_cursor_pos():
    """Return global desktop (x, y) cursor position on Windows, or None."""
    if sys.platform != "win32":
        return None
    try:
        import ctypes
        from ctypes import wintypes

        pt = wintypes.POINT()
        if ctypes.windll.user32.GetCursorPos(ctypes.byref(pt)):
            return (int(pt.x), int(pt.y))
    except Exception:
        pass
    return None


def _is_left_mouse_down():
    """Return True if the physical/logical left mouse button is held (Windows)."""
    if sys.platform != "win32":
        return None
    try:
        import ctypes

        VK_LBUTTON = 0x01
        return bool(ctypes.windll.user32.GetAsyncKeyState(VK_LBUTTON) & 0x8000)
    except Exception:
        return None


_SDL2_LIB = None


def _get_sdl2_lib():
    """Return ctypes handle to the already-loaded SDL2 shared library, or None."""
    global _SDL2_LIB
    if _SDL2_LIB is not None:
        return _SDL2_LIB or None
    try:
        import ctypes

        lib = None
        if sys.platform == "win32":
            k32 = ctypes.windll.kernel32
            k32.GetModuleHandleW.restype = ctypes.c_void_p
            if k32.GetModuleHandleW("SDL2.dll"):
                lib = ctypes.CDLL("SDL2.dll")
        else:
            from ctypes.util import find_library

            name = find_library("SDL2")
            lib = ctypes.CDLL(name) if name else ctypes.CDLL(None)

        if (
            lib is not None
            and hasattr(lib, "SDL_GetWindowFromID")
            and hasattr(lib, "SDL_SetWindowAlwaysOnTop")
        ):
            lib.SDL_GetWindowFromID.argtypes = [ctypes.c_uint32]
            lib.SDL_GetWindowFromID.restype = ctypes.c_void_p
            lib.SDL_SetWindowAlwaysOnTop.argtypes = [ctypes.c_void_p, ctypes.c_int]
            lib.SDL_SetWindowAlwaysOnTop.restype = None
            lib.SDL_GetWindowFlags.argtypes = [ctypes.c_void_p]
            lib.SDL_GetWindowFlags.restype = ctypes.c_uint32
            if hasattr(lib, "SDL_GetWindowBordersSize"):
                lib.SDL_GetWindowBordersSize.argtypes = [
                    ctypes.c_void_p,
                    ctypes.POINTER(ctypes.c_int),
                    ctypes.POINTER(ctypes.c_int),
                    ctypes.POINTER(ctypes.c_int),
                    ctypes.POINTER(ctypes.c_int),
                ]
                lib.SDL_GetWindowBordersSize.restype = ctypes.c_int
            if hasattr(lib, "SDL_GetWindowDisplayIndex"):
                lib.SDL_GetWindowDisplayIndex.argtypes = [ctypes.c_void_p]
                lib.SDL_GetWindowDisplayIndex.restype = ctypes.c_int
            if hasattr(lib, "SDL_GetDisplayUsableBounds"):
                class _SDL_Rect(ctypes.Structure):
                    _fields_ = [
                        ("x", ctypes.c_int),
                        ("y", ctypes.c_int),
                        ("w", ctypes.c_int),
                        ("h", ctypes.c_int),
                    ]
                lib._SDL_Rect = _SDL_Rect
                lib.SDL_GetDisplayUsableBounds.argtypes = [
                    ctypes.c_int,
                    ctypes.POINTER(_SDL_Rect),
                ]
                lib.SDL_GetDisplayUsableBounds.restype = ctypes.c_int
            if hasattr(lib, "SDL_AddEventWatch") and hasattr(lib, "SDL_DelEventWatch"):
                class _SDL_WindowEvent(ctypes.Structure):
                    _fields_ = [
                        ("type", ctypes.c_uint32),
                        ("timestamp", ctypes.c_uint32),
                        ("windowID", ctypes.c_uint32),
                        ("event", ctypes.c_uint8),
                        ("padding1", ctypes.c_uint8),
                        ("padding2", ctypes.c_uint8),
                        ("padding3", ctypes.c_uint8),
                        ("data1", ctypes.c_int32),
                        ("data2", ctypes.c_int32),
                    ]
                _EVENT_FILTER = ctypes.CFUNCTYPE(
                    ctypes.c_int, ctypes.c_void_p, ctypes.POINTER(_SDL_WindowEvent)
                )
                lib._SDL_WindowEvent = _SDL_WindowEvent
                lib._EVENT_FILTER = _EVENT_FILTER
                lib.SDL_AddEventWatch.argtypes = [_EVENT_FILTER, ctypes.c_void_p]
                lib.SDL_AddEventWatch.restype = None
                lib.SDL_DelEventWatch.argtypes = [_EVENT_FILTER, ctypes.c_void_p]
                lib.SDL_DelEventWatch.restype = None
            _SDL2_LIB = lib
            return lib
    except Exception:
        pass
    _SDL2_LIB = False
    return None


def _get_window_display_usable_bounds(win, fallback_w=1920, fallback_h=1080):
    """Return usable work-area (x, y, w, h) excluding taskbar for whichever monitor `win` is on."""
    lib = _get_sdl2_lib()
    if (
        win is not None
        and lib is not None
        and hasattr(lib, "SDL_GetWindowDisplayIndex")
        and hasattr(lib, "SDL_GetDisplayUsableBounds")
    ):
        try:
            import ctypes

            ptr = lib.SDL_GetWindowFromID(win.id)
            if ptr:
                d_idx = lib.SDL_GetWindowDisplayIndex(ptr)
                if d_idx >= 0:
                    rect = lib._SDL_Rect()
                    if lib.SDL_GetDisplayUsableBounds(d_idx, ctypes.byref(rect)) == 0:
                        if rect.w > 0 and rect.h > 0:
                            return (int(rect.x), int(rect.y), int(rect.w), int(rect.h))
        except Exception:
            pass
    try:
        sizes = pygame.display.get_desktop_sizes()
        if sizes:
            return (0, 0, int(sizes[0][0]), int(sizes[0][1]))
    except Exception:
        pass
    return (0, 0, int(fallback_w), int(fallback_h))


def _get_window_visible_insets(win):
    """
    Return visible (top, left, bottom, right) OS chrome frame thickness around a
    decorated SDL2 Window's client area so adjacent borderless windows sit flush
    with zero desktop gap.
    """
    if win is None:
        return (0, 0, 0, 0)
    lib = _get_sdl2_lib()
    if lib is not None and hasattr(lib, "SDL_GetWindowBordersSize"):
        try:
            import ctypes

            ptr = lib.SDL_GetWindowFromID(win.id)
            if ptr:
                t = ctypes.c_int(0)
                l = ctypes.c_int(0)
                b = ctypes.c_int(0)
                r = ctypes.c_int(0)
                if lib.SDL_GetWindowBordersSize(
                    ptr, ctypes.byref(t), ctypes.byref(l), ctypes.byref(b), ctypes.byref(r)
                ) == 0:
                    top, left, bottom, right = t.value, l.value, b.value, r.value
                    if sys.platform == "win32":
                        # On Windows 10/11, L/R/B border is invisible DWM gutter; keep 0 so adjacent windows butt flush!
                        return (top, 0, 0, 0)
                    return (top, left, bottom, right)
        except Exception:
            pass
    return (0, 0, 0, 0)


def _set_window_always_on_top(win, enabled):
    """Toggle SDL2 Always-On-Top live on a pygame._sdl2.video.Window."""
    if win is None:
        return False
    enabled = bool(enabled)
    if hasattr(win, "always_on_top"):
        try:
            win.always_on_top = enabled
            return True
        except Exception:
            pass
    lib = _get_sdl2_lib()
    if lib is None:
        return False
    try:
        ptr = lib.SDL_GetWindowFromID(win.id)
        if ptr:
            lib.SDL_SetWindowAlwaysOnTop(ptr, 1 if enabled else 0)
            return True
    except Exception:
        pass
    return False


def _get_window_always_on_top(win):
    """Query whether SDL_WINDOW_ALWAYS_ON_TOP (0x8000) is active on a Window."""
    if win is None:
        return False
    if hasattr(win, "always_on_top"):
        try:
            return bool(win.always_on_top)
        except Exception:
            pass
    lib = _get_sdl2_lib()
    if lib is None:
        return False
    try:
        ptr = lib.SDL_GetWindowFromID(win.id)
        if ptr:
            return bool(lib.SDL_GetWindowFlags(ptr) & 0x00008000)
    except Exception:
        pass
    return False


def _get_caps_lock_state():
    """Return True if OS Caps Lock is currently ON (Windows), else None."""
    if sys.platform != "win32":
        return None
    try:
        import ctypes
        from ctypes import wintypes

        user32 = ctypes.windll.user32
        user32.PeekMessageW.argtypes = [
            ctypes.POINTER(wintypes.MSG),
            wintypes.HWND,
            wintypes.UINT,
            wintypes.UINT,
            wintypes.UINT,
        ]
        user32.PeekMessageW.restype = wintypes.BOOL
        user32.GetKeyState.argtypes = [ctypes.c_int]
        user32.GetKeyState.restype = ctypes.c_short
        # Pump message queue lightly so GetKeyState reflects the latest hardware toggle state
        msg = wintypes.MSG()
        user32.PeekMessageW(ctypes.byref(msg), None, 0, 0, 0)  # PM_NOREMOVE = 0
        VK_CAPITAL = 0x14
        return bool(user32.GetKeyState(VK_CAPITAL) & 0x0001)
    except Exception:
        return None


def _set_caps_lock(enabled):
    """Set OS Caps Lock ON (True) or OFF (False) on Windows."""
    if sys.platform != "win32":
        return False
    try:
        import ctypes

        VK_CAPITAL = 0x14
        KEYEVENTF_EXTENDEDKEY = 0x0001
        KEYEVENTF_KEYUP = 0x0002
        user32 = ctypes.windll.user32
        currently_on = _get_caps_lock_state()
        if currently_on != bool(enabled):
            user32.keybd_event(VK_CAPITAL, 0x45, KEYEVENTF_EXTENDEDKEY, 0)
            user32.keybd_event(VK_CAPITAL, 0x45, KEYEVENTF_EXTENDEDKEY | KEYEVENTF_KEYUP, 0)
        return True
    except Exception:
        return False


def _rgb_int_to_tuple(rgb):
    return ((rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF)


def _get_clipboard_text():
    """Read plain text from the OS clipboard without requiring pygame.display.set_mode."""
    if sys.platform == "win32":
        try:
            import ctypes
            from ctypes import wintypes

            CF_UNICODETEXT = 13
            user32 = ctypes.windll.user32
            kernel32 = ctypes.windll.kernel32
            user32.OpenClipboard.argtypes = [wintypes.HWND]
            user32.OpenClipboard.restype = wintypes.BOOL
            user32.CloseClipboard.argtypes = []
            user32.CloseClipboard.restype = wintypes.BOOL
            user32.GetClipboardData.argtypes = [wintypes.UINT]
            user32.GetClipboardData.restype = ctypes.c_void_p
            kernel32.GlobalLock.argtypes = [ctypes.c_void_p]
            kernel32.GlobalLock.restype = ctypes.c_void_p
            kernel32.GlobalUnlock.argtypes = [ctypes.c_void_p]
            kernel32.GlobalUnlock.restype = wintypes.BOOL

            if not user32.OpenClipboard(None):
                return ""
            try:
                handle = user32.GetClipboardData(CF_UNICODETEXT)
                if not handle:
                    return ""
                ptr = kernel32.GlobalLock(handle)
                if not ptr:
                    return ""
                try:
                    return ctypes.wstring_at(ptr)
                finally:
                    kernel32.GlobalUnlock(handle)
            finally:
                user32.CloseClipboard()
        except Exception:
            # Never fall through to tkinter on Windows inside an active SDL2 process
            return ""

    try:
        import tkinter as tk

        root = tk.Tk()
        root.withdraw()
        try:
            return root.clipboard_get()
        finally:
            root.destroy()
    except Exception:
        return ""


def _browse_rom_file(current_rom_path=None):
    """Open a native file dialog to pick a 6502 ROM .bin file."""
    try:
        import tkinter as tk
        from tkinter import filedialog

        root = tk.Tk()
        root.withdraw()
        try:
            root.attributes("-topmost", True)
        except Exception:
            pass
        init_dir = None
        if current_rom_path:
            d = os.path.dirname(os.path.abspath(current_rom_path))
            if os.path.isdir(d):
                init_dir = d
        try:
            path = filedialog.askopenfilename(
                parent=root,
                title="Select 6502 ROM File",
                initialdir=init_dir,
                filetypes=[("6502 ROM Binary", "*.bin *.rom"), ("All Files", "*.*")],
            )
            return path or None
        finally:
            root.destroy()
    except Exception as e:
        print("[ROM] File dialog unavailable:", e)
        return None


def _fit_aspect_rect(src_w, src_h, dst_w, dst_h):
    """Return a centered (x, y, w, h) rect preserving aspect ratio inside dst."""
    if dst_w <= 0 or dst_h <= 0 or src_w <= 0 or src_h <= 0:
        return (0, 0, max(1, dst_w), max(1, dst_h))
    scale = min(dst_w / src_w, dst_h / src_h)
    w = max(1, int(round(src_w * scale)))
    h = max(1, int(round(src_h * scale)))
    x = (dst_w - w) // 2
    y = (dst_h - h) // 2
    return (x, y, w, h)


class PygameVICBackend:
    """
    Pygame SDL2 window renderer implementing the be6502 VIC/CRTC display backend.

    Features:
      - Freely scalable/resizable borderless window (drag any edge or corner
        along the permanent border; drag inside playfield to move).
      - Permanent pixel-width border (`border_px`, default 16 px in window
        pixels) drawn directly around the active playfield using the hardware
        border color (`VIC_BORDER` / `*FX 4,c`) with a crisp 1 px outer bezel.
      - Single-stage native texture upload with exact integer pixel scaling
        (`integer_scale=True`) so 8x8 BBC/VIC and SAA5050 Mode 7 text renders
        razor-sharp with zero fractional-pixel distortion.
    """

    NATIVE_W = 480
    NATIVE_H = 320
    WIN_UNIT_W = 320
    WIN_UNIT_H = 256
    PF_W = 320
    PF_H = 200
    ZOOM_W = 232
    ZOOM_H = 152
    BORDER_PRESETS = (8, 16, 24, 32)

    def __init__(
        self,
        palette_rgb,
        scale=2,
        size=None,
        border_px=16,
        integer_scale=False,
        position=None,
        title="BE6502 VIC Video Display",
    ):
        self.scale = max(1, int(scale))
        self.border_px = max(4, min(64, int(border_px)))
        self.integer_scale = bool(integer_scale)
        self._last_aspect_unit = None

        if isinstance(size, (list, tuple)) and len(size) == 2:
            win_w = max(self.WIN_UNIT_W + self.border_px * 2, int(size[0]))
            win_h = max(self.WIN_UNIT_H + self.border_px * 2, int(size[1]))
        else:
            # Default: exact integer multiple of 320x256 (fits BBC Modes 0..7 & VIC cleanly) + permanent border
            s = max(1, min(3, self.scale))
            win_w = self.WIN_UNIT_W * s + self.border_px * 2
            win_h = self.WIN_UNIT_H * s + self.border_px * 2

        kwargs = {"size": (win_w, win_h), "resizable": True, "borderless": True}
        if position is not None:
            kwargs["position"] = position
        self.window = Window(title, **kwargs)
        self.visible = True
        self.renderer = Renderer(self.window)
        self.renderer.draw_color = (0, 0, 0, 255)

        # 8-bit paletted playfield so runtime palette changes recolor immediately
        self._palette = [(0, 0, 0)] * 256
        for i, rgb in enumerate(palette_rgb[:16]):
            self._palette[i] = _rgb_int_to_tuple(rgb)

        self._fb_pixels = bytearray(self.PF_W * self.PF_H)
        self._fb_dirty = True
        self._fb_surf = pygame.Surface((self.PF_W, self.PF_H), depth=8)
        self._fb_surf.set_palette(self._palette)

        # Native-resolution playfield textures (zero intermediate fractional scaling!)
        self._playfield_rgb = pygame.Surface((self.PF_W, self.PF_H))
        self._tex_playfield = Texture.from_surface(self.renderer, self._playfield_rgb)
        self._zoom_rgb = pygame.Surface((self.ZOOM_W, self.ZOOM_H))
        self._tex_zoom = Texture.from_surface(self.renderer, self._zoom_rgb)

        self._border_rgb = _rgb_int_to_tuple(palette_rgb[14])
        self._display_enabled = True
        self._zoom_2x = False
        self._hover_resize = False

        # Acorn BBC Micro CRTC native framebuffer & texture (640x256, 320x256, 160x256, 640x250, 320x250)
        self._bbc_active = False
        self._bbc_size = (0, 0)
        self._bbc_surf8 = None
        self._bbc_rgb = None
        self._bbc_tex = None
        self._bbc_cur = (False, 0, 0, 8, (255, 255, 255))

        # Hardware underline cursor state
        self._cursor_visible = False
        self._cursor_col = 0
        self._cursor_row = 0
        self._cursor_rgb = _rgb_int_to_tuple(palette_rgb[14])

        # 8 hardware sprites: dict with enabled, x, y, scale2x, surf
        self._sprites = []
        for _ in range(8):
            surf = pygame.Surface((8, 8), pygame.SRCALPHA)
            self._sprites.append({
                "enabled": False,
                "x": 0,
                "y": 0,
                "scale2x": False,
                "surf": surf,
            })

        self._closed = False
        self.refresh()

    def min_window_size(self):
        """Minimum aspect-locked window size (unified 320x256 CRT frame + permanent border)."""
        return (self.WIN_UNIT_W + self.border_px * 2, self.WIN_UNIT_H + self.border_px * 2)

    def _sync_window_aspect(self):
        """Keep unified 320x256 CRT window geometry across VIC & BBC modes without shrinking."""
        if self._closed:
            return
        self._last_aspect_unit = (self.WIN_UNIT_W, self.WIN_UNIT_H)

    def compute_aspect_resize(self, edges, ox, oy, ow, oh, dx, dy):
        """
        Compute new (nx, ny, nw, nh) locked to the unified 320x256 (5:4) CRT aspect ratio
        while keeping the permanent side border (`self.border_px`) constant (with larger
        C64-style top/bottom borders automatically framing shorter VIC modes).
        """
        unit_w, unit_h = self.WIN_UNIT_W, self.WIN_UNIT_H
        aspect = unit_w / max(1, unit_h)
        b2 = self.border_px * 2
        orig_pf_w = max(1, ow - b2)
        orig_pf_h = max(1, oh - b2)
        min_pf_w = unit_w
        min_pf_h = unit_h

        has_x = ("l" in edges) or ("r" in edges)
        has_y = ("t" in edges) or ("b" in edges)

        cand_w = orig_pf_w + (dx if "r" in edges else (-dx if "l" in edges else 0))
        cand_h = orig_pf_h + (dy if "b" in edges else (-dy if "t" in edges else 0))

        if has_x and not has_y:
            pf_w = max(min_pf_w, cand_w)
            pf_h = max(min_pf_h, int(round(pf_w / aspect)))
        elif has_y and not has_x:
            pf_h = max(min_pf_h, cand_h)
            pf_w = max(min_pf_w, int(round(pf_h * aspect)))
        else:
            # Corner drag: follow whichever axis moved further in aspect-normalized pixels
            if abs(cand_w - orig_pf_w) >= abs(cand_h - orig_pf_h) * aspect:
                pf_w = max(min_pf_w, cand_w)
                pf_h = max(min_pf_h, int(round(pf_w / aspect)))
            else:
                pf_h = max(min_pf_h, cand_h)
                pf_w = max(min_pf_w, int(round(pf_h * aspect)))

        if self.integer_scale:
            k = max(1, int(round(pf_w / unit_w)))
            pf_w = unit_w * k
            pf_h = unit_h * k

        nw = pf_w + b2
        nh = pf_h + b2
        nx = (ox + (ow - nw)) if "l" in edges else ox
        ny = (oy + (oh - nh)) if "t" in edges else oy
        return (int(nx), int(ny), int(nw), int(nh))

    def hit_test_resize(self, pos):
        """Return edge/corner string ('l','r','t','b','tl','tr','bl','br') or '' if inside playfield."""
        x, y = pos
        w, h = self.window.size
        edge = max(8, min(14, self.border_px))
        corner = max(14, edge + 4)

        left = x < edge
        right = x >= (w - edge)
        top = y < edge
        bottom = y >= (h - edge)

        # Slightly wider hit area on corners for effortless diagonal dragging
        if x < corner and y < corner:
            return "tl"
        if x >= (w - corner) and y < corner:
            return "tr"
        if x < corner and y >= (h - corner):
            return "bl"
        if x >= (w - corner) and y >= (h - corner):
            return "br"

        code = ""
        if top:
            code += "t"
        elif bottom:
            code += "b"
        if left:
            code += "l"
        elif right:
            code += "r"
        return code

    def set_hover_resize(self, hovering):
        hovering = bool(hovering)
        if hovering != self._hover_resize:
            self._hover_resize = hovering
            self.present()

    def set_border_px(self, px):
        px = max(4, min(64, int(px)))
        if px == self.border_px:
            return
        old_b = self.border_px
        self.border_px = px
        # Adjust window size by 2*delta so playfield scale stays identical when changing border width
        try:
            w, h = self.window.size
            min_w, min_h = self.min_window_size()
            nw = max(min_w, w + (px - old_b) * 2)
            nh = max(min_h, h + (px - old_b) * 2)
            self.window.size = (nw, nh)
        except Exception:
            pass
        self.present()

    def set_integer_scale(self, enabled):
        enabled = bool(enabled)
        if enabled != self.integer_scale:
            self.integer_scale = enabled
            if enabled:
                self.snap_window_to_playfield()
            else:
                self.present()

    def _active_mode_geometry(self):
        """Return (tex, src_w, src_h, unit_w, unit_h) where (unit_w, unit_h) is 1x crisp CRT pixel block."""
        if self._bbc_active and self._bbc_tex is not None:
            bw, bh = self._bbc_size
            # Preserve authentic Acorn BBC pixel aspect:
            #   Mode 0 (640x256) / Mode 3 (640x250): 1x2 pixels -> unit (640, 512 / 500)
            #   Mode 1/4 (320x256) / Mode 6/7 (320x250): 1x1 square pixels -> unit (320, 256 / 250)
            #   Mode 2/5 (160x256): 2x1 wide pixels -> unit (320, 256)
            if bw >= 640:
                unit_w, unit_h = bw, bh * 2
            elif bw <= 160:
                unit_w, unit_h = bw * 2, bh
            else:
                unit_w, unit_h = bw, bh
            return (self._bbc_tex, bw, bh, unit_w, unit_h)
        if self._zoom_2x:
            return (self._tex_zoom, self.ZOOM_W, self.ZOOM_H, self.ZOOM_W, self.ZOOM_H)
        return (self._tex_playfield, self.PF_W, self.PF_H, self.PF_W, self.PF_H)

    def _calc_playfield_rect(self, win_w, win_h):
        """Expand playfield right up to the permanent pixel border while preserving aspect ratio."""
        b = self.border_px
        inner_w = max(1, win_w - b * 2)
        inner_h = max(1, win_h - b * 2)
        _tex, _sw, _sh, unit_w, unit_h = self._active_mode_geometry()

        if self.integer_scale:
            k = min(inner_w // unit_w, inner_h // unit_h)
            if k >= 1:
                dw = unit_w * k
                dh = unit_h * k
                dx = b + (inner_w - dw) // 2
                dy = b + (inner_h - dh) // 2
                return (dx, dy, dw, dh)

        fx, fy, fw, fh = _fit_aspect_rect(unit_w, unit_h, inner_w, inner_h)
        return (b + fx, b + fy, fw, fh)

    def set_width_aspect_locked(self, target_win_w):
        """Set window width and compute exact unified 320x256 CRT height (matches BBC & VIC)."""
        unit_w, unit_h = self.WIN_UNIT_W, self.WIN_UNIT_H
        b2 = self.border_px * 2
        pf_w = max(unit_w, int(target_win_w) - b2)
        if self.integer_scale:
            k = max(1, int(round(pf_w / unit_w)))
            pf_w = unit_w * k
            pf_h = unit_h * k
        else:
            pf_h = max(unit_h, int(round(pf_w * unit_h / max(1, unit_w))))
        nw, nh = pf_w + b2, pf_h + b2
        self._last_aspect_unit = (unit_w, unit_h)
        if tuple(self.window.size) != (nw, nh):
            self.window.size = (nw, nh)
        self.present()
        return (int(nw), int(nh))

    def snap_window_to_playfield(self):
        """Snap window cleanly to nearest exact integer 320x256 CRT size + permanent border."""
        win_w, win_h = self.window.size
        b2 = self.border_px * 2
        unit_w, unit_h = self.WIN_UNIT_W, self.WIN_UNIT_H
        pf_w = max(unit_w, win_w - b2)
        k = max(1, int(round(pf_w / unit_w)))
        nw = unit_w * k + b2
        nh = unit_h * k + b2
        if (nw, nh) != (win_w, win_h):
            self.window.size = (nw, nh)
        self.present()
        return [int(nw), int(nh)]

    def set_palette_color(self, idx, rgb):
        self._palette[idx & 0x0F] = _rgb_int_to_tuple(rgb)
        self._fb_surf.set_palette(self._palette)
        if self._bbc_surf8 is not None:
            self._bbc_surf8.set_palette(self._palette)

    def set_bbc_active(self, active):
        active = bool(active)
        if active != self._bbc_active:
            self._bbc_active = active
            self._sync_window_aspect()

    def draw_bbc_frame(self, fb_bytes, w, h, cur_vis, cur_col, cur_row, cell_h, cur_rgb):
        """Upload an Acorn BBC CRTC framebuffer (Modes 0..7) at exact native resolution."""
        self._bbc_active = True
        if self._bbc_size != (w, h) or self._bbc_surf8 is None or self._bbc_tex is None:
            self._bbc_size = (w, h)
            self._bbc_surf8 = pygame.Surface((w, h), depth=8)
            self._bbc_surf8.set_palette(self._palette)
            self._bbc_rgb = pygame.Surface((w, h))
            self._bbc_tex = Texture.from_surface(self.renderer, self._bbc_rgb)
            self._sync_window_aspect()
        bv = self._bbc_surf8.get_buffer()
        mv = memoryview(bv)
        mv[:] = fb_bytes
        del mv
        del bv
        self._bbc_cur = (bool(cur_vis), int(cur_col), int(cur_row), int(cell_h), _rgb_int_to_tuple(cur_rgb))

    def set_border_color(self, rgb):
        self._border_rgb = _rgb_int_to_tuple(rgb)

    def set_display_enabled(self, enabled):
        self._display_enabled = bool(enabled)

    def set_zoom_mode(self, zoom_2x):
        zoom_2x = bool(zoom_2x)
        if zoom_2x != self._zoom_2x:
            self._zoom_2x = zoom_2x
            self._sync_window_aspect()

    def clear_playfield(self, bg_idx):
        bg_idx &= 0x0F
        self._fb_pixels[:] = bytes((bg_idx,)) * (self.PF_W * self.PF_H)
        self._fb_dirty = True

    def draw_hires_buffer(self, fb_bytes):
        """Copy full 320x200 16-color Hi-Res bitmap directly into the playfield."""
        self._fb_pixels[:] = fb_bytes
        self._fb_dirty = True

    def scroll_up(self, bg_idx, max_rows=25):
        bg_idx &= 0x0F
        h = max_rows * 8
        row_bytes = self.PF_W * 8
        keep_end = (h - 8) * self.PF_W
        total_end = h * self.PF_W
        self._fb_pixels[0:keep_end] = self._fb_pixels[row_bytes:total_end]
        self._fb_pixels[keep_end:total_end] = bytes((bg_idx,)) * row_bytes
        self._fb_dirty = True
        return True

    def draw_cell(self, col, row, glyph_rows, fg_idx, bg_idx):
        px = col * 8
        py = row * 8
        fg = fg_idx & 0x0F
        bg = bg_idx & 0x0F
        pixels = self._fb_pixels
        pf_w = self.PF_W
        for r in range(8):
            bits = glyph_rows[r]
            off = (py + r) * pf_w + px
            pixels[off]     = fg if (bits & 0x80) else bg
            pixels[off + 1] = fg if (bits & 0x40) else bg
            pixels[off + 2] = fg if (bits & 0x20) else bg
            pixels[off + 3] = fg if (bits & 0x10) else bg
            pixels[off + 4] = fg if (bits & 0x08) else bg
            pixels[off + 5] = fg if (bits & 0x04) else bg
            pixels[off + 6] = fg if (bits & 0x02) else bg
            pixels[off + 7] = fg if (bits & 0x01) else bg
        self._fb_dirty = True

    def update_cursor(self, visible, col, row, rgb):
        self._cursor_visible = bool(visible)
        self._cursor_col = col
        self._cursor_row = row
        self._cursor_rgb = _rgb_int_to_tuple(rgb)

    def update_sprite(self, idx, enabled, x, y, scale2x, flip_h, flip_v, glyph_rows, rgb):
        sp = self._sprites[idx]
        sp["enabled"] = bool(enabled)
        if not enabled:
            return
        sp["x"] = x
        sp["y"] = y
        sp["scale2x"] = bool(scale2x)
        color = _rgb_int_to_tuple(rgb) + (255,)
        surf = sp["surf"]
        surf.fill((0, 0, 0, 0))
        for r in range(8):
            src_r = (7 - r) if flip_v else r
            bits = glyph_rows[src_r]
            if not bits:
                continue
            for c in range(8):
                src_c = (7 - c) if flip_h else c
                if bits & (0x80 >> src_c):
                    surf.set_at((c, r), color)

    def _compose_frame(self):
        if self._bbc_active and self._bbc_surf8 is not None:
            if not self._display_enabled:
                return
            self._bbc_rgb.blit(self._bbc_surf8, (0, 0))
            c_vis, c_col, c_row, c_h, c_rgb = self._bbc_cur
            if c_vis:
                cx = c_col * 8
                cy = c_row * c_h + min(c_h - 2, 7)
                pygame.draw.rect(self._bbc_rgb, c_rgb, (cx, cy, 8, 2))
            return

        if not self._display_enabled:
            return

        if self._fb_dirty:
            bv = self._fb_surf.get_buffer()
            mv = memoryview(bv)
            mv[:] = self._fb_pixels
            del mv
            del bv
            self._fb_dirty = False

        self._playfield_rgb.blit(self._fb_surf, (0, 0))

        # Layer 2: hardware underline cursor
        if self._cursor_visible:
            cx = self._cursor_col * 8
            cy = self._cursor_row * 8 + 6
            pygame.draw.rect(self._playfield_rgb, self._cursor_rgb, (cx, cy, 8, 2))

        # Layers 3..10: 8 hardware sprites
        for sp in self._sprites:
            if not sp["enabled"]:
                continue
            surf = sp["surf"]
            if sp["scale2x"]:
                surf = pygame.transform.scale(surf, (16, 16))
            self._playfield_rgb.blit(surf, (sp["x"], sp["y"]))

        if self._zoom_2x:
            self._zoom_rgb.blit(self._playfield_rgb, (0, 0), (0, 0, self.ZOOM_W, self.ZOOM_H))

    def set_visible(self, visible):
        visible = bool(visible)
        if self._closed or visible == self.visible:
            return
        self.visible = visible
        try:
            if visible:
                self.window.show()
                self.refresh()
            else:
                self.window.hide()
        except Exception:
            pass

    def present(self):
        """Render the permanent pixel border + crisp playfield directly into the window."""
        if self._closed or not self.visible:
            return
        win_w, win_h = self.window.size
        br, bg, bb = self._border_rgb
        self.renderer.draw_color = (br, bg, bb, 255)
        self.renderer.clear()

        if self._display_enabled:
            tex, _sw, _sh, _uw, _uh = self._active_mode_geometry()
            dst = self._calc_playfield_rect(win_w, win_h)
            tex.draw(dstrect=dst)

        # Crisp 1 px permanent outer bezel line so window edges stay distinct even on black border
        luma = (br * 299 + bg * 587 + bb * 114) // 1000
        if luma < 72:
            frame_col = (min(255, br + 60), min(255, bg + 68), min(255, bb + 80), 255)
        else:
            frame_col = (max(0, br - 54), max(0, bg - 54), max(0, bb - 54), 255)
        self.renderer.draw_color = frame_col
        self.renderer.draw_rect((0, 0, win_w, win_h))

        # Subtle bottom-right diagonal resize grip hint inside the border when hovering an edge
        if self._hover_resize and self.border_px >= 6:
            grip_col = (
                min(255, frame_col[0] + 48) if luma < 72 else max(0, frame_col[0] - 32),
                min(255, frame_col[1] + 54) if luma < 72 else max(0, frame_col[1] - 32),
                min(255, frame_col[2] + 60) if luma < 72 else max(0, frame_col[2] - 32),
                255,
            )
            self.renderer.draw_color = grip_col
            for d in (4, 8, 12):
                if d < self.border_px + 4:
                    self.renderer.draw_line((win_w - d - 1, win_h - 2), (win_w - 2, win_h - d - 1))

        self.renderer.present()

    def refresh(self):
        if self._closed or not self.visible:
            return
        self._compose_frame()
        if self._bbc_active:
            if self._bbc_tex is not None and self._bbc_rgb is not None:
                self._bbc_tex.update(self._bbc_rgb)
        elif self._zoom_2x:
            self._tex_zoom.update(self._zoom_rgb)
        else:
            self._tex_playfield.update(self._playfield_rgb)
        self.present()

    def close(self):
        if not self._closed:
            self._closed = True
            try:
                self.window.destroy()
            except Exception:
                pass


# Standard ANSI 8+8 terminal color palette for the Serial Console window
_ANSI_COLORS = (
    (18, 22, 26),     # 0: Black
    (215, 75, 75),    # 1: Red
    (72, 214, 118),   # 2: Green
    (230, 198, 86),   # 3: Yellow
    (96, 152, 235),   # 4: Blue
    (198, 114, 218),  # 5: Magenta
    (88, 210, 214),   # 6: Cyan
    (212, 222, 216),  # 7: White
    # Bright variants (8..15)
    (98, 110, 118),   # 8: Bright Black (Grey)
    (255, 110, 110),  # 9: Bright Red
    (118, 255, 156),  # 10: Bright Green
    (255, 236, 128),  # 11: Bright Yellow
    (138, 186, 255),  # 12: Bright Blue
    (232, 152, 255),  # 13: Bright Magenta
    (132, 245, 248),  # 14: Bright Cyan
    (245, 250, 248),  # 15: Bright White
)


class PygameSerialConsole:
    """
    Second Pygame SDL2 window emulating a VT100/ANSI serial terminal
    attached to the W65C51N ACIA UART.
    """

    DEFAULT_FG = (118, 245, 152)  # Classic crisp phosphor green
    DEFAULT_BG = (14, 18, 22)
    STATUS_BG = (26, 34, 42)
    STATUS_FG = (164, 192, 180)
    MENU_H = 28
    BORDER_PAD = 10

    def __init__(
        self,
        cols=80,
        rows=25,
        font_size=16,
        position=None,
        title="BE6502 Serial Console (ACIA 6551)",
        min_refresh_s=1.0 / 60.0,
        rom_label="",
        cpu_speed_hz=1_000_000,
        speed_presets_hz=(
            4_000_000, 2_000_000, 1_000_000,
            100_000, 10_000, 1_000,
            100, 10, 1, 0,
        ),
        on_menu_action=None,
        get_view_state=None,
    ):
        self.cols = cols
        self.rows = rows
        self.min_refresh_s = min_refresh_s
        self._rom_label = rom_label
        self._cpu_speed_hz = int(cpu_speed_hz)
        self._speed_presets_hz = tuple(speed_presets_hz)
        self._on_menu_action = on_menu_action
        self._get_view_state = get_view_state

        self._font = pygame.font.SysFont(
            "consolas,cascadiamono,couriernew,lucidaconsole,dejavusansmono,monospace",
            font_size,
        )
        self._status_font = pygame.font.SysFont(
            "consolas,cascadiamono,couriernew,lucidaconsole,dejavusansmono,monospace",
            max(12, font_size - 3),
        )
        self._menu_font = pygame.font.SysFont("segoeui,consolas,arial,sans-serif", 13)

        self._cell_w, self._cell_h = self._font.size("M")
        self._cell_h = max(self._cell_h, self._font.get_linesize())
        self._status_h = self._status_font.get_linesize() + 8

        self.native_w = self.cols * self._cell_w + self.BORDER_PAD * 2
        self.native_h = self.MENU_H + self.rows * self._cell_h + self.BORDER_PAD * 2 + self._status_h

        # Top menu bar buttons & dropdown state
        self._btn_rom = pygame.Rect(6, 3, 62, 22)
        self._btn_reset = pygame.Rect(74, 3, 68, 22)
        self._btn_view = pygame.Rect(148, 3, 62, 22)
        self._btn_speed = pygame.Rect(216, 3, 114, 22)
        self._btn_step = pygame.Rect(336, 3, 62, 22)
        self._open_menu = None  # None, "rom", "reset", "view", or "speed"
        self._hover_pos = (-1, -1)
        self._dropdown_items = []  # list of (pygame.Rect, action_name)
        self._menu_dirty = True

        kwargs = {"size": (self.native_w, self.native_h), "resizable": True}
        if position is not None:
            kwargs["position"] = position
        self.window = Window(title, **kwargs)
        self.renderer = Renderer(self.window)
        self.renderer.draw_color = (0, 0, 0, 255)

        self._surface = pygame.Surface((self.native_w, self.native_h))
        self._texture = Texture.from_surface(self.renderer, self._surface)

        # Terminal grid state
        self._fg = self.DEFAULT_FG
        self._bg = self.DEFAULT_BG
        self._bold = False
        self._reverse = False
        self._cur_x = 0
        self._cur_y = 0
        self._esc_state = 0
        self._csi_params = ""
        self._status_extra = ""

        self._grid = []
        self._dirty_rows = set()
        self._full_dirty = True
        self._cursor_on = True
        self._last_blink = time.monotonic()
        self._last_refresh = 0.0
        self._closed = False

        self.clear()
        self.flush(force=True)

    def _blank_cell(self):
        return (" ", self.DEFAULT_FG, self.DEFAULT_BG)

    def set_target_height(self, target_client_h):
        """
        Resize the Serial Console taller/shorter to an exact client height by
        adjusting the number of crisp terminal rows (1:1 text, zero stretching).
        """
        target_client_h = max(
            self.MENU_H + self._status_h + self.BORDER_PAD * 2 + 12 * self._cell_h,
            int(target_client_h),
        )
        avail_h = target_client_h - self.MENU_H - self._status_h - self.BORDER_PAD * 2
        new_rows = max(12, avail_h // self._cell_h)
        if new_rows != self.rows:
            if new_rows > self.rows:
                for _ in range(new_rows - self.rows):
                    self._grid.append([self._blank_cell()] * self.cols)
            else:
                drop = self.rows - new_rows
                self._grid = self._grid[drop:]
                self._cur_y = max(0, self._cur_y - drop)
            self.rows = new_rows
            self._cur_y = min(self.rows - 1, self._cur_y)

        if target_client_h != self.native_h or tuple(self.window.size) != (self.native_w, target_client_h):
            self.native_h = target_client_h
            self.window.size = (self.native_w, self.native_h)
            self._surface = pygame.Surface((self.native_w, self.native_h))
            self._texture = Texture.from_surface(self.renderer, self._surface)
            self._full_dirty = True
            self._menu_dirty = True
            self.flush(force=True)

    def clear(self):
        blank = self._blank_cell()
        self._grid = [[blank] * self.cols for _ in range(self.rows)]
        self._cur_x = 0
        self._cur_y = 0
        self._full_dirty = True
        self._dirty_rows.clear()

    def set_status_extra(self, text):
        text = text or ""
        if text != self._status_extra:
            self._status_extra = text
            self._full_dirty = True

    def set_rom_label(self, label):
        label = label or ""
        if label != self._rom_label:
            self._rom_label = label
            self._menu_dirty = True

    def set_cpu_speed_hz(self, hz):
        hz = int(hz)
        if hz != self._cpu_speed_hz:
            self._cpu_speed_hz = hz
            self._menu_dirty = True

    def _window_to_surface(self, pos):
        win_w, win_h = self.window.size
        dx, dy, dw, dh = _fit_aspect_rect(self.native_w, self.native_h, win_w, win_h)
        sx = int((pos[0] - dx) * self.native_w / max(1, dw))
        sy = int((pos[1] - dy) * self.native_h / max(1, dh))
        return (sx, sy)

    def handle_mouse_motion(self, pos):
        spos = self._window_to_surface(pos)
        self._hover_pos = spos
        if self._open_menu is not None or spos[1] <= self.MENU_H:
            self._menu_dirty = True

    def handle_mouse_down(self, pos, button=1):
        if button != 1:
            return False
        spos = self._window_to_surface(pos)
        self._hover_pos = spos

        # 1. Check active dropdown items first
        if self._open_menu is not None:
            for rect, action in self._dropdown_items:
                if rect.collidepoint(spos):
                    keep_open = action in (
                        "toggle_screen",
                        "toggle_lcd",
                        "toggle_leds",
                        "toggle_always_on_top",
                        "toggle_vic_integer_scale",
                        "cycle_vic_border",
                    )
                    if not keep_open:
                        self._open_menu = None
                    self._full_dirty = True
                    self._menu_dirty = True
                    if self._on_menu_action is not None:
                        self._on_menu_action(action)
                    self.flush(force=True)
                    return True

        # 2. Check top menu bar buttons
        if self._btn_step.collidepoint(spos):
            if self._open_menu is not None:
                self._open_menu = None
                self._full_dirty = True
            self._menu_dirty = True
            if self._cpu_speed_hz == 0 and self._on_menu_action is not None:
                self._on_menu_action("cpu_step")
            self.flush(force=True)
            return True

        for btn, name in (
            (self._btn_rom, "rom"),
            (self._btn_reset, "reset"),
            (self._btn_view, "view"),
            (self._btn_speed, "speed"),
        ):
            if btn.collidepoint(spos):
                if self._open_menu == name:
                    self._open_menu = None
                    self._full_dirty = True
                else:
                    self._open_menu = name
                    self._full_dirty = True
                self._menu_dirty = True
                self.flush(force=True)
                return True

        # 3. Clicking elsewhere closes any open dropdown
        if self._open_menu is not None:
            self._open_menu = None
            self._full_dirty = True
            self._menu_dirty = True
            self.flush(force=True)
            return True
        return False

    def _scroll_up(self):
        self._grid.pop(0)
        self._grid.append([self._blank_cell()] * self.cols)
        self._full_dirty = True

    def _handle_sgr(self, param_str):
        parts = param_str.split(";") if param_str else ["0"]
        for p in parts:
            try:
                code = int(p) if p else 0
            except ValueError:
                continue
            if code == 0:
                self._fg = self.DEFAULT_FG
                self._bg = self.DEFAULT_BG
                self._bold = False
                self._reverse = False
            elif code == 1:
                self._bold = True
            elif code == 22:
                self._bold = False
            elif code == 7:
                self._reverse = True
            elif code == 27:
                self._reverse = False
            elif 30 <= code <= 37:
                idx = (code - 30) + (8 if self._bold else 0)
                self._fg = _ANSI_COLORS[idx]
            elif code == 39:
                self._fg = self.DEFAULT_FG
            elif 40 <= code <= 47:
                self._bg = _ANSI_COLORS[code - 40]
            elif code == 49:
                self._bg = self.DEFAULT_BG
            elif 90 <= code <= 97:
                self._fg = _ANSI_COLORS[(code - 90) + 8]
            elif 100 <= code <= 107:
                self._bg = _ANSI_COLORS[(code - 100) + 8]

    def _handle_csi(self, cmd, param_str):
        raw_params = param_str.lstrip("?")
        nums = []
        if raw_params:
            for part in raw_params.split(";"):
                try:
                    nums.append(int(part) if part else 0)
                except ValueError:
                    nums.append(0)
        n0 = nums[0] if nums else 0

        if cmd == "K":  # Erase in line
            blank = self._blank_cell()
            row = self._grid[self._cur_y]
            if n0 == 0:
                for c in range(self._cur_x, self.cols):
                    row[c] = blank
            elif n0 == 1:
                for c in range(0, self._cur_x + 1):
                    row[c] = blank
            elif n0 == 2:
                for c in range(self.cols):
                    row[c] = blank
            self._dirty_rows.add(self._cur_y)
        elif cmd == "J":  # Erase in display
            if n0 == 2 or n0 == 3:
                self.clear()
            elif n0 == 0:
                blank = self._blank_cell()
                row = self._grid[self._cur_y]
                for c in range(self._cur_x, self.cols):
                    row[c] = blank
                self._dirty_rows.add(self._cur_y)
                for r in range(self._cur_y + 1, self.rows):
                    self._grid[r] = [blank] * self.cols
                    self._dirty_rows.add(r)
            elif n0 == 1:
                blank = self._blank_cell()
                for r in range(0, self._cur_y):
                    self._grid[r] = [blank] * self.cols
                    self._dirty_rows.add(r)
                row = self._grid[self._cur_y]
                for c in range(0, self._cur_x + 1):
                    row[c] = blank
                self._dirty_rows.add(self._cur_y)
        elif cmd in ("H", "f"):  # Cursor position (1-based)
            r = (nums[0] - 1) if len(nums) >= 1 and nums[0] > 0 else 0
            c = (nums[1] - 1) if len(nums) >= 2 and nums[1] > 0 else 0
            self._dirty_rows.add(self._cur_y)
            self._cur_y = max(0, min(self.rows - 1, r))
            self._cur_x = max(0, min(self.cols - 1, c))
            self._dirty_rows.add(self._cur_y)
        elif cmd == "A":  # Cursor up
            self._dirty_rows.add(self._cur_y)
            self._cur_y = max(0, self._cur_y - max(1, n0))
            self._dirty_rows.add(self._cur_y)
        elif cmd == "B":  # Cursor down
            self._dirty_rows.add(self._cur_y)
            self._cur_y = min(self.rows - 1, self._cur_y + max(1, n0))
            self._dirty_rows.add(self._cur_y)
        elif cmd == "C":  # Cursor right
            self._cur_x = min(self.cols - 1, self._cur_x + max(1, n0))
            self._dirty_rows.add(self._cur_y)
        elif cmd == "D":  # Cursor left
            self._cur_x = max(0, self._cur_x - max(1, n0))
            self._dirty_rows.add(self._cur_y)
        elif cmd == "m":
            self._handle_sgr(raw_params)

    def write_byte(self, val):
        """Process a single TX byte from the emulated ACIA."""
        val &= 0xFF

        if self._esc_state == 1:
            if val == 0x5B:  # '[' -> CSI
                self._esc_state = 2
                self._csi_params = ""
            else:
                self._esc_state = 0
            return

        if self._esc_state == 2:
            if 0x40 <= val <= 0x7E:
                self._esc_state = 0
                self._handle_csi(chr(val), self._csi_params)
                self._csi_params = ""
            else:
                if len(self._csi_params) < 32:
                    self._csi_params += chr(val)
            return

        if val == 0x1B:  # ESC
            self._esc_state = 1
            return
        if val in (0x00, 0x07):  # NUL / BEL
            return
        if val == 0x0C:  # Form feed -> clear screen
            self.clear()
            return
        if val == 0x0D:  # CR
            self._dirty_rows.add(self._cur_y)
            self._cur_x = 0
            return
        if val == 0x0A:  # LF
            self._dirty_rows.add(self._cur_y)
            self._cur_y += 1
            if self._cur_y >= self.rows:
                self._cur_y = self.rows - 1
                self._scroll_up()
            else:
                self._dirty_rows.add(self._cur_y)
            return
        if val == 0x08:  # Non-destructive Backspace
            if self._cur_x > 0:
                self._cur_x -= 1
                self._dirty_rows.add(self._cur_y)
            return
        if val == 0x09:  # TAB
            next_tab = (self._cur_x + 8) & ~7
            self._cur_x = min(self.cols - 1, next_tab)
            self._dirty_rows.add(self._cur_y)
            return

        ch = chr(val) if 0x20 <= val <= 0x7E else "."
        fg, bg = (self._bg, self._fg) if self._reverse else (self._fg, self._bg)
        self._grid[self._cur_y][self._cur_x] = (ch, fg, bg)
        self._dirty_rows.add(self._cur_y)

        self._cur_x += 1
        if self._cur_x >= self.cols:
            self._cur_x = 0
            self._cur_y += 1
            if self._cur_y >= self.rows:
                self._cur_y = self.rows - 1
                self._scroll_up()
            else:
                self._dirty_rows.add(self._cur_y)

    def write(self, data):
        """File/serial-like write() method accepting bytes, bytearray, or str."""
        if isinstance(data, str):
            data = data.encode("latin-1", "replace")
        for b in data:
            self.write_byte(b)
        return len(data)

    def _draw_row(self, row_idx):
        y = self.MENU_H + self.BORDER_PAD + row_idx * self._cell_h
        x0 = self.BORDER_PAD
        cw = self._cell_w
        ch_h = self._cell_h
        surf = self._surface
        font = self._font
        row = self._grid[row_idx]

        # Clear row background
        pygame.draw.rect(surf, self.DEFAULT_BG, (x0, y, self.cols * cw, ch_h))

        # Batch contiguous runs of identical (fg, bg) for fast rendering
        c = 0
        cols = self.cols
        while c < cols:
            ch, fg, bg = row[c]
            start = c
            chars = [ch]
            c += 1
            while c < cols and row[c][1] == fg and row[c][2] == bg:
                chars.append(row[c][0])
                c += 1
            text = "".join(chars)
            if bg != self.DEFAULT_BG:
                pygame.draw.rect(surf, bg, (x0 + start * cw, y, len(text) * cw, ch_h))
            if text.strip():
                glyph_surf = font.render(text, True, fg)
                surf.blit(glyph_surf, (x0 + start * cw, y))

        # Draw blinking cursor if on this row
        if row_idx == self._cur_y and self._cursor_on:
            cx = x0 + self._cur_x * cw
            cy = y + ch_h - 3
            pygame.draw.rect(surf, self.DEFAULT_FG, (cx, cy, cw, 3))

    def _draw_menu_bar(self):
        surf = self._surface
        font = self._menu_font
        hx, hy = self._hover_pos

        pygame.draw.rect(surf, (34, 39, 46), (0, 0, self.native_w, self.MENU_H))
        pygame.draw.line(surf, (62, 70, 82), (0, self.MENU_H - 1), (self.native_w, self.MENU_H - 1), 1)

        for rect, label, name in (
            (self._btn_rom, "ROM v", "rom"),
            (self._btn_reset, "Reset v", "reset"),
            (self._btn_view, "View v", "view"),
            (self._btn_speed, f"Speed: {self._format_hz_short(self._cpu_speed_hz)} v", "speed"),
        ):
            active = (self._open_menu == name)
            hovered = rect.collidepoint(hx, hy)
            bg = (58, 92, 138) if active else ((54, 62, 74) if hovered else (44, 50, 60))
            pygame.draw.rect(surf, bg, rect, border_radius=4)
            pygame.draw.rect(surf, (84, 94, 110), rect, 1, border_radius=4)
            txt = font.render(label, True, (232, 238, 244))
            surf.blit(txt, (rect.x + (rect.w - txt.get_width()) // 2, rect.y + (rect.h - txt.get_height()) // 2))

        # Single-step button at the end of the menu (enabled only when speed == 0 Hz)
        step_enabled = (self._cpu_speed_hz == 0)
        step_hovered = step_enabled and self._btn_step.collidepoint(hx, hy)
        if step_enabled:
            s_bg = (56, 146, 88) if step_hovered else (42, 114, 68)
            s_border = (118, 214, 148)
            s_fg = (242, 250, 244)
        else:
            s_bg = (36, 40, 46)
            s_border = (56, 62, 70)
            s_fg = (102, 110, 120)
        pygame.draw.rect(surf, s_bg, self._btn_step, border_radius=4)
        pygame.draw.rect(surf, s_border, self._btn_step, 1, border_radius=4)
        stxt = font.render("Step", True, s_fg)
        surf.blit(
            stxt,
            (
                self._btn_step.x + (self._btn_step.w - stxt.get_width()) // 2,
                self._btn_step.y + (self._btn_step.h - stxt.get_height()) // 2,
            ),
        )

        if self._rom_label:
            rtxt = font.render("ROM: " + self._rom_label, True, (152, 174, 194))
            rx = self.native_w - rtxt.get_width() - 10
            if rx > self._btn_step.right + 12:
                surf.blit(rtxt, (rx, (self.MENU_H - rtxt.get_height()) // 2))

    @staticmethod
    def _format_hz_short(hz):
        if hz < 0:
            return "Max"
        if hz == 0:
            return "0 Hz"
        if hz >= 1_000_000:
            if hz % 1_000_000 == 0:
                return f"{hz // 1_000_000} MHz"
            return f"{hz / 1_000_000:.2f} MHz"
        if hz >= 1_000:
            if hz % 1_000 == 0:
                return f"{hz // 1_000} kHz"
            return f"{hz / 1_000:.1f} kHz"
        return f"{hz} Hz"

    @classmethod
    def _format_speed_label(cls, hz):
        short = cls._format_hz_short(hz)
        if hz == 0:
            return "0 Hz  (Halt / Step)"
        if hz >= 1_000_000:
            return f"{short}  (Fast)"
        if hz >= 1_000:
            return f"{short}  (Med)"
        return f"{short}  (Slow)"

    def _draw_dropdown(self):
        self._dropdown_items = []
        if self._open_menu is None:
            return

        surf = self._surface
        font = self._menu_font
        hx, hy = self._hover_pos
        item_h, pad = 24, 4

        if self._open_menu == "rom":
            entries = [("Load Custom ROM...", "load_rom", None)]
            px, item_w = self._btn_rom.x, 168
        elif self._open_menu == "reset":
            entries = [
                ("Soft Reset  (F5)", "soft_reset", None),
                ("Hard Reset / Reload ROM  (F6)", "hard_reset", None),
            ]
            px, item_w = self._btn_reset.x, 224
        elif self._open_menu == "view":
            screen_on, lcd_on, leds_on, on_top, int_scale, border_px = (True, True, True, False, False, 16)
            if self._get_view_state is not None:
                screen_on, lcd_on, leds_on, on_top, int_scale, border_px = self._get_view_state()
            entries = [
                ("Screen (VIC Display)", "toggle_screen", screen_on),
                ("LCD (HD44780)", "toggle_lcd", lcd_on),
                ("LEDs (VIA Ports)", "toggle_leds", leds_on),
                ("Always On Top", "toggle_always_on_top", on_top),
                ("Step by Integer Scale", "toggle_vic_integer_scale", int_scale),
                (f"Screen Border: {border_px} px", "cycle_vic_border", None),
                ("Snap to Integer Size", "snap_vic_size", None),
                ("Reset Defaults", "reset_defaults", None),
            ]
            px, item_w = self._btn_view.x, 208
        elif self._open_menu == "speed":
            entries = [
                (self._format_speed_label(hz), f"speed:{hz}", hz == self._cpu_speed_hz)
                for hz in self._speed_presets_hz
            ]
            px, item_w = self._btn_speed.x, 184
        else:
            return

        pop_w = item_w + pad * 2
        pop_h = item_h * len(entries) + pad * (len(entries) + 1)
        py = self.MENU_H + 2
        pop = pygame.Rect(px, py, pop_w, pop_h)
        pygame.draw.rect(surf, (30, 35, 42), pop, border_radius=5)
        pygame.draw.rect(surf, (100, 114, 132), pop, 1, border_radius=5)

        for idx, (label, action, checked) in enumerate(entries):
            r = pygame.Rect(px + pad, py + pad + idx * (item_h + pad), item_w, item_h)
            hovered = r.collidepoint(hx, hy)
            bg = (56, 74, 98) if hovered else (40, 46, 56)
            pygame.draw.rect(surf, bg, r, border_radius=3)
            tx = r.x + 8
            if checked is not None:
                box = pygame.Rect(r.x + 8, r.y + 5, 14, 14)
                pygame.draw.rect(surf, (24, 28, 34), box, border_radius=2)
                pygame.draw.rect(surf, (140, 160, 180), box, 1, border_radius=2)
                if checked:
                    pygame.draw.line(surf, (118, 245, 152), (box.x + 3, box.y + 7), (box.x + 6, box.y + 11), 2)
                    pygame.draw.line(surf, (118, 245, 152), (box.x + 6, box.y + 11), (box.x + 11, box.y + 3), 2)
                tx = r.x + 28
            txt = font.render(label, True, (238, 242, 248))
            surf.blit(txt, (tx, r.y + (r.h - txt.get_height()) // 2))
            self._dropdown_items.append((r, action))

    def _draw_status_bar(self):
        y = self.native_h - self._status_h
        pygame.draw.rect(self._surface, self.STATUS_BG, (0, y, self.native_w, self._status_h))
        pygame.draw.line(self._surface, (52, 68, 82), (0, y), (self.native_w, y), 1)
        status = "ACIA 6551 | F5:Soft  F6:Hard  F9:NMI  Ctrl+V/Drop .txt/.mon:Paste"
        if self._status_extra:
            status = status + "  |  " + self._status_extra
        txt = self._status_font.render(status, True, self.STATUS_FG)
        self._surface.blit(txt, (self.BORDER_PAD, y + 4))

    def present(self):
        if self._closed:
            return
        win_w, win_h = self.window.size
        dst = _fit_aspect_rect(self.native_w, self.native_h, win_w, win_h)
        self.renderer.draw_color = (10, 13, 16, 255)
        self.renderer.clear()
        self._texture.draw(dstrect=dst)
        self.renderer.present()

    def flush(self, force=False):
        if self._closed:
            return False

        now = time.monotonic()
        if (now - self._last_blink) >= 0.5:
            self._last_blink = now
            self._cursor_on = not self._cursor_on
            self._dirty_rows.add(self._cur_y)

        if not self._full_dirty and not self._dirty_rows and not self._menu_dirty:
            return False
        if not force and (now - self._last_refresh) < self.min_refresh_s:
            return False

        if self._full_dirty:
            self._surface.fill(self.DEFAULT_BG)
            for r in range(self.rows):
                self._draw_row(r)
            self._draw_status_bar()
            self._draw_menu_bar()
            self._draw_dropdown()
            self._full_dirty = False
            self._dirty_rows.clear()
            self._menu_dirty = False
        else:
            for r in self._dirty_rows:
                if 0 <= r < self.rows:
                    self._draw_row(r)
            self._dirty_rows.clear()
            if self._menu_dirty or self._open_menu is not None:
                self._draw_menu_bar()
                self._draw_dropdown()
                self._menu_dirty = False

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


class PygameHost:
    """
    Coordinates Pygame lifecycle, SDL2 windows (VIC Video + Serial Console +
    HD44780 Character LCD + VIA Breadboard LEDs), and keyboard event translation
    into the ACIA RX stream.
    """

    def __init__(
        self,
        enable_vic_window=True,
        vic_palette=None,
        vic_scale=2,
        vic_pos=None,
        vic_size=None,
        vic_border_px=16,
        vic_integer_scale=False,
        serial_cols=80,
        serial_rows=25,
        serial_font_size=16,
        serial_pos=None,
        lcd=None,
        enable_lcd_window=True,
        lcd_size="1602",
        lcd_color="Green",
        lcd_collapsed=False,
        lcd_pos=None,
        via=None,
        enable_led_window=True,
        led_port="B",
        led_color="Red",
        led_collapsed=False,
        led_pos=None,
        screen_visible=True,
        lcd_visible=True,
        leds_visible=True,
        always_on_top=False,
        rom_path=None,
        cpu_speed_hz=1_000_000,
        speed_presets_hz=(
            4_000_000, 2_000_000, 1_000_000,
            100_000, 10_000, 1_000,
            100, 10, 1, 0,
        ),
        auto_caps_lock=True,
        on_soft_reset=None,
        on_hard_reset=None,
        on_load_rom=None,
        on_speed_change=None,
        on_single_step=None,
        on_setting_changed=None,
        on_nmi=None,
    ):
        self._caps_lock_managed = False
        if auto_caps_lock:
            if _set_caps_lock(True):
                self._caps_lock_managed = True
                atexit.register(self._disable_caps_lock)

        if not pygame.get_init():
            pygame.init()
        pygame.key.set_repeat(400, 35)

        self.quit_requested = False
        self.via = via
        self.on_soft_reset = on_soft_reset
        self.on_hard_reset = on_hard_reset
        self.on_load_rom = on_load_rom
        self.on_speed_change = on_speed_change
        self.on_single_step = on_single_step
        self.on_setting_changed = on_setting_changed
        self.on_nmi = on_nmi
        self._rom_path = rom_path

        self._rx_queue = collections.deque()
        self._paste_queue = collections.deque()
        self._paste_next_t = 0.0
        self._paste_line_delay_s = 0.035  # 35 ms after CR so 6502 finishes line before next arrives
        self._last_poll = 0.0
        self._min_poll_s = 0.004  # Cap SDL event polling to <= 250 Hz
        self._mouse_win_id = None
        self._focus_win_id = None
        # Active borderless window drag state: (Window, setting_key, off_x, off_y, uses_global)
        self._drag = None
        # Active borderless VIC window resize state:
        #   (edges, start_gx, start_gy, orig_x, orig_y, orig_w, orig_h)
        self._resize = None
        self._active_cursor = None
        self._last_vic_border_click = 0.0
        self._last_serial_pos = None
        self._suppress_serial_follow = False
        self._event_watch_cb = None
        self._pending_serial_pos = None
        self._pending_serial_pos_t = 0.0
        self._last_saved_serial_pos = None

        # Virtual Atari/C64 Joystick on VIA Port A (PA0-PA4 active-low)
        self._joysticks = {}
        self._last_joy_mask = 0x1F
        self._init_joysticks()

        # Pick clean window positions that fit the desktop (multi-monitor aware on Windows)
        desk_w, desk_h = 1920, 1080
        try:
            sizes = pygame.display.get_desktop_sizes()
            if sizes:
                desk_w, desk_h = sizes[0]
        except Exception:
            pass
        self._desk_w = int(desk_w)
        self._desk_h = int(desk_h)

        v_min_x, v_min_y, v_max_x, v_max_y = 0, 0, desk_w, desk_h
        if sys.platform == "win32":
            try:
                import ctypes

                u32 = ctypes.windll.user32
                vx = int(u32.GetSystemMetrics(76))  # SM_XVIRTUALSCREEN
                vy = int(u32.GetSystemMetrics(77))  # SM_YVIRTUALSCREEN
                vw = int(u32.GetSystemMetrics(78))  # SM_CXVIRTUALSCREEN
                vh = int(u32.GetSystemMetrics(79))  # SM_CYVIRTUALSCREEN
                if vw > 0 and vh > 0:
                    v_min_x, v_min_y = vx, vy
                    v_max_x, v_max_y = vx + vw, vy + vh
            except Exception:
                pass

        # Auto-fit VIC scale if 2x + console would overflow smaller screens
        if enable_vic_window and vic_scale >= 2 and desk_w < 1680:
            vic_scale = 1

        def _clamp_pos(p, fallback):
            if isinstance(p, (list, tuple)) and len(p) == 2:
                try:
                    px, py = int(p[0]), int(p[1])
                    if px <= -10000 or py <= -10000:
                        return fallback
                    x = max(v_min_x - 200, min(v_max_x - 60, px))
                    y = max(v_min_y, min(v_max_y - 40, py))
                    return (x, y)
                except Exception:
                    pass
            return fallback

        default_vic_pos = (32, 48)
        init_vic_pos = _clamp_pos(vic_pos, default_vic_pos)
        init_vic_size = None
        if isinstance(vic_size, (list, tuple)) and len(vic_size) == 2:
            try:
                sw = max(328, min(max(1280, v_max_x - v_min_x), int(vic_size[0])))
                sh = max(208, min(max(960, v_max_y - v_min_y), int(vic_size[1])))
                init_vic_size = (sw, sh)
            except Exception:
                init_vic_size = None
        self.vic_backend = None
        if enable_vic_window and vic_palette is not None:
            self.vic_backend = PygameVICBackend(
                palette_rgb=vic_palette,
                scale=vic_scale,
                size=init_vic_size,
                border_px=vic_border_px,
                integer_scale=vic_integer_scale,
                position=init_vic_pos,
            )
            vic_w, vic_h = self.vic_backend.window.size
            serial_x = min(default_vic_pos[0] + vic_w + 20, max(32, desk_w - 760))
            default_serial_pos = (serial_x, default_vic_pos[1])
            # Borderless VIC + borderless LCD sit snugly stacked with an 8px gap
            default_lcd_y = min(init_vic_pos[1] + vic_h + 8, max(64, desk_h - 150))
            default_lcd_pos = (init_vic_pos[0], default_lcd_y)
        else:
            default_serial_pos = (80, 48)
            default_lcd_pos = (80, 560)

        init_serial_pos = _clamp_pos(serial_pos, default_serial_pos)
        init_lcd_pos = _clamp_pos(lcd_pos, default_lcd_pos)

        rom_label = os.path.basename(rom_path) if rom_path else ""
        self.serial_console = PygameSerialConsole(
            cols=serial_cols,
            rows=serial_rows,
            font_size=serial_font_size,
            position=init_serial_pos,
            rom_label=rom_label,
            cpu_speed_hz=cpu_speed_hz,
            speed_presets_hz=speed_presets_hz,
            on_menu_action=self._handle_serial_menu_action,
            get_view_state=self._get_view_state,
        )
        try:
            self._last_saved_serial_pos = list(self.serial_console.window.position)
            self._last_serial_pos = tuple(int(v) for v in self.serial_console.window.position)
        except Exception:
            self._last_saved_serial_pos = list(init_serial_pos)
            self._last_serial_pos = (int(init_serial_pos[0]), int(init_serial_pos[1]))

        self.lcd_window = None
        if enable_lcd_window and lcd is not None:
            from .lcd_window import PygameLCDWindow

            self.lcd_window = PygameLCDWindow(
                lcd=lcd,
                size_preset=lcd_size,
                color_name=lcd_color,
                collapsed=lcd_collapsed,
                position=init_lcd_pos,
                on_setting_changed=on_setting_changed,
                on_size_changed=self._on_lcd_size_changed,
            )

        # Position 4th borderless LED window snugly below LCD (or beside LCD if space is tight)
        if self.lcd_window is not None:
            lx, ly = self.lcd_window.window.position
            lw, lh = self.lcd_window.window.size
            if ly + lh + 122 <= desk_h:
                default_led_pos = (lx, ly + lh + 8)
            else:
                default_led_pos = (min(lx + lw + 8, max(32, desk_w - 310)), ly)
        elif self.vic_backend is not None:
            _vw, _vh = self.vic_backend.window.size
            default_led_pos = (init_vic_pos[0], min(init_vic_pos[1] + _vh + 8, max(64, desk_h - 130)))
        else:
            default_led_pos = (80, 560)
        init_led_pos = _clamp_pos(led_pos, default_led_pos)

        self.led_window = None
        if enable_led_window and via is not None:
            from .led_window import PygameLEDWindow

            led_target_h = self.lcd_window.expanded_height() if self.lcd_window is not None else None
            self.led_window = PygameLEDWindow(
                via=via,
                port_mode=led_port,
                color_name=led_color,
                collapsed=led_collapsed,
                position=init_led_pos,
                target_height=led_target_h,
                on_setting_changed=on_setting_changed,
            )

        self.always_on_top = bool(always_on_top)

        # Match Serial Console height to Screen + LED/LCD height so they form a clean unified height
        self._sync_console_height()

        # If no custom window positions have been saved yet, snap into the unified centered default layout
        if vic_pos is None and serial_pos is None and lcd_pos is None and led_pos is None:
            self.reset_layout_defaults(save=False)

        # Apply persisted View -> Screen / LCD / LEDs visibility states
        if self.vic_backend is not None and not screen_visible:
            self.vic_backend.set_visible(False)
        if self.lcd_window is not None and not lcd_visible:
            self.lcd_window.set_visible(False)
        if self.led_window is not None and not leds_visible:
            self.led_window.set_visible(False)

        if self.always_on_top:
            self._apply_always_on_top()

        # Sync baseline console position & install live SDL2 move watcher so companion windows follow smoothly
        try:
            px, py = self.serial_console.window.position
            if px > -10000 and py > -10000:
                self._last_serial_pos = (int(px), int(py))
        except Exception:
            pass
        self._install_console_move_watch()

        # Bring Serial Console window to focus cleanly
        try:
            self.serial_console.window.focus()
        except Exception:
            pass

    def _companion_windows(self):
        """Return list of (Window, setting_key) for all non-console windows."""
        items = []
        if self.vic_backend is not None and not self.vic_backend._closed:
            items.append((self.vic_backend.window, "vic_pos"))
        if self.lcd_window is not None and not self.lcd_window._closed:
            items.append((self.lcd_window.window, "lcd_pos"))
        if self.led_window is not None and not self.led_window._closed:
            items.append((self.led_window.window, "led_pos"))
        return items

    def _apply_serial_move_delta(self, new_x, new_y):
        """Move VIC, LCD, and LED windows by the exact (dx, dy) the Serial Console moved."""
        if self._suppress_serial_follow:
            return False
        nx, ny = int(new_x), int(new_y)
        if nx <= -10000 or ny <= -10000:
            return False
        if self._last_serial_pos is None:
            self._last_serial_pos = (nx, ny)
            return False
        dx = nx - self._last_serial_pos[0]
        dy = ny - self._last_serial_pos[1]
        if dx == 0 and dy == 0:
            return False
        self._last_serial_pos = (nx, ny)
        for win, _key in self._companion_windows():
            try:
                wx, wy = win.position
                if wx > -10000 and wy > -10000:
                    win.position = (int(wx) + dx, int(wy) + dy)
            except Exception:
                pass
        self._pending_serial_pos = [nx, ny]
        self._pending_serial_pos_t = time.monotonic()
        return True

    def _install_console_move_watch(self):
        """
        Disabled: registering a Python ctypes CFUNCTYPE via SDL_AddEventWatch
        runs inside Win32 WndProc / SDL_PushEvent on every keypress and mouse move,
        which can deadlock or corrupt SDL2 on Windows. Console movement is tracked
        safely on the main thread in poll_events().
        """
        self._event_watch_cb = None

    def _remove_console_move_watch(self):
        self._event_watch_cb = None

    def _sync_console_height(self):
        """Make Serial Console outer height match Screen + LCD/LED height flush (0 px gap)."""
        screen_h = self.vic_backend.window.size[1] if self.vic_backend is not None else 0
        lcd_h = self.lcd_window.expanded_height() if self.lcd_window is not None else 0
        led_h = self.led_window.window.size[1] if (self.led_window is not None and not self.led_window.collapsed) else 0
        bottom_h = max(lcd_h, led_h)
        if screen_h <= 0:
            return
        total_h = screen_h + bottom_h
        top_in, _left_in, bot_in, _right_in = _get_window_visible_insets(self.serial_console.window)
        target_client_h = max(320, total_h - top_in - bot_in)
        self.serial_console.set_target_height(target_client_h)

    def reset_layout_defaults(self, save=True):
        """
        Reset all 4 emulator windows into one flush, gapless centered workstation
        on whichever monitor the Serial Console currently occupies (excluding taskbar):
          X = desk_x + (desk_w - (console_outer_w + screen_w)) // 2
          Y = desk_y + (desk_h - (screen_h + lcd_h)) // 2
          Console outer top-left = (X, Y), outer height = screen_h + lcd_h
          Screen top-left        = (X + console_outer_w, Y)
          LED top-left           = (X + console_outer_w, Y + screen_h)
          LCD top-right          = (X + console_outer_w + screen_w, Y + screen_h)
        """
        desk_x, desk_y, desk_w, desk_h = _get_window_display_usable_bounds(
            self.serial_console.window, self._desk_w, self._desk_h
        )

        # 1. Ensure LCD & LED are visible and uncollapsed, with matched heights
        if self.lcd_window is not None:
            self.lcd_window.set_visible(True)
            self.lcd_window.set_collapsed(False)
            lcd_w, lcd_h = self.lcd_window.window.size
        else:
            lcd_w, lcd_h = 0, 0

        if self.led_window is not None:
            self.led_window.set_visible(True)
            self.led_window.set_collapsed(False)
            if lcd_h > 0:
                self.led_window.set_target_height(lcd_h)
            led_w, led_h = self.led_window.window.size
        else:
            led_w, led_h = 0, 0

        bottom_h = max(lcd_h, led_h)
        top_in, left_in, bot_in, right_in = _get_window_visible_insets(self.serial_console.window)
        con_outer_w = self.serial_console.native_w + left_in + right_in

        # 2. Reset VIC Screen border (16 px), smooth aspect-locked expand, and width = led_w + lcd_w (0 px gap!)
        if self.vic_backend is not None:
            self.vic_backend.set_visible(True)
            self.vic_backend.integer_scale = False
            self.vic_backend.border_px = 16
            if led_w > 0 and lcd_w > 0:
                target_sw = led_w + lcd_w
            else:
                target_sw = 640 + self.vic_backend.border_px * 2
            max_sw = max(352, desk_w - con_outer_w)
            target_sw = min(target_sw, max_sw)
            screen_w, screen_h = self.vic_backend.set_width_aspect_locked(target_sw)
        else:
            screen_w, screen_h = 0, 0

        # 3. Make Serial Console taller to match exact Screen + LCD/LED height (0 px gap!)
        total_h = (screen_h + bottom_h) if screen_h > 0 else (self.serial_console.native_h + top_in + bot_in)
        target_con_client_h = max(320, total_h - top_in - bot_in)
        self.serial_console.set_target_height(target_con_client_h)
        con_outer_h = self.serial_console.native_h + top_in + bot_in

        # 4. Centered workstation origin (X, Y) on current monitor's usable work area
        total_w = con_outer_w + screen_w
        X = desk_x + max(0, (desk_w - total_w) // 2)
        Y = desk_y + max(0, (desk_h - max(con_outer_h, total_h)) // 2)

        # 5. Place all 4 windows edge-to-edge (0 px gap) so they form 1 seamless window
        con_pos = (int(X + left_in), int(Y + top_in))
        self._suppress_serial_follow = True
        try:
            self.serial_console.window.position = con_pos
            self._last_serial_pos = con_pos
        finally:
            self._suppress_serial_follow = False
        self._last_saved_serial_pos = list(con_pos)
        self._pending_serial_pos = None

        right_x = int(X + con_outer_w)
        if self.vic_backend is not None:
            self.vic_backend.window.position = (right_x, int(Y))
            if self.always_on_top:
                _set_window_always_on_top(self.vic_backend.window, True)
            self.vic_backend.present()

        bottom_y = int(Y + screen_h)
        if self.led_window is not None:
            self.led_window.window.position = (right_x, bottom_y)
            if self.always_on_top:
                _set_window_always_on_top(self.led_window.window, True)
            self.led_window.present()

        if self.lcd_window is not None:
            lcd_x = int(right_x + screen_w - lcd_w) if screen_w > 0 else right_x
            if self.led_window is not None:
                lcd_x = max(right_x + led_w, lcd_x)
            self.lcd_window.window.position = (lcd_x, bottom_y)
            if self.always_on_top:
                _set_window_always_on_top(self.lcd_window.window, True)
            self.lcd_window.present()

        self.serial_console.present()

        # 6. Persist reset defaults cleanly
        if save and self.on_setting_changed is not None:
            self.on_setting_changed("serial_pos", list(con_pos))
            if self.vic_backend is not None:
                self.on_setting_changed("view_screen", True)
                self.on_setting_changed("vic_border_px", self.vic_backend.border_px)
                self.on_setting_changed("vic_integer_scale", self.vic_backend.integer_scale)
                self.on_setting_changed("vic_size", list(self.vic_backend.window.size))
                self.on_setting_changed("vic_pos", list(self.vic_backend.window.position))
            if self.lcd_window is not None:
                self.on_setting_changed("view_lcd", True)
                self.on_setting_changed("lcd_collapsed", False)
                self.on_setting_changed("lcd_pos", list(self.lcd_window.window.position))
            if self.led_window is not None:
                self.on_setting_changed("view_leds", True)
                self.on_setting_changed("led_collapsed", False)
                self.on_setting_changed("led_pos", list(self.led_window.window.position))

    def _on_lcd_size_changed(self, new_height):
        if self.led_window is not None:
            self.led_window.set_target_height(new_height)
        self._sync_console_height()

    def _all_windows(self):
        wins = [self.serial_console.window]
        if self.vic_backend is not None:
            wins.append(self.vic_backend.window)
        if self.lcd_window is not None:
            wins.append(self.lcd_window.window)
        if self.led_window is not None:
            wins.append(self.led_window.window)
        return wins

    def _apply_always_on_top(self):
        for win in self._all_windows():
            _set_window_always_on_top(win, self.always_on_top)

    def set_always_on_top(self, enabled):
        self.always_on_top = bool(enabled)
        self._apply_always_on_top()

    def _get_view_state(self):
        screen_on = (self.vic_backend is not None and self.vic_backend.visible)
        lcd_on = (self.lcd_window is not None and self.lcd_window.visible)
        leds_on = (self.led_window is not None and self.led_window.visible)
        int_scale = (self.vic_backend.integer_scale if self.vic_backend is not None else True)
        border_px = (self.vic_backend.border_px if self.vic_backend is not None else 16)
        return screen_on, lcd_on, leds_on, self.always_on_top, int_scale, border_px

    def _handle_serial_menu_action(self, action):
        if action == "soft_reset":
            self._paste_queue.clear()
            if self.on_soft_reset is not None:
                self.on_soft_reset()
        elif action == "hard_reset":
            self._paste_queue.clear()
            if self.on_hard_reset is not None:
                self.on_hard_reset()
        elif action == "toggle_screen":
            if self.vic_backend is not None:
                self.vic_backend.set_visible(not self.vic_backend.visible)
                if self.vic_backend.visible and self.always_on_top:
                    _set_window_always_on_top(self.vic_backend.window, True)
                if self.on_setting_changed is not None:
                    self.on_setting_changed("view_screen", self.vic_backend.visible)
        elif action == "toggle_lcd":
            if self.lcd_window is not None:
                self.lcd_window.set_visible(not self.lcd_window.visible)
                if self.lcd_window.visible and self.always_on_top:
                    _set_window_always_on_top(self.lcd_window.window, True)
                if self.on_setting_changed is not None:
                    self.on_setting_changed("view_lcd", self.lcd_window.visible)
        elif action == "toggle_leds":
            if self.led_window is not None:
                self.led_window.set_visible(not self.led_window.visible)
                if self.led_window.visible and self.always_on_top:
                    _set_window_always_on_top(self.led_window.window, True)
                if self.on_setting_changed is not None:
                    self.on_setting_changed("view_leds", self.led_window.visible)
        elif action == "toggle_always_on_top":
            self.set_always_on_top(not self.always_on_top)
            if self.on_setting_changed is not None:
                self.on_setting_changed("view_always_on_top", self.always_on_top)
        elif action == "toggle_vic_integer_scale":
            if self.vic_backend is not None:
                self.vic_backend.set_integer_scale(not self.vic_backend.integer_scale)
                if self.on_setting_changed is not None:
                    self.on_setting_changed("vic_integer_scale", self.vic_backend.integer_scale)
                    try:
                        self.on_setting_changed("vic_size", list(self.vic_backend.window.size))
                    except Exception:
                        pass
        elif action == "cycle_vic_border":
            if self.vic_backend is not None:
                presets = self.vic_backend.BORDER_PRESETS
                cur = self.vic_backend.border_px
                nxt = presets[0]
                for i, v in enumerate(presets):
                    if v == cur:
                        nxt = presets[(i + 1) % len(presets)]
                        break
                self.vic_backend.set_border_px(nxt)
                if self.on_setting_changed is not None:
                    self.on_setting_changed("vic_border_px", self.vic_backend.border_px)
                    try:
                        self.on_setting_changed("vic_size", list(self.vic_backend.window.size))
                    except Exception:
                        pass
        elif action == "snap_vic_size":
            if self.vic_backend is not None:
                new_sz = self.vic_backend.snap_window_to_playfield()
                if self.on_setting_changed is not None:
                    self.on_setting_changed("vic_size", new_sz)
        elif action == "reset_defaults":
            self.reset_layout_defaults(save=True)
        elif action.startswith("speed:"):
            try:
                hz = int(action.split(":", 1)[1])
            except ValueError:
                return
            self.serial_console.set_cpu_speed_hz(hz)
            if self.on_setting_changed is not None:
                self.on_setting_changed("cpu_speed_hz", hz)
            if self.on_speed_change is not None:
                self.on_speed_change(hz)
        elif action == "cpu_step":
            if self.on_single_step is not None:
                self.on_single_step()
        elif action == "load_rom":
            path = _browse_rom_file(self._rom_path)
            if path and self.on_load_rom is not None:
                self._rom_path = path
                self.serial_console.set_rom_label(os.path.basename(path))
                self.on_load_rom(path)
            try:
                self.serial_console.window.focus()
            except Exception:
                pass

    def set_rom_path(self, path):
        self._rom_path = path
        self.serial_console.set_rom_label(os.path.basename(path) if path else "")

    @property
    def connected(self):
        return not self.quit_requested

    @property
    def in_waiting(self):
        self.poll_events(force=False)
        self._pump_paste()
        return len(self._rx_queue)

    def read(self, count=1):
        """Read up to `count` pending keyboard bytes for the emulated ACIA."""
        self.poll_events(force=False)
        self._pump_paste()
        out = bytearray()
        while self._rx_queue and len(out) < count:
            out.append(self._rx_queue.popleft())
        return bytes(out)

    def write(self, data):
        """Forward ACIA TX bytes to the second Pygame Serial Console window."""
        return self.serial_console.write(data)

    def _enqueue_bytes(self, data):
        for b in data:
            self._rx_queue.append(b & 0xFF)

    def _init_joysticks(self):
        """Initialize SDL2/Pygame gamepads for VIA Port A virtual joystick."""
        try:
            if not pygame.joystick.get_init():
                pygame.joystick.init()
            for idx in range(pygame.joystick.get_count()):
                joy = pygame.joystick.Joystick(idx)
                joy.init()
                self._joysticks[joy.get_instance_id()] = joy
                print(f"[JOY] Connected gamepad: {joy.get_name()}")
        except Exception:
            pass

    def _compute_joystick_mask(self, pressed_keys=None, mods=None):
        """
        Compute active-low 5-bit VIA Port A joystick mask (1=released, 0=pressed):
          bit 0 (0x01): UP    (N) — Gamepad Up, Up Arrow, W, P
          bit 1 (0x02): DOWN  (S) — Gamepad Down, Down Arrow, S, L
          bit 2 (0x04): LEFT  (W) — Gamepad Left, Left Arrow, A, Z
          bit 3 (0x08): RIGHT (E) — Gamepad Right, Right Arrow, D, X
          bit 4 (0x10): FIRE      — Gamepad Button 0-3, Space
        """
        mask = 0x1F

        # 1. Real USB Gamepads / Joysticks
        deadzone = 0.35
        for joy in list(self._joysticks.values()):
            try:
                if joy.get_numhats() > 0:
                    hx, hy = joy.get_hat(0)
                    if hy > 0:
                        mask &= ~0x01
                    elif hy < 0:
                        mask &= ~0x02
                    if hx < 0:
                        mask &= ~0x04
                    elif hx > 0:
                        mask &= ~0x08
                if joy.get_numaxes() >= 2:
                    ax = joy.get_axis(0)
                    ay = joy.get_axis(1)
                    if ay < -deadzone:
                        mask &= ~0x01
                    elif ay > deadzone:
                        mask &= ~0x02
                    if ax < -deadzone:
                        mask &= ~0x04
                    elif ax > deadzone:
                        mask &= ~0x08
                nbtn = min(joy.get_numbuttons(), 8)
                for b in range(nbtn):
                    if joy.get_button(b):
                        mask &= ~0x10
                        break
            except Exception:
                pass

        # 2. Keyboard held state (Arrows+Space, WASD+Space, ZX/PL+Space)
        try:
            if mods is None:
                mods = pygame.key.get_mods()
            # Ignore keyboard when Ctrl or Alt held (e.g. Ctrl+V paste)
            if not (mods & (pygame.KMOD_CTRL | pygame.KMOD_ALT)):
                keys = pressed_keys if pressed_keys is not None else pygame.key.get_pressed()
                if keys[pygame.K_UP] or keys[pygame.K_w] or keys[pygame.K_p]:
                    mask &= ~0x01
                if keys[pygame.K_DOWN] or keys[pygame.K_s] or keys[pygame.K_l]:
                    mask &= ~0x02
                if keys[pygame.K_LEFT] or keys[pygame.K_a] or keys[pygame.K_z]:
                    mask &= ~0x04
                if keys[pygame.K_RIGHT] or keys[pygame.K_d] or keys[pygame.K_x]:
                    mask &= ~0x08
                if keys[pygame.K_SPACE]:
                    mask &= ~0x10
        except Exception:
            pass

        return mask

    def _update_joystick(self):
        if self.via is None:
            return
        mask = self._compute_joystick_mask()
        if mask != self._last_joy_mask:
            self._last_joy_mask = mask
            self.via.set_joystick(mask)

    def _pump_paste(self):
        """Release pasted text one line at a time with a brief pause after CR."""
        if not self._paste_queue:
            return
        now = time.monotonic()
        if now < self._paste_next_t:
            return
        while self._paste_queue:
            b = self._paste_queue.popleft()
            self._rx_queue.append(b)
            if b == 0x0D:
                self._paste_next_t = now + self._paste_line_delay_s
                break

    def _paste_text(self, text):
        """Queue plain text to be typed line-by-line into ACIA RX."""
        if not text:
            return 0
        # Strip UTF-8 BOM if present and normalize CRLF / LF to CR (0x0D)
        if text.startswith("\ufeff"):
            text = text[1:]
        text = text.replace("\r\n", "\r").replace("\n", "\r")
        added = 0
        for ch in text:
            code = ord(ch)
            if code == 0x0D or code == 0x09 or 0x20 <= code <= 0x7E:
                self._paste_queue.append(code)
                added += 1
        if added:
            self._paste_next_t = 0.0
            self._pump_paste()
        return added

    def _paste_clipboard(self):
        self._paste_text(_get_clipboard_text())

    def _paste_text_file(self, path):
        """Read a dropped .txt or .mon file and type its contents into ACIA RX."""
        if not path or not isinstance(path, str):
            return False
        if os.path.splitext(path)[1].lower() not in (".txt", ".mon"):
            print("[DROP] Ignored file (expected .txt or .mon):", os.path.basename(path))
            return False
        if not os.path.isfile(path):
            return False
        try:
            max_bytes = 256 * 1024
            with open(path, "rb") as f:
                raw = f.read(max_bytes + 1)
            if len(raw) > max_bytes:
                print(
                    "[DROP] File too large to type (max 256 KB):",
                    os.path.basename(path),
                )
                return False
            text = raw.decode("utf-8", errors="replace")
        except Exception as e:
            print("[DROP] Could not read file:", e)
            return False
        added = self._paste_text(text)
        print(f"[DROP] Typing {os.path.basename(path)} ({added} chars)...")
        return added > 0

    def _handle_keydown(self, event):
        key = event.key
        mods = event.mod

        # Ignore bare modifier keys (CTRL, SHIFT, ALT, GUI, Caps/Num/Scroll Lock)
        if key in (
            pygame.K_LCTRL,
            pygame.K_RCTRL,
            pygame.K_LSHIFT,
            pygame.K_RSHIFT,
            pygame.K_LALT,
            pygame.K_RALT,
            pygame.K_LGUI,
            pygame.K_RGUI,
            pygame.K_CAPSLOCK,
            pygame.K_NUMLOCK,
            pygame.K_SCROLLLOCK,
            pygame.K_MODE,
        ):
            return

        # Emulator control hotkeys
        if key == pygame.K_F5:
            self._paste_queue.clear()
            if self.on_soft_reset is not None:
                self.on_soft_reset()
            return
        if key == pygame.K_F6:
            self._paste_queue.clear()
            if self.on_hard_reset is not None:
                self.on_hard_reset()
            return
        if key == pygame.K_F9:
            if self.on_nmi is not None:
                self.on_nmi()
            return

        # Clipboard paste: Ctrl+V or Shift+Insert
        if (mods & pygame.KMOD_CTRL) and key == pygame.K_v:
            self._paste_clipboard()
            return
        if (mods & pygame.KMOD_SHIFT) and key == pygame.K_INSERT:
            self._paste_clipboard()
            return

        # Standard terminal keys -> ACIA RX
        if key in (pygame.K_RETURN, pygame.K_KP_ENTER):
            self._enqueue_bytes(b"\r")
            return
        if key == pygame.K_BACKSPACE:
            self._enqueue_bytes(b"\x08")
            return
        if key == pygame.K_DELETE:
            self._enqueue_bytes(b"\x7f")
            return
        if key == pygame.K_TAB:
            self._enqueue_bytes(b"\t")
            return
        if key == pygame.K_ESCAPE:
            self._enqueue_bytes(b"\x1b")
            return

        # VT100 arrow keys
        if key == pygame.K_UP:
            self._enqueue_bytes(b"\x1b[A")
            return
        if key == pygame.K_DOWN:
            self._enqueue_bytes(b"\x1b[B")
            return
        if key == pygame.K_RIGHT:
            self._enqueue_bytes(b"\x1b[C")
            return
        if key == pygame.K_LEFT:
            self._enqueue_bytes(b"\x1b[D")
            return

        # Ctrl+A .. Ctrl+Z -> 0x01 .. 0x1A (e.g. Ctrl+C = 0x03 BREAK in BASIC)
        if (mods & pygame.KMOD_CTRL) and pygame.K_a <= key <= pygame.K_z:
            self._enqueue_bytes(bytes((key - pygame.K_a + 1,)))
            return

        # Printable ASCII from Pygame unicode translation (handles Shift/CapsLock/symbols)
        uni = getattr(event, "unicode", "")
        if uni and len(uni) == 1:
            code = ord(uni)
            if 0x20 <= code <= 0x7E:
                self._enqueue_bytes(bytes((code,)))

    def _set_cursor_for_edges(self, edges):
        if edges in ("l", "r"):
            cur = pygame.SYSTEM_CURSOR_SIZEWE
        elif edges in ("t", "b"):
            cur = pygame.SYSTEM_CURSOR_SIZENS
        elif edges in ("tl", "br"):
            cur = pygame.SYSTEM_CURSOR_SIZENWSE
        elif edges in ("tr", "bl"):
            cur = pygame.SYSTEM_CURSOR_SIZENESW
        else:
            cur = pygame.SYSTEM_CURSOR_ARROW
        if cur != self._active_cursor:
            self._active_cursor = cur
            try:
                pygame.mouse.set_cursor(cur)
            except Exception:
                pass

    def _start_vic_resize(self, edges, local_pos):
        if self.vic_backend is None:
            return
        win = self.vic_backend.window
        wx, wy = win.position
        ww, wh = win.size
        gpos = _get_global_cursor_pos()
        if gpos is not None:
            self._resize = (edges, gpos[0], gpos[1], wx, wy, ww, wh, True)
        else:
            self._resize = (edges, wx + local_pos[0], wy + local_pos[1], wx, wy, ww, wh, False)
        self._set_cursor_for_edges(edges)

    def _update_vic_resize(self, local_pos=None):
        if self._resize is None or self.vic_backend is None:
            return
        edges, sgx, sgy, ox, oy, ow, oh, uses_global = self._resize
        if uses_global:
            btn_down = _is_left_mouse_down()
            if btn_down is False:
                self._end_vic_resize()
                return
            gpos = _get_global_cursor_pos()
            if gpos is None:
                return
            gx, gy = gpos
        else:
            if local_pos is None:
                return
            wx, wy = self.vic_backend.window.position
            gx, gy = wx + local_pos[0], wy + local_pos[1]

        dx = gx - sgx
        dy = gy - sgy
        nx, ny, nw, nh = self.vic_backend.compute_aspect_resize(
            edges, ox, oy, ow, oh, dx, dy
        )

        win = self.vic_backend.window
        changed = False
        if (nx, ny) != tuple(win.position):
            win.position = (nx, ny)
            changed = True
        if (nw, nh) != tuple(win.size):
            win.size = (nw, nh)
            changed = True
        if changed:
            self.vic_backend.present()

    def _end_vic_resize(self):
        if self._resize is None:
            return
        self._resize = None
        self._set_cursor_for_edges("")
        if self.vic_backend is not None:
            self.vic_backend.present()
            if self.on_setting_changed is not None:
                try:
                    self.on_setting_changed("vic_size", list(self.vic_backend.window.size))
                    self.on_setting_changed("vic_pos", list(self.vic_backend.window.position))
                except Exception:
                    pass

    def _start_drag(self, win, setting_key, local_pos):
        gpos = _get_global_cursor_pos()
        wx, wy = win.position
        if gpos is not None:
            self._drag = (win, setting_key, gpos[0] - wx, gpos[1] - wy, True)
        else:
            self._drag = (win, setting_key, local_pos[0], local_pos[1], False)

    def _update_drag(self, local_pos=None):
        if self._drag is None:
            return
        win, setting_key, off_x, off_y, uses_global = self._drag
        if uses_global:
            btn_down = _is_left_mouse_down()
            if btn_down is False:
                self._end_drag()
                return
            gpos = _get_global_cursor_pos()
            if gpos is not None:
                nx, ny = gpos[0] - off_x, gpos[1] - off_y
                if tuple(win.position) != (nx, ny):
                    win.position = (nx, ny)
        elif local_pos is not None:
            wx, wy = win.position
            nx, ny = wx + local_pos[0] - off_x, wy + local_pos[1] - off_y
            if (nx, ny) != (wx, wy):
                win.position = (nx, ny)

    def _end_drag(self):
        if self._drag is None:
            return
        win, setting_key, _ox, _oy, _ug = self._drag
        self._drag = None
        if self.on_setting_changed is not None:
            try:
                self.on_setting_changed(setting_key, list(win.position))
            except Exception:
                pass

    def poll_events(self, force=False):
        """Pump Pygame events for all windows and translate keyboard/mouse input."""
        if self.quit_requested:
            return False

        now = time.monotonic()
        if not force and (now - self._last_poll) < self._min_poll_s:
            return True
        self._last_poll = now

        vic_win_id = self.vic_backend.window.id if self.vic_backend is not None else None
        ser_win_id = self.serial_console.window.id
        lcd_win_id = self.lcd_window.window.id if self.lcd_window is not None else None
        led_win_id = self.led_window.window.id if self.led_window is not None else None

        for event in pygame.event.get():
            etype = event.type
            if etype == pygame.QUIT:
                self.quit_requested = True
                break
            elif etype == pygame.WINDOWCLOSE:
                self.quit_requested = True
                break
            elif etype == pygame.WINDOWENTER:
                win = getattr(event, "window", None)
                if win is not None:
                    self._mouse_win_id = win.id
            elif etype == pygame.WINDOWLEAVE:
                win = getattr(event, "window", None)
                if win is not None and win.id == self._mouse_win_id:
                    self._mouse_win_id = None
                if win is not None and win.id == vic_win_id and self._resize is None:
                    self._set_cursor_for_edges("")
                    if self.vic_backend is not None:
                        self.vic_backend.set_hover_resize(False)
            elif etype == pygame.WINDOWFOCUSGAINED:
                win = getattr(event, "window", None)
                if win is not None:
                    self._focus_win_id = win.id
            elif etype == pygame.KEYDOWN:
                self._handle_keydown(event)
            elif etype == pygame.DROPFILE:
                win = getattr(event, "window", None)
                wid = win.id if win is not None else None
                if wid is None or wid in (ser_win_id, vic_win_id):
                    self._paste_text_file(getattr(event, "file", None))
            elif etype == pygame.JOYDEVICEADDED:
                try:
                    joy = pygame.joystick.Joystick(event.device_index)
                    joy.init()
                    self._joysticks[joy.get_instance_id()] = joy
                    print(f"[JOY] Connected gamepad: {joy.get_name()}")
                except Exception:
                    pass
            elif etype == pygame.JOYDEVICEREMOVED:
                self._joysticks.pop(getattr(event, "instance_id", None), None)
            elif etype == pygame.MOUSEMOTION:
                if self._resize is not None:
                    self._update_vic_resize(event.pos)
                elif self._drag is not None:
                    self._update_drag(event.pos)
                else:
                    win = getattr(event, "window", None)
                    wid = win.id if win is not None else (self._mouse_win_id or self._focus_win_id)
                    if wid == ser_win_id:
                        self.serial_console.handle_mouse_motion(event.pos)
                        self._set_cursor_for_edges("")
                    elif self.lcd_window is not None and wid == lcd_win_id:
                        self.lcd_window.handle_mouse_motion(event.pos)
                        self._set_cursor_for_edges("")
                    elif self.led_window is not None and wid == led_win_id:
                        self.led_window.handle_mouse_motion(event.pos)
                        self._set_cursor_for_edges("")
                    elif self.vic_backend is not None and wid == vic_win_id:
                        edges = self.vic_backend.hit_test_resize(event.pos)
                        self._set_cursor_for_edges(edges)
                        self.vic_backend.set_hover_resize(bool(edges))
            elif etype == pygame.MOUSEBUTTONDOWN:
                win = getattr(event, "window", None)
                wid = win.id if win is not None else (self._mouse_win_id or self._focus_win_id)
                if wid == ser_win_id:
                    self.serial_console.handle_mouse_down(event.pos, event.button)
                elif self.lcd_window is not None and wid == lcd_win_id:
                    handled = self.lcd_window.handle_mouse_down(event.pos, event.button)
                    if not handled and event.button == 1:
                        self._start_drag(self.lcd_window.window, "lcd_pos", event.pos)
                elif self.led_window is not None and wid == led_win_id:
                    handled = self.led_window.handle_mouse_down(event.pos, event.button)
                    if not handled and event.button == 1:
                        self._start_drag(self.led_window.window, "led_pos", event.pos)
                elif self.vic_backend is not None and wid == vic_win_id and event.button == 1:
                    edges = self.vic_backend.hit_test_resize(event.pos)
                    if edges:
                        if (now - self._last_vic_border_click) <= 0.35:
                            self._last_vic_border_click = 0.0
                            new_sz = self.vic_backend.snap_window_to_playfield()
                            if self.on_setting_changed is not None:
                                self.on_setting_changed("vic_size", new_sz)
                        else:
                            self._last_vic_border_click = now
                            self._start_vic_resize(edges, event.pos)
                    else:
                        self._start_drag(self.vic_backend.window, "vic_pos", event.pos)
            elif etype == pygame.MOUSEBUTTONUP:
                if event.button == 1:
                    if self._resize is not None:
                        self._end_vic_resize()
                    if self._drag is not None:
                        self._end_drag()
            elif etype == pygame.WINDOWMOVED:
                win = getattr(event, "window", None)
                wid = win.id if win is not None else None
                if wid == ser_win_id:
                    try:
                        px, py = self.serial_console.window.position
                        if px > -10000 and py > -10000:
                            self._apply_serial_move_delta(px, py)
                            self._pending_serial_pos = [int(px), int(py)]
                            self._pending_serial_pos_t = now
                    except Exception:
                        pass
            elif etype in (
                pygame.WINDOWEXPOSED,
                pygame.WINDOWRESIZED,
                pygame.WINDOWSIZECHANGED,
                pygame.WINDOWRESTORED,
            ):
                win = getattr(event, "window", None)
                wid = win.id if win is not None else None
                if wid is None or wid == vic_win_id:
                    if self.vic_backend is not None:
                        self.vic_backend.present()
                if wid is None or wid == ser_win_id:
                    self.serial_console.present()
                if wid is None or wid == lcd_win_id:
                    if self.lcd_window is not None:
                        self.lcd_window.present()
                if wid is None or wid == led_win_id:
                    if self.led_window is not None:
                        self.led_window.present()

        # Keep fast drags/resizes silky-smooth even if cursor momentarily leaves the borderless window
        if self._resize is not None:
            self._update_vic_resize()
        if self._drag is not None:
            self._update_drag()

        # Catch any Serial Console move that bypassed WINDOWMOVED and shift companion windows by (dx, dy)
        if not self.serial_console._closed:
            try:
                px, py = self.serial_console.window.position
                if px > -10000 and py > -10000:
                    self._apply_serial_move_delta(px, py)
            except Exception:
                pass

        # Feed paced clipboard paste lines into ACIA RX
        self._pump_paste()

        # Sync live virtual joystick state (USB gamepad / held keys) to VIA Port A
        self._update_joystick()

        # Persist moved Serial Console + companion window positions shortly after drag settles
        if self._pending_serial_pos is not None and (now - self._pending_serial_pos_t) >= 0.25:
            pos = self._pending_serial_pos
            self._pending_serial_pos = None
            if pos != self._last_saved_serial_pos:
                self._last_saved_serial_pos = pos
                if self.on_setting_changed is not None:
                    self.on_setting_changed("serial_pos", pos)
                    for win, key in self._companion_windows():
                        try:
                            wx, wy = win.position
                            if wx > -10000 and wy > -10000:
                                self.on_setting_changed(key, [int(wx), int(wy)])
                        except Exception:
                            pass

        return not self.quit_requested

    def flush(self, force=False):
        """Flush updates to the Serial Console, HD44780 LCD, and VIA LED windows."""
        self.serial_console.flush(force=force)
        if self.lcd_window is not None:
            self.lcd_window.flush(force=force)
        if self.led_window is not None:
            self.led_window.flush(force=force)

    def _disable_caps_lock(self):
        if self._caps_lock_managed:
            self._caps_lock_managed = False
            _set_caps_lock(False)

    def close(self):
        """Cleanly save window positions, destroy all Pygame windows, and shut down Pygame."""
        self._remove_console_move_watch()
        if self._resize is not None:
            self._end_vic_resize()
        if self._drag is not None:
            self._end_drag()
        if self.on_setting_changed is not None and not self.serial_console._closed:
            try:
                px, py = self.serial_console.window.position
                if px > -10000 and py > -10000:
                    pos = [int(px), int(py)]
                    if pos != self._last_saved_serial_pos or self._pending_serial_pos is not None:
                        self._last_saved_serial_pos = pos
                        self.on_setting_changed("serial_pos", pos)
                        for win, key in self._companion_windows():
                            try:
                                wx, wy = win.position
                                if wx > -10000 and wy > -10000:
                                    self.on_setting_changed(key, [int(wx), int(wy)])
                            except Exception:
                                pass
            except Exception:
                pass
            self._pending_serial_pos = None
        if self.vic_backend is not None:
            self.vic_backend.close()
        if self.lcd_window is not None:
            self.lcd_window.close()
        if self.led_window is not None:
            self.led_window.close()
        self.serial_console.close()
        try:
            if pygame.get_init():
                pygame.quit()
        except Exception:
            pass
        self._disable_caps_lock()
