extends RefCounted

const Snapshot := preload("res://scripts/mission_snapshot.gd")
const Restore := preload("res://scripts/mission_restore.gd")
const SAVE_INTERVAL := 0.75
var _bridge
var _callback
var _runtime
var _revision := ""
var _elapsed := 0.0
var _terminal_fenced := false
var enabled := false
var restored := false
var invalid := false
var saved := false
var blocked := false

func start(runtime) -> void:
    if not OS.has_feature("web"):
        return
    _bridge = JavaScriptBridge.get_interface("pawnActionBridge")
    if _bridge == null or not bool(_bridge.missionEnabled()):
        return
    _runtime = weakref(runtime)
    _revision = Snapshot.stage_revision(runtime._stage_manifest)
    var result := String(_bridge.loadMission(runtime._stage_id))
    if result == "blocked":
        blocked = true
        _bridge.missionStatus("blocked")
        return
    if result.begins_with("saved:"):
        var state := Snapshot.decode(result.substr(6), runtime._stage_id, _revision)
        if state.is_empty() or not Restore.apply(runtime, state):
            invalid = true
            return
        restored = true
        saved = true
        _terminal_fenced = runtime.player.is_game_over or runtime.mission_complete
    elif result != "missing":
        invalid = true
        return
    enabled = true
    _callback = JavaScriptBridge.create_callback(_flush_from_browser)
    _bridge.setMissionSaveCallback(_callback)

func _flush_from_browser(_args: Array) -> void:
    save_now()

func tick(delta: float) -> void:
    if not enabled:
        return
    _elapsed += delta
    if _elapsed >= SAVE_INTERVAL:
        save_now()

func save_now() -> bool:
    if not enabled or _runtime == null:
        return false
    var runtime = _runtime.get_ref()
    if runtime == null or not runtime._startup_ready_sent:
        return false
    _elapsed = 0.0
    var kind := "defeat" if runtime.player.is_game_over else ("victory" if runtime.mission_complete else "active")
    # Fence the previous active save before capture/encode, not only after
    # a successful terminal payload write. A smaller marker fits even when
    # the complete terminal snapshot exceeds the remaining storage quota.
    if kind != "active" and not _terminal_fenced:
        _terminal_fenced = bool(_bridge.fenceTerminalMission(runtime._stage_id, kind))
    var state := Snapshot.capture(runtime)
    var encoded := Snapshot.encode(state, runtime._stage_id, _revision)
    if encoded.is_empty():
        saved = false
        _bridge.missionStatus("failed")
        return false
    saved = bool(_bridge.saveMission(runtime._stage_id, encoded, kind))
    if saved and kind != "active":
        _terminal_fenced = true
    _bridge.missionStatus("saved" if saved else "failed")
    return saved

func reset(runtime) -> bool:
    if not OS.has_feature("web"):
        return false
    if _bridge == null:
        return false
    # JS suppresses the pagehide callback before clearing the slot.
    if not bool(_bridge.resetMission(runtime._stage_id)):
        return false
    enabled = false
    return true

func leave(runtime) -> void:
    if _bridge == null:
        return
    save_now()
    enabled = false
    _bridge.leaveMission(runtime._stage_id)
