#!/usr/bin/env python3
"""Shot 1 · plates A → B → B denser → C. 2D forms, 1920×1080, 36 fps."""

from __future__ import annotations

import math
import shutil
import subprocess
import tempfile
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[4]
ICONS = ROOT / "Design" / "Icons" / "forms-2d" / "png"
OUT = Path(__file__).resolve().parent

W, H = 1920, 1080
FPS = 36
FLOOR = (242, 245, 250, 255)
CX, CY = W / 2, H / 2

MARK_SIZE = 268
TOKEN = 150
INNER_R = 248
OUTER_R = 392

T_MARK = 0.0
T_INNER = 1.0
T_OUTER = 2.4
T_INHALE = 3.2
T_END = 4.6
POP_INNER = 0.32
POP_OUTER = 0.22
INHALE_DUR = 1.0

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


def ease_out(t: float) -> float:
  t = max(0.0, min(1.0, t))
  return 1.0 - (1.0 - t) ** 3


def ease_in(t: float) -> float:
  t = max(0.0, min(1.0, t))
  return t * t


def polar(radius: float, deg: float) -> tuple[float, float]:
  rad = math.radians(deg - 90.0)
  return CX + radius * math.cos(rad), CY + radius * math.sin(rad)


def load_icons() -> dict[str, Image.Image]:
  names = {"mark", *(n for n, _, _ in INNER), *(n for n, _, _ in OUTER)}
  out: dict[str, Image.Image] = {}
  for name in names:
    im = Image.open(ICONS / f"{name}.png").convert("RGBA")
    im.thumbnail((384, 384), Image.Resampling.LANCZOS)
    out[name] = im
  return out


def paste(
  canvas: Image.Image,
  icon: Image.Image,
  x: float,
  y: float,
  size: float,
  opacity: float,
  scale: float,
) -> None:
  if opacity <= 0.002 or scale <= 0.02:
    return
  s = max(2, int(size * scale))
  im = icon.resize((s, s), Image.Resampling.LANCZOS)
  if opacity < 0.999:
    alpha = im.getchannel("A").point(lambda p, o=opacity: int(p * o))
    im.putalpha(alpha)
  canvas.alpha_composite(im, (int(x - s / 2), int(y - s / 2)))


def token_state(t: float, appear: float, pop: float, ox: float, oy: float) -> tuple[float, float, float, float]:
  if t < appear:
    return ox, oy, 0.0, 0.42
  if t < T_INHALE:
    p = ease_out((t - appear) / pop)
    return ox, oy, p, 0.42 + 0.58 * p
  u = ease_in((t - T_INHALE) / INHALE_DUR)
  x = ox + (CX - ox) * u
  y = oy + (CY - oy) * u
  return x, y, max(0.0, 1.0 - u * 1.05), 1.0 - 0.82 * u


def mark_state(t: float) -> tuple[float, float]:
  if t < 0.45:
    p = ease_out(t / 0.45)
    return p, 0.90 + 0.10 * p
  if t < T_INHALE:
    return 1.0, 1.0
  u = (t - T_INHALE) / INHALE_DUR
  swell = math.sin(min(1.0, u) * math.pi) * 0.06
  return 1.0, 1.0 + swell


def render_frame(t: float, icons: dict[str, Image.Image]) -> Image.Image:
  canvas = Image.new("RGBA", (W, H), FLOOR)
  op, sc = mark_state(t)
  paste(canvas, icons["mark"], CX, CY, MARK_SIZE, op, sc)

  for i, (name, deg, mul) in enumerate(INNER):
    ox, oy = polar(INNER_R, deg)
    x, y, opacity, scale = token_state(t, T_INNER + i * 0.145, POP_INNER, ox, oy)
    paste(canvas, icons[name], x, y, TOKEN * mul, opacity, scale)

  for i, (name, deg, mul) in enumerate(OUTER):
    ox, oy = polar(OUTER_R, deg)
    x, y, opacity, scale = token_state(t, T_OUTER + i * 0.082, POP_OUTER, ox, oy)
    paste(canvas, icons[name], x, y, TOKEN * mul, opacity, scale)

  return canvas


def main() -> None:
  icons = load_icons()
  n = int(round(T_END * FPS))
  stills = {
    "01a-icon.png": 0.80,
    "01b-ring.png": 2.28,
    "01c-dense.png": 3.14,
    "01d-inhale.png": 4.02,
  }
  tmp = Path(tempfile.mkdtemp(prefix="mosaic-shot01-"))
  try:
    for i in range(n):
      t = i / FPS
      render_frame(t, icons).convert("RGB").save(tmp / f"f{i:04d}.png", optimize=False)
    for name, t in stills.items():
      render_frame(t, icons).convert("RGB").save(OUT / name, optimize=True)
    mp4 = OUT / "shot-01.mp4"
    subprocess.run(
      [
        "ffmpeg", "-y",
        "-framerate", str(FPS),
        "-i", str(tmp / "f%04d.png"),
        "-c:v", "libx264",
        "-pix_fmt", "yuv420p",
        "-crf", "15",
        "-movflags", "+faststart",
        str(mp4),
      ],
      check=True,
      stdout=subprocess.DEVNULL,
      stderr=subprocess.DEVNULL,
    )
  finally:
    shutil.rmtree(tmp, ignore_errors=True)
  print(f"wrote {n} frames → {mp4.relative_to(ROOT)}")


if __name__ == "__main__":
  main()
