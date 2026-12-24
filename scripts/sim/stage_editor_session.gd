class_name StageEditorSession
extends RefCounted

# In-Game 3D Voxel Stage Editor Backend Session (Milestone 13).
# Pure RefCounted model (zero Node dependencies) managing a 32x24x32 editable
# sparse voxel canvas, 4 brush modes, X-mirror symmetry, 32-step undo/redo,
# 10 semantic material tags, .vox binary export, and user://custom_stages/ saving.

const _Loader := preload("res://scripts/levels/custom_stage_loader.gd")
const _Exporter := preload("res://scripts/levels/vox_exporter.gd")

const CANVAS_W: int = 32
const CANVAS_H: int = 24
const CANVAS_D: int = 32
const CANVAS_SIZE: Vector3i = Vector3i(CANVAS_W, CANVAS_H, CANVAS_D)
const MAX_UNDO_STEPS: int = 32

enum Brush {
	SINGLE = 0,
	CUBE_3X3 = 1,
	BOX_FILL = 2,
	ERASE = 3,
}

const BRUSH_NAMES: PackedStringArray = [
	"Single",
	"3x3 Cube",
	"Box Fill",
	"Erase",
]

var brush: int = Brush.SINGLE
var active_palette_idx: int = 22 # Stone masonry default
var x_mirror: bool = false
var cursor_cell: Vector3i = Vector3i(16, 2, 16)
var box_anchor: Vector3i = Vector3i(-1, -1, -1)
var stage_name: String = "My Custom Stage"
var dirty: bool = false

var _voxels: Dictionary = {} # Vector3i -> int (palette_idx 1..255)
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
var _render_cache: Array[Dictionary] = []
var _render_dirty: bool = true


func _init(with_starter: bool = true) -> void:
	if with_starter:
		seed_starter_structure()
		_undo_stack.clear()
		_redo_stack.clear()
		dirty = false


func get_canvas_size() -> Vector3i:
	return CANVAS_SIZE


func get_material_tags() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in _Loader.get_material_tag_legend():
		var copy: Dictionary = entry.duplicate()
		var pi: int = int(copy.get("palette_index", 22))
		copy["color"] = _Exporter.get_color_for_palette_index(pi)
		out.append(copy)
	return out


func set_brush(next_brush: int) -> void:
	brush = clampi(next_brush, Brush.SINGLE, Brush.ERASE)
	if brush != Brush.BOX_FILL:
		box_anchor = Vector3i(-1, -1, -1)


func set_material_palette_index(palette_idx: int) -> void:
	active_palette_idx = clampi(palette_idx, 1, 255)


func set_x_mirror(enabled: bool) -> void:
	x_mirror = enabled


func set_cursor(cell: Vector3i) -> Vector3i:
	cursor_cell = _clamp_cell(cell)
	return cursor_cell


func is_in_bounds(cell: Vector3i) -> bool:
	return (
		cell.x >= 0 and cell.x < CANVAS_W
		and cell.y >= 0 and cell.y < CANVAS_H
		and cell.z >= 0 and cell.z < CANVAS_D
	)


func get_mirror_cell(cell: Vector3i) -> Vector3i:
	return Vector3i((CANVAS_W - 1) - cell.x, cell.y, cell.z)


func get_voxel(cell: Vector3i) -> int:
	return int(_voxels.get(cell, 0))


func can_undo() -> bool:
	return not _undo_stack.is_empty()


func can_redo() -> bool:
	return not _redo_stack.is_empty()


func paint_at(cell: Vector3i) -> int:
	if not is_in_bounds(cell):
		return 0
	if brush == Brush.BOX_FILL:
		if box_anchor.x < 0:
			box_anchor = cell
			return 0
		var anchor: Vector3i = box_anchor
		box_anchor = Vector3i(-1, -1, -1)
		return fill_box(anchor, cell, active_palette_idx)

	var target_val: int = 0 if brush == Brush.ERASE else active_palette_idx
	var cells: Array[Vector3i] = _gather_brush_cells(cell, brush == Brush.CUBE_3X3)
	return _apply_cell_writes(cells, target_val)


func erase_at(cell: Vector3i) -> int:
	if not is_in_bounds(cell):
		return 0
	var cells: Array[Vector3i] = _gather_brush_cells(cell, brush == Brush.CUBE_3X3)
	return _apply_cell_writes(cells, 0)


func fill_box(a: Vector3i, b: Vector3i, palette_idx: int = -1) -> int:
	var ca: Vector3i = _clamp_cell(a)
	var cb: Vector3i = _clamp_cell(b)
	var x0: int = mini(ca.x, cb.x)
	var x1: int = maxi(ca.x, cb.x)
	var y0: int = mini(ca.y, cb.y)
	var y1: int = maxi(ca.y, cb.y)
	var z0: int = mini(ca.z, cb.z)
	var z1: int = maxi(ca.z, cb.z)

	var target_val: int = active_palette_idx if palette_idx < 0 else clampi(palette_idx, 0, 255)
	if palette_idx < 0 and brush == Brush.ERASE:
		target_val = 0

	var cells: Array[Vector3i] = []
	for z: int in range(z0, z1 + 1):
		for y: int in range(y0, y1 + 1):
			for x: int in range(x0, x1 + 1):
				cells.append(Vector3i(x, y, z))
	return _apply_cell_writes(cells, target_val)


func clear_canvas() -> void:
	if _voxels.is_empty():
		return
	_push_undo_snapshot()
	_voxels.clear()
	box_anchor = Vector3i(-1, -1, -1)
	dirty = true
	_render_dirty = true


func seed_starter_structure() -> void:
	if not _voxels.is_empty():
		_push_undo_snapshot()
	_voxels.clear()
	box_anchor = Vector3i(-1, -1, -1)

	# Base stone courtyard plinth (y = 0..1, x = 4..27, z = 6..25)
	_stamp_box_raw(4, 0, 6, 27, 1, 25, 22)
	# Twin masonry flank walls & front arched gatehouse (z = 21..23)
	_stamp_box_raw(6, 2, 10, 8, 10, 23, 22)
	_stamp_box_raw(23, 2, 10, 25, 10, 23, 22)
	_stamp_box_raw(9, 2, 10, 22, 11, 12, 22)
	_stamp_box_raw(9, 7, 21, 22, 10, 23, 14) # Timber bridge arch lintel
	_stamp_box_raw(12, 8, 23, 19, 9, 23, 17) # Front glass skylight strip
	_stamp_box_raw(6, 11, 10, 25, 11, 12, 25) # Steel rear parapet cap
	# Two 2x2x2 Weak-Point Cores (243 Magenta left, 244 Cyan right)
	_stamp_box_raw(10, 3, 15, 11, 4, 16, 243)
	_stamp_box_raw(20, 3, 15, 21, 4, 16, 244)
	# 1 Magma Turret (254) on central bridge + 2 Fuel Barrels (241) + Fire Infuser (250)
	_voxels[Vector3i(15, 11, 22)] = 254
	_stamp_box_raw(10, 2, 24, 11, 3, 24, 241)
	_stamp_box_raw(20, 2, 24, 21, 3, 24, 241)
	_voxels[Vector3i(15, 2, 25)] = 250

	dirty = true
	_render_dirty = true


func undo() -> bool:
	if _undo_stack.is_empty():
		return false
	_redo_stack.append(_voxels.duplicate())
	if _redo_stack.size() > MAX_UNDO_STEPS:
		_redo_stack.pop_front()
	_voxels = _undo_stack.pop_back()
	dirty = true
	_render_dirty = true
	return true


func redo() -> bool:
	if _redo_stack.is_empty():
		return false
	_undo_stack.append(_voxels.duplicate())
	if _undo_stack.size() > MAX_UNDO_STEPS:
		_undo_stack.pop_front()
	_voxels = _redo_stack.pop_back()
	dirty = true
	_render_dirty = true
	return true


func export_vox_bytes() -> PackedByteArray:
	return _Exporter.encode_sparse_grid(_voxels, CANVAS_SIZE)


func save_to_custom_stages(p_stage_name: String = "") -> Dictionary:
	var label: String = p_stage_name.strip_edges()
	if label.is_empty():
		label = stage_name.strip_edges()
	if label.is_empty():
		label = "Custom Stage"
	stage_name = label

	var bytes: PackedByteArray = export_vox_bytes()
	var check: Dictionary = _Loader.validate_vox_bytes(bytes)
	if not bool(check.get("ok", false)):
		return {
			"ok": false,
			"error": String(check.get("error", "Stage failed validation")),
			"path": "",
			"file_name": "",
			"size_bytes": 0,
			"stage_name": label,
		}

	var slug: String = _slugify_name(label)
	var file_name: String = slug + ".vox"
	var full_path: String = _Loader.CUSTOM_STAGES_DIR.path_join(file_name)
	var wr: Dictionary = _Exporter.write_vox_file(full_path, bytes)
	if not bool(wr.get("ok", false)):
		return {
			"ok": false,
			"error": String(wr.get("error", "Write failed")),
			"path": full_path,
			"file_name": file_name,
			"size_bytes": 0,
			"stage_name": label,
		}
	dirty = false
	return {
		"ok": true,
		"error": "",
		"path": full_path,
		"file_name": file_name,
		"size_bytes": int(wr.get("size_bytes", bytes.size())),
		"stage_name": label,
	}


func get_render_cells() -> Array[Dictionary]:
	if not _render_dirty:
		return _render_cache
	_render_cache.clear()
	var pal: PackedColorArray = _Exporter.build_palette_colors()
	for key: Variant in _voxels.keys():
		var c: Vector3i = key
		var pi: int = clampi(int(_voxels[key]), 1, 255)
		_render_cache.append({
			"cell": c,
			"color": pal[pi],
			"palette_idx": pi,
		})
	_render_dirty = false
	return _render_cache


func get_stats() -> Dictionary:
	var core_voxels: int = 0
	var turret_count: int = 0
	var explosive_count: int = 0
	for val: Variant in _voxels.values():
		var pi: int = int(val)
		if pi == 243 or pi == 244:
			core_voxels += 1
		elif pi == 254:
			turret_count += 1
		elif pi == 241 or pi == 242:
			explosive_count += 1
	return {
		"voxel_count": _voxels.size(),
		"core_voxels": core_voxels,
		"core_count": int(ceil(float(core_voxels) / 8.0)) if core_voxels > 0 else 0,
		"turret_count": turret_count,
		"explosive_count": explosive_count,
		"undo_depth": _undo_stack.size(),
		"redo_depth": _redo_stack.size(),
		"brush": brush,
		"brush_name": BRUSH_NAMES[clampi(brush, 0, BRUSH_NAMES.size() - 1)],
		"palette_idx": active_palette_idx,
		"x_mirror": x_mirror,
		"canvas_size": CANVAS_SIZE,
		"valid_for_test": _voxels.size() > 0,
	}


func _gather_brush_cells(center: Vector3i, is_cube_3x3: bool) -> Array[Vector3i]:
	var cells: Array[Vector3i] = []
	if not is_cube_3x3:
		cells.append(center)
		return cells
	for dz: int in range(-1, 2):
		for dy: int in range(-1, 2):
			for dx: int in range(-1, 2):
				var c := Vector3i(center.x + dx, center.y + dy, center.z + dz)
				if is_in_bounds(c):
					cells.append(c)
	return cells


func _apply_cell_writes(cells: Array[Vector3i], target_val: int) -> int:
	var unique_targets: Dictionary = {}
	for c: Vector3i in cells:
		if is_in_bounds(c):
			unique_targets[c] = true
			if x_mirror:
				var mc: Vector3i = get_mirror_cell(c)
				if is_in_bounds(mc):
					unique_targets[mc] = true

	var changed: Array[Vector3i] = []
	for key: Variant in unique_targets.keys():
		var c: Vector3i = key
		if int(_voxels.get(c, 0)) != target_val:
			changed.append(c)
	if changed.is_empty():
		return 0

	_push_undo_snapshot()
	for c: Vector3i in changed:
		if target_val <= 0:
			_voxels.erase(c)
		else:
			_voxels[c] = target_val
	dirty = true
	_render_dirty = true
	return changed.size()


func _push_undo_snapshot() -> void:
	_undo_stack.append(_voxels.duplicate())
	if _undo_stack.size() > MAX_UNDO_STEPS:
		_undo_stack.pop_front()
	_redo_stack.clear()


func _stamp_box_raw(x0: int, y0: int, z0: int, x1: int, y1: int, z1: int, pi: int) -> void:
	for z: int in range(maxi(0, z0), mini(CANVAS_D - 1, z1) + 1):
		for y: int in range(maxi(0, y0), mini(CANVAS_H - 1, y1) + 1):
			for x: int in range(maxi(0, x0), mini(CANVAS_W - 1, x1) + 1):
				_voxels[Vector3i(x, y, z)] = pi


func _clamp_cell(c: Vector3i) -> Vector3i:
	return Vector3i(
		clampi(c.x, 0, CANVAS_W - 1),
		clampi(c.y, 0, CANVAS_H - 1),
		clampi(c.z, 0, CANVAS_D - 1)
	)


static func _slugify_name(raw: String) -> String:
	var low: String = raw.to_lower()
	var out: String = ""
	for i: int in range(low.length()):
		var ch: String = low.substr(i, 1)
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif (ch == " " or ch == "-" or ch == "_") and not out.ends_with("_") and not out.is_empty():
			out += "_"
	out = out.trim_suffix("_")
	if out.length() > 40:
		out = out.substr(0, 40)
	return out if not out.is_empty() else "custom_stage"
