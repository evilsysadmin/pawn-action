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

Use the read-only **Pawn Action · Strict v6 authoring references** workflow
when a local authoring environment cannot retrieve the original CDN bytes.
It runs only for changes to its own workflow/exporter or manual requests,
not on ordinary main pushes. The small review artifact contains the four
original PNGs verified against the existing gate hashes, four lossless
256px transparent stationary crouch crops and a provenance manifest.
Use the crop as the visual source and the original atlas for the gate.
No runtime asset, public URL or R2 object is modified. Do not commit the
artifact or substitute a resized review montage for original bytes.

For initial PR bootstrap or explicit authoring recovery, branches starting
with `art/strict-v6-reference-` also export the kit early in the established
Godot CI job. The gate is PR-only; no download or artifact upload occurs on
normal main pushes. The separate manual workflow remains the lightweight
entry point once registered on main.
