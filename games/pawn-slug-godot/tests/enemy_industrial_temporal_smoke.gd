extends SceneTree

# The user reports oscillation even without approaching the soldier.
# Use the actual industrial map, authored opening roster and v4 EnemyVisual.
# Do not replace geometry with a flat floor or animation with a fake adapter.
const MainRuntime := preload("res://scripts/main.gd")
const EnemyVisual := preload("res://scripts/enemy_visual.gd")
const EnemyUtilityAI := preload("res://scripts/enemy_utility_ai.gd")
const DT := 1.0 / 60.0
const TICKS := 720
const EPSILON := 0.01

class FixedTarget extends Node2D:
    var dead := false
    var is_game_over := false

var failures := 0

func _initialize() -> void:
    call_deferred("_run")

func _expect(condition: bool, message: String) -> void:
    if not condition:
        failures += 1
        push_error(message)

func _run() -> void:
    seed(12345)
    _pressure_intent_regression()
    # Ground positions across the opening, plus actual authored ledges.
    # Each case starts from the original roster and observes the timed truce.
    for target_foot in [
        Vector2(110, 610), Vector2(319, 610), Vector2(330, 610),
        Vector2(450, 610), Vector2(600, 610), Vector2(700, 610),
        Vector2(900, 610), Vector2(1100, 610), Vector2(500, 520),
        Vector2(310, 545), Vector2(950, 400), Vector2(1450, 520),
    ]:
        _trace_case(target_foot)
    print("ENEMY_INDUSTRIAL_TRACE_DONE cases=12 ticks_per_case=%d failures=%d" % [TICKS, failures])
    quit(0 if failures == 0 else 1)

func _pressure_intent_regression() -> void:
    var context := {
        "target_known": true, "visible": true, "distance": 220.0,
        "standoff": 260.0, "role": "assaulter", "enemy_type": "scout",
        "pressure_slot_available": false,
    }
    _expect(EnemyUtilityAI.choose_intent(context) == EnemyUtilityAI.INTENT_HOLD,
        "saturated pressure inside standoff must hold, not request impossible advance")
    context["distance"] = 310.0
    _expect(EnemyUtilityAI.choose_intent(context) == EnemyUtilityAI.INTENT_ADVANCE,
        "saturated pressure outside standoff still permits useful advance")
    context["distance"] = 220.0
    context["pressure_slot_available"] = true
    _expect(EnemyUtilityAI.choose_intent(context) == EnemyUtilityAI.INTENT_SHOOT,
        "opening pressure slot restores shooting at valid range")

func _trace_case(target_foot: Vector2) -> void:
    var runtime = MainRuntime.new()
    if not runtime._load_stage_manifest("industrial_front_v1"):
        _expect(false, "industrial manifest unavailable")
        runtime.free()
        return
    var target := FixedTarget.new()
    target.position = target_foot - Vector2(0, runtime.PLAYER_STANDING_HEIGHT * 0.5)
    root.add_child(target)
    runtime.player = target
    var roster: Array[Dictionary] = runtime._build_enemy_roster()
    # Opening squad: two pawns, scout, knight and grenadier. The latter
    # two retain their real simulation but use no remote art in this test.
    var trace := {}
    for i in range(5):
        var enemy: Dictionary = roster[i]
        runtime.enemies.append(enemy)
        var id := String(enemy["id"])
        var visual = null
        if String(enemy["type"]) in ["pawn", "scout"]:
            visual = EnemyVisual.new()
            var stats: Dictionary = runtime.ENEMY_TYPES[enemy["type"]]
            visual.configure(String(enemy["type"]), String(enemy["weapon"]),
                float(stats["height"]), int(enemy["hp"]), int(enemy["max_hp"]))
            root.add_child(visual)
            visual.set_process(false)
            runtime.enemy_visuals[id] = visual
            runtime._sync_enemy_visual(enemy, 0.0)
            _expect(visual._using_initial_v4, id + " must use actual imported v4 art")
        trace[id] = {
            "last_x": float(enemy["x"]), "last_y": float(enemy["y"]),
            "min_x": float(enemy["x"]), "max_x": float(enemy["x"]),
            "last_dir": 0.0, "reversals": 0, "moving_ticks": 0,
            "intent": String(enemy["ai_intent"]), "intent_changes": 0,
            "mode": String(enemy["traversal_mode"]), "mode_changes": 0,
            "last_facing": float(visual._facing_sign) if visual != null else 0.0,
            "facing_changes": 0, "last_action": "idle", "action_changes": 0,
            "run_ticks": 0, "idle_frames": [], "events": [],
        }

    for tick in range(TICKS):
        runtime._hostile_fire_gap_remaining = maxf(0.0, runtime._hostile_fire_gap_remaining - DT)
        runtime._hostile_grace_remaining = maxf(0.0, runtime._hostile_grace_remaining - DT)
        runtime._enemy_suppression_remaining = maxf(0.0, runtime._enemy_suppression_remaining - DT)
        # Keep a motionless observation target; bullets may be fired and
        # affect squad pressure but do not kill or move the test player.
        runtime.enemy_projectiles.clear()
        runtime._update_enemies(DT)
        for enemy in runtime.enemies:
            var id := String(enemy["id"])
            var state: Dictionary = trace[id]
            var x := float(enemy["x"])
            var y := float(enemy["y"])
            var dx := x - float(state["last_x"])
            var direction := signf(dx) if absf(dx) > EPSILON else 0.0
            var reversed := false
            if not is_zero_approx(direction):
                state["moving_ticks"] = int(state["moving_ticks"]) + 1
                reversed = not is_zero_approx(float(state["last_dir"])) and direction != float(state["last_dir"])
                if reversed:
                    state["reversals"] = int(state["reversals"]) + 1
                state["last_dir"] = direction
            var intent := String(enemy["ai_intent"])
            var mode := String(enemy["traversal_mode"])
            var changed := intent != String(state["intent"]) or mode != String(state["mode"])
            if intent != String(state["intent"]):
                state["intent_changes"] = int(state["intent_changes"]) + 1
            if mode != String(state["mode"]):
                state["mode_changes"] = int(state["mode_changes"]) + 1
            var visual = runtime.enemy_visuals.get(id)
            var action := ""
            if visual != null:
                visual._process(DT)
                action = String(visual._initial_v4_action)
                if action != String(state["last_action"]):
                    state["action_changes"] = int(state["action_changes"]) + 1
                    state["last_action"] = action
                if action == "run":
                    state["run_ticks"] = int(state["run_ticks"]) + 1
                if action == "idle" and not state["idle_frames"].has(visual._frame):
                    state["idle_frames"].append(visual._frame)
                if float(visual._facing_sign) != float(state["last_facing"]):
                    state["facing_changes"] = int(state["facing_changes"]) + 1
                    state["last_facing"] = visual._facing_sign
                _expect(visual.position.distance_to(Vector2(x, y)) <= EPSILON,
                    id + " visual root must follow physical coordinates")
            if (changed or reversed) and state["events"].size() < 24:
                state["events"].append([tick, snappedf(x, 0.1), snappedf(y, 0.1), intent, mode, action, reversed])
            state["last_x"] = x
            state["last_y"] = y
            state["min_x"] = minf(float(state["min_x"]), x)
            state["max_x"] = maxf(float(state["max_x"]), x)
            state["intent"] = intent
            state["mode"] = mode
            if runtime._hostile_grace_remaining > 0.0:
                _expect(absf(x - float(enemy["spawn_x"])) <= EPSILON and absf(y - runtime._floor_y) <= EPSILON,
                    id + " must stay physically still during opening truce")
                if visual != null:
                    _expect(action == "idle", id + " must stay on actual idle row during opening truce")

    for id in trace:
        var state: Dictionary = trace[id]
        print("ENEMY_INDUSTRIAL_TRACE target=%s id=%s %s" % [target_foot, id, JSON.stringify(state)])
        # A purposeful detour or exit nudge can reverse once; the reported
        # repeated approach/retreat loop cannot. Gate the actual reproduced
        # pawn/scout/grenadier cases, not the independent knight PR.
        if (target_foot == Vector2(900, 610) and id == "base-scout-2") or (target_foot == Vector2(950, 400) and id in ["base-pawn-1", "base-scout-2"]) or (target_foot == Vector2(1450, 520) and id in ["base-grenadier-4", "base-scout-2"]):
            _expect(int(state["reversals"]) <= 2,
                "%s target=%s repeated traversal reversals: %d" % [id, target_foot, int(state["reversals"])])
            _expect(int(state["mode_changes"]) <= 8,
                "%s target=%s repeated traversal cycles: %d" % [id, target_foot, int(state["mode_changes"])])
    for visual in runtime.enemy_visuals.values():
        visual.free()
    runtime.enemy_visuals.clear()
    runtime.free()
    target.free()
