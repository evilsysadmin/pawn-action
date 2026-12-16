extends Camera2D

# The authored world is 720 logical pixels high. On wide displays reveal more
# of the level, and on taller windows zoom uniformly to keep that world height.
# UI lives on independent CanvasLayers and remains anchored to the viewport.
const WORLD_VIEW_HEIGHT := 720.0

@onready var _follow_target := get_parent() as Node2D

func _ready() -> void:
    # Keep the camera independent of the player's interpolated vertical motion.
    # All current stages are one screen high; jumping must not pan the world.
    top_level = true
    _fit_world_height()
    _sync_follow_target()
    reset_smoothing()
    reset_physics_interpolation()
    get_viewport().size_changed.connect(_fit_world_height)

func _physics_process(_delta: float) -> void:
    _sync_follow_target()

func _sync_follow_target() -> void:
    if is_instance_valid(_follow_target):
        global_position = Vector2(
            _follow_target.global_position.x,
            (float(limit_top) + float(limit_bottom)) * 0.5
        )

func _fit_world_height() -> void:
    var height := get_viewport().get_visible_rect().size.y
    var scale_factor := maxf(1.0, height / WORLD_VIEW_HEIGHT)
    zoom = Vector2.ONE * scale_factor
