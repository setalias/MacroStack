#!/usr/bin/env python3
"""Cuts the painted wheel art into game textures.

  media/art/wheel-ring.png      -> media/wheel-ring.tga   (the ring at rest, 512)
  media/art/wheel-ring-lit.png  -> media/wheel-lit.tga    (the band lit, 512, no hub)
  media/art/callout-icons.png   -> media/callout-<name>.tga (16 icons, 128, black made clear)
  (drawn here)                  -> media/wheel-wedge-<n>.tga (the slice of a wheel of n, 256)

Run from the addon's root: python3 tools/make-wheel.py [preview.png]
"""
import math
import sys

import numpy as np
from PIL import Image

OUT, GAP, HUB = 491.0, 230.0, 206.0  # the band's outer and inner edge and the hub, in the 1024 art
BAND_ALPHA, HUB_ALPHA = 0.92, 0.96
# The sheet's icons, row by row. The order in Wheel.ICONS is its own (saved wheels keep it).
NAMES = ["sight", "stack", "kill", "wait", "mana", "flare", "move", "interrupt",
         "sheep", "shield", "heal", "timer", "ready", "horn", "banner", "other"]
COLS = [(16, 240), (268, 498), (518, 751), (782, 1020)]
ROWS = [(13, 245), (262, 504), (523, 747), (778, 1010)]


def radius(size):
    y, x = np.mgrid[0:size, 0:size]
    c = (size - 1) / 2
    return np.hypot(x - c, y - c), x - c, c - y


def edge(r, at, inside):
    """1 inside the circle of radius at (or outside it), with a soft 1.5 px rim."""
    t = np.clip((at - r) / 1.5 + 0.5, 0, 1)
    return t if inside else 1 - t


def shrink(rgb, alpha, size):
    """Resizes with colour weighted by alpha, so clear pixels do not darken the rim."""
    pre = np.dstack([rgb * alpha[..., None], alpha])
    chans = [Image.fromarray(pre[..., i].astype(np.float32), "F").resize((size, size), Image.LANCZOS) for i in range(4)]
    pre = np.dstack([np.asarray(c) for c in chans])
    a = np.clip(pre[..., 3], 0, 1)
    rgb = np.clip(pre[..., :3] / np.maximum(a[..., None], 1e-4), 0, 255)
    rgb[a < 1e-3] = rgb[a >= 1e-3].mean(axis=0) if (a >= 1e-3).any() else 0
    return Image.fromarray(np.dstack([rgb, a * 255]).round().astype(np.uint8), "RGBA")


def ring(path, hub):
    rgb = np.asarray(Image.open(path).convert("RGB")).astype(np.float64)
    r, _, _ = radius(1024)
    alpha = edge(r, OUT, True) * edge(r, GAP, False) * BAND_ALPHA
    if hub:
        alpha = alpha + edge(r, HUB, True) * HUB_ALPHA
    return shrink(rgb, alpha, 512)


def wedge(n, size=256):
    """White over the slice at the top of a wheel of n, soft at its two sides."""
    r, x, y = radius(size)
    if n == 1:
        a = np.ones((size, size))
    else:
        half = math.pi / n
        turn = np.abs(np.arctan2(x, y))
        a = np.clip((half - turn) * r / 1.2 - 1.0, 0, 1)  # a hair's gap between neighbours
    out = np.dstack([np.full((size, size, 3), 255.0), a * 255])
    return Image.fromarray(out.round().astype(np.uint8), "RGBA")


def icons(path):
    sheet = np.asarray(Image.open(path).convert("RGB")).astype(np.float64)
    out = {}
    for j, (top, bottom) in enumerate(ROWS):
        for i, (left, right) in enumerate(COLS):
            side = max(right - left, bottom - top) + 12
            cell = np.zeros((side, side, 3))
            ox, oy = (side - (right - left)) // 2, (side - (bottom - top)) // 2
            cell[oy:oy + bottom - top, ox:ox + right - left] = sheet[top:bottom, left:right]
            # Black becomes clear: over black the icon looks exactly as painted.
            alpha = np.clip(cell.max(axis=2) / 255 * 3.5, 0, 1)
            rgb = np.clip(cell / np.maximum(alpha[..., None], 1e-3), 0, 255)
            out[NAMES[j * 4 + i]] = shrink(rgb, alpha, 128)
    return out


def main():
    base = ring("media/art/wheel-ring.png", True)
    lit = ring("media/art/wheel-ring-lit.png", False)
    base.save("media/wheel-ring.tga")
    lit.save("media/wheel-lit.tga")
    for n in range(1, 9):
        wedge(n).save("media/wheel-wedge-%d.tga" % n)
    cut = icons("media/art/callout-icons.png")
    for name, image in cut.items():
        image.save("media/callout-%s.tga" % name)
    if len(sys.argv) > 1:
        # The wheel of six with its second slice lit, on grass green, at game size and double.
        show = ["sight", "stack", "kill", "wait", "mana", "flare"]
        n, size = len(show), 680
        back = Image.new("RGBA", (size, size), (96, 84, 48, 255))
        back.alpha_composite(base.resize((size, size), Image.LANCZOS))
        mask = wedge(n, 512).rotate(-360 / n, resample=Image.BICUBIC).resize((size, size), Image.LANCZOS)
        glow = lit.resize((size, size), Image.LANCZOS)
        glow.putalpha(Image.fromarray((np.asarray(glow)[..., 3] / 255.0 * np.asarray(mask)[..., 3]).astype(np.uint8)))
        back.alpha_composite(glow)
        mid = (OUT + GAP) / 2 / 1024 * size
        for i, name in enumerate(show):
            angle = i / n * 2 * math.pi
            tile = cut[name].resize((96, 96), Image.LANCZOS)
            back.alpha_composite(tile, (int(size / 2 + mid * math.sin(angle) - 48), int(size / 2 - mid * math.cos(angle) - 56)))
        back.save(sys.argv[1])


main()
