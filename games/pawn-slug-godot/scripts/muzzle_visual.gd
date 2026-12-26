extends RefCounted
# Local arcade shot feedback. No gameplay randomness or changes to shot origin.
const MAX_EFFECTS := 24

static func profile(weapon: String, pistol_flash: float = 0.085) -> Dictionary:
    match weapon:
        "machinegun":
            return {"flash": 0.055, "smoke": 0.18, "length": 39.0, "width": 7.0, "puffs": 2}
        "shotgun":
            return {"flash": 0.090, "smoke": 0.38, "length": 32.0, "width": 15.0, "puffs": 4}
        "panzerfaust":
            return {"flash": 0.120, "smoke": 0.62, "length": 46.0, "width": 13.0, "puffs": 5}
        _:
            return {"flash": pistol_flash, "smoke": 0.20, "length": 26.0, "width": 8.0, "puffs": 2}

static func lifetime(weapon: String, reduced_motion: bool, pistol_flash: float = 0.085) -> float:
    var p := profile(weapon, pistol_flash)
    return float(p["flash"]) if reduced_motion else float(p["smoke"])

static func sample(weapon: String, age: float, reduced_motion: bool) -> Dictionary:
    var p := profile(weapon)
    var flash_phase := clampf(age / float(p["flash"]), 0.0, 1.0)
    var smoke_phase := clampf(age / float(p["smoke"]), 0.0, 1.0)
    return {
        "flash": pow(1.0 - flash_phase, 1.6) * (0.50 if reduced_motion else 1.0),
        "smoke": 0.0 if reduced_motion else maxf(0.0, sin(smoke_phase * PI)) * 0.18,
        "smoke_phase": smoke_phase,
        "flash_phase": flash_phase,
    }

# A directional irregular silhouette with monotonically ordered edges.
# No random calls in draw: repeated renders of the same shot are identical.
static func flame_points(length: float, width: float, variant: int) -> PackedVector2Array:
    var bias := float(posmod(variant, 4)) / 3.0
    return PackedVector2Array([
        Vector2(0.0, -width * 0.24),
        Vector2(length * 0.18, -width * (0.83 + bias * 0.17)),
        Vector2(length * 0.29, -width * 0.48),
        Vector2(length * 0.49, -width * (0.72 - bias * 0.20)),
        Vector2(length * 0.65, -width * 0.22),
        Vector2(length, 0.0),
        Vector2(length * 0.65, width * 0.22),
        Vector2(length * 0.46, width * (0.60 + bias * 0.24)),
        Vector2(length * 0.27, width * 0.40),
        Vector2(length * 0.16, width * (1.0 - bias * 0.15)),
        Vector2(0.0, width * 0.24),
    ])

static func tracer_length(projectile: Dictionary, maximum: float) -> float:
    # Old fixture dictionaries may lack an origin. Newly spawned rounds always
    # carry one; their luminous tail can never extend behind the launch point.
    if not projectile.has("visual_origin"):
        return maximum
    var position: Vector2 = projectile["position"]
    var launch: Vector2 = projectile["visual_origin"]
    return clampf(position.distance_to(launch), 0.0, maximum)

static func tracer_profile(weapon: String) -> Vector3:
    # x = tail extent, y = outer width, z = compact bright head radius.
    match weapon:
        "machinegun": return Vector3(39.0, 3.2, 1.8)
        "shotgun": return Vector3(12.0, 2.0, 1.4)
        "panzerfaust": return Vector3(42.0, 7.0, 4.5)
        _: return Vector3(23.0, 2.8, 2.0)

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
    var variant := int(effect.get("variant", 0))
    var flare := PackedVector2Array()
    for point in flame_points(extent, width * lerpf(1.0, 0.64, phase), variant):
        flare.append(origin + direction * point.x + side * point.y)
    # Soft warm envelope, irregular orange flame, narrow incandescent core.
    # Reduced motion keeps a local, lower-opacity flash without sparks/halo.
    if not reduced_motion:
        canvas.draw_circle(origin + direction * 5.0, width * 1.15, Color(1.0, 0.42, 0.08, alpha * 0.13))
    canvas.draw_colored_polygon(flare, Color(1.0, 0.36, 0.065, alpha * 0.78))
    canvas.draw_colored_polygon(PackedVector2Array([
        origin - side * width * 0.20,
        origin + direction * extent * 0.22 - side * width * 0.44,
        origin + direction * extent * 0.81,
        origin + direction * extent * 0.24 + side * width * 0.38,
        origin + side * width * 0.20,
    ]), Color(1.0, 0.76, 0.27, alpha * 0.96))
    canvas.draw_colored_polygon(PackedVector2Array([
        origin - side * width * 0.17,
        origin + direction * extent * 0.48,
        origin + side * width * 0.17,
    ]), Color(1.0, 0.98, 0.84, alpha))
    if reduced_motion:
        return
    for index in range(3):
        var sign_value := -1.0 if (index + variant) % 2 == 0 else 1.0
        var ray := direction.rotated(sign_value * (0.16 + 0.13 * float(index)))
        var distance := extent * (0.72 + phase * 0.45 + float(index) * 0.12)
        var tip := origin + ray * distance
        canvas.draw_line(tip - ray * (3.0 + alpha * 4.0), tip, Color(1.0, 0.71, 0.24, alpha * 0.68), 1.2, true)
    if weapon == "shotgun":
        for sign_value in [-1.0, 1.0]:
            var ray := direction.rotated(float(sign_value) * 0.36)
            canvas.draw_line(origin, origin + ray * extent * 0.85, Color(1.0, 0.71, 0.27, alpha * 0.65), 2.4, true)
    elif weapon == "panzerfaust":
        # Local muzzle pressure ring; does not change rocket/explosion behavior.
        canvas.draw_arc(origin, 8.0 + phase * 14.0, 0.0, TAU, 20, Color(0.88, 0.81, 0.64, alpha * 0.32), 2.0, true)
