extends SceneTree

const SetpieceVisual := preload("res://scripts/setpiece_visual.gd")
var _failures: Array[String] = []
var _capture_dir := OS.get_environment("PAWN_ACTION_MENU_CAPTURE_DIR")

func _initialize() -> void:
    call_deferred("_run")

func _check(condition: bool, message: String) -> void:
    if not condition:
        _failures.append(message)
        push_error(message)

func _wait_scene(path: String) -> bool:
    for frame in range(120):
        if current_scene != null and current_scene.scene_file_path == path:
            return true
        await process_frame
    _check(false, "Scene not reached: " + path)
    return false

func _capture(filename: String) -> void:
    if _capture_dir.is_empty():
        return
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    if image == null or image.is_empty():
        _check(false, "Missing rendered menu evidence: " + filename)
        return
    var error := image.save_png(_capture_dir.path_join(filename))
    _check(error == OK, "Could not save rendered menu evidence: " + filename)

func _setpiece_evidence() -> void:
    var gallery := Node2D.new()
    root.add_child(gallery)
    var backdrop := ColorRect.new()
    backdrop.size = Vector2(1280.0, 720.0)
    backdrop.color = Color("182023")
    gallery.add_child(backdrop)
    var kinds := ["destructible_barricade", "destructible_platform", "bunker_turret"]
    var subjects: Array[Node2D] = []
    for row in range(kinds.size()):
        for column in range(3):
            var art := SetpieceVisual.new()
            var size := Vector2(220.0, 100.0) if row != 1 else Vector2(260.0, 30.0)
            art.configure(kinds[row], size, "night_front" if row == 0 else "harbor_dusk")
            art.position = Vector2(250.0 + float(column) * 390.0, 210.0 + float(row) * 190.0)
            art.set_health_ratio([1.0, 0.32, 0.0][column])
            art.set_destroyed(column == 2)
            art.set_process(false)
            gallery.add_child(art)
            subjects.append(art)
            _check(art._fragments.is_empty(), "Restored damage state must not replay impacts")
            if row == 0:
                var title := Label.new()
                title.text = ["INTACT", "DAMAGED", "DESTROYED"][column]
                title.position = Vector2(art.position.x - 75.0, 32.0)
                title.add_theme_font_size_override("font_size", 22)
                gallery.add_child(title)
    await _capture("native-setpiece-damage-stages.png")
    for art in subjects:
        for i in range(12):
            art.pulse_damage(0.3, false)
        _check(art._fragments.size() == SetpieceVisual.MAX_FRAGMENTS, "Cosmetic fragment cap")
        art._advance_damage_fx(0.12)
    await _capture("native-setpiece-impact.png")
    for art in subjects:
        art._advance_damage_fx(SetpieceVisual.FRAGMENT_SECONDS)
        _check(art._fragments.is_empty(), "Fragments expire completely")
    gallery.free()

# Evidence from the actual mission scene and HUD, with a controlled boss
# encounter. Keep it after lifecycle assertions and out of headless runs.
func _capture_boss_hud() -> void:
    current_scene._render_home()
    current_scene._buttons[0].pressed.emit()
    if not await _wait_scene("res://main.tscn"):
        return
    var game = current_scene
    var player = game.get_node("Player")
    game.set_physics_process(false)
    player.set_physics_process(false)
    var deadline := Time.get_ticks_msec() + 15000
    while not player.visual_ready() and Time.get_ticks_msec() < deadline:
        await process_frame
    _check(player.visual_ready(), "Boss HUD capture player sprite ready")
    if not player.visual_ready():
        return
    player.global_position = Vector2(maxf(game._boss_trigger_x + 10.0, game._boss_x - 300.0), game._floor_y - 42.0)
    game.camera.reset_smoothing()
    game.camera.force_update_scroll()
    game._spawn_boss_if_needed()
    _check(game.boss_spawned and not game.boss.is_empty(), "Boss HUD capture uses actual spawned boss")
    if not game.boss_spawned or game.boss.is_empty():
        return
    var hud = game.get_node("HUD")
    hud._refresh(true)
    _check(hud._boss_ticks[0].visible and hud._objective_fill.size.y == 9.0, "Boss armor meter displayed")
    await _capture("native-hud-boss-active.png")
    game.boss["hp"] = maxi(1, int(float(game.boss["max_hp"]) * 0.20))
    hud._refresh(true)
    _check(hud._objective_fill.color == Color("f2b063"), "Critical boss armor tint displayed")
    await _capture("native-hud-boss-critical.png")

func _opaque_foot_line(cell: Image) -> int:
    for y in range(cell.get_height() - 1, (cell.get_height() >> 1) - 1, -1):
        var opaque_pixels := 0
        for x in range(cell.get_width()):
            if cell.get_pixel(x, y).a >= 0.5:
                opaque_pixels += 1
        if opaque_pixels >= 3:
            return y + 1
    return -1

func _capture_ground_contact(game, player: CharacterBody2D) -> void:
    var art = player.get_node_or_null("MatthiasArt")
    var sprite := player.get_node_or_null("MatthiasArt/FacingRoot/FxRoot/CanonicalBody") as AnimatedSprite2D
    var collision := player.get_node_or_null("CollisionShape2D") as CollisionShape2D
    if art == null or sprite == null or collision == null:
        _check(false, "Missing real player visual or collision geometry")
        return
    var settled := 0
    for tick in range(120):
        await physics_frame
        if player.is_on_floor() and sprite.animation == &"idle" and absf(player.velocity.y) < 1.0:
            settled += 1
            if settled >= 5:
                break
        else:
            settled = 0
    await _capture("native-matthias-ground-contact.png")
    _check(settled >= 5, "Matthias never settled into a grounded idle pose")
    if settled < 5:
        return
    var generation := String(art.atlas_generation())
    _check(generation == "strict-v6-polished", "Grounding capture must use the verified v6 pistol atlas, got " + generation)
    _check(art.atlas_sha256() == "f07fa7f1493e27ebbe7d5734e9389e08e69d911ff53a5365048dc15cfd44bfbf", "Native v6 pistol source hash differs")
    var shape := collision.shape as RectangleShape2D
    if shape == null or sprite.sprite_frames == null:
        _check(false, "Missing grounded player shape or SpriteFrames")
        return
    var collision_foot := collision.to_global(Vector2(0.0, shape.size.y * 0.5)).y
    var floor_y := float(game._floor_y)
    _check(absf(collision_foot - floor_y) <= 2.0, "Spawn collision foot differs from visible floor")
    var count := sprite.sprite_frames.get_frame_count(&"idle")
    _check(count > 0, "No authored idle frames")
    if count <= 0:
        return
    var first := sprite.sprite_frames.get_frame_texture(&"idle", 0) as AtlasTexture
    if first == null or first.atlas == null:
        _check(false, "Idle frames do not reference the loaded atlas")
        return
    var source := first.atlas.get_image()
    if source == null or source.is_empty():
        _check(false, "Cannot read actual canonical atlas pixels")
        return
    for index in range(count):
        var frame := sprite.sprite_frames.get_frame_texture(&"idle", index) as AtlasTexture
        if frame == null or frame.atlas != first.atlas:
            _check(false, "Idle frame does not share the canonical bank")
            continue
        var region := Rect2i(frame.region)
        var cell := source.get_region(region)
        var foot_line := _opaque_foot_line(cell)
        if foot_line < 0:
            _check(false, "No opaque boot line in idle frame %d" % index)
            continue
        var local_foot := Vector2(0.0, float(foot_line)) + sprite.offset
        if sprite.centered:
            local_foot.y -= frame.get_size().y * 0.5
        var visual_foot := sprite.to_global(local_foot).y
        var gap := collision_foot - visual_foot
        print("MATTHIAS_GROUND_CONTACT generation=%s frame=%d/%d floor=%.2f collision_foot=%.2f visual_foot=%.2f gap=%.2f alpha_line=%d" % [
            generation, index, count, floor_y, collision_foot, visual_foot, gap, foot_line
        ])
        _check(absf(gap) <= 6.0, "Idle frame %d visual boot gap %.2f exceeds 6 world pixels" % [index, gap])

func _check_pause_audio(menu) -> void:
    # Isolate preference writes from the actual user's saved settings.
    var original_path: String = menu._settings_path
    var original_volume: float = menu._master_volume
    var original_last: float = menu._last_nonzero_volume
    var test_path := "user://pawn_action_audio_smoke_%d.cfg" % Time.get_ticks_usec()
    menu._settings_path = test_path
    menu._render_audio()
    await process_frame
    var slider := menu._content.find_child("MasterVolume", true, false) as HSlider
    _check(slider != null and slider.get_global_rect().size.x > 0.0, "Audio slider is laid out")
    menu._on_master_volume_changed(0.20)
    menu._toggle_mute()
    _check(is_zero_approx(menu._master_volume), "Mute silences the selected volume")
    menu._last_nonzero_volume = 0.85
    menu._load_settings()
    _check(is_equal_approx(menu._last_nonzero_volume, 0.20), "Muted preference retains exact prior volume after reload")
    menu._toggle_mute()
    _check(is_equal_approx(menu._master_volume, 0.20), "Unmute restores 20 percent, not 85 percent")
    await process_frame
    slider = menu._content.find_child("MasterVolume", true, false) as HSlider
    if slider != null and slider.get_global_rect().size.x > 0.0:
        var rect := slider.get_global_rect()
        var touch := InputEventScreenTouch.new()
        touch.index = 3
        touch.pressed = true
        touch.position = rect.position + Vector2(rect.size.x * 0.40, rect.size.y * 0.5)
        menu._input(touch)
        _check(is_equal_approx(menu._master_volume, 0.40), "Touch sets slider without mouse emulation")
        var drag := InputEventScreenDrag.new()
        drag.index = 3
        drag.position = rect.position + Vector2(rect.size.x * 0.70, rect.size.y * 0.5)
        menu._input(drag)
        _check(is_equal_approx(menu._master_volume, 0.70), "Touch drag updates selected volume")
        touch.pressed = false
        touch.position = rect.position + Vector2(0.0, rect.size.y * 0.5)
        menu._input(touch)
        _check(is_zero_approx(menu._master_volume) and menu._mute_button.text == "Restaurar sonido", "Slider zero updates mute action")
        _check(menu._touch_index == -1, "Touch release clears slider ownership")
    menu._settings_path = original_path
    menu._master_volume = original_volume
    menu._last_nonzero_volume = original_last
    menu._apply_audio()
    menu._render_main()
    DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))

func _run() -> void:
    await _setpiece_evidence()
    root.set_meta("pawn_action_boot_routed", true)
    change_scene_to_file("res://front_menu.tscn")
    if not await _wait_scene("res://front_menu.tscn"):
        quit(1)
        return
    await _capture("native-front-menu.png")
    current_scene._render_stages()
    _check(current_scene._buttons.size() == 5, "All four stage choices and back must exist")
    await _capture("native-stage-selection.png")
    current_scene._render_home()
    current_scene._buttons[0].pressed.emit()
    if not await _wait_scene("res://main.tscn"):
        quit(1)
        return
    var game = current_scene
    var player = game.get_node("Player")
    if not _capture_dir.is_empty():
        # The native capture is a real game scene, not a mock. Await its
        # normal sprite bootstrap so the defeat picture includes Matthias.
        var deadline := Time.get_ticks_msec() + 90000
        while not player.visual_ready() and Time.get_ticks_msec() < deadline:
            await process_frame
        _check(player.visual_ready(), "Native capture player sprite not ready")
        if not player.visual_ready():
            quit(1)
            return
        await _capture_ground_contact(game, player)
    player.lives = 2
    player.invuln_remaining = 0.0
    player.take_damage(player.hp)
    _check(not game._run_ending and player.lives == 1, "Non-final death must not return to menu")
    player._respawn()
    player.invuln_remaining = 0.0
    player.take_damage(player.hp)
    _check(game._run_ending and player.is_game_over, "Final death must end mission")
    _check(game.has_node("GameOver"), "Final death needs visible Game Over")
    _check(not game.get_node("HUD").visible, "HUD must not compete with Game Over")
    await create_timer(1.0, true, false, true).timeout
    _check(paused, "Final death must freeze battlefield")
    var title := game.get_node("GameOver").find_child("GameOverTitle", true, false) as Label
    _check(title != null and title.is_visible_in_tree() and title.text == "GAME OVER", "Final defeat title must be visible")
    game.pause_menu.toggle_pause()
    _check(paused, "Pause shortcut must not reopen the defeated run")
    await _capture("native-game-over.png")
    await create_timer(3.3, true, false, true).timeout
    if not await _wait_scene("res://front_menu.tscn"):
        quit(1)
        return
    _check(not paused, "Menu must not inherit paused scene tree")
    await _capture("native-menu-after-defeat.png")
    current_scene._render_stages()
    current_scene._buttons[1].pressed.emit()
    if not await _wait_scene("res://main.tscn"):
        quit(1)
        return
    game = current_scene
    player = game.get_node("Player")
    _check(game._stage_id == "harbor_raid_v1", "Selected stage must override previous stage")
    _check(player.hp == player.MAX_HP and player.lives == player.STARTING_LIVES, "New run must start fresh")
    game.pause_menu.toggle_pause()
    _check(paused, "Pause must still work")
    await _check_pause_audio(game.pause_menu)
    game.pause_menu._request_exit()
    if not await _wait_scene("res://front_menu.tscn"):
        quit(1)
        return
    _check(not paused, "Pause exit must return to an unpaused menu")
    if not _capture_dir.is_empty():
        await _capture_boss_hud()
    print("Pawn Action menu lifecycle: %s" % ("PASS" if _failures.is_empty() else "FAIL"))
    quit(0 if _failures.is_empty() else 1)
