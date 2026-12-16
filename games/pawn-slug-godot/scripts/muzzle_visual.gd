extends RefCounted
# Player muzzle feedback only. No gameplay randomness or changes to shot origin.
const MAX_EFFECTS := 24

static func profile(weapon: String, pistol_flash: float = 0.085) -> Dictionary:
    match weapon:
        "machinegun":
            return {"flash": 0.060, "smoke": 0.16, "length": 38.0, "width": 6.0, "puffs": 2}
        "shotgun":
            return {"flash": 0.110, "smoke": 0.38, "length": 34.0, "width": 14.0, "puffs": 4}
        "panzerfaust":
            return {"flash": 0.145, "smoke": 0.62, "length": 46.0, "width": 13.0, "puffs": 5}
        _:
            return {"flash": pistol_flash, "smoke": 0.20, "length": 30.0, "width": 8.0, "puffs": 2}

static func lifetime(weapon: String, reduced_motion: bool, pistol_flash: float = 0.085) -> float:
    var p := profile(weapon, pistol_flash)
    return float(p["flash"]) if reduced_motion else float(p["smoke"])

static func sample(weapon: String, age: float, reduced_motion: bool) -> Dictionary:
    var p := profile(weapon)
    var flash_phase := clampf(age / float(p["flash"]), 0.0, 1.0)
    var smoke_phase := clampf(age / float(p["smoke"]), 0.0, 1.0)
    return {
        "flash": (1.0 - flash_phase) * (0.50 if reduced_motion else 1.0),
        "smoke": 0.0 if reduced_motion else maxf(0.0, sin(smoke_phase * PI)) * 0.18,
        "smoke_phase": smoke_phase,
        "flash_phase": flash_phase,
    }

static func draw_effect(canvas: Node2D, effect: Dictionary, reduced_motion: bool) -> void:
    var origin: Vector2 = effect["position"]
    var direction: Vector2 = effect["direction"]
    if direction.length_squared() <= 0.001:
        direction = Vector2.RIGHT
    direction = direction.normalized()
    var side := Vector2(-direction.y, direction.x)
    var weapon := String(effect["weapon"])
    var p := profile(weapon)
    var state := sample(weapon, float(effect["age"]), reduced_motion)
    var length := float(p["length"])
    var width := float(p["width"])
    var smoke_alpha := float(state["smoke"])
    var smoke_phase := float(state["smoke_phase"])
    if smoke_alpha > 0.0 and smoke_phase < 1.0:
        var count := int(p["puffs"])
        for index in range(count):
            var spread := lerpf(-1.0, 1.0, float(index) / float(maxi(1, count - 1)))
            var drift := direction * (5.0 + smoke_phase * length * (0.42 + float(index) * 0.12))
            drift += side * spread * width * (0.20 + smoke_phase * 0.55)
            drift += Vector2.UP * smoke_phase * 9.0
            var radius := 2.0 + width * (0.14 + smoke_phase * 0.30)
            canvas.draw_circle(origin + drift, radius, Color(0.46, 0.48, 0.46, smoke_alpha))
    var alpha := float(state["flash"])
    if alpha <= 0.0:
        return
    var phase := float(state["flash_phase"])
    var extent := length * lerpf(1.0, 0.52, phase)
    var inner := origin + direction * 2.0
    var tip := origin + direction * extent
    var flare := PackedVector2Array([
        inner + side * width * 0.65,
        origin + direction * extent * 0.36 + side * width,
        tip,
        origin + direction * extent * 0.36 - side * width,
        inner - side * width * 0.65,
    ])
    canvas.draw_colored_polygon(flare, Color(1.0, 0.45, 0.12, alpha * 0.66))
    canvas.draw_colored_polygon(PackedVector2Array([
        inner + side * width * 0.38, origin + direction * extent * 0.78,
        inner - side * width * 0.38,
    ]), Color(1.0, 0.88, 0.53, alpha * 0.91))
    canvas.draw_circle(origin + direction * 4.0, 2.5 + width * 0.15, Color(1.0, 0.96, 0.77, alpha * 0.82))
    if reduced_motion:
        return
    if weapon == "shotgun":
        for sign_value in [-1.0, 1.0]:
            var ray := direction.rotated(float(sign_value) * 0.36)
            canvas.draw_line(origin, origin + ray * extent * 0.85, Color(1.0, 0.71, 0.27, alpha * 0.65), 2.4, true)
    elif weapon == "panzerfaust":
        # Local muzzle pressure ring; does not change rocket/explosion behavior.
        canvas.draw_arc(origin, 8.0 + phase * 14.0, 0.0, TAU, 20, Color(0.88, 0.81, 0.64, alpha * 0.32), 2.0, true)
