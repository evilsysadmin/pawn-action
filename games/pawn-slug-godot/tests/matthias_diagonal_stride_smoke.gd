extends SceneTree

const ArtProbe := preload("res://tests/matthias_atlas_recovery_probe.gd")
const MatthiasArt := preload("res://scripts/matthias_art.gd")
var failures := 0

func _initialize() -> void:
    call_deferred("_run")

func expect(ok: bool, message: String) -> void:
    if not ok:
        failures += 1
        push_error(message)

func _frames() -> SpriteFrames:
    var result := SpriteFrames.new()
    result.remove_animation("default")
    for action in ["idle", "walk", "run", "jump", "fall", "land", "hurt", "die", "shoot_up", "shoot_down", "shoot_diag_up", "shoot_diag_down"]:
        result.add_animation(action)
        result.set_animation_loop(action, action in ["idle", "walk", "run", "fall"])
        result.set_animation_speed(action, 12.0)
        for i in range(6):
            var im := Image.create(32, 32, false, Image.FORMAT_RGBA8)
            im.fill(Color(float(i) / 6.0, 0.3, 0.6, 1.0))
            result.add_frame(action, ImageTexture.create_from_image(im))
    result.set_meta(MatthiasArt.DIAGONAL_PREVIEW_META, true)
    return result

func _run() -> void:
    var art = ArtProbe.new()
    root.add_child(art)
    var frames := _frames()
    art._body.sprite_frames = frames
    art._body.visible = true
    art._body_ready = true
    art._using_full_atlas = true
    art._weapon = "pistol"
    art._rendered_weapon = "pistol"
    art._v6_sha_by_weapon["pistol"] = MatthiasArt.V6_ATLAS_SHA256["pistol"]
    art._full_body_y_by_weapon["pistol"] = MatthiasArt.PISTOL_VERTICAL_PREVIEW_BODY_Y
    art._body.position.y = MatthiasArt.PISTOL_VERTICAL_PREVIEW_BODY_Y
    art._action = "run"
    art._body.play("run")
    art._body.set_frame_and_progress(2, 0.5)
    art.set_aim_direction(Vector2(1,-1))
    art.update_visual(0.0, 1.0, true, false, false, 0.0, 1.0, true)
    expect(art._body.animation == "shoot_diag_up", "upper body must keep diagonal shooting pose")
    expect(art._directional_legs.visible and art._directional_legs.animation == "run", "diagonal firing must retain the running legs")
    expect(art._directional_legs.frame == 2, "running stride phase carries into diagonal fire")
    expect(art._body.material == art._upper_clip and art._directional_legs.material == art._lower_clip, "upper and lower sprites use complementary clipping")
    var observed := {}
    for i in range(6):
        observed[art._directional_legs.frame] = true
        await create_timer(0.055).timeout
        art.update_visual(0.055, 1.0, true, false, false, 0.0, 1.0, false)
    expect(observed.size() >= 3, "running legs must advance across multiple frames while firing")
    art.update_visual(0.0, 1.0, true, false, false, 0.0, -1.0, false)
    expect(art._facing_root.scale.x == -1.0 and art._directional_legs.visible, "stride follows the mirrored facing")
    art.update_visual(0.0, 0.0, true, false, false, 0.0, 1.0, false)
    expect(not art._directional_legs.visible and art._body.material == null, "standing restores the full diagonal sprite")
    art.update_visual(0.0, 1.0, false, false, false, -100.0, 1.0, false)
    expect(not art._directional_legs.visible, "airborne pose never uses grounded running legs")
    frames.remove_meta(MatthiasArt.DIAGONAL_PREVIEW_META)
    art._v6_sha_by_weapon.erase("pistol")
    art.update_visual(0.0, 1.0, true, false, false, 0.0, 1.0, true)
    expect(not art._directional_legs.visible, "unverified atlases never use the composite")
    art.set_combat_state(0.0, 0.0, true, 0.0)
    expect(not art._directional_legs.visible and art._body.material == null, "death hides the auxiliary stride")

    var smg = ArtProbe.new()
    root.add_child(smg)
    var smg_frames := _frames()
    smg_frames.remove_meta(MatthiasArt.DIAGONAL_PREVIEW_META)
    smg._body.sprite_frames = smg_frames
    smg._body.visible = true
    smg._body_ready = true
    smg._using_full_atlas = true
    smg._weapon = "machinegun"
    smg._rendered_weapon = "machinegun"
    smg._v6_sha_by_weapon["machinegun"] = MatthiasArt.V6_ATLAS_SHA256["machinegun"]
    smg._full_body_y_by_weapon["machinegun"] = -17.0
    smg._body.position.y = -17.0
    smg._action = "run"
    smg._body.play("run")
    smg.update_visual(0.0, 1.0, true, false, false, 0.0, 1.0, false)
    expect(smg._body.animation == "run", "machinegun running keeps its upper-body run pose")
    expect(smg._directional_legs.visible and smg._directional_legs.animation == "walk", "machinegun run overlays the more articulated lower-body stride")
    expect(smg._directional_legs.z_index == 0, "machinegun stride renders in front of the stage background")
    expect(smg._body.material == smg._upper_clip, "machinegun run clips the upper body at the stride seam")
    smg.set_aim_direction(Vector2(0, -1))
    smg.update_visual(0.0, 1.0, true, false, false, 0.0, 1.0, true)
    expect(smg._body.animation == "shoot_up", "moving machinegun vertical fire keeps its authored upper pose")
    expect(smg._directional_legs.visible and smg._directional_legs.animation == "walk", "moving machinegun vertical fire overlays articulated running legs")
    expect(smg._directional_legs.speed_scale >= MatthiasArt.MACHINEGUN_RUN_CYCLE_MULTIPLIER, "machinegun firing stride uses the quicker run cadence")
    var smg_stride_frames := {}
    for i in range(7):
        smg_stride_frames[smg._directional_legs.frame] = true
        await create_timer(0.055).timeout
        smg.update_visual(0.055, 1.0, true, false, false, 0.0, 1.0, false)
    expect(smg_stride_frames.size() >= 3, "machinegun stride advances continuously through its firing pose")
    smg.set_aim_direction(Vector2(0, 1))
    smg.update_visual(0.0, 1.0, true, false, false, 0.0, 1.0, true)
    expect(smg._body.animation == "shoot_down" and smg._directional_legs.visible, "downward machinegun fire keeps moving legs")
    smg.update_visual(0.0, 0.0, true, false, false, 0.0, 1.0, true)
    expect(not smg._directional_legs.visible and smg._body.material == null, "stationary machinegun aiming uses its complete pose")
    smg._one_shot_action = ""
    smg._action = "run"
    smg._body.play("run")
    smg.update_visual(0.0, 1.0, true, false, false, 0.0, 1.0, false)
    expect(smg._body.speed_scale >= MatthiasArt.MACHINEGUN_RUN_CYCLE_MULTIPLIER, "plain machinegun run uses the quicker cadence")
    smg.set_combat_state(0.0, 0.0, true, 0.0)
    art._full_body_y_by_weapon.erase("pistol")
    smg._v6_sha_by_weapon.erase("machinegun")
    smg._full_body_y_by_weapon.erase("machinegun")
    art.free()
    smg.free()
    print("DIAGONAL_STRIDE_SMOKE failures=", failures)
    quit(1 if failures else 0)
