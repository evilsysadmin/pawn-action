extends SceneTree

const ImpactArt := preload("res://scripts/impact_visual.gd")
const CombatAudio := preload("res://scripts/combat_audio.gd")
const MuzzleArt := preload("res://scripts/muzzle_visual.gd")

func _initialize() -> void:
    if not _check_shot_visuals() or not _check_impact_visual_profiles():
        quit(1)
        return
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
    # Player-relative gain is continuous, bounded and leaves near-field V2 intact.
    var distances := [-20.0, 0.0, 240.0, 840.0, 1440.0, 3000.0, INF, NAN]
    var impacts := [0.0, 0.0, 0.0, -8.0, -16.0, -16.0, -16.0, -16.0]
    var explosions := [0.0, 0.0, 0.0, -5.0, -10.0, -10.0, -10.0, -10.0]
    for i in range(distances.size()):
        if not is_equal_approx(CombatAudio.distance_gain_db(distances[i]), impacts[i]) or not is_equal_approx(CombatAudio.distance_gain_db(distances[i], true), explosions[i]):
            push_error("Unexpected positional combat gain: " + str(distances[i]))
            quit(1)
            return
    print("OK player-relative impact and explosion gain")
    # Build actual production WAV streams without starting the ambient loop.
    var audio := CombatAudio.new()
    audio._build_streams()
    var seen := {}
    for surface in ["neutral", "metal", "wood", "concrete", "dust", "body"]:
        var key := CombatAudio.impact_sound_key(surface)
        var stream = audio._streams.get(key)
        if not stream is AudioStreamWAV or stream.mix_rate != 44100 or stream.stereo or stream.format != AudioStreamWAV.FORMAT_16_BITS:
            push_error("Missing or invalid impact sound: " + surface)
            audio.free()
            quit(1)
            return
        var pcm: PackedByteArray = stream.data
        var peak := 0
        for offset in range(0, pcm.size(), 2):
            peak = maxi(peak, absi(pcm.decode_s16(offset)))
        var fingerprint := pcm.hex_encode()
        if pcm.size() < 4000 or pcm.size() > 10600 or peak < 1000 or peak >= 32767 or seen.has(fingerprint):
            push_error("Silent, clipped, oversized or duplicate impact sound: " + surface)
            audio.free()
            quit(1)
            return
        seen[fingerprint] = true
    if CombatAudio.impact_sound_key("unknown") != "impact" or CombatAudio.impact_sound_key("") != "impact":
        push_error("Unknown material must retain neutral impact sound")
        audio.free()
        quit(1)
        return
    # Validate the actual generated bank, not a second implementation.
    for weapon in CombatAudio.SHOT_WEAPONS:
        var previous := ""
        for _shot in range(24):
            var chosen := audio._next_weapon_key(weapon)
            if chosen == previous or not audio._streams.has(chosen):
                push_error("Repeated or missing weapon variant: " + chosen)
                audio.free()
                quit(1)
                return
            previous = chosen
        for variant in range(CombatAudio.SHOT_VARIANTS):
            var key := "weapon:%s:%d" % [weapon, variant]
            if not _check_transient(audio._streams.get(key), seen, key):
                audio.free()
                quit(1)
                return
    if not _check_transient(audio._streams.get("explosion"), seen, "explosion"):
        audio.free()
        quit(1)
        return
    if not _check_dense_mix(audio):
        audio.free()
        quit(1)
        return
    audio.free()
    print("OK impact surfaces, twelve distinct weapon variants, explosion, bounded PCM, nonrepeating selection and dense mix")
    quit(0)

func _check_transient(stream: Variant, seen: Dictionary, key: String) -> bool:
    if not stream is AudioStreamWAV or stream.mix_rate != 44100 or stream.stereo or stream.format != AudioStreamWAV.FORMAT_16_BITS:
        push_error("Invalid combat WAV: " + key)
        return false
    var pcm: PackedByteArray = stream.data
    if pcm.size() < 6000 or pcm.size() > 48000:
        push_error("Combat WAV duration outside budget: " + key)
        return false
    var peak := 0
    var early_peak := 0
    for offset in range(0, pcm.size(), 2):
        var value := absi(pcm.decode_s16(offset))
        peak = maxi(peak, value)
        if offset < 882:
            early_peak = maxi(early_peak, value)
    var fingerprint := pcm.hex_encode()
    if peak < 4000 or peak > 30147 or early_peak < 4000 or pcm.decode_s16(pcm.size() - 2) != 0 or seen.has(fingerprint):
        push_error("Silent, clipped, delayed, abrupt-ended or duplicate combat WAV: " + key)
        return false
    seen[fingerprint] = true
    return true

# Representative deterministic overlap at nominal playback gain (no pitch
# jitter): 24 automatic shots, eight surface impacts and two explosions.
# This is a regression on the generated PCM, not a proof of every mixer state.
func _check_dense_mix(audio: Node) -> bool:
    var mixed := PackedFloat32Array()
    mixed.resize(3 * CombatAudio.SFX_MIX_RATE)
    var events := []
    for shot in range(24):
        events.append(["weapon:machinegun:%d" % (shot % 3), shot * 0.082])
    var surfaces := ["metal", "concrete", "body"]
    for hit in range(8):
        events.append(["impact:" + surfaces[hit % 3], 0.025 + hit * 0.246])
    events.append(["explosion", 0.35])
    events.append(["explosion", 1.22])
    var gain := db_to_linear(-3.0)
    for event in events:
        var pcm: PackedByteArray = audio._streams[event[0]].data
        var start := roundi(float(event[1]) * CombatAudio.SFX_MIX_RATE)
        for index in range(pcm.size() / 2):
            mixed[start + index] += float(pcm.decode_s16(index * 2)) / 32768.0 * gain
    var peak := 0.0
    for sample in mixed:
        peak = maxf(peak, absf(sample))
    if peak < 0.35 or peak > 0.85:
        push_error("Representative combat mix outside headroom budget: " + str(peak))
        return false
    print("COMBAT_AUDIO_DENSE_MIX peak=", peak)
    return true

func _check_shot_visuals() -> bool:
    var profiles := {}
    for weapon in ["pistol", "machinegun", "shotgun", "panzerfaust"]:
        var p := MuzzleArt.profile(weapon)
        var trace := MuzzleArt.tracer_profile(weapon)
        if profiles.has(trace) or trace.x <= 0.0 or trace.y <= 0.0 or trace.z <= 0.0:
            push_error("Invalid or duplicate tracer profile: " + weapon)
            return false
        profiles[trace] = true
        var first := MuzzleArt.sample(weapon, 0.0, false)
        var late := MuzzleArt.sample(weapon, float(p["flash"]), false)
        var reduced := MuzzleArt.sample(weapon, float(p["flash"]) * 0.5, true)
        if first["flash"] != 1.0 or late["flash"] != 0.0 or reduced["smoke"] != 0.0 or reduced["flash"] > 0.5:
            push_error("Invalid flash envelope: " + weapon)
            return false
        var shape := MuzzleArt.flame_points(float(p["length"]), float(p["width"]), 0)
        if shape.size() != 11 or Geometry2D.triangulate_polygon(shape).is_empty() or shape == MuzzleArt.flame_points(float(p["length"]), float(p["width"]), 3):
            push_error("Invalid or invariant flame silhouette: " + weapon)
            return false
        for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2(1, -1).normalized()]:
            var projectile := {"position": Vector2(50, 50) + direction * 3.0, "visual_origin": Vector2(50, 50)}
            if not is_equal_approx(MuzzleArt.tracer_length(projectile, trace.x), 3.0):
                push_error("Tracer extends behind launch: " + weapon)
                return false
            projectile["position"] = Vector2(50, 50) + direction * 100.0
            if not is_equal_approx(MuzzleArt.tracer_length(projectile, trace.x), trace.x):
                push_error("Tracer maximum not bounded: " + weapon)
                return false
    print("SHOT_VISUAL_SMOKE OK weapons=4 flame_variants=true launch_clipping=true")
    return true

func _check_impact_visual_profiles() -> bool:
    var seen := {}
    for surface in ["metal", "wood", "concrete", "dust", "body", "neutral"]:
        var p := ImpactArt.profile(surface)
        if seen.has(p) or p.x < 0.10 or p.x > 0.35 or p.y < 1.0 or p.y > 7.0 or p.z > 30.0:
            push_error("Unbounded or identical impact profile: " + surface)
            return false
        seen[p] = true
        if not is_equal_approx(ImpactArt.lifetime(surface, true), 0.10):
            push_error("Reduced-motion impact duration not bounded")
            return false
    if ImpactArt.profile("unknown") != ImpactArt.profile("neutral") or ImpactArt.core_intensity(0.0) != 1.0 or ImpactArt.core_intensity(0.075) != 0.0:
        push_error("Invalid impact fallback or flash envelope")
        return false
    if ImpactArt.core_intensity(0.0375) <= 0.0 or ImpactArt.core_intensity(0.0375) >= 1.0 or ImpactArt.MAX_EFFECTS != 64 or ImpactArt.FOREGROUND_Z <= 5:
        push_error("Invalid impact fade or draw budget")
        return false
    print("IMPACT_VISUAL_SMOKE OK surfaces=6 foreground=true budget=64")
    return true
