class_name MaterialResistanceSystem
extends RefCounted

## Release 21C: 8-Grade Construction Material Resistance & Post-Ascension Penetration.
## Pure RefCounted simulation module (zero Node or rendering dependencies).

enum Grade {
	GLASS = 0,
	PLASTER = 1,
	WOOD = 2,
	BRICK = 3,
	CONCRETE = 4,
	REINFORCED = 5,
	STEEL = 6,
	ALLOY = 7,
}

const GRADE_NAMES: Array[String] = [
	"Glass",
	"Plaster",
	"Wood",
	"Brick",
	"Concrete",
	"Reinforced",
	"Steel",
	"Alloy",
]

const GRADE_RESISTANCE: Array[float] = [
	0.0,   # GLASS
	0.4,   # PLASTER
	0.8,   # WOOD
	1.0,   # BRICK
	1.35,  # CONCRETE
	1.55,  # REINFORCED
	1.65,  # STEEL
	1.50,  # ALLOY
]

const _SPLINTER_OFFSETS: Array[Vector3i] = [
	Vector3i(1, 0, 0),
	Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0),
	Vector3i(0, -1, 0),
	Vector3i(0, 0, 1),
	Vector3i(0, 0, -1),
	Vector3i(1, 1, 0),
	Vector3i(-1, 1, 0),
]

const _REBAR_OFFSETS: Array[Vector3i] = [
	Vector3i(1, 0, 0),
	Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0),
	Vector3i(0, -1, 0),
	Vector3i(0, 0, 1),
	Vector3i(0, 0, -1),
]

const _TIER3_EVOLUTIONS: Array[String] = [
	"solar_nova",
	"absolute_zero",
	"thunder_god",
	"void_singularity",
]


static func classify_material(mat_id: int) -> int:
	match mat_id:
		VoxelPalettes.MAT_GLASS, VoxelPalettes.MAT_ICE_SHEET, VoxelPalettes.MAT_RESONANCE_CRYSTAL:
			return Grade.GLASS
		VoxelPalettes.MAT_PLASTER, VoxelPalettes.MAT_FOLIAGE_PINE, VoxelPalettes.MAT_SNOWPACK, VoxelPalettes.MAT_TOPSOIL, VoxelPalettes.MAT_GRASS_TURF:
			return Grade.PLASTER
		VoxelPalettes.MAT_TIMBER_OAK, VoxelPalettes.MAT_TIMBER_DARK, VoxelPalettes.MAT_WOOD_CRATE:
			return Grade.WOOD
		VoxelPalettes.MAT_BRICK_RED, VoxelPalettes.MAT_BRICK_TAN, VoxelPalettes.MAT_TERRACOTTA_ROOF, VoxelPalettes.MAT_COBBLE, VoxelPalettes.MAT_GRAVEL:
			return Grade.BRICK
		VoxelPalettes.MAT_CONCRETE, VoxelPalettes.MAT_STONE_MASONRY, VoxelPalettes.MAT_SANDSTONE, VoxelPalettes.MAT_SLATE_ROOF, VoxelPalettes.MAT_ASPHALT, VoxelPalettes.MAT_CLIFF_ROCK, VoxelPalettes.MAT_PERMAFROST, VoxelPalettes.MAT_HAZARD_CURB:
			return Grade.CONCRETE
		VoxelPalettes.MAT_REINFORCED, VoxelPalettes.MAT_ICE_ARMOR, VoxelPalettes.MAT_OBSIDIAN_TRIM:
			return Grade.REINFORCED
		VoxelPalettes.MAT_STEEL_REBAR, VoxelPalettes.MAT_ARMORED_STEEL, VoxelPalettes.MAT_INDUSTRIAL_PIPE, VoxelPalettes.MAT_CRANE_CABLE:
			return Grade.STEEL
		VoxelPalettes.MAT_SPEED_ARMOR, VoxelPalettes.MAT_MAGMA_SLAG, VoxelPalettes.MAT_COPPER_CONDUIT, VoxelPalettes.MAT_MACHINERY_ROTOR:
			return Grade.ALLOY
		_:
			return Grade.BRICK


static func get_grade_name(grade: int) -> String:
	return GRADE_NAMES[clampi(grade, 0, GRADE_NAMES.size() - 1)]


static func get_grade_resistance(grade: int) -> float:
	return GRADE_RESISTANCE[clampi(grade, 0, GRADE_RESISTANCE.size() - 1)]


static func compute_penetration_tier(econ: Variant, ball: VoxelTypes.BallState) -> int:
	var asc: int = int(econ.total_ascensions) if econ != null else 0
	var dmg_lv: int = int(econ.get_level("upg_ball_dmg")) if econ != null else 0
	var evo_id: String = ball.evolution_id if ball != null else ""
	if asc >= 2 or dmg_lv >= 75 or (ball != null and (ball.meteor or _TIER3_EVOLUTIONS.has(evo_id))):
		return 3
	if asc >= 1 or dmg_lv >= 25 or (ball != null and ball.armor_pen_mult > 1.0):
		return 2
	if dmg_lv >= 10 or (ball != null and ball.pierce_charges >= 1):
		return 1
	return 0


static func get_overpenetration_depth(pen_tier: int) -> int:
	if pen_tier >= 3:
		return 3
	if pen_tier >= 2:
		return 1
	return 0


static func get_damage_mult(
	mat_id: int,
	pen_tier: int,
	element: int = VoxelTypes.Element.NONE,
	evolution_id: String = ""
) -> float:
	var grade: int = classify_material(mat_id)
	match grade:
		Grade.GLASS:
			return 2.0
		Grade.PLASTER:
			return 1.35
		Grade.WOOD, Grade.BRICK:
			return 1.0
		Grade.CONCRETE:
			return 1.0 if pen_tier >= 1 else 0.78
		Grade.REINFORCED:
			if pen_tier >= 2:
				return 1.15
			return 0.90 if pen_tier >= 1 else 0.72
		Grade.STEEL:
			if pen_tier >= 2:
				return 1.10
			return 0.85 if pen_tier >= 1 else 0.62
		Grade.ALLOY:
			if element != VoxelTypes.Element.NONE or not evolution_id.is_empty():
				return 1.35
			return 1.0 if pen_tier >= 2 else 0.78
		_:
			return 1.0


static func apply_wood_splinter(grid: VoxelGrid, cell: Vector3i) -> int:
	if grid == null:
		return 0
	var h: int = int(((cell.x * 73856093) ^ (cell.y * 19349663) ^ (cell.z * 83492791)) & 0x7FFFFFFF)
	var max_splinters: int = 1 + (h % 3) # 1..3 adjacent timber cells
	var splintered: int = 0
	var n_off: int = _SPLINTER_OFFSETS.size()
	var start_idx: int = h % n_off
	for k: int in range(n_off):
		if splintered >= max_splinters:
			break
		var nb: Vector3i = cell + _SPLINTER_OFFSETS[(start_idx + k) % n_off]
		if not grid.in_bounds(nb.x, nb.y, nb.z):
			continue
		var nm: int = grid.get_mat(nb.x, nb.y, nb.z)
		if nm == 0 or classify_material(nm) != Grade.WOOD:
			continue
		if (grid.get_flags(nb.x, nb.y, nb.z) & VoxelGrid.FLAG_SHIELDED) != 0:
			continue
		grid.damage_cell(nb, 2, false)
		splintered += 1
	return splintered


static func expose_rebar_on_break(grid: VoxelGrid, cell: Vector3i, pen_tier: int) -> int:
	if grid == null or pen_tier >= 2:
		return 0
	var exposed: int = 0
	for off: Vector3i in _REBAR_OFFSETS:
		var nb: Vector3i = cell + off
		if not grid.in_bounds(nb.x, nb.y, nb.z):
			continue
		if grid.get_mat(nb.x, nb.y, nb.z) != VoxelPalettes.MAT_REINFORCED:
			continue
		if (grid.get_flags(nb.x, nb.y, nb.z) & VoxelGrid.FLAG_SHIELDED) != 0:
			continue
		var h: int = int(((nb.x * 73856093) ^ (nb.y * 19349663) ^ (nb.z * 83492791)) & 3)
		if h == 0:
			grid.set_voxel(nb.x, nb.y, nb.z, VoxelPalettes.MAT_STEEL_REBAR)
			exposed += 1
	return exposed


static func apply_post_impact_behaviors(
	grid: VoxelGrid,
	best_cell: Vector3i,
	hit_pos: Vector3,
	hit_vel: Vector3,
	mat_id: int,
	broken: bool,
	pen_tier: int,
	out_events: Array[Dictionary]
) -> Dictionary:
	var grade: int = classify_material(mat_id)
	var splintered: int = 0
	var rebar_exposed: int = 0
	var steel_dented: bool = false
	var overpen_destroyed: int = 0
	if grid == null:
		return {"grade": grade, "splintered": 0, "rebar_exposed": 0, "steel_dented": false, "overpen_destroyed": 0}

	if broken and grade == Grade.WOOD:
		splintered = apply_wood_splinter(grid, best_cell)
	elif broken and grade == Grade.REINFORCED:
		rebar_exposed = expose_rebar_on_break(grid, best_cell, pen_tier)
		if rebar_exposed > 0:
			out_events.append({
				"type": "rebar_exposed",
				"cell": best_cell,
				"pos": hit_pos,
				"count": rebar_exposed,
			})
	elif not broken and grade == Grade.STEEL and grid.in_bounds(best_cell.x, best_cell.y, best_cell.z):
		var cur_soot: int = grid.get_soot(best_cell.x, best_cell.y, best_cell.z)
		grid.set_soot(best_cell.x, best_cell.y, best_cell.z, mini(3, cur_soot + 1))
		steel_dented = true

	var overpen_depth: int = get_overpenetration_depth(pen_tier)
	if broken and overpen_depth > 0 and hit_vel.length_squared() > 0.01:
		var dir: Vector3 = hit_vel.normalized()
		var v_size: float = maxf(0.1, grid.voxel_size)
		var bore_r: float = 1.35 if pen_tier == 2 else 1.75
		var bore_pwr: float = 42.0 + float(pen_tier) * 18.0
		for step_i: int in range(overpen_depth):
			var bore_pos: Vector3 = hit_pos + dir * (float(step_i + 1) * 3.0 * v_size)
			var bore_cell: Vector3i = grid.world_to_cell(bore_pos)
			if not grid.in_bounds(bore_cell.x, bore_cell.y, bore_cell.z):
				break
			var seed_val: int = int(((bore_cell.x * 73856093) ^ (bore_cell.y * 19349663) ^ (bore_cell.z * 83492791) ^ (step_i * 977)) & 0x7FFFFFFF)
			if seed_val == 0:
				seed_val = 1
			var bore_res: Dictionary = grid.carve_crater(
				bore_pos, bore_r, bore_pwr, VoxelTypes.Element.NONE, seed_val, -dir, hit_vel, 0.0
			)
			overpen_destroyed += maxi(0, int(bore_res.get("destroyed_count", 0)))
		if overpen_destroyed > 0:
			out_events.append({
				"type": "overpenetration_bore",
				"pos": hit_pos,
				"dir": dir,
				"pen_tier": pen_tier,
				"depth": overpen_depth,
				"destroyed_count": overpen_destroyed,
			})

	return {
		"grade": grade,
		"splintered": splintered,
		"rebar_exposed": rebar_exposed,
		"steel_dented": steel_dented,
		"overpen_destroyed": overpen_destroyed,
	}
