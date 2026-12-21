extends SceneTree

const EnemyVisual := preload("res://scripts/enemy_visual.gd")
const MainRuntime := preload("res://scripts/main.gd")
const PlayerWeaponData := preload("res://scripts/player.gd")
class Target extends Node2D:
    var dead := false
    var is_game_over := false
    func combat_hitbox_rect() -> Rect2:
        return Rect2(global_position - Vector2(24, 42), Vector2(48, 84))
var failures := 0
func _initialize() -> void:
    call_deferred("_run")
func expect(ok: bool, message: String) -> void:
    if not ok:
        failures += 1
        push_error(message)
func _run() -> void:
    for kind in ["pawn", "rook", "scout"]:
        var visual = EnemyVisual.new()
        root.add_child(visual)
        visual.configure(kind, "pistol", 73.0, 34, 34)
        await process_frame
        expect(visual._using_initial_v4, kind + " must use the authored sprite bank")
        for facing in [-1.0, 1.0]:
            visual.sync_state(500.0, 610.0, facing, false, 34, 34)
            for pose in ["", "sit", "lean", "rest"]:
                visual.set_idle_state(pose)
                var expected: Vector2 = visual._facing_root.to_global(visual._integrated_muzzle_position())
                expect(visual.muzzle_global_position().distance_to(expected) < 0.01,
                    "%s muzzle must stay on the authored weapon, facing %s pose %s: actual=%s expected=%s" % [kind, facing, pose, visual.muzzle_global_position(), expected])
        visual.free()
    var game = MainRuntime.new()
    game._world_size = Vector2(5200, 720)
    game._floor_y = 610.0
    game._hostile_grace_remaining = 0.0
    var target := Target.new()
    target.position = Vector2(110, 568)
    root.add_child(target)
    game.player = target
    var visual = EnemyVisual.new()
    root.add_child(visual)
    visual.configure("pawn", "pistol", 73.0, 34, 34)
    await process_frame
    visual.sync_state(500.0, 610.0, -1.0, false, 34, 34)
    visual.set_idle_state("")
    var enemy: Dictionary = game._enemy_from_spawn({"x": 500.0, "type": "pawn"}, 0, "muzzle-test")
    enemy["weapon"] = "pistol"
    game.enemy_visuals[enemy["id"]] = visual
    for facing in [-1.0, 1.0]:
        target.position = Vector2(110.0 if facing < 0.0 else 900.0, 568.0)
        visual.sync_state(500.0, 610.0, facing, false, 34, 34)
        visual.set_idle_state("")
        for weapon in ["pistol", "machinegun", "shotgun", "panzerfaust"]:
            enemy["weapon"] = weapon
            for i in range(8):
                game._hostile_fire_gap_remaining = 0.0
                game.enemy_projectiles.clear()
                game._try_enemy_fire(enemy)
                expect(not game.enemy_projectiles.is_empty(), "visible soldier fires " + weapon)
                for shot in game.enemy_projectiles:
                    expect(Vector2(shot["position"]).distance_to(visual.muzzle_global_position()) < 0.01, "projectile originates at muzzle")
                    var velocity := Vector2(shot["velocity"])
                    expect(is_equal_approx(velocity.length(), float(PlayerWeaponData.WEAPONS[weapon]["speed"])), "enemy " + weapon + " speed matches Matthias")
                    if weapon != "shotgun":
                        expect(absf(velocity.y) < 0.01, "level " + weapon + " shot travels along the horizontal weapon")
    # Different elevations still aim at the actual player rather than firing
    # horizontally into empty space.
    target.position = Vector2(110, 330)
    visual.sync_state(500.0, 610.0, -1.0, false, 34, 34)
    visual.set_idle_state("")
    enemy["weapon"] = "pistol"
    game._hostile_fire_gap_remaining = 0.0
    game.enemy_projectiles.clear()
    game._try_enemy_fire(enemy)
    expect(not game.enemy_projectiles.is_empty() and Vector2(game.enemy_projectiles[0]["velocity"]).y < 0.0, "elevated target receives an upward shot")
    visual.free(); target.free(); game.free()
    print("ENEMY_MUZZLE_ALIGNMENT_SMOKE failures=", failures)
    quit(1 if failures else 0)
