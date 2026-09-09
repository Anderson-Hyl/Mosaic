#!/usr/bin/env python3
"""Guitar intro + drum loops + close. 1920×1080 36fps."""

from __future__ import annotations

import math
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[4]
ICONS = ROOT / "Design" / "Icons" / "forms-2d" / "png"
OUT = Path(__file__).resolve().parent
MUSIC = Path("/Users/anderson/Downloads/-_Team_Ghost_(mp3.pm).mp3")
SFNS = Path("/System/Library/Fonts/SFNS.ttf")

W, H = 1920, 1080
FPS = 36
FLOOR = (242, 245, 250, 255)
CX, CY = W / 2, H / 2
WIRE = (74, 83, 97, 210)
INK = (30, 36, 43, 255)
MUTE = (98, 108, 122, 255)
ACCENT = (68, 146, 242, 255)
ACCENT_TOP = (168, 214, 255, 255)
ACCENT_MID = (74, 152, 245, 255)
ACCENT_BOT = (40, 118, 226, 255)
GLASS = (255, 255, 255, 255)
SLATE50 = (242, 245, 250, 255)
SLATE100 = (225, 230, 237, 255)
SLATE200 = (197, 204, 214, 255)
SLATE300 = (162, 171, 184, 255)
THICK_FILL = (197, 204, 214, 255)
GRID_MAJOR = (197, 204, 214, 255)
GRID_MINOR = (225, 230, 237, 255)
AMBER = (245, 180, 65, 255)
SUCCESS = (111, 191, 138, 255)
DANGER = (242, 109, 106, 255)

DRUM = 17.34
BAR = 2.35
SHOT2 = 8 * BAR
LOOP2 = 8 * BAR
WAIT_AT = 2 * BAR
KEEP_AT = 4 * BAR
T_ARC = WAIT_AT + 0.32
T_PILL = WAIT_AT + 0.58
T_WAIT_NOTE = WAIT_AT + 1.10
WAIT_PUSH = 1.028
FOLD_AT = 0.0
FOLD_DUR = 2.15
GLANCE_AT = 2.35
BESIDE_AT = KEEP_AT + 4.20
SHOT3 = BESIDE_AT - KEEP_AT
SHOT4_OFFSET = SHOT2 - BESIDE_AT
MRU_AT = 4 * BAR
T_QUESTION = 1.10
T_CHOICE = 3.20
T_BESIDE_NOTE = 4.70
T_HUD_WALK = MRU_AT + 2.35
T_BACK_NOTE = MRU_AT + 3.15
CLOSE_AT = T_BACK_NOTE + 0.95
SHOT4 = CLOSE_AT - SHOT4_OFFSET
SHOT5 = LOOP2 - SHOT4
TOTAL = DRUM + SHOT2 + LOOP2
BESIDE_MORPH = 1.20
T_CLOSE_TYPE = 0.50
T_CLOSE_LINE2 = 1.55
T_CLOSE_LINE3 = 2.70
T_CLOSE_OUT = 5.20
T_CLOSE_GONE = 6.20
T_CLOSE_MARK = 5.60
HUB_TITLE = "Release"

MARK_SIZE = 268
PLATE_W0 = MARK_SIZE * 360 / 512
PLATE_H0 = MARK_SIZE * 352 / 512
RADIUS0 = MARK_SIZE * 52 / 512
SCALE_END = (W * 1.06) / PLATE_W0
TOKEN = 150
INNER_R = 248
OUTER_R = 392

T_MARK = 0.25
T_INNER = 2.80
T_OUTER = 8.05
T_INHALE = 14.95
POP_INNER = 0.44
POP_OUTER = 0.36

T_KICK = 0.70
T_NAME = 0.94
T_TITLE_OUT = 2.16
T_TITLE_GONE = 2.70
T_MODELS = 11.35
POP_MODEL = 0.38
MODEL_R = 458.0
TYPE_CPS = 15.0
TYPE_LINES = [
  (3.50, 7.15, "Your tools. One surface."),
  (8.20, 10.90, "Mosaic holds your work."),
  (11.45, 14.30, "Claude. Codex. Grok."),
]

INNER = [
  ("hub", 0.0, 1.08),
  ("agent", 45.0, 1.0),
  ("waiting", 90.0, 1.18),
  ("git", 135.0, 1.0),
  ("files", 180.0, 1.0),
  ("note", 225.0, 1.0),
  ("shell", 270.0, 1.0),
  ("text", 315.0, 1.16),
]
OUTER = [
  ("glance", 22.5, 1.0),
  ("running", 67.5, 1.0),
  ("window", 112.5, 1.0),
  ("code", 157.5, 1.0),
  ("mru", 202.5, 1.0),
  ("sticky", 247.5, 1.0),
  ("web", 292.5, 1.0),
  ("image", 337.5, 1.0),
]
MODELS = [
  ("agent-claude", 0.0, 0.80),
  ("agent-codex", 120.0, 0.80),
  ("agent-grok", 240.0, 0.80),
]

HUB = (560.0, 540.0, 300.0)
AGENT = (1120.0, 250.0, 360.0)
GIT = (1210.0, 540.0, 380.0)
SHELL = (1100.0, 830.0, 360.0)
MEMBERS = [
  (0.22, 0.88, AGENT, "agent"),
  (1.18, 1.82, GIT, "git"),
  (2.12, 2.76, SHELL, "shell"),
]
DONE_CARD = (1100.0, 300.0)
FAIL_CARD = (1120.0, 800.0)
CHIP = (640.0, 128.0)
AGENT4 = (1440.0, 470.0, 540.0)
GIT4 = (480.0, 470.0, 540.0)
HUB4 = (200.0, 156.0, 160.0)
Q_BUBBLE = (1440.0, 820.0)
CHOICE_Y = (960.0, 430.0)
CHOICE_D = (960.0, 534.0)
HUD_MID = (960.0, 470.0, 400.0)
HUD_LEFT = (540.0, 540.0, 260.0)
HUD_RIGHT = (1380.0, 540.0, 260.0)
HUD_SLOTS = (HUD_LEFT, HUD_MID, HUD_RIGHT)
TAB_CHIP = (960.0, 132.0)
MRU_START = {"git": 0, "agent": 1, "note": 2}
MRU_END = {"git": 2, "agent": 0, "note": 1}

BELONG_NOTE = (430.0, 860.0, 680.0, 208.0)
STAMP_NOTE = (400.0, 900.0, 460.0, 176.0)
WAIT_NOTE = (400.0, 900.0, 500.0, 176.0)
BESIDE_NOTE = (400.0, 900.0, 740.0, 200.0)
PILL = (640.0, 128.0, 560.0, 132.0)


def ease_out(t: float) -> float:
  t = max(0.0, min(1.0, t))
  return 1.0 - (1.0 - t) ** 3


def ease_in(t: float) -> float:
  t = max(0.0, min(1.0, t))
  return t * t


def ease_in_out(t: float) -> float:
  t = max(0.0, min(1.0, t))
  return t * t * (3.0 - 2.0 * t)


def lerp(a: float, b: float, u: float) -> float:
  return a + (b - a) * u


def lerp2(a: tuple[float, float], b: tuple[float, float], u: float) -> tuple[float, float]:
  return lerp(a[0], b[0], u), lerp(a[1], b[1], u)


def polar(radius: float, deg: float) -> tuple[float, float]:
  rad = math.radians(deg - 90.0)
  return CX + radius * math.cos(rad), CY + radius * math.sin(rad)


def toward(cx: float, cy: float, r: float, tx: float, ty: float, neck: float = 22.0):
  dx, dy = tx - cx, ty - cy
  length = math.hypot(dx, dy) or 1.0
  u = (dx / length, dy / length)
  s = (cx + r * u[0], cy + r * u[1])
  n = (s[0] + neck * u[0], s[1] + neck * u[1])
  return s, n


def circuit_pts(s, n, t):
  pts = [s, n]
  if abs(n[0] - t[0]) < 3 or abs(n[1] - t[1]) < 3:
    pts.append(t)
    return fillet_path(pts, 14.0)
  ndx, ndy = n[0] - s[0], n[1] - s[1]
  if abs(ndx) >= abs(ndy):
    pts.append((n[0], t[1]))
  else:
    pts.append((t[0], n[1]))
  pts.append(t)
  return fillet_path(pts, 16.0)


def fillet_path(pts: list[tuple[float, float]], radius: float) -> list[tuple[float, float]]:
  if len(pts) < 3:
    return pts
  out = [pts[0]]
  for i in range(1, len(pts) - 1):
    p0, p1, p2 = pts[i - 1], pts[i], pts[i + 1]
    v0 = (p0[0] - p1[0], p0[1] - p1[1])
    v2 = (p2[0] - p1[0], p2[1] - p1[1])
    l0 = math.hypot(*v0) or 1.0
    l2 = math.hypot(*v2) or 1.0
    r = min(radius, l0 * 0.45, l2 * 0.45)
    a = (p1[0] + v0[0] / l0 * r, p1[1] + v0[1] / l0 * r)
    b = (p1[0] + v2[0] / l2 * r, p1[1] + v2[1] / l2 * r)
    out.append(a)
    for k in range(1, 6):
      u = k / 6.0
      om = 1.0 - u
      out.append((om * om * a[0] + 2 * om * u * p1[0] + u * u * b[0], om * om * a[1] + 2 * om * u * p1[1] + u * u * b[1]))
    out.append(b)
  out.append(pts[-1])
  return out


def sample_path(pts: list[tuple[float, float]], step: float = 3.0) -> list[tuple[float, float]]:
  out: list[tuple[float, float]] = []
  for i in range(len(pts) - 1):
    x0, y0 = pts[i]
    x1, y1 = pts[i + 1]
    dist = math.hypot(x1 - x0, y1 - y0)
    n = max(1, int(dist / step))
    for k in range(n):
      u = k / n
      out.append((x0 + (x1 - x0) * u, y0 + (y1 - y0) * u))
  out.append(pts[-1])
  return out


def left_anchor(x: float, y: float, size: float) -> tuple[float, float]:
  return (x - size * 0.28, y - size * 0.16)


def hub_radius(size: float) -> float:
  return size * 0.29


def draw_hub_title(canvas: Image.Image, hx: float, hy: float, hs: float, opacity: float) -> None:
  if opacity <= 0.002 or hs < 210:
    return
  fnt = font(max(20, int(hs * 0.105)), 600, 34)
  tw = fnt.getlength(HUB_TITLE)
  bb = fnt.getbbox(HUB_TITLE)
  th = bb[3] - bb[1]
  x = hx - tw / 2.0
  y = hy - th / 2.0 - bb[1]
  fill = (INK[0], INK[1], INK[2], int(220 * opacity))
  ImageDraw.Draw(canvas).text((x, y), HUB_TITLE, font=fnt, fill=fill)


def sf_font(size: float, weight: float = 400, opsz: float | None = None) -> ImageFont.FreeTypeFont:
  font = ImageFont.truetype(str(SFNS), int(round(size)))
  opsz_v = max(17.0, min(96.0, float(size if opsz is None else opsz)))
  weight = max(1.0, min(1000.0, weight))
  try:
    font.set_variation_by_axes([100.0, opsz_v, 400.0, weight])
  except OSError:
    pass
  return font


_fonts: dict[tuple[int, int, int], ImageFont.FreeTypeFont] = {}


def font(size: int, weight: int = 400, opsz: int | None = None) -> ImageFont.FreeTypeFont:
  key = (size, weight, size if opsz is None else opsz)
  if key not in _fonts:
    _fonts[key] = sf_font(size, weight, key[2])
  return _fonts[key]


def load_icons() -> dict[str, Image.Image]:
  names = {
    "mark", "hub", "hub-waiting", "agent", "git", "shell",
    *(n for n, _, _ in INNER),
    *(n for n, _, _ in OUTER),
    *(n for n, _, _ in MODELS),
  }
  out: dict[str, Image.Image] = {}
  for name in names:
    im = Image.open(ICONS / f"{name}.png").convert("RGBA")
    if name == "mark":
      out[name] = im
    else:
      im.thumbnail((420, 420), Image.Resampling.LANCZOS)
      out[name] = im
  return out


_scaled: dict[tuple[str, int], Image.Image] = {}


def scaled(icons: dict[str, Image.Image], name: str, size: float) -> Image.Image:
  s = max(2, int(size))
  key = (name, s)
  if key not in _scaled:
    _scaled[key] = icons[name].resize((s, s), Image.Resampling.LANCZOS)
  return _scaled[key]


def paste(canvas: Image.Image, icons, name: str, x: float, y: float, size: float, opacity: float, scale: float = 1.0) -> None:
  if opacity <= 0.002 or scale <= 0.02:
    return
  im = scaled(icons, name, size * scale)
  if opacity < 0.999:
    im = im.copy()
    im.putalpha(im.getchannel("A").point(lambda p, o=opacity: int(p * o)))
  s = im.size[0]
  canvas.alpha_composite(im, (int(x - s / 2), int(y - s / 2)))


def paste_layer(
  canvas: Image.Image,
  im: Image.Image,
  x: float,
  y: float,
  opacity: float,
  scale: float,
  origin: tuple[float, float],
) -> None:
  if opacity <= 0.002 or scale <= 0.02:
    return
  ox, oy = origin
  if abs(scale - 1.0) > 0.001:
    nw = max(2, int(round(im.size[0] * scale)))
    nh = max(2, int(round(im.size[1] * scale)))
    im = im.resize((nw, nh), Image.Resampling.LANCZOS)
    ox *= scale
    oy *= scale
  if opacity < 0.999:
    im = im.copy()
    im.putalpha(im.getchannel("A").point(lambda p, o=opacity: int(p * o)))
  canvas.alpha_composite(im, (int(round(x - ox)), int(round(y - oy))))


def expand_u(t: float) -> float:
  if t < T_INHALE:
    return 0.0
  return ease_in_out((t - T_INHALE) / max(0.001, DRUM - T_INHALE))


def mark_scale_at(u: float) -> float:
  return 1.0 + (SCALE_END - 1.0) * u


def mark_plate(scale: float, u: float) -> tuple[float, float, float, float, float]:
  pw = PLATE_W0 * scale
  ph = PLATE_H0 * scale
  radius = RADIUS0 * scale * (1.0 - ease_in(max(0.0, (u - 0.70) / 0.30)))
  return CX - pw / 2.0, CY - ph / 2.0, CX + pw / 2.0, CY + ph / 2.0, max(0.0, radius)


def draw_mark_floor(canvas: Image.Image, u: float) -> None:
  if u <= 0.001:
    return
  x0, y0, x1, y1, radius = mark_plate(mark_scale_at(u), u)
  fill = Image.new("RGBA", (W, H), (0, 0, 0, 0))
  d = ImageDraw.Draw(fill)
  thick = 6.0 * (1.0 - ease_in(u))
  if thick > 0.6:
    d.rounded_rectangle(
      (x0, y0 + thick, x1, y1 + thick),
      radius,
      fill=(197, 204, 214, int(160 * (1.0 - u))),
    )
  tone = (
    int(lerp(245, FLOOR[0], u)),
    int(lerp(248, FLOOR[1], u)),
    int(lerp(252, FLOOR[2], u)),
    255,
  )
  d.rounded_rectangle((x0, y0, x1, y1), radius, fill=tone)
  canvas.alpha_composite(fill)


def token_state(t: float, appear: float, pop: float, ox: float, oy: float, inhale_t: float):
  if t < appear:
    return ox, oy, 0.0, 0.42
  if t < inhale_t:
    p = ease_out((t - appear) / pop)
    return ox, oy, p, 0.42 + 0.58 * p
  u = expand_u(t)
  travel = 0.16 * u
  x = ox + (CX - ox) * travel
  y = oy + (CY - oy) * travel
  fade = max(0.0, 1.0 - ease_in(min(1.0, u / 0.12)))
  return x, y, fade, 1.0 - 0.18 * u


def mark_state(t: float) -> tuple[float, float]:
  if t < T_MARK:
    return 0.0, 0.9
  if t < T_MARK + 0.55:
    p = ease_out((t - T_MARK) / 0.55)
    return p, 0.90 + 0.10 * p
  if t < T_INHALE:
    return 1.0, 1.0
  u = expand_u(t)
  fade = 1.0 - ease_in(min(1.0, u / 0.10))
  return fade, mark_scale_at(u)


def mark_center(t: float) -> tuple[float, float]:
  y0 = CY - 62.0
  if t < T_TITLE_OUT:
    return CX, y0
  if t < T_TITLE_GONE:
    p = ease_in_out((t - T_TITLE_OUT) / (T_TITLE_GONE - T_TITLE_OUT))
    return CX, y0 + (CY - y0) * p
  return CX, CY


def pop_in(t: float, t0: float, dur: float = 0.38) -> tuple[float, float]:
  if t < t0:
    return 0.0, 0.82
  p = ease_out((t - t0) / dur)
  return p, 0.82 + 0.18 * p


def fade_out(t: float, t0: float, dur: float) -> float:
  if t < t0:
    return 1.0
  return max(0.0, 1.0 - ease_in((t - t0) / dur))


def letter_p(t: float, t0: float, index: int, stagger: float = 0.048, dur: float = 0.30) -> float:
  return ease_out((t - (t0 + index * stagger)) / dur)


class NotePlate:
  def __init__(self, w: float, h: float, chrome_h: float = 52.0, radius: float = 28.0, thick: float = 7.0):
    self.w = w
    self.h = h
    self.chrome_h = chrome_h
    self.radius = radius
    pad = 40
    iw = int(w) + pad * 2
    ih = int(h) + pad * 2 + int(thick) + 18
    shadow = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
      (pad, pad + 10, pad + w, pad + 10 + h), radius, fill=(21, 25, 31, 38)
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(11))
    face = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    fd = ImageDraw.Draw(face)
    fd.rounded_rectangle((pad, pad + thick, pad + w, pad + thick + h), radius, fill=THICK_FILL)
    fbox = (pad, pad, pad + w, pad + h)
    fd.rounded_rectangle(fbox, radius, fill=(255, 255, 255, 255), outline=SLATE100, width=1)
    clip = Image.new("L", (iw, ih), 0)
    ImageDraw.Draw(clip).rounded_rectangle(fbox, radius, fill=255)
    sheen = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    ImageDraw.Draw(sheen).rounded_rectangle(fbox, radius, fill=(255, 255, 255, 255))
    band = Image.new("L", (iw, ih), 0)
    ImageDraw.Draw(band).rectangle((pad, pad, pad + w, pad + h * 0.30), fill=70)
    sheen.putalpha(ImageChops.multiply(clip, band))
    chrome = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    ImageDraw.Draw(chrome).rectangle((pad, pad, pad + w, pad + chrome_h), fill=SLATE50)
    chrome.putalpha(ImageChops.multiply(chrome.getchannel("A"), clip))
    out = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    out.alpha_composite(shadow)
    out.alpha_composite(face)
    out.alpha_composite(sheen)
    out.alpha_composite(chrome)
    self.im = out
    self.origin = (pad + w / 2.0, pad + h / 2.0)
    self.left = float(pad)
    self.top = float(pad)


def text_layer(size: tuple[int, int], text: str, xy: tuple[float, float], fnt, fill, opacity: float, dy: float = 0.0) -> Image.Image:
  layer = Image.new("RGBA", size, (0, 0, 0, 0))
  if opacity <= 0.002:
    return layer
  color = (fill[0], fill[1], fill[2], int(fill[3] * opacity))
  ImageDraw.Draw(layer).text((xy[0], xy[1] + dy), text, font=fnt, fill=color)
  return layer


def draw_letters(size, text, x, y, fnt, fill, t, t0) -> tuple[Image.Image, float]:
  layer = Image.new("RGBA", size, (0, 0, 0, 0))
  cursor = x
  grown = 0.0
  for i, ch in enumerate(text):
    p = letter_p(t, t0, i)
    advance = fnt.getlength(ch)
    if p > 0.002:
      dy = (1.0 - p) * 10.0
      color = (fill[0], fill[1], fill[2], int(fill[3] * p))
      ImageDraw.Draw(layer).text((cursor, y + dy), ch, font=fnt, fill=color)
      grown += advance * p
    cursor += advance
  return layer, grown


def title_hold(t: float) -> float:
  if t < T_KICK:
    return 0.0
  if t < T_TITLE_OUT:
    return 1.0
  return fade_out(t, T_TITLE_OUT, T_TITLE_GONE - T_TITLE_OUT)


def draw_wordmark(canvas: Image.Image, t: float, mx: float, my: float) -> None:
  hold = title_hold(t)
  if hold <= 0.002:
    return
  kick_fnt = font(26, 510, 28)
  name_fnt = font(108, 620, 96)
  kick = "Introducing"
  name = "Mosaic"
  kick_w = kick_fnt.getlength(kick)
  name_w = name_fnt.getlength(name)
  kick_op = ease_out((t - T_KICK) / 0.32) * hold
  kick_x = mx - kick_w / 2
  kick_y = my + 148
  canvas.alpha_composite(
    text_layer(canvas.size, kick, (kick_x, kick_y), kick_fnt, MUTE, kick_op)
  )
  name_x = mx - name_w / 2
  name_y = my + 178
  draw_glass_text(canvas, name, name_x, name_y, name_fnt, t, T_NAME, hold, stagger=0.055, dur=0.34)


_accent_band: Image.Image | None = None


def accent_band(w: int, h: int) -> Image.Image:
  global _accent_band
  if _accent_band is None or _accent_band.size[1] < h:
    src = Image.new("RGB", (4, max(h, 180)))
    pix = src.load()
    hh = src.size[1]
    for yy in range(hh):
      a = yy / max(1, hh - 1)
      if a < 0.38:
        u = a / 0.38
        c0, c1 = ACCENT_TOP, ACCENT_MID
      else:
        u = (a - 0.38) / 0.62
        c0, c1 = ACCENT_MID, ACCENT_BOT
      pix[0, yy] = pix[1, yy] = pix[2, yy] = pix[3, yy] = (
        int(c0[0] + (c1[0] - c0[0]) * u),
        int(c0[1] + (c1[1] - c0[1]) * u),
        int(c0[2] + (c1[2] - c0[2]) * u),
      )
    _accent_band = src
  return _accent_band.resize((w, h), Image.Resampling.BILINEAR).convert("RGBA")


_glass_sheen: dict[int, Image.Image] = {}


def glass_sheen(w: int, h: int) -> Image.Image:
  if h not in _glass_sheen:
    col = Image.new("L", (1, h), 0)
    pix = col.load()
    for yy in range(h):
      a = yy / max(1, h - 1)
      pix[0, yy] = int(210 * (1.0 - a / 0.42) ** 1.15) if a < 0.42 else 0
    _glass_sheen[h] = col
  return _glass_sheen[h].resize((w, h), Image.Resampling.BILINEAR)


def draw_glass_text(canvas: Image.Image, text: str, x: float, y: float, fnt, t: float, t0: float, hold: float, stagger: float = 0.048, dur: float = 0.32) -> None:
  if hold <= 0.002:
    return
  cursor = x
  glow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
  letters = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
  sheen = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
  for i, ch in enumerate(text):
    p = letter_p(t, t0, i, stagger=stagger, dur=dur) * hold
    adv = fnt.getlength(ch)
    if p > 0.002:
      dy = (1.0 - min(1.0, p / max(hold, 0.001))) * 14.0
      bb = fnt.getbbox(ch)
      gw = max(2, int(adv) + 10)
      gh = max(2, bb[3] - bb[1] + 32)
      mask = Image.new("L", (gw, gh), 0)
      ImageDraw.Draw(mask).text((-bb[0] + 3, -bb[1] + 8), ch, font=fnt, fill=int(255 * p))
      grad = accent_band(gw, gh)
      glyph = grad.copy()
      glyph.putalpha(mask)
      shine = Image.new("RGBA", (gw, gh), (255, 255, 255, 255))
      shine.putalpha(ImageChops.multiply(mask, glass_sheen(gw, gh)))
      ox = int(cursor + bb[0] - 3)
      oy = int(y + dy + bb[1] - 8)
      letters.alpha_composite(glyph, (ox, oy))
      sheen.alpha_composite(shine, (ox, oy))
      ImageDraw.Draw(glow).text(
        (cursor, y + dy), ch, font=fnt,
        fill=(ACCENT_MID[0], ACCENT_MID[1], ACCENT_MID[2], int(70 * p)),
      )
    cursor += adv
  glow = glow.filter(ImageFilter.GaussianBlur(5))
  glow.putalpha(glow.getchannel("A").point(lambda a, h=hold: int(a * 0.28 * h)))
  letters.putalpha(letters.getchannel("A").point(lambda a, h=hold: int(a * h)))
  sheen.putalpha(sheen.getchannel("A").point(lambda a, h=hold: int(a * 0.42 * h)))
  canvas.alpha_composite(glow)
  canvas.alpha_composite(letters)
  canvas.alpha_composite(sheen)


def draw_typewriter(canvas: Image.Image, t: float) -> None:
  fnt = font(32, 530, 32)
  y = 1004.0
  for t0, t_fade, line in TYPE_LINES:
    if t < t0 or t > t_fade:
      continue
    typed = min(len(line), max(0, int((t - t0) * TYPE_CPS)))
    text = line[:typed]
    hold = fade_out(t, t_fade - 0.40, 0.40)
    if hold <= 0.002:
      continue
    w = fnt.getlength(text) if text else 0.0
    x = CX - fnt.getlength(line) / 2.0
    color = (INK[0], INK[1], INK[2], int(230 * hold))
    ImageDraw.Draw(canvas).text((x, y), text, font=fnt, fill=color)
    typing = typed < len(line)
    idle = (t - t0) < (len(line) / TYPE_CPS + 0.7)
    if (typing or idle) and (int(t * 2.2) % 2 == 0):
      cx = x + w + 3
      caret = ImageDraw.Draw(canvas)
      caret.rounded_rectangle((cx, y + 4, cx + 3, y + 30), 1.5, fill=(ACCENT[0], ACCENT[1], ACCENT[2], int(220 * hold)))
    break


def draw_canvas_grid(
  canvas: Image.Image,
  opacity: float,
  bounds: tuple[float, float, float, float] | None = None,
  radius: float = 0.0,
) -> None:
  if opacity <= 0.01:
    return
  if bounds is None:
    x0, y0, x1, y1 = 0.0, 0.0, float(W), float(H)
    mask_r = 0.0
  else:
    x0, y0, x1, y1 = bounds
    mask_r = max(0.0, radius)
  grid = Image.new("RGBA", (W, H), (0, 0, 0, 0))
  d = ImageDraw.Draw(grid)
  minor_a = int(140 * opacity)
  major_a = int(190 * opacity)
  minor = (GRID_MINOR[0], GRID_MINOR[1], GRID_MINOR[2], minor_a)
  major = (GRID_MAJOR[0], GRID_MAJOR[1], GRID_MAJOR[2], major_a)
  step = 50
  for x in range(0, W + 1, step):
    if x < x0 or x > x1:
      continue
    col = major if x % 200 == 0 else minor
    d.line([(x, y0), (x, y1)], fill=col, width=1)
  for y in range(0, H + 1, step):
    if y < y0 or y > y1:
      continue
    col = major if y % 200 == 0 else minor
    d.line([(x0, y), (x1, y)], fill=col, width=1)
  if mask_r > 0.5:
    mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(mask).rounded_rectangle((x0, y0, x1, y1), radius=mask_r, fill=255)
    grid.putalpha(ImageChops.multiply(grid.getchannel("A"), mask))
  canvas.alpha_composite(grid)


def paste_mark(canvas: Image.Image, mark: Image.Image, x: float, y: float, opacity: float, scale: float) -> None:
  if opacity <= 0.002 or scale <= 0.02:
    return
  s = max(2, int(MARK_SIZE * scale))
  resample = Image.Resampling.BILINEAR if s > 900 else Image.Resampling.LANCZOS
  im = mark.resize((s, s), resample)
  if opacity < 0.999:
    im = im.copy()
    im.putalpha(im.getchannel("A").point(lambda p, o=opacity: int(p * o)))
  canvas.alpha_composite(im, (int(x - s / 2), int(y - s / 2)))


_plates: dict[str, NotePlate] = {}


def plate(kind: str) -> NotePlate:
  if kind not in _plates:
    if kind == "belong":
      _plates[kind] = NotePlate(BELONG_NOTE[2], BELONG_NOTE[3], chrome_h=48)
    elif kind == "beside":
      _plates[kind] = NotePlate(BESIDE_NOTE[2], BESIDE_NOTE[3], chrome_h=48)
    elif kind in ("wait", "running", "lost"):
      _plates[kind] = NotePlate(WAIT_NOTE[2], WAIT_NOTE[3], chrome_h=48)
    else:
      _plates[kind] = NotePlate(STAMP_NOTE[2], STAMP_NOTE[3], chrome_h=48)
  return _plates[kind]


def compose_static_note(kind: str, lines: list[tuple[str, ImageFont.FreeTypeFont, tuple[int, int, int, int]]]) -> tuple[Image.Image, tuple[float, float]]:
  p = plate(kind)
  im = p.im.copy()
  draw = ImageDraw.Draw(im)
  draw.rounded_rectangle(
    (p.left + 28, p.top + 20, p.left + 108, p.top + 28), 4, fill=SLATE300
  )
  pad_x = p.left + 36
  heights = []
  for text, fnt, _fill in lines:
    bb = fnt.getbbox(text)
    heights.append(bb[3] - bb[1])
  gap = 10
  block = sum(heights) + gap * (len(lines) - 1)
  y = p.top + p.chrome_h + (p.h - p.chrome_h - block) / 2.0 - 4
  for (text, fnt, fill), lh in zip(lines, heights):
    draw.text((pad_x, y), text, font=fnt, fill=fill)
    y += lh + gap
  return im, p.origin


_static: dict[str, tuple[Image.Image, tuple[float, float]]] = {}


def belong_note() -> tuple[Image.Image, tuple[float, float]]:
  if "belong" not in _static:
    fnt = font(36, 560, 40)
    _static["belong"] = compose_static_note(
      "belong",
      [("Work that belongs", fnt, INK), ("together", fnt, INK)],
    )
  return _static["belong"]


def stamp_note() -> tuple[Image.Image, tuple[float, float]]:
  if "stamp" not in _static:
    fnt = font(44, 590, 48)
    _static["stamp"] = compose_static_note("stamp", [("It belongs.", fnt, INK)])
  return _static["stamp"]


def wait_note() -> tuple[Image.Image, tuple[float, float]]:
  if "wait" not in _static:
    fnt = font(36, 560, 40)
    _static["wait"] = compose_static_note("wait", [("Who's waiting", fnt, INK)])
  return _static["wait"]


def waiting_pill() -> tuple[Image.Image, tuple[float, float]]:
  if "pill" not in _static:
    w, h = PILL[2], PILL[3]
    radius = h / 2.0
    thick = 6.0
    pad = 36
    iw = int(w) + pad * 2
    ih = int(h) + pad * 2 + int(thick) + 16
    shadow = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
      (pad, pad + 8, pad + w, pad + 8 + h), radius, fill=(21, 25, 31, 40)
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(10))
    face = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    fd = ImageDraw.Draw(face)
    fd.rounded_rectangle((pad, pad + thick, pad + w, pad + thick + h), radius, fill=THICK_FILL)
    fbox = (pad, pad, pad + w, pad + h)
    fd.rounded_rectangle(fbox, radius, fill=(255, 255, 255, 255), outline=SLATE100, width=1)
    clip = Image.new("L", (iw, ih), 0)
    ImageDraw.Draw(clip).rounded_rectangle(fbox, radius, fill=255)
    sheen = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    ImageDraw.Draw(sheen).rounded_rectangle(fbox, radius, fill=(255, 255, 255, 255))
    band = Image.new("L", (iw, ih), 0)
    ImageDraw.Draw(band).rectangle((pad, pad, pad + w, pad + h * 0.42), fill=64)
    sheen.putalpha(ImageChops.multiply(clip, band))
    out = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    out.alpha_composite(shadow)
    out.alpha_composite(face)
    out.alpha_composite(sheen)
    draw = ImageDraw.Draw(out)
    cy = pad + h / 2.0
    dot_x = pad + 44
    draw.ellipse((dot_x - 16, cy - 16, dot_x + 16, cy + 16), fill=AMBER)
    fnt = font(44, 590, 48)
    label = "1 waiting"
    bb = fnt.getbbox(label)
    th = bb[3] - bb[1]
    draw.text((dot_x + 36, cy - th / 2.0 - bb[1]), label, font=fnt, fill=INK)
    _static["pill"] = (out, (pad + w / 2.0, pad + h / 2.0))
  return _static["pill"]


def running_note() -> tuple[Image.Image, tuple[float, float]]:
  if "running" not in _static:
    fnt = font(36, 560, 40)
    _static["running"] = compose_static_note("running", [("Still running", fnt, INK)])
  return _static["running"]


def lost_note() -> tuple[Image.Image, tuple[float, float]]:
  if "lost" not in _static:
    fnt = font(44, 590, 48)
    _static["lost"] = compose_static_note("lost", [("Nothing lost.", fnt, INK)])
  return _static["lost"]


def beside_note() -> tuple[Image.Image, tuple[float, float]]:
  if "beside" not in _static:
    fnt = font(34, 560, 38)
    _static["beside"] = compose_static_note(
      "beside",
      [("The answer was already", fnt, INK), ("beside the question.", fnt, INK)],
    )
  return _static["beside"]


def back_note() -> tuple[Image.Image, tuple[float, float]]:
  if "back" not in _static:
    fnt = font(36, 560, 40)
    _static["back"] = compose_static_note("wait", [("Back where you were.", fnt, INK)])
  return _static["back"]


def glance_card(kind: str) -> tuple[Image.Image, tuple[float, float]]:
  if kind not in _static:
    w, h = 420.0, 248.0
    radius = 28.0
    thick = 6.0
    pad = 36
    iw = int(w) + pad * 2
    ih = int(h) + pad * 2 + int(thick) + 16
    shadow = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
      (pad, pad + 8, pad + w, pad + 8 + h), radius, fill=(21, 25, 31, 36)
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(11))
    face = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    fd = ImageDraw.Draw(face)
    fd.rounded_rectangle((pad, pad + thick, pad + w, pad + thick + h), radius, fill=THICK_FILL)
    fbox = (pad, pad, pad + w, pad + h)
    fd.rounded_rectangle(fbox, radius, fill=(255, 255, 255, 255), outline=SLATE100, width=1)
    clip = Image.new("L", (iw, ih), 0)
    ImageDraw.Draw(clip).rounded_rectangle(fbox, radius, fill=255)
    sheen = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    ImageDraw.Draw(sheen).rounded_rectangle(fbox, radius, fill=(255, 255, 255, 255))
    band = Image.new("L", (iw, ih), 0)
    ImageDraw.Draw(band).rectangle((pad, pad, pad + w, pad + h * 0.28), fill=58)
    sheen.putalpha(ImageChops.multiply(clip, band))
    out = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    out.alpha_composite(shadow)
    out.alpha_composite(face)
    out.alpha_composite(sheen)
    draw = ImageDraw.Draw(out)
    done = kind == "done"
    dot = SUCCESS if done else DANGER
    label = "done" if done else "exit 65"
    draw.ellipse((pad + 28, pad + 28, pad + 56, pad + 56), fill=dot)
    fnt = font(40, 590, 44)
    bb = fnt.getbbox(label)
    draw.text((pad + 70, pad + 32 - bb[1]), label, font=fnt, fill=INK)
    draw.rounded_rectangle((pad + 28, pad + 92, pad + 28 + 220, pad + 104), 6, fill=SLATE200)
    draw.rounded_rectangle((pad + 28, pad + 122, pad + 28 + 164, pad + 134), 6, fill=SLATE100)
    _static[kind] = (out, (pad + w / 2.0, pad + h / 2.0))
  return _static[kind]


def option_chip(label: str = "⌥O") -> tuple[Image.Image, tuple[float, float]]:
  key = f"chip:{label}"
  if key not in _static:
    w = 132.0 if len(label) <= 3 else 168.0
    h = 64.0
    radius = h / 2.0
    thick = 5.0
    pad = 24
    iw = int(w) + pad * 2
    ih = int(h) + pad * 2 + int(thick) + 12
    shadow = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
      (pad, pad + 6, pad + w, pad + 6 + h), radius, fill=(21, 25, 31, 32)
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(8))
    face = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    fd = ImageDraw.Draw(face)
    fd.rounded_rectangle((pad, pad + thick, pad + w, pad + thick + h), radius, fill=THICK_FILL)
    fbox = (pad, pad, pad + w, pad + h)
    fd.rounded_rectangle(fbox, radius, fill=(255, 255, 255, 255), outline=SLATE100, width=1)
    out = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    out.alpha_composite(shadow)
    out.alpha_composite(face)
    fnt = font(28, 560, 32)
    tw = fnt.getlength(label)
    bb = fnt.getbbox(label)
    ImageDraw.Draw(out).text(
      (pad + (w - tw) / 2.0, pad + (h - (bb[3] - bb[1])) / 2.0 - bb[1]),
      label, font=fnt, fill=MUTE,
    )
    _static[key] = (out, (pad + w / 2.0, pad + h / 2.0))
  return _static[key]


def question_bubble() -> tuple[Image.Image, tuple[float, float], tuple[float, float]]:
  if "qbubble" not in _static:
    w, h = 560.0, 148.0
    radius = 28.0
    thick = 6.0
    pad = 36
    iw = int(w) + pad * 2
    ih = int(h) + pad * 2 + int(thick) + 16
    shadow = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
      (pad, pad + 8, pad + w, pad + 8 + h), radius, fill=(21, 25, 31, 50)
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(11))
    face = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    fd = ImageDraw.Draw(face)
    fd.rounded_rectangle((pad, pad + thick, pad + w, pad + thick + h), radius, fill=(21, 25, 31, 255))
    fbox = (pad, pad, pad + w, pad + h)
    fd.rounded_rectangle(fbox, radius, fill=(42, 50, 60, 255), outline=(56, 64, 76, 255), width=1)
    out = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    out.alpha_composite(shadow)
    out.alpha_composite(face)
    draw = ImageDraw.Draw(out)
    draw.ellipse((pad + 28, pad + 28, pad + 52, pad + 52), fill=AMBER)
    _static["qbubble"] = (out, (pad + w / 2.0, pad + h / 2.0), (pad + 68.0, pad + 34.0))
  return _static["qbubble"]


def choice_chip(label: str, accent: bool) -> tuple[Image.Image, tuple[float, float]]:
  key = f"choice:{label}:{accent}"
  if key not in _static:
    w, h = 340.0, 72.0
    radius = h / 2.0
    thick = 5.0
    pad = 28
    iw = int(w) + pad * 2
    ih = int(h) + pad * 2 + int(thick) + 12
    shadow = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
      (pad, pad + 6, pad + w, pad + 6 + h), radius, fill=(21, 25, 31, 36)
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(8))
    face = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    fd = ImageDraw.Draw(face)
    fd.rounded_rectangle((pad, pad + thick, pad + w, pad + thick + h), radius, fill=THICK_FILL)
    fbox = (pad, pad, pad + w, pad + h)
    fill = (255, 255, 255, 255)
    outline = ACCENT if accent else SLATE100
    fd.rounded_rectangle(fbox, radius, fill=fill, outline=outline, width=2 if accent else 1)
    out = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    out.alpha_composite(shadow)
    out.alpha_composite(face)
    fnt = font(28, 560, 32)
    tw = fnt.getlength(label)
    bb = fnt.getbbox(label)
    color = ACCENT if accent else INK
    ImageDraw.Draw(out).text(
      (pad + (w - tw) / 2.0, pad + (h - (bb[3] - bb[1])) / 2.0 - bb[1]),
      label, font=fnt, fill=color,
    )
    _static[key] = (out, (pad + w / 2.0, pad + h / 2.0))
  return _static[key]


def hud_card(kind: str, selected: bool) -> tuple[Image.Image, tuple[float, float]]:
  key = f"hud:{kind}:{int(selected)}"
  if key not in _static:
    w, h = (280.0, 360.0) if selected else (220.0, 280.0)
    radius = 28.0
    thick = 6.0
    pad = 36
    iw = int(w) + pad * 2
    ih = int(h) + pad * 2 + int(thick) + 18
    shadow = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
      (pad, pad + 10, pad + w, pad + 10 + h), radius, fill=(21, 25, 31, 40)
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(12))
    face = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    fd = ImageDraw.Draw(face)
    fd.rounded_rectangle((pad, pad + thick, pad + w, pad + thick + h), radius, fill=THICK_FILL)
    fbox = (pad, pad, pad + w, pad + h)
    ring = ACCENT if selected and kind != "agent" else (AMBER if selected else SLATE100)
    width = 4 if selected else 1
    fd.rounded_rectangle(fbox, radius, fill=(255, 255, 255, 255), outline=ring, width=width)
    out = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
    out.alpha_composite(shadow)
    out.alpha_composite(face)
    draw = ImageDraw.Draw(out)
    dot = AMBER if kind == "agent" else (SUCCESS if kind == "git" else SLATE300)
    draw.ellipse((pad + 28, pad + 28, pad + 56, pad + 56), fill=dot)
    draw.rounded_rectangle((pad + 28, pad + 88, pad + 28 + (w - 72), pad + 102), 6, fill=SLATE200)
    draw.rounded_rectangle((pad + 28, pad + 122, pad + 28 + (w - 120), pad + 136), 6, fill=SLATE100)
    if selected:
      draw.rounded_rectangle((pad + 28, pad + 156, pad + 28 + (w - 150), pad + 168), 6, fill=SLATE100)
    _static[key] = (out, (pad + w / 2.0, pad + h / 2.0))
  return _static[key]


def apply_push(canvas: Image.Image, push: float) -> Image.Image:
  if push <= 1.001:
    return canvas
  grown = canvas.resize((int(W * push), int(H * push)), Image.Resampling.BILINEAR)
  gx = (grown.size[0] - W) // 2
  gy = (grown.size[1] - H) // 2
  return grown.crop((gx, gy, gx + W, gy + H))


def draw_ghost_tile(canvas: Image.Image, x: float, y: float, opacity: float) -> None:
  if opacity <= 0.002:
    return
  side = 248.0
  radius = 36.0
  pad = 28
  iw = int(side) + pad * 2
  ih = int(side) + pad * 2 + 18
  layer = Image.new("RGBA", (iw, ih), (0, 0, 0, 0))
  d = ImageDraw.Draw(layer)
  d.rounded_rectangle((pad, pad + 6, pad + side, pad + 6 + side), radius, fill=(21, 25, 31, 28))
  layer = layer.filter(ImageFilter.GaussianBlur(8))
  d = ImageDraw.Draw(layer)
  d.rounded_rectangle((pad, pad, pad + side, pad + side), radius, fill=(255, 255, 255, 255), outline=SLATE100, width=1)
  if opacity < 0.999:
    layer.putalpha(layer.getchannel("A").point(lambda p, o=opacity: int(p * o)))
  canvas.alpha_composite(layer, (int(x - pad - side / 2.0), int(y - pad - side / 2.0)))


def render_shot1(t: float, icons) -> Image.Image:
  canvas = Image.new("RGBA", (W, H), FLOOR)
  u = expand_u(t)
  if u > 0.001:
    draw_mark_floor(canvas, u)
    x0, y0, x1, y1, radius = mark_plate(mark_scale_at(u), u)
    draw_canvas_grid(canvas, 1.0, (x0, y0, x1, y1), radius)
  mx, my = mark_center(t)
  op, sc = mark_state(t)
  paste_mark(canvas, icons["mark"], mx, my, op, sc)
  if t < DRUM:
    for i, (name, deg, mul) in enumerate(INNER):
      ox, oy = polar(INNER_R, deg)
      x, y, opacity, scale = token_state(t, T_INNER + i * 0.42, POP_INNER, ox, oy, T_INHALE)
      paste(canvas, icons, name, x, y, TOKEN * mul, opacity, scale)
    for i, (name, deg, mul) in enumerate(OUTER):
      ox, oy = polar(OUTER_R, deg)
      x, y, opacity, scale = token_state(t, T_OUTER + i * 0.38, POP_OUTER, ox, oy, T_INHALE)
      paste(canvas, icons, name, x, y, TOKEN * mul, opacity, scale)
    for i, (name, deg, mul) in enumerate(MODELS):
      ox, oy = polar(MODEL_R, deg)
      x, y, opacity, scale = token_state(t, T_MODELS + i * 0.34, POP_MODEL, ox, oy, T_INHALE)
      paste(canvas, icons, name, x, y, TOKEN * mul, opacity, scale)
  draw_wordmark(canvas, t, mx, my)
  if u < 0.12:
    draw_typewriter(canvas, t)
  return canvas


def wire_progress(t: float, t0: float, dur: float = 0.66) -> float:
  if t < t0:
    return 0.0
  return ease_out((t - t0) / dur)


def draw_wire(layer: Image.Image, pts: list[tuple[float, float]], progress: float, width: int = 7) -> None:
  if progress <= 0.01:
    return
  sampled = sample_path(pts, 1.4)
  n = max(2, int(len(sampled) * min(1.0, progress)))
  draw = ImageDraw.Draw(layer)
  r = width / 2.0 + 0.4
  for x, y in sampled[:n]:
    draw.ellipse((x - r, y - r, x + r, y + r), fill=WIRE)


def member_path(hx, hy, hs, tile) -> list[tuple[float, float]]:
  tx, ty, ts = tile
  ax, ay = left_anchor(tx, ty, ts)
  s, n = toward(hx, hy, hub_radius(hs), ax, ay, neck=20)
  return circuit_pts(s, n, (ax, ay))


def fold_u(t3: float) -> float:
  if t3 < FOLD_AT:
    return 0.0
  return ease_in_out((t3 - FOLD_AT) / max(0.001, FOLD_DUR))


def glance_u(t3: float) -> float:
  if t3 < GLANCE_AT:
    return 0.0
  return ease_out((t3 - GLANCE_AT) / 0.55)


def draw_membership_room(canvas: Image.Image, icons, t: float, collapse: float = 0.0, chrome: float = 1.0) -> None:
  hx, hy, hs = HUB
  placed: list[tuple] = []
  for t0, t1, tile, name in MEMBERS:
    tx, ty, ts = tile
    op, sc = pop_in(t, t0 + 0.38, 0.32)
    x = tx + (hx - tx) * collapse
    y = ty + (hy - ty) * collapse
    sc *= 1.0 - 0.88 * collapse
    op *= max(0.0, 1.0 - ease_in(collapse) * 1.05)
    placed.append((t0, t1, (x, y, ts), name, op, sc))

  wires = Image.new("RGBA", (W, H), (0, 0, 0, 0))
  for t0, t1, tile, _name, op, _sc in placed:
    if op <= 0.02:
      continue
    draw_wire(wires, member_path(hx, hy, hs, tile), wire_progress(t, t0, t1 - t0))
  canvas.alpha_composite(wires)

  for _t0, _t1, tile, name, op, sc in placed:
    tx, ty, ts = tile
    paste(canvas, icons, name, tx, ty, ts, op, sc)

  hop, hsc = pop_in(t, 0.0, 0.36)
  swell = 1.0
  if t < 0.45:
    swell = 1.0 + (1.0 - ease_out(t / 0.45)) * 0.08
  elif t >= WAIT_AT:
    swell = 1.0 + 0.06 * (1.0 - ease_out(min(1.0, (t - WAIT_AT) / 0.40)))
  if T_ARC <= t < T_ARC + 0.28:
    paste(canvas, icons, "hub", hx, hy, hs, hop, hsc * swell)
    a = ease_out((t - T_ARC) / 0.28)
    paste(canvas, icons, "hub-waiting", hx, hy, hs, hop * a, hsc * swell)
  else:
    hub_name = "hub-waiting" if t >= T_ARC + 0.28 else "hub"
    paste(canvas, icons, hub_name, hx, hy, hs, hop, hsc * swell)
  draw_hub_title(canvas, hx, hy, hs * hsc * swell, hop)

  bop, bsc = pop_in(t, 0.16, 0.34)
  bop *= fade_out(t, 2.55, 0.40)
  if bop > 0.002:
    bim, bor = belong_note()
    paste_layer(canvas, bim, BELONG_NOTE[0], BELONG_NOTE[1], bop, bsc, bor)

  sop, ssc = pop_in(t, 3.40, 0.30)
  sop *= fade_out(t, 4.20, 0.32)
  if sop > 0.002:
    sim, sor = stamp_note()
    paste_layer(canvas, sim, STAMP_NOTE[0], STAMP_NOTE[1], sop, ssc, sor)

  pop, psc = pop_in(t, T_PILL, 0.34)
  pop *= chrome
  if pop > 0.002:
    pim, por = waiting_pill()
    paste_layer(canvas, pim, PILL[0], PILL[1], pop, psc, por)

  wop, wsc = pop_in(t, T_WAIT_NOTE, 0.36)
  wop *= chrome
  if wop > 0.002:
    wim, wor = wait_note()
    paste_layer(canvas, wim, WAIT_NOTE[0], WAIT_NOTE[1], wop, wsc, wor)


def draw_keep_claims(canvas: Image.Image, t3: float) -> None:
  rop, rsc = pop_in(t3, 0.08, 0.28)
  rop *= fade_out(t3, 2.05, 0.28)
  if rop > 0.002:
    rim, ror = running_note()
    paste_layer(canvas, rim, WAIT_NOTE[0], WAIT_NOTE[1], rop, rsc, ror)

  gu = glance_u(t3)
  if gu > 0.002:
    hx, hy, _hs = HUB
    for rest, kind in ((DONE_CARD, "done"), (FAIL_CARD, "fail")):
      x = hx + (rest[0] - hx) * gu
      y = hy + (rest[1] - hy) * gu
      gim, gor = glance_card(kind)
      paste_layer(canvas, gim, x, y, gu, 0.72 + 0.28 * gu, gor)
    cop, csc = pop_in(t3, GLANCE_AT + 0.38, 0.28)
    if cop > 0.002:
      cim, cor = option_chip()
      paste_layer(canvas, cim, CHIP[0], CHIP[1], cop, csc, cor)

  lop, lsc = pop_in(t3, 3.35, 0.32)
  lop *= fade_out(t3, 4.20, 0.50)
  if lop > 0.002:
    lim, lor = lost_note()
    paste_layer(canvas, lim, WAIT_NOTE[0], WAIT_NOTE[1], lop, lsc, lor)


def render_shot2(t: float, icons) -> Image.Image:
  if t >= BESIDE_AT:
    return render_beside(t - BESIDE_AT, icons)
  canvas = Image.new("RGBA", (W, H), FLOOR)
  draw_canvas_grid(canvas, 1.0 - 0.72 * ease_out(min(1.0, t / 1.85)))
  t3 = max(0.0, t - KEEP_AT)
  collapse = fold_u(t3) if t >= KEEP_AT else 0.0
  chrome = fade_out(t3, 0.0, 0.40) if t >= KEEP_AT else 1.0
  draw_ghost_tile(canvas, HUB[0], HUB[1], 0.72 * collapse)
  draw_membership_room(canvas, icons, t, collapse, chrome)
  if t >= KEEP_AT:
    draw_keep_claims(canvas, t3)
  if t >= WAIT_AT:
    canvas = apply_push(canvas, 1.0 + 0.028 * ease_out(min(1.0, (t - WAIT_AT) / 0.70)))
  return canvas


def render_shot3(t: float, icons) -> Image.Image:
  return render_shot2(KEEP_AT + t, icons)


def draw_question_type(canvas: Image.Image, t: float, x: float, y: float, opacity: float) -> None:
  if opacity <= 0.002:
    return
  qim, qor, text_origin = question_bubble()
  paste_layer(canvas, qim, x, y, opacity, 1.0, qor)
  line1 = "Use a 24-hour"
  line2 = "retry window?"
  fnt = font(32, 560, 34)
  ink = (232, 236, 242, int(240 * opacity))
  ox = x - qor[0] + text_origin[0]
  oy = y - qor[1] + text_origin[1]
  typed = min(len(line1) + len(line2), max(0, int((t - T_QUESTION) * TYPE_CPS)))
  if typed <= 0:
    return
  draw = ImageDraw.Draw(canvas)
  a = min(len(line1), typed)
  draw.text((ox, oy), line1[:a], font=fnt, fill=ink)
  if typed > len(line1):
    draw.text((ox, oy + 42), line2[: typed - len(line1)], font=fnt, fill=ink)


def render_beside(t: float, icons) -> Image.Image:
  canvas = Image.new("RGBA", (W, H), FLOOR)
  draw_canvas_grid(canvas, 0.28)
  u = ease_in_out(min(1.0, t / BESIDE_MORPH))
  mu = ease_in_out(max(0.0, min(1.0, (t - MRU_AT) / 1.50)))
  keep = max(0.0, 1.0 - u)

  hx, hy, hs = HUB
  hx = lerp(hx, HUB4[0], u)
  hy = lerp(hy, HUB4[1], u)
  hs = lerp(hs, HUB4[2], u)
  hop = fade_out(t, 0.18, 0.75) * (1.0 - mu)
  draw_ghost_tile(canvas, hx, hy, 0.72 * keep)
  if hop > 0.002:
    paste(canvas, icons, "hub-waiting", hx, hy, hs, hop, 1.0)
    draw_hub_title(canvas, hx, hy, hs, hop)

  fail_op = fade_out(t, 0.04, 0.48)
  if fail_op > 0.002:
    fim, forigin = glance_card("fail")
    paste_layer(canvas, fim, FAIL_CARD[0], FAIL_CARD[1], fail_op, 1.0, forigin)

  reveal = ease_out(max(0.0, (u - 0.28) / 0.72))
  tile_op = reveal * (1.0 - mu)
  git_x = lerp(HUB[0], GIT4[0], ease_in_out(max(0.0, (u - 0.16) / 0.84)))
  git_y = lerp(HUB[1], GIT4[1], ease_in_out(max(0.0, (u - 0.16) / 0.84)))
  git_s = lerp(8.0, GIT4[2], reveal)
  agent_s = lerp(120.0, AGENT4[2], reveal)
  if tile_op > 0.002:
    paste(canvas, icons, "git", git_x, git_y, git_s, tile_op, 1.0)
    paste(canvas, icons, "agent", AGENT4[0], AGENT4[1], agent_s, tile_op, 1.0)

  dim, dor = glance_card("done")
  dop = fade_out(t, 0.02, 0.48)
  if dop > 0.002:
    paste_layer(canvas, dim, DONE_CARD[0], DONE_CARD[1], dop, 1.0, dor)

  cop = fade_out(t, 0.04, 0.32)
  if cop > 0.002:
    cim, cor = option_chip("⌥O")
    paste_layer(canvas, cim, CHIP[0], CHIP[1], cop, 1.0, cor)

  lop = fade_out(t, 0.00, 0.50)
  if lop > 0.002:
    lim, lor = lost_note()
    paste_layer(canvas, lim, WAIT_NOTE[0], WAIT_NOTE[1], lop, 1.0, lor)

  qop, _qsc = pop_in(t, T_QUESTION, 0.34)
  qop *= fade_out(t, MRU_AT - 0.35, 0.40)
  if qop > 0.002:
    qx = lerp(AGENT4[0], Q_BUBBLE[0], min(1.0, max(0.0, (t - T_QUESTION) / 0.55)))
    qy = lerp(AGENT4[1] + 180.0, Q_BUBBLE[1], min(1.0, max(0.0, (t - T_QUESTION) / 0.55)))
    draw_question_type(canvas, t, qx, qy, qop)

  yop, ysc = pop_in(t, T_CHOICE, 0.30)
  yop *= fade_out(t, MRU_AT - 0.35, 0.40)
  if yop > 0.002:
    yim, yor = choice_chip("[y] apply", True)
    dimg, dor2 = choice_chip("[d] inspect the diff", False)
    paste_layer(canvas, yim, CHOICE_Y[0], CHOICE_Y[1], yop, ysc, yor)
    paste_layer(canvas, dimg, CHOICE_D[0], CHOICE_D[1], yop, ysc, dor2)

  bop, bsc = pop_in(t, T_BESIDE_NOTE, 0.32)
  bop *= fade_out(t, MRU_AT - 0.20, 0.36)
  if bop > 0.002:
    bim, bor = beside_note()
    paste_layer(canvas, bim, BESIDE_NOTE[0], BESIDE_NOTE[1], bop, bsc, bor)

  if mu > 0.002:
    walk = ease_in_out(max(0.0, min(1.0, (t - T_HUD_WALK) / 0.85)))
    hop_hud = mu
    parked = {
      "git": (GIT4[0], GIT4[1]),
      "agent": (AGENT4[0], AGENT4[1]),
      "note": (AGENT4[0] + 80.0, AGENT4[1] + 220.0),
    }
    order = []
    slots_now = {}
    for kind in ("git", "agent", "note"):
      i0 = MRU_START[kind]
      i1 = MRU_END[kind]
      slot_i = lerp(i0, i1, walk)
      a = int(math.floor(slot_i))
      b = min(2, a + 1)
      u = slot_i - a
      sa, sb = HUD_SLOTS[a], HUD_SLOTS[b]
      rest = (lerp(sa[0], sb[0], u), lerp(sa[1], sb[1], u))
      src = parked[kind]
      x = lerp(src[0], rest[0], mu)
      y = lerp(src[1], rest[1], mu)
      slots_now[kind] = (x, y, abs(slot_i - 1.0), slot_i)
    mid_kind = min(slots_now, key=lambda k: slots_now[k][2])
    for kind, (x, y, dist, _si) in slots_now.items():
      selected = kind == mid_kind
      order.append((0 if selected else 1, kind, x, y, selected, dist))
    order.sort()
    for _z, kind, x, y, selected, dist in reversed(order):
      im, origin = hud_card(kind, selected)
      sc = lerp(0.82, 1.0, mu) * (1.0 if selected else 0.86 + 0.08 * (1.0 - min(1.0, dist)))
      paste_layer(canvas, im, x, y, hop_hud * (1.0 if selected else 0.92), sc, origin)
    top, tsc = pop_in(t, MRU_AT + 0.28, 0.28)
    if top > 0.002:
      tim, tor = option_chip("⌥Tab")
      paste_layer(canvas, tim, TAB_CHIP[0], TAB_CHIP[1], top, tsc, tor)
    knop, knsc = pop_in(t, T_BACK_NOTE, 0.32)
    if knop > 0.002:
      kim, kor = back_note()
      paste_layer(canvas, kim, WAIT_NOTE[0], WAIT_NOTE[1], knop, knsc, kor)

  return canvas


def render_shot4(t: float, icons) -> Image.Image:
  return render_beside(t + SHOT4_OFFSET, icons)


def draw_mru_rest(canvas: Image.Image, opacity: float, converge: float = 0.0) -> None:
  if opacity <= 0.002:
    return
  cards = (
    ("agent", HUD_LEFT, False),
    ("git", HUD_RIGHT, False),
    ("note", HUD_MID, True),
  )
  for kind, pos, selected in cards:
    x = lerp(pos[0], CX, converge)
    y = lerp(pos[1], CY, converge)
    im, origin = hud_card(kind, selected)
    op = opacity * (1.0 if selected else 0.92)
    sc = 1.0 - 0.18 * converge
    paste_layer(canvas, im, x, y, op, sc, origin)
  tim, tor = option_chip("⌥Tab")
  tx = lerp(TAB_CHIP[0], CX, converge)
  ty = lerp(TAB_CHIP[1], CY, converge)
  paste_layer(canvas, tim, tx, ty, opacity, 1.0 - 0.12 * converge, tor)
  kim, kor = back_note()
  nx = lerp(WAIT_NOTE[0], CX, converge)
  ny = lerp(WAIT_NOTE[1], CY, converge)
  paste_layer(canvas, kim, nx, ny, opacity, 1.0 - 0.12 * converge, kor)


def draw_close_type(canvas: Image.Image, t: float) -> None:
  hold = 1.0 if t < T_CLOSE_OUT else fade_out(t, T_CLOSE_OUT, T_CLOSE_GONE - T_CLOSE_OUT)
  if hold <= 0.002:
    return
  lines = (
    (T_CLOSE_TYPE, "Many threads.", font(48, 520, 52), MUTE, False, CY - 168.0),
    (T_CLOSE_LINE2, "One surface.", font(68, 560, 72), INK, False, CY - 88.0),
    (T_CLOSE_LINE3, "Nothing lost.", font(92, 620, 96), ACCENT, True, CY + 8.0),
  )
  for t0, text, fnt, fill, accent, y in lines:
    if t < t0:
      continue
    tw = fnt.getlength(text)
    x = CX - tw / 2.0
    if accent:
      draw_glass_text(canvas, text, x, y, fnt, t, t0, hold, stagger=0.042, dur=0.30)
    else:
      layer, _grown = draw_letters(canvas.size, text, x, y, fnt, fill, t, t0)
      if hold < 0.999:
        layer.putalpha(layer.getchannel("A").point(lambda a, h=hold: int(a * h)))
      canvas.alpha_composite(layer)


def render_close(t: float, icons) -> Image.Image:
  canvas = Image.new("RGBA", (W, H), FLOOR)
  grid_op = 0.28 * fade_out(t, 0.25, 1.15)
  draw_canvas_grid(canvas, grid_op)
  obj = fade_out(t, 0.12, 1.00)
  draw_mru_rest(canvas, obj, 1.0 - obj)
  draw_close_type(canvas, t)
  mop, msc = pop_in(t, T_CLOSE_MARK, 0.50)
  if mop > 0.002:
    paste_mark(canvas, icons["mark"], CX, CY, mop, 0.78 + 0.08 * msc)
  return canvas


def render_shot5(t: float, icons) -> Image.Image:
  return render_close(t, icons)


def write_frames(prefix: str, n: int, fn, icons, tmp: Path) -> None:
  for i in range(n):
    fn(i / FPS, icons).convert("RGB").save(tmp / f"{prefix}{i:04d}.png")


def encode_video(frames: Path, pattern: str, dest: Path) -> None:
  subprocess.run(
    [
      "ffmpeg", "-y", "-framerate", str(FPS), "-i", str(frames / pattern),
      "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "16", "-movflags", "+faststart",
      str(dest),
    ],
    check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
  )


def write_bel(path: Path) -> None:
  subprocess.run(
    [
      "ffmpeg", "-y", "-f", "lavfi", "-i", "sine=frequency=932:duration=0.16",
      "-af", "afade=t=in:st=0:d=0.006,afade=t=out:st=0.07:d=0.09,volume=4dB",
      str(path),
    ],
    check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
  )


def mux_audio(video: Path, dest: Path, start: float, duration: float, bel: Path | None = None, bel_at: float | None = None) -> None:
  if not MUSIC.exists():
    shutil.copy(video, dest)
    return
  cmd = [
    "ffmpeg", "-y",
    "-i", str(video),
    "-ss", f"{start:.3f}", "-t", f"{duration:.3f}", "-i", str(MUSIC),
  ]
  if bel is not None and bel_at is not None:
    delay = max(0, int(round(bel_at * 1000)))
    cmd += [
      "-i", str(bel),
      "-filter_complex",
      f"[1:a]volume=-5dB[bed];[2:a]adelay={delay}|{delay}[bel];[bed][bel]amix=inputs=2:duration=first:dropout_transition=0:normalize=0[a]",
      "-map", "0:v", "-map", "[a]",
    ]
  else:
    cmd += ["-filter:a", "volume=-5dB", "-map", "0:v", "-map", "1:a"]
  cmd += ["-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart", str(dest)]
  subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def write_stills(icons) -> None:
  render_shot1(1.80, icons).convert("RGB").save(OUT / "01a-icon.png")
  render_shot1(6.4, icons).convert("RGB").save(OUT / "01b-ring.png")
  render_shot1(13.4, icons).convert("RGB").save(OUT / "01c-dense.png")
  render_shot1(16.20, icons).convert("RGB").save(OUT / "01d-inhale.png")
  render_shot2(0.95, icons).convert("RGB").save(OUT / "02a-hub.png")
  render_shot2(1.70, icons).convert("RGB").save(OUT / "02b-wire.png")
  render_shot2(3.85, icons).convert("RGB").save(OUT / "02c-three.png")
  render_shot2(6.40, icons).convert("RGB").save(OUT / "02d-hold.png")
  render_shot3(1.20, icons).convert("RGB").save(OUT / "03a-fold.png")
  render_shot3(2.20, icons).convert("RGB").save(OUT / "03b-folded.png")
  render_shot3(3.40, icons).convert("RGB").save(OUT / "03c-glance.png")
  render_shot3(3.90, icons).convert("RGB").save(OUT / "03d-keep.png")
  render_beside(0.85, icons).convert("RGB").save(OUT / "04a-from-glance.png")
  render_beside(2.40, icons).convert("RGB").save(OUT / "04b-beside.png")
  render_beside(4.90, icons).convert("RGB").save(OUT / "04c-choose.png")
  render_shot4(max(0.0, SHOT4 - 0.45), icons).convert("RGB").save(OUT / "04d-mru.png")
  render_close(0.40, icons).convert("RGB").save(OUT / "05a-from-mru.png")
  render_close(1.80, icons).convert("RGB").save(OUT / "05b-type.png")
  render_close(4.20, icons).convert("RGB").save(OUT / "05c-lost.png")
  render_close(8.00, icons).convert("RGB").save(OUT / "05d-mark.png")


def main() -> None:
  OUT.mkdir(parents=True, exist_ok=True)
  icons = load_icons()
  write_stills(icons)
  if "--stills" in sys.argv:
    print("stills", OUT)
    return
  n1 = int(round(DRUM * FPS))
  n2 = int(round(SHOT2 * FPS))
  n3 = int(round(SHOT3 * FPS))
  n4 = int(round(SHOT4 * FPS))
  n5 = int(round(SHOT5 * FPS))
  tmp = Path(tempfile.mkdtemp(prefix="mosaic-gd-"))
  try:
    write_frames("a", n1, render_shot1, icons, tmp)
    write_frames("b", n2, render_shot2, icons, tmp)
    write_frames("c", n3, render_shot3, icons, tmp)
    write_frames("d", n4, render_shot4, icons, tmp)
    write_frames("e", n5, render_shot5, icons, tmp)
    shot1v = tmp / "shot-01-v.mp4"
    shot2v = tmp / "shot-02-v.mp4"
    shot3v = tmp / "shot-03-v.mp4"
    shot4v = tmp / "shot-04-v.mp4"
    shot5v = tmp / "shot-05-v.mp4"
    encode_video(tmp, "a%04d.png", shot1v)
    encode_video(tmp, "b%04d.png", shot2v)
    encode_video(tmp, "c%04d.png", shot3v)
    encode_video(tmp, "d%04d.png", shot4v)
    encode_video(tmp, "e%04d.png", shot5v)
    bel = tmp / "bel.wav"
    write_bel(bel)
    mux_audio(shot1v, OUT / "shot-01.mp4", 0.0, DRUM)
    mux_audio(shot2v, OUT / "shot-02-belong.mp4", DRUM, SHOT2, bel, WAIT_AT)
    mux_audio(shot3v, OUT / "shot-03-keep.mp4", DRUM + KEEP_AT, SHOT3)
    mux_audio(shot4v, OUT / "shot-04-beside.mp4", DRUM + SHOT2, SHOT4)
    mux_audio(shot5v, OUT / "shot-05-close.mp4", DRUM + SHOT2 + SHOT4, SHOT5)
    concat = tmp / "list.txt"
    concat.write_text(f"file '{shot1v}'\nfile '{shot2v}'\nfile '{shot4v}'\nfile '{shot5v}'\n")
    joined = tmp / "joined.mp4"
    subprocess.run(
      ["ffmpeg", "-y", "-f", "concat", "-safe", "0", "-i", str(concat), "-c", "copy", str(joined)],
      check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    mux_audio(joined, OUT / "guitar-drum.mp4", 0.0, TOTAL, bel, DRUM + WAIT_AT)
  finally:
    shutil.rmtree(tmp, ignore_errors=True)
  print(
    f"shot1 {DRUM:.2f}s  shot2 {SHOT2:.2f}s  keep {SHOT3:.2f}s  "
    f"shot4 {SHOT4:.2f}s  close {SHOT5:.2f}s  total {TOTAL:.2f}s"
  )
  print(OUT / "guitar-drum.mp4")


if __name__ == "__main__":
  main()
