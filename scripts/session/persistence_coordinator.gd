class_name PersistenceCoordinator
extends RefCounted

## Sole owner of Career persistence lifecycle, idempotent offline payouts, autosave,
## Ascension save commits, Steam Cloud reconciliation, and Save Export/Import.
## Hard-blocks all Career writes whenever GameModeController is in a temporary mode.

const GameModeControllerScript := preload("res://scripts/session/game_mode_controller.gd")
const GameSimScript := preload("res://scripts/sim/game_sim.gd")
const SaveManagerScript := preload("res://scripts/incremental/save_manager.gd")

const AUTOSAVE_INTERVAL_SEC: float = 15.0

var mode_ctrl: GameModeControllerScript
var has_loaded_save: bool = false
var autosave_timer: float = 0.0
var offline_applied_for_boot: bool = false
var pending_offline_sec: float = 0.0
var pending_offline_scrap: float = 0.0
var pending_offline_breakdown: Dictionary = {}
var loaded_settings: Dictionary = {}
var last_load_result: Dictionary = {}


func _init(p_mode_ctrl: GameModeControllerScript = null) -> void:
	mode_ctrl = p_mode_ctrl if p_mode_ctrl != null else GameModeControllerScript.new()


func load_on_boot(
	sim: GameSimScript,
	steam_bridge: Node = null,
	is_headless: bool = false,
	force_headless: bool = false
) -> Dictionary:
	## Loads Career save and applies offline progress idempotently ONCE per boot.
	## Immediately persists post-offline state so closing before clicking Play or
	## ascending immediately can NEVER double-claim or drop offline earnings.
	var empty: Dictionary = {
		"loaded": false,
		"offline_seconds": 0.0,
		"offline_scrap": 0.0,
		"offline_breakdown": {},
		"settings": {},
		"load_res": {},
	}
	if sim == null:
		return empty
	if is_headless and not force_headless:
		return empty

	var load_res: Dictionary = SaveManagerScript.load_game(sim, steam_bridge, false)
	last_load_result = load_res.duplicate(true)
	has_loaded_save = bool(load_res.get("loaded", false))
	var settings_v: Variant = load_res.get("settings", {})
	loaded_settings = (settings_v as Dictionary).duplicate(true) if settings_v is Dictionary else {}
	if not has_loaded_save:
		return empty

	var elapsed_sec: float = float(load_res.get("offline_seconds", 0.0))
	if not offline_applied_for_boot and elapsed_sec > 0.0:
		offline_applied_for_boot = true
		pending_offline_sec = elapsed_sec
		var away_rep: Dictionary = sim.apply_offline_progress_with_report(elapsed_sec)
		pending_offline_scrap = float(away_rep.get("total_scrap", 0.0))
		pending_offline_breakdown = away_rep.duplicate(true)
		# Immediately commit post-offline state & advance saved_at_unix so offline
		# earnings can never be dropped on early exit or double-claimed on restart.
		save_career(sim, steam_bridge, force_headless, is_headless)
	elif not offline_applied_for_boot:
		offline_applied_for_boot = true
		pending_offline_sec = 0.0
		pending_offline_scrap = 0.0
		pending_offline_breakdown = {}

	return {
		"loaded": true,
		"offline_seconds": pending_offline_sec,
		"offline_scrap": pending_offline_scrap,
		"offline_breakdown": pending_offline_breakdown.duplicate(true),
		"settings": loaded_settings.duplicate(true),
		"load_res": last_load_result.duplicate(true),
	}


func consume_pending_offline_banner() -> Dictionary:
	var out: Dictionary = {
		"seconds": pending_offline_sec,
		"scrap": pending_offline_scrap,
		"breakdown": pending_offline_breakdown.duplicate(true),
	}
	pending_offline_sec = 0.0
	pending_offline_scrap = 0.0
	pending_offline_breakdown = {}
	return out


func save_career(
	sim: GameSimScript,
	steam_bridge: Node = null,
	force_headless: bool = false,
	is_headless: bool = false
) -> bool:
	if sim == null:
		return false
	if is_headless and not force_headless:
		return false
	if mode_ctrl != null and not mode_ctrl.can_persist_career():
		return false
	if sim.is_temporary_mode_active():
		return false
	var ok: bool = SaveManagerScript.save_game(sim, steam_bridge)
	if ok:
		autosave_timer = 0.0
		has_loaded_save = true
	return ok


func tick_autosave(
	sim: GameSimScript,
	steam_bridge: Node,
	dt: float,
	paused: bool,
	is_headless: bool
) -> bool:
	if sim == null or paused or is_headless or dt <= 0.0:
		return false
	if mode_ctrl != null and not mode_ctrl.can_persist_career():
		return false
	if sim.is_temporary_mode_active():
		return false
	var active_play: bool = (
		sim.phase == VoxelTypes.GamePhase.PLAYING
		or sim.phase == VoxelTypes.GamePhase.SERVE
		or sim.phase == VoxelTypes.GamePhase.EXPANDING
	)
	if not active_play:
		return false
	autosave_timer += dt
	if autosave_timer >= AUTOSAVE_INTERVAL_SEC:
		autosave_timer = 0.0
		return save_career(sim, steam_bridge, false, is_headless)
	return false


func on_app_close(
	sim: GameSimScript,
	steam_bridge: Node = null,
	is_headless: bool = false,
	force_headless: bool = false
) -> bool:
	if sim == null:
		return false
	if mode_ctrl != null and not mode_ctrl.can_persist_career():
		return false
	if sim.is_temporary_mode_active():
		return false
	var has_progress: bool = (
		has_loaded_save
		or offline_applied_for_boot
		or (sim.economy != null and sim.economy.lifetime_scrap > 0.0)
	)
	if not has_progress:
		return false
	return save_career(sim, steam_bridge, force_headless, is_headless)


func ascend_and_persist(
	sim: GameSimScript,
	steam_bridge: Node = null,
	is_headless: bool = false,
	force_headless: bool = false
) -> Dictionary:
	if sim == null:
		return {"ok": false, "reason": "null_sim", "saved": false}
	if (mode_ctrl != null and not mode_ctrl.can_persist_career()) or sim.is_temporary_mode_active():
		return {"ok": false, "reason": "temporary_mode_active", "saved": false}

	var res: Dictionary = sim.request_ascension()
	if not bool(res.get("ok", false)):
		res["saved"] = false
		return res

	var saved: bool = save_career(sim, steam_bridge, force_headless, is_headless)
	res["saved"] = saved
	return res


func reconcile_cloud_after_mode_exit(
	sim: GameSimScript,
	steam_bridge: Node = null
) -> Dictionary:
	## Exits any active temporary mode cleanly, restores Career, loads & resolves
	## local-vs-cloud conflict without double-paying offline progress, and re-syncs
	## AutoForeman, PlayerController, and WorkerSim.
	if sim == null:
		return {"loaded": false, "source": "none"}
	if mode_ctrl != null and not mode_ctrl.is_career_mode():
		mode_ctrl.exit_to_career(sim)

	if has_loaded_save or offline_applied_for_boot:
		SaveManagerScript.save_game(sim, null)

	var lres: Dictionary = SaveManagerScript.load_game(sim, steam_bridge, false)
	if bool(lres.get("loaded", false)):
		has_loaded_save = true
		var settings_v: Variant = lres.get("settings", {})
		if settings_v is Dictionary:
			loaded_settings = (settings_v as Dictionary).duplicate(true)
		sim.economy.recompute_stats()
		if sim.auto_foreman != null:
			sim.auto_foreman.from_dict(sim.economy.foreman_config)
		if sim.player != null:
			sim.player.set_move_speed_mult(sim.economy.cached_move_speed_mult)
		if sim.workers != null:
			sim.workers.sync_from_economy(sim.economy, sim._court_min(), sim._court_max())
		if str(lres.get("source", "")) == "cloud":
			sim.sync_after_load()
	return lres


func export_save(sim: GameSimScript) -> String:
	if sim == null:
		return ""
	if mode_ctrl != null and not mode_ctrl.is_career_mode():
		return SaveManagerScript.export_current_save()
	return SaveManagerScript.export_from_sim(sim)


func import_save(
	sim: GameSimScript,
	steam_bridge: Node,
	encoded: String
) -> Dictionary:
	if sim == null:
		return {"ok": false, "reason": "null_sim", "backed_up": false}
	var imp: Dictionary = SaveManagerScript.import_save_string(encoded, steam_bridge)
	if not bool(imp.get("ok", false)):
		return imp

	if mode_ctrl != null and not mode_ctrl.is_career_mode():
		mode_ctrl.exit_to_career(sim)

	var lres: Dictionary = SaveManagerScript.load_game(sim, steam_bridge, false)
	has_loaded_save = bool(lres.get("loaded", false))
	var settings_v: Variant = lres.get("settings", {})
	loaded_settings = (settings_v as Dictionary).duplicate(true) if settings_v is Dictionary else {}
	sim.sync_after_load()
	return {
		"ok": true,
		"reason": "ok",
		"backed_up": bool(imp.get("backed_up", false)),
		"preview": imp.get("preview", {}),
		"settings": loaded_settings.duplicate(true),
		"load_res": lres,
	}
