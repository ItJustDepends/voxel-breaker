class_name ProceduralStageBuilder
extends RefCounted

# Deterministic Seeded Procedural Stage Generator & Daily Challenge Builder.
# Uses strictly a local RandomNumberGenerator (zero global RNG calls) so identical
# (seed_val, tier, biome_id) tuples produce a byte-identical VoxelGrid across runs.

const _Kit := preload("res://scripts/levels/diorama_kit.gd")

const LAYOUT_NAMES: Array[String] = [
	"Twin-Keep Viaduct",
	"Stepped Foundry",
	"Cantilever Citadel",
	"Courtyard Bastion",
]

const LAYOUT_SUBTITLES: Array[String] = [
	"Blast the viaduct piers to topple twin keeps & shatter %d Cores",
	"Quench Magma Furnaces, arc Voltage down steel trusses & break %d Cores",
	"Collapse cantilevered sky-bridges & freeze Regen Obelisks — Break %d Cores",
	"Unlock the Bastion Vault Gate, ride courtyard Bumpers & break %d Cores",
]

const ROMAN_TIERS: Array[String] = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]


static func _normalize_seed(seed_val: int) -> int:
	var s: int = abs(seed_val) & 0x7FFFFFFF
	return s if s != 0 else 1337


static func _target_core_count(tier: int) -> int:
	match clampi(tier, 0, 3):
		0:
			return 6
		1:
			return 8
		2:
			return 10
		_:
			return 14


static func _roman_mk(mat_tier: int) -> String:
	if mat_tier <= 1:
		return ""
	var idx: int = mat_tier - 1
	if idx < ROMAN_TIERS.size():
		return " Mk.%s" % ROMAN_TIERS[idx]
	return " Mk.%d" % mat_tier


static func compute_daily_seed_utc(utc_date_str: String = "") -> Dictionary:
	var date_utc: String = utc_date_str.strip_edges()
	if date_utc.is_empty():
		date_utc = Time.get_date_string_from_system(true)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(("VOXEL_SLUGGER_DAILY_V1:" + date_utc).to_utf8_buffer())
	var digest: PackedByteArray = ctx.finish()

	var raw_seed: int = (
		(int(digest[0]) << 24)
		| (int(digest[1]) << 16)
		| (int(digest[2]) << 8)
		| int(digest[3])
	) & 0x7FFFFFFF
	if raw_seed < 1000:
		raw_seed += 100003
	var biome_id: int = int(digest[4]) % 5
	var tier: int = 1 + (int(digest[5]) % 2)
	var leaderboard_name: String = "DAILY_" + date_utc.replace("-", "_")
	return {
		"date_utc": date_utc,
		"seed": raw_seed,
		"tier": tier,
		"biome_id": biome_id,
		"leaderboard_name": leaderboard_name,
	}


static func compute_grid_hash(grid: VoxelGrid) -> String:
	if grid == null:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var dims := PackedInt32Array([grid.width, grid.height, grid.depth])
	ctx.update(dims.to_byte_array())
	if not grid.materials.is_empty():
		ctx.update(grid.materials)
	if not grid.hp.is_empty():
		ctx.update(grid.hp)
	if not grid.flags.is_empty():
		ctx.update(grid.flags)
	return ctx.finish().hex_encode()


static func preview_procedural_metadata(
	seed_val: int,
	tier: int,
	biome_id: int,
	stage_num: int = 0,
	material_tier: int = 1
) -> VoxelTypes.StageMetadata:
	var clamped_tier: int = clampi(tier, 0, 3)
	var clamped_biome: int = clampi(biome_id, 0, 4)
	var norm_seed: int = _normalize_seed(seed_val)
	var rng := RandomNumberGenerator.new()
	rng.seed = norm_seed
	var layout_idx: int = rng.randi_range(0, LAYOUT_NAMES.size() - 1)
	var theme: Dictionary = _biome_theme(clamped_biome)
	var core_cnt: int = _target_core_count(clamped_tier)
	var mk: String = _roman_mk(maxi(1, material_tier))
	var title: String = "%s %s%s" % [String(theme["prefix"]), LAYOUT_NAMES[layout_idx], mk]
	var subtitle: String = LAYOUT_SUBTITLES[layout_idx] % core_cnt
	return VoxelTypes.StageMetadata.new(
		title,
		subtitle,
		clamped_biome,
		core_cnt,
		norm_seed,
		clamped_tier,
		maxi(1, material_tier),
		maxi(0, stage_num) + 1
	)


static func build_procedural_stage(
	grid: VoxelGrid,
	seed_val: int,
	tier: int,
	biome_id: int,
	stage_num: int = 0,
	material_tier: int = 1
) -> VoxelTypes.StageMetadata:
	var clamped_tier: int = clampi(tier, 0, 3)
	var clamped_biome: int = clampi(biome_id, 0, 4)
	var norm_seed: int = _normalize_seed(seed_val)
	var mat_tier: int = maxi(1, material_tier)
	var s_num: int = maxi(0, stage_num)

	VoxelPalettes.ensure_initialized()
	grid.set_plot_tier(clamped_tier)
	grid.clear()
	grid.begin_bulk_edit()

	var rng := RandomNumberGenerator.new()
	rng.seed = norm_seed
	var layout_idx: int = rng.randi_range(0, LAYOUT_NAMES.size() - 1)
	var theme: Dictionary = _biome_theme(clamped_biome)
	var foul_z: int = _Kit.compute_foul_line_z_cell(grid)
	var crust_max_z: int = maxi(12, foul_z - 4)

	_build_terrain_for_seed(grid, theme, rng, layout_idx, norm_seed, foul_z, crust_max_z)

	var cores_placed: Array[Vector3i] = []
	var called_shot: Dictionary = {}
	match layout_idx:
		0:
			called_shot = _build_layout_twin_viaduct(grid, theme, rng, clamped_tier, crust_max_z, norm_seed, cores_placed)
		1:
			called_shot = _build_layout_stepped_foundry(grid, theme, rng, clamped_tier, crust_max_z, norm_seed, cores_placed)
		2:
			called_shot = _build_layout_cantilever_citadel(grid, theme, rng, clamped_tier, crust_max_z, norm_seed, cores_placed)
		_:
			called_shot = _build_layout_courtyard_bastion(grid, theme, rng, clamped_tier, crust_max_z, norm_seed, cores_placed)

	_place_tactical_m10_clusters(grid, clamped_tier, crust_max_z)
	_place_m11_demo_toys(grid, clamped_tier, crust_max_z)
	_place_forecourt_kit(grid, theme, rng, clamped_tier, crust_max_z, norm_seed)
	_tag_called_shot_safe(
		grid,
		called_shot.get("cell", Vector3i(grid.width / 2, 12, crust_max_z - 12)),
		String(called_shot.get("label", "STRUCTURAL KEYSTONE")),
		crust_max_z
	)

	_Kit.apply_material_tier_scaling(grid, s_num, mat_tier)
	grid.end_bulk_edit()

	var core_cnt: int = grid.total_cores
	var mk: String = _roman_mk(mat_tier)
	var title: String = "%s %s%s" % [String(theme["prefix"]), LAYOUT_NAMES[layout_idx], mk]
	var subtitle: String = LAYOUT_SUBTITLES[layout_idx] % core_cnt
	return VoxelTypes.StageMetadata.new(
		title,
		subtitle,
		clamped_biome,
		core_cnt,
		norm_seed,
		clamped_tier,
		mat_tier,
		s_num + 1
	)


static func _biome_theme(biome_id: int) -> Dictionary:
	match biome_id:
		VoxelTypes.BiomeId.INDUSTRIAL_DEPOT:
			return {
				"prefix": "Ironworks",
				"surface_mat": VoxelPalettes.MAT_ASPHALT,
				"surface_alt": VoxelPalettes.MAT_CONCRETE,
				"mid_mat": VoxelPalettes.MAT_CONCRETE,
				"sub_mat": VoxelPalettes.MAT_GRAVEL,
				"apron_mat": VoxelPalettes.MAT_CONCRETE,
				"apron_alt": VoxelPalettes.MAT_ASPHALT,
				"foul_mat": VoxelPalettes.MAT_HAZARD_CURB,
				"curb_mat": VoxelPalettes.MAT_CONCRETE,
				"road_mat": VoxelPalettes.MAT_ASPHALT,
				"stream_mat": VoxelPalettes.MAT_CHARRED_SOOT,
				"wall_a": VoxelPalettes.MAT_BRICK_RED,
				"wall_b": VoxelPalettes.MAT_CONCRETE,
				"trim": VoxelPalettes.MAT_STEEL_REBAR,
				"roof": VoxelPalettes.MAT_SLATE_ROOF,
				"timber": VoxelPalettes.MAT_TIMBER_DARK,
				"vault": VoxelPalettes.MAT_ARMORED_STEEL,
				"core_a": VoxelPalettes.MAT_CORE_CYAN,
				"core_b": VoxelPalettes.MAT_CORE_MAGENTA,
				"use_pine": true,
			}
		VoxelTypes.BiomeId.NORDIC_FROSTSPIRE:
			return {
				"prefix": "Frostspire",
				"surface_mat": VoxelPalettes.MAT_SNOWPACK,
				"surface_alt": VoxelPalettes.MAT_PERMAFROST,
				"mid_mat": VoxelPalettes.MAT_PERMAFROST,
				"sub_mat": VoxelPalettes.MAT_CLIFF_ROCK,
				"apron_mat": VoxelPalettes.MAT_PERMAFROST,
				"apron_alt": VoxelPalettes.MAT_COBBLE,
				"foul_mat": VoxelPalettes.MAT_ICE_ARMOR,
				"curb_mat": VoxelPalettes.MAT_CLIFF_ROCK,
				"road_mat": VoxelPalettes.MAT_COBBLE,
				"stream_mat": VoxelPalettes.MAT_ICE_SHEET,
				"wall_a": VoxelPalettes.MAT_STONE_MASONRY,
				"wall_b": VoxelPalettes.MAT_ICE_ARMOR,
				"trim": VoxelPalettes.MAT_ICE_ARMOR,
				"roof": VoxelPalettes.MAT_SLATE_ROOF,
				"timber": VoxelPalettes.MAT_TIMBER_DARK,
				"vault": VoxelPalettes.MAT_ICE_ARMOR,
				"core_a": VoxelPalettes.MAT_CORE_CYAN,
				"core_b": VoxelPalettes.MAT_CORE_MAGENTA,
				"use_pine": true,
			}
		VoxelTypes.BiomeId.CLOCKWORK_GORGE:
			return {
				"prefix": "Clockwork",
				"surface_mat": VoxelPalettes.MAT_SANDSTONE,
				"surface_alt": VoxelPalettes.MAT_GRAVEL,
				"mid_mat": VoxelPalettes.MAT_CLIFF_ROCK,
				"sub_mat": VoxelPalettes.MAT_GRAVEL,
				"apron_mat": VoxelPalettes.MAT_COBBLE,
				"apron_alt": VoxelPalettes.MAT_SANDSTONE,
				"foul_mat": VoxelPalettes.MAT_HAZARD_CURB,
				"curb_mat": VoxelPalettes.MAT_SANDSTONE,
				"road_mat": VoxelPalettes.MAT_COBBLE,
				"stream_mat": VoxelPalettes.MAT_ICE_SHEET,
				"wall_a": VoxelPalettes.MAT_BRICK_TAN,
				"wall_b": VoxelPalettes.MAT_SANDSTONE,
				"trim": VoxelPalettes.MAT_STEEL_REBAR,
				"roof": VoxelPalettes.MAT_TERRACOTTA_ROOF,
				"timber": VoxelPalettes.MAT_TIMBER_OAK,
				"vault": VoxelPalettes.MAT_REINFORCED,
				"core_a": VoxelPalettes.MAT_CORE_MAGENTA,
				"core_b": VoxelPalettes.MAT_CORE_CYAN,
				"use_pine": false,
			}
		VoxelTypes.BiomeId.SUNSET_FORTRESS:
			return {
				"prefix": "Obsidian",
				"surface_mat": VoxelPalettes.MAT_COBBLE,
				"surface_alt": VoxelPalettes.MAT_TOPSOIL,
				"mid_mat": VoxelPalettes.MAT_CLIFF_ROCK,
				"sub_mat": VoxelPalettes.MAT_GRAVEL,
				"apron_mat": VoxelPalettes.MAT_COBBLE,
				"apron_alt": VoxelPalettes.MAT_GRAVEL,
				"foul_mat": VoxelPalettes.MAT_HAZARD_CURB,
				"curb_mat": VoxelPalettes.MAT_CLIFF_ROCK,
				"road_mat": VoxelPalettes.MAT_COBBLE,
				"stream_mat": VoxelPalettes.MAT_CHARRED_SOOT,
				"wall_a": VoxelPalettes.MAT_STONE_MASONRY,
				"wall_b": VoxelPalettes.MAT_SLATE_ROOF,
				"trim": VoxelPalettes.MAT_REINFORCED,
				"roof": VoxelPalettes.MAT_SLATE_ROOF,
				"timber": VoxelPalettes.MAT_TIMBER_DARK,
				"vault": VoxelPalettes.MAT_REINFORCED,
				"core_a": VoxelPalettes.MAT_CORE_MAGENTA,
				"core_b": VoxelPalettes.MAT_CORE_CYAN,
				"use_pine": true,
			}
		_:
			return {
				"prefix": "Sunlit",
				"surface_mat": VoxelPalettes.MAT_GRASS_TURF,
				"surface_alt": VoxelPalettes.MAT_TOPSOIL,
				"mid_mat": VoxelPalettes.MAT_TOPSOIL,
				"sub_mat": VoxelPalettes.MAT_GRAVEL,
				"apron_mat": VoxelPalettes.MAT_COBBLE,
				"apron_alt": VoxelPalettes.MAT_GRAVEL,
				"foul_mat": VoxelPalettes.MAT_HAZARD_CURB,
				"curb_mat": VoxelPalettes.MAT_CLIFF_ROCK,
				"road_mat": VoxelPalettes.MAT_COBBLE,
				"stream_mat": VoxelPalettes.MAT_ICE_SHEET,
				"wall_a": VoxelPalettes.MAT_STONE_MASONRY,
				"wall_b": VoxelPalettes.MAT_SANDSTONE,
				"trim": VoxelPalettes.MAT_PLASTER,
				"roof": VoxelPalettes.MAT_TERRACOTTA_ROOF,
				"timber": VoxelPalettes.MAT_TIMBER_OAK,
				"vault": VoxelPalettes.MAT_ARMORED_STEEL,
				"core_a": VoxelPalettes.MAT_CORE_MAGENTA,
				"core_b": VoxelPalettes.MAT_CORE_CYAN,
				"use_pine": false,
			}


static func _build_terrain_for_seed(
	grid: VoxelGrid,
	theme: Dictionary,
	rng: RandomNumberGenerator,
	layout_idx: int,
	seed_val: int,
	foul_z: int,
	crust_max_z: int
) -> void:
	var has_stream: bool = (layout_idx == 2) or (rng.randi_range(0, 2) == 0)
	var stream_z0: int = -1
	var stream_z1: int = -1
	if has_stream:
		stream_z0 = int(crust_max_z * 0.68)
		stream_z1 = mini(crust_max_z - 5, stream_z0 + rng.randi_range(3, 5))
	var profile: Dictionary = {
		"seed": seed_val,
		"foul_z_cell": foul_z,
		"surface_mat": theme["surface_mat"],
		"surface_alt": theme["surface_alt"],
		"mid_mat": theme["mid_mat"],
		"sub_mat": theme["sub_mat"],
		"apron_mat": theme["apron_mat"],
		"apron_alt": theme["apron_alt"],
		"foul_mat": theme["foul_mat"],
		"curb_mat": theme["curb_mat"],
		"road_mat": theme["road_mat"] if rng.randi_range(0, 1) == 0 else 0,
		"stream_z0": stream_z0,
		"stream_z1": stream_z1,
		"stream_mat": theme["stream_mat"],
		"flank_height": rng.randi_range(6, 10),
	}
	_Kit.build_terrain_bed(grid, profile)


# Layout 0: Twin-Keep Viaduct — Multi-span stone viaduct + twin rear gabled keeps + timber gantries
static func _build_layout_twin_viaduct(
	grid: VoxelGrid,
	theme: Dictionary,
	rng: RandomNumberGenerator,
	tier: int,
	crust_max_z: int,
	seed_val: int,
	cores: Array[Vector3i]
) -> Dictionary:
	var w: int = grid.width
	var cx: int = w / 2
	var wall_a: int = int(theme["wall_a"])
	var wall_b: int = int(theme["wall_b"])
	var trim: int = int(theme["trim"])
	var roof: int = int(theme["roof"])
	var timber: int = int(theme["timber"])
	var vault: int = int(theme["vault"])
	var core_a: int = int(theme["core_a"])
	var core_b: int = int(theme["core_b"])

	var z_viad: int = int(crust_max_z * 0.50) + rng.randi_range(-2, 2)
	var arch_h: int = rng.randi_range(8, 10)
	var span_w: int = 10 if tier == 0 else 12
	var viad_top: int = 4 + arch_h + 3

	# 3-span viaduct across mid-field
	_Kit.build_extruded_arch(grid, cx, 4, z_viad, z_viad + 4, span_w, arch_h, 2, 3, wall_a, trim, seed_val + 10)
	var side_dx: int = span_w + 4
	_Kit.build_extruded_arch(grid, cx - side_dx, 4, z_viad, z_viad + 4, span_w - 2, arch_h - 1, 2, 3, wall_a, trim, seed_val + 20)
	_Kit.build_extruded_arch(grid, cx + side_dx, 4, z_viad, z_viad + 4, span_w - 2, arch_h - 1, 2, 3, wall_a, trim, seed_val + 30)

	# Timber walkway & explosive kegs right beside arch piers for Teardown collapses
	var deck_x0: int = maxi(5, cx - side_dx - span_w / 2 - 2)
	var deck_x1: int = mini(w - 6, cx + side_dx + span_w / 2 + 2)
	grid.fill_box(deck_x0, viad_top + 1, z_viad, deck_x1, viad_top + 1, z_viad + 4, timber)
	_Kit.place_fuel_barrel(grid, cx - span_w / 2 - 4, 4, z_viad + 5)
	_Kit.place_fuel_barrel(grid, cx + span_w / 2 + 3, 4, z_viad + 5)

	# Twin rear keeps with gabled roofs
	var z_keep: int = maxi(8, int(crust_max_z * 0.20))
	var keep_dx: int = maxi(14, w / 4)
	var keep_h: int = 16 + tier * 2
	for side: int in [-1, 1]:
		var kx: int = clampi(cx + side * keep_dx, 10, w - 11)
		_Kit.fill_noisy_box(grid, kx - 5, 4, z_keep, kx + 5, 4 + keep_h, z_keep + 9, wall_a, wall_b, 20, seed_val + side * 7)
		grid.fill_box(kx - 3, 5, z_keep + 2, kx + 3, 4 + keep_h - 2, z_keep + 7, 0)
		grid.fill_box(kx - 4, 4 + keep_h / 2, z_keep + 1, kx + 4, 4 + keep_h / 2, z_keep + 8, timber)
		_Kit.build_gabled_roof(grid, kx - 5, kx + 5, 5 + keep_h, z_keep, z_keep + 9, roof, wall_b, true, VoxelPalettes.MAT_GLASS)
		# 2 cores per keep (ground floor + upper floor)
		_place_core_checked(grid, cores, kx - 1, 6, z_keep + 4, core_a, vault, true)
		_place_core_checked(grid, cores, kx - 1, 6 + keep_h / 2, z_keep + 4, core_b, vault, true)

	# 2 cores on viaduct flanks (total 6 for Tier 0)
	_place_core_checked(grid, cores, cx - side_dx, viad_top + 3, z_viad + 1, core_a, vault, true)
	_place_core_checked(grid, cores, cx + side_dx, viad_top + 3, z_viad + 1, core_a, vault, true)

	# Optional Shield Gen A protecting a central viaduct turret/core bonus on Tier 1+
	_place_turret_clear(grid, cx, viad_top + 2, z_viad + 2, vault)
	if tier >= 1:
		var annex_z: int = mini(crust_max_z - 12, z_viad + 11)
		for side: int in [-1, 1]:
			var ax: int = clampi(cx + side * (w / 3), 8, w - 9)
			_Kit.fill_noisy_box(grid, ax - 3, 4, annex_z - 2, ax + 3, 11, annex_z + 3, timber, wall_b, 25, seed_val + 60 + side)
			_place_core_checked(grid, cores, ax - 1, 6, annex_z, core_b, vault, true)
			_Kit.place_fuel_barrel(grid, ax + side * 4, 4, annex_z + 1)
		_place_turret_clear(grid, cx - keep_dx, 4 + keep_h + 1, z_keep + 9, vault)
		_place_turret_clear(grid, cx + keep_dx, 4 + keep_h + 1, z_keep + 9, vault)
	if tier >= 2:
		# Central rear skybridge connecting twin keeps + 2 elevated cores
		var sb_y: int = 4 + keep_h - 4
		_Kit.build_steel_truss(grid, cx - keep_dx + 5, sb_y, z_keep + 2, cx + keep_dx - 5, sb_y + 4, z_keep + 7)
		_place_core_checked(grid, cores, cx - 7, sb_y + 2, z_keep + 4, core_a, vault, true)
		_place_core_checked(grid, cores, cx + 6, sb_y + 2, z_keep + 4, core_a, vault, true)
	if tier >= 3:
		# 4 extra colossal outer watchtowers & deep central sanctum (total 14)
		var outer_z: int = z_viad - 12
		for side: int in [-1, 1]:
			var ox: int = clampi(cx + side * (w / 2 - 10), 8, w - 9)
			_Kit.build_crenellated_wall(grid, ox - 3, ox + 3, 4, 16, outer_z - 3, outer_z + 3, wall_a, trim, wall_b, 2, 1, seed_val + 90 + side)
			_place_core_checked(grid, cores, ox - 1, 7, outer_z - 1, core_b, vault, true)
			_place_core_checked(grid, cores, ox - 1, 14, outer_z - 1, core_a, vault, true)
		_place_turret_clear(grid, cx, 4 + keep_h + 2, z_keep + 7, vault)

	return {
		"cell": Vector3i(cx, 4 + arch_h + 1, z_viad + 5),
		"label": "VIADUCT KEYSTONE",
	}


# Layout 1: Stepped Foundry — Steel-truss casting hall + twin smokestacks + Magma bunkers + silos
static func _build_layout_stepped_foundry(
	grid: VoxelGrid,
	theme: Dictionary,
	rng: RandomNumberGenerator,
	tier: int,
	crust_max_z: int,
	seed_val: int,
	cores: Array[Vector3i]
) -> Dictionary:
	var w: int = grid.width
	var cx: int = w / 2
	var wall_a: int = int(theme["wall_a"])
	var wall_b: int = int(theme["wall_b"])
	var trim: int = int(theme["trim"])
	var vault: int = int(theme["vault"])
	var core_a: int = int(theme["core_a"])
	var core_b: int = int(theme["core_b"])

	var z_hall: int = int(crust_max_z * 0.44) + rng.randi_range(-2, 2)
	var hall_hw: int = 12 + tier * 3
	var hall_h: int = 14 + tier * 2

	# Central steel-truss casting hall with masonry lower apron
	_Kit.fill_noisy_box(grid, cx - hall_hw, 4, z_hall - 5, cx + hall_hw, 9, z_hall + 5, wall_a, wall_b, 22, seed_val + 11)
	grid.fill_box(cx - hall_hw + 2, 5, z_hall - 3, cx + hall_hw - 2, 9, z_hall + 5, 0)
	_Kit.build_steel_truss(grid, cx - hall_hw, 10, z_hall - 5, cx + hall_hw, 10 + hall_h - 6, z_hall + 5)
	grid.fill_box(cx - hall_hw, 10 + hall_h - 6, z_hall - 5, cx + hall_hw, 10 + hall_h - 5, z_hall + 5, trim)

	# 2 cores inside the central casting hall
	_place_core_checked(grid, cores, cx - hall_hw / 2, 6, z_hall, core_a, vault, true)
	_place_core_checked(grid, cores, cx + hall_hw / 2 - 1, 6, z_hall, core_a, vault, true)

	# Twin rear smokestacks linked by overhead conductive industrial pipes
	var z_stack: int = maxi(8, int(crust_max_z * 0.18))
	var stack_dx: int = maxi(14, hall_hw + 2)
	var stack_h: int = mini(grid.height - 9, 22 + tier * 4)
	for side: int in [-1, 1]:
		var sx: int = clampi(cx + side * stack_dx, 9, w - 10)
		_Kit.fill_noisy_box(grid, sx - 4, 4, z_stack - 4, sx + 4, 13, z_stack + 4, wall_a, wall_b, 18, seed_val + 25 + side)
		_Kit.fill_noisy_box(grid, sx - 2, 14, z_stack - 2, sx + 2, 4 + stack_h, z_stack + 2, wall_a, trim, 15, seed_val + 35 + side)
		grid.fill_box(sx - 1, 14, z_stack - 1, sx + 1, 4 + stack_h, z_stack + 1, 0)
		_place_core_checked(grid, cores, sx - 1, 6, z_stack - 1, core_b, vault, true)
		# Conductive pipe bridge to central casting hall + propane silo underneath
		grid.fill_box(mini(sx, cx), 12, z_stack + 3, maxi(sx, cx), 13, z_stack + 4, VoxelPalettes.MAT_INDUSTRIAL_PIPE)
		_Kit.place_propane_silo(grid, sx, 4, z_hall + 7, 2, 7)

	# Twin front Magma Slag bunkers (rewarding Frost Thermal Shock!) + 2 upper foundry cores
	var z_front: int = mini(crust_max_z - 10, z_hall + 12)
	var bunk_dx: int = maxi(10, hall_hw - 3)
	for side: int in [-1, 1]:
		var bx: int = clampi(cx + side * bunk_dx, 8, w - 9)
		_Kit.place_magma_bunker(grid, bx - 3, 4, z_front - 2, bx + 3, 9, z_front + 2)
		_place_core_checked(grid, cores, cx + side * 6 - 1, 10 + hall_h - 4, z_hall, core_b, vault, true)

	_place_turret_clear(grid, cx, 10 + hall_h - 4, z_hall + 4, vault)
	if tier >= 1:
		for side: int in [-1, 1]:
			var fx: int = clampi(cx + side * (w / 2 - 9), 8, w - 9)
			_Kit.build_steel_truss(grid, fx - 3, 4, z_front - 3, fx + 3, 10, z_front + 2)
			_place_core_checked(grid, cores, fx - 1, 6, z_front - 1, core_a, vault, true)
			_place_turret_clear(grid, fx, 11, z_front, vault)
	if tier >= 2:
		for side: int in [-1, 1]:
			var sx: int = clampi(cx + side * stack_dx, 9, w - 10)
			_place_core_checked(grid, cores, sx - 1, 16, z_stack - 1, core_a, vault, true)
		grid.fill_box(cx - stack_dx, 15, z_stack, cx + stack_dx, 15, z_stack + 1, VoxelPalettes.MAT_NITRO_PIPE)
	if tier >= 3:
		# Deep turbine hall behind center + elevated crane pods (total 14)
		_Kit.build_steel_truss(grid, cx - 10, 4, z_stack - 2, cx + 10, 18, z_stack + 5)
		_place_core_checked(grid, cores, cx - 6, 6, z_stack + 1, core_b, vault, true)
		_place_core_checked(grid, cores, cx + 5, 6, z_stack + 1, core_b, vault, true)
		_place_core_checked(grid, cores, cx - 6, 13, z_stack + 1, core_a, vault, true)
		_place_core_checked(grid, cores, cx + 5, 13, z_stack + 1, core_a, vault, true)
		_place_turret_clear(grid, cx, 19, z_stack + 4, vault)

	var lintel_y: int = 10 + hall_h - 5
	grid.fill_box(cx - 2, lintel_y, z_hall + 6, cx + 2, lintel_y + 1, z_hall + 6, trim)
	return {
		"cell": Vector3i(cx, lintel_y, z_hall + 6),
		"label": "FOUNDRY LINTEL",
	}


# Layout 2: Cantilever Citadel — Towering central spire + pillar-supported wing sky-bridges + Regen Obelisks
static func _build_layout_cantilever_citadel(
	grid: VoxelGrid,
	theme: Dictionary,
	rng: RandomNumberGenerator,
	tier: int,
	crust_max_z: int,
	seed_val: int,
	cores: Array[Vector3i]
) -> Dictionary:
	var w: int = grid.width
	var cx: int = w / 2
	var wall_a: int = int(theme["wall_a"])
	var wall_b: int = int(theme["wall_b"])
	var trim: int = int(theme["trim"])
	var roof: int = int(theme["roof"])
	var vault: int = int(theme["vault"])
	var core_a: int = int(theme["core_a"])
	var core_b: int = int(theme["core_b"])

	var z_spire: int = maxi(10, int(crust_max_z * 0.24))
	var spire_hw: int = 7 + tier
	var spire_h: int = mini(grid.height - 10, 22 + tier * 5)

	# Towering central citadel spire
	_Kit.fill_noisy_box(grid, cx - spire_hw, 4, z_spire - 5, cx + spire_hw, 4 + spire_h, z_spire + 5, wall_a, wall_b, 20, seed_val + 13)
	grid.fill_box(cx - spire_hw + 2, 5, z_spire - 3, cx + spire_hw - 2, 4 + spire_h - 3, z_spire + 3, 0)
	_Kit.build_gabled_roof(grid, cx - spire_hw, cx + spire_hw, 5 + spire_h, z_spire - 5, z_spire + 5, roof, trim, false, VoxelPalettes.MAT_GLASS)
	# 2 cores inside central spire (lower & upper chambers)
	_place_core_checked(grid, cores, cx - 1, 6, z_spire, core_a, vault, true)
	_place_core_checked(grid, cores, cx - 1, 6 + spire_h / 2, z_spire, core_b, vault, true)

	# Forward cantilevered prow jutting out over the ravine
	var prow_y: int = 12 + rng.randi_range(0, 2)
	var prow_z1: int = mini(crust_max_z - 12, int(crust_max_z * 0.62))
	_Kit.build_steel_truss(grid, cx - 4, prow_y, z_spire + 5, cx + 4, prow_y + 3, prow_z1)
	grid.fill_box(cx - 4, prow_y + 3, z_spire + 5, cx + 4, prow_y + 3, prow_z1, wall_a)
	# Thin support pier + explosive barrel at base so blasting collapses the prow!
	grid.fill_box(cx - 1, 4, prow_z1 - 4, cx + 1, prow_y - 1, prow_z1 - 2, wall_b)
	_Kit.place_fuel_barrel(grid, cx - 3, 4, prow_z1 - 2)
	_Kit.place_fuel_barrel(grid, cx + 2, 4, prow_z1 - 2)
	_place_turret_clear(grid, cx, prow_y + 4, prow_z1 - 1, vault)

	# Left & Right cantilevered wing decks + Regen Crystal obelisks
	var wing_dx: int = maxi(16, w / 3 - 2)
	var wing_z: int = int(crust_max_z * 0.44)
	for side: int in [-1, 1]:
		var wx: int = clampi(cx + side * wing_dx, 9, w - 10)
		# Narrow stone support column + wide cantilevered deck above
		grid.fill_box(wx - 2, 4, wing_z - 2, wx + 2, 11, wing_z + 2, wall_a)
		_Kit.fill_noisy_box(grid, wx - 6, 12, wing_z - 4, wx + 6, 14, wing_z + 4, wall_a, trim, 18, seed_val + 40 + side)
		# Link wing back to spire
		grid.fill_box(mini(wx, cx), 12, z_spire + 2, maxi(wx, cx), 13, z_spire + 4, trim)
		# 2 cores per wing side (under-wing vault + top deck) -> total 6 for Tier 0
		_place_core_checked(grid, cores, wx - 1, 6, wing_z + 4, core_b, vault, true)
		_place_core_checked(grid, cores, wx - 1, 16, wing_z, core_a, vault, true)
		# Regen Crystal obelisk on inner side of wing
		var rx: int = cx + side * (spire_hw + 4)
		grid.fill_box(rx, 4, wing_z + 3, rx + 1, 9, wing_z + 4, VoxelPalettes.MAT_REGEN_CRYSTAL)
		_Kit.place_fuel_barrel(grid, wx - side * 4, 4, wing_z + 1)

	if tier >= 1:
		var fwd_z: int = mini(crust_max_z - 9, prow_z1 + 4)
		for side: int in [-1, 1]:
			var fx: int = clampi(cx + side * (wing_dx - 3), 8, w - 9)
			_Kit.fill_noisy_box(grid, fx - 3, 4, fwd_z - 2, fx + 3, 9, fwd_z + 2, wall_b, trim, 20, seed_val + 70 + side)
			_place_core_checked(grid, cores, fx - 1, 6, fwd_z, core_a, vault, true)
			_place_turret_clear(grid, fx, 10, fwd_z, vault)
	if tier >= 2:
		for side: int in [-1, 1]:
			var ux: int = clampi(cx + side * (wing_dx - 2), 9, w - 10)
			_Kit.build_steel_truss(grid, ux - 4, 21, z_spire - 2, ux + 4, 24, z_spire + 3)
			_place_core_checked(grid, cores, ux - 1, 25, z_spire, core_b, vault, true)
	if tier >= 3:
		# 4 extra outer cliff piers & spire apex vaults (total 14)
		for side: int in [-1, 1]:
			var ox: int = clampi(cx + side * (w / 2 - 9), 8, w - 9)
			_Kit.fill_noisy_box(grid, ox - 3, 4, z_spire - 2, ox + 3, 18, z_spire + 4, wall_a, wall_b, 20, seed_val + 95 + side)
			_place_core_checked(grid, cores, ox - 1, 7, z_spire + 1, core_a, vault, true)
			_place_core_checked(grid, cores, ox - 1, 15, z_spire + 1, core_b, vault, true)
		_place_turret_clear(grid, cx, 5 + spire_h - 4, z_spire + 6, vault)

	return {
		"cell": Vector3i(cx, prow_y + 2, prow_z1),
		"label": "CANTILEVER PROW",
	}


# Layout 3: Courtyard Bastion — Crenellated outer barbican + Bumper courtyard + Lock-Gated Inner Keep
static func _build_layout_courtyard_bastion(
	grid: VoxelGrid,
	theme: Dictionary,
	rng: RandomNumberGenerator,
	tier: int,
	crust_max_z: int,
	seed_val: int,
	cores: Array[Vector3i]
) -> Dictionary:
	var w: int = grid.width
	var cx: int = w / 2
	var wall_a: int = int(theme["wall_a"])
	var wall_b: int = int(theme["wall_b"])
	var trim: int = int(theme["trim"])
	var roof: int = int(theme["roof"])
	var vault: int = int(theme["vault"])
	var core_a: int = int(theme["core_a"])
	var core_b: int = int(theme["core_b"])

	var z_wall: int = int(crust_max_z * 0.56) + rng.randi_range(-2, 2)
	var wall_x0: int = 8
	var wall_x1: int = w - 9
	var arch_h: int = 8

	# Outer crenellated curtain wall with central arched gatehouse
	_Kit.build_crenellated_wall(grid, wall_x0, cx - 8, 4, 11, z_wall - 2, z_wall + 2, wall_a, trim, wall_b, 2, 2, seed_val + 14)
	_Kit.build_crenellated_wall(grid, cx + 8, wall_x1, 4, 11, z_wall - 2, z_wall + 2, wall_a, trim, wall_b, 2, 2, seed_val + 15)
	_Kit.build_extruded_arch(grid, cx, 4, z_wall - 2, z_wall + 2, 10, arch_h, 3, 3, wall_a, trim, seed_val + 16)
	_place_turret_clear(grid, cx, 4 + arch_h + 4, z_wall, vault)

	# Flanking barbican corner watchtowers (2 cores)
	for side: int in [-1, 1]:
		var tx: int = wall_x0 + 2 if side < 0 else wall_x1 - 2
		_Kit.fill_noisy_box(grid, tx - 3, 4, z_wall - 3, tx + 3, 15, z_wall + 3, wall_a, wall_b, 18, seed_val + 30 + side)
		_place_core_checked(grid, cores, tx - 1, 7, z_wall - 1, core_a, vault, true)
		_Kit.place_fuel_barrel(grid, tx - side * 5, 4, z_wall + 3)

	# Courtyard pinball Bumpers + Lock Nodes (group_id = 1) guarding the Inner Keep Vault Gate
	var z_court: int = int(crust_max_z * 0.38)
	_Kit.place_bumper(grid, cx - 9, 4, z_court, 5)
	_Kit.place_bumper(grid, cx + 9, 4, z_court, 5)
	_Kit.place_lock_node(grid, cx - 14, 12, z_wall, 1)
	_Kit.place_lock_node(grid, cx + 13, 12, z_wall, 1)
	if tier >= 2:
		_Kit.place_lock_node(grid, wall_x0 + 2, 16, z_wall, 1)
		_Kit.place_lock_node(grid, wall_x1 - 3, 16, z_wall, 1)

	# Inner Keep with Vault Gate doorway (group_id = 1) + 4 cores (2 lower, 2 upper -> total 6 for T0)
	var z_keep: int = maxi(8, int(crust_max_z * 0.16))
	var keep_hw: int = 12 + tier * 2
	var keep_h: int = 16 + tier * 3
	_Kit.fill_noisy_box(grid, cx - keep_hw, 4, z_keep, cx + keep_hw, 4 + keep_h, z_keep + 10, wall_a, wall_b, 20, seed_val + 50)
	grid.fill_box(cx - keep_hw + 2, 5, z_keep + 2, cx + keep_hw - 2, 4 + keep_h - 2, z_keep + 8, 0)
	_Kit.build_gabled_roof(grid, cx - keep_hw, cx + keep_hw, 5 + keep_h, z_keep, z_keep + 10, roof, trim, true, VoxelPalettes.MAT_GLASS)
	# Sealed Vault Gate on central keep entrance
	_Kit.place_vault_gate(grid, cx - 4, 4, z_keep + 9, cx + 4, 11, z_keep + 10, 1)
	_place_core_checked(grid, cores, cx - keep_hw / 2, 6, z_keep + 4, core_b, vault, true)
	_place_core_checked(grid, cores, cx + keep_hw / 2 - 1, 6, z_keep + 4, core_b, vault, true)
	_place_core_checked(grid, cores, cx - keep_hw / 2, 6 + keep_h / 2, z_keep + 4, core_a, vault, true)
	_place_core_checked(grid, cores, cx + keep_hw / 2 - 1, 6 + keep_h / 2, z_keep + 4, core_a, vault, true)

	if tier >= 1:
		for side: int in [-1, 1]:
			var bx: int = clampi(cx + side * (keep_hw + 5), 8, w - 9)
			_Kit.fill_noisy_box(grid, bx - 3, 4, z_court - 3, bx + 3, 10, z_court + 3, wall_b, trim, 20, seed_val + 72 + side)
			_place_core_checked(grid, cores, bx - 1, 6, z_court - 1, core_a, vault, true)
			_place_turret_clear(grid, bx, 11, z_court, vault)
	if tier >= 2:
		for side: int in [-1, 1]:
			var tx: int = wall_x0 + 2 if side < 0 else wall_x1 - 2
			_place_core_checked(grid, cores, tx - 1, 13, z_wall - 1, core_b, vault, true)
	if tier >= 3:
		# 4 extra deep sanctum & upper keep flank cores (total 14)
		for side: int in [-1, 1]:
			var sx: int = clampi(cx + side * (w / 2 - 10), 8, w - 9)
			_Kit.build_crenellated_wall(grid, sx - 3, sx + 3, 4, 17, z_keep, z_keep + 8, wall_a, trim, wall_b, 2, 1, seed_val + 92 + side)
			_place_core_checked(grid, cores, sx - 1, 7, z_keep + 3, core_a, vault, true)
			_place_core_checked(grid, cores, sx - 1, 14, z_keep + 3, core_b, vault, true)
		_place_turret_clear(grid, cx, 5 + keep_h + 1, z_keep + 9, vault)

	return {
		"cell": Vector3i(cx, 4 + arch_h + 1, z_wall + 3),
		"label": "BARBICAN KEYSTONE",
	}


static func _place_forecourt_kit(
	grid: VoxelGrid,
	theme: Dictionary,
	rng: RandomNumberGenerator,
	tier: int,
	crust_max_z: int,
	seed_val: int
) -> void:
	var w: int = grid.width
	var cx: int = w / 2
	var z_inf: int = crust_max_z - 5
	var inf_dx: int = maxi(10, w / 4)

	# Guarantee Fire, Frost, and Volt Infusers + Multi-Ball Prism inside safe crust bounds
	var elems: Array[int] = [
		VoxelPalettes.MAT_INFUSER_FIRE,
		VoxelPalettes.MAT_INFUSER_FROST,
		VoxelPalettes.MAT_INFUSER_VOLT,
	]
	var rot: int = rng.randi_range(0, 2)
	_Kit.place_infuser(grid, clampi(cx - inf_dx, 6, w - 8), 4, z_inf, elems[rot % 3])
	_Kit.place_infuser(grid, clampi(cx + inf_dx - 1, 6, w - 8), 4, z_inf, elems[(rot + 1) % 3])
	_Kit.place_infuser(grid, clampi(cx - inf_dx / 2, 6, w - 8), 4, z_inf - 4, elems[(rot + 2) % 3])
	_Kit.place_prism(grid, clampi(cx + inf_dx / 2 - 1, 6, w - 8), 4, z_inf - 4)

	# Scenic flammable voxel trees & supply crates on outer flanks
	var is_pine: bool = bool(theme["use_pine"])
	_Kit.build_voxel_tree(grid, 6, 4, z_inf - 1, rng.randi_range(4, 6), is_pine, seed_val + 101)
	_Kit.build_voxel_tree(grid, w - 7, 4, z_inf - 1, rng.randi_range(4, 6), is_pine, seed_val + 102)
	_Kit.place_crate_stack(grid, clampi(cx - 5, 7, w - 10), 4, z_inf - 1, 3 + tier, seed_val + 105)
	_Kit.place_fuel_barrel(grid, clampi(cx + 4, 7, w - 9), 4, z_inf - 1)


static func _place_tactical_m10_clusters(grid: VoxelGrid, tier: int, crust_max_z: int) -> void:
	var w: int = grid.width
	var cx: int = w / 2
	var z_tact: int = clampi(int(crust_max_z * 0.62), 14, crust_max_z - 9)
	# Twin flanking Speed-Armor deflector plates (rewards high-speed hits, never seals cores)
	_safe_paint_tactical(grid, 7, 4, z_tact, 10, 8 + tier, z_tact + 1, VoxelPalettes.MAT_SPEED_ARMOR, crust_max_z)
	_safe_paint_tactical(grid, w - 11, 4, z_tact, w - 8, 8 + tier, z_tact + 1, VoxelPalettes.MAT_SPEED_ARMOR, crust_max_z)
	# Twin acoustic Resonance Crystal clusters (rewards slow bunts with 4.5-voxel shatter)
	var res_dx: int = maxi(10, w / 4 - 2)
	_safe_paint_tactical(grid, cx - res_dx, 4, z_tact - 2, cx - res_dx + 1, 7, z_tact - 1, VoxelPalettes.MAT_RESONANCE_CRYSTAL, crust_max_z)
	_safe_paint_tactical(grid, cx + res_dx - 1, 4, z_tact - 2, cx + res_dx, 7, z_tact - 1, VoxelPalettes.MAT_RESONANCE_CRYSTAL, crust_max_z)


static func _place_m11_demo_toys(grid: VoxelGrid, tier: int, crust_max_z: int) -> void:
	var P := VoxelPalettes
	var w: int = grid.width
	var cx: int = w / 2
	var z_tact: int = clampi(int(crust_max_z * 0.62), 14, crust_max_z - 9)
	var r_dx: int = maxi(9, w / 5)
	# Twin pressurized Rocket Fuel Tanks wired together by a Copper Conduit busbar
	_safe_paint_tactical(grid, cx - r_dx, 4, z_tact + 2, cx - r_dx + 1, 6, z_tact + 3, P.MAT_ROCKET_TANK, crust_max_z)
	_safe_paint_tactical(grid, cx + r_dx - 1, 4, z_tact + 2, cx + r_dx, 6, z_tact + 3, P.MAT_ROCKET_TANK, crust_max_z)
	_safe_paint_tactical(grid, cx - r_dx, 4, z_tact + 1, cx + r_dx, 4, z_tact + 1, P.MAT_COPPER_CONDUIT, crust_max_z)
	# Suspended Wrecking Crane derrick(s) with clean vertical >=6-cell MAT_CRANE_CABLE columns
	var mast_top: int = mini(grid.height - 6, 17 + tier * 2)
	var z_crane: int = clampi(z_tact - 5, 10, crust_max_z - 11)
	_safe_paint_tactical(grid, 6, 4, z_crane, 6, mast_top, z_crane, P.MAT_STEEL_REBAR, crust_max_z)
	_safe_paint_tactical(grid, 6, mast_top, z_crane, 10, mast_top, z_crane, P.MAT_STEEL_REBAR, crust_max_z)
	_safe_paint_tactical(grid, 10, mast_top - 6, z_crane, 10, mast_top - 1, z_crane, P.MAT_CRANE_CABLE, crust_max_z)
	if tier >= 1:
		var rx: int = w - 7
		_safe_paint_tactical(grid, rx, 4, z_crane, rx, mast_top, z_crane, P.MAT_STEEL_REBAR, crust_max_z)
		_safe_paint_tactical(grid, rx - 4, mast_top, z_crane, rx, mast_top, z_crane, P.MAT_STEEL_REBAR, crust_max_z)
		_safe_paint_tactical(grid, rx - 4, mast_top - 6, z_crane, rx - 4, mast_top - 1, z_crane, P.MAT_CRANE_CABLE, crust_max_z)
	# M15 Load-Bearing Mid-Field Pier Zones & Twin Recessed Spinning Industrial Rotors
	var z_pier0: int = clampi(int(crust_max_z * 0.42), 8, crust_max_z - 12)
	var z_pier1: int = clampi(int(crust_max_z * 0.58), z_pier0 + 2, crust_max_z - 6)
	grid.mark_load_bearing_box(6, 4, z_pier0, w - 7, 12, z_pier1)
	var z_rot: int = clampi(z_tact - 3, 10, crust_max_z - 9)
	for rx_hub: int in [12, w - 13]:
		_safe_paint_tactical(grid, rx_hub - 1, 7, z_rot - 1, rx_hub + 1, 9, z_rot, P.MAT_STEEL_REBAR, crust_max_z)
		_safe_paint_tactical(grid, rx_hub, 8, z_rot, rx_hub, 8, z_rot, P.MAT_MACHINERY_ROTOR, crust_max_z)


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


static func _place_turret_clear(
	grid: VoxelGrid,
	cx: int,
	by: int,
	cz: int,
	base_mat: int
) -> void:
	var tx: int = clampi(cx, 5, grid.width - 6)
	var ty: int = clampi(by, 4, grid.height - 6)
	var tz: int = clampi(cz, 5, grid.depth - 10)
	_Kit.place_turret_emplacement(grid, tx, ty, tz, base_mat)
	# Guarantee unobstructed +Z firing muzzle pocket directly ahead of turret core
	grid.fill_box(tx, ty + 2, tz + 1, tx, ty + 3, mini(grid.depth - 1, tz + 4), 0)


static func _tag_called_shot_safe(
	grid: VoxelGrid,
	preferred: Vector3i,
	label: String,
	crust_max_z: int
) -> void:
	if _is_valid_called_shot_cell(grid, preferred):
		grid.set_called_shot_target(preferred, label)
		return
	# Fallback search near preferred cell for an exposed +Z-clear structural voxel
	for r: int in range(1, 14):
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
