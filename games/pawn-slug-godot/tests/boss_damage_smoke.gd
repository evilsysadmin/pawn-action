extends SceneTree

const BossArt := preload("res://scripts/boss_visual.gd")
var failures := 0

class HudPlayer extends CharacterBody2D:
    signal weapon_changed(weapon_id: String, ammo_remaining: int)
    var hp := 3
    var lives := 3
    var grenades := 4
    var weapon := "pistol"
    var ammo := -1

    func current_ammo() -> int:
        return ammo

    func equip(id: String, amount: int) -> void:
        weapon = id
        ammo = amount
        weapon_changed.emit(id, amount)

# Only the art port is stubbed; weapon selection, cadence, ammo and signals
# below are the real Player implementation.
class HudWeaponArt extends Node2D:
    var selected := ""
    var fired_with := ""
    func set_weapon(id: String) -> void:
        selected = id
    func set_aim_direction(_direction: Vector2) -> void:
        pass
    func update_visual(_delta: float, _speed: float, _grounded: bool, _crouching: bool, _landed: bool, _vertical_speed: float, _facing: float, fired_now: bool) -> void:
        if fired_now:
            fired_with = selected

class HudStage extends Node2D:
    var _stage_start_x := 0.0
    var _extraction_x := 2000.0
    var boss_spawned := false
    var boss_defeated := false
    var mission_complete := false
    var boss := {}

func _initialize() -> void:
    call_deferred("_run")

func _expect(condition: bool, message: String) -> void:
    if not condition:
        failures += 1
        push_error(message)

# Render actual EnemyVisual nodes in the existing native evidence job.
# Four independent samples avoid wall-clock timing races during capture.
func _capture_enemy_health(capture_dir: String) -> void:
    var scene := Node2D.new()
    root.add_child(scene)
    var backdrop := ColorRect.new()
    backdrop.size = Vector2(1280.0, 720.0)
    backdrop.color = Color("192226")
    scene.add_child(backdrop)
    var enemy_script = load("res://scripts/enemy_visual.gd")
    var states := ["INTACTO", "IMPACTO", "DESVANECIENDO", "OCULTO"]
    for column in range(states.size()):
        var enemy = enemy_script.new()
        enemy.configure("pawn", "machinegun", 160.0, 3, 3)
        scene.add_child(enemy)
        var x := 160.0 + float(column) * 320.0
        enemy.sync_state(x, 430.0, 1.0, false, 3, 3, 1.0)
        enemy.set_process(false)
        if column > 0:
            enemy.sync_state(x, 430.0, 1.0, false, 1, 3, 1.0)
            enemy._update_health_bar(0.0)
            if column == 2:
                enemy._update_health_bar(2.0)
            elif column == 3:
                enemy._update_health_bar(2.3)
        _expect(is_equal_approx(enemy._health_bar_alpha(), [0.0, 1.0, 0.5, 0.0][column]), "Enemy health evidence state: " + states[column])
        var title := Label.new()
        title.text = states[column]
        title.position = Vector2(x - 100.0, 165.0)
        title.add_theme_font_size_override("font_size", 22)
        scene.add_child(title)
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    _expect(image != null and not image.is_empty(), "Rendered enemy health evidence available")
    if image != null and not image.is_empty():
        _expect(image.save_png(capture_dir.path_join("native-enemy-health-context.png")) == OK, "Save contextual enemy health gallery")
    scene.free()

func _draw_blast_gallery(canvas: Node2D) -> void:
    var blast = preload("res://scripts/explosion_visual.gd")
    var ages := [0.05, 0.18, 0.41, 0.63]
    for row in range(2):
        for column in range(ages.size()):
            var center := Vector2(160.0 + 320.0 * column, 215.0 + 340.0 * row)
            blast.draw_effect(canvas, {"position": center, "age": ages[column], "duration": 0.82, "radius": 120.0}, row == 1)

# Existing native render job; samples use the actual production draw function.
func _capture_explosion_stages(capture_dir: String) -> void:
    var scene := Node2D.new()
    root.add_child(scene)
    var backdrop := ColorRect.new()
    backdrop.size = Vector2(1280.0, 720.0)
    backdrop.color = Color("192226")
    scene.add_child(backdrop)
    var canvas := Node2D.new()
    canvas.draw.connect(_draw_blast_gallery.bind(canvas))
    scene.add_child(canvas)
    var titles := ["DESTELLO", "FUEGO", "HUMO", "BRASAS"]
    for row in range(2):
        for column in range(titles.size()):
            var label := Label.new()
            label.text = titles[column] + (" · REDUCIDO" if row == 1 else "")
            label.position = Vector2(45.0 + 320.0 * column, 35.0 + 340.0 * row)
            label.add_theme_font_size_override("font_size", 20)
            scene.add_child(label)
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    _expect(image != null and not image.is_empty(), "Rendered explosion evidence available")
    if image != null and not image.is_empty():
        _expect(image.save_png(capture_dir.path_join("native-explosion-stages.png")) == OK, "Save explosion visual stages")
    scene.free()

func _draw_supply_gallery(canvas: Node2D) -> void:
    var art = preload("res://scripts/pickup_visual.gd")
    for i in range(art.KINDS.size()):
        var x := 128.0 + float(i) * 256.0
        # First row at actual logical gameplay size, second enlarged 3x for inspection.
        art.draw_effect(canvas, Vector2(x, 225), art.KINDS[i])
        canvas.draw_set_transform(Vector2(x, 495), 0.0, Vector2(3, 3))
        art.draw_effect(canvas, Vector2.ZERO, art.KINDS[i])
        canvas.draw_set_transform(Vector2.ZERO)

func _capture_supply_cases(capture_dir: String) -> void:
    var scene := Node2D.new()
    root.add_child(scene)
    var backdrop := ColorRect.new()
    backdrop.size = Vector2(1280, 720)
    backdrop.color = Color("192226")
    scene.add_child(backdrop)
    var canvas := Node2D.new()
    canvas.draw.connect(_draw_supply_gallery.bind(canvas))
    scene.add_child(canvas)
    var titles := ["AMETRALLADORA", "ESCOPETA", "PANZERFAUST", "GRANADAS", "BOTIQUÍN"]
    for i in range(titles.size()):
        var label := Label.new()
        label.text = titles[i]
        label.position = Vector2(30 + i * 256, 110)
        label.add_theme_font_size_override("font_size", 18)
        scene.add_child(label)
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    _expect(image != null and not image.is_empty(), "Rendered supply case evidence available")
    if image != null and not image.is_empty():
        # A nonempty viewport is not evidence that the actual prop rendered.
        # Check the center of every case at both gameplay and enlarged scale.
        for i in range(titles.size()):
            var cx := 128 + i * 256
            for cy in [225, 495]:
                var visible_pixels := 0
                for yy in range(int(cy) - 8, int(cy) + 9):
                    for xx in range(cx - 10, cx + 11):
                        var color := image.get_pixel(xx, yy)
                        if maxf(color.r, maxf(color.g, color.b)) > 0.25:
                            visible_pixels += 1
                _expect(visible_pixels >= 20, "Rendered supply case %s at y=%d" % [titles[i], cy])
        _expect(image.save_png(capture_dir.path_join("native-supply-cases.png")) == OK, "Save supply case gallery")
    scene.free()

func _hud_ammo_feedback(capture_dir: String) -> void:
    var stage := HudStage.new()
    root.add_child(stage)
    var player := HudPlayer.new()
    player.name = "Player"
    stage.add_child(player)
    var hud = preload("res://scripts/hud_overlay.gd").new()
    stage.add_child(hud)
    hud.set_process(false)
    _expect(hud._ammo.text == "∞" and not hud._pickup_panel.visible, "Initial pistol has no false warning")
    player.equip("machinegun", 19)
    hud._refresh(false)
    _expect(hud._ammo.text == "19", "Normal ammo remains plain")
    player.equip("machinegun", 18)
    hud._refresh(false)
    _expect(hud._ammo.text == "!  18" and hud._ammo.get_theme_color("font_color") == hud.GOLD, "Low ammo has textual marker")
    player.equip("machinegun", 1)
    player.lives = 1
    hud._refresh(false)
    _expect(hud._ammo.text == "!  1" and hud._ammo.get_theme_color("font_color") == Color("e77761"), "Last round is critical")
    _expect(hud._lives.get_theme_color("font_color") == Color("e77761"), "Last life is critical")
    if not capture_dir.is_empty():
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        _expect(image != null and not image.is_empty() and image.save_png(capture_dir.path_join("native-hud-critical-ammo.png")) == OK, "Save critical HUD state")
    player.equip("machinegun", 0)
    _expect(not hud._pickup_panel.visible, "Depletion alone does not invent a pistol switch")
    player.equip("pistol", -1)
    hud._refresh(false)
    _expect(hud._ammo.text == "∞" and hud._weapon.text == "PISTOLA", "HUD shows the equipped fallback accurately")
    _expect(hud._pickup_panel.visible and hud._pickup_label.text == "AMETRALLADORA · AGOTADA", "Real zero-to-pistol sequence gives feedback")
    if not capture_dir.is_empty():
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        _expect(image != null and not image.is_empty() and image.save_png(capture_dir.path_join("native-hud-ammo-fallback.png")) == OK, "Save fallback HUD state")
    hud._advance_pickup_notice(hud.PICKUP_SECONDS)
    _expect(not hud._pickup_panel.visible, "Depletion notice expires")
    player.equip("shotgun", 4)
    player.equip("pistol", -1)
    _expect(not hud._pickup_panel.visible, "Manual switch is not depletion")
    player.equip("shotgun", 0)
    player.equip("shotgun", 10)
    player.equip("pistol", -1)
    _expect(not hud._pickup_panel.visible, "Intervening refill cancels pending depletion")
    hud.show_pickup("medkit", 1)
    _expect(hud._pickup_label.text == "+1 SALUD", "Real pickups retain existing notice")
    stage.free()

func _hud_real_last_round() -> void:
    var stage := HudStage.new()
    root.add_child(stage)
    var player = preload("res://tests/player_probe.gd").new()
    player.name = "Player"
    stage.add_child(player)
    var art := HudWeaponArt.new()
    player.add_child(art)
    player._art = art
    var touch = preload("res://scripts/touch_controls.gd").new()
    touch._touch_enabled = true
    player._touch_controls = touch
    var hud = preload("res://scripts/hud_overlay.gd").new()
    stage.add_child(hud)
    hud.set_process(false)
    var weapons := {
        "machinegun": "AMETRALLADORA · AGOTADA",
        "shotgun": "ESCOPETA · AGOTADA",
        "panzerfaust": "PANZERFAUST · AGOTADO",
    }
    for id in weapons:
        touch._fire = false
        player.arsenal[id] = {"unlocked": true, "ammo": 1}
        _expect(player.select_weapon(id), "Real player equips last round: " + id)
        hud._refresh(true)
        _expect(hud._ammo.text == "!  1" and not hud._pickup_panel.visible, "Equip is not a depletion event: " + id)
        player.fire_cooldown = 0.0
        touch._fire = true
        _expect(player._update_fire_input(Vector2.RIGHT), "Real last shot fires: " + id)
        hud._refresh(false)
        _expect(art.fired_with == id and art.selected == "pistol", "Last round uses original weapon pose before fallback: " + id)
        _expect(player.weapon == "pistol" and player.arsenal[id]["ammo"] == 0, "Real fallback: " + id)
        _expect(hud._ammo.text == "∞" and hud._weapon.text == "PISTOLA", "HUD reflects real fallback: " + id)
        _expect(hud._pickup_panel.visible and hud._pickup_label.text == weapons[id], "Actual last-shot signal drives HUD notice: " + id)
        _expect(is_equal_approx(player.fire_cooldown, float(player.WEAPONS[id]["cadence"])), "Fallback preserves shot recovery: " + id)
        hud._advance_pickup_notice(hud.PICKUP_SECONDS)
    player._touch_controls = null
    touch.free()
    stage.free()

func _run() -> void:
    _hud_real_last_round()
    var capture_dir := OS.get_environment("PAWN_ACTION_BOSS_CAPTURE_DIR")
    await _hud_ammo_feedback(capture_dir)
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
            _expect(art._body.texture != null, "Illustrated boss texture is available")
            if art._body.texture != null:
                var footprint := art._body.texture.get_size() * art._body.scale
                _expect(footprint.is_equal_approx(Vector2(215.04, 140.8)), "Boss artwork keeps its gameplay footprint")
                _expect((art._body.scale * art._armor_damage.scale).is_equal_approx(Vector2(0.42, 0.55)), "Damage marks retain their attachment scale")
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
    if not capture_dir.is_empty():
        await RenderingServer.frame_post_draw
        var image := root.get_texture().get_image()
        _expect(image != null and not image.is_empty(), "Rendered boss evidence available")
        if image != null and not image.is_empty():
            _expect(image.save_png(capture_dir.path_join("native-panzer-rook-damage.png")) == OK, "Save boss visual gallery")
    gallery.free()
    if not capture_dir.is_empty():
        await _capture_enemy_health(capture_dir)
        await _capture_explosion_stages(capture_dir)
        await _capture_supply_cases(capture_dir)
    print("PANZER_ROOK_DAMAGE_SMOKE failures=", failures)
    quit(1 if failures else 0)
