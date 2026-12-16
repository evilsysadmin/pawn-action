"""Read-only historical pistol atlas evidence. Never promotes runtime art."""
import argparse
import hashlib
import io
import json
import re
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw

HOST = "https://assets.chess-studio.shadowops.dpdns.org/"
LIMIT = 48 * 1024 * 1024
# Exact URLs and cell contracts from Pawn Action and historical Chess Studio.
# The list is deliberately bounded to pistol identities, not all weapon banks.
CANDIDATES = [
    ("head-integrity-v1", "pawn-slug-godot/matthias/head-integrity-v1/pistol/full/matthias-pistol-head-integrity-v1-24872d1905a9e759.png", (8, 18, 416), "07f7e64dd937"),
    ("pose-semantics-v1", "pawn-slug-godot/matthias/pose-semantics-v1/pistol/full/matthias-pistol-pose-semantics-v1-2000f78183cea6f5.png", (8, 18, 416), "2e75ec3b702b"),
    ("strict-v16", "pawn-slug-godot/matthias/strict-v16/pistol/v16-670506b5307a1756.png", (8, 18, 416), "0c985d34459c"),
    ("strict-v9", "pawn-slug-godot/matthias/strict-v9/pistol/matthias_pistol_godot_strict_6x18_416_v9-73da3b359ce6c33e.png", (6, 18, 416), "5d336ae515dc"),
    ("strict-v10", "pawn-slug-godot/matthias/strict-v10/pistol/matthias_pistol_godot_strict_12x9_256_v10-10047b75952259db.png", (12, 9, 256), "5d336ae515dc"),
    ("strict-v6", "pawn-slug-godot/releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/matthias_pistol_godot_strict_8x11_256_v6.png", (8, 11, 256), "5d336ae515dc"),
    ("legacy-canonical-pistol", "pawn-slug/matthias/pistol/matthias_canonical_pistol_v1-42a01598d26b6ded.webp", (4, 5, 192), "5d336ae515dc"),
    ("canonical-master", "pawn-slug/matthias/master/matthias_canonical_sprite_sheet_v1-9c21264274777d01.png", None, "07f7e64dd937"),
]


def load_candidate(record):
    name, path, layout, revision = record
    url = HOST + path
    row = {"name": name, "url": url, "historicalRef": revision,
           "reviewOnly": True}
    cells = []
    try:
        request = urllib.request.Request(url, headers={"User-Agent": "PawnActionIdentityReview/1"})
        with urllib.request.urlopen(request, timeout=20) as response:
            if response.geturl() != url:
                raise ValueError("unexpected redirect")
            raw = response.read(LIMIT + 1)
        if len(raw) > LIMIT:
            raise ValueError("candidate exceeds byte limit")
        digest = hashlib.sha256(raw).hexdigest()
        match = re.search(r"-([0-9a-f]{16})\\.(?:png|webp)$", path)
        row.update(sha256=digest, bytes=len(raw),
                   filenameHashPrefixMatches=(digest.startswith(match.group(1)) if match else None))
        with Image.open(io.BytesIO(raw)) as opened:
            row["dimensions"] = list(opened.size)
            if layout:
                columns, rows, size = layout
                if opened.size != (columns * size, rows * size):
                    raise ValueError("unexpected atlas dimensions")
                # Use original cells, with no footline normalization.
                for column in range(min(columns, 4)):
                    cells.append(opened.crop((column * size, 0, (column + 1) * size, size)).convert("RGBA"))
            else:
                if opened.size != (1536, 1024):
                    raise ValueError("unexpected master dimensions")
                # Exact canonical pistol pose crops from runtime SOURCE_RECTS.
                for x, y, w, h in [(135,58,90,164), (235,58,95,164), (330,58,100,164), (430,52,110,170)]:
                    cells.append(opened.crop((x,y,x+w,y+h)).convert("RGBA"))
        row["cells"] = [
            {"bbox": c.getchannel("A").getbbox(),
             "opaqueBbox": c.getchannel("A").point(lambda a: 255 if a >= 128 else 0).getbbox()}
            for c in cells
        ]
        if match and not row["filenameHashPrefixMatches"]:
            row["warning"] = "filename prefix does not match downloaded bytes; not an approved identity"
    except Exception as error:
        row["error"] = str(error)[:300]
        cells = []
    return row, cells


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    report = []
    # All cells keep their original aspect; no AI synthesis or sharpening.
    width, height = 1140, 248
    sheet = Image.new("RGB", (width, height * len(CANDIDATES)), "#202831")
    draw = ImageDraw.Draw(sheet)
    for index, candidate in enumerate(CANDIDATES):
        row, cells = load_candidate(candidate)
        report.append(row)
        top = index * height
        draw.text((12, top + 12), row["name"], fill="white")
        draw.text((12, top + 32), row.get("sha256", "unavailable")[:24], fill="#b9c9d5")
        if "error" in row:
            draw.text((12, top + 58), row["error"][:130], fill="#f3b9a2")
        for column, cell in enumerate(cells):
            x = 225 + column * 225
            preview = cell.copy()
            preview.thumbnail((215, 210), Image.Resampling.LANCZOS)
            sheet.paste(preview, (x + (215-preview.width)//2, top+26), preview)
            draw.text((x, top+8), f"source cell {column}", fill="#b9c9d5")
        draw.line((0, top+height-1, width, top+height-1), fill="#667480")
    sheet.save(args.out / "matthias-historical-identities.png")
    (args.out / "matthias-historical-identities.json").write_text(json.dumps(report, indent=2)+"\n")
    print("MATTHIAS_IDENTITY_REVIEW " + json.dumps([
        {k: row[k] for k in ("name", "sha256", "dimensions", "filenameHashPrefixMatches", "error") if k in row}
        for row in report
    ]))
    if not any("cells" in row for row in report):
        raise SystemExit("No historical candidate could be inspected")


if __name__ == "__main__":
    main()
