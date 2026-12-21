class_name StageModifiers
extends RefCounted

## Milestone 6: 8 Dynamic Stage Modifiers applied deterministically per stage.
## Pure simulation module (zero Node or rendering dependencies).

const MODIFIER_IDS: PackedStringArray = [
	"gold_rush",
	"glass_cannon",
	"earthquake",
	"overcharged",
	"gravity_flux",
	"reinforced",
	"volatile",
	"ball_frenzy",
]

static var _specs: Dictionary = {}
static var _initialized: bool = false


static func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true
	_specs = {
		"gold_rush": {
			"id": "gold_rush",
			"name": "Gold Rush",
			"desc": "Golden ore veins thread the fortress — 2.0x Scrap yield on every break!",
			"badge_color": Color(1.0, 0.84, 0.22, 1.0),
			"scrap_mult": 2.0,
			"hp_mult": 1.0,
			"gravity_mult": 1.0,
			"turret_rate_mult": 1.0,
			"bonus_balls": 0,
		},
		"glass_cannon": {
			"id": "glass_cannon",
			"name": "Glass Cannon",
			"desc": "Brittle walls at 0.5x HP, faster enemy turrets, and +50% Scrap bonus.",
			"badge_color": Color(0.54, 0.90, 1.0, 1.0),
			"scrap_mult": 1.5,
			"hp_mult": 0.5,
			"gravity_mult": 1.0,
			"turret_rate_mult": 1.45,
			"bonus_balls": 0,
		},
		"earthquake": {
			"id": "earthquake",
			"name": "Earthquake",
			"desc": "Periodic seismic tremors rattle supports & trigger chain collapses (+35% Scrap).",
			"badge_color": Color(0.96, 0.56, 0.20, 1.0),
			"scrap_mult": 1.35,
			"hp_mult": 1.0,
			"gravity_mult": 1.0,
			"turret_rate_mult": 1.0,
			"bonus_balls": 0,
		},
		"overcharged": {
			"id": "overcharged",
			"name": "Overcharged",
			"desc": "High-voltage surge boosts turret tempo & elemental energy (+40% Scrap).",
			"badge_color": Color(0.68, 0.44, 1.0, 1.0),
			"scrap_mult": 1.4,
			"hp_mult": 1.0,
			"gravity_mult": 1.0,
			"turret_rate_mult": 1.65,
			"bonus_balls": 0,
		},
		"gravity_flux": {
			"id": "gravity_flux",
			"name": "Gravity Flux",
			"desc": "Low-gravity arena sends soaring high-arc shots straight onto upper towers (+30% Scrap).",
			"badge_color": Color(0.30, 0.86, 0.96, 1.0),
			"scrap_mult": 1.3,
			"hp_mult": 1.0,
			"gravity_mult": 0.62,
			"turret_rate_mult": 1.0,
			"bonus_balls": 0,
		},
		"reinforced": {
			"id": "reinforced",
			"name": "Reinforced",
			"desc": "Heavy masonry fortification (+50% voxel HP) paying a massive +75% Scrap bounty.",
			"badge_color": Color(0.72, 0.78, 0.88, 1.0),
			"scrap_mult": 1.75,
			"hp_mult": 1.5,
			"gravity_mult": 1.0,
			"turret_rate_mult": 1.0,
			"bonus_balls": 0,
		},
		"volatile": {
			"id": "volatile",
			"name": "Volatile",
			"desc": "Extra fuel barrels embedded inside masonry walls for explosive chains (+45% Scrap).",
			"badge_color": Color(1.0, 0.30, 0.16, 1.0),
			"scrap_mult": 1.45,
			"hp_mult": 1.0,
			"gravity_mult": 1.0,
			"turret_rate_mult": 1.0,
			"bonus_balls": 0,
		},
		"ball_frenzy": {
			"id": "ball_frenzy",
			"name": "Ball Frenzy",
			"desc": "+2 bonus balls deployed into the arena for relentless multi-ball mayhem (+25% Scrap).",
			"badge_color": Color(1.0, 0.46, 0.78, 1.0),
			"scrap_mult": 1.25,
			"hp_mult": 1.0,
			"gravity_mult": 1.0,
			"turret_rate_mult": 1.20,
			"bonus_balls": 2,
		},
	}


static func get_all_ids() -> Array[String]:
	_ensure_init()
	var ids: Array[String] = []
	for id: String in MODIFIER_IDS:
		ids.append(id)
	return ids


static func get_modifier(mod_id: String) -> Dictionary:
	_ensure_init()
	if _specs.has(mod_id):
		return (_specs[mod_id] as Dictionary).duplicate(false)
	return {}


static func pick_for_stage(stage_idx: int, stage_seed: int, allow_modifiers: bool = true) -> String:
	_ensure_init()
	if not allow_modifiers or stage_idx < 2:
		return ""
	var rng := RandomNumberGenerator.new()
	var mixed: int = int(((stage_idx + 1) * 2654435761) ^ (stage_seed * 1013904223 + 0x4D6F6436))
	rng.seed = mixed if mixed != 0 else 1337
	var idx: int = rng.randi_range(0, MODIFIER_IDS.size() - 1)
	return MODIFIER_IDS[idx]


static func apply_to_grid(grid: VoxelGrid, mod_id: String, seed_val: int) -> Dictionary:
	_ensure_init()
	var summary: Dictionary = {
		"mod_id": mod_id,
		"modified_cells": 0,
		"explosives_added": 0,
		"gold_veins_painted": 0,
		"hp_scaled_cells": 0,
	}
	if grid == null or not _specs.has(mod_id):
		return summary
	var spec: Dictionary = _specs[mod_id] as Dictionary
	var rng := RandomNumberGenerator.new()
	rng.seed = (seed_val ^ 0x51A9E7) if (seed_val ^ 0x51A9E7) != 0 else 4242

	var hp_mult: float = float(spec.get("hp_mult", 1.0))
	if absf(hp_mult - 1.0) > 0.001:
		var scaled: int = _apply_hp_scale(grid, hp_mult)
		summary["hp_scaled_cells"] = scaled
		summary["modified_cells"] = int(summary["modified_cells"]) + scaled

	if mod_id == "gold_rush":
		var gold_count: int = _apply_gold_veins(grid, rng)
		summary["gold_veins_painted"] = gold_count
		summary["modified_cells"] = int(summary["modified_cells"]) + gold_count
	elif mod_id == "volatile":
		var exp_count: int = _apply_volatile_kegs(grid, rng)
		summary["explosives_added"] = exp_count
		summary["modified_cells"] = int(summary["modified_cells"]) + exp_count

	return summary


static func _apply_hp_scale(grid: VoxelGrid, hp_mult: float) -> int:
	var count: int = 0
	var total: int = grid.materials.size()
	for i: int in range(total):
		var mat_id: int = grid.materials[i]
		if mat_id == 0:
			continue
		if (grid.flags[i] & (VoxelGrid.FLAG_TERRAIN | VoxelGrid.FLAG_ANCHOR)) != 0:
			continue
		var kind: int = VoxelPalettes.get_kind(mat_id)
		if kind == VoxelTypes.BrickKind.INDESTRUCTIBLE or kind == VoxelTypes.BrickKind.BUMPER or kind == VoxelTypes.BrickKind.VAULT_GATE:
			continue
		var cur_hp: int = grid.hp[i]
		if cur_hp <= 0 or cur_hp >= 255:
			continue
		var next_hp: int = clampi(int(round(float(cur_hp) * hp_mult)), 1, 254)
		if next_hp != cur_hp:
			grid.hp[i] = next_hp
			count += 1
	return count


static func _apply_gold_veins(grid: VoxelGrid, rng: RandomNumberGenerator) -> int:
	var painted: int = 0
	var cs_info: Dictionary = grid.get_called_shot_target()
	var cs_idx: int = -1
	if not cs_info.is_empty():
		var cs_cell: Vector3i = cs_info["cell"] as Vector3i
		cs_idx = grid.idx(cs_cell.x, cs_cell.y, cs_cell.z)
	var total: int = grid.materials.size()
	for i: int in range(total):
		if i == cs_idx:
			continue
		var mat_id: int = grid.materials[i]
		if mat_id == 0:
			continue
		if (grid.flags[i] & (VoxelGrid.FLAG_TERRAIN | VoxelGrid.FLAG_ANCHOR)) != 0:
			continue
		var kind: int = VoxelPalettes.get_kind(mat_id)
		if kind != VoxelTypes.BrickKind.STANDARD:
			continue
		if rng.randf() < 0.09:
			# MAT_INDUSTRIAL_PIPE is gleaming metallic gold (#D69B2E, STANDARD, non-terrain)
			grid.materials[i] = VoxelPalettes.MAT_INDUSTRIAL_PIPE
			painted += 1
	if painted > 0:
		grid.dirty_chunks.fill(1)
	return painted


static func _apply_volatile_kegs(grid: VoxelGrid, rng: RandomNumberGenerator) -> int:
	var candidates: Array[Vector3i] = []
	var cs_info: Dictionary = grid.get_called_shot_target()
	var has_cs: bool = not cs_info.is_empty()
	var cs_cell: Vector3i = (cs_info["cell"] as Vector3i) if has_cs else Vector3i(-1, -1, -1)
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	for z: int in range(1, d - 1, 2):
		for y: int in range(2, h - 1, 2):
			for x: int in range(1, w - 1, 2):
				if has_cs and x == cs_cell.x and y == cs_cell.y and z == cs_cell.z:
					continue
				var i: int = grid.idx(x, y, z)
				var mat_id: int = grid.materials[i]
				if mat_id == 0:
					continue
				if (grid.flags[i] & (VoxelGrid.FLAG_TERRAIN | VoxelGrid.FLAG_ANCHOR | VoxelGrid.FLAG_SHIELDED)) != 0:
					continue
				if VoxelPalettes.get_kind(mat_id) != VoxelTypes.BrickKind.STANDARD:
					continue
				candidates.append(Vector3i(x, y, z))
	if candidates.is_empty():
		return 0

	var target: int = mini(candidates.size(), 12 + clampi(grid.plot_tier, 0, 3) * 5)
	var added: int = 0
	var used: Dictionary = {}
	var attempts: int = mini(candidates.size() * 2, target * 4)
	for _k: int in range(attempts):
		if added >= target:
			break
		var pick: int = rng.randi_range(0, candidates.size() - 1)
		if used.has(pick):
			continue
		used[pick] = true
		var c: Vector3i = candidates[pick]
		grid.set_voxel(c.x, c.y, c.z, VoxelPalettes.MAT_FUEL_BARREL)
		added += 1
	return added
