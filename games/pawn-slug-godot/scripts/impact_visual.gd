extends RefCounted
# Surface mapping follows authored material/kind, not guessed pixel colours.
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
    var position: Vector2 = effect["position"]
    var incoming: Vector2 = effect["incoming"]
    var reverse := -incoming
    if reverse.length_squared() <= 0.001:
        reverse = Vector2.LEFT
    var phase := clampf(float(effect["age"]) / maxf(float(effect["duration"]), 0.001), 0.0, 1.0)
    var alpha := 1.0 - phase
    if alpha <= 0.0:
        return
    var hostile := bool(effect["hostile"])
    var seed := float(effect["seed"])
    var surface := String(effect.get("surface", "neutral"))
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
    draw_core(canvas, position, core_color, alpha, reduced_motion)
    if reduced_motion:
        return
    for index in range(5):
        var angle := lerpf(-0.82, 0.82, float(index) / 4.0) + seed * 0.12
        var ray := reverse.rotated(angle)
        if surface == "concrete" or surface == "dust":
            var center := position + ray * (4.0 + phase * (9.0 + float(index % 3) * 3.0)) + Vector2.UP * phase * 5.0
            canvas.draw_circle(center, 2.0 + phase * 3.0, Color(spark_color.r, spark_color.g, spark_color.b, alpha * 0.34))
        elif surface == "wood":
            var tip := position + ray * (3.0 + phase * 19.0) + Vector2.DOWN * phase * phase * 5.0
            var side := Vector2(-ray.y, ray.x)
            canvas.draw_colored_polygon(PackedVector2Array([tip, tip - ray * 7.0 + side * 1.5, tip - ray * 5.0 - side * 1.5]), Color(spark_color.r, spark_color.g, spark_color.b, alpha * 0.8))
        elif surface == "metal":
            var tip := position + ray * (5.0 + phase * 25.0)
            canvas.draw_line(tip - ray * (5.0 + 5.0 * alpha), tip, Color(spark_color.r, spark_color.g, spark_color.b, alpha * 0.88), 1.5, true)
        else:
            var length := (10.0 + float((index * 7) % 9)) * alpha
            canvas.draw_line(position, position + ray * length, Color(spark_color.r, spark_color.g, spark_color.b, alpha * 0.82), 2.0)

static func draw_core(canvas: Node2D, position: Vector2, color: Color, alpha: float, reduced_motion: bool) -> void:
    var opacity := 0.35 if reduced_motion else 0.48
    canvas.draw_circle(position, 6.0 * alpha + 1.5, Color(color.r, color.g, color.b, alpha * opacity))
