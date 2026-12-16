extends RefCounted
# Player-only cosmetic simulation. No RNG, physics bodies, signals or audio.
const MAX_CASES := 48
const LIFETIME := 1.15
const GRAVITY := 720.0
const RESTITUTION := 0.32
var _cases: Array[Dictionary] = []
var _sequence := 0

func is_empty() -> bool:
    return _cases.is_empty()

func clear() -> void:
    _cases.clear()
    _sequence = 0

func emit_case(muzzle: Vector2, aim: Vector2, facing: float, weapon: String) -> void:
    if weapon not in ["pistol", "machinegun", "shotgun"]:
        return
    var side := -1.0 if facing < 0.0 else 1.0
    var direction := aim.normalized()
    if direction.length_squared() <= 0.001:
        direction = Vector2(side, 0.0)
    # Approximate ejection port behind the muzzle; do not alter weapon sockets.
    var offset := 19.0 if weapon == "pistol" else 30.0
    var origin := muzzle - direction * offset + Vector2.UP * 4.0
    var variation := float(_sequence % 5) * 0.12
    _sequence += 1
    if _cases.size() >= MAX_CASES:
        _cases.pop_front()
    _cases.append({
        "position": origin,
        "velocity": Vector2(-side * (66.0 + variation * 36.0), -125.0 - variation * 52.0),
        "rotation": variation,
        "spin": side * (7.0 + variation * 4.0),
        "age": 0.0,
        "bounces": 0,
        "weapon": weapon,
        "resting": false,
    })

func advance(delta: float, floor_y: float, platforms: Array[Rect2], obstacles: Array[Rect2], dynamic: Array[Rect2], destructibles: Array[Rect2]) -> void:
    var surfaces: Array[Rect2] = []
    surfaces.append_array(platforms)
    surfaces.append_array(obstacles)
    surfaces.append_array(dynamic)
    surfaces.append_array(destructibles)
    for index in range(_cases.size() - 1, -1, -1):
        var item := _cases[index]
        item["age"] = float(item["age"]) + delta
        if float(item["age"]) >= LIFETIME:
            _cases.remove_at(index)
            continue
        if bool(item["resting"]):
            continue
        var position: Vector2 = item["position"]
        var velocity: Vector2 = item["velocity"]
        velocity.y += GRAVITY * delta
        var next := position + velocity * delta
        if velocity.y > 0.0 and next.y >= position.y:
            var landing_y := floor_y
            # Sweep downwards across the top of the highest crossed surface.
            for rect in surfaces:
                if position.y <= rect.position.y and next.y >= rect.position.y:
                    var t := (rect.position.y - position.y) / maxf(next.y - position.y, 0.001)
                    var crossing_x := lerpf(position.x, next.x, t)
                    if crossing_x >= rect.position.x and crossing_x < rect.end.x:
                        landing_y = minf(landing_y, rect.position.y)
            if position.y <= landing_y and next.y >= landing_y:
                next.y = landing_y - 1.0
                item["bounces"] = int(item["bounces"]) + 1
                velocity = Vector2(velocity.x * 0.55, -velocity.y * RESTITUTION)
                if int(item["bounces"]) >= 2 or absf(velocity.y) < 24.0:
                    item["resting"] = true
                    velocity = Vector2.ZERO
        item["position"] = next
        item["velocity"] = velocity
        item["rotation"] = float(item["rotation"]) + float(item["spin"]) * delta
        _cases[index] = item

func draw_cases(canvas: Node2D) -> void:
    for item in _cases:
        var position: Vector2 = item["position"]
        var angle := float(item["rotation"])
        var alpha := clampf((LIFETIME - float(item["age"])) / 0.32, 0.0, 1.0)
        var shotgun := String(item["weapon"]) == "shotgun"
        var length := 6.0 if shotgun else (5.0 if String(item["weapon"]) == "machinegun" else 4.0)
        var axis := Vector2.from_angle(angle)
        var side := Vector2(-axis.y, axis.x)
        var body := Color(0.61, 0.24, 0.18, alpha) if shotgun else Color(0.73, 0.54, 0.25, alpha)
        canvas.draw_line(position - axis * length * 0.5, position + axis * length * 0.5, body, 2.5 if shotgun else 1.8, true)
        var rim := position - axis * length * 0.5
        canvas.draw_line(rim - side * 1.1, rim + side * 1.1, Color(0.97, 0.78, 0.39, alpha), 1.1, true)
