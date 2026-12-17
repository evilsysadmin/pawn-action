import sys
import unittest
from pathlib import Path

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts" / "art"))
import pawn_action_crouch_walk_gate as gate


def pose(phase=0, dy=0, upper_shift=0, static=False):
    image = Image.new("RGBA", (256, 256))
    draw = ImageDraw.Draw(image)
    # Synthetic silhouette only, not a production sprite.
    draw.rectangle((82 + upper_shift, 99 + dy, 165 + upper_shift, 175 + dy), fill="white")
    shift = [0, 4, 8, 12, 16, 11, 6, 2][phase] if not static else 0
    draw.rectangle((95 - shift, 176 + dy, 118 - shift, 230 + dy), fill="white")
    draw.rectangle((130 + shift, 176 + dy, 153 + shift, 230 + dy), fill="white")
    return image


def bank(make=pose):
    strip = Image.new("RGBA", (2048, 256))
    for phase in range(8):
        strip.paste(make(phase), (256 * phase, 0))
    return strip


class CrouchWalkTests(unittest.TestCase):
    def test_articulated_fixture_passes_screen_not_visual_review(self):
        result = gate.check_cycle(pose(), bank())
        self.assertTrue(result["screenPassed"], result)
        self.assertFalse(result["visualApproval"])
        self.assertEqual(result["distinctLowerPhases"], 8)

    def test_static_slide_rejected(self):
        result = gate.check_cycle(pose(), bank(lambda n: pose(n, static=True)))
        self.assertFalse(result["screenPassed"])
        self.assertEqual(result["distinctLowerPhases"], 1)

    def test_whole_body_bob_rejected(self):
        result = gate.check_cycle(pose(), bank(lambda n: pose(n, dy=n * 2, static=True)))
        self.assertFalse(result["screenPassed"])
        self.assertTrue(any("foot drifts" in msg for msg in result["failures"]))

    def test_upper_body_drift_rejected(self):
        result = gate.check_cycle(pose(), bank(lambda n: pose(n, upper_shift=n * 5)))
        self.assertFalse(result["screenPassed"])
        self.assertTrue(any("upper-body" in msg for msg in result["failures"]))

    def test_repeated_last_frame_breaks_loop_seam(self):
        result = gate.check_cycle(pose(), bank(lambda n: pose(0 if n == 7 else n)))
        self.assertFalse(result["screenPassed"])
        self.assertIn("frame 7: frozen lower body into next phase", result["failures"])

    def test_empty_frame_fails(self):
        result = gate.check_cycle(pose(), bank(lambda n: Image.new("RGBA", (256, 256)) if n == 3 else pose(n)))
        self.assertFalse(result["screenPassed"])
        self.assertIn("frame 3: empty", result["failures"])
