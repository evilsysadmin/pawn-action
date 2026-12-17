"""Screen a proposed eight-phase crouch-walk bank against pinned Strict v6 art.

Offline only; never repacks, publishes or claims anatomical/visual approval.
Each weapon's candidate is a transparent 2048x256 PNG. The reference is
the exact 2048x2816 Strict v6 atlas currently admitted by runtime.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
from pathlib import Path

from PIL import Image, ImageChops

CELL = 256
COUNT = 8
REFERENCE_HASHES = {
    "pistol": "f07fa7f1493e27ebbe7d5734e9389e08e69d911ff53a5365048dc15cfd44bfbf",
    "machinegun": "cd3dcb3bde1dba13e5251873ab7dc28054d24671f0fcf5a1952f3c27f9733cbb",
    "shotgun": "58e32c39e21a1aab121eb7cfe59ddb146de1f61416db63a4191ac7adedcbcf65",
    "panzerfaust": "26823f87f27ea4fa60fe4173137e9135215c37dc3bf955ab0cd0ffbb192f7c90",
}
MAX_BYTES = 16 * 1024 * 1024


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read_png(path, size, expected_sha=None):
    with path.open("rb") as stream:
        raw = stream.read(MAX_BYTES + 1)
    if len(raw) > MAX_BYTES or (expected_sha and digest(raw) != expected_sha):
        raise ValueError("File exceeds budget or differs from pinned reference")
    with Image.open(io.BytesIO(raw)) as image:
        if image.format != "PNG" or image.mode != "RGBA" or image.size != size:
            raise ValueError("Expected RGBA PNG of exact dimensions")
        return image.copy(), digest(raw)


def mask(image):
    return image.getchannel("A").point(lambda x: 255 if x >= 128 else 0)


def foot_y(solid):
    bbox = solid.getbbox()
    if bbox:
        for y in range(bbox[3] - 1, CELL // 2 - 1, -1):
            if solid.crop((0, y, CELL, y + 1)).histogram()[255] >= 3:
                return y + 1
    raise ValueError("No solid foot contact")


def change(a, b):
    union = ImageChops.lighter(a, b).histogram()[255]
    return ImageChops.difference(a, b).histogram()[255] / max(1, union)


def check_cycle(reference, strip):
    if reference.size != (CELL, CELL) or strip.size != (COUNT * CELL, CELL):
        raise ValueError("Invalid reference or candidate size")
    ref = mask(reference)
    bounds = ref.getbbox()
    if bounds is None:
        raise ValueError("Reference crouch is empty")
    ref_foot = foot_y(ref)
    height = bounds[3] - bounds[1]
    split = bounds[1] + round(height * .55)
    upper = (0, 0, CELL, split)
    lower = (0, split, CELL, CELL)
    ref_upper = ref.crop(upper)
    if not ref_upper.getbbox():
        raise ValueError("Reference upper body missing")
    frames = [strip.crop((n * CELL, 0, (n + 1) * CELL, CELL)) for n in range(COUNT)]
    masks = [mask(frame) for frame in frames]
    lower_masks = [frame.crop(lower) for frame in masks]
    findings = []
    failures = []
    for i, solid in enumerate(masks):
        bbox = solid.getbbox()
        alpha_box = frames[i].getchannel("A").getbbox()
        if bbox is None or alpha_box is None:
            failures.append(f"frame {i}: empty")
            continue
        if min(alpha_box[0], alpha_box[1], CELL - alpha_box[2], CELL - alpha_box[3]) < 2:
            failures.append(f"frame {i}: alpha touches cell edge")
        try:
            foot = foot_y(solid)
        except ValueError:
            failures.append(f"frame {i}: missing foot contact")
            continue
        drift = change(ref_upper, solid.crop(upper))
        stride = change(lower_masks[i], lower_masks[(i + 1) % COUNT])
        findings.append({"frame": i, "foot": foot, "upperShapeChange": round(drift, 4),
                         "nextLowerShapeChange": round(stride, 4)})
        if abs(foot - ref_foot) > 4:
            failures.append(f"frame {i}: foot drifts from reference")
        if abs((bbox[3] - bbox[1]) - height) > 8:
            failures.append(f"frame {i}: crouched height differs")
        if drift > .20:
            failures.append(f"frame {i}: upper-body silhouette drifts")
        if stride < .025:
            failures.append(f"frame {i}: frozen lower body into next phase")
        if stride > .75:
            failures.append(f"frame {i}: abrupt lower-body discontinuity")
    phases = len({digest(m.tobytes()) for m in lower_masks})
    if phases < 6:
        failures.append("Fewer than six distinct lower-body silhouettes")
    return {"referenceFoot": ref_foot, "splitY": split, "distinctLowerPhases": phases,
            "frames": findings, "failures": failures,
            "screenPassed": not failures, "visualApproval": False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--weapon", required=True, choices=REFERENCE_HASHES)
    parser.add_argument("--reference", type=Path, required=True)
    parser.add_argument("--candidate", type=Path, required=True)
    args = parser.parse_args()
    atlas, ref_sha = read_png(args.reference, (8 * CELL, 11 * CELL),
                              REFERENCE_HASHES[args.weapon])
    strip, sha = read_png(args.candidate, (COUNT * CELL, CELL))
    report = check_cycle(atlas.crop((0, 10 * CELL, CELL, 11 * CELL)), strip)
    report.update(weapon=args.weapon, referenceSha256=ref_sha, candidateSha256=sha)
    print(json.dumps(report, indent=2))
    return 0 if report["screenPassed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
