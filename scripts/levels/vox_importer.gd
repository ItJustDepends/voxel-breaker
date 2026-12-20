class_name VoxImporter
extends RefCounted

const _Kit := preload("res://scripts/levels/diorama_kit.gd")

# Zero-dependency MagicaVoxel (.vox RIFF v150+) binary importer for custom stages
# and future Steam Workshop dioramas. Supports SIZE, XYZI, RGBA, and nTRN/nSHP
# scene-graph transforms with Z-up -> Godot Y-up swizzle and semantic slots 240..255.

const SEMANTIC_PALETTE_MAP: Dictionary = {
	240: VoxelPalettes.MAT_BEDROCK,
	241: VoxelPalettes.MAT_FUEL_BARREL,
	242: VoxelPalettes.MAT_PROPANE_SILO,
	243: VoxelPalettes.MAT_CORE_MAGENTA,
	244: VoxelPalettes.MAT_CORE_CYAN,
	245: VoxelPalettes.MAT_SHIELD_GEN_A,
	246: VoxelPalettes.MAT_SHIELD_GEN_B,
	247: VoxelPalettes.MAT_LOCK_NODE,
	248: VoxelPalettes.MAT_VAULT_GATE,
	249: VoxelPalettes.MAT_REGEN_CRYSTAL,
	250: VoxelPalettes.MAT_INFUSER_FIRE,
	251: VoxelPalettes.MAT_INFUSER_FROST,
	252: VoxelPalettes.MAT_INFUSER_VOLT,
	253: VoxelPalettes.MAT_PRISM,
	254: VoxelPalettes.MAT_TURRET,
	255: VoxelPalettes.MAT_MAGMA_SLAG,
}


static func load_from_file(path: String, grid: VoxelGrid) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "File not found: %s" % path}
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return {"ok": false, "error": "Empty .vox file: %s" % path}
	return load_from_bytes(bytes, grid)


static func load_from_bytes(bytes: PackedByteArray, grid: VoxelGrid) -> Dictionary:
	VoxelPalettes.ensure_initialized()
	if bytes.size() < 20:
		return {"ok": false, "error": "Truncated .vox header"}

	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.data_array = bytes

	var magic: String = sp.get_utf8_string(4)
	if magic != "VOX ":
		return {"ok": false, "error": "Invalid VOX magic: %s" % magic}
	var version: int = sp.get_32()
	if version < 150:
		return {"ok": false, "error": "Unsupported VOX version: %d" % version}

	var main_id: String = sp.get_utf8_string(4)
	if main_id != "MAIN":
		return {"ok": false, "error": "Expected MAIN chunk, got %s" % main_id}
	var main_content: int = sp.get_32()
	var main_children: int = sp.get_32()
	sp.seek(sp.get_position() + main_content)
	var end_pos: int = mini(bytes.size(), sp.get_position() + main_children)

	var model_sizes: Array[Vector3i] = []
	var model_voxels: Array[Array] = []
	var palette: PackedColorArray = _default_palette()
	var trn_offsets: Dictionary = {} # node_id -> Vector3i (MagicaVoxel Z-up translation)
	var trn_children: Dictionary = {} # node_id -> child_id
	var shp_models: Dictionary = {} # node_id -> model_id

	while sp.get_position() + 12 <= end_pos:
		var cid: String = sp.get_utf8_string(4)
		var content_len: int = sp.get_32()
		var children_len: int = sp.get_32()
		var next_chunk: int = sp.get_position() + content_len + children_len

		match cid:
			"SIZE":
				var sx: int = sp.get_32()
				var sy: int = sp.get_32()
				var sz: int = sp.get_32()
				model_sizes.append(Vector3i(sx, sy, sz))
			"XYZI":
				var n: int = sp.get_32()
				var vox: Array[Vector4i] = []
				vox.resize(n)
				for i: int in range(n):
					var vx: int = sp.get_u8()
					var vy: int = sp.get_u8()
					var vz: int = sp.get_u8()
					var ci: int = sp.get_u8()
					vox[i] = Vector4i(vx, vy, vz, ci)
				model_voxels.append(vox)
			"RGBA":
				for i: int in range(1, 256):
					var r: int = sp.get_u8()
					var g: int = sp.get_u8()
					var b: int = sp.get_u8()
					var a: int = sp.get_u8()
					palette[i] = Color(float(r) / 255.0, float(g) / 255.0, float(b) / 255.0, float(a) / 255.0)
			"nTRN":
				var node_id: int = sp.get_32()
				_skip_vox_dict(sp)
				var child_id: int = sp.get_32()
				var _reserved: int = sp.get_32()
				var _layer_id: int = sp.get_32()
				var num_frames: int = sp.get_32()
				var offset := Vector3i.ZERO
				for f: int in range(num_frames):
					var fdict: Dictionary = _read_vox_dict(sp)
					if f == 0 and fdict.has("_t"):
						var parts: PackedStringArray = str(fdict["_t"]).split(" ")
						if parts.size() >= 3:
							offset = Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))
				trn_offsets[node_id] = offset
				trn_children[node_id] = child_id
			"nSHP":
				var node_id: int = sp.get_32()
				_skip_vox_dict(sp)
				var num_models: int = sp.get_32()
				if num_models > 0:
					var mid: int = sp.get_32()
					_skip_vox_dict(sp)
					shp_models[node_id] = mid

		sp.seek(mini(end_pos, next_chunk))

	if model_voxels.is_empty():
		return {"ok": false, "error": "No XYZI voxel chunks found"}

	# Build per-model offset map from nTRN -> nSHP links (if present)
	var model_offsets: Dictionary = {}
	for trn_id: Variant in trn_children.keys():
		var child_id: int = int(trn_children[trn_id])
		if shp_models.has(child_id):
			model_offsets[int(shp_models[child_id])] = trn_offsets.get(trn_id, Vector3i.ZERO)

	# Precompute palette -> MaterialDef ID lookup (0..255)
	var pal_to_mat := PackedByteArray()
	pal_to_mat.resize(256)
	pal_to_mat.fill(0)
	for ci: int in range(1, 256):
		if SEMANTIC_PALETTE_MAP.has(ci):
			pal_to_mat[ci] = int(SEMANTIC_PALETTE_MAP[ci])
		else:
			pal_to_mat[ci] = VoxelPalettes.find_nearest_architectural_mat(palette[ci])

	# Stamp mandatory y = 0 Bedrock floor + flat player infield safety apron before placing model
	grid.clear()
	grid.begin_bulk_edit()
	grid.fill_box(0, 0, 0, grid.width - 1, 0, grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	grid.fill_box(0, 1, _Kit.FOUL_LINE_Z_CELL, grid.width - 1, 1, grid.depth - 1, VoxelPalettes.MAT_COBBLE)

	var placed: int = 0
	var max_y_placed: int = 1
	var highest_cell := Vector3i(grid.width / 2, 4, 32)
	var has_vault_gate: bool = false
	var has_lock_node: bool = false

	for m_idx: int in range(model_voxels.size()):
		var sz: Vector3i = model_sizes[m_idx] if m_idx < model_sizes.size() else Vector3i(32, 32, 24)
		var off: Vector3i = model_offsets.get(m_idx, Vector3i.ZERO)
		# Center model in X, anchor above Bedrock (y = 1), place inside diorama Z (z = 12..78)
		var base_x: int = (grid.width - sz.x) / 2 + off.x
		var base_y: int = 1 + maxi(0, off.z)
		var base_z: int = clampi(44 - sz.y / 2 - off.y, 4, _Kit.FOUL_LINE_Z_CELL - 4)
		var vox_list: Array = model_voxels[m_idx]

		for entry: Variant in vox_list:
			var v: Vector4i = entry
			# MagicaVoxel Z-up -> Godot Y-up swizzle (front faces +Z toward batter)
			var gx: int = base_x + v.x
			var gy: int = base_y + v.z
			var gz: int = base_z + (sz.y - 1 - v.y)
			if gx < 0 or gx >= grid.width or gy < 1 or gy >= grid.height or gz < 0 or gz >= _Kit.FOUL_LINE_Z_CELL:
				continue
			var mat_id: int = pal_to_mat[clampi(v.w, 1, 255)]
			if mat_id == 0:
				continue
			if mat_id == VoxelPalettes.MAT_VAULT_GATE or mat_id == VoxelPalettes.MAT_LOCK_NODE:
				if mat_id == VoxelPalettes.MAT_VAULT_GATE:
					has_vault_gate = true
				else:
					has_lock_node = true
				_Kit.fill_box_grouped(grid, gx, gy, gz, gx, gy, gz, mat_id, 1, false)
			elif mat_id == VoxelPalettes.MAT_SHIELD_GEN_A or mat_id == VoxelPalettes.MAT_SHIELD_GEN_B:
				var gid: int = 1 if mat_id == VoxelPalettes.MAT_SHIELD_GEN_A else 2
				_Kit.fill_box_grouped(grid, gx, gy, gz, gx, gy, gz, mat_id, gid, false)
			else:
				grid.set_voxel(gx, gy, gz, mat_id)
			placed += 1
			if gy >= max_y_placed:
				max_y_placed = gy
				highest_cell = Vector3i(gx, gy, gz)

	# Safety: guarantee >= 1 Weak-Point Core exists and prevent softlocked Vault Gates
	if grid.total_cores <= 0:
		var cx: int = clampi(highest_cell.x, 2, grid.width - 3)
		var cy: int = clampi(highest_cell.y, 2, grid.height - 3)
		var cz: int = clampi(highest_cell.z, 2, _Kit.FOUL_LINE_Z_CELL - 4)
		grid.fill_box(cx, cy, cz, cx + 1, cy + 1, cz + 1, VoxelPalettes.MAT_CORE_MAGENTA)
	if has_vault_gate and not has_lock_node:
		_Kit.place_lock_node(grid, grid.width / 2, 1, _Kit.FOUL_LINE_Z_CELL - 6, 1)

	grid.end_bulk_edit()
	return {
		"ok": true,
		"version": version,
		"models": model_voxels.size(),
		"voxels_placed": placed,
		"cores": grid.total_cores,
	}


# Minimal binary .vox encoder helper for unit tests & Workshop template export.
static func encode_minimal_vox(size: Vector3i, voxels: Array[Vector4i]) -> PackedByteArray:
	var size_chunk := StreamPeerBuffer.new()
	size_chunk.big_endian = false
	size_chunk.put_32(size.x)
	size_chunk.put_32(size.y)
	size_chunk.put_32(size.z)

	var xyzi_chunk := StreamPeerBuffer.new()
	xyzi_chunk.big_endian = false
	xyzi_chunk.put_32(voxels.size())
	for v: Vector4i in voxels:
		xyzi_chunk.put_u8(clampi(v.x, 0, 255))
		xyzi_chunk.put_u8(clampi(v.y, 0, 255))
		xyzi_chunk.put_u8(clampi(v.z, 0, 255))
		xyzi_chunk.put_u8(clampi(v.w, 1, 255))

	var children_len: int = (12 + size_chunk.get_size()) + (12 + xyzi_chunk.get_size())
	var out := StreamPeerBuffer.new()
	out.big_endian = false
	out.put_data("VOX ".to_utf8_buffer())
	out.put_32(150)
	out.put_data("MAIN".to_utf8_buffer())
	out.put_32(0)
	out.put_32(children_len)
	out.put_data("SIZE".to_utf8_buffer())
	out.put_32(size_chunk.get_size())
	out.put_32(0)
	out.put_data(size_chunk.data_array)
	out.put_data("XYZI".to_utf8_buffer())
	out.put_32(xyzi_chunk.get_size())
	out.put_32(0)
	out.put_data(xyzi_chunk.data_array)
	return out.data_array


static func _read_vox_dict(sp: StreamPeerBuffer) -> Dictionary:
	var out: Dictionary = {}
	var count: int = sp.get_32()
	for _i: int in range(count):
		var kl: int = sp.get_32()
		var k: String = sp.get_utf8_string(kl)
		var vl: int = sp.get_32()
		var v: String = sp.get_utf8_string(vl)
		out[k] = v
	return out


static func _skip_vox_dict(sp: StreamPeerBuffer) -> void:
	var count: int = sp.get_32()
	for _i: int in range(count):
		var kl: int = sp.get_32()
		sp.seek(sp.get_position() + kl)
		var vl: int = sp.get_32()
		sp.seek(sp.get_position() + vl)


static func _default_palette() -> PackedColorArray:
	var pal := PackedColorArray()
	pal.resize(256)
	pal[0] = Color(0.0, 0.0, 0.0, 0.0)
	for i: int in range(1, 256):
		var r: float = float(((i * 53) % 220) + 35) / 255.0
		var g: float = float(((i * 97) % 220) + 35) / 255.0
		var b: float = float(((i * 149) % 220) + 35) / 255.0
		pal[i] = Color(r, g, b, 1.0)
	return pal
