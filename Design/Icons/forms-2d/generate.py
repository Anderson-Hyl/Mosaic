#!/usr/bin/env python3
"""Orthographic 2D feature-form icons. Source of truth for svg/ and png/."""

from __future__ import annotations

import base64
import math
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SVG_DIR = ROOT / "svg"
PNG_DIR = ROOT / "png"

SIZE = 512
THICK = 6
NECK = 16

INK = "#15191F"
WHITE = "#FFFFFF"
SLATE50 = "#F2F5FA"
SLATE100 = "#E1E6ED"
SLATE200 = "#C5CCD6"
SLATE300 = "#A2ABB8"
SLATE400 = "#818B99"
SLATE500 = "#626C7A"
SLATE600 = "#4A5361"
SLATE700 = "#38404D"
SLATE800 = "#29303A"
SLATE900 = "#1E242B"
SLATE950 = "#15191F"
ACCENT = "#2D74CC"
ACCENT400 = "#4492F2"
ACCENT600 = "#235A9E"
AMBER = "#F5B441"
GREEN = "#4FB477"
SUCCESS = "#6FBF8A"
DANGER = "#F26D6A"
STICKY = "#F6E7A2"
STICKY_EDGE = "#D9C05E"
STICKY_INK = "#2E3430"
NAVY = "#15202B"
WIRE = "#4A5361"
HUB_FILL = "url(#faceHub)"
HUB_THICK = "#8FB4E0"

DEFS = """
  <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0%" stop-color="#ffffff" stop-opacity="0.5"/>
    <stop offset="100%" stop-color="#ffffff" stop-opacity="0"/>
  </linearGradient>
  <linearGradient id="faceDark" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0%" stop-color="#2A323C"/>
    <stop offset="100%" stop-color="#1E242B"/>
  </linearGradient>
  <linearGradient id="faceLight" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0%" stop-color="#FFFFFF"/>
    <stop offset="100%" stop-color="#F3F6FA"/>
  </linearGradient>
  <linearGradient id="faceNavy" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0%" stop-color="#1C2A44"/>
    <stop offset="100%" stop-color="#15202B"/>
  </linearGradient>
  <linearGradient id="faceSticky" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0%" stop-color="#FBF1C0"/>
    <stop offset="100%" stop-color="#F6E7A2"/>
  </linearGradient>
  <linearGradient id="faceHub" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0%" stop-color="#E7F1FC"/>
    <stop offset="100%" stop-color="#D4E5F8"/>
  </linearGradient>
  <linearGradient id="facePlate" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0%" stop-color="#F5F8FC"/>
    <stop offset="100%" stop-color="#E3EAF3"/>
  </linearGradient>
  <linearGradient id="faceBlue" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0%" stop-color="#5A9EF5"/>
    <stop offset="100%" stop-color="#2D74CC"/>
  </linearGradient>
  <filter id="lift" x="-40%" y="-25%" width="180%" height="180%">
    <feDropShadow dx="0" dy="10" stdDeviation="12" flood-color="#15191F" flood-opacity="0.16"/>
  </filter>
  <filter id="liftSoft" x="-40%" y="-25%" width="180%" height="180%">
    <feDropShadow dx="0" dy="6" stdDeviation="8" flood-color="#15191F" flood-opacity="0.12"/>
  </filter>
"""


class Ctx:
  def __init__(self, prefix: str = "") -> None:
    self.n = 0
    self.prefix = prefix

  def id(self, prefix: str = "i") -> str:
    self.n += 1
    return f"{self.prefix}{prefix}{self.n}"


def wrap(body: str, size: int = SIZE) -> str:
  return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 {size} {size}" width="{size}" height="{size}" fill="none">
  <defs>{DEFS}
  </defs>
  {body}
</svg>
'''


def plate(
  c: Ctx,
  x: float,
  y: float,
  w: float,
  h: float,
  r: float,
  fill: str,
  thick: str = SLATE950,
  stroke: str | None = None,
  shadow: str | None = "lift",
  sheen: bool = True,
  t: float = THICK,
) -> str:
  i = c.id()
  clip = f"clip{i}"
  st = f' stroke="{stroke}" stroke-width="1.25"' if stroke else ""
  filt = f' filter="url(#{shadow})"' if shadow else ""
  sheen_el = ""
  if sheen:
    sheen_el = f'''
      <clipPath id="{clip}"><rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r:.1f}"/></clipPath>
      <rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h * 0.28:.1f}" fill="url(#sheen)" clip-path="url(#{clip})" opacity="0.35"/>'''
  return f'''<g>
      <rect x="{x:.1f}" y="{y + t:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r:.1f}" fill="{thick}"/>
      <rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r:.1f}" fill="{fill}"{st}{filt}/>{sheen_el}
    </g>'''


def disc(
  c: Ctx,
  cx: float,
  cy: float,
  r: float,
  fill: str = HUB_FILL,
  thick: str = HUB_THICK,
  stroke: str = ACCENT,
  sw: float = 5,
  shadow: str | None = "lift",
  sheen: bool = True,
  t: float = THICK,
) -> str:
  i = c.id()
  clip = f"dclip{i}"
  filt = f' filter="url(#{shadow})"' if shadow else ""
  sheen_el = ""
  if sheen:
    sheen_el = f'''
      <clipPath id="{clip}"><circle cx="{cx:.1f}" cy="{cy:.1f}" r="{r:.1f}"/></clipPath>
      <ellipse cx="{cx:.1f}" cy="{cy - r * 0.38:.1f}" rx="{r * 0.72:.1f}" ry="{r * 0.38:.1f}" fill="url(#sheen)" clip-path="url(#{clip})" opacity="0.4"/>'''
  return f'''<g>
      <circle cx="{cx:.1f}" cy="{cy + t:.1f}" r="{r:.1f}" fill="{thick}"/>
      <circle cx="{cx:.1f}" cy="{cy:.1f}" r="{r:.1f}" fill="{fill}" stroke="{stroke}" stroke-width="{sw}"{filt}/>{sheen_el}
    </g>'''


def clip_rect(c: Ctx, x: float, y: float, w: float, h: float, r: float) -> tuple[str, str]:
  i = c.id("c")
  return i, f'<clipPath id="{i}"><rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r:.1f}"/></clipPath>'


def chrome(clip: str, x: float, y: float, w: float, h: float, fill: str) -> str:
  return f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" fill="{fill}" clip-path="url(#{clip})"/>'


def bars(x: float, y: float, widths: list[float], h: float = 8, gap: float = 14, fill: str = SLATE300, r: float = 3) -> str:
  parts = []
  for i, w in enumerate(widths):
    parts.append(
      f'<rect x="{x:.1f}" y="{y + i * (h + gap):.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r:.1f}" fill="{fill}"/>'
    )
  return "\n      ".join(parts)


def toward(cx: float, cy: float, r: float, tx: float, ty: float, neck: float = NECK) -> tuple[tuple[float, float], tuple[float, float]]:
  dx, dy = tx - cx, ty - cy
  length = math.hypot(dx, dy) or 1
  u = (dx / length, dy / length)
  s = (cx + r * u[0], cy + r * u[1])
  n = (s[0] + neck * u[0], s[1] + neck * u[1])
  return s, n


def circuit_pts(s: tuple[float, float], n: tuple[float, float], t: tuple[float, float]) -> list[tuple[float, float]]:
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


def rounded_polyline(pts: list[tuple[float, float]], r: float = 14) -> str:
  if len(pts) == 2:
    (x0, y0), (x1, y1) = pts
    return f"M{x0:.1f},{y0:.1f} L{x1:.1f},{y1:.1f}"

  def sub(a: tuple[float, float], b: tuple[float, float]) -> tuple[float, float]:
    return (a[0] - b[0], a[1] - b[1])

  def add(a: tuple[float, float], b: tuple[float, float]) -> tuple[float, float]:
    return (a[0] + b[0], a[1] + b[1])

  def mul(a: tuple[float, float], s: float) -> tuple[float, float]:
    return (a[0] * s, a[1] * s)

  def norm(v: tuple[float, float]) -> tuple[float, float]:
    length = math.hypot(*v)
    return (0.0, 0.0) if length == 0 else (v[0] / length, v[1] / length)

  parts = [f"M{pts[0][0]:.1f},{pts[0][1]:.1f}"]
  for i in range(1, len(pts) - 1):
    a, b, c = pts[i - 1], pts[i], pts[i + 1]
    v_in = norm(sub(b, a))
    v_out = norm(sub(c, b))
    d_in = math.hypot(*sub(b, a))
    d_out = math.hypot(*sub(c, b))
    rr = min(r, d_in * 0.45, d_out * 0.45)
    p1 = sub(b, mul(v_in, rr))
    p2 = add(b, mul(v_out, rr))
    parts.append(f"L{p1[0]:.1f},{p1[1]:.1f}")
    parts.append(f"Q{b[0]:.1f},{b[1]:.1f} {p2[0]:.1f},{p2[1]:.1f}")
  last = pts[-1]
  parts.append(f"L{last[0]:.1f},{last[1]:.1f}")
  return " ".join(parts)


def wire(pts: list[tuple[float, float]], width: float = 5, color: str = WIRE, opacity: float = 0.82, r: float = 14) -> str:
  d = rounded_polyline(pts, r)
  return (
    f'<path d="{d}" stroke="{color}" stroke-width="{width}" stroke-linecap="round" '
    f'stroke-linejoin="round" opacity="{opacity}" fill="none"/>'
  )


def waiting_arc(cx: float, cy: float, r: float, a0: float = -78, a1: float = 18, width: float = 8) -> str:
  def pt(deg: float) -> tuple[float, float]:
    rad = math.radians(deg)
    return cx + r * math.cos(rad), cy + r * math.sin(rad)

  x0, y0 = pt(a0)
  x1, y1 = pt(a1)
  large = 1 if abs(a1 - a0) > 180 else 0
  d = f"M{x0:.1f},{y0:.1f} A{r:.1f},{r:.1f} 0 {large} 1 {x1:.1f},{y1:.1f}"
  return (
    f'<path d="{d}" stroke="{AMBER}" stroke-width="{width}" stroke-linecap="round" fill="none"/>'
  )


def tile_box() -> tuple[float, float, float, float, float]:
  return 92, 92, 328, 328, 28


def icon_mark(c: Ctx) -> str:
  x, y, w, h, r = 76, 80, 360, 352, 52
  grid = []
  step = 24
  for gx in range(int(x + 18), int(x + w - 10), step):
    grid.append(
      f'<line x1="{gx}" y1="{y + 14}" x2="{gx}" y2="{y + h - 14}" stroke="#C5D0DE" stroke-width="1.2"/>'
    )
  for gy in range(int(y + 18), int(y + h - 10), step):
    grid.append(
      f'<line x1="{x + 14}" y1="{gy}" x2="{x + w - 14}" y2="{gy}" stroke="#C5D0DE" stroke-width="1.2"/>'
    )
  cid, clip = clip_rect(c, x, y, w, h, r)
  return f"""
    {plate(c, x, y, w, h, r, "url(#facePlate)", thick="#C5D0DE", stroke="#D3DCE6")}
    {clip}
    <g clip-path="url(#{cid})">
      {"".join(grid)}
    </g>
    {plate(c, 108, 112, 132, 132, 26, "url(#faceLight)", thick=SLATE200, stroke=SLATE100, shadow="liftSoft", t=5)}
    {plate(c, 256, 108, 148, 196, 26, "url(#faceLight)", thick=SLATE200, stroke=SLATE100, shadow="liftSoft", t=5)}
    {plate(c, 108, 268, 232, 118, 26, "url(#faceBlue)", thick=ACCENT600, shadow="liftSoft", t=5)}
  """


def icon_shell(c: Ctx) -> str:
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  return f"""
    {plate(c, x, y, w, h, r, SLATE900, thick=SLATE950, stroke=SLATE800, sheen=False)}
    {clip}
    {chrome(cid, x, y, w, 44, "#2A323C")}
    <rect x="{x + 36}" y="{y + 78}" width="196" height="8" rx="4" fill="{SLATE700}"/>
    <rect x="{x + 36}" y="{y + 102}" width="148" height="8" rx="4" fill="{SLATE700}"/>
    <rect x="{x + 36}" y="{y + 168}" width="14" height="34" rx="3.5" fill="{SUCCESS}"/>
    <rect x="{x + 62}" y="{y + 178}" width="132" height="10" rx="5" fill="{SLATE600}"/>
  """


def icon_agent(c: Ctx) -> str:
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  return f"""
    {plate(c, x, y, w, h, r, SLATE900, thick=SLATE950, stroke=SLATE800, sheen=False)}
    {clip}
    {chrome(cid, x, y, w, 44, "#2A323C")}
    <circle cx="{x + 32}" cy="{y + 22}" r="8" fill="{AMBER}"/>
    {bars(x + 36, y + 92, [220, 168, 132], h=12, gap=22, fill=SLATE600)}
  """


AGENT_TOOLS = {
  "agent-claude": "#D97757",
  "agent-codex": "#10A37F",
  "agent-grok": "#F2F5FA",
}

_glyph_href: dict[str, str] = {}


def stamp_glyphs() -> None:
  dest = Path(tempfile.mkdtemp(prefix="mosaic-sf-"))
  try:
    subprocess.run(["swift", str(ROOT / "stamp_symbols.swift"), str(dest)], check=True)
    for name in AGENT_TOOLS:
      raw = (dest / f"{name}.png").read_bytes()
      _glyph_href[name] = "data:image/png;base64," + base64.b64encode(raw).decode("ascii")
  finally:
    shutil.rmtree(dest, ignore_errors=True)


def icon_agent_tool(c: Ctx, name: str) -> str:
  color = AGENT_TOOLS[name]
  href = _glyph_href[name]
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  glyph = 236
  gx = x + (w - glyph) / 2
  gy = y + 28 + (h - 28 - glyph) / 2
  return f"""
    {plate(c, x, y, w, h, r, SLATE900, thick=SLATE950, stroke=SLATE800, sheen=False)}
    {clip}
    {chrome(cid, x, y, w, 44, "#2A323C")}
    <circle cx="{x + 32}" cy="{y + 22}" r="8" fill="{color}"/>
    <image href="{href}" xlink:href="{href}" x="{gx:.1f}" y="{gy:.1f}" width="{glyph}" height="{glyph}"/>
  """


def icon_agent_claude(c: Ctx) -> str:
  return icon_agent_tool(c, "agent-claude")


def icon_agent_codex(c: Ctx) -> str:
  return icon_agent_tool(c, "agent-codex")


def icon_agent_grok(c: Ctx) -> str:
  return icon_agent_tool(c, "agent-grok")


def icon_note(c: Ctx) -> str:
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  return f"""
    {plate(c, x, y, w, h, r, "url(#faceLight)", thick=SLATE200, stroke=SLATE100)}
    {clip}
    {chrome(cid, x, y, w, 44, SLATE50)}
    <rect x="{x + 28}" y="{y + 18}" width="120" height="10" rx="5" fill="{SLATE300}"/>
    {bars(x + 36, y + 88, [248, 248, 200, 156], h=12, gap=22, fill=SLATE200)}
  """


def icon_text(c: Ctx) -> str:
  x, y, w, h, r = 76, 186, 360, 140, 22
  return f"""
    {plate(c, x, y, w, h, r, "url(#faceLight)", thick=SLATE200, stroke=SLATE100)}
    {bars(x + 36, y + 44, [260, 180], h=14, gap=22, fill=SLATE300)}
  """


def icon_sticky(c: Ctx) -> str:
  x, y, w, h, r = tile_box()
  return f"""
    {plate(c, x, y, w, h, r, "url(#faceSticky)", thick=STICKY_EDGE, stroke=STICKY_EDGE)}
    <g opacity="0.28">
      {bars(x + 40, y + 92, [236, 188, 140], h=12, gap=24, fill=STICKY_INK)}
    </g>
  """


def icon_git(c: Ctx) -> str:
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  split = x + 128
  rows = []
  for i, (fill, bar) in enumerate(
    ((SLATE100, 72), (ACCENT, 84), (SLATE100, 60))
  ):
    yy = y + 70 + i * 58
    bg = "rgba(45,116,204,0.14)" if fill == ACCENT else "transparent"
    rows.append(
      f'<rect x="{x + 12}" y="{yy}" width="108" height="44" rx="8" fill="{bg}"/>'
      f'<rect x="{x + 24}" y="{yy + 16}" width="{bar}" height="10" rx="5" fill="{fill if fill != ACCENT else ACCENT400}"/>'
    )
  hunks = []
  for i, col in enumerate((DANGER, DANGER, SUCCESS, SUCCESS, SLATE200)):
    hunks.append(
      f'<rect x="{split + 24}" y="{y + 78 + i * 36}" width="{90 if i % 2 == 0 else 70}" height="10" rx="5" fill="{col}" opacity="0.9"/>'
    )
  return f"""
    {plate(c, x, y, w, h, r, "url(#faceLight)", thick=SLATE200, stroke=SLATE100)}
    {clip}
    {chrome(cid, x, y, w, 44, SLATE50)}
    <rect x="{x + 28}" y="{y + 18}" width="96" height="10" rx="5" fill="{SLATE300}"/>
    <line x1="{split}" y1="{y + 44}" x2="{split}" y2="{y + h}" stroke="{SLATE100}" stroke-width="1.5"/>
    <g clip-path="url(#{cid})">
      {"".join(rows)}
      {"".join(hunks)}
    </g>
  """


def icon_files(c: Ctx) -> str:
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  split = x + 128
  tree = []
  for i, (indent, width, col) in enumerate(
    ((0, 78, SLATE400), (14, 70, ACCENT400), (14, 56, SLATE300), (0, 64, SLATE400))
  ):
    tree.append(
      f'<rect x="{x + 24 + indent}" y="{y + 72 + i * 50}" width="{width}" height="10" rx="5" fill="{col}"/>'
    )
  return f"""
    {plate(c, x, y, w, h, r, "url(#faceLight)", thick=SLATE200, stroke=SLATE100)}
    {clip}
    {chrome(cid, x, y, w, 44, SLATE50)}
    <rect x="{x + 28}" y="{y + 18}" width="88" height="10" rx="5" fill="{SLATE300}"/>
    <line x1="{split}" y1="{y + 44}" x2="{split}" y2="{y + h}" stroke="{SLATE100}" stroke-width="1.5"/>
    <g clip-path="url(#{cid})">
      {"".join(tree)}
      <rect x="{split + 22}" y="{y + 78}" width="154" height="196" rx="12" fill="{SLATE50}" stroke="{SLATE100}"/>
      <rect x="{split + 40}" y="{y + 104}" width="118" height="10" rx="5" fill="{SLATE200}"/>
      <rect x="{split + 40}" y="{y + 128}" width="86" height="10" rx="5" fill="{SLATE200}"/>
    </g>
  """


def icon_code(c: Ctx) -> str:
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  lines = [
    (ACCENT400, 168),
    (SLATE500, 240),
    (SUCCESS, 132),
    (SLATE500, 210),
    (AMBER, 96),
    (SLATE500, 184),
  ]
  body = []
  for i, (col, width) in enumerate(lines):
    body.append(
      f'<rect x="{x + 36}" y="{y + 78 + i * 36}" width="{width}" height="10" rx="5" fill="{col}" opacity="0.92"/>'
    )
  return f"""
    {plate(c, x, y, w, h, r, SLATE900, thick=SLATE950, stroke=SLATE800, sheen=False)}
    {clip}
    {chrome(cid, x, y, w, 44, "#2A323C")}
    <g clip-path="url(#{cid})">{"".join(body)}</g>
  """


def icon_web(c: Ctx) -> str:
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  return f"""
    {plate(c, x, y, w, h, r, "url(#faceLight)", thick=SLATE200, stroke=SLATE100)}
    {clip}
    {chrome(cid, x, y, w, 56, SLATE50)}
    <rect x="{x + 20}" y="{y + 14}" width="{w - 40}" height="28" rx="14" fill="{WHITE}" stroke="{SLATE100}"/>
    <circle cx="{x + 40}" cy="{y + 28}" r="5" fill="{ACCENT400}"/>
    <rect x="{x + 54}" y="{y + 23}" width="160" height="10" rx="5" fill="{SLATE200}"/>
    <g clip-path="url(#{cid})">
      <rect x="{x + 28}" y="{y + 84}" width="{w - 56}" height="88" rx="12" fill="{SLATE100}"/>
      <rect x="{x + 28}" y="{y + 188}" width="148" height="108" rx="12" fill="{SLATE100}"/>
      <rect x="{x + 192}" y="{y + 188}" width="108" height="108" rx="12" fill="{SLATE100}"/>
    </g>
  """


def icon_window(c: Ctx) -> str:
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  return f"""
    {plate(c, x, y, w, h, r, SLATE900, thick=SLATE950, stroke=SLATE800, sheen=False)}
    {clip}
    {chrome(cid, x, y, w, 44, "#2C333C")}
    <circle cx="{x + 28}" cy="{y + 22}" r="7" fill="#FF5F57"/>
    <circle cx="{x + 52}" cy="{y + 22}" r="7" fill="#FEBC2E"/>
    <circle cx="{x + 76}" cy="{y + 22}" r="7" fill="#28C840"/>
    <g clip-path="url(#{cid})">
      <rect x="{x + 28}" y="{y + 72}" width="{w - 56}" height="196" rx="12" fill="#252B34"/>
      <rect x="{x + 48}" y="{y + 96}" width="180" height="10" rx="5" fill="{SLATE700}"/>
      <rect x="{x + 48}" y="{y + 124}" width="132" height="10" rx="5" fill="{SLATE700}"/>
    </g>
  """


def icon_image(c: Ctx) -> str:
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  return f"""
    {plate(c, x, y, w, h, r, "url(#faceLight)", thick=SLATE200, stroke=SLATE100)}
    {clip}
    <g clip-path="url(#{cid})">
      <rect x="{x}" y="{y}" width="{w}" height="150" fill="#D7E6F7"/>
      <circle cx="{x + 250}" cy="{y + 78}" r="28" fill="{AMBER}"/>
      <path d="M{x},{y + 210} L{x + 110},{y + 132} L{x + 190},{y + 176} L{x + 328},{y + 96} L{x + w},{y + 168} L{x + w},{y + h} L{x},{y + h} Z" fill="#8FB4D9"/>
      <path d="M{x},{y + 268} L{x + 80},{y + 220} L{x + 200},{y + 252} L{x + w},{y + 188} L{x + w},{y + h} L{x},{y + h} Z" fill="#6F97C4"/>
    </g>
  """


def icon_rain(c: Ctx) -> str:
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  glyphs = []
  cols = [0.18, 0.34, 0.5, 0.66, 0.82]
  for i, fx in enumerate(cols):
    px = x + w * fx
    for j in range(7):
      opacity = 0.25 + ((i + j) % 4) * 0.18
      glyphs.append(
        f'<rect x="{px:.1f}" y="{y + 56 + j * 36:.1f}" width="7" height="16" rx="2" fill="{SUCCESS}" opacity="{opacity:.2f}"/>'
      )
  return f"""
    {plate(c, x, y, w, h, r, NAVY, thick=INK, stroke="#1A2740", sheen=False)}
    {clip}
    <g clip-path="url(#{cid})">{"".join(glyphs)}</g>
  """


def icon_hub(c: Ctx) -> str:
  return disc(c, 256, 250, 148, sw=7)


def icon_hub_waiting(c: Ctx) -> str:
  return f"""
    {disc(c, 256, 250, 148, sw=7)}
    {waiting_arc(256, 250, 148, width=12)}
  """


def icon_waiting(c: Ctx) -> str:
  x, y, w, h, r = 64, 196, 384, 120, 60
  return f"""
    {plate(c, x, y, w, h, r, "url(#faceLight)", thick=SLATE200, stroke=SLATE100)}
    <circle cx="{x + 60}" cy="{y + h / 2}" r="18" fill="{AMBER}"/>
    <rect x="{x + 100}" y="{y + 40}" width="168" height="14" rx="7" fill="{SLATE300}"/>
    <rect x="{x + 100}" y="{y + 66}" width="108" height="12" rx="6" fill="{SLATE200}"/>
  """


def icon_status(c: Ctx, dot: str, tag: str | None = None, ring: bool = False) -> str:
  x, y, w, h, r = tile_box()
  cid, clip = clip_rect(c, x, y, w, h, r)
  mark = f'<circle cx="{x + 32}" cy="{y + 22}" r="10" fill="{dot}"/>'
  if ring:
    mark = (
      f'<circle cx="{x + 32}" cy="{y + 22}" r="16" fill="none" stroke="{dot}" stroke-width="3.5" opacity="0.32"/>'
      + mark
    )
  tag_el = ""
  if tag:
    tag_el = f'<rect x="{x + 52}" y="{y + 11}" width="78" height="22" rx="11" fill="{tag}" opacity="0.32"/>'
  return f"""
    {plate(c, x, y, w, h, r, SLATE900, thick=SLATE950, stroke=SLATE800, sheen=False)}
    {clip}
    {chrome(cid, x, y, w, 44, "#2A323C")}
    {mark}
    {tag_el}
    {bars(x + 36, y + 92, [220, 168, 132], h=12, gap=22, fill=SLATE600)}
  """


def icon_quiet(c: Ctx) -> str:
  return icon_status(c, SLATE400)


def icon_running(c: Ctx) -> str:
  return icon_status(c, ACCENT400, ring=True)


def icon_succeeded(c: Ctx) -> str:
  return icon_status(c, GREEN, tag=GREEN)


def icon_failed(c: Ctx) -> str:
  return icon_status(c, DANGER, tag=DANGER)


def icon_mru(c: Ctx) -> str:
  left = (52, 178, 128, 156, 18)
  mid = (154, 128, 204, 256, 22)
  right = (332, 178, 128, 156, 18)
  return f"""
    {plate(c, *left, "url(#faceLight)", thick=SLATE200, stroke=SLATE100, shadow="liftSoft", t=4)}
    <circle cx="{left[0] + 22}" cy="{left[1] + 24}" r="7" fill="{SLATE300}"/>
    <rect x="{left[0] + 16}" y="{left[1] + 56}" width="88" height="8" rx="4" fill="{SLATE200}"/>
    {plate(c, *right, "url(#faceLight)", thick=SLATE200, stroke=SLATE100, shadow="liftSoft", t=4)}
    <circle cx="{right[0] + 22}" cy="{right[1] + 24}" r="7" fill="{SLATE300}"/>
    <rect x="{right[0] + 16}" y="{right[1] + 56}" width="88" height="8" rx="4" fill="{SLATE200}"/>
    {plate(c, *mid, "url(#faceLight)", thick=SLATE200, stroke=ACCENT, t=5)}
    <rect x="{mid[0] - 4}" y="{mid[1] - 4}" width="{mid[2] + 8}" height="{mid[3] + 8}" rx="26" fill="none" stroke="{ACCENT400}" stroke-width="4"/>
    <circle cx="{mid[0] + 28}" cy="{mid[1] + 28}" r="9" fill="{AMBER}"/>
    <rect x="{mid[0] + 48}" y="{mid[1] + 22}" width="96" height="12" rx="6" fill="{SLATE300}"/>
    <rect x="{mid[0] + 24}" y="{mid[1] + 68}" width="148" height="10" rx="5" fill="{SLATE200}"/>
    <rect x="{mid[0] + 24}" y="{mid[1] + 92}" width="112" height="10" rx="5" fill="{SLATE200}"/>
  """


def icon_palette(c: Ctx) -> str:
  x, y, w, h, r = 76, 78, 360, 356, 26
  row_y = (y + 132, y + 204, y + 276)
  dots = (AMBER, SLATE300, SLATE300)
  washes = ("rgba(45,116,204,0.12)", "transparent", "transparent")
  rows = []
  for yy, dot, wash in zip(row_y, dots, washes):
    rows.append(
      f'<rect x="{x + 20}" y="{yy:.1f}" width="{w - 40}" height="56" rx="12" fill="{wash}"/>'
      f'<circle cx="{x + 52}" cy="{yy + 28:.1f}" r="8" fill="{dot}"/>'
      f'<rect x="{x + 72}" y="{yy + 18:.1f}" width="196" height="10" rx="5" fill="{SLATE300}"/>'
      f'<rect x="{x + 72}" y="{yy + 34:.1f}" width="132" height="8" rx="4" fill="{SLATE200}"/>'
    )
  return f"""
    {plate(c, x, y, w, h, r, "url(#faceLight)", thick=SLATE200, stroke=SLATE100)}
    <rect x="{x + 22}" y="{y + 22}" width="{w - 44}" height="40" rx="20" fill="{SLATE50}" stroke="{SLATE100}"/>
    <circle cx="{x + 46}" cy="{y + 40}" r="7" fill="none" stroke="{SLATE400}" stroke-width="2.5"/>
    <path d="M{x + 51},{y + 45} L{x + 58},{y + 52}" stroke="{SLATE400}" stroke-width="2.5" stroke-linecap="round"/>
    <rect x="{x + 64}" y="{y + 37}" width="180" height="10" rx="5" fill="{SLATE200}"/>
    {"".join(rows)}
  """


def mini_agent(c: Ctx, x: float, y: float, w: float, h: float, r: float = 14, t: float = 4) -> str:
  cid, clip = clip_rect(c, x, y, w, h, r)
  return f"""
    {plate(c, x, y, w, h, r, SLATE900, thick=SLATE950, stroke=SLATE800, shadow="liftSoft", t=t, sheen=False)}
    {clip}
    {chrome(cid, x, y, w, 22, "#2A323C")}
    <circle cx="{x + 16}" cy="{y + 11}" r="5" fill="{AMBER}"/>
    {bars(x + 14, y + 36, [w * 0.62, w * 0.42], h=7, gap=10, fill=SLATE600, r=2.5)}
  """


def mini_shell(c: Ctx, x: float, y: float, w: float, h: float, r: float = 14, t: float = 4) -> str:
  cid, clip = clip_rect(c, x, y, w, h, r)
  return f"""
    {plate(c, x, y, w, h, r, SLATE900, thick=SLATE950, stroke=SLATE800, shadow="liftSoft", t=t, sheen=False)}
    {clip}
    {chrome(cid, x, y, w, 22, "#2A323C")}
    <rect x="{x + 16}" y="{y + 44}" width="8" height="22" rx="2.5" fill="{SUCCESS}"/>
    <rect x="{x + 32}" y="{y + 50}" width="{w * 0.42:.1f}" height="8" rx="4" fill="{SLATE700}"/>
  """


def mini_note(c: Ctx, x: float, y: float, w: float, h: float, r: float = 14, t: float = 4) -> str:
  cid, clip = clip_rect(c, x, y, w, h, r)
  return f"""
    {plate(c, x, y, w, h, r, "url(#faceLight)", thick=SLATE200, stroke=SLATE100, shadow="liftSoft", t=t)}
    {clip}
    {chrome(cid, x, y, w, 22, SLATE50)}
    {bars(x + 14, y + 36, [w * 0.7, w * 0.7, w * 0.48], h=7, gap=10, fill=SLATE200, r=2.5)}
  """


def mini_git(c: Ctx, x: float, y: float, w: float, h: float, r: float = 14, t: float = 4) -> str:
  cid, clip = clip_rect(c, x, y, w, h, r)
  split = x + w * 0.38
  return f"""
    {plate(c, x, y, w, h, r, "url(#faceLight)", thick=SLATE200, stroke=SLATE100, shadow="liftSoft", t=t)}
    {clip}
    {chrome(cid, x, y, w, 22, SLATE50)}
    <line x1="{split:.1f}" y1="{y + 22}" x2="{split:.1f}" y2="{y + h}" stroke="{SLATE100}" stroke-width="1.25"/>
    <g clip-path="url(#{cid})">
      <rect x="{x + 10}" y="{y + 40}" width="{w * 0.28:.1f}" height="8" rx="3" fill="{SLATE300}"/>
      <rect x="{x + 10}" y="{y + 56}" width="{w * 0.22:.1f}" height="8" rx="3" fill="{ACCENT400}"/>
      <rect x="{split + 10:.1f}" y="{y + 40}" width="{w * 0.36:.1f}" height="7" rx="3" fill="{DANGER}" opacity="0.85"/>
      <rect x="{split + 10:.1f}" y="{y + 54}" width="{w * 0.28:.1f}" height="7" rx="3" fill="{SUCCESS}" opacity="0.9"/>
      <rect x="{split + 10:.1f}" y="{y + 68}" width="{w * 0.32:.1f}" height="7" rx="3" fill="{SUCCESS}" opacity="0.9"/>
    </g>
  """


def icon_connect(c: Ctx) -> str:
  cx, cy, hr = 256, 252, 86
  agent = (208, 52, 96, 70)
  shell = (368, 292, 100, 74)
  note = (44, 292, 100, 74)
  a_t = (agent[0] + agent[2] / 2, agent[1] + agent[3])
  s_t = (shell[0], shell[1] + 24)
  n_t = (note[0] + note[2], note[1] + 24)
  a_s, a_n = toward(cx, cy, hr, *a_t, neck=14)
  s_s, s_n = toward(cx, cy, hr, *s_t, neck=14)
  n_s, n_n = toward(cx, cy, hr, *n_t, neck=14)
  return f"""
    {wire(circuit_pts(a_s, a_n, a_t), width=5.5, r=12)}
    {wire(circuit_pts(s_s, s_n, s_t), width=5.5, r=12)}
    {wire(circuit_pts(n_s, n_n, n_t), width=5.5, r=12)}
    {disc(c, cx, cy, hr, sw=6)}
    {waiting_arc(cx, cy, hr, width=8)}
    {mini_agent(c, *agent)}
    {mini_shell(c, *shell)}
    {mini_note(c, *note)}
  """


def icon_belong(c: Ctx) -> str:
  cx, cy, hr = 128, 256, 72
  agent = (250, 58, 206, 112)
  git = (272, 196, 206, 128)
  shell = (236, 348, 206, 100)
  a_t = (agent[0], agent[1] + 22)
  g_t = (git[0], git[1] + 24)
  s_t = (shell[0], shell[1] + 22)
  a_s, a_n = toward(cx, cy, hr, *a_t)
  g_s, g_n = toward(cx, cy, hr, *g_t)
  s_s, s_n = toward(cx, cy, hr, *s_t)
  return f"""
    {wire(circuit_pts(a_s, a_n, a_t), width=5, r=14)}
    {wire(circuit_pts(g_s, g_n, g_t), width=5, r=14)}
    {wire(circuit_pts(s_s, s_n, s_t), width=5, r=14)}
    {disc(c, cx, cy, hr, sw=5.5)}
    {waiting_arc(cx, cy, hr, a0=-70, a1=22, width=8)}
    {mini_agent(c, *agent, r=16)}
    {mini_git(c, *git, r=16)}
    {mini_shell(c, *shell, r=16)}
  """


def icon_fold(c: Ctx) -> str:
  ghost = plate(
    c, 118, 118, 276, 276, 36, "url(#faceLight)", thick=SLATE200, stroke=SLATE100, shadow="liftSoft", t=5
  )
  return f"""
    {ghost}
    {disc(c, 256, 250, 132, sw=7)}
  """


def icon_wire(c: Ctx) -> str:
  cx, cy, hr = 118, 256, 52
  tile = (292, 168, 156, 176)
  t = (tile[0], tile[1] + 28)
  s, n = toward(cx, cy, hr, *t, neck=18)
  return f"""
    {wire(circuit_pts(s, n, t), width=7, r=16, opacity=0.9)}
    {disc(c, cx, cy, hr, sw=5, shadow="liftSoft")}
    {mini_agent(c, *tile, r=18, t=5)}
  """


def icon_glance(c: Ctx) -> str:
  back = (96, 128, 240, 220, 22)
  front = (176, 168, 240, 220, 22)
  return f"""
    {plate(c, *back, "url(#faceLight)", thick=SLATE200, stroke=SLATE100, shadow="liftSoft", t=5)}
    <circle cx="{back[0] + 28}" cy="{back[1] + 28}" r="8" fill="{DANGER}"/>
    <rect x="{back[0] + 48}" y="{back[1] + 22}" width="96" height="10" rx="5" fill="{SLATE300}"/>
    <rect x="{back[0] + 24}" y="{back[1] + 64}" width="160" height="10" rx="5" fill="{SLATE200}"/>
    {plate(c, *front, "url(#faceLight)", thick=SLATE200, stroke=SLATE100, t=5)}
    <circle cx="{front[0] + 28}" cy="{front[1] + 28}" r="8" fill="{GREEN}"/>
    <rect x="{front[0] + 48}" y="{front[1] + 22}" width="110" height="10" rx="5" fill="{SLATE300}"/>
    <rect x="{front[0] + 24}" y="{front[1] + 64}" width="176" height="10" rx="5" fill="{SLATE200}"/>
    <rect x="{front[0] + 24}" y="{front[1] + 88}" width="132" height="10" rx="5" fill="{SLATE200}"/>
  """


ICONS = {
  "mark": icon_mark,
  "shell": icon_shell,
  "agent": icon_agent,
  "agent-claude": icon_agent_claude,
  "agent-codex": icon_agent_codex,
  "agent-grok": icon_agent_grok,
  "note": icon_note,
  "text": icon_text,
  "sticky": icon_sticky,
  "git": icon_git,
  "files": icon_files,
  "code": icon_code,
  "web": icon_web,
  "window": icon_window,
  "image": icon_image,
  "rain": icon_rain,
  "hub": icon_hub,
  "hub-waiting": icon_hub_waiting,
  "connect": icon_connect,
  "belong": icon_belong,
  "fold": icon_fold,
  "wire": icon_wire,
  "waiting": icon_waiting,
  "quiet": icon_quiet,
  "running": icon_running,
  "succeeded": icon_succeeded,
  "failed": icon_failed,
  "glance": icon_glance,
  "mru": icon_mru,
  "palette": icon_palette,
}

STALE = ("drops", "noise")

ORDER = list(ICONS.keys())


def write_icons() -> None:
  SVG_DIR.mkdir(parents=True, exist_ok=True)
  PNG_DIR.mkdir(parents=True, exist_ok=True)
  stamp_glyphs()
  for name in STALE:
    (SVG_DIR / f"{name}.svg").unlink(missing_ok=True)
    (PNG_DIR / f"{name}.png").unlink(missing_ok=True)
  for name, fn in ICONS.items():
    (SVG_DIR / f"{name}.svg").write_text(wrap(fn(Ctx(prefix=name))), encoding="utf-8")


def contact_sheet() -> str:
  cols = 6
  cell = 560
  rows = math.ceil(len(ORDER) / cols)
  width = cols * cell
  height = rows * cell
  tiles = []
  for i, name in enumerate(ORDER):
    col, row = i % cols, i // cols
    ox, oy = col * cell, row * cell
    body = ICONS[name](Ctx(prefix=name))
    tiles.append(
      f'<g transform="translate({ox + (cell - SIZE) / 2},{oy + (cell - SIZE) / 2})">{body}</g>'
    )
  return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 {width} {height}" width="{width}" height="{height}" fill="none">
  <defs>{DEFS}</defs>
  <rect width="100%" height="100%" fill="{SLATE50}"/>
  {"".join(tiles)}
</svg>
'''


def rasterize() -> None:
  PNG_DIR.mkdir(parents=True, exist_ok=True)
  rsvg = shutil.which("rsvg-convert")
  if not rsvg:
    raise SystemExit("rsvg-convert not found")
  for svg in sorted(SVG_DIR.glob("*.svg")):
    out = PNG_DIR / f"{svg.stem}.png"
    subprocess.run([rsvg, "-w", "1024", "-h", "1024", str(svg), "-o", str(out)], check=True)
  sheet = ROOT / "contact-sheet.svg"
  sheet.write_text(contact_sheet(), encoding="utf-8")
  cols = 6
  rows = math.ceil(len(ORDER) / cols)
  subprocess.run(
    [rsvg, "-w", str(cols * 560), "-h", str(rows * 560), str(sheet), "-o", str(PNG_DIR / "contact-sheet.png")],
    check=True,
  )


def main() -> None:
  write_icons()
  rasterize()
  print(f"wrote {len(ICONS)} icons → {SVG_DIR.relative_to(ROOT)} / {PNG_DIR.relative_to(ROOT)}")


if __name__ == "__main__":
  main()
