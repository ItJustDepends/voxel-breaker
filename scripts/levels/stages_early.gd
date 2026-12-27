class_name StagesEarly
extends RefCounted

const Landmarks := preload("res://scripts/levels/landmarks.gd")
const _Kit := preload("res://scripts/levels/diorama_kit.gd")


# ==============================================================================
# STAGE 0 (Tier 0, 64x48x80): GRAND TIMBER MILL & STONE COMPOUND (6 Cores)
# ==============================================================================
static func build_t0_grand_timber_mill(grid: VoxelGrid, seed_val: int) -> void:
	var P := VoxelPalettes
	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"surface_mat": P.MAT_GRASS_TURF,
		"surface_alt": P.MAT_TOPSOIL,
		"mid_mat": P.MAT_TOPSOIL,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_COBBLE,
		"apron_alt": P.MAT_GRAVEL,
		"foul_mat": P.MAT_HAZARD_CURB,
		"curb_mat": P.MAT_CLIFF_ROCK,
		"road_mat": P.MAT_COBBLE,
		"stream_z0": 48,
		"stream_z1": 51,
		"stream_mat": P.MAT_ICE_SHEET,
		"flank_height": 9,
	})

	# Outer Stone Curtain Wall + Twin Stone Archways (z = 38..46)
	_Kit.build_extruded_arch(grid, 17, 4, 38, 46, 10, 8, 3, 4, P.MAT_STONE_MASONRY, P.MAT_SANDSTONE, seed_val + 10)
	_Kit.build_extruded_arch(grid, 46, 4, 38, 46, 10, 8, 3, 4, P.MAT_STONE_MASONRY, P.MAT_SANDSTONE, seed_val + 11)
	_Kit.build_crenellated_wall(grid, 7, 56, 16, 17, 38, 46, P.MAT_STONE_MASONRY, P.MAT_SANDSTONE, P.MAT_COBBLE, 3, 2, seed_val + 12)
	# Central Gatehouse Bastion bridging both arches
	_Kit.fill_noisy_box(grid, 26, 4, 38, 37, 15, 46, P.MAT_STONE_MASONRY, P.MAT_BRICK_RED, 24, seed_val + 13)
	grid.fill_box(29, 4, 40, 34, 10, 46, 0) # Recessed front archway port
	# Timber portcullis surround and a stone lintel above the mill gate.
	for x: int in [28, 35]:
		grid.fill_box(x, 4, 47, x, 12, 47, P.MAT_TIMBER_DARK)
	grid.fill_box(27, 11, 47, 36, 11, 47, P.MAT_TIMBER_OAK)
	grid.fill_box(29, 12, 47, 34, 12, 47, P.MAT_SANDSTONE)
	for x: int in [29, 31, 33]:
		grid.fill_box(x, 9, 46, x, 10, 46, P.MAT_TIMBER_DARK)
	# Spaced timber scaffolding & fuel barrels under arch piers
	grid.fill_box(11, 4, 44, 12, 11, 46, P.MAT_TIMBER_OAK)
	grid.fill_box(51, 4, 44, 52, 11, 46, P.MAT_TIMBER_OAK)
	_Kit.place_fuel_barrel(grid, 16, 4, 45, P.MAT_FUEL_BARREL)
	_Kit.place_fuel_barrel(grid, 45, 4, 45, P.MAT_FUEL_BARREL)
	# 1 Front Adversarial Magma Turret atop center gatehouse
	_Kit.place_turret_emplacement(grid, 31, 18, 42, P.MAT_ARMORED_STEEL)

	# Left Multi-Story Timber Sawmill (x = 7..25, z = 14..31, y = 4..26)
	_Kit.fill_noisy_box(grid, 7, 4, 14, 25, 9, 31, P.MAT_BRICK_RED, P.MAT_STONE_MASONRY, 25, seed_val + 20)
	_Kit.fill_noisy_box(grid, 8, 10, 15, 24, 19, 30, P.MAT_TIMBER_OAK, P.MAT_TIMBER_DARK, 24, seed_val + 21)
	grid.fill_box(10, 5, 17, 22, 18, 28, 0)
	grid.fill_box(12, 4, 30, 20, 8, 31, 0) # Open colonnade bay so corner piers carry the timber loft
	grid.fill_box(10, 11, 17, 22, 12, 28, P.MAT_TIMBER_DARK) # Mezzanine loft floor
	grid.fill_box(12, 14, 30, 20, 17, 30, P.MAT_GLASS)
	for post: int in [8, 11, 16, 21, 24]:
		grid.fill_box(post, 10, 31, post, 19, 31, P.MAT_TIMBER_DARK)
	grid.fill_box(8, 13, 31, 24, 13, 31, P.MAT_TIMBER_OAK)
	grid.fill_box(8, 19, 31, 24, 19, 31, P.MAT_TIMBER_DARK)
	_Kit.build_gabled_roof(grid, 8, 24, 20, 15, 30, P.MAT_TERRACOTTA_ROOF, P.MAT_TIMBER_OAK, true, P.MAT_GLASS)
	_Kit.place_fuel_barrel(grid, 26, 4, 28, P.MAT_FUEL_BARREL)

	# Right Brick Silo & Armored Watchtower (x = 38..56, z = 14..31)
	_Kit.place_propane_silo(grid, 44, 4, 23, 5, 15, P.MAT_BRICK_RED, P.MAT_BRICK_TAN)
	grid.fill_box(42, 6, 21, 46, 14, 25, 0)
	_Kit.fill_noisy_box(grid, 49, 4, 15, 57, 22, 30, P.MAT_STONE_MASONRY, P.MAT_BRICK_TAN, 24, seed_val + 30)
	grid.fill_box(50, 5, 16, 56, 21, 29, 0)
	_Kit.build_gabled_roof(grid, 49, 57, 23, 15, 30, P.MAT_SLATE_ROOF, P.MAT_STONE_MASONRY, false, 0)

	# Rear Stone Granary Keep (x = 22..41, z = 5..15, y = 4..20)
	_Kit.fill_noisy_box(grid, 22, 4, 5, 41, 18, 15, P.MAT_SANDSTONE, P.MAT_STONE_MASONRY, 26, seed_val + 40)
	grid.fill_box(24, 5, 6, 39, 17, 14, 0)
	# Twin front glass beacon bays so Zone 3 Rear Citadel Cores glow cleanly once front falls
	grid.fill_box(26, 8, 15, 29, 11, 15, P.MAT_GLASS)
	grid.fill_box(34, 8, 15, 37, 11, 15, P.MAT_GLASS)
	_Kit.build_gabled_roof(grid, 22, 41, 19, 5, 15, P.MAT_TERRACOTTA_ROOF, P.MAT_SANDSTONE, true, P.MAT_GLASS)

	Landmarks.mill(grid)

	# Independent mill piers carry the two occupied lofts. Keep the windows,
	# stream and gate open, with two load paths behind each arch.
	for x in [9, 21, 49, 55]:
		for z in [16, 26]:
			grid.fill_box(x, 4, z, x + 1, 14, z + 1, P.MAT_STONE_MASONRY)
			grid.fill_box(x, 15, z, x + 1, 20, z + 1, P.MAT_TIMBER_DARK)
	for x in [10, 22, 39, 51]:
		grid.fill_box(x, 4, 37, x + 2, 16, 39, P.MAT_STONE_MASONRY)
		grid.fill_box(x - 1, 14, 36, x + 3, 15, 39, P.MAT_SANDSTONE)
	# Offset cross walls stop shallow ricochets from gutting all three wings.
	for x in [12, 38]:
		grid.fill_box(x, 4, 32, x + 13, 9, 34, P.MAT_BRICK_RED)
		grid.fill_box(x + 5, 4, 32, x + 8, 7, 34, 0)
		grid.fill_box(x, 10, 32, x + 13, 10, 34, P.MAT_TIMBER_DARK)

	# Crates, pine trees, Fire + Frost Infusers (plinth z = 53..56 <= 57), courtyard Prism
	_Kit.place_crate_stack(grid, 27, 4, 33, 4, seed_val + 50)
	_Kit.build_voxel_tree(grid, 5, 4, 34, 5, true, seed_val + 51)
	_Kit.build_voxel_tree(grid, 58, 4, 34, 5, true, seed_val + 52)
	_Kit.place_infuser(grid, 13, 4, 54, P.MAT_INFUSER_FIRE)
	_Kit.place_infuser(grid, 49, 4, 54, P.MAT_INFUSER_FROST)
	_Kit.place_prism(grid, 31, 4, 30)

	# 6 Weak-Point Cores distributed into 3 progressive demolition zones (M16/23C Siege Pacing):
	# Zone 1 (Front Approach, 2 Cores, z>=36) — grounded reinforced outer-buttress vaults flush with
	# the front curtain wall (z=34..46) with 8-voxel reinforced masonry bulkhead so Core #1 survives >10s!
	grid.fill_box(5, 4, 34, 11, 10, 46, P.MAT_REINFORCED)
	grid.fill_box(52, 4, 34, 58, 10, 46, P.MAT_REINFORCED)
	_Kit.fill_noisy_box(grid, 5, 4, 46, 11, 10, 46, P.MAT_STONE_MASONRY, P.MAT_BRICK_RED, 30, seed_val + 61)
	_Kit.fill_noisy_box(grid, 52, 4, 46, 58, 10, 46, P.MAT_STONE_MASONRY, P.MAT_BRICK_RED, 30, seed_val + 62)
	_Kit.place_core_cluster(grid, 7, 6, 36, P.MAT_CORE_CYAN, P.MAT_REINFORCED, false)         # Z1 Left Buttress Vault
	_Kit.place_core_cluster(grid, 55, 6, 36, P.MAT_CORE_CYAN, P.MAT_REINFORCED, false)        # Z1 Right Buttress Vault
	# Zone 2 (Mid-Compound, 2 Cores) — grounded reinforced vaults surviving early roof collapse
	grid.fill_box(14, 4, 20, 17, 5, 23, P.MAT_REINFORCED)
	grid.fill_box(42, 4, 21, 45, 5, 24, P.MAT_REINFORCED)
	_Kit.place_core_cluster(grid, 15, 6, 21, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)      # Z2 Sawmill Vault
	_Kit.place_core_cluster(grid, 43, 6, 22, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)      # Z2 Brick Silo Vault
	# Zone 3 (Rear Millhouse Citadel, 2 Cores) — elevated reinforced stone plinths & beacons
	grid.fill_box(26, 4, 9, 29, 7, 12, P.MAT_REINFORCED)
	grid.fill_box(34, 4, 9, 37, 7, 12, P.MAT_REINFORCED)
	_Kit.place_core_cluster(grid, 27, 9, 10, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)         # Z3 Citadel West
	_Kit.place_core_cluster(grid, 35, 9, 10, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)      # Z3 Citadel East

	# M15 Load-Bearing Viaduct Piers & Sawmill Corner Columns (barrel blasts trigger cascades!)
	grid.mark_load_bearing_box(12, 4, 40, 13, 12, 46)
	grid.mark_load_bearing_box(22, 4, 38, 25, 12, 46)
	grid.mark_load_bearing_box(38, 4, 38, 41, 12, 46)
	grid.mark_load_bearing_box(50, 4, 40, 51, 12, 46)
	grid.mark_load_bearing_box(7, 4, 29, 11, 10, 31)
	grid.mark_load_bearing_box(21, 4, 29, 25, 10, 31)

	# Called Shot contract target: protruding front Left Viaduct Arch Keystone
	grid.set_called_shot_target(Vector3i(17, 13, 47), "Left Viaduct Arch Keystone")


# ==============================================================================
# STAGE 1 (Tier 0, 64x48x80): FORTIFIED BRICK FOUNDRY (7 Cores)
# ==============================================================================
static func build_t0_fortified_brick_foundry(grid: VoxelGrid, seed_val: int) -> void:
	var P := VoxelPalettes
	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"surface_mat": P.MAT_ASPHALT,
		"surface_alt": P.MAT_CONCRETE,
		"mid_mat": P.MAT_CONCRETE,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_ASPHALT,
		"apron_alt": P.MAT_CONCRETE,
		"foul_mat": P.MAT_HAZARD_CURB,
		"curb_mat": P.MAT_CONCRETE,
		"road_mat": P.MAT_CONCRETE,
		"flank_height": 9,
	})

	# 2 Front Superheated Magma Slag Furnace Bunkers + 2 Magma Turrets
	_Kit.place_magma_bunker(grid, 8, 4, 41, 18, 12, 49, 0)
	_Kit.place_magma_bunker(grid, 45, 4, 41, 55, 12, 49, 0)
	_Kit.place_turret_emplacement(grid, 13, 13, 45, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 50, 13, 45, P.MAT_ARMORED_STEEL)

	# Central Reinforced Casting Hall (x = 21..42, z = 28..44, y = 4..18)
	_Kit.fill_noisy_box(grid, 21, 4, 28, 42, 17, 44, P.MAT_BRICK_RED, P.MAT_REINFORCED, 30, seed_val + 10)
	grid.fill_box(24, 5, 31, 39, 15, 41, 0)
	grid.fill_box(25, 8, 44, 38, 13, 44, P.MAT_GLASS)
	_Kit.build_steel_truss(grid, 20, 4, 27, 43, 18, 45, P.MAT_STEEL_REBAR, P.MAT_INDUSTRIAL_PIPE)
	grid.fill_box(22, 18, 29, 41, 18, 43, P.MAT_GLASS)

	# Dual Towering Brick Smokestacks (x = 8..18 & 45..55, z = 14..26, y = 4..28)
	for sx: int in [8, 45]:
		_Kit.fill_noisy_box(grid, sx, 4, 14, sx + 10, 16, 26, P.MAT_BRICK_RED, P.MAT_BRICK_TAN, 24, seed_val + sx)
		grid.fill_box(sx + 2, 5, 16, sx + 8, 14, 24, 0)
		_Kit.fill_noisy_box(grid, sx + 2, 17, 16, sx + 8, 28, 24, P.MAT_BRICK_RED, P.MAT_CONCRETE, 22, seed_val + sx + 1)
		grid.fill_box(sx + 4, 17, 18, sx + 6, 28, 22, 0)
		# Stagger the chimney heights with double bands and open flues.
		var lip := 36 if sx == 8 else 32
		for y: int in range(28, lip + 1):
			var ring := y == lip or y == 29
			var lining := P.MAT_BRICK_TAN if ring else P.MAT_BRICK_RED
			grid.fill_box(sx + 2, y, 16, sx + 8, y, 24, lining)
			grid.fill_box(sx + 4, y, 18, sx + 6, y, 22, 0)
	# Overhead conductive steel catwalk linking both smokestacks
	_Kit.build_steel_truss(grid, 18, 17, 17, 45, 20, 23, P.MAT_STEEL_REBAR, P.MAT_INDUSTRIAL_PIPE)
	grid.fill_box(18, 18, 20, 45, 18, 20, P.MAT_INDUSTRIAL_PIPE)

	# Rear Heavy Smelter Keep (x = 21..42, z = 5..21, y = 4..24)
	_Kit.fill_noisy_box(grid, 21, 4, 5, 42, 24, 21, P.MAT_REINFORCED, P.MAT_CONCRETE, 32, seed_val + 30)
	grid.fill_box(23, 5, 7, 40, 22, 19, 0)
	grid.fill_box(24, 14, 8, 39, 15, 18, P.MAT_ARMORED_STEEL)
	_Kit.build_gabled_roof(grid, 22, 41, 25, 6, 20, P.MAT_SLATE_ROOF, P.MAT_ARMORED_STEEL, true, P.MAT_GLASS)

	Landmarks.foundry(grid)

	# Fuel barrels, Bumpers, all 3 Infusers (plinth z = 53..56 <= 57)
	_Kit.place_fuel_barrel(grid, 19, 4, 46, P.MAT_FUEL_BARREL)
	_Kit.place_fuel_barrel(grid, 43, 4, 46, P.MAT_FUEL_BARREL)
	# M11 Physics Toys: Rocket Fuel Tanks, Overhead Wrecking Crane & Copper Conduit busbar
	grid.fill_box(20, 4, 47, 21, 6, 48, P.MAT_ROCKET_TANK)
	grid.fill_box(42, 4, 47, 43, 6, 48, P.MAT_ROCKET_TANK)
	grid.fill_box(19, 4, 45, 44, 4, 45, P.MAT_COPPER_CONDUIT)
	grid.fill_box(20, 4, 45, 20, 9, 45, P.MAT_COPPER_CONDUIT)
	grid.fill_box(43, 4, 45, 43, 9, 45, P.MAT_COPPER_CONDUIT)
	grid.fill_box(18, 26, 25, 22, 26, 25, P.MAT_STEEL_REBAR)
	grid.fill_box(22, 19, 25, 22, 25, 25, P.MAT_CRANE_CABLE)
	_Kit.place_bumper(grid, 22, 4, 50, 5)
	_Kit.place_bumper(grid, 41, 4, 50, 5)
	_Kit.place_infuser(grid, 11, 4, 54, P.MAT_INFUSER_FROST)
	_Kit.place_infuser(grid, 31, 4, 54, P.MAT_INFUSER_VOLT)
	_Kit.place_infuser(grid, 51, 4, 54, P.MAT_INFUSER_FIRE)

	# Reinforce furnace vaults & chimney bases against chain-blast insta-kills (Release 27B):
	# Grounded MAT_REINFORCED plinths, inner blast bulkheads (x=16..18 & 45..47) shielding cores
	# from outer Fuel Barrels & Rocket Tanks, and thick front reinforced furnace shields (z=48..49).
	grid.fill_box(16, 4, 41, 18, 11, 48, P.MAT_REINFORCED)
	grid.fill_box(45, 4, 41, 47, 11, 48, P.MAT_REINFORCED)
	for x in [12, 49]:
		grid.fill_box(x - 2, 4, 42, x + 3, 6, 47, P.MAT_REINFORCED)
		grid.fill_box(x - 2, 4, 48, x + 3, 11, 49, P.MAT_REINFORCED)
		grid.fill_box(x - 2, 4, 26, x + 3, 12, 26, P.MAT_STONE_MASONRY)
		grid.fill_box(x - 1, 4, 19, x + 2, 8, 22, P.MAT_REINFORCED)
	grid.fill_box(30, 4, 35, 33, 8, 38, P.MAT_REINFORCED)
	grid.fill_box(31, 8, 44, 32, 13, 44, P.MAT_STEEL_REBAR)
	# 7 Armored-Vault Core Reactors
	_Kit.place_core_cluster(grid, 12, 7, 44, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)        # Front-Left Furnace
	_Kit.place_core_cluster(grid, 49, 7, 44, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true)        # Front-Right Furnace
	_Kit.place_core_cluster(grid, 31, 9, 36, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)  # Casting Hall Core
	_Kit.place_core_cluster(grid, 12, 9, 20, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)     # Left Smokestack
	_Kit.place_core_cluster(grid, 49, 9, 20, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)     # Right Smokestack
	_Kit.place_core_cluster(grid, 31, 9, 13, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)     # Rear Smelter Lower
	_Kit.place_core_cluster(grid, 31, 18, 13, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)    # Rear Smelter Crown

	# M15 Load-Bearing Columns & Recessed Industrial Exhaust Rotors (Casting Hall + Smokestacks)
	grid.mark_load_bearing_box(20, 4, 42, 23, 12, 45)
	grid.mark_load_bearing_box(40, 4, 42, 43, 12, 45)
	grid.mark_load_bearing_box(8, 4, 24, 11, 12, 26)
	grid.mark_load_bearing_box(16, 4, 24, 18, 12, 26)
	grid.mark_load_bearing_box(45, 4, 24, 47, 12, 26)
	grid.mark_load_bearing_box(52, 4, 24, 55, 12, 26)
	grid.set_voxel(21, 12, 42, P.MAT_MACHINERY_ROTOR)
	grid.set_voxel(42, 12, 42, P.MAT_MACHINERY_ROTOR)

	# Called Shot contract target: exposed front Casting Hall Roof Lintel
	grid.set_called_shot_target(Vector3i(31, 18, 45), "Casting Hall Roof Lintel")


# ==============================================================================
# STAGE 2 (Tier 1, 80x48x96): INDUSTRIAL REFINERY COMPLEX (8 Cores)
# ==============================================================================
static func build_t1_industrial_refinery_complex(grid: VoxelGrid, seed_val: int) -> void:
	var P := VoxelPalettes
	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"surface_mat": P.MAT_ASPHALT,
		"surface_alt": P.MAT_CONCRETE,
		"mid_mat": P.MAT_CONCRETE,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_ASPHALT,
		"apron_alt": P.MAT_CONCRETE,
		"foul_mat": P.MAT_HAZARD_CURB,
		"curb_mat": P.MAT_CONCRETE,
		"road_mat": P.MAT_CONCRETE,
		"flank_height": 11,
	})

	# Twin Elevated Steel-Truss Viaducts across mid-yard (z = 50..60)
	_Kit.build_extruded_arch(grid, 19, 4, 50, 59, 12, 9, 4, 4, P.MAT_CONCRETE, P.MAT_ARMORED_STEEL, seed_val + 10)
	_Kit.build_extruded_arch(grid, 60, 4, 50, 59, 12, 9, 4, 4, P.MAT_CONCRETE, P.MAT_ARMORED_STEEL, seed_val + 11)
	_Kit.build_steel_truss(grid, 10, 17, 50, 69, 22, 59, P.MAT_STEEL_REBAR, P.MAT_INDUSTRIAL_PIPE)
	_Kit.place_magma_bunker(grid, 33, 4, 53, 46, 11, 59, 0)

	# 4 Cylindrical Propane Silos + Overhead Conductive Pipe Grid & Nitro Fuses
	_Kit.place_propane_silo(grid, 14, 4, 38, 6, 18, P.MAT_ARMORED_STEEL, P.MAT_PROPANE_SILO)
	_Kit.place_propane_silo(grid, 65, 4, 38, 6, 18, P.MAT_ARMORED_STEEL, P.MAT_PROPANE_SILO)
	_Kit.place_propane_silo(grid, 14, 4, 20, 6, 18, P.MAT_ARMORED_STEEL, P.MAT_PROPANE_SILO)
	_Kit.place_propane_silo(grid, 65, 4, 20, 6, 18, P.MAT_ARMORED_STEEL, P.MAT_PROPANE_SILO)
	# Conductive yellow steel pipe runs linking all 4 silos & Shield Generators
	grid.fill_box(14, 21, 38, 65, 21, 38, P.MAT_INDUSTRIAL_PIPE)
	grid.fill_box(14, 21, 20, 65, 21, 20, P.MAT_INDUSTRIAL_PIPE)
	grid.fill_box(14, 21, 20, 14, 21, 52, P.MAT_INDUSTRIAL_PIPE)
	grid.fill_box(65, 21, 20, 65, 21, 52, P.MAT_INDUSTRIAL_PIPE)
	grid.fill_box(24, 21, 37, 28, 22, 39, P.MAT_NITRO_PIPE)
	grid.fill_box(51, 21, 37, 55, 22, 39, P.MAT_NITRO_PIPE)

	# Glass Control Center (x = 28..51, z = 40..50, y = 4..15)
	_Kit.fill_noisy_box(grid, 28, 4, 40, 51, 14, 50, P.MAT_CONCRETE, P.MAT_BRICK_RED, 22, seed_val + 20)
	grid.fill_box(31, 5, 42, 48, 13, 48, 0)
	grid.fill_box(31, 7, 50, 48, 12, 50, P.MAT_GLASS)
	grid.fill_box(29, 14, 41, 50, 14, 49, P.MAT_GLASS)

	# Control room sunshade, paired supports and steel window mullions.
	grid.fill_box(28, 13, 51, 51, 13, 52, P.MAT_CONCRETE)
	for x: int in [29, 34, 39, 40, 45, 50]:
		grid.fill_box(x, 6, 51, x, 12, 51, P.MAT_STEEL_REBAR)
	# Massive Central Cracking Citadel (x = 25..54, z = 8..34, y = 4..34) + Shield Group 1
	_Kit.fill_noisy_box(grid, 25, 4, 8, 54, 33, 34, P.MAT_REINFORCED, P.MAT_CONCRETE, 30, seed_val + 30)
	grid.fill_box(27, 5, 10, 52, 31, 32, 0)
	grid.fill_box(27, 17, 10, 52, 18, 32, P.MAT_ARMORED_STEEL)
	_Kit.build_steel_truss(grid, 24, 4, 7, 55, 34, 35, P.MAT_STEEL_REBAR, P.MAT_INDUSTRIAL_PIPE)
	_Kit.fill_box_grouped(grid, 28, 19, 34, 51, 30, 34, P.MAT_HOLO_BARRIER, 1, true)
	Landmarks.refinery(grid)

	# 2 Shield Generators (Group 1) perched atop Silo Gantries (connected to conductive pipes!)
	_Kit.place_shield_gen(grid, 14, 22, 38, 1, P.MAT_SHIELD_GEN_A)
	_Kit.place_shield_gen(grid, 65, 22, 38, 1, P.MAT_SHIELD_GEN_A)

	# 3 Adversarial Magma Turrets, Bumpers, Prism, all 3 Infusers (z = 69 <= 72)
	_Kit.place_turret_emplacement(grid, 19, 23, 55, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 60, 23, 55, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 39, 15, 48, P.MAT_ARMORED_STEEL)
	# M10 Tactical Bricks: Flanking Speed-Armor blast shields + acoustic viaduct Resonance nodes
	grid.fill_box(9, 4, 59, 12, 10, 60, P.MAT_SPEED_ARMOR)
	grid.fill_box(67, 4, 59, 70, 10, 60, P.MAT_SPEED_ARMOR)
	grid.fill_box(26, 10, 58, 27, 12, 59, P.MAT_RESONANCE_CRYSTAL)
	grid.fill_box(52, 10, 58, 53, 12, 59, P.MAT_RESONANCE_CRYSTAL)
	# M11 Physics Toys: Viaduct Rocket Tanks, Twin Gantry Cranes & Copper Conduit busbar
	grid.fill_box(27, 18, 54, 28, 20, 55, P.MAT_ROCKET_TANK)
	grid.fill_box(51, 18, 54, 52, 20, 55, P.MAT_ROCKET_TANK)
	grid.fill_box(14, 17, 51, 65, 17, 51, P.MAT_COPPER_CONDUIT)
	grid.fill_box(11, 22, 52, 11, 27, 52, P.MAT_STEEL_REBAR)
	grid.fill_box(11, 27, 52, 15, 27, 52, P.MAT_STEEL_REBAR)
	grid.fill_box(15, 20, 52, 15, 26, 52, P.MAT_CRANE_CABLE)
	grid.fill_box(68, 22, 52, 68, 27, 52, P.MAT_STEEL_REBAR)
	grid.fill_box(64, 27, 52, 68, 27, 52, P.MAT_STEEL_REBAR)
	grid.fill_box(64, 20, 52, 64, 26, 52, P.MAT_CRANE_CABLE)
	_Kit.place_bumper(grid, 25, 4, 63, 5)
	_Kit.place_bumper(grid, 54, 4, 63, 5)
	_Kit.place_prism(grid, 39, 4, 64)
	_Kit.place_infuser(grid, 14, 4, 69, P.MAT_INFUSER_VOLT)
	_Kit.place_infuser(grid, 39, 4, 69, P.MAT_INFUSER_FROST)
	_Kit.place_infuser(grid, 64, 4, 69, P.MAT_INFUSER_FIRE)

	# 8 Armored-Vault Core Reactors
	_Kit.place_core_cluster(grid, 13, 9, 37, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)            # Front-Left Silo
	_Kit.place_core_cluster(grid, 64, 9, 37, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)            # Front-Right Silo
	_Kit.place_core_cluster(grid, 13, 9, 19, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)         # Rear-Left Silo
	_Kit.place_core_cluster(grid, 64, 9, 19, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)         # Rear-Right Silo
	_Kit.place_core_cluster(grid, 39, 8, 45, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)            # Control Center
	_Kit.place_core_cluster(grid, 33, 10, 22, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true, 1, true)  # Cracking Vault Left
	_Kit.place_core_cluster(grid, 45, 10, 22, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true, 1, true)  # Cracking Vault Right
	_Kit.place_core_cluster(grid, 39, 24, 21, P.MAT_CORE_CYAN, P.MAT_REINFORCED, true, 1, true)     # Citadel Crown

	# M15 Load-Bearing Refinery Viaduct Piers & Recessed Exhaust Rotors
	grid.mark_load_bearing_box(9, 4, 50, 13, 13, 59)
	grid.mark_load_bearing_box(25, 4, 50, 29, 13, 59)
	grid.mark_load_bearing_box(50, 4, 50, 54, 13, 59)
	grid.mark_load_bearing_box(66, 4, 50, 70, 13, 59)
	grid.mark_load_bearing_box(28, 4, 48, 31, 12, 50)
	grid.mark_load_bearing_box(48, 4, 48, 51, 12, 50)
	grid.set_voxel(28, 10, 48, P.MAT_MACHINERY_ROTOR)
	grid.set_voxel(51, 10, 48, P.MAT_MACHINERY_ROTOR)

	# Called Shot contract target: exposed front Refinery Gantry Keystone
	grid.set_called_shot_target(Vector3i(39, 22, 59), "Refinery Gantry Keystone")


# ==============================================================================
# STAGE 3 (Tier 1, 80x48x96): ALPINE VIADUCT & QUARRY (9 Cores)
# ==============================================================================
static func build_t1_alpine_viaduct_quarry(grid: VoxelGrid, seed_val: int) -> void:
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
		"road_mat": P.MAT_COBBLE,
		"stream_z0": 58,
		"stream_z1": 64,
		"stream_mat": P.MAT_ICE_SHEET,
		"flank_height": 13,
	})

	# Towering 3-Span Stone Viaduct (z = 46..56, height up to y = 23)
	_Kit.build_extruded_arch(grid, 16, 4, 46, 56, 12, 12, 4, 5, P.MAT_SANDSTONE, P.MAT_STONE_MASONRY, seed_val + 10)
	_Kit.build_extruded_arch(grid, 39, 4, 46, 56, 12, 12, 4, 5, P.MAT_SANDSTONE, P.MAT_STONE_MASONRY, seed_val + 11)
	_Kit.build_extruded_arch(grid, 62, 4, 46, 56, 12, 12, 4, 5, P.MAT_SANDSTONE, P.MAT_STONE_MASONRY, seed_val + 12)
	_Kit.build_crenellated_wall(grid, 6, 73, 22, 23, 54, 56, P.MAT_STONE_MASONRY, P.MAT_SANDSTONE, P.MAT_COBBLE, 3, 2, seed_val + 13)
	_Kit.place_fuel_barrel(grid, 15, 4, 55, P.MAT_FUEL_BARREL)
	_Kit.place_fuel_barrel(grid, 38, 4, 55, P.MAT_FUEL_BARREL)
	_Kit.place_fuel_barrel(grid, 61, 4, 55, P.MAT_FUEL_BARREL)

	# Stepped Quarry Cliffs & Timber Crane Towers flanking Left & Right (z = 16..42)
	for qx: int in [6, 58]:
		_Kit.fill_noisy_box(grid, qx, 4, 16, qx + 15, 16, 42, P.MAT_CLIFF_ROCK, P.MAT_SANDSTONE, 28, seed_val + qx)
		grid.fill_box(qx + 3, 5, 19, qx + 12, 14, 39, 0)
		# Timber Crane Tower rising to y = 32 on top of each cliff
		_Kit.fill_noisy_box(grid, qx + 2, 17, 22, qx + 13, 30, 35, P.MAT_TIMBER_OAK, P.MAT_TIMBER_DARK, 24, seed_val + qx + 5)
		grid.fill_box(qx + 4, 18, 24, qx + 11, 28, 33, 0)
		_Kit.build_gabled_roof(grid, qx + 2, qx + 13, 31, 22, 35, P.MAT_TERRACOTTA_ROOF, P.MAT_TIMBER_OAK, true, P.MAT_GLASS)
		for x: int in [qx + 3, qx + 12]:
			grid.fill_box(x, 17, 36, x, 30, 36, P.MAT_TIMBER_DARK)
		grid.fill_box(qx + 4, 23, 35, qx + 11, 26, 35, P.MAT_GLASS)
		grid.fill_box(qx + 7, 23, 35, qx + 8, 26, 35, P.MAT_TIMBER_DARK)
		# Overhanging oak crane boom toward center quarry
		var boom_x0: int = qx + 13 if qx < 30 else qx - 7
		grid.fill_box(boom_x0, 27, 28, boom_x0 + 8, 28, 29, P.MAT_TIMBER_DARK)

	# Deep Quarry Stronghold (x = 25..54, z = 7..30, y = 4..35)
	_Kit.fill_noisy_box(grid, 25, 4, 7, 54, 33, 30, P.MAT_STONE_MASONRY, P.MAT_REINFORCED, 30, seed_val + 40)
	grid.fill_box(28, 5, 10, 51, 30, 27, 0)
	grid.fill_box(27, 18, 9, 52, 19, 28, P.MAT_ARMORED_STEEL)
	grid.fill_box(28, 20, 29, 51, 29, 30, P.MAT_REGEN_CRYSTAL)
	_Kit.place_magma_bunker(grid, 32, 4, 28, 47, 12, 32, 0)
	_Kit.build_gabled_roof(grid, 26, 53, 34, 8, 29, P.MAT_SLATE_ROOF, P.MAT_SANDSTONE, true, P.MAT_GLASS)

	Landmarks.viaduct(grid)

	# 3 Turrets, Twin Prism Shrines, Bumpers, all 3 Infusers (z = 69 <= 72)
	_Kit.place_turret_emplacement(grid, 16, 24, 51, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 62, 24, 51, P.MAT_ARMORED_STEEL)
	_Kit.place_turret_emplacement(grid, 39, 24, 51, P.MAT_ARMORED_STEEL)
	# M10 Tactical Bricks: Quarry flank Speed-Armor plates + viaduct pier Resonance veins
	grid.fill_box(7, 4, 42, 11, 10, 43, P.MAT_SPEED_ARMOR)
	grid.fill_box(68, 4, 42, 72, 10, 43, P.MAT_SPEED_ARMOR)
	grid.fill_box(23, 9, 55, 24, 11, 56, P.MAT_RESONANCE_CRYSTAL)
	grid.fill_box(54, 9, 55, 55, 11, 56, P.MAT_RESONANCE_CRYSTAL)
	# M11 Physics Toys: Live cables under both Quarry Crane booms + Rocket Tanks & Copper Conduit
	grid.fill_box(26, 19, 28, 26, 26, 28, P.MAT_CRANE_CABLE)
	grid.fill_box(52, 19, 28, 52, 26, 28, P.MAT_CRANE_CABLE)
	grid.fill_box(22, 4, 36, 23, 6, 37, P.MAT_ROCKET_TANK)
	grid.fill_box(56, 4, 36, 57, 6, 37, P.MAT_ROCKET_TANK)
	grid.fill_box(23, 4, 35, 56, 4, 35, P.MAT_COPPER_CONDUIT)
	_Kit.place_prism(grid, 25, 4, 66)
	_Kit.place_prism(grid, 53, 4, 66)
	_Kit.place_bumper(grid, 32, 4, 65, 5)
	_Kit.place_bumper(grid, 47, 4, 65, 5)
	_Kit.place_infuser(grid, 13, 4, 69, P.MAT_INFUSER_FIRE)
	_Kit.place_infuser(grid, 39, 4, 69, P.MAT_INFUSER_FROST)
	_Kit.place_infuser(grid, 65, 4, 69, P.MAT_INFUSER_VOLT)

	# 9 Armored-Vault Core Reactors
	_Kit.place_core_cluster(grid, 15, 17, 50, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)     # Left Viaduct
	_Kit.place_core_cluster(grid, 38, 17, 50, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)     # Center Viaduct
	_Kit.place_core_cluster(grid, 61, 17, 50, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)     # Right Viaduct
	_Kit.place_core_cluster(grid, 13, 9, 28, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)   # Left Quarry Base
	_Kit.place_core_cluster(grid, 65, 9, 28, P.MAT_CORE_MAGENTA, P.MAT_ARMORED_STEEL, true)   # Right Quarry Base
	_Kit.place_core_cluster(grid, 13, 22, 28, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)     # Left Crane Loft
	_Kit.place_core_cluster(grid, 65, 22, 28, P.MAT_CORE_CYAN, P.MAT_ARMORED_STEEL, true)     # Right Crane Loft
	_Kit.place_core_cluster(grid, 39, 10, 18, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)     # Stronghold Lower
	_Kit.place_core_cluster(grid, 39, 24, 18, P.MAT_CORE_MAGENTA, P.MAT_REINFORCED, true)     # Stronghold Crown

	# M15 Load-Bearing Alpine Viaduct Piers & Recessed Quarry Ventilation Rotors
	grid.mark_load_bearing_box(6, 4, 46, 10, 16, 56)
	grid.mark_load_bearing_box(22, 4, 46, 28, 16, 56)
	grid.mark_load_bearing_box(45, 4, 46, 51, 16, 56)
	grid.mark_load_bearing_box(68, 4, 46, 73, 16, 56)
	grid.set_voxel(21, 12, 40, P.MAT_MACHINERY_ROTOR)
	grid.set_voxel(58, 12, 40, P.MAT_MACHINERY_ROTOR)

	# Called Shot contract target: protruding front Center Viaduct Arch Keystone
	grid.set_called_shot_target(Vector3i(39, 17, 57), "Center Viaduct Arch Keystone")
