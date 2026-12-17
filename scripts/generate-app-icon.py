#!/usr/bin/env python3
"""Writes the Kamp Scout app icon into the asset catalog.

The PNG is generated here so the repository stays text-only. Xcode runs this
before compiling the asset catalog.
"""

import struct
import zlib
from pathlib import Path


def chunk(tag: bytes, data: bytes) -> bytes:
    """Builds one PNG chunk with its length and CRC."""
    crc = zlib.crc32(tag + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)


def icon_png() -> bytes:
    """Returns a 1024x1024 forest-green icon with a simple tent."""
    width = 1024
    height = 1024
    forest = (43, 76, 28, 255)
    light = (232, 220, 186, 255)
    rows: list[bytes] = []
    for y in range(height):
        row = bytearray([0])
        half = int((y - 280) * 0.72) if y >= 280 else -1
        for x in range(width):
            in_tent = 280 <= y <= 760 and abs(x - 512) <= half
            in_door = 560 <= y <= 760 and abs(x - 512) <= 70
            color = light if in_tent and not in_door else forest
            row.extend(color)
        rows.append(bytes(row))
    raw = b"".join(rows)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    return png


def main() -> None:
    """Writes AppIcon.png next to the asset catalog Contents.json."""
    root = Path(__file__).resolve().parents[1]
    destination = (
        root
        / "KampScout"
        / "Assets.xcassets"
        / "AppIcon.appiconset"
        / "AppIcon.png"
    )
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(icon_png())


if __name__ == "__main__":
    main()
