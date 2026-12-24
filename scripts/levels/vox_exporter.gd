class_name VoxExporter
extends RefCounted

# MagicaVoxel RIFF v150 (.vox) binary encoder for the In-Game Stage Editor.
# Pure RefCounted module (zero Node dependencies). Encodes sparse Godot Y-up
# {Vector3i: int} grids into deterministic MAIN -> SIZE + XYZI + RGBA binaries
# that round-trip 100% cleanly through CustomStageLoader & VoxImporter.

const _Loader := preload("res://scripts/levels/custom_stage_loader.gd")

const MAX_DIM_W: int = 96
const MAX_DIM_H: int = 64
const MAX_DIM_D: int = 128

static var _cached_palette: PackedColorArray = PackedColorArray()


static func build_palette_colors() -> PackedColorArray:
	if _cached_palette.size() == 256:
		return _cached_palette
	VoxelPalettes.ensure_initialized()
	var pal := PackedColorArray()
	pal.resize(256)
	pal[0] = Color(0.0, 0.0, 0.0, 0.0)
	for i: int in range(1, 256):
		pal[i] = Color(
			float(((i * 53) % 220) + 35) / 255.0,
			float(((i * 97) % 220) + 35) / 255.0,
			float(((i * 149) % 220) + 35) / 255.0,
			1.0
		)
	# Stamp registered architectural palette colors so nearest-color matching stays exact
	for mat_id: int in range(1, mini(240, VoxelPalettes._mat_color.size())):
		var col: Color = VoxelPalettes._mat_color[mat_id]
		if col.a > 0.01:
			pal[mat_id] = Color(col.r, col.g, col.b, 1.0)
	# Stamp documented legend tag colors (semantic 241..254 & architectural 14/17/22/25)
	for entry: Dictionary in _Loader.get_material_tag_legend():
		var pi: int = clampi(int(entry.get("palette_index", 0)), 1, 255)
		var hex: String = String(entry.get("color_hex", "#989CA0"))
		pal[pi] = Color.from_string(hex, pal[pi])
		pal[pi].a = 1.0
	_cached_palette = pal
	return _cached_palette


static func get_color_for_palette_index(palette_idx: int) -> Color:
	var pal: PackedColorArray = build_palette_colors()
	var idx: int = clampi(palette_idx, 1, 255)
	return pal[idx]


static func encode_sparse_grid(voxels: Dictionary, godot_size: Vector3i) -> PackedByteArray:
	var gw: int = clampi(godot_size.x, 1, MAX_DIM_W)
	var gh: int = clampi(godot_size.y, 1, MAX_DIM_H)
	var gd: int = clampi(godot_size.z, 1, MAX_DIM_D)

	# Collect in-bounds cells and sort deterministically by (z, y, x)
	var sorted_cells: Array[Vector3i] = []
	for key: Variant in voxels.keys():
		if not (key is Vector3i):
			continue
		var c: Vector3i = key
		var ci: int = int(voxels[key])
		if ci <= 0 or ci > 255:
			continue
		if c.x < 0 or c.x >= gw or c.y < 0 or c.y >= gh or c.z < 0 or c.z >= gd:
			continue
		sorted_cells.append(c)
	sorted_cells.sort_custom(_compare_cell_order)

	# MagicaVoxel Z-up SIZE chunk: (sx = W, sy = D, sz = H)
	var size_chunk := StreamPeerBuffer.new()
	size_chunk.big_endian = false
	size_chunk.put_32(gw)
	size_chunk.put_32(gd)
	size_chunk.put_32(gh)

	# XYZI chunk: swizzle Godot (x, y_up, z_front) -> MagicaVoxel (x, D - 1 - z, y)
	var xyzi_chunk := StreamPeerBuffer.new()
	xyzi_chunk.big_endian = false
	xyzi_chunk.put_32(sorted_cells.size())
	for c: Vector3i in sorted_cells:
		var mv_x: int = clampi(c.x, 0, 255)
		var mv_y: int = clampi((gd - 1) - c.z, 0, 255)
		var mv_z: int = clampi(c.y, 0, 255)
		var ci: int = clampi(int(voxels[c]), 1, 255)
		xyzi_chunk.put_u8(mv_x)
		xyzi_chunk.put_u8(mv_y)
		xyzi_chunk.put_u8(mv_z)
		xyzi_chunk.put_u8(ci)

	# RGBA chunk: standard 256 x 4 = 1024 bytes (entries 0..254 map to palette 1..255)
	var pal: PackedColorArray = build_palette_colors()
	var rgba_chunk := StreamPeerBuffer.new()
	rgba_chunk.big_endian = false
	for i: int in range(1, 256):
		var col: Color = pal[i]
		rgba_chunk.put_u8(clampi(int(roundf(col.r * 255.0)), 0, 255))
		rgba_chunk.put_u8(clampi(int(roundf(col.g * 255.0)), 0, 255))
		rgba_chunk.put_u8(clampi(int(roundf(col.b * 255.0)), 0, 255))
		rgba_chunk.put_u8(clampi(int(roundf(col.a * 255.0)), 0, 255))
	rgba_chunk.put_u8(0)
	rgba_chunk.put_u8(0)
	rgba_chunk.put_u8(0)
	rgba_chunk.put_u8(0)

	var children_len: int = (
		(12 + size_chunk.get_size())
		+ (12 + xyzi_chunk.get_size())
		+ (12 + rgba_chunk.get_size())
	)
	var out := StreamPeerBuffer.new()
	out.big_endian = false
	out.put_data("VOX ".to_utf8_buffer())
	out.put_32(150)
	out.put_data("MAIN".to_utf8_buffer())
	out.put_32(0)
	out.put_32(children_len)

	_write_chunk(out, "SIZE", size_chunk.data_array)
	_write_chunk(out, "XYZI", xyzi_chunk.data_array)
	_write_chunk(out, "RGBA", rgba_chunk.data_array)
	return out.data_array


static func write_vox_file(path: String, bytes: PackedByteArray) -> Dictionary:
	var clean: String = path.strip_edges()
	if clean.is_empty() or clean.find("..") >= 0 or not clean.to_lower().ends_with(".vox"):
		return {"ok": false, "error": "Invalid .vox target path", "path": clean, "size_bytes": 0}
	if bytes.is_empty():
		return {"ok": false, "error": "Empty .vox payload", "path": clean, "size_bytes": 0}
	var dir_path: String = clean.get_base_dir()
	if not dir_path.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	var f: FileAccess = FileAccess.open(clean, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Failed to open file for writing: %s" % clean, "path": clean, "size_bytes": 0}
	f.store_buffer(bytes)
	f.close()
	return {"ok": true, "error": "", "path": clean, "size_bytes": bytes.size()}


static func _write_chunk(out: StreamPeerBuffer, chunk_id: String, content: PackedByteArray) -> void:
	out.put_data(chunk_id.to_utf8_buffer())
	out.put_32(content.size())
	out.put_32(0)
	out.put_data(content)


static func _compare_cell_order(a: Vector3i, b: Vector3i) -> bool:
	if a.z != b.z:
		return a.z < b.z
	if a.y != b.y:
		return a.y < b.y
	return a.x < b.x
