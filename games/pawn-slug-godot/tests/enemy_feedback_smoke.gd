extends SceneTree

const EnemyArt := preload("res://scripts/enemy_visual.gd")
var failures := 0

func _initialize() -> void:
    call_deferred("_run")

func _expect(condition: bool, message: String) -> void:
    if not condition:
        failures += 1
        push_error(message)

func _capture(filename: String) -> void:
    var directory := OS.get_environment("PAWN_ACTION_ENEMY_CAPTURE_DIR")
    if directory.is_empty():
        return
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    _expect(image != null and not image.is_empty(), "Rendered enemy feedback evidence")
    if image != null and not image.is_empty():
        _expect(image.save_png(directory.path_join(filename)) == OK, "Save " + filename)

func _run() -> void:
    var gallery := Node2D.new()
    root.add_child(gallery)
    var background := ColorRect.new()
    background.size = Vector2(1280.0, 720.0)
    background.color = Color("20282b")
    gallery.add_child(background)
    var enemies: Array[Node2D] = []
    var restored: Array[Node2D] = []
    var kinds := ["pawn", "rook", "scout", "bishop"]
    for row in range(2):
        for column in range(kinds.size()):
            var actor := EnemyArt.new()
            gallery.add_child(actor)
            var facing := 1.0 if row == 0 else -1.0
            var x := 160.0 + float(column) * 320.0
            var y := 310.0 + float(row) * 340.0
            var kind: String = kinds[column]
            actor.configure(kind, "machinegun", 92.0, 100, 100)
            actor.sync_state(x, y, facing, false, 100, 100)
            actor.set_idle_state("")
            _expect(not Geometry2D.triangulate_polygon(actor._muzzle_flash.polygon).is_empty(), "Simple flash geometry")
            var muzzle := actor.muzzle_global_position()
            var body_texture: Texture2D = actor._body.texture
            var expected_region: Vector2 = actor._body.region_rect.size
            for hit in range(1, 8):
                actor.sync_state(x, y, facing, false, 100 - hit * 5, 100)
            _expect(actor._impact_feedback.particles.size() == 18, "Rapid-hit particles capped")
            _expect(actor.muzzle_global_position().is_equal_approx(muzzle), "Hurt never moves real muzzle")
            _expect(actor._body.texture == body_texture and actor._body.region_rect.size == expected_region, "Atlas and cell geometry preserved")
            _expect(not actor.dead, "Nonlethal hits stay alive")
            if kind != "bishop":
                _expect(actor._initial_v4_action == "hurt", "Canonical hurt animation retained")
            enemies.append(actor)
            var label := Label.new()
            label.text = kind.to_upper() + (" · RIGHT" if row == 0 else " · LEFT")
            label.position = Vector2(x - 100.0, y - 245.0)
            label.add_theme_font_size_override("font_size", 22)
            gallery.add_child(label)
            var ghost := EnemyArt.new()
            gallery.add_child(ghost)
            ghost.configure(kind, "machinegun", 92.0, 0, 100)
            ghost.sync_state(x, y, facing, false, 0, 100)
            _expect(ghost.dead and not ghost._facing_root.visible, "Restored casualty stays hidden")
            _expect(ghost._impact_feedback.particles.is_empty(), "Restore never replays hit FX")
            _expect(not ghost._facing_root.has_node("BishopCasualtyBody"), "Restored dead bishop never creates a fresh corpse")
            restored.append(ghost)
    await _capture("native-enemy-impact.png")
    await create_timer(0.45).timeout
    for actor in enemies:
        _expect(actor._impact_feedback.particles.is_empty(), "Particles expire after hits")
        _expect(actor._facing_root.modulate.is_equal_approx(Color.WHITE), "Rapid-hit flash returns to normal")
        var facing: float = actor._facing_sign
        actor.sync_state(actor.position.x, actor.position.y, facing, false, 0, 100)
        _expect(actor.dead and not actor._muzzle_flash.visible, "Dead actor cannot display muzzle flash")
        if actor.enemy_type == "bishop":
            var corpse := actor._facing_root.get_node_or_null("BishopCasualtyBody") as Node2D
            _expect(corpse != null and corpse.get_parent() == actor._facing_root and corpse.is_visible_in_tree(), "Bishop body and weapon share casualty transform")
        actor.play_fire()
        actor.sync_state(actor.position.x, actor.position.y, -facing, false, 0, 100)
        _expect(actor._facing_sign == facing, "Casualty facing stays fixed after death")
    await create_timer(0.28).timeout
    await _capture("native-enemy-fall.png")
    await create_timer(0.50).timeout
    for actor in enemies:
        _expect(actor._impact_feedback.particles.is_empty(), "Death debris expires")
        _expect(is_zero_approx(actor._facing_root.modulate.a), "Corpse fade completes")
        _expect(is_equal_approx(actor._facing_root.rotation, deg_to_rad(-76.0 * actor._facing_sign)), "Fall direction remains stable")
    gallery.free()
    print("ENEMY_FEEDBACK_SMOKE failures=", failures)
    quit(1 if failures else 0)
