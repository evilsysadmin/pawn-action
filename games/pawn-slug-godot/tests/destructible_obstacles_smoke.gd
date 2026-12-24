extends SceneTree

const Snapshot := preload("res://scripts/mission_snapshot.gd")
const Restore := preload("res://scripts/mission_restore.gd")
var failures := 0
func _initialize() -> void:
    call_deferred("_run")
func expect(ok: bool, message: String) -> void:
    if not ok:
        failures += 1
        push_error(message)
func scene():
    var game = load("res://main.tscn").instantiate()
    root.add_child(game)
    game.set_process(false)
    game.player.set_physics_process(false)
    return game
func _run() -> void:
    var game = scene()
    # Keep authored identities for save validation, but remove soldiers from
    # the projectile path so this fixture isolates cover collisions.
    for enemy in game.enemies:
        enemy["hp"] = 0
    expect(not game._obstacle_records.is_empty(), "stage has destructible obstacle records")
    if game._obstacle_records.is_empty():
        game.free(); quit(1); return
    var original_count: int = game._obstacle_records.size()
    var first: Dictionary = game._obstacle_records[0]
    var rect: Rect2 = first["rect"]
    var impact: Vector2 = rect.get_center()
    var max_hp := int(first["max_hp"])
    expect(max_hp > 22 and game._point_hits_stage_geometry(impact), "fresh obstacle blocks projectiles")
    game.projectiles.append({"position": impact, "velocity": Vector2.ZERO, "damage": 22, "weapon": "pistol", "explosive": false})
    game._update_projectiles(0.0)
    expect(int(game._obstacle_records[0]["hp"]) == max_hp - 22, "player projectile damages authored obstacle")
    game.enemy_projectiles.append({"position": impact, "velocity": Vector2.ZERO, "weapon": "machinegun", "explosive": false})
    game._update_enemy_projectiles(0.0)
    expect(int(game._obstacle_records[0]["hp"]) == max_hp - 35, "enemy projectile damages the same cover")
    # A slow frame must not let fast bullets skip a narrow piece of cover.
    game.projectiles.append({"position": Vector2(rect.position.x - 60.0, impact.y), "velocity": Vector2(860.0, 0), "damage": 13, "weapon": "machinegun", "explosive": false})
    game._update_projectiles(0.20)
    expect(int(game._obstacle_records[0]["hp"]) == max_hp - 48, "fast player projectile hits cover across a long frame")
    game.enemy_projectiles.append({"position": Vector2(rect.position.x - 60.0, impact.y), "velocity": Vector2(860.0, 0), "weapon": "machinegun", "explosive": false})
    game._update_enemy_projectiles(0.20)
    expect(int(game._obstacle_records[0]["hp"]) == max_hp - 61, "fast hostile projectile hits cover across a long frame")
    # The nearest actor must be hit before cover further along the same path.
    var target_enemy: Dictionary = game.enemies[0]
    target_enemy["x"] = rect.position.x - 35.0
    target_enemy["y"] = game._floor_y
    target_enemy["hp"] = int(target_enemy["max_hp"])
    var target_before := int(target_enemy["hp"])
    var cover_before := int(game._obstacle_records[0]["hp"])
    game.projectiles.append({"position": Vector2(rect.position.x - 110.0, impact.y), "velocity": Vector2(860.0, 0), "damage": 13, "weapon": "machinegun", "explosive": false})
    game._update_projectiles(0.20)
    expect(int(target_enemy["hp"]) == target_before - 13 and int(game._obstacle_records[0]["hp"]) == cover_before, "swept player shot hits the nearest enemy before cover")
    target_enemy["hp"] = 0
    game.player.hp = 3
    game.player.invuln_remaining = 0.0
    var player_position: Vector2 = game.player.global_position
    game.enemy_projectiles.append({"position": player_position + Vector2(190.0, 0), "velocity": Vector2(-860.0, 0), "weapon": "machinegun", "explosive": false})
    game._update_enemy_projectiles(0.30)
    expect(game.player.hp == 2, "fast hostile projectile hits Matthias across a long frame")
    game.player.hp = 3
    game.player.invuln_remaining = 0.0
    var before_low_clearance := int(game._obstacle_records[0]["hp"])
    var top := Vector2(rect.get_center().x, rect.position.y + 1.0)
    if rect.size.y <= game.LOW_COVER_MAX_HEIGHT:
        expect(not game._damage_obstacle_at(top, 22, true) and int(game._obstacle_records[0]["hp"]) == before_low_clearance, "standing shots retain low-cover clearance")
    var line_left := Vector2(rect.position.x - 20.0, rect.get_center().y)
    var line_right := Vector2(rect.end.x + 20.0, rect.get_center().y)
    expect(game._platform_blocks_line(line_left, line_right), "intact obstacle blocks line of sight")
    game._damage_obstacle(0, max_hp)
    await process_frame
    var collapse := {}
    for effect in game.impact_fx:
        if String(effect.get("kind", "")) == "collapse":
            collapse = effect
    var expected_surface: String = preload("res://scripts/impact_visual.gd").obstacle_surface(String(first["spec"].get("kind", "crate")))
    expect(not collapse.is_empty() and String(collapse.get("surface", "")) == expected_surface, "destroyed cover emits material-specific collapse")
    game._update_combat_fx(1.0)
    for effect in game.impact_fx:
        expect(String(effect.get("kind", "")) != "collapse", "collapse effect expires")
    expect(int(game._obstacle_records[0]["hp"]) == 0, "obstacle reaches zero health")
    expect(game._obstacles.size() == original_count - 1, "destroyed obstacle is removed from active geometry")
    expect(not game._point_hits_stage_geometry(impact), "destroyed obstacle stops blocking projectiles")
    expect(not game._platform_blocks_line(line_left, line_right), "destroyed obstacle stops blocking sight")
    var body: StaticBody2D = first["body"]
    expect((body.get_node("CollisionShape2D") as CollisionShape2D).disabled, "destroyed obstacle releases physics collision")
    expect(game.environment_visual._obstacles.size() == original_count - 1, "destroyed obstacle is removed from scenery")
    expect(game.environment_visual._obstacle_wreckage.size() == 1, "destroyed cover leaves non-colliding wreckage")
    var partial_max := int(game._obstacle_records[1]["max_hp"])
    game._damage_obstacle(1, 33)
    expect(float(game._obstacle_specs[0].get("_damage_ratio", 0.0)) > 0.0, "damaged cover exposes visual damage")
    var stage: String = game._stage_id
    var revision := Snapshot.stage_revision(game._stage_manifest)
    var state := Snapshot.capture(game)
    var encoded := Snapshot.encode(state, stage, revision)
    var decoded := Snapshot.decode(encoded, stage, revision)
    expect(not decoded.is_empty() and int(decoded["world"]["obstacle_hp"][0]) == 0, "destroyed obstacle survives snapshot roundtrip")
    var fresh = scene()
    expect(Restore.apply(fresh, decoded), "fresh scene restores obstacle health")
    expect(int(fresh._obstacle_records[0]["hp"]) == 0 and not fresh._point_hits_stage_geometry(impact), "restored cover stays destroyed")
    expect(fresh.environment_visual._obstacle_wreckage.size() == 1, "restored destruction keeps visual wreckage")
    expect(fresh.impact_fx.is_empty(), "restoring wreckage does not replay collapse")
    expect(int(fresh._obstacle_records[1]["hp"]) == partial_max - 33 and float(fresh._obstacle_specs[0].get("_damage_ratio", 0.0)) > 0.0, "partial damage and its appearance survive restore")
    var legacy := state.duplicate(true)
    legacy["world"].erase("obstacle_hp")
    var legacy_encoded := Snapshot.encode(legacy, stage, revision)
    var legacy_decoded := Snapshot.decode(legacy_encoded, stage, revision)
    var old_game = scene()
    expect(not legacy_decoded.is_empty() and Restore.apply(old_game, legacy_decoded), "older saves without obstacle health still load")
    expect(int(old_game._obstacle_records[0]["hp"]) == max_hp and old_game._point_hits_stage_geometry(impact), "older save restores authored cover intact")
    var bad := state.duplicate(true)
    bad["world"]["obstacle_hp"][0] = max_hp + 1
    var untouched = scene()
    expect(not Restore.apply(untouched, bad), "tampered obstacle health is rejected")
    expect(int(untouched._obstacle_records[0]["hp"]) == max_hp, "rejected save leaves scenery untouched")
    bad = state.duplicate(true)
    bad["world"]["obstacle_hp"].pop_back()
    expect(not Restore.apply(untouched, bad), "mismatched obstacle roster is rejected before mutation")
    var blast_game = scene()
    blast_game._explode_player_weapon(impact, 80.0, 1000)
    expect(int(blast_game._obstacle_records[0]["hp"]) == 0, "real explosion damages authored obstacle")
    blast_game.free()
    for i in range(1, original_count):
        var maximum := int(game._obstacle_records[i]["max_hp"])
        game._damage_obstacle(i, maximum)
        expect(int(game._obstacle_records[i]["hp"]) == 0, "every authored obstacle can be destroyed: %d" % i)
    expect(game._obstacles.is_empty(), "all authored obstacle collision rects can be cleared")
    game.free(); fresh.free(); old_game.free(); untouched.free()
    print("DESTRUCTIBLE_OBSTACLES_SMOKE stage=", stage, " failures=", failures)
    quit(1 if failures else 0)
