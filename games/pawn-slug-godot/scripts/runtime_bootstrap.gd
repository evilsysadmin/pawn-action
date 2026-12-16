extends RefCounted

static func selected_stage_id(default_stage_id: String, stage_catalog: Array) -> String:
    if OS.has_feature("web"):
        var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
        var selected = bridge.selectedStage() if bridge != null else ""
        var candidate := String(selected)
        if candidate in stage_catalog:
            return candidate
    else:
        # Headless tools (traversal audit) pick a stage without a browser.
        var requested := OS.get_environment("PAWN_SLUG_STAGE")
        if requested in stage_catalog:
            return requested
    return default_stage_id

static func calm_visual_capture_probe(enemies: Array[Dictionary]) -> Array[Dictionary]:
    # CI/staging smokes only: with __pawnSlugVisualProbeX and
    # __pawnSlugVisualProbeCalmRadius set, the enemies around the probe start are
    # left out, so a smoke proving input and sprites cannot be killed (and
    # respawned with the pistol) while the page boots. Production never sets them.
    if not OS.has_feature("web"):
        return enemies
    var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
    if bridge == null:
        return enemies
    var probe_x = bridge.visualProbeX()
    var radius = bridge.visualProbeCalmRadius()
    if typeof(probe_x) not in [TYPE_INT, TYPE_FLOAT] or typeof(radius) not in [TYPE_INT, TYPE_FLOAT]:
        return enemies
    var kept: Array[Dictionary] = []
    for enemy in enemies:
        if absf(float(enemy.get("x", 0.0)) - float(probe_x)) > float(radius):
            kept.append(enemy)
    return kept

static func apply_visual_capture_probe(player, stage_start_x: float, world_size: Vector2) -> void:
    # CI's Playwright harness injects these JS-only globals before Godot boots.
    # Production pages never define them, so probes cannot alter normal gameplay.
    if not OS.has_feature("web") or player == null:
        return

    var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
    if bridge == null:
        return
    var weapon_probe = bridge.visualProbeWeapon()
    var weapon_id := String(weapon_probe)
    if weapon_id in ["machinegun", "shotgun", "panzerfaust"]:
        player.grant_weapon(weapon_id)

    var position_probe = bridge.visualProbeX()
    if typeof(position_probe) not in [TYPE_INT, TYPE_FLOAT]:
        return
    var target_x := clampf(float(position_probe), stage_start_x, world_size.x - 96.0)
    player.global_position.x = target_x
    player.velocity = Vector2.ZERO
    player.reset_physics_interpolation()


# Read-only instrumentation enabled exclusively by the Playwright init script.
# Never alter gameplay, movement, atlas selection or the rendered sprite.
static func report_ground_contact_probe(player, floor_y: float) -> void:
    if not OS.has_feature("web"):
        return
    var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
    if bridge == null or not bool(bridge.groundContactProbe()):
        return
    var sprite := player.get_node_or_null("MatthiasArt/FacingRoot/FxRoot/CanonicalBody") as AnimatedSprite2D
    var collision := player.get_node_or_null("CollisionShape2D") as CollisionShape2D
    var art = player.get_node_or_null("MatthiasArt")
    if sprite == null or collision == null or art == null:
        bridge.reportGroundContact(JSON.stringify({"error": "missing player geometry"}))
        return
    var settled := 0
    var tree: SceneTree = player.get_tree()
    for tick in range(900):
        await tree.physics_frame
        if not is_instance_valid(player):
            return
        if player.visual_ready() and player.is_on_floor() and sprite.animation == &"idle" and absf(player.velocity.y) < 1.0:
            settled += 1
            if settled >= 5:
                break
        else:
            settled = 0
    if settled < 5:
        bridge.reportGroundContact(JSON.stringify({"error": "grounded idle not reached"}))
        return
    var generation := String(art.atlas_generation())
    var shape := collision.shape as RectangleShape2D
    var frame := sprite.sprite_frames.get_frame_texture(&"idle", sprite.frame) as AtlasTexture
    if shape == null or frame == null or frame.atlas == null:
        bridge.reportGroundContact(JSON.stringify({"error": "missing atlas or shape", "generation": generation}))
        return
    var source := frame.atlas.get_image()
    if source == null or source.is_empty():
        bridge.reportGroundContact(JSON.stringify({"error": "atlas readback failed", "generation": generation}))
        return
    var cell := source.get_region(Rect2i(frame.region))
    var foot_line := -1
    for y in range(cell.get_height() - 1, (cell.get_height() >> 1) - 1, -1):
        var opaque_pixels := 0
        for x in range(cell.get_width()):
            if cell.get_pixel(x, y).a >= 0.5:
                opaque_pixels += 1
        if opaque_pixels >= 3:
            foot_line = y + 1
            break
    if foot_line < 0:
        bridge.reportGroundContact(JSON.stringify({"error": "missing opaque boot pixels", "generation": generation}))
        return
    var local_foot := Vector2(0.0, float(foot_line)) + sprite.offset
    if sprite.centered:
        local_foot.y -= frame.get_size().y * 0.5
    var collision_foot := collision.to_global(Vector2(0.0, shape.size.y * 0.5)).y
    var visual_foot := sprite.to_global(local_foot).y
    var canvas_foot := sprite.get_global_transform_with_canvas() * local_foot
    var canvas_floor: Vector2 = player.get_global_transform_with_canvas() * player.to_local(Vector2(player.global_position.x, floor_y))
    var report := JSON.stringify({
        "generation": generation, "weapon": String(art.current_weapon()), "sha256": String(art.atlas_sha256()), "frame": sprite.frame, "alphaLine": foot_line,
        "cellWidth": cell.get_width(), "cellHeight": cell.get_height(),
        "floorY": floor_y, "collisionFootY": collision_foot, "visualFootY": visual_foot,
        "gap": collision_foot - visual_foot, "canvasGap": canvas_floor.y - canvas_foot.y,
    })
    print("MATTHIAS_WEB_GROUND_CONTACT " + report)
    bridge.reportGroundContact(report)
