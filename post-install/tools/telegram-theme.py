#!/usr/bin/env python3
"""Build a Telegram Desktop theme (.tdesktop-theme) in the desktop palette.

Usage: telegram-theme.py BASE.tdesktop-theme OUT.tdesktop-theme

BASE is Telegram's own night theme, from
https://raw.githubusercontent.com/telegramdesktop/tdesktop/dev/Telegram/Resources/night.tdesktop-theme Every literal colour in it is mapped onto
the palette: dark backgrounds go to pure black, blues to the accent, reds to
the alert colour, blue-grey text to plain grey. Other hues (green online dots,
orange, ...) are kept. Alpha is always kept. The chat background becomes black.
Works for Telegram Desktop and its forks (AyuGram).
"""
import colorsys
import re
import struct
import sys
import zipfile
import zlib

# Palette, same as gtk.css: background #000000, text #ffffff, accent #0088ff,
# discrete #595959, alert #ff0000.
ACCENT_HUE = colorsys.rgb_to_hls(0x00 / 255, 0x88 / 255, 0xff / 255)[0]
ALERT_HUE = 0.0
BASE_BG_L = 0.13  # lightness of the night theme's main background (#17212b)

# Keys whose mapped colour would vanish against black: the incoming message
# bubble and its selected state keep a visible dark grey.
FIXED = {
    "msgInBg": "#1a1a1a",
    "msgInBgSelected": "#263040",
    "msgOutBg": "#0a3a6b",
    "msgOutBgSelected": "#0e4c8a",
}

COLOR = re.compile(r"#([0-9a-fA-F]{6})([0-9a-fA-F]{2})?\b")


def hexrgb(r, g, b):
    return "#%02x%02x%02x" % tuple(max(0, min(255, round(v * 255))) for v in (r, g, b))


def map_color(rgb):
    r, g, b = (int(rgb[i:i + 2], 16) / 255 for i in (0, 2, 4))
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    deg = h * 360
    if s > 0.4 and l > 0.2 and (deg < 15 or deg > 345):
        return hexrgb(*colorsys.hls_to_rgb(ALERT_HUE, l, 1.0))
    if s > 0.35 and 180 <= deg <= 235 and l >= 0.25:
        return hexrgb(*colorsys.hls_to_rgb(ACCENT_HUE, l, 1.0))
    if (s <= 0.45 or 180 <= deg <= 235) and l < 0.3:
        return hexrgb(*[max(0.0, (l - BASE_BG_L) * 1.3)] * 3)
    if s <= 0.35:
        return hexrgb(l, l, l)
    return "#" + rgb.lower()


def map_line(line):
    key = line.split(":", 1)[0].strip()
    if key in FIXED and ":" in line:
        return re.sub(COLOR, FIXED[key], line, count=1)
    return COLOR.sub(lambda m: map_color(m.group(1)) + (m.group(2) or "").lower(), line)


def black_png(size=8):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    raw = b"".join(b"\x00" + b"\x00\x00\x00" * size for _ in range(size))
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw))
            + chunk(b"IEND", b""))


def main(base, out):
    with zipfile.ZipFile(base) as z:
        colors = z.read("colors.tdesktop-theme").decode()
    mapped = "\n".join(map_line(l) for l in colors.splitlines()) + "\n"
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("colors.tdesktop-theme", mapped)
        z.writestr("tiled.png", black_png())


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
