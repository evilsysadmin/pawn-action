extends Camera2D

# The authored world is 720 logical pixels high. On wide displays reveal more
# of the level, and on taller windows zoom uniformly to keep that world height.
# UI lives on independent CanvasLayers and remains anchored to the viewport.
const WORLD_VIEW_HEIGHT := 720.0

func _ready() -> void:
    get_viewport().size_changed.connect(_fit_world_height)
    _fit_world_height()

func _fit_world_height() -> void:
    var height := get_viewport().get_visible_rect().size.y
    var scale_factor := maxf(1.0, height / WORLD_VIEW_HEIGHT)
    zoom = Vector2.ONE * scale_factor
