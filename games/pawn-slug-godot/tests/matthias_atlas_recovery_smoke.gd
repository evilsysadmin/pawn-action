extends SceneTree

const ArtProbe := preload("res://tests/matthias_atlas_recovery_probe.gd")
const MatthiasArt := preload("res://scripts/matthias_art.gd")
const PlayerProbe := preload("res://tests/player_probe.gd")
const TouchControls := preload("res://scripts/touch_controls.gd")
var _failures: Array[String] = []
var _completed := false

func _initialize() -> void:
    call_deferred("_run")
    call_deferred("_watchdog")

func _watchdog() -> void:
    # SceneTree scripts can keep running after a runtime assertion/error.
    # Bound failures so CI reports them rather than hanging the entire job.
    await create_timer(12.0).timeout
    if not _completed:
        push_error("Matthias atlas recovery smoke timed out (check preceding Godot errors)")
        quit(1)

func _expect(value: bool, note: String) -> void:
    if value:
        return
    _failures.append(note)
    push_error("Atlas recovery smoke: " + note)

func _new_probe():
    var art := ArtProbe.new()
    root.add_child(art)
    return art

func _begin_early_pickup(art) -> void:
    # Real game is already running with visible pistol, while its normal
    # background full-bank warmup is downloading the machinegun.
    art._weapon = "pistol"
    art._rendered_weapon = "pistol"
    art._body_ready = true
    art._body.visible = true
    art._bootstrap_startup_pending = false
    art._bootstrap_full_pending = 1
    art._background_full_inflight_weapon = "machinegun"
    art.set_weapon("machinegun")
    _expect(art.current_weapon() == "machinegun", "pickup equips authored SMG")
    _expect(not art.body_ready(), "unloaded SMG cannot impersonate ready pistol")
    _expect(not art._body.visible, "old pistol body hidden during genuine SMG warmup")
    _expect(art.foreground_requests.is_empty(),
        "one in-flight background SMG bank prevents duplicate foreground download")

func _run() -> void:
    var art = _new_probe()
    await process_frame
    _expect(
        MatthiasArt.ATLAS_DOWNLOAD_TIMEOUT_SECONDS >= 40.0
        and MatthiasArt.ATLAS_DOWNLOAD_TIMEOUT_SECONDS <= 120.0,
        "finite, conservative atlas download timeout replaces infinite default",
    )

    _begin_early_pickup(art)
    # Simulate the existing HTTPRequest RESULT_TIMEOUT reaching the same
    # exhausted-retry callback as any failed background request. The next
    # background bank must progress, while selected SMG receives foreground
    # fallback ownership instead of remaining invisible forever.
    art._background_full_queue.clear()
    art._background_full_queue.append("shotgun")
    art._settle_bootstrap_request("machinegun", "full-v6", false)
    await process_frame
    await process_frame
    _expect(
        art.background_requests.has("shotgun:full-v6"),
        "background queue continues after SMG full-bank exhaustion",
    )
    _expect(
        art.foreground_requests.count("machinegun:full-v6") == 1,
        "selected SMG gets exactly one foreground recovery request",
    )
    _expect(not art._body.visible and not art.body_ready(),
        "no false pistol sprite or playable state while SMG is missing",
    )

    # A successful foreground recovery provides frames for the *selected*
    # weapon, not stale frames from the previous pistol or pending shotgun.
    var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
    image.fill(Color.WHITE)
    var frames := SpriteFrames.new()
    frames.remove_animation("default")
    frames.add_animation("idle")
    frames.set_animation_loop("idle", true)
    frames.add_frame("idle", ImageTexture.create_from_image(image))
    MatthiasArt._full_frames_by_weapon["machinegun"] = frames
    MatthiasArt._v9_ready_by_weapon["machinegun"] = true
    art._install_or_request_weapon()
    _expect(art.body_ready() and art._body.visible,
        "decoded selected SMG bank restores visible, playable Matthias")
    _expect(art._rendered_weapon == "machinegun",
        "recovery never reinstalls the old pistol silhouette")

    # The previous scenario installed synthetic SMG SpriteFrames in a
    # static cache. Clear them before testing the uncached pickup race.
    MatthiasArt._full_frames_by_weapon.erase("machinegun")
    MatthiasArt._v9_ready_by_weapon.erase("machinegun")

    # Foreground pistol overlay is still downloading when a new unready
    # machinegun is picked up. The stale request must be cancelled at once,
    # not after a long network timeout; the selected bank owns the slot.
    var stale = _new_probe()
    await process_frame
    stale._weapon = "pistol"
    stale._rendered_weapon = "pistol"
    stale._body_ready = true
    stale._body.visible = true
    var old_request := HTTPRequest.new()
    stale.add_child(old_request)
    stale._atlas_request = old_request
    stale._atlas_request_weapon = "pistol"
    stale._atlas_request_layout = "run12-v22"
    stale.set_weapon("machinegun")
    _expect(old_request.is_queued_for_deletion(), "stale pistol request cancelled immediately")
    _expect(stale.foreground_requests.count("machinegun:full-v6") == 1,
        "SMG full bank takes over foreground slot immediately")
    _expect(stale._atlas_request_weapon == "machinegun",
        "request ownership follows the selected weapon, not the old pistol")
    _expect(not stale.body_ready() and not stale._body.visible,
        "new weapon remains genuinely hidden until its authored atlas arrives")
    stale.queue_free()

    # Defensive callback path: if an optional request completes after a
    # selection race while its request is already owned, it must resume the
    # uncached selected bank instead of returning with _body_ready=false.
    for optional_layout in ["run12-v22", "locomotion-v10"]:
        var pending = _new_probe()
        await process_frame
        pending._weapon = "machinegun"
        pending._rendered_weapon = ""
        pending._body_ready = false
        pending._body.visible = false
        var optional := HTTPRequest.new()
        pending.add_child(optional)
        pending._atlas_request = optional
        pending._atlas_request_weapon = "pistol"
        pending._atlas_request_layout = optional_layout
        pending._on_atlas_loaded(
            HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray()
        )
        await process_frame
        _expect(pending.foreground_requests.count("machinegun:full-v6") == 1,
            optional_layout + " completion resumes the waiting selected weapon")
        _expect(pending._atlas_request_weapon == "machinegun",
            "optional completion does not reinstall stale pistol bank")
        pending.queue_free()
    await process_frame

    # A legacy full bank must remain playable while canonical recovery is
    # attempted once, then be upgraded without accepting a stale legacy reply.
    var degraded = _new_probe()
    degraded._weapon = "machinegun"
    MatthiasArt._full_frames_by_weapon["machinegun"] = frames
    degraded._install_or_request_weapon()
    _expect(degraded.atlas_generation() == "legacy-full",
        "diagnostics identify installed legacy frames, not a successful load flag")
    degraded._recover_canonical_atlas_if_needed(MatthiasArt.CANONICAL_RECOVERY_IDLE_SECONDS, false)
    _expect(degraded.foreground_requests.is_empty(),
        "canonical recovery does not start during active gameplay")
    degraded._recover_canonical_atlas_if_needed(MatthiasArt.CANONICAL_RECOVERY_IDLE_SECONDS, true)
    _expect(degraded.foreground_requests.count("machinegun:full-v6-recovery") == 1,
        "visible legacy bank gets one canonical recovery attempt")
    _expect(degraded.body_ready() and degraded._body.sprite_frames == frames,
        "canonical recovery keeps the existing playable body visible")
    degraded._on_atlas_loaded(
        HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray()
    )
    degraded._recover_canonical_atlas_if_needed(MatthiasArt.CANONICAL_RECOVERY_IDLE_SECONDS, true)
    _expect(degraded.foreground_requests.size() == 1,
        "failed recovery is bounded and does not request another legacy bank")
    _expect(degraded.body_ready() and degraded.atlas_generation() == "legacy-full",
        "failed recovery retains the playable fallback")

    var canonical_frames: SpriteFrames = frames.duplicate() as SpriteFrames
    MatthiasArt._full_frames_by_weapon["machinegun"] = canonical_frames
    MatthiasArt._v9_ready_by_weapon["machinegun"] = true
    _expect(degraded.atlas_generation() == "legacy-full",
        "canonical cache presence alone does not misreport the displayed bank")
    # Synthetic idle strip: seven normal silhouettes and one low outlier.
    # A new art generation may have more transparent padding below the boots.
    var idle_strip := Image.create(
        MatthiasArt.V9_ATLAS_SIZE.x, MatthiasArt.V9_ATLAS_CELL_SIZE, false, Image.FORMAT_RGBA8
    )
    idle_strip.fill(Color.TRANSPARENT)
    for column in range(MatthiasArt.V9_ATLAS_COLUMNS):
        var foot_line := 382 if column == 0 else 320
        idle_strip.fill_rect(Rect2i(column * MatthiasArt.V9_ATLAS_CELL_SIZE + 140, 220, 90, foot_line - 220), Color.WHITE)
    var measured_body_y: float = degraded._measure_v9_body_y(idle_strip, "machinegun")
    var expected_body_y := -(320.0 - 208.0) * MatthiasArt.V9_BODY_SCALE
    _expect(is_equal_approx(measured_body_y, expected_body_y),
        "measured bank anchor ignores transparent padding and one low outlier")
    MatthiasArt._full_body_y_by_weapon["machinegun"] = measured_body_y
    degraded._install_canonical_if_selected("machinegun")
    _expect(is_equal_approx(degraded._body.position.y, expected_body_y),
        "canonical install uses measured anchor rather than historical fixed pivot")
    for action in ["idle", "run", "jump", "land", "shoot"]:
        degraded._apply_body_transform(action, 0)
        _expect(is_equal_approx(degraded._body.position.y, expected_body_y),
            "stable bank anchor is preserved across " + action)
    _expect(degraded.atlas_generation() == "head-integrity-v1",
        "canonical bank replaces a visible legacy body")
    _expect(degraded._body.sprite_frames == canonical_frames,
        "canonical promotion installs the actual canonical resource")
    degraded._request_atlas("machinegun", "unused", "full")
    degraded._on_atlas_loaded(
        HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), image.save_png_to_buffer()
    )
    _expect(MatthiasArt._full_frames_by_weapon["machinegun"] == canonical_frames,
        "late legacy completion cannot overwrite the authoritative cache")
    _expect(degraded._body.sprite_frames == canonical_frames and degraded.body_ready(),
        "late legacy completion cannot replace or hide the canonical body")
    degraded.queue_free()
    MatthiasArt._full_frames_by_weapon.erase("machinegun")
    MatthiasArt._v9_ready_by_weapon.erase("machinegun")
    MatthiasArt._full_body_y_by_weapon.erase("machinegun")

    # Synthetic frames test runtime selection, not the artistic quality of a bank.
    var stride = _new_probe()
    var stride_frames := SpriteFrames.new()
    stride_frames.remove_animation("default")
    var tex := ImageTexture.create_from_image(image)
    for action in ["idle", "crouch", "crouch_walk", "shoot_crouch"]:
        stride_frames.add_animation(action)
        stride_frames.set_animation_loop(action, action != "shoot_crouch")
        stride_frames.set_animation_speed(action, 10.0)
        for i in range(8):
            stride_frames.add_frame(action, tex)
    stride._body.sprite_frames = stride_frames
    stride._body_ready = true
    stride._using_full_atlas = true
    for weapon in ["machinegun", "shotgun", "panzerfaust"]:
        stride._weapon = weapon
        stride._rendered_weapon = weapon
        stride.set_aim_direction(Vector2.RIGHT)
        stride.update_visual(0.016, 0.0, true, true, false, 0.0, 1.0, true)
        _expect(stride._action == "shoot_crouch",
            weapon + " stationary crouch fire keeps its authored row")
        stride.update_visual(0.016, 0.35, true, true, false, 0.0, 1.0, false)
        _expect(stride._action == "crouch_walk" and stride._one_shot_action.is_empty(),
            weapon + " movement interrupts stationary crouch fire")
        stride._body.set_frame_and_progress(4, 0.5)
        for shot in range(3):
            stride.update_visual(0.016, 0.35, true, true, false, 0.0, 1.0, true)
            _expect(stride._body.animation == &"crouch_walk" and stride._body.frame == 4,
                weapon + " repeated moving shots preserve the crouch stride")
            _expect(stride._muzzle_remaining > 0.0,
                weapon + " moving crouch fire still triggers procedural muzzle feedback")
        stride.update_visual(0.016, 0.0, true, true, false, 0.0, 1.0, true)
        _expect(stride._action == "shoot_crouch",
            weapon + " stopping restores authored crouch fire")
    stride.queue_free()

    _test_directional_shot_origins()
    _test_pistol_vertical_preview_admission()

    # Do not leak synthetic assets or request objects into another test.
    art.queue_free()
    await process_frame
    _completed = true
    if not _failures.is_empty():
        print("FAIL Matthias atlas recovery: %d" % _failures.size())
        quit(1)
        return
    print("OK Matthias SMG: early pickup, bounded timeout, foreground recovery, cancelled stale requests, optional callback resume, bounded canonical promotion, late fallback rejection and directional launch sockets")
    quit(0)

func _test_directional_shot_origins() -> void:
    # Synthetic resources deliberately have distinct sockets. This proves
    # action selection and launch order, not the quality of any actual atlas.
    var frames := SpriteFrames.new()
    frames.remove_animation("default")
    var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
    img.fill(Color.WHITE)
    var tex := ImageTexture.create_from_image(img)
    for action in ["idle", "jump", "shoot", "shoot_up", "shoot_down"]:
        frames.add_animation(action)
        frames.set_animation_loop(action, action in ["idle", "jump"])
        for i in range(8):
            frames.add_frame(action, tex)
    var sockets := {
        "idle": [Vector2(12, -20)],
        "jump": [Vector2(15, -22)],
        "shoot": [Vector2(19, -20)],
        "shoot_up": [Vector2(8, -50), Vector2(8, -48)],
        "shoot_down": [Vector2(9, -4), Vector2(9, -6)],
    }
    for weapon in ["pistol", "machinegun", "shotgun", "panzerfaust"]:
        var player := PlayerProbe.new()
        root.add_child(player)
        var art := ArtProbe.new()
        player.add_child(art)
        player._art = art
        var touch := TouchControls.new()
        touch._touch_enabled = true
        player._touch_controls = touch
        player.weapon = weapon
        player.arsenal[weapon] = {"unlocked": true, "ammo": -1 if weapon == "pistol" else 20}
        art._weapon = weapon
        art._rendered_weapon = weapon
        art._body.sprite_frames = frames
        art._using_full_atlas = true
        art._body_ready = true
        MatthiasArt._full_muzzle_by_weapon[weapon] = sockets
        var launches: Array[Dictionary] = []
        player.fired.connect(func(origin: Vector2, direction: Vector2, shot: Dictionary) -> void:
            launches.append({
                "origin": origin, "direction": direction,
                "weapon": shot["weapon"], "animation": String(art._body.animation),
                "frame": art._body.frame,
            })
        )
        for facing_sign in [1.0, -1.0]:
            player.facing = facing_sign
            for aim in [Vector2.UP, Vector2.UP, Vector2.DOWN, Vector2.DOWN, Vector2(facing_sign, 0)]:
                touch._fire = false
                player._update_fire_input(aim)
                player.fire_cooldown = 0.0
                # A repeated vertical shot can arrive partway through the
                # previous one-shot. It must restart at its first authored frame.
                if art._body.animation in [&"shoot_up", &"shoot_down"]:
                    art._body.set_frame_and_progress(1, 0.5)
                var old_launch_count := launches.size()
                touch._fire = true
                var expected_action := "shoot_up" if aim == Vector2.UP else (
                    "shoot_down" if aim == Vector2.DOWN else ("jump" if weapon == "pistol" else "shoot")
                )
                _expect(player._update_fire_input(aim), weapon + " accepted trigger")
                _expect(launches.size() == old_launch_count + 1, weapon + " one launch")
                if launches.size() != old_launch_count + 1:
                    continue
                var launch: Dictionary = launches.back()
                var expected_socket: Vector2 = sockets[expected_action][0]
                # Procedural horizontal recoil can still be active. Compare
                # against the actual mirrored FX transform, not an unshifted
                # approximation of the player's global position.
                var expected_origin: Vector2 = art._fx_root.to_global(expected_socket)
                _expect(launch["weapon"] == weapon and launch["direction"] == aim,
                    weapon + " fired direction and loadout unchanged")
                _expect(launch["animation"] == expected_action and launch["frame"] == 0,
                    weapon + " launch observes frame zero of " + expected_action)
                _expect(is_equal_approx(art._facing_root.scale.x, facing_sign)
                    and art._muzzle.position.is_equal_approx(expected_socket)
                    and Vector2(launch["origin"]).is_equal_approx(expected_origin),
                    weapon + " launch uses mirrored pose socket " + expected_action)
                # AnimatedSprite2D advances on the render clock, independently
                # of the physics tick. The muzzle/flash must follow that frame
                # immediately, including when a facing root mirrors the sprite.
                if expected_action in ["shoot_up", "shoot_down"]:
                    art._body.set_frame_and_progress(1, 0.0)
                    var next_socket: Vector2 = sockets[expected_action][1]
                    _expect(art._muzzle.position.is_equal_approx(next_socket)
                        and art._muzzle.global_position.is_equal_approx(art._fx_root.to_global(next_socket)),
                        weapon + " frame change updates mirrored socket before physics tick")
                # Same held trigger with cadence still active cannot replay art or fire.
                var action_before: String = art._action
                _expect(not player._update_fire_input(aim) and launches.size() == old_launch_count + 1
                    and art._action == action_before, weapon + " cooldown rejects additional shot")
        MatthiasArt._full_muzzle_by_weapon.erase(weapon)
        player._touch_controls = null
        touch.free()
        player.free()


func _test_pistol_vertical_preview_admission() -> void:
    var art := ArtProbe.new()
    root.add_child(art)
    var frames := SpriteFrames.new()
    frames.remove_animation("default")
    var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
    img.fill(Color.WHITE)
    var tex := ImageTexture.create_from_image(img)
    for action in ["idle", "shoot"]:
        frames.add_animation(action)
        frames.add_frame(action, tex)
    var origin := MatthiasArt.CROUCH_PREVIEW_ORIGIN
    _expect(art._pistol_vertical_preview_url("pistol", origin) == origin + "/art/matthias/pistol_vertical_v2.webp", "pistol preview exact protected path")
    _expect(art._pistol_vertical_preview_url("machinegun", origin).is_empty()
        and art._pistol_vertical_preview_url("pistol", "https://pawnaction.shadowops.dpdns.org").is_empty()
        and art._pistol_vertical_preview_url("pistol", origin + ".invalid").is_empty(),
        "pistol overlay unavailable to production, lookalike origins, other weapons")
    MatthiasArt._full_frames_by_weapon["pistol"] = frames
    MatthiasArt._full_body_y_by_weapon["pistol"] = -52.0
    MatthiasArt._full_muzzle_by_weapon["pistol"] = {"idle": [Vector2(12,-20)]}
    _expect(art._claim_pistol_vertical_preview_bank("pistol", origin) == null, "unverified bank rejected")
    MatthiasArt._v6_sha_by_weapon["pistol"] = "wrong"
    _expect(art._claim_pistol_vertical_preview_bank("pistol", origin) == null, "wrong base SHA rejected")
    MatthiasArt._v6_sha_by_weapon["pistol"] = MatthiasArt.V6_ATLAS_SHA256["pistol"]
    MatthiasArt._full_body_y_by_weapon["pistol"] = -51.0
    _expect(art._claim_pistol_vertical_preview_bank("pistol", origin) == null, "mismatched base anchor rejected")
    MatthiasArt._full_body_y_by_weapon["pistol"] = -52.0
    _expect(art._claim_pistol_vertical_preview_bank("pistol", origin) == frames, "one request for exact base")
    _expect(art._claim_pistol_vertical_preview_bank("pistol", origin) == null, "duplicate request rejected")
    _expect(art._pistol_vertical_preview_url("pistol", origin, true) == origin + "/art/matthias/pistol_diagonal_v1.webp", "diagonal exact protected path")
    _expect(art._pistol_vertical_preview_url("machinegun", origin, true).is_empty()
        and art._pistol_vertical_preview_url("pistol", origin + ".invalid", true).is_empty(), "diagonal uses same strict origin and weapon gates")
    _expect(art._claim_pistol_vertical_preview_bank("pistol", origin, true) == frames
        and art._claim_pistol_vertical_preview_bank("pistol", origin, true) == null, "independent diagonal claim once on same bank")
    var wrong_png := Image.create(2048, 512, false, Image.FORMAT_RGBA8).save_png_to_buffer()
    _expect(not art._admit_pistol_vertical_preview(frames, wrong_png, true)
        and not frames.has_animation("shoot_diag_up") and not frames.has_animation("shoot_diag_down"), "diagonal invalid bytes rejected atomically")
    _expect(not art._admit_pistol_vertical_preview(frames, PackedByteArray())
        and not art._admit_pistol_vertical_preview(frames, wrong_png)
        and not frames.has_animation("shoot_up") and not frames.has_animation("shoot_down")
        and not MatthiasArt._full_muzzle_by_weapon["pistol"].has("shoot_up"), "bad/missing bytes cannot partially mutate bank")
    var replacement: SpriteFrames = frames.duplicate(true)
    MatthiasArt._full_frames_by_weapon["pistol"] = replacement
    _expect(not art._admit_pistol_vertical_preview(frames, wrong_png)
        and art._claim_pistol_vertical_preview_bank("pistol", origin) == replacement,
        "stale bank rejected, replacement eligible once")
    _expect(not art._admit_pistol_vertical_preview(frames, wrong_png, true)
        and art._claim_pistol_vertical_preview_bank("pistol", origin, true) == replacement, "diagonal replacement claim independent")
    replacement.add_animation("shoot_up")
    _expect(art._pistol_vertical_base_matches(replacement, true), "vertical row does not prevent diagonal admission")
    replacement.add_animation("shoot_diag_up")
    _expect(not art._pistol_vertical_base_matches(replacement, true), "diagonal authored rows never overwritten")
    _expect(not art._admit_pistol_vertical_preview(replacement, wrong_png), "never overwrite authored rows")
    MatthiasArt._full_frames_by_weapon.erase("pistol")
    MatthiasArt._full_body_y_by_weapon.erase("pistol")
    MatthiasArt._full_muzzle_by_weapon.erase("pistol")
    MatthiasArt._v6_sha_by_weapon.erase("pistol")
    art.free()
