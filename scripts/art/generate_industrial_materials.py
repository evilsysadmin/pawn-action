#!/usr/bin/env python3
"""Build small reproducible RGBA wear overlays; no network or third-party packages."""
from __future__ import annotations

import argparse
import hashlib
from pathlib import Path
import struct
import zlib

SIZE = 128
MATERIALS = {"metal": 17, "concrete": 43, "wood": 91}
ROOT = Path(__file__).resolve().parents[2]
DEFAULT_OUT = ROOT / "games/pawn-slug-godot/assets/generated/industrial"


def noise(x: int, y: int, seed: int) -> int:
    n = (x * 374761393 + y * 668265263 + seed * 2246822519) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return (n ^ (n >> 16)) & 255


def field(x: int, y: int, sx: int, sy: int, seed: int) -> int:
    """Periodic integer bilinear noise, with no abrupt tile boundary."""
    gx, fx = divmod(x % SIZE, sx)
    gy, fy = divmod(y % SIZE, sy)
    nx, ny = SIZE // sx, SIZE // sy
    a = noise(gx, gy, seed) * (sx - fx) + noise((gx + 1) % nx, gy, seed) * fx
    b = noise(gx, (gy + 1) % ny, seed) * (sx - fx) + noise((gx + 1) % nx, (gy + 1) % ny, seed) * fx
    return (a * (sy - fy) + b * fy) // (sx * sy)


def pixel(material: str, x: int, y: int) -> tuple[int, int, int, int]:
    seed = MATERIALS[material]
    x, y = x % SIZE, y % SIZE
    grain = noise(x, y, seed)
    if material == "metal":
        value = (2 * field(x, y, 4, 32, seed) + grain + field(x, y, 16, 16, seed + 1)) // 4
        light, dark = (153, 165, 165), (12, 18, 19)
        alpha = min(39, abs(value - 128) // 3 + 4)
    elif material == "concrete":
        value = (field(x, y, 8, 8, seed) + 2 * grain + field(x, y, 32, 32, seed + 1)) // 4
        light, dark = (160, 155, 140), (14, 17, 18)
        alpha = min(45, abs(value - 128) // 2 + 5)
    else:
        value = (3 * field(x, y, 32, 2, seed) + grain) // 4
        light, dark = (186, 152, 100), (25, 16, 10)
        alpha = min(43, abs(value - 128) // 3 + 5)
    return (*(light if value >= 128 else dark), alpha)


def chunk(kind: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def texture(material: str) -> bytes:
    rows = bytearray()
    for y in range(SIZE):
        rows.append(0)
        for x in range(SIZE):
            rows.extend(pixel(material, x, y))
    header = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(bytes(rows), 9)) + chunk(b"IEND", b"")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    for name in MATERIALS:
        data = texture(name)
        # Ensure deterministic output, actual tonal variation, and periodicity.
        assert data == texture(name)
        assert len({pixel(name, x, y) for y in range(16) for x in range(16)}) > 8
        assert all(pixel(name, x, 0) == pixel(name, x, SIZE) for x in range(SIZE))
        assert all(pixel(name, 0, y) == pixel(name, SIZE, y) for y in range(SIZE))
        assert len(data) < 65536
        path = args.out / (name + ".png")
        path.write_bytes(data)
        print(f"{path.name} {len(data)} bytes sha256={hashlib.sha256(data).hexdigest()}")


if __name__ == "__main__":
    main()
