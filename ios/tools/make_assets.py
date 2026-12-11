#!/usr/bin/env python3
"""Generate Maps3 icons and launch images. Author: yangrandeza. MIT License."""

import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "Resources"
BG = (14, 28, 42, 255)
PIN = (70, 168, 230, 255)
HOLE = (14, 28, 42, 255)


def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def write_png(path, width, height, rgba_rows):
    raw = bytearray()
    for row in rgba_rows:
        raw.append(0)
        raw.extend(row)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def pin_pixel(nx, ny):
    dx = nx - 0.50
    dy = ny - 0.38
    if dx * dx + dy * dy <= 0.048:
        if dx * dx + dy * dy <= 0.012:
            return HOLE
        return PIN
    # Triangle from the bottom of the circle down to the tip.
    if 0.40 <= ny <= 0.86:
        half = (0.86 - ny) / 0.48 * 0.16
        if abs(dx) <= half:
            return PIN
    return BG


def icon_rows(size):
    rows = []
    for y in range(size):
        row = bytearray()
        ny = y / max(size - 1, 1)
        for x in range(size):
            nx = x / max(size - 1, 1)
            row.extend(pin_pixel(nx, ny))
        rows.append(row)
    return rows


def launch_rows(width, height):
    box = max(int(min(width, height) * 0.22), 1)
    emblem = icon_rows(box)
    left = (width - box) // 2
    top = (height - box) // 2
    pixel = bytes(BG)
    rows = []
    for y in range(height):
        if top <= y < top + box:
            row = bytearray(pixel * left)
            row.extend(emblem[y - top])
            row.extend(pixel * (width - left - box))
            rows.append(row)
        else:
            rows.append(bytearray(pixel * width))
    return rows


def main():
    ROOT.mkdir(parents=True, exist_ok=True)
    icons = {
        "AppIcon76x76.png": 76,
        "AppIcon76x76@2x.png": 152,
    }
    for name, size in icons.items():
        write_png(ROOT / name, size, size, icon_rows(size))
        print(name)
    launches = {
        "Launch-iPad-Portrait.png": (768, 1024),
        "Launch-iPad-Portrait@2x.png": (1536, 2048),
        "Launch-iPad-Landscape.png": (1024, 768),
        "Launch-iPad-Landscape@2x.png": (2048, 1536),
    }
    for name, (width, height) in launches.items():
        write_png(ROOT / name, width, height, launch_rows(width, height))
        print(name, width, height)


if __name__ == "__main__":
    main()
