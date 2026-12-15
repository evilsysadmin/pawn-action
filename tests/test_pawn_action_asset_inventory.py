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
