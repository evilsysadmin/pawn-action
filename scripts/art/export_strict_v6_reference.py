"""Export exact, hash-verified Strict v6 originals and transparent crouch references.

Read-only authoring evidence. No R2 writes, runtime packing or promotion.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import urllib.request

from pawn_action_crouch_walk_gate import CELL, MAX_BYTES, REFERENCE_HASHES, digest, read_png

BASE = ("https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/"
        "releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def export(out):
    out.mkdir(parents=True, exist_ok=False)
    opener = urllib.request.build_opener(NoRedirect())
    manifest = {}
    for weapon, sha in REFERENCE_HASHES.items():
        name = f"matthias_{weapon}_godot_strict_8x11_256_v6.png"
        url = BASE + name
        req = urllib.request.Request(url, headers={"User-Agent": "PawnActionArtReference/1.0"})
        with opener.open(req, timeout=30) as response:
            if response.status != 200 or response.geturl() != url:
                raise ValueError("Unexpected response for " + weapon)
            raw = response.read(MAX_BYTES + 1)
        if len(raw) > MAX_BYTES or digest(raw) != sha:
            raise ValueError("Original differs from pinned source: " + weapon)
        path = out / name
        path.write_bytes(raw)
        image, verified = read_png(path, (8 * CELL, 11 * CELL), sha)
        cell = image.crop((0, 10 * CELL, CELL, 11 * CELL))
        if not cell.getchannel("A").getbbox():
            raise ValueError("Empty canonical crouch reference: " + weapon)
        crop = out / f"{weapon}-crouch-reference.png"
        cell.save(crop)
        manifest[weapon] = {
            "source": url, "atlas": name, "atlasSha256": verified,
            "crop": crop.name, "cropSha256": digest(crop.read_bytes()),
            "cell": [0, 10], "dimensions": [CELL, CELL],
        }
    (out / "reference-manifest.json").write_text(
        json.dumps({"reviewOnly": True, "weapons": manifest}, indent=2) + "\n")
    print("STRICT_V6_REFERENCE_KIT " + json.dumps(
        {"weapons": len(manifest), "verified": True, "writesToR2": 0}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    export(parser.parse_args().out)
