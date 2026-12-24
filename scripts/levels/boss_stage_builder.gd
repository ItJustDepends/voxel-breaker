class_name BossStageBuilder
extends RefCounted

# Milestone 6: 5 Iconic Boss Megastructures appearing every 10th stage
# (0-based stage_num = 9, 19, 29, 39, 49 -> cycling on higher loops).
# Every fortress is 100% destructible on DioramaKit with tracked structural
# components (columns, legs, ice shells, rotating plates, detachable turret pods).

const _Kit := preload("res://scripts/levels/diorama_kit.gd")

const BOSS_ORDER: Array[String] = [
	"iron_cathedral",
	"walking_foundry",
	"frozen_leviathan",
	"clockwork_colossus",
	"worldbreaker",
]

const ROMAN_TIERS: Array[String] = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]


static func is_boss_stage(stage_num: int) -> bool:
	return stage_num >= 9 and ((stage_num + 1) % 10) == 0


static func get_all_boss_ids() -> Array[String]:
	return BOSS_ORDER.duplicate()


static func get_boss_id_for_stage(stage_num: int) -> String:
	if not is_boss_stage(stage_num):
		return ""
	var cycle_idx: int = ((stage_num + 1) / 10 - 1) % BOSS_ORDER.size()
	return BOSS_ORDER[cycle_idx]


static func get_boss_info(boss_id: String) -> Dictionary:
	match boss_id:
		"walking_foundry":
			return {
				"id": "walking_foundry",
				"name": "The Walking Foundry",
				"subtitle": "Cripple all 4 industrial legs to drop the smelting hull & shatter 10 Cores",
				"mechanic": "4 Industrial Legs — Sever the legs to slam the furnace chassis down",
				"unlock_desc": "+15% Crew & Cannon Output",
				"stage_milestone": 20,
				"max_phases": 1,
				"biome_id": VoxelTypes.BiomeId.INDUSTRIAL_DEPOT,
				"core_count": 10,
			}
		"frozen_leviathan":
			return {
				"id": "frozen_leviathan",
				"name": "The Frozen Leviathan",
				"subtitle": "Burn regenerating glacial shells to expose thermal reactors & break 12 Cores",
				"mechanic": "Regenerating Ice Armor — Burn glacial shells to halt regrowth",
				"unlock_desc": "+20% Elemental Reaction Scrap & Essence",
				"stage_milestone": 30,
				"max_phases": 1,
				"biome_id": VoxelTypes.BiomeId.NORDIC_FROSTSPIRE,
				"core_count": 12,
			}
		"clockwork_colossus":
			return {
				"id": "clockwork_colossus",
				"name": "The Clockwork Colossus",
				"subtitle": "Breach rotating shield plates during weak-point windows & break 12 Cores",
				"mechanic": "Rotating Shield Plates — Strike during open weak-point windows",
				"unlock_desc": "+15% Sweet-Spot & Critical Swing Power",
				"stage_milestone": 40,
				"max_phases": 2,
				"biome_id": VoxelTypes.BiomeId.CLOCKWORK_GORGE,
				"core_count": 12,
			}
		"worldbreaker":
			return {
				"id": "worldbreaker",
				"name": "The Worldbreaker",
				"subtitle": "3-Phase Fortress — Detach turret pods, drop shields & shatter 14 Cores",
				"mechanic": "3-Phase Siege Fortress — Detachable turret pods & phased core shields",
				"unlock_desc": "+25% All-Scrap Mastery",
				"stage_milestone": 50,
				"max_phases": 3,
				"biome_id": VoxelTypes.BiomeId.SUNSET_FORTRESS,
				"core_count": 14,
			}
		_:
			return {
				"id": "iron_cathedral",
				"name": "The Iron Cathedral",
				"subtitle": "Shatter 4 load-bearing columns to collapse the vaulted nave & break 10 Cores",
				"mechanic": "4 Load-Bearing Columns — Topple them to bring down the vaulted nave",
				"unlock_desc": "+15% Collapse Scrap",
				"stage_milestone": 10,
				"max_phases": 1,
				"biome_id": VoxelTypes.BiomeId.SUNSET_FORTRESS,
				"core_count": 10,
			}


static func _roman_mk(mat_tier: int) -> String:
	if mat_tier <= 1:
		return ""
	var idx: int = mat_tier - 1
	if idx < ROMAN_TIERS.size():
		return " Mk.%s" % ROMAN_TIERS[idx]
	return " Mk.%d" % mat_tier


static func preview_boss_metadata(
	boss_id: String,
	tier: int,
	stage_num: int,
	material_tier: int = 1
) -> VoxelTypes.StageMetadata:
	var info: Dictionary = get_boss_info(boss_id)
	var clamped_tier: int = clampi(tier, 0, 3)
	var mat_tier: int = maxi(1, material_tier)
	var s_num: int = maxi(0, stage_num)
	var seed_val: int = 70001 + s_num * 919 + clamped_tier * 211 + BOSS_ORDER.find(String(info["id"])) * 409
	return VoxelTypes.StageMetadata.new(
		String(info["name"]) + _roman_mk(mat_tier),
		String(info["subtitle"]),
		int(info["biome_id"]),
		int(info["core_count"]),
		seed_val,
		clamped_tier,
		mat_tier,
		s_num + 1
	)


static func build_boss_stage(
	grid: VoxelGrid,
	boss_id: String,
	tier: int,
	stage_num: int,
	material_tier: int = 1
) -> Dictionary:
	var info: Dictionary = get_boss_info(boss_id)
	var resolved_id: String = String(info["id"])
	var clamped_tier: int = clampi(tier, 0, 3)
	var mat_tier: int = maxi(1, material_tier)
	var s_num: int = maxi(0, stage_num)
	var seed_val: int = 70001 + s_num * 919 + clamped_tier * 211 + BOSS_ORDER.find(resolved_id) * 409

	VoxelPalettes.ensure_initialized()
	grid.set_plot_tier(clamped_tier)
	grid.clear()
	grid.begin_bulk_edit()

	var foul_z: int = _Kit.compute_foul_line_z_cell(grid)
	var crust_max_z: int = maxi(16, foul_z - 4)
	var cores: Array[Vector3i] = []
	var comp_defs: Array[Dictionary] = []
	var called_shot: Dictionary = {}

	match resolved_id:
		"walking_foundry":
			called_shot = _build_walking_foundry(grid, crust_max_z, foul_z, seed_val, cores, comp_defs)
		"frozen_leviathan":
			called_shot = _build_frozen_leviathan(grid, crust_max_z, foul_z, seed_val, cores, comp_defs)
		"clockwork_colossus":
			called_shot = _build_clockwork_colossus(grid, crust_max_z, foul_z, seed_val, cores, comp_defs)
		"worldbreaker":
			called_shot = _build_worldbreaker(grid, crust_max_z, foul_z, seed_val, cores, comp_defs)
		_:
			called_shot = _build_iron_cathedral(grid, crust_max_z, foul_z, seed_val, cores, comp_defs)

	_place_boss_tactical_flanks(grid, crust_max_z)
	_place_boss_m11_demo_toys(grid, crust_max_z)
	_place_boss_forecourt(grid, crust_max_z, seed_val)
	_tag_called_shot_safe(
		grid,
		called_shot.get("cell", Vector3i(grid.width / 2, 16, crust_max_z - 16)),
		String(called_shot.get("label", "BOSS KEYSTONE")),
		crust_max_z
	)

	var components: Array[Dictionary] = []
	for cdef: Dictionary in comp_defs:
		components.append(_finalize_component(
			grid,
			String(cdef["name"]),
			String(cdef["type"]),
			cdef["bounds_min"],
			cdef["bounds_max"]
		))

	_Kit.apply_material_tier_scaling(grid, s_num, mat_tier)
	grid.end_bulk_edit()

	var meta := VoxelTypes.StageMetadata.new(
		String(info["name"]) + _roman_mk(mat_tier),
		String(info["subtitle"]),
		int(info["biome_id"]),
		grid.total_cores,
		seed_val,
		clamped_tier,
		mat_tier,
		s_num + 1
	)
	return {
		"meta": meta,
		"boss_id": resolved_id,
		"components": components,
	}


# ==============================================================================
# BOSS 1: THE IRON CATHEDRAL (4 Load-Bearing Columns -> Vaulted Nave Collapse)
# ==============================================================================
static func _build_iron_cathedral(
	grid: VoxelGrid,
	crust_max_z: int,
	foul_z: int,
	seed_val: int,
	cores: Array[Vector3i],
	comp_defs: Array[Dictionary]
) -> Dictionary:
	var P := VoxelPalettes
	var w: int = grid.width
	var cx: int = w / 2
	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"foul_z_cell": foul_z,
		"surface_mat": P.MAT_COBBLE,
		"surface_alt": P.MAT_GRAVEL,
		"mid_mat": P.MAT_CLIFF_ROCK,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_COBBLE,
		"apron_alt": P.MAT_GRAVEL,
		"foul_mat": P.MAT_HAZARD_CURB,
		"curb_mat": P.MAT_CLIFF_ROCK,
		"road_mat": P.MAT_COBBLE,
		"flank_height": 11,
	})

	var z_mid: int = int(crust_max_z * 0.44)
	var col_dx: int = maxi(14, w / 4)
	var col_dz: int = maxi(10, int(crust_max_z * 0.16))
	var col_top: int = 18

	# 4 Massive Gothic Load-Bearing Columns supporting the entire elevated cathedral nave
	var col_specs: Array[Dictionary] = [
		{"name": "Front-Left Column", "x": cx - col_dx, "z": z_mid + col_dz},
		{"name": "Front-Right Column", "x": cx + col_dx, "z": z_mid + col_dz},
		{"name": "Rear-Left Column", "x": cx - col_dx, "z": z_mid - col_dz},
		{"name": "Rear-Right Column", "x": cx + col_dx, "z": z_mid - col_dz},
	]
	for spec: Dictionary in col_specs:
		var px: int = clampi(int(spec["x"]), 8, w - 9)
		var pz: int = clampi(int(spec["z"]), 10, crust_max_z - 12)
		_Kit.fill_noisy_box(grid, px - 2, 4, pz - 2, px + 2, col_top, pz + 2, P.MAT_STONE_MASONRY, P.MAT_REINFORCED, 25, seed_val + px)
		grid.fill_box(px - 2, 4, pz + 2, px - 2, col_top, pz + 2, P.MAT_STEEL_REBAR)
		grid.fill_box(px + 2, 4, pz + 2, px + 2, col_top, pz + 2, P.MAT_STEEL_REBAR)
		_Kit.place_fuel_barrel(grid, px - 4 if px < cx else px + 3, 4, pz + 2)
		grid.mark_load_bearing_box(px - 2, 4, pz - 2, px + 2, col_top, pz + 2)
		comp_defs.append({
			"name": String(spec["name"]),
			"type": "column",
			"bounds_min": Vector3i(px - 2, 4, pz - 2),
			"bounds_max": Vector3i(px + 2, col_top, pz + 2),
		})

	# Elevated Vaulted Cathedral Nave resting strictly on the 4 columns (y = 19..34)
	var nave_x0: int = clampi(cx - col_dx - 3, 6, cx - 10)
	var nave_x1: int = clampi(cx + col_dx + 3, cx + 10, w - 7)
	var nave_z0: int = maxi(8, z_mid - col_dz - 3)
	var nave_z1: int = mini(crust_max_z - 10, z_mid + col_dz + 3)
	_Kit.fill_noisy_box(grid, nave_x0, col_top + 1, nave_z0, nave_x1, col_top + 11, nave_z1, P.MAT_STONE_MASONRY, P.MAT_SLATE_ROOF, 22, seed_val + 40)
	grid.fill_box(nave_x0 + 3, col_top + 3, nave_z0 + 3, nave_x1 - 3, col_top + 9, nave_z1 - 3, 0)
	grid.fill_box(cx - 5, col_top + 3, nave_z1, cx + 5, col_top + 9, nave_z1, P.MAT_GLASS)
	_Kit.build_gabled_roof(grid, nave_x0, nave_x1, col_top + 12, nave_z0, nave_z1, P.MAT_SLATE_ROOF, P.MAT_REINFORCED, true, P.MAT_GLASS)

	# Twin Front Bell-Spires + Ground-Level Rear Apse Altar
	for side: int in [-1, 1]:
		var sx: int = clampi(cx + side * col_dx, 9, w - 10)
		_Kit.build_crenellated_wall(grid, sx - 3, sx + 3, col_top + 12, col_top + 18, nave_z1 - 5, nave_z1, P.MAT_STONE_MASONRY, P.MAT_REINFORCED, P.MAT_SLATE_ROOF, 2, 1, seed_val + 70 + side)
		_place_turret_clear(grid, sx, col_top + 19, nave_z1 - 2, P.MAT_ARMORED_STEEL)
		_place_core_checked(grid, cores, sx - 1, col_top + 14, nave_z1 - 3, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)
		_place_core_checked(grid, cores, sx - 1, col_top + 4, nave_z1 - 4, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)
		_place_core_checked(grid, cores, sx - 1, col_top + 4, nave_z0 + 4, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)
	_place_turret_clear(grid, cx, col_top + 11, nave_z1 - 1, P.MAT_REINFORCED)

	# 2 Chancel Loft Cores + 2 Ground-Level Apse Cores (total 10)
	_place_core_checked(grid, cores, cx - 6, col_top + 4, z_mid, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)
	_place_core_checked(grid, cores, cx + 5, col_top + 4, z_mid, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)
	_Kit.place_magma_bunker(grid, cx - 10, 4, nave_z0, cx + 10, 11, nave_z0 + 5)
	_place_core_checked(grid, cores, cx - 6, 6, nave_z0 + 2, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)
	_place_core_checked(grid, cores, cx + 5, 6, nave_z0 + 2, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)

	# Protruding Gothic Rose Window Keystone above stained glass
	grid.fill_box(cx - 2, col_top + 10, nave_z1 + 1, cx + 2, col_top + 11, nave_z1 + 1, P.MAT_REINFORCED)
	return {"cell": Vector3i(cx, col_top + 10, nave_z1 + 1), "label": "CATHEDRAL ROSE KEYSTONE"}


# ==============================================================================
# BOSS 2: THE WALKING FOUNDRY (4 Industrial Legs -> Chassis Drop & Core Exposure)
# ==============================================================================
static func _build_walking_foundry(
	grid: VoxelGrid,
	crust_max_z: int,
	foul_z: int,
	seed_val: int,
	cores: Array[Vector3i],
	comp_defs: Array[Dictionary]
) -> Dictionary:
	var P := VoxelPalettes
	var w: int = grid.width
	var cx: int = w / 2
	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"foul_z_cell": foul_z,
		"surface_mat": P.MAT_ASPHALT,
		"surface_alt": P.MAT_CONCRETE,
		"mid_mat": P.MAT_CONCRETE,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_CONCRETE,
		"apron_alt": P.MAT_ASPHALT,
		"foul_mat": P.MAT_HAZARD_CURB,
		"curb_mat": P.MAT_CONCRETE,
		"road_mat": P.MAT_ASPHALT,
		"flank_height": 11,
	})

	var z_mid: int = int(crust_max_z * 0.44)
	var leg_dx: int = maxi(16, w / 4 + 2)
	var leg_dz: int = maxi(10, int(crust_max_z * 0.16))
	var hull_y: int = 15

	# 4 Articulated Steel-Truss Walker Legs (y = 4..14)
	var leg_specs: Array[Dictionary] = [
		{"name": "Front-Left Leg", "x": cx - leg_dx, "z": z_mid + leg_dz, "sx": -1},
		{"name": "Front-Right Leg", "x": cx + leg_dx, "z": z_mid + leg_dz, "sx": 1},
		{"name": "Rear-Left Leg", "x": cx - leg_dx, "z": z_mid - leg_dz, "sx": -1},
		{"name": "Rear-Right Leg", "x": cx + leg_dx, "z": z_mid - leg_dz, "sx": 1},
	]
	for spec: Dictionary in leg_specs:
		var lx: int = clampi(int(spec["x"]), 9, w - 10)
		var lz: int = clampi(int(spec["z"]), 10, crust_max_z - 12)
		var sx: int = int(spec["sx"])
		# Heavy foot pad + angled lower leg + upper thigh truss connecting into hull
		grid.fill_box(lx - 2, 4, lz - 2, lx + 2, 5, lz + 2, P.MAT_ARMORED_STEEL)
		_Kit.build_steel_truss(grid, lx - 2, 6, lz - 2, lx + 2, hull_y - 1, lz + 2)
		grid.fill_box(mini(lx, lx - sx * 5), hull_y - 2, lz - 1, maxi(lx, lx - sx * 5), hull_y, lz + 1, P.MAT_STEEL_REBAR)
		_Kit.place_fuel_barrel(grid, lx - sx * 3, 4, lz + 2)
		grid.mark_load_bearing_box(lx - 2, 4, lz - 2, lx + 2, hull_y - 1, lz + 2)
		comp_defs.append({
			"name": String(spec["name"]),
			"type": "leg",
			"bounds_min": Vector3i(lx - 2, 4, lz - 2),
			"bounds_max": Vector3i(lx + 2, hull_y - 1, lz + 2),
		})

	# Suspended Industrial Smelting Chassis (y = 15..27) + Twin Boiler Stacks
	var hull_hw: int = maxi(15, leg_dx - 2)
	var hull_z0: int = maxi(9, z_mid - leg_dz - 2)
	var hull_z1: int = mini(crust_max_z - 11, z_mid + leg_dz + 2)
	_Kit.fill_noisy_box(grid, cx - hull_hw, hull_y, hull_z0, cx + hull_hw, hull_y + 11, hull_z1, P.MAT_BRICK_RED, P.MAT_CONCRETE, 26, seed_val + 25)
	grid.fill_box(cx - hull_hw + 3, hull_y + 2, hull_z0 + 3, cx + hull_hw - 3, hull_y + 9, hull_z1 - 3, 0)
	_Kit.build_steel_truss(grid, cx - hull_hw, hull_y + 11, hull_z0, cx + hull_hw, hull_y + 15, hull_z1)
	_Kit.place_magma_bunker(grid, cx - 8, hull_y + 2, hull_z1 - 2, cx + 8, hull_y + 7, hull_z1 + 1)

	# Conductive pipe manifold & explosive silos mounted on the walking deck
	grid.fill_box(cx - hull_hw, hull_y + 12, z_mid, cx + hull_hw, hull_y + 13, z_mid + 1, P.MAT_INDUSTRIAL_PIPE)
	grid.fill_box(cx - 5, hull_y + 12, z_mid - 1, cx + 5, hull_y + 13, z_mid + 2, P.MAT_NITRO_PIPE)
	for side: int in [-1, 1]:
		var sx: int = cx + side * (hull_hw - 4)
		_Kit.place_propane_silo(grid, sx, hull_y + 12, hull_z0 + 4, 3, 10)
		_place_turret_clear(grid, sx, hull_y + 16, hull_z1 - 2, P.MAT_ARMORED_STEEL)
		# 4 hull cores + 2 nacelle cores + 2 boiler stack cores
		_place_core_checked(grid, cores, cx + side * 8, hull_y + 4, hull_z1 - 5, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)
		_place_core_checked(grid, cores, cx + side * 8, hull_y + 4, hull_z0 + 5, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)
		_place_core_checked(grid, cores, sx - 1, hull_y + 4, z_mid, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)
		_place_core_checked(grid, cores, sx - 1, hull_y + 15, hull_z0 + 4, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)

	# 2 Central Upper Furnace Bridge Cores (total 10) + 2 Front Bridge Turrets
	_place_core_checked(grid, cores, cx - 6, hull_y + 13, z_mid + 4, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)
	_place_core_checked(grid, cores, cx + 5, hull_y + 13, z_mid + 4, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)
	_place_turret_clear(grid, cx - 5, hull_y + 16, hull_z1, P.MAT_REINFORCED)
	_place_turret_clear(grid, cx + 5, hull_y + 16, hull_z1, P.MAT_REINFORCED)

	grid.fill_box(cx - 2, hull_y + 11, hull_z1 + 1, cx + 2, hull_y + 12, hull_z1 + 1, P.MAT_STEEL_REBAR)
	return {"cell": Vector3i(cx, hull_y + 11, hull_z1 + 1), "label": "FOUNDRY REACTOR BEAM"}


# ==============================================================================
# BOSS 3: THE FROZEN LEVIATHAN (4 Regenerating Ice Shells around Thermal Cores)
# ==============================================================================
static func _build_frozen_leviathan(
	grid: VoxelGrid,
	crust_max_z: int,
	foul_z: int,
	seed_val: int,
	cores: Array[Vector3i],
	comp_defs: Array[Dictionary]
) -> Dictionary:
	var P := VoxelPalettes
	var w: int = grid.width
	var cx: int = w / 2
	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"foul_z_cell": foul_z,
		"surface_mat": P.MAT_SNOWPACK,
		"surface_alt": P.MAT_PERMAFROST,
		"mid_mat": P.MAT_PERMAFROST,
		"sub_mat": P.MAT_CLIFF_ROCK,
		"apron_mat": P.MAT_PERMAFROST,
		"apron_alt": P.MAT_COBBLE,
		"foul_mat": P.MAT_ICE_ARMOR,
		"curb_mat": P.MAT_CLIFF_ROCK,
		"stream_z0": crust_max_z - 14,
		"stream_z1": crust_max_z - 9,
		"stream_mat": P.MAT_ICE_SHEET,
		"flank_height": 12,
	})

	var z_prow: int = mini(crust_max_z - 16, int(crust_max_z * 0.60))
	var z_body: int = int(crust_max_z * 0.38)
	var z_tail: int = maxi(10, int(crust_max_z * 0.16))
	var body_hw: int = maxi(16, w / 3 - 4)

	# Ribbed Glacial Leviathan Hull + Thermal Vent Spine
	_Kit.fill_noisy_box(grid, cx - body_hw, 4, z_tail, cx + body_hw, 22, z_prow, P.MAT_STONE_MASONRY, P.MAT_ICE_ARMOR, 38, seed_val + 30)
	grid.fill_box(cx - body_hw + 3, 6, z_tail + 3, cx + body_hw - 3, 19, z_prow - 3, 0)
	grid.fill_box(cx - body_hw + 2, 13, z_tail + 2, cx + body_hw - 2, 14, z_prow - 2, P.MAT_ICE_ARMOR)

	# 4 Regenerating Glacial Carapace Shells (tracked by BossController for ice regrowth!)
	var shell_specs: Array[Dictionary] = [
		{"name": "Front-Left Ice Shell", "min": Vector3i(cx - body_hw - 1, 5, z_prow - 5), "max": Vector3i(cx - 4, 17, z_prow + 2)},
		{"name": "Front-Right Ice Shell", "min": Vector3i(cx + 4, 5, z_prow - 5), "max": Vector3i(cx + body_hw + 1, 17, z_prow + 2)},
		{"name": "Dorsal Spine Shell", "min": Vector3i(cx - 10, 22, z_body - 6), "max": Vector3i(cx + 10, 30, z_body + 6)},
		{"name": "Sanctum Glacial Shell", "min": Vector3i(cx - 12, 14, z_tail + 2), "max": Vector3i(cx + 12, 24, z_tail + 8)},
	]
	for sdef: Dictionary in shell_specs:
		var b0: Vector3i = sdef["min"]
		var b1: Vector3i = sdef["max"]
		_Kit.fill_noisy_box(grid, b0.x, b0.y, b0.z, b1.x, b1.y, b1.z, P.MAT_ICE_ARMOR, P.MAT_REGEN_CRYSTAL, 24, seed_val + b0.x)
		if (b1.x - b0.x) >= 6 and (b1.y - b0.y) >= 6:
			grid.fill_box(b0.x + 2, b0.y + 2, b0.z + 2, b1.x - 2, b1.y - 2, b1.z - 2, 0)
		comp_defs.append({"name": String(sdef["name"]), "type": "shell", "bounds_min": b0, "bounds_max": b1})

	# Magma Thermal Vents & Explosive Barrels nested inside glacial ribs
	_Kit.place_magma_bunker(grid, cx - 5, 4, z_prow - 2, cx + 5, 11, z_prow + 3)
	_Kit.place_fuel_barrel(grid, cx - 10, 4, z_prow + 3)
	_Kit.place_fuel_barrel(grid, cx + 9, 4, z_prow + 3)

	# 12 Thermal Reactor Cores (2 prow, 4 mid-left/right, 2 dorsal spine, 4 rear sanctum)
	for side: int in [-1, 1]:
		var px: int = clampi(cx + side * (body_hw - 5), 8, w - 9)
		_place_core_checked(grid, cores, cx + side * 8, 7, z_prow - 3, P.MAT_CORE_CYAN, P.MAT_ICE_ARMOR, true)
		_place_core_checked(grid, cores, px - 1, 7, z_body, P.MAT_CORE_MAGENTA, P.MAT_ICE_ARMOR, true)
		_place_core_checked(grid, cores, px - 1, 16, z_body, P.MAT_CORE_CYAN, P.MAT_REGEN_CRYSTAL, true)
		_place_core_checked(grid, cores, cx + side * 7, 7, z_tail + 5, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)
		_place_core_checked(grid, cores, cx + side * 7, 17, z_tail + 5, P.MAT_CORE_CYAN, P.MAT_ICE_ARMOR, true)
		_place_turret_clear(grid, px, 18, z_prow, P.MAT_ICE_ARMOR)
	_place_core_checked(grid, cores, cx - 5, 24, z_body, P.MAT_CORE_MAGENTA, P.MAT_ICE_ARMOR, true)
	_place_core_checked(grid, cores, cx + 4, 24, z_body, P.MAT_CORE_MAGENTA, P.MAT_ICE_ARMOR, true)
	_place_turret_clear(grid, cx - 6, 31, z_body + 3, P.MAT_REINFORCED)
	_place_turret_clear(grid, cx + 6, 31, z_body + 3, P.MAT_REINFORCED)

	grid.fill_box(cx - 2, 18, z_prow + 3, cx + 2, 20, z_prow + 3, P.MAT_ICE_ARMOR)
	return {"cell": Vector3i(cx, 19, z_prow + 3), "label": "LEVIATHAN ICE CREST"}


# ==============================================================================
# BOSS 4: THE CLOCKWORK COLOSSUS (4 Shielded Rotating Plates + Clock Dial Heart)
# ==============================================================================
static func _build_clockwork_colossus(
	grid: VoxelGrid,
	crust_max_z: int,
	foul_z: int,
	seed_val: int,
	cores: Array[Vector3i],
	comp_defs: Array[Dictionary]
) -> Dictionary:
	var P := VoxelPalettes
	var w: int = grid.width
	var cx: int = w / 2
	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"foul_z_cell": foul_z,
		"surface_mat": P.MAT_SANDSTONE,
		"surface_alt": P.MAT_GRAVEL,
		"mid_mat": P.MAT_CLIFF_ROCK,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_COBBLE,
		"apron_alt": P.MAT_SANDSTONE,
		"foul_mat": P.MAT_HAZARD_CURB,
		"curb_mat": P.MAT_SANDSTONE,
		"road_mat": P.MAT_COBBLE,
		"flank_height": 12,
	})

	var z_face: int = mini(crust_max_z - 16, int(crust_max_z * 0.54))
	var z_keep: int = maxi(10, int(crust_max_z * 0.20))
	var body_hw: int = maxi(14, w / 4)

	# Central Automaton Clocktower Keep (y = 4..34)
	_Kit.fill_noisy_box(grid, cx - body_hw, 4, z_keep, cx + body_hw, 31, z_face, P.MAT_BRICK_TAN, P.MAT_SANDSTONE, 24, seed_val + 41)
	grid.fill_box(cx - body_hw + 3, 5, z_keep + 3, cx + body_hw - 3, 28, z_face - 3, 0)
	grid.fill_box(cx - body_hw + 2, 15, z_keep + 2, cx + body_hw - 2, 16, z_face - 2, P.MAT_ARMORED_STEEL)
	grid.fill_box(cx - body_hw + 2, 24, z_keep + 2, cx + body_hw - 2, 25, z_face - 2, P.MAT_ARMORED_STEEL)
	_Kit.build_gabled_roof(grid, cx - body_hw, cx + body_hw, 32, z_keep, z_face, P.MAT_TERRACOTTA_ROOF, P.MAT_STEEL_REBAR, true, P.MAT_GLASS)

	# Giant Clock Dial Face on +Z front + Shield Group 1 Generators on flanks
	grid.fill_box(cx - 5, 16, z_face, cx + 5, 24, z_face, P.MAT_GLASS)
	for dx: int in range(-5, 6):
		for dy: int in range(-4, 5):
			var r2: int = dx * dx + dy * dy
			if r2 >= 16 and r2 <= 25:
				grid.set_voxel(cx + dx, 20 + dy, z_face + 1, P.MAT_BRICK_RED if (dx == 0 or dy == 0) else P.MAT_SANDSTONE)

	# 4 Rotating Armor Shield Plates framing the Colossus Weak-Point Aperture
	var plate_specs: Array[Dictionary] = [
		{"name": "Left Lower Plate", "min": Vector3i(cx - body_hw - 4, 5, z_face + 1), "max": Vector3i(cx - 6, 14, z_face + 3)},
		{"name": "Right Lower Plate", "min": Vector3i(cx + 6, 5, z_face + 1), "max": Vector3i(cx + body_hw + 4, 14, z_face + 3)},
		{"name": "Left Upper Plate", "min": Vector3i(cx - body_hw - 4, 17, z_face + 1), "max": Vector3i(cx - 6, 26, z_face + 3)},
		{"name": "Right Upper Plate", "min": Vector3i(cx + 6, 17, z_face + 1), "max": Vector3i(cx + body_hw + 4, 26, z_face + 3)},
	]
	for pdef: Dictionary in plate_specs:
		var b0: Vector3i = pdef["min"]
		var b1: Vector3i = pdef["max"]
		_Kit.fill_noisy_box(grid, b0.x, b0.y, b0.z, b1.x, b1.y, b1.z, P.MAT_ARMORED_STEEL, P.MAT_REINFORCED, 28, seed_val + b0.x + b0.y)
		comp_defs.append({"name": String(pdef["name"]), "type": "plate", "bounds_min": b0, "bounds_max": b1})

	# Flanking Escapement Towers, Shield Gens (group 1), Courtyard Bumpers, Turrets
	for side: int in [-1, 1]:
		var tx: int = clampi(cx + side * (body_hw + 7), 8, w - 9)
		_Kit.fill_noisy_box(grid, tx - 3, 4, z_keep + 4, tx + 3, 22, z_face - 2, P.MAT_STONE_MASONRY, P.MAT_BRICK_TAN, 22, seed_val + 60 + side)
		_Kit.place_shield_gen(grid, tx, 23, z_face - 4, 1, P.MAT_SHIELD_GEN_A)
		_Kit.place_bumper(grid, cx + side * 9, 4, z_face + 7, 5)
		_Kit.place_fuel_barrel(grid, tx - side * 4, 4, z_face + 4)
		_place_turret_clear(grid, tx, 23, z_face - 1, P.MAT_ARMORED_STEEL)
		# 6 flanking/baffle cores per side = 8 + 4 central = 12 total
		_place_core_checked(grid, cores, cx + side * (body_hw - 4), 7, z_face - 4, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)
		_place_core_checked(grid, cores, cx + side * (body_hw - 4), 19, z_face - 4, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)
		_place_core_checked(grid, cores, tx - 1, 11, (z_keep + z_face) / 2, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)

	# 6 Central Heart Cores (2 lower + 2 mid clock-dial Shielded Group 1 + 2 apex belfry -> total 12)
	var z_mid_keep: int = (z_keep + z_face) / 2
	_place_core_checked(grid, cores, cx - 5, 8, z_mid_keep, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true, 1, true)
	_place_core_checked(grid, cores, cx + 4, 8, z_mid_keep, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true, 1, true)
	_place_core_checked(grid, cores, cx - 5, 18, z_mid_keep, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true, 1, true)
	_place_core_checked(grid, cores, cx + 4, 18, z_mid_keep, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true, 1, true)
	_place_core_checked(grid, cores, cx - 5, 27, z_mid_keep, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)
	_place_core_checked(grid, cores, cx + 4, 27, z_mid_keep, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)
	_place_turret_clear(grid, cx - 6, 32, z_face - 1, P.MAT_REINFORCED)
	_place_turret_clear(grid, cx + 6, 32, z_face - 1, P.MAT_REINFORCED)

	return {"cell": Vector3i(cx, 25, z_face + 1), "label": "COLOSSUS CLOCK KEYSTONE"}


# ==============================================================================
# BOSS 5: THE WORLDBREAKER (3-Phase Siege Fortress + 4 Detachable Turret Pods)
# ==============================================================================
static func _build_worldbreaker(
	grid: VoxelGrid,
	crust_max_z: int,
	foul_z: int,
	seed_val: int,
	cores: Array[Vector3i],
	comp_defs: Array[Dictionary]
) -> Dictionary:
	var P := VoxelPalettes
	var w: int = grid.width
	var cx: int = w / 2
	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"foul_z_cell": foul_z,
		"surface_mat": P.MAT_COBBLE,
		"surface_alt": P.MAT_CHARRED_SOOT,
		"mid_mat": P.MAT_CLIFF_ROCK,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_COBBLE,
		"apron_alt": P.MAT_GRAVEL,
		"foul_mat": P.MAT_HAZARD_CURB,
		"curb_mat": P.MAT_CLIFF_ROCK,
		"road_mat": P.MAT_COBBLE,
		"stream_z0": crust_max_z - 15,
		"stream_z1": crust_max_z - 11,
		"stream_mat": P.MAT_CHARRED_SOOT,
		"flank_height": 14,
	})

	var z_front: int = mini(crust_max_z - 18, int(crust_max_z * 0.58))
	var z_mid: int = int(crust_max_z * 0.36)
	var z_keep: int = maxi(8, int(crust_max_z * 0.16))

	# Outer Bastion Curtain + Twin Towers + Shield Group 1 Bridge
	_Kit.build_extruded_arch(grid, cx, 4, z_front - 3, z_front + 2, 12, 10, 3, 4, P.MAT_STONE_MASONRY, P.MAT_REINFORCED, seed_val + 11)
	grid.mark_load_bearing_box(cx - 9, 4, z_front - 3, cx - 6, 14, z_front + 2)
	grid.mark_load_bearing_box(cx + 6, 4, z_front - 3, cx + 9, 14, z_front + 2)
	_Kit.place_shield_gen(grid, cx - 10, 19, z_front, 1, P.MAT_SHIELD_GEN_A)
	_Kit.place_shield_gen(grid, cx + 9, 19, z_front, 1, P.MAT_SHIELD_GEN_A)
	_place_core_checked(grid, cores, cx - 6, 15, z_front - 1, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true, 1, true)
	_place_core_checked(grid, cores, cx + 5, 15, z_front - 1, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true, 1, true)

	# 4 Detachable Cantilevered Turret Pods (tracked as "turret_pod" by BossController!)
	var pod_dx: int = maxi(16, w / 3 - 4)
	var pod_specs: Array[Dictionary] = [
		{"name": "Front-Left Turret Pod", "x": cx - pod_dx, "y": 14, "z": z_front + 2},
		{"name": "Front-Right Turret Pod", "x": cx + pod_dx, "y": 14, "z": z_front + 2},
		{"name": "Upper-Left Turret Pod", "x": cx - pod_dx + 4, "y": 25, "z": z_mid + 3},
		{"name": "Upper-Right Turret Pod", "x": cx + pod_dx - 4, "y": 25, "z": z_mid + 3},
	]
	for pdef: Dictionary in pod_specs:
		var px: int = clampi(int(pdef["x"]), 9, w - 10)
		var py: int = clampi(int(pdef["y"]), 10, grid.height - 9)
		var pz: int = clampi(int(pdef["z"]), 12, crust_max_z - 10)
		_Kit.build_steel_truss(grid, px - 3, py - 2, pz - 3, px + 3, py, pz + 3)
		_place_turret_clear(grid, px, py + 1, pz, P.MAT_REINFORCED)
		_Kit.place_fuel_barrel(grid, px + (2 if px < cx else -3), py + 1, pz - 2)
		comp_defs.append({
			"name": String(pdef["name"]),
			"type": "turret_pod",
			"bounds_min": Vector3i(px - 3, py - 2, pz - 3),
			"bounds_max": Vector3i(px + 3, py + 4, pz + 3),
		})

	# Twin Outer & Mid Wing Towers (8 cores) + 4 Exterior Lock Nodes (Group 2)
	for side: int in [-1, 1]:
		var ox: int = clampi(cx + side * pod_dx, 8, w - 9)
		_Kit.fill_noisy_box(grid, ox - 4, 4, z_front - 5, ox + 4, 24, z_front + 2, P.MAT_STONE_MASONRY, P.MAT_SLATE_ROOF, 24, seed_val + 40 + side)
		grid.fill_box(ox - 2, 5, z_front - 3, ox + 2, 21, z_front, 0)
		_place_core_checked(grid, cores, ox - 1, 7, z_front - 2, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)
		_place_core_checked(grid, cores, ox - 1, 17, z_front - 2, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)
		_Kit.fill_noisy_box(grid, ox - 4, 4, z_keep, ox + 4, 22, z_mid, P.MAT_REINFORCED, P.MAT_STONE_MASONRY, 28, seed_val + 60 + side)
		grid.fill_box(ox - 2, 5, z_keep + 2, ox + 2, 19, z_mid - 2, 0)
		_place_core_checked(grid, cores, ox - 1, 7, z_mid - 5, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)
		_place_core_checked(grid, cores, ox - 1, 14, z_keep + 4, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)
		_Kit.place_lock_node(grid, cx + side * 12, 4, z_front + 5, 2)
		_Kit.place_lock_node(grid, ox, 25, z_front - 2, 2)

	# Apex Worldbreaker Vault Sanctum (4 cores -> total 14) + Command Turret
	var keep_hw: int = 13
	var keep_h: int = mini(grid.height - 12, 32)
	_Kit.fill_noisy_box(grid, cx - keep_hw, 4, z_keep, cx + keep_hw, 4 + keep_h, z_keep + 12, P.MAT_REINFORCED, P.MAT_STONE_MASONRY, 26, seed_val + 80)
	grid.fill_box(cx - keep_hw + 3, 5, z_keep + 3, cx + keep_hw - 3, 4 + keep_h - 3, z_keep + 9, 0)
	_Kit.build_gabled_roof(grid, cx - keep_hw, cx + keep_hw, 5 + keep_h, z_keep, z_keep + 12, P.MAT_SLATE_ROOF, P.MAT_ARMORED_STEEL, true, P.MAT_GLASS)
	_Kit.place_vault_gate(grid, cx - 5, 5, z_keep + 10, cx + 5, 16, z_keep + 12, 2)
	_place_core_checked(grid, cores, cx - 6, 7, z_keep + 6, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)
	_place_core_checked(grid, cores, cx + 5, 7, z_keep + 6, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)
	_place_core_checked(grid, cores, cx - 6, 20, z_keep + 6, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)
	_place_core_checked(grid, cores, cx + 5, 20, z_keep + 6, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)
	_place_turret_clear(grid, cx, 4 + keep_h - 4, z_keep + 13, P.MAT_REINFORCED)

	return {"cell": Vector3i(cx, 15, z_front + 3), "label": "WORLDBREAKER BRIDGE LINTEL"}


static func _place_boss_forecourt(grid: VoxelGrid, crust_max_z: int, seed_val: int) -> void:
	var w: int = grid.width
	var cx: int = w / 2
	var z_inf: int = crust_max_z - 5
	var inf_dx: int = maxi(12, w / 4)
	_Kit.place_infuser(grid, clampi(cx - inf_dx, 6, w - 8), 4, z_inf, VoxelPalettes.MAT_INFUSER_FIRE)
	_Kit.place_infuser(grid, clampi(cx, 6, w - 8), 4, z_inf, VoxelPalettes.MAT_INFUSER_FROST)
	_Kit.place_infuser(grid, clampi(cx + inf_dx - 1, 6, w - 8), 4, z_inf, VoxelPalettes.MAT_INFUSER_VOLT)
	_Kit.place_prism(grid, clampi(cx - inf_dx / 2, 6, w - 8), 4, z_inf - 4)
	_Kit.place_prism(grid, clampi(cx + inf_dx / 2 - 1, 6, w - 8), 4, z_inf - 4)
	_Kit.place_crate_stack(grid, 7, 4, z_inf - 2, 4, seed_val + 90)
	_Kit.place_crate_stack(grid, w - 12, 4, z_inf - 2, 4, seed_val + 91)


static func _place_boss_tactical_flanks(grid: VoxelGrid, crust_max_z: int) -> void:
	var w: int = grid.width
	var cx: int = w / 2
	var z_bulwark: int = clampi(int(crust_max_z * 0.68), 16, crust_max_z - 9)
	# Twin outer boss-flank Speed-Armor bulwark shields (never sealing any core)
	_safe_paint_tactical(grid, 6, 4, z_bulwark, 10, 10, z_bulwark + 1, VoxelPalettes.MAT_SPEED_ARMOR, crust_max_z)
	_safe_paint_tactical(grid, w - 11, 4, z_bulwark, w - 7, 10, z_bulwark + 1, VoxelPalettes.MAT_SPEED_ARMOR, crust_max_z)
	# Twin acoustic Resonance Crystal pylons beside front boss approaches
	var res_dx: int = maxi(12, w / 4)
	_safe_paint_tactical(grid, cx - res_dx, 5, z_bulwark - 3, cx - res_dx + 1, 8, z_bulwark - 2, VoxelPalettes.MAT_RESONANCE_CRYSTAL, crust_max_z)
	_safe_paint_tactical(grid, cx + res_dx - 1, 5, z_bulwark - 3, cx + res_dx, 8, z_bulwark - 2, VoxelPalettes.MAT_RESONANCE_CRYSTAL, crust_max_z)


static func _place_boss_m11_demo_toys(grid: VoxelGrid, crust_max_z: int) -> void:
	var P := VoxelPalettes
	var w: int = grid.width
	var cx: int = w / 2
	var z_bulwark: int = clampi(int(crust_max_z * 0.68), 16, crust_max_z - 9)
	var r_dx: int = maxi(11, w / 5)
	# Flanking Rocket Fuel Tanks + Copper Conduit busbar across the boss approach plaza
	_safe_paint_tactical(grid, cx - r_dx, 4, z_bulwark + 2, cx - r_dx + 1, 6, z_bulwark + 3, P.MAT_ROCKET_TANK, crust_max_z)
	_safe_paint_tactical(grid, cx + r_dx - 1, 4, z_bulwark + 2, cx + r_dx, 6, z_bulwark + 3, P.MAT_ROCKET_TANK, crust_max_z)
	_safe_paint_tactical(grid, cx - r_dx, 4, z_bulwark + 1, cx + r_dx, 4, z_bulwark + 1, P.MAT_COPPER_CONDUIT, crust_max_z)
	# Twin flanking steel Wrecking Crane derricks outside boss tracked component boxes
	var mast_top: int = mini(grid.height - 6, 20)
	var z_crane: int = clampi(z_bulwark - 1, 12, crust_max_z - 10)
	_safe_paint_tactical(grid, 11, 4, z_crane, 11, mast_top, z_crane, P.MAT_STEEL_REBAR, crust_max_z)
	_safe_paint_tactical(grid, 11, mast_top, z_crane, 15, mast_top, z_crane, P.MAT_STEEL_REBAR, crust_max_z)
	_safe_paint_tactical(grid, 15, mast_top - 7, z_crane, 15, mast_top - 1, z_crane, P.MAT_CRANE_CABLE, crust_max_z)
	var rx: int = w - 12
	_safe_paint_tactical(grid, rx, 4, z_crane, rx, mast_top, z_crane, P.MAT_STEEL_REBAR, crust_max_z)
	_safe_paint_tactical(grid, rx - 4, mast_top, z_crane, rx, mast_top, z_crane, P.MAT_STEEL_REBAR, crust_max_z)
	_safe_paint_tactical(grid, rx - 4, mast_top - 7, z_crane, rx - 4, mast_top - 1, z_crane, P.MAT_CRANE_CABLE, crust_max_z)
	# M15 Flanking Recessed Industrial Exhaust Rotors aimed across boss flanks
	var z_rot: int = clampi(z_bulwark - 2, 12, crust_max_z - 9)
	for rx_hub: int in [13, w - 14]:
		_safe_paint_tactical(grid, rx_hub - 1, 8, z_rot - 1, rx_hub + 1, 10, z_rot, P.MAT_STEEL_REBAR, crust_max_z)
		_safe_paint_tactical(grid, rx_hub, 9, z_rot, rx_hub, 9, z_rot, P.MAT_MACHINERY_ROTOR, crust_max_z)


static func _safe_paint_tactical(
	grid: VoxelGrid,
	x0: int,
	y0: int,
	z0: int,
	x1: int,
	y1: int,
	z1: int,
	mat_id: int,
	crust_max_z: int
) -> void:
	var min_x: int = clampi(x0, 4, grid.width - 5)
	var max_x: int = clampi(x1, 4, grid.width - 5)
	var min_y: int = clampi(y0, 4, grid.height - 5)
	var max_y: int = clampi(y1, 4, grid.height - 5)
	var min_z: int = clampi(z0, 4, crust_max_z - 3)
	var max_z: int = clampi(z1, 4, crust_max_z - 3)
	var kinds: PackedByteArray = VoxelPalettes._mat_kind
	for z: int in range(min_z, max_z + 1):
		for y: int in range(min_y, max_y + 1):
			for x: int in range(min_x, max_x + 1):
				var cur: int = grid.get_mat(x, y, z)
				if cur != 0:
					var k: int = kinds[cur]
					if (
						k == VoxelTypes.BrickKind.CORE
						or k == VoxelTypes.BrickKind.TURRET
						or k == VoxelTypes.BrickKind.SHIELD_GEN
						or k == VoxelTypes.BrickKind.LOCK_NODE
						or k == VoxelTypes.BrickKind.VAULT_GATE
						or k == VoxelTypes.BrickKind.INFUSER
						or k == VoxelTypes.BrickKind.PRISM
						or k == VoxelTypes.BrickKind.INDESTRUCTIBLE
					):
						continue
				grid.set_voxel(x, y, z, mat_id)


static func _finalize_component(
	grid: VoxelGrid,
	comp_name: String,
	comp_type: String,
	raw_min: Vector3i,
	raw_max: Vector3i
) -> Dictionary:
	var bmin := Vector3i(
		clampi(mini(raw_min.x, raw_max.x), 0, grid.width - 1),
		clampi(mini(raw_min.y, raw_max.y), 1, grid.height - 1),
		clampi(mini(raw_min.z, raw_max.z), 0, grid.depth - 1)
	)
	var bmax := Vector3i(
		clampi(maxi(raw_min.x, raw_max.x), 0, grid.width - 1),
		clampi(maxi(raw_min.y, raw_max.y), 1, grid.height - 1),
		clampi(maxi(raw_min.z, raw_max.z), 0, grid.depth - 1)
	)
	var count: int = 0
	for z: int in range(bmin.z, bmax.z + 1):
		for y: int in range(bmin.y, bmax.y + 1):
			for x: int in range(bmin.x, bmax.x + 1):
				var m: int = grid.get_mat(x, y, z)
				if m != 0 and (VoxelPalettes._mat_flags_bits[m] & VoxelPalettes.FLAG_BIT_TERRAIN) == 0:
					count += 1
	return {
		"name": comp_name,
		"type": comp_type,
		"bounds_min": bmin,
		"bounds_max": bmax,
		"initial_voxels": count,
	}


static func _place_core_checked(
	grid: VoxelGrid,
	cores: Array[Vector3i],
	cx: int,
	cy: int,
	cz: int,
	core_mat: int,
	vault_mat: int,
	open_front: bool = true,
	group_id: int = 0,
	shielded: bool = false
) -> void:
	var px: int = clampi(cx, 5, grid.width - 7)
	var py: int = clampi(cy, 5, grid.height - 6)
	var pz: int = clampi(cz, 5, grid.depth - 12)
	for existing: Vector3i in cores:
		var dist: int = maxi(abs(px - existing.x), maxi(abs(py - existing.y), abs(pz - existing.z)))
		if dist < 4:
			py = clampi(py + 5, 5, grid.height - 6)
	_Kit.place_core_cluster(grid, px, py, pz, core_mat, vault_mat, open_front, group_id, shielded)
	cores.append(Vector3i(px, py, pz))


static func _place_turret_clear(grid: VoxelGrid, cx: int, by: int, cz: int, base_mat: int) -> void:
	var tx: int = clampi(cx, 5, grid.width - 6)
	var ty: int = clampi(by, 4, grid.height - 6)
	var tz: int = clampi(cz, 5, grid.depth - 10)
	_Kit.place_turret_emplacement(grid, tx, ty, tz, base_mat)
	grid.fill_box(tx, ty + 2, tz + 1, tx, ty + 3, mini(grid.depth - 1, tz + 4), 0)


static func _tag_called_shot_safe(grid: VoxelGrid, preferred: Vector3i, label: String, crust_max_z: int) -> void:
	if _is_valid_called_shot_cell(grid, preferred):
		grid.set_called_shot_target(preferred, label)
		return
	for r: int in range(1, 16):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				for dz: int in range(-2, 4):
					var cand := Vector3i(preferred.x + dx, preferred.y + dy, mini(crust_max_z, preferred.z + dz))
					if _is_valid_called_shot_cell(grid, cand):
						grid.set_called_shot_target(cand, label)
						return


static func _is_valid_called_shot_cell(grid: VoxelGrid, c: Vector3i) -> bool:
	if c.x < 3 or c.x >= grid.width - 3 or c.y < 5 or c.y >= grid.height - 2 or c.z < 3 or c.z >= grid.depth - 2:
		return false
	var mat: int = grid.get_mat(c.x, c.y, c.z)
	if mat == 0 or mat == VoxelPalettes.MAT_BEDROCK:
		return false
	var kind: int = VoxelPalettes._mat_kind[mat]
	if (
		kind == VoxelTypes.BrickKind.INDESTRUCTIBLE
		or kind == VoxelTypes.BrickKind.VAULT_GATE
		or kind == VoxelTypes.BrickKind.BUMPER
	):
		return false
	if (VoxelPalettes._mat_flags_bits[mat] & VoxelPalettes.FLAG_BIT_TERRAIN) != 0:
		return false
	return grid.get_mat(c.x, c.y, c.z + 1) == 0
