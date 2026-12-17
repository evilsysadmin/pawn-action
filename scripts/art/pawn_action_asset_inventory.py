#!/usr/bin/env python3
"""Read-only inventory of Pawn Action runtime art and immutable migration candidates."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[2]
GAME = Path("games/pawn-slug-godot")
SOURCES = ("matthias_art.gd", "enemy_visual.gd", "boss_visual.gd")
CDN = "assets.chess-studio.shadowops.dpdns.org"
PREVIEW_ORIGIN = "https://staging.pawnaction.shadowops.dpdns.org"
PREVIEW_WEAPONS = {"pistol", "machinegun", "shotgun", "panzerfaust"}
MANIFEST = GAME / "assets/enemies-v4/enemy-initial-v4-manifest.json"
URL = re.compile(r'https://[^"\s]+')
SHA256 = re.compile(r"[a-f0-9]{64}")


def inventory(root: Path) -> dict:
    references = {}
    protected_preview = []
    for name in SOURCES:
        path = GAME / "scripts" / name
        source = (root / path).read_text()
        for line_no, line in enumerate(source.splitlines(), 1):
            if line.lstrip().startswith("#"):
                continue
            for url in URL.findall(line):
                if (name == "matthias_art.gd" and url == PREVIEW_ORIGIN
                        and line.strip() == f'const CROUCH_PREVIEW_ORIGIN := "{PREVIEW_ORIGIN}"'):
                    # The origin constant is not itself an asset. Inventory the
                    # four exact content-addressed protected requests separately.
                    match = re.search(r'const CROUCH_PREVIEW_SHA := \{\n([^}]+)\}', source)
                    if match is None or '"/art/matthias/crouch-walk-v6/%s/%s.png"' not in source:
                        raise ValueError("Unreviewed protected preview route")
                    entries = [re.fullmatch(r'\s*"([a-z]+)": "([a-f0-9]{64})",\s*', row)
                               for row in match[1].splitlines()]
                    if any(row is None for row in entries):
                        raise ValueError("Malformed protected preview digest")
                    pins = {row[1]: row[2] for row in entries}
                    if len(entries) != 4 or set(pins) != PREVIEW_WEAPONS:
                        raise ValueError("Unexpected protected preview bank")
                    protected_preview = [
                        {"url": f"{PREVIEW_ORIGIN}/art/matthias/crouch-walk-v6/{weapon}/{sha}.png",
                         "sha256": sha, "availability": "not_checked", "access": "authenticated-staging-only"}
                        for weapon, sha in sorted(pins.items())
                    ]
                    continue
                parsed = urlsplit(url)
                if parsed.hostname != CDN or parsed.query or parsed.fragment:
                    raise ValueError(f"Unreviewed art URL: {url}")
                references.setdefault(url, []).append(
                    {"source": str(path), "line": line_no}
                )
    remote = [
        {"url": url, "references": refs, "availability": "not_checked"}
        for url, refs in sorted(references.items())
    ]
    manifest = json.loads((root / MANIFEST).read_text())
    candidates = []
    seen = set()
    for entry in manifest["types"]:
        kind, page, expected = entry["type"], entry["page"], entry["sha256"]
        if not re.fullmatch(r"[a-z][a-z0-9_-]*", kind) or kind in seen:
            raise ValueError("Invalid/duplicate enemy type")
        seen.add(kind)
        if not re.fullmatch(r"[a-z0-9-]+\.png", page) or not SHA256.fullmatch(expected):
            raise ValueError("Invalid enemy manifest entry")
        path = MANIFEST.parent / page
        data = (root / path).read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        if digest != expected:
            raise ValueError(f"Enemy atlas hash mismatch: {path}")
        candidates.append({
            "logicalId": f"pawnAction.enemies.{kind}.initialV4",
            "source": str(path), "sha256": digest, "bytes": len(data),
            "candidateKey": f"pawn-action/art/enemies/{kind}/{digest}.png",
            "contentType": "image/png", "status": "local_verified_not_published",
        })
    return {
        "schema": 1,
        "publishAuthorized": False,
        "remoteReferences": remote,
        "protectedPreviewReferences": protected_preview,
        "localMigrationCandidates": sorted(candidates, key=lambda x: x["logicalId"]),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    result = json.dumps(inventory(ROOT), indent=2, sort_keys=True) + "\n"
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(result)
    else:
        print(result, end="")


if __name__ == "__main__":
    main()
