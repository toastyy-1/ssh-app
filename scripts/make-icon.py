#!/usr/bin/env python3
"""Draws the app icon: a tern in flight that is also a terminal prompt. Needs Pillow."""
import math, sys
from PIL import Image, ImageDraw, ImageFilter

S, K = 1024, 4
N = S * K

def lerp(a, b, t): return tuple(round(x + (y - x) * t) for x, y in zip(a, b))

def bez(p, n=80):
    out = []
    for i in range(n + 1):
        t = i / n; u = 1 - t
        out.append(tuple(u**3*p[0][k] + 3*u*u*t*p[1][k] + 3*u*t*t*p[2][k] + t**3*p[3][k] for k in (0, 1)))
    return out

bg = Image.new("RGB", (1, S))
for y in range(S):
    t = y / (S - 1)
    bg.putpixel((0, y), lerp((22, 38, 66), (5, 10, 22), t))
bg = bg.resize((S, S))
glow = Image.new("L", (S, S), 0)
ImageDraw.Draw(glow).ellipse((300, 180, 980, 780), fill=95)
bg.paste(Image.new("RGB", (S, S), (38, 120, 200)), mask=glow.filter(ImageFilter.GaussianBlur(170)))

# Two swept wings meet at the head on the right: ">" and a bird at the same time.
head = (640, 486)
upper = bez([(232, 236), (400, 262), (560, 350), head]) + bez([head, (520, 452), (410, 420), (232, 236)])
lower = bez([(280, 752), (420, 716), (560, 620), head]) + bez([head, (505, 520), (400, 590), (280, 752)])
beak = [(630, 462), (762, 496), (630, 517)]

mask = Image.new("L", (N, N), 0); d = ImageDraw.Draw(mask)
for poly in (upper, lower): d.polygon([(x*K, y*K) for x, y in poly], fill=255)
d.ellipse([c*K for c in (548, 454, 672, 526)], fill=255)
mask = mask.resize((S, S), Image.LANCZOS)
shade = Image.new("RGB", (S, S)); px = ImageDraw.Draw(shade)
for y in range(S): px.line([(0, y), (S, y)], fill=lerp((255, 255, 255), (176, 208, 240), min(1, max(0, (y-236)/520))))

m2 = Image.new("L", (N, N), 0); d = ImageDraw.Draw(m2)
d.polygon([(x*K, y*K) for x, y in beak], fill=255)
d.rounded_rectangle([c*K for c in (596, 704, 812, 752)], radius=24*K, fill=255)
bg.paste(Image.new("RGB", (S, S), (255, 122, 69)), mask=m2.resize((S, S), Image.LANCZOS))
# The head covers the base of the beak.
bg.paste(shade, mask=mask)
bg.save(sys.argv[1])
