extends RefCounted

# Pure capture/codec boundary. No disk, browser bridge, scene mutation or
# automatic restore until the complete rehydration contract is implemented.
const VERSION := 1
const MAX_ENCODED := 524288
const WEAPONS := ["pistol", "machinegun", "shotgun", "panzerfaust"]
const STAGES := ["industrial_front_v1", "harbor_raid_v1", "alpine_fortress_v1", "jungle_relay_v1"]
const WORLD_ARRAYS := ["enemies", "pickups", "setpieces", "moving", "collapsing", "destructible", "projectiles", "enemy_projectiles", "grenades"]

static func stage_revision(manifest: Dictionary) -> String:
    # Authored data, not a mutable runtime setpiece list.
    return JSON.stringify(manifest, "", true).sha256_text()

static func _capture_bodies(items: Array, fields: Array) -> Array:
    var result: Array = []
    for item in items:
        var state := {}
        for field in fields:
            state[field] = item[field]
        var body = item.get("body")
        if body != null:
            state["position"] = body.position
            state["rotation"] = body.rotation
        result.append(state)
    return result

static func capture(runtime) -> Dictionary:
    var player = runtime.player
    var setpieces: Array = runtime._setpieces.duplicate(true)
    for item in setpieces:
        var visual = runtime._setpiece_nodes.get(item.get("_id", ""))
        if visual != null and String(item.get("type", "")) in ["convoy", "artillery_barrage"]:
            item["_visual_position"] = visual.position
            item["_visual_visible"] = visual.visible
    var result := {
        "version": VERSION,
        "stage": runtime._stage_id,
        "stage_revision": stage_revision(runtime._stage_manifest),
        "player": {
            "position": player.global_position,
            "velocity": player.velocity,
            "checkpoint": player._checkpoint_position,
            "last_safe": player._last_safe_position,
            "hp": player.hp, "lives": player.lives, "grenades": player.grenades,
            "weapon": player.weapon, "arsenal": player.arsenal.duplicate(true),
            "dead": player.dead, "game_over": player.is_game_over,
            "death_remaining": player._death_remaining, "facing": player.facing,
            "fire_cooldown": player.fire_cooldown, "invuln": player.invuln_remaining,
            "crouching": player._crouching,
            "climbing": player._climbing, "ladder_active": player._ladder_active,
            "active_ladder": player._active_ladder.duplicate(true),
            "climb_elapsed": player._climb_elapsed, "climb_from": player._climb_from,
            "climb_target": player._climb_target,
            "drop_remaining": player._drop_through_remaining,
            "drop_body": String(runtime.get_path_to(player._drop_through_body)) if is_instance_valid(player._drop_through_body) else "",
        },
        "world": {
            "enemies": runtime.enemies.duplicate(true),
            "pickups": runtime.pickups.duplicate(true),
            "setpieces": setpieces,
            "moving": _capture_bodies(runtime._moving_platforms, ["id", "elapsed"]),
            "collapsing": _capture_bodies(runtime._collapsing_platforms, ["id", "state", "timer", "elapsed", "velocity"]),
            "destructible": _capture_bodies(runtime._destructible_setpieces, ["id", "hp", "destroyed"]),
            "obstacle_hp": runtime._obstacle_health(),
            "boss": runtime.boss.duplicate(true),
            "boss_spawned": runtime.boss_spawned, "boss_defeated": runtime.boss_defeated,
            "mission_complete": runtime.mission_complete,
            "projectiles": runtime.projectiles.duplicate(true),
            "enemy_projectiles": runtime.enemy_projectiles.duplicate(true),
            "grenades": runtime.thrown_grenades.duplicate(true),
            "hostile_fire_gap": runtime._hostile_fire_gap_remaining,
            "hostile_grace": runtime._hostile_grace_remaining,
            "enemy_suppression": runtime._enemy_suppression_remaining,
            "enemy_suppression_x": runtime._enemy_suppression_origin_x if is_finite(runtime._enemy_suppression_origin_x) else null,
        },
    }
    return result if valid(result, runtime._stage_id, result["stage_revision"]) else {}

static func _plain(value, depth: int = 0) -> bool:
    if depth > 16:
        return false
    match typeof(value):
        TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
            return true
        TYPE_FLOAT:
            return is_finite(value)
        TYPE_VECTOR2:
            return value.is_finite()
        TYPE_RECT2:
            return value.position.is_finite() and value.size.is_finite()
        TYPE_ARRAY:
            if value.size() > 2048:
                return false
            for item in value:
                if not _plain(item, depth + 1):
                    return false
            return true
        TYPE_DICTIONARY:
            if value.size() > 256:
                return false
            for key in value:
                if typeof(key) != TYPE_STRING or not _plain(value[key], depth + 1):
                    return false
            return true
    return false

static func _int_between(value, low: int, high: int) -> bool:
    return typeof(value) == TYPE_INT and value >= low and value <= high

static func _health_valid(actor: Dictionary) -> bool:
    var maximum = actor.get("max_hp")
    return _int_between(maximum, 1, 100000) and _int_between(actor.get("hp"), 0, int(maximum))

static func valid(data, stage: String, revision: String) -> bool:
    if typeof(data) != TYPE_DICTIONARY or not _plain(data):
        return false
    if data.get("version") != VERSION or stage not in STAGES or data.get("stage") != stage:
        return false
    if revision.length() != 64 or data.get("stage_revision") != revision:
        return false
    var p = data.get("player")
    var w = data.get("world")
    if typeof(p) != TYPE_DICTIONARY or typeof(w) != TYPE_DICTIONARY:
        return false
    for key in ["position", "velocity", "checkpoint", "last_safe", "climb_from", "climb_target"]:
        if typeof(p.get(key)) != TYPE_VECTOR2:
            return false
    if not _int_between(p.get("hp"), 0, 3) or not _int_between(p.get("lives"), 0, 3) or not _int_between(p.get("grenades"), 0, 100000):
        return false
    for key in ["dead", "game_over", "crouching", "climbing", "ladder_active"]:
        if typeof(p.get(key)) != TYPE_BOOL:
            return false
    if p["game_over"] != (p["lives"] == 0) or p["dead"] != (p["hp"] == 0):
        return false
    if p["game_over"] and not p["dead"]:
        return false
    var arsenal = p.get("arsenal")
    if typeof(arsenal) != TYPE_DICTIONARY or arsenal.size() != WEAPONS.size() or p.get("weapon") not in WEAPONS:
        return false
    for weapon in WEAPONS:
        var slot = arsenal.get(weapon)
        if typeof(slot) != TYPE_DICTIONARY or typeof(slot.get("unlocked")) != TYPE_BOOL:
            return false
        if weapon == "pistol":
            if not slot["unlocked"] or slot.get("ammo") != -1:
                return false
        elif not _int_between(slot.get("ammo"), 0, 100000):
            return false
        elif not slot["unlocked"] and slot["ammo"] != 0:
            return false
    var equipped: Dictionary = arsenal[p["weapon"]]
    if not equipped["unlocked"] or equipped["ammo"] == 0:
        return false
    for key in WORLD_ARRAYS:
        var entries = w.get(key)
        if typeof(entries) != TYPE_ARRAY:
            return false
        for item in entries:
            if typeof(item) != TYPE_DICTIONARY:
                return false
    # Optional for backwards compatibility with saves made before static
    # obstacles gained durability. Restore validates count and per-kind maximum.
    if w.has("obstacle_hp"):
        var health = w["obstacle_hp"]
        if typeof(health) != TYPE_ARRAY or health.size() > 2048:
            return false
        for hp in health:
            if not _int_between(hp, 0, 100000):
                return false
    var enemy_ids := {}
    for enemy in w["enemies"]:
        var id = enemy.get("id")
        if typeof(id) != TYPE_STRING or id.is_empty() or enemy_ids.has(id) or not _health_valid(enemy):
            return false
        enemy_ids[id] = true
    for item in w["pickups"]:
        if typeof(item.get("taken")) != TYPE_BOOL:
            return false
    for key in ["boss_spawned", "boss_defeated", "mission_complete"]:
        if typeof(w.get(key)) != TYPE_BOOL:
            return false
    var boss = w.get("boss")
    if typeof(boss) != TYPE_DICTIONARY:
        return false
    if w["boss_spawned"]:
        if not _health_valid(boss) or w["boss_defeated"] != (boss["hp"] == 0):
            return false
    elif not boss.is_empty() or w["boss_defeated"]:
        return false
    return not w["mission_complete"] or w["boss_defeated"]

static func encode(data: Dictionary, stage: String, revision: String) -> String:
    if not valid(data, stage, revision):
        return ""
    # Godot Variant serialization preserves vectors and integer ammo exactly.
    # Object decoding is deliberately never enabled.
    var encoded := Marshalls.raw_to_base64(var_to_bytes(data))
    return encoded if encoded.length() <= MAX_ENCODED else ""

static func decode(encoded: String, stage: String, revision: String) -> Dictionary:
    if encoded.is_empty() or encoded.length() > MAX_ENCODED or encoded.length() % 4 != 0:
        return {}
    var alphabet := RegEx.create_from_string("^[A-Za-z0-9+/]+={0,2}$")
    if alphabet.search(encoded) == null:
        return {}
    var raw := Marshalls.base64_to_raw(encoded)
    var data = bytes_to_var(raw)
    if not valid(data, stage, revision):
        return {}
    return data
