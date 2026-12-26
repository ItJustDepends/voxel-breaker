class_name BuildingMilestoneSystem
extends RefCounted

## Milestone 25 — Release 25B: 5 Building Sub-Milestones Per Building.
## Tracks 5 exciting structural milestones throughout each building's demolition,
## granting purely additive stage-scaled Scrap bonuses on first trigger per stage.
## Pure RefCounted simulation module (zero Node or rendering dependencies).

const TOTAL_MILESTONES: int = 5

const IDS: Array[String] = [
	"breach_exterior",
	"support_column",
	"hidden_vault",
	"collapse_wing",
	"central_reactor",
]

const TITLES: Array[String] = [
	"Breach the Exterior",
	"Destroy a Support Column",
	"Expose a Hidden Vault",
	"Collapse a Wing",
	"Destroy the Central Reactor",
]

const DESCS: Array[String] = [
	"Crack >=8% of the exterior shell or carve 100 voxels",
	"Trigger a 12+ voxel collapse or reach 22% demolition",
	"Damage a core or reach 38% demolition",
	"Collapse a 30+ voxel wing or reach 58% demolition",
	"Destroy the central reactor core to finish the site",
]

const REWARD_MULTS: Array[float] = [1.0, 1.5, 2.0, 2.75, 4.0]

var completed_mask: int = 0
var last_reached_title: String = ""
var last_reached_reward: float = 0.0
var last_reached_seq: int = 0


func reset() -> void:
	completed_mask = 0
	last_reached_title = ""
	last_reached_reward = 0.0
	last_reached_seq = 0


func is_completed(index: int) -> bool:
	return index >= 0 and index < TOTAL_MILESTONES and (completed_mask & (1 << index)) != 0


func get_completed_count() -> int:
	var c: int = 0
	for i: int in range(TOTAL_MILESTONES):
		if (completed_mask & (1 << i)) != 0:
			c += 1
	return c


func get_next_index() -> int:
	for i: int in range(TOTAL_MILESTONES):
		if (completed_mask & (1 << i)) == 0:
			return i
	return -1


func evaluate(
	grid: VoxelGrid,
	game_phase: int,
	finisher_triggered: bool,
	max_collapse: int,
	core_damaged: bool,
	out_events: Array[Dictionary],
	econ: Variant = null,
	stage_num: int = 1,
	is_temp_mode: bool = false
) -> int:
	var destroyed_pct: float = 0.0
	var carved_vox: int = 0
	var rem_cores: int = 0
	var tot_cores: int = 0
	if grid != null:
		destroyed_pct = clampf(1.0 - grid.get_structural_integrity(), 0.0, 1.0)
		if grid.building_voxels_initial > 0:
			carved_vox = maxi(0, grid.building_voxels_initial - grid.building_voxels_remaining)
		else:
			carved_vox = maxi(0, grid._destructible_voxels_initial - grid.remaining_destructible)
		rem_cores = grid.remaining_cores
		tot_cores = grid.total_cores

	var is_clear: bool = (
		game_phase == VoxelTypes.GamePhase.STAGE_CLEAR
		or game_phase == VoxelTypes.GamePhase.EXPANDING
	)
	var conds: Array[bool] = [
		destroyed_pct >= 0.08 or carved_vox >= 100,
		max_collapse >= 12 or destroyed_pct >= 0.22,
		core_damaged or (tot_cores > 0 and rem_cores < tot_cores) or destroyed_pct >= 0.38,
		max_collapse >= 30 or destroyed_pct >= 0.58,
		finisher_triggered or (tot_cores > 0 and rem_cores <= 0) or is_clear,
	]

	var stg_off: int = maxi(0, stage_num - 1)
	var early_scale: float = 1.0
	if stage_num <= 4 and (econ == null or int(econ.total_ascensions) == 0):
		early_scale = 0.16 + 0.15 * float(stg_off)
	var stage_base: float = (140.0 + 95.0 * float(stg_off)) * pow(2.15, float(mini(stg_off, 8))) * early_scale

	for i: int in range(TOTAL_MILESTONES):
		if (completed_mask & (1 << i)) != 0 or not conds[i]:
			continue
		completed_mask |= (1 << i)
		var base_reward: float = stage_base * REWARD_MULTS[i]
		var gained: float = 0.0
		if econ != null and not is_temp_mode:
			gained = float(econ.add_scrap(base_reward, 1.0, "milestones"))
		last_reached_title = TITLES[i]
		last_reached_reward = gained
		last_reached_seq += 1
		var next_i: int = get_next_index()
		var next_t: String = TITLES[next_i] if next_i >= 0 else ""
		out_events.append({
			"type": "building_milestone_reached",
			"index": i,
			"completed_count": get_completed_count(),
			"total": TOTAL_MILESTONES,
			"id": IDS[i],
			"title": TITLES[i],
			"desc": DESCS[i],
			"reward_scrap": gained,
			"next_title": next_t,
		})
	return get_completed_count()


func get_snapshot() -> Dictionary:
	var items: Array[Dictionary] = []
	for i: int in range(TOTAL_MILESTONES):
		items.append({
			"index": i,
			"id": IDS[i],
			"title": TITLES[i],
			"desc": DESCS[i],
			"completed": (completed_mask & (1 << i)) != 0,
		})
	var next_i: int = get_next_index()
	return {
		"completed_mask": completed_mask,
		"completed_count": get_completed_count(),
		"total": TOTAL_MILESTONES,
		"items": items,
		"next_index": next_i,
		"next_title": TITLES[next_i] if next_i >= 0 else "",
		"last_reached_title": last_reached_title,
		"last_reached_reward": last_reached_reward,
		"last_reached_seq": last_reached_seq,
	}
