class_name SpeedControlSystem
extends RefCounted

## Milestone 21B: Optional Progression-Unlocked Simulation Speed Control (1.0x .. 4.0x).
## Unlocks progressively across Ascensions, Automation & Prestige while automatically
## slowing back to 1.0x during manual batting (2.8s grace window) and temporary modes
## so active batting timing always stays crisp and readable.
## Pure RefCounted (zero Node/rendering dependencies).

const SPEEDS: PackedFloat32Array = [1.0, 1.5, 2.0, 3.0, 4.0]
const MANUAL_BATTING_GRACE_SEC: float = 2.8

var selected_speed: float = 1.0
var manual_override_timer: float = 0.0


static func _total_prestige_ranks(econ: Variant) -> int:
	if econ == null:
		return 0
	var total: int = 0
	var pr: Dictionary = econ.prestige_ranks
	for k: Variant in pr.keys():
		total += maxi(0, int(pr[k]))
	return total


static func get_max_unlocked_speed(econ: Variant) -> float:
	if econ == null:
		return 1.0
	var asc: int = int(econ.total_ascensions)
	var crew_cnt: int = int(econ.get_total_crew_count())
	var max_spd: float = 1.0
	if asc >= 1:
		max_spd = 1.5
		if crew_cnt >= 10 or econ.get_prestige_rank("pt_auto_foreman") > 0:
			max_spd = 2.0
	if asc >= 3 or _total_prestige_ranks(econ) >= 4:
		max_spd = maxf(max_spd, 3.0)
	if asc >= 5 and crew_cnt >= 25:
		max_spd = 4.0
	return max_spd


func reset() -> void:
	selected_speed = 1.0
	manual_override_timer = 0.0


func notify_manual_batting() -> void:
	manual_override_timer = MANUAL_BATTING_GRACE_SEC


func set_speed(econ: Variant, spd: float) -> float:
	var max_u: float = get_max_unlocked_speed(econ)
	var best: float = 1.0
	var best_diff: float = INF
	for s: float in SPEEDS:
		if s > max_u + 0.001:
			continue
		var d: float = absf(spd - s)
		if d < best_diff:
			best_diff = d
			best = s
	selected_speed = best
	return selected_speed


func cycle_speed(econ: Variant) -> float:
	var max_u: float = get_max_unlocked_speed(econ)
	var unlocked: Array[float] = []
	for s: float in SPEEDS:
		if s <= max_u + 0.001:
			unlocked.append(s)
	if unlocked.size() <= 1:
		selected_speed = 1.0
		return 1.0
	var cur_idx: int = 0
	for i: int in range(unlocked.size()):
		if absf(unlocked[i] - selected_speed) < 0.05:
			cur_idx = i
			break
	selected_speed = unlocked[(cur_idx + 1) % unlocked.size()]
	return selected_speed


func get_effective_scale(sim: Variant, dt: float) -> float:
	if manual_override_timer > 0.0 and dt > 0.0:
		manual_override_timer = maxf(0.0, manual_override_timer - dt)
	if sim == null:
		return 1.0
	if sim.is_temporary_mode_active() or (sim.batting_cage != null and sim.batting_cage.active):
		return 1.0
	var max_u: float = get_max_unlocked_speed(sim.economy)
	if selected_speed > max_u + 0.001:
		selected_speed = max_u
	if manual_override_timer > 0.0:
		return 1.0
	return clampf(selected_speed, 1.0, max_u)


func get_snapshot(econ: Variant) -> Dictionary:
	var max_u: float = get_max_unlocked_speed(econ)
	var clamped_sel: float = minf(selected_speed, max_u)
	var manual_slowed: bool = manual_override_timer > 0.0 and clamped_sel > 1.01
	var eff: float = 1.0 if manual_slowed else clamped_sel
	return {
		"selected": clamped_sel,
		"effective": eff,
		"max_unlocked": max_u,
		"manual_slowed": manual_slowed,
		"manual_grace_rem": manual_override_timer,
	}
