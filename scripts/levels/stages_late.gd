class_name StagesLate
extends RefCounted

const Landmarks := preload("res://scripts/levels/landmarks.gd")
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

	# 3-Arch Reinforced Ice-Armor Bridge Rampart (z = 58..70) with slender detachable spans
	_Kit.build_extruded_arch(grid, 20, 4, 58, 70, 14, 12, 4, 5, P.MAT_ICE_ARMOR, P.MAT_STONE_MASONRY, seed_val + 10)
	_Kit.build_extruded_arch(grid, 47, 4, 58, 70, 14, 12, 4, 5, P.MAT_ICE_ARMOR, P.MAT_STONE_MASONRY, seed_val + 11)
	_Kit.build_extruded_arch(grid, 74, 4, 58, 70, 14, 12, 4, 5, P.MAT_ICE_ARMOR, P.MAT_STONE_MASONRY, seed_val + 12)
	_Kit.build_crenellated_wall(grid, 8, 87, 22, 23, 68, 70, P.MAT_ICE_ARMOR, P.MAT_REINFORCED, P.MAT_SNOWPACK, 3, 2, seed_val + 13)
	# Carve arched pier relief passages so breaching a pier cleanly detaches elevated bridge spans
	grid.fill_box(31, 4, 58, 35, 11, 66, 0)
	grid.fill_box(58, 4, 58, 62, 11, 66, 0)
	# Superheated Magma Slag Heat-Vents kept low so bridge spans stay cantilevered above
	_Kit.place_magma_bunker(grid, 30, 4, 67, 38, 10, 71, 0)
	_Kit.place_magma_bunker(grid, 57, 4, 67, 65, 10, 71, 0)

	# 4 Regenerating Crystal Obelisk Towers (Front & Rear Flanks)
	for ox: int in [8, 74]:
		# Front Regen Obelisk (z = 38..52) on 4 open ground-floor load-bearing corner piers
		_Kit.fill_noisy_box(grid, ox, 4, 38, ox + 13, 28, 52, P.MAT_ICE_ARMOR, P.MAT_STONE_MASONRY, 26, seed_val + ox)
		grid.fill_box(ox + 3, 5, 41, ox + 10, 25, 49, 0)
		grid.fill_box(ox + 3, 4, 38, ox + 10, 11, 52, 0) # Front/back colonnade archway
		grid.fill_box(ox, 4, 41, ox + 13, 11, 49, 0)     # Side colonnade archway
		grid.fill_box(ox + 2, 12, 51, ox + 11, 25, 52, P.MAT_REGEN_CRYSTAL)
		# Snow-capped ice needles outside the active crystal panel.
		for x: int in [ox, ox + 13]:
			grid.fill_box(x, 5, 53, x, 35, 53, P.MAT_ICE_ARMOR)
			grid.fill_box(x, 36, 53, x, 38, 53, P.MAT_SNOWPACK)
			grid.fill_box(x, 28, 52, x, 28, 54, P.MAT_SNOWPACK)
		# Rear Regen Obelisk (z = 14..28)
		_Kit.fill_noisy_box(grid, ox, 4, 14, ox + 13, 33, 28, P.MAT_REINFORCED, P.MAT_ICE_ARMOR, 32, seed_val + ox + 10)
		grid.fill_box(ox + 3, 5, 17, ox + 10, 30, 25, 0)
		grid.fill_box(ox + 2, 10, 27, ox + 11, 30, 28, P.MAT_REGEN_CRYSTAL)

	# Massive Frostspire Grand Keep (x = 29..66, z = 8..36, y = 4..41)
	_Kit.fill_noisy_box(grid, 29, 4, 8, 66, 39, 36, P.MAT_STONE_MASONRY, P.MAT_ICE_ARMOR, 32, seed_val + 40)
	grid.fill_box(33, 5, 12, 62, 36, 32, 0)
	grid.fill_box(32, 18, 11, 63, 19, 33, P.MAT_REINFORCED)
	grid.fill_box(33, 21, 35, 62, 34, 36, P.MAT_REGEN_CRYSTAL)
	_Kit.place_magma_bunker(grid, 38, 5, 34, 57, 14, 38, 0)

	Landmarks.citadel(grid)

	# 4 Magma Turrets, Twin Prisms, Bumpers, all 3 Infusers (z = 83 <= 87)
	_Kit.place_turret_emplacement(grid, 20, 24, 64, P.MAT_ICE_ARMOR)
	_Kit.place_turret_emplacement(grid, 74, 24, 64, P.MAT_ICE_ARMOR)
	_Kit.place_turret_emplacement(grid, 37, 24, 38, P.MAT_REINFORCED)
	_Kit.place_turret_emplacement(grid, 58, 24, 38, P.MAT_REINFORCED)
	# M10 Tactical Bricks: Glacial bridge Speed-Armor flanks + acoustic Resonance haunches
	grid.fill_box(10, 4, 70, 14, 12, 71, P.MAT_SPEED_ARMOR)
	grid.fill_box(81, 4, 70, 85, 12, 71, P.MAT_SPEED_ARMOR)
	grid.fill_box(34, 14, 69, 35, 16, 70, P.MAT_RESONANCE_CRYSTAL)
	grid.fill_box(59, 14, 69, 60, 16, 70, P.MAT_RESONANCE_CRYSTAL)
	# M11 Physics Toys: Bridge Rocket Tanks, Twin Obelisk Cranes & Copper Conduit rail
	grid.fill_box(27, 4, 71, 28, 6, 72, P.MAT_ROCKET_TANK)
	grid.fill_box(66, 4, 71, 67, 6, 72, P.MAT_ROCKET_TANK)
	grid.fill_box(26, 22, 67, 68, 22, 67, P.MAT_COPPER_CONDUIT)
	grid.fill_box(21, 26, 45, 25, 26, 45, P.MAT_STEEL_REBAR)
	grid.fill_box(25, 18, 45, 25, 25, 45, P.MAT_CRANE_CABLE)
	grid.fill_box(70, 26, 45, 74, 26, 45, P.MAT_STEEL_REBAR)
	grid.fill_box(70, 18, 45, 70, 25, 45, P.MAT_CRANE_CABLE)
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

	# M15 Load-Bearing Glacial Bridge Piers, Obelisk Corner Pillars & Spinning Exhaust Rotors
	_mark_frostspire_load_bearing_and_rotors(grid)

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
	Landmarks.clockworks(grid)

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
	# M10 Tactical Bricks: Castle flank Speed-Armor baffles + skybridge Resonance anchors
	grid.fill_box(7, 4, 56, 11, 11, 57, P.MAT_SPEED_ARMOR)
	grid.fill_box(84, 4, 56, 88, 11, 57, P.MAT_SPEED_ARMOR)
	grid.fill_box(27, 14, 65, 28, 16, 66, P.MAT_RESONANCE_CRYSTAL)
	grid.fill_box(67, 14, 65, 68, 16, 66, P.MAT_RESONANCE_CRYSTAL)
	# M11 Physics Toys: Skybridge Rocket Tanks, Twin Castle Chasm Cranes & Copper Conduit
	grid.fill_box(30, 16, 62, 31, 18, 63, P.MAT_ROCKET_TANK)
	grid.fill_box(64, 16, 62, 65, 18, 63, P.MAT_ROCKET_TANK)
	grid.fill_box(26, 28, 67, 69, 28, 67, P.MAT_COPPER_CONDUIT)
	grid.fill_box(26, 32, 48, 30, 32, 48, P.MAT_STEEL_REBAR)
	grid.fill_box(30, 23, 48, 30, 31, 48, P.MAT_CRANE_CABLE)
	grid.fill_box(65, 32, 48, 69, 32, 48, P.MAT_STEEL_REBAR)
	grid.fill_box(65, 23, 48, 65, 31, 48, P.MAT_CRANE_CABLE)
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

	# M15 Load-Bearing Skybridge Piers & Brass Clockwork Saw-Rotors
	grid.mark_load_bearing_box(6, 4, 56, 10, 14, 68)
	grid.mark_load_bearing_box(22, 4, 56, 26, 14, 68)
	grid.mark_load_bearing_box(69, 4, 56, 73, 14, 68)
	grid.mark_load_bearing_box(85, 4, 56, 89, 14, 68)
	grid.set_voxel(26, 19, 52, P.MAT_MACHINERY_ROTOR)
	grid.set_voxel(69, 19, 52, P.MAT_MACHINERY_ROTOR)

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
	_Kit.place_magma_bunker(grid, 30, 4, 81, 38, 10, 85, 0)
	_Kit.place_magma_bunker(grid, 57, 4, 81, 65, 10, 85, 0)

	# 2. Four Soaring Perimeter Watchtowers (Front z = 48..64, Rear z = 14..32, rising to y = 38)
	for tx: int in [6, 75]:
		_Kit.fill_noisy_box(grid, tx, 4, 48, tx + 14, 32, 64, wall_mat, trim_mat, 26, seed_val + tx)
		grid.fill_box(tx + 3, 5, 51, tx + 11, 29, 61, 0)
		grid.fill_box(tx + 4, 4, 48, tx + 10, 11, 64, 0) # Front/back colonnade archway
		grid.fill_box(tx, 4, 52, tx + 14, 11, 60, 0)     # Side colonnade archway
		grid.fill_box(tx + 2, 18, 50, tx + 12, 19, 62, P.MAT_ARMORED_STEEL)
		_Kit.build_steel_truss(grid, tx, 17, 48, tx + 14, 20, 64, P.MAT_STEEL_REBAR, P.MAT_INDUSTRIAL_PIPE)
		# Deep-set arched lights with stepped lintels and a projecting sill.
		for center: int in [tx + 4, tx + 10]:
			grid.fill_box(center - 1, 23, 64, center + 1, 28, 64, P.MAT_GLASS)
			grid.set_voxel(center, 29, 64, P.MAT_GLASS)
			grid.fill_box(center - 2, 22, 65, center + 2, 22, 65, trim_mat)
			for dx: int in range(-2, 3):
				grid.set_voxel(center + dx, 30 - absi(dx), 65, trim_mat)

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
	Landmarks.megacomplex(grid)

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

	# 6. 14..16 Armored-Vault Weak-Point Core Reactors + M10 Tactical Flank Clusters
	_place_megacomplex_tactical_clusters(grid)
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


static func _place_megacomplex_tactical_clusters(grid: VoxelGrid) -> void:
	var P := VoxelPalettes
	# Outer viaduct Speed-Armor blast shields (never sealing any core)
	grid.fill_box(10, 4, 84, 14, 12, 85, P.MAT_SPEED_ARMOR)
	grid.fill_box(81, 4, 84, 85, 12, 85, P.MAT_SPEED_ARMOR)
	# Acoustic Resonance Crystal keystones in viaduct piers & front watchtower flanks
	grid.fill_box(34, 14, 83, 35, 16, 84, P.MAT_RESONANCE_CRYSTAL)
	grid.fill_box(59, 14, 83, 60, 16, 84, P.MAT_RESONANCE_CRYSTAL)
	grid.fill_box(20, 14, 63, 21, 16, 64, P.MAT_RESONANCE_CRYSTAL)
	grid.fill_box(74, 14, 63, 75, 16, 64, P.MAT_RESONANCE_CRYSTAL)
	# M11 Physics Toys: Outer Viaduct Rocket Tanks, Watchtower Cranes & Copper Conduit busbar
	grid.fill_box(27, 4, 84, 28, 6, 85, P.MAT_ROCKET_TANK)
	grid.fill_box(66, 4, 84, 67, 6, 85, P.MAT_ROCKET_TANK)
	grid.fill_box(22, 22, 82, 73, 22, 82, P.MAT_COPPER_CONDUIT)
	grid.fill_box(20, 30, 58, 24, 30, 58, P.MAT_STEEL_REBAR)
	grid.fill_box(24, 22, 58, 24, 29, 58, P.MAT_CRANE_CABLE)
	grid.fill_box(71, 30, 58, 75, 30, 58, P.MAT_STEEL_REBAR)
	grid.fill_box(71, 22, 58, 71, 29, 58, P.MAT_CRANE_CABLE)
	# M15 Detachable Viaduct Relief Passages, Load-Bearing Columns & Spinning Exhaust Rotors
	grid.fill_box(31, 4, 72, 35, 11, 80, 0)
	grid.fill_box(59, 4, 72, 63, 11, 80, 0)
	grid.mark_load_bearing_box(9, 4, 72, 14, 15, 84)
	grid.mark_load_bearing_box(29, 4, 72, 37, 15, 84)
	grid.mark_load_bearing_box(57, 4, 72, 65, 15, 84)
	grid.mark_load_bearing_box(80, 4, 72, 85, 15, 84)
	for tx: int in [6, 75]:
		grid.mark_load_bearing_box(tx, 4, 48, tx + 3, 12, 51)
		grid.mark_load_bearing_box(tx + 11, 4, 48, tx + 14, 12, 51)
		grid.mark_load_bearing_box(tx, 4, 61, tx + 3, 12, 64)
		grid.mark_load_bearing_box(tx + 11, 4, 61, tx + 14, 12, 64)
	grid.set_voxel(20, 16, 62, P.MAT_MACHINERY_ROTOR)
	grid.set_voxel(75, 16, 62, P.MAT_MACHINERY_ROTOR)
	grid.set_voxel(35, 18, 83, P.MAT_MACHINERY_ROTOR)


static func _mark_frostspire_load_bearing_and_rotors(grid: VoxelGrid) -> void:
	var P := VoxelPalettes
	grid.mark_load_bearing_box(8, 4, 58, 13, 15, 70)
	grid.mark_load_bearing_box(29, 4, 58, 37, 15, 70)
	grid.mark_load_bearing_box(57, 4, 58, 65, 15, 70)
	grid.mark_load_bearing_box(81, 4, 58, 86, 15, 70)
	for ox: int in [8, 74]:
		grid.mark_load_bearing_box(ox, 4, 38, ox + 2, 12, 40)
		grid.mark_load_bearing_box(ox + 11, 4, 38, ox + 13, 12, 40)
		grid.mark_load_bearing_box(ox, 4, 50, ox + 2, 12, 52)
		grid.mark_load_bearing_box(ox + 11, 4, 50, ox + 13, 12, 52)
	grid.set_voxel(21, 14, 49, P.MAT_MACHINERY_ROTOR)
	grid.set_voxel(74, 14, 49, P.MAT_MACHINERY_ROTOR)
