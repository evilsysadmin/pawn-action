extends Node2D

const ART_PATH := "res://assets/panzer_rook_generated.png"
const ART_CANONICAL_SIZE := Vector2(512.0, 256.0)
const ART_SCALE := Vector2(0.42, 0.55)
const ART_FLOOR_OFFSET := Vector2(0.0, -62.0)
const MUZZLE_LOCAL := Vector2(98.0, -86.0)

var hp := 780
var max_hp := 780
var dead := false
var _last_hp := -1
var _flash_remaining := 0.0
var _shell_telegraph := 0.0

var _facing_root: Node2D
var _body: Sprite2D
var _muzzle: Marker2D
var _muzzle_flash: Polygon2D
var _armor_damage: ArmorDamage
var _hurt_tween: Tween
var _recoil_tween: Tween

# Coordinates are local to the existing 512x256 canonical SVG. Parenting to
# Body keeps every mark attached to the original silhouette and facing.
class ArmorDamage extends Node2D:
    var ratio := 1.0
    var destroyed := false
    var elapsed := 0.0

    func set_damage(value: float, is_destroyed: bool) -> void:
        if is_equal_approx(ratio, value) and destroyed == is_destroyed:
            return
        ratio = clampf(value, 0.0, 1.0)
        destroyed = is_destroyed
        queue_redraw()

    func _process(delta: float) -> void:
        if ratio > 0.45 and not destroyed:
            return
        elapsed += delta
        queue_redraw()

    func _scar(center: Vector2, radius: float, angle: float) -> void:
        draw_circle(center, radius, Color("171b20"))
        draw_arc(center, radius + 1.5, 0.25, 2.85, 10, Color("89979b"), 2.0, true)
        var direction := Vector2.from_angle(angle)
        draw_line(center, center + direction * radius * 2.2, Color("202428"), 3.0, true)
        draw_line(center + direction * radius, center + direction * radius * 1.8 + Vector2(3.0, 5.0), Color("555d60"), 1.5, true)

    func _draw() -> void:
        var damage := 1.0 - ratio
        if damage <= 0.0 and not destroyed:
            return
        # Hull and turret anchors remain within the original painted armor.
        var centers := [Vector2(-58, -4), Vector2(12, 21), Vector2(87, 9),
            Vector2(-38, -54), Vector2(36, -64), Vector2(62, 34)]
        var count := clampi(int(ceil(damage * centers.size())), 1, centers.size())
        for i in range(count):
            _scar(centers[i], 4.0 + damage * 6.0, float(i) * 1.91)
        if ratio <= 0.45:
            # Track split and buckled armor seam. Purely cosmetic.
            draw_line(Vector2(-63, 48), Vector2(-48, 65), Color("101317"), 7.0, true)
            draw_line(Vector2(-48, 65), Vector2(-56, 78), Color("101317"), 5.0, true)
            draw_line(Vector2(15, 3), Vector2(25, 19), Color("111619"), 5.0, true)
            draw_line(Vector2(25, 19), Vector2(48, 29), Color("111619"), 4.0, true)
        if ratio <= 0.20:
            # Damaged visor: turn off one eye rather than changing the cannon.
            draw_circle(Vector2(-27, -37), 9.0, Color("281718"))
            draw_line(Vector2(-35, -45), Vector2(-20, -32), Color("100f12"), 3.0, true)
            _scar(Vector2(-91, 13), 11.0, 0.75)
        if destroyed:
            draw_circle(Vector2(29, -37), 9.0, Color("241718"))
            draw_line(Vector2(-38, -29), Vector2(36, -29), Color("17191b"), 6.0, true)
            draw_line(Vector2(18, 54), Vector2(40, 78), Color("0d1012"), 6.0, true)
        if ratio <= 0.45:
            var count_smoke := 4 if ratio <= 0.20 else 2
            for i in range(count_smoke):
                var t := fposmod(elapsed * 0.55 + float(i) / float(count_smoke), 1.0)
                var plume := Vector2(-64.0 + sin(t * 3.4 + float(i)) * 14.0, -68.0 - t * 80.0)
                draw_circle(plume, 11.0 + t * 17.0, Color(0.17, 0.19, 0.20, sin(t * PI) * (0.32 if destroyed else 0.24)))
            if ratio <= 0.20:
                var glow := 0.40 + 0.18 * sin(elapsed * 8.0)
                draw_circle(Vector2(-64, -48), 6.5, Color(0.87, 0.28, 0.08, glow))

func _ready() -> void:
    _facing_root = Node2D.new()
    _facing_root.name = "FacingRoot"
    add_child(_facing_root)

    _body = Sprite2D.new()
    _body.name = "Body"
    _body.texture = load(ART_PATH) as Texture2D
    # Preserve the canonical boss footprint and cannon socket while the new
    # illustrated asset has a higher source resolution than the old SVG.
    var art_size := _body.texture.get_size() if _body.texture != null else ART_CANONICAL_SIZE
    var art_ratio := art_size / ART_CANONICAL_SIZE
    _body.scale = ART_SCALE / art_ratio
    _body.position = ART_FLOOR_OFFSET
    _body.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    _facing_root.add_child(_body)
    _armor_damage = ArmorDamage.new()
    _armor_damage.name = "ArmorDamage"
    _armor_damage.scale = art_ratio
    _body.add_child(_armor_damage)

    _muzzle = Marker2D.new()
    _muzzle.name = "Muzzle"
    _muzzle.position = MUZZLE_LOCAL
    _facing_root.add_child(_muzzle)

    _muzzle_flash = Polygon2D.new()
    _muzzle_flash.name = "MuzzleFlash"
    _muzzle_flash.polygon = PackedVector2Array([
        Vector2(-3.0, 0.0),
        Vector2(5.0, -12.0),
        Vector2(10.0, -4.0),
        Vector2(18.0, -6.0),
        Vector2(28.0, 0.0),
        Vector2(18.0, 6.0),
        Vector2(10.0, 4.0),
        Vector2(5.0, 12.0),
    ])
    _muzzle_flash.color = Color("ffb05f")
    _muzzle_flash.visible = false
    _muzzle.add_child(_muzzle_flash)
    queue_redraw()

func sync_state(world_x: float, floor_y: float, facing: float, current_hp: int, total_hp: int) -> void:
    position = Vector2(world_x, floor_y)
    if _facing_root != null:
        _facing_root.scale.x = -1.0 if facing < 0.0 else 1.0
    max_hp = maxi(1, total_hp)
    hp = maxi(0, current_hp)
    var first_sync := _last_hp < 0
    var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
    if _body != null:
        _body.modulate = Color.WHITE.lerp(Color("666362") if hp <= 0 else Color("93908c"), 1.0 - ratio)
    if _armor_damage != null:
        _armor_damage.set_damage(ratio, hp <= 0)
    if not first_sync and hp < _last_hp and hp > 0:
        _play_hurt()
    if hp <= 0 and not dead:
        _play_death(first_sync)
    _last_hp = hp
    queue_redraw()

func muzzle_global_position() -> Vector2:
    return _muzzle.global_position if _muzzle != null else global_position + Vector2(98.0, -86.0)

func set_shell_telegraph(strength: float) -> void:
    _shell_telegraph = clampf(strength, 0.0, 1.0)
    queue_redraw()

func play_fire(explosive := false) -> void:
    if dead or _facing_root == null:
        return
    _flash_remaining = 0.085 if explosive else 0.055
    if _muzzle_flash != null:
        _muzzle_flash.scale = Vector2(1.5, 1.5) if explosive else Vector2.ONE
    var base := _facing_root.position
    var kick := 12.0 if explosive else 5.0
    _recoil_tween = create_tween()
    _recoil_tween.tween_property(_facing_root, "position", base + Vector2(-kick, 0.0), 0.045)
    _recoil_tween.tween_property(_facing_root, "position", base, 0.10)

func _process(delta: float) -> void:
    _flash_remaining = maxf(0.0, _flash_remaining - delta)
    if _muzzle_flash != null:
        var telegraph_visible := _shell_telegraph > 0.0 and not dead
        _muzzle_flash.visible = (_flash_remaining > 0.0 or telegraph_visible) and not dead
        if telegraph_visible and _flash_remaining <= 0.0:
            var pulse := 1.0 + 0.22 * sin(Time.get_ticks_msec() * 0.018)
            _muzzle_flash.scale = Vector2.ONE * lerpf(0.75, 1.35, _shell_telegraph) * pulse
            _muzzle_flash.color = Color("ff6d3b")
        elif _flash_remaining > 0.0:
            _muzzle_flash.color = Color("ffb05f")
    if _shell_telegraph > 0.0:
        queue_redraw()

func _play_hurt() -> void:
    if _facing_root == null:
        return
    if _hurt_tween != null and _hurt_tween.is_valid():
        _hurt_tween.kill()
    _facing_root.modulate = Color(1.0, 0.42, 0.34, 1.0)
    _hurt_tween = create_tween()
    _hurt_tween.tween_property(_facing_root, "modulate", Color.WHITE, 0.15)

func _play_death(restored: bool) -> void:
    dead = true
    _shell_telegraph = 0.0
    if _muzzle_flash != null:
        _muzzle_flash.visible = false
    if _facing_root == null:
        return
    if _hurt_tween != null and _hurt_tween.is_valid():
        _hurt_tween.kill()
    if _recoil_tween != null and _recoil_tween.is_valid():
        _recoil_tween.kill()
    _facing_root.modulate = Color.WHITE
    # Keep a readable wreck. A restored defeat starts in the settled pose
    # rather than replaying the animation from an intact tank.
    var wreck_angle := deg_to_rad(5.0)
    var wreck_offset := Vector2(0.0, 6.0)
    if restored:
        _facing_root.rotation = wreck_angle
        _facing_root.position = wreck_offset
        return
    var tween := create_tween().set_parallel(true)
    tween.tween_property(_facing_root, "rotation", wreck_angle, 0.35)
    tween.tween_property(_facing_root, "position", wreck_offset, 0.35)

func _draw() -> void:
    if dead or hp <= 0:
        return
    var width := 190.0
    var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
    var y := -166.0
    draw_rect(Rect2(Vector2(-width * 0.5, y), Vector2(width, 10.0)), Color("2b3034"), true)
    draw_rect(Rect2(Vector2(-width * 0.5, y), Vector2(width * ratio, 10.0)), Color("d45745"), true)
    draw_string(ThemeDB.fallback_font, Vector2(-54.0, y - 8.0), "PANZER ROOK", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15, Color("e7d3a1"))
    if _shell_telegraph > 0.0:
        var pulse := 0.65 + 0.35 * sin(Time.get_ticks_msec() * 0.016)
        var warning := Color(1.0, 0.28, 0.12, lerpf(0.30, 0.92, _shell_telegraph) * pulse)
        var radius := lerpf(54.0, 78.0, _shell_telegraph)
        draw_arc(Vector2(0.0, -78.0), radius, -PI * 0.80, PI * 0.80, 28, warning, 4.0)
