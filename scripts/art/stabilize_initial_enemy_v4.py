#!/usr/bin/env python3
"""Reproducibly align obvious whole-frame X outliers in the initial cast.

Input is the original, hash-pinned v4 bank. Only listed cells are translated;
all other pixels and the canonical foot line are preserved. Outputs are
candidates until the runtime and visual review gates have passed.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
from PIL import Image

EXPECTED = {
    'pawn': '7abbcb1d31f72a4e10c80c0c97c30f8f796f3803ec70943fb4c6a16d3037468e',
    'rook': '68b3160c9d0bad34a85089b86c89ce79274fb3270dc331cff6c8809f164c0d68',
    'scout': '163227d61974fa93887c6051155b83b283e8b5462c346f54b7bd7ca2b0916591',
}
# (row, column): X translation in source pixels; unlisted cells are untouched.
SHIFTS = {
    'pawn': {(0, 6): -32, (1, 3): -40, (1, 4): -45, (2, 6): -31},
    'rook': {(2, 4): -45, (2, 5): -33, (2, 6): -36},
    'scout': {(1, 3): -41, (1, 7): -45, (3, 7): -41},
}
CELL_W, CELL_H, GUARD = 320, 416, 8


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-dir', type=Path, required=True)
    parser.add_argument('--out-dir', type=Path, required=True)
    args = parser.parse_args()
    if args.source_dir.resolve() == args.out_dir.resolve():
        raise SystemExit('source and candidate directories must differ')
    manifest = json.loads((args.source_dir / 'enemy-initial-v4-manifest.json').read_text())
    args.out_dir.mkdir(parents=True, exist_ok=True)
    for item in manifest['types']:
        name = item['type']
        source = args.source_dir / item['page']
        if name not in EXPECTED or digest(source) != EXPECTED[name] or item['sha256'] != EXPECTED[name]:
            raise SystemExit(f'{name}: unexpected source atlas or manifest hash')
        with Image.open(source) as source_image:
            atlas = source_image.convert('RGBA')
        if atlas.size != (2560, 1664):
            raise SystemExit(f'{name}: unexpected page dimensions')
        for (row, col), dx in SHIFTS[name].items():
            left, top = col * CELL_W, row * CELL_H
            cell = atlas.crop((left, top, left + CELL_W, top + CELL_H))
            box = cell.getchannel('A').getbbox()
            if box is None or box[0] + dx < GUARD or box[2] + dx > CELL_W - GUARD:
                raise SystemExit(f'{name} [{row},{col}]: unsafe translation')
            shifted = Image.new('RGBA', cell.size, (0, 0, 0, 0))
            shifted.paste(cell, (dx, 0))
            if shifted.getchannel('A').getbbox()[3] != box[3]:
                raise SystemExit(f'{name} [{row},{col}]: footline changed')
            atlas.paste(shifted, (left, top))
        out = args.out_dir / item['page']
        atlas.save(out, format='PNG', optimize=True)
        item['sha256'] = digest(out)
        print(f'{name}: {len(SHIFTS[name])} cells, sha256={item["sha256"]}')
    (args.out_dir / 'enemy-initial-v4-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')


if __name__ == '__main__':
    main()
