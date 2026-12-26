extends SceneTree

const TouchControls := preload("res://scripts/touch_controls.gd")
var _failures: Array[String] = []

func _initialize() -> void:
    call_deferred("_run")

func _check(condition: bool, message: String) -> void:
    if not condition:
        _failures.append(message)
        push_error(message)

func _touch(controls, index: int, point: Vector2, pressed: bool, canceled: bool = false) -> void:
    var event := InputEventScreenTouch.new()
    event.index = index
    event.position = point
    event.pressed = pressed
    event.canceled = canceled
    controls._input(event)

func _center(group: Control, caption: String) -> Vector2:
    for child in group.get_children():
        if child is Button and child.text == caption:
            return child.get_global_rect().get_center()
    return Vector2(-1000, -1000)

func _run() -> void:
    var controls := TouchControls.new()
    root.add_child(controls)
    # A headless runner has no touchscreen; exercise the real UI and input
    # handler without changing its production device detection.
    if controls._root == null:
        controls._touch_enabled = true
        controls._build_ui()
    controls.show()
    controls._layout_controls()
    await process_frame
    var right := _center(controls._left_group, "→")
    var fire := _center(controls._right_group, "FIRE")
    var grenade := _center(controls._right_group, "GR")
    var weapon := _center(controls._right_group, "ARMA")
    var taps: Array[int] = []
    controls.weapon_cycle_requested.connect(func(step: int): taps.append(step))

    _touch(controls, 1, right, true)
    _touch(controls, 2, fire, true)
    _check(controls.move_axis() == 1.0 and controls.fire_pressed(), "Independent fingers move and fire together")
    _touch(controls, 3, fire, true)
    _touch(controls, 2, fire, false)
    _check(controls.fire_pressed(), "Releasing one finger cannot cancel another")
    _touch(controls, 3, Vector2.ZERO, false, true)
    _check(not controls.fire_pressed() and controls.move_axis() == 1.0, "Cancelled fire clears only its owner")
    _touch(controls, 4, grenade, true)
    _check(controls.grenade_pressed(), "Grenade hold is independent")
    controls.release_all()
    _check(controls.move_axis() == 0.0 and not controls.grenade_pressed() and controls._touch_targets.is_empty(), "Release clears all ownership")
    _touch(controls, 4, grenade, false)
    _check(not controls.grenade_pressed(), "Late release cannot restore old action")

    _touch(controls, 5, weapon, true)
    _touch(controls, 5, weapon, false, true)
    _check(taps.is_empty(), "Cancelled weapon tap must not cycle")
    _touch(controls, 6, weapon, true)
    _touch(controls, 6, Vector2.ZERO, false)
    _check(taps.is_empty(), "Release outside must not cycle weapon")
    _touch(controls, 7, weapon, true)
    _touch(controls, 7, weapon, false)
    _check(taps == [1], "Completed weapon tap emits exactly once")

    _touch(controls, 8, fire, true)
    controls._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
    _check(not controls.fire_pressed() and controls._touch_targets.is_empty(), "Focus loss clears fire")
    _touch(controls, 9, right, true)
    paused = true
    _check(controls.move_axis() == 0.0 and controls._touch_targets.is_empty(), "Pause clears held movement")
    paused = false
    controls.queue_free()
    await process_frame
    print("Pawn Action touch ownership: %s" % ("PASS" if _failures.is_empty() else "FAIL"))
    quit(0 if _failures.is_empty() else 1)
