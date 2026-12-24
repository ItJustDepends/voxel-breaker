class_name ReplaySessionController
extends RefCounted

## Owns stage replay recording buffer & playback lifecycle through GameModeController.
## Guarantees entering replay captures a Career snapshot BEFORE rewinding economy,
## and stopping replay (manually OR naturally at end-of-tape) restores exact Career
## economy, stage, and AutoForeman state cleanly.

const GameModeControllerScript := preload("res://scripts/session/game_mode_controller.gd")
const GameSimScript := preload("res://scripts/sim/game_sim.gd")

var mode_ctrl: GameModeControllerScript
var _last_recording: Dictionary = {}


func _init(p_mode_ctrl: GameModeControllerScript = null) -> void:
	mode_ctrl = p_mode_ctrl if p_mode_ctrl != null else GameModeControllerScript.new()


func has_recording() -> bool:
	return not _last_recording.is_empty() and int(_last_recording.get("total_ticks", 0)) > 0


func get_last_recording() -> Dictionary:
	return _last_recording.duplicate(true)


func set_last_recording(recording: Dictionary) -> void:
	_last_recording = recording.duplicate(true)


func clear_recording() -> void:
	_last_recording.clear()


func is_playing(sim: GameSimScript = null) -> bool:
	var mode_playing: bool = (mode_ctrl != null and mode_ctrl.get_mode() == GameModeControllerScript.Mode.REPLAY_PLAYBACK)
	var sim_playing: bool = (sim != null and sim.is_replay_playing())
	return mode_playing or sim_playing


func ensure_auto_recording(sim: GameSimScript) -> void:
	if sim == null or sim.replay == null:
		return
	if sim.is_replay_playing() or sim.replay.is_recording():
		return
	if mode_ctrl != null and mode_ctrl.get_mode() == GameModeControllerScript.Mode.REPLAY_PLAYBACK:
		return
	sim.start_replay_recording()


func toggle_replay(sim: GameSimScript) -> Dictionary:
	if sim == null:
		return {"action": "noop", "needs_arena_setup": false, "callout": ""}

	if is_playing(sim):
		stop_replay(sim)
		return {
			"action": "stopped",
			"needs_arena_setup": true,
			"callout": "REPLAY STOPPED",
		}

	if sim.has_valid_replay_recording():
		var rec: Dictionary = sim.stop_replay_recording()
		if int(rec.get("total_ticks", 0)) > 0:
			_last_recording = rec

	if not has_recording():
		sim.start_replay_recording()
		return {
			"action": "recording",
			"needs_arena_setup": false,
			"callout": "RECORDING REPLAY [F6]",
		}

	var started: bool = mode_ctrl.enter_replay(sim, _last_recording)
	if started:
		return {
			"action": "started",
			"needs_arena_setup": true,
			"callout": "PLAYING REPLAY [F6 STOP]",
		}

	sim.start_replay_recording()
	return {
		"action": "recording",
		"needs_arena_setup": false,
		"callout": "RECORDING REPLAY [F6]",
	}


func stop_replay(sim: GameSimScript) -> bool:
	if sim == null:
		return false
	var was_playing: bool = is_playing(sim)
	if mode_ctrl != null and mode_ctrl.get_mode() == GameModeControllerScript.Mode.REPLAY_PLAYBACK:
		mode_ctrl.exit_to_career(sim)
		return true
	if sim.is_replay_playing():
		sim.stop_replay_playback()
		sim.start_replay_recording()
		return true
	return was_playing


func poll_playback_finished(sim: GameSimScript) -> bool:
	## Call after sim.step(dt). Detects natural end-of-replay via ReplayRecorder's
	## playback_just_finished flag and automatically restores Career state.
	if sim == null or sim.replay == null:
		return false
	if not sim.replay.consume_playback_finished():
		return false
	if mode_ctrl != null and mode_ctrl.get_mode() == GameModeControllerScript.Mode.REPLAY_PLAYBACK:
		mode_ctrl.exit_to_career(sim)
		return true
	return false
