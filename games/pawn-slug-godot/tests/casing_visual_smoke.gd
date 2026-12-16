extends SceneTree

const Cases := preload("res://scripts/casing_visual.gd")

func _initialize() -> void:
    var cases := Cases.new()
    var empty: Array[Rect2] = []
    var platform: Array[Rect2] = [Rect2(-100.0, 65.0, 200.0, 20.0)]
    cases.emit_case(Vector2(30.0, 30.0), Vector2.RIGHT, 1.0, "panzerfaust")
    if not cases.is_empty():
        push_error("Rocket weapons must not eject a cartridge")
        quit(1)
        return
    cases.emit_case(Vector2(30.0, 30.0), Vector2.RIGHT, 1.0, "shotgun")
    if cases._cases.size() != 1 or Vector2(cases._cases[0]["velocity"]).x >= 0.0:
        push_error("One backward ejection per shotgun event")
        quit(1)
        return
    var bounced := false
    for frame in range(40):
        cases.advance(1.0 / 60.0, 150.0, platform, empty, empty, empty)
        if int(cases._cases[0]["bounces"]) > 0:
            bounced = true
            break
    if not bounced or Vector2(cases._cases[0]["position"]).y > 65.0:
        push_error("Casing must bounce on platform before floor")
        quit(1)
        return
    cases.advance(2.0, 150.0, platform, empty, empty, empty)
    if not cases.is_empty():
        push_error("Casing lifetime must be bounded")
        quit(1)
        return
    for index in range(80):
        cases.emit_case(Vector2.ZERO, Vector2.LEFT, -1.0, "machinegun")
    if cases._cases.size() != Cases.MAX_CASES or Vector2(cases._cases[0]["velocity"]).x <= 0.0:
        push_error("Bounded mirrored ejections")
        quit(1)
        return
    cases.clear()
    if not cases.is_empty():
        quit(1)
        return
    print("OK casing visual: rocket exclusion, one case, mirrored ejection, bounce, cap and expiry")
    quit(0)
