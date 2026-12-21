extends SceneTree
const Utility := preload("res://scripts/enemy_utility_ai.gd")
var failures := 0
func _initialize() -> void: call_deferred("_run")
func expect(ok: bool, message: String) -> void:
    if not ok:
        failures += 1
        push_error(message)
func _run() -> void:
    var game = load("res://main.tscn").instantiate()
    root.add_child(game)
    game.set_process(false)
    game.player.set_physics_process(false)
    game.player.global_position = Vector2(900.0, game._floor_y - game.PLAYER_STANDING_HEIGHT * 0.5)
    var enemy: Dictionary = game.enemies[1]
    enemy["x"] = 1200.0
    enemy["y"] = game._floor_y
    enemy["on_ground"] = true
    enemy["ai_last_target_x"] = 900.0
    enemy["ai_last_target_foot_y"] = game._floor_y
    enemy["ai_memory_remaining"] = 5.0
    enemy["ai_intent"] = ""
    enemy["ai_decision_timer"] = 0.0
    enemy["ai_commit_remaining"] = 0.0
    var stats: Dictionary = game.ENEMY_TYPES["pawn"]
    print("COVER_RECORDS ",game._obstacle_records.map(func(x): return x["rect"]))
    var candidate: Dictionary = game._enemy_cover_destination(enemy,stats,900.0,game._floor_y)
    print("COVER_CANDIDATE ",candidate)
    expect(not candidate.is_empty(), "nearby intact cover is reachable")
    var selected_seed := 0
    for candidate_seed in range(100):
        seed(candidate_seed)
        if Utility.should_take_cover(randf(), 0):
            selected_seed = candidate_seed
            break
    seed(selected_seed)
    game._update_enemy_ai_plan(enemy,stats,200.0,0.0)
    print("COVER_PLAN ",enemy["ai_intent"]," target=",enemy["ai_target_x"])
    expect(enemy["ai_intent"] == Utility.INTENT_COVER, "soldier selects nearby cover")
    if enemy["ai_intent"] == Utility.INTENT_COVER:
        var start: float = enemy["x"]
        for i in range(60):
            game._update_enemy_ai_plan(enemy,stats,200.0,1.0/60.0)
            game._update_soldier_movement(enemy,stats,200.0,float(enemy["ai_target_x"])-float(enemy["x"]),absf(float(enemy["ai_target_x"])-float(enemy["x"])),1.0/60.0)
        print("COVER_MOVEMENT start=",start," end=",enemy["x"]," target=",enemy["ai_target_x"]," intent=",enemy["ai_intent"])
        expect(float(enemy["x"]) < start, "soldier moves toward cover")
        expect(enemy["ai_intent"] == Utility.INTENT_COVER, "commitment remains stable en route")
        var snapshot = preload("res://scripts/mission_snapshot.gd").capture(game)
        var fresh = load("res://main.tscn").instantiate()
        root.add_child(fresh)
        fresh.set_process(false)
        fresh.player.set_physics_process(false)
        expect(preload("res://scripts/mission_restore.gd").apply(fresh, snapshot), "cover plan and obstacle health restore together")
        if fresh.enemies.size() > 1:
            expect(String(fresh.enemies[1].get("ai_intent", "")) == Utility.INTENT_COVER, "saved cover commitment survives restore")
        fresh.free()
        for idx in range(game._obstacle_records.size()):
            game._damage_obstacle(idx,10000)
        game._update_enemy_ai_plan(enemy,stats,200.0,1.0/60.0)
        expect(enemy["ai_intent"] != Utility.INTENT_COVER, "destroyed cover immediately invalidates plan")
    expect(Utility.should_take_cover(0.0,0) and not Utility.should_take_cover(0.99,4), "soldiers can choose cover or make a mistake")
    game.free()
    print("ENEMY_COVER_SMOKE failures=",failures)
    quit(1 if failures else 0)
