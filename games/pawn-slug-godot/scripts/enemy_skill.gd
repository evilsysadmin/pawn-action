extends RefCounted
# Tactical experience is independent of archetype, gun, health and damage.
# Derive from authored spawn location and immutable roster identity so old
# mission snapshots retain their exact shape and rank cannot change mid-fight.
const RANKS := ["raso", "cabo", "sargento", "veterano", "elite"]
const MEMORY_MULTIPLIERS := [1.0, 1.2, 1.5, 1.8, 2.1]
const EXIT_DISTANCE_WEIGHTS := [0.0, 0.20, 0.45, 0.70, 0.95]

static func rank_index(enemy: Dictionary, start_x: float, extraction_x: float) -> int:
    var span := maxf(1.0, extraction_x - start_x)
    var progress := clampf((float(enemy.get("spawn_x", start_x)) - start_x) / span, 0.0, 1.0)
    var ceiling := mini(RANKS.size() - 1, floori(progress * float(RANKS.size())))
    var parts := String(enemy.get("id", "")).split("-")
    var suffix := parts[parts.size() - 1]
    var slot := suffix.to_int() if suffix.is_valid_int() else 0
    # Keep lower ranks present at later checkpoints, rather than turning
    # the whole screen into elite units. Only one in three gets the ceiling.
    return maxi(0, ceiling - posmod(slot, 3))

static func rank_name(rank: int) -> String:
    return RANKS[clampi(rank, 0, RANKS.size() - 1)]

static func memory_seconds(rank: int, baseline: float) -> float:
    return maxf(0.0, baseline) * float(MEMORY_MULTIPLIERS[clampi(rank, 0, RANKS.size() - 1)])

static func ladder_cost(rank: int, approach_distance: float, vertical_error: float, exit_distance: float) -> float:
    var weight := float(EXIT_DISTANCE_WEIGHTS[clampi(rank, 0, RANKS.size() - 1)])
    return maxf(0.0, approach_distance) + maxf(0.0, vertical_error) * 0.35 + maxf(0.0, exit_distance) * weight
