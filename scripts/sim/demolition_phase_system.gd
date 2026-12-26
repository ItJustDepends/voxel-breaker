class_name DemolitionPhaseSystem
extends RefCounted

## Release 21C: 6 Emergent Demolition Phases per building (strictly monotonic forward progression).
## Pure RefCounted simulation module (zero Node or rendering dependencies).

const BuildingMilestoneSystemScript := preload("res://scripts/sim/building_milestone_system.gd")

enum DemoPhase {
	BREACH = 0,
	EXPOSURE = 1,
	DESTABILIZATION = 2,
	CRITICAL_FAILURE = 3,
	DEMOLITION = 4,
	SALVAGE = 5,
}

const PHASE_NAMES: Array[String] = [
	"BREACH",
	"EXPOSURE",
	"DESTABILIZATION",
	"CRITICAL FAILURE",
	"DEMOLITION",
	"SALVAGE",
]

const PHASE_HINTS: Array[String] = [
	"Crack the exterior shell",
	"Interior structure & cores exposed",
	"Load-bearing supports weakening",
	"Structural collapse imminent",
	"Total demolition underway",
	"Ruin salvage & inspection",
]

const PHASE_COLORS: Array[Color] = [
	Color(0.55, 0.78, 0.98, 1.0), # BREACH — steel blue
	Color(0.98, 0.80, 0.30, 1.0), # EXPOSURE — amber
	Color(1.00, 0.56, 0.20, 1.0), # DESTABILIZATION — orange
	Color(1.00, 0.28, 0.26, 1.0), # CRITICAL FAILURE — crimson
	Color(1.00, 0.88, 0.32, 1.0), # DEMOLITION — gold
	Color(0.38, 0.92, 0.58, 1.0), # SALVAGE — emerald
]

var current_phase: int = DemoPhase.BREACH
var milestones: BuildingMilestoneSystemScript = BuildingMilestoneSystemScript.new()


func reset() -> void:
	current_phase = DemoPhase.BREACH
	milestones.reset()


func evaluate(
	grid: VoxelGrid,
	game_phase: int,
	finisher_armed: bool,
	finisher_triggered: bool,
	max_collapse: int,
	core_damaged: bool,
	out_events: Array[Dictionary],
	econ: Variant = null,
	stage_num: int = 1,
	is_temp_mode: bool = false
) -> int:
	var destroyed_pct: float = 0.0
	var rem_cores: int = 0
	var tot_cores: int = 0
	if grid != null:
		destroyed_pct = clampf(1.0 - grid.get_structural_integrity(), 0.0, 1.0)
		rem_cores = grid.remaining_cores
		tot_cores = grid.total_cores

	var target: int = current_phase
	if destroyed_pct >= 0.18 or core_damaged:
		target = maxi(target, DemoPhase.EXPOSURE)
	if destroyed_pct >= 0.45 or max_collapse >= 40:
		target = maxi(target, DemoPhase.DESTABILIZATION)
	if destroyed_pct >= 0.72 or finisher_armed or (tot_cores > 0 and rem_cores == 1):
		target = maxi(target, DemoPhase.CRITICAL_FAILURE)
	if finisher_triggered or (tot_cores > 0 and rem_cores <= 0):
		target = maxi(target, DemoPhase.DEMOLITION)
	if game_phase == VoxelTypes.GamePhase.STAGE_CLEAR or game_phase == VoxelTypes.GamePhase.EXPANDING:
		target = maxi(target, DemoPhase.SALVAGE)

	if target > current_phase:
		current_phase = target
		out_events.append({
			"type": "demolition_phase_changed",
			"phase": current_phase,
			"name": PHASE_NAMES[current_phase],
			"hint": PHASE_HINTS[current_phase],
			"color": PHASE_COLORS[current_phase],
		})
	var ms_events: Array[Dictionary] = []
	if econ != null:
		ms_events = out_events
	milestones.evaluate(grid, game_phase, finisher_triggered, max_collapse, core_damaged, ms_events, econ, stage_num, is_temp_mode)
	return current_phase


func get_snapshot() -> Dictionary:
	var idx: int = clampi(current_phase, 0, PHASE_NAMES.size() - 1)
	return {
		"phase": idx,
		"name": PHASE_NAMES[idx],
		"hint": PHASE_HINTS[idx],
		"color": PHASE_COLORS[idx],
	}
