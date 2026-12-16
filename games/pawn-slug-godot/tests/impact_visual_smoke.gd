extends SceneTree

const ImpactArt := preload("res://scripts/impact_visual.gd")

func _initialize() -> void:
    var cases := [
        [ImpactArt.platform_surface("metal"), "metal"],
        [ImpactArt.platform_surface("stone"), "concrete"],
        [ImpactArt.platform_surface("wood"), "wood"],
        [ImpactArt.platform_surface("unknown"), "neutral"],
        [ImpactArt.obstacle_surface("crate"), "wood"],
        [ImpactArt.obstacle_surface("barrels"), "metal"],
        [ImpactArt.obstacle_surface("bunker_block"), "concrete"],
        [ImpactArt.obstacle_surface("sandbags"), "dust"],
        [ImpactArt.obstacle_surface("unknown"), "neutral"],
    ]
    for item in cases:
        if item[0] != item[1]:
            push_error("Unexpected impact material: " + str(item))
            quit(1)
            return
    print("OK impact surface mapping")
    quit(0)
