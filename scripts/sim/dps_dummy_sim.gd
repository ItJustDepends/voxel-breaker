class_name DpsDummySim
extends RefCounted

## Milestone 12: Regenerating Armored Voxel DPS Training Dummy for the 3D Clubhouse.
## Evaluates live active Character, Weapon Archetype, Equipment, Prestige, and Evolution
## modifiers with rolling 1s / 5s DPS telemetry and peak DPS tracking.
## Pure RefCounted simulation sub-system (zero Node or rendering dependencies).

const BASE_MAX_HP: float = 10000.0
const REGEN_FRAC_PER_SEC: float = 0.25
const RECOIL_DECAY_RATE: float = 5.2
const WINDOW_1S: float = 1.0
const WINDOW_5S: float = 5.0

var hp: float = BASE_MAX_HP
var max_hp: float = BASE_MAX_HP
var dps_1s: float = 0.0
var dps_5s: float = 0.0
var peak_dps: float = 0.0
var last_hit_dmg: float = 0.0
var last_crater_voxels: int = 0
var total_hits: int = 0
var recoil: float = 0.0
var last_element: int = VoxelTypes.Element.NONE
var last_character_id: String = "slugger"
var last_archetype: int = VoxelTypes.WeaponArchetype.BAT

var _time: float = 0.0
var _samples: Array[Dictionary] = []


func reset_stats() -> void:
	hp = BASE_MAX_HP
	max_hp = BASE_MAX_HP
	dps_1s = 0.0
	dps_5s = 0.0
	peak_dps = 0.0
	last_hit_dmg = 0.0
	last_crater_voxels = 0
	total_hits = 0
	recoil = 0.0
	_time = 0.0
	_samples.clear()


func hit_dummy(sim: Variant, charge_ratio: float = 0.0, is_sweet_spot: bool = true) -> Dictionary:
	var chg: float = clampf(charge_ratio, 0.0, 1.0)
	var base_dmg: float = 5.0
	var crater_r: float = 2.2
	var elem: int = VoxelTypes.Element.NONE
	var arch: int = VoxelTypes.WeaponArchetype.BAT
	var cid: String = "slugger"

	if sim != null:
		if sim.economy != null:
			base_dmg *= maxf(1.0, sim.economy.cached_ball_dmg * sim.economy.cached_player_swing_mult)
			crater_r *= maxf(1.0, sim.economy.cached_crater_mult)
			var pt_b: Dictionary = sim.economy.get_prestige_bonuses()
			base_dmg *= maxf(1.0, float(pt_b.get("armor_dmg_mult", 1.0)))
			cid = str(sim.economy.active_character_id)
		if sim.weapon != null:
			arch = sim.weapon.archetype
			crater_r += maxf(0.0, sim.weapon.crater_bonus)
			base_dmg *= maxf(1.0, sim.weapon.armor_pen_mult)
			if is_sweet_spot:
				base_dmg *= maxf(1.0, sim.weapon.sweet_spot_dmg_mult)
			if sim.weapon.multi_hit_cap > 1:
				base_dmg *= 1.0 + 0.18 * float(sim.weapon.multi_hit_cap - 1)
		if sim.player != null:
			elem = sim.player.state.bat_element
		if elem == VoxelTypes.Element.NONE and sim.weapon != null and sim.weapon.dual_elem_primer:
			elem = VoxelTypes.Element.FIRE
		if sim.economy != null and elem != VoxelTypes.Element.NONE:
			var espec: Dictionary = sim.economy.get_active_evolution_spec(elem)
			if not espec.is_empty():
				base_dmg *= maxf(1.0, float(espec.get("dmg_mult", 1.0)))
				crater_r *= maxf(1.0, float(espec.get("crater_mult", 1.0)))

	var charge_mult: float = lerpf(1.0, 5.0, chg)
	var sweet_mult: float = 1.35 if is_sweet_spot else 1.0
	var dmg: float = maxf(1.0, base_dmg * charge_mult * sweet_mult)
	var crater_vox: int = maxi(4, int(roundf(crater_r * crater_r * crater_r * 1.65)))

	# Scale dummy HP up gracefully for late-game BigNum builds so health bar stays readable
	if dmg * 4.0 > max_hp:
		max_hp = dmg * 8.0
		hp = max_hp
	hp -= dmg
	if hp <= 0.0:
		hp = max_hp

	total_hits += 1
	last_hit_dmg = dmg
	last_crater_voxels = crater_vox
	recoil = 1.0
	last_element = elem
	last_character_id = cid
	last_archetype = arch

	_samples.append({"t": _time, "dmg": dmg})
	_recompute_dps()
	return {
		"damage": dmg,
		"crater_voxels": crater_vox,
		"is_sweet_spot": is_sweet_spot,
		"charge_ratio": chg,
		"element": elem,
		"character_id": cid,
		"archetype": arch,
		"dps_1s": dps_1s,
		"dps_5s": dps_5s,
		"peak_dps": peak_dps,
		"total_hits": total_hits,
		"recoil": recoil,
	}


func step(dt: float) -> void:
	if dt <= 0.0:
		return
	_time += dt
	recoil = maxf(0.0, recoil - dt * RECOIL_DECAY_RATE)
	hp = minf(max_hp, hp + max_hp * REGEN_FRAC_PER_SEC * dt)
	_recompute_dps()


func get_snapshot() -> Dictionary:
	return {
		"hp": hp,
		"max_hp": max_hp,
		"dps_1s": dps_1s,
		"dps_5s": dps_5s,
		"peak_dps": peak_dps,
		"last_hit_dmg": last_hit_dmg,
		"last_crater_voxels": last_crater_voxels,
		"total_hits": total_hits,
		"recoil": recoil,
		"element": last_element,
		"character_id": last_character_id,
		"archetype": last_archetype,
	}


func _recompute_dps() -> void:
	var cut_5: float = _time - WINDOW_5S
	var cut_1: float = _time - WINDOW_1S
	var kept: Array[Dictionary] = []
	var sum_1: float = 0.0
	var sum_5: float = 0.0
	for s: Dictionary in _samples:
		var st: float = float(s["t"])
		if st >= cut_5:
			kept.append(s)
			var d: float = float(s["dmg"])
			sum_5 += d
			if st >= cut_1:
				sum_1 += d
	_samples = kept
	dps_1s = sum_1 / WINDOW_1S
	dps_5s = sum_5 / WINDOW_5S
	peak_dps = maxf(peak_dps, maxf(dps_1s, dps_5s))
