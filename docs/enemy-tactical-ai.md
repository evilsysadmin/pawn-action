# Enemy tactical experience — first increment

The enemy's archetype and weapon define physical capabilities. Tactical rank is
a separate dimension: raso, cabo, sargento, veterano, elite. The first
increment derives a stable rank from authored spawn progress and roster ID;
early enemies are recruits and later sectors mix ranks, including higher ranks.
This is a balancing default, not a random roll each frame. It adds no saved
dictionary keys or health, weapon damage, fire-rate or speed buffs.

Implemented: more experienced units retain *seen* target memory for longer
(1.6–3.36 seconds) and score eligible ladder exits against the last-known
horizontal target position instead of only distance to the ladder. Existing
movement bounds, climb eligibility, grenade evasion, pressure slots and
projectile limits remain unchanged. No promise of full pathfinding.

Next increments: explicit authored rank overrides with save compatibility,
perception audit (no hidden target acquisition), graph of reachable platforms,
ladders, jumps and safe drops; choose routes by rank and role, avoid failed
paths, replan when geometry changes, use defensible firing positions and
bounded coordination. Every rank must retain fair reaction windows and
limited local information. No omniscient pursuit, artificial damage scaling,
or automatic hit guarantees. Validate runtime traversal and movement traces,
not just utility scores.
