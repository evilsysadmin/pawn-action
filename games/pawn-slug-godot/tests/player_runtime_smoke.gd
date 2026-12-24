extends SceneTree

const PlayerProbe := preload("res://tests/player_probe.gd")
const TouchControls := preload("res://scripts/touch_controls.gd")
const MainRuntime := preload("res://scripts/main.gd")
const EnemyUtilityAI := preload("res://scripts/enemy_utility_ai.gd")
const EnemySkill := preload("res://scripts/enemy_skill.gd")
const TraversalManager := preload("res://scripts/traversal_manager.gd")
const EPSILON := 0.01

# A local art port keeps the real player/weapon logic independent of atlas I/O.
class WeaponArtProbe extends Node2D:
    var selected := ""
    func set_weapon(id: String) -> void:
        selected = id
    func set_aim_direction(_direction: Vector2) -> void:
        pass
    func update_visual(_delta: float, _speed: float, _grounded: bool, _crouching: bool, _landed: bool, _vertical_speed: float, _facing: float, _fired: bool) -> void:
        pass

# Rendering stub only: the actual Player physics, input edges, collisions and
# landing signal run without downloading the remote sprite atlases.
class EnemyVisualProbe extends Node2D:
    var _facing_sign := 1.0
    var moving := false
    var movement_speed_scale := 1.0
    var moving_transitions := 0
    var facing_changes := 0

    func sync_state(
        world_x: float, floor_y: float, facing: float, is_moving: bool,
        _current_hp: int, _total_hp: int, move_speed_scale: float = 1.0
    ) -> void:
        position = Vector2(world_x, floor_y)
        if not is_equal_approx(_facing_sign, facing):
            facing_changes += 1
        _facing_sign = -1.0 if facing < 0.0 else 1.0
        if moving != is_moving:
            moving_transitions += 1
        moving = is_moving
        movement_speed_scale = move_speed_scale

    func set_idle_state(_idle_pose: String, _surprise: float) -> void:
        pass

class JumpArtProbe extends Node2D:
    func body_ready() -> bool:
        return true
    func set_combat_state(_hurt: float, _invuln: float, _dead: bool, _death_progress: float) -> void:
        pass
    func set_aim_direction(_direction: Vector2) -> void:
        pass
    func update_visual(_delta: float, _speed: float, _grounded: bool, _crouching: bool, _landed: bool, _vertical_speed: float, _facing: float, _fired: bool) -> void:
        pass

var _failures: Array[String] = []

func _initialize() -> void:
    call_deferred("_run")

func _expect(condition: bool, message: String) -> void:
    if condition:
        return
    _failures.append(message)
    push_error("Pawn Slug runtime smoke: " + message)

func _expect_vector(actual: Vector2, expected: Vector2, message: String) -> void:
    _expect(actual.distance_to(expected) <= EPSILON, "%s · actual=%s expected=%s" % [message, actual, expected])

func _static_rect(parent: Node, body_name: String, position: Vector2, size: Vector2) -> StaticBody2D:
    var body := StaticBody2D.new()
    body.name = body_name
    body.position = position
    var collision := CollisionShape2D.new()
    collision.name = "CollisionShape2D"
    var shape := RectangleShape2D.new()
    shape.size = size
    collision.shape = shape
    body.add_child(collision)
    parent.add_child(body)
    return body

func _static_one_way_rect(parent: Node, body_name: String, position: Vector2, size: Vector2) -> StaticBody2D:
    var body := _static_rect(parent, body_name, position, size)
    var collision := body.get_node("CollisionShape2D") as CollisionShape2D
    collision.one_way_collision = true
    collision.one_way_collision_margin = 7.0
    return body

func _make_player(parent: Node, position: Vector2):
    var player := PlayerProbe.new()
    player.name = "PlayerProbe"
    player.position = position
    var collision := CollisionShape2D.new()
    collision.name = "CollisionShape2D"
    var shape := RectangleShape2D.new()
    shape.size = Vector2(48.0, 84.0)
    collision.shape = shape
    player.add_child(collision)
    parent.add_child(player)
    return player

func _run() -> void:
    var world := Node2D.new()
    world.name = "RuntimeSmokeWorld"
    root.add_child(world)

    _static_rect(world, "Floor", Vector2(0.0, 200.0), Vector2(800.0, 40.0))
    var player = _make_player(world, Vector2(0.0, 137.0))
    await physics_frame

    # Complete a real jump on a clear floor, not merely its ascending arc.
    # Holding JUMP must neither levitate nor generate a new jump on landing.
    var jump_player = _make_player(world, Vector2(-180.0, 137.0))
    var jump_art := JumpArtProbe.new()
    jump_player.add_child(jump_art)
    jump_player._art = jump_art
    var jump_touch := TouchControls.new()
    jump_player._touch_controls = jump_touch
    jump_player.set_physics_process(true)
    for _frame in range(10):
        await physics_frame
    _expect(jump_player.is_on_floor(), "jump probe starts grounded")
    var grounded_y: float = jump_player.global_position.y
    var peak_y := grounded_y
    var landings: Array[float] = []
    jump_player.landed.connect(func(intensity: float) -> void: landings.append(intensity))
    jump_touch._jump = true
    for _frame in range(90):
        await physics_frame
        peak_y = minf(peak_y, jump_player.global_position.y)
    var full_height := grounded_y - peak_y
    _expect(full_height >= 80.0 and full_height <= 160.0,
        "held jump has bounded useful elevation")
    _expect(jump_player.is_on_floor() and absf(jump_player.global_position.y - grounded_y) < 1.0
        and absf(jump_player.velocity.y) < 1.0, "held jump returns to the original floor without hovering")
    _expect(landings.size() == 1, "holding jump does not retrigger on landing")
    jump_touch._jump = false
    for _frame in range(3):
        await physics_frame
    jump_touch._jump = true
    var tap_peak_y := grounded_y
    for _frame in range(6):
        await physics_frame
        tap_peak_y = minf(tap_peak_y, jump_player.global_position.y)
    jump_touch._jump = false
    for _frame in range(75):
        await physics_frame
        tap_peak_y = minf(tap_peak_y, jump_player.global_position.y)
    var tap_height := grounded_y - tap_peak_y
    _expect(tap_height > 20.0 and tap_height < full_height, "release produces a shorter jump")
    _expect(jump_player.is_on_floor() and absf(jump_player.global_position.y - grounded_y) < 1.0
        and landings.size() == 2, "short jump lands and settles exactly once")
    jump_player.set_physics_process(false)
    jump_player._touch_controls = null
    jump_touch.free()
    jump_player.queue_free()

    # A full-height side-scroller follows X, never the jump arc. Exercise
    # the real camera script on a movable parent independently of atlas I/O.
    var camera_parent := Node2D.new()
    camera_parent.position = Vector2(800.0, 568.0)
    world.add_child(camera_parent)
    var traversal_camera = preload("res://scripts/responsive_camera.gd").new()
    camera_parent.add_child(traversal_camera)
    _expect_vector(traversal_camera.global_position, Vector2(800.0, 360.0),
        "camera starts centered on the authored vertical playfield")
    for jump_y in [450.0, 330.0, 450.0, 568.0]:
        camera_parent.position = Vector2(900.0, jump_y)
        traversal_camera._sync_target()
        _expect_vector(traversal_camera.global_position, Vector2(900.0, 360.0),
            "jump changes player Y without changing camera Y")
    camera_parent.free()

    var landing_probe = MainRuntime.new()
    landing_probe.camera = Camera2D.new()
    landing_probe.combat_audio = preload("res://scripts/combat_audio.gd").new()
    for intensity in [0.0, 0.5, 1.0]:
        landing_probe._on_player_landed(intensity)
        _expect_vector(landing_probe._camera_kick, Vector2.ZERO,
            "landing at any intensity must not kick the camera")
    landing_probe._add_camera_kick(Vector2.RIGHT, 5.0)
    _expect_vector(landing_probe._camera_kick, Vector2(5.0, 0.0),
        "combat camera feedback remains available")
    landing_probe._on_player_landed(1.0)
    _expect_vector(landing_probe._camera_kick, Vector2(5.0, 0.0),
        "landing neither adds to nor erases existing combat feedback")
    landing_probe.camera.free()
    landing_probe.combat_audio.free()
    landing_probe.free()

    # Re-selecting the already equipped pistol must never let key spam
    # reset fire cooldown / semi-auto edge state. A single unlocked weapon
    # is not a cycle target, but same-weapon ammo updates still reach the HUD.
    var selector = _make_player(world, Vector2(-250.0, 137.0))
    var weapon_updates: Array[Dictionary] = []
    selector.weapon_changed.connect(func(weapon_id: String, ammo_left: int) -> void:
        weapon_updates.append({"weapon": weapon_id, "ammo": ammo_left})
    )
    selector.fire_cooldown = 0.17
    selector._fire_was_pressed = true
    _expect(selector.select_weapon("pistol"), "re-seleccionar pistola sigue siendo válido")
    _expect(absf(selector.fire_cooldown - 0.17) <= EPSILON,
        "re-selección de la misma arma no reinicia cadencia")
    _expect(selector._fire_was_pressed,
        "re-selección no borra el flanco del gatillo semiautomático")
    _expect(weapon_updates.size() == 1 and
        weapon_updates[0]["weapon"] == "pistol" and
        int(weapon_updates[0]["ammo"]) == -1,
        "HUD recibe actualización sin recargar sprite de la pistola")
    _expect(not selector.cycle_weapon(1) and not selector.cycle_weapon(-1),
        "Q/E no hace falso cambio si solo está desbloqueada la pistola")
    _expect(weapon_updates.size() == 1 and
        absf(selector.fire_cooldown - 0.17) <= EPSILON,
        "Q/E sin alternativa no emite cambios ni acorta cooldown")
    # Simulate having picked a machinegun earlier. Recollecting machinegun
    # ammo while it is already equipped must update the HUD but not affect
    # a burst currently in progress.
    selector.weapon = "machinegun"
    selector.arsenal["machinegun"] = {"unlocked": true, "ammo": 5}
    selector.fire_cooldown = 0.06
    _expect(selector.grant_weapon("machinegun", 12),
        "pickup vuelve a suministrar munición del arma equipada")
    _expect(selector.current_ammo() == 17 and weapon_updates.size() == 2 and
        weapon_updates[1]["weapon"] == "machinegun" and
        int(weapon_updates[1]["ammo"]) == 17,
        "HUD refleja +12 munición al mismo arma sin cambiar loadout")
    _expect(absf(selector.fire_cooldown - 0.06) <= EPSILON,
        "pickup repetido no permite acortar ráfagas de la machinegun")
    var art_probe := WeaponArtProbe.new()
    selector.add_child(art_probe)
    selector._art = art_probe
    _expect(selector.select_weapon("pistol"), "cambio manual a pistola válido")
    _expect(absf(selector.fire_cooldown - 0.06) <= EPSILON,
        "cambiar de arma no cancela la recuperación del último tiro")
    _expect(art_probe.selected == "pistol", "el arma visual sigue al cambio real")
    _expect(selector.cycle_weapon(1) and selector.weapon == "machinegun",
        "Q/E cambia a la otra arma desbloqueada")
    _expect(absf(selector.fire_cooldown - 0.06) <= EPSILON,
        "alternar armas no permite disparar antes de la cadencia")
    _expect(selector.grant_weapon("shotgun", 2) and selector.weapon == "shotgun",
        "recoger otra arma conserva la selección automática")
    _expect(absf(selector.fire_cooldown - 0.06) <= EPSILON,
        "pickup de arma diferente conserva recuperación")
    # Exercise an actual final SMG shot through the real fire-input logic.
    selector.arsenal["machinegun"]["ammo"] = 1
    selector.select_weapon("machinegun")
    selector.fire_cooldown = 0.0
    var selector_touch := TouchControls.new()
    selector_touch._touch_enabled = true
    selector_touch._fire = true
    selector._touch_controls = selector_touch
    _expect(selector._update_fire_input(Vector2.RIGHT),
        "último disparo real de la machinegun")
    _expect(selector.weapon == "pistol" and int(selector.arsenal["machinegun"]["ammo"]) == 0,
        "último disparo agota munición y vuelve a pistola")
    _expect(absf(selector.fire_cooldown - float(selector.WEAPONS["machinegun"]["cadence"])) <= EPSILON,
        "fallback automático conserva recuperación del disparo real")
    selector._touch_controls = null
    selector_touch.free()
    selector.queue_free()

    # Godot must not turn touches on MOVE/JUMP/GR/PAUSE into ghost mouse
    # clicks. The engine input setting is per-device, so a real mouse can
    # still fire even when a tablet or convertible has touch controls.
    _expect(
        ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch") == false,
        "Godot no emula mouse izquierdo desde el tacto",
    )
    _expect(
        ProjectSettings.get_setting("input_devices/pointing/emulate_touch_from_mouse") == false,
        "Godot no convierte ratón real en toque de botón virtual",
    )
    var touch_probe := TouchControls.new()
    touch_probe._touch_enabled = true
    player._touch_controls = touch_probe
    touch_probe._fire = true
    _expect(player._fire_pressed(),
        "FIRE táctil mantiene entrada de disparo independiente")
    touch_probe._fire = false
    _expect(not player._fire_pressed(),
        "soltar FIRE táctil no deja el gatillo pulsado")
    player._touch_controls = null
    touch_probe.free()

    var standing_rect: Rect2 = player.combat_hitbox_rect()
    player.force_crouching(true)
    var crouched_rect: Rect2 = player.combat_hitbox_rect()
    _expect_vector(crouched_rect.size, Vector2(48.0, 48.0), "crouch usa hitbox 48x48 real")
    _expect(
        absf((standing_rect.position.y + standing_rect.size.y) - (crouched_rect.position.y + crouched_rect.size.y)) <= EPSILON,
        "crouch conserva la línea de pies",
    )

    var ceiling := _static_rect(world, "LowCeiling", Vector2(0.0, 105.0), Vector2(180.0, 20.0))
    await physics_frame
    _expect(not player.can_stand_probe(), "Matthias no puede levantarse dentro de un techo bajo")
    ceiling.queue_free()
    await physics_frame
    await physics_frame
    _expect(player.can_stand_probe(), "Matthias vuelve a poder levantarse al liberar el techo")

    _expect(
        float(player.DEATH_PAUSE_SECONDS) >= (8.0 / 12.0),
        "respawn espera a que terminen los 8 frames de die a 12 fps",
    )

    var aim_cases := [
        [Vector2(1.0, 0.0), Vector2.RIGHT, "derecha"],
        [Vector2(1.0, -1.0), Vector2(1.0, -1.0).normalized(), "diagonal superior derecha"],
        [Vector2(-1.0, -1.0), Vector2(-1.0, -1.0).normalized(), "diagonal superior izquierda"],
        [Vector2(-1.0, 0.0), Vector2.LEFT, "izquierda"],
        [Vector2(-1.0, 1.0), Vector2(-1.0, 1.0).normalized(), "diagonal inferior izquierda"],
        [Vector2(1.0, 1.0), Vector2(1.0, 1.0).normalized(), "diagonal inferior derecha"],
    ]
    for aim_case in aim_cases:
        _expect_vector(
            player.quantize_aim_probe(aim_case[0]),
            aim_case[1],
            "aim 8-way " + String(aim_case[2]),
        )
    _expect_vector(
        player.constrain_vertical_aim_probe(Vector2.UP, false),
        Vector2.UP,
        "vertical arriba se conserva en el aire",
    )
    _expect_vector(
        player.constrain_vertical_aim_probe(Vector2.DOWN, false),
        Vector2.DOWN,
        "vertical abajo se conserva en el aire",
    )
    _expect_vector(
        player.constrain_vertical_aim_probe(Vector2.UP, true),
        Vector2.UP,
        "arriba solo en suelo permite disparo vertical real",
    )
    _expect_vector(
        player.constrain_vertical_aim_probe(Vector2.DOWN, true),
        Vector2.RIGHT,
        "abajo en suelo queda horizontal para poder agacharse y disparar",
    )
    _expect_vector(
        player.constrain_vertical_aim_probe(Vector2(1.0, 1.0).normalized(), true),
        Vector2.RIGHT,
        "derecha + abajo en suelo conserva crouch-walk con disparo horizontal",
    )
    _expect_vector(
        player.constrain_vertical_aim_probe(Vector2(-1.0, 1.0).normalized(), true),
        Vector2.LEFT,
        "izquierda + abajo en suelo conserva crouch-walk con disparo horizontal",
    )
    player.facing = -1.0
    _expect_vector(
        player.constrain_vertical_aim_probe(Vector2.UP, true),
        Vector2.UP,
        "arriba solo en suelo es vertical aunque el facing sea izquierdo",
    )
    _expect_vector(
        player.constrain_vertical_aim_probe(Vector2.DOWN, true),
        Vector2.LEFT,
        "abajo en suelo respeta facing izquierdo sin abandonar crouch",
    )
    _expect_vector(player.quantize_aim_probe(Vector2.ZERO), Vector2.LEFT, "aim neutro conserva facing")

    # Drop-through probe: crouch+jump targets only the one-way support below
    # Matthias, leaves solid geometry alone, and gives him downward momentum.
    var drop_platform := _static_one_way_rect(
        world,
        "DropPlatform",
        Vector2(320.0, 130.0),
        Vector2(180.0, 24.0),
    )
    player.position = Vector2(320.0, 76.0)
    player.velocity = Vector2.ZERO
    await physics_frame
    _expect(player.try_drop_through_probe(), "drop-through reconoce la plataforma one-way bajo los pies")
    _expect(player.drop_through_body_probe() == drop_platform, "drop-through ignora sólo la plataforma actual")
    _expect(player.velocity.y > 0.0, "drop-through aplica impulso descendente")
    player.clear_drop_through_probe()
    _expect(player.drop_through_body_probe() == null, "drop-through retira la excepción tras finalizar")

    # Ledge-climb probe: shoulder sees the platform wall while the head ray is
    # clear, then the downward scan resolves a safe standing point on top.
    player.force_crouching(false)
    player.facing = 1.0
    player.position = Vector2(0.0, 132.0)
    _static_rect(world, "ClimbLedge", Vector2(70.0, 90.0), Vector2(80.0, 24.0))
    await physics_frame
    var ledge_target := player.find_ledge_climb_target_probe()
    _expect(not ledge_target.is_empty(), "ledge climb detecta una cornisa alcanzable")
    if not ledge_target.is_empty():
        var target: Vector2 = ledge_target["target"]
        _expect(absf(target.x - 64.0) <= 1.0, "ledge climb entra lo suficiente sobre la plataforma")
        _expect(absf(target.y - 35.0) <= 1.0, "ledge climb termina con los pies sobre la cara superior")
        _expect(player.respawn_position_is_clear_probe(target), "ledge climb sólo acepta un destino de pie libre")
        player.start_ledge_climb_probe(target)
        _expect(player.is_climbing_probe(), "el segundo toque puede iniciar el estado de escalada")

    # Reproduce the old checkpoint failure: y=137 intersects this platform.
    # Safe respawn must raycast its real top (118) and place the 84px standing
    # body above it, rather than restoring the fixed ground Y inside geometry.
    _static_rect(world, "RespawnPlatform", Vector2(200.0, 130.0), Vector2(120.0, 24.0))
    await physics_frame
    var blocked_checkpoint := Vector2(200.0, 137.0)
    _expect(
        not player.respawn_position_is_clear_probe(blocked_checkpoint),
        "el checkpoint legacy de prueba está realmente bloqueado",
    )
    var safe_respawn: Vector2 = player.find_safe_respawn_probe(blocked_checkpoint)
    _expect(absf(safe_respawn.x - 200.0) <= EPSILON, "respawn conserva X cuando el soporte es válido")
    _expect(absf(safe_respawn.y - 75.0) <= 0.1, "respawn se apoya sobre la cara superior real de la plataforma")
    _expect(player.respawn_position_is_clear_probe(safe_respawn), "respawn final queda libre de geometría")

    # Stage geometry probe: optional canopy/catwalk platforms may be crossed
    # from below while still supporting Matthias/enemies from above.
    var geometry_probe = MainRuntime.new()
    geometry_probe._map_geometry_root = Node2D.new()
    geometry_probe._add_stage_body(
        Rect2(0.0, 0.0, 160.0, 24.0),
        "OneWayProbe",
        true,
    )
    var one_way_shape := geometry_probe._map_geometry_root.get_node(
        "OneWayProbe/CollisionShape2D"
    ) as CollisionShape2D
    _expect(one_way_shape != null, "stage geometry crea collision shape para plataforma one-way")
    if one_way_shape != null:
        _expect(one_way_shape.one_way_collision, "plataforma one-way permite atravesarla desde abajo")
        _expect(one_way_shape.one_way_collision_margin >= 4.0, "plataforma one-way conserva margen estable")
    # Runtime geometry and projectile/LOS policy agree even for legacy maps
    # without one_way metadata. Obstacles and ground remain solid.
    geometry_probe._platforms.assign([Rect2(100, 400, 180, 24)])
    geometry_probe._obstacles.assign([Rect2(320, 390, 40, 100)])
    geometry_probe._floor_y = 610.0
    var through := Vector2(180, 410)
    _expect(not geometry_probe._point_hits_stage_geometry(through), "hostile shots pass catwalk")
    _expect(not geometry_probe._point_hits_player_projectile_geometry(through, false), "player rounds pass catwalk")
    _expect(not geometry_probe._point_hits_player_projectile_geometry(through, true), "player rockets pass catwalk")
    _expect(not geometry_probe._platform_blocks_line(Vector2(50, 410), Vector2(300, 410)), "catwalk does not hide target from enemy")
    _expect(geometry_probe._point_hits_stage_geometry(Vector2(340, 430)), "solid obstacle still blocks shots")
    _expect(geometry_probe._point_hits_stage_geometry(Vector2(180, 610)), "floor still blocks shots")
    _expect(geometry_probe._platform_blocks_line(Vector2(300, 430), Vector2(400, 430)), "solid obstacle still blocks LOS")
    geometry_probe._map_geometry_root.free()
    geometry_probe._map_geometry_root = null
    geometry_probe.free()

    # Traversal authoring probe: ladders expose only a tight climb zone and
    # authored pits physically split the canonical floor into safe segments.
    var traversal_host := Node2D.new()
    traversal_host.name = "TraversalHost"
    world.add_child(traversal_host)
    var traversal_geometry := Node2D.new()
    traversal_geometry.name = "StageGeometry"
    traversal_host.add_child(traversal_geometry)
    _static_rect(
        traversal_geometry,
        "Floor",
        Vector2(400.0, 220.0),
        Vector2(800.0, 40.0),
    )
    var traversal = TraversalManager.new()
    traversal_host.add_child(traversal)
    traversal.configure_stage({
        "theme": "night_front",
        "world": {"width": 800.0, "height": 240.0, "floor_y": 200.0},
        "ladders": [
            {"x": 300.0, "top_y": 80.0, "bottom_y": 200.0, "w": 30.0, "exit_dir": 1.0},
        ],
        "pits": [
            {"x": 420.0, "w": 120.0, "kind": "test_pit"},
        ],
    })
    var ladder_hit := traversal.ladder_for_player(Vector2(305.0, 130.0))
    _expect(not ladder_hit.is_empty(), "ladder zone reconoce a Matthias dentro del ancho y recorrido")
    _expect(
        traversal.ladder_for_player(Vector2(360.0, 130.0)).is_empty(),
        "ladder zone no captura movimiento lateral lejos de la escalera",
    )
    _expect(traversal.pit_below_x(470.0), "pit contract identifica suelo ausente dentro del hueco")
    _expect(not traversal.pit_below_x(390.0), "pit contract conserva suelo fuera del hueco")
    traversal._rebuild_floor_with_pits()
    _expect(
        traversal_geometry.get_node_or_null("Floor") == null,
        "pit rebuild retira la losa continua legacy",
    )
    var left_floor := traversal_geometry.get_node_or_null("FloorSegment_00") as StaticBody2D
    var right_floor := traversal_geometry.get_node_or_null("FloorSegment_01") as StaticBody2D
    _expect(left_floor != null and right_floor != null, "pit rebuild crea suelo a ambos lados del hueco")
    if left_floor != null and right_floor != null:
        var left_shape := left_floor.get_node("CollisionShape2D") as CollisionShape2D
        var right_shape := right_floor.get_node("CollisionShape2D") as CollisionShape2D
        _expect(absf(left_shape.shape.size.x - 420.0) <= EPSILON, "segmento izquierdo termina al borde del pozo")
        _expect(absf(right_shape.shape.size.x - 260.0) <= EPSILON, "segmento derecho empieza tras el pozo")
    # Utility AI probe: bounded intent selection must prefer traversal over
    # staring at blocked geometry, remember a target briefly, and preserve
    # deliberate arcade breathing room.
    _expect(
        EnemyUtilityAI.choose_intent({
            "target_known": true,
            "visible": false,
            "distance": 210.0,
            "standoff": 260.0,
            "vertical_gap": 0.0,
            "vertical_threshold": 64.0,
            "blocker_ahead": true,
            "pit_ahead": false,
            "ladder_route": false,
            "grenade_evade": 0.0,
            "role": "assaulter",
            "retreat_ratio": 0.64,
            "comfort_margin": 24.0,
            "advance_margin": 80.0,
        }) == EnemyUtilityAI.INTENT_TRAVERSE,
        "utility AI prefiere atravesar un obstáculo a quedarse mirando",
    )
    _expect(
        EnemyUtilityAI.choose_intent({
            "target_known": true,
            "visible": true,
            "distance": 265.0,
            "standoff": 260.0,
            "vertical_gap": 0.0,
            "vertical_threshold": 64.0,
            "blocker_ahead": false,
            "pit_ahead": false,
            "ladder_route": false,
            "grenade_evade": 0.0,
            "role": "support",
            "retreat_ratio": 0.64,
            "comfort_margin": 24.0,
            "advance_margin": 80.0,
        }) == EnemyUtilityAI.INTENT_SHOOT,
        "utility AI puede mantener una posición de tiro razonable",
    )
    _expect(
        EnemyUtilityAI.choose_intent({
            "target_known": true,
            "visible": true,
            "distance": 260.0,
            "standoff": 260.0,
            "vertical_gap": 0.0,
            "vertical_threshold": 64.0,
            "blocker_ahead": false,
            "pit_ahead": false,
            "ladder_route": false,
            "grenade_evade": -1.0,
            "role": "support",
            "retreat_ratio": 0.64,
            "comfort_margin": 24.0,
            "advance_margin": 80.0,
        }) == EnemyUtilityAI.INTENT_EVADE,
        "granada cercana interrumpe una intención normal con evasión urgente",
    )
    # Local danger must interrupt every archetype even without a known
    # player position or when traversal receives all its score bonuses.
    for archetype in ["pawn", "scout", "commando", "shield", "grenadier", "queen", "knight"]:
        for knows_target in [false, true]:
            for evade_direction in [-1.0, 1.0]:
                _expect(
                    EnemyUtilityAI.choose_intent({
                        "target_known": knows_target,
                        "visible": knows_target,
                        "distance": 260.0,
                        "standoff": 260.0,
                        "vertical_gap": 180.0,
                        "blocker_ahead": true,
                        "pit_ahead": true,
                        "ladder_route": true,
                        "grenade_evade": evade_direction,
                        "enemy_type": archetype,
                        "role": "assaulter",
                    }) == EnemyUtilityAI.INTENT_EVADE,
                    "peligro local interrumpe cualquier plan: " + archetype,
                )

    _expect(
        EnemyUtilityAI.choose_intent({
            "target_known": false,
            "visible": false,
            "distance": 999.0,
            "standoff": 260.0,
        }) == EnemyUtilityAI.INTENT_HOLD,
        "sin percepción ni memoria el enemigo no rastrea telepáticamente",
    )
    _expect(
        EnemyUtilityAI.choose_intent({
            "target_known": true,
            "visible": true,
            "distance": 265.0,
            "standoff": 260.0,
            "vertical_gap": 0.0,
            "vertical_threshold": 64.0,
            "blocker_ahead": false,
            "pit_ahead": false,
            "ladder_route": false,
            "grenade_evade": 0.0,
            "role": "support",
            "enemy_type": "pawn",
            "pressure_slot_available": false,
            "retreat_ratio": 0.64,
            "comfort_margin": 24.0,
            "advance_margin": 80.0,
        }) == EnemyUtilityAI.INTENT_HOLD,
        "support sin hueco de presión mantiene su carril en vez de sumarse al pelotón de tiro",
    )
    _expect(
        EnemyUtilityAI.choose_intent({
            "target_known": true,
            "visible": true,
            "distance": 265.0,
            "standoff": 260.0,
            "vertical_gap": 0.0,
            "vertical_threshold": 64.0,
            "blocker_ahead": false,
            "pit_ahead": false,
            "ladder_route": false,
            "grenade_evade": 0.0,
            "role": "assaulter",
            "enemy_type": "commando",
            "pressure_slot_available": false,
            "retreat_ratio": 0.64,
            "comfort_margin": 24.0,
            "advance_margin": 80.0,
        }) == EnemyUtilityAI.INTENT_ADVANCE,
        "assaulter sin hueco de presión reposiciona/avanza en vez de disparar a coro",
    )

    _expect(
        EnemyUtilityAI.decision_interval_for("scout", "assaulter")
            < EnemyUtilityAI.decision_interval_for("shield", "assaulter"),
        "scout reevalúa antes que shield sin cambiar de cerebro",
    )
    _expect(
        EnemyUtilityAI.commit_seconds_for("grenadier", EnemyUtilityAI.INTENT_SHOOT, "support")
            > EnemyUtilityAI.commit_seconds_for("commando", EnemyUtilityAI.INTENT_SHOOT, "assaulter"),
        "grenadier support mantiene una decisión de tiro más estable que commando",
    )
    _expect(
        absf(
            EnemyUtilityAI.commit_seconds_for("scout", EnemyUtilityAI.INTENT_EVADE, "assaulter")
                - 0.12
        ) <= EPSILON,
        "evasión urgente rompe el commitment aunque el arquetipo sea estable",
    )
    _expect(
        EnemyUtilityAI.commit_seconds_for("scout", EnemyUtilityAI.INTENT_TRAVERSE, "assaulter")
            >= 0.48,
        "traversal recibe commitment suficiente para no abortar una escalada/salto a mitad",
    )

    var scout_scores := EnemyUtilityAI.score_intents({
        "target_known": true,
        "visible": true,
        "distance": 430.0,
        "standoff": 260.0,
        "vertical_gap": 0.0,
        "vertical_threshold": 64.0,
        "blocker_ahead": false,
        "pit_ahead": false,
        "ladder_route": false,
        "grenade_evade": 0.0,
        "role": "assaulter",
        "enemy_type": "scout",
        "retreat_ratio": 0.64,
        "comfort_margin": 24.0,
        "advance_margin": 80.0,
    })
    var grenadier_scores := EnemyUtilityAI.score_intents({
        "target_known": true,
        "visible": true,
        "distance": 430.0,
        "standoff": 260.0,
        "vertical_gap": 0.0,
        "vertical_threshold": 64.0,
        "blocker_ahead": false,
        "pit_ahead": false,
        "ladder_route": false,
        "grenade_evade": 0.0,
        "role": "assaulter",
        "enemy_type": "grenadier",
        "retreat_ratio": 0.64,
        "comfort_margin": 24.0,
        "advance_margin": 80.0,
    })
    _expect(
        float(scout_scores[EnemyUtilityAI.INTENT_ADVANCE])
            > float(grenadier_scores[EnemyUtilityAI.INTENT_ADVANCE]),
        "scout puntúa avance por encima de grenadier sin duplicar su cerebro",
    )
    var commando_scores := EnemyUtilityAI.score_intents({
        "target_known": true,
        "visible": false,
        "distance": 240.0,
        "standoff": 260.0,
        "vertical_gap": 90.0,
        "vertical_threshold": 64.0,
        "blocker_ahead": false,
        "pit_ahead": false,
        "ladder_route": true,
        "grenade_evade": 0.0,
        "role": "assaulter",
        "enemy_type": "commando",
        "retreat_ratio": 0.64,
        "comfort_margin": 24.0,
        "advance_margin": 80.0,
    })
    var pawn_scores := EnemyUtilityAI.score_intents({
        "target_known": true,
        "visible": false,
        "distance": 240.0,
        "standoff": 260.0,
        "vertical_gap": 90.0,
        "vertical_threshold": 64.0,
        "blocker_ahead": false,
        "pit_ahead": false,
        "ladder_route": true,
        "grenade_evade": 0.0,
        "role": "assaulter",
        "enemy_type": "pawn",
        "retreat_ratio": 0.64,
        "comfort_margin": 24.0,
        "advance_margin": 80.0,
    })
    _expect(
        float(commando_scores[EnemyUtilityAI.INTENT_TRAVERSE])
            > float(pawn_scores[EnemyUtilityAI.INTENT_TRAVERSE]),
        "commando favorece traversal más que pawn sobre la misma policy",
    )

    # Decision ticks cannot cut an action short; emergency evasion can.
    _expect(not EnemyUtilityAI.should_replan(0.0, 0.25, true, false), "decision tick preserves committed intent")
    _expect(EnemyUtilityAI.should_replan(0.0, 0.0, true, false), "expired commitment permits reevaluation")
    _expect(EnemyUtilityAI.should_replan(0.2, 0.4, true, true), "urgent hazard interrupts commitment")
    _expect(EnemyUtilityAI.should_replan(0.2, 0.4, false, false), "expired target memory interrupts commitment")
    for offset in [-10.0, 0.0, 10.0]:
        _expect(is_zero_approx(EnemyUtilityAI.direction_to_target(float(offset))), "close target does not flip movement")
    _expect(EnemyUtilityAI.direction_to_target(-30.0) == -1.0, "target outside deadband to left")
    _expect(EnemyUtilityAI.direction_to_target(30.0) == 1.0, "target outside deadband to right")

    # Rank is stable across movement, weapon and archetype changes.
    var recruit := {"id": "base-pawn-0", "type": "pawn", "spawn_x": 160.0, "x": 160.0, "weapon": "pistol"}
    var elite := {"id": "base-pawn-12", "type": "pawn", "spawn_x": 4600.0, "x": 4600.0, "weapon": "pistol"}
    _expect(EnemySkill.rank_name(EnemySkill.rank_index(recruit, 110.0, 5050.0)) == "raso", "opening rank is recruit")
    _expect(EnemySkill.rank_name(EnemySkill.rank_index(elite, 110.0, 5050.0)) == "elite", "late experienced pawn can be elite")
    var veteran := elite.duplicate(true)
    veteran["id"] = "base-pawn-13"
    _expect(EnemySkill.rank_name(EnemySkill.rank_index(veteran, 110.0, 5050.0)) == "veterano", "late roster retains mixed ranks")
    elite["x"] = 200.0
    elite["weapon"] = "machinegun"
    elite["type"] = "scout"
    _expect(EnemySkill.rank_index(elite, 110.0, 5050.0) == 4, "rank independent of position, weapon and archetype")
    for rank in range(1, 5):
        _expect(EnemySkill.memory_seconds(rank, 1.6) > EnemySkill.memory_seconds(rank - 1, 1.6), "experienced units retain contact longer")
    _expect(EnemySkill.ladder_cost(0, 100.0, 0.0, 500.0) < EnemySkill.ladder_cost(0, 180.0, 0.0, 80.0), "recruit favors nearby ladder")
    _expect(EnemySkill.ladder_cost(4, 100.0, 0.0, 500.0) > EnemySkill.ladder_cost(4, 180.0, 0.0, 80.0), "elite weighs tactical exit near last contact")

    # Enemy traversal probe: mobile enemies should read authored geometry
    # instead of freezing below platforms or phasing through crates/pits.
    var enemy_probe = MainRuntime.new()
    enemy_probe._floor_y = 610.0
    enemy_probe._world_size = Vector2(1280.0, 720.0)
    var enemy_probe_obstacles: Array[Rect2] = [Rect2(200.0, 550.0, 60.0, 60.0)]
    var enemy_probe_platforms: Array[Rect2] = [Rect2(420.0, 520.0, 190.0, 24.0)]
    enemy_probe._obstacles = enemy_probe_obstacles
    enemy_probe._platforms = enemy_probe_platforms
    enemy_probe._stage_manifest = {
        "ladders": [
            {"x": 320.0, "top_y": 456.0, "bottom_y": 610.0, "w": 30.0, "exit_dir": 1.0},
        ],
        "pits": [
            {"x": 700.0, "w": 180.0, "kind": "test_pit"},
        ],
    }
    var pursuit_target := Node2D.new()
    pursuit_target.name = "EnemyTraversalTarget"
    pursuit_target.position = Vector2(340.0, 568.0)
    enemy_probe.add_child(pursuit_target)
    enemy_probe.player = pursuit_target

    enemy_probe._enemy_suppression_remaining = 0.5
    enemy_probe._enemy_suppression_origin_x = 400.0
    _expect(
        enemy_probe._enemy_under_local_suppression({"role": "assaulter", "x": 900.0}),
        "supresión coordina assaulter cercano al support",
    )
    _expect(
        not enemy_probe._enemy_under_local_suppression({"role": "assaulter", "x": 1200.0}),
        "supresión no empuja assaulter remoto fuera del radio local",
    )
    _expect(
        not enemy_probe._enemy_under_local_suppression({"role": "support", "x": 500.0}),
        "support no consume el bonus de avance reservado a assaulters",
    )
    enemy_probe._enemy_suppression_remaining = 0.0
    enemy_probe._enemy_suppression_origin_x = -INF
    # These traces start in active combat, after the opening truce.
    enemy_probe._hostile_grace_remaining = 0.0

    enemy_probe.enemies.clear()
    enemy_probe.enemies.append({
        "id": "pressure-a",
        "type": "pawn",
        "x": 300.0,
        "hp": 34,
        "alerted": true,
        "ai_visible": true,
        "ai_intent": EnemyUtilityAI.INTENT_SHOOT,
    })
    enemy_probe.enemies.append({
        "id": "pressure-b",
        "type": "commando",
        "x": 360.0,
        "hp": 78,
        "alerted": true,
        "ai_visible": true,
        "ai_intent": EnemyUtilityAI.INTENT_SHOOT,
    })
    enemy_probe.enemies.append({
        "id": "pressure-c",
        "type": "scout",
        "x": 420.0,
        "hp": 46,
        "alerted": true,
        "ai_visible": true,
        "ai_intent": EnemyUtilityAI.INTENT_ADVANCE,
    })
    _expect(
        enemy_probe._enemy_pressure_shooter_count() == enemy_probe.MAX_ENEMY_PRESSURE_SHOOTERS,
        "pressure budget cuenta sólo tiradores móviles visibles comprometidos",
    )
    _expect(
        not enemy_probe._enemy_pressure_slot_available(enemy_probe.enemies[2]),
        "tercer móvil visible no recibe otro slot de tiro cuando el budget está lleno",
    )
    _expect(
        enemy_probe._enemy_pressure_slot_available(enemy_probe.enemies[0]),
        "un tirador ya comprometido puede conservar su propio slot al reevaluar",
    )
    enemy_probe.enemies.clear()

    # Hearing probe: noise should carry its source position into short memory,
    # not merely flip alerted=true and not reveal Matthias' later hidden X.
    pursuit_target.position = Vector2(340.0, 568.0)
    enemy_probe.enemies.clear()
    enemy_probe.enemies.append({
        "id": "heard-pawn",
        "type": "pawn",
        "x": 700.0,
        "spawn_x": 700.0,
        "y": 610.0,
        "hp": 34,
        "alerted": false,
        "reaction": 0.0,
        "idle_pose": "",
        "ai_memory_remaining": 0.0,
    })
    enemy_probe._alert_enemies(600.0, 900.0)
    var heard_enemy: Dictionary = enemy_probe.enemies[0]
    _expect(bool(heard_enemy["alerted"]), "ruido alerta al enemigo dentro del radio")
    _expect(
        absf(float(heard_enemy["ai_last_target_x"]) - 600.0) <= EPSILON,
        "memoria auditiva apunta al origen del ruido y no a la X real de Matthias",
    )

    # Alarm propagation shares last-known intel. An ally must not receive the
    # player's current hidden position just because another enemy raised alarm.
    enemy_probe.enemies.clear()
    enemy_probe.enemies.append({
        "id": "alarm-source",
        "type": "rook",
        "x": 700.0,
        "spawn_x": 700.0,
        "y": 610.0,
        "hp": 112,
        "alerted": true,
        "reaction": 0.0,
        "idle_pose": "guard",
        "ai_memory_remaining": 0.8,
        "ai_last_target_x": 590.0,
        "ai_last_target_foot_y": 610.0,
    })
    enemy_probe.enemies.append({
        "id": "alarm-ally",
        "type": "pawn",
        "x": 760.0,
        "spawn_x": 760.0,
        "y": 610.0,
        "hp": 34,
        "alerted": false,
        "reaction": 0.0,
        "idle_pose": "",
        "ai_memory_remaining": 0.0,
    })
    pursuit_target.position = Vector2(1000.0, 568.0)
    enemy_probe._raise_enemy_alarm(0, 200.0)
    var alarm_ally: Dictionary = enemy_probe.enemies[1]
    _expect(
        absf(float(alarm_ally["ai_last_target_x"]) - 590.0) <= EPSILON,
        "alarma comparte la última posición conocida sin telepatía de escuadra",
    )
    enemy_probe.enemies.clear()
    pursuit_target.position = Vector2(340.0, 568.0)

    # Low-cover ballistics probe: a standing-height normal round may skim the
    # top of a small crate, while low shots and explosives still hit geometry.
    _expect(
        not enemy_probe._point_hits_player_projectile_geometry(Vector2(220.0, 560.0), false),
        "disparo alto normal pasa por la franja superior de cobertura baja",
    )
    _expect(
        enemy_probe._point_hits_player_projectile_geometry(Vector2(220.0, 585.0), false),
        "disparo bajo normal sigue chocando con la caja",
    )
    _expect(
        enemy_probe._point_hits_player_projectile_geometry(Vector2(220.0, 560.0), true),
        "explosivo sigue impactando cobertura baja",
    )

    var crate_enemy := {
        "type": "pawn",
        "x": 145.0,
        "spawn_x": 145.0,
        "y": 610.0,
        "vy": 0.0,
        "on_ground": true,
        "traversal_mode": "ground",
        "air_direction": 0.0,
        "air_speed_scale": 1.0,
        "hp": 34,
    }
    _expect(
        enemy_probe._enemy_try_auto_jump(crate_enemy, 1.0),
        "enemigo móvil salta una caja/plataforma baja que corta su avance",
    )
    _expect(float(crate_enemy["vy"]) < 0.0, "salto enemigo aplica velocidad vertical ascendente")
    _expect(not bool(crate_enemy["on_ground"]), "salto enemigo abandona estado de suelo")

    # Short-memory probe: acquire a visible target, then hide it behind the
    # crate. The AI must continue toward the remembered point rather than
    # snapping to Matthias' new hidden location.
    pursuit_target.position = Vector2(165.0, 568.0)
    var memory_enemy := {
        "type": "pawn",
        "x": 145.0,
        "spawn_x": 145.0,
        "y": 610.0,
        "vy": 0.0,
        "on_ground": true,
        "traversal_mode": "ground",
        "air_direction": 0.0,
        "air_speed_scale": 1.0,
        "alerted": true,
        "role": "assaulter",
        "ai_intent": EnemyUtilityAI.INTENT_HOLD,
        "ai_decision_timer": 0.0,
        "ai_commit_remaining": 0.0,
        "ai_memory_remaining": 0.0,
        "ai_last_target_x": 145.0,
        "ai_last_target_foot_y": 610.0,
        "hp": 34,
    }
    var memory_stats: Dictionary = enemy_probe.ENEMY_TYPES["pawn"]
    enemy_probe._update_enemy_ai_plan(memory_enemy, memory_stats, 270.0, 0.05)
    _expect(bool(memory_enemy["ai_visible"]), "utility AI adquiere a Matthias con LOS real")
    var remembered_x := float(memory_enemy["ai_target_x"])
    pursuit_target.position = Vector2(340.0, 568.0)
    enemy_probe._update_enemy_ai_plan(memory_enemy, memory_stats, 270.0, 0.10)
    _expect(not bool(memory_enemy["ai_visible"]), "utility AI detecta pérdida real de LOS tras la caja")
    _expect(
        absf(float(memory_enemy["ai_target_x"]) - remembered_x) <= EPSILON,
        "memoria corta conserva la última posición vista en vez de hacer tracking oculto",
    )
    _expect(
        float(memory_enemy["ai_memory_remaining"]) > 0.0,
        "memoria corta sigue viva durante su ventana acotada",
    )

    var blocked_enemy := {
        "type": "pawn",
        "x": 145.0,
        "spawn_x": 145.0,
        "y": 610.0,
        "vy": 0.0,
        "on_ground": true,
        "traversal_mode": "ground",
        "air_direction": 0.0,
        "air_speed_scale": 1.0,
        "alerted": true,
        "hp": 34,
    }
    var blocked_stats: Dictionary = enemy_probe.ENEMY_TYPES["pawn"]
    var blocked_distance_x := pursuit_target.global_position.x - float(blocked_enemy["x"])
    var blocked_standoff := enemy_probe._enemy_weapon_standoff(blocked_enemy, blocked_stats)
    var blocked_speed := enemy_probe._update_soldier_movement(
        blocked_enemy,
        blocked_stats,
        blocked_standoff,
        blocked_distance_x,
        absf(blocked_distance_x),
        1.0 / 60.0,
    )
    _expect(blocked_speed > 0.0, "LOS bloqueada no convierte al soldado en tancredo")
    _expect(float(blocked_enemy["vy"]) < 0.0, "soldado con LOS bloqueada salta la caja al avanzar")

    var pursuit_bounds := enemy_probe._enemy_horizontal_bounds(
        {"x": 900.0, "spawn_x": 145.0, "alerted": true},
        enemy_probe.SOLDIER_ROAM_LIMIT,
    )
    _expect(
        pursuit_bounds.x <= EPSILON and absf(pursuit_bounds.y - 1280.0) <= EPSILON,
        "enemigo alertado deja atrás el leash de spawn y puede perseguir por el escenario",
    )

    var ladder_enemy := {
        "type": "commando",
        "x": 250.0,
        "spawn_x": 250.0,
        "y": 610.0,
        "vy": 0.0,
        "on_ground": true,
        "traversal_mode": "ground",
    }
    var committed_climber := ladder_enemy.duplicate(true)
    committed_climber["traversal_mode"] = "ladder"
    committed_climber["traversal_ladder"] = {"x": 320.0, "_target_y": 456.0, "_ascending": true}
    committed_climber["x"] = 320.0
    committed_climber["on_ground"] = false
    committed_climber["ai_intent"] = EnemyUtilityAI.INTENT_SHOOT
    var climber_stats: Dictionary = enemy_probe.ENEMY_TYPES["commando"]
    enemy_probe._update_soldier_movement(committed_climber, climber_stats, 270.0, 20.0, 20.0, 0.1)
    _expect(float(committed_climber["y"]) < 610.0, "started climb continues even when intent changes")
    var committed_jumper := ladder_enemy.duplicate(true)
    committed_jumper["traversal_mode"] = "jump"
    committed_jumper["on_ground"] = false
    committed_jumper["air_direction"] = 1.0
    committed_jumper["air_speed_scale"] = 1.3
    committed_jumper["ai_intent"] = EnemyUtilityAI.INTENT_HOLD
    enemy_probe._update_soldier_movement(committed_jumper, climber_stats, 270.0, -20.0, 20.0, 0.1)
    _expect(float(committed_jumper["x"]) > 250.0, "committed jump retains horizontal travel during hold")

    for tick in range(90):
        if String(committed_climber["traversal_mode"]) != "ladder":
            break
        committed_climber["ai_intent"] = EnemyUtilityAI.INTENT_HOLD if tick % 2 == 0 else EnemyUtilityAI.INTENT_SHOOT
        enemy_probe._update_soldier_movement(committed_climber, climber_stats, 270.0, 20.0, 20.0, 1.0 / 60.0)
    _expect(String(committed_climber["traversal_mode"]) == "ground", "climber completes ladder despite changing intentions")
    _expect(absf(float(committed_climber["y"]) - 456.0) <= EPSILON, "climber reaches authored landing height")

    # Real route selector chooses between equal-height authored ladders
    # based on rank and remembered target, not on the hidden player's X.
    var original_ladders: Array = enemy_probe._stage_manifest["ladders"].duplicate(true)
    enemy_probe._stage_manifest["ladders"] = [
        {"x": 150.0, "top_y": 456.0, "bottom_y": 610.0, "w": 30.0, "exit_dir": 1.0},
        {"x": 500.0, "top_y": 456.0, "bottom_y": 610.0, "w": 30.0, "exit_dir": 1.0},
    ]
    var rank_probe := ladder_enemy.duplicate(true)
    rank_probe["id"] = "base-commando-0"
    rank_probe["spawn_x"] = 160.0
    rank_probe["ai_target_x"] = 580.0
    var recruit_route: Dictionary = enemy_probe._enemy_route_ladder_toward(rank_probe, 456.0)
    _expect(float(recruit_route.get("x", -1.0)) == 150.0, "recruit selects nearest useful ladder")
    rank_probe["spawn_x"] = 4600.0
    var elite_route: Dictionary = enemy_probe._enemy_route_ladder_toward(rank_probe, 456.0)
    _expect(float(elite_route.get("x", -1.0)) == 500.0, "elite selects useful exit toward last-known target")
    # Even an elite cannot rank a ladder which makes no vertical progress.
    enemy_probe._stage_manifest["ladders"] = [
        {"x": 500.0, "top_y": 300.0, "bottom_y": 610.0, "w": 30.0, "exit_dir": 1.0},
    ]
    _expect(enemy_probe._enemy_route_ladder_toward(rank_probe, 520.0).is_empty(),
        "rank cannot bypass the net vertical progress gate")
    enemy_probe._stage_manifest["ladders"] = original_ladders

    var route_ladder := enemy_probe._enemy_route_ladder_toward(ladder_enemy, 456.0)
    _expect(not route_ladder.is_empty(), "enemigo móvil encuentra escalera que conecta su nivel con Matthias")
    if not route_ladder.is_empty():
        _expect(absf(float(route_ladder["x"]) - 320.0) <= EPSILON, "routing enemigo conserva la escalera authored")

    var far_ladder_enemy := {
        "type": "commando",
        "x": 1200.0,
        "spawn_x": 1200.0,
        "y": 610.0,
        "vy": 0.0,
        "on_ground": true,
        "traversal_mode": "ground",
    }
    var far_route_ladder := enemy_probe._enemy_route_ladder_toward(far_ladder_enemy, 456.0)
    _expect(
        not far_route_ladder.is_empty(),
        "enemigo busca una escalera útil aunque no esté pegada a su spawn",
    )

    var pit_enemy := {
        "type": "scout",
        "x": 640.0,
        "spawn_x": 640.0,
        "y": 610.0,
        "vy": 0.0,
        "on_ground": true,
        "traversal_mode": "ground",
        "air_direction": 0.0,
        "air_speed_scale": 1.0,
        "hp": 46,
    }
    _expect(not enemy_probe._enemy_pit_ahead(pit_enemy, 1.0).is_empty(), "enemigo detecta un hueco antes de pisarlo")
    _expect(enemy_probe._enemy_try_auto_jump(pit_enemy, 1.0), "enemigo salta el hueco en vez de quedarse clavado")
    _expect(
        float(pit_enemy["air_speed_scale"]) >= enemy_probe.ENEMY_TRAVERSAL_PIT_AIR_SPEED_SCALE,
        "salto de hueco conserva impulso arcade suficiente",
    )
    var shield_enemy := {
        "type": "shield",
        "x": 640.0,
        "spawn_x": 640.0,
        "y": 610.0,
        "vy": 0.0,
        "on_ground": true,
        "traversal_mode": "ground",
        "air_direction": 0.0,
        "air_speed_scale": 1.0,
        "hp": 168,
    }
    _expect(enemy_probe._enemy_try_auto_jump(shield_enemy, 1.0), "shield lento también inicia salto de hueco")
    _expect(
        32.0 * float(shield_enemy["air_speed_scale"]) >= enemy_probe.ENEMY_TRAVERSAL_PIT_MIN_AIR_SPEED,
        "shield lento recibe velocidad horizontal mínima para cruzar el hueco",
    )

    var landing_y := enemy_probe._enemy_landing_y(230.0, 530.0, 570.0)
    _expect(absf(landing_y - 550.0) <= EPSILON, "enemigo puede aterrizar/trepar sobre una caja")
    _expect(not enemy_probe._enemy_pit_below_x(650.0), "suelo normal sigue siendo soporte enemigo")
    _expect(enemy_probe._enemy_pit_below_x(760.0), "hueco authored elimina soporte enemigo")
    # Six seconds of real AI planning + soldier movement on an unobstructed
    # floor segment. A stationary nearby target should cause one deliberate
    # retreat, then a stop, never repetitive advance/backpedal oscillation.
    pursuit_target.position = Vector2(1000.0, 568.0)
    var steady_enemy := {
        "id": "temporal-pawn", "type": "pawn", "role": "assaulter",
        "x": 1040.0, "spawn_x": 1040.0, "y": 610.0,
        "vy": 0.0, "on_ground": true, "traversal_mode": "ground",
        "air_direction": 0.0, "air_speed_scale": 1.0, "alerted": true,
        "hp": 34, "ai_intent": EnemyUtilityAI.INTENT_HOLD,
        "ai_decision_timer": 0.0, "ai_commit_remaining": 0.0,
        "ai_memory_remaining": 0.0
    }
    var retreat_stats: Dictionary = enemy_probe.ENEMY_TYPES["pawn"]
    var previous_direction := 0.0
    var direction_reversals := 0
    var moving_ticks := 0
    for tick in range(360):
        var before_x := float(steady_enemy["x"])
        var dx := 1000.0 - before_x
        enemy_probe._update_enemy_ai_plan(steady_enemy, retreat_stats, 270.0, 1.0 / 60.0)
        enemy_probe._update_soldier_movement(steady_enemy, retreat_stats, 270.0, dx, absf(dx), 1.0 / 60.0)
        enemy_probe._update_enemy_vertical(steady_enemy, 1.0 / 60.0)
        var displacement := float(steady_enemy["x"]) - before_x
        if absf(displacement) > EPSILON:
            var direction := signf(displacement)
            if not is_zero_approx(previous_direction) and direction != previous_direction:
                direction_reversals += 1
            previous_direction = direction
            moving_ticks += 1
    _expect(float(steady_enemy["x"]) > 1140.0, "nearby enemy deliberately retreats to useful distance")
    _expect(float(steady_enemy["x"]) < 1210.0, "enemy stops retreating in comfortable band")
    _expect(moving_ticks > 0 and moving_ticks < 330, "enemy moves then settles rather than freezing or running indefinitely")
    _expect(direction_reversals == 0, "stationary target produces zero horizontal reversals over 360 physics ticks")
    print("ENEMY_TEMPORAL_TRACE ticks=360 reversals=%d moving=%d final_x=%.2f" % [direction_reversals, moving_ticks, float(steady_enemy["x"])])

    # Exercise the actual _update_enemies loop with three archetypes and
    # their visual adapters, not just isolated planner/movement helpers.
    # A stationary target should yield one deliberate movement phase per
    # soldier, stable facing and no repeated idle/run animation toggling.
    var group_target := PlayerProbe.new()
    group_target.position = Vector2(1000.0, 568.0)
    enemy_probe.add_child(group_target)
    enemy_probe.player = group_target
    enemy_probe._world_size = Vector2(1800.0, 720.0)
    enemy_probe._obstacles.clear()
    enemy_probe._platforms.clear()
    enemy_probe._stage_manifest = {"ladders": [], "pits": []}
    enemy_probe._enemy_suppression_remaining = 0.0
    enemy_probe._enemy_suppression_origin_x = -INF
    # These traces start in active combat, after the opening truce.
    enemy_probe._hostile_grace_remaining = 0.0
    enemy_probe.enemies.clear()
    enemy_probe.enemy_visuals.clear()

    # A proximity alert behind solid cover must not invent a contact.
    # The real visual adapter must face heard/seen intel, not live hidden X.
    group_target.position = Vector2(700.0, 568.0)
    enemy_probe._obstacles.append(Rect2(800.0, 400.0, 50.0, 210.0))
    var perception_enemy := {
        "id": "perception-pawn", "type": "pawn", "role": "assaulter",
        "x": 900.0, "spawn_x": 900.0, "y": 610.0,
        "hp": 34, "max_hp": 34, "alerted": false, "reaction": 0.0,
        "ai_memory_remaining": 0.0, "ai_visible": false,
        "ai_last_target_x": 900.0, "ai_last_target_foot_y": 610.0,
    }
    var perception_stats: Dictionary = enemy_probe.ENEMY_TYPES["pawn"]
    _expect(not enemy_probe._enemy_has_line_of_sight(perception_enemy, perception_stats),
        "perception probe starts behind solid cover")
    _expect(enemy_probe._enemy_engaged(perception_enemy, 200.0), "nearby threat wakes the soldier")
    _expect(float(perception_enemy["ai_memory_remaining"]) == 0.0
        and float(perception_enemy["ai_last_target_x"]) == 900.0,
        "proximity without LOS does not invent hidden target coordinates")
    var perception_visual := EnemyVisualProbe.new()
    enemy_probe.add_child(perception_visual)
    enemy_probe.enemy_visuals["perception-pawn"] = perception_visual
    enemy_probe._sync_enemy_visual(perception_enemy, 0.0)
    _expect(perception_visual._facing_sign == 1.0, "unknown contact preserves facing")
    enemy_probe.enemies.append(perception_enemy)
    enemy_probe._alert_enemies(1100.0, 600.0)
    enemy_probe._sync_enemy_visual(perception_enemy, 0.0)
    _expect(float(perception_enemy["ai_last_target_x"]) == 1100.0
        and perception_visual._facing_sign == 1.0, "orientation follows heard contact, not hidden player")
    enemy_probe._obstacles.clear()
    enemy_probe._update_enemy_ai_plan(perception_enemy, perception_stats, 270.0, 0.05)
    enemy_probe._sync_enemy_visual(perception_enemy, 0.0)
    _expect(bool(perception_enemy["ai_visible"]) and perception_visual._facing_sign == -1.0,
        "visible reacquisition turns soldier toward actual contact")
    group_target.position = Vector2(1100.0, 568.0)
    enemy_probe._obstacles.append(Rect2(950.0, 400.0, 50.0, 210.0))
    enemy_probe._update_enemy_ai_plan(perception_enemy, perception_stats, 270.0, 10.0)
    enemy_probe._sync_enemy_visual(perception_enemy, 0.0)
    _expect(not bool(perception_enemy["ai_visible"]) and float(perception_enemy["ai_memory_remaining"]) == 0.0
        and perception_visual._facing_sign == -1.0 and perception_visual.facing_changes == 1,
        "expired contact does not cause a second flip toward hidden player")
    enemy_probe._obstacles.clear()
    enemy_probe.enemies.clear()
    enemy_probe.enemy_visuals.clear()
    perception_visual.free()
    group_target.position = Vector2(1000.0, 568.0)

    var group_specs := [
        {"id": "group-near-left", "type": "pawn", "x": 940.0},
        {"id": "group-near-right", "type": "commando", "x": 1060.0},
        {"id": "group-approach", "type": "scout", "x": 1450.0},
    ]
    var group_visuals := {}
    var group_last_x := {}
    var group_last_direction := {}
    var group_reversals := {}
    var group_intent := {}
    var group_intent_changes := {}
    var group_moving_ticks := {}
    for spec in group_specs:
        var group_id := String(spec["id"])
        enemy_probe.enemies.append({
            "id": group_id, "type": String(spec["type"]), "role": "assaulter",
            "x": float(spec["x"]), "spawn_x": float(spec["x"]), "y": 610.0,
            "vy": 0.0, "on_ground": true, "traversal_mode": "ground",
            "air_direction": 0.0, "air_speed_scale": 1.0,
            "alerted": true, "reaction": 0.0, "hp": 60, "max_hp": 60,
            "weapon": "pistol", "cooldown": 999.0,
            "ai_intent": EnemyUtilityAI.INTENT_HOLD,
            "ai_decision_timer": 0.0, "ai_commit_remaining": 0.0,
            "ai_memory_remaining": 0.0,
        })
        var visual := EnemyVisualProbe.new()
        # Seed the already-established target-facing direction so the trace
        # counts real mid-combat flips, not the initial visual construction.
        visual._facing_sign = -1.0 if float(spec["x"]) > group_target.global_position.x else 1.0
        enemy_probe.add_child(visual)
        group_visuals[group_id] = visual
        enemy_probe.enemy_visuals[group_id] = visual
        group_last_x[group_id] = float(spec["x"])
        group_last_direction[group_id] = 0.0
        group_reversals[group_id] = 0
        group_intent[group_id] = EnemyUtilityAI.INTENT_HOLD
        group_intent_changes[group_id] = 0
        group_moving_ticks[group_id] = 0

    for tick in range(360):
        enemy_probe._update_enemies(1.0 / 60.0)
        for enemy in enemy_probe.enemies:
            var group_id := String(enemy["id"])
            var current_x := float(enemy["x"])
            var displacement := current_x - float(group_last_x[group_id])
            if absf(displacement) > EPSILON:
                var direction := signf(displacement)
                if not is_zero_approx(float(group_last_direction[group_id])) and direction != float(group_last_direction[group_id]):
                    group_reversals[group_id] = int(group_reversals[group_id]) + 1
                group_last_direction[group_id] = direction
                group_moving_ticks[group_id] = int(group_moving_ticks[group_id]) + 1
            group_last_x[group_id] = current_x
            var intent := String(enemy.get("ai_intent", ""))
            if intent != String(group_intent[group_id]):
                group_intent_changes[group_id] = int(group_intent_changes[group_id]) + 1
                group_intent[group_id] = intent

    var total_group_moving_ticks := 0
    for group_id in group_visuals:
        var visual: EnemyVisualProbe = group_visuals[group_id]
        total_group_moving_ticks += int(group_moving_ticks[group_id])
        _expect(int(group_reversals[group_id]) == 0,
            group_id + " never reverses direction against a stationary target")
        _expect(int(group_intent_changes[group_id]) <= 2,
            group_id + " does not flap between tactical intents")
        _expect(visual.moving_transitions <= 2,
            group_id + " visual does not flicker between idle and run")
        _expect(visual.facing_changes == 0,
            group_id + " facing remains stable while retreating or advancing")
    _expect(total_group_moving_ticks > 0,
        "full enemy update loop moves the group before settling")
    print("ENEMY_GROUP_TRACE ticks=360 reversals=%s intent_changes=%s visual_transitions=%s moving_ticks=%s" % [
        str(group_reversals), str(group_intent_changes),
        str(group_visuals.values().map(func(v): return v.moving_transitions)),
        str(group_moving_ticks),
    ])

    # The former knight-only chase path ignored a retreat or shoot intent.
    # Run the real full enemy loop on both sides of Matthias for six seconds.
    # Assert useful retreat distance, stable facing and no repeat leap.
    for side in [-1.0, 1.0]:
        enemy_probe.enemies.clear()
        enemy_probe.enemy_visuals.clear()
        var knight := enemy_probe._enemy_from_spawn(
            {"type": "knight", "x": 1000.0 + side * 40.0, "y": 610.0},
            0, "knight-retreat")
        knight["weapon"] = "pistol"
        knight["role"] = "assaulter"
        knight["alerted"] = true
        knight["reaction"] = 0.0
        knight["cooldown"] = 999.0
        knight["leap_cooldown"] = 0.0
        enemy_probe.enemies.append(knight)
        var knight_visual := EnemyVisualProbe.new()
        knight_visual._facing_sign = -side
        enemy_probe.add_child(knight_visual)
        enemy_probe.enemy_visuals[knight["id"]] = knight_visual
        var reversals := 0
        var last_x := float(knight["x"])
        var last_direction := 0.0
        var knight_moving_ticks := 0
        var airborne_ticks := 0
        for tick in range(360):
            enemy_probe._update_enemies(1.0 / 60.0)
            var current_x := float(knight["x"])
            var displacement := current_x - last_x
            if absf(displacement) > EPSILON:
                var movement_direction := signf(displacement)
                if not is_zero_approx(last_direction) and movement_direction != last_direction:
                    reversals += 1
                last_direction = movement_direction
                knight_moving_ticks += 1
            last_x = current_x
            if not bool(knight["on_ground"]):
                airborne_ticks += 1
        var final_gap := absf(float(knight["x"]) - 1000.0)
        _expect(final_gap >= 144.0 and final_gap <= 180.0,
            "knight retreats into useful firing band on side %s" % side)
        _expect(knight_moving_ticks > 0 and knight_moving_ticks < 330 and reversals == 0,
            "knight moves once then settles without reversing")
        _expect(airborne_ticks == 0 and knight_visual.facing_changes == 0 and knight_visual.moving_transitions <= 2,
            "knight neither hops nor flips at point-blank range")
        print("ENEMY_KNIGHT_TRACE side=%s gap=%.2f reversals=%d moving=%d airborne=%d" % [
            side, final_gap, reversals, knight_moving_ticks, airborne_ticks])
        knight_visual.free()

    # Retain legacy type IDs and tolerate the obsolete cooldown on restored
    # enemies. No combat leap should occur on clear terrain, even when it
    # would have been eligible under the old special-move rule.
    var assault_soldier := enemy_probe._enemy_from_spawn(
        {"type": "knight", "x": 720.0, "y": 610.0}, 0, "assault-advance")
    _expect(not assault_soldier.has("leap_cooldown"), "new soldiers have no chess leap timer")
    assault_soldier["alerted"] = true
    assault_soldier["ai_intent"] = EnemyUtilityAI.INTENT_ADVANCE
    assault_soldier["ai_target_x"] = 1000.0
    assault_soldier["ai_target_foot_y"] = 610.0
    assault_soldier["leap_cooldown"] = 0.0
    var assault_stats: Dictionary = enemy_probe.ENEMY_TYPES["knight"]
    for tick in range(120):
        enemy_probe._update_soldier_movement(assault_soldier, assault_stats, 225.0, 280.0, 280.0, 1.0 / 60.0)
        enemy_probe._update_enemy_vertical(assault_soldier, 1.0 / 60.0)
        _expect(bool(assault_soldier["on_ground"]) and absf(float(assault_soldier["y"]) - 610.0) <= EPSILON,
            "clear-floor advance never triggers a special leap")
    _expect(float(assault_soldier["x"]) > 720.0 and absf(float(assault_soldier["x"]) - 775.0) <= 2.0,
        "assault soldier advances to its firing distance rather than charging through the target")

    # Ordinary obstacle traversal still works for the legacy assault class.
    assault_soldier["x"] = 720.0
    enemy_probe._obstacles.append(Rect2(805.0, 550.0, 80.0, 60.0))
    assault_soldier["ai_intent"] = EnemyUtilityAI.INTENT_TRAVERSE
    enemy_probe._update_soldier_movement(assault_soldier, assault_stats, 225.0, 280.0, 280.0, 1.0 / 60.0)
    _expect(not bool(assault_soldier["on_ground"]) and float(assault_soldier["vy"]) < 0.0,
        "assault soldier still jumps for actual terrain")
    var terrain_vy := float(assault_soldier["vy"])
    enemy_probe._update_enemy_vertical(assault_soldier, 1.0 / 60.0)
    _expect(absf(float(assault_soldier["vy"]) - terrain_vy - enemy_probe.ENEMY_TRAVERSAL_GRAVITY / 60.0) <= EPSILON,
        "all mobile soldiers use shared traversal gravity")
    assault_soldier["ai_intent"] = EnemyUtilityAI.INTENT_HOLD
    for tick in range(120):
        if bool(assault_soldier["on_ground"]):
            break
        enemy_probe._update_soldier_movement(assault_soldier, assault_stats, 225.0, 280.0, 280.0, 1.0 / 60.0)
        enemy_probe._update_enemy_vertical(assault_soldier, 1.0 / 60.0)
    _expect(bool(assault_soldier["on_ground"]) and float(assault_soldier["x"]) > 805.0,
        "ordinary traversal completes despite a changed intent")
    enemy_probe._obstacles.clear()

    enemy_probe.free()

    traversal_host.queue_free()

    world.queue_free()
    await process_frame
    if _failures.is_empty():
        print("OK Pawn Slug Godot runtime mechanics smoke · crouch + 8-way aim + ledge climb + ladders + pits + enemy traversal + low-cover ballistics + safe respawn")
        quit(0)
        return
    print("FAILED Pawn Slug Godot runtime mechanics smoke · enemy traversal included · %d fallo(s)" % _failures.size())
    quit(1)
