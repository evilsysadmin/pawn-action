extends Node

const SFX_MIX_RATE := 44100
const AMBIENT_MIX_RATE := 22050
const POOL_SIZE := 12
const SHOT_VARIANTS := 3
const SHOT_WEAPONS := ["pistol", "machinegun", "shotgun", "panzerfaust"]

var _players: Array[AudioStreamPlayer] = []
var _streams: Dictionary = {}
var _cursor := 0
var _last_shot_variant: Dictionary = {}
var _audio_rng := RandomNumberGenerator.new()
var _ambient_player: AudioStreamPlayer

func _ready() -> void:
    _audio_rng.randomize()
    for index in range(POOL_SIZE):
        var player := AudioStreamPlayer.new()
        player.name = "Voice_%02d" % index
        add_child(player)
        _players.append(player)
    _build_streams()
    _start_ambient()

func _start_ambient() -> void:
    _ambient_player = AudioStreamPlayer.new()
    _ambient_player.name = "BattlefieldAmbience"
    _ambient_player.stream = _make_ambient_loop(8.0)
    _ambient_player.volume_db = -29.0
    add_child(_ambient_player)
    _ambient_player.play()

func play_weapon(weapon: String) -> void:
    if not weapon in SHOT_WEAPONS:
        return
    var pitch_jitter := 0.012 if weapon == "machinegun" else 0.018
    # One voice per trigger, not per layer or pellet. Variation never repeats
    # consecutively for the same weapon and does not consume gameplay RNG.
    _play(_next_weapon_key(weapon), -3.0, pitch_jitter)

func _next_weapon_key(weapon: String) -> String:
    var previous := int(_last_shot_variant.get(weapon, -1))
    var variant := _audio_rng.randi_range(0, SHOT_VARIANTS - 1)
    if previous >= 0:
        variant = (previous + _audio_rng.randi_range(1, SHOT_VARIANTS - 1)) % SHOT_VARIANTS
    _last_shot_variant[weapon] = variant
    return "weapon:%s:%d" % [weapon, variant]

# Route the same authored surface used by the impact visual. Unknown surfaces
# retain the original sound; no new voice or additional sound per collision.
static func impact_sound_key(surface: String) -> String:
    match surface:
        "metal", "wood", "concrete", "dust", "body":
            return "impact:" + surface
        _:
            return "impact"

# Listener is the player, not the camera (camera shake/zoom must not alter gain).
# Preserve near-field V2 gain and give large explosions a longer audible reach.
static func distance_gain_db(distance_px: float, explosion: bool = false) -> float:
    if not is_finite(distance_px):
        return -10.0 if explosion else -16.0
    var fade := smoothstep(240.0, 1440.0, maxf(0.0, distance_px))
    return fade * (-10.0 if explosion else -16.0)

func play_impact(hostile: bool = false, surface: String = "neutral", distance_px: float = 0.0) -> void:
    _play(impact_sound_key(surface), (-6.0 if hostile else -3.0) + distance_gain_db(distance_px))

func play_explosion(distance_px: float = 0.0) -> void:
    _play("explosion", -3.0 + distance_gain_db(distance_px, true), 0.02)

func play_pickup() -> void:
    _play("pickup", -4.0)

func play_hurt() -> void:
    _play("hurt", -3.0)

func play_land(intensity: float) -> void:
    if intensity < 0.20:
        return
    _play("land", lerpf(-12.0, -4.0, clampf(intensity, 0.0, 1.0)))

func _play(key: String, volume_db: float, pitch_jitter: float = 0.03) -> void:
    var stream = _streams.get(key)
    if stream == null or _players.is_empty():
        return
    var voice := _players[_cursor]
    _cursor = (_cursor + 1) % _players.size()
    voice.stop()
    voice.stream = stream
    voice.volume_db = volume_db
    voice.pitch_scale = _audio_rng.randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)
    voice.play()

func _build_streams() -> void:
    # Each weapon has its own transient/body/tail balance. Precompute only
    # three short mono variants per weapon; no downloads or work per sample
    # on the firing path. The profiles are original arcade sound design.
    for variant in range(SHOT_VARIANTS):
        var seed_offset := variant * 7919
        var detune := 1.0 + (float(variant) - 1.0) * 0.035
        _streams["weapon:pistol:%d" % variant] = _make_arcade_gunshot(
            0.105, 320.0 * detune, 135.0, 0.95, 0.42, 0.16, 0.22, 101 + seed_offset, 1.65, 0.04
        )
        _streams["weapon:machinegun:%d" % variant] = _make_arcade_gunshot(
            0.074, 245.0 * detune, 145.0, 0.85, 0.58, 0.14, 0.30, 211 + seed_offset, 1.55, 0.035
        )
        _streams["weapon:shotgun:%d" % variant] = _make_arcade_gunshot(
            0.210, 165.0 * detune, 58.0, 1.05, 0.96, 0.42, 0.18, 307 + seed_offset, 1.35, 0.16
        )
        _streams["weapon:panzerfaust:%d" % variant] = _make_arcade_gunshot(
            0.310, 108.0 * detune, 35.0, 0.52, 0.92, 0.70, 0.08, 401 + seed_offset, 1.25, 0.22
        )
    _streams["impact"] = _make_noise_tone(0.075, 980.0, 310.0, 0.72, 0.52, 503)
    # Material-specific, short deterministic transients. Metal rings, wood
    # cracks, stone/dust sound dry, and body hits use a lower blunt thump.
    # Gains stay bounded so sustained machinegun fire does not drown gunshots.
    _streams["impact:metal"] = _make_noise_tone(0.108, 1880.0, 1220.0, 0.34, 0.50, 509)
    _streams["impact:wood"] = _make_noise_tone(0.069, 640.0, 230.0, 0.68, 0.53, 521)
    _streams["impact:concrete"] = _make_noise_tone(0.082, 880.0, 390.0, 0.88, 0.48, 523)
    _streams["impact:dust"] = _make_noise_tone(0.059, 390.0, 160.0, 0.94, 0.39, 541)
    _streams["impact:body"] = _make_noise_tone(0.091, 220.0, 72.0, 0.36, 0.58, 547)
    _streams["explosion"] = _make_arcade_gunshot(0.540, 84.0, 25.0, 0.62, 1.05, 0.92, 0.0, 601, 1.35, 0.30)
    _streams["pickup"] = _make_chirp(0.180, 520.0, 980.0, 0.46)
    _streams["hurt"] = _make_noise_tone(0.130, 145.0, 72.0, 0.55, 0.58, 709)
    _streams["land"] = _make_noise_tone(0.085, 105.0, 48.0, 0.35, 0.48, 811)

func _make_arcade_gunshot(
    duration: float,
    body_start_hz: float,
    body_end_hz: float,
    snap_gain: float,
    body_gain: float,
    tail_gain: float,
    bolt_gain: float,
    seed: int,
    drive: float,
    reflection_gain: float,
) -> AudioStreamWAV:
    var sample_count := maxi(1, int(duration * float(SFX_MIX_RATE)))
    var data := PackedByteArray()
    data.resize(sample_count * 2)
    var noise_state := seed
    var previous_noise := 0.0
    var low_noise := 0.0
    var mid_noise := 0.0
    var phase := 0.0
    var bolt_time := minf(duration * 0.52, 0.024)

    for index in range(sample_count):
        var seconds := float(index) / float(SFX_MIX_RATE)
        var progress := float(index) / float(sample_count)
        var hz := lerpf(body_start_hz, body_end_hz, progress)
        phase += TAU * hz / float(SFX_MIX_RATE)

        noise_state = int((noise_state * 1103515245 + 12345) & 0x7fffffff)
        var noise := (float(noise_state) / 1073741824.0) - 1.0
        var high_noise := noise - previous_noise * 0.78
        previous_noise = noise
        low_noise += 0.025 * (noise - low_noise)
        mid_noise += 0.24 * (noise - mid_noise)

        # Different durations now shape the decay rather than just adding
        # silence to the end of the same short transient.
        var snap_env := exp(-seconds * 560.0)
        var body_env := exp(-progress * 6.8)
        var tail_env := exp(-progress * 4.5)
        var bolt_env := 0.0
        if seconds >= bolt_time:
            bolt_env = exp(-(seconds - bolt_time) * 230.0)

        # Aperiodic pressure/noise under the body reduces the pure pitched
        # "zap". The high band belongs mostly to the initial crack.
        var body_wave := sin(phase) * 0.64 + sin(phase * 2.0) * 0.12 + low_noise * 1.65
        var crack := high_noise * snap_env * snap_gain
        var body := body_wave * body_env * body_gain
        var tail := (mid_noise * 0.85 + low_noise * 1.10 + high_noise * 0.12) * tail_env * tail_gain
        var bolt := (high_noise * 0.68 + mid_noise * 0.32) * bolt_env * bolt_gain
        # Small, damped mechanical accent and two diffuse tail arrivals.
        # Larger profiles get more space, without extra voices or buffers.
        var bolt_ring := 0.0
        if seconds >= bolt_time:
            bolt_ring = sin(TAU * 1120.0 * (seconds - bolt_time)) * bolt_env * bolt_gain * 0.18
        var reflection := 0.0
        for arrival in [0.19, 0.37]:
            var age := progress - float(arrival)
            if age >= 0.0:
                reflection += minf(age * 90.0, 1.0) * exp(-age * 15.0) * (mid_noise * 0.60 + low_noise * 1.35)
        var raw := (crack + body + tail + bolt + bolt_ring + reflection * reflection_gain) * drive

        # Headroom without hard clipping and a short end fade to silence.
        var release := minf(1.0, float(sample_count - 1 - index) / 132.0)
        var sample := 0.92 * raw / (0.85 + absf(raw)) * release
        data.encode_s16(index * 2, int(round(sample * 32767.0)))

    return _wav_from_data(data, SFX_MIX_RATE)

func _make_noise_tone(
    duration: float,
    start_hz: float,
    end_hz: float,
    noise_mix: float,
    gain: float,
    seed: int,
) -> AudioStreamWAV:
    var sample_count := maxi(1, int(duration * float(SFX_MIX_RATE)))
    var data := PackedByteArray()
    data.resize(sample_count * 2)
    var noise_state := seed
    var phase := 0.0

    for index in range(sample_count):
        var t := float(index) / float(sample_count)
        var hz := lerpf(start_hz, end_hz, t)
        phase += TAU * hz / float(SFX_MIX_RATE)
        noise_state = int((noise_state * 1103515245 + 12345) & 0x7fffffff)
        var noise := (float(noise_state) / 1073741824.0) - 1.0
        var tone := sin(phase)
        var body := tone * (1.0 - noise_mix) + noise * noise_mix
        var attack := minf(1.0, float(index) / 22.0)
        var decay := pow(maxf(0.0, 1.0 - t), 1.55)
        var sample := clampf(body * attack * decay * gain * minf(1.0, float(sample_count - 1 - index) / 66.0), -1.0, 1.0)
        data.encode_s16(index * 2, int(round(sample * 32767.0)))

    return _wav_from_data(data, SFX_MIX_RATE)

func _make_chirp(duration: float, start_hz: float, end_hz: float, gain: float) -> AudioStreamWAV:
    var sample_count := maxi(1, int(duration * float(SFX_MIX_RATE)))
    var data := PackedByteArray()
    data.resize(sample_count * 2)
    var phase := 0.0

    for index in range(sample_count):
        var t := float(index) / float(sample_count)
        var hz := lerpf(start_hz, end_hz, t)
        phase += TAU * hz / float(SFX_MIX_RATE)
        var envelope := sin(PI * clampf(t, 0.0, 1.0))
        var sample := clampf(sin(phase) * envelope * gain, -1.0, 1.0)
        data.encode_s16(index * 2, int(round(sample * 32767.0)))

    return _wav_from_data(data, SFX_MIX_RATE)

func _make_ambient_loop(duration: float) -> AudioStreamWAV:
    var sample_count := maxi(1, int(duration * float(AMBIENT_MIX_RATE)))
    var data := PackedByteArray()
    data.resize(sample_count * 2)

    for index in range(sample_count):
        var time := float(index) / float(AMBIENT_MIX_RATE)
        var cycle := TAU * time / duration
        # All components complete whole cycles over the buffer so the loop seam
        # stays quiet. Keep this texture deliberately below combat SFX/music.
        var low_rumble := sin(TAU * 41.0 * time) * 0.16
        low_rumble += sin(TAU * 67.0 * time) * 0.07
        var wind := sin(TAU * 131.0 * time + sin(cycle) * 1.7) * 0.026
        wind += sin(TAU * 173.0 * time + sin(cycle * 2.0) * 1.2) * 0.018
        var distant_pulse := sin(TAU * 3.0 * time) * sin(TAU * 47.0 * time) * 0.018
        var breathe := 0.72 + 0.28 * sin(cycle - PI * 0.35)
        var sample := clampf((low_rumble * breathe) + wind + distant_pulse, -1.0, 1.0)
        data.encode_s16(index * 2, int(round(sample * 32767.0)))

    var stream := _wav_from_data(data, AMBIENT_MIX_RATE)
    stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
    stream.loop_begin = 0
    stream.loop_end = sample_count
    return stream

func _wav_from_data(data: PackedByteArray, mix_rate: int) -> AudioStreamWAV:
    var stream := AudioStreamWAV.new()
    stream.format = AudioStreamWAV.FORMAT_16_BITS
    stream.mix_rate = mix_rate
    stream.stereo = false
    stream.data = data
    return stream
