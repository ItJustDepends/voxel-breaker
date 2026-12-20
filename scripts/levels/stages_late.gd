class_name StagesLate
extends RefCounted

const _Kit := preload("res://scripts/levels/diorama_kit.gd")


# ==============================================================================
# STAGE 4 (Tier 2, 96x64x112): FROSTSPIRE GRAND CITADEL (10 Cores)
# ==============================================================================
static func build_t2_frostspire_grand_citadel(grid: VoxelGrid, seed_val: int) -> void:
	var P := VoxelPalettes
	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"surface_mat": P.MAT_SNOWPACK,
		"surface_alt": P.MAT_PERMAFROST,
		"mid_mat": P.MAT_PERMAFROST,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_PERMAFROST,
		"apron_alt": P.MAT_SNOWPACK,
		"foul_mat": P.MAT_ICE_SHEET,
		"curb_mat": P.MAT_PERMAFROST,
		"stream_z0": 72,
		"stream_z1": 78,
		"stream_mat": P.MAT_ICE_SHEET,
		"flank_height": 14,
	})

	# 3-Arch Reinforced Ice-Armor Bridge Rampart (z = 58..70)
	_Kit.build_extruded_arch(grid, 20, 4, 58, 70, 14, 12, 4, 5, P.MAT_ICE_ARMOR, P.MAT_STONE_MASONRY, seed_val + 10)
	_Kit.build_extruded_arch(grid, 47, 4, 58, 70, 14, 12, 4, 5, P.MAT_ICE_ARMOR, P.MAT_STONE_MASONRY, seed_val + 11)
	_Kit.build_extruded_arch(grid, 74, 4, 58, 70, 14, 12, 4, 5, P.MAT_ICE_ARMOR, P.MAT_STONE_MASONRY, seed_val + 12)
	_Kit.build_crenellated_wall(grid, 8, 87, 22, 23, 68, 70, P.MAT_ICE_ARMOR, P.MAT_REINFORCED, P.MAT_SNOWPACK, 3, 2, seed_val + 13)
	# Superheated Magma Slag Heat-Vents embedded in the glacial bridge!
	_Kit.place_magma_bunker(grid, 30, 4, 66, 39, 14, 71, 0)
	_Kit.place_magma_bunker(grid, 56, 4, 66, 65, 14, 71, 0)

	# 4 Regenerating Crystal Obelisk Towers (Front & Rear Flanks)
	for ox: int in [8, 74]:
		# Front Regen Obelisk (z = 38..52)
		_Kit.fill_noisy_box(grid, ox, 4, 38, ox + 13, 28, 52, P.MAT_ICE_ARMOR, P.MAT_STONE_MASONRY, 26, seed_val + ox)
		grid.fill_box(ox + 3, 5, 41, ox + 10, 25, 49, 0)
		grid.fill_box(ox + 2, 8, 51, ox + 11, 25, 52, P.MAT_REGEN_CRYSTAL)
		_Kit.build_gabled_roof(grid, ox, ox + 13, 29, 38, 52, P.MAT_SNOWPACK, P.MAT_ICE_ARMOR, true, P.MAT_GLASS)
		# Snow-capped ice needles outside the active crystal panel.
		for x: int in [ox, ox + 13]:
			grid.fill_box(x, 5, 53, x, 35, 53, P.MAT_ICE_ARMOR)
			grid.fill_box(x, 36, 53, x, 38, 53, P.MAT_SNOWPACK)
			grid.fill_box(x, 28, 52, x, 28, 54, P.MAT_SNOWPACK)
		# Rear Regen Obelisk (z = 14..28)
		_Kit.fill_noisy_box(grid, ox, 4, 14, ox + 13, 33, 28, P.MAT_REINFORCED, P.MAT_ICE_ARMOR, 32, seed_val + ox + 10)
		grid.fill_box(ox + 3, 5, 17, ox + 10, 30, 25, 0)
		grid.fill_box(ox + 2, 10, 27, ox + 11, 30, 28, P.MAT_REGEN_CRYSTAL)
		_Kit.build_gabled_roof(grid, ox, ox + 13, 34, 14, 28, P.MAT_ICE_SHEET, P.MAT_ICE_ARMOR, false, P.MAT_GLASS)

	# Massive Frostspire Grand Keep (x = 29..66, z = 8..36, y = 4..41)
	_Kit.fill_noisy_box(grid, 29, 4, 8, 66, 39, 36, P.MAT_STONE_MASONRY, P.MAT_ICE_ARMOR, 32, seed_val + 40)
	grid.fill_box(33, 5, 12, 62, 36, 32, 0)
	grid.fill_box(32, 18, 11, 63, 19, 33, P.MAT_REINFORCED)
	grid.fill_box(33, 21, 35, 62, 34, 36, P.MAT_REGEN_CRYSTAL)
	_Kit.place_magma_bunker(grid, 38, 5, 34, 57, 14, 38, 0)
	_Kit.build_gabled_roof(grid, 30, 65, 40, 9, 35, P.MAT_ICE_SHEET, P.MAT_ICE_ARMOR, true, P.MAT_GLASS)

	# 4 Magma Turrets, Twin Prisms, Bumpers, all 3 Infusers (z = 83 <= 87)
	_Kit.place_turret_emplacement(grid, 20, 24, 64, P.MAT_ICE_ARMOR)
	_Kit.place_turret_emplacement(grid, 74, 24, 64, P.MAT_ICE_ARMOR)
	_Kit.place_turret_emplacement(grid, 37, 24, 38, P.MAT_REINFORCED)
	_Kit.place_turret_emplacement(grid, 58, 24, 38, P.MAT_REINFORCED)
	_Kit.place_prism(grid, 31, 4, 81)
	_Kit.place_prism(grid, 63, 4, 81)
	_Kit.place_bumper(grid, 47, 4, 77, 6)
	_Kit.place_infuser(grid, 18, 4, 83, P.MAT_INFUSER_FROST)
	_Kit.place_infuser(grid, 47, 4, 83, P.MAT_INFUSER_FIRE)
	_Kit.place_infuser(grid, 76, 4, 83, P.MAT_INFUSER_VOLT)

	# 10 Armored-Vault Core Reactors
	_Kit.place_core_cluster(grid, 19, 17, 64, P.MAT_CORE_CYAN, P.MAT_ICE_ARMOR, true)         # Left Bridge Pier
	_Kit.place_core_cluster(grid, 73, 17, 64, P.MAT_CORE_CYAN, P.MAT_ICE_ARMOR, true)         # Right Bridge Pier
	_Kit.place_core_cluster(grid, 14, 15, 45, P.MAT_CORE_MAGENTA, P.MAT_REGEN_CRYSTAL, true)  # Front-Left Obelisk
	_Kit.place_core_cluster(grid, 80, 15, 45, P.MAT_CORE_MAGENTA, P.MAT_REGEN_CRYSTAL, true)  # Front-Right Obelisk
	_Kit.place_core_cluster(grid, 14, 19, 21, P.MAT_CORE_CYAN, P.MAT_REGEN_CRYSTAL, true)     # Rear-Left Obelisk
	_Kit.place_core_cluster(grid, 80, 19, 21, P.MAT_CORE_CYAN, P.MAT_REGEN_CRYSTAL, true)     # Rear-Right Obelisk
	_Kit.place_core_cluster(grid, 38, 10, 22, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)     # Keep Lower Left
	_Kit.place_core_cluster(grid, 56, 10, 22, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)     # Keep Lower Right
	_Kit.place_core_cluster(grid, 40, 26, 22, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)        # Frostspire Sanctum Left
	_Kit.place_core_cluster(grid, 54, 26, 22, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)        # Frostspire Sanctum Right

	# Called Shot contract target: protruding front Glacial Bridge Keystone
	grid.set_called_shot_target(Vector3i(47, 17, 71), "Glacial Bridge Keystone")


# ==============================================================================
# STAGE 5 (Tier 2, 96x64x112): CLOCKWORK CANYON BASTION (12 Cores + 4-Lock Keep)
# ==============================================================================
static func build_t2_clockwork_canyon_bastion(grid: VoxelGrid, seed_val: int) -> void:
	var P := VoxelPalettes
	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"surface_mat": P.MAT_GRASS_TURF,
		"surface_alt": P.MAT_CLIFF_ROCK,
		"mid_mat": P.MAT_TOPSOIL,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_COBBLE,
		"apron_alt": P.MAT_SANDSTONE,
		"foul_mat": P.MAT_HAZARD_CURB,
		"curb_mat": P.MAT_CLIFF_ROCK,
		"stream_z0": 60,
		"stream_z1": 72,
		"stream_mat": P.MAT_ICE_SHEET,
		"flank_height": 15,
	})

	# Twin Cliffside Castles (Left x=6..26, Right x=69..89, z=14..56, soaring to y=36)
	for cx: int in [6, 69]:
		_Kit.fill_noisy_box(grid, cx, 4, 14, cx + 20, 32, 56, P.MAT_BRICK_TAN, P.MAT_STONE_MASONRY, 26, seed_val + cx)
		grid.fill_box(cx + 3, 5, 17, cx + 17, 29, 52, 0)
		grid.fill_box(cx + 2, 17, 16, cx + 18, 18, 53, P.MAT_ARMORED_STEEL) # Mid-castle deck
		_Kit.build_crenellated_wall(grid, cx, cx + 20, 33, 34, 14, 56, P.MAT_STONE_MASONRY, P.MAT_SANDSTONE, P.MAT_COBBLE, 3, 2, seed_val + cx + 5)
		grid.fill_box(cx + 6, 20, 56, cx + 14, 28, 56, P.MAT_GLASS)
		grid.fill_box(cx + 6, 8, 56, cx + 14, 14, 56, P.MAT_GLASS)
		# Clock dial with four hour marks and two offset hands.
		for dx: int in range(-5, 6):
			for dy: int in range(-5, 6):
				var radius_sq := dx * dx + dy * dy
				if radius_sq >= 18 and radius_sq <= 29:
					var tick := dx == 0 or dy == 0
					grid.set_voxel(cx + 10 + dx, 24 + dy, 57, P.MAT_BRICK_RED if tick else P.MAT_SANDSTONE)
		grid.fill_box(cx + 10, 24, 57, cx + 10, 27, 57, P.MAT_SLATE_ROOF)
		grid.fill_box(cx + 10, 24, 57, cx + 12, 24, 57, P.MAT_SLATE_ROOF)

	# Dual Multi-Deck Skybridges spanning the canyon chasm (z = 56..68)
	_Kit.build_extruded_arch(grid, 16, 4, 56, 68, 12, 10, 4, 4, P.MAT_SANDSTONE, P.MAT_BRICK_RED, seed_val + 20)
	_Kit.build_extruded_arch(grid, 79, 4, 56, 68, 12, 10, 4, 4, P.MAT_SANDSTONE, P.MAT_BRICK_RED, seed_val + 21)
	# Lower timber deck (y=14), middle glass gallery (y=20..24), upper steel girder truss (y=28..32)
	_Kit.fill_noisy_box(grid, 26, 14, 58, 69, 15, 66, P.MAT_TIMBER_OAK, P.MAT_TIMBER_DARK, 28, seed_val + 22)
	_Kit.fill_noisy_box(grid, 26, 20, 59, 69, 24, 65, P.MAT_GLASS, P.MAT_SANDSTONE, 30, seed_val + 23)
	grid.fill_box(27, 21, 60, 68, 23, 64, 0)
	_Kit.build_steel_truss(grid, 26, 28, 57, 69, 32, 67, P.MAT_STEEL_REBAR, P.MAT_INDUSTRIAL_PIPE)
	_Kit.place_fuel_barrel(grid, 33, 16, 62, P.MAT_FUEL_BARREL)
	_Kit.place_fuel_barrel(grid, 61, 16, 62, P.MAT_FUEL_BARREL)

	# Shield Group 1 Generators on skybridge parapets
	_Kit.place_shield_gen(grid, 16, 19, 62, 1, P.MAT_SHIELD_GEN_A)
	_Kit.place_shield_gen(grid, 79, 19, 62, 1, P.MAT_SHIELD_GEN_A)

	# Central 4-Lock Vault-Gated Clockwork Keep (x = 31..64, z = 8..38, y = 4..42)
	_Kit.fill_noisy_box(grid, 31, 4, 8, 64, 40, 38, P.MAT_REINFORCED, P.MAT_STONE_MASONRY, 28, seed_val + 40)
	grid.fill_box(35, 5, 12, 60, 36, 34, 0)
	grid.fill_box(34, 21, 11, 61, 22, 35, P.MAT_ARMORED_STEEL)
	_Kit.build_gabled_roof(grid, 32, 63, 41, 9, 37, P.MAT_SLATE_ROOF, P.MAT_ARMORED_STEEL, true, P.MAT_GLASS)
	# Hazard-striped Vault Gate (Group 2) unlocked by 4 exterior reachable Lock Nodes!
	_Kit.place_vault_gate(grid, 37, 5, 36, 58, 27, 38, 2)
	_Kit.place_lock_node(grid, 30, 4, 52, 2)  # Lower-Left Chasm Lock
	_Kit.place_lock_node(grid, 64, 4, 52, 2)  # Lower-Right Chasm Lock
	_Kit.place_lock_node(grid, 15, 35, 42, 2) # Upper-Left Castle Parapet Lock
	_Kit.place_lock_node(grid, 79, 35, 42, 2) # Upper-Right Castle Parapet Lock

	# Bumper Pinball Chasm, 4 Turrets, Twin Prisms, all 3 Infusers (z = 83 <= 87)
	_Kit.place_bumper(grid, 36, 2, 66, 7)
	_Kit.place_bumper(grid, 59, 2, 66, 7)
	_Kit.place_bumper(grid, 47, 2, 72, 6)
	_Kit.place_turret_emplacement(grid, 34, 33, 62, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 61, 33, 62, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 38, 30, 39, P.MAT_REINFORCED)
	_Kit.place_turret_emplacement(grid, 57, 30, 39, P.MAT_REINFORCED)
	_Kit.place_prism(grid, 30, 4, 80)
	_Kit.place_prism(grid, 64, 4, 80)
	_Kit.place_infuser(grid, 17, 4, 83, P.MAT_INFUSER_VOLT)
	_Kit.place_infuser(grid, 47, 4, 83, P.MAT_INFUSER_FROST)
	_Kit.place_infuser(grid, 77, 4, 83, P.MAT_INFUSER_FIRE)

	# 12 Armored-Vault Core Reactors
	_Kit.place_core_cluster(grid, 15, 13, 62, P.MAT_CORE_CYAN, P.MAT_SANDSTONE, true)             # Left Skybridge Pier
	_Kit.place_core_cluster(grid, 78, 13, 62, P.MAT_CORE_CYAN, P.MAT_SANDSTONE, true)             # Right Skybridge Pier
	_Kit.place_core_cluster(grid, 15, 10, 45, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)      # Left Castle Front-Low
	_Kit.place_core_cluster(grid, 78, 10, 45, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)      # Right Castle Front-Low
	_Kit.place_core_cluster(grid, 15, 24, 45, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true, 1, true)# Left Castle Front-High
	_Kit.place_core_cluster(grid, 78, 24, 45, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true, 1, true)# Right Castle Front-High
	_Kit.place_core_cluster(grid, 15, 10, 24, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)      # Left Castle Rear-Low
	_Kit.place_core_cluster(grid, 78, 10, 24, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)      # Right Castle Rear-Low
	_Kit.place_core_cluster(grid, 15, 24, 24, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)            # Left Castle Rear-High
	_Kit.place_core_cluster(grid, 78, 24, 24, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)            # Right Castle Rear-High
	_Kit.place_core_cluster(grid, 42, 12, 23, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)         # Keep Boss Heart Lower
	_Kit.place_core_cluster(grid, 52, 28, 23, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)         # Keep Boss Heart Crown

	# Called Shot contract target: exposed front Upper Skybridge Keystone
	grid.set_called_shot_target(Vector3i(47, 32, 67), "Upper Skybridge Keystone")


# ==============================================================================
# STAGE 6+ (Tier 3+, 96x64x128): COLOSSAL VOXEL MEGACOMPLEX (14..16 Cores!)
# ==============================================================================
static func build_t3_colossal_megacomplex(
	grid: VoxelGrid,
	stage_num: int,
	biome_id: int,
	core_count: int,
	seed_val: int
) -> void:
	var P := VoxelPalettes
	var surface_mat: int = P.MAT_GRASS_TURF
	var mid_mat: int = P.MAT_TOPSOIL
	var apron_mat: int = P.MAT_COBBLE
	var wall_mat: int = P.MAT_STONE_MASONRY
	var trim_mat: int = P.MAT_SANDSTONE
	var roof_mat: int = P.MAT_TERRACOTTA_ROOF
	var bridge_mat: int = P.MAT_STONE_MASONRY

	match biome_id:
		VoxelTypes.BiomeId.INDUSTRIAL_DEPOT:
			surface_mat = P.MAT_ASPHALT
			mid_mat = P.MAT_CONCRETE
			apron_mat = P.MAT_ASPHALT
			wall_mat = P.MAT_CONCRETE
			trim_mat = P.MAT_ARMORED_STEEL
			roof_mat = P.MAT_SLATE_ROOF
			bridge_mat = P.MAT_ARMORED_STEEL
		VoxelTypes.BiomeId.NORDIC_FROSTSPIRE:
			surface_mat = P.MAT_SNOWPACK
			mid_mat = P.MAT_PERMAFROST
			apron_mat = P.MAT_PERMAFROST
			wall_mat = P.MAT_ICE_ARMOR
			trim_mat = P.MAT_STONE_MASONRY
			roof_mat = P.MAT_ICE_SHEET
			bridge_mat = P.MAT_ICE_ARMOR
		VoxelTypes.BiomeId.CLOCKWORK_GORGE:
			wall_mat = P.MAT_BRICK_TAN
			trim_mat = P.MAT_SANDSTONE
			roof_mat = P.MAT_TERRACOTTA_ROOF
			bridge_mat = P.MAT_SANDSTONE
		VoxelTypes.BiomeId.SUNSET_FORTRESS:
			wall_mat = P.MAT_STONE_MASONRY
			trim_mat = P.MAT_REINFORCED
			roof_mat = P.MAT_SLATE_ROOF
			bridge_mat = P.MAT_REINFORCED

	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"surface_mat": surface_mat,
		"surface_alt": mid_mat,
		"mid_mat": mid_mat,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": apron_mat,
		"apron_alt": P.MAT_GRAVEL,
		"foul_mat": P.MAT_HAZARD_CURB,
		"curb_mat": trim_mat,
		"road_mat": apron_mat,
		"stream_z0": 86,
		"stream_z1": 92,
		"stream_mat": P.MAT_ICE_SHEET,
		"flank_height": 15,
	})

	# 1. Elevated Outer Viaduct Ring (3 colossal arches at z = 72..84)
	_Kit.build_extruded_arch(grid, 21, 4, 72, 84, 14, 12, 4, 5, bridge_mat, trim_mat, seed_val + 10)
	_Kit.build_extruded_arch(grid, 47, 4, 72, 84, 14, 12, 4, 5, bridge_mat, trim_mat, seed_val + 11)
	_Kit.build_extruded_arch(grid, 73, 4, 72, 84, 14, 12, 4, 5, bridge_mat, trim_mat, seed_val + 12)
	_Kit.build_crenellated_wall(grid, 9, 86, 22, 23, 82, 84, wall_mat, trim_mat, apron_mat, 3, 2, seed_val + 13)
	_Kit.place_fuel_barrel(grid, 20, 4, 83, P.MAT_FUEL_BARREL)
	_Kit.place_fuel_barrel(grid, 46, 4, 83, P.MAT_FUEL_BARREL)
	_Kit.place_fuel_barrel(grid, 72, 4, 83, P.MAT_FUEL_BARREL)
	_Kit.place_magma_bunker(grid, 30, 4, 80, 39, 13, 85, 0)
	_Kit.place_magma_bunker(grid, 56, 4, 80, 65, 13, 85, 0)

	# 2. Four Soaring Perimeter Watchtowers (Front z = 48..64, Rear z = 14..32, rising to y = 38)
	for tx: int in [6, 75]:
		_Kit.fill_noisy_box(grid, tx, 4, 48, tx + 14, 32, 64, wall_mat, trim_mat, 26, seed_val + tx)
		grid.fill_box(tx + 3, 5, 51, tx + 11, 29, 61, 0)
		grid.fill_box(tx + 2, 18, 50, tx + 12, 19, 62, P.MAT_ARMORED_STEEL)
		_Kit.build_steel_truss(grid, tx, 17, 48, tx + 14, 20, 64, P.MAT_STEEL_REBAR, P.MAT_INDUSTRIAL_PIPE)
		# Deep-set arched lights with stepped lintels and a projecting sill.
		for center: int in [tx + 4, tx + 10]:
			grid.fill_box(center - 1, 23, 64, center + 1, 28, 64, P.MAT_GLASS)
			grid.set_voxel(center, 29, 64, P.MAT_GLASS)
			grid.fill_box(center - 2, 22, 65, center + 2, 22, 65, trim_mat)
			for dx: int in range(-2, 3):
				grid.set_voxel(center + dx, 30 - absi(dx), 65, trim_mat)
		_Kit.build_gabled_roof(grid, tx, tx + 14, 33, 48, 64, roof_mat, trim_mat, true, P.MAT_GLASS)

		_Kit.fill_noisy_box(grid, tx, 4, 14, tx + 14, 36, 32, P.MAT_REINFORCED, wall_mat, 28, seed_val + tx + 100)
		grid.fill_box(tx + 3, 5, 17, tx + 11, 33, 29, 0)
		grid.fill_box(tx + 2, 19, 16, tx + 12, 20, 30, P.MAT_ARMORED_STEEL)
		grid.fill_box(tx + 2, 12, 31, tx + 12, 31, 32, P.MAT_REGEN_CRYSTAL)
		_Kit.build_crenellated_wall(grid, tx, tx + 14, 37, 38, 14, 32, wall_mat, P.MAT_ARMORED_STEEL, trim_mat, 2, 2, seed_val + tx + 110)

	# 3. Twin Inner Fortified Citadels + Fuel Refineries + Shield Group 1
	_Kit.place_propane_silo(grid, 28, 4, 52, 6, 18, P.MAT_ARMORED_STEEL, P.MAT_PROPANE_SILO)
	_Kit.place_propane_silo(grid, 67, 4, 52, 6, 18, P.MAT_ARMORED_STEEL, P.MAT_PROPANE_SILO)
	grid.fill_box(20, 21, 52, 75, 21, 52, P.MAT_INDUSTRIAL_PIPE)
	grid.fill_box(36, 21, 51, 40, 22, 53, P.MAT_NITRO_PIPE)
	grid.fill_box(55, 21, 51, 59, 22, 53, P.MAT_NITRO_PIPE)
	_Kit.place_shield_gen(grid, 27, 22, 51, 1, P.MAT_SHIELD_GEN_A)
	_Kit.place_shield_gen(grid, 66, 22, 51, 1, P.MAT_SHIELD_GEN_A)

	# 4. Monumental Central Vault Sanctum Keep (x = 30..65, z = 6..36, y = 4..43)
	_Kit.fill_noisy_box(grid, 30, 4, 6, 65, 41, 36, P.MAT_REINFORCED, wall_mat, 28, seed_val + 200)
	grid.fill_box(34, 5, 10, 61, 37, 32, 0)
	grid.fill_box(33, 19, 9, 62, 20, 33, P.MAT_ARMORED_STEEL)
	for oy: int in range(4, 42):
		grid.set_voxel(30, oy, 6, P.MAT_OBSIDIAN_TRIM)
		grid.set_voxel(65, oy, 6, P.MAT_OBSIDIAN_TRIM)
	_Kit.build_gabled_roof(grid, 31, 64, 42, 7, 35, roof_mat, P.MAT_ARMORED_STEEL, true, P.MAT_GLASS)
	# Central Vault Gate (Group 2) unlocked by 4 exterior reachable Lock Nodes!
	_Kit.place_vault_gate(grid, 36, 5, 34, 59, 28, 36, 2)
	_Kit.place_lock_node(grid, 25, 4, 66, 2)  # Lower-Left Plaza Lock
	_Kit.place_lock_node(grid, 69, 4, 66, 2)  # Lower-Right Plaza Lock
	_Kit.place_lock_node(grid, 13, 39, 22, 2) # Upper-Left Rear Tower Lock
	_Kit.place_lock_node(grid, 81, 39, 22, 2) # Upper-Right Rear Tower Lock

	# 5. Adversarial Turret Battery (5..6), Bumpers, Twin Prisms, all 3 Infusers (z = 98 <= 102)
	_Kit.place_turret_emplacement(grid, 21, 24, 78, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 47, 24, 78, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 73, 24, 78, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 38, 32, 37, P.MAT_REINFORCED)
	_Kit.place_turret_emplacement(grid, 57, 32, 37, P.MAT_REINFORCED)
	if (stage_num % 2) == 1:
		_Kit.place_turret_emplacement(grid, 47, 38, 37, P.MAT_REINFORCED)

	_Kit.place_bumper(grid, 36, 4, 65, 6)
	_Kit.place_bumper(grid, 59, 4, 65, 6)
	_Kit.place_bumper(grid, 47, 4, 58, 6)
	_Kit.place_prism(grid, 31, 4, 95)
	_Kit.place_prism(grid, 63, 4, 95)
	_Kit.place_infuser(grid, 18, 4, 98, P.MAT_INFUSER_FIRE)
	_Kit.place_infuser(grid, 47, 4, 98, P.MAT_INFUSER_FROST)
	_Kit.place_infuser(grid, 76, 4, 98, P.MAT_INFUSER_VOLT)

	# 6. 14..16 Armored-Vault Weak-Point Core Reactors
	_Kit.place_core_cluster(grid, 20, 17, 78, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)             # 1: Viaduct Left
	_Kit.place_core_cluster(grid, 72, 17, 78, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)             # 2: Viaduct Right
	_Kit.place_core_cluster(grid, 12, 11, 56, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)          # 3: Front-Left Lower
	_Kit.place_core_cluster(grid, 81, 11, 56, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)          # 4: Front-Right Lower
	_Kit.place_core_cluster(grid, 12, 24, 56, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)             # 5: Front-Left Upper
	_Kit.place_core_cluster(grid, 81, 24, 56, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)             # 6: Front-Right Upper
	_Kit.place_core_cluster(grid, 27, 10, 52, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true, 1, true)    # 7: Left Silo Shielded
	_Kit.place_core_cluster(grid, 66, 10, 52, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true, 1, true)    # 8: Right Silo Shielded
	_Kit.place_core_cluster(grid, 12, 12, 23, P.MAT_CORE_MAGENTA, P.MAT_REGEN_CRYSTAL, true)          # 9: Rear-Left Lower
	_Kit.place_core_cluster(grid, 81, 12, 23, P.MAT_CORE_MAGENTA, P.MAT_REGEN_CRYSTAL, true)          # 10: Rear-Right Lower
	_Kit.place_core_cluster(grid, 12, 26, 23, P.MAT_CORE_CYAN, P.MAT_REGEN_CRYSTAL, true)             # 11: Rear-Left Upper
	_Kit.place_core_cluster(grid, 81, 26, 23, P.MAT_CORE_CYAN, P.MAT_REGEN_CRYSTAL, true)             # 12: Rear-Right Upper
	_Kit.place_core_cluster(grid, 40, 12, 21, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)             # 13: Sanctum Boss Left
	_Kit.place_core_cluster(grid, 54, 27, 21, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)             # 14: Sanctum Boss Crown
	if core_count >= 16:
		_Kit.place_core_cluster(grid, 46, 17, 78, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)         # 15: Viaduct Center
		_Kit.place_core_cluster(grid, 47, 12, 14, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)         # 16: Sanctum Deep Heart

	# Called Shot contract target: protruding front Megacomplex Arch Keystone
	grid.set_called_shot_target(Vector3i(47, 17, 85), "Megacomplex Arch Keystone")


# ==============================================================================
# LEGACY CLASSIC STAGE 3: CLOCKWORK GORGE (7 Core Clusters)
# ==============================================================================
static func build_legacy_clockwork_gorge(grid: VoxelGrid) -> void:
	var P := VoxelPalettes
	_Kit.build_terrain_bed(grid, {
		"seed": 4004,
		"surface_mat": P.MAT_GRASS_TURF,
		"surface_alt": P.MAT_CLIFF_ROCK,
		"mid_mat": P.MAT_TOPSOIL,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_COBBLE,
		"apron_alt": P.MAT_SANDSTONE,
		"foul_mat": P.MAT_HAZARD_CURB,
		"curb_mat": P.MAT_CLIFF_ROCK,
		"stream_z0": 48,
		"stream_z1": 59,
		"stream_mat": P.MAT_ICE_SHEET,
		"flank_height": 12,
	})

	_Kit.build_extruded_arch(grid, 11, 4, 48, 58, 8, 8, 3, 4, P.MAT_SANDSTONE, P.MAT_BRICK_RED, 4010)
	_Kit.build_extruded_arch(grid, 52, 4, 48, 58, 8, 8, 3, 4, P.MAT_SANDSTONE, P.MAT_BRICK_RED, 4011)
	_Kit.build_steel_truss(grid, 17, 16, 48, 46, 20, 56, P.MAT_STEEL_REBAR, P.MAT_INDUSTRIAL_PIPE)
	_Kit.fill_noisy_box(grid, 17, 16, 49, 46, 16, 55, P.MAT_TIMBER_OAK, P.MAT_TIMBER_DARK, 30, 4012)
	_Kit.place_fuel_barrel(grid, 21, 17, 52, P.MAT_FUEL_BARREL)
	_Kit.place_fuel_barrel(grid, 41, 17, 52, P.MAT_FUEL_BARREL)

	for tx: int in [5, 46]:
		_Kit.fill_noisy_box(grid, tx, 4, 26, tx + 12, 26, 39, P.MAT_BRICK_TAN, P.MAT_STONE_MASONRY, 25, 4020 + tx)
		grid.fill_box(tx + 2, 5, 28, tx + 10, 24, 37, 0)
		_Kit.build_steel_truss(grid, tx, 15, 26, tx + 12, 17, 39, P.MAT_STEEL_REBAR, P.MAT_INDUSTRIAL_PIPE)
		grid.fill_box(tx + 4, 18, 39, tx + 8, 23, 39, P.MAT_GLASS)
		_Kit.build_gabled_roof(grid, tx, tx + 12, 27, 26, 39, P.MAT_TERRACOTTA_ROOF, P.MAT_SANDSTONE, true, 0)

	_Kit.fill_noisy_box(grid, 23, 4, 16, 40, 32, 34, P.MAT_STONE_MASONRY, P.MAT_BRICK_RED, 22, 4030)
	grid.fill_box(26, 5, 19, 37, 30, 31, 0)
	grid.fill_box(24, 14, 17, 39, 15, 33, P.MAT_ARMORED_STEEL)
	grid.fill_box(24, 24, 17, 39, 25, 33, P.MAT_ARMORED_STEEL)
	_Kit.fill_box_grouped(grid, 27, 17, 34, 36, 23, 34, P.MAT_HOLO_BARRIER, 1, true)
	_Kit.fill_box_grouped(grid, 27, 7, 34, 36, 13, 34, P.MAT_HOLO_BARRIER, 1, true)
	_Kit.build_gabled_roof(grid, 23, 40, 33, 16, 34, P.MAT_SLATE_ROOF, P.MAT_STONE_MASONRY, false, P.MAT_GLASS)

	_Kit.place_shield_gen(grid, 11, 17, 52, 1, P.MAT_SHIELD_GEN_A)
	_Kit.place_shield_gen(grid, 51, 17, 52, 1, P.MAT_SHIELD_GEN_A)
	_Kit.place_turret_emplacement(grid, 18, 21, 52, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 45, 21, 52, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 31, 15, 35, P.MAT_ARMORED_STEEL)
	_Kit.place_magma_bunker(grid, 27, 4, 42, 36, 8, 46, 0)

	_Kit.place_bumper(grid, 22, 2, 54, 6)
	_Kit.place_bumper(grid, 41, 2, 54, 6)
	_Kit.place_bumper(grid, 31, 2, 58, 5)
	_Kit.place_prism(grid, 31, 4, 65)
	_Kit.place_infuser(grid, 12, 4, 69, P.MAT_INFUSER_VOLT)
	_Kit.place_infuser(grid, 31, 4, 70, P.MAT_INFUSER_FROST)
	_Kit.place_infuser(grid, 50, 4, 69, P.MAT_INFUSER_FIRE)

	_Kit.place_core_cluster(grid, 11, 10, 52, P.MAT_CORE_CYAN, P.MAT_SANDSTONE, true)
	_Kit.place_core_cluster(grid, 51, 10, 52, P.MAT_CORE_CYAN, P.MAT_SANDSTONE, true)
	_Kit.place_core_cluster(grid, 11, 20, 32, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)
	_Kit.place_core_cluster(grid, 51, 20, 32, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)
	_Kit.place_core_cluster(grid, 31, 8, 25, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true, 1, true)
	_Kit.place_core_cluster(grid, 31, 19, 25, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true, 1, true)
	_Kit.place_core_cluster(grid, 31, 28, 24, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)

	grid.set_called_shot_target(Vector3i(31, 20, 56), "Gorge Skybridge Beam")


# ==============================================================================
# LEGACY CLASSIC STAGE 4: GRAND VOXEL FORTRESS (8 Core Clusters)
# ==============================================================================
static func build_legacy_grand_voxel_fortress(grid: VoxelGrid) -> void:
	var P := VoxelPalettes
	_Kit.build_terrain_bed(grid, {
		"seed": 5005,
		"surface_mat": P.MAT_GRASS_TURF,
		"surface_alt": P.MAT_COBBLE,
		"mid_mat": P.MAT_TOPSOIL,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_COBBLE,
		"apron_alt": P.MAT_GRAVEL,
		"foul_mat": P.MAT_HAZARD_CURB,
		"curb_mat": P.MAT_STONE_MASONRY,
		"road_mat": P.MAT_COBBLE,
		"stream_z0": 64,
		"stream_z1": 68,
		"stream_mat": P.MAT_ICE_SHEET,
		"flank_height": 13,
	})

	_Kit.build_crenellated_wall(grid, 6, 57, 4, 15, 52, 60, P.MAT_STONE_MASONRY, P.MAT_ARMORED_STEEL, P.MAT_COBBLE, 3, 2, 5010)
	_Kit.build_extruded_arch(grid, 31, 4, 52, 61, 10, 9, 3, 4, P.MAT_STONE_MASONRY, P.MAT_REINFORCED, 5011)
	for px: int in range(28, 36, 2):
		grid.fill_box(px, 4, 60, px, 12, 60, P.MAT_STEEL_REBAR)
	_Kit.fill_noisy_box(grid, 7, 12, 48, 25, 13, 52, P.MAT_TIMBER_OAK, P.MAT_TIMBER_DARK, 30, 5012)
	_Kit.fill_noisy_box(grid, 38, 12, 48, 56, 13, 52, P.MAT_TIMBER_OAK, P.MAT_TIMBER_DARK, 30, 5013)
	_Kit.place_fuel_barrel(grid, 21, 4, 61, P.MAT_FUEL_BARREL)
	_Kit.place_fuel_barrel(grid, 41, 4, 61, P.MAT_FUEL_BARREL)
	_Kit.place_magma_bunker(grid, 8, 4, 58, 16, 12, 62, 0)
	_Kit.place_magma_bunker(grid, 47, 4, 58, 55, 12, 62, 0)
	_Kit.place_turret_emplacement(grid, 12, 16, 56, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 51, 16, 56, P.MAT_ARMORED_STEEL)

	for bx: int in [15, 41]:
		_Kit.fill_noisy_box(grid, bx, 4, 28, bx + 8, 15, 36, P.MAT_REINFORCED, P.MAT_STONE_MASONRY, 30, 5020 + bx)
		grid.fill_box(bx + 2, 5, 30, bx + 6, 13, 34, 0)
		grid.fill_box(bx + 1, 6, 36, bx + 7, 13, 36, P.MAT_REGEN_CRYSTAL)

	_Kit.place_prism(grid, 20, 4, 42)
	_Kit.place_prism(grid, 42, 4, 42)
	_Kit.place_bumper(grid, 25, 4, 46, 4)
	_Kit.place_bumper(grid, 38, 4, 46, 4)

	for wx: int in [6, 48]:
		_Kit.fill_noisy_box(grid, wx, 4, 18, wx + 9, 25, 29, P.MAT_STONE_MASONRY, P.MAT_BRICK_RED, 20, 5030 + wx)
		grid.fill_box(wx + 2, 5, 20, wx + 7, 23, 27, 0)
		_Kit.build_crenellated_wall(grid, wx, wx + 9, 25, 26, 18, 29, P.MAT_STONE_MASONRY, P.MAT_ARMORED_STEEL, P.MAT_COBBLE, 2, 2, 5035 + wx)

	_Kit.place_shield_gen(grid, 19, 16, 55, 1, P.MAT_SHIELD_GEN_A)
	_Kit.place_shield_gen(grid, 43, 16, 55, 1, P.MAT_SHIELD_GEN_A)

	_Kit.fill_noisy_box(grid, 20, 4, 7, 43, 28, 24, P.MAT_REINFORCED, P.MAT_STONE_MASONRY, 26, 5040)
	grid.fill_box(23, 5, 10, 40, 22, 22, 0)
	for oy: int in range(4, 29):
		grid.set_voxel(20, oy, 7, P.MAT_OBSIDIAN_TRIM)
		grid.set_voxel(43, oy, 7, P.MAT_OBSIDIAN_TRIM)
	grid.fill_box(20, 29, 7, 43, 29, 24, P.MAT_SLATE_ROOF)
	_Kit.build_gabled_roof(grid, 21, 42, 30, 8, 23, P.MAT_SLATE_ROOF, P.MAT_ARMORED_STEEL, true, P.MAT_GLASS)

	_Kit.place_vault_gate(grid, 24, 5, 23, 39, 19, 24, 2)
	_Kit.place_lock_node(grid, 11, 4, 45, 2)
	_Kit.place_lock_node(grid, 51, 4, 45, 2)
	_Kit.place_lock_node(grid, 10, 27, 23, 2)
	_Kit.place_lock_node(grid, 52, 27, 23, 2)
	_Kit.place_turret_emplacement(grid, 25, 24, 25, P.MAT_REINFORCED)
	_Kit.place_turret_emplacement(grid, 38, 24, 25, P.MAT_REINFORCED)

	_Kit.place_infuser(grid, 12, 4, 70, P.MAT_INFUSER_FIRE)
	_Kit.place_infuser(grid, 31, 4, 70, P.MAT_INFUSER_FROST)
	_Kit.place_infuser(grid, 50, 4, 70, P.MAT_INFUSER_VOLT)

	_Kit.place_core_cluster(grid, 11, 8, 54, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)
	_Kit.place_core_cluster(grid, 51, 8, 54, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)
	_Kit.place_core_cluster(grid, 10, 18, 23, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)
	_Kit.place_core_cluster(grid, 52, 18, 23, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)
	_Kit.place_core_cluster(grid, 19, 9, 32, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true, 1, true)
	_Kit.place_core_cluster(grid, 44, 9, 32, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true, 1, true)
	_Kit.place_core_cluster(grid, 26, 11, 14, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)
	_Kit.place_core_cluster(grid, 36, 11, 14, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)

	grid.set_called_shot_target(Vector3i(31, 14, 62), "Barbican Gate Keystone")
