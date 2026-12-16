extends RefCounted
# Pure, bounded visual sampling. No gameplay RNG, collision, damage or timers.

const SMOKE_COUNT := 7
const SPARK_COUNT := 10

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
        "smoke_alpha": 0.0 if reduced_motion else sin(phase * PI) * 0.23,
        "spark_alpha": 0.0 if reduced_motion else maxf(0.0, 1.0 - phase / 0.48),
    }

static func draw_effect(canvas: Node2D, effect: Dictionary, reduced_motion: bool) -> void:
    var center: Vector2 = effect["position"]
    var state := sample(float(effect["age"]), float(effect["duration"]), float(effect["radius"]), reduced_motion)
    var phase := float(state["phase"])
    var scale := float(state["scale"])
    if phase >= 1.0:
        return
    var smoke_alpha := float(state["smoke_alpha"])
    if smoke_alpha > 0.0:
        for index in range(SMOKE_COUNT):
            var angle := float(index) * TAU / float(SMOKE_COUNT)
            var direction := Vector2.from_angle(angle)
            var drift := direction * scale * (0.14 + phase * 0.44) + Vector2(0.0, -phase * scale * 0.36)
            var puff_radius := scale * (0.10 + phase * 0.15)
            canvas.draw_circle(center + drift, puff_radius, Color(0.33, 0.35, 0.34, smoke_alpha))
    var fire_alpha := float(state["fire_alpha"])
    if fire_alpha > 0.0:
        var fire_radius := float(state["fire_radius"])
        # Uneven overlapping lobes, rather than a single flat orange disc.
        for index in range(5):
            var angle := float(index) * TAU / 5.0
            var lobe := center + Vector2.from_angle(angle) * fire_radius * 0.44
            canvas.draw_circle(lobe, fire_radius * 0.70, Color(1.0, 0.39, 0.10, fire_alpha * 0.62))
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
