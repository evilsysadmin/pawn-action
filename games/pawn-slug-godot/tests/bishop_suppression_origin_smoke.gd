extends SceneTree

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var runtime = load("res://main.tscn").instantiate()
    root.add_child(runtime)
    var bishop: Dictionary = {}
    for enemy in runtime.enemies:
        if enemy.type == "bishop":
            bishop = enemy
            break
    if bishop.is_empty():
        push_error("Industrial stage has no bishop")
        quit(1)
        return
    bishop.x = 1200.0
    bishop.y = runtime._floor_y
    for player_x in [850.0, 1550.0]:
        runtime.player.global_position = Vector2(player_x, 568.0)
        runtime._sync_enemy_visual(bishop, 0.0)
        var muzzle: Vector2 = runtime._enemy_fire_origin(bishop)
        for lane_index in range(runtime.BISHOP_SUPPRESSION_LANES.size()):
            runtime.enemy_projectiles.clear()
            runtime._hostile_fire_gap_remaining = 0.0
            runtime._hostile_grace_remaining = 0.0
            runtime._fire_bishop_suppression(bishop, lane_index)
            if runtime.enemy_projectiles.size() != 1:
                push_error("Suppression projectile missing")
                quit(1)
                return
            var shot: Dictionary = runtime.enemy_projectiles[0]
            var velocity: Vector2 = shot.velocity
            var lane: Dictionary = runtime.BISHOP_SUPPRESSION_LANES[lane_index]
            var player_speed := float(preload("res://scripts/player.gd").WEAPONS["machinegun"]["speed"])
            if not is_equal_approx(velocity.length(), player_speed):
                push_error("Suppression projectile speed differs from Matthias's machinegun")
                quit(1)
                return
            if not Vector2(shot.position).is_equal_approx(muzzle) or not Vector2(shot.visual_origin).is_equal_approx(muzzle):
                push_error("Suppression tracer starts away from visible muzzle")
                quit(1)
                return
            var travel_time: float = (float(player_x) - muzzle.x) / velocity.x
            var destination_y: float = muzzle.y + velocity.y * travel_time
            if travel_time <= 0.0 or absf(destination_y - (runtime._floor_y - float(lane.height))) > 0.05:
                push_error("Suppression projectile does not reach its intended lane")
                quit(1)
                return
    print("OK bishop suppression leaves muzzle and reaches all lanes in both directions")
    runtime.free()
    quit(0)
