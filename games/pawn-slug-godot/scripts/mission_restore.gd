extends RefCounted

const Snapshot := preload("res://scripts/mission_snapshot.gd")
const BossVisual := preload("res://scripts/boss_visual.gd")

# Freshly constructed scene only. Validate every identity before touching it;
# no I/O, signals or automatic boot integration in this expansion step.
static func _same_shape(candidate: Dictionary, template: Dictionary) -> bool:
    for key in template:
        if not candidate.has(key) or typeof(candidate[key]) != typeof(template[key]):
            return false
    return true

static func _same_authored(candidate: Dictionary, template: Dictionary, mutable: Array) -> bool:
    for key in template:
        if not candidate.has(key) or (key not in mutable and candidate[key] != template[key]):
            return false
    return true

static func _ladder_valid(runtime, value: Dictionary) -> bool:
    if value.is_empty():
        return true
    var manager = runtime.get_node_or_null("TraversalManager")
    if manager == null:
        return false
    for ladder in manager._ladders:
        if ladder == value:
            return true
    return false

static func _enemy_valid(runtime, actual: Dictionary, template: Dictionary) -> bool:
    return _same_shape(actual, template) and _same_authored(actual, template,
        ["x", "y", "alerted", "reaction", "vy", "on_ground", "traversal_mode",
        "traversal_ladder", "air_direction", "air_speed_scale", "hp", "cooldown",
        "ai_intent", "ai_decision_timer", "ai_commit_remaining", "ai_memory_remaining",
        "ai_last_target_x", "ai_last_target_foot_y", "ai_target_x", "ai_target_foot_y",
        "ai_visible", "ai_grenade_evade", "shell_cooldown", "suppression_cooldown",
        "suppression_shots", "suppression_index", "suppression_shot_cooldown", "leap_cooldown"]) and _ladder_valid(runtime, actual["traversal_ladder"])

static func _roster_valid(runtime, roster: Array, setpieces: Array) -> bool:
    if roster.size() < runtime.enemies.size():
        return false
    for index in range(runtime.enemies.size()):
        if not _enemy_valid(runtime, roster[index], runtime.enemies[index]):
            return false
    var cursor: int = runtime.enemies.size()
    var waves_seen := {}
    while cursor < roster.size():
        var id: String = roster[cursor]["id"]
        var parts := id.split("-")
        if parts.size() != 4 or parts[0] != "wave" or not parts[1].is_valid_int():
            return false
        var index := int(parts[1])
        if index < 0 or index >= setpieces.size() or waves_seen.has(index):
            return false
        var wave: Dictionary = setpieces[index]
        if wave["type"] != "reinforcement_wave" or not wave["_triggered"]:
            return false
        waves_seen[index] = true
        var wave_index := 0
        for spawn in wave.get("enemies", []):
            if typeof(spawn) == TYPE_DICTIONARY:
                if cursor >= roster.size():
                    return false
                var expected: Dictionary = runtime._enemy_from_spawn(spawn, cursor + wave_index, "wave-%02d" % index)
                if not _enemy_valid(runtime, roster[cursor], expected):
                    return false
                cursor += 1
            wave_index += 1
    for index in range(setpieces.size()):
        var item: Dictionary = setpieces[index]
        if item["type"] == "reinforcement_wave" and item["_triggered"] and not waves_seen.has(index):
            if not item.get("enemies", []).is_empty():
                return false
    return true

static func _projectiles_valid(items: Array, kind: String) -> bool:
    for item in items:
        if typeof(item.get("position")) != TYPE_VECTOR2 or typeof(item.get("velocity")) != TYPE_VECTOR2:
            return false
        if kind == "grenades":
            if typeof(item.get("fuse")) != TYPE_FLOAT or typeof(item.get("spin")) != TYPE_FLOAT:
                return false
        else:
            if item.get("weapon") not in Snapshot.WEAPONS or typeof(item.get("explosive")) != TYPE_BOOL:
                return false
            if kind == "projectiles" and not Snapshot._int_between(item.get("damage"), 1, 100000):
                return false
    return true

static func can_restore(runtime, state: Dictionary) -> bool:
    var fresh := Snapshot.capture(runtime)
    if fresh.is_empty() or not Snapshot.valid(state, runtime._stage_id, fresh["stage_revision"]):
        return false
    var p: Dictionary = state["player"]
    var w: Dictionary = state["world"]
    var f: Dictionary = fresh["world"]
    if not _same_shape(p, fresh["player"]) or not _ladder_valid(runtime, p["active_ladder"]):
        return false
    if p["ladder_active"] != not p["active_ladder"].is_empty():
        return false
    if p["climbing"] and p["ladder_active"]:
        return false
    if p["drop_remaining"] < 0.0 or p["death_remaining"] < 0.0 or p["invuln"] < 0.0 or absf(p["facing"]) != 1.0:
        return false
    if p["drop_body"] != "":
        var path := NodePath(p["drop_body"])
        if path.is_absolute() or ".." in String(path).split("/"):
            return false
        var body := runtime.get_node_or_null(path) as PhysicsBody2D
        if body == null or not runtime.player._body_has_one_way_shape(body):
            return false
    elif p["drop_remaining"] > 0.0:
        return false
    for key in ["position", "checkpoint", "last_safe"]:
        var position: Vector2 = p[key]
        if position.x < -100.0 or position.x > runtime._world_size.x + 100.0 or absf(position.y) > 4000.0:
            return false
    for key in ["pickups", "setpieces", "moving", "collapsing", "destructible"]:
        if w[key].size() != f[key].size():
            return false
        for index in range(f[key].size()):
            var saved: Dictionary = w[key][index]
            var original: Dictionary = f[key][index]
            if not _same_shape(saved, original):
                return false
            match key:
                "pickups":
                    if not _same_authored(saved, original, ["taken"]):
                        return false
                "setpieces":
                    if not _same_authored(saved, original, ["_triggered", "_complete", "_hp", "_cooldown", "_phase", "_timer", "_salvos_left", "_target", "_visual_position", "_visual_visible"]):
                        return false
                    if saved.get("type") == "bunker_turret" and not Snapshot._int_between(saved["_hp"], 0, original["_max_hp"]):
                        return false
                    if saved.get("type") == "artillery_barrage" and saved["_phase"] not in ["idle", "cooldown", "warning"]:
                        return false
                _:
                    if saved["id"] != original["id"]:
                        return false
                    if key == "collapsing" and saved["state"] not in ["idle", "warning", "falling", "gone"]:
                        return false
                    if key == "destructible":
                        var max_hp: int = runtime._destructible_setpieces[index]["max_hp"]
                        if not Snapshot._int_between(saved["hp"], 0, max_hp) or saved["destroyed"] != (saved["hp"] == 0):
                            return false
    if w.has("obstacle_hp"):
        var health: Array = w["obstacle_hp"]
        if health.size() != runtime._obstacle_records.size():
            return false
        for index in range(health.size()):
            if not Snapshot._int_between(health[index], 0, int(runtime._obstacle_records[index]["max_hp"])):
                return false
    if not _roster_valid(runtime, w["enemies"], w["setpieces"]):
        return false
    if w["boss_spawned"]:
        var b: Dictionary = w["boss"]
        if b.get("id") != "boss-panzer-rook" or b.get("max_hp") != runtime._boss_hp or b.get("x") != runtime._boss_x:
            return false
        for key in ["regular_cooldown", "shell_cooldown", "shell_windup"]:
            if typeof(b.get(key)) != TYPE_FLOAT:
                return false
        if typeof(b.get("shell_armed")) != TYPE_BOOL:
            return false
    for key in ["projectiles", "enemy_projectiles", "grenades"]:
        if not _projectiles_valid(w[key], key):
            return false
    for key in ["hostile_fire_gap", "hostile_grace", "enemy_suppression"]:
        if typeof(w.get(key)) != TYPE_FLOAT or w[key] < 0.0:
            return false
    return w.get("enemy_suppression_x") == null or typeof(w["enemy_suppression_x"]) == TYPE_FLOAT

static func _restore_body(item: Dictionary, saved: Dictionary, fields: Array) -> void:
    for field in fields:
        item[field] = saved[field]
    var body = item["body"]
    body.position = saved["position"]
    body.rotation = saved["rotation"]
    body.reset_physics_interpolation()

static func apply(runtime, state: Dictionary) -> bool:
    if not can_restore(runtime, state):
        return false
    # Deep copy before handing mutable state to the simulation.
    var w: Dictionary = state["world"].duplicate(true)
    runtime.pickups.assign(w["pickups"])
    runtime._setpieces.assign(w["setpieces"])
    for item in runtime._setpieces:
        var visual = runtime._setpiece_nodes.get(item["_id"])
        if visual == null:
            continue
        match item["type"]:
            "bunker_turret":
                visual.set_health_ratio(float(item["_hp"]) / maxf(1.0, float(item["_max_hp"])))
                visual.set_destroyed(item["_hp"] == 0)
            "convoy", "artillery_barrage":
                visual.position = item["_visual_position"]
                visual.visible = item["_visual_visible"]
                if item["type"] == "artillery_barrage":
                    visual.set_warning(item["_phase"] == "warning")
                item.erase("_visual_position")
                item.erase("_visual_visible")
    for index in range(runtime._moving_platforms.size()):
        _restore_body(runtime._moving_platforms[index], w["moving"][index], ["elapsed"])
    for index in range(runtime._collapsing_platforms.size()):
        var bridge: Dictionary = runtime._collapsing_platforms[index]
        _restore_body(bridge, w["collapsing"][index], ["state", "timer", "elapsed", "velocity"])
        bridge["collision"].disabled = bridge["state"] == "gone"
        bridge["body"].visible = bridge["state"] != "gone"
        bridge["visual"].set_warning(bridge["state"] == "warning")
    for index in range(runtime._destructible_setpieces.size()):
        var item: Dictionary = runtime._destructible_setpieces[index]
        _restore_body(item, w["destructible"][index], ["hp", "destroyed"])
        item["collision"].disabled = item["destroyed"]
        item["visual"].set_health_ratio(float(item["hp"]) / maxf(1.0, float(item["max_hp"])))
        item["visual"].set_destroyed(item["destroyed"])
    runtime._restore_obstacle_health(w.get("obstacle_hp", []))
    runtime.enemies.assign(w["enemies"])
    runtime.boss = w["boss"]
    runtime.boss_spawned = w["boss_spawned"]
    runtime.boss_defeated = w["boss_defeated"]
    runtime.mission_complete = w["mission_complete"]
    if runtime.boss_spawned:
        runtime.boss_visual = BossVisual.new()
        runtime.boss_visual.name = "BossPanzerRook"
        runtime.boss_visual.z_index = 1
        runtime.add_child(runtime.boss_visual)
        runtime._sync_boss_visual()
    runtime.extraction_visual.set_unlocked(runtime.boss_defeated)
    runtime.extraction_visual.set_complete(runtime.mission_complete)
    runtime.projectiles.assign(w["projectiles"])
    runtime.enemy_projectiles.assign(w["enemy_projectiles"])
    runtime.thrown_grenades.assign(w["grenades"])
    runtime._hostile_fire_gap_remaining = w["hostile_fire_gap"]
    runtime._hostile_grace_remaining = w["hostile_grace"]
    runtime._enemy_suppression_remaining = w["enemy_suppression"]
    runtime._enemy_suppression_origin_x = -INF if w["enemy_suppression_x"] == null else w["enemy_suppression_x"]
    # Player last: world collisions and identity are already reconstructed.
    runtime.player.apply_mission_state(state["player"].duplicate(true))
    for enemy in runtime.enemies:
        runtime._add_enemy_visual(enemy)
        runtime._sync_enemy_visual(enemy, 0.0)
    runtime._sync_boss_visual()
    runtime.camera.reset_smoothing()
    runtime._sync_hud()
    runtime.queue_redraw()
    return true
