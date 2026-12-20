extends SceneTree

const Parallax := preload("res://scripts/parallax_layer_visual.gd")

func _initialize() -> void:
    # Includes the 1600 px title, authored stages and widths exactly at a peak.
    for width in [1.0, 220.0, 640.0, 1040.0, 1520.0, 1600.0, 1980.0, 2480.0, 5200.0, 6400.0, 8000.0]:
        var polygon := Parallax._industrial_mist_polygon(width)
        if polygon.size() < 4 or Geometry2D.triangulate_polygon(polygon).is_empty():
            push_error("Industrial mist is not triangulable at width %s" % width)
            quit(1)
            return
        for i in range(1, polygon.size() - 2):
            if polygon[i].x <= polygon[i - 1].x:
                push_error("Industrial mist reverses or duplicates its upper edge at width %s" % width)
                quit(1)
                return
    print("OK industrial mist triangulates for title and stage widths")
    quit(0)
