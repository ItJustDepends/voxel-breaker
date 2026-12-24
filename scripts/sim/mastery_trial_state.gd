class_name MasteryTrialState
extends RefCounted

## Milestone 12: Ascension Mastery Trials State & Ruleset Engine.
## Loads 5 Ascension Mastery Trials from data/mastery_trials.json (zero new currencies;
## rewards permanent Perk Badges & multipliers recorded onto Career EconomyState).
## Pure RefCounted simulation sub-system (zero Node or rendering dependencies).

const DATA_PATH: String = "res://data/mastery_trials.json"
const VALID_TRIAL_IDS: PackedStringArray = [
	"trial_lone_slugger",
	"trial_one_ball",
	"trial_zero_g",
	"trial_blitz_90",
	"trial_velocity_acoustics",
]

static var _initialized: bool = false
static var _all_trials: Array[Dictionary] = []
static var _by_id: Dictionary = {}

var active: bool = false
var trial_id: String = ""
var trial_name: String = ""
var trial_desc: String = ""
var perk_label: String = ""
var elapsed_sec: float = 0.0
var time_limit_sec: float = 0.0
var stages_cleared: int = 0
var stages_required: int = 1
var completed: bool = false
var failed: bool = false

var no_crew: bool = false
var max_balls: int = 0
var combo_growth_mult: float = 1.0
var gravity_mult: float = 1.0
var ball_frenzy: bool = false
var velocity_acoustics: bool = false


static func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true
	_all_trials = []
	_by_id = {}
	var file: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("MasteryTrialState: failed to open %s" % DATA_PATH)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		return
	var arr_v: Variant = (parsed as Dictionary).get("trials", null)
	if not (arr_v is Array):
		return
	for item: Variant in (arr_v as Array):
		if item is Dictionary:
			var t: Dictionary = _hydrate_trial(item as Dictionary)
			var tid: String = str(t.get("id", ""))
			if not tid.is_empty():
				_all_trials.append(t)
				_by_id[tid] = t


static func _hydrate_trial(raw: Dictionary) -> Dictionary:
	var t: Dictionary = raw.duplicate(true)
	t["id"] = str(t.get("id", "")).strip_edges().to_lower()
	t["name"] = str(t.get("name", ""))
	t["subtitle"] = str(t.get("subtitle", ""))
	t["rules_desc"] = str(t.get("rules_desc", ""))
	t["perk_key"] = str(t.get("perk_key", ""))
	t["perk_value"] = float(t.get("perk_value", 1.0))
	t["perk_label"] = str(t.get("perk_label", ""))
	t["req_ascensions"] = maxi(1, int(t.get("req_ascensions", 1)))
	t["stages_required"] = maxi(1, int(t.get("stages_required", 1)))
	t["time_limit_sec"] = maxf(0.0, float(t.get("time_limit_sec", 0.0)))
	if not (t.get("rules", null) is Dictionary):
		t["rules"] = {}
	return t


static func get_all_trials() -> Array[Dictionary]:
	_ensure_init()
	return _all_trials


static func get_trial(p_id: String) -> Dictionary:
	_ensure_init()
	var key: String = p_id.strip_edges().to_lower()
	return _by_id[key] if _by_id.has(key) else {}


static func is_valid_id(p_id: String) -> bool:
	_ensure_init()
	return _by_id.has(p_id.strip_edges().to_lower())


static func is_unlocked(econ: Variant) -> bool:
	return econ != null and int(econ.total_ascensions) >= 1


func clear() -> void:
	active = false
	trial_id = ""
	trial_name = ""
	trial_desc = ""
	perk_label = ""
	elapsed_sec = 0.0
	time_limit_sec = 0.0
	stages_cleared = 0
	stages_required = 1
	completed = false
	failed = false
	no_crew = false
	max_balls = 0
	combo_growth_mult = 1.0
	gravity_mult = 1.0
	ball_frenzy = false
	velocity_acoustics = false


func get_gravity_mult() -> float:
	return gravity_mult if active else 1.0


func get_max_balls_cap() -> int:
	return max_balls if active else 0


func is_no_crew() -> bool:
	return active and no_crew


func get_snapshot() -> Dictionary:
	var rem: float = maxf(0.0, time_limit_sec - elapsed_sec) if time_limit_sec > 0.0 else 0.0
	return {
		"active": active,
		"trial_id": trial_id,
		"name": trial_name,
		"desc": trial_desc,
		"perk_label": perk_label,
		"elapsed_sec": elapsed_sec,
		"time_limit_sec": time_limit_sec,
		"remaining_sec": rem,
		"stages_cleared": stages_cleared,
		"stages_required": stages_required,
		"completed": completed,
		"failed": failed,
		"no_crew": no_crew,
		"max_balls": max_balls,
		"gravity_mult": gravity_mult,
		"combo_growth_mult": combo_growth_mult,
	}


func start(sim: Variant, p_trial_id: String) -> Dictionary:
	var spec: Dictionary = get_trial(p_trial_id)
	if spec.is_empty() or sim == null:
		return {"ok": false, "error": "invalid_trial"}

	clear()
	active = true
	trial_id = str(spec["id"])
	trial_name = str(spec["name"])
	trial_desc = str(spec["rules_desc"])
	perk_label = str(spec["perk_label"])
	stages_required = maxi(1, int(spec.get("stages_required", 1)))
	time_limit_sec = maxf(0.0, float(spec.get("time_limit_sec", 0.0)))

	var rules: Dictionary = spec.get("rules", {}) as Dictionary
	no_crew = bool(rules.get("no_crew", false))
	max_balls = maxi(0, int(rules.get("max_balls", 0)))
	combo_growth_mult = maxf(1.0, float(rules.get("combo_growth_mult", 1.0)))
	gravity_mult = clampf(float(rules.get("gravity_mult", 1.0)), 0.25, 2.5)
	ball_frenzy = bool(rules.get("ball_frenzy", false))
	velocity_acoustics = bool(rules.get("velocity_acoustics", false))

	_apply_rules_to_sandbox_economy(sim)
	var stage_idx: int = _stage_index_for_trial(trial_id)
	sim.load_incremental_stage(stage_idx, 0, 1, false)
	if ball_frenzy:
		sim.active_modifier_id = "ball_frenzy"
	if velocity_acoustics:
		_paint_velocity_acoustics_fortress(sim.grid)
	sim._pending_events.append({
		"type": "mastery_trial_started",
		"trial_id": trial_id,
		"name": trial_name,
		"perk_label": perk_label,
	})
	return {"ok": true, "trial_id": trial_id, "name": trial_name, "perk_label": perk_label}


func step(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if not active or completed or failed or sim == null:
		return
	elapsed_sec += dt
	if max_balls == 1:
		_enforce_single_ball_and_combo(sim, out_events)
	if no_crew and sim.workers != null and sim.economy != null:
		sim.economy.unit_counts.fill(0)

	for ev: Dictionary in out_events:
		if str(ev.get("type", "")) == "stage_clear":
			stages_cleared += 1
			if stages_cleared >= stages_required:
				completed = true
				out_events.append({
					"type": "mastery_trial_complete",
					"trial_id": trial_id,
					"name": trial_name,
					"perk_label": perk_label,
					"elapsed_sec": elapsed_sec,
					"stages_cleared": stages_cleared,
				})
				return
			break

	if time_limit_sec > 0.0 and elapsed_sec >= time_limit_sec and not completed:
		failed = true
		out_events.append({
			"type": "mastery_trial_failed",
			"trial_id": trial_id,
			"name": trial_name,
			"reason": "time_expired",
			"elapsed_sec": elapsed_sec,
		})


func _apply_rules_to_sandbox_economy(sim: Variant) -> void:
	if sim.economy == null:
		return
	if no_crew:
		for k: Variant in sim.economy.levels.keys():
			if str(k).begins_with("crew_"):
				sim.economy.levels[k] = 0
		sim.economy.unit_counts.fill(0)
	if max_balls == 1:
		sim.economy.levels["upg_max_balls"] = 0
		sim.economy.levels["asc_starter_balls"] = 0
		sim.economy.active_frenzies.clear()
	sim.economy.recompute_stats()
	if max_balls == 1:
		sim.economy.cached_max_balls = 1
	if sim.workers != null:
		sim.workers.sync_from_economy(sim.economy, sim._court_min(), sim._court_max())


func _enforce_single_ball_and_combo(sim: Variant, out_events: Array[Dictionary]) -> void:
	var seen_active: bool = false
	for b: VoxelTypes.BallState in sim.balls:
		if b.active:
			if not seen_active:
				seen_active = true
			else:
				b.active = false
	if combo_growth_mult >= 1.9:
		for ev: Dictionary in out_events:
			if str(ev.get("type", "")) == "brick_break" and str(ev.get("hit_source", "player")) == "player":
				sim.combo += 1
				sim.max_combo = maxi(sim.max_combo, sim.combo)
				sim.stage_best_combo = maxi(sim.stage_best_combo, sim.combo)
				ev["combo"] = sim.combo


static func _stage_index_for_trial(tid: String) -> int:
	match tid:
		"trial_lone_slugger": return 0
		"trial_one_ball": return 1
		"trial_zero_g": return 2
		"trial_blitz_90": return 0
		"trial_velocity_acoustics": return 3
		_: return 0


static func _paint_velocity_acoustics_fortress(grid: VoxelGrid) -> void:
	if grid == null:
		return
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var mats: PackedByteArray = grid.materials
	var slice: int = w * h
	var sa_painted: int = 0
	var rc_painted: int = 0
	grid.begin_bulk_edit()
	for cz: int in range(6, d - 6):
		for cy: int in range(3, mini(h - 2, 24)):
			for cx: int in range(6, w - 6):
				var mid: int = mats[cz * slice + cy * w + cx]
				if mid == 0:
					continue
				var k: int = VoxelPalettes.get_kind(mid)
				if k != VoxelTypes.BrickKind.STANDARD and k != VoxelTypes.BrickKind.ARMORED:
					continue
				if VoxelPalettes.is_terrain(mid):
					continue
				var parity: int = (cx + cy + cz) % 7
				if parity == 0 and sa_painted < 140:
					grid.set_voxel(cx, cy, cz, VoxelPalettes.MAT_SPEED_ARMOR)
					sa_painted += 1
				elif parity == 3 and rc_painted < 80:
					grid.set_voxel(cx, cy, cz, VoxelPalettes.MAT_RESONANCE_CRYSTAL)
					rc_painted += 1
	grid.end_bulk_edit()
