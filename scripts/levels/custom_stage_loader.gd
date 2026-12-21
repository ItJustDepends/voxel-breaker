class_name CustomStageLoader
extends RefCounted

# F6 Custom .vox Stage Loader & Workshop Validation Bridge.
# Wraps VoxImporter with strict byte/dimension validation (<= 4 MiB, <= 96x64x128),
# semantic material tag documentation, local user://custom_stages/ discovery,
# safety guarantees (y=0 bedrock, clear infield, >=1 Core, +Z-clear Called Shot),
# and a built-in starter sample .vox stage generator.

const _Vox := preload("res://scripts/levels/vox_importer.gd")
const _Kit := preload("res://scripts/levels/diorama_kit.gd")

const CUSTOM_STAGES_DIR: String = "user://custom_stages"
const MAX_VOX_BYTES: int = 4 * 1024 * 1024 # 4 MiB hard cap
const MAX_GRID_W: int = 96
const MAX_GRID_H: int = 64
const MAX_GRID_D: int = 128


static func get_material_tag_legend() -> Array[Dictionary]:
	return [
		{"tag": "Core (Magenta)", "palette_index": 243, "color_hex": "#FF14B4", "role": "Weak-Point Core objective (place as 2x2x2 cluster)"},
		{"tag": "Core (Cyan)", "palette_index": 244, "color_hex": "#00F0FF", "role": "Weak-Point Core objective (place as 2x2x2 cluster)"},
		{"tag": "Turret", "palette_index": 254, "color_hex": "#E83C1E", "role": "Adversarial Magma Turret firing core (+Z muzzle)"},
		{"tag": "Shield Gen", "palette_index": 245, "color_hex": "#22E88A", "role": "Shield Generator A (246 = Group B)"},
		{"tag": "Explosive", "palette_index": 241, "color_hex": "#E63E2C", "role": "Fuel Barrel (242 = Propane Silo chain blast)"},
		{"tag": "Infuser", "palette_index": 250, "color_hex": "#FF5818", "role": "Fire Infuser (251 = Frost, 252 = Volt, 253 = Prism)"},
		{"tag": "Wood", "palette_index": 14, "color_hex": "#B47E4E", "role": "Flammable Timber (matched by warm brown RGBA)"},
		{"tag": "Stone", "palette_index": 22, "color_hex": "#989CA0", "role": "Load-Bearing Masonry (matched by neutral gray RGBA)"},
		{"tag": "Steel", "palette_index": 25, "color_hex": "#8593A6", "role": "Conductive Armored Steel (matched by blue-gray RGBA)"},
		{"tag": "Glass", "palette_index": 17, "color_hex": "#B8E8FF", "role": "Fragile Skylight Glass (matched by pale cyan RGBA)"},
	]


static func validate_vox_bytes(bytes: PackedByteArray) -> Dictionary:
	var fail_base: Dictionary = {
		"ok": false,
		"error": "",
		"size": Vector3i.ZERO,
		"voxel_count": 0,
		"core_count": 0,
		"turret_count": 0,
	}
	if bytes.is_empty():
		fail_base["error"] = "Empty .vox payload"
		return fail_base
	if bytes.size() > MAX_VOX_BYTES:
		fail_base["error"] = "File exceeds 4 MiB limit (%d bytes)" % bytes.size()
		return fail_base
	if bytes.size() < 20:
		fail_base["error"] = "Truncated .vox RIFF header"
		return fail_base

	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.data_array = bytes

	var magic: String = sp.get_utf8_string(4)
	if magic != "VOX ":
		fail_base["error"] = "Invalid RIFF magic (expected 'VOX ')"
		return fail_base
	var version: int = sp.get_32()
	if version < 150:
		fail_base["error"] = "Unsupported VOX version: %d" % version
		return fail_base
	var main_id: String = sp.get_utf8_string(4)
	if main_id != "MAIN":
		fail_base["error"] = "Missing MAIN RIFF chunk"
		return fail_base
	var main_content: int = sp.get_32()
	var main_children: int = sp.get_32()
	if main_content < 0 or main_children < 0 or sp.get_position() + main_content > bytes.size():
		fail_base["error"] = "Corrupt MAIN chunk bounds"
		return fail_base

	sp.seek(sp.get_position() + main_content)
	var end_pos: int = mini(bytes.size(), sp.get_position() + main_children)
	return _scan_vox_chunks(sp, end_pos, fail_base)


static func _scan_vox_chunks(
	sp: StreamPeerBuffer,
	end_pos: int,
	fail_base: Dictionary
) -> Dictionary:
	var max_w: int = 0
	var max_h: int = 0
	var max_d: int = 0
	var voxel_count: int = 0
	var turret_count: int = 0
	var core_cells: Dictionary = {}

	while sp.get_position() + 12 <= end_pos:
		var cid: String = sp.get_utf8_string(4)
		var content_len: int = sp.get_32()
		var children_len: int = sp.get_32()
		if content_len < 0 or children_len < 0:
			fail_base["error"] = "Negative chunk length in '%s'" % cid
			return fail_base
		var chunk_start: int = sp.get_position()
		var next_chunk: int = chunk_start + content_len + children_len
		if next_chunk > end_pos:
			fail_base["error"] = "Truncated '%s' chunk" % cid
			return fail_base

		if cid == "SIZE":
			if content_len < 12:
				fail_base["error"] = "Truncated SIZE chunk"
				return fail_base
			var sx: int = sp.get_32()
			var sy: int = sp.get_32() # MagicaVoxel Y = depth
			var sz: int = sp.get_32() # MagicaVoxel Z = height
			if sx <= 0 or sy <= 0 or sz <= 0:
				fail_base["error"] = "Non-positive model dimensions (%d,%d,%d)" % [sx, sz, sy]
				return fail_base
			if sx > MAX_GRID_W or sz > MAX_GRID_H or sy > MAX_GRID_D:
				fail_base["error"] = "Model (%dx%dx%d) exceeds max 96x64x128" % [sx, sz, sy]
				return fail_base
			max_w = maxi(max_w, sx)
			max_h = maxi(max_h, sz)
			max_d = maxi(max_d, sy)
		elif cid == "XYZI":
			if content_len < 4:
				fail_base["error"] = "Truncated XYZI chunk"
				return fail_base
			var n: int = sp.get_32()
			if n < 0 or 4 + n * 4 > content_len:
				fail_base["error"] = "Corrupt XYZI voxel count (%d)" % n
				return fail_base
			for _i: int in range(n):
				var vx: int = sp.get_u8()
				var vy: int = sp.get_u8()
				var vz: int = sp.get_u8()
				var ci: int = sp.get_u8()
				voxel_count += 1
				if ci == 243 or ci == 244:
					core_cells[Vector3i(vx, vz, vy)] = true
				elif ci == 254:
					turret_count += 1

		sp.seek(next_chunk)

	if voxel_count <= 0:
		fail_base["error"] = "No voxels found in .vox file"
		return fail_base
	if max_w <= 0 or max_h <= 0 or max_d <= 0:
		fail_base["error"] = "Missing SIZE chunk in .vox file"
		return fail_base

	return {
		"ok": true,
		"error": "",
		"size": Vector3i(max_w, max_h, max_d),
		"voxel_count": voxel_count,
		"core_count": _count_connected_cores(core_cells),
		"turret_count": turret_count,
	}


static func _count_connected_cores(core_cells: Dictionary) -> int:
	if core_cells.is_empty():
		return 0
	var visited: Dictionary = {}
	var clusters: int = 0
	var dirs: Array[Vector3i] = [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1),
	]
	for cell_var: Variant in core_cells.keys():
		var start: Vector3i = cell_var
		if visited.has(start):
			continue
		clusters += 1
		var queue: Array[Vector3i] = [start]
		visited[start] = true
		var head: int = 0
		while head < queue.size():
			var curr: Vector3i = queue[head]
			head += 1
			for d: Vector3i in dirs:
				var nb: Vector3i = curr + d
				if core_cells.has(nb) and not visited.has(nb):
					visited[nb] = true
					queue.append(nb)
	return clusters


static func load_custom_stage_from_bytes(
	grid: VoxelGrid,
	bytes: PackedByteArray,
	stage_name: String = "Custom Stage"
) -> Dictionary:
	if grid == null:
		return {"ok": false, "error": "Null VoxelGrid", "meta": null}
	var check: Dictionary = validate_vox_bytes(bytes)
	if not bool(check["ok"]):
		return {"ok": false, "error": String(check["error"]), "meta": null}

	var sz: Vector3i = check["size"]
	var tier: int = _pick_tier_for_size(sz)
	VoxelPalettes.ensure_initialized()
	grid.set_plot_tier(tier)

	var placed: int = _stamp_validated_vox(bytes, grid)
	if placed <= 0:
		return {"ok": false, "error": "No voxels placed inside arena bounds", "meta": null}

	_enforce_custom_stage_safety(grid)

	var clean_name: String = stage_name.strip_edges()
	if clean_name.is_empty():
		clean_name = "Custom Stage"
	var subtitle: String = "Custom .vox Diorama — %d Voxels · Break %d Cores" % [
		placed,
		grid.total_cores,
	]
	var meta := VoxelTypes.StageMetadata.new(
		clean_name,
		subtitle,
		VoxelTypes.BiomeId.GOLDEN_VIADUCT,
		grid.total_cores,
		maxi(1, bytes.size()),
		tier,
		1,
		1
	)
	return {
		"ok": true,
		"error": "",
		"meta": meta,
	}


static func _stamp_validated_vox(bytes: PackedByteArray, grid: VoxelGrid) -> int:
	var parsed: Dictionary = _parse_vox_models(bytes)
	var model_sizes: Array = parsed["sizes"]
	var model_voxels: Array = parsed["voxels"]
	var palette: PackedColorArray = parsed["palette"]

	var pal_to_mat := PackedByteArray()
	pal_to_mat.resize(256)
	pal_to_mat.fill(0)
	for ci: int in range(1, 256):
		if _Vox.SEMANTIC_PALETTE_MAP.has(ci):
			pal_to_mat[ci] = int(_Vox.SEMANTIC_PALETTE_MAP[ci])
		else:
			pal_to_mat[ci] = VoxelPalettes.find_nearest_architectural_mat(palette[ci])

	var foul_z: int = _Kit.compute_foul_line_z_cell(grid)
	var crust_max_z: int = maxi(8, foul_z - 4)
	grid.clear()
	grid.begin_bulk_edit()
	grid.fill_box(0, 0, 0, grid.width - 1, 0, grid.depth - 1, VoxelPalettes.MAT_BEDROCK)
	grid.fill_box(0, 1, foul_z, grid.width - 1, 1, grid.depth - 1, VoxelPalettes.MAT_COBBLE)

	var placed: int = 0
	var has_vault: bool = false
	var has_lock: bool = false
	for m_idx: int in range(model_voxels.size()):
		var sz: Vector3i = model_sizes[m_idx] if m_idx < model_sizes.size() else Vector3i(32, 32, 24)
		var base_x: int = clampi((grid.width - sz.x) / 2, 2, maxi(2, grid.width - sz.x - 2))
		var base_z: int = clampi((crust_max_z - sz.y) / 2, 4, maxi(4, crust_max_z - sz.y))
		var vox_list: Array = model_voxels[m_idx]
		for entry: Variant in vox_list:
			var v: Vector4i = entry
			var gx: int = base_x + v.x
			var gy: int = 1 + v.z
			var gz: int = base_z + (sz.y - 1 - v.y)
			if gx < 1 or gx >= grid.width - 1 or gy < 1 or gy >= grid.height - 1 or gz < 1 or gz >= foul_z:
				continue
			var mat_id: int = pal_to_mat[clampi(v.w, 1, 255)]
			if mat_id == 0:
				continue
			if mat_id == VoxelPalettes.MAT_VAULT_GATE or mat_id == VoxelPalettes.MAT_LOCK_NODE:
				if mat_id == VoxelPalettes.MAT_VAULT_GATE:
					has_vault = true
				else:
					has_lock = true
				_Kit.fill_box_grouped(grid, gx, gy, gz, gx, gy, gz, mat_id, 1, false)
			elif mat_id == VoxelPalettes.MAT_SHIELD_GEN_A or mat_id == VoxelPalettes.MAT_SHIELD_GEN_B:
				var gid: int = 1 if mat_id == VoxelPalettes.MAT_SHIELD_GEN_A else 2
				_Kit.fill_box_grouped(grid, gx, gy, gz, gx, gy, gz, mat_id, gid, false)
			else:
				grid.set_voxel(gx, gy, gz, mat_id)
			placed += 1

	if has_vault and not has_lock:
		_Kit.place_lock_node(grid, grid.width / 2, 1, maxi(4, foul_z - 6), 1)
	grid.end_bulk_edit()
	return placed


static func _parse_vox_models(bytes: PackedByteArray) -> Dictionary:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.data_array = bytes
	sp.seek(12) # Skip "VOX " + version + "MAIN"
	var main_content: int = sp.get_32()
	var main_children: int = sp.get_32()
	sp.seek(sp.get_position() + main_content)
	var end_pos: int = mini(bytes.size(), sp.get_position() + main_children)

	var sizes: Array[Vector3i] = []
	var voxels: Array[Array] = []
	var palette := PackedColorArray()
	palette.resize(256)
	palette[0] = Color(0.0, 0.0, 0.0, 0.0)
	for i: int in range(1, 256):
		palette[i] = Color(float(((i * 53) % 220) + 35) / 255.0, float(((i * 97) % 220) + 35) / 255.0, float(((i * 149) % 220) + 35) / 255.0, 1.0)

	while sp.get_position() + 12 <= end_pos:
		var cid: String = sp.get_utf8_string(4)
		var content_len: int = sp.get_32()
		var children_len: int = sp.get_32()
		var next_chunk: int = mini(end_pos, sp.get_position() + content_len + children_len)
		if cid == "SIZE":
			sizes.append(Vector3i(sp.get_32(), sp.get_32(), sp.get_32()))
		elif cid == "XYZI":
			var n: int = sp.get_32()
			var list: Array[Vector4i] = []
			list.resize(n)
			for i: int in range(n):
				list[i] = Vector4i(sp.get_u8(), sp.get_u8(), sp.get_u8(), sp.get_u8())
			voxels.append(list)
		elif cid == "RGBA" and content_len >= 1020:
			for i: int in range(1, 256):
				palette[i] = Color(float(sp.get_u8()) / 255.0, float(sp.get_u8()) / 255.0, float(sp.get_u8()) / 255.0, float(sp.get_u8()) / 255.0)
		sp.seek(next_chunk)

	return {"sizes": sizes, "voxels": voxels, "palette": palette}


static func load_custom_stage_from_path(grid: VoxelGrid, path: String) -> Dictionary:
	var clean_path: String = path.strip_edges()
	if clean_path.is_empty():
		return {"ok": false, "error": "Empty path", "meta": null}
	if clean_path.find("..") >= 0:
		return {"ok": false, "error": "Invalid path traversal", "meta": null}
	if not clean_path.to_lower().ends_with(".vox"):
		return {"ok": false, "error": "Expected .vox file extension", "meta": null}
	if not FileAccess.file_exists(clean_path):
		return {"ok": false, "error": "File not found: %s" % clean_path, "meta": null}

	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(clean_path)
	var base: String = clean_path.get_file().get_basename().replace("_", " ").replace("-", " ").strip_edges()
	var title: String = base.capitalize() if not base.is_empty() else "Custom Stage"
	return load_custom_stage_from_bytes(grid, bytes, title)


static func list_local_custom_stages() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var dir: DirAccess = DirAccess.open(CUSTOM_STAGES_DIR)
	if dir == null:
		return entries

	var files: Array[String] = []
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.to_lower().ends_with(".vox"):
			files.append(fname)
		fname = dir.get_next()
	dir.list_dir_end()
	files.sort()

	for f: String in files:
		var full_path: String = CUSTOM_STAGES_DIR.path_join(f)
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(full_path)
		var check: Dictionary = validate_vox_bytes(bytes)
		var title: String = f.get_basename().replace("_", " ").replace("-", " ").strip_edges().capitalize()
		entries.append({
			"name": title if not title.is_empty() else f,
			"file_name": f,
			"path": full_path,
			"size_bytes": bytes.size(),
			"valid": bool(check["ok"]),
			"error": String(check["error"]),
			"size": check["size"],
			"voxel_count": int(check["voxel_count"]),
			"core_count": int(check["core_count"]),
			"turret_count": int(check["turret_count"]),
		})
	return entries


static func create_sample_custom_vox_bytes() -> PackedByteArray:
	# Starter 28 x 18 x 16 (X, depth_Y, height_Z) fortress with arch, 2 Cores,
	# 1 Turret, 2 Fuel Barrels, Fire/Frost Infusers, and Multi-Ball Prism.
	var sx: int = 28
	var sy: int = 18
	var sz: int = 16
	var voxels: Array[Vector4i] = []
	var used: Dictionary = {}

	# Ground stone plinth (z = 0..1)
	for x: int in range(2, sx - 2):
		for y: int in range(2, sy - 2):
			_put_vox(voxels, used, x, y, 0, 12)
			_put_vox(voxels, used, x, y, 1, 12)

	# Outer fortress walls & arched front gate (y = 3..12, z = 2..10)
	for x: int in range(4, sx - 4):
		for z: int in range(2, 11):
			var is_arch: bool = (x >= 11 and x <= 16 and z <= 6)
			if not is_arch:
				_put_vox(voxels, used, x, 3, z, 22)
				_put_vox(voxels, used, x, 12, z, 22)
	for y: int in range(4, 12):
		for z: int in range(2, 11):
			_put_vox(voxels, used, 4, y, z, 22)
			_put_vox(voxels, used, sx - 5, y, z, 22)

	# Upper parapet battlements + protruding keystone (y = 2, z = 8)
	for x: int in range(4, sx - 4, 2):
		_put_vox(voxels, used, x, 3, 11, 22)
		_put_vox(voxels, used, x, 12, 11, 22)
	_put_vox(voxels, used, 13, 2, 8, 18)
	_put_vox(voxels, used, 14, 2, 8, 18)

	# 2x2x2 Weak-Point Cores (Left Magenta 243, Right Cyan 244)
	for dx: int in range(2):
		for dy: int in range(2):
			for dz: int in range(2):
				_put_vox(voxels, used, 7 + dx, 7 + dy, 4 + dz, 243)
				_put_vox(voxels, used, 19 + dx, 7 + dy, 4 + dz, 244)

	# 1 Magma Turret (254) atop center parapet, 2 Fuel Barrels (241), Infusers & Prism
	_put_vox(voxels, used, 14, 3, 12, 254)
	_put_vox(voxels, used, 9, 2, 2, 241)
	_put_vox(voxels, used, 9, 2, 3, 241)
	_put_vox(voxels, used, 18, 2, 2, 241)
	_put_vox(voxels, used, 18, 2, 3, 241)
	_put_vox(voxels, used, 6, 1, 2, 250)  # Fire Infuser
	_put_vox(voxels, used, 21, 1, 2, 251) # Frost Infuser
	_put_vox(voxels, used, 14, 1, 2, 253) # Prism

	return _Vox.encode_minimal_vox(Vector3i(sx, sy, sz), voxels)


static func _put_vox(
	voxels: Array[Vector4i],
	used: Dictionary,
	x: int,
	y: int,
	z: int,
	ci: int
) -> void:
	var key := Vector3i(x, y, z)
	if used.has(key):
		return
	used[key] = true
	voxels.append(Vector4i(x, y, z, ci))


static func _pick_tier_for_size(sz: Vector3i) -> int:
	if sz.x <= 60 and sz.y <= 44 and sz.z <= 56:
		return 0
	if sz.x <= 76 and sz.y <= 44 and sz.z <= 70:
		return 1
	if sz.x <= 92 and sz.y <= 60 and sz.z <= 86:
		return 2
	return 3


static func _enforce_custom_stage_safety(grid: VoxelGrid) -> void:
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var foul_z: int = _Kit.compute_foul_line_z_cell(grid)

	grid.begin_bulk_edit()
	# 1. Mandatory indestructible bedrock at y = 0 & clean walkable infield for z >= foul_z
	grid.fill_box(0, 0, 0, w - 1, 0, d - 1, VoxelPalettes.MAT_BEDROCK)
	grid.fill_box(0, 1, foul_z, w - 1, 1, d - 1, VoxelPalettes.MAT_COBBLE)
	grid.fill_box(2, 2, foul_z, w - 3, h - 1, d - 1, 0)
	grid.end_bulk_edit()

	# 2. Guarantee >= 1 Weak-Point Core exists
	if grid.total_cores <= 0:
		var cx: int = w / 2 - 1
		var cz: int = clampi(foul_z - 16, 6, foul_z - 6)
		grid.begin_bulk_edit()
		grid.fill_box(cx, 3, cz, cx + 1, 4, cz + 1, VoxelPalettes.MAT_CORE_MAGENTA)
		grid.end_bulk_edit()

	# 3. Guarantee a valid destructible +Z-clear Called Shot target
	var cs_cell: Vector3i = _find_best_called_shot_cell(grid, foul_z)
	if cs_cell.x >= 0:
		grid.set_called_shot_target(cs_cell, "Custom Stage Keystone")


static func _find_best_called_shot_cell(grid: VoxelGrid, foul_z: int) -> Vector3i:
	var best := Vector3i(-1, -1, -1)
	var best_score: int = -1
	var cx: int = grid.width / 2
	var max_z: int = mini(grid.depth - 2, foul_z - 1)
	for z: int in range(max_z, 1, -1):
		for y: int in range(grid.height - 2, 1, -1):
			for x: int in range(2, grid.width - 2):
				var m: int = grid.get_mat(x, y, z)
				if m == 0 or m == VoxelPalettes.MAT_BEDROCK:
					continue
				var k: int = VoxelPalettes._mat_kind[m]
				if (
					k == VoxelTypes.BrickKind.INDESTRUCTIBLE
					or k == VoxelTypes.BrickKind.VAULT_GATE
					or k == VoxelTypes.BrickKind.BUMPER
				):
					continue
				if (VoxelPalettes._mat_flags_bits[m] & VoxelPalettes.FLAG_BIT_TERRAIN) != 0:
					continue
				if grid.get_mat(x, y, z + 1) != 0:
					continue
				var score: int = z * 4 + y * 3 - abs(x - cx)
				if score > best_score:
					best_score = score
					best = Vector3i(x, y, z)
	return best
