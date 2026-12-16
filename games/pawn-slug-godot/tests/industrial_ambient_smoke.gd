extends SceneTree

const Ambient := preload("res://scripts/industrial_ambient_visual.gd")

func _initialize() -> void:
    var ambient = Ambient.new()
    root.add_child(ambient)
    var props: Array[Dictionary] = [
        {"kind": "industrial_pump_station", "layer": "architecture", "x": 610, "y": 610, "w": 94, "h": 66},
        {"kind": "industrial_drain", "layer": "architecture", "x": 420, "y": 674},
    ]
    ambient.configure(props, "night_front", false)
    if not ambient.is_processing() or ambient._stations.size() != 1:
        push_error("Industrial ambient must animate only supported pump stations")
        quit(1)
        return
    ambient._process(0.25)
    if not is_equal_approx(ambient._phase, 0.25):
        push_error("Ambient clock did not advance")
        quit(1)
        return
    ambient.configure(props, "night_front", true)
    ambient._process(0.25)
    if ambient.is_processing() or ambient._stations.size() != 1 or ambient._phase != 0.0:
        push_error("Reduced motion must retain the static fan but freeze animation")
        quit(1)
        return
    ambient.configure(props, "harbor_dusk", false)
    if ambient.is_processing() or not ambient._stations.is_empty():
        push_error("Industrial ambient leaked into another biome")
        quit(1)
        return
    ambient.queue_free()
    print("OK industrial ambient: scoped stations, motion clock, reduced motion, theme isolation")
    quit(0)
