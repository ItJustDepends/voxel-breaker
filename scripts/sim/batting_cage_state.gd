class_name BattingCageState
extends RefCounted

## Milestone 20: The Batting Cage — Interactive Sandbox Mode.
## Spawn any encountered stage (including Bosses), test builds with unlimited balls,
## unlocked elements, 1.0x/0.5x/0.25x slow-mo, live 5s rolling DPS/VPS/Synergies
## telemetry, and A vs B baseline comparison.
## Pure RefCounted (zero Node/rendering dependencies, zero Career mutation).

const StageBuilderScript := preload("res://scripts/levels/stage_builder.gd")
const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const TrainingGroundsActivitiesScript := preload("res://scripts/sim/training_grounds_activities.gd")

enum Activity {
	BATTING_PRACTICE = 0,
	HOME_RUN_DERBY = 1,
	DEMOLITION_LAB = 2,
}

const ACTIVITY_NAMES: Array[String] = [
	"BATTING PRACTICE",
	"HOME RUN DERBY",
	"DEMOLITION LAB",
]

const ROLLING_WINDOW_SEC: float = 5.0
const UNLIMITED_TARGET_BALLS: int = 10
const VALID_SLOW_MO: Array[float] = [1.0, 0.5, 0.25]

var active: bool = false
var activity: int = Activity.DEMOLITION_LAB
var activities: TrainingGroundsActivitiesScript = TrainingGroundsActivitiesScript.new()
var stage_idx: int = 0
var unlimited_balls: bool = true
var forced_element: int = -1 # -1 = Loadout, 0..5 = Standard/Fire/Frost/Lightning/Poison/Void
var slow_mo_scale: float = 1.0

var dps: float = 0.0
var voxels_per_sec: float = 0.0
var peak_dps: float = 0.0
var total_voxels: int = 0
var total_damage: float = 0.0
var synergies_triggered: int = 0
var elapsed_sec: float = 0.0
var baseline_a: Dictionary = {}

var _window_samples: Array[Dictionary] = []
var _replenish_cd: float = 0.0


static func get_available_stages(econ: Variant) -> Array[Dictionary]:
	var max_cleared: int = maxi(0, int(econ.highest_stage_cleared)) if econ != null else 0
	var cap: int = mini(max_cleared, 50)
	var out: Array[Dictionary] = []
	for s_idx: int in range(cap + 1):
		var is_boss: bool = StageBuilderScript.is_boss_stage(s_idx)
		var label: String = ""
		if is_boss:
			var bid: String = StageBuilderScript.get_boss_id_for_stage(s_idx)
			label = "Boss %d: %s" % [s_idx + 1, bid.capitalize().replace("_", " ")]
		else:
			var s_cnt: int = maxi(1, StageBuilderScript.get_stage_count())
			var base_name: String = StageBuilderScript.get_stage_name(s_idx % s_cnt)
			label = "Stage %d: %s" % [s_idx + 1, base_name]
		out.append({
			"stage_idx": s_idx,
			"name": label,
			"is_boss": is_boss,
		})
	return out


func start(sim: Variant, stage_index: int = 0, start_activity: int = Activity.DEMOLITION_LAB) -> Dictionary:
	active = true
	forced_element = -1
	slow_mo_scale = 1.0
	baseline_a.clear()
	stage_idx = maxi(0, stage_index)
	return set_activity(sim, start_activity)


func set_activity(sim: Variant, new_activity: int) -> Dictionary:
	if sim == null:
		return {"ok": false, "error": "null_sim"}
	activity = clampi(new_activity, Activity.BATTING_PRACTICE, Activity.DEMOLITION_LAB)
	_reset_live_metrics()
	if activity == Activity.DEMOLITION_LAB:
		unlimited_balls = true
		return spawn_stage(sim, stage_idx)
	unlimited_balls = false
	var is_derby: bool = (activity == Activity.HOME_RUN_DERBY)
	var meta: VoxelTypes.StageMetadata = StageBuilderScript.build_training_grounds_stage(sim.grid, is_derby, 2601)
	sim.plot_tier = 0
	sim.stage_meta = meta
	sim.stage_name = meta.name
	sim.stage_voxels_destroyed = 0
	sim.stage_max_collapse = 0
	sim._clear_avalanche_timer = 0.0
	sim.emergence_timer = 0.0
	sim._clear_orbs_and_hazards()
	for b: VoxelTypes.BallState in sim.balls:
		b.active = false
		b.recycle_timer = 0.0
	sim.active_ball_count = 0
	sim.player.reset()
	sim.player.state.pos = Vector3(0.0, VoxelTypes.APRON_GROUND_Y, 0.8)
	sim.player.state.prev_pos = sim.player.state.pos
	sim.phase = VoxelTypes.GamePhase.PLAYING
	activities.reset_for_activity(is_derby)
	return {
		"ok": true,
		"activity": activity,
		"activity_name": ACTIVITY_NAMES[activity],
		"stage_idx": stage_idx,
		"stage_name": sim.stage_name,
		"is_boss": false,
	}


func start_new_derby_round(sim: Variant) -> Dictionary:
	return set_activity(sim, Activity.HOME_RUN_DERBY)


func request_pitch_now() -> void:
	activities.request_pitch_now()


func export_session_records() -> Dictionary:
	return activities.export_session_records()


func stop() -> void:
	active = false
	activity = Activity.DEMOLITION_LAB
	slow_mo_scale = 1.0
	_reset_live_metrics()
	baseline_a.clear()


func spawn_stage(sim: Variant, stage_index: int) -> Dictionary:
	if sim == null:
		return {"ok": false, "error": "null_sim"}
	var max_s: int = maxi(0, int(sim.economy.highest_stage_cleared)) if sim.economy != null else 0
	stage_idx = clampi(stage_index, 0, max_s)
	_reset_live_metrics()
	var p_tier: int = clampi(sim.economy.plot_tier_unlocked if sim.economy != null else 0, 0, 3)
	sim.load_incremental_stage(stage_idx, p_tier, -1, false)
	sim.launch_serve()
	_replenish_cd = 0.0
	return {
		"ok": true,
		"stage_idx": stage_idx,
		"stage_name": sim.stage_name,
		"is_boss": StageBuilderScript.is_boss_stage(stage_idx),
	}


func reset_structure(sim: Variant) -> Dictionary:
	if sim == null:
		return {"ok": false, "error": "null_sim"}
	if activity != Activity.DEMOLITION_LAB:
		return set_activity(sim, activity)
	return spawn_stage(sim, stage_idx)


func set_unlimited_balls(enabled: bool) -> void:
	unlimited_balls = enabled


func set_forced_element(sim: Variant, elem: int) -> int:
	if elem < 0:
		forced_element = -1
		return forced_element
	var clamped: int = clampi(elem, 0, BalanceConfigScript.ELEM_VOID)
	if clamped == BalanceConfigScript.ELEM_POISON and (sim == null or sim.economy == null or not sim.economy.is_poison_unlocked()):
		forced_element = -1
		return forced_element
	if clamped == BalanceConfigScript.ELEM_VOID and (sim == null or sim.economy == null or not sim.economy.is_void_unlocked()):
		forced_element = -1
		return forced_element
	forced_element = clamped
	return forced_element


func set_slow_mo(scale: float) -> float:
	var best: float = 1.0
	var best_diff: float = INF
	for s: float in VALID_SLOW_MO:
		var d: float = absf(scale - s)
		if d < best_diff:
			best_diff = d
			best = s
	slow_mo_scale = best
	return slow_mo_scale


func capture_baseline_a(sim: Variant = null) -> Dictionary:
	var label: String = "Baseline A"
	if sim != null and sim.economy != null:
		label = "%s · Stg %d" % [sim.economy.active_character_id.capitalize(), stage_idx + 1]
	baseline_a = {
		"label": label,
		"dps": dps,
		"voxels_per_sec": voxels_per_sec,
		"peak_dps": peak_dps,
		"synergies_triggered": synergies_triggered,
		"elapsed_sec": elapsed_sec,
	}
	return baseline_a.duplicate(true)


func clear_baseline_a() -> void:
	baseline_a.clear()


func get_comparison() -> Dictionary:
	if baseline_a.is_empty():
		return {
			"has_baseline": false,
			"baseline": {},
			"dps_delta_pct": 0.0,
			"vps_delta_pct": 0.0,
			"peak_delta_pct": 0.0,
		}
	var b_dps: float = float(baseline_a.get("dps", 0.0))
	var b_vps: float = float(baseline_a.get("voxels_per_sec", 0.0))
	var b_peak: float = float(baseline_a.get("peak_dps", 0.0))
	return {
		"has_baseline": true,
		"baseline": baseline_a.duplicate(true),
		"dps_delta_pct": _pct_delta(dps, b_dps),
		"vps_delta_pct": _pct_delta(voxels_per_sec, b_vps),
		"peak_delta_pct": _pct_delta(peak_dps, b_peak),
	}


func get_snapshot() -> Dictionary:
	var out: Dictionary = {
		"active": active,
		"activity": activity,
		"activity_name": ACTIVITY_NAMES[clampi(activity, 0, ACTIVITY_NAMES.size() - 1)],
		"stage_idx": stage_idx,
		"unlimited_balls": unlimited_balls,
		"forced_element": forced_element,
		"slow_mo_scale": slow_mo_scale,
		"dps": dps,
		"voxels_per_sec": voxels_per_sec,
		"peak_dps": peak_dps,
		"total_voxels": total_voxels,
		"total_damage": total_damage,
		"synergies_triggered": synergies_triggered,
		"elapsed_sec": elapsed_sec,
		"comparison": get_comparison(),
	}
	var act_snap: Dictionary = activities.get_activity_snapshot()
	for k: Variant in act_snap.keys():
		out[k] = act_snap[k]
	return out


func step(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if not active or sim == null or dt <= 0.0:
		return
	elapsed_sec += dt
	_ingest_events(out_events)
	_recompute_rolling_rates()

	if activity != Activity.DEMOLITION_LAB:
		if sim.phase == VoxelTypes.GamePhase.STAGE_CLEAR or sim.phase == VoxelTypes.GamePhase.EXPANDING or sim.phase == VoxelTypes.GamePhase.SERVE:
			sim.phase = VoxelTypes.GamePhase.PLAYING
			sim._clear_avalanche_timer = 0.0
		activities.step(sim, activity == Activity.HOME_RUN_DERBY, dt, out_events)
		return

	if forced_element >= 0 and sim.economy != null:
		var forced_evo: String = sim.economy.get_active_evolution_id(forced_element)
		for b: VoxelTypes.BallState in sim.balls:
			if b.active:
				b.element = forced_element
				b.elem_charges = maxi(b.elem_charges, 4)
				b.evolution_id = forced_evo

	if unlimited_balls and sim.phase == VoxelTypes.GamePhase.PLAYING:
		_replenish_cd -= dt
		if _replenish_cd <= 0.0:
			_replenish_cd = 0.25
			_replenish_balls(sim)


func _reset_live_metrics() -> void:
	dps = 0.0
	voxels_per_sec = 0.0
	peak_dps = 0.0
	total_voxels = 0
	total_damage = 0.0
	synergies_triggered = 0
	elapsed_sec = 0.0
	_window_samples.clear()


func _ingest_events(out_events: Array[Dictionary]) -> void:
	var tick_dmg: float = 0.0
	var tick_vox: int = 0
	for ev: Dictionary in out_events:
		var t: String = str(ev.get("type", ""))
		if t == "brick_break":
			var extra: int = maxi(0, int(ev.get("extra_broken", 0)))
			var vox: int = 1 + extra
			tick_vox += vox
			tick_dmg += float(vox) * maxf(1.0, float(ev.get("dmg_mult", 1.0))) * 10.0
		elif t == "brick_hit":
			tick_dmg += maxf(1.0, float(ev.get("dmg_mult", 1.0))) * 5.0
		elif t == "collapse":
			var c_cnt: int = maxi(0, int(ev.get("count", ev.get("voxel_count", 0))))
			tick_vox += c_cnt
			tick_dmg += float(c_cnt) * 15.0
		elif t == "explosion" or t == "orbital_strike" or t == "void_implode":
			var e_cnt: int = maxi(0, int(ev.get("destroyed_count", 0)))
			tick_vox += e_cnt
			tick_dmg += float(e_cnt) * 14.0
		elif t == "projectile_synergy":
			if str(ev.get("phase", "")) != "detonate":
				synergies_triggered += 1
			var s_cnt: int = maxi(0, int(ev.get("destroyed_count", 0)))
			tick_vox += s_cnt
			tick_dmg += float(maxi(10, s_cnt)) * 20.0

	if tick_dmg > 0.0 or tick_vox > 0:
		total_damage += tick_dmg
		total_voxels += tick_vox
		_window_samples.append({"t": elapsed_sec, "dmg": tick_dmg, "vox": tick_vox})


func _recompute_rolling_rates() -> void:
	var cutoff: float = elapsed_sec - ROLLING_WINDOW_SEC
	while not _window_samples.is_empty() and float(_window_samples[0]["t"]) < cutoff:
		_window_samples.remove_at(0)
	var sum_dmg: float = 0.0
	var sum_vox: int = 0
	for s: Dictionary in _window_samples:
		sum_dmg += float(s["dmg"])
		sum_vox += int(s["vox"])
	var denom: float = clampf(elapsed_sec, 0.25, ROLLING_WINDOW_SEC)
	dps = sum_dmg / denom
	voxels_per_sec = float(sum_vox) / denom
	if dps > peak_dps:
		peak_dps = dps


func _replenish_balls(sim: Variant) -> void:
	var cur_active: int = sim._count_active_balls()
	if cur_active >= UNLIMITED_TARGET_BALLS:
		return
	var need: int = UNLIMITED_TARGET_BALLS - cur_active
	var serve_pos: Vector3 = sim.player.get_serve_ball_pos()
	var spd: float = sim.tempo.outbound_base_speed if sim.tempo != null else 30.0
	var elem: int = forced_element if forced_element >= 0 else VoxelTypes.Element.NONE
	var evo: String = sim.economy.get_active_evolution_id(elem) if sim.economy != null else ""
	var spawned: int = 0
	for b: VoxelTypes.BallState in sim.balls:
		if spawned >= need:
			break
		if b.active:
			continue
		var spread_x: float = (float(spawned % 5) - 2.0) * 0.14
		var dir := Vector3(spread_x, 0.14 + float(spawned % 2) * 0.05, -1.0).normalized()
		b.active = true
		b.is_split_echo = false
		b.echo_life = 0.0
		b.recycle_timer = 0.0
		b.pos = serve_pos + Vector3(spread_x * 2.5, 0.25, -0.4)
		b.prev_pos = b.pos
		b.speed = spd
		b.vel = dir * spd
		b.radius = VoxelTypes.BALL_RADIUS
		b.return_gravity = sim.tempo.return_gravity if sim.tempo != null else 13.0
		b.worker_shot = false
		b.last_hit_source = "player"
		b.missed_by_player = false
		b.element = elem
		b.elem_charges = 5 if elem != VoxelTypes.Element.NONE else 0
		b.evolution_id = evo
		b.dmg_mult = maxf(1.0, sim.economy.cached_ball_dmg * sim.economy.cached_player_swing_mult) if sim.economy != null else 1.0
		spawned += 1
	sim.active_ball_count = sim._count_active_balls()


static func _pct_delta(cur: float, base: float) -> float:
	if base <= 0.001:
		return 100.0 if cur > 0.001 else 0.0
	return ((cur - base) / base) * 100.0
