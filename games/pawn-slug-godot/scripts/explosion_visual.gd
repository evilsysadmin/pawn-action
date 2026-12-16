extends RefCounted
# Pure, bounded visual sampling. No gameplay RNG, collision, damage or timers.

const SMOKE_COUNT := 7
const SPARK_COUNT := 10
const EMBER_COUNT := 6
const GLOW_LAYERS := 3

static func sample(age: float, duration: float, radius: float, reduced_motion: bool) -> Dictionary:
    var phase := clampf(age / maxf(duration, 0.001), 0.0, 1.0)
    var scale := clampf(radius, 12.0, 92.0)
    var fire_phase := clampf(phase / 0.32, 0.0, 1.0)
    return {
        "phase": phase,
        "scale": scale,
        "fire_alpha": (1.0 - fire_phase) * (0.50 if reduced_motion else 0.82),
        "fire_radius": lerpf(scale * 0.16, scale * 0.56, fire_phase),
        "ring_alpha": (1.0 - fire_phase) * (0.35 if reduced_motion else 0.65),
        "ring_radius": lerpf(scale * 0.20, scale, fire_phase),
        "smoke_alpha": 0.0 if reduced_motion else sin(phase * PI) * 0.34,
        "glow_alpha": (1.0 - clampf(phase / 0.24, 0.0, 1.0)) * (0.10 if reduced_motion else 0.24),
        "ember_alpha": 0.0 if reduced_motion else maxf(0.0, 1.0 - phase / 0.78),
        "spark_alpha": 0.0 if reduced_motion else maxf(0.0, 1.0 - phase / 0.48),
    }

static func draw_effect(canvas: Node2D, effect: Dictionary, reduced_motion: bool) -> void:
    var center: Vector2 = effect["position"]
    var state := sample(float(effect["age"]), float(effect["duration"]), float(effect["radius"]), reduced_motion)
    var phase := float(state["phase"])
    var scale := float(state["scale"])
    if phase >= 1.0:
        return
    # Short local halo, not a screen-wide flash or dynamic light.
    var glow_alpha := float(state["glow_alpha"])
    if glow_alpha > 0.0:
        for index in range(GLOW_LAYERS):
            var fraction := float(index) / float(GLOW_LAYERS - 1)
            canvas.draw_circle(center, scale * lerpf(1.0, 0.42, fraction),
                Color(1.0, 0.42 + fraction * 0.16, 0.12, glow_alpha * (0.12 + fraction * 0.16)))
    var smoke_alpha := float(state["smoke_alpha"])
    if smoke_alpha > 0.0:
        for index in range(SMOKE_COUNT):
            var angle := float(index) * TAU / float(SMOKE_COUNT) + sin(float(index) * 2.7) * 0.32
            var direction := Vector2.from_angle(angle)
            var variation := 0.80 + float((index * 7) % 5) * 0.10
            var drift := direction * scale * (0.14 + phase * 0.44) * variation + Vector2(phase * scale * 0.10, -phase * scale * 0.48)
            var puff_radius := scale * (0.10 + phase * 0.18) * variation
            var puff := center + drift
            canvas.draw_circle(puff, puff_radius, Color(0.16, 0.18, 0.19, smoke_alpha))
            canvas.draw_circle(puff + Vector2(-0.15, -0.22) * puff_radius, puff_radius * 0.76,
                Color(0.37, 0.35, 0.32, smoke_alpha * 0.64))
    var fire_alpha := float(state["fire_alpha"])
    if fire_alpha > 0.0:
        var fire_radius := float(state["fire_radius"])
        # Uneven overlapping lobes, rather than a single flat orange disc.
        for index in range(5):
            var angle := float(index) * TAU / 5.0 + 0.25 * sin(float(index) * 3.1)
            var lobe := center + Vector2.from_angle(angle) * fire_radius * (0.38 + float(index % 3) * 0.12)
            var lobe_radius := fire_radius * (0.58 + float((index * 3) % 4) * 0.08)
            canvas.draw_circle(lobe, lobe_radius, Color(0.89, 0.22, 0.06, fire_alpha * 0.70))
            canvas.draw_circle(lobe - Vector2(0.0, lobe_radius * 0.13), lobe_radius * 0.66,
                Color(1.0, 0.59, 0.16, fire_alpha * 0.78))
        canvas.draw_circle(center, fire_radius * 0.55, Color(1.0, 0.78, 0.30, fire_alpha))
        canvas.draw_circle(center, fire_radius * 0.23, Color(1.0, 0.93, 0.70, fire_alpha * 0.80))
        canvas.draw_arc(center, float(state["ring_radius"]), 0.0, TAU, 32, Color(1.0, 0.72, 0.28, float(state["ring_alpha"])), 3.0, true)
    var spark_alpha := float(state["spark_alpha"])
    if spark_alpha > 0.0:
        for index in range(SPARK_COUNT):
            var angle := float(index) * TAU / float(SPARK_COUNT) + 0.21
            var direction := Vector2.from_angle(angle)
            var distance := scale * (0.24 + phase * 1.5) * (0.8 + float(index % 3) * 0.10)
            var tip := center + direction * distance + Vector2(0.0, phase * phase * scale * 0.65)
            canvas.draw_line(tip - direction * scale * 0.10, tip, Color(1.0, 0.70, 0.24, spark_alpha * 0.80), 1.7, true)
    var ember_alpha := float(state["ember_alpha"])
    if ember_alpha > 0.0:
        for index in range(EMBER_COUNT):
            var angle := float(index) * TAU / float(EMBER_COUNT) + 0.48
            var direction := Vector2.from_angle(angle)
            var speed := 0.64 + float(index % 3) * 0.18
            var travel := direction * scale * (0.18 + phase * speed)
            var tip := center + travel + Vector2(0.0, phase * phase * scale * 0.85)
            var size := maxf(1.4, scale * 0.027 * (1.0 - phase * 0.5))
            var side := Vector2(-direction.y, direction.x)
            canvas.draw_colored_polygon(PackedVector2Array([
                tip + direction * size, tip + side * size * 0.65,
                tip - direction * size * 1.4, tip - side * size * 0.65,
            ]), Color(1.0, 0.43 + ember_alpha * 0.28, 0.12, ember_alpha * 0.90))
