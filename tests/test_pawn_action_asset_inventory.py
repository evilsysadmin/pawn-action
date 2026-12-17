import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/art/pawn_action_asset_inventory.py"
spec = importlib.util.spec_from_file_location("asset_inventory", SCRIPT)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class AssetInventoryTest(unittest.TestCase):
    def fixture(self, root):
        for name in module.SOURCES:
            path = root / module.GAME / "scripts" / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('const ART = "https://' + module.CDN + '/art/a.png"\n')
        manifest = root / module.MANIFEST
        manifest.parent.mkdir(parents=True)
        data = b"fixture bytes"
        page = "enemy-pawn.png"
        (manifest.parent / page).write_bytes(data)
        manifest.write_text(json.dumps({"types": [{
            "type": "pawn", "page": page, "sha256": hashlib.sha256(data).hexdigest()
        }]}))
        return manifest.parent / page

    def test_inventory_deduplicates_and_never_authorizes_publication(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.fixture(root)
            result = module.inventory(root)
            self.assertFalse(result["publishAuthorized"])
            self.assertEqual(len(result["remoteReferences"]), 1)
            self.assertEqual(len(result["remoteReferences"][0]["references"]), 3)
            self.assertEqual(result["remoteReferences"][0]["availability"], "not_checked")
            candidate = result["localMigrationCandidates"][0]
            self.assertTrue(candidate["candidateKey"].endswith(candidate["sha256"] + ".png"))

    def test_tampered_local_source_fails_closed(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.fixture(root).write_bytes(b"tampered")
            with self.assertRaisesRegex(ValueError, "hash mismatch"):
                module.inventory(root)

    def test_actual_repository(self):
        result = module.inventory(module.ROOT)
        self.assertGreater(len(result["remoteReferences"]), 0)
        self.assertTrue({"pawn", "rook", "scout"}.issubset({
            row["logicalId"].split(".")[2] for row in result["localMigrationCandidates"]
        }))

    def test_only_exact_origin_constant_and_pinned_protected_route_allowed(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.fixture(root)
            path = root / module.GAME / "scripts" / "matthias_art.gd"
            entries = "\n".join(f'    "{w}": "' + "a" * 64 + '",' for w in sorted(module.PREVIEW_WEAPONS))
            valid = (f'const CROUCH_PREVIEW_ORIGIN := "{module.PREVIEW_ORIGIN}"\n'
                     + "const CROUCH_PREVIEW_SHA := {\n" + entries + "\n}\n"
                     + 'var route = "/art/matthias/crouch-walk-v6/%s.png"\n')
            path.write_text(valid)
            result = module.inventory(root)
            self.assertEqual(len(result["protectedPreviewReferences"]), 4)
            self.assertEqual({row["url"] for row in result["protectedPreviewReferences"]},
                             {f"{module.PREVIEW_ORIGIN}/art/matthias/crouch-walk-v6/{weapon}.png"
                              for weapon in module.PREVIEW_WEAPONS})
            self.assertTrue(all(row["sha256"] == "a" * 64 for row in result["protectedPreviewReferences"]))
            self.assertEqual(len(result["remoteReferences"]), 1)
            for bad in (valid + f'\nconst BAD = "{module.PREVIEW_ORIGIN}/unreviewed.png"\n',
                        valid.replace("/art/matthias/crouch-walk-v6/", "/art/arbitrary/"),
                        valid.replace("%s.png", "%s/%s.png"),
                        valid.replace('"pistol":', '"other":')):
                path.write_text(bad)
                with self.assertRaises(ValueError):
                    module.inventory(root)
