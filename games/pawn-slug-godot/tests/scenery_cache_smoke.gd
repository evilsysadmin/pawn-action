extends SceneTree

const Cache := preload("res://scripts/scenery_cache.gd")
const EnvironmentArt := preload("res://scripts/environment_visual.gd")
var failures := 0

func _initialize() -> void:
    call_deferred("_run")

func expect(ok: bool, message: String) -> void:
    if not ok:
        failures += 1
        push_error(message)

func _run() -> void:
    expect(Cache.supports_size(Vector2(6400, 720)), "normal long stages fit the cache budget")
    expect(not Cache.supports_size(Vector2.ZERO), "empty stage is rejected")
    expect(not Cache.supports_size(Vector2(6400, 2100)), "tall textures exceeding the compatibility limit are rejected")
    expect(not Cache.supports_size(Vector2(9000, 720)), "oversized world falls back to original rendering")
    var stage := Node2D.new()
    root.add_child(stage)
    stage.position.x = -1500.0
    var source := EnvironmentArt.new()
    stage.add_child(source)
    var platforms: Array[Rect2] = [Rect2(1650, 370, 430, 24), Rect2(2050, 460, 330, 22)]
    var obstacles: Array[Rect2] = [Rect2(1930, 560, 56, 50)]
    source.configure(Vector2(5200, 720), 610.0, platforms, obstacles, "night_front")
    var cache := Cache.new()
    stage.add_child(cache)
    for i in range(3):
        await process_frame
    if DisplayServer.get_name() == "headless":
        cache.configure(source)
        await process_frame
        expect(source.visible, "headless rendering retains the original scenery")
        expect(is_instance_valid(source._industrial_ambient) and source._industrial_ambient.get_parent() == source, "headless fallback preserves ambient ownership")
    else:
        await RenderingServer.frame_post_draw
        var before := root.get_texture().get_image()
        cache.configure(source)
        for i in range(4):
            await process_frame
        await RenderingServer.frame_post_draw
        var after := root.get_texture().get_image()
        expect(not source.visible and cache._tiles.size() == 3, "cache activates three bounded scenery tiles")
        expect(is_instance_valid(source._industrial_ambient) and source._industrial_ambient.get_parent() == stage, "ambient animation remains separate from static tiles")
        var error := 0.0
        var count := 0
        for y in range(0, mini(before.get_height(), after.get_height()), 4):
            for x in range(0, mini(before.get_width(), after.get_width()), 4):
                var a := before.get_pixel(x, y)
                var b := after.get_pixel(x, y)
                error += absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)
                count += 3
        expect(count > 0 and error / maxf(1.0, float(count)) < 0.01, "cached scene stays visually close across a tile boundary")
        var wreckage: Array[Dictionary] = [{"rect": obstacles[0], "kind": "crate"}]
        var empty_obstacles: Array[Rect2] = []
        var empty_specs: Array[Dictionary] = []
        source.update_obstacles(empty_obstacles, empty_specs, wreckage, obstacles[0])
        for i in range(5): await process_frame
        await RenderingServer.frame_post_draw
        var destroyed_cached := root.get_texture().get_image()
        for tile in cache._tiles: tile.hide()
        source.show()
        for i in range(3): await process_frame
        await RenderingServer.frame_post_draw
        var destroyed_direct := root.get_texture().get_image()
        var diff := 0.0
        var changed := 0.0
        var samples := 0
        for y in range(540, 620, 2):
            for x in range(400, 530, 2):
                var cached := destroyed_cached.get_pixel(x, y)
                var direct := destroyed_direct.get_pixel(x, y)
                var old := after.get_pixel(x, y)
                diff += absf(cached.r - direct.r) + absf(cached.g - direct.g) + absf(cached.b - direct.b)
                changed += absf(old.r - cached.r) + absf(old.g - cached.g) + absf(old.b - cached.b)
                samples += 3
        expect(diff / float(samples) < 0.01, "destroyed cover in the cache matches live scenery")
        expect(changed / float(samples) > 0.001, "destroying cover changes cached pixels")

    stage.queue_free()
    print("SCENERY_CACHE_SMOKE failures=", failures)
    quit(1 if failures else 0)
