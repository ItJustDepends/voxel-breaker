class_name StageBuilder
extends RefCounted

const _Kit := preload("res://scripts/levels/diorama_kit.gd")
const _StagesEarly := preload("res://scripts/levels/stages_early.gd")
const _StagesLate := preload("res://scripts/levels/stages_late.gd")
const _Proc := preload("res://scripts/levels/procedural_stage_builder.gd")
const _Boss := preload("res://scripts/levels/boss_stage_builder.gd")
const _Districts := preload("res://scripts/levels/district_catalog.gd")
const _Training := preload("res://scripts/levels/training_grounds_builder.gd")

const STAGE_NAMES: Array[String] = [
	"Timber Mill & Stone Viaduct",
	"Refinery Fuel Depot",
	"Frostspire Citadel",
	"Clockwork Gorge",
	"Grand Voxel Fortress",
]

const STAGE_SUBTITLES: Array[String] = [
	"Collapse the stone arches & freeze the viaduct turret — Break 4 Cores",
	"Arc Lightning down steel pipes & quench Magma Bunkers — Break 5 Cores",
	"Freeze Regen Crystals & shatter Magma Vents with Frost — Break 6 Cores",
	"Ricochet through the gorge bumpers & breach the Clocktower — Break 7 Cores",
	"Unlock the 4-Lock Vault Gate & topple the Inner Keep — Break 8 Cores",
]

const STAGE_BIOMES: Array[int] = [
	VoxelTypes.BiomeId.GOLDEN_VIADUCT,
	VoxelTypes.BiomeId.INDUSTRIAL_DEPOT,
	VoxelTypes.BiomeId.NORDIC_FROSTSPIRE,
	VoxelTypes.BiomeId.CLOCKWORK_GORGE,
	VoxelTypes.BiomeId.SUNSET_FORTRESS,
]

const STAGE_CORE_COUNTS: Array[int] = [4, 5, 6, 7, 8]
const STAGE_SEEDS: Array[int] = [1001, 2002, 3003, 4004, 5005]

const INCREMENTAL_BIOME_PREFIXES: Array[String] = [
	"Colossal Viaduct Megacomplex",
	"Colossal Refinery Megacomplex",
	"Colossal Frostspire Megacomplex",
	"Colossal Clockwork Megacomplex",
	"Colossal Fortress Megacomplex",
]

const ROMAN_TIERS: Array[String] = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]


static func get_stage_count() -> int:
	return STAGE_NAMES.size()


static func get_stage_name(index: int) -> String:
	var clamped: int = clampi(index, 0, STAGE_NAMES.size() - 1)
	return STAGE_NAMES[clamped]


static func get_stage_metadata(index: int) -> VoxelTypes.StageMetadata:
	var clamped: int = clampi(index, 0, STAGE_NAMES.size() - 1)
	return VoxelTypes.StageMetadata.new(
		STAGE_NAMES[clamped],
		STAGE_SUBTITLES[clamped],
		STAGE_BIOMES[clamped],
		STAGE_CORE_COUNTS[clamped],
		STAGE_SEEDS[clamped]
	)


static func build_procedural_stage(
	grid: VoxelGrid,
	seed_val: int,
	tier: int,
	biome_id: int,
	stage_num: int = 0,
	material_tier: int = 1
) -> VoxelTypes.StageMetadata:
	return _Proc.build_procedural_stage(grid, seed_val, tier, biome_id, stage_num, material_tier)


static func build_daily_challenge_stage(
	grid: VoxelGrid,
	utc_date_str: String = ""
) -> Dictionary:
	var daily: Dictionary = _Proc.compute_daily_seed_utc(utc_date_str)
	var daily_tier: int = int(daily["tier"])
	var meta: VoxelTypes.StageMetadata = _Proc.build_procedural_stage(
		grid,
		int(daily["seed"]),
		daily_tier,
		int(daily["biome_id"]),
		daily_tier,
		1
	)
	meta.name = "Daily %s — %s" % [String(daily["date_utc"]), meta.name]
	return {
		"meta": meta,
		"daily": daily,
	}


static func is_boss_stage(stage_num: int) -> bool:
	return _Boss.is_boss_stage(stage_num)


static func get_boss_id_for_stage(stage_num: int) -> String:
	return _Boss.get_boss_id_for_stage(stage_num)


static func build_boss_stage(
	grid: VoxelGrid,
	boss_id: String,
	tier: int,
	stage_num: int,
	material_tier: int = 1
) -> Dictionary:
	return _Boss.build_boss_stage(grid, boss_id, tier, stage_num, material_tier)


static func build_training_grounds_stage(
	grid: VoxelGrid,
	is_derby: bool = false,
	seed_val: int = 2601
) -> VoxelTypes.StageMetadata:
	return _Training.build_training_grounds(grid, is_derby, seed_val)


static func _roman_mk(mat_tier: int) -> String:
	if mat_tier <= 1:
		return ""
	var idx: int = mat_tier - 1
	if idx < ROMAN_TIERS.size():
		return " Mk.%s" % ROMAN_TIERS[idx]
	return " Mk.%d" % mat_tier


static func get_recommended_plot_tier(stage_num: int) -> int:
	if stage_num <= 1:
		return 0
	if stage_num <= 3:
		return 1
	if stage_num <= 5:
		return 2
	return 3


static func get_incremental_stage_metadata(
	stage_num: int,
	plot_tier: int = -1,
	material_tier: int = 1
) -> VoxelTypes.StageMetadata:
	var s: int = maxi(0, stage_num)
	var tier: int = get_recommended_plot_tier(s) if plot_tier < 0 else clampi(plot_tier, 0, 3)
	var mat_tier: int = maxi(1, material_tier)
	if _Boss.is_boss_stage(s):
		return _Districts.apply_to_metadata(
			_Boss.preview_boss_metadata(_Boss.get_boss_id_for_stage(s), tier, s, mat_tier),
			s
		)
	if s >= 7:
		var proc_biome: int = (s * 3 + 1) % 5
		var proc_seed: int = 10001 + s * 7919 + tier * 313
		return _Districts.apply_to_metadata(
			_Proc.preview_procedural_metadata(proc_seed, tier, proc_biome, s, mat_tier),
			s
		)

	var mk: String = _roman_mk(mat_tier)
	var seed_val: int = 10001 + s * 7919 + tier * 313 + mat_tier * 97
	var meta: VoxelTypes.StageMetadata = null

	if tier == 0:
		if (s % 2) == 0:
			meta = VoxelTypes.StageMetadata.new(
				"Grand Timber Mill & Stone Compound" + mk,
				"Breach the twin stone arches, burn the sawmill & shatter 6 Armored Cores",
				VoxelTypes.BiomeId.GOLDEN_VIADUCT,
				6,
				seed_val
			)
		else:
			meta = VoxelTypes.StageMetadata.new(
				"Fortified Brick Foundry" + mk,
				"Quench the Magma Furnaces, topple the twin smokestacks & break 7 Cores",
				VoxelTypes.BiomeId.INDUSTRIAL_DEPOT,
				7,
				seed_val
			)
	elif tier == 1:
		if (s % 2) == 0:
			meta = VoxelTypes.StageMetadata.new(
				"Industrial Refinery Complex" + mk,
				"Arc Lightning across pipe gantries, break Shield Cages & shatter 8 Cores",
				VoxelTypes.BiomeId.INDUSTRIAL_DEPOT,
				8,
				seed_val
			)
		else:
			meta = VoxelTypes.StageMetadata.new(
				"Alpine Viaduct & Quarry" + mk,
				"Collapse the 3-span stone viaduct & crane cliffs to break 9 Cores",
				VoxelTypes.BiomeId.CLOCKWORK_GORGE,
				9,
				seed_val
			)
	elif tier == 2:
		if (s % 2) == 0:
			meta = VoxelTypes.StageMetadata.new(
				"Frostspire Grand Citadel" + mk,
				"Halt the Regen Crystal obelisks & quench Magma Vents — Break 10 Cores",
				VoxelTypes.BiomeId.NORDIC_FROSTSPIRE,
				10,
				seed_val
			)
		else:
			meta = VoxelTypes.StageMetadata.new(
				"Clockwork Canyon Bastion" + mk,
				"Ride the Bumper chasm, unlock the 4-Lock Vault Keep & shatter 12 Cores",
				VoxelTypes.BiomeId.CLOCKWORK_GORGE,
				12,
				seed_val
			)
	else:
		# Tier 3+ Colossal Voxel Megacomplex (14..16 Core Reactors, endlessly scaling!)
		var theme_idx: int = s % INCREMENTAL_BIOME_PREFIXES.size()
		var core_cnt: int = 16 if (s % 2) == 1 else 14
		var mega_mk: String = _roman_mk(maxi(2, material_tier))
		meta = VoxelTypes.StageMetadata.new(
			INCREMENTAL_BIOME_PREFIXES[theme_idx] + mega_mk,
			"Siege the 4-tower perimeter, twin citadels & Vault Sanctum — Break %d Cores" % core_cnt,
			theme_idx,
			core_cnt,
			seed_val
		)
	return _Districts.apply_to_metadata(meta, s)


static func build_incremental_stage(
	stage_num: int,
	plot_tier: int,
	material_tier: int,
	grid: VoxelGrid
) -> VoxelTypes.StageMetadata:
	var s: int = maxi(0, stage_num)
	var tier: int = get_recommended_plot_tier(s) if plot_tier < 0 else clampi(plot_tier, 0, 3)
	var mat_tier: int = maxi(1, material_tier)
	if _Boss.is_boss_stage(s):
		var boss_res: Dictionary = _Boss.build_boss_stage(grid, _Boss.get_boss_id_for_stage(s), tier, s, mat_tier)
		return _Districts.apply_to_metadata(boss_res["meta"], s)
	if s >= 7:
		var proc_biome: int = (s * 3 + 1) % 5
		var proc_seed: int = 10001 + s * 7919 + tier * 313
		return _Districts.apply_to_metadata(
			_Proc.build_procedural_stage(grid, proc_seed, tier, proc_biome, s, mat_tier),
			s
		)

	var meta: VoxelTypes.StageMetadata = get_incremental_stage_metadata(s, tier, mat_tier)

	VoxelPalettes.ensure_initialized()
	grid.set_plot_tier(tier)

	grid.clear()
	grid.begin_bulk_edit()
	if tier == 0:
		if (s % 2) == 0:
			_StagesEarly.build_t0_grand_timber_mill(grid, meta.seed)
		else:
			_StagesEarly.build_t0_fortified_brick_foundry(grid, meta.seed)
	elif tier == 1:
		if (s % 2) == 0:
			_StagesEarly.build_t1_industrial_refinery_complex(grid, meta.seed)
		else:
			_StagesEarly.build_t1_alpine_viaduct_quarry(grid, meta.seed)
	elif tier == 2:
		if (s % 2) == 0:
			_StagesLate.build_t2_frostspire_grand_citadel(grid, meta.seed)
		else:
			_StagesLate.build_t2_clockwork_canyon_bastion(grid, meta.seed)
	else:
		_StagesLate.build_t3_colossal_megacomplex(grid, s, meta.biome_id, meta.core_count, meta.seed)

	_Kit.apply_material_tier_scaling(grid, s, mat_tier)
	grid.end_bulk_edit()
	return meta
