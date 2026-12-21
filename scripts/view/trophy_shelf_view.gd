class_name TrophyShelfView
extends Node3D

## Physical sideline Clubhouse Boss Trophy Shelf positioned outside the playable infield
## and ball corridor. Displays 5 miniature voxel Boss Trophy sculptures that illuminate in
## gleaming metallic gold as each Boss Megastructure is defeated.

const DioramaKitScript := preload("res://scripts/levels/diorama_kit.gd")

const BOSS_ORDER: PackedStringArray = [
	"iron_cathedral",
	"walking_foundry",
	"frozen_leviathan",
	"clockwork_colossus",
	"worldbreaker",
]
const BAY_Z_OFFSETS: PackedFloat32Array = [-3.4, -1.7, 0.0, 1.7, 3.4]
const VOX_SIZE: float = 0.14
const SHELF_Z: float = -3.0

var _built: bool = false
var _plot_tier: int = -1
var _unlocked_mask: int = -1
var _time: float = 0.0

var _cabinet_mm_inst: MultiMeshInstance3D = null
var _trophy_pivots: Array[Node3D] = []
var _trophy_meshes: Array[MeshInstance3D] = []
var _lamp_meshes: Array[MeshInstance3D] = []
var _lamp_mats: Array[StandardMaterial3D] = []
var _mat_locked: StandardMaterial3D = null
var _mat_gold: StandardMaterial3D = null
var _mat_lamp_off: StandardMaterial3D = null


func _ready() -> void:
	_ensure_built()


func setup(plot_tier: int = 0) -> void:
	_ensure_built()
	set_plot_tier(plot_tier)
	sync_unlocked_bosses([] as Array[String])


func set_plot_tier(plot_tier: int) -> void:
	_ensure_built()
	var t: int = clampi(plot_tier, 0, 3)
	if t == _plot_tier:
		return
	_plot_tier = t
	var spec: Dictionary = DioramaKitScript.get_plot_spec(t)
	var half_w: float = float(spec.get("half_w", 15.0))
	# Place cleanly outside the left playable boundary & ball bounce corridor, angled toward infield.
	position = Vector3(-(half_w + 1.85), VoxelTypes.APRON_GROUND_Y, SHELF_Z)
	rotation = Vector3(0.0, 0.08, 0.0)


func sync_unlocked_bosses(bosses_defeated: Array[String]) -> int:
	_ensure_built()
	var mask: int = 0
	for i: int in range(BOSS_ORDER.size()):
		if bosses_defeated.has(BOSS_ORDER[i]):
			mask |= (1 << i)
	if mask == _unlocked_mask:
		return get_unlocked_count()
	_unlocked_mask = mask
	for i: int in range(BOSS_ORDER.size()):
		var unlocked: bool = (mask & (1 << i)) != 0
		_trophy_meshes[i].material_override = _mat_gold if unlocked else _mat_locked
		_lamp_meshes[i].material_override = _lamp_mats[i] if unlocked else _mat_lamp_off
		if not unlocked:
			_trophy_pivots[i].rotation.y = 0.0
			_trophy_pivots[i].position.y = 1.24
	return get_unlocked_count()


func get_unlocked_count() -> int:
	if _unlocked_mask <= 0:
		return 0
	var count: int = 0
	for i: int in range(BOSS_ORDER.size()):
		if (_unlocked_mask & (1 << i)) != 0:
			count += 1
	return count


func is_boss_trophy_unlocked(boss_id: String) -> bool:
	var idx: int = BOSS_ORDER.find(boss_id)
	if idx < 0 or _unlocked_mask < 0:
		return false
	return (_unlocked_mask & (1 << idx)) != 0


func tick(dt: float) -> void:
	if _unlocked_mask <= 0 or dt <= 0.0:
		return
	_time += dt
	for i: int in range(BOSS_ORDER.size()):
		if (_unlocked_mask & (1 << i)) == 0:
			continue
		_trophy_pivots[i].rotation.y = _time * 0.65 + float(i) * 0.9
		_trophy_pivots[i].position.y = 1.28 + sin(_time * 2.4 + float(i) * 1.1) * 0.045


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_setup_materials()
	_build_cabinet_structure()
	_build_five_trophies()


func _setup_materials() -> void:
	_mat_locked = StandardMaterial3D.new()
	_mat_locked.vertex_color_use_as_albedo = false
	_mat_locked.albedo_color = Color(0.22, 0.24, 0.28)
	_mat_locked.roughness = 0.86
	_mat_locked.metallic = 0.12

	_mat_gold = StandardMaterial3D.new()
	_mat_gold.vertex_color_use_as_albedo = true
	_mat_gold.roughness = 0.24
	_mat_gold.metallic = 0.86
	_mat_gold.emission_enabled = true
	_mat_gold.emission = Color(1.0, 0.78, 0.22)
	_mat_gold.emission_energy_multiplier = 0.42

	_mat_lamp_off = StandardMaterial3D.new()
	_mat_lamp_off.albedo_color = Color(0.14, 0.16, 0.19)
	_mat_lamp_off.roughness = 0.90

	var lamp_accents: Array[Color] = [
		Color(1.0, 0.84, 0.24),
		Color(1.0, 0.56, 0.16),
		Color(0.36, 0.92, 1.0),
		Color(0.84, 0.66, 1.0),
		Color(1.0, 0.34, 0.58),
	]
	for col: Color in lamp_accents:
		var lm := StandardMaterial3D.new()
		lm.albedo_color = col
		lm.emission_enabled = true
		lm.emission = col
		lm.emission_energy_multiplier = 2.6
		lm.roughness = 0.15
		_lamp_mats.append(lm)


func _build_cabinet_structure() -> void:
	var boxes: Array[Transform3D] = []
	var colors: PackedColorArray = PackedColorArray()
	var timber := Color(0.34, 0.24, 0.16)
	var trim := Color(0.46, 0.34, 0.22)
	var stone := Color(0.42, 0.44, 0.46)
	var roof := Color(0.24, 0.28, 0.34)
	var brass := Color(0.86, 0.70, 0.24)

	# Heavy stone foundation & timber clubhouse shelf base
	_push_box(boxes, colors, Vector3(0.0, 0.20, 0.0), Vector3(1.25, 0.40, 9.6), stone)
	_push_box(boxes, colors, Vector3(0.0, 0.72, 0.0), Vector3(1.08, 0.64, 9.2), timber)
	_push_box(boxes, colors, Vector3(-0.46, 1.85, 0.0), Vector3(0.18, 2.35, 9.2), timber)
	# Awning canopy & support posts
	_push_box(boxes, colors, Vector3(0.08, 3.08, 0.0), Vector3(1.48, 0.22, 9.7), roof)
	_push_box(boxes, colors, Vector3(0.76, 3.04, 0.0), Vector3(0.16, 0.26, 9.7), trim)
	for pz: float in [-4.55, 0.0, 4.55]:
		_push_box(boxes, colors, Vector3(0.48, 2.02, pz), Vector3(0.18, 2.05, 0.18), trim)

	# 5 pedestal plinths + brass nameplate strips
	for z_off: float in BAY_Z_OFFSETS:
		_push_box(boxes, colors, Vector3(0.06, 1.12, z_off), Vector3(0.84, 0.20, 1.24), stone)
		_push_box(boxes, colors, Vector3(0.50, 0.86, z_off), Vector3(0.08, 0.18, 0.90), brass)

	var unit_box := BoxMesh.new()
	unit_box.size = Vector3.ONE
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.82
	mat.metallic = 0.10
	unit_box.material = mat

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = unit_box
	mm.instance_count = boxes.size()
	for i: int in range(boxes.size()):
		mm.set_instance_transform(i, boxes[i])
		mm.set_instance_color(i, colors[i])

	_cabinet_mm_inst = MultiMeshInstance3D.new()
	_cabinet_mm_inst.name = "ClubhouseCabinetMM"
	_cabinet_mm_inst.multimesh = mm
	_cabinet_mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_cabinet_mm_inst)


func _build_five_trophies() -> void:
	var lamp_box := BoxMesh.new()
	lamp_box.size = Vector3(0.16, 0.10, 0.56)
	for i: int in range(BOSS_ORDER.size()):
		var z_off: float = BAY_Z_OFFSETS[i]
		var pivot := Node3D.new()
		pivot.name = "TrophyPivot_" + BOSS_ORDER[i]
		pivot.position = Vector3(0.08, 1.24, z_off)
		add_child(pivot)
		_trophy_pivots.append(pivot)

		var mi := MeshInstance3D.new()
		mi.name = "TrophyMesh_" + BOSS_ORDER[i]
		mi.mesh = _build_boss_sculpture_mesh(BOSS_ORDER[i])
		mi.material_override = _mat_locked
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(mi)
		_trophy_meshes.append(mi)

		var lamp := MeshInstance3D.new()
		lamp.name = "TrophyLamp_" + BOSS_ORDER[i]
		lamp.mesh = lamp_box
		lamp.position = Vector3(0.46, 1.15, z_off)
		lamp.material_override = _mat_lamp_off
		lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(lamp)
		_lamp_meshes.append(lamp)


func _build_boss_sculpture_mesh(boss_id: String) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var gold := Color(1.0, 0.84, 0.28)
	var accent := Color(1.0, 0.94, 0.64)
	var dark_gold := Color(0.80, 0.58, 0.16)
	match boss_id:
		"iron_cathedral":
			for sx: int in [-2, 2]:
				for sz: int in [-2, 2]:
					for y: int in range(5):
						_add_voxel(st, Vector3i(sx, y, sz), dark_gold)
			for x: int in range(-2, 3):
				_add_voxel(st, Vector3i(x, 5, 0), gold)
			for y: int in range(5, 9):
				_add_voxel(st, Vector3i(-2, y, 0), gold)
				_add_voxel(st, Vector3i(2, y, 0), gold)
			_add_voxel(st, Vector3i(0, 6, 0), accent)
			_add_voxel(st, Vector3i(0, 7, 0), accent)
		"walking_foundry":
			for sx: int in [-2, 2]:
				for sz: int in [-2, 2]:
					_add_voxel(st, Vector3i(sx, 0, sz), dark_gold)
					_add_voxel(st, Vector3i(sx, 1, sz), dark_gold)
					_add_voxel(st, Vector3i(sx / 2, 2, sz / 2), gold)
			for x: int in range(-2, 3):
				for z: int in range(-1, 2):
					_add_voxel(st, Vector3i(x, 3, z), gold)
					_add_voxel(st, Vector3i(x, 4, z), gold)
			for y: int in range(5, 8):
				_add_voxel(st, Vector3i(-1, y, -1), accent)
				_add_voxel(st, Vector3i(1, y, 1), accent)
		"frozen_leviathan":
			for i: int in range(-2, 3):
				var arch_y: int = 4 - absi(i)
				_add_voxel(st, Vector3i(0, arch_y, i), gold)
				_add_voxel(st, Vector3i(-1, maxi(0, arch_y - 1), i), dark_gold)
				_add_voxel(st, Vector3i(1, maxi(0, arch_y - 1), i), dark_gold)
				_add_voxel(st, Vector3i(0, arch_y + 2, i), accent)
			_add_voxel(st, Vector3i(0, 2, 0), accent)
		"clockwork_colossus":
			for a: int in range(-2, 3):
				_add_voxel(st, Vector3i(a, 0, 0), dark_gold)
				_add_voxel(st, Vector3i(a, 5, 0), gold)
				_add_voxel(st, Vector3i(-2, a + 2, 0), gold)
				_add_voxel(st, Vector3i(2, a + 2, 0), gold)
			_add_voxel(st, Vector3i(0, 2, 1), accent)
			_add_voxel(st, Vector3i(0, 3, 1), accent)
			_add_voxel(st, Vector3i(1, 3, 1), accent)
			for s: int in [-3, 3]:
				_add_voxel(st, Vector3i(s, 2, 0), dark_gold)
				_add_voxel(st, Vector3i(s, 3, 0), dark_gold)
		_:
			# Worldbreaker: colossal 3-tier dreadnought crown + 4 turret pods + central spire
			for x: int in range(-2, 3):
				for z: int in range(-2, 3):
					_add_voxel(st, Vector3i(x, 0, z), dark_gold)
			for x: int in range(-1, 2):
				for z: int in range(-1, 2):
					_add_voxel(st, Vector3i(x, 1, z), gold)
					_add_voxel(st, Vector3i(x, 2, z), gold)
					_add_voxel(st, Vector3i(x, 3, z), gold)
			for sx: int in [-3, 3]:
				for sz: int in [-2, 2]:
					_add_voxel(st, Vector3i(sx, 2, sz), accent)
			for y: int in range(4, 9):
				_add_voxel(st, Vector3i(0, y, 0), accent)
	return st.commit()


static func _add_voxel(st: SurfaceTool, cell: Vector3i, col: Color) -> void:
	var c := Vector3(float(cell.x), float(cell.y) + 0.5, float(cell.z)) * VOX_SIZE
	var h: float = VOX_SIZE * 0.48
	var faces: Array = [
		[Vector3.UP, Vector3(-h, h, -h), Vector3(h, h, -h), Vector3(h, h, h), Vector3(-h, h, h)],
		[Vector3.DOWN, Vector3(-h, -h, h), Vector3(h, -h, h), Vector3(h, -h, -h), Vector3(-h, -h, -h)],
		[Vector3.RIGHT, Vector3(h, -h, -h), Vector3(h, -h, h), Vector3(h, h, h), Vector3(h, h, -h)],
		[Vector3.LEFT, Vector3(-h, -h, h), Vector3(-h, -h, -h), Vector3(-h, h, -h), Vector3(-h, h, h)],
		[Vector3.BACK, Vector3(-h, -h, h), Vector3(h, -h, h), Vector3(h, h, h), Vector3(-h, h, h)],
		[Vector3.FORWARD, Vector3(h, -h, -h), Vector3(-h, -h, -h), Vector3(-h, h, -h), Vector3(h, h, -h)],
	]
	for f: Array in faces:
		var n: Vector3 = f[0]
		var shade: float = 1.06 if n.y > 0.5 else (0.78 if n.y < -0.5 else (0.94 if absf(n.x) > 0.5 else 0.90))
		st.set_color(Color(minf(1.0, col.r * shade), minf(1.0, col.g * shade), minf(1.0, col.b * shade), 1.0))
		st.set_normal(n)
		var v0: Vector3 = c + (f[1] as Vector3)
		var v1: Vector3 = c + (f[2] as Vector3)
		var v2: Vector3 = c + (f[3] as Vector3)
		var v3: Vector3 = c + (f[4] as Vector3)
		st.add_vertex(v0); st.add_vertex(v1); st.add_vertex(v2)
		st.add_vertex(v0); st.add_vertex(v2); st.add_vertex(v3)


static func _push_box(boxes: Array[Transform3D], colors: PackedColorArray, pos: Vector3, sz: Vector3, col: Color) -> void:
	boxes.append(Transform3D(Basis.IDENTITY.scaled(sz), pos))
	colors.append(col)
