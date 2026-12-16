extends SceneTree

const BossArt := preload("res://scripts/boss_visual.gd")
var failures := 0

func _initialize() -> void:
    call_deferred("_run")

func _expect(condition: bool, message: String) -> void:
    if not condition:
        failures += 1
        push_error(message)

func _run() -> void:
    var gallery := Node2D.new()
    root.add_child(gallery)
    var backdrop := ColorRect.new()
    backdrop.size = Vector2(1280.0, 720.0)
    backdrop.color = Color("192226")
    gallery.add_child(backdrop)
    var stages := [780, 420, 120, 0]
    var titles := ["INTACTO", "DAÑADO", "CRÍTICO", "DESTRUIDO"]
    var wrecks: Array[Node2D] = []
    for row in range(2):
        for column in range(stages.size()):
            var art := BossArt.new()
            gallery.add_child(art)
            var x := 160.0 + float(column) * 320.0
            var y := 300.0 + float(row) * 340.0
            var facing := 1.0 if row == 0 else -1.0
            var hp_value: int = stages[column]
            if row == 0:
                art.sync_state(x, y, facing, 780, 780)
                var initial_muzzle := art.muzzle_global_position()
                art.sync_state(x, y, facing, hp_value, 780)
                if hp_value > 0:
                    _expect(art.muzzle_global_position().is_equal_approx(initial_muzzle), "Armor overlay must not shift living muzzle")
            else:
                art.sync_state(x, y, facing, hp_value, 780)
                _expect(art._facing_root.modulate == Color.WHITE, "First restore must not replay hurt flash")
            _expect(is_equal_approx(art._armor_damage.ratio, float(hp_value) / 780.0), "Damage stage derives from HP")
            _expect(art.dead == (hp_value == 0), "Dead visual matches boss state")
            _expect(not Geometry2D.triangulate_polygon(art._muzzle_flash.polygon).is_empty(), "Muzzle flash polygon triangulates")
            if hp_value > 0:
                _expect(art.muzzle_global_position().is_equal_approx(Vector2(x + facing * 98.0, y - 86.0)), "Facing keeps canonical muzzle anchor")
            else:
                art.play_fire(true)
                _expect(not art._muzzle_flash.visible and art._flash_remaining == 0.0, "Destroyed boss cannot display fire flash")
                wrecks.append(art)
            var label := Label.new()
            label.text = titles[column] + " · " + str(int(round(float(hp_value) * 100.0 / 780.0))) + "%"
            label.position = Vector2(x - 100.0, y - 250.0)
            label.add_theme_font_size_override("font_size", 22)
            gallery.add_child(label)
    await create_timer(0.5).timeout
    for art in wrecks:
        _expect(art._body.visible and is_equal_approx(art._body.modulate.a, 1.0), "Wreck remains visible")
        _expect(is_equal_approx(art._facing_root.rotation, deg_to_rad(5.0)), "Live and restored wrecks share settled rotation")
        _expect(art._facing_root.position.is_equal_approx(Vector2(0.0, 6.0)), "Live and restored wrecks share settled pose")
    var capture_dir := OS.get_environment("PAWN_ACTION_BOSS_CAPTURE_DIR")
    if not capture_dir.is_empty():
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        _expect(image != null and not image.is_empty(), "Rendered boss evidence available")
        if image != null and not image.is_empty():
            _expect(image.save_png(capture_dir.path_join("native-panzer-rook-damage.png")) == OK, "Save boss visual gallery")
    gallery.free()
    print("PANZER_ROOK_DAMAGE_SMOKE failures=", failures)
    quit(1 if failures else 0)
