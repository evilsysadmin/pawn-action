extends CanvasLayer

func present(progress: float, reduced_motion: bool) -> void:
    layer = 120
    process_mode = Node.PROCESS_MODE_ALWAYS
    var veil := ColorRect.new()
    veil.color = Color(0.025, 0.027, 0.033, 0.82)
    add_child(veil)
    veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    veil.mouse_filter = Control.MOUSE_FILTER_STOP
    var center := CenterContainer.new()
    veil.add_child(center)
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var stack := VBoxContainer.new()
    stack.add_theme_constant_override("separation", 14)
    center.add_child(stack)
    stack.add_child(_label("S H A D O W O P S   /   O P E R A C I Ó N   F A L L I D A", 17, Color("d6a078")))
    var title := _label("GAME OVER", 100, Color("f2ddc7"))
    title.name = "GameOverTitle"
    # Use the same embedded fallback font on native and Web, not an OS font.
    var display_font := FontVariation.new()
    display_font.base_font = ThemeDB.fallback_font
    display_font.variation_embolden = 0.65
    title.add_theme_font_override("font", display_font)
    title.add_theme_constant_override("outline_size", 6)
    title.add_theme_color_override("font_outline_color", Color("411d1a"))
    stack.add_child(title)
    var rule := ColorRect.new()
    rule.color = Color("c35c3c")
    rule.custom_minimum_size = Vector2(200, 4)
    rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    stack.add_child(rule)
    stack.add_child(_label("AVANCE DE LA MISIÓN  ·  %d%%" % roundi(clampf(progress, 0.0, 1.0) * 100.0), 22, Color("cfb08c")))
    stack.add_child(_label("Regresando al menú principal…", 17, Color("c0c3c6")))
    if not reduced_motion:
        veil.modulate.a = 0.0
        var fade := create_tween()
        fade.tween_property(veil, "modulate:a", 1.0, 0.22)

func _label(value: String, font_size: int, tint: Color) -> Label:
    var label := Label.new()
    label.text = value
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    label.add_theme_font_size_override("font_size", font_size)
    label.add_theme_color_override("font_color", tint)
    label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    return label
