extends SceneTree

const EnvironmentVisualScript := preload("res://scripts/environment_visual.gd")

func _initialize() -> void:
    var environment = EnvironmentVisualScript.new()
    root.add_child(environment)
    var empty: Array[Rect2] = []
    environment.configure(Vector2(1280.0, 720.0), 610.0, empty, empty, "night_front")
    for material in ["metal", "concrete", "wood"]:
        var texture := environment._industrial_textures.get(material) as Texture2D
        if texture == null or texture.get_size() != Vector2(128.0, 128.0):
            push_error("Generated industrial texture missing or invalid: " + material)
            quit(1)
            return
    environment.configure(Vector2(1280.0, 720.0), 610.0, empty, empty, "harbor_dusk")
    if not environment._industrial_textures.is_empty():
        push_error("Industrial texture leaked into another biome")
        quit(1)
        return
    environment.queue_free()
    print("OK industrial material import: three 128px textures and biome isolation")
    quit(0)
