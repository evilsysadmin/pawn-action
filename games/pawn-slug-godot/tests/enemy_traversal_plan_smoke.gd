extends SceneTree

const Plan := preload("res://scripts/enemy_traversal_plan.gd")
const Runtime := preload("res://scripts/main.gd")
var failures := 0

func _initialize() -> void:
    call_deferred("_run")

func _expect(condition: bool, message: String) -> void:
    if not condition:
        failures += 1
        push_error("Enemy traversal projection: " + message)

func _run() -> void:
    var runtime = Runtime.new()
    runtime._world_size = Vector2(1280.0, 720.0)
    runtime._floor_y = 610.0
    var low := Rect2(200.0, 550.0, 60.0, 60.0)
    var high := Rect2(200.0, 492.0, 60.0, 118.0)
    var resolver := Callable(runtime, "_enemy_landing_y")
    runtime._obstacles.assign([low])
    var start := Vector2(145.0, 610.0)
    var predicted := Plan.predict_landing(start, 1.0, 150.0,
        runtime.ENEMY_TRAVERSAL_JUMP_SPEED, runtime.ENEMY_TRAVERSAL_GRAVITY, runtime._world_size, resolver)
    _expect(Plan.reaches_surface(predicted, low), "pawn can land on 60px crate")
    # Cross-check actual physics, not a second copy of the predictor.
    var enemy := {"type": "pawn", "x": start.x, "y": start.y, "hp": 34,
        "vy": -runtime.ENEMY_TRAVERSAL_JUMP_SPEED, "on_ground": false, "traversal_mode": "jump",
        "air_direction": 1.0, "air_speed_scale": 150.0 / 54.0}
    var actual_ticks := 0
    for tick in range(1, Plan.MAX_TICKS + 1):
        enemy["x"] = clampf(float(enemy["x"]) + 150.0 * Plan.TICK_SECONDS, 0.0, runtime._world_size.x)
        runtime._update_enemy_vertical(enemy, Plan.TICK_SECONDS)
        if bool(enemy["on_ground"]):
            actual_ticks = tick
            break
    _expect(actual_ticks > 0 and actual_ticks == int(predicted.get("ticks", -1)), "projected landing tick equals live runtime")
    _expect(Vector2(float(enemy["x"]), float(enemy["y"])).distance_to(predicted.get("position", Vector2.INF)) < 0.01,
        "projected landing point equals live runtime")
    runtime._obstacles.assign([high])
    var unreachable := Plan.predict_landing(start, 1.0, 150.0, runtime.ENEMY_TRAVERSAL_JUMP_SPEED,
        runtime.ENEMY_TRAVERSAL_GRAVITY, runtime._world_size, resolver)
    _expect(not Plan.reaches_surface(unreachable, high), "118px obstacle is above pawn jump apex")
    runtime._obstacles.clear()
    runtime._stage_manifest = {"pits": [{"x": 700.0, "w": 180.0}]}
    var pit_start := Vector2(640.0, 610.0)
    var slow := Plan.predict_landing(pit_start, 1.0, 150.0, runtime.ENEMY_TRAVERSAL_PIT_JUMP_SPEED,
        runtime.ENEMY_TRAVERSAL_GRAVITY, runtime._world_size, resolver)
    _expect(slow.is_empty(), "insufficient horizontal impulse falls into pit")
    var fast := Plan.predict_landing(pit_start, 1.0, 285.0, runtime.ENEMY_TRAVERSAL_PIT_JUMP_SPEED,
        runtime.ENEMY_TRAVERSAL_GRAVITY, runtime._world_size, resolver)
    _expect(Plan.clears_gap(fast, 700.0, 880.0, 1.0, 5.0), "real pit jump reaches opposite bank")
    var reverse := Plan.predict_landing(Vector2(940.0, 610.0), -1.0, 285.0, runtime.ENEMY_TRAVERSAL_PIT_JUMP_SPEED,
        runtime.ENEMY_TRAVERSAL_GRAVITY, runtime._world_size, resolver)
    _expect(Plan.clears_gap(reverse, 700.0, 880.0, -1.0, 5.0), "leftward pit jump also reaches opposite bank")
    _expect(Plan.predict_landing(start, 0.0, 150.0, 500.0, 1180.0, runtime._world_size, resolver).is_empty(),
        "invalid direction fails closed")
    runtime.free()
    print("ENEMY_TRAVERSAL_PLAN_SMOKE failures=%d" % failures)
    quit(0 if failures == 0 else 1)
