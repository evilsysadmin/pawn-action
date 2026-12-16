extends RefCounted
# Small fixed-scale 2D props. Rendering only: no pickup eligibility, animation
# timers, texture loading, collision or gameplay state.

const KINDS := ["machinegun", "shotgun", "panzerfaust", "grenade", "medkit"]
const STEEL := Color("b8c2c4")
const DARK := Color("151e22")
const BRASS := Color("d7b478")

static func _rect(canvas: Node2D, p: Vector2, x: float, y: float, w: float, h: float, color: Color) -> void:
    canvas.draw_rect(Rect2(p + Vector2(x, y), Vector2(w, h)), color)

static func _line(canvas: Node2D, p: Vector2, a: Vector2, b: Vector2, color: Color, width: float = 1.0) -> void:
    canvas.draw_line(p + a, p + b, color, width, true)

static func _case(canvas: Node2D, p: Vector2, size: Vector2, body: Color, trim: Color) -> void:
    var half := size * 0.5
    canvas.draw_rect(Rect2(p - half + Vector2(1, 2), size), Color(0.02, 0.03, 0.04, 0.65))
    canvas.draw_rect(Rect2(p - half, size), DARK)
    canvas.draw_rect(Rect2(p - half + Vector2(1, 1), size - Vector2(2, 2)), body)
    _rect(canvas, p, -half.x + 2, -half.y + 2, size.x - 4, 3, trim)
    _rect(canvas, p, -half.x + 2, half.y - 5, size.x - 4, 3, DARK)
    for side in [-1.0, 1.0]:
        var x: float = float(side) * (half.x - 4.0)
        _rect(canvas, p, x - 1, -half.y + 2, 2, size.y - 4, trim)
        _rect(canvas, p, x - 3, half.y - 8, 6, 4, STEEL)

static func draw_effect(canvas: Node2D, p: Vector2, kind: String) -> void:
    if kind not in KINDS:
        _case(canvas, p, Vector2(38, 28), Color("55564a"), BRASS)
        return
    var accent := BRASS
    if kind == "medkit":
        accent = Color("9bcec0")
    elif kind == "grenade":
        accent = Color("a9be77")
    elif kind == "shotgun":
        accent = Color("d5a176")
    elif kind == "panzerfaust":
        accent = Color("e3b46e")
    # Compact local contrast on dark backgrounds; no flashing or bobbing.
    canvas.draw_circle(p, 29.0, Color(accent.r, accent.g, accent.b, 0.10))
    match kind:
        "medkit":
            _rect(canvas, p, -7, -18, 14, 6, DARK)
            _rect(canvas, p, -4, -17, 8, 3, STEEL)
            _case(canvas, p, Vector2(38, 29), Color("d0d5ce"), Color("f0efe2"))
            _rect(canvas, p, -9, -10, 18, 18, Color("a74943"))
            _rect(canvas, p, -3, -8, 6, 14, Color("f4ede0"))
            _rect(canvas, p, -7, -4, 14, 6, Color("f4ede0"))
        "grenade":
            _case(canvas, p, Vector2(38, 32), Color("354738"), accent)
            for x in [-8.0, 8.0]:
                canvas.draw_circle(p + Vector2(x, 2), 6.5, Color("788c56"))
                _rect(canvas, p, x - 5, -2, 10, 2, DARK)
                _rect(canvas, p, x - 4, 3, 8, 1, DARK)
                _rect(canvas, p, x - 2, -8, 4, 5, STEEL)
                canvas.draw_arc(p + Vector2(x + 3, -7), 3, 0, TAU, 12, BRASS, 1.2, true)
        "machinegun":
            _case(canvas, p, Vector2(50, 29), Color("3b4949"), Color("809392"))
            _rect(canvas, p, -17, -4, 25, 7, STEEL)
            _rect(canvas, p, 8, -3, 10, 3, STEEL)
            _rect(canvas, p, -20, -3, 5, 6, Color("9c7351"))
            _line(canvas, p, Vector2(-4, 2), Vector2(-7, 9), Color("88999c"), 4)
            _line(canvas, p, Vector2(6, 2), Vector2(9, 8), Color("a27c55"), 3)
            _rect(canvas, p, -9, -6, 3, 2, DARK)
        "shotgun":
            _case(canvas, p, Vector2(50, 24), Color("624936"), accent)
            _rect(canvas, p, -18, -3, 12, 6, Color("c28d60"))
            _rect(canvas, p, -6, -4, 25, 3, STEEL)
            _rect(canvas, p, -6, 0, 25, 2, Color("86979b"))
            _rect(canvas, p, 2, 1, 10, 4, Color("b17b50"))
        "panzerfaust":
            _case(canvas, p, Vector2(52, 30), Color("494c38"), accent)
            _rect(canvas, p, -19, -3, 28, 6, Color("8c9a70"))
            _rect(canvas, p, -18, -4, 4, 8, BRASS)
            canvas.draw_colored_polygon(PackedVector2Array([
                p + Vector2(6, -3), p + Vector2(10, -8),
                p + Vector2(15, -8), p + Vector2(21, 0),
                p + Vector2(15, 8), p + Vector2(10, 8), p + Vector2(6, 3),
            ]), Color("d3b06b"))
            _rect(canvas, p, -1, 3, 4, 6, STEEL)
