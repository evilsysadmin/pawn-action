extends SceneTree

const Snapshot := preload("res://scripts/mission_snapshot.gd")
const Restore := preload("res://scripts/mission_restore.gd")
var failures := 0

func _initialize() -> void:
    call_deferred("_run")

func _expect(condition: bool, message: String) -> void:
    if not condition:
        failures += 1
        push_error(message)

func _expect_combat_hud(runtime: Node) -> void:
    var hud = runtime.get_node("HUD")
    hud._refresh(true)
    _expect(hud.get_node_or_null("MovementHintPanel") == null, "combat HUD has no persistent instructions")
    _expect(not hud.get_node("Panel").visible and not hud.get_node("StatusBar").visible, "legacy HUD is hidden")
    _expect(hud._health_value.text == "1 / 3", "combat HUD reads live health")
    _expect(hud._health_segments[0].color != hud._health_segments[1].color and hud._health_segments[1].color == hud._health_segments[2].color, "combat HUD displays exactly one filled health segment")
    _expect(hud._lives.text == "2" and hud._grenades.text == "1", "combat HUD reads lives and grenades")
    var live_ammo: int = runtime.player.current_ammo()
    var low_limit: int = {"machinegun": 18, "shotgun": 5, "panzerfaust": 2}.get(runtime.player.weapon, 0)
    var expected_ammo := "∞" if live_ammo < 0 else ("!  %d" % live_ammo if live_ammo <= low_limit else str(live_ammo))
    _expect(hud._ammo.text == expected_ammo, "combat HUD reads current weapon ammunition and low marker")
    _expect(hud._status.mouse_filter == Control.MOUSE_FILTER_IGNORE and hud._objective_panel.mouse_filter == Control.MOUSE_FILTER_IGNORE, "combat HUD does not intercept input")
    _expect(hud._objective_fill.size.x >= 0.0 and hud._objective_fill.size.x <= 224.0, "combat HUD progress stays bounded")
    var start := float(runtime._stage_start_x)
    var extraction := float(runtime._extraction_x)
    _expect(extraction > start, "loaded stage has a valid progress route")
    _expect(hud._stage_progress_percent(start - 100.0) == 0, "progress clamps before stage start")
    _expect(hud._stage_progress_percent(start) == 0, "progress starts at zero")
    _expect(hud._stage_progress_percent(lerpf(start, extraction, 0.5)) == 50, "stage midpoint displays 50 percent")
    _expect(hud._stage_progress_percent(extraction - 1.0) == 99, "no premature 100 percent before extraction")
    _expect(hud._stage_progress_percent(extraction) == 100, "actual stage extraction is 100 percent")
    _expect(hud._stage_progress_percent(extraction + 100.0) == 100, "progress clamps beyond extraction")
    var original_position: Vector2 = runtime.player.global_position
    runtime.player.global_position.x = lerpf(start, extraction, 0.5)
    hud._refresh(true)
    _expect(hud._objective.text.ends_with("50%") and is_equal_approx(hud._objective_fill.size.x, 112.0), "live HUD uses stage-relative progress")
    runtime.player.global_position = original_position
    hud._refresh(true)
    _expect(is_equal_approx(hud._hud_scale(Vector2(1280, 720), Vector2(1920, 1080)), 1.0), "desktop HUD preserves original footprint")
    _expect(is_equal_approx(hud._hud_scale(Vector2(1600, 720), Vector2(915, 412)), 1.35), "small landscape HUD gets bounded readability boost")
    _expect(is_equal_approx(hud._hud_scale(Vector2(600, 720), Vector2(300, 360)), 1.0), "narrow layout avoids forced extra overlap")
    _expect(is_equal_approx(hud._hud_scale(Vector2.ZERO, Vector2.ZERO), 1.0), "invalid resize falls back safely")
    _expect(hud._objective_fill.size.y == 5.0 and not hud._boss_ticks[0].visible, "normal progress stays visually restrained")
    for icon_name in ["PawnInsignia", "LivesIcon", "GrenadeIcon", "AmmoIcon"]:
        var glyph := hud._status.get_node_or_null(icon_name) as TextureRect
        _expect(glyph != null and glyph.texture != null and glyph.mouse_filter == Control.MOUSE_FILTER_IGNORE, "HUD glyph rendered: " + icon_name)
    # Test the real weapon/ammo read path; restore the fixture's original state.
    var original_weapon: String = runtime.player.weapon
    var original_ammo: int = runtime.player.arsenal["machinegun"]["ammo"]
    runtime.player.weapon = "machinegun"
    runtime.player.arsenal["machinegun"]["ammo"] = 3
    hud._refresh(true)
    _expect(hud._ammo.text == "!  3" and hud._ammo.get_theme_color("font_color") == Color("d7b478"), "low ammunition is visibly distinct")
    runtime.player.arsenal["machinegun"]["ammo"] = original_ammo
    runtime.player.weapon = original_weapon
    hud._refresh(true)
    _expect(not hud._pickup_panel.visible, "weapon selection and HUD refresh never fabricate a pickup")
    # Exercise the actual world collection path with an isolated grenade.
    var original_pickups: Array = runtime.pickups.duplicate(true)
    var original_grenades: int = runtime.player.grenades
    runtime.pickups.clear()
    runtime.pickups.append({"type": "grenade", "x": runtime.player.global_position.x,
        "y": runtime.player.global_position.y, "taken": false})
    runtime._update_pickups()
    _expect(runtime.player.grenades == original_grenades + 3 and runtime.pickups[0]["taken"], "real grenade collected")
    _expect(hud._pickup_panel.visible and hud._pickup_label.text == "+3 GRANADAS", "pickup reports real grant")
    hud._advance_pickup_notice(1.50)
    _expect(is_equal_approx(hud._pickup_panel.modulate.a, 0.5), "pickup notice fades")
    hud._advance_pickup_notice(0.30)
    runtime._update_pickups()
    _expect(not hud._pickup_panel.visible, "already taken pickup does not replay notice")
    runtime.pickups.assign(original_pickups)
    runtime.player.grenades = original_grenades
    hud.show_pickup("medkit", 0)
    _expect(hud._pickup_label.text == "SALUD COMPLETA", "full-health medkit never claims HP gain")
    hud.show_pickup("machinegun", 180)
    _expect(hud._pickup_label.text == "+180 MUNICIÓN · AMETRALLADORA", "latest ammo pickup replaces earlier notice")
    hud._advance_pickup_notice(2.0)
    hud._refresh(true)

func _run() -> void:
    var scene: PackedScene = load("res://main.tscn")
    var runtime = scene.instantiate()
    root.add_child(runtime)
    var player = runtime.player
    player.hp = 1
    player.lives = 2
    player.grenades = 1
    player.arsenal["machinegun"] = {"unlocked": true, "ammo": 17}
    _expect_combat_hud(runtime)
    runtime.enemies[0]["hp"] = 0
    runtime.pickups[0]["taken"] = true
    # Exercise live mutable geometry and projectiles, not only player stats.
    for index in range(runtime._setpieces.size()):
        var item: Dictionary = runtime._setpieces[index]
        if item["type"] == "reinforcement_wave":
            item["_triggered"] = true
            runtime._spawn_reinforcement_wave(item, index)
    if not runtime._destructible_setpieces.is_empty():
        runtime._damage_destructible(0, 100000)
    if not runtime._collapsing_platforms.is_empty():
        var bridge: Dictionary = runtime._collapsing_platforms[0]
        bridge["state"] = "gone"
        bridge["collision"].disabled = true
        bridge["body"].visible = false
    player.global_position.x = runtime._boss_trigger_x + 10.0
    runtime._spawn_boss_if_needed()
    var hud = runtime.get_node("HUD")
    hud._refresh(true)
    _expect(hud._objective_fill.size.y == 9.0 and hud._boss_ticks[0].visible, "active boss uses distinct armor meter")
    _expect(is_equal_approx(hud._objective_fill.size.x, 224.0 * float(runtime.boss["hp"]) / float(runtime.boss["max_hp"])), "boss meter reflects actual HP")
    runtime._defeat_boss()
    hud._refresh(true)
    _expect(hud._objective_fill.size.y == 5.0 and not hud._boss_ticks[0].visible, "boss meter returns to extraction progress")
    runtime.projectiles.append({"position": Vector2(700, 500), "velocity": Vector2(760, 0),
        "damage": 22, "weapon": "pistol", "explosive": false})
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
    var fresh = scene.instantiate()
    root.add_child(fresh)
    invalid = state.duplicate(true)
    invalid["world"]["enemies"][0]["id"] = "unrecognized"
    _expect(not Restore.apply(fresh, invalid), "unknown enemy rejected before scene mutation")
    _expect(fresh.player.hp == 3 and fresh.enemies[0]["hp"] > 0, "failed preflight leaves fresh scene untouched")
    _expect(Restore.apply(fresh, restored), "fresh scene restores validated snapshot")
    var recaptured := Snapshot.capture(fresh)
    _expect(not recaptured.is_empty(), "restored scene can be captured again")
    if not recaptured.is_empty():
        _expect(recaptured["player"] == state["player"], "player state survives scene reconstruction")
        for key in ["enemies", "pickups", "setpieces", "boss", "boss_defeated", "projectiles", "destructible", "collapsing", "moving"]:
            _expect(recaptured["world"][key] == state["world"][key], "world state survives: " + key)
        _expect(fresh.enemy_visuals.size() == fresh.enemies.size(), "reinforcement visuals rebuilt without duplicates")
        for item in fresh._destructible_setpieces:
            if item["destroyed"]:
                _expect(item["collision"].disabled, "destroyed barricade stays non-solid")
    fresh.free()
    # Real final-life damage, not a manually fabricated defeat marker.
    var terminal = scene.instantiate()
    root.add_child(terminal)
    terminal.player.lives = 1
    terminal.player.invuln_remaining = 0.0
    _expect(terminal.player.take_damage(terminal.player.MAX_HP), "final damage accepted")
    _expect(terminal.player.dead and terminal.player.is_game_over and terminal.player.lives == 0, "last life enters terminal defeat")
    var defeat := Snapshot.capture(terminal)
    var defeat_encoded := Snapshot.encode(defeat, stage, revision)
    _expect(not defeat_encoded.is_empty(), "terminal defeat encodes synchronously")
    terminal.free()
    var defeated_scene = scene.instantiate()
    root.add_child(defeated_scene)
    _expect(Restore.apply(defeated_scene, Snapshot.decode(defeat_encoded, stage, revision)), "terminal snapshot reconstructs")
    _expect(defeated_scene.player.is_game_over and defeated_scene.player.hp == 0 and defeated_scene.player.lives == 0, "terminal defeat not resurrected")
    defeated_scene.free()
    var fixture_path := OS.get_environment("PAWN_ACTION_DEFEAT_FIXTURE")
    if stage == "industrial_front_v1" and not fixture_path.is_empty() and not defeat_encoded.is_empty():
        var fixture := FileAccess.open(fixture_path, FileAccess.WRITE)
        _expect(fixture != null, "terminal browser fixture writable")
        if fixture != null:
            fixture.store_string(defeat_encoded)
            fixture.close()
    print("MISSION_SNAPSHOT_SMOKE stage=", stage, " failures=", failures)
    quit(1 if failures else 0)
