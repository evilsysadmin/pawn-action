extends SceneTree

const MainRuntime := preload("res://scripts/main.gd")
const DT := 1.0 / 60.0
class Target extends Node2D:
    var dead := false
    var is_game_over := false
var failures := 0

func _initialize() -> void:
    call_deferred("_run")

func expect(ok: bool, message: String) -> void:
    if not ok:
        failures += 1
        push_error(message)

func runtime_at(x: float):
    var game = MainRuntime.new()
    if not game._load_stage_manifest("industrial_front_v1"):
        push_error("industrial stage unavailable")
        return null
    var target := Target.new()
    target.position = Vector2(x, game._floor_y - game.PLAYER_STANDING_HEIGHT * 0.5)
    root.add_child(target)
    game.player = target
    return game

func _run() -> void:
    seed(123)
    var game = runtime_at(110.0)
    var original: Array[Dictionary] = game._build_enemy_roster()
    var opening_weapons := {}
    for i in range(mini(5, original.size())):
        opening_weapons[String(original[i]["weapon"])] = true
    for weapon in ["pistol", "machinegun", "shotgun"]:
        expect(opening_weapons.has(weapon), "opening squad includes " + weapon)
    game.enemies.append(original[0])
    var start_x: float = game.enemies[0]["x"]
    var min_x := start_x
    var opening_shots := 0
    var later_shots := 0
    var first_movement_tick := -1
    for i in range(600):
        game._hostile_fire_gap_remaining = maxf(0.0, game._hostile_fire_gap_remaining - DT)
        game._hostile_grace_remaining = maxf(0.0, game._hostile_grace_remaining - DT)
        game.enemy_projectiles.clear()
        game._update_enemies(DT)
        if i < 118:
            opening_shots += game.enemy_projectiles.size()
            expect(is_equal_approx(float(game.enemies[0]["x"]), start_x), "soldier must respect the initial truce")
        else:
            later_shots += game.enemy_projectiles.size()
        min_x = minf(min_x, float(game.enemies[0]["x"]))
        if first_movement_tick < 0 and min_x < start_x - 0.01:
            first_movement_tick = i
    print("PURSUIT start=", start_x, " nearest=", min_x, " opening_shots=", opening_shots, " later_shots=", later_shots)
    expect(opening_shots == 0, "opening truce must prohibit hostile fire")
    expect(later_shots > 0, "first soldier must attack after the truce")
    expect(first_movement_tick >= 118 and first_movement_tick < 150, "soldier reacts promptly after the two-second truce")
    expect(min_x < start_x - 80.0, "first soldier must pursue a stationary player in the opening")
    game.player.free(); game.free()

    game = runtime_at(1000.0)
    game._obstacles.clear(); game._platforms.clear()
    game._hostile_grace_remaining = 0.0
    for i in range(3):
        game.enemies.append(game._enemy_from_spawn({"x": 1190.0 + float(i) * 80.0, "type": "pawn"}, i, "test"))
    var shots := [0, 0, 0]
    for i in range(900):
        game._hostile_fire_gap_remaining = maxf(0.0, game._hostile_fire_gap_remaining - DT)
        game.enemy_projectiles.clear()
        game._update_enemies(DT)
        for projectile in game.enemy_projectiles:
            var x: float = projectile["position"].x
            var nearest := 0
            var distance := INF
            for j in range(game.enemies.size()):
                var d := absf(game._enemy_fire_origin(game.enemies[j]).x - x)
                if d < distance:
                    distance = d; nearest = j
            shots[nearest] += 1
    print("PURSUIT squad_shots=", shots)
    for i in range(shots.size()):
        expect(shots[i] >= 2, "each soldier must sustain attacks instead of waiting indefinitely: %d" % i)
    game.player.free(); game.free()

    game = runtime_at(1000.0)
    game._obstacles.clear(); game._platforms.clear()
    game._hostile_grace_remaining = 0.0
    var approaching: Dictionary = game._enemy_from_spawn({"x": 1450.0, "type": "pawn"}, 0, "approach")
    approaching["weapon"] = "pistol"
    approaching["reaction"] = 0.0
    approaching["cooldown"] = 0.0
    game.enemies.append(approaching)
    game._update_enemies(DT)
    expect(float(approaching["x"]) < 1450.0, "soldier advances toward a visible target")
    expect(game.enemy_projectiles.size() > 0, "soldier fires immediately while advancing when target is in range")
    game.enemy_projectiles.clear()
    game._hostile_fire_gap_remaining = 0.0
    approaching["cooldown"] = 0.0
    game._obstacles.append(Rect2(1200.0, 400.0, 60.0, 210.0))
    game._update_enemies(DT)
    expect(game.enemy_projectiles.is_empty(), "soldier does not fire through solid cover")
    game.player.free(); game.free()
    print("ENEMY_PURSUIT_SMOKE failures=", failures)
    quit(1 if failures else 0)
