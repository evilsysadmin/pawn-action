# Matthias Strict v6 crouch-walk acceptance

Issue #64. Current v6 row 10 has one admitted stationary crouch frame; there
is no authored gait. Do not select Grumpy or synthesize motion by translating
the entire crouched sprite. No runtime change is made by this gate.

Author one 8x1 RGBA 256px-cell strip for each weapon (pistol, machinegun,
shotgun, panzerfaust), using the exact current pinned v6 crouch frame as
reference. Keep cap, face, uniform, weapon pose, scale and grounded contact.
The cycle should have a real alternating step, including the loop seam.
Transparent margins stay inside each cell. Do not put labels in the strip.

Run, for each weapon:

```sh
python3 scripts/art/pawn_action_crouch_walk_gate.py --weapon pistol \
  --reference /path/to/strict-v6-pistol.png \
  --candidate /path/to/crouch-walk-pistol.png
```

The screen checks source SHA, dimensions, alpha margins, foot height,
crouched height, upper silhouette stability, lower-body shape motion,
continuity including wrap, and at least six distinct lower silhouettes.
Thresholds are conservative screening heuristics, not proof of walking:
actual identity, anatomical alternating stride, gun hand stability, planted
foot timing and temporal visual quality require frame-by-frame human review
and actual Godot native/Web animation captures. A passed screen cannot
approve or publish an asset. No placeholders may be promoted.

Candidate files live outside Git and are admitted by SHA. Upload reviewed
strips to the dedicated private pawn-action art bucket when its delivery
route is ready. Integrate and validate all four weapons without changing
collision, speed, stationary crouch or identity. Preserve rollback.

## Exact authoring reference kit

Use the existing **Pawn Action · Godot / Web CI** workflow with the manual
`strict_v6_authoring_reference` option, or an authoring PR branch beginning
with `art/strict-v6-reference-`, when the local environment cannot recover
the exact original CDN bytes. The kit is exported early in that CI job.
Normal pushes and ordinary PRs do not download or upload these references.
The usual game CI remains unchanged, including on manual runs.

The small review artifact `strict-v6-authoring-reference` contains four
original PNGs verified against the existing gate hashes, four lossless
256px transparent stationary crouch crops and a provenance manifest.
Use the crop as the visual source and the original atlas for the gate.
No runtime asset, public URL or R2 object is modified. Do not commit the
artifact or substitute a resized review montage for original bytes.

## Native review (v6 candidate, not promotion)

Use the original reference kit and the external four review-only v6 strips
with the exact hashes pinned in `tests/matthias_crouch_native_review.gd`.
Do not commit the PNG files. With the project's pinned Godot editor:

```sh
godot --path games/pawn-slug-godot \
  --script res://tests/matthias_crouch_native_review.gd -- \
  /absolute/path/strict-v6-reference /absolute/path/crouch-v6-review
```

This separate SceneTree compares the current static crouch with candidate
eight-frame movement at the actual player crouch speed. It uses the real
Matthias selector, full-frame builder, original bank anchor and render
cadence, with a test-only appended animation. It does not initialize gameplay,
request remote assets, change production animation tables or verify combat,
collision or Web delivery. Inspect both tracks for planted foot timing,
waist/boot continuity and cadence. Track wrap is preview positioning, not
an in-game movement mechanic. The CI self-test uses only synthetic pixels
to validate selector, stationary fallback, equal body anchor and eight
render frames; it is not acceptance of the external artwork.

## Reversible staging preview (candidate v6)

The optional Web preview requests only the exact pinned PNGs on
`https://staging.pawnaction.shadowops.dpdns.org/art/matthias/crouch-walk-v6/<weapon>.png`.
The corresponding private bucket `pawn-action` object keys omit the
`/art/` route prefix. The version directory is immutable: do not overwrite
any PNG; a different asset must use a new version and pinned digest. Requires an authenticated same-origin delivery
route and a separately reviewed infrastructure binding. No credentials in
Godot. Do not expose the bucket publicly or use it as an executable bucket.

Only already admitted Strict v6 banks are eligible. Requests are bounded,
asynchronous, non-blocking and attempted once per bank per actor. Each newly
admitted weapon bank warms its stride immediately; cached unequipped banks
also warm in the background. No additional first-frame dependency. Missing,
invalid, redirected or stale responses leave the base bank intact. The
pinned overlay is appended to the existing SpriteFrames. Successful admissions
log the weapon; failed requests log HTTP/transport status or rejected strip,
without credentials or response bodies. The stationary
crouch and all other original actions remain unchanged. Candidate cadence
is proportional to movement speed, up to 24 fps at the 0.30 crouch ratio.
Historical banks and other origins are untouched. This is a staging-only
experiment, not final visual approval or production promotion.

Local Godot 4.7.2 real Player smoke using the four original PNGs and four
candidate PNGs verified actual admission, rejection of bad bytes and
duplicates, eight phases, 24 fps, 99 px/s, successful fire, zero muzzle
delta and stationary/standing recovery. CI includes synthetic route,
bad-byte and cadence tests. Real authenticated Web delivery and full
staging visual acceptance are still required.
