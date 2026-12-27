class_name GameModeController
extends RefCounted

## Single source of truth for active game mode isolation and immutable Career snapshots.
## Guarantees that entering ANY temporary mode (Daily Challenge, Replay Playback,
## Custom .vox Stage, Mastery Trial, Clubhouse Sandbox, Editor Test) captures an
## immutable Career snapshot first, pauses Career persistence & AutoForeman, and
## restores exact Career state cleanly on exit or before switching to another mode.

const GameSimScript := preload("res://scripts/sim/game_sim.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const ContractStateScript := preload("res://scripts/sim/contract_state.gd")
const CustomStageLoaderScript := preload("res://scripts/levels/custom_stage_loader.gd")
const MasteryTrialStateScript := preload("res://scripts/sim/mastery_trial_state.gd")

enum Mode {
	CAREER = 0,
	DAILY_CHALLENGE = 1,
	REPLAY_PLAYBACK = 2,
	CUSTOM_STAGE = 3,
	MASTERY_TRIAL = 4,
	CLUBHOUSE_SANDBOX = 5,
	EDITOR_TEST = 6,
	BATTING_CAGE = 7,
}

const MODE_NAMES: PackedStringArray = [
	"CAREER",
	"DAILY_CHALLENGE",
	"REPLAY_PLAYBACK",
	"CUSTOM_STAGE",
	"MASTERY_TRIAL",
	"CLUBHOUSE_SANDBOX",
	"EDITOR_TEST",
	"BATTING_CAGE",
]

var active_mode: int = Mode.CAREER
var _career_snapshot: Dictionary = {}
var _mode_meta: Dictionary = {}
var _last_training_merge: Dictionary = {}


func get_last_training_merge() -> Dictionary:
	return _last_training_merge.duplicate(true)


func get_mode() -> int:
	return active_mode


func get_mode_name(mode_id: int = -1) -> String:
	var idx: int = active_mode if mode_id < 0 else mode_id
	if idx >= 0 and idx < MODE_NAMES.size():
		return MODE_NAMES[idx]
	return "UNKNOWN"


func is_career_mode() -> bool:
	return active_mode == Mode.CAREER


func can_persist_career() -> bool:
	return active_mode == Mode.CAREER


func can_modify_career_loadout() -> bool:
	return active_mode == Mode.CAREER


func has_career_snapshot() -> bool:
	return not _career_snapshot.is_empty()


func get_mode_meta() -> Dictionary:
	return _mode_meta.duplicate(true)


func enter_daily(sim: GameSimScript, date_utc: String = "") -> Dictionary:
	if sim == null:
		return {"ok": false, "error": "null_sim"}
	_prepare_enter_temporary(sim, Mode.DAILY_CHALLENGE)
	if sim.is_replay_playing():
		sim.stop_replay_playback()
	sim.boss.clear()
	sim.active_modifier_id = ""
	sim._earthquake_timer = 0.0
	var res: Dictionary = sim.daily.start(sim, date_utc, false)
	sim.set_temporary_mode(Mode.DAILY_CHALLENGE)
	_mode_meta = res.duplicate(true)
	return res


func enter_custom_vox_bytes(
	sim: GameSimScript,
	bytes: PackedByteArray,
	custom_name: String = "Custom Stage"
) -> Dictionary:
	if sim == null:
		return {"ok": false, "error": "null_sim"}
	var check: Dictionary = CustomStageLoaderScript.validate_vox_bytes(bytes)
	if not bool(check.get("ok", false)):
		return check

	_prepare_enter_temporary(sim, Mode.CUSTOM_STAGE)
	_install_sandbox_economy(sim)
	var res: Dictionary = sim.load_custom_vox_stage_bytes(bytes, custom_name)
	if not bool(res.get("ok", false)):
		exit_to_career(sim)
		return res
	sim.set_temporary_mode(Mode.CUSTOM_STAGE)
	_mode_meta = {
		"name": custom_name,
		"source": "bytes",
		"voxel_count": int(check.get("voxel_count", 0)),
	}
	return res


func enter_custom_vox_path(sim: GameSimScript, path: String) -> Dictionary:
	if sim == null:
		return {"ok": false, "error": "null_sim"}
	var clean_path: String = path.strip_edges()
	if clean_path.is_empty() or not FileAccess.file_exists(clean_path):
		return {"ok": false, "error": "File not found: %s" % clean_path}
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(clean_path)
	var stage_name: String = clean_path.get_file().get_basename()
	var res: Dictionary = enter_custom_vox_bytes(sim, bytes, stage_name)
	if bool(res.get("ok", false)):
		_mode_meta["source"] = "path"
		_mode_meta["path"] = clean_path
	return res


func enter_replay(sim: GameSimScript, recording: Dictionary) -> bool:
	if sim == null or recording.is_empty():
		return false
	if not (recording.get("header") is Dictionary) or not (recording.get("frames") is Array):
		return false
	if int(recording.get("total_ticks", 0)) <= 0:
		return false

	_prepare_enter_temporary(sim, Mode.REPLAY_PLAYBACK)
	# Isolate economy before replay rewinds it so Career instance is never mutated
	_install_sandbox_economy(sim)
	var ok: bool = sim.start_replay_playback(recording)
	if not ok:
		exit_to_career(sim)
		return false
	sim.set_temporary_mode(Mode.REPLAY_PLAYBACK)
	_mode_meta = {
		"total_ticks": int(recording.get("total_ticks", 0)),
		"is_daily": bool((recording["header"] as Dictionary).get("is_daily", false)),
	}
	return true


func enter_mastery_trial(sim: GameSimScript, trial_id: String) -> Dictionary:
	if sim == null:
		return {"ok": false, "error": "null_sim"}
	if not MasteryTrialStateScript.is_valid_id(trial_id):
		return {"ok": false, "error": "invalid_trial"}
	if not MasteryTrialStateScript.is_unlocked(sim.economy):
		return {"ok": false, "error": "requires_ascension"}
	_prepare_enter_temporary(sim, Mode.MASTERY_TRIAL)
	_install_sandbox_economy(sim)
	var res: Dictionary = sim.trials.start(sim, trial_id)
	if not bool(res.get("ok", false)):
		exit_to_career(sim)
		return res
	sim.set_temporary_mode(Mode.MASTERY_TRIAL)
	_mode_meta = {
		"trial_id": str(res.get("trial_id", trial_id)),
		"name": str(res.get("name", trial_id)),
		"perk_label": str(res.get("perk_label", "")),
	}
	return res


func complete_mastery_trial_and_exit(sim: GameSimScript, trial_id: String) -> bool:
	if sim == null or active_mode != Mode.MASTERY_TRIAL:
		return false
	var clean_id: String = trial_id.strip_edges().to_lower()
	if not MasteryTrialStateScript.is_valid_id(clean_id):
		return false
	exit_to_career(sim)
	if sim.economy == null:
		return false
	var recorded: bool = sim.economy.record_trial_completion(clean_id)
	sim.player.set_move_speed_mult(sim.economy.cached_move_speed_mult)
	sim.workers.sync_from_economy(sim.economy, sim._court_min(), sim._court_max())
	return recorded or sim.economy.is_trial_completed(clean_id)


func enter_clubhouse_sandbox(sim: GameSimScript) -> Dictionary:
	if sim == null:
		return {"ok": false, "error": "null_sim"}
	_prepare_enter_temporary(sim, Mode.CLUBHOUSE_SANDBOX)
	_install_sandbox_economy(sim)
	sim.dps_dummy.reset_stats()
	sim.phase = VoxelTypes.GamePhase.SERVE
	sim.set_temporary_mode(Mode.CLUBHOUSE_SANDBOX)
	_mode_meta = {"clubhouse": true}
	return {"ok": true, "mode": Mode.CLUBHOUSE_SANDBOX}


func enter_editor_test(
	sim: GameSimScript,
	vox_bytes: PackedByteArray,
	stage_name: String = "Editor Test"
) -> Dictionary:
	if sim == null:
		return {"ok": false, "error": "null_sim"}
	var check: Dictionary = CustomStageLoaderScript.validate_vox_bytes(vox_bytes)
	if not bool(check.get("ok", false)):
		return check

	_prepare_enter_temporary(sim, Mode.EDITOR_TEST)
	_install_sandbox_economy(sim)
	var clean_name: String = stage_name.strip_edges()
	if clean_name.is_empty():
		clean_name = "Editor Test"
	var res: Dictionary = sim.load_custom_vox_stage_bytes(vox_bytes, clean_name)
	if not bool(res.get("ok", false)):
		exit_to_career(sim)
		return res
	sim.set_temporary_mode(Mode.EDITOR_TEST)
	_mode_meta = {
		"name": clean_name,
		"source": "editor_test",
		"voxel_count": int(check.get("voxel_count", 0)),
		"core_count": int(check.get("core_count", 0)),
	}
	return res


func enter_batting_cage(sim: GameSimScript, stage_idx: int = 0, activity: int = -1) -> Dictionary:
	if sim == null:
		return {"ok": false, "error": "null_sim"}
	_prepare_enter_temporary(sim, Mode.BATTING_CAGE)
	_install_sandbox_economy(sim)
	var act: int = activity if activity >= 0 else sim.batting_cage.Activity.DEMOLITION_LAB
	var res: Dictionary = sim.batting_cage.start(sim, stage_idx, act)
	if not bool(res.get("ok", false)):
		exit_to_career(sim)
		return res
	sim.set_temporary_mode(Mode.BATTING_CAGE)
	_mode_meta = {
		"stage_idx": int(res.get("stage_idx", stage_idx)),
		"stage_name": str(res.get("stage_name", "")),
		"is_boss": bool(res.get("is_boss", false)),
		"activity": int(res.get("activity", act)),
	}
	return res


func enter_temporary_mode(sim: GameSimScript, mode_id: int, meta: Dictionary = {}) -> bool:
	## General entry point for isolated modes (MASTERY_TRIAL, CLUBHOUSE_SANDBOX, EDITOR_TEST).
	if sim == null or mode_id <= Mode.CAREER or mode_id >= MODE_NAMES.size():
		return false
	_prepare_enter_temporary(sim, mode_id)
	_install_sandbox_economy(sim)
	_mode_meta = meta.duplicate(true)
	return true


func exit_to_career(sim: GameSimScript) -> bool:
	if sim == null:
		return false
	if active_mode == Mode.CAREER:
		if sim.is_replay_playing():
			sim.stop_replay_playback()
		if sim.is_daily_challenge_active():
			sim.daily.exit(sim, true)
		sim.set_temporary_mode(Mode.CAREER)
		return false

	if active_mode == Mode.REPLAY_PLAYBACK or sim.is_replay_playing():
		sim.stop_replay_playback()
	if active_mode == Mode.DAILY_CHALLENGE or sim.is_daily_challenge_active():
		sim.daily.exit(sim, false)
	if sim.trials != null:
		sim.trials.clear()
	if sim.dps_dummy != null:
		sim.dps_dummy.reset_stats()
	var training_rec: Dictionary = {}
	if active_mode == Mode.BATTING_CAGE and sim.batting_cage != null:
		training_rec = sim.batting_cage.export_session_records()
	if sim.batting_cage != null:
		sim.batting_cage.stop()

	active_mode = Mode.CAREER
	sim.set_temporary_mode(Mode.CAREER)
	_restore_career_snapshot(sim)
	_last_training_merge.clear()
	var has_training_activity: bool = (
		int(training_rec.get("bp_hits", 0)) > 0
		or int(training_rec.get("derby_rounds_completed", 0)) > 0
		or int(training_rec.get("derby_best_medal", 0)) > 0
		or int(training_rec.get("derby_best_score", 0)) > 0
	)
	if has_training_activity and sim.economy != null and sim.economy.meta != null and sim.economy.meta.training_mastery != null:
		_last_training_merge = sim.economy.meta.training_mastery.merge_session_records(training_rec)
		if bool(_last_training_merge.get("unlocked_gold_trail", false)) or sim.economy.meta.training_mastery.mastery_rank >= 3:
			sim.economy.unlock_cosmetic_trail("gold_bullion")
	_mode_meta.clear()
	return true


func _prepare_enter_temporary(sim: GameSimScript, target_mode: int) -> void:
	if active_mode != Mode.CAREER:
		exit_to_career(sim)
	_capture_career_snapshot(sim)
	active_mode = target_mode
	sim.set_temporary_mode(target_mode)


func _install_sandbox_economy(sim: GameSimScript) -> void:
	var clone_econ := EconomyStateScript.new()
	if sim.economy != null:
		clone_econ.from_dict(sim.economy.to_dict())
	clone_econ.contracts_enabled = false
	clone_econ.hide_contract_offers = true
	clone_econ.auto_advance_enabled = false
	sim.economy = clone_econ
	sim.contracts = ContractStateScript.new()
	sim.contracts.configure_flags(false, true)


func _capture_career_snapshot(sim: GameSimScript) -> void:
	_career_snapshot = {
		"economy_dict": sim.economy.to_dict().duplicate(true) if sim.economy != null else {},
		"contracts_serialized": sim.contracts.serialize().duplicate(true) if sim.contracts != null else {},
		"stage_number": sim.stage_number,
		"stage_index": sim.stage_index,
		"plot_tier": sim.plot_tier,
		"material_tier": sim.material_tier,
		"score": sim.score,
		"high_score": sim.high_score,
		"combo": sim.combo,
		"max_combo": sim.max_combo,
		"lives": sim.lives,
		"sweet_spot_streak": sim.sweet_spot_streak,
		"meteor_active": sim.meteor_active,
		"foreman_config": sim.get_foreman_config().duplicate(true),
		"active_modifier_id": sim.active_modifier_id,
	}


func _restore_career_snapshot(sim: GameSimScript) -> void:
	var snap: Dictionary = _career_snapshot
	_career_snapshot = {}
	if snap.is_empty():
		return

	var restored_econ := EconomyStateScript.new()
	var econ_dict_v: Variant = snap.get("economy_dict", {})
	if econ_dict_v is Dictionary and not (econ_dict_v as Dictionary).is_empty():
		restored_econ.from_dict((econ_dict_v as Dictionary).duplicate(true))
	sim.economy = restored_econ

	var restored_contracts := ContractStateScript.new()
	var c_ser_v: Variant = snap.get("contracts_serialized", {})
	if c_ser_v is Dictionary and not (c_ser_v as Dictionary).is_empty():
		restored_contracts.deserialize((c_ser_v as Dictionary).duplicate(true))
	restored_contracts.configure_flags(restored_econ.contracts_enabled, restored_econ.hide_contract_offers)
	sim.contracts = restored_contracts

	sim.stage_number = maxi(1, int(snap.get("stage_number", 1)))
	sim.stage_index = maxi(0, int(snap.get("stage_index", 0)))
	sim.plot_tier = clampi(int(snap.get("plot_tier", 0)), 0, 3)
	sim.material_tier = maxi(1, int(snap.get("material_tier", 1)))
	sim.score = int(snap.get("score", 0))
	sim.high_score = int(snap.get("high_score", 0))
	sim.combo = int(snap.get("combo", 0))
	sim.max_combo = int(snap.get("max_combo", 0))
	sim.lives = int(snap.get("lives", GameSimScript.STARTING_LIVES))
	sim.sweet_spot_streak = int(snap.get("sweet_spot_streak", 0))
	sim.meteor_active = bool(snap.get("meteor_active", false))

	var fc_v: Variant = snap.get("foreman_config", {})
	if fc_v is Dictionary:
		sim.set_foreman_config((fc_v as Dictionary).duplicate(true))

	sim.load_incremental_stage(sim.stage_number - 1, sim.plot_tier, sim.material_tier, false)
	# Re-apply exact pre-mode combat & modifier fields cleanly
	sim.score = int(snap.get("score", 0))
	sim.high_score = int(snap.get("high_score", 0))
	sim.combo = int(snap.get("combo", 0))
	sim.max_combo = int(snap.get("max_combo", 0))
	sim.lives = int(snap.get("lives", GameSimScript.STARTING_LIVES))
	sim.sweet_spot_streak = int(snap.get("sweet_spot_streak", 0))
	sim.meteor_active = bool(snap.get("meteor_active", false))
	sim.active_modifier_id = str(snap.get("active_modifier_id", ""))
	sim.player.set_move_speed_mult(sim.economy.cached_move_speed_mult)
	sim.workers.sync_from_economy(sim.economy, sim._court_min(), sim._court_max())
