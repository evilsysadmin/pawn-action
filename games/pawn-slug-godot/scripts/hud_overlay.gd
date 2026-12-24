extends CanvasLayer

const WEAPON_LABELS := {
    "pistol": "PISTOLA",
    "machinegun": "AMETRALLADORA",
    "shotgun": "ESCOPETA",
    "panzerfaust": "PANZERFAUST",
}
# Low ammunition is relative to each weapon's normal supply.
const LOW_AMMO := {"machinegun": 18, "shotgun": 5, "panzerfaust": 2}
const HEALTH_PIPS := 3
const MARGIN := 20.0
const MAX_HUD_SCALE := 1.35
const MIN_RENDER_SCALE := 0.80
const METER_WIDTH := 224.0
const STATUS_SIZE := Vector2(304.0, 100.0)
const PICKUP_SIZE := Vector2(304.0, 30.0)
const PICKUP_SECONDS := 1.65
const PICKUP_FADE_SECONDS := 0.30
const OBJECTIVE_SIZE := Vector2(250.0, 72.0)
const GOLD := Color("d7b478")
const MUTED := Color("a4adae")
const INK := Color("f5eddb")
const TRACK := Color("343d40")

var _root: Node
var _player: CharacterBody2D
var _status: Panel
var _objective_panel: Panel
var _accent: ColorRect
var _last_hp := -1
var _damage_flash: Tween
var _health_value: Label
var _health_segments: Array[ColorRect] = []
var _lives: Label
var _grenades: Label
var _weapon: Label
var _ammo: Label
var _objective_title: Label
var _objective: Label
var _objective_track: ColorRect
var _objective_fill: ColorRect
var _boss_ticks: Array[ColorRect] = []
var _pickup_panel: Panel
var _pickup_label: Label
var _pickup_remaining := 0.0
var _last_signature := ""
var _depleted_weapon := ""

func _ready() -> void:
    _root = get_parent()
    _player = _root.get_node_or_null("Player") as CharacterBody2D
    # Keep the legacy bar node alive: main.gd still synchronizes its width.
    # It is no longer visible; the new HUD reads the same authoritative player.
    for node_name in ["Panel", "StatusBar"]:
        var legacy := get_node_or_null(node_name) as Control
        if legacy != null:
            legacy.hide()
    _build_status()
    _build_objective()
    _build_pickup_notice()
    if _player != null and _player.has_signal("weapon_changed"):
        _player.connect("weapon_changed", _on_weapon_changed)
    get_viewport().size_changed.connect(_layout)
    _layout()
    _refresh(true)

func _process(delta: float) -> void:
    _refresh(false)
    _advance_pickup_notice(delta)

func _panel(node_name: String, dimensions: Vector2) -> Panel:
    var panel := Panel.new()
    panel.name = node_name
    panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    panel.size = dimensions
    var style := StyleBoxFlat.new()
    style.bg_color = Color(0.035, 0.052, 0.057, 0.96)
    style.border_color = Color(0.49, 0.46, 0.37, 0.65)
    style.set_border_width_all(1)
    style.set_corner_radius_all(4)
    style.shadow_color = Color(0, 0, 0, 0.32)
    style.shadow_size = 3
    panel.add_theme_stylebox_override("panel", style)
    add_child(panel)
    return panel

func _label(parent: Control, node_name: String, value: String, rect: Rect2,
        font_size: int, color: Color, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
    var label := Label.new()
    label.name = node_name
    label.text = value
    label.position = rect.position
    label.size = rect.size
    label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    label.horizontal_alignment = alignment
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    label.add_theme_font_size_override("font_size", font_size)
    label.add_theme_color_override("font_color", color)
    parent.add_child(label)
    return label

func _rect(parent: Control, node_name: String, rect: Rect2, color: Color) -> ColorRect:
    var shape := ColorRect.new()
    shape.name = node_name
    shape.position = rect.position
    shape.size = rect.size
    shape.color = color
    shape.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(shape)
    return shape

# Small authored vector insignia, independent of the runtime sprite banks.
func _glyph(parent: Control, node_name: String, origin: Vector2, paths: String, tint: Color) -> TextureRect:
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24"><g fill="#ffffff">%s</g></svg>' % paths
    var image := Image.new()
    var glyph := TextureRect.new()
    glyph.name = node_name
    glyph.position = origin
    glyph.size = Vector2(18, 18)
    glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    glyph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
    if image.load_svg_from_string(svg) == OK:
        glyph.texture = ImageTexture.create_from_image(image)
    glyph.modulate = tint
    parent.add_child(glyph)
    return glyph

func _flash_damage() -> void:
    if _damage_flash != null and _damage_flash.is_valid():
        _damage_flash.kill()
    _accent.color = Color("e77761")
    _damage_flash = create_tween()
    _damage_flash.tween_property(_accent, "color", GOLD, 0.32)

func _build_status() -> void:
    _status = _panel("CombatStatus", STATUS_SIZE)
    # Layered plate, recessed instruments and subdued brass details keep the
    # information legible against both bright fire and dark silhouettes.
    _rect(_status, "HeaderPlate", Rect2(5, 5, 294, 37), Color(0.12, 0.15, 0.15, 0.58))
    _rect(_status, "LowerPlate", Rect2(5, 50, 294, 44), Color(0.075, 0.095, 0.095, 0.72))
    _rect(_status, "WeaponWell", Rect2(157, 53, 138, 37), Color(0.025, 0.04, 0.043, 0.75))
    _rect(_status, "TopRim", Rect2(8, 3, 288, 1), Color(0.74, 0.63, 0.43, 0.42))
    _rect(_status, "BottomRim", Rect2(8, 96, 288, 1), Color(0.35, 0.35, 0.30, 0.60))
    _accent = _rect(_status, "Accent", Rect2(1, 9, 3, 82), GOLD)
    for pos in [Vector2(7, 7), Vector2(295, 7), Vector2(7, 91), Vector2(295, 91)]:
        _rect(_status, "Rivet", Rect2(pos, Vector2(2, 2)), Color(0.68, 0.60, 0.43, 0.65))
    _glyph(_status, "PawnInsignia", Vector2(14, 8), '<circle cx="12" cy="5.5" r="3.5"/><path d="M9 10h6l2 7h3v3H4v-3h3z"/>', GOLD)
    _label(_status, "Callsign", "MATTHIAS", Rect2(36, 7, 126, 20), 16, GOLD)
    _label(_status, "HealthCaption", "SALUD", Rect2(165, 8, 56, 18), 11, MUTED)
    _health_value = _label(_status, "HealthValue", "", Rect2(224, 6, 65, 20), 15, INK, HORIZONTAL_ALIGNMENT_RIGHT)
    for i in range(HEALTH_PIPS):
        _rect(_status, "HealthSocket%d" % i, Rect2(13 + i * 93, 29, 91, 10), Color(0.02, 0.03, 0.032, 0.9))
        _health_segments.append(_rect(_status, "HealthPip%d" % i, Rect2(14 + i * 93, 30, 89, 8), TRACK))
    _rect(_status, "Divider", Rect2(14, 47, 276, 1), Color(0.64, 0.69, 0.68, 0.20))
    _label(_status, "LivesCaption", "VIDAS", Rect2(14, 53, 54, 15), 11, MUTED)
    _glyph(_status, "LivesIcon", Vector2(14, 72), '<path d="M12 2l8 3v6c0 5-4 9-8 11-4-2-8-6-8-11V5zm-1 5v4H7v2h4v4h2v-4h4v-2h-4V7z" fill-rule="evenodd"/>', MUTED)
    _lives = _label(_status, "LivesValue", "", Rect2(36, 68, 32, 24), 22, INK)
    _label(_status, "GrenadesCaption", "GRANADAS", Rect2(74, 53, 77, 15), 11, MUTED)
    _glyph(_status, "GrenadeIcon", Vector2(74, 72), '<path d="M11 5h4V3h4v2h-2v3h-2v2c4 1 6 4 6 7 0 3-3 5-9 5s-9-2-9-5c0-3 2-6 6-7V7h2zM8 14v2h8v-2zM8 18v1h8v-1z" fill-rule="evenodd"/>', MUTED)
    _grenades = _label(_status, "GrenadesValue", "", Rect2(96, 68, 48, 24), 22, INK)
    _rect(_status, "AmmoDivider", Rect2(151, 54, 1, 36), Color(0.64, 0.69, 0.68, 0.20))
    _weapon = _label(_status, "WeaponCaption", "", Rect2(162, 53, 127, 15), 11, GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
    _glyph(_status, "AmmoIcon", Vector2(162, 72), '<path d="M3 9l2-5 2 5v9H3zm7 0l2-5 2 5v9h-4zm7 0l2-5 2 5v9h-4zM3 20h4v1H3zm7 0h4v1h-4zm7 0h4v1h-4z"/>', GOLD)
    _ammo = _label(_status, "AmmoValue", "", Rect2(185, 68, 104, 24), 22, INK, HORIZONTAL_ALIGNMENT_RIGHT)

func _build_objective() -> void:
    _objective_panel = _panel("ObjectivePanel", OBJECTIVE_SIZE)
    _objective_title = _label(_objective_panel, "ObjectiveCaption", "OPERACIÓN", Rect2(13, 7, 224, 18), 11, MUTED)
    _objective = _label(_objective_panel, "Objective", "", Rect2(13, 24, 224, 25), 16, INK)
    _objective_track = _rect(_objective_panel, "ProgressTrack", Rect2(13, 56, METER_WIDTH, 5), TRACK)
    _objective_fill = _rect(_objective_panel, "ProgressFill", Rect2(13, 56, 0, 5), GOLD)
    for i in range(1, 4):
        var tick := _rect(_objective_panel, "ArmorTick%d" % i,
            Rect2(13 + METER_WIDTH * float(i) / 4.0 - 1.0, 53, 2, 9), Color("171b20"))
        tick.hide()
        _boss_ticks.append(tick)

func _build_pickup_notice() -> void:
    _pickup_panel = _panel("PickupNotice", PICKUP_SIZE)
    _pickup_label = _label(_pickup_panel, "PickupText", "", Rect2(12, 3, 280, 24), 14, GOLD)
    _pickup_panel.hide()

# Called only by successful world pickup collection, never weapon selection
# or snapshot restoration. One slot intentionally replaces older notices.
func show_pickup(kind: String, gained: int) -> void:
    if kind == "medkit":
        _pickup_label.text = "+%d SALUD" % gained if gained > 0 else "SALUD COMPLETA"
        _pickup_label.add_theme_color_override("font_color", Color("8ec69a") if gained > 0 else MUTED)
    elif kind == "grenade" and gained > 0:
        _pickup_label.text = "+%d GRANADAS" % gained
        _pickup_label.add_theme_color_override("font_color", GOLD)
    elif WEAPON_LABELS.has(kind) and gained > 0:
        _pickup_label.text = "+%d MUNICIÓN · %s" % [gained, WEAPON_LABELS[kind]]
        _pickup_label.add_theme_color_override("font_color", GOLD)
    else:
        return
    _show_notice()

# The real shot emits the depleted weapon with ammo=0, then the pistol.
# A normal selection, restored state or same-weapon pickup does not qualify.
func _on_weapon_changed(weapon_id: String, ammo_remaining: int) -> void:
    if ammo_remaining == 0 and weapon_id != "pistol" and WEAPON_LABELS.has(weapon_id):
        _depleted_weapon = weapon_id
        return
    var depleted := _depleted_weapon
    _depleted_weapon = ""
    if depleted.is_empty() or weapon_id != "pistol" or ammo_remaining != -1:
        return
    _pickup_label.text = "%s · AGOTADA" % WEAPON_LABELS[depleted] if depleted != "panzerfaust" else "PANZERFAUST · AGOTADO"
    _pickup_label.add_theme_color_override("font_color", Color("e77761"))
    _show_notice()

func _show_notice() -> void:
    _pickup_remaining = PICKUP_SECONDS
    _pickup_panel.modulate.a = 1.0
    _pickup_panel.show()

func _advance_pickup_notice(delta: float) -> void:
    if _pickup_remaining <= 0.0:
        return
    _pickup_remaining = maxf(0.0, _pickup_remaining - delta)
    _pickup_panel.modulate.a = clampf(_pickup_remaining / PICKUP_FADE_SECONDS, 0.0, 1.0)
    if _pickup_remaining <= 0.0:
        _pickup_panel.hide()

# Keep small-screen lettering readable without enlarging the world or touch
# controls. Logical canvas sizes and actual window sizes may differ.
func _hud_scale(view_size: Vector2, window_size: Vector2) -> float:
    if view_size.x <= 0.0 or view_size.y <= 0.0 or window_size.x <= 0.0 or window_size.y <= 0.0:
        return 1.0
    var render_scale := minf(window_size.x / view_size.x, window_size.y / view_size.y)
    var boost := clampf(MIN_RENDER_SCALE / render_scale, 1.0, MAX_HUD_SCALE)
    # Do not force a second row merely to enlarge the cards.
    var side_by_side_limit := (view_size.x - 3.0 * MARGIN) / (STATUS_SIZE.x + OBJECTIVE_SIZE.x)
    return minf(boost, maxf(1.0, side_by_side_limit))

func _layout() -> void:
    var view_size := get_viewport().get_visible_rect().size
    var hud_scale := _hud_scale(view_size, Vector2(get_window().size))
    _status.scale = Vector2.ONE * hud_scale
    _objective_panel.scale = Vector2.ONE * hud_scale
    _status.position = Vector2(MARGIN, MARGIN)
    var fits := view_size.x >= (STATUS_SIZE.x + OBJECTIVE_SIZE.x) * hud_scale + 3.0 * MARGIN
    _objective_panel.position = Vector2(
        maxf(MARGIN, view_size.x - MARGIN - OBJECTIVE_SIZE.x * hud_scale) if fits else MARGIN,
        MARGIN if fits else MARGIN + STATUS_SIZE.y * hud_scale + 8.0
    )
    _pickup_panel.scale = Vector2.ONE * hud_scale
    var pickup_y := _status.position.y + STATUS_SIZE.y * hud_scale + 6.0
    if not fits and _objective_panel.visible:
        pickup_y = _objective_panel.position.y + OBJECTIVE_SIZE.y * hud_scale + 6.0
    _pickup_panel.position = Vector2(MARGIN, pickup_y)

func _refresh(force: bool) -> void:
    if _player == null or not is_instance_valid(_player):
        return

    var hp := int(_player.get("hp"))
    var lives := int(_player.get("lives"))
    var grenades := int(_player.get("grenades"))
    var weapon := String(_player.get("weapon"))
    var ammo := int(_player.call("current_ammo")) if _player.has_method("current_ammo") else -1
    var boss_spawned := bool(_root.get("boss_spawned"))
    var boss_defeated := bool(_root.get("boss_defeated"))
    var mission_complete := bool(_root.get("mission_complete"))
    var boss_data = _root.get("boss")
    var boss_hp := -1
    var boss_max_hp := -1
    if boss_data is Dictionary and not boss_data.is_empty():
        boss_hp = int(boss_data.get("hp", -1))
        boss_max_hp = int(boss_data.get("max_hp", -1))

    var signature := str([hp, lives, grenades, weapon, ammo,
        boss_spawned, boss_defeated, mission_complete, boss_hp, boss_max_hp])
    if not force and signature == _last_signature:
        return
    _last_signature = signature

    if _last_hp >= 0 and hp < _last_hp and not force:
        _flash_damage()
    _last_hp = hp
    var health_color := Color("e77761") if hp <= 1 else (GOLD if hp == 2 else Color("8ec69a"))
    _health_value.text = "%d / %d" % [hp, HEALTH_PIPS]
    _health_value.add_theme_color_override("font_color", health_color)
    for i in range(_health_segments.size()):
        _health_segments[i].color = health_color if i < hp else TRACK
    _lives.text = str(lives)
    _lives.add_theme_color_override("font_color", Color("e77761") if lives <= 1 else INK)
    _grenades.text = str(grenades)
    _grenades.add_theme_color_override("font_color", MUTED if grenades <= 0 else INK)
    _weapon.text = String(WEAPON_LABELS.get(weapon, weapon.to_upper()))
    var low_ammo := ammo >= 0 and ammo <= int(LOW_AMMO.get(weapon, 0))
    # A text marker complements colour; the number always remains authoritative.
    _ammo.text = "∞" if ammo < 0 else ("!  %d" % ammo if low_ammo else str(ammo))
    _ammo.add_theme_color_override("font_color", Color("e77761") if ammo >= 0 and ammo <= 1 else (GOLD if low_ammo else INK))

    var objective_color := GOLD
    var objective_ratio := 0.0
    var boss_active := boss_spawned and not boss_defeated and not mission_complete and boss_hp >= 0
    var show_objective := boss_active or boss_defeated or mission_complete
    if _objective_panel.visible != show_objective:
        _objective_panel.visible = show_objective
        _layout()
    _objective_title.text = "OPERACIÓN"
    if mission_complete:
        _objective.text = "MISIÓN COMPLETA"
        objective_color = Color("8ec69a")
        objective_ratio = 1.0
    elif boss_defeated:
        _objective.text = "EXTRACCIÓN  →"
        objective_color = Color("8ec69a")
    elif boss_active:
        _objective_title.text = "PANZER ROOK · JEFE"
        _objective.text = "%d / %d" % [boss_hp, boss_max_hp]
        objective_color = Color("e77761") if boss_hp * 4 > boss_max_hp else Color("f2b063")
        objective_ratio = clampf(float(boss_hp) / float(maxi(1, boss_max_hp)), 0.0, 1.0)
    else:
        _objective.text = ""
    _objective.add_theme_color_override("font_color", objective_color)
    _objective_fill.color = objective_color
    _objective_fill.size.x = METER_WIDTH * objective_ratio
    _objective_title.add_theme_color_override("font_color", objective_color if boss_active else MUTED)
    var meter_y := 53.0 if boss_active else 56.0
    var meter_height := 9.0 if boss_active else 5.0
    _objective_track.position.y = meter_y
    _objective_track.size.y = meter_height
    _objective_fill.position.y = meter_y
    _objective_fill.size.y = meter_height
    for tick in _boss_ticks:
        tick.visible = boss_active
