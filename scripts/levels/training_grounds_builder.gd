class_name TrainingGroundsBuilder
extends RefCounted

const _Kit := preload("res://scripts/levels/diorama_kit.gd")

# Dedicated Tier 0 (64x48x80, origin = Vector3(-15.0, 0.0, -40.5)) Voxel Baseball Practice
# Facility supporting Batting Practice and Home Run Derby with 4 destructible distance zones
# (150 FT, 250 FT, 350 FT, 450 FT), twin golden foul poles, and a center-field scoreboard.


static func build_training_grounds(
	grid: VoxelGrid,
	is_derby: bool = false,
	seed_val: int = 2601
) -> VoxelTypes.StageMetadata:
	VoxelPalettes.ensure_initialized()
	grid.set_plot_tier(0)
	grid.clear()
	grid.begin_bulk_edit()

	_build_ballpark_field(grid, seed_val)
	_build_zone_150ft_boards(grid, seed_val)
	_build_zone_250ft_bullseyes(grid, seed_val)
	_build_zone_350ft_towers(grid, is_derby, seed_val)
	_build_zone_450ft_monster_and_scoreboard(grid, is_derby, seed_val)
	_tune_training_hp(grid, is_derby)

	grid.end_bulk_edit()

	var title: String = "Training Grounds — Home Run Derby" if is_derby else "Training Grounds — Batting Practice"
	var subtitle: String = (
		"10-pitch Derby! Blast targets over the 450 FT Monster Wall & shatter the Scoreboard"
		if is_derby
		else "Step up to home plate — dial in timing, exit velo & shatter distance targets"
	)
	return VoxelTypes.StageMetadata.new(
		title,
		subtitle,
		VoxelTypes.BiomeId.GOLDEN_VIADUCT,
		grid.total_cores,
		seed_val
	)


static func _build_ballpark_field(grid: VoxelGrid, seed_val: int) -> void:
	var P := VoxelPalettes
	_Kit.build_terrain_bed(grid, {
		"seed": seed_val,
		"surface_mat": P.MAT_GRASS_TURF,
		"surface_alt": P.MAT_GRASS_TURF,
		"mid_mat": P.MAT_TOPSOIL,
		"sub_mat": P.MAT_GRAVEL,
		"apron_mat": P.MAT_COBBLE,
		"apron_alt": P.MAT_GRAVEL,
		"foul_mat": P.MAT_PLASTER,
		"curb_mat": P.MAT_STONE_MASONRY,
		"road_mat": 0,
		"flank_height": 5,
		"foul_z_cell": 61,
	})

	# Crisp alternating mowed ballpark grass stripes across the outfield (y = 3, z = 14..59)
	for z: int in range(14, 60):
		var stripe_dark: bool = ((z / 4) % 2) == 0
		var turf_mat: int = P.MAT_FOLIAGE_PINE if stripe_dark else P.MAT_GRASS_TURF
		for x: int in range(3, 61):
			grid.set_voxel(x, 3, z, turf_mat)

	# Outfield dirt warning track along the Monster Wall (z = 11..15)
	_Kit.fill_noisy_box(grid, 3, 3, 11, 60, 3, 15, P.MAT_TOPSOIL, P.MAT_SANDSTONE, 22, seed_val + 11)

	# Classic terracotta/sandstone infield dirt diamond apron & pitcher's mound (z = 51..60)
	_Kit.fill_noisy_box(grid, 24, 3, 51, 39, 3, 60, P.MAT_TOPSOIL, P.MAT_SANDSTONE, 20, seed_val + 17)
	grid.fill_box(30, 3, 55, 33, 3, 55, P.MAT_PLASTER) # Pitcher's rubber
	grid.fill_box(31, 3, 49, 32, 3, 50, P.MAT_PLASTER) # 2nd base inlay pad

	# Crisp white/cream foul lines radiating from front infield corners to the twin foul poles
	for z: int in range(11, 58):
		var t: float = float(57 - z) / 46.0
		var lx: int = int(roundf(lerpf(22.0, 4.0, t)))
		var rx: int = int(roundf(lerpf(41.0, 59.0, t)))
		grid.set_voxel(lx, 3, z, P.MAT_PLASTER)
		grid.set_voxel(rx, 3, z, P.MAT_PLASTER)

	# Distance arc markers inlaid in outfield grass (150 / 250 / 350 FT)
	for arc_z: int in [47, 36, 25]:
		for x: int in range(8, 56, 2):
			grid.set_voxel(x, 3, arc_z, P.MAT_PLASTER)


static func _build_zone_150ft_boards(grid: VoxelGrid, seed_val: int) -> void:
	var P := VoxelPalettes
	# 150 FT (z = 44..46): 3 low crisp-shatter batting practice boards (wood + glass)
	var panels: Array[Vector2i] = [Vector2i(10, 19), Vector2i(27, 36), Vector2i(44, 53)]
	for p_idx: int in range(panels.size()):
		var x0: int = panels[p_idx].x
		var x1: int = panels[p_idx].y
		var top_y: int = 8 if p_idx == 1 else 9
		# Timber support posts & base rail
		grid.fill_box(x0, 4, 44, x0, top_y, 46, P.MAT_TIMBER_DARK)
		grid.fill_box(x1, 4, 44, x1, top_y, 46, P.MAT_TIMBER_DARK)
		grid.fill_box(x0, 4, 45, x1, 5, 45, P.MAT_TIMBER_OAK)
		grid.fill_box(x0, top_y, 45, x1, top_y, 45, P.MAT_TIMBER_OAK)
		# Shatterable glass pane with bright terracotta/plaster center bullseye
		grid.fill_box(x0 + 1, 6, 45, x1 - 1, top_y - 1, 45, P.MAT_GLASS)
		var cx: int = (x0 + x1) / 2
		grid.fill_box(cx - 1, 6, 45, cx + 1, top_y - 1, 45, P.MAT_TERRACOTTA_ROOF)
		grid.set_voxel(cx, 7, 45, P.MAT_PLASTER)
		grid.set_voxel(cx, 7, 46, P.MAT_PLASTER)
	# Flanking low wooden crates for juicy early-contact splinters
	_Kit.place_crate_stack(grid, 6, 4, 45, 2, seed_val + 21)
	_Kit.place_crate_stack(grid, 55, 4, 45, 2, seed_val + 22)


static func _build_zone_250ft_bullseyes(grid: VoxelGrid, seed_val: int) -> void:
	var P := VoxelPalettes
	# 250 FT (z = 32..35): 3 tall concentric bullseye frames with glowing cyan/gold centers
	var frames: Array[Vector2i] = [Vector2i(9, 20), Vector2i(26, 37), Vector2i(43, 54)]
	for f_idx: int in range(frames.size()):
		var x0: int = frames[f_idx].x
		var x1: int = frames[f_idx].y
		var cx: int = (x0 + x1) / 2
		var cy: int = 10
		# Brick & timber outer stand
		_Kit.fill_noisy_box(grid, x0, 4, 32, x1, 5, 35, P.MAT_BRICK_RED, P.MAT_BRICK_TAN, 25, seed_val + 30 + f_idx)
		grid.fill_box(x0, 6, 33, x0 + 1, 14, 34, P.MAT_TIMBER_DARK)
		grid.fill_box(x1 - 1, 6, 33, x1, 14, 34, P.MAT_TIMBER_DARK)
		grid.fill_box(x0, 14, 33, x1, 14, 34, P.MAT_TIMBER_OAK)
		# Concentric target rings on z = 33..34
		for y: int in range(6, 14):
			for x: int in range(x0 + 2, x1 - 1):
				var dx: int = absi(x - cx)
				var dy: int = absi(y - cy)
				var dmax: int = maxi(dx, dy)
				var mat_id: int = P.MAT_BRICK_RED
				if dmax <= 1:
					mat_id = P.MAT_HOLO_BARRIER if (dx + dy) == 0 else P.MAT_INDUSTRIAL_PIPE
				elif dmax == 2:
					mat_id = P.MAT_PLASTER
				elif dmax == 3:
					mat_id = P.MAT_TERRACOTTA_ROOF
				grid.set_voxel(x, y, 33, mat_id)
				grid.set_voxel(x, y, 34, mat_id)
		# Glowing gold bullseye cap protruding on z = 35
		grid.fill_box(cx - 1, cy - 1, 35, cx + 1, cy + 1, 35, P.MAT_INDUSTRIAL_PIPE)
		grid.set_voxel(cx, cy, 35, P.MAT_HOLO_BARRIER)


static func _build_zone_350ft_towers(grid: VoxelGrid, is_derby: bool, seed_val: int) -> void:
	var P := VoxelPalettes
	# 350 FT (z = 20..24): 4 multi-tier outfield Target Towers + Explosive Bonus Crates
	var towers: Array[Vector2i] = [Vector2i(7, 15), Vector2i(20, 27), Vector2i(36, 43), Vector2i(48, 56)]
	var top_h: int = 21 if is_derby else 18
	for t_idx: int in range(towers.size()):
		var x0: int = towers[t_idx].x
		var x1: int = towers[t_idx].y
		var cx: int = (x0 + x1) / 2
		# Grounded masonry base & upper timber/brick target tiers
		_Kit.fill_noisy_box(grid, x0, 4, 20, x1, 9, 24, P.MAT_BRICK_RED, P.MAT_SANDSTONE, 24, seed_val + 40 + t_idx)
		_Kit.fill_noisy_box(grid, x0 + 1, 10, 20, x1 - 1, top_h, 24, P.MAT_TIMBER_OAK, P.MAT_BRICK_TAN, 28, seed_val + 50 + t_idx)
		# Hollow interior & panoramic front glass target windows
		grid.fill_box(x0 + 2, 6, 21, x1 - 2, top_h - 2, 23, 0)
		grid.fill_box(x0 + 2, 11, 24, x1 - 2, top_h - 3, 24, P.MAT_GLASS)
		# Tiered target platforms & explosive bonus barrels
		grid.fill_box(x0 + 1, 10, 21, x1 - 1, 10, 23, P.MAT_TIMBER_DARK)
		grid.fill_box(x0 + 1, 15, 21, x1 - 1, 15, 23, P.MAT_TIMBER_DARK)
		_Kit.place_fuel_barrel(grid, cx, 11, 22, P.MAT_FUEL_BARREL)
		if is_derby:
			_Kit.place_fuel_barrel(grid, cx, 16, 22, P.MAT_PROPANE_SILO)
			_Kit.place_crate_stack(grid, x0 + 1, top_h + 1, 21, 2, seed_val + 60 + t_idx)
		else:
			grid.fill_box(x0 + 1, top_h + 1, 21, x1 - 1, top_h + 1, 23, P.MAT_TERRACOTTA_ROOF)
		# Load-bearing corner piers so blasting the explosive barrel topples the tower!
		grid.mark_load_bearing_box(x0, 4, 20, x0 + 1, 9, 24)
		grid.mark_load_bearing_box(x1 - 1, 4, 20, x1, 9, 24)

	# 2 recessed golden/cyan bullseye cores in the outer 350 FT towers
	_Kit.place_core_cluster(grid, 10, 6, 21, P.MAT_CORE_CYAN, P.MAT_STONE_MASONRY, false)
	_Kit.place_core_cluster(grid, 51, 6, 21, P.MAT_CORE_CYAN, P.MAT_STONE_MASONRY, false)

	# Mid-outfield bonus crate clusters between towers (extra explosive in Derby!)
	_Kit.place_crate_stack(grid, 16, 4, 22, 3 if is_derby else 2, seed_val + 65)
	_Kit.place_crate_stack(grid, 29, 4, 21, 3 if is_derby else 2, seed_val + 66)
	_Kit.place_crate_stack(grid, 44, 4, 22, 3 if is_derby else 2, seed_val + 67)
	if is_derby:
		_Kit.place_fuel_barrel(grid, 31, 4, 23, P.MAT_FUEL_BARREL)


static func _build_zone_450ft_monster_and_scoreboard(grid: VoxelGrid, is_derby: bool, seed_val: int) -> void:
	var P := VoxelPalettes
	# 450 FT (z = 9..12): Iconic Outfield Monster Wall (taller left-field Monster deck!)
	_Kit.fill_noisy_box(grid, 4, 4, 9, 59, 13, 12, P.MAT_STONE_MASONRY, P.MAT_SLATE_ROOF, 35, seed_val + 70)
	_Kit.fill_noisy_box(grid, 4, 14, 9, 22, 16, 12, P.MAT_SLATE_ROOF, P.MAT_STONE_MASONRY, 30, seed_val + 71)
	# Yellow/gold home-run top coping line across the entire Monster Wall
	grid.fill_box(4, 17, 9, 22, 17, 12, P.MAT_INDUSTRIAL_PIPE)
	grid.fill_box(23, 14, 9, 59, 14, 12, P.MAT_INDUSTRIAL_PIPE)
	# Recessed plaster distance stripes along the wall face (z = 12)
	for mx: int in [12, 31, 50]:
		grid.fill_box(mx - 2, 7, 12, mx + 2, 10, 12, P.MAT_PLASTER)
		grid.fill_box(mx - 1, 8, 12, mx + 1, 9, 12, P.MAT_BRICK_RED)

	# Derby Home Run Bonus Decks perched behind & atop the Monster Wall wings
	if is_derby:
		for wing: Vector2i in [Vector2i(7, 20), Vector2i(43, 56)]:
			var wx0: int = wing.x
			var wx1: int = wing.y
			var base_y: int = 18 if wx0 < 25 else 15
			grid.fill_box(wx0, base_y, 7, wx1, base_y, 11, P.MAT_TIMBER_OAK)
			grid.fill_box(wx0 + 1, base_y + 1, 8, wx1 - 1, base_y + 3, 10, P.MAT_GLASS)
			_Kit.place_fuel_barrel(grid, (wx0 + wx1) / 2, base_y + 1, 9, P.MAT_PROPANE_SILO)
			_Kit.place_crate_stack(grid, wx0 + 1, base_y + 1, 8, 2, seed_val + 75 + wx0)
			_Kit.place_crate_stack(grid, wx1 - 3, base_y + 1, 8, 2, seed_val + 76 + wx0)

	# Twin Golden Foul Poles at left & right outfield corners (x = 4..5 & x = 58..59)
	for px: int in [4, 58]:
		grid.fill_box(px, 4, 10, px + 1, 27, 11, P.MAT_INDUSTRIAL_PIPE)
		grid.fill_box(px, 28, 10, px + 1, 29, 11, P.MAT_HOLO_BARRIER)
		# Fair-side screen fin
		var fin_x: int = px + 2 if px < 30 else px - 1
		grid.fill_box(fin_x, 12, 10, fin_x, 26, 10, P.MAT_INDUSTRIAL_PIPE)

	# Towering Center-Field Voxel Scoreboard (x = 24..39, z = 4..8, y = 4..24)
	grid.fill_box(25, 4, 5, 27, 11, 7, P.MAT_STEEL_REBAR)
	grid.fill_box(36, 4, 5, 38, 11, 7, P.MAT_STEEL_REBAR)
	_Kit.fill_noisy_box(grid, 24, 12, 4, 39, 22, 8, P.MAT_SLATE_ROOF, P.MAT_TIMBER_DARK, 22, seed_val + 80)
	grid.fill_box(26, 13, 5, 37, 21, 7, 0) # Hollow interior for dramatic scoreboard collapse
	# Glowing scoreboard display face (z = 8)
	grid.fill_box(25, 13, 8, 38, 21, 8, P.MAT_TIMBER_DARK)
	for col: int in range(26, 38, 2):
		grid.fill_box(col, 15, 8, col, 19, 8, P.MAT_HOLO_BARRIER)
	grid.fill_box(25, 20, 8, 38, 20, 8, P.MAT_INDUSTRIAL_PIPE)
	# Destructible neon/gold marquee crown (y = 23..24)
	grid.fill_box(24, 23, 5, 39, 23, 8, P.MAT_INDUSTRIAL_PIPE)
	for mx: int in range(25, 39, 2):
		grid.set_voxel(mx, 24, 7, P.MAT_HOLO_BARRIER)
		grid.set_voxel(mx, 24, 8, P.MAT_HOLO_BARRIER)
	# 2 recessed Scoreboard Cores so total_cores == 4 (>= 3)
	_Kit.place_core_cluster(grid, 27, 16, 5, P.MAT_CORE_MAGENTA, P.MAT_STONE_MASONRY, false)
	_Kit.place_core_cluster(grid, 35, 16, 5, P.MAT_CORE_MAGENTA, P.MAT_STONE_MASONRY, false)


static func _tune_training_hp(grid: VoxelGrid, is_derby: bool) -> void:
	var P := VoxelPalettes
	var mats: PackedByteArray = grid.materials
	var hps: PackedByteArray = grid.hp
	var kinds: PackedByteArray = P._mat_kind
	var flags_bits: PackedByteArray = P._mat_flags_bits
	var core_hp: int = 5 if is_derby else 6
	for i: int in range(mats.size()):
		var m: int = mats[i]
		if m == 0:
			continue
		var k: int = kinds[m]
		if k == VoxelTypes.BrickKind.INDESTRUCTIBLE or k == VoxelTypes.BrickKind.EXPLOSIVE:
			continue
		if (flags_bits[m] & P.FLAG_BIT_TERRAIN) != 0:
			continue
		if k == VoxelTypes.BrickKind.CORE:
			hps[i] = core_hp
		elif m == P.MAT_GLASS or m == P.MAT_WOOD_CRATE or m == P.MAT_PLASTER:
			hps[i] = 1
		elif (
			m == P.MAT_TIMBER_OAK
			or m == P.MAT_TIMBER_DARK
			or m == P.MAT_BRICK_RED
			or m == P.MAT_BRICK_TAN
			or m == P.MAT_TERRACOTTA_ROOF
			or m == P.MAT_SLATE_ROOF
			or m == P.MAT_SANDSTONE
			or m == P.MAT_HOLO_BARRIER
		):
			hps[i] = 2
		elif m == P.MAT_STONE_MASONRY or m == P.MAT_INDUSTRIAL_PIPE:
			hps[i] = 3
		else:
			hps[i] = clampi(int(hps[i]), 1, 4)
