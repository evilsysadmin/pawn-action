extends Camera2D

# The authored world is 720 logical pixels high. On wide displays reveal more
# of the level, and on taller windows zoom uniformly to keep that world height.
# UI lives on independent CanvasLayers and remains anchored to the viewport.
const WORLD_VIEW_HEIGHT := 720.0

func _ready() -> void:
    # The entire authored vertical playfield is visible at every aspect ratio.
    # Follow the player's X only; inheriting jump Y creates an unnecessary
    # moving camera target (and can disturb parallax during interpolation).
    top_level = true
    _sync_target()
    get_viewport().size_changed.connect(_fit_world_height)
    _fit_world_height()
    reset_smoothing()

func _physics_process(_delta: float) -> void:
    _sync_target()

func _sync_target() -> void:
    var player := get_parent() as Node2D
    if player != null:
        global_position = Vector2(player.global_position.x, WORLD_VIEW_HEIGHT * 0.5)

func _fit_world_height() -> void:
    var height := get_viewport().get_visible_rect().size.y
    var scale_factor := maxf(1.0, height / WORLD_VIEW_HEIGHT)
    zoom = Vector2.ONE * scale_factor
