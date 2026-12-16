extends Node2D
# Small independent canvas item: never redraw the static environment for motion.
# This layer does not own collision, combat, timers or random gameplay state.

const UPDATE_INTERVAL := 1.0 / 20.0
const CYCLE_SECONDS := 12.0
const BLADE_TURN_SECONDS := 3.0
var _stations: Array[Dictionary] = []
var _phase := 0.0
var _redraw_elapsed := 0.0
var _reduced_motion := false

func configure(specs: Array[Dictionary], theme: String, reduced_motion: bool) -> void:
    _stations.clear()
    _phase = 0.0
    _redraw_elapsed = 0.0
    _reduced_motion = reduced_motion
    process_mode = Node.PROCESS_MODE_PAUSABLE
    if theme == "night_front":
        for spec in specs:
            if String(spec.get("kind", "")) != "industrial_pump_station":
                continue
            if String(spec.get("layer", "")) != "architecture":
                continue
            var w := float(spec.get("w", 0.0))
            var h := float(spec.get("h", 0.0))
            if w < 90.0 or h < 54.0:
                continue
            _stations.append(spec.duplicate(true))
    set_process(not _stations.is_empty() and not _reduced_motion)
    queue_redraw()

func _process(delta: float) -> void:
    if _reduced_motion or _stations.is_empty():
        return
    _phase = fposmod(_phase + delta, CYCLE_SECONDS)
    _redraw_elapsed += delta
    if _redraw_elapsed >= UPDATE_INTERVAL:
        _redraw_elapsed = fposmod(_redraw_elapsed, UPDATE_INTERVAL)
        queue_redraw()

func _draw() -> void:
    for index in range(_stations.size()):
        var spec := _stations[index]
        var x := float(spec["x"])
        var y := float(spec["y"])
        var w := float(spec["w"])
        var h := float(spec["h"])
        var housing := Rect2(x + 15.0, y - h + 16.0, w - 30.0, h - 23.0)
        var fan := Vector2(housing.position.x + 19.0, housing.get_center().y)
        var radius := minf(14.0, housing.size.y * 0.36)
        var offset := float(index) * 0.9
        var rotation_angle := 0.35 if _reduced_motion else 0.35 + TAU * _phase / BLADE_TURN_SECONDS + offset
        for blade in range(5):
            var angle := float(blade) * TAU / 5.0 + rotation_angle
            var root := fan + Vector2.from_angle(angle) * 3.0
            var outer := fan + Vector2.from_angle(angle + 0.36) * (radius - 2.0)
            var tip := fan + Vector2.from_angle(angle + 0.78) * (radius - 4.0)
            draw_colored_polygon(PackedVector2Array([root, outer, tip]), Color("607074"))
        draw_circle(fan, 3.0, Color("29363a"))
        var lamp := Vector2(housing.end.x - 7.0, housing.end.y - 5.0)
        var glow := 0.58 if _reduced_motion else 0.58 + 0.12 * sin(TAU * _phase / 3.0 + offset)
        draw_circle(lamp, 4.0, Color(0.82, 0.57, 0.25, 0.09))
        draw_circle(lamp, 1.8, Color(0.85, 0.64, 0.32, glow))
        if not _reduced_motion:
            _draw_steam(Vector2(x + w - 14.0, y - h + 5.0), offset)

func _draw_steam(origin: Vector2, offset: float) -> void:
    # Three sparse, translucent puffs per station, with a quiet interval
    # between bursts. Never obscure player, projectiles or platform edges.
    for index in range(3):
        var age := fposmod(_phase + offset + float(index) * 0.36, 4.0)
        if age >= 1.25:
            continue
        var progress := age / 1.25
        var center := origin + Vector2(8.0 * progress, -27.0 * progress)
        var alpha := sin(progress * PI) * 0.12
        draw_circle(center, 3.0 + 5.0 * progress, Color(0.54, 0.64, 0.66, alpha))
