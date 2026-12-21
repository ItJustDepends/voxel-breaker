class_name StructuralXrayView
extends Node3D

## Single-draw-call 3D Structural X-Ray overlay (F4).
## Renders load-bearing pillar stress beams (cyan -> amber gradient) and pulsing crimson-gold
## Keystone Leverage Markers on top high-leverage cells from VoxelKernel.compute_structural_xray()
## with a fast deterministic GDScript fallback when the native kernel is unavailable.
## Zero per-frame overhead when disabled.

const MAX_PILLAR_INSTANCES: int = 1000
const MAX_HOTSPOTS: int = 12
const MAX_TOTAL_INSTANCES: int = MAX_PILLAR_INSTANCES + MAX_HOTSPOTS
const REFRESH_DEBOUNCE_SEC: float = 0.25

const COL_STRESS_LOW := Color(0.14, 0.88, 1.0, 0.34)
const COL_STRESS_MID := Color(0.96, 0.86, 0.22, 0.50)
const COL_STRESS_HIGH := Color(1.0, 0.48, 0.10, 0.68)
const COL_HOTSPOT_A := Color(1.0, 0.16, 0.24, 0.90)
const COL_HOTSPOT_B := Color(1.0, 0.88, 0.22, 0.96)

var _built: bool = false
var _enabled: bool = false
var _dirty_pending: bool = false
var _refresh_cooldown: float = 0.0
var _time: float = 0.0

var _mm: MultiMesh = null
var _mm_inst: MultiMeshInstance3D = null
var _pillar_count: int = 0
var _hotspot_positions: PackedVector3Array = PackedVector3Array()
var _hotspot_voxel_size: float = VoxelTypes.GRID_VOXEL_SIZE
var _last_hotspot_count: int = 0


func _ready() -> void:
	_ensure_built()


func _ensure_built() -> void:
	if _built:
		return
	_built = true

	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.no_depth_test = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color.WHITE
	box.material = mat

	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = box
	_mm.instance_count = MAX_TOTAL_INSTANCES
	_mm.visible_instance_count = 0

	_mm_inst = MultiMeshInstance3D.new()
	_mm_inst.name = "XrayStressMM"
	_mm_inst.multimesh = _mm
	_mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mm_inst.custom_aabb = AABB(Vector3(-32.0, -2.0, -72.0), Vector3(64.0, 42.0, 96.0))
	add_child(_mm_inst)
	visible = false


func set_enabled(enabled: bool, grid: VoxelGrid = null) -> void:
	_ensure_built()
	if _enabled == enabled:
		if _enabled and grid != null and _dirty_pending:
			refresh_from_grid(grid)
		return
	_enabled = enabled
	visible = _enabled
	if not _enabled:
		_mm.visible_instance_count = 0
		_pillar_count = 0
		_hotspot_positions.clear()
		_last_hotspot_count = 0
		_dirty_pending = false
		return
	_refresh_cooldown = 0.0
	if grid != null:
		refresh_from_grid(grid)
	else:
		_dirty_pending = true


func is_enabled() -> bool:
	return _enabled


func mark_dirty() -> void:
	if _enabled:
		_dirty_pending = true


func get_visible_pillar_count() -> int:
	return _pillar_count


func get_visible_hotspot_count() -> int:
	return _last_hotspot_count


func tick(grid: VoxelGrid, dt: float) -> void:
	if not _enabled:
		return
	_time += dt
	if _refresh_cooldown > 0.0:
		_refresh_cooldown = maxf(0.0, _refresh_cooldown - dt)
	if _dirty_pending and _refresh_cooldown <= 0.0 and grid != null:
		refresh_from_grid(grid)

	if _last_hotspot_count <= 0:
		return
	var pulse: float = 0.5 + 0.5 * sin(_time * 8.5)
	var sc: float = _hotspot_voxel_size * lerpf(1.22, 1.56, pulse)
	var col: Color = COL_HOTSPOT_A.lerp(COL_HOTSPOT_B, pulse)
	var rot: Basis = Basis(Vector3.UP, _time * 2.2) * Basis(Vector3.RIGHT, 0.35 * sin(_time * 3.1))
	var hs_basis: Basis = rot * Basis.from_scale(Vector3.ONE * sc)
	for i: int in range(_last_hotspot_count):
		var slot: int = _pillar_count + i
		_mm.set_instance_transform(slot, Transform3D(hs_basis, _hotspot_positions[i]))
		_mm.set_instance_color(slot, col)


func refresh_from_grid(grid: VoxelGrid) -> void:
	_ensure_built()
	_dirty_pending = false
	_refresh_cooldown = REFRESH_DEBOUNCE_SEC
	if not _enabled or grid == null:
		_mm.visible_instance_count = 0
		_pillar_count = 0
		_hotspot_positions.clear()
		_last_hotspot_count = 0
		return

	var data: Dictionary = _query_xray_data(grid)
	var p_cells: PackedInt32Array = data.get("pillar_cells", PackedInt32Array())
	var p_stress: PackedFloat32Array = data.get("pillar_stress", PackedFloat32Array())
	var h_cells: PackedInt32Array = data.get("hotspot_cells", PackedInt32Array())

	var w: int = maxi(1, grid.width)
	var h: int = maxi(1, grid.height)
	var slice: int = w * h
	var vs: float = maxf(0.05, grid.voxel_size)
	_hotspot_voxel_size = vs
	var origin: Vector3 = grid.origin

	var p_total: int = p_cells.size()
	var stride: int = maxi(1, int(ceil(float(p_total) / float(MAX_PILLAR_INSTANCES))))
	var write_idx: int = 0
	var base_scale: Basis = Basis.from_scale(Vector3(vs * 0.88, vs * 1.04, vs * 0.88))

	var i: int = 0
	while i < p_total and write_idx < MAX_PILLAR_INSTANCES:
		var flat: int = p_cells[i]
		var cz: int = flat / slice
		var rem: int = flat - cz * slice
		var cy: int = rem / w
		var cx: int = rem - cy * w
		var wp := origin + Vector3((float(cx) + 0.5) * vs, (float(cy) + 0.5) * vs, (float(cz) + 0.5) * vs)
		var st: float = clampf(p_stress[i] if i < p_stress.size() else 0.5, 0.0, 1.0)
		var col: Color = COL_STRESS_LOW.lerp(COL_STRESS_MID, st * 2.0) if st < 0.5 else COL_STRESS_MID.lerp(COL_STRESS_HIGH, (st - 0.5) * 2.0)
		_mm.set_instance_transform(write_idx, Transform3D(base_scale, wp))
		_mm.set_instance_color(write_idx, col)
		write_idx += 1
		i += stride

	_pillar_count = write_idx
	_hotspot_positions.clear()
	var h_count: int = mini(h_cells.size(), MAX_HOTSPOTS)
	var hs_basis: Basis = Basis.from_scale(Vector3.ONE * (vs * 1.38))
	for k: int in range(h_count):
		var flat: int = h_cells[k]
		var cz: int = flat / slice
		var rem: int = flat - cz * slice
		var cy: int = rem / w
		var cx: int = rem - cy * w
		var wp := origin + Vector3((float(cx) + 0.5) * vs, (float(cy) + 0.5) * vs, (float(cz) + 0.5) * vs)
		_hotspot_positions.append(wp)
		_mm.set_instance_transform(_pillar_count + k, Transform3D(hs_basis, wp))
		_mm.set_instance_color(_pillar_count + k, COL_HOTSPOT_A)

	_last_hotspot_count = h_count
	_mm.visible_instance_count = _pillar_count + _last_hotspot_count


func _query_xray_data(grid: VoxelGrid) -> Dictionary:
	var kernel: Object = grid.get_kernel()
	if kernel != null and ClassDB.class_has_method(&"VoxelKernel", &"compute_structural_xray"):
		var res: Variant = kernel.call(
			&"compute_structural_xray",
			grid.materials,
			grid.flags,
			grid.width,
			grid.height,
			grid.depth,
			MAX_HOTSPOTS
		)
		if res is Dictionary:
			return res as Dictionary
	return _compute_xray_gdscript(grid, MAX_HOTSPOTS)


func _compute_xray_gdscript(grid: VoxelGrid, max_hotspots: int) -> Dictionary:
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var slice: int = w * h
	var mats: PackedByteArray = grid.materials
	var flags: PackedByteArray = grid.flags
	var p_cells := PackedInt32Array()
	var p_stress := PackedFloat32Array()
	var candidates: Array[Vector2i] = [] # x = flat_idx, y = leverage_score

	for cz: int in range(1, d - 1):
		var z_off: int = cz * slice
		for cx: int in range(1, w - 1):
			var col_mass: int = 0
			var first_y: int = -1
			for cy: int in range(1, h):
				var fi: int = z_off + cy * w + cx
				if mats[fi] != 0 and (flags[fi] & VoxelTypes.FLAG_TERRAIN) == 0:
					col_mass += 1
					if first_y < 0:
						first_y = cy
			if col_mass < 4 or first_y < 0:
				continue
			var above: int = col_mass
			for cy: int in range(first_y, h):
				var fi: int = z_off + cy * w + cx
				if mats[fi] == 0 or (flags[fi] & VoxelTypes.FLAG_TERRAIN) != 0:
					continue
				above -= 1
				if above < 3:
					break
				var horiz_nb: int = 0
				if mats[fi - 1] != 0:
					horiz_nb += 1
				if mats[fi + 1] != 0:
					horiz_nb += 1
				if mats[fi - slice] != 0:
					horiz_nb += 1
				if mats[fi + slice] != 0:
					horiz_nb += 1
				if horiz_nb <= 2:
					var stress: float = clampf(float(above) / 14.0, 0.15, 1.0)
					p_cells.append(fi)
					p_stress.append(stress)
					if cy <= first_y + 4 and horiz_nb <= 1:
						candidates.append(Vector2i(fi, above * (3 - horiz_nb)))

	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y > b.y)
	var h_cells := PackedInt32Array()
	var h_mass := PackedInt32Array()
	var picked: int = mini(candidates.size(), max_hotspots)
	for k: int in range(picked):
		h_cells.append(candidates[k].x)
		h_mass.append(candidates[k].y)

	return {
		"pillar_cells": p_cells,
		"pillar_stress": p_stress,
		"hotspot_cells": h_cells,
		"hotspot_mass": h_mass,
	}
