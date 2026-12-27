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
        "barrels", "containers", "container_stack", "bollards", "cargo_container":
            return "metal"
        "rockfall", "bunker_block", "stone_ruin":
            return "concrete"
        "sandbags":
            return "dust"
        _:
            return "neutral"

static func draw_effect(canvas: Node2D, effect: Dictionary, reduced_motion: bool) -> void:
    if String(effect.get("kind", "")) == "collapse":
        draw_collapse(canvas, effect, reduced_motion)
        return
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

# A bounded, short-lived debris burst. The same geometry drives wood splinters,
# bent metal and masonry chunks, while dust makes the collapse readable.
static func draw_collapse(canvas: Node2D, effect: Dictionary, reduced_motion: bool) -> void:
    var rect: Rect2 = effect["rect"]
    var surface := String(effect.get("surface", "neutral"))
    var phase := clampf(float(effect["age"]) / maxf(float(effect["duration"]), 0.001), 0.0, 1.0)
    var fade := 1.0 - phase
    if fade <= 0.0:
        return
    var dust := Color("a3937d")
    var debris := Color("9d754a")
    if surface == "metal":
        dust = Color("8a8580")
        debris = Color("777970")
    elif surface == "concrete":
        dust = Color("a9a59b")
        debris = Color("827f76")
    elif surface == "dust":
        dust = Color("b09a72")
        debris = Color("8e805e")
    var center := rect.get_center()
    var width := minf(rect.size.x, 170.0)
    var height := minf(rect.size.y, 100.0)
    var seed := float(effect.get("seed", 0.0))
    var count := 4 if reduced_motion else 9
    for i in range(count):
        var slot := float(i) / float(maxi(1, count - 1)) * 2.0 - 1.0
        var drift := Vector2(slot * width * (0.25 + phase * 0.40), -height * phase * (0.3 + float(i % 3) * 0.12))
        var puff := center + drift + Vector2(0, height * 0.24)
        var radius := 4.0 + minf(width, height) * (0.08 + phase * 0.13) + float(i % 3) * 2.0
        canvas.draw_circle(puff, radius, Color(dust.r, dust.g, dust.b, fade * 0.32))
    if reduced_motion:
        return
    for i in range(12):
        var side := -1.0 if i % 2 == 0 else 1.0
        var speed := 0.45 + float((i * 7) % 9) * 0.075
        var origin := center + Vector2(float((i * 23) % 101) / 100.0 * width - width * 0.5, float((i * 13) % 41) / 100.0 * height - height * 0.2)
        var motion := Vector2(side * width * speed * phase, -height * speed * phase * 1.8 + height * phase * phase * 1.5)
        var fragment := origin + motion
        var length := 9.0 + float(i % 4) * 3.0 if surface == "wood" else 6.0 + float(i % 3) * 3.0
        var thickness := 2.0 if surface == "wood" else 4.0
        var rotation := (float(i) * 1.7 + seed + phase * (5.0 + float(i % 4))) * side
        var axis := Vector2.RIGHT.rotated(rotation)
        var cross := Vector2(-axis.y, axis.x)
        var polygon := PackedVector2Array([fragment - axis * length * 0.5 - cross * thickness, fragment + axis * length * 0.5 - cross * thickness, fragment + axis * length * 0.4 + cross * thickness, fragment - axis * length * 0.5 + cross * thickness])
        var tint := 0.8 + float(i % 3) * 0.1
        canvas.draw_colored_polygon(polygon, Color(debris.r * tint, debris.g * tint, debris.b * tint, fade))
        if surface == "metal" and phase < 0.45 and i % 3 == 0:
            var spark := fragment + Vector2(side * 9.0, -6.0) * phase
            canvas.draw_line(fragment, spark, Color(1.0, 0.78, 0.38, fade), 1.5)
