"""Read-only Strict v6 four-weapon audit; not a runtime promotion."""
import argparse
import hashlib
import io
import json
import statistics
import urllib.request
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

BASE = ("https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/"
        "releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/")
WEAPONS = ("pistol", "machinegun", "shotgun", "panzerfaust")
ACTIONS = (("idle", 4), ("walk", 6), ("run", 6), ("jump", 4),
           ("fall", 4), ("land", 4), ("shoot", 6), ("reload", 6),
           ("hurt", 4), ("die", 8), ("crouch", 1))
SIZE = 256
SCALE = 0.50
LIMIT = 48 * 1024 * 1024
PISTOL_REFERENCE_SHA = "f07fa7f1493e27ebbe7d5734e9389e08e69d911ff53a5365048dc15cfd44bfbf"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read_image(url, dimensions):
    request = urllib.request.Request(url, headers={"User-Agent": "PawnActionIdentityReview/2"})
    with urllib.request.urlopen(request, timeout=20) as response:
        if response.geturl() != url:
            raise ValueError("unexpected redirect")
        raw = response.read(LIMIT + 1)
    if len(raw) > LIMIT:
        raise ValueError("atlas exceeds byte limit")
    with Image.open(io.BytesIO(raw)) as opened:
        if opened.size != dimensions:
            raise ValueError(f"unexpected dimensions {opened.size}, wanted {dimensions}")
        return opened.convert("RGBA"), digest(raw), len(raw)


def describe(cell):
    alpha = cell.getchannel("A")
    solid = alpha.point(lambda a: 255 if a >= 128 else 0)
    bbox = solid.getbbox()
    foot = None
    if bbox:
        for y in range(bbox[3] - 1, SIZE // 2 - 1, -1):
            if solid.crop((0, y, SIZE, y + 1)).histogram()[255] >= 3:
                foot = y + 1
                break
    return {"alphaBbox": alpha.getbbox(), "opaqueBbox": bbox,
            "opaqueFoot": foot, "pixelSha256": digest(cell.tobytes())}


def lower_motion(cells):
    # Raw aligned lower-half alpha variation is a screening metric only.
    # It cannot certify anatomical stride or continuity by itself.
    if len(cells) < 2:
        return []
    masks = [c.getchannel("A").crop((0, SIZE // 2, SIZE, SIZE)) for c in cells]
    return [round(1 - ImageChops.difference(a, b).histogram()[0] / (SIZE * SIZE // 2), 5)
            for a, b in zip(masks, masks[1:] + masks[:1])]


def audit(weapon, out):
    url = BASE + f"matthias_{weapon}_godot_strict_8x11_256_v6.png"
    row = {"weapon": weapon, "url": url, "reviewOnly": True, "scale": SCALE}
    image, sha, length = read_image(url, (8 * SIZE, 11 * SIZE))
    row.update(sha256=sha, bytes=length, dimensions=list(image.size))
    if weapon == "pistol" and sha != PISTOL_REFERENCE_SHA:
        raise ValueError("pistol differs from previously inspected source bytes")
    sheet = Image.new("RGB", (1488, 166 * len(ACTIONS)), "#202831")
    draw = ImageDraw.Draw(sheet)
    actions = {}
    foot_samples = []
    for y, (action, count) in enumerate(ACTIONS):
        cells = [image.crop((x * SIZE, y * SIZE, (x + 1) * SIZE, (y + 1) * SIZE))
                 for x in range(8)]
        records = [describe(c) for c in cells]
        used = records[:count]
        actions[action] = {"runtimeCount": count, "allCells": records,
                           "blankAuthored": [i for i, c in enumerate(used) if not c["opaqueBbox"]],
                           "distinctAuthored": len({c["pixelSha256"] for c in used}),
                           "lowerAlphaChange": lower_motion(cells[:count])}
        if action in ("idle", "walk", "run", "crouch"):
            foot_samples.extend(c["alphaBbox"][3] for c in used if c["alphaBbox"])
        top = y * 166
        draw.text((8, top + 8), action, fill="white")
        for x, cell in enumerate(cells):
            left = 120 + 170 * x
            preview = cell.resize((152, 152), Image.Resampling.LANCZOS)
            sheet.paste(preview, (left, top + 12), preview)
            rec = records[x]
            draw.text((left, top), f"{x} foot={rec['opaqueFoot']}", fill="#b9c9d5" if x < count else "#89909a")
        draw.line((0, top + 165, sheet.width, top + 165), fill="#667480")
    row["actions"] = actions
    # Match the raw median contract before run-row substitution or repair.
    # Native/Web review is still required for the actually installed frames.
    if foot_samples:
        anchor = sorted(foot_samples)[len(foot_samples) // 2]
        row["rawAnchor"] = anchor
        row["rawBodyY"] = -(anchor - SIZE / 2) * SCALE
        row["idleGapWorldPx"] = [round((anchor - c["opaqueFoot"]) * SCALE, 2)
                                 if c["opaqueFoot"] is not None else None
                                 for c in actions["idle"]["allCells"][:4]]
    idle_boxes = [c["opaqueBbox"] for c in actions["idle"]["allCells"][:4] if c["opaqueBbox"]]
    row["idleOpaqueHeightWorldPx"] = [round((b[3] - b[1]) * SCALE, 2) for b in idle_boxes]
    sheet.save(out / f"matthias-v6-{weapon}-all-poses.png")
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    results = []
    for weapon in WEAPONS:
        try:
            row = audit(weapon, args.out)
        except Exception as error:
            row = {"weapon": weapon, "error": str(error)[:300], "reviewOnly": True}
        results.append(row)
    (args.out / "matthias-v6-four-weapon-audit.json").write_text(json.dumps(results, indent=2) + "\n")
    for row in results:
        summary = {k: v for k, v in row.items() if k != "actions"}
        if "actions" in row:
            summary["actions"] = {k: {p: v[p] for p in ("blankAuthored", "distinctAuthored", "lowerAlphaChange")}
                                  for k, v in row["actions"].items()}
        print("MATTHIAS_V6_AUDIT " + json.dumps(summary))
    if any("error" in row for row in results):
        raise SystemExit("One or more v6 weapon candidates unavailable")


if __name__ == "__main__":
    main()
