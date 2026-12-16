extends SceneTree

const Snapshot := preload("res://scripts/mission_snapshot.gd")
var failures := 0

func _initialize() -> void:
    call_deferred("_run")

func _expect(condition: bool, message: String) -> void:
    if not condition:
        failures += 1
        push_error(message)

func _run() -> void:
    var scene: PackedScene = load("res://main.tscn")
    var runtime = scene.instantiate()
    root.add_child(runtime)
    var player = runtime.player
    player.hp = 1
    player.lives = 2
    player.grenades = 1
    player.arsenal["machinegun"] = {"unlocked": true, "ammo": 17}
    runtime.enemies[0]["hp"] = 0
    runtime.pickups[0]["taken"] = true
    var stage: String = runtime._stage_id
    var revision := Snapshot.stage_revision(runtime._stage_manifest)
    var state := Snapshot.capture(runtime)
    _expect(not state.is_empty(), "actual stage snapshot must validate")
    if state.is_empty():
        runtime.free()
        quit(1)
        return
    var encoded := Snapshot.encode(state, stage, revision)
    var restored := Snapshot.decode(encoded, stage, revision)
    _expect(not restored.is_empty(), "valid mission roundtrip")
    if not restored.is_empty():
        _expect(restored["player"]["hp"] == 1 and restored["player"]["lives"] == 2, "HP and lives survive roundtrip")
        _expect(restored["player"]["arsenal"]["machinegun"]["ammo"] == 17, "ammo survives roundtrip")
        _expect(restored["world"]["enemies"][0]["hp"] == 0, "dead enemy survives roundtrip")
        _expect(restored["world"]["pickups"][0]["taken"], "taken pickup survives roundtrip")
        _expect(restored["player"]["position"] == player.global_position, "Vector2 survives roundtrip")
        _expect(restored["world"]["moving"].size() == runtime._moving_platforms.size(), "moving platform state captured")
        _expect(restored["world"]["collapsing"].size() == runtime._collapsing_platforms.size(), "collapsing platform state captured")
    player.hp = 3
    runtime.enemies[0]["hp"] = 1
    _expect(state["player"]["hp"] == 1 and state["world"]["enemies"][0]["hp"] == 0, "snapshot does not alias live state")
    _expect(Snapshot.decode(encoded, stage, "0".repeat(64)).is_empty(), "different map revision rejected")
    _expect(Snapshot.decode(encoded, "not-a-stage", revision).is_empty(), "different stage rejected")
    _expect(Snapshot.decode("!bad", stage, revision).is_empty(), "bad base64 rejected")
    _expect(Snapshot.decode("A".repeat(Snapshot.MAX_ENCODED + 4), stage, revision).is_empty(), "oversized payload rejected")
    var invalid := state.duplicate(true)
    invalid["version"] = 999
    _expect(Snapshot.encode(invalid, stage, revision).is_empty(), "unknown schema rejected")
    invalid = state.duplicate(true)
    invalid["player"]["lives"] = 0
    _expect(Snapshot.encode(invalid, stage, revision).is_empty(), "incoherent terminal state rejected")
    invalid = state.duplicate(true)
    invalid["world"]["enemies"].append(invalid["world"]["enemies"][0].duplicate(true))
    _expect(Snapshot.encode(invalid, stage, revision).is_empty(), "duplicate enemy identity rejected")
    invalid = state.duplicate(true)
    invalid["world"]["node"] = runtime
    _expect(Snapshot.encode(invalid, stage, revision).is_empty(), "engine objects rejected")
    runtime.free()
    print("MISSION_SNAPSHOT_SMOKE stage=", stage, " failures=", failures)
    quit(1 if failures else 0)
