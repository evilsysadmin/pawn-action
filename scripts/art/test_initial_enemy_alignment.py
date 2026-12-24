#!/usr/bin/env python3
"""Reject visible horizontal jumps in the initial enemy animation bank."""
from pathlib import Path
import unittest
from PIL import Image, ImageChops, ImageStat

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / 'games/pawn-slug-godot/assets/enemies-v4'
# Compare the torso, excluding leg stride and most muzzle-flash variation.
CASES = {
    'pawn': {0: (6,), 1: (3, 4), 2: (6,)},
    'rook': {2: (4, 5, 6)},
    'scout': {1: (3, 7), 3: (7,)},
}


def best_torso_shift(reference: Image.Image, candidate: Image.Image) -> int:
    reference = reference.getchannel('A').crop((60, 235, 220, 325))
    alpha = candidate.getchannel('A')
    scores = []
    for dx in range(-65, 66):
        shifted = ImageChops.offset(alpha, dx, 0).crop((60, 235, 220, 325))
        score = ImageStat.Stat(ImageChops.difference(reference, shifted)).mean[0]
        scores.append((score, abs(dx), dx))
    return min(scores)[2]


class InitialEnemyAlignmentTest(unittest.TestCase):
    def test_outlier_frames_keep_torso_near_row_anchor(self):
        for actor, rows in CASES.items():
            with Image.open(ASSETS / f'enemy-{actor}-initial-v4.png') as image:
                atlas = image.convert('RGBA')
            for row, columns in rows.items():
                def cell(col):
                    return atlas.crop((col * 320, row * 416, (col + 1) * 320, (row + 1) * 416))
                reference = cell(0)
                for col in columns:
                    with self.subTest(actor=actor, row=row, frame=col):
                        shift = best_torso_shift(reference, cell(col))
                        self.assertLessEqual(abs(shift), 16, f'{actor} row {row} frame {col} shifts by {shift}px')


if __name__ == '__main__':
    unittest.main()
