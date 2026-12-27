extends SceneTree

# Native-only review harness. External review candidates are never imported,
# cached by the game, exported to Web, or admitted to the production runtime.
const Probe := preload("res://tests/matthias_atlas_recovery_probe.gd")
const Art := preload("res://scripts/matthias_art.gd")
const Player := preload("res://scripts/player.gd")
const WEAPONS := ["pistol", "machinegun", "shotgun", "panzerfaust"]
const REFERENCE_SHA := {
    "pistol": "f07fa7f1493e27ebbe7d5734e9389e08e69d911ff53a5365048dc15cfd44bfbf",
    "machinegun": "cd3dcb3bde1dba13e5251873ab7dc28054d24671f0fcf5a1952f3c27f9733cbb",
    "shotgun": "58e32c39e21a1aab121eb7cfe59ddb146de1f61416db63a4191ac7adedcbcf65",
    "panzerfaust": "26823f87f27ea4fa60fe4173137e9135215c37dc3bf955ab0cd0ffbb192f7c90",
}
const CANDIDATE_SHA := {
    "pistol": "7c85504172956e1b6e5f4b1686c8b06f0acbdc089a0296166b2f121a3a9a2fcb",
    "machinegun": "c719b2f8e179e80d2b527850e57d61ab086d7f7740787dd552cae23231ccfa9d",
    "shotgun": "4363838bcca59b8c5a3ff7fd6019992be0847eaffb4051e3c6168829a9b9bed6",
    "panzerfaust": "7932115d8420f2032a55559ce4996c472ed6e5d39101609a1bbb448da07da8c8",
}
const CELL := 256
const COUNT := 8
const TRACK := 220.0
const AUTHORED_FPS := 10.0
var _moving: Array[Node2D] = []
var _elapsed := 0.0
var _review := false

func _initialize() -> void:
    call_deferred("_run")

func _fail(note: String) -> void:
    push_error("Crouch review: " + note)
    quit(1)

func _load_exact(path: String, expected: String, dimensions: Vector2i) -> Image:
    if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != expected:
        _fail("Missing or changed review input: " + path.get_file())
        return null
    var image := Image.load_from_file(path)
    if image == null or image.is_empty() or image.get_size() != dimensions:
        _fail("Invalid dimensions: " + path.get_file())
        return null
    image.convert(Image.FORMAT_RGBA8)
    return image

func _append_cycle(frames: SpriteFrames, strip: Image) -> void:
    frames.add_animation("crouch_walk")
    frames.set_animation_loop("crouch_walk", true)
    frames.set_animation_speed("crouch_walk", AUTHORED_FPS)
    var page := ImageTexture.create_from_image(strip)
    for i in range(COUNT):
        var texture := AtlasTexture.new()
        texture.atlas = page
        texture.region = Rect2(i * CELL, 0, CELL, CELL)
        frames.add_frame("crouch_walk", texture)

func _make_probe(weapon: String, atlas: Image, strip: Image, candidate: bool) -> Node2D:
    var art := Probe.new()
    root.add_child(art)
    var frames: SpriteFrames = art._build_full_frames(atlas, weapon, false)
    if frames == null:
        _fail("Original frame builder rejected atlas")
        return null
    if candidate:
        _append_cycle(frames, strip)
    Art._full_body_y_by_weapon[weapon] = art._full_body_y_for_atlas(atlas)
    art._weapon = weapon
    art._rendered_weapon = weapon
    art._body.sprite_frames = frames
    art._body_ready = true
    art._body.visible = true
    art._action = art._resolve_action(Player.CROUCH_SPEED_SCALE, true, true, 0.0)
    var expected := "crouch_walk" if candidate else "crouch"
    if art._action != expected or frames.get_frame_count(expected) != (COUNT if candidate else 1):
        _fail("Unexpected actual selector result for " + weapon)
        return null
    art._play_action()
    art._sync_locomotion_playback(Player.CROUCH_SPEED_SCALE)
    return art

func _label(value: String, at: Vector2) -> void:
    var label := Label.new()
    label.text = value
    label.position = at
    root.add_child(label)

func _floor_line(at: float) -> void:
    var line := Line2D.new()
    line.points = PackedVector2Array([Vector2(40, at), Vector2(960, at)])
    line.width = 2.0
    line.default_color = Color("#6a7883")
    root.add_child(line)

func _run() -> void:
    var args := OS.get_cmdline_user_args()
    if args == PackedStringArray(["--self-test"]):
        await _self_test()
        return
    if args.size() != 2 or DisplayServer.get_name() == "headless":
        _fail("Native review requires two directories: reference kit and v6 candidate strips")
        return
    root.content_scale_size = Vector2i(1024, 720)
    root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    root.size = Vector2i(1024, 720)
    RenderingServer.set_default_clear_color(Color("#202831"))
    _label("STRICT V6 | stationary crouch baseline", Vector2(45, 12))
    _label("REVIEW ONLY | candidate crouch walk", Vector2(545, 12))
    for i in range(WEAPONS.size()):
        var weapon: String = WEAPONS[i]
        var filename := "matthias_%s_godot_strict_8x11_256_v6.png" % weapon
        var atlas := _load_exact(args[0].path_join(filename), REFERENCE_SHA[weapon], Vector2i(2048, 2816))
        var strip := _load_exact(args[1].path_join(weapon + "-crouch-walk-v6-review-only.png"),
            CANDIDATE_SHA[weapon], Vector2i(2048, 256))
        if atlas == null or strip == null:
            return
        var floor_y := 175.0 + 170.0 * i
        _floor_line(floor_y)
        _label(weapon, Vector2(12, floor_y - 132))
        for candidate in [false, true]:
            var actor := _make_probe(weapon, atlas, strip, candidate)
            if actor == null:
                return
            actor.position = Vector2(100.0 if not candidate else 600.0, floor_y - Art.PLAYER_FOOT_Y)
            actor.set_meta("track_start", actor.position.x)
            _moving.append(actor)
    _review = true
    print("CROUCH_NATIVE_REVIEW review_only=true weapons=4 speed=", Player.MOVE_SPEED * Player.CROUCH_SPEED_SCALE)

func _process(delta: float) -> bool:
    if _review:
        _elapsed += delta
        var distance := fposmod(_elapsed * Player.MOVE_SPEED * Player.CROUCH_SPEED_SCALE, TRACK)
        for actor in _moving:
            actor.position.x = float(actor.get_meta("track_start")) + distance
    return false

func _self_test() -> void:
    # Synthetic pixels exercise only the probe wiring, never visual quality.
    var atlas := Image.create(2048, 2816, false, Image.FORMAT_RGBA8)
    for y in range(11):
        for x in range(8):
            atlas.fill_rect(Rect2i(x * CELL + 80, y * CELL + 80, 90, 150), Color.WHITE)
    var strip := Image.create(2048, 256, false, Image.FORMAT_RGBA8)
    for i in range(COUNT):
        strip.fill_rect(Rect2i(i * CELL + 80 + i, 80, 90, 150), Color.WHITE)
    var baseline := _make_probe("pistol", atlas, strip, false)
    var candidate := _make_probe("pistol", atlas, strip, true)
    if baseline == null or candidate == null:
        return
    if not is_equal_approx(baseline._body.position.y, candidate._body.position.y):
        _fail("Review candidate changed original body anchor")
        return
    if candidate._resolve_action(0.0, true, true, 0.0) != "crouch":
        _fail("Stationary crouch must retain original pose")
        return
    if not candidate._body.is_playing() or candidate._body.speed_scale <= 0.0:
        _fail("Candidate animation is not playing")
        return
    # Candidate's upper pixels/weapon are identical to stationary crouch.
    # Without a dedicated socket bank the strict runtime must inherit crouch,
    # never the higher idle muzzle. Explicit authored sockets still win.
    Art._full_muzzle_by_weapon["pistol"] = {
        "idle": [Vector2(43, -58)], "crouch": [Vector2(45, -46.5)],
    }
    candidate._using_full_atlas = true
    candidate._sync_muzzle()
    if candidate._muzzle.position != Vector2(45, -46.5):
        _fail("Crouch walk inherited standing muzzle")
        return
    Art._full_muzzle_by_weapon["pistol"]["crouch_walk"] = [Vector2(47, -47)]
    candidate._sync_muzzle()
    if candidate._muzzle.position != Vector2(47, -47):
        _fail("Explicit crouch walk socket was ignored")
        return
    # Real art node: per-weapon flash tint is non-stacking and never changes
    # the muzzle socket or authored pose. Damage/ reduced motion take priority.
    var original_muzzle: Vector2 = candidate._muzzle.global_position
    var original_animation: StringName = candidate._body.animation
    var previous_red := 1.0
    for weapon_id in ["machinegun", "pistol", "shotgun", "panzerfaust"]:
        candidate.pulse_shot_light(weapon_id, false)
        var tint: Color = candidate._body.self_modulate
        if tint.r <= previous_red or tint.a != 1.0 or candidate._muzzle.global_position != original_muzzle or candidate._body.animation != original_animation:
            _fail("Shot light changed socket/pose or lost weapon identity: " + weapon_id)
            return
        previous_red = tint.r
        candidate.pulse_shot_light(weapon_id, false)
        if candidate._body.self_modulate != tint:
            _fail("Shot light stacked on repeated fire")
            return
    candidate._shot_light_remaining = Art.SHOT_LIGHT_SECONDS * 0.5
    candidate._sync_modulate()
    if candidate._body.self_modulate.r <= 1.0 or candidate._body.self_modulate.r >= previous_red:
        _fail("Shot light did not fade")
        return
    candidate._hurt_remaining = 0.2
    candidate._sync_modulate()
    if candidate._body.self_modulate != Color.WHITE:
        _fail("Shot light overrode damage")
        return
    candidate._hurt_remaining = 0.0
    candidate.pulse_shot_light("panzerfaust", true)
    if candidate._body.self_modulate != Color.WHITE or candidate._shot_light_remaining != 0.0:
        _fail("Reduced motion did not suppress shot light")
        return
    print("SHOT_LIGHT_SMOKE OK weapons=4 no_socket_change=true")
    # Production preview code must fail closed away from the exact staging
    # origin and must not mutate a bank on invalid/corrupt bytes.
    if candidate._crouch_preview_url("pistol", "https://example.com") != "" or candidate._crouch_preview_url("../pistol", Art.CROUCH_PREVIEW_ORIGIN) != "":
        _fail("Preview URL escaped exact origin/weapon allowlist")
        return
    for weapon in CANDIDATE_SHA:
        var expected_url := Art.CROUCH_PREVIEW_ORIGIN + "/art/matthias/crouch-walk-v6/" + String(weapon) + ".png"
        if candidate._crouch_preview_url(weapon, Art.CROUCH_PREVIEW_ORIGIN) != expected_url or Art.CROUCH_PREVIEW_SHA.get(weapon) != CANDIDATE_SHA[weapon]:
            _fail("Preview route or digest differs from pinned candidate: " + String(weapon))
            return
    var base_frames: SpriteFrames = baseline._body.sprite_frames
    Art._full_frames_by_weapon["pistol"] = base_frames
    Art._v6_sha_by_weapon["pistol"] = REFERENCE_SHA["pistol"]
    if candidate._admit_crouch_preview("pistol", base_frames, PackedByteArray([1, 2, 3])) or base_frames.has_animation("crouch_walk"):
        _fail("Invalid preview bytes modified baseline")
        return
    # Each weapon's admitted bank can be warmed before equip; a wrong
    # origin must not consume the attempt, and repeat claims are deduplicated.
    for weapon in CANDIDATE_SHA:
        var bank := SpriteFrames.new()
        bank.add_animation("crouch")
        Art._full_frames_by_weapon[weapon] = bank
        Art._v6_sha_by_weapon[weapon] = REFERENCE_SHA[weapon]
        if candidate._claim_crouch_preview_bank(weapon, "https://example.com") != null:
            _fail("Wrong origin claimed a bank: " + String(weapon))
            return
        if candidate._claim_crouch_preview_bank(weapon, Art.CROUCH_PREVIEW_ORIGIN) != bank:
            _fail("Admitted weapon not eligible for prewarm: " + String(weapon))
            return
        if candidate._claim_crouch_preview_bank(weapon, Art.CROUCH_PREVIEW_ORIGIN) != null:
            _fail("Duplicate prewarm claimed: " + String(weapon))
            return
        var replacement := SpriteFrames.new()
        replacement.add_animation("crouch")
        Art._full_frames_by_weapon[weapon] = replacement
        if candidate._claim_crouch_preview_bank(weapon, Art.CROUCH_PREVIEW_ORIGIN) != replacement:
            _fail("Replacement bank could not prewarm: " + String(weapon))
            return
        Art._full_frames_by_weapon.erase(weapon)
        Art._v6_sha_by_weapon.erase(weapon)
        if candidate._claim_crouch_preview_bank(weapon, Art.CROUCH_PREVIEW_ORIGIN) != null:
            _fail("Unadmitted bank eligible: " + String(weapon))
            return
    candidate._body.sprite_frames.set_meta(Art.CROUCH_PREVIEW_META, true)
    candidate._sync_locomotion_playback(0.30)
    var fps: float = candidate._body.sprite_frames.get_animation_speed("crouch_walk") * candidate._body.speed_scale
    if not is_equal_approx(fps, 24.0):
        _fail("Candidate cadence not 24 fps at full crouch speed")
        return
    candidate._sync_locomotion_playback(0.15)
    fps = candidate._body.sprite_frames.get_animation_speed("crouch_walk") * candidate._body.speed_scale
    if not is_equal_approx(fps, 12.0):
        _fail("Candidate cadence is not proportional to speed")
        return
    candidate._sync_locomotion_playback(0.30)
    var seen := {}
    var start := Time.get_ticks_msec()
    while Time.get_ticks_msec() - start < 1700:
        seen[candidate._body.frame] = true
        await process_frame
    if seen.size() != COUNT:
        _fail("Animation did not visit all eight frames: " + str(seen.keys()))
        return
    print("CROUCH_NATIVE_REVIEW_SELF_TEST OK synthetic_only=true frames=", seen.size())
    quit(0)
