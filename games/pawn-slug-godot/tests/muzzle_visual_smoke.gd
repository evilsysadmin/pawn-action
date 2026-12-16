extends SceneTree

const MuzzleArt := preload("res://scripts/muzzle_visual.gd")

func _initialize() -> void:
    var pistol := MuzzleArt.profile("pistol")
    var machinegun := MuzzleArt.profile("machinegun")
    var shotgun := MuzzleArt.profile("shotgun")
    var rocket := MuzzleArt.profile("panzerfaust")
    if float(machinegun["flash"]) >= float(pistol["flash"]) or float(shotgun["width"]) <= float(pistol["width"]):
        push_error("Gun flash profiles must remain distinct")
        quit(1)
        return
    if float(rocket["smoke"]) <= float(shotgun["smoke"]):
        push_error("Rocket muzzle smoke must linger longest")
        quit(1)
        return
    for weapon in ["pistol", "machinegun", "shotgun", "panzerfaust"]:
        var p := MuzzleArt.profile(weapon)
        var tail := MuzzleArt.sample(weapon, (float(p["flash"]) + float(p["smoke"])) * 0.5, false)
        var reduced := MuzzleArt.sample(weapon, 0.01, true)
        var expired := MuzzleArt.sample(weapon, MuzzleArt.lifetime(weapon, false) + 0.01, false)
        if tail["flash"] != 0.0 or tail["smoke"] <= 0.0 or reduced["smoke"] != 0.0 or reduced["flash"] <= 0.0:
            push_error("Muzzle flash and smoke phases invalid: " + weapon)
            quit(1)
            return
        if expired["flash"] != 0.0 or absf(float(expired["smoke"])) > 0.00001:
            push_error("Muzzle effect did not expire: " + weapon)
            quit(1)
            return
        if MuzzleArt.lifetime(weapon, true) != float(p["flash"]):
            push_error("Reduced-motion lifetime must not include smoke")
            quit(1)
            return
    print("OK muzzle profiles: weapon identity, flash/smoke separation, expiry, reduced motion")
    quit(0)
