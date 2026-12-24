class_name DailyChallengeState
extends RefCounted

## Isolated Daily Challenge session manager (F2):
## - Snapshots & restores career EconomyState, Contracts, and stage progression cleanly
##   so Daily runs NEVER mutate or corrupt the player's career save.
## - Runs a fixed balanced loadout on the deterministic UTC Daily stage.
## - Scores clear performance and emits "daily_challenge_complete" for leaderboard submission.
##
## Intentionally stores NO strong back-reference to GameSim (zero Node deps).

const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const ContractStateScript := preload("res://scripts/sim/contract_state.gd")
const StageBuilderScript := preload("res://scripts/levels/stage_builder.gd")

var active: bool = false
var date_utc: String = ""
var seed_val: int = 0
var tier: int = 1
var biome_id: int = 0
var leaderboard_name: String = ""
var completed: bool = false
var final_score: int = 0
var clear_sec: float = 0.0

var _career_snapshot: Dictionary = {}


func start(sim: Variant, utc_date_str: String = "", capture_snapshot: bool = true) -> Dictionary:
	if not active and capture_snapshot:
		_capture_career_snapshot(sim)

	var daily_econ := _build_fixed_daily_economy()
	sim.economy = daily_econ
	sim.contracts = ContractStateScript.new()
	sim.contracts.configure_flags(false, true)
	sim.elemental.clear()
	sim.void_wells.clear()
	sim._turret_sys.clear_stage_state()
	sim._pending_events.clear()
	sim._clear_orbs_and_hazards()
	sim._echo_clones_sys.clear()
	sim._pinata_sys.reset_active(sim.golden_pinata)
	sim._clear_avalanche_timer = 0.0

	var built: Dictionary = StageBuilderScript.build_daily_challenge_stage(sim.grid, utc_date_str)
	var meta: VoxelTypes.StageMetadata = built["meta"] as VoxelTypes.StageMetadata
	var info: Dictionary = built["daily"] as Dictionary

	active = true
	completed = false
	if sim.temporary_mode_id == 0:
		sim.set_temporary_mode(1)
	final_score = 0
	clear_sec = 0.0
	date_utc = str(info.get("date_utc", utc_date_str))
	seed_val = int(info.get("seed", meta.seed))
	tier = clampi(int(info.get("tier", meta.plot_tier)), 0, 3)
	biome_id = int(info.get("biome_id", meta.biome_id))
	leaderboard_name = str(info.get("leaderboard_name", "DAILY_" + date_utc.replace("-", "_")))

	sim._rng.seed = seed_val
	sim.workers._rng_state = 133791
	sim.plot_tier = tier
	sim.stage_number = 1
	sim.stage_index = 0
	sim.material_tier = 1
	sim.stage_meta = meta
	sim.stage_name = meta.name
	sim.score = 0
	sim.combo = 0
	sim.max_combo = 0
	sim.sweet_spot_streak = 0
	sim.meteor_active = false
	sim.sim_tick = 0
	sim._reset_stage_counters()
	sim.is_farm_repeat = false

	var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(tier)
	sim.player.set_infield_bounds(pspec.player_min_x, pspec.player_max_x, pspec.player_min_z, pspec.player_max_z)
	var spawn_p := Vector3(
		0.0,
		VoxelTypes.APRON_GROUND_Y,
		clampf(minf(3.0, pspec.player_max_z - 1.0), pspec.player_min_z + 1.0, pspec.player_max_z)
	)
	sim.player.reset(spawn_p)
	sim._apply_tempo_to_subsystems()
	sim.weapon_solver.reset()
	sim.workers.sync_from_economy(sim.economy, sim._court_min(), sim._court_max())
	sim.workers.reset_timers()
	sim._sync_weapon_fields()
	sim._reset_ball_for_serve()
	sim.phase = VoxelTypes.GamePhase.SERVE

	return get_snapshot()


func exit(sim: Variant, restore_snapshot: bool = true) -> void:
	if not active:
		return
	active = false
	completed = false
	if sim.temporary_mode_id == 1:
		sim.set_temporary_mode(0)

	var snap: Dictionary = _career_snapshot
	_career_snapshot = {}
	if not restore_snapshot or snap.is_empty():
		return

	var restored_econ := EconomyStateScript.new()
	restored_econ.from_dict(snap["economy_dict"])
	sim.economy = restored_econ
	var prev_contracts: Variant = snap.get("contracts_ref", null)
	if prev_contracts is ContractStateScript:
		sim.contracts = prev_contracts as ContractStateScript
	else:
		sim.contracts = ContractStateScript.new()
	sim.stage_number = int(snap.get("stage_number", 1))
	sim.stage_index = int(snap.get("stage_index", 0))
	sim.plot_tier = clampi(int(snap.get("plot_tier", 0)), 0, 3)
	sim.material_tier = maxi(1, int(snap.get("material_tier", 1)))
	sim.score = int(snap.get("score", 0))
	sim.high_score = int(snap.get("high_score", 0))
	sim.combo = int(snap.get("combo", 0))
	sim.max_combo = int(snap.get("max_combo", 0))
	sim.lives = int(snap.get("lives", 3))
	sim.sweet_spot_streak = int(snap.get("sweet_spot_streak", 0))
	sim.meteor_active = bool(snap.get("meteor_active", false))
	sim.load_incremental_stage(sim.stage_number - 1, sim.plot_tier, sim.material_tier, false)


func on_stage_clear(sim: Variant, out_events: Array[Dictionary]) -> Dictionary:
	completed = true
	clear_sec = sim.stage_elapsed_sec
	final_score = compute_daily_score(
		sim.stage_voxels_destroyed,
		clear_sec,
		sim.stage_best_combo,
		sim.stage_max_collapse
	)
	var ev: Dictionary = {
		"type": "daily_challenge_complete",
		"date_utc": date_utc,
		"seed": seed_val,
		"tier": tier,
		"biome_id": biome_id,
		"score": final_score,
		"clear_sec": clear_sec,
		"voxels_destroyed": sim.stage_voxels_destroyed,
		"best_combo": sim.stage_best_combo,
		"max_collapse": sim.stage_max_collapse,
		"leaderboard_name": leaderboard_name,
	}
	out_events.append(ev)
	return ev


static func compute_daily_score(
	voxels_destroyed: int,
	clear_seconds: float,
	best_combo: int,
	max_collapse: int
) -> int:
	var v_pts: int = maxi(0, voxels_destroyed) * 2
	var c_pts: int = maxi(0, best_combo) * 150
	var col_pts: int = maxi(0, max_collapse) * 8
	var speed_bonus: int = int(roundf(maxf(0.0, 300.0 - maxf(0.0, clear_seconds)) * 25.0))
	return v_pts + c_pts + col_pts + speed_bonus


func get_snapshot() -> Dictionary:
	return {
		"ok": active,
		"active": active,
		"date_utc": date_utc,
		"seed": seed_val,
		"tier": tier,
		"biome_id": biome_id,
		"leaderboard_name": leaderboard_name,
		"completed": completed,
		"score": final_score,
		"clear_sec": clear_sec,
	}


func _capture_career_snapshot(sim: Variant) -> void:
	_career_snapshot = {
		"economy_dict": sim.economy.to_dict(),
		"contracts_ref": sim.contracts,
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
	}


static func _build_fixed_daily_economy() -> EconomyStateScript:
	var econ := EconomyStateScript.new()
	econ.levels = {
		"upg_max_balls": 2,
		"upg_ball_dmg": 4,
		"upg_charge_swing": 3,
		"upg_crater_radius": 2,
		"upg_recycle_speed": 2,
		"elem_poison_unlock": 1,
		"elem_void_unlock": 1,
		"crew_rookie_batter": 2,
		"crew_pitching_cannon": 1,
	}
	econ.auto_advance_enabled = false
	econ.contracts_enabled = false
	econ.hide_contract_offers = true
	econ.recompute_stats()
	return econ
