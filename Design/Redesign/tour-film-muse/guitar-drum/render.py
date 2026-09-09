#!/usr/bin/env python3
"""Guitar intro (shot 1) + first drum loop (belong). 1920×1080 36fps."""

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
ACCENT_TOP = (111, 175, 247, 255)
ACCENT_BOT = (45, 116, 204, 255)
SLATE50 = (242, 245, 250, 255)
SLATE100 = (225, 230, 237, 255)
SLATE200 = (197, 204, 214, 255)
SLATE300 = (162, 171, 184, 255)
THICK_FILL = (197, 204, 214, 255)
GRID_MAJOR = (197, 204, 214, 255)
GRID_MINOR = (225, 230, 237, 255)

DRUM = 17.34
BAR = 2.35
SHOT2 = 8 * BAR
TOTAL = DRUM + SHOT2

MARK_SIZE = 268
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
T_UNFOLD = 16.05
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

BELONG_NOTE = (1288.0, 540.0, 680.0, 208.0)
STAMP_NOTE = (400.0, 900.0, 460.0, 176.0)


def ease_out(t: float) -> float:
  t = max(0.0, min(1.0, t))
  return 1.0 - (1.0 - t) ** 3


def ease_in(t: float) -> float:
  t = max(0.0, min(1.0, t))
  return t * t


def ease_in_out(t: float) -> float:
  t = max(0.0, min(1.0, t))
  return t * t * (3.0 - 2.0 * t)


def polar(radius: float, deg: float) -> tuple[float, float]:
  rad = math.radians(deg - 90.0)
  return CX + radius * math.cos(rad), CY + radius * math.sin(rad)


def toward(cx: float, cy: float, r: float, tx: float, ty: float, neck: float = 28.0):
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
    return pts
  ndx, ndy = n[0] - s[0], n[1] - s[1]
  if abs(ndx) >= abs(ndy):
    pts.append((n[0], t[1]))
  else:
    pts.append((t[0], n[1]))
  pts.append(t)
  return pts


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


def token_state(t: float, appear: float, pop: float, ox: float, oy: float, inhale_t: float, inhale_dur: float):
  if t < appear:
    return ox, oy, 0.0, 0.42
  if t < inhale_t:
    p = ease_out((t - appear) / pop)
    return ox, oy, p, 0.42 + 0.58 * p
  u = ease_in((t - inhale_t) / inhale_dur)
  x = ox + (CX - ox) * u
  y = oy + (CY - oy) * u
  return x, y, max(0.0, 1.0 - u * 1.05), 1.0 - 0.82 * u


def mark_state(t: float) -> tuple[float, float]:
  if t < T_MARK:
    return 0.0, 0.9
  if t < T_MARK + 0.55:
    p = ease_out((t - T_MARK) / 0.55)
    return p, 0.90 + 0.10 * p
  if t < T_UNFOLD:
    return 1.0, 1.0
  u = unfold_u(t)
  fade = 1.0 - ease_in(max(0.0, (u - 0.22) / 0.52))
  return fade, 14.0 ** u


def unfold_u(t: float) -> float:
  if t < T_UNFOLD:
    return 0.0
  return ease_in((t - T_UNFOLD) / max(0.001, DRUM - T_UNFOLD))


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
  glow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
  letters = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
  cursor = name_x
  for i, ch in enumerate(name):
    p = letter_p(t, T_NAME, i, stagger=0.055, dur=0.34)
    adv = name_fnt.getlength(ch)
    if p > 0.002:
      dy = (1.0 - p) * 16.0
      bb = name_fnt.getbbox(ch)
      gw = max(2, int(adv) + 8)
      gh = max(2, bb[3] - bb[1] + 28)
      mask = Image.new("L", (gw, gh), 0)
      ImageDraw.Draw(mask).text((-bb[0] + 2, -bb[1] + 6), ch, font=name_fnt, fill=int(255 * p))
      grad = accent_band(gw, gh)
      grad.putalpha(mask)
      letters.alpha_composite(grad, (int(cursor + bb[0] - 2), int(name_y + dy + bb[1] - 6)))
      ImageDraw.Draw(glow).text((cursor, name_y + dy), ch, font=name_fnt, fill=(ACCENT[0], ACCENT[1], ACCENT[2], int(160 * p)))
    cursor += adv
  glow = glow.filter(ImageFilter.GaussianBlur(12))
  glow.putalpha(glow.getchannel("A").point(lambda a, h=hold: int(a * 0.50 * h)))
  letters.putalpha(letters.getchannel("A").point(lambda a, h=hold: int(a * h)))
  canvas.alpha_composite(glow)
  canvas.alpha_composite(letters)


_accent_band: Image.Image | None = None


def accent_band(w: int, h: int) -> Image.Image:
  global _accent_band
  if _accent_band is None or _accent_band.size[1] < h:
    src = Image.new("RGB", (4, max(h, 160)))
    pix = src.load()
    hh = src.size[1]
    for yy in range(hh):
      a = yy / max(1, hh - 1)
      pix[0, yy] = pix[1, yy] = pix[2, yy] = pix[3, yy] = (
        int(ACCENT_TOP[0] + (ACCENT_BOT[0] - ACCENT_TOP[0]) * a),
        int(ACCENT_TOP[1] + (ACCENT_BOT[1] - ACCENT_TOP[1]) * a),
        int(ACCENT_TOP[2] + (ACCENT_BOT[2] - ACCENT_TOP[2]) * a),
      )
    _accent_band = src
  return _accent_band.resize((w, h), Image.Resampling.BILINEAR).convert("RGBA")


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


def draw_canvas_grid(canvas: Image.Image, opacity: float) -> None:
  if opacity <= 0.01:
    return
  grid = Image.new("RGBA", (W, H), (0, 0, 0, 0))
  d = ImageDraw.Draw(grid)
  minor_a = int(140 * opacity)
  major_a = int(190 * opacity)
  minor = (GRID_MINOR[0], GRID_MINOR[1], GRID_MINOR[2], minor_a)
  major = (GRID_MAJOR[0], GRID_MAJOR[1], GRID_MAJOR[2], major_a)
  step = 50
  for x in range(0, W + 1, step):
    col = major if x % 200 == 0 else minor
    d.line([(x, 0), (x, H)], fill=col, width=1)
  for y in range(0, H + 1, step):
    col = major if y % 200 == 0 else minor
    d.line([(0, y), (W, y)], fill=col, width=1)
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


def render_shot1(t: float, icons) -> Image.Image:
  canvas = Image.new("RGBA", (W, H), FLOOR)
  u = unfold_u(t)
  grid_op = 0.0 if u < 0.18 else ease_out((u - 0.18) / 0.55)
  draw_canvas_grid(canvas, min(1.0, grid_op))
  mx, my = mark_center(t)
  op, sc = mark_state(t)
  paste_mark(canvas, icons["mark"], mx, my, op, sc)
  inhale_dur = max(0.35, T_UNFOLD - T_INHALE)
  if t < T_UNFOLD:
    for i, (name, deg, mul) in enumerate(INNER):
      ox, oy = polar(INNER_R, deg)
      x, y, opacity, scale = token_state(t, T_INNER + i * 0.42, POP_INNER, ox, oy, T_INHALE, inhale_dur)
      paste(canvas, icons, name, x, y, TOKEN * mul, opacity, scale)
    for i, (name, deg, mul) in enumerate(OUTER):
      ox, oy = polar(OUTER_R, deg)
      x, y, opacity, scale = token_state(t, T_OUTER + i * 0.38, POP_OUTER, ox, oy, T_INHALE, inhale_dur)
      paste(canvas, icons, name, x, y, TOKEN * mul, opacity, scale)
    for i, (name, deg, mul) in enumerate(MODELS):
      ox, oy = polar(MODEL_R, deg)
      x, y, opacity, scale = token_state(t, T_MODELS + i * 0.34, POP_MODEL, ox, oy, T_INHALE, inhale_dur)
      paste(canvas, icons, name, x, y, TOKEN * mul, opacity, scale)
  draw_wordmark(canvas, t, mx, my)
  if u < 0.12:
    draw_typewriter(canvas, t)
  return canvas


def wire_progress(t: float, t0: float, dur: float = 1.15) -> float:
  if t < t0:
    return 0.0
  return ease_out((t - t0) / dur)


def draw_wire(layer: Image.Image, pts: list[tuple[float, float]], progress: float, width: int = 7) -> None:
  if progress <= 0.01:
    return
  sampled = sample_path(pts, 2.5)
  n = max(2, int(len(sampled) * min(1.0, progress)))
  draw = ImageDraw.Draw(layer)
  seq = sampled[:n]
  draw.line(seq, fill=WIRE, width=width, joint="curve")
  x, y = seq[0]
  r = width // 2 + 1
  draw.ellipse((x - r, y - r, x + r, y + r), fill=WIRE)
  x, y = seq[-1]
  draw.ellipse((x - r, y - r, x + r, y + r), fill=WIRE)


def member_path(hx, hy, hs, tile) -> list[tuple[float, float]]:
  tx, ty, ts = tile
  ax, ay = left_anchor(tx, ty, ts)
  s, n = toward(hx, hy, hub_radius(hs), ax, ay, neck=32)
  return circuit_pts(s, n, (ax, ay))


def render_shot2(t: float, icons) -> Image.Image:
  canvas = Image.new("RGBA", (W, H), FLOOR)
  draw_canvas_grid(canvas, 1.0 - 0.72 * ease_out(min(1.0, t / 1.85)))
  wires = Image.new("RGBA", (W, H), (0, 0, 0, 0))
  hx, hy, hs = HUB
  members = [
    (0.55, 1.55, AGENT, "agent"),
    (2.90, 3.90, GIT, "git"),
    (5.25, 6.25, SHELL, "shell"),
  ]
  for t0, t1, tile, _name in members:
    draw_wire(wires, member_path(hx, hy, hs, tile), wire_progress(t, t0, t1 - t0))
  canvas.alpha_composite(wires)

  hop, hsc = pop_in(t, 0.0, 0.42)
  swell = 1.0
  if t < 0.55:
    swell = 1.0 + (1.0 - ease_out(t / 0.55)) * 0.08
  hub_name = "hub-waiting" if t >= 8.4 else "hub"
  if 8.0 <= t < 8.4:
    paste(canvas, icons, "hub", hx, hy, hs, hop, hsc * swell)
    a = ease_out((t - 8.0) / 0.4)
    paste(canvas, icons, "hub-waiting", hx, hy, hs, hop * a, hsc * swell)
  else:
    paste(canvas, icons, hub_name, hx, hy, hs, hop, hsc * swell)

  bop, bsc = pop_in(t, 0.38, 0.40)
  bop *= fade_out(t, 2.48, 0.50)
  if bop > 0.002:
    bim, bor = belong_note()
    paste_layer(canvas, bim, BELONG_NOTE[0], BELONG_NOTE[1], bop, bsc, bor)

  for t0, _t1, tile, name in members:
    tx, ty, ts = tile
    op, sc = pop_in(t, t0 + 0.55, 0.40)
    paste(canvas, icons, name, tx, ty, ts, op, sc)

  sop, ssc = pop_in(t, 13.35, 0.46)
  if sop > 0.002:
    sim, sor = stamp_note()
    paste_layer(canvas, sim, STAMP_NOTE[0], STAMP_NOTE[1], sop, ssc, sor)

  if t > 12.0:
    push = 1.0 + min(0.035, (t - 12.0) * 0.004)
    if push > 1.0:
      grown = canvas.resize((int(W * push), int(H * push)), Image.Resampling.BILINEAR)
      gx = (grown.size[0] - W) // 2
      gy = (grown.size[1] - H) // 2
      canvas = grown.crop((gx, gy, gx + W, gy + H))
  return canvas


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


def mux_audio(video: Path, dest: Path, start: float, duration: float) -> None:
  if not MUSIC.exists():
    shutil.copy(video, dest)
    return
  subprocess.run(
    [
      "ffmpeg", "-y",
      "-i", str(video),
      "-ss", f"{start:.3f}", "-t", f"{duration:.3f}", "-i", str(MUSIC),
      "-filter:a", "volume=-5dB",
      "-map", "0:v", "-map", "1:a",
      "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-shortest",
      "-movflags", "+faststart",
      str(dest),
    ],
    check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
  )


def write_stills(icons) -> None:
  render_shot1(1.80, icons).convert("RGB").save(OUT / "01a-icon.png")
  render_shot1(6.4, icons).convert("RGB").save(OUT / "01b-ring.png")
  render_shot1(13.4, icons).convert("RGB").save(OUT / "01c-dense.png")
  render_shot1(16.95, icons).convert("RGB").save(OUT / "01d-inhale.png")
  render_shot2(1.35, icons).convert("RGB").save(OUT / "02a-hub.png")
  render_shot2(2.2, icons).convert("RGB").save(OUT / "02b-wire.png")
  render_shot2(7.2, icons).convert("RGB").save(OUT / "02c-three.png")
  render_shot2(16.0, icons).convert("RGB").save(OUT / "02d-hold.png")


def main() -> None:
  OUT.mkdir(parents=True, exist_ok=True)
  icons = load_icons()
  write_stills(icons)
  if "--stills" in sys.argv:
    print("stills", OUT)
    return
  n1 = int(round(DRUM * FPS))
  n2 = int(round(SHOT2 * FPS))
  tmp = Path(tempfile.mkdtemp(prefix="mosaic-gd-"))
  try:
    write_frames("a", n1, render_shot1, icons, tmp)
    write_frames("b", n2, render_shot2, icons, tmp)
    shot1v = tmp / "shot-01-v.mp4"
    shot2v = tmp / "shot-02-v.mp4"
    encode_video(tmp, "a%04d.png", shot1v)
    encode_video(tmp, "b%04d.png", shot2v)
    mux_audio(shot1v, OUT / "shot-01.mp4", 0.0, DRUM)
    mux_audio(shot2v, OUT / "shot-02-belong.mp4", DRUM, SHOT2)
    concat = tmp / "list.txt"
    concat.write_text(f"file '{shot1v}'\nfile '{shot2v}'\n")
    joined = tmp / "joined.mp4"
    subprocess.run(
      ["ffmpeg", "-y", "-f", "concat", "-safe", "0", "-i", str(concat), "-c", "copy", str(joined)],
      check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    mux_audio(joined, OUT / "guitar-drum.mp4", 0.0, TOTAL)
  finally:
    shutil.rmtree(tmp, ignore_errors=True)
  print(f"shot1 {DRUM:.2f}s  shot2 {SHOT2:.2f}s  total {TOTAL:.2f}s")
  print(OUT / "guitar-drum.mp4")


if __name__ == "__main__":
  main()
