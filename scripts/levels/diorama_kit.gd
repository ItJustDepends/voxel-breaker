class_name DioramaKit
extends RefCounted

const _Balance := preload("res://scripts/config/balance_config.gd")

# Deterministic procedural voxel diorama toolkit for monumental 16^3-aligned Plot Tiers:
#   Tier 0: 64 x 48 x 80  @ 0.46875 (Timber Mill & Stone Compound — 30 x 22.5 x 37.5 u)
#   Tier 1: 80 x 48 x 96  @ 0.46875 (Industrial Refinery Complex  — 37.5 x 22.5 x 45 u)
#   Tier 2: 96 x 64 x 112 @ 0.46875 (Grand Citadel Stronghold     — 45 x 30 x 52.5 u)
#   Tier 3+: 96 x 64 x 128 @ 0.46875 (Colossal Voxel Megacomplex  — 45 x 30 x 60 u)
# All builders assume grid.begin_bulk_edit() is active and use pure integer hashes
# so every stage builds identically across platforms with zero RNG drift.

const FOUL_LINE_Z_CELL: int = 61 # Tier 0 default (Z ≈ -11.5); dynamic tiers use compute_foul_line_z_cell()


static func get_plot_spec(plot_tier: int) -> Dictionary:
	var t: int = clampi(plot_tier, 0, 3)
	match t:
		0:
			return {
				"tier": 0,
				"name": "Timber Mill & Stone Compound",
				"w": 64,
				"h": 48,
				"d": 80,
				"origin": Vector3(-15.0, 0.0, -40.5),
				"half_w": 15.0,
				"player_max_x": 13.8,
				"player_min_z": -11.5,
				"player_max_z": 6.5,
				"court_max_z": 10.0,
				"foul_z_cell": 61,
			}
		1:
			return {
				"tier": 1,
				"name": "Industrial Refinery Complex",
				"w": 80,
				"h": 48,
				"d": 96,
				"origin": Vector3(-18.75, 0.0, -48.0),
				"half_w": 18.75,
				"player_max_x": 16.2,
				"player_min_z": -12.0,
				"player_max_z": 7.0,
				"court_max_z": 10.5,
				"foul_z_cell": 76,
			}
		2:
			return {
				"tier": 2,
				"name": "Grand Citadel Stronghold",
				"w": 96,
				"h": 64,
				"d": 112,
				"origin": Vector3(-22.5, 0.0, -55.5),
				"half_w": 22.5,
				"player_max_x": 18.0,
				"player_min_z": -12.5,
				"player_max_z": 7.5,
				"court_max_z": 11.0,
				"foul_z_cell": 91,
			}
		_:
			return {
				"tier": 3,
				"name": "Colossal Voxel Megacomplex",
				"w": 96,
				"h": 64,
				"d": 128,
				"origin": Vector3(-22.5, 0.0, -63.0),
				"half_w": 22.5,
				"player_max_x": 18.5,
				"player_min_z": -13.0,
				"player_max_z": 8.0,
				"court_max_z": 11.5,
				"foul_z_cell": 106,
			}


static func infer_plot_tier_from_grid(grid: VoxelGrid) -> int:
	if grid == null:
		return 0
	if grid.width <= 64 and grid.depth <= 84:
		return 0
	if grid.width <= 84 and grid.depth <= 100:
		return 1
	if grid.depth <= 116:
		return 2
	return 3


static func compute_foul_line_z_cell(grid: VoxelGrid) -> int:
	if grid == null:
		return FOUL_LINE_Z_CELL
	# Handle legacy 64x40x96 classic build_stage() grids cleanly as well as new Tiers 0..3+
	if grid.width == 64 and grid.depth == 96:
		return clampi(int(floor((-11.5 - grid.origin.z) / maxf(0.05, grid.voxel_size))), 8, grid.depth - 6)
	var tier: int = infer_plot_tier_from_grid(grid)
	var spec: Dictionary = get_plot_spec(tier)
	var raw_z: int = int(spec["foul_z_cell"])
	return clampi(raw_z, 8, maxi(8, grid.depth - 6))


# Applies the centralized Release 23C multi-minute siege HP curve from BalanceConfig:
#   STAGE_HP_CURVE:      [5.0, 10.0, 19.0, 35.0, 65.0] -> late pow(2.2, s)
#   CORE_SIEGE_HP_CURVE: [22, 34, 52, 76, 108] -> capped at CORE_SIEGE_HP_CAP (180)
# Keeps Bedrock indestructible, Explosives/Prisms/VaultGates/Bumpers crisp & responsive,
# and fragile Stage 0 front facade glass/wood responsive for Swing-1 destruction juice.
static func apply_material_tier_scaling(grid: VoxelGrid, stage_num: int = 0, material_tier: int = 1) -> void:
	if grid == null:
		return
	var s: int = maxi(0, stage_num)
	var mt: int = maxi(1, material_tier)
	var stage_mult: float = 5.0
	if s < _Balance.STAGE_HP_CURVE.size():
		stage_mult = _Balance.STAGE_HP_CURVE[s]
	else:
		var last_mult: float = _Balance.STAGE_HP_CURVE[_Balance.STAGE_HP_CURVE.size() - 1]
		stage_mult = maxf(last_mult, pow(_Balance.STAGE_HP_LATE_BASE, float(mini(s, _Balance.STAGE_HP_LATE_MAX_EXP))))
	var mult: float = stage_mult * pow(_Balance.MATERIAL_TIER_HP_BASE, float(clampi(mt - 1, 0, _Balance.MATERIAL_TIER_HP_MAX_EXP)))
	var terrain_mult: float = clampf(1.0 + float(s) * _Balance.TERRAIN_HP_STAGE_STEP, 1.0, _Balance.TERRAIN_HP_MULT_MAX)

	var base_core_hp: int = 22
	if s < _Balance.CORE_SIEGE_HP_CURVE.size():
		base_core_hp = _Balance.CORE_SIEGE_HP_CURVE[s]
	else:
		var last_core: float = float(_Balance.CORE_SIEGE_HP_CURVE[_Balance.CORE_SIEGE_HP_CURVE.size() - 1])
		var extra_s: int = mini(s - _Balance.CORE_SIEGE_HP_CURVE.size() + 1, 6)
		base_core_hp = int(roundf(last_core * pow(1.25, float(extra_s))))
	var core_hp: int = clampi(
		int(roundf(float(base_core_hp) * pow(1.25, float(clampi(mt - 1, 0, 6))))),
		1,
		_Balance.CORE_SIEGE_HP_CAP
	)

	var mats: PackedByteArray = grid.materials
	var hps: PackedByteArray = grid.hp
	var kinds: PackedByteArray = VoxelPalettes._mat_kind
	var flags_bits: PackedByteArray = VoxelPalettes._mat_flags_bits
	var total: int = mats.size()
	for i: int in range(total):
		var m: int = mats[i]
		if m == 0:
			continue
		var k: int = kinds[m]
		if k == VoxelTypes.BrickKind.CORE:
			hps[i] = core_hp
			continue
		if (
			k == VoxelTypes.BrickKind.EXPLOSIVE
			or k == VoxelTypes.BrickKind.PRISM
			or k == VoxelTypes.BrickKind.INDESTRUCTIBLE
			or k == VoxelTypes.BrickKind.VAULT_GATE
			or k == VoxelTypes.BrickKind.BUMPER
		):
			continue
		var cur_hp: int = hps[i]
		if cur_hp <= 0 or cur_hp >= 255:
			continue
		if (flags_bits[m] & VoxelPalettes.FLAG_BIT_TERRAIN) != 0:
			hps[i] = clampi(int(roundf(float(cur_hp) * terrain_mult)), 1, _Balance.TERRAIN_HP_CAP)
		elif s == 0 and mt == 1 and m == VoxelPalettes.MAT_GLASS:
			hps[i] = 1
		elif s == 0 and mt == 1 and (
			m == VoxelPalettes.MAT_WOOD_CRATE
			or m == VoxelPalettes.MAT_TIMBER_OAK
			or m == VoxelPalettes.MAT_TIMBER_DARK
			or m == VoxelPalettes.MAT_PLASTER
		):
			hps[i] = clampi(int(roundf(float(cur_hp) * mult)), 1, _Balance.STAGE0_SOFT_WOOD_HP_CAP)
		else:
			hps[i] = clampi(int(roundf(float(cur_hp) * mult)), 1, _Balance.STRUCTURE_HP_CAP)


static func hash3(x: int, y: int, z: int, seed_val: int) -> int:
	var h: int = (x * 73856093) ^ (y * 19349663) ^ (z * 83492791) ^ (seed_val * 2654435761)
	h = (h ^ (h >> 13)) * 1274126177
	return (h ^ (h >> 16)) & 0x7FFFFFFF


static func fill_noisy_box(
	grid: VoxelGrid,
	x0: int,
	y0: int,
	z0: int,
	x1: int,
	y1: int,
	z1: int,
	mat_a: int,
	mat_b: int,
	alt_pct: int,
	seed_val: int
) -> void:
	var min_x: int = maxi(0, x0)
	var max_x: int = mini(grid.width - 1, x1)
	var min_y: int = maxi(0, y0)
	var max_y: int = mini(grid.height - 1, y1)
	var min_z: int = maxi(0, z0)
	var max_z: int = mini(grid.depth - 1, z1)
	if min_x > max_x or min_y > max_y or min_z > max_z:
		return
	if mat_b <= 0 or mat_b == mat_a or alt_pct <= 0:
		grid.fill_box(min_x, min_y, min_z, max_x, max_y, max_z, mat_a)
		return
	for z: int in range(min_z, max_z + 1):
		for y: int in range(min_y, max_y + 1):
			for x: int in range(min_x, max_x + 1):
				var pick: int = mat_b if (hash3(x, y, z, seed_val) % 100) < alt_pct else mat_a
				grid.set_voxel(x, y, z, pick)


static func fill_box_grouped(
	grid: VoxelGrid,
	x0: int,
	y0: int,
	z0: int,
	x1: int,
	y1: int,
	z1: int,
	mat_id: int,
	group_id: int,
	shielded: bool = false
) -> void:
	grid.fill_box_grouped(x0, y0, z0, x1, y1, z1, mat_id, group_id, shielded)


static func _set_grouped_voxel(
	grid: VoxelGrid,
	x: int,
	y: int,
	z: int,
	mat_id: int,
	group_id: int,
	shielded: bool = false
) -> void:
	var extra_flags: int = VoxelTypes.FLAG_SHIELDED if shielded else 0
	grid.set_voxel_ex(x, y, z, mat_id, extra_flags, group_id)


# Builds 4-layer stratified destructible earth dynamically for any plot tier (64x48x80 .. 96x64x128):
#   y = 0             : Indestructible BEDROCK (prevents ball leaks & anchors BFS collapse)
#   y = 1             : Flat walkable infield (z = foul_z..d-1, top = APRON_GROUND_Y = 0.9375) + subsoil
#   y = 2             : Midsoil / concrete sub-base (z = 0..foul_z-2)
#   y = 3             : Surface turf / asphalt / snowpack / cobble (z = 0..foul_z-4)
#   z = foul_z        : Inlaid voxel foul line marking tier's PLAYER_MIN_Z
static func build_terrain_bed(grid: VoxelGrid, profile: Dictionary) -> void:
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var foul_z: int = int(profile.get("foul_z_cell", compute_foul_line_z_cell(grid)))
	foul_z = clampi(foul_z, 8, maxi(8, d - 6))
	var seed_val: int = int(profile.get("seed", 101))
	var surface_mat: int = int(profile.get("surface_mat", VoxelPalettes.MAT_GRASS_TURF))
	var surface_alt: int = int(profile.get("surface_alt", VoxelPalettes.MAT_TOPSOIL))
	var mid_mat: int = int(profile.get("mid_mat", VoxelPalettes.MAT_TOPSOIL))
	var sub_mat: int = int(profile.get("sub_mat", VoxelPalettes.MAT_GRAVEL))
	var apron_mat: int = int(profile.get("apron_mat", VoxelPalettes.MAT_COBBLE))
	var apron_alt: int = int(profile.get("apron_alt", VoxelPalettes.MAT_GRAVEL))
	var foul_mat: int = int(profile.get("foul_mat", VoxelPalettes.MAT_HAZARD_CURB))
	var curb_mat: int = int(profile.get("curb_mat", VoxelPalettes.MAT_CLIFF_ROCK))
	var road_mat: int = int(profile.get("road_mat", 0))
	var stream_z0: int = int(profile.get("stream_z0", -1))
	var stream_z1: int = int(profile.get("stream_z1", -1))
	var stream_mat: int = int(profile.get("stream_mat", VoxelPalettes.MAT_ICE_SHEET))
	var flank_height: int = int(profile.get("flank_height", mini(10, maxi(3, h / 4))))
	var is_backyard: bool = (w <= 36)
	var border_infield_w: int = 1 if is_backyard else 2

	# 1. Mandatory indestructible bedrock at y = 0
	grid.fill_box(0, 0, 0, w - 1, 0, d - 1, VoxelPalettes.MAT_BEDROCK)

	# 2. Deep subsoil layer at y = 1 (entire diorama up to z = foul_z - 1)
	grid.fill_box(0, 1, 0, w - 1, 1, foul_z - 1, sub_mat)

	# 3. Walkable destructible infield forecourt (z = foul_z..d-1, top = Y 0.9375 == APRON_GROUND_Y)
	fill_noisy_box(grid, 0, 1, foul_z, w - 1, 1, d - 1, apron_mat, apron_alt, 22, seed_val + 11)
	# Crisp inlaid voxel foul line right at z = foul_z
	for x: int in range(border_infield_w, w - border_infield_w):
		if (x % 4) != 3:
			grid.set_voxel(x, 1, foul_z, foul_mat)
		else:
			grid.set_voxel(x, 1, foul_z, VoxelPalettes.MAT_PLASTER)

	# 4. Midsoil layer at y = 2 (steps cleanly up behind foul line: z = 0..foul_z - 2)
	grid.fill_box(0, 2, 0, w - 1, 2, foul_z - 2, mid_mat)

	# 5. Surface crust layer at y = 3 across main diorama zone (z = 0..foul_z - 4)
	var crust_max_z: int = maxi(4, foul_z - 4)
	fill_noisy_box(grid, 0, 3, 0, w - 1, 3, crust_max_z, surface_mat, surface_alt, 14, seed_val + 23)
	# Gentle terraced transition step at z = foul_z - 3 .. foul_z - 2 (y = 2 surface)
	fill_noisy_box(grid, 0, 2, crust_max_z + 1, w - 1, 2, foul_z - 2, surface_mat, apron_mat, 30, seed_val + 29)

	# 6. Optional central cobblestone/asphalt access road (centered around w / 2)
	if road_mat > 0:
		var r_half: int = maxi(2, mini(5, w / 12))
		var rx0: int = w / 2 - r_half
		var rx1: int = w / 2 + r_half - 1
		var rz0: int = maxi(4, d / 6)
		fill_noisy_box(grid, rx0, 3, rz0, rx1, 3, crust_max_z, road_mat, apron_alt, 18, seed_val + 37)
		fill_noisy_box(grid, rx0, 2, crust_max_z + 1, rx1, 2, foul_z - 2, road_mat, apron_alt, 18, seed_val + 41)

	# 7. Optional recessed river / moat trench across mid-forecourt
	if stream_z0 >= 4 and stream_z1 >= stream_z0 and stream_z1 <= crust_max_z:
		var sx0: int = border_infield_w + 1
		var sx1: int = w - border_infield_w - 2
		grid.fill_box(sx0, 2, stream_z0, sx1, 3, stream_z1, 0)
		if stream_mat > 0:
			grid.fill_box(sx0, 1, stream_z0, sx1, 1, stream_z1, stream_mat)

	# 8. Low-profile flanking garden borders / retaining embankments at x edges
	#    Steps down cleanly toward the infield so player movement & sightlines stay spacious.
	var max_flank_cap: int = mini(16, maxi(5, h - 7))
	for z: int in range(0, d):
		if z >= foul_z:
			# Keep entire infield clear; only thin outer edge gets a low curb
			grid.fill_box(0, 2, z, border_infield_w - 1, 2, z, curb_mat)
			grid.fill_box(w - border_infield_w, 2, z, w - 1, 2, z, curb_mat)
			continue
		var z_factor: float = clampf(1.0 - float(z) / float(foul_z), 0.0, 1.0)
		var h_outer: int = 2 + int(roundf(z_factor * float(flank_height)))
		var jitter_l: int = (hash3(0, 0, z, seed_val + 53) % 3) - 1
		var jitter_r: int = (hash3(1, 0, z, seed_val + 59) % 3) - 1
		var hl: int = clampi(h_outer + jitter_l, 3, max_flank_cap)
		var hr: int = clampi(h_outer + jitter_r, 3, max_flank_cap)
		if is_backyard:
			# Tier 0 cozy picket/stone garden fence along x=0 and x=w-1
			var fence_mat: int = VoxelPalettes.MAT_TIMBER_OAK if (z % 2) == 0 else curb_mat
			grid.fill_box(0, 2, z, 0, mini(hl, 5), z, fence_mat)
			grid.fill_box(w - 1, 2, z, w - 1, mini(hr, 5), z, fence_mat)
		else:
			grid.fill_box(0, 2, z, 1, hl, z, curb_mat)
			grid.fill_box(2, 2, z, 2, maxi(3, hl - 3), z, curb_mat)
			grid.set_voxel(0, hl, z, surface_mat)
			grid.set_voxel(1, hl, z, surface_mat)
			grid.fill_box(w - 2, 2, z, w - 1, hr, z, curb_mat)
			grid.fill_box(w - 3, 2, z, w - 3, maxi(3, hr - 3), z, curb_mat)
			grid.set_voxel(w - 1, hr, z, surface_mat)
			grid.set_voxel(w - 2, hr, z, surface_mat)

	# 9. Low terraced rear garden wall / canyon lip at z = 0..2 (never blocks sky silhouette)
	var rear_base: int = 3 if is_backyard else 5
	var rear_var: int = 2 if is_backyard else 5
	for x: int in range(border_infield_w, w - border_infield_w):
		var ridge_h: int = mini(max_flank_cap, rear_base + (hash3(x / 3, 0, 0, seed_val + 71) % rear_var))
		grid.fill_box(x, 2, 0, x, ridge_h, 1 if is_backyard else 2, curb_mat)
		grid.set_voxel(x, ridge_h, 0, surface_mat)
		if not is_backyard:
			grid.set_voxel(x, ridge_h, 1, surface_mat)


# Builds a load-bearing stone/brick arch span along X spanning [cx - half_w .. cx + half_w].
# Blasting out the piers cleanly detaches the arch crown for Teardown structural collapse!
static func build_extruded_arch(
	grid: VoxelGrid,
	cx: int,
	base_y: int,
	z0: int,
	z1: int,
	span_w: int,
	arch_h: int,
	pier_w: int,
	crown_h: int,
	mat_stone: int,
	mat_trim: int,
	seed_val: int
) -> void:
	var half_span: int = span_w / 2
	var outer_x0: int = cx - half_span - pier_w
	var outer_x1: int = cx + half_span + pier_w
	var top_y: int = base_y + arch_h + crown_h

	# Fill solid arch mass with weathered stone speckle
	fill_noisy_box(grid, outer_x0, base_y, z0, outer_x1, top_y, z1, mat_stone, mat_trim, 16, seed_val)

	# Carve semicircular / elliptical arch opening under the span
	var rx: float = maxf(1.5, float(half_span))
	var ry: float = maxf(2.0, float(arch_h - 1))
	for x: int in range(cx - half_span, cx + half_span + 1):
		var nx: float = float(x - cx) / rx
		var ny_sq: float = maxf(0.0, 1.0 - nx * nx)
		var open_h: int = int(floorf(sqrt(ny_sq) * ry))
		if open_h > 0:
			grid.fill_box(x, base_y, z0, x, base_y + open_h, z1, 0)
			# Decorative voussoir trim rim along the arch intrados
			if mat_trim > 0:
				grid.fill_box(x, base_y + open_h + 1, z0, x, base_y + open_h + 1, z1, mat_trim)

	# Project the arch ring one cell toward the batter. Keep the opening clear.
	if mat_trim > 0 and z1 + 1 < grid.depth:
		for dx: int in range(-half_span, half_span + 1):
			var rise := floori(ry * sqrt(maxf(0.0, 1.0 - float(dx * dx) / (rx * rx))))
			var foot := base_y + rise + 1
			var cap := foot + (2 if dx == 0 else 1)
			grid.fill_box(cx + dx, foot, z1 + 1, cx + dx, cap, z1 + 1, mat_trim)
		for edge: int in [outer_x0, outer_x1]:
			grid.fill_box(edge, base_y, z1 + 1, edge, top_y - 1, z1 + 1, mat_stone)
			for y: int in [base_y, base_y + 1, top_y - 2]:
				grid.set_voxel(edge, y, z1 + 1, mat_trim)

	# Parapet cornice along top deck
	if mat_trim > 0:
		grid.fill_box(outer_x0, top_y, z0, outer_x1, top_y, z0, mat_trim)
		grid.fill_box(outer_x0, top_y, z1, outer_x1, top_y, z1, mat_trim)


# Builds a crenellated castle/fortress wall with battlements and optional embrasure slits.
static func build_crenellated_wall(
	grid: VoxelGrid,
	x0: int,
	x1: int,
	y0: int,
	y1: int,
	z0: int,
	z1: int,
	wall_mat: int,
	cap_mat: int,
	alt_mat: int,
	merlon_w: int,
	gap_w: int,
	seed_val: int
) -> void:
	fill_noisy_box(grid, x0, y0, z0, x1, y1, z1, wall_mat, alt_mat, 18, seed_val)
	# Trim stringcourse right below parapet
	if cap_mat > 0:
		grid.fill_box(x0, y1, z0, x1, y1, z1, cap_mat)
	# Battlement merlons along top
	var period: int = maxi(2, merlon_w + gap_w)
	for x: int in range(x0, x1 + 1):
		if ((x - x0) % period) < merlon_w:
			grid.fill_box(x, y1 + 1, z0, x, y1 + 2, z0 + 1, wall_mat)
			grid.fill_box(x, y1 + 1, z1 - 1, x, y1 + 2, z1, wall_mat)
			if cap_mat > 0:
				grid.set_voxel(x, y1 + 3, z0, cap_mat)
				grid.set_voxel(x, y1 + 3, z1, cap_mat)


# Builds a stepped voxel gabled roof with overhanging eaves, timber rafters, and optional skylights.
static func build_gabled_roof(
	grid: VoxelGrid,
	x0: int,
	x1: int,
	base_y: int,
	z0: int,
	z1: int,
	roof_mat: int,
	gable_mat: int,
	ridge_along_x: bool = true,
	skylight_mat: int = 0
) -> void:
	if ridge_along_x:
		var span: int = z1 - z0
		var steps: int = maxi(1, span / 2)
		for s: int in range(steps + 1):
			var cur_y: int = base_y + s
			var cz0: int = z0 + s
			var cz1: int = z1 - s
			if cz0 > cz1:
				break
			# Sloped roof planks with 1-voxel eave overhang on X ends
			grid.fill_box(x0 - 1, cur_y, cz0, x1 + 1, cur_y, cz0, roof_mat)
			grid.fill_box(x0 - 1, cur_y, cz1, x1 + 1, cur_y, cz1, roof_mat)
			# Gable end walls
			if cz0 + 1 <= cz1 - 1:
				grid.fill_box(x0, cur_y, cz0 + 1, x0, cur_y, cz1 - 1, gable_mat)
				grid.fill_box(x1, cur_y, cz0 + 1, x1, cur_y, cz1 - 1, gable_mat)
			# Optional glass skylight strips on mid-slope
			if skylight_mat > 0 and s >= 2 and s <= steps - 1 and (x1 - x0) >= 8:
				# Divide long glass runs into individual lights with supporting ribs.
				for x: int in range(x0 + 3, x1 - 2):
					var rib := (x - x0 - 2) % 4 == 0
					grid.set_voxel(x, cur_y, cz1, gable_mat if rib else skylight_mat)
	else:
		var span: int = x1 - x0
		var steps: int = maxi(1, span / 2)
		for s: int in range(steps + 1):
			var cur_y: int = base_y + s
			var cx0: int = x0 + s
			var cx1: int = x1 - s
			if cx0 > cx1:
				break
			grid.fill_box(cx0, cur_y, z0 - 1, cx0, cur_y, z1 + 1, roof_mat)
			grid.fill_box(cx1, cur_y, z0 - 1, cx1, cur_y, z1 + 1, roof_mat)
			if cx0 + 1 <= cx1 - 1:
				grid.fill_box(cx0 + 1, cur_y, z0, cx1 - 1, cur_y, z0, gable_mat)
				grid.fill_box(cx0 + 1, cur_y, z1, cx1 - 1, cur_y, z1, gable_mat)
			if skylight_mat > 0 and s >= 2 and s <= steps - 1 and (z1 - z0) >= 6:
				grid.fill_box(cx0, cur_y, z0 + 2, cx0, cur_y, z1 - 2, skylight_mat)
				grid.fill_box(cx1, cur_y, z0 + 2, cx1, cur_y, z1 - 2, skylight_mat)


# Builds a hollow conductive steel girder truss box with diagonal X-bracing.
static func build_steel_truss(
	grid: VoxelGrid,
	x0: int,
	y0: int,
	z0: int,
	x1: int,
	y1: int,
	z1: int,
	girder_mat: int = VoxelPalettes.MAT_STEEL_REBAR,
	brace_mat: int = VoxelPalettes.MAT_INDUSTRIAL_PIPE
) -> void:
	# 12 box edges
	grid.fill_box(x0, y0, z0, x1, y0, z0, girder_mat)
	grid.fill_box(x0, y0, z1, x1, y0, z1, girder_mat)
	grid.fill_box(x0, y1, z0, x1, y1, z0, girder_mat)
	grid.fill_box(x0, y1, z1, x1, y1, z1, girder_mat)

	grid.fill_box(x0, y0, z0, x0, y1, z0, girder_mat)
	grid.fill_box(x1, y0, z0, x1, y1, z0, girder_mat)
	grid.fill_box(x0, y0, z1, x0, y1, z1, girder_mat)
	grid.fill_box(x1, y0, z1, x1, y1, z1, girder_mat)

	grid.fill_box(x0, y0, z0, x0, y0, z1, girder_mat)
	grid.fill_box(x1, y0, z0, x1, y0, z1, girder_mat)
	grid.fill_box(x0, y1, z0, x0, y1, z1, girder_mat)
	grid.fill_box(x1, y1, z0, x1, y1, z1, girder_mat)

	# Front/back diagonal cross-braces for industrial refinery & gantry silhouette
	var dx: int = maxi(1, x1 - x0)
	var dy: int = maxi(1, y1 - y0)
	var steps: int = maxi(dx, dy)
	for i: int in range(1, steps):
		var px: int = x0 + (dx * i) / steps
		var py: int = y0 + (dy * i) / steps
		var py_inv: int = y1 - (dy * i) / steps
		grid.set_voxel(px, py, z1, brace_mat)
		grid.set_voxel(px, py_inv, z0, brace_mat)


# Builds a destructible flammable voxel pine or oak tree.
static func build_voxel_tree(
	grid: VoxelGrid,
	bx: int,
	by: int,
	bz: int,
	trunk_h: int,
	is_pine: bool,
	seed_val: int
) -> void:
	# Trunk
	grid.fill_box(bx, by, bz, bx, by + trunk_h, bz, VoxelPalettes.MAT_TIMBER_DARK)
	if is_pine:
		var crown_base: int = by + maxi(2, trunk_h / 2)
		var tiers: int = 4
		for t: int in range(tiers):
			var r: int = maxi(1, 3 - t)
			var ty: int = crown_base + t * 2
			for dz: int in range(-r, r + 1):
				for dx: int in range(-r, r + 1):
					if abs(dx) + abs(dz) <= r + 1:
						if (hash3(bx + dx, ty, bz + dz, seed_val) % 7) != 0:
							grid.set_voxel(bx + dx, ty, bz + dz, VoxelPalettes.MAT_FOLIAGE_PINE)
						if t < tiers - 1 and abs(dx) + abs(dz) <= r:
							grid.set_voxel(bx + dx, ty + 1, bz + dz, VoxelPalettes.MAT_FOLIAGE_PINE)
		grid.set_voxel(bx, crown_base + tiers * 2, bz, VoxelPalettes.MAT_FOLIAGE_PINE)
	else:
		var cy: int = by + trunk_h + 1
		for dy: int in range(-2, 3):
			for dz: int in range(-2, 3):
				for dx: int in range(-2, 3):
					if dx * dx + dy * dy + dz * dz <= 6:
						if (hash3(bx + dx, cy + dy, bz + dz, seed_val) % 6) != 0:
							grid.set_voxel(bx + dx, cy + dy, bz + dz, VoxelPalettes.MAT_FOLIAGE_PINE)


# Places a 2x2x2 Weak-Point Core cluster wrapped in a protective armored vault
# with a narrow recessed front glow slit so players spot it without hit-1 sniping.
static func place_core_cluster(
	grid: VoxelGrid,
	cx: int,
	cy: int,
	cz: int,
	core_mat: int = VoxelPalettes.MAT_CORE_MAGENTA,
	vault_mat: int = VoxelPalettes.MAT_ARMORED_STEEL,
	open_front_glass: bool = true,
	group_id: int = 0,
	shielded: bool = false
) -> void:
	# 4x4x4 armored vault shell centered around the 2x2x2 Core cluster (cx..cx+1, cy..cy+1, cz..cz+1)
	if vault_mat > 0:
		fill_box_grouped(grid, cx - 1, cy - 1, cz - 1, cx + 2, cy + 2, cz + 2, vault_mat, group_id, shielded)
		if open_front_glass:
			# Glass sightline viewport on +Z face so the glowing core shimmers inside the vault
			grid.fill_box(cx, cy, cz + 2, cx + 1, cy + 1, cz + 2, VoxelPalettes.MAT_GLASS)
	# Glowing 2x2x2 Core cluster inside
	fill_box_grouped(grid, cx, cy, cz, cx + 1, cy + 1, cz + 1, core_mat, group_id, shielded)


# Places a 2x3x2 banded red/amber explosive fuel drum.
static func place_fuel_barrel(
	grid: VoxelGrid,
	bx: int,
	by: int,
	bz: int,
	mat_id: int = VoxelPalettes.MAT_FUEL_BARREL
) -> void:
	grid.fill_box(bx, by, bz, bx + 1, by + 2, bz + 1, mat_id)


# Places a cylindrical vertical pressurized propane tank with top steel cap.
static func place_propane_silo(
	grid: VoxelGrid,
	cx: int,
	by: int,
	cz: int,
	radius: int,
	height: int,
	shell_mat: int = VoxelPalettes.MAT_ARMORED_STEEL,
	core_mat: int = VoxelPalettes.MAT_PROPANE_SILO
) -> void:
	var r_sq: int = radius * radius
	for y: int in range(by, by + height):
		var is_cap: bool = (y == by or y == by + height - 1)
		var is_band: bool = ((y - by) == height / 2)
		for dz: int in range(-radius, radius + 1):
			for dx: int in range(-radius, radius + 1):
				var d_sq: int = dx * dx + dz * dz
				if d_sq <= r_sq:
					if is_cap:
						grid.set_voxel(cx + dx, y, cz + dz, shell_mat)
					elif is_band and d_sq >= maxi(1, r_sq - 3):
						grid.set_voxel(cx + dx, y, cz + dz, VoxelPalettes.MAT_FUEL_BARREL)
					elif d_sq <= maxi(1, (radius - 1) * (radius - 1)):
						grid.set_voxel(cx + dx, y, cz + dz, core_mat)
					else:
						grid.set_voxel(cx + dx, y, cz + dz, shell_mat)


# Places an Adversarial Magma Turret gun-nest: armored 3x3 plinth + steel side shields
# + 1 central MAT_TURRET firing core (1 cell = 1 clean fireball emitter!).
static func place_turret_emplacement(
	grid: VoxelGrid,
	cx: int,
	by: int,
	cz: int,
	base_mat: int = VoxelPalettes.MAT_ARMORED_STEEL
) -> void:
	# Reinforced gun pedestal
	grid.fill_box(cx - 1, by, cz - 1, cx + 1, by + 1, cz + 1, base_mat)
	# Side blast cheeks framing the barrel
	grid.fill_box(cx - 1, by + 2, cz - 1, cx - 1, by + 3, cz + 1, VoxelPalettes.MAT_STEEL_REBAR)
	grid.fill_box(cx + 1, by + 2, cz - 1, cx + 1, by + 3, cz + 1, VoxelPalettes.MAT_STEEL_REBAR)
	grid.fill_box(cx, by + 2, cz - 1, cx, by + 3, cz - 1, base_mat)
	# Single unmistakable glowing Magma Turret core facing +Z
	grid.set_voxel(cx, by + 2, cz, VoxelPalettes.MAT_TURRET)
	# Short forward barrel snout below turret core
	grid.set_voxel(cx, by + 1, cz + 2, VoxelPalettes.MAT_STEEL_REBAR)


# Places a Superheated Magma Slag bunker/bastion (deflects normal shots wildly;
# Frost triggers instant Thermal Shock quench-shatter!).
static func place_magma_bunker(
	grid: VoxelGrid,
	x0: int,
	y0: int,
	z0: int,
	x1: int,
	y1: int,
	z1: int,
	core_inside_mat: int = 0
) -> void:
	grid.fill_box(x0, y0, z0, x1, y1, z1, VoxelPalettes.MAT_MAGMA_SLAG)
	# Dark rebar frame corners
	grid.fill_box(x0, y0, z1, x0, y1, z1, VoxelPalettes.MAT_STEEL_REBAR)
	grid.fill_box(x1, y0, z1, x1, y1, z1, VoxelPalettes.MAT_STEEL_REBAR)
	if core_inside_mat > 0 and (x1 - x0) >= 3 and (y1 - y0) >= 3 and (z1 - z0) >= 3:
		var mx: int = (x0 + x1) / 2
		var my: int = (y0 + y1) / 2
		var mz: int = (z0 + z1) / 2
		grid.fill_box(mx, my, mz, mx + 1, my + 1, mz + 1, core_inside_mat)


# Places a 3x4x3 Shield Generator coil linked to group_id (breaking drops linked shields).
static func place_shield_gen(
	grid: VoxelGrid,
	cx: int,
	by: int,
	cz: int,
	group_id: int,
	mat_id: int = VoxelPalettes.MAT_SHIELD_GEN_A
) -> void:
	grid.fill_box(cx - 1, by, cz - 1, cx + 1, by, cz + 1, VoxelPalettes.MAT_STEEL_REBAR)
	fill_box_grouped(grid, cx, by + 1, cz, cx + 1, by + 2, cz + 1, mat_id, group_id, false)
	grid.fill_box(cx - 1, by + 3, cz - 1, cx + 1, by + 3, cz + 1, VoxelPalettes.MAT_STEEL_REBAR)
	fill_box_grouped(grid, cx, by + 3, cz, cx + 1, by + 3, cz + 1, mat_id, group_id, false)


# Places a 2x3x2 golden Vault Lock Node switch pylon linked to group_id.
static func place_lock_node(
	grid: VoxelGrid,
	cx: int,
	by: int,
	cz: int,
	group_id: int
) -> void:
	grid.fill_box(cx - 1, by, cz - 1, cx + 2, by, cz + 2, VoxelPalettes.MAT_ARMORED_STEEL)
	fill_box_grouped(grid, cx, by + 1, cz, cx + 1, by + 2, cz + 1, VoxelPalettes.MAT_LOCK_NODE, group_id, false)


# Places a sealed hazard-striped Vault Gate linked to group_id (crumbles when all Lock Nodes break).
static func place_vault_gate(
	grid: VoxelGrid,
	x0: int,
	y0: int,
	z0: int,
	x1: int,
	y1: int,
	z1: int,
	group_id: int
) -> void:
	fill_box_grouped(grid, x0, y0, z0, x1, y1, z1, VoxelPalettes.MAT_VAULT_GATE, group_id, false)


# Places a 2x4x2 faceted Elemental Infuser crystal spire on a stone plinth.
static func place_infuser(
	grid: VoxelGrid,
	cx: int,
	by: int,
	cz: int,
	infuser_mat: int
) -> void:
	grid.fill_box(cx - 1, by, cz - 1, cx + 2, by, cz + 2, VoxelPalettes.MAT_STONE_MASONRY)
	grid.fill_box(cx, by + 1, cz, cx + 1, by + 3, cz + 1, infuser_mat)
	grid.set_voxel(cx, by + 4, cz, infuser_mat)


# Places a 2x4x2 iridescent Multi-Ball Prism obelisk.
static func place_prism(grid: VoxelGrid, cx: int, by: int, cz: int) -> void:
	grid.fill_box(cx - 1, by, cz - 1, cx + 2, by, cz + 2, VoxelPalettes.MAT_PLASTER)
	grid.fill_box(cx, by + 1, cz, cx + 1, by + 3, cz + 1, VoxelPalettes.MAT_PRISM)
	grid.set_voxel(cx, by + 4, cz, VoxelPalettes.MAT_PRISM)


# Places a 3xHx3 elastic pinball Bumper post.
static func place_bumper(grid: VoxelGrid, cx: int, by: int, cz: int, height: int = 4) -> void:
	grid.fill_box(cx - 1, by, cz - 1, cx + 1, by, cz + 1, VoxelPalettes.MAT_ARMORED_STEEL)
	for y: int in range(by + 1, by + height):
		grid.fill_box(cx - 1, y, cz, cx + 1, y, cz, VoxelPalettes.MAT_BUMPER)
		grid.fill_box(cx, y, cz - 1, cx, y, cz + 1, VoxelPalettes.MAT_BUMPER)
	grid.fill_box(cx - 1, by + height, cz - 1, cx + 1, by + height, cz + 1, VoxelPalettes.MAT_ARMORED_STEEL)


# Places a small cluster of flammable wooden supply crates.
static func place_crate_stack(
	grid: VoxelGrid,
	bx: int,
	by: int,
	bz: int,
	count: int,
	seed_val: int
) -> void:
	for i: int in range(count):
		var ox: int = (i % 2) * 3
		var oz: int = ((i / 2) % 2) * 3
		var oy: int = (i / 4) * 2
		var mat_pick: int = VoxelPalettes.MAT_WOOD_CRATE if (hash3(bx + i, by, bz, seed_val) % 3) != 0 else VoxelPalettes.MAT_TIMBER_OAK
		grid.fill_box(bx + ox, by + oy, bz + oz, bx + ox + 1, by + oy + 1, bz + oz + 1, mat_pick)


# Generates static non-colliding voxel diorama framing OUTSIDE the playable VoxelGrid for any Plot Tier:
#   Tier 0 (Backyard Yard)    : X in [-7.5..7.5], Z in [-21.75..-3.0], cozy lawn + low garden wall & shrubs
#   Tier 1 (Viaduct Compound) : X in [-11.25..11.25], Z in [-33.0..-3.0], rising stone embankments
#   Tier 2 (Grand Stadium)    : X in [-15.0..15.0], Z in [-48.0..-3.0], sunlit canyon cliffs / harbor / arctic crags
#   Tier 3+ (Megaplot)        : X in [-22.5..22.5], Z in [-63.0..-3.0], colossal towering perimeter canyon skirt
# Always flushes the batter's apron at APRON_GROUND_Y = 0.9375 with inlaid Home Plate at Z = +3.0
# and foul-line corner lanterns matching each tier's exact width & backline.
class _ScenicBuf extends RefCounted:
	var transforms: Array[Transform3D] = []
	var positions: PackedVector3Array = PackedVector3Array()
	var sizes: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	var emissive: PackedFloat32Array = PackedFloat32Array()

	func add(center: Vector3, box_size: Vector3, col: Color, emit: float = 0.0) -> void:
		transforms.append(Transform3D(Basis.IDENTITY.scaled(box_size), center))
		positions.append(center)
		sizes.append(box_size)
		colors.append(col)
		emissive.append(emit)


static func build_scenic_skirt(biome_id: int, plot_tier: int = 2) -> Dictionary:
	var tier: int = clampi(plot_tier, 0, 3)
	var spec: Dictionary = get_plot_spec(tier)
	var vs: float = VoxelTypes.GRID_VOXEL_SIZE # 0.46875
	var origin: Vector3 = spec["origin"]
	var grid_min_x: float = origin.x
	var grid_max_x: float = grid_min_x + float(int(spec["w"])) * vs
	var grid_min_z: float = origin.z
	var grid_max_z: float = grid_min_z + float(int(spec["d"])) * vs # -3.0 across all tiers
	var ctx: Dictionary = {
		"biome_id": biome_id,
		"tier": tier,
		"vs": vs,
		"top_y": VoxelTypes.APRON_GROUND_Y,
		"grid_min_x": grid_min_x,
		"grid_max_x": grid_max_x,
		"grid_min_z": grid_min_z,
		"grid_max_z": grid_max_z,
		"half_w": float(spec["half_w"]),
		"foul_z": float(spec["player_min_z"]),
		"play_max_x": float(spec["player_max_x"]),
		"play_max_z": float(spec["player_max_z"]),
		"court_max_z": float(spec["court_max_z"]),
		"apron_end_z": float(spec["court_max_z"]) + 3.0,
		"spawn_z": VoxelTypes.PLAYER_SPAWN_POS.z,
		"seed_val": 700 + biome_id * 97 + tier * 31,
		"num_tiers_out": 4,
		"height_scale": 0.88 if tier == 0 else (1.08 if tier == 1 else (1.24 if tier == 2 else 1.40)),
		"tier_step_x": 2.6 if tier == 0 else (2.9 if tier == 1 else 3.2),
	}
	var cols: Dictionary = _scenic_biome_colors(biome_id)
	var buf := _ScenicBuf.new()
	_build_scenic_apron(buf, ctx, cols)
	_build_scenic_canyon(buf, ctx, cols)
	_build_scenic_horizon(buf, ctx, cols)
	return {
		"transforms": buf.transforms,
		"positions": buf.positions,
		"sizes": buf.sizes,
		"colors": buf.colors,
		"emissive": buf.emissive,
		"voxel_size": vs,
		"plot_tier": tier,
	}


static func _scenic_biome_colors(biome_id: int) -> Dictionary:
	var cols: Dictionary = {
		"apron_col": Color("#9A9386"),
		"apron_alt": Color("#878073"),
		"cliff_col": Color("#8F775E"),
		"cliff_top": Color("#5A9B47"),
		"accent_col": Color("#C9A474"),
		"tree_col": Color("#396F3D"),
		"lantern_col": Color("#FFD066"),
		"line_col": Color("#EFECE4"),
	}
	match biome_id:
		VoxelTypes.BiomeId.INDUSTRIAL_DEPOT:
			cols["apron_col"] = Color("#4B505A")
			cols["apron_alt"] = Color("#3F444D")
			cols["cliff_col"] = Color("#6A7078")
			cols["cliff_top"] = Color("#8C929B")
			cols["accent_col"] = Color("#D69B2E")
			cols["tree_col"] = Color("#5A6878")
			cols["lantern_col"] = Color("#FFAA33")
		VoxelTypes.BiomeId.NORDIC_FROSTSPIRE:
			cols["apron_col"] = Color("#C2D5E4")
			cols["apron_alt"] = Color("#A8C2D6")
			cols["cliff_col"] = Color("#6C8094")
			cols["cliff_top"] = Color("#EBF3FA")
			cols["accent_col"] = Color("#7ED4F5")
			cols["tree_col"] = Color("#2F5A4F")
			cols["lantern_col"] = Color("#72F0FF")
		VoxelTypes.BiomeId.CLOCKWORK_GORGE:
			cols["apron_col"] = Color("#8E877B")
			cols["apron_alt"] = Color("#7A7368")
			cols["cliff_col"] = Color("#9A7553")
			cols["cliff_top"] = Color("#678D46")
			cols["accent_col"] = Color("#C98A42")
			cols["tree_col"] = Color("#466D38")
			cols["lantern_col"] = Color("#FFB844")
		VoxelTypes.BiomeId.SUNSET_FORTRESS:
			cols["apron_col"] = Color("#857D76")
			cols["apron_alt"] = Color("#706963")
			cols["cliff_col"] = Color("#6E6566")
			cols["cliff_top"] = Color("#7A8447")
			cols["accent_col"] = Color("#C76D40")
			cols["tree_col"] = Color("#3E5E36")
			cols["lantern_col"] = Color("#FF9436")
	return cols


static func _build_scenic_apron(buf: _ScenicBuf, ctx: Dictionary, cols: Dictionary) -> void:
	var tier: int = int(ctx["tier"])
	var vs: float = float(ctx["vs"])
	var top_y: float = float(ctx["top_y"])
	var grid_min_x: float = float(ctx["grid_min_x"])
	var grid_max_x: float = float(ctx["grid_max_x"])
	var grid_max_z: float = float(ctx["grid_max_z"])
	var half_w: float = float(ctx["half_w"])
	var foul_z: float = float(ctx["foul_z"])
	var play_max_x: float = float(ctx["play_max_x"])
	var play_max_z: float = float(ctx["play_max_z"])
	var court_max_z: float = float(ctx["court_max_z"])
	var apron_end_z: float = float(ctx["apron_end_z"])
	var spawn_z: float = float(ctx["spawn_z"])
	var seed_val: int = int(ctx["seed_val"])
	var apron_col: Color = cols["apron_col"]
	var apron_alt: Color = cols["apron_alt"]
	var accent_col: Color = cols["accent_col"]
	var lantern_col: Color = cols["lantern_col"]
	var line_col: Color = cols["line_col"]

	var tile: float = vs * (3.0 if tier >= 1 else 2.0)
	var apron_min_x: float = grid_min_x - tile * 0.5
	var nx: int = int(roundf((grid_max_x - grid_min_x + tile) / tile))
	var nz: int = int(ceilf((apron_end_z - grid_max_z) / tile))
	for iz: int in range(nz):
		var wz: float = grid_max_z + (float(iz) + 0.5) * tile
		for ix: int in range(nx):
			var wx: float = apron_min_x + (float(ix) + 0.5) * tile
			var h: int = hash3(ix, 0, iz, seed_val)
			var base_c: Color = apron_alt if (h % 3) == 0 else apron_col
			var jit: float = 1.0 + (float(h % 17) / 16.0 - 0.5) * 0.09
			var c := Color(clampf(base_c.r * jit, 0.0, 1.0), clampf(base_c.g * jit, 0.0, 1.0), clampf(base_c.b * jit, 0.0, 1.0), 1.0)
			if absf(absf(wx) - play_max_x) < tile * 0.52 and wz <= play_max_z + 0.40:
				c = line_col
			elif absf(wz - play_max_z) < tile * 0.52 and absf(wx) <= play_max_x + 0.50:
				c = accent_col
			elif absf(wz - court_max_z) < tile * 0.52 and absf(wx) <= half_w + 0.35:
				c = Color("#C9473A")
			buf.add(Vector3(wx, top_y * 0.5, wz), Vector3(tile - 0.02, top_y, tile - 0.02), c, 0.0)

	var plate_coords: Array[Vector2i] = [
		Vector2i(-2, -1), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(2, -1),
		Vector2i(-2, 0), Vector2i(-1, 0), Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0),
		Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1), Vector2i(0, 2),
	]
	for pc: Vector2i in plate_coords:
		buf.add(Vector3(float(pc.x) * vs, top_y + 0.025, spawn_z + float(pc.y) * vs), Vector3(vs - 0.015, 0.06, vs - 0.015), Color("#FAF8F2"), 0.35)

	var tick_x: float = minf(3.0, half_w * 0.36)
	for bx_tick: float in [-tick_x, tick_x]:
		buf.add(Vector3(bx_tick, top_y + 0.02, VoxelTypes.STRIKE_Z), Vector3(vs * 1.4, 0.05, vs * 0.6), line_col, 0.25)

	for side: float in [-1.0, 1.0]:
		buf.add(Vector3(side * (half_w + 0.25), top_y + 0.65, foul_z), Vector3(0.60, 1.30, 0.60), accent_col, 0.0)
		buf.add(Vector3(side * (half_w + 0.25), top_y + 1.50, foul_z), Vector3(0.44, 0.44, 0.44), lantern_col, 1.8)


static func _build_scenic_canyon(buf: _ScenicBuf, ctx: Dictionary, cols: Dictionary) -> void:
	var biome_id: int = int(ctx["biome_id"])
	var tier: int = int(ctx["tier"])
	var vs: float = float(ctx["vs"])
	var top_y: float = float(ctx["top_y"])
	var grid_min_z: float = float(ctx["grid_min_z"])
	var grid_max_z: float = float(ctx["grid_max_z"])
	var half_w: float = float(ctx["half_w"])
	var court_max_z: float = float(ctx["court_max_z"])
	var apron_end_z: float = float(ctx["apron_end_z"])
	var seed_val: int = int(ctx["seed_val"])
	var num_tiers_out: int = int(ctx["num_tiers_out"])
	var height_scale: float = float(ctx["height_scale"])
	var tier_step_x: float = float(ctx["tier_step_x"])
	var cliff_col: Color = cols["cliff_col"]
	var cliff_top: Color = cols["cliff_top"]
	var accent_col: Color = cols["accent_col"]
	var tree_col: Color = cols["tree_col"]
	var lantern_col: Color = cols["lantern_col"]

	var step_z: float = vs * (6.0 if tier >= 2 else 5.0)
	var z_cur: float = grid_min_z - 2.0
	var depth_span: float = maxf(18.0, grid_max_z - grid_min_z)
	var zi: int = 0
	while z_cur <= apron_end_z:
		var back_t: float = clampf((-z_cur - 3.0) / depth_span, 0.0, 1.0)
		for side: float in [-1.0, 1.0]:
			var s_idx: int = 0 if side < 0.0 else 1
			for t_out: int in range(num_tiers_out):
				var h_hash: int = hash3(t_out, s_idx, zi, seed_val + 131)
				var base_h: float = (1.35 + float(t_out) * (1.95 + back_t * 2.10) + float(h_hash % 5) * vs) * height_scale
				if z_cur > -5.5:
					base_h = minf(base_h, 1.40 + float(t_out) * 1.0)
				var col_w: float = tier_step_x * 0.96
				var cx: float = side * (half_w + col_w * 0.5 + 0.45 + float(t_out) * tier_step_x)
				var rock_jit: float = 1.0 + (float(h_hash % 13) / 12.0 - 0.5) * 0.14
				var rc := Color(clampf(cliff_col.r * rock_jit, 0.0, 1.0), clampf(cliff_col.g * rock_jit, 0.0, 1.0), clampf(cliff_col.b * rock_jit, 0.0, 1.0), 1.0)
				buf.add(Vector3(cx, base_h * 0.5, z_cur), Vector3(col_w, base_h, step_z - 0.04), rc, 0.0)
				buf.add(Vector3(cx, base_h + 0.22, z_cur), Vector3(col_w + 0.06, 0.44, step_z - 0.03), cliff_top, 0.0)
				if t_out >= 1 and z_cur < -6.0 and (h_hash % 7) == 0:
					if biome_id == VoxelTypes.BiomeId.INDUSTRIAL_DEPOT:
						buf.add(Vector3(cx, base_h + 2.2, z_cur), Vector3(0.65, 4.0, 0.65), accent_col, 0.0)
						buf.add(Vector3(cx - side * 1.05, base_h + 4.1, z_cur), Vector3(2.6, 0.50, 0.55), accent_col, 0.0)
					else:
						buf.add(Vector3(cx, base_h + 1.10, z_cur), Vector3(0.50, 1.75, 0.50), Color("#634229"), 0.0)
						buf.add(Vector3(cx, base_h + 2.55, z_cur), Vector3(1.95, 1.45, 1.95), tree_col, 0.0)
						buf.add(Vector3(cx, base_h + 3.70, z_cur), Vector3(1.20, 1.20, 1.20), tree_col, 0.0)
			if (zi % 4) == 0 and z_cur >= grid_min_z + 2.0 and z_cur <= court_max_z:
				buf.add(Vector3(side * (half_w + 0.35), top_y + 0.65, z_cur), Vector3(0.44, 1.30, 0.44), cliff_col, 0.0)
				buf.add(Vector3(side * (half_w + 0.35), top_y + 1.48, z_cur), Vector3(0.32, 0.32, 0.32), lantern_col, 1.6)
		z_cur += step_z
		zi += 1


static func _build_scenic_horizon(buf: _ScenicBuf, ctx: Dictionary, cols: Dictionary) -> void:
	var grid_min_z: float = float(ctx["grid_min_z"])
	var half_w: float = float(ctx["half_w"])
	var num_tiers_out: int = int(ctx["num_tiers_out"])
	var tier_step_x: float = float(ctx["tier_step_x"])
	var height_scale: float = float(ctx["height_scale"])
	var seed_val: int = int(ctx["seed_val"])
	var cliff_col: Color = cols["cliff_col"]
	var cliff_top: Color = cols["cliff_top"]

	var horizon_span: float = half_w + float(num_tiers_out) * tier_step_x
	var h_col_w: float = maxf(2.0, horizon_span / 10.5)
	var h_steps: int = int(ceilf(horizon_span / h_col_w))
	for bx: int in range(-h_steps, h_steps + 1):
		var wx: float = float(bx) * h_col_w
		var h_h: int = hash3(bx + 35, 7, 99, seed_val + 211)
		var bh: float = (3.4 + float(h_h % 7) * 0.90 + absf(wx) * 0.12) * maxf(0.55, height_scale)
		var rj: float = 1.0 + (float(h_h % 11) / 10.0 - 0.5) * 0.12
		var bc := Color(clampf(cliff_col.r * rj, 0.0, 1.0), clampf(cliff_col.g * rj, 0.0, 1.0), clampf(cliff_col.b * rj, 0.0, 1.0), 1.0)
		buf.add(Vector3(wx, bh * 0.5, grid_min_z - 4.2), Vector3(h_col_w - 0.06, bh, 6.2), bc, 0.0)
		buf.add(Vector3(wx, bh + 0.26, grid_min_z - 4.2), Vector3(h_col_w - 0.02, 0.52, 6.24), cliff_top, 0.0)
