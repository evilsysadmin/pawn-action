extends Control
# A full-bleed title screen, not an administrative dashboard.
# Scene transitions keep the Godot engine and the authenticated browser alive.
const ParallaxArt := preload("res://scripts/parallax_layer_visual.gd")
const GAME_SCENE := "res://main.tscn"
const STAGES := [
    ["industrial_front_v1", "Frente industrial"],
    ["harbor_raid_v1", "Asalto al puerto"],
    ["alpine_fortress_v1", "Fortaleza alpina"],
    ["jungle_relay_v1", "Puesto en la jungla"],
]
const INK := Color("080d13")
const IVORY := Color("f6ead0")
const BRASS := Color("c4a06a")
const RUST := Color("d36c49")

var _background: Node2D
var _content: VBoxContainer
var _actions: VBoxContainer
var _buttons: Array[Button] = []
var _transitioning := false
var _touch_target: Button
var _touch_index := -1

func _ready() -> void:
    var session := get_tree().root
    if not session.has_meta("pawn_action_boot_routed"):
        session.set_meta("pawn_action_boot_routed", true)
        var direct := OS.get_environment("PAWN_SLUG_STAGE")
        if OS.has_feature("web"):
            var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
            direct = String(bridge.missionBootStage()) if bridge != null else ""
        for stage in STAGES:
            if direct == stage[0]:
                _start_stage(direct)
                return
    _build_title()
    _render_home()
    resized.connect(_layout)
    _layout()
    if OS.has_feature("web"):
        var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
        if bridge != null:
            bridge.notifyParent("menu-ready")

func _build_title() -> void:
    var base := ColorRect.new()
    base.color = INK
    add_child(base)
    base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    base.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _background = Node2D.new()
    add_child(_background)
    var sky := ParallaxArt.new()
    _background.add_child(sky)
    sky.configure(Vector2(1600, 720), 720.0, "sky", 17)
    var industrial := ParallaxArt.new()
    _background.add_child(industrial)
    industrial.configure(Vector2(1600, 720), 610.0, "industrial_art", 17)
    industrial.scale = Vector2(1.0, 1.2)
    if OS.has_feature("web"):
        var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
        if bridge != null and bool(bridge.prefersReducedMotion()):
            sky.set_process(false)

    _gradient(Vector2(0, 0), Vector2(1, 0),
        [0.0, 0.37, 0.72, 1.0],
        [Color(0.025, 0.035, 0.047, 0.96), Color(0.025, 0.035, 0.047, 0.83), Color(0.025, 0.035, 0.047, 0.17), Color(0.025, 0.035, 0.047, 0.02)])
    _gradient(Vector2(0, 0), Vector2(0, 1),
        [0.0, 0.58, 1.0],
        [Color(0.015, 0.022, 0.03, 0.18), Color(0.015, 0.022, 0.03, 0.0), Color(0.015, 0.022, 0.03, 0.88)])

    _content = VBoxContainer.new()
    _content.add_theme_constant_override("separation", 13)
    add_child(_content)
    _content.add_child(_label("S H A D O W O P S   /   A R C A D E", 15, BRASS))
    var title := _label("PAWN ACTION", 80, IVORY)
    # Use the same embedded fallback font on native and Web, not an OS font.
    var display_font := FontVariation.new()
    display_font.base_font = ThemeDB.fallback_font
    display_font.variation_embolden = 0.65
    title.add_theme_font_override("font", display_font)
    title.add_theme_constant_override("outline_size", 5)
    title.add_theme_color_override("font_outline_color", Color("171b20"))
    _content.add_child(title)
    var stripe := ColorRect.new()
    stripe.color = RUST
    stripe.custom_minimum_size = Vector2(92, 4)
    stripe.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _content.add_child(stripe)
    _content.add_child(_label("MATTHIAS  /  RUN & GUN", 19, BRASS))
    _actions = VBoxContainer.new()
    _actions.add_theme_constant_override("separation", 5)
    _content.add_child(_actions)

func _gradient(from: Vector2, to: Vector2, offsets: Array, colors: Array) -> void:
    var grad := Gradient.new()
    grad.offsets = PackedFloat32Array(offsets)
    grad.colors = PackedColorArray(colors)
    var texture := GradientTexture2D.new()
    texture.gradient = grad
    texture.width = 256
    texture.height = 256
    texture.fill_from = from
    texture.fill_to = to
    var rect := TextureRect.new()
    rect.texture = texture
    rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    rect.stretch_mode = TextureRect.STRETCH_SCALE
    rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(rect)
    rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _layout() -> void:
    if _background == null:
        return
    var scale_factor := maxf(size.x / 1280.0, size.y / 720.0)
    _background.scale = Vector2.ONE * scale_factor
    _background.position = (size - Vector2(1280.0, 720.0) * scale_factor) * 0.5
    _content.position = Vector2(maxf(28.0, size.x * 0.075), maxf(24.0, size.y * 0.12))
    _content.size = Vector2(minf(size.x * 0.84, 800.0), 0.0)

func _label(value: String, font_size: int, tint: Color) -> Label:
    var label := Label.new()
    label.text = value
    label.add_theme_font_size_override("font_size", font_size)
    label.add_theme_color_override("font_color", tint)
    label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    return label

func _clear_actions() -> void:
    _touch_target = null
    _touch_index = -1
    _buttons.clear()
    for child in _actions.get_children():
        _actions.remove_child(child)
        child.queue_free()

func _button(value: String, action: Callable, primary: bool = false) -> Button:
    var button := Button.new()
    button.text = value
    button.alignment = HORIZONTAL_ALIGNMENT_LEFT
    button.custom_minimum_size = Vector2(410.0, 55.0)
    button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    button.add_theme_font_size_override("font_size", 24 if primary else 21)
    button.add_theme_color_override("font_color", IVORY if primary else Color("b9bdbe"))
    button.add_theme_color_override("font_hover_color", IVORY)
    button.add_theme_color_override("font_focus_color", IVORY)
    for state in ["normal", "hover", "pressed", "focus"]:
        var style := StyleBoxFlat.new()
        style.bg_color = Color(0.08, 0.10, 0.12, 0.78) if state != "normal" else Color(0.08, 0.10, 0.12, 0.40 if primary else 0.0)
        style.border_color = RUST if primary else BRASS
        style.border_width_left = 4 if state != "normal" or primary else 0
        style.content_margin_left = 20.0
        style.content_margin_right = 14.0
        if state == "focus":
            style.draw_center = false
        button.add_theme_stylebox_override(state, style)
    button.pressed.connect(action)
    _actions.add_child(button)
    _buttons.append(button)
    return button

func _render_home() -> void:
    _clear_actions()
    var saved_stage := ""
    if OS.has_feature("web"):
        var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
        if bridge != null:
            saved_stage = String(bridge.missionLastStage())
    if not saved_stage.is_empty():
        _stage_button(saved_stage, "", true)
        if _mission_kind(saved_stage) == "active":
            _button("NUEVA PARTIDA", _confirm_new_game.bind(saved_stage))
    else:
        _button("JUGAR", _start_stage.bind("industrial_front_v1"), true)
    _button("ELEGIR ESCENARIO", _render_stages)
    _button("CONTROLES", _render_controls)
    _buttons[0].grab_focus()

func _render_stages() -> void:
    _clear_actions()
    for stage in STAGES:
        _stage_button(String(stage[0]), String(stage[1]).to_upper())
    _button("VOLVER", _render_home)
    _buttons[0].grab_focus()

func _mission_kind(stage: String) -> String:
    if OS.has_feature("web"):
        var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
        if bridge != null:
            return String(bridge.missionKind(stage))
    return ""

func _confirm_new_game(stage: String) -> void:
    _clear_actions()
    _actions.add_child(_label("¿EMPEZAR DE CERO?", 26, IVORY))
    _actions.add_child(_label("Se perderá el progreso de esta misión.", 19, BRASS))
    var confirm := _button("EMPEZAR NUEVA PARTIDA", _retry_stage.bind(stage))
    var cancel := _button("CANCELAR", _render_home, true)
    # Explicit focus links survive rebuilding the action list. Default remains
    # Cancel; selecting the destructive action requires a deliberate move.
    confirm.focus_neighbor_bottom = confirm.get_path_to(cancel)
    confirm.focus_neighbor_top = confirm.get_path_to(cancel)
    cancel.focus_neighbor_top = cancel.get_path_to(confirm)
    cancel.focus_neighbor_bottom = cancel.get_path_to(confirm)
    cancel.grab_focus()

func _stage_button(stage: String, label: String, primary: bool = false) -> void:
    var kind := _mission_kind(stage)
    var prefix := ""
    match kind:
        "active": prefix = "CONTINUAR"
        "defeat": prefix = "REINTENTAR"
        "victory": prefix = "NUEVA PARTIDA"
    if label.is_empty():
        for entry in STAGES:
            if entry[0] == stage:
                label = String(entry[1]).to_upper()
                break
    var value := label if prefix.is_empty() else prefix + " · " + label
    var action := _start_stage.bind(stage)
    if kind in ["defeat", "victory"]:
        action = _retry_stage.bind(stage)
    _button(value, action, primary)

func _retry_stage(stage: String) -> void:
    if OS.has_feature("web"):
        var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
        if bridge == null or not bool(bridge.discardMission(stage)):
            _clear_actions()
            _actions.add_child(_label("No se pudo borrar el guardado.", 20, RUST))
            _button("VOLVER", _render_home, true).grab_focus()
            return
    _start_stage(stage)

func _render_controls() -> void:
    _clear_actions()
    _actions.add_child(_label("A / D  ·  Mover     ESPACIO  ·  Saltar", 20, IVORY))
    _actions.add_child(_label("Z  ·  Disparar     X  ·  Granada", 20, IVORY))
    _actions.add_child(_label("1–4 / Q / E  ·  Armas     ESC  ·  Pausa", 20, IVORY))
    _actions.add_child(_label("Mando y controles táctiles disponibles.", 17, BRASS))
    _button("VOLVER", _render_home)
    _buttons[0].grab_focus()

func _input(event: InputEvent) -> void:
    if _transitioning or not event is InputEventScreenTouch:
        return
    if event.pressed:
        if _touch_index != -1:
            return
        for button in _buttons:
            if button.is_visible_in_tree() and button.get_global_rect().has_point(event.position):
                _touch_target = button
                _touch_index = event.index
                button.grab_focus()
                get_viewport().set_input_as_handled()
                return
    elif event.index == _touch_index:
        var target := _touch_target
        _touch_target = null
        _touch_index = -1
        get_viewport().set_input_as_handled()
        if is_instance_valid(target) and target.is_visible_in_tree() and target.get_global_rect().has_point(event.position):
            target.pressed.emit()

func _start_stage(stage: String) -> void:
    if _transitioning:
        return
    _transitioning = true
    get_tree().root.set_meta("pawn_action_next_stage", stage)
    call_deferred("_open_game")

func _open_game() -> void:
    if get_tree().change_scene_to_file(GAME_SCENE) != OK:
        _transitioning = false
        push_error("Pawn Action: could not start mission")
