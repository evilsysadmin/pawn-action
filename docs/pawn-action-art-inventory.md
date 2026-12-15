# Pawn Action runtime art inventory and migration

Generate an exact, read-only inventory of the current checkout:

```sh
python3 scripts/art/pawn_action_asset_inventory.py --out /tmp/pawn-action-art-inventory.json
```

The report enumerates CDN references (including legacy/fallback references), records their source locations, and verifies the three local initial-v4 enemy atlas bytes against the existing SHA-256 manifest. The proposed immutable keys are candidates only. A reference does not prove that the remote object exists; the report explicitly records remote availability as unchecked.

## Migration order

1. Preserve and hash the master and all existing runtime banks. Cache the exact CDN bytes once per digest; audit each weapon/animation before creating replacement art. Never regenerate valid frames.
2. Stage the three existing local enemy atlases (Pawn, Rook, Scout) under the proposed content-addressed keys. Obtain approval for a destination and existing publisher/retention policy from ShadowOps Infra; do not write to the legacy shared bucket from this repository.
3. Verify object bytes, content type, CORS/CSP, and immutable digest on the actual delivery origin. Keep the existing local runtime fallback until a separate reviewed promotion PR passes Godot headless and browser/visual gates.
4. Consolidate the four Matthias banks and locomotion overlays into the single Sprite Forge contract; preserve the canonical scale, poses, warmup and fallback semantics. Do not mark the v1 authoring catalog as accepted without evidence.
5. Produce per-animation contact strips, actual runtime captures and a hash-bound golden baseline before removing any old references.

No new credentials, bucket, public access, retention changes or R2 writes are authorized by this report. Source art and game release delivery remain separate ownership concerns.
