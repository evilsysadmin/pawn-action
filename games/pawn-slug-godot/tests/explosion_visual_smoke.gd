extends SceneTree

const BlastVisual := preload("res://scripts/explosion_visual.gd")

func _initialize() -> void:
    var start := BlastVisual.sample(0.0, 0.82, 120.0, false)
    var middle := BlastVisual.sample(0.41, 0.82, 120.0, false)
    var end := BlastVisual.sample(0.82, 0.82, 120.0, false)
    var reduced := BlastVisual.sample(0.08, 0.82, 120.0, true)
    if start["scale"] != 92.0 or start["fire_alpha"] <= 0.0 or start["spark_alpha"] <= 0.0:
        push_error("Explosion must have a bounded visible initial burst")
        quit(1)
        return
    if middle["fire_alpha"] != 0.0 or middle["smoke_alpha"] <= 0.0:
        push_error("Smoke must outlast the initial fireball")
        quit(1)
        return
    if end["phase"] != 1.0 or end["fire_alpha"] != 0.0 or end["spark_alpha"] != 0.0 or absf(float(end["smoke_alpha"])) > 0.00001:
        push_error("Explosion must expire cleanly")
        quit(1)
        return
    if reduced["smoke_alpha"] != 0.0 or reduced["spark_alpha"] != 0.0 or reduced["fire_alpha"] <= 0.0:
        push_error("Reduced motion must retain readable blast without moving debris")
        quit(1)
        return
    print("OK explosion visual: bounded burst, lingering smoke, expiry, reduced motion")
    quit(0)
