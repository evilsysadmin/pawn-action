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
