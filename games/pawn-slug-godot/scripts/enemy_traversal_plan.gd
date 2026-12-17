extends RefCounted

# A bounded, deterministic ballistic projection using the live runtime's
# landing resolver. This is a prerequisite for navigation edges, not a
# substitute for horizontal solid-body clearance or dynamic route validation.
const MAX_TICKS := 180
const TICK_SECONDS := 1.0 / 60.0

static func predict_landing(start: Vector2, direction: float, horizontal_speed: float,
        jump_speed: float, gravity: float, world_size: Vector2, landing_resolver: Callable) -> Dictionary:
    if not start.is_finite() or not world_size.is_finite() or world_size.x <= 0.0 or world_size.y <= 0.0:
        return {}
    if absf(direction) != 1.0 or not is_finite(horizontal_speed) or horizontal_speed <= 0.0:
        return {}
    if not is_finite(jump_speed) or not is_finite(gravity) or jump_speed <= 0.0 or gravity <= 0.0:
        return {}
    if start.x < 0.0 or start.x > world_size.x or not landing_resolver.is_valid():
        return {}
    var position := start
    var velocity_y := -jump_speed
    for tick in range(1, MAX_TICKS + 1):
        # Same order as _update_enemies: horizontal then semi-implicit Y.
        var previous_y := position.y
        position.x = clampf(position.x + direction * horizontal_speed * TICK_SECONDS, 0.0, world_size.x)
        velocity_y += gravity * TICK_SECONDS
        position.y += velocity_y * TICK_SECONDS
        if velocity_y >= 0.0:
            var landing_y := float(landing_resolver.call(position.x, previous_y, position.y))
            if landing_y >= 0.0:
                return {"position": Vector2(position.x, landing_y), "ticks": tick}
        if position.y > world_size.y + 100.0:
            return {}
    return {}

static func reaches_surface(landing: Dictionary, surface: Rect2) -> bool:
    var position = landing.get("position")
    if typeof(position) != TYPE_VECTOR2:
        return false
    return absf(position.y - surface.position.y) <= 0.01 and position.x >= surface.position.x and position.x <= surface.end.x

static func clears_gap(landing: Dictionary, left_x: float, right_x: float, direction: float, margin: float = 0.0) -> bool:
    var position = landing.get("position")
    if typeof(position) != TYPE_VECTOR2 or right_x <= left_x or margin < 0.0:
        return false
    if direction == 1.0:
        return position.x >= right_x + margin
    if direction == -1.0:
        return position.x <= left_x - margin
    return false
