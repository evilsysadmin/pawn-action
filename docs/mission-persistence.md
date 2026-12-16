# Mission persistence — expand/contract

This slice introduces a pure, versioned capture and codec only. No live save or restore is enabled yet. The separate terminal defeat PR owns same-tab Game Over and explicit retry until the full snapshot can replace it safely.

## Invariants

- Save and restore a coherent whole mission: player, ammo, checkpoint, enemies including reinforcements, consumed pickups, boss, dynamic setpieces and active projectiles. Never restore only player stats into a regenerated world.
- The snapshot is stage-scoped and bound to the exact authored manifest revision; incompatible data must be reported, not silently replaced by a fresh mission. Unknown schema fails closed until an explicit migration exists.
- Godot owns runtime state; browser storage is transport only. No serialized Nodes, resources or executable objects. No claims of tamper resistance; this is a local arcade game.
- Capture at coherent simulation boundaries, with terminal state persisted synchronously before any reload. Rehydration must rebuild visuals/collision from authored data, apply mutable state by validated identity, and restore player last; suppress duplicate events and gameplay during restore.
- Before enabling: validate full roster and setpiece identities against current stage; rebuild moving/collapsing/destroyed geometry, restore death animation or terminal menu, handle unsafe interrupted traversal, isolate visual probes and account/session transitions, test actual reload including depleted ammo, dead enemies, taken pickups, boss and victory. Distinguish storage unavailable/corrupt/incompatible from no save.
- Do not silently resume another authenticated user's mission; use tab scope until an approved identity-scoped durable storage contract exists. Do not remove the defeat marker until the new full-state path is tested and promoted.

## Restore expansion

The fresh-scene restoration helper is tested with capture → encode → decode → reconstruct → recapture on the four authored stages. It checks canonical roster and wave identity, authored pickup/setpiece identity, body state and projectile shape before mutating the scene. The helper is deliberately not called by live boot yet; storage lifecycle, terminal UI integration, corruption handling and real Chromium reload remain activation gates. Do not invoke it on an already running mission.

## Web activation candidate

Same-tab reload only, using synchronous stage-scoped sessionStorage. New document navigation clears the selected stage slot before gameplay to avoid restoring an earlier account's session after login. Native saves and persistence across tab closure are out of scope. Save at 750 ms intervals, pause, pagehide/hidden, terminal transitions and explicit update; blocked/corrupt states must be visible. No autosave in visual probes. The full browser gate proves spent grenades are not refunded and corrupt data survives until an explicit restart. No backend/account data or authentication changes.
