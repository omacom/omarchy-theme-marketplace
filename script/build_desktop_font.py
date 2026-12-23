#!/usr/bin/env python3
"""Builds app/assets/fonts/omarchy-mock-*.woff2, the font of the theme page's desktop mock.

    pip install fonttools brotli
    python3 script/build_desktop_font.py [directory with JetBrainsMonoNerdFont-*.ttf]

A subset of JetBrains Mono Nerd Font (OFL, icons MIT/OFL/Apache), Omarchy's default font: ASCII plus
whatever data/desktop/*.txt uses, so run it again after adding a character there. As foot does, box
drawing, blocks and braille are drawn to fill the terminal's cell (7 x 16.5 at 12px) instead of
taken from the font, so lines join across rows. Ligatures are left out: foot has none.
"""
import glob
import math
import os
import re
import sys

from fontTools import subset
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = sys.argv[1] if len(sys.argv) > 1 else "/usr/share/fonts/TTF"
OUT = os.path.join(ROOT, "app/assets/fonts")

ADVANCE = 600               # the font's own, per 1000 units
CELL = 7 / 12 * 1000        # the cell's width at 12px, after the mock's letter-spacing
HEIGHT = 16.5 / 12 * 1000   # and its height
TOP, BOTTOM = 360 + HEIGHT / 2, 360 - HEIGHT / 2
MX, MY, LINE = CELL / 2, 360, 84

used = set(re.sub(r"«[^»]*»", "", "".join(open(f, encoding="utf-8").read() for f in glob.glob(f"{ROOT}/data/desktop/*.txt"))))
chars = {chr(c) for c in range(0x20, 0x7F)} | used | {"…"}
chars.discard("\n")


def rect(pen, x0, y0, x1, y1):
    pen.moveTo((round(x0), round(y0)))
    for x, y in ((x0, y1), (x1, y1), (x1, y0)):
        pen.lineTo((round(x), round(y)))
    pen.closePath()


# Which sides of the cell each line character reaches: left, right, up, down.
LINES = {"─": "lr", "│": "ud", "┌": "rd", "┐": "ld", "└": "ru", "┘": "lu", "├": "rud", "┤": "lud", "┬": "lrd", "┴": "lru", "┼": "lrud"}
ARCS = {"╭": (1, -1), "╮": (-1, -1), "╰": (1, 1), "╯": (-1, 1)}
DOTS = [(0, 0), (0, 1), (0, 2), (1, 0), (1, 1), (1, 2), (0, 3), (1, 3)]


def draw(ch, pen):
    h = LINE / 2
    if ch in LINES:
        s = LINES[ch]
        if "l" in s or "r" in s:
            rect(pen, 0 if "l" in s else MX - h, MY - h, ADVANCE if "r" in s else MX + h, MY + h)
        if "u" in s or "d" in s:
            rect(pen, MX - h, BOTTOM if "d" in s else MY - h, MX + h, TOP if "u" in s else MY + h)
    elif ch in ARCS:
        dx, dy = ARCS[ch]
        r = MX
        cx, cy = MX + dx * r, MY + dy * r
        a = [math.pi * i / 16 for i in range(9)]
        outer = [(cx - dx * (r + h) * math.cos(t), cy - dy * (r + h) * math.sin(t)) for t in a]
        inner = [(cx - dx * (r - h) * math.cos(t), cy - dy * (r - h) * math.sin(t)) for t in a]
        points = outer + inner[::-1]
        area = sum(x0 * y1 - x1 * y0 for (x0, y0), (x1, y1) in zip(points, points[1:] + points[:1]))
        if area > 0:
            points.reverse()
        pen.moveTo(tuple(map(round, points[0])))
        for p in points[1:]:
            pen.lineTo(tuple(map(round, p)))
        pen.closePath()
        rect(pen, MX - h, min(cy, TOP if dy > 0 else BOTTOM), MX + h, max(cy, TOP if dy > 0 else BOTTOM))
        if dx > 0:
            rect(pen, cx, MY - h, ADVANCE, MY + h)
    elif ch == "█":
        rect(pen, 0, BOTTOM, CELL, TOP)
    elif ch == "■":
        rect(pen, 0, 360 - 290, CELL + 8, 360 + 290)
    elif ch == "↵":  # not in the font; foot takes it from a fallback
        rect(pen, 430, 260, 500, 640)
        rect(pen, 180, 260, 500, 330)
        pen.moveTo((60, 295))
        pen.lineTo((250, 450))
        pen.lineTo((250, 140))
        pen.closePath()
    elif 0x2800 <= ord(ch) <= 0x28FF:
        for bit, (col, row) in enumerate(DOTS):
            if (ord(ch) - 0x2800) >> bit & 1:
                x, y = CELL * (0.25 + 0.5 * col), TOP - HEIGHT * (0.125 + 0.25 * row)
                rect(pen, x - 44, y - 44, x + 44, y + 44)
    else:
        return False
    return True


for style in ("Regular", "Bold", "Italic"):
    font = TTFont(f"{SOURCE}/JetBrainsMonoNerdFont-{style}.ttf")
    missing = [c for c in chars if ord(c) not in font.getBestCmap() and not draw(c, TTGlyphPen(None))]
    if missing:
        sys.exit(f"{style} has no glyph for: {missing}")
    options = subset.Options(layout_features=[], hinting=False, name_IDs=[1, 2, 13, 14], notdef_outline=True)
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=[ord(c) for c in chars])
    subsetter.subset(font)

    order = font.getGlyphOrder()
    for ch in sorted(chars):
        pen = TTGlyphPen(None)
        if not draw(ch, pen):
            continue
        name = font.getBestCmap().get(ord(ch), f"uni{ord(ch):04X}")
        if name not in order:
            order.append(name)
        font["glyf"].glyphs[name] = pen.glyph()
        font["glyf"].glyphs[name].recalcBounds(font["glyf"])
        font["hmtx"][name] = (ADVANCE, getattr(font["glyf"].glyphs[name], "xMin", 0))
        for table in font["cmap"].tables:
            if table.isUnicode():
                table.cmap[ord(ch)] = name
    font.setGlyphOrder(order)
    font["glyf"].glyphOrder = order

    # A background fills its row, as in a terminal: the content area is the cell's height.
    hhea = font["hhea"]
    hhea.ascent, hhea.descent, hhea.lineGap = round(TOP), round(BOTTOM), 0
    os2 = font["OS/2"]
    os2.sTypoAscender, os2.sTypoDescender, os2.sTypoLineGap = round(TOP), round(BOTTOM), 0
    os2.usWinAscent, os2.usWinDescent = round(TOP), round(-BOTTOM)
    font.flavor = "woff2"
    path = f"{OUT}/omarchy-mock-{style.lower()}.woff2"
    font.save(path)
    print(path, os.path.getsize(path), "bytes")
