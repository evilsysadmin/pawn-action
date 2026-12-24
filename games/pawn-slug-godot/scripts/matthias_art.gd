extends Node2D

const MatthiasMotion := preload("res://scripts/matthias_motion.gd")
const DIAGONAL_PREVIEW_META := "pawn_pistol_diagonal_preview_v1"
# Both layers use their own local vertex coordinates, so the cut is independent
# of atlas UVs and keeps the original unmodified frames in GPU memory.
const STRIDE_CLIP_SHADER := """
shader_type canvas_item;
uniform float cut_y = 0.0;
uniform bool upper = true;
varying float sprite_y;
void vertex() { sprite_y = VERTEX.y; }
void fragment() {
    if ((upper && sprite_y > cut_y) || (!upper && sprite_y <= cut_y)) discard;
}
"""
const STRIDE_SEAM_Y := -24.0

# Pawn Slug Matthias stays 2D. Godot owns the animation runtime: authored raster
# sheets are sliced into SpriteFrames and AnimatedSprite2D plays them directly.
# The strict-v7 contract is an exact 8 x 11 sheet (idle/walk/run/jump/fall/land/
# directional shoot/reload/hurt/die/crouch), 256 x 256 per cell.
# v7 is derived deterministically from the uploaded 1070 x 1470 R2 source sheets
# with Lanczos, reproducing the packaged 2048 x 2816 strict atlases exactly.
# Godot consumes those normalized cells directly; the old canonical assets remain
# only as a graceful fallback if a remote strict atlas cannot be loaded.
const MASTER_URL := "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug/matthias/master/matthias_canonical_sprite_sheet_v1-9c21264274777d01.png"
const MASTER_SIZE := Vector2i(1536, 1024)
const LEGACY_PISTOL_ATLAS_URL := "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug/matthias/pistol/matthias_canonical_pistol_v1-42a01598d26b6ded.webp"
# Strict Godot runtime atlases use an exact 8 x 18 grid of 416 x 416 RGBA
# cells. The weapon banks are pre-normalized to the pistol-family canonical body
# scale; Godot consumes them directly with no runtime rescale or repack.
const STRICT_RUNTIME_GENERATION := "strict-v6-polished"
# Staging-only optional art; immutable hashes, never a first-frame dependency.
const CROUCH_PREVIEW_ORIGIN := "https://staging.pawnaction.shadowops.dpdns.org"
const CROUCH_PREVIEW_SHA := {
    "pistol": "7c85504172956e1b6e5f4b1686c8b06f0acbdc089a0296166b2f121a3a9a2fcb",
    "machinegun": "c719b2f8e179e80d2b527850e57d61ab086d7f7740787dd552cae23231ccfa9d",
    "shotgun": "4363838bcca59b8c5a3ff7fd6019992be0847eaffb4051e3c6168829a9b9bed6",
    "panzerfaust": "7932115d8420f2032a55559ce4996c472ed6e5d39101609a1bbb448da07da8c8",
}
const CROUCH_PREVIEW_META := "pawn_crouch_preview_v6"
const CROUCH_PREVIEW_MAX_BYTES := 512 * 1024
const CROUCH_PREVIEW_FPS := 24.0
# Review-only vertical pair for the exact current strict-v6 pistol.
const PISTOL_VERTICAL_PREVIEW_SHA := "e4f63a01920be062900e290a868061193a3cc24f5fe510eab9995ce62b1e8fac"
const PISTOL_VERTICAL_PREVIEW_PATH := "/art/matthias/pistol_vertical_v2.webp"
const PISTOL_VERTICAL_PREVIEW_MAX_BYTES := 1024 * 1024
const PISTOL_VERTICAL_PREVIEW_FPS := 15.0
const PISTOL_VERTICAL_PREVIEW_BODY_Y := -52.0
const PISTOL_VERTICAL_PREVIEW_ACTIONS := ["shoot_up", "shoot_down"]
# Cell-local muzzle aperture coordinates reviewed against this exact SHA.
const PISTOL_VERTICAL_PREVIEW_MUZZLES := {
    "shoot_up": [Vector2(145.43, 84.94), Vector2(148.14, 84.94), Vector2(147.33, 89.28), Vector2(147.33, 89.28), Vector2(147.87, 86.56), Vector2(148.14, 86.56), Vector2(147.87, 89.82), Vector2(147.87, 88.73)],
    "shoot_down": [Vector2(128.88, 205.95), Vector2(127.79, 209.21), Vector2(127.25, 213.55), Vector2(127.25, 209.21), Vector2(128.61, 208.66), Vector2(127.25, 210.29), Vector2(127.25, 214.09), Vector2(127.79, 208.66)],
}
# Independent diagonal pair: same strict-v6 bank, separate immutable WebP.
const PISTOL_DIAGONAL_PREVIEW_SHA := "425c047ba2f7e98e1d4e5f4903aff2b69c95c1fc7b0ad3ab1809c350d6d31d85"
const PISTOL_DIAGONAL_PREVIEW_PATH := "/art/matthias/pistol_diagonal_v1.webp"
const PISTOL_DIAGONAL_PREVIEW_ACTIONS := ["shoot_diag_up", "shoot_diag_down"]
const PISTOL_DIAGONAL_PREVIEW_MUZZLES := {
    "shoot_diag_up": [Vector2(175.13, 89.05), Vector2(172.70, 85.27), Vector2(174.05, 76.10), Vector2(173.51, 68.55), Vector2(174.05, 72.87), Vector2(172.16, 77.18), Vector2(174.05, 85.81), Vector2(173.51, 90.13)],
    "shoot_diag_down": [Vector2(170.00, 174.28), Vector2(170.27, 169.43), Vector2(169.19, 154.86), Vector2(169.46, 169.43), Vector2(169.19, 169.97), Vector2(169.73, 170.50), Vector2(170.27, 174.28), Vector2(169.73, 172.66)],
}
const HISTORICAL_V9_ATLAS_URLS := {
    "pistol": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/matthias/head-integrity-v1/pistol/full/matthias-pistol-head-integrity-v1-24872d1905a9e759.png",
    "machinegun": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/matthias/head-integrity-v1/machinegun/full/matthias-machinegun-head-integrity-v1-de925d7487334e37.png",
    "shotgun": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/matthias/pose-semantics-v1/shotgun/full/matthias-shotgun-pose-semantics-v1-9d2ed6f7aba558ac.png",
    "panzerfaust": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/matthias/pose-semantics-v1/panzerfaust/full/matthias-panzerfaust-pose-semantics-v1-8419aad1ba321249.png",
}

# v22 keeps the stable 18x8 full banks and overlays only the run cycle with
# twelve real phases. If this optional overlay cannot load, the eight-frame
# run already present in the full bank remains authoritative.
const RUN12_ATLAS_URLS := {
    "pistol": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/matthias/run12-v22/pistol/v22-07d2a11a2249989b.png",
    "machinegun": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/matthias/continuity-repair/machinegun/run13/machinegun-run13-repaired-f37fd16c29eb44db.png",
    "shotgun": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/matthias/canonical-scale/shotgun/run12/candidate-run12-e90510cd4fba3827.png",
    "panzerfaust": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/matthias/canonical-scale/panzerfaust/run12/candidate-run12-6ea25f1bdac27f35.png",
}
const RUN12_ATLAS_COLUMNS := 12
const RUN12_ATLAS_CELL_SIZE := 416
const RUN12_ATLAS_SIZE := Vector2i(RUN12_ATLAS_COLUMNS * RUN12_ATLAS_CELL_SIZE, RUN12_ATLAS_CELL_SIZE)
const RUN12_FPS := 24.0
# These high-phase overlays remain review candidates only. In runtime they blur
# the leg cycle at game scale and can make Matthias look as if he is sliding.
# Full-bank locomotion stays authoritative until a future overlay proves a
# stronger lower-body stride in the same runtime capture gate.
const RUN12_RUNTIME_PROMOTION_ENABLED := false
const RUN_OVERLAY_COLUMNS := {
    "pistol": 12,
    "machinegun": 13,
    "shotgun": 12,
    "panzerfaust": 12,
}
const V9_ACTION_FRAME_COUNT_OVERRIDES := {
    "machinegun": {"hurt": 6},
}
const WEAPON_BOOTSTRAP_ORDER := ["pistol", "machinegun", "shotgun", "panzerfaust"]
const BOOTSTRAP_RETRY_LIMIT := 2
# HTTPRequest.timeout defaults to 0 (infinite). A lost CDN response must
# release a selected weapon's hidden body to the existing retry/fallback path.
# Large authored full banks can be slow on mobile, so this is a conservative
# per-attempt wall-clock ceiling, not an aggressive short CDN timeout.
const ATLAS_DOWNLOAD_TIMEOUT_SECONDS := 75.0
# A playable legacy bank is a temporary degradation, not an authoritative cache.
# Give the selected weapon one non-blocking recovery attempt per scene, at idle.
const CANONICAL_RECOVERY_IDLE_SECONDS := 5.0

# v10 remains an experimental candidate only. Runtime now uses the coherent
# strict-v17 tactical bank; v10 stays disabled because its mixed silhouettes
# would regress identity continuity.
const V10_RUNTIME_PROMOTION_ENABLED := false
const V10_PISTOL_ATLAS_URL := "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/matthias/strict-v10/pistol/matthias_pistol_godot_strict_12x9_256_v10-10047b75952259db.png"
const V10_ATLAS_COLUMNS := 12
const V10_ATLAS_ROWS := 9
const V10_ATLAS_CELL_SIZE := 256
const V10_ATLAS_SIZE := Vector2i(
    V10_ATLAS_COLUMNS * V10_ATLAS_CELL_SIZE,
    V10_ATLAS_ROWS * V10_ATLAS_CELL_SIZE,
)
const V10_BODY_SCALE := 0.74
const V10_PACKED_FOOT_Y := 232.0
const V10_BODY_Y := -(V10_PACKED_FOOT_Y - float(V10_ATLAS_CELL_SIZE) * 0.5) * V10_BODY_SCALE
const V10_ACTION_ORDER := [
    "idle", "walk", "run", "jump", "fall", "land", "crouch", "crouch_walk", "move_fire",
]
const V10_ACTIONS := {
    "idle": {"row": 0, "count": 8, "fps": 6.0, "loop": true},
    "walk": {"row": 1, "count": 10, "fps": 12.0, "loop": true},
    "run": {"row": 2, "count": 12, "fps": 16.0, "loop": true},
    "jump": {"row": 3, "count": 6, "fps": 12.0, "loop": false},
    "fall": {"row": 4, "count": 4, "fps": 10.0, "loop": true},
    "land": {"row": 5, "count": 4, "fps": 14.0, "loop": false},
    "crouch": {"row": 6, "count": 4, "fps": 8.0, "loop": true},
    "crouch_walk": {"row": 7, "count": 8, "fps": 10.0, "loop": true},
    "move_fire": {"row": 8, "count": 6, "fps": 15.0, "loop": false},
}

# Historical V9_* names are retained as the stable 18-row runtime contract.
# strict-v17 preserves that eight-column contract without changing
# cell size, pivot, foot line, row semantics or world scale.
const V9_ATLAS_COLUMNS := 8
const V9_ATLAS_ROWS := 18
const V9_ATLAS_CELL_SIZE := 416
const V9_ATLAS_SIZE := Vector2i(
    V9_ATLAS_COLUMNS * V9_ATLAS_CELL_SIZE,
    V9_ATLAS_ROWS * V9_ATLAS_CELL_SIZE,
)
const V9_BODY_SCALE := 0.43
const V9_PACKED_FOOT_Y := 382.0
const V9_BODY_Y := -(V9_PACKED_FOOT_Y - float(V9_ATLAS_CELL_SIZE) * 0.5) * V9_BODY_SCALE
const V9_ACTION_ORDER := [
    "idle",
    "walk",
    "run",
    "jump",
    "fall",
    "land",
    "crouch",
    "crouch_walk",
    "shoot",
    "shoot_up",
    "shoot_down",
    "shoot_diag_up",
    "shoot_diag_up_alt",
    "shoot_diag_down",
    "shoot_crouch",
    "reload",
    "hurt",
    "die",
]
const V9_ACTIONS := {
    # 8/6 speed-up preserves the authored v9 action duration after expanding
    # each bank from six to eight frames; strict-v16 keeps that timing contract.
    "idle": {"row": 0, "fps": 8.0, "loop": true},
    "walk": {"row": 1, "fps": 13.333333, "loop": true},
    "run": {"row": 2, "fps": 16.0, "loop": true},
    "jump": {"row": 3, "fps": 13.333333, "loop": false},
    "fall": {"row": 4, "fps": 10.666667, "loop": true},
    "land": {"row": 5, "fps": 16.0, "loop": false},
    "crouch": {"row": 6, "fps": 8.0, "loop": true},
    "crouch_walk": {"row": 7, "fps": 10.666667, "loop": true},
    "shoot": {"row": 8, "fps": 20.0, "loop": false},
    "shoot_up": {"row": 9, "fps": 20.0, "loop": false},
    "shoot_down": {"row": 10, "fps": 20.0, "loop": false},
    "shoot_diag_up": {"row": 11, "fps": 20.0, "loop": false},
    "shoot_diag_up_alt": {"row": 12, "fps": 20.0, "loop": false},
    "shoot_diag_down": {"row": 13, "fps": 20.0, "loop": false},
    "shoot_crouch": {"row": 14, "fps": 20.0, "loop": false},
    "reload": {"row": 15, "fps": 13.333333, "loop": false},
    "hurt": {"row": 16, "fps": 16.0, "loop": false},
    "die": {"row": 17, "fps": 12.0, "loop": false},
}
const V9_MUZZLE_LENGTH := {
    "pistol": 34.0,
    "machinegun": 64.0,
    "shotgun": 70.0,
    "panzerfaust": 72.0,
}
const V9_MUZZLE_PIVOT_Y := {
    "pistol": -37.0,
    "machinegun": -36.0,
    "shotgun": -35.0,
    "panzerfaust": -34.0,
}
const V9_MUZZLE_ACTION_AIM := {
    "shoot": Vector2(1.0, 0.0),
    "shoot_up": Vector2(0.0, -1.0),
    "shoot_down": Vector2(0.0, 1.0),
    "shoot_diag_up": Vector2(1.0, -1.0),
    "shoot_diag_up_alt": Vector2(1.0, -1.0),
    "shoot_diag_down": Vector2(1.0, 1.0),
    "shoot_crouch": Vector2(1.0, 0.0),
}
const V9_MUZZLE_RAY_HALF_WIDTH_PX := 42.0
const V9_MUZZLE_SCAN_Y_MAX_RATIO_DIRECTIONAL := 0.80
const V9_MUZZLE_CLUSTER_DEPTH_PX := 12.0
const V7_SOURCE_SIZE := Vector2i(1070, 1470)
const DIRECTIONAL_ATLAS_URLS := {
    "pistol": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/matthias_pistol_directional_strict_v8.png",
    "machinegun": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/matthias_machinegun_directional_strict_v8.png",
    "shotgun": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/matthias_shotgun_directional_strict_v8.png",
    "panzerfaust": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/matthias_panzerfaust_directional_strict_v8.png",
}
const DIRECTIONAL_ATLAS_COLUMNS := 3
const DIRECTIONAL_ATLAS_ROWS := 4
const DIRECTIONAL_ATLAS_CELL_SIZE := 362
const DIRECTIONAL_ATLAS_SIZE := Vector2i(
    DIRECTIONAL_ATLAS_COLUMNS * DIRECTIONAL_ATLAS_CELL_SIZE,
    DIRECTIONAL_ATLAS_ROWS * DIRECTIONAL_ATLAS_CELL_SIZE,
)
const DIRECTIONAL_ACTION_ROWS := {
    "shoot": 0,
    "shoot_up": 1,
    "shoot_down": 2,
    "shoot_crouch": 3,
}
# Exact pose-only crops from the uploaded v7 generated sheets. The generated
# sheets omitted/misaligned whole rows for several weapons, so treating them as
# a strict 8x11 locomotion atlas caused the sunk/levitating regression. Keep
# v6 for body motion and use only these verified diagonal poses from v7.
const DIRECTIONAL_SOURCE_RECTS := {
    "pistol": {
        "shoot_up": [Rect2i(422, 672, 102, 138), Rect2i(684, 687, 103, 125)],
        "shoot_down": [Rect2i(808, 702, 96, 124)],
    },
    "machinegun": {
        "shoot_up": [Rect2i(412, 783, 107, 132), Rect2i(678, 780, 113, 135)],
        "shoot_down": [Rect2i(810, 788, 97, 127)],
    },
    "shotgun": {
        "shoot_up": [Rect2i(434, 689, 118, 131), Rect2i(703, 684, 108, 136)],
        "shoot_down": [Rect2i(823, 692, 110, 128)],
    },
    "panzerfaust": {
        "shoot_up": [Rect2i(401, 781, 122, 130), Rect2i(652, 784, 135, 127)],
        "shoot_down": [Rect2i(779, 788, 116, 123)],
    },
}
const FULL_ATLAS_FALLBACK_URLS := {
    "pistol": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/matthias_pistol_godot_strict_8x11_256_v6.png",
    "machinegun": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/matthias_machinegun_godot_strict_8x11_256_v6.png",
    "shotgun": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/matthias_shotgun_godot_strict_8x11_256_v6.png",
    "panzerfaust": "https://assets.chess-studio.shadowops.dpdns.org/pawn-slug-godot/releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/matthias_panzerfaust_godot_strict_8x11_256_v6.png",
}
# Verified original strict-v6 banks are now the primary identity. Historical
# 416px banks remain documented for rollback, never an automatic substitution.
const FULL_ATLAS_URLS := FULL_ATLAS_FALLBACK_URLS
const V6_ATLAS_SHA256 := {
    "pistol": "f07fa7f1493e27ebbe7d5734e9389e08e69d911ff53a5365048dc15cfd44bfbf",
    "machinegun": "cd3dcb3bde1dba13e5251873ab7dc28054d24671f0fcf5a1952f3c27f9733cbb",
    "shotgun": "58e32c39e21a1aab121eb7cfe59ddb146de1f61416db63a4191ac7adedcbcf65",
    "panzerfaust": "26823f87f27ea4fa60fe4173137e9135215c37dc3bf955ab0cd0ffbb192f7c90",
}
const FULL_ATLAS_COLUMNS := 8
const FULL_ATLAS_ROWS := 11
const FULL_ATLAS_CELL_SIZE := 256
const FULL_ATLAS_SIZE := Vector2i(FULL_ATLAS_COLUMNS * FULL_ATLAS_CELL_SIZE, FULL_ATLAS_ROWS * FULL_ATLAS_CELL_SIZE)
const DIRECTIONAL_SHOOT_ROW := 6
const DIRECTIONAL_SHOOT_FPS := 15.0
# Use pose-only cells for authored aiming. Muzzle flash is rendered by Godot at
# the computed barrel tip, so baked flash cells cannot drift into the weapon.
const DIRECTIONAL_SHOOT_COLUMNS := {
    "shoot": [0, 2],
    "shoot_up": [3, 5],
    "shoot_down": [6],
}
const CROUCH_SHOOT_COLUMNS := [4, 5, 6]
const NORMALIZED_FRAME_SIZE := 192
const NORMALIZED_FOOT_GUTTER := 24
const CELL_GUARD_PX := 2
const AUTHORED_BODY_SCALE := 0.67
const BODY_SCALE := 0.50
const DIRECTIONAL_BODY_SCALE := BODY_SCALE * float(FULL_ATLAS_CELL_SIZE) / float(DIRECTIONAL_ATLAS_CELL_SIZE)
const BODY_SCALE_RATIO := BODY_SCALE / AUTHORED_BODY_SCALE
const PLAYER_FOOT_Y := 42.0
const RUN_LEG_MOTION_SAMPLE_STEP := 6
const RUN_LEG_MOTION_MIN_DIFF := 0.025
const RUN_LEG_MOTION_MIN_SCORE := 0.045
const RUN_LEG_MOTION_RELATIVE_GAIN := 1.08
const RUN_LEG_PIXEL_DIFF := 0.20
const RUN_ENTER_SPEED_RATIO := 0.72
const RUN_EXIT_SPEED_RATIO := 0.54
const WALK_CYCLE_HZ_MIN := 1.20
const WALK_CYCLE_HZ_MAX := 1.60
# Keep the 8-frame strict run bank at or below its authored 16 fps ceiling.
# This also narrows the walk -> run cadence jump while preserving stride phase.
const RUN_CYCLE_HZ_MIN := 1.70
const RUN_CYCLE_HZ_MAX := 2.00
const MACHINEGUN_RUN_CYCLE_MULTIPLIER := 1.35
const WALK_BOB_PX := 0.65
const RUN_BOB_PX := 1.65
const RUN_LEAN_DEGREES := 1.35
const BODY_CENTER_TO_FOOT := 72.0
const MUZZLE_FLASH_SECONDS := 0.055
const MUZZLE_SCAN_ALPHA := 0.12
const MUZZLE_SCAN_Y_MIN_RATIO := 0.12
const MUZZLE_SCAN_Y_MAX_RATIO := 0.88
const MUZZLE_TIP_PAD_PX := 2.0
const MUZZLE_TIP_FORWARD_PX := {
    "pistol": 8.0,
    "machinegun": 10.0,
    "shotgun": 12.0,
    "panzerfaust": 12.0,
}
const RUN_FIRE_RECOIL_DEGREES := 4.2
const RUN_FIRE_RECOIL_DECAY_DEGREES := 32.0
const MOVING_FIRE_FLASH_SECONDS := 0.088
const MOVING_FIRE_RECOIL_HOLD_SECONDS := 0.060
const MOVING_FIRE_RECOIL_DECAY_PX := 38.0
const MOVING_FIRE_RECOIL_BOOST := {
    "pistol": 1.65,
    "machinegun": 2.25,
    "shotgun": 1.65,
    "panzerfaust": 1.35,
}
const MOVING_FIRE_FLASH_BOOST := {
    # Horizontal pistol fire now keeps the clean locomotion pose and uses the
    # procedural flash. Other authored weapon flashes remain larger on purpose.
    "pistol": 1.35,
    "machinegun": 3.60,
    "shotgun": 1.55,
    "panzerfaust": 1.40,
}

const FULL_ACTION_ORDER := [
    "idle", "walk", "run", "jump", "fall", "land", "shoot", "reload", "hurt", "die", "crouch",
]
const FULL_ACTIONS := {
    "idle": {"row": 0, "count": 4, "fps": 6.0, "loop": true},
    "walk": {"row": 1, "count": 6, "fps": 10.0, "loop": true},
    "run": {"row": 2, "count": 6, "fps": 12.0, "loop": true},
    "jump": {"row": 3, "count": 4, "fps": 10.0, "loop": false},
    "fall": {"row": 4, "count": 4, "fps": 8.0, "loop": true},
    "land": {"row": 5, "count": 4, "fps": 12.0, "loop": false},
    "shoot": {"row": 6, "count": 6, "fps": 15.0, "loop": false},
    "reload": {"row": 7, "count": 6, "fps": 10.0, "loop": false},
    "hurt": {"row": 8, "count": 4, "fps": 12.0, "loop": false},
    "die": {"row": 9, "count": 8, "fps": 9.0, "loop": false},
    "crouch": {"row": 10, "count": 1, "fps": 1.0, "loop": true},
}
const LEGACY_PISTOL_ACTIONS := {
    "idle": {"row": 0, "count": 1, "fps": 6.0, "loop": true},
    "walk": {"row": 1, "count": 4, "fps": 9.0, "loop": true},
    "run": {"row": 2, "count": 4, "fps": 12.0, "loop": true},
    "crouch": {"row": 3, "count": 1, "fps": 1.0, "loop": true},
    "jump": {"row": 4, "count": 1, "fps": 1.0, "loop": false},
}

# Exact source-pixel crops from the approved canonical master. These exist only
# as a graceful fallback while a weapon has no full authored animation sheet.
const SOURCE_RECTS := {
    "pistol": {
        "idle": Rect2i(135, 58, 90, 164), "walk": Rect2i(235, 58, 95, 164),
        "run": Rect2i(330, 58, 100, 164), "jump": Rect2i(430, 52, 110, 170),
        "crouch": Rect2i(715, 58, 110, 164),
    },
    "machinegun": {
        "idle": Rect2i(135, 278, 97, 157), "walk": Rect2i(235, 278, 95, 157),
        "run": Rect2i(330, 273, 105, 162), "jump": Rect2i(430, 268, 110, 167),
        "crouch": Rect2i(715, 278, 117, 157),
    },
    "shotgun": {
        "idle": Rect2i(130, 492, 112, 156), "walk": Rect2i(230, 492, 110, 156),
        "run": Rect2i(325, 487, 117, 161), "jump": Rect2i(425, 482, 127, 166),
        "crouch": Rect2i(710, 492, 132, 156),
    },
    "panzerfaust": {
        "idle": Rect2i(120, 710, 125, 155), "walk": Rect2i(220, 710, 125, 155),
        "run": Rect2i(320, 705, 130, 160), "jump": Rect2i(420, 700, 135, 165),
        "crouch": Rect2i(700, 710, 140, 155),
    },
}
const MUZZLE_POS := {
    "pistol": {"idle": Vector2(36,-37), "walk": Vector2(37,-36), "run": Vector2(39,-35), "crouch": Vector2(39,-26), "jump": Vector2(38,-36)},
    "machinegun": {"idle": Vector2(46,-36), "walk": Vector2(47,-36), "run": Vector2(48,-34), "crouch": Vector2(48,-26), "jump": Vector2(46,-35)},
    "shotgun": {"idle": Vector2(50,-35), "walk": Vector2(51,-34), "run": Vector2(52,-34), "crouch": Vector2(53,-25), "jump": Vector2(50,-34)},
    "panzerfaust": {"idle": Vector2(49,-35), "walk": Vector2(50,-34), "run": Vector2(52,-32), "crouch": Vector2(52,-24), "jump": Vector2(50,-33)},
}
const RECOIL := {"pistol": 4.0, "machinegun": 3.0, "shotgun": 7.0, "panzerfaust": 10.0}
const FLASH_SCALE := {"pistol": 0.75, "machinegun": 0.95, "shotgun": 1.20, "panzerfaust": 1.55}

# Some authored pistol/SMG shoot cells deform Matthias' face/head around the
# baked muzzle-flash frames. Keep the clean firing pose from known-good cells
# and preserve only the far-right muzzle/flash strip from each original cell.
const SHOOT_FACE_REPAIR_SOURCE_FRAMES := [0, 0, 2, 2, 0, 2]
const SHOOT_FACE_REPAIR_CUT_X := {
    "pistol": 172,
    "machinegun": 176,
}

static var _full_frames_by_weapon: Dictionary = {}
static var _full_body_y_by_weapon: Dictionary = {}
static var _full_muzzle_by_weapon: Dictionary = {}
static var _directional_ready_by_weapon: Dictionary = {}
static var _directional_body_y_by_weapon: Dictionary = {}
static var _v6_sha_by_weapon: Dictionary = {}
static var _v9_ready_by_weapon: Dictionary = {}
static var _v10_ready_by_weapon: Dictionary = {}
static var _run12_ready_by_weapon: Dictionary = {}
static var _legacy_pistol_frames: SpriteFrames
static var _fallback_frames_by_weapon: Dictionary = {}
static var _master_texture: Texture2D

var _weapon := "pistol"
var _rendered_weapon := ""
var _action := "idle"
var _body_ready := false
var _using_full_atlas := false
var _dead := false
var _hurt_remaining := 0.0
var _invuln_remaining := 0.0
var _muzzle_remaining := 0.0
const SHOT_LIGHT_SECONDS := 0.075
const SHOT_LIGHT_STRENGTH := {"pistol": 0.46, "machinegun": 0.34, "shotgun": 0.80, "panzerfaust": 1.0}
var _shot_light_remaining := 0.0
var _shot_light_strength := 0.0
var _muzzle_flash_boost := 1.0
var _recoil_x := 0.0
var _recoil_rotation := 0.0
var _moving_recoil_hold_remaining := 0.0
var _facing := 1.0
var _aim_direction := Vector2.RIGHT
var _one_shot_action := ""
var _hold_one_shot := false
var _climbing := false
var _climb_progress := 0.0

var _facing_root: Node2D
var _fx_root: Node2D
var _weapon_root: Node2D
var _body: AnimatedSprite2D
var _directional_legs: AnimatedSprite2D
var _upper_clip: ShaderMaterial
var _lower_clip: ShaderMaterial
var _muzzle: Marker2D
var _flash: Polygon2D
var _master_request: HTTPRequest
var _atlas_request: HTTPRequest
var _atlas_request_weapon := ""
var _atlas_request_layout := ""
var _bootstrap_requests: Array[HTTPRequest] = []
var _bootstrap_startup_pending := false
var _background_full_queue: Array[String] = []
var _background_full_inflight_weapon := ""
var _bootstrap_full_pending := 0
var _bootstrap_run_pending := 0
var _bootstrap_full_failures: Array[String] = []
var _bootstrap_run_failures: Array[String] = []
var _bootstrap_complete := false
var _canonical_recovery_attempted: Dictionary = {}
var _canonical_recovery_idle := 0.0
var _crouch_preview_attempted: Dictionary = {}
var _pistol_vertical_preview_attempted := 0
var _pistol_diagonal_preview_attempted := 0

func _ready() -> void:
    _build_nodes()
    _begin_atlas_bootstrap()
    queue_redraw()

func body_ready() -> bool:
    # First paint depends only on the currently equipped authored bank. The
    # remaining arsenal keeps warming in the background after Matthias is visible.
    return _body_ready

func current_weapon() -> String:
    return _weapon

func _canonical_bank_ready(weapon_id: String) -> bool:
    return (_v6_sha_by_weapon.has(weapon_id) or _v9_ready_by_weapon.has(weapon_id)) and _full_frames_by_weapon.has(weapon_id)

func atlas_generation() -> String:
    # Report the bank actually installed, not just a successful download/cache flag.
    if not _body_ready or _body == null or _body.sprite_frames == null:
        return "not-ready"
    if (
        _canonical_bank_ready(_rendered_weapon)
        and _body.sprite_frames == _full_frames_by_weapon[_rendered_weapon]
    ):
        if _v6_sha_by_weapon.has(_rendered_weapon):
            return STRICT_RUNTIME_GENERATION
        var url := String(HISTORICAL_V9_ATLAS_URLS.get(_rendered_weapon, ""))
        return "pose-semantics-v1" if url.contains("/pose-semantics-v1/") else "head-integrity-v1"
    if _using_full_atlas:
        return "legacy-full"
    if _legacy_pistol_frames != null and _body.sprite_frames == _legacy_pistol_frames:
        return "legacy-pistol"
    return "legacy-master"

func atlas_sha256() -> String:
    if atlas_generation() != STRICT_RUNTIME_GENERATION:
        return ""
    return String(_v6_sha_by_weapon.get(_rendered_weapon, ""))

func _admit_v6_bank(image: Image, bytes: PackedByteArray, weapon_id: String) -> bool:
    if image == null or image.get_size() != FULL_ATLAS_SIZE:
        return false
    var expected := String(V6_ATLAS_SHA256.get(weapon_id, ""))
    var context := HashingContext.new()
    if expected.is_empty() or context.start(HashingContext.HASH_SHA256) != OK:
        return false
    if context.update(bytes) != OK:
        return false
    var actual := context.finish().hex_encode()
    if actual != expected:
        push_warning("Matthias strict-v6 identity mismatch: " + weapon_id)
        return false
    var render_image := _repair_distorted_shoot_frames(image, weapon_id)
    var frames := _build_full_frames(render_image, weapon_id, false)
    if frames == null or frames.get_frame_count("idle") <= 0:
        return false
    var body_y := _full_body_y_for_atlas(render_image)
    _full_frames_by_weapon[weapon_id] = frames
    _full_body_y_by_weapon[weapon_id] = body_y
    _full_muzzle_by_weapon[weapon_id] = _full_muzzle_positions_for_atlas(render_image, body_y, false, weapon_id)
    _v9_ready_by_weapon.erase(weapon_id)
    _v10_ready_by_weapon.erase(weapon_id)
    _run12_ready_by_weapon.erase(weapon_id)
    _directional_ready_by_weapon.erase(weapon_id)
    _directional_body_y_by_weapon.erase(weapon_id)
    _v6_sha_by_weapon[weapon_id] = actual
    # Warm the matching stride even for weapons not currently equipped.
    # Deferred and optional: no first-frame or arsenal bootstrap dependency.
    if is_inside_tree():
        call_deferred("_ensure_crouch_preview", weapon_id)
        call_deferred("_ensure_pistol_vertical_preview", weapon_id)
        call_deferred("_ensure_pistol_vertical_preview", weapon_id, true)
    return true

func _crouch_preview_url(weapon_id: String, origin: String) -> String:
    if origin != CROUCH_PREVIEW_ORIGIN or not CROUCH_PREVIEW_SHA.has(weapon_id):
        return ""
    return CROUCH_PREVIEW_ORIGIN + "/art/matthias/crouch-walk-v6/%s.png" % weapon_id

# Claim the exact current canonical bank once per actor, regardless of which
# weapon is equipped. Also used by the offline scheduling regression.
func _claim_crouch_preview_bank(weapon_id: String, origin: String) -> SpriteFrames:
    if _crouch_preview_url(weapon_id, origin).is_empty() or not _v6_sha_by_weapon.has(weapon_id):
        return null
    var frames: SpriteFrames = _full_frames_by_weapon.get(weapon_id)
    if frames == null or frames.has_animation("crouch_walk"):
        return null
    var bank_id := frames.get_instance_id()
    if _crouch_preview_attempted.get(weapon_id, 0) == bank_id:
        return null
    _crouch_preview_attempted[weapon_id] = bank_id
    return frames

func _ensure_crouch_preview(weapon_id: String) -> void:
    if not OS.has_feature("web") or not is_inside_tree():
        return
    # Protected staging permits WASM, not JavaScript string evaluation.
    var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
    if bridge == null:
        return
    var origin := str(bridge.currentOrigin())
    var frames := _claim_crouch_preview_bank(weapon_id, origin)
    if frames == null:
        return
    var url := _crouch_preview_url(weapon_id, origin)
    var request := HTTPRequest.new()
    request.timeout = 8.0
    request.max_redirects = 0
    request.body_size_limit = CROUCH_PREVIEW_MAX_BYTES
    add_child(request)
    request.request_completed.connect(_on_crouch_preview_loaded.bind(weapon_id, frames, request), CONNECT_ONE_SHOT)
    var request_error := request.request(url)
    if request_error != OK:
        request.queue_free()
        print("Matthias crouch-walk unavailable: weapon=%s request_error=%d" % [weapon_id, request_error])

func _on_crouch_preview_loaded(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray, weapon_id: String, frames: SpriteFrames, request: HTTPRequest) -> void:
    request.queue_free()
    if _full_frames_by_weapon.get(weapon_id) != frames:
        return
    if frames.has_animation("crouch_walk"):
        return
    if result != HTTPRequest.RESULT_SUCCESS or code != 200:
        print("Matthias crouch-walk unavailable: weapon=%s result=%d http=%d" % [weapon_id, result, code])
        return
    if _admit_crouch_preview(weapon_id, frames, bytes):
        print("Matthias staging crouch preview installed: " + weapon_id)
    else:
        print("Matthias crouch-walk unavailable: weapon=%s rejected pinned strip" % weapon_id)

func _admit_crouch_preview(weapon_id: String, frames: SpriteFrames, bytes: PackedByteArray) -> bool:
    # Reject stale requests, fallback banks, duplicate overlays and all unpinned bytes.
    if frames == null or not _v6_sha_by_weapon.has(weapon_id) or _full_frames_by_weapon.get(weapon_id) != frames:
        return false
    if frames.has_animation("crouch_walk") or not frames.has_animation("crouch") or frames.get_frame_count("crouch") != 1:
        return false
    var expected := String(CROUCH_PREVIEW_SHA.get(weapon_id, ""))
    if bytes.is_empty() or bytes.size() > CROUCH_PREVIEW_MAX_BYTES or expected.is_empty():
        return false
    var context := HashingContext.new()
    if context.start(HashingContext.HASH_SHA256) != OK or context.update(bytes) != OK or context.finish().hex_encode() != expected:
        return false
    var strip := Image.new()
    if strip.load_png_from_buffer(bytes) != OK or strip.get_size() != Vector2i(2048, 256):
        return false
    var page := ImageTexture.create_from_image(strip)
    frames.add_animation("crouch_walk")
    frames.set_animation_loop("crouch_walk", true)
    frames.set_animation_speed("crouch_walk", CROUCH_PREVIEW_FPS)
    for i in range(8):
        var texture := AtlasTexture.new()
        texture.atlas = page
        texture.region = Rect2(i * 256, 0, 256, 256)
        frames.add_frame("crouch_walk", texture)
    frames.set_meta(CROUCH_PREVIEW_META, true)
    return true

func _pistol_vertical_preview_url(weapon_id: String, origin: String, diagonal: bool = false) -> String:
    if weapon_id != "pistol" or origin != CROUCH_PREVIEW_ORIGIN:
        return ""
    return origin + (PISTOL_DIAGONAL_PREVIEW_PATH if diagonal else PISTOL_VERTICAL_PREVIEW_PATH)

func _pistol_vertical_base_matches(frames: SpriteFrames, diagonal: bool = false) -> bool:
    if frames == null or _full_frames_by_weapon.get("pistol") != frames:
        return false
    if String(_v6_sha_by_weapon.get("pistol", "")) != String(V6_ATLAS_SHA256["pistol"]):
        return false
    if not is_equal_approx(float(_full_body_y_by_weapon.get("pistol", INF)), PISTOL_VERTICAL_PREVIEW_BODY_Y):
        return false
    if not frames.has_animation("idle") or not frames.has_animation("shoot"):
        return false
    var sockets: Dictionary = _full_muzzle_by_weapon.get("pistol", {})
    if sockets.is_empty():
        return false
    for action in (PISTOL_DIAGONAL_PREVIEW_ACTIONS if diagonal else PISTOL_VERTICAL_PREVIEW_ACTIONS):
        if frames.has_animation(action) or sockets.has(action):
            return false
    return true

func _claim_pistol_vertical_preview_bank(weapon_id: String, origin: String, diagonal: bool = false) -> SpriteFrames:
    if _pistol_vertical_preview_url(weapon_id, origin, diagonal).is_empty():
        return null
    var frames: SpriteFrames = _full_frames_by_weapon.get("pistol")
    if not _pistol_vertical_base_matches(frames, diagonal):
        return null
    var bank_id := frames.get_instance_id()
    if diagonal:
        if _pistol_diagonal_preview_attempted == bank_id:
            return null
        _pistol_diagonal_preview_attempted = bank_id
    else:
        if _pistol_vertical_preview_attempted == bank_id:
            return null
        _pistol_vertical_preview_attempted = bank_id
    return frames

func _ensure_pistol_vertical_preview(weapon_id: String, diagonal: bool = false) -> void:
    if weapon_id != "pistol" or not OS.has_feature("web") or not is_inside_tree():
        return
    var bridge = JavaScriptBridge.get_interface("pawnActionBridge")
    if bridge == null:
        return
    var origin := str(bridge.currentOrigin())
    var frames := _claim_pistol_vertical_preview_bank(weapon_id, origin, diagonal)
    if frames == null:
        return
    var request := HTTPRequest.new()
    request.timeout = 8.0
    request.max_redirects = 0
    request.body_size_limit = PISTOL_VERTICAL_PREVIEW_MAX_BYTES
    add_child(request)
    request.request_completed.connect(_on_pistol_vertical_preview_loaded.bind(frames, request, diagonal), CONNECT_ONE_SHOT)
    var error := request.request(_pistol_vertical_preview_url(weapon_id, origin, diagonal))
    if error != OK:
        request.queue_free()
        print("Matthias pistol %s preview unavailable: request_error=%d" % ["diagonal" if diagonal else "vertical", error])

func _on_pistol_vertical_preview_loaded(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray, frames: SpriteFrames, request: HTTPRequest, diagonal: bool = false) -> void:
    request.queue_free()
    if not _pistol_vertical_base_matches(frames, diagonal):
        return
    if result != HTTPRequest.RESULT_SUCCESS or code != 200:
        print("Matthias pistol %s preview unavailable: result=%d http=%d" % ["diagonal" if diagonal else "vertical", result, code])
        return
    if _admit_pistol_vertical_preview(frames, bytes, diagonal):
        print("Matthias staging pistol %s preview installed" % ("diagonal" if diagonal else "vertical"))
    else:
        print("Matthias pistol %s preview unavailable: rejected pinned pair" % ("diagonal" if diagonal else "vertical"))

func _admit_pistol_vertical_preview(frames: SpriteFrames, bytes: PackedByteArray, diagonal: bool = false) -> bool:
    # All checks before modifying the admitted base. A partial response, another
    # weapon, historical bank, replaced bank or duplicate cannot install rows.
    if not _pistol_vertical_base_matches(frames, diagonal):
        return false
    if bytes.is_empty() or bytes.size() > PISTOL_VERTICAL_PREVIEW_MAX_BYTES:
        return false
    var context := HashingContext.new()
    if context.start(HashingContext.HASH_SHA256) != OK or context.update(bytes) != OK or context.finish().hex_encode() != (PISTOL_DIAGONAL_PREVIEW_SHA if diagonal else PISTOL_VERTICAL_PREVIEW_SHA):
        return false
    var image := Image.new()
    if image.load_webp_from_buffer(bytes) != OK or image.get_size() != Vector2i(2048, 512):
        return false
    var page := ImageTexture.create_from_image(image)
    var sockets: Dictionary = _full_muzzle_by_weapon["pistol"]
    var actions: Array = PISTOL_DIAGONAL_PREVIEW_ACTIONS if diagonal else PISTOL_VERTICAL_PREVIEW_ACTIONS
    var muzzles: Dictionary = PISTOL_DIAGONAL_PREVIEW_MUZZLES if diagonal else PISTOL_VERTICAL_PREVIEW_MUZZLES
    for row in range(actions.size()):
        var action: String = actions[row]
        frames.add_animation(action)
        frames.set_animation_loop(action, false)
        frames.set_animation_speed(action, PISTOL_VERTICAL_PREVIEW_FPS)
        var offsets: Array = []
        for i in range(8):
            var texture := AtlasTexture.new()
            texture.atlas = page
            texture.region = Rect2(i * 256, row * 256, 256, 256)
            frames.add_frame(action, texture)
            var pixel: Vector2 = muzzles[action][i]
            offsets.append((pixel - Vector2(128.0, 128.0)) * BODY_SCALE + Vector2(0.0, PISTOL_VERTICAL_PREVIEW_BODY_Y))
        sockets[action] = offsets
    if diagonal:
        frames.set_meta(DIAGONAL_PREVIEW_META, true)
    return true

func _install_canonical_if_selected(weapon_id: String) -> void:
    if weapon_id != _weapon or not _canonical_bank_ready(weapon_id):
        return
    var frames: SpriteFrames = _full_frames_by_weapon[weapon_id]
    if not _body_ready or _rendered_weapon != weapon_id or _body.sprite_frames != frames:
        _install_frames(frames, true)

func _recover_canonical_atlas_if_needed(delta: float, idle: bool) -> void:
    if not _body_ready or _rendered_weapon != _weapon or _dead:
        return
    if _canonical_bank_ready(_weapon) or _canonical_recovery_attempted.has(_weapon):
        return
    if not idle or _atlas_request != null or _background_full_inflight_weapon == _weapon or _bootstrap_startup_pending:
        return
    _canonical_recovery_idle += maxf(delta, 0.0)
    if _canonical_recovery_idle < CANONICAL_RECOVERY_IDLE_SECONDS:
        return
    var url := String(FULL_ATLAS_URLS.get(_weapon, ""))
    if url.is_empty():
        return
    _canonical_recovery_attempted[_weapon] = true
    print("Matthias canonical atlas recovery: %s (%s)" % [_weapon, atlas_generation()])
    _request_atlas(_weapon, url, "full-v6-recovery")

func set_aim_direction(direction: Vector2) -> void:
    var safe_direction := direction.normalized()
    if safe_direction.length_squared() <= 0.001:
        safe_direction = Vector2(_facing, 0.0)
    _aim_direction = safe_direction
    if _flash != null:
        _sync_aim_feedback()

func set_climb_state(active: bool, progress: float = 0.0) -> void:
    _climbing = active
    _climb_progress = clampf(progress, 0.0, 1.0)
    if not _climbing:
        if _body != null and _body.is_playing() == false:
            _action = ""
        return
    _one_shot_action = ""
    _hold_one_shot = false
    _muzzle_remaining = 0.0
    _shot_light_remaining = 0.0
    _recoil_x = 0.0
    _recoil_rotation = 0.0

func set_weapon(kind: String) -> void:
    var next := kind if SOURCE_RECTS.has(kind) else "pistol"
    if next == _weapon and _body_ready and _rendered_weapon == next:
        return
    _hide_directional_legs()
    _weapon = next
    _canonical_recovery_idle = 0.0
    _one_shot_action = ""
    _hold_one_shot = false
    # The startup weapon is the only first-frame dependency. The remaining banks
    # warm in the background; if an unusually early pickup beats that warmup (or
    # the CDN fails), never keep rendering the previously selected weapon.
    if not _full_frames_by_weapon.has(_weapon):
        _body_ready = false
        _rendered_weapon = ""
        _body.visible = false
        # An unrelated foreground/optional atlas must not keep the selected
        # weapon waiting for up to its full timeout. The one active request
        # slot belongs to the newly selected weapon if its bank is uncached.
        _cancel_obsolete_foreground_atlas()
    _install_or_request_weapon()
    queue_redraw()

func _cancel_obsolete_foreground_atlas() -> void:
    if _atlas_request == null or _atlas_request_weapon == _weapon:
        return
    var obsolete := _atlas_request
    _atlas_request = null
    _atlas_request_weapon = ""
    _atlas_request_layout = ""
    if obsolete.request_completed.is_connected(_on_atlas_loaded):
        obsolete.request_completed.disconnect(_on_atlas_loaded)
    obsolete.cancel_request()
    obsolete.queue_free()

func _resume_selected_weapon_after_optional_atlas() -> void:
    # Optional callbacks may finish just as an uncached weapon is selected.
    # They must not return leaving Matthias invisible and input frozen.
    if not _body_ready and _atlas_request == null:
        call_deferred("_install_or_request_weapon")

func set_combat_state(hurt_remaining: float, invuln_remaining: float, dead: bool, death_progress: float) -> void:
    var became_dead := dead and not _dead
    _hurt_remaining = maxf(0.0, hurt_remaining)
    _invuln_remaining = maxf(0.0, invuln_remaining)
    _dead = dead
    if _dead:
        _shot_light_remaining = 0.0
        _hide_directional_legs()
        if _using_full_atlas and _animation_available("die"):
            _fx_root.rotation = 0.0
            _fx_root.position.y = 0.0
            if became_dead:
                _play_one_shot("die", true)
        else:
            var p := clampf(death_progress, 0.0, 1.0)
            _fx_root.rotation = deg_to_rad(82.0) * _facing * p
            _fx_root.position.y = 28.0 * p
    else:
        _fx_root.rotation = 0.0
        _fx_root.position.y = 0.0
        if _hold_one_shot:
            _hold_one_shot = false
            _one_shot_action = ""
    _sync_modulate()

func update_visual(delta: float, horizontal_speed_ratio: float, on_floor: bool, crouching: bool, landed_now: bool, vertical_speed: float, facing: float, fired_now: bool) -> void:
    _shot_light_remaining = maxf(0.0, _shot_light_remaining - delta)
    var carried_stride := _locomotion_phase() if _action in ["walk", "run"] and _animation_available(_action) else -1.0
    if _directional_legs != null and _directional_legs.visible:
        carried_stride = _directional_legs_phase()
    _facing = -1.0 if facing < 0.0 else 1.0
    _facing_root.scale.x = _facing
    _recover_canonical_atlas_if_needed(delta, on_floor and horizontal_speed_ratio <= 0.08 and not crouching and not fired_now and not _climbing and _one_shot_action.is_empty())

    if _climbing and _body_ready and not _dead:
        _hide_directional_legs()
        _apply_climb_visual()
        _muzzle_remaining = 0.0
        _flash.visible = false
        _fx_root.position.x = 0.0
        _fx_root.position.y = 0.0
        _fx_root.rotation = 0.0
        _sync_muzzle()
        _sync_modulate()
        return

    var weapon_visual_ready := _rendered_weapon == _weapon
    var locomoting_now := (
        on_floor
        and not crouching
        and horizontal_speed_ratio > 0.08
    )
    var crouch_locomoting := (
        on_floor and crouching and horizontal_speed_ratio > 0.08
        and _animation_available("crouch_walk")
    )
    if crouch_locomoting and _one_shot_action == "shoot_crouch":
        _one_shot_action = ""
        _hold_one_shot = false
        _action = ""
    if on_floor and crouching and _one_shot_action in ["shoot", "shoot_up", "shoot_down", "shoot_diag_up", "shoot_diag_down", "move_fire"]:
        _one_shot_action = ""
        _hold_one_shot = false
        _action = ""
    # No authored moving crouch-fire row: preserve the actual stride and use
    # the existing procedural recoil/muzzle path instead of restarting a
    # stationary firing pose on every shot.
    var authored_shoot_action := "" if crouch_locomoting else _shoot_action_for_state(on_floor, crouching, locomoting_now)
    # A new shot in another direction cannot inherit the previous directional
    # frame/socket (e.g. pistol UP then horizontal before the UP row ends).
    if fired_now and _one_shot_action in ["shoot_up", "shoot_down", "shoot_diag_up", "shoot_diag_down"] and _one_shot_action != authored_shoot_action:
        _one_shot_action = ""
        _hold_one_shot = false
        _action = ""
    if locomoting_now and _one_shot_action == "shoot":
        _one_shot_action = ""
        _hold_one_shot = false
        _action = ""

    if _body_ready and not _dead:
        if _using_full_atlas and _hurt_remaining > 0.0 and _animation_available("hurt"):
            if _one_shot_action != "hurt":
                _play_one_shot("hurt")
        elif (
            fired_now
            and not authored_shoot_action.is_empty()
            and weapon_visual_ready
            and _using_full_atlas
            and _animation_available(authored_shoot_action)
        ):
            if _one_shot_action == authored_shoot_action:
                _action = authored_shoot_action
                _body.frame = 0
                _body.play(authored_shoot_action)
            else:
                _play_one_shot(authored_shoot_action)
        elif landed_now and _using_full_atlas and _animation_available("land") and _one_shot_action.is_empty():
            _play_one_shot("land")
        elif _one_shot_action.is_empty():
            var next := _resolve_action(horizontal_speed_ratio, on_floor, crouching and on_floor, vertical_speed)
            if next != _action:
                var preserve_stride_phase := (
                    _action in ["walk", "run", "crouch_walk"]
                    and next in ["walk", "run", "crouch_walk"]
                )
                var resume_stride := next in ["walk", "run"] and carried_stride >= 0.0
                var stride_phase := _locomotion_phase() if preserve_stride_phase else (carried_stride if resume_stride else 0.0)
                _action = next
                _play_action()
                if preserve_stride_phase or resume_stride:
                    _restore_locomotion_phase(stride_phase)
            if _action in ["walk", "run", "crouch_walk"]:
                _sync_locomotion_playback(horizontal_speed_ratio)

    var authored_shoot := (
        not authored_shoot_action.is_empty()
        and weapon_visual_ready
        and _using_full_atlas
        and _animation_available(authored_shoot_action)
    )
    if fired_now and not _dead and _hurt_remaining <= 0.0:
        # strict-v9 shooting rows already contain the authored muzzle flash.
        # Older/fallback locomotion paths keep the procedural flash.
        var v9_authored_shoot := authored_shoot and _v9_ready_by_weapon.has(_rendered_weapon)
        _muzzle_remaining = 0.0 if v9_authored_shoot else MUZZLE_FLASH_SECONDS
        _muzzle_flash_boost = 1.0
        if not authored_shoot:
            var visual_weapon := _rendered_weapon if not _rendered_weapon.is_empty() else _weapon
            var recoil_strength := float(RECOIL.get(visual_weapon, 4.0))
            if locomoting_now:
                recoil_strength *= float(MOVING_FIRE_RECOIL_BOOST.get(visual_weapon, 1.65))
                _muzzle_flash_boost = float(MOVING_FIRE_FLASH_BOOST.get(visual_weapon, 1.50))
                _muzzle_remaining = MOVING_FIRE_FLASH_SECONDS
                _moving_recoil_hold_remaining = MOVING_FIRE_RECOIL_HOLD_SECONDS
                _recoil_rotation = deg_to_rad(-RUN_FIRE_RECOIL_DEGREES)
            # FacingRoot already mirrors local X. Negative local X is backwards
            # for both facings, so recoil remains negative in local space.
            _recoil_x = -recoil_strength
    if landed_now and not _dead and not (_using_full_atlas and _animation_available("land")):
        _fx_root.scale = Vector2(1.03, 0.95)

    _muzzle_remaining = maxf(0.0, _muzzle_remaining - delta)
    if _muzzle_remaining <= 0.0:
        _muzzle_flash_boost = 1.0
    _moving_recoil_hold_remaining = maxf(0.0, _moving_recoil_hold_remaining - delta)
    if _moving_recoil_hold_remaining <= 0.0:
        _recoil_x = move_toward(_recoil_x, 0.0, MOVING_FIRE_RECOIL_DECAY_PX * delta)
        _recoil_rotation = move_toward(
            _recoil_rotation,
            0.0,
            deg_to_rad(RUN_FIRE_RECOIL_DECAY_DEGREES) * delta,
        )
    _fx_root.position.x = _recoil_x
    if not _dead:
        _fx_root.rotation += _recoil_rotation
    if not _dead and _action != "walk" and _action != "run":
        _fx_root.position.y = 0.0
    _fx_root.scale = _fx_root.scale.lerp(Vector2.ONE, minf(1.0, 12.0 * delta))
    _sync_directional_legs(horizontal_speed_ratio, on_floor, crouching, carried_stride)
    _sync_muzzle()
    _sync_modulate()
    _flash.visible = _muzzle_remaining > 0.0 and _body_ready and not _dead

func _directional_legs_phase() -> float:
    if _directional_legs == null or _directional_legs.sprite_frames == null:
        return 0.0
    var count := _directional_legs.sprite_frames.get_frame_count(_directional_legs.animation)
    if count <= 0:
        return 0.0
    return fposmod((float(_directional_legs.frame) + _directional_legs.frame_progress) / float(count), 1.0)

func _hide_directional_legs() -> void:
    if _directional_legs != null:
        _directional_legs.visible = false
        _directional_legs.stop()
    if _body != null and _body.material == _upper_clip:
        _body.material = null

func _sync_directional_legs(speed: float, on_floor: bool, crouching: bool, carried_phase: float) -> void:
    if _directional_legs == null or _body == null:
        return
    var frames := _body.sprite_frames
    var trusted_locomotion_bank := (
        _v6_sha_by_weapon.has(_rendered_weapon)
        or _v9_ready_by_weapon.has(_rendered_weapon)
    )
    var machinegun_running := (
        _rendered_weapon == "machinegun"
        and speed > RUN_ENTER_SPEED_RATIO
    )
    var directional_fire_pose := (
        _one_shot_action in ["shoot_up", "shoot_down", "shoot_diag_up", "shoot_diag_down"]
        and frames != null
        and frames.has_animation(_one_shot_action)
    )
    var eligible := (
        _body_ready and not _dead and _hurt_remaining <= 0.0
        and on_floor and not crouching and speed > 0.08
        # A verified full bank can safely supply matching run frames beneath
        # authored directional firing poses. The diagonal-preview marker is
        # pistol-specific; other weapons use their own admitted atlas identity.
        and trusted_locomotion_bank
        and frames != null
        and (machinegun_running or directional_fire_pose)
    )
    if not eligible:
        _hide_directional_legs()
        return

    # The SMG walk bank has almost no lower-body travel. Keep its authored
    # running stride underneath the upper-body pose while firing or sprinting.
    var action := "run" if machinegun_running or speed > RUN_ENTER_SPEED_RATIO else "walk"
    if not machinegun_running and _directional_legs.visible and _directional_legs.animation == "run" and speed > RUN_EXIT_SPEED_RATIO:
        action = "run"
    if not frames.has_animation(action) or frames.get_frame_count(action) <= 1:
        _hide_directional_legs()
        return
    var changed := not _directional_legs.visible or _directional_legs.sprite_frames != frames or _directional_legs.animation != action
    if changed:
        var phase := _directional_legs_phase() if _directional_legs.visible else maxf(0.0, carried_phase)
        _directional_legs.sprite_frames = frames
        _directional_legs.play(action)
        var frame_position := fposmod(phase, 1.0) * float(frames.get_frame_count(action))
        _directional_legs.set_frame_and_progress(int(floor(frame_position)), frame_position - floor(frame_position))
    var ratio := clampf(speed, 0.0, 1.0)
    var stride_scale := V9_BODY_SCALE if _v9_ready_by_weapon.has(_rendered_weapon) else BODY_SCALE
    var cycle_hz := WALK_CYCLE_HZ_MIN
    if action == "run" or machinegun_running:
        var run_t := clampf((ratio - RUN_EXIT_SPEED_RATIO) / maxf(0.001, 1.0 - RUN_EXIT_SPEED_RATIO), 0.0, 1.0)
        cycle_hz = lerpf(RUN_CYCLE_HZ_MIN, RUN_CYCLE_HZ_MAX, smoothstep(0.0, 1.0, run_t))
    else:
        var walk_t := clampf(ratio / RUN_ENTER_SPEED_RATIO, 0.0, 1.0)
        cycle_hz = lerpf(WALK_CYCLE_HZ_MIN, WALK_CYCLE_HZ_MAX, smoothstep(0.0, 1.0, walk_t))
    if machinegun_running:
        cycle_hz *= MACHINEGUN_RUN_CYCLE_MULTIPLIER
    _directional_legs.speed_scale = float(frames.get_frame_count(action)) * cycle_hz / maxf(0.001, frames.get_animation_speed(action))
    _directional_legs.position = Vector2(
        0.0,
        float(_full_body_y_by_weapon.get(_rendered_weapon, PISTOL_VERTICAL_PREVIEW_BODY_Y)),
    )
    _directional_legs.scale = Vector2(stride_scale, stride_scale)
    _upper_clip.set_shader_parameter("cut_y", (STRIDE_SEAM_Y - _body.position.y) / _body.scale.y)
    _lower_clip.set_shader_parameter("cut_y", (STRIDE_SEAM_Y - _directional_legs.position.y) / _directional_legs.scale.y)
    _body.material = _upper_clip
    _directional_legs.visible = true

func _shoot_action_for_state(on_floor: bool, crouching: bool, locomoting_now: bool) -> String:
    if not _using_full_atlas:
        return ""
    if on_floor and crouching:
        if _rendered_weapon == "pistol":
            return ""
        if _animation_available("shoot_crouch"):
            return "shoot_crouch"

    var has_horizontal := absf(_aim_direction.x) > 0.25
    var has_vertical := absf(_aim_direction.y) > 0.25
    if has_vertical and has_horizontal:
        if _aim_direction.y < 0.0 and _animation_available("shoot_diag_up"):
            return "shoot_diag_up"
        if _aim_direction.y > 0.0 and _animation_available("shoot_diag_down"):
            return "shoot_diag_down"
    elif has_vertical:
        if _aim_direction.y < 0.0 and _animation_available("shoot_up"):
            return "shoot_up"
        if _aim_direction.y > 0.0 and _animation_available("shoot_down"):
            return "shoot_down"

    # Horizontal pistol fire stays on the clean locomotion/idle pose. The
    # authored v9/v10 firing silhouettes read like an SMG at game scale; Godot
    # already owns recoil and muzzle flash, so do not swap Matthias' body here.
    if _rendered_weapon == "pistol" and not has_vertical:
        return ""

    if locomoting_now:
        if (
            _rendered_weapon == "pistol"
            and _v10_ready_by_weapon.has(_rendered_weapon)
            and not has_vertical
            and _animation_available("move_fire")
        ):
            return "move_fire"
        return ""
    return "shoot" if _animation_available("shoot") else ""

func _apply_climb_visual() -> void:
    # Current strict-v6 atlases have no dedicated climb row yet. Prefer a real
    # "climb" animation automatically when a future atlas provides it; until
    # then sample jump -> land frames as a deterministic fallback so the
    # mechanic can ship independently from the next art pass.
    var animation := "climb" if _animation_available("climb") else "jump"
    if not _animation_available(animation):
        animation = "idle"
    if not _animation_available(animation):
        return
    if _body.animation != animation:
        _body.animation = animation
    _body.pause()
    var frame_count := _body.sprite_frames.get_frame_count(animation)
    if frame_count <= 0:
        return
    var sampled_progress := _climb_progress
    if animation == "jump" and _climb_progress > 0.72 and _animation_available("land"):
        animation = "land"
        if _body.animation != animation:
            _body.animation = animation
        frame_count = _body.sprite_frames.get_frame_count(animation)
        sampled_progress = (_climb_progress - 0.72) / 0.28
    _body.frame = clampi(int(floor(sampled_progress * float(frame_count))), 0, frame_count - 1)

func _resolve_action(speed: float, on_floor: bool, crouching: bool, vertical_speed: float) -> String:
    if not on_floor:
        if vertical_speed > 40.0 and _animation_available("fall"):
            return "fall"
        return "jump"
    if crouching:
        if speed > 0.08 and _animation_available("crouch_walk"):
            return "crouch_walk"
        return "crouch"
    # Hysteresis avoids walk/run ping-pong while acceleration hovers around the
    # threshold; once Matthias is running he keeps the stride until clearly slow.
    if _action == "run" and speed > RUN_EXIT_SPEED_RATIO:
        return "run"
    if speed > RUN_ENTER_SPEED_RATIO:
        return "run"
    if speed > 0.08:
        return "walk"
    return "idle"

func _build_nodes() -> void:
    _facing_root = Node2D.new()
    _facing_root.name = "FacingRoot"
    _facing_root.position = Vector2(0.0, PLAYER_FOOT_Y)
    add_child(_facing_root)
    _fx_root = Node2D.new()
    _fx_root.name = "FxRoot"
    _facing_root.add_child(_fx_root)

    _body = AnimatedSprite2D.new()
    _body.name = "CanonicalBody"
    _body.position = Vector2(0.0, -BODY_CENTER_TO_FOOT * BODY_SCALE)
    _body.scale = Vector2(BODY_SCALE, BODY_SCALE)
    _body.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    _body.visible = false
    _body.animation_finished.connect(_on_animation_finished)
    _body.frame_changed.connect(_on_body_frame_changed)
    _fx_root.add_child(_body)

    _directional_legs = AnimatedSprite2D.new()
    _directional_legs.name = "DirectionalStride"
    _directional_legs.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    _directional_legs.visible = false
    # Keep the lower-body overlay above the scene background. Its shader clips
    # away everything above the seam, so it cannot cover the torso or weapon.
    _directional_legs.z_index = 0
    _fx_root.add_child(_directional_legs)
    var clip_shader := Shader.new()
    clip_shader.code = STRIDE_CLIP_SHADER
    _upper_clip = ShaderMaterial.new()
    _upper_clip.shader = clip_shader
    _upper_clip.set_shader_parameter("upper", true)
    _lower_clip = ShaderMaterial.new()
    _lower_clip.shader = clip_shader
    _lower_clip.set_shader_parameter("upper", false)
    _directional_legs.material = _lower_clip

    _weapon_root = Node2D.new()
    _weapon_root.name = "WeaponRoot"
    # Muzzle offsets are expressed in grounded world pixels. The legacy
    # fallback is scaled explicitly in _sync_muzzle; strict atlases derive the
    # barrel tip directly from authored alpha, so this node stays 1:1.
    _weapon_root.scale = Vector2.ONE
    _fx_root.add_child(_weapon_root)
    _muzzle = Marker2D.new()
    _muzzle.name = "Muzzle"
    _weapon_root.add_child(_muzzle)
    _flash = Polygon2D.new()
    _flash.polygon = PackedVector2Array([Vector2.ZERO, Vector2(9,-3), Vector2(14,0), Vector2(9,3), Vector2.ZERO, Vector2(4,-7), Vector2(7,0), Vector2(4,7)])
    _flash.color = Color("ffd36a")
    _flash.visible = false
    _muzzle.add_child(_flash)


func _begin_atlas_bootstrap() -> void:
    if _bootstrap_complete:
        _install_or_request_weapon()
        return
    _body_ready = false
    _rendered_weapon = ""
    _body.visible = false
    _bootstrap_full_failures.clear()
    _bootstrap_run_failures.clear()
    _bootstrap_startup_pending = true

    # Keep the first frame on one critical request only. Starting all four large
    # full PNG banks together makes Web startup bandwidth/decode bound and can
    # leave the host on "Arrancando runtime Godot..." for tens of seconds.
    if _canonical_bank_ready(_weapon):
        _install_or_request_weapon()
        _bootstrap_startup_pending = false
        call_deferred("_begin_background_atlas_warmup")
        return

    _bootstrap_full_pending = 1
    _start_bootstrap_request(
        _weapon,
        String(FULL_ATLAS_URLS.get(_weapon, "")),
        "full-v6",
        0,
    )

func _begin_background_atlas_warmup() -> void:
    _background_full_queue.clear()
    for weapon_id in WEAPON_BOOTSTRAP_ORDER:
        if weapon_id == _weapon:
            continue
        if not _canonical_bank_ready(weapon_id):
            _background_full_queue.append(weapon_id)
        else:
            # Previously cached banks also need their optional gait warmed.
            call_deferred("_ensure_crouch_preview", weapon_id)
            call_deferred("_ensure_pistol_vertical_preview", weapon_id)
            call_deferred("_ensure_pistol_vertical_preview", weapon_id, true)

    _start_next_background_full_bank()

func _start_next_background_full_bank() -> void:
    _background_full_inflight_weapon = ""
    while not _background_full_queue.is_empty():
        var weapon_id: String = _background_full_queue.pop_front()
        if _canonical_bank_ready(weapon_id):
            continue
        _background_full_inflight_weapon = weapon_id
        _bootstrap_full_pending = 1
        _start_bootstrap_request(
            weapon_id,
            String(FULL_ATLAS_URLS.get(weapon_id, "")),
            "full-v6",
            0,
        )
        return
    _bootstrap_full_pending = 0
    _begin_run12_bootstrap()

func _begin_run12_bootstrap() -> void:
    if not RUN12_RUNTIME_PROMOTION_ENABLED:
        _finish_atlas_bootstrap()
        return
    var missing_run: Array[String] = []
    for weapon_id in WEAPON_BOOTSTRAP_ORDER:
        if (
            _full_frames_by_weapon.has(weapon_id)
            and _v9_ready_by_weapon.has(weapon_id)
            and not _run12_ready_by_weapon.has(weapon_id)
        ):
            missing_run.append(weapon_id)

    if missing_run.is_empty():
        _finish_atlas_bootstrap()
        return

    _bootstrap_run_pending = missing_run.size()
    for weapon_id in missing_run:
        _start_bootstrap_request(
            weapon_id,
            String(RUN12_ATLAS_URLS.get(weapon_id, "")),
            "run12-v22",
            0,
        )

func _start_bootstrap_request(
    weapon_id: String,
    url: String,
    layout: String,
    attempt: int,
) -> void:
    if url.is_empty():
        _settle_bootstrap_request(weapon_id, layout, false)
        return
    var request := HTTPRequest.new()
    request.timeout = ATLAS_DOWNLOAD_TIMEOUT_SECONDS
    request.name = "Bootstrap_%s_%s_%d" % [weapon_id, layout, attempt]
    add_child(request)
    _bootstrap_requests.append(request)
    request.request_completed.connect(
        _on_bootstrap_atlas_loaded.bind(weapon_id, layout, attempt, request)
    )
    if request.request(url) != OK:
        _dispose_bootstrap_request(request)
        _retry_or_settle_bootstrap(weapon_id, url, layout, attempt)

func _on_bootstrap_atlas_loaded(
    result: int,
    response_code: int,
    _headers: PackedStringArray,
    bytes: PackedByteArray,
    weapon_id: String,
    layout: String,
    attempt: int,
    request: HTTPRequest,
) -> void:
    _dispose_bootstrap_request(request)
    # A foreground request may already have admitted this exact bank. Do not
    # replace its SpriteFrames or regress to a fallback because of a stale retry.
    if layout == "full-v6" and _canonical_bank_ready(weapon_id):
        _install_canonical_if_selected(weapon_id)
        _settle_bootstrap_request(weapon_id, layout, true)
        return
    if result == HTTPRequest.RESULT_TIMEOUT:
        push_warning("Matthias atlas timeout: %s %s attempt %d" % [weapon_id, layout, attempt + 1])
    if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
        var url := String(
            FULL_ATLAS_URLS.get(weapon_id, "")
            if layout == "full-v6"
            else RUN12_ATLAS_URLS.get(weapon_id, "")
        )
        _retry_or_settle_bootstrap(weapon_id, url, layout, attempt)
        return

    var image := _decode_raster(bytes)
    if image == null:
        var url := String(
            FULL_ATLAS_URLS.get(weapon_id, "")
            if layout == "full-v6"
            else RUN12_ATLAS_URLS.get(weapon_id, "")
        )
        _retry_or_settle_bootstrap(weapon_id, url, layout, attempt)
        return

    var accepted := false
    if layout == "full-v6":
        accepted = _admit_v6_bank(image, bytes, weapon_id)
    elif layout == "run12-v22":
        accepted = _append_run12_frames(weapon_id, image)
        if accepted:
            _run12_ready_by_weapon[weapon_id] = true

    if accepted:
        if layout == "full-v6":
            # Also replace an already visible legacy bank; visibility alone is
            # not evidence that the canonical bank is installed.
            _install_canonical_if_selected(weapon_id)
        _settle_bootstrap_request(weapon_id, layout, true)
        return

    var retry_url := String(
        FULL_ATLAS_URLS.get(weapon_id, "")
        if layout == "full-v6"
        else RUN12_ATLAS_URLS.get(weapon_id, "")
    )
    _retry_or_settle_bootstrap(weapon_id, retry_url, layout, attempt)

func _retry_or_settle_bootstrap(
    weapon_id: String,
    url: String,
    layout: String,
    attempt: int,
) -> void:
    if attempt < BOOTSTRAP_RETRY_LIMIT:
        call_deferred("_start_bootstrap_request", weapon_id, url, layout, attempt + 1)
        return
    _settle_bootstrap_request(weapon_id, layout, false)

func _settle_bootstrap_request(weapon_id: String, layout: String, accepted: bool) -> void:
    if layout == "full-v6":
        if not accepted and not _bootstrap_full_failures.has(weapon_id):
            _bootstrap_full_failures.append(weapon_id)
        _bootstrap_full_pending = maxi(0, _bootstrap_full_pending - 1)
        if _bootstrap_full_pending == 0:
            if _bootstrap_startup_pending:
                _bootstrap_startup_pending = false
                if not _body_ready:
                    # A failed critical request gets the normal fallback/request
                    # path immediately; background warmup must never gate it.
                    _install_or_request_weapon()
                call_deferred("_begin_background_atlas_warmup")
            else:
                if weapon_id == _background_full_inflight_weapon:
                    _background_full_inflight_weapon = ""
                if not accepted and weapon_id == _weapon and not _body_ready:
                    # A pickup can race the background request. If that request
                    # exhausts its retries, hand ownership back to the normal
                    # foreground path so the authored fallback/CDN error handling
                    # can recover instead of leaving Matthias hidden forever.
                    call_deferred("_install_or_request_weapon")
                _start_next_background_full_bank()
        return

    if layout == "run12-v22":
        if not accepted and not _bootstrap_run_failures.has(weapon_id):
            _bootstrap_run_failures.append(weapon_id)
        _bootstrap_run_pending = maxi(0, _bootstrap_run_pending - 1)
        if _bootstrap_run_pending == 0:
            _finish_atlas_bootstrap()

func _dispose_bootstrap_request(request: HTTPRequest) -> void:
    _bootstrap_requests.erase(request)
    if is_instance_valid(request):
        request.queue_free()

func _finish_atlas_bootstrap() -> void:
    _bootstrap_complete = true
    if not _bootstrap_full_failures.is_empty():
        push_warning(
            "Matthias bootstrap missing full banks: %s"
            % [", ".join(_bootstrap_full_failures)]
        )
    if not _bootstrap_run_failures.is_empty():
        push_warning(
            "Matthias bootstrap missing optional run12 overlays: %s"
            % [", ".join(_bootstrap_run_failures)]
        )
    _install_or_request_weapon()
    queue_redraw()

func _install_or_request_weapon() -> void:
    if _full_frames_by_weapon.has(_weapon):
        var frames: SpriteFrames = _full_frames_by_weapon[_weapon]
        if not _body_ready or _rendered_weapon != _weapon or _body.sprite_frames != frames:
            _install_frames(frames, true)
        return

    if _fallback_frames_by_weapon.has(_weapon):
        _install_frames(_fallback_frames_by_weapon[_weapon], false)
        return

    var full_url := String(FULL_ATLAS_URLS.get(_weapon, ""))
    if not full_url.is_empty():
        if _background_full_inflight_weapon == _weapon:
            # The background request already owns this bank. Keep the old weapon
            # hidden; _on_bootstrap_atlas_loaded() installs it as soon as decoding
            # completes instead of starting a duplicate foreground download.
            return
        if _atlas_request == null:
            _request_atlas(_weapon, full_url, "full-v6")
        # Background warmup normally has non-default banks in memory before a
        # pickup. If a pickup beats warmup or the CDN misses, set_weapon() hides
        # the old bank rather than showing the wrong weapon during this request.
        return

    if _weapon == "pistol":
        if _legacy_pistol_frames != null:
            _install_frames(_legacy_pistol_frames, false)
            return
        if _atlas_request == null:
            _request_atlas("pistol", LEGACY_PISTOL_ATLAS_URL, "legacy-pistol")
        return

    if _fallback_frames_by_weapon.has(_weapon):
        _install_frames(_fallback_frames_by_weapon[_weapon], false)
        return
    _ensure_master()

func _ensure_run12_locomotion(weapon_id: String) -> void:
    if not RUN12_RUNTIME_PROMOTION_ENABLED:
        return
    if _run12_ready_by_weapon.has(weapon_id):
        return
    if _atlas_request != null or not _v9_ready_by_weapon.has(weapon_id):
        return
    if not _full_frames_by_weapon.has(weapon_id):
        return
    var url := String(RUN12_ATLAS_URLS.get(weapon_id, ""))
    if url.is_empty():
        return
    _request_atlas(weapon_id, url, "run12-v22")

func _ensure_v10_locomotion(weapon_id: String) -> void:
    if not V10_RUNTIME_PROMOTION_ENABLED:
        return
    if weapon_id != "pistol" or _v10_ready_by_weapon.has(weapon_id):
        return
    if _atlas_request != null or not _v9_ready_by_weapon.has(weapon_id):
        return
    if not _full_frames_by_weapon.has(weapon_id):
        return
    _request_atlas(weapon_id, V10_PISTOL_ATLAS_URL, "locomotion-v10")

func _ensure_directional_source(weapon_id: String) -> void:
    if _v6_sha_by_weapon.has(weapon_id) or _v9_ready_by_weapon.has(weapon_id) or _directional_ready_by_weapon.has(weapon_id):
        return
    if not _full_frames_by_weapon.has(weapon_id) or _atlas_request != null:
        return
    var url := String(DIRECTIONAL_ATLAS_URLS.get(weapon_id, ""))
    if url.is_empty():
        return
    _request_atlas(weapon_id, url, "directional-v8")

func _request_atlas(weapon_id: String, url: String, layout: String) -> void:
    if _atlas_request != null:
        return
    _atlas_request_weapon = weapon_id
    _atlas_request_layout = layout
    _atlas_request = HTTPRequest.new()
    _atlas_request.timeout = ATLAS_DOWNLOAD_TIMEOUT_SECONDS
    add_child(_atlas_request)
    _atlas_request.request_completed.connect(_on_atlas_loaded)
    if _atlas_request.request(url) != OK:
        _atlas_request.queue_free()
        _atlas_request = null
        _atlas_request_weapon = ""
        _atlas_request_layout = ""
        if layout == "run12-v22":
            push_warning("Matthias run12 v22 request could not start; keeping eight-frame run")
            _resume_selected_weapon_after_optional_atlas()
            return
        if layout == "locomotion-v10":
            push_warning("Matthias v10 locomotion request could not start; keeping strict-v9")
            _resume_selected_weapon_after_optional_atlas()
            return
        if layout == "full-v6-recovery":
            push_warning("Matthias canonical recovery could not start: %s; retaining playable bank" % weapon_id)
            _resume_selected_weapon_after_optional_atlas()
            return
        if layout in ["full-v6", "full-v7-source"] and _request_full_fallback(weapon_id):
            return
        _ensure_master()

func _on_atlas_loaded(result: int, response_code: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
    var requested_weapon := _atlas_request_weapon
    var requested_layout := _atlas_request_layout
    if _atlas_request != null:
        _atlas_request.queue_free()
        _atlas_request = null
    _atlas_request_weapon = ""
    _atlas_request_layout = ""
    # Canonical always wins, even if a legacy request completes later. In
    # particular never overwrite its frames while leaving the v9 scale flags set.
    if (
        requested_layout in ["full-v6", "full-v6-recovery", "full-v7-source", "full", "legacy-pistol"]
        and _canonical_bank_ready(requested_weapon)
    ):
        _install_canonical_if_selected(requested_weapon)
        _resume_selected_weapon_after_optional_atlas()
        return
    if result == HTTPRequest.RESULT_TIMEOUT:
        push_warning("Matthias active atlas timeout: %s %s" % [requested_weapon, requested_layout])

    if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
        if requested_layout == "full-v6-recovery":
            push_warning("Matthias canonical recovery HTTP failure: %s (%s/%s); retaining playable bank" % [requested_weapon, result, response_code])
            _resume_selected_weapon_after_optional_atlas()
            return
        if requested_layout == "run12-v22":
            push_warning("Matthias run12 v22 download failed; keeping eight-frame run")
            _resume_selected_weapon_after_optional_atlas()
            return
        if requested_layout == "locomotion-v10":
            push_warning("Matthias v10 locomotion download failed; keeping strict-v9")
            _resume_selected_weapon_after_optional_atlas()
            return
        if requested_layout in ["full-v6", "full-v7-source"] and _request_full_fallback(requested_weapon):
            return
        _ensure_master()
        return
    var image := _decode_raster(bytes)
    if image == null:
        if requested_layout == "full-v6-recovery":
            push_warning("Matthias canonical recovery decode failure: %s; retaining playable bank" % requested_weapon)
            _resume_selected_weapon_after_optional_atlas()
            return
        if requested_layout == "run12-v22":
            push_warning("Matthias run12 v22 PNG decode failed; keeping eight-frame run")
            _resume_selected_weapon_after_optional_atlas()
            return
        if requested_layout == "locomotion-v10":
            push_warning("Matthias v10 locomotion PNG decode failed; keeping strict-v9")
            _resume_selected_weapon_after_optional_atlas()
            return
        if requested_layout in ["full-v6", "full-v7-source"] and _request_full_fallback(requested_weapon):
            return
        _ensure_master()
        return

    var frames: SpriteFrames
    if requested_layout in ["full-v6", "full-v6-recovery", "full"]:
        if _admit_v6_bank(image, bytes, requested_weapon):
            frames = _full_frames_by_weapon[requested_weapon]
        else:
            if requested_layout == "full-v6-recovery":
                push_warning("Matthias canonical recovery rejected: %s; retaining playable bank" % requested_weapon)
                _resume_selected_weapon_after_optional_atlas()
                return
            if requested_layout == "full-v6" and _request_full_fallback(requested_weapon):
                return
            _ensure_master()
            return

    elif requested_layout == "run12-v22":
        var run_phase := 0.0
        var preserve_run_phase := (
            requested_weapon == _weapon
            and _body_ready
            and _action == "run"
            and _animation_available("run")
        )
        if preserve_run_phase:
            run_phase = _locomotion_phase()
        if _append_run12_frames(requested_weapon, image):
            _run12_ready_by_weapon[requested_weapon] = true
            if requested_weapon == _weapon:
                _install_frames(_full_frames_by_weapon[requested_weapon], true)
                if preserve_run_phase and _action == "run":
                    _restore_locomotion_phase(run_phase)
        else:
            push_warning("Matthias run12 v22 atlas rejected for %s; keeping eight-frame run" % requested_weapon)
        _resume_selected_weapon_after_optional_atlas()
        return

    elif requested_layout == "locomotion-v10":
        if _append_v10_locomotion_frames(requested_weapon, image):
            _v10_ready_by_weapon[requested_weapon] = true
            if requested_weapon == _weapon:
                _install_frames(_full_frames_by_weapon[requested_weapon], true)
        else:
            push_warning("Matthias strict-v10 locomotion atlas rejected; keeping strict-v9")
        _resume_selected_weapon_after_optional_atlas()
        return

    elif requested_layout == "directional-v8":
        if image.get_size() == DIRECTIONAL_ATLAS_SIZE and _append_directional_atlas_frames(requested_weapon, image):
            _directional_ready_by_weapon[requested_weapon] = true
            if requested_weapon == _weapon:
                _sync_muzzle()
        else:
            push_warning(
                "Matthias directional v8 atlas invalid for %s: %s"
                % [requested_weapon, image.get_size()]
            )
        _resume_selected_weapon_after_optional_atlas()
        return

    if requested_layout == "directional-v7-source":
        if image.get_size() == V7_SOURCE_SIZE and _append_directional_source_frames(requested_weapon, image):
            _directional_ready_by_weapon[requested_weapon] = true
            if requested_weapon == _weapon:
                _sync_muzzle()
        else:
            push_warning("Matthias directional v7 source invalid for %s" % requested_weapon)
        if requested_weapon != _weapon:
            call_deferred("_install_or_request_weapon")
        return

    if requested_layout == "full-v7-source":
        var render_image := _normalize_v7_source(image)
        if render_image == null:
            if _request_full_fallback(requested_weapon):
                return
        else:
            frames = _build_full_frames(render_image, requested_weapon, true)
            if frames != null:
                var body_y := _full_body_y_for_atlas(render_image)
                _full_frames_by_weapon[requested_weapon] = frames
                _full_body_y_by_weapon[requested_weapon] = body_y
                _full_muzzle_by_weapon[requested_weapon] = _full_muzzle_positions_for_atlas(render_image, body_y, true, requested_weapon)
    elif requested_layout == "legacy-pistol":
        frames = _build_legacy_pistol_frames(image)
        if frames != null:
            _legacy_pistol_frames = frames

    if requested_weapon == _weapon and frames != null:
        _install_frames(frames, requested_layout in ["full-v6", "full-v6-recovery", "full-v7-source", "full"])
    else:
        _install_or_request_weapon()

func _request_full_fallback(weapon_id: String) -> bool:
    var fallback_url := String(FULL_ATLAS_FALLBACK_URLS.get(weapon_id, ""))
    if fallback_url.is_empty():
        return false
    _request_atlas(weapon_id, fallback_url, "full")
    return true

func _normalize_v7_source(image: Image) -> Image:
    if image.get_size() != V7_SOURCE_SIZE:
        push_error("Matthias v7 source has invalid dimensions: %s, expected %s" % [image.get_size(), V7_SOURCE_SIZE])
        return null
    var normalized: Image = image.duplicate() as Image
    if normalized == null:
        return null
    normalized.resize(FULL_ATLAS_SIZE.x, FULL_ATLAS_SIZE.y, Image.INTERPOLATE_LANCZOS)
    if normalized.get_size() != FULL_ATLAS_SIZE:
        push_error("Matthias v7 normalization failed: %s" % [normalized.get_size()])
        return null
    return normalized

func _append_directional_atlas_frames(weapon_id: String, image: Image) -> bool:
    if image.get_size() != DIRECTIONAL_ATLAS_SIZE or not _full_frames_by_weapon.has(weapon_id):
        return false
    var frames: SpriteFrames = _full_frames_by_weapon[weapon_id]
    var atlas_texture := ImageTexture.create_from_image(image)
    var body_y_by_action := {}

    for action in ["shoot", "shoot_up", "shoot_down", "shoot_crouch"]:
        var row := int(DIRECTIONAL_ACTION_ROWS[action])
        if frames.has_animation(action):
            frames.remove_animation(action)
        frames.add_animation(action)
        frames.set_animation_loop(action, false)
        frames.set_animation_speed(action, DIRECTIONAL_SHOOT_FPS)
        var anchors: Array = []
        for column in range(DIRECTIONAL_ATLAS_COLUMNS):
            var texture := AtlasTexture.new()
            texture.atlas = atlas_texture
            texture.region = Rect2(
                column * DIRECTIONAL_ATLAS_CELL_SIZE,
                row * DIRECTIONAL_ATLAS_CELL_SIZE,
                DIRECTIONAL_ATLAS_CELL_SIZE,
                DIRECTIONAL_ATLAS_CELL_SIZE,
            )
            frames.add_frame(action, texture)
            anchors.append(_directional_body_y_for_cell(image, row, column))
        body_y_by_action[action] = anchors

    _directional_body_y_by_weapon[weapon_id] = body_y_by_action
    return true

func _directional_body_y_for_cell(image: Image, row: int, column: int) -> float:
    var cell := image.get_region(Rect2i(
        column * DIRECTIONAL_ATLAS_CELL_SIZE,
        row * DIRECTIONAL_ATLAS_CELL_SIZE,
        DIRECTIONAL_ATLAS_CELL_SIZE,
        DIRECTIONAL_ATLAS_CELL_SIZE,
    ))
    # Scan only the left half/lower body. Downward muzzle flashes and rockets can
    # extend below the boots on the right; they must never become the ground anchor.
    var foot_y := -1
    var x_end := int(round(float(DIRECTIONAL_ATLAS_CELL_SIZE) * 0.50))
    var y_start := int(round(float(DIRECTIONAL_ATLAS_CELL_SIZE) * 0.45))
    for y in range(y_start, DIRECTIONAL_ATLAS_CELL_SIZE):
        for x in range(0, x_end):
            if cell.get_pixel(x, y).a >= 0.10:
                foot_y = maxi(foot_y, y)
    if foot_y < 0:
        var used := cell.get_used_rect()
        if used.size == Vector2i.ZERO:
            return -BODY_CENTER_TO_FOOT * BODY_SCALE
        foot_y = used.position.y + used.size.y
    return -(float(foot_y) - float(DIRECTIONAL_ATLAS_CELL_SIZE) * 0.5) * DIRECTIONAL_BODY_SCALE

func _append_directional_source_frames(weapon_id: String, image: Image) -> bool:
    if not _full_frames_by_weapon.has(weapon_id):
        return false
    var spec_value = DIRECTIONAL_SOURCE_RECTS.get(weapon_id, {})
    if typeof(spec_value) != TYPE_DICTIONARY:
        return false
    var spec: Dictionary = spec_value
    var frames: SpriteFrames = _full_frames_by_weapon[weapon_id]
    var body_y := float(_full_body_y_by_weapon.get(weapon_id, -BODY_CENTER_TO_FOOT * BODY_SCALE))
    var target_foot_y := clampf(
        float(FULL_ATLAS_CELL_SIZE) * 0.5 - body_y / BODY_SCALE,
        156.0,
        float(FULL_ATLAS_CELL_SIZE - 6),
    )
    var muzzle_map: Dictionary = _full_muzzle_by_weapon.get(weapon_id, {}).duplicate(true)

    for action in ["shoot_up", "shoot_down"]:
        if frames.has_animation(action):
            frames.remove_animation(action)
        frames.add_animation(action)
        frames.set_animation_loop(action, false)
        frames.set_animation_speed(action, DIRECTIONAL_SHOOT_FPS)
        var muzzles: Array = []
        var rects: Array = spec.get(action, [])
        for rect_value in rects:
            var source_rect: Rect2i = rect_value
            var normalized := _directional_frame_from_source(image, source_rect, target_foot_y)
            if normalized == null:
                continue
            frames.add_frame(action, ImageTexture.create_from_image(normalized))
            muzzles.append(_muzzle_from_directional_frame(normalized, body_y, weapon_id))
        if frames.get_frame_count(action) <= 0:
            frames.remove_animation(action)
            return false
        muzzle_map[action] = muzzles

    _full_muzzle_by_weapon[weapon_id] = muzzle_map
    return true

func _directional_frame_from_source(image: Image, source_rect: Rect2i, target_foot_y: float) -> Image:
    var x0 := maxi(0, source_rect.position.x)
    var y0 := maxi(0, source_rect.position.y)
    var x1 := mini(image.get_width(), source_rect.position.x + source_rect.size.x)
    var y1 := mini(image.get_height(), source_rect.position.y + source_rect.size.y)
    if x1 <= x0 or y1 <= y0:
        return null
    var crop := image.get_region(Rect2i(x0, y0, x1 - x0, y1 - y0))
    var used := crop.get_used_rect()
    if used.size == Vector2i.ZERO:
        return null
    crop = crop.get_region(used)

    # Preserve the scale the source would have had in a 2048px-wide strict
    # atlas, but fit oversized weapons inside one 256px Godot frame.
    var scale_factor := float(FULL_ATLAS_SIZE.x) / float(V7_SOURCE_SIZE.x)
    scale_factor = minf(
        scale_factor,
        float(FULL_ATLAS_CELL_SIZE - 10) / float(maxi(1, crop.get_width())),
    )
    scale_factor = minf(
        scale_factor,
        float(maxi(80, int(target_foot_y) - 6)) / float(maxi(1, crop.get_height())),
    )
    var scaled_size := Vector2i(
        maxi(1, int(round(float(crop.get_width()) * scale_factor))),
        maxi(1, int(round(float(crop.get_height()) * scale_factor))),
    )
    crop.resize(scaled_size.x, scaled_size.y, Image.INTERPOLATE_LANCZOS)

    var canvas := Image.create(
        FULL_ATLAS_CELL_SIZE,
        FULL_ATLAS_CELL_SIZE,
        false,
        Image.FORMAT_RGBA8,
    )
    canvas.fill(Color(0.0, 0.0, 0.0, 0.0))
    var foot_y := clampi(
        int(round(target_foot_y)),
        scaled_size.y + 2,
        FULL_ATLAS_CELL_SIZE - 2,
    )
    var destination := Vector2i(
        int(round(float(FULL_ATLAS_CELL_SIZE - scaled_size.x) * 0.5)),
        foot_y - scaled_size.y,
    )
    canvas.blit_rect(crop, Rect2i(Vector2i.ZERO, scaled_size), destination)
    return canvas

func _muzzle_from_directional_frame(image: Image, body_y: float, weapon_id: String) -> Vector2:
    var used := image.get_used_rect()
    if used.size == Vector2i.ZERO:
        return Vector2.ZERO
    var tip_x := -1
    for y in range(used.position.y, used.position.y + used.size.y):
        for x in range(used.position.x, used.position.x + used.size.x):
            if image.get_pixel(x, y).a >= MUZZLE_SCAN_ALPHA:
                tip_x = maxi(tip_x, x)
    if tip_x < 0:
        return Vector2.ZERO
    var y_samples: Array[int] = []
    var cluster_x_start := maxi(used.position.x, tip_x - 8)
    for y in range(used.position.y, used.position.y + used.size.y):
        for x in range(cluster_x_start, tip_x + 1):
            if image.get_pixel(x, y).a >= MUZZLE_SCAN_ALPHA:
                y_samples.append(y)
                break
    if y_samples.is_empty():
        return Vector2.ZERO
    y_samples.sort()
    var tip_y := float(y_samples[int(y_samples.size() / 2)])
    var forward_pad := float(MUZZLE_TIP_FORWARD_PX.get(weapon_id, MUZZLE_TIP_PAD_PX))
    return Vector2(
        (float(tip_x) + forward_pad - FULL_ATLAS_CELL_SIZE * 0.5) * BODY_SCALE,
        body_y + (tip_y - FULL_ATLAS_CELL_SIZE * 0.5) * BODY_SCALE,
    )

func _decode_raster(bytes: PackedByteArray) -> Image:
    var image := Image.new()
    if image.load_png_from_buffer(bytes) == OK:
        return image
    image = Image.new()
    if image.load_webp_from_buffer(bytes) == OK:
        return image
    return null

func _repair_distorted_shoot_frames(image: Image, weapon_id: String) -> Image:
    if not SHOOT_FACE_REPAIR_CUT_X.has(weapon_id):
        return image

    var repaired: Image = image.duplicate() as Image
    if repaired == null:
        return image

    var shoot_spec: Dictionary = FULL_ACTIONS["shoot"]
    var shoot_row := int(shoot_spec["row"])
    var shoot_count := int(shoot_spec["count"])
    var cut_x := int(SHOOT_FACE_REPAIR_CUT_X[weapon_id])
    for frame_index in range(shoot_count):
        var source_index := int(SHOOT_FACE_REPAIR_SOURCE_FRAMES[frame_index])
        var source_rect := Rect2i(
            source_index * FULL_ATLAS_CELL_SIZE,
            shoot_row * FULL_ATLAS_CELL_SIZE,
            cut_x,
            FULL_ATLAS_CELL_SIZE,
        )
        repaired.blit_rect(
            image,
            source_rect,
            Vector2i(
                frame_index * FULL_ATLAS_CELL_SIZE,
                shoot_row * FULL_ATLAS_CELL_SIZE,
            ),
        )
    return repaired


func _append_run12_frames(weapon_id: String, image: Image) -> bool:
    var columns := int(RUN_OVERLAY_COLUMNS.get(weapon_id, RUN12_ATLAS_COLUMNS))
    var expected_size := Vector2i(columns * RUN12_ATLAS_CELL_SIZE, RUN12_ATLAS_CELL_SIZE)
    if image.get_size() != expected_size or not _full_frames_by_weapon.has(weapon_id):
        return false
    var frames: SpriteFrames = _full_frames_by_weapon[weapon_id]
    var atlas_texture := ImageTexture.create_from_image(image)
    if frames.has_animation("run"):
        frames.remove_animation("run")
    frames.add_animation("run")
    frames.set_animation_loop("run", true)
    frames.set_animation_speed("run", RUN12_FPS)
    for frame_index in range(columns):
        var texture := AtlasTexture.new()
        texture.atlas = atlas_texture
        texture.region = Rect2(
            frame_index * RUN12_ATLAS_CELL_SIZE,
            0,
            RUN12_ATLAS_CELL_SIZE,
            RUN12_ATLAS_CELL_SIZE,
        )
        frames.add_frame("run", texture)
    return frames.get_frame_count("run") == columns

func _append_v10_locomotion_frames(weapon_id: String, image: Image) -> bool:
    if weapon_id != "pistol" or image.get_size() != V10_ATLAS_SIZE:
        return false
    if not _full_frames_by_weapon.has(weapon_id):
        return false

    # Validate every used cell before mutating the live v9 SpriteFrames object.
    for action in V10_ACTION_ORDER:
        var spec: Dictionary = V10_ACTIONS[action]
        var row := int(spec["row"])
        var count := int(spec["count"])
        for frame_index in range(count):
            var rect := Rect2i(
                frame_index * V10_ATLAS_CELL_SIZE,
                row * V10_ATLAS_CELL_SIZE,
                V10_ATLAS_CELL_SIZE,
                V10_ATLAS_CELL_SIZE,
            )
            if image.get_region(rect).get_used_rect().size == Vector2i.ZERO:
                push_warning("Strict Matthias v10 contains empty cell %s/%d" % [action, frame_index])
                return false

    var frames: SpriteFrames = _full_frames_by_weapon[weapon_id]
    var atlas_texture := ImageTexture.create_from_image(image)
    for action in V10_ACTION_ORDER:
        var spec: Dictionary = V10_ACTIONS[action]
        if frames.has_animation(action):
            frames.remove_animation(action)
        frames.add_animation(action)
        frames.set_animation_loop(action, bool(spec["loop"]))
        frames.set_animation_speed(action, float(spec["fps"]))
        var row := int(spec["row"])
        for frame_index in range(int(spec["count"])):
            var texture := AtlasTexture.new()
            texture.atlas = atlas_texture
            texture.region = Rect2(
                frame_index * V10_ATLAS_CELL_SIZE,
                row * V10_ATLAS_CELL_SIZE,
                V10_ATLAS_CELL_SIZE,
                V10_ATLAS_CELL_SIZE,
            )
            frames.add_frame(action, texture)
    return true

func _select_v9_run_source_row(image: Image, weapon_id: String) -> int:
    return MatthiasMotion.select_run_source_row(image, weapon_id, int(V9_ACTIONS["run"]["row"]), int(V9_ACTIONS["walk"]["row"]), V9_ATLAS_CELL_SIZE, V9_ATLAS_COLUMNS, V9_ATLAS_COLUMNS, RUN_LEG_MOTION_SAMPLE_STEP, RUN_LEG_PIXEL_DIFF, RUN_LEG_MOTION_MIN_DIFF, RUN_LEG_MOTION_RELATIVE_GAIN, RUN_LEG_MOTION_MIN_SCORE)


# A generation can preserve the 416px grid and scale while changing the
# amount of transparent padding below the boots. Establish one stable
# vertical pivot per bank from the median idle silhouette's bottom edge.
# Only eight small half-cells are inspected at admission, never during play.
# Using the idle row avoids muzzle flashes, airborne poses and death effects;
# a fixed pivot preserves the authored relative motion of all other rows.
func _measure_v9_body_y(image: Image, weapon_id: String) -> float:
    var half_cell := V9_ATLAS_CELL_SIZE >> 1
    if image == null or image.get_width() != V9_ATLAS_SIZE.x or image.get_height() < V9_ATLAS_CELL_SIZE:
        return V9_BODY_Y
    var foot_lines: Array[int] = []
    for column in range(V9_ATLAS_COLUMNS):
        var lower_idle := image.get_region(Rect2i(
            column * V9_ATLAS_CELL_SIZE, half_cell, V9_ATLAS_CELL_SIZE, half_cell
        ))
        var used := lower_idle.get_used_rect()
        # A tiny isolated speck or an empty cell is not a boot silhouette.
        if used.size.x < 8 or used.size.y < 8:
            continue
        foot_lines.append(half_cell + used.end.y)
    if foot_lines.size() < 5:
        push_warning("Matthias idle foot line unavailable for %s; retaining nominal anchor" % weapon_id)
        return V9_BODY_Y
    foot_lines.sort()
    var middle := foot_lines.size() >> 1
    var foot_y := float(foot_lines[middle])
    if foot_lines.size() % 2 == 0:
        foot_y = (float(foot_lines[middle - 1]) + foot_y) * 0.5
    var body_y := -(foot_y - float(half_cell)) * V9_BODY_SCALE
    print("Matthias atlas foot anchor: weapon=%s measured=%s nominal=%s body_y=%s" % [
        weapon_id, foot_y, V9_PACKED_FOOT_Y, body_y
    ])
    return body_y

func _build_v9_frames(image: Image, weapon_id: String = "") -> SpriteFrames:
    if image.get_size() != V9_ATLAS_SIZE:
        push_error(
            "Strict Matthias runtime atlas has invalid dimensions: %s, expected %s"
            % [image.get_size(), V9_ATLAS_SIZE]
        )
        return null

    var atlas_texture := ImageTexture.create_from_image(image)
    var frames := SpriteFrames.new()
    frames.remove_animation("default")
    for action in V9_ACTION_ORDER:
        var spec: Dictionary = V9_ACTIONS[action]
        frames.add_animation(action)
        frames.set_animation_loop(action, bool(spec["loop"]))
        frames.set_animation_speed(action, float(spec["fps"]))
        var row := int(spec["row"])
        if action == "run":
            row = _select_v9_run_source_row(image, weapon_id)
        var weapon_overrides_value = V9_ACTION_FRAME_COUNT_OVERRIDES.get(weapon_id, {})
        var weapon_overrides: Dictionary = (
            weapon_overrides_value
            if typeof(weapon_overrides_value) == TYPE_DICTIONARY
            else {}
        )
        var frame_count := int(weapon_overrides.get(action, V9_ATLAS_COLUMNS))
        for frame_index in range(frame_count):
            var rect := Rect2i(
                frame_index * V9_ATLAS_CELL_SIZE,
                row * V9_ATLAS_CELL_SIZE,
                V9_ATLAS_CELL_SIZE,
                V9_ATLAS_CELL_SIZE,
            )
            # Empty/guard/cell validation is a publish-time CI gate. Re-scanning
            # all 144 cells here copies and inspects the full 3328x7488 image on
            # the web main thread and can freeze gameplay when an atlas lands.
            var texture := AtlasTexture.new()
            texture.atlas = atlas_texture
            texture.region = Rect2(rect)
            frames.add_frame(action, texture)
    return frames

func _build_full_frames(image: Image, weapon_id: String, directional_shoot: bool) -> SpriteFrames:
    if image.get_size() != FULL_ATLAS_SIZE:
        push_error("Strict Matthias atlas has invalid dimensions: %s, expected %s" % [image.get_size(), FULL_ATLAS_SIZE])
        return null

    var atlas_texture := ImageTexture.create_from_image(image)
    var frames := SpriteFrames.new()
    frames.remove_animation("default")
    for action in FULL_ACTION_ORDER:
        var spec: Dictionary = FULL_ACTIONS[action]
        frames.add_animation(action)
        frames.set_animation_loop(action, bool(spec["loop"]))
        frames.set_animation_speed(action, float(spec["fps"]))
        var row := int(spec["row"])
        if action == "shoot" and directional_shoot:
            _append_animation_columns(frames, action, atlas_texture, row, DIRECTIONAL_SHOOT_COLUMNS["shoot"])
            continue
        if action == "run":
            row = _select_run_source_row(image)
        for frame_index in range(int(spec["count"])):
            # Generated contact sheets can occasionally contain a transparent
            # first cell. Never let a blank authored frame become Matthias' idle.
            if not _cell_has_visible_pixels(image, row, frame_index):
                continue
            var texture := AtlasTexture.new()
            texture.atlas = atlas_texture
            texture.region = Rect2(
                frame_index * FULL_ATLAS_CELL_SIZE,
                row * FULL_ATLAS_CELL_SIZE,
                FULL_ATLAS_CELL_SIZE,
                FULL_ATLAS_CELL_SIZE,
            )
            frames.add_frame(action, texture)

    if directional_shoot:
        frames.add_animation("shoot_up")
        frames.set_animation_loop("shoot_up", false)
        frames.set_animation_speed("shoot_up", DIRECTIONAL_SHOOT_FPS)
        _append_animation_columns(frames, "shoot_up", atlas_texture, DIRECTIONAL_SHOOT_ROW, DIRECTIONAL_SHOOT_COLUMNS["shoot_up"])
        frames.add_animation("shoot_down")
        frames.set_animation_loop("shoot_down", false)
        frames.set_animation_speed("shoot_down", DIRECTIONAL_SHOOT_FPS)
        _append_animation_columns(frames, "shoot_down", atlas_texture, DIRECTIONAL_SHOOT_ROW, DIRECTIONAL_SHOOT_COLUMNS["shoot_down"])
        frames.add_animation("shoot_crouch")
        frames.set_animation_loop("shoot_crouch", false)
        frames.set_animation_speed("shoot_crouch", DIRECTIONAL_SHOOT_FPS)
        _append_animation_columns(frames, "shoot_crouch", atlas_texture, int(FULL_ACTIONS["crouch"]["row"]), CROUCH_SHOOT_COLUMNS)

    if frames.get_frame_count("idle") <= 0:
        for fallback_action in ["walk", "run", "jump"]:
            if frames.get_frame_count(fallback_action) > 0:
                frames.add_frame("idle", frames.get_frame_texture(fallback_action, 0))
                break

    return frames

func _append_animation_columns(frames: SpriteFrames, animation: String, atlas_texture: Texture2D, row: int, columns: Array) -> void:
    for column_value in columns:
        var column := int(column_value)
        if column < 0 or column >= FULL_ATLAS_COLUMNS:
            continue
        var texture := AtlasTexture.new()
        texture.atlas = atlas_texture
        texture.region = Rect2(
            column * FULL_ATLAS_CELL_SIZE,
            row * FULL_ATLAS_CELL_SIZE,
            FULL_ATLAS_CELL_SIZE,
            FULL_ATLAS_CELL_SIZE,
        )
        frames.add_frame(animation, texture)

func _full_body_y_for_atlas(image: Image) -> float:
    # Strict 256px cells are intentionally consumed as-authored, but their
    # visible feet do not share the legacy 192px normalized pivot. Derive one
    # stable grounded foot line per atlas and move only the Sprite2D node; this
    # preserves every authored pixel while keeping Matthias on top of platforms.
    var foot_samples: Array[int] = []
    for action in ["idle", "walk", "run", "crouch"]:
        var spec: Dictionary = FULL_ACTIONS[action]
        var row := int(spec["row"])
        if action == "run":
            row = _select_run_source_row(image)
        for frame_index in range(int(spec["count"])):
            var rect := Rect2i(
                frame_index * FULL_ATLAS_CELL_SIZE,
                row * FULL_ATLAS_CELL_SIZE,
                FULL_ATLAS_CELL_SIZE,
                FULL_ATLAS_CELL_SIZE,
            )
            var used := image.get_region(rect).get_used_rect()
            if used.size == Vector2i.ZERO:
                continue
            foot_samples.append(used.position.y + used.size.y)

    if foot_samples.is_empty():
        return -BODY_CENTER_TO_FOOT * BODY_SCALE
    foot_samples.sort()
    var foot_y := float(foot_samples[int(foot_samples.size() / 2)])
    return -(foot_y - float(FULL_ATLAS_CELL_SIZE) * 0.5) * BODY_SCALE

func _full_muzzle_positions_for_atlas(image: Image, body_y: float, directional_shoot: bool, weapon_id: String) -> Dictionary:
    # The weapon is baked into each strict frame. Treat the authored barrel tip
    # as the single source of truth instead of maintaining hand-tuned offsets
    # that drift whenever atlas grounding/scale changes.
    var result := {}
    for action in ["idle", "walk", "run", "jump", "fall", "crouch"]:
        var spec: Dictionary = FULL_ACTIONS[action]
        var row := int(spec["row"])
        if action == "run":
            row = _select_run_source_row(image)
        var positions: Array = []
        for frame_index in range(int(spec["count"])):
            if not _cell_has_visible_pixels(image, row, frame_index):
                continue
            positions.append(_muzzle_from_full_cell(image, row, frame_index, body_y, weapon_id))
        if not positions.is_empty():
            result[action] = positions
    if directional_shoot:
        for shoot_action in ["shoot", "shoot_up", "shoot_down"]:
            var shoot_positions: Array = []
            for column_value in DIRECTIONAL_SHOOT_COLUMNS[shoot_action]:
                shoot_positions.append(_muzzle_from_full_cell(image, DIRECTIONAL_SHOOT_ROW, int(column_value), body_y, weapon_id))
            result[shoot_action] = shoot_positions
        var crouch_positions: Array = []
        for column_value in CROUCH_SHOOT_COLUMNS:
            crouch_positions.append(_muzzle_from_full_cell(image, int(FULL_ACTIONS["crouch"]["row"]), int(column_value), body_y, weapon_id))
        result["shoot_crouch"] = crouch_positions
    return result

func _muzzle_from_full_cell(image: Image, row: int, column: int, body_y: float, weapon_id: String) -> Vector2:
    var cell := image.get_region(Rect2i(
        column * FULL_ATLAS_CELL_SIZE,
        row * FULL_ATLAS_CELL_SIZE,
        FULL_ATLAS_CELL_SIZE,
        FULL_ATLAS_CELL_SIZE,
    ))
    var used := cell.get_used_rect()
    if used.size == Vector2i.ZERO:
        return Vector2.ZERO

    # Ignore boots and cap peaks; the right-most opaque cluster through the
    # torso/weapon band is the barrel tip for the canonical right-facing art.
    var y_start := maxi(used.position.y, int(round(FULL_ATLAS_CELL_SIZE * MUZZLE_SCAN_Y_MIN_RATIO)))
    var y_end := mini(used.position.y + used.size.y, int(round(FULL_ATLAS_CELL_SIZE * MUZZLE_SCAN_Y_MAX_RATIO)))
    var tip_x := -1
    for y in range(y_start, y_end):
        for x in range(used.position.x, used.position.x + used.size.x):
            if cell.get_pixel(x, y).a >= MUZZLE_SCAN_ALPHA:
                tip_x = maxi(tip_x, x)

    if tip_x < 0:
        return Vector2.ZERO

    var y_samples: Array[int] = []
    var cluster_x_start := maxi(used.position.x, tip_x - 7)
    for y in range(y_start, y_end):
        for x in range(cluster_x_start, tip_x + 1):
            if cell.get_pixel(x, y).a >= MUZZLE_SCAN_ALPHA:
                y_samples.append(y)
                break
    if y_samples.is_empty():
        return Vector2.ZERO
    y_samples.sort()
    var tip_y := float(y_samples[int(y_samples.size() / 2)])
    var forward_pad := float(MUZZLE_TIP_FORWARD_PX.get(weapon_id, MUZZLE_TIP_PAD_PX))
    return Vector2(
        (float(tip_x) + forward_pad - FULL_ATLAS_CELL_SIZE * 0.5) * BODY_SCALE,
        body_y + (tip_y - FULL_ATLAS_CELL_SIZE * 0.5) * BODY_SCALE,
    )

func _cell_has_visible_pixels(image: Image, row: int, column: int) -> bool:
    var rect := Rect2i(
        column * FULL_ATLAS_CELL_SIZE,
        row * FULL_ATLAS_CELL_SIZE,
        FULL_ATLAS_CELL_SIZE,
        FULL_ATLAS_CELL_SIZE,
    )
    return image.get_region(rect).get_used_rect().size != Vector2i.ZERO

func _select_run_source_row(image: Image) -> int:
    return MatthiasMotion.select_run_source_row(image, "legacy", int(FULL_ACTIONS["run"]["row"]), int(FULL_ACTIONS["walk"]["row"]), FULL_ATLAS_CELL_SIZE, int(FULL_ACTIONS["run"]["count"]), int(FULL_ACTIONS["walk"]["count"]), RUN_LEG_MOTION_SAMPLE_STEP, RUN_LEG_PIXEL_DIFF, RUN_LEG_MOTION_MIN_DIFF, RUN_LEG_MOTION_RELATIVE_GAIN, RUN_LEG_MOTION_MIN_SCORE)


func _build_legacy_pistol_frames(image: Image) -> SpriteFrames:
    if image.get_size() != Vector2i(768, 960):
        return null
    var frames := SpriteFrames.new()
    frames.remove_animation("default")
    for action in LEGACY_PISTOL_ACTIONS.keys():
        var spec: Dictionary = LEGACY_PISTOL_ACTIONS[action]
        frames.add_animation(action)
        frames.set_animation_loop(action, bool(spec["loop"]))
        frames.set_animation_speed(action, float(spec["fps"]))
        for frame_index in range(int(spec["count"])):
            var texture := _normalized_cell_texture(image, int(spec["row"]), frame_index, 4, 5)
            if texture == null:
                return null
            frames.add_frame(action, texture)
    return frames

func _normalized_cell_texture(image: Image, row: int, column: int, columns: int, rows: int) -> Texture2D:
    var x0 := int(floor(float(column) * float(image.get_width()) / float(columns)))
    var x1 := int(floor(float(column + 1) * float(image.get_width()) / float(columns)))
    var y0 := int(floor(float(row) * float(image.get_height()) / float(rows)))
    var y1 := int(floor(float(row + 1) * float(image.get_height()) / float(rows)))
    var guard := mini(CELL_GUARD_PX, maxi(0, int(mini(x1 - x0, y1 - y0) / 8)))
    var rect := Rect2i(
        x0 + guard,
        y0 + guard,
        maxi(1, x1 - x0 - guard * 2),
        maxi(1, y1 - y0 - guard * 2),
    )
    var cell := image.get_region(rect)
    cell.resize(NORMALIZED_FRAME_SIZE, NORMALIZED_FRAME_SIZE, Image.INTERPOLATE_LANCZOS)

    # AI-authored/contact-sheet sources are not always mathematically aligned.
    # Normalize the vertical foot anchor in Godot so every SpriteFrames texture
    # has identical dimensions and a stable ground pivot.
    var used := cell.get_used_rect()
    if used.size == Vector2i.ZERO:
        return null
    var desired_bottom := NORMALIZED_FRAME_SIZE - NORMALIZED_FOOT_GUTTER
    var actual_bottom := used.position.y + used.size.y
    var shift_y := desired_bottom - actual_bottom
    if shift_y != 0:
        var canvas := Image.create(NORMALIZED_FRAME_SIZE, NORMALIZED_FRAME_SIZE, false, Image.FORMAT_RGBA8)
        canvas.fill(Color(0.0, 0.0, 0.0, 0.0))
        var source_rect := Rect2i(0, 0, NORMALIZED_FRAME_SIZE, NORMALIZED_FRAME_SIZE)
        var destination := Vector2i(0, shift_y)
        if destination.y < 0:
            source_rect.position.y = -destination.y
            source_rect.size.y += destination.y
            destination.y = 0
        source_rect.size.y = mini(source_rect.size.y, NORMALIZED_FRAME_SIZE - destination.y)
        if source_rect.size.y > 0:
            canvas.blit_rect(cell, source_rect, destination)
        cell = canvas
    return ImageTexture.create_from_image(cell)

func _ensure_master() -> void:
    if _master_texture != null:
        _build_fallback_frames()
        _install_or_request_weapon()
        return
    if _master_request != null:
        return
    _master_request = HTTPRequest.new()
    _master_request.timeout = ATLAS_DOWNLOAD_TIMEOUT_SECONDS
    add_child(_master_request)
    _master_request.request_completed.connect(_on_master_loaded)
    if _master_request.request(MASTER_URL) != OK:
        _master_request.queue_free()
        _master_request = null
        push_error("Cannot request canonical 2D Matthias master")

func _on_master_loaded(result: int, response_code: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
    if _master_request != null:
        _master_request.queue_free()
        _master_request = null
    if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
        push_error("Cannot load canonical 2D Matthias master")
        return
    var image := Image.new()
    if image.load_png_from_buffer(bytes) != OK or image.get_size() != MASTER_SIZE:
        push_error("Canonical 2D Matthias master is invalid or changed dimensions")
        return
    _master_texture = ImageTexture.create_from_image(image)
    _build_fallback_frames()
    _install_or_request_weapon()

func _build_fallback_frames() -> void:
    if _master_texture == null or not _fallback_frames_by_weapon.is_empty():
        return
    for weapon_id in SOURCE_RECTS.keys():
        var frames := SpriteFrames.new()
        frames.remove_animation("default")
        var source: Dictionary = SOURCE_RECTS[weapon_id]
        for action in ["idle", "walk", "run", "jump"]:
            frames.add_animation(action)
            frames.set_animation_loop(action, action in ["idle", "walk", "run"])
            frames.set_animation_speed(action, 1.0)
            var frame := AtlasTexture.new()
            frame.atlas = _master_texture
            frame.region = source[action]
            frames.add_frame(action, frame)
        frames.add_animation("crouch")
        frames.set_animation_loop("crouch", true)
        frames.set_animation_speed("crouch", 1.0)
        frames.add_frame("crouch", frames.get_frame_texture("jump", 0))
        _fallback_frames_by_weapon[weapon_id] = frames

func _install_frames(frames: SpriteFrames, authored_full: bool) -> void:
    var changed := _rendered_weapon != _weapon or _body.sprite_frames != frames
    _body.sprite_frames = frames
    var v9_ready := _v9_ready_by_weapon.has(_weapon)
    var v10_ready := _v10_ready_by_weapon.has(_weapon)
    var using_v10_action := v10_ready and V10_ACTIONS.has(_action)
    var body_scale := V10_BODY_SCALE if using_v10_action else (V9_BODY_SCALE if v9_ready else BODY_SCALE)
    _body.scale = Vector2(body_scale, body_scale)
    var canonical_body_y := float(_full_body_y_by_weapon.get(_weapon, V9_BODY_Y))
    var body_y := V10_BODY_Y if using_v10_action else (canonical_body_y if v9_ready else -BODY_CENTER_TO_FOOT * BODY_SCALE)
    if authored_full and not v9_ready:
        body_y = float(_full_body_y_by_weapon.get(_weapon, body_y))
    _body.position = Vector2(0.0, body_y)
    _using_full_atlas = authored_full
    _rendered_weapon = _weapon
    _body_ready = true
    _body.visible = true
    if changed:
        _canonical_recovery_idle = 0.0
        print("Matthias atlas installed: weapon=%s generation=%s" % [_rendered_weapon, atlas_generation()])
    _one_shot_action = ""
    _hold_one_shot = false
    if not _animation_available(_action):
        _action = "idle"
    _play_action()
    if _body.sprite_frames.get_frame_count(_action) > 0:
        _body.frame = 0
    _body.visible = true
    _sync_muzzle()
    queue_redraw()
    if authored_full and _v6_sha_by_weapon.has(_rendered_weapon):
        call_deferred("_ensure_crouch_preview", _rendered_weapon)
        call_deferred("_ensure_pistol_vertical_preview", _rendered_weapon)
        call_deferred("_ensure_pistol_vertical_preview", _rendered_weapon, true)
    if (
        authored_full
        and v9_ready
        and RUN12_RUNTIME_PROMOTION_ENABLED
        and _bootstrap_complete
        and not _run12_ready_by_weapon.has(_rendered_weapon)
    ):
        call_deferred("_ensure_run12_locomotion", _rendered_weapon)
    if authored_full and v9_ready and _rendered_weapon == "pistol" and not v10_ready:
        call_deferred("_ensure_v10_locomotion", _rendered_weapon)
    elif authored_full and not v9_ready and not _v6_sha_by_weapon.has(_rendered_weapon):
        call_deferred("_ensure_directional_source", _rendered_weapon)

func _animation_available(name: String) -> bool:
    return _body_ready and _body.sprite_frames != null and _body.sprite_frames.has_animation(name) and _body.sprite_frames.get_frame_count(name) > 0

func _play_action() -> void:
    if not _body_ready or _dead or not _animation_available(_action):
        return
    _apply_body_transform(_action, _body.frame)
    if _action in ["walk", "run", "crouch_walk"]:
        _body.speed_scale = 1.0
        _body.play(_action)
        return
    _body.speed_scale = 1.0
    _body.play(_action)

func _locomotion_phase() -> float:
    if not _animation_available(_action):
        return 0.0
    var frame_count := _body.sprite_frames.get_frame_count(_action)
    if frame_count <= 0:
        return 0.0
    return fposmod(
        (float(_body.frame) + _body.frame_progress) / float(frame_count),
        1.0,
    )

func _restore_locomotion_phase(phase: float) -> void:
    if not _animation_available(_action):
        return
    var frame_count := _body.sprite_frames.get_frame_count(_action)
    if frame_count <= 0:
        return
    var frame_position := fposmod(phase, 1.0) * float(frame_count)
    var frame_index := int(floor(frame_position)) % frame_count
    _body.set_frame_and_progress(frame_index, frame_position - floor(frame_position))

func _sync_locomotion_playback(horizontal_speed_ratio: float) -> void:
    if not _animation_available(_action):
        return
    var frame_count := _body.sprite_frames.get_frame_count(_action)
    if frame_count <= 1:
        return

    var ratio := clampf(horizontal_speed_ratio, 0.0, 1.0)
    var cycle_hz := WALK_CYCLE_HZ_MIN
    if _action == "run":
        var run_t := clampf(
            (ratio - RUN_EXIT_SPEED_RATIO) / maxf(0.001, 1.0 - RUN_EXIT_SPEED_RATIO),
            0.0,
            1.0,
        )
        cycle_hz = lerpf(RUN_CYCLE_HZ_MIN, RUN_CYCLE_HZ_MAX, smoothstep(0.0, 1.0, run_t))
    else:
        var walk_t := clampf(ratio / RUN_ENTER_SPEED_RATIO, 0.0, 1.0)
        cycle_hz = lerpf(WALK_CYCLE_HZ_MIN, WALK_CYCLE_HZ_MAX, smoothstep(0.0, 1.0, walk_t))
    if _rendered_weapon == "machinegun" and _action == "run":
        cycle_hz *= MACHINEGUN_RUN_CYCLE_MULTIPLIER

    # Let AnimatedSprite2D advance on the render clock. The old manual
    # floor(accumulator) stepping was quantized to the 60 Hz physics tick, so an
    # authored 13-16 fps stride alternated uneven tick counts and looked jerky
    # on common 120/144 Hz displays even while world movement was interpolated.
    var authored_fps := _body.sprite_frames.get_animation_speed(_action)
    var desired_fps := float(frame_count) * cycle_hz
    if _action == "crouch_walk" and _body.sprite_frames.has_meta(CROUCH_PREVIEW_META):
        # Experimental cadence only for the pinned overlay, not historical banks.
        desired_fps = CROUCH_PREVIEW_FPS * clampf(ratio / 0.30, 0.0, 1.0)
    _body.speed_scale = desired_fps / maxf(0.001, authored_fps)
    if _body.animation != _action or not _body.is_playing():
        _body.play(_action)
    _apply_locomotion_polish(frame_count, ratio)

func _apply_locomotion_polish(frame_count: int, speed_ratio: float) -> void:
    if frame_count <= 1:
        return
    var phase := _locomotion_phase() * TAU
    if _action == "run":
        var intensity := clampf(
            (speed_ratio - RUN_EXIT_SPEED_RATIO) / maxf(0.001, 1.0 - RUN_EXIT_SPEED_RATIO),
            0.0,
            1.0,
        )
        intensity = smoothstep(0.0, 1.0, intensity)
        _fx_root.position.y = -absf(sin(phase * 2.0)) * RUN_BOB_PX * intensity
        _fx_root.rotation = deg_to_rad(-RUN_LEAN_DEGREES * intensity)
    elif _action == "walk":
        var intensity := clampf(speed_ratio / RUN_ENTER_SPEED_RATIO, 0.0, 1.0)
        _fx_root.position.y = -absf(sin(phase * 2.0)) * WALK_BOB_PX * intensity

func _play_one_shot(name: String, hold: bool = false) -> void:
    if not _animation_available(name):
        return
    _one_shot_action = name
    _hold_one_shot = hold
    _action = name
    _body.frame = 0
    _apply_body_transform(name, 0)
    _body.play(name)

func _on_body_frame_changed() -> void:
    if _body == null:
        return
    var animation := String(_body.animation)
    _apply_body_transform(animation, _body.frame)
    # SpriteFrames advance on the render clock, not the physics tick.
    # Follow the same authored socket immediately rather than letting the
    # muzzle/flash trail a frame. Ignore transient callbacks during swaps.
    if _body_ready and _using_full_atlas and _muzzle != null and _action == animation:
        _sync_muzzle()

func _apply_body_transform(action: String, frame_index: int) -> void:
    if _v10_ready_by_weapon.has(_rendered_weapon) and V10_ACTIONS.has(action):
        _body.scale = Vector2(V10_BODY_SCALE, V10_BODY_SCALE)
        _body.position.y = V10_BODY_Y
        return
    if _v9_ready_by_weapon.has(_rendered_weapon):
        _body.scale = Vector2(V9_BODY_SCALE, V9_BODY_SCALE)
        _body.position.y = float(_full_body_y_by_weapon.get(_rendered_weapon, V9_BODY_Y))
        return
    var directional_by_action: Dictionary = _directional_body_y_by_weapon.get(_rendered_weapon, {})
    if directional_by_action.has(action):
        var anchors: Array = directional_by_action[action]
        if not anchors.is_empty():
            _body.scale = Vector2(DIRECTIONAL_BODY_SCALE, DIRECTIONAL_BODY_SCALE)
            _body.position.y = float(anchors[clampi(frame_index, 0, anchors.size() - 1)])
            return
    _body.scale = Vector2(BODY_SCALE, BODY_SCALE)
    _body.position.y = float(
        _full_body_y_by_weapon.get(_rendered_weapon, -BODY_CENTER_TO_FOOT * BODY_SCALE)
    )

func _on_animation_finished() -> void:
    if _one_shot_action.is_empty() or _hold_one_shot:
        return
    _one_shot_action = ""
    _action = ""
    _apply_body_transform("idle", 0)

func _sync_muzzle() -> void:
    var visual_weapon := _rendered_weapon if not _rendered_weapon.is_empty() else _weapon
    if _v9_ready_by_weapon.has(visual_weapon):
        var used_frame_socket := false
        var v9_poses: Dictionary = _full_muzzle_by_weapon.get(visual_weapon, {})
        if v9_poses.has(_action):
            var frame_positions: Array = v9_poses.get(_action, [])
            if not frame_positions.is_empty():
                var frame_index := clampi(_body.frame, 0, frame_positions.size() - 1)
                var frame_position: Vector2 = frame_positions[frame_index]
                if frame_position != Vector2.ZERO:
                    _muzzle.position = frame_position
                    used_frame_socket = true
        if not used_frame_socket:
            _muzzle.position = _v9_muzzle_position(visual_weapon)
        var v9_scale := float(FLASH_SCALE.get(visual_weapon, 1.0)) * _muzzle_flash_boost
        _flash.scale = Vector2(v9_scale, v9_scale)
        _sync_aim_feedback()
        return
    var strict_poses: Dictionary = _full_muzzle_by_weapon.get(visual_weapon, {})
    if _using_full_atlas and not strict_poses.is_empty():
        var action_key := _action if strict_poses.has(_action) else "idle"
        if _action == "crouch_walk" and not strict_poses.has(_action) and strict_poses.has("crouch"):
            action_key = "crouch"
        var frame_positions: Array = strict_poses.get(action_key, [])
        if not frame_positions.is_empty():
            var frame_index := clampi(_body.frame, 0, frame_positions.size() - 1)
            var authored_position: Vector2 = frame_positions[frame_index]
            if authored_position != Vector2.ZERO:
                _muzzle.position = authored_position
    else:
        var poses: Dictionary = MUZZLE_POS.get(visual_weapon, MUZZLE_POS["pistol"])
        _muzzle.position = Vector2(poses.get(_action, poses["idle"])) * BODY_SCALE_RATIO
    var s := float(FLASH_SCALE.get(visual_weapon, 1.0)) * _muzzle_flash_boost
    _flash.scale = Vector2(s, s)
    _sync_aim_feedback()

func _v9_muzzle_positions_for_atlas(image: Image, weapon_id: String) -> Dictionary:
    var result := {}
    for action in V9_MUZZLE_ACTION_AIM.keys():
        var spec: Dictionary = V9_ACTIONS[action]
        var row := int(spec["row"])
        var aim: Vector2 = V9_MUZZLE_ACTION_AIM[action]
        aim = aim.normalized()
        var positions: Array = []
        for frame_index in range(V9_ATLAS_COLUMNS):
            positions.append(
                _v9_muzzle_from_cell(image, row, frame_index, weapon_id, action, aim)
            )
        result[action] = positions
    return result

func _v9_muzzle_from_cell(
    image: Image,
    row: int,
    column: int,
    weapon_id: String,
    action: String,
    aim: Vector2,
) -> Vector2:
    var cell := image.get_region(Rect2i(
        column * V9_ATLAS_CELL_SIZE,
        row * V9_ATLAS_CELL_SIZE,
        V9_ATLAS_CELL_SIZE,
        V9_ATLAS_CELL_SIZE,
    ))
    var used := cell.get_used_rect()
    if used.size == Vector2i.ZERO:
        return Vector2.ZERO

    # Follow a narrow ray from the authored weapon-hand pivot and choose the
    # furthest opaque cluster along the actual firing direction. This prevents
    # vertical shots from inheriting the old centre-of-body procedural socket.
    var crouched := action == "shoot_crouch"
    var pivot_y := -25.0 if crouched else float(V9_MUZZLE_PIVOT_Y.get(weapon_id, -36.0))
    var pivot_world := Vector2(7.0, pivot_y)
    var centre := Vector2(
        float(V9_ATLAS_CELL_SIZE) * 0.5,
        float(V9_ATLAS_CELL_SIZE) * 0.5,
    )
    var pivot_px := Vector2(
        centre.x + pivot_world.x / V9_BODY_SCALE,
        centre.y + (pivot_world.y - V9_BODY_Y) / V9_BODY_SCALE,
    )

    var y_start := maxi(used.position.y, 2)
    var y_end := mini(
        used.position.y + used.size.y,
        int(round(float(V9_ATLAS_CELL_SIZE) * V9_MUZZLE_SCAN_Y_MAX_RATIO_DIRECTIONAL)),
    )
    var best_forward := -INF
    for y in range(y_start, y_end):
        for x in range(used.position.x, used.position.x + used.size.x):
            if cell.get_pixel(x, y).a < MUZZLE_SCAN_ALPHA:
                continue
            var delta := Vector2(float(x), float(y)) - pivot_px
            var forward := delta.dot(aim)
            if forward < 0.0:
                continue
            var lateral := absf(delta.cross(aim))
            if lateral > V9_MUZZLE_RAY_HALF_WIDTH_PX:
                continue
            best_forward = maxf(best_forward, forward)

    if best_forward == -INF:
        return Vector2.ZERO

    var cluster := Vector2.ZERO
    var cluster_count := 0
    for y in range(y_start, y_end):
        for x in range(used.position.x, used.position.x + used.size.x):
            if cell.get_pixel(x, y).a < MUZZLE_SCAN_ALPHA:
                continue
            var point := Vector2(float(x), float(y))
            var delta := point - pivot_px
            var forward := delta.dot(aim)
            var lateral := absf(delta.cross(aim))
            if (
                lateral <= V9_MUZZLE_RAY_HALF_WIDTH_PX
                and forward >= best_forward - V9_MUZZLE_CLUSTER_DEPTH_PX
            ):
                cluster += point
                cluster_count += 1

    if cluster_count <= 0:
        return Vector2.ZERO
    var tip_px := cluster / float(cluster_count)
    return Vector2(
        (tip_px.x - centre.x) * V9_BODY_SCALE,
        V9_BODY_Y + (tip_px.y - centre.y) * V9_BODY_SCALE,
    ) + aim * 2.0

func _v9_muzzle_position(weapon_id: String) -> Vector2:
    var local_aim := Vector2(_aim_direction.x * _facing, _aim_direction.y)
    if local_aim.length_squared() <= 0.001:
        local_aim = Vector2.RIGHT
    local_aim = local_aim.normalized()
    var crouched := _action in ["crouch", "crouch_walk", "shoot_crouch"]
    var pivot_y := -25.0 if crouched else float(V9_MUZZLE_PIVOT_Y.get(weapon_id, -36.0))
    var pivot := Vector2(7.0, pivot_y)
    var length := float(V9_MUZZLE_LENGTH.get(weapon_id, 58.0))
    return pivot + local_aim * length

func _sync_aim_feedback() -> void:
    if _flash == null:
        return
    # FacingRoot mirrors local X for left-facing Matthias. Convert the world
    # aim vector back into that mirrored local space so the procedural flash
    # points along the actual projectile direction without rotating the authored
    # raster body/weapon around the player's feet.
    var local_aim := Vector2(_aim_direction.x * _facing, _aim_direction.y)
    if local_aim.length_squared() <= 0.001:
        local_aim = Vector2.RIGHT
    _flash.rotation = local_aim.angle()

# Trigger from the real fired signal, not the held input or a rendered frame.
# Keep the emitted weapon identity even if its last round switches the arsenal.
func pulse_shot_light(weapon_id: String, reduced_motion: bool) -> void:
    if reduced_motion or _dead or _climbing:
        _shot_light_remaining = 0.0
    else:
        _shot_light_strength = float(SHOT_LIGHT_STRENGTH.get(weapon_id, 0.46))
        _shot_light_remaining = SHOT_LIGHT_SECONDS
    _sync_modulate()

func _sync_modulate() -> void:
    var color := Color.WHITE
    if _dead:
        color = Color(0.72, 0.72, 0.72, 1.0)
    elif _hurt_remaining > 0.0 and not (_using_full_atlas and _animation_available("hurt")):
        color = Color(1.0, 0.62, 0.62, 1.0)
    elif _invuln_remaining > 0.0:
        # Keep invulnerability readable without making locomotion look as if
        # animation frames are disappearing. Damage feedback stays opaque.
        color = Color(1.0, 0.90, 0.84, 1.0)
    _fx_root.modulate = color
    # Sprite-only warm tint; no light node, shader, socket or physics changes.
    # Damage/death presentation always wins, and automatic fire never stacks.
    var light := 0.0
    if not _dead and _hurt_remaining <= 0.0 and _invuln_remaining <= 0.0 and not _climbing:
        light = _shot_light_strength * pow(clampf(_shot_light_remaining / SHOT_LIGHT_SECONDS, 0.0, 1.0), 2.0)
    _body.self_modulate = Color(1.0 + light * 0.35, 1.0 + light * 0.15, 1.0 - light * 0.10, 1.0)
