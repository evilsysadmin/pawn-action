extends RefCounted
# Surface mapping follows authored material/kind, not guessed pixel colours.
const MAX_EFFECTS := 64
const FOREGROUND_Z := 6

static func profile(surface: String) -> Vector3:
    # x = lifetime, y = particle budget, z = travel extent.
    match surface:
        "metal": return Vector3(0.23, 7.0, 29.0)
        "wood": return Vector3(0.26, 5.0, 22.0)
        "concrete": return Vector3(0.31, 5.0, 19.0)
        "dust": return Vector3(0.34, 4.0, 16.0)
        "body": return Vector3(0.15, 4.0, 12.0)
        _: return Vector3(0.16, 5.0, 16.0)

static func lifetime(surface: String, reduced_motion: bool) -> float:
    return minf(0.10, profile(surface).x) if reduced_motion else profile(surface).x

static func core_intensity(age: float) -> float:
    return pow(1.0 - clampf(age / 0.075, 0.0, 1.0), 1.5)
static func platform_surface(material: String) -> String:
    match material:
        "metal":
            return "metal"
        "stone", "concrete":
            return "concrete"
        "wood":
            return "wood"
        _:
            return "neutral"

static func obstacle_surface(kind: String) -> String:
    match kind:
        "crate", "crate_stack", "cargo_crates", "barricade", "fallen_log", "root_mass":
            return "wood"
        "barrels", "containers", "bollards", "cargo_container":
            return "metal"
        "rockfall", "bunker_block", "stone_ruin":
            return "concrete"
        "sandbags":
            return "dust"
        _:
            return "neutral"

static func draw_effect(canvas: Node2D, effect: Dictionary, reduced_motion: bool) -> void:
    var position: Vector2 = effect["position"]
    var incoming: Vector2 = effect["incoming"]
    var reverse := -incoming
    if reverse.length_squared() <= 0.001:
        reverse = Vector2.LEFT
    reverse = reverse.normalized()
    var age := float(effect["age"])
    var phase := clampf(age / maxf(float(effect["duration"]), 0.001), 0.0, 1.0)
    var alpha := 1.0 - phase
    if alpha <= 0.0:
        return
    var hostile := bool(effect["hostile"])
    var seed := float(effect["seed"])
    var surface := String(effect.get("surface", "neutral"))
    var spec := profile(surface)
    var spark_color := Color("e7715f") if hostile else Color("f2c66d")
    var core_color := Color("ffd8cf") if hostile else Color("fff1bf")
    if surface == "metal":
        spark_color = Color("ffc565")
        core_color = Color("fff0bb")
    elif surface == "wood":
        spark_color = Color("c29a61")
        core_color = Color("e0c49a")
    elif surface == "concrete" or surface == "dust":
        spark_color = Color("aaa393") if surface == "concrete" else Color("b19a70")
        core_color = spark_color
    elif surface == "body":
        # A compact cloth/armour hit cue, not an explosion or a metal ricochet.
        spark_color = Color("c88965") if not hostile else Color("de8f7e")
        core_color = Color("ffe4c5")
    draw_core(canvas, position, core_color, core_intensity(age), reduced_motion)
    if reduced_motion:
        return
    var count := int(spec.y)
    for index in range(count):
        var angle := lerpf(-0.92, 0.92, float(index) / float(maxi(1, count - 1))) + seed * 0.12
        var ray := reverse.rotated(angle)
        if surface == "concrete" or surface == "dust":
            var center := position + ray * (3.0 + phase * spec.z * (0.65 + float(index % 3) * 0.15)) + Vector2.UP * phase * 7.0
            var dust_alpha := sin(phase * PI) * 0.36
            canvas.draw_circle(center, 2.0 + phase * 4.0, Color(spark_color.r, spark_color.g, spark_color.b, dust_alpha))
        elif surface == "wood":
            var tip := position + ray * (3.0 + phase * spec.z) + Vector2.DOWN * phase * phase * 5.0
            var side := Vector2(-ray.y, ray.x)
            canvas.draw_colored_polygon(PackedVector2Array([tip, tip - ray * 7.0 + side * 1.5, tip - ray * 5.0 - side * 1.5]), Color(spark_color.r, spark_color.g, spark_color.b, alpha * 0.8))
        elif surface == "metal":
            var distance := 4.0 + phase * spec.z * (0.72 + float(index % 3) * 0.14)
            var tip := position + ray * distance + Vector2.DOWN * phase * phase * 7.0
            var tail := minf(distance, 3.0 + 7.0 * alpha)
            canvas.draw_line(tip - ray * tail, tip, Color(spark_color.r, spark_color.g, spark_color.b, alpha * 0.83), 2.0, true)
            canvas.draw_line(tip - ray * tail * 0.38, tip, Color(1.0, 0.95, 0.80, alpha), 1.0, true)
        elif surface == "body":
            var center := position + ray * (3.0 + phase * spec.z * (0.6 + float(index % 3) * 0.2))
            canvas.draw_circle(center, 1.0 + phase * 1.4, Color(spark_color.r, spark_color.g, spark_color.b, alpha * 0.68))
        else:
            var length := (10.0 + float((index * 7) % 9)) * alpha
            canvas.draw_line(position, position + ray * length, Color(spark_color.r, spark_color.g, spark_color.b, alpha * 0.82), 2.0)

static func draw_core(canvas: Node2D, position: Vector2, color: Color, alpha: float, reduced_motion: bool) -> void:
    if alpha <= 0.0:
        return
    var opacity := 0.35 if reduced_motion else 0.48
    canvas.draw_circle(position, 5.0 * alpha + 1.5, Color(color.r, color.g, color.b, alpha * opacity))
    canvas.draw_circle(position, 1.5 + alpha * 1.8, Color(color.r, color.g, color.b, alpha * (0.50 if reduced_motion else 0.90)))
