class_name CollectionTracker
extends RefCounted

## Milestone 8: Lifetime Museum & Trophy Clubhouse Collection Tracker.
## Pure RefCounted simulation tracker (zero Node or rendering dependencies).

const TOTAL_PROJECTILE_ENTRIES: int = 27
const TOTAL_REACTION_ENTRIES: int = 6
const TOTAL_BOSS_TROPHIES: int = 5
const TOTAL_RARE_MATERIALS: int = 12
const TOTAL_EQUIPMENT_ITEMS: int = 10
const TOTAL_COSMETIC_TRAILS: int = 5
const TOTAL_SYNERGY_ENTRIES: int = 6
const SYNERGY_MASTERY_BONUS_EACH: float = 0.02

const KNOWN_REACTIONS: PackedStringArray = [
	"THERMAL_SHOCK",
	"MELTDOWN",
	"SUPERCONDUCT",
	"TOXIC_IGNITION",
	"ACID_ARC",
	"CRYO_BLIGHT",
]
const KNOWN_SYNERGIES: PackedStringArray = [
	"THERMAL_FRACTURE",
	"HYDRO_ARC",
	"SINGULARITY_DETONATION",
	"MOLTEN_TUNNELER",
	"CRYO_SHATTER",
	"CLUSTER_BARRAGE",
]

var reactions_discovered: Array[String] = []
var materials_discovered: Array[int] = []
var synergies_discovered: Array[String] = []
var synergy_counts: Dictionary = {}
var lifetime_voxels_destroyed: int = 0
var largest_collapse_voxels: int = 0
var highest_combo: int = 0


func reset() -> void:
	reactions_discovered.clear()
	materials_discovered.clear()
	synergies_discovered.clear()
	synergy_counts.clear()
	lifetime_voxels_destroyed = 0
	largest_collapse_voxels = 0
	highest_combo = 0


func record_synergy(synergy_id: String) -> bool:
	var key: String = synergy_id.strip_edges().to_upper()
	if not KNOWN_SYNERGIES.has(key):
		return false
	synergy_counts[key] = mini(9999999, int(synergy_counts.get(key, 0)) + 1)
	if synergies_discovered.has(key):
		return false
	synergies_discovered.append(key)
	return true


func get_synergy_count(synergy_id: String) -> int:
	return maxi(0, int(synergy_counts.get(synergy_id.strip_edges().to_upper(), 0)))


func get_synergy_scrap_mult() -> float:
	return 1.0 + float(mini(synergies_discovered.size(), TOTAL_SYNERGY_ENTRIES)) * SYNERGY_MASTERY_BONUS_EACH


func record_reaction(reaction_name: String) -> bool:
	var key: String = reaction_name.strip_edges().to_upper()
	if key.is_empty():
		return false
	if reactions_discovered.has(key):
		return false
	if reactions_discovered.size() >= 32:
		return false
	reactions_discovered.append(key)
	return true


func record_material(mat_id: int) -> bool:
	if mat_id <= 0 or mat_id > 63:
		return false
	if materials_discovered.has(mat_id):
		return false
	materials_discovered.append(mat_id)
	return true


func record_voxels(count: int) -> void:
	if count <= 0:
		return
	lifetime_voxels_destroyed += count


func record_collapse(count: int) -> void:
	if count > largest_collapse_voxels:
		largest_collapse_voxels = count


func record_combo(combo: int) -> void:
	if combo > highest_combo:
		highest_combo = combo


func get_museum_summary(econ: Variant = null) -> Dictionary:
	var evo_unlocked: int = 0
	var specials_unlocked: int = 0
	var bosses_count: int = 0
	var equip_count: int = 0
	var trails_count: int = 1
	var total_asc: int = 0
	var highest_stage: int = 0

	if econ != null:
		evo_unlocked = econ.evolutions_unlocked.size()
		if econ.is_poison_unlocked():
			specials_unlocked += 1
		if econ.is_void_unlocked():
			specials_unlocked += 1
		if econ.get_level("upg_echo_clone") > 0:
			specials_unlocked += 1
		if econ.get_level("crew_orbital_beam") > 0:
			specials_unlocked += 1
		bosses_count = econ.bosses_defeated.size()
		equip_count = econ.equipment_owned.size()
		trails_count = econ.unlocked_trails.size()
		total_asc = econ.total_ascensions
		highest_stage = econ.highest_stage_cleared

	var proj_found: int = clampi(5 + evo_unlocked + specials_unlocked, 0, TOTAL_PROJECTILE_ENTRIES)
	var react_found: int = mini(reactions_discovered.size(), TOTAL_REACTION_ENTRIES)
	var boss_found: int = mini(bosses_count, TOTAL_BOSS_TROPHIES)
	var mat_found: int = mini(materials_discovered.size(), TOTAL_RARE_MATERIALS)
	var eq_found: int = mini(equip_count, TOTAL_EQUIPMENT_ITEMS)
	var trail_found: int = mini(trails_count, TOTAL_COSMETIC_TRAILS)

	var total_items: int = (
		TOTAL_PROJECTILE_ENTRIES
		+ TOTAL_REACTION_ENTRIES
		+ TOTAL_BOSS_TROPHIES
		+ TOTAL_RARE_MATERIALS
		+ TOTAL_EQUIPMENT_ITEMS
		+ TOTAL_COSMETIC_TRAILS
	)
	var found_items: int = proj_found + react_found + boss_found + mat_found + eq_found + trail_found
	var pct: float = clampf((float(found_items) / float(maxi(1, total_items))) * 100.0, 0.0, 100.0)

	return {
		"projectiles": {"found": proj_found, "total": TOTAL_PROJECTILE_ENTRIES},
		"reactions": {"found": react_found, "total": TOTAL_REACTION_ENTRIES, "list": reactions_discovered.duplicate()},
		"boss_trophies": {"found": boss_found, "total": TOTAL_BOSS_TROPHIES},
		"rare_materials": {"found": mat_found, "total": TOTAL_RARE_MATERIALS, "list": materials_discovered.duplicate()},
		"equipment": {"found": eq_found, "total": TOTAL_EQUIPMENT_ITEMS},
		"cosmetic_trails": {"found": trail_found, "total": TOTAL_COSMETIC_TRAILS},
		"synergies": {
			"found": mini(synergies_discovered.size(), TOTAL_SYNERGY_ENTRIES),
			"total": TOTAL_SYNERGY_ENTRIES,
			"list": synergies_discovered.duplicate(),
			"counts": synergy_counts.duplicate(),
			"scrap_mult": get_synergy_scrap_mult(),
		},
		"records": {
			"lifetime_voxels_destroyed": lifetime_voxels_destroyed,
			"largest_collapse_voxels": largest_collapse_voxels,
			"highest_combo": highest_combo,
			"total_ascensions": total_asc,
			"highest_stage_cleared": highest_stage,
		},
		"found_total": found_items,
		"catalog_total": total_items,
		"completion_pct": pct,
	}


func to_dict() -> Dictionary:
	return {
		"reactions_discovered": reactions_discovered.duplicate(),
		"materials_discovered": materials_discovered.duplicate(),
		"synergies_discovered": synergies_discovered.duplicate(),
		"synergy_counts": synergy_counts.duplicate(),
		"lifetime_voxels_destroyed": lifetime_voxels_destroyed,
		"largest_collapse_voxels": largest_collapse_voxels,
		"highest_combo": highest_combo,
	}


func from_dict(d: Dictionary) -> void:
	reset()
	if d.is_empty():
		return
	var rd_v: Variant = d.get("reactions_discovered", [])
	if rd_v is Array:
		for item: Variant in (rd_v as Array):
			record_reaction(str(item))
	var md_v: Variant = d.get("materials_discovered", [])
	if md_v is Array:
		for item: Variant in (md_v as Array):
			record_material(int(item))
	var sd_v: Variant = d.get("synergies_discovered", [])
	if sd_v is Array:
		for item: Variant in (sd_v as Array):
			var sk: String = str(item).strip_edges().to_upper()
			if KNOWN_SYNERGIES.has(sk) and not synergies_discovered.has(sk):
				synergies_discovered.append(sk)
	var sc_v: Variant = d.get("synergy_counts", {})
	if sc_v is Dictionary:
		for k: Variant in (sc_v as Dictionary).keys():
			var sk: String = str(k).strip_edges().to_upper()
			if KNOWN_SYNERGIES.has(sk):
				var cnt: int = clampi(int((sc_v as Dictionary)[k]), 0, 9999999)
				if cnt > 0:
					synergy_counts[sk] = cnt
					if not synergies_discovered.has(sk):
						synergies_discovered.append(sk)
	lifetime_voxels_destroyed = maxi(0, int(d.get("lifetime_voxels_destroyed", 0)))
	largest_collapse_voxels = maxi(0, int(d.get("largest_collapse_voxels", 0)))
	highest_combo = maxi(0, int(d.get("highest_combo", 0)))
