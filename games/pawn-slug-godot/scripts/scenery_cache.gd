extends Node

# The environment visual owns only static drawing; its separately animated
# IndustrialAmbient child remains live. Render static scenery once into small
# transparent tiles so the GPU can cull off-screen sections independently.
const EnvironmentVisual := preload("res://scripts/environment_visual.gd")
const TILE_WIDTH := 2048
const MAX_HEIGHT := 2048
const MAX_PIXELS := 6000000
const PREMULTIPLIED_SHADER := "shader_type canvas_item; render_mode blend_premul_alpha;"

var _viewports: Array[SubViewport] = []
var _tiles: Array[Sprite2D] = []
var _source: Node2D
var _copies: Array[Node2D] = []

static func supports_size(world_size: Vector2) -> bool:
    return world_size.x > 0.0 and world_size.y > 0.0 and world_size.y <= MAX_HEIGHT and world_size.x * world_size.y <= MAX_PIXELS

func configure(source: Node2D) -> void:
    if DisplayServer.get_name() == "headless" or source == null or not supports_size(source._world_size):
        queue_free()
        return
    _source = source
    _source.obstacles_updated.connect(_on_obstacles_updated)
    var shader := Shader.new()
    shader.code = PREMULTIPLIED_SHADER
    var material := ShaderMaterial.new()
    material.shader = shader
    var world_size: Vector2 = source._world_size
    var width := ceili(world_size.x)
    for index in range(ceili(float(width) / TILE_WIDTH)):
        var start_x := index * TILE_WIDTH
        var tile_width := mini(TILE_WIDTH, width - start_x)
        var viewport := SubViewport.new()
        viewport.name = "SceneryTileViewport%d" % index
        viewport.transparent_bg = true
        viewport.size = Vector2i(tile_width, ceili(world_size.y))
        viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
        viewport.process_mode = Node.PROCESS_MODE_ALWAYS
        add_child(viewport)
        _viewports.append(viewport)

        var copy := EnvironmentVisual.new()
        copy.configure(source._world_size, source._floor_y, source._platforms, source._obstacles, source._theme, source._platform_specs, source._dressing_specs, source._story_prop_specs, source._obstacle_specs)
        copy._industrial_ambient.hide()
        copy._industrial_ambient.set_process(false)
        copy.position.x = -float(start_x)
        viewport.add_child(copy)
        _copies.append(copy)

        var tile := Sprite2D.new()
        tile.name = "SceneryTile%d" % index
        tile.centered = false
        tile.position.x = float(start_x)
        tile.texture = viewport.get_texture()
        tile.material = material
        tile.z_index = source.z_index
        tile.visible = false
        source.get_parent().add_child(tile)
        _tiles.append(tile)

    # Keep the original visible until the GPU has actually populated the tiles.
    await RenderingServer.frame_post_draw
    if not is_instance_valid(_source) or not _source.is_inside_tree():
        return
    var ambient: Node2D = _source._industrial_ambient
    if is_instance_valid(ambient):
        ambient.reparent(_source.get_parent(), true)
        ambient.z_index = _source.z_index + 1
    _source.hide()
    for tile in _tiles:
        if is_instance_valid(tile):
            tile.show()

# Copy the latest cover state into the render sources. Only tiles intersecting
# the changed obstacle need a new GPU render; restores invalidate every tile.
func _on_obstacles_updated(dirty_rect: Rect2) -> void:
    if not is_instance_valid(_source):
        return
    for index in range(_copies.size()):
        var copy: Node2D = _copies[index]
        if not is_instance_valid(copy):
            continue
        copy.update_obstacles(_source._obstacles, _source._obstacle_specs, _source._obstacle_wreckage)
        var tile_left := float(index * TILE_WIDTH)
        var tile_right := tile_left + float(_viewports[index].size.x)
        if not dirty_rect.has_area() or (dirty_rect.end.x >= tile_left and dirty_rect.position.x <= tile_right):
            _viewports[index].render_target_update_mode = SubViewport.UPDATE_ONCE

func _notification(what: int) -> void:
    # Render targets may be discarded when a browser or mobile app resumes.
    if what == NOTIFICATION_WM_WINDOW_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
        for viewport in _viewports:
            if is_instance_valid(viewport):
                viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
