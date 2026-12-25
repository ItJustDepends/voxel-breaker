class_name SalvageWorkerView
extends Node3D

## Milestone 23D: Visible Voxel Salvage Workers & Resource Recovery Loop.
## Pre-allocated zero-runtime-alloc pooled meshes grounded on local y=0 (APRON_GROUND_Y):
## - 48 glowing rubble pickup clusters
## - 8 animated voxel workers with 4 visible tier builds (Runner, Wheelbarrow, Hauler Cart, Magnetic Skiff + tether)
## - Left & Right Dugout Scrap Processor Hoppers (x = +/-15.2, z = 3.2) + Tier 2+ Automated Conveyor Belts.

const MAX_RUBBLE_NODES: int = 48
const MAX_SALVAGE_WORKERS: int = 8
const CONVEYOR_SLATS: int = 6

var _built: bool = false
var _time: float = 0.0
var _active_rubble_vis: int = 0
var _active_worker_vis: int = 0
var _conveyor_vis: bool = false

var _rubble_nodes: Array[Node3D] = []
var _worker_slots: Array[Dictionary] = []
var _conveyor_roots: Array[Node3D] = []
var _conveyor_slats: Array[Node3D] = []

var _furnace_mat_l: StandardMaterial3D = null
var _furnace_mat_r: StandardMaterial3D = null
var _beacon_mat: StandardMaterial3D = null
var _tether_mat: StandardMaterial3D = null
var _rubble_gold_mat: StandardMaterial3D = null


func _ready() -> void:
	_ensure_built()


func get_visible_rubble_count() -> int:
	return _active_rubble_vis


func get_visible_worker_count() -> int:
	return _active_worker_vis


func is_conveyor_visible() -> bool:
	return _conveyor_vis


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_rubble_nodes.clear()
	_worker_slots.clear()
	_conveyor_roots.clear()
	_conveyor_slats.clear()

	var mats: Dictionary = _create_shared_materials()
	_build_rubble_pool(mats)
	_build_worker_pool(mats)
	_build_dugout_hoppers_and_conveyors(mats)


func _create_shared_materials() -> Dictionary:
	_rubble_gold_mat = _glow_mat(Color(1.0, 0.84, 0.24), 1.55)
	_beacon_mat = _glow_mat(Color(1.0, 0.62, 0.10), 2.4)
	_furnace_mat_l = _glow_mat(Color(1.0, 0.68, 0.16), 1.4)
	_furnace_mat_r = _glow_mat(Color(1.0, 0.68, 0.16), 1.4)
	_tether_mat = StandardMaterial3D.new()
	_tether_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tether_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tether_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_tether_mat.albedo_color = Color(0.28, 0.96, 1.0, 0.68)
	_tether_mat.emission_enabled = true
	_tether_mat.emission = Color(0.28, 0.96, 1.0)
	_tether_mat.emission_energy_multiplier = 2.0
	return {
		"stone": _matte_mat(Color(0.56, 0.52, 0.46), 0.88),
		"vest": _matte_mat(Color(1.0, 0.72, 0.10), 0.65),
		"helmet": _matte_mat(Color(0.98, 0.92, 0.28), 0.50),
		"body": _matte_mat(Color(0.20, 0.30, 0.46), 0.82),
		"wheel": _matte_mat(Color(0.14, 0.15, 0.18), 0.90),
		"steel": _metal_mat(Color(0.46, 0.52, 0.60), 0.78, 0.36),
		"truck": _matte_mat(Color(0.94, 0.60, 0.12), 0.52),
		"skiff": _metal_mat(Color(0.26, 0.36, 0.50), 0.84, 0.28),
		"cyan": _glow_mat(Color(0.24, 0.94, 1.0), 2.1),
		"belt": _matte_mat(Color(0.16, 0.18, 0.22), 0.88),
		"stripe": _matte_mat(Color(0.96, 0.78, 0.18), 0.68),
	}


func _build_rubble_pool(mats: Dictionary) -> void:
	var stone_box := BoxMesh.new()
	stone_box.size = Vector3(0.46, 0.32, 0.46)
	var gold_box := BoxMesh.new()
	gold_box.size = Vector3(0.30, 0.24, 0.30)
	for i: int in range(MAX_RUBBLE_NODES):
		var root := Node3D.new()
		root.name = "SalvageRubble_%d" % i
		root.visible = false
		add_child(root)
		_mesh_child(root, stone_box, mats["stone"], Vector3(0.0, 0.16, 0.0))
		_mesh_child(root, gold_box, _rubble_gold_mat, Vector3(0.08, 0.34, -0.04))
		_rubble_nodes.append(root)


func _build_worker_pool(mats: Dictionary) -> void:
	var carry_box := BoxMesh.new()
	carry_box.size = Vector3(0.38, 0.30, 0.38)
	var tether_box := BoxMesh.new()
	tether_box.size = Vector3(0.10, 0.10, 1.0)
	for i: int in range(MAX_SALVAGE_WORKERS):
		var root := Node3D.new()
		root.name = "SalvageWorker_%d" % i
		root.visible = false
		add_child(root)
		var t0 := _build_tier0_runner(root, mats, carry_box)
		var t1 := _build_tier1_wheelbarrow(root, mats, carry_box)
		var t2 := _build_tier2_cart(root, mats, carry_box)
		var t3 := _build_tier3_skiff(root, mats, carry_box, tether_box)
		t1["root"].visible = false
		t2["root"].visible = false
		t3["root"].visible = false
		_worker_slots.append({
			"root": root,
			"tiers": [t0["root"], t1["root"], t2["root"], t3["root"]],
			"carries": [t0["carry"], t1["carry"], t2["carry"], t3["carry"]],
			"wheels": [t1["wheel"], t2["wheel_f"], t2["wheel_r"]],
			"tether": t3["tether"],
			"shown_tier": 0,
		})


func _build_tier0_runner(parent: Node3D, mats: Dictionary, carry_box: BoxMesh) -> Dictionary:
	var r := _subnode(parent, "T0_Runner")
	_box(r, Vector3(0.0, 0.42, 0.0), Vector3(0.42, 0.56, 0.32), mats["body"])
	_box(r, Vector3(0.0, 0.48, 0.0), Vector3(0.46, 0.38, 0.36), mats["vest"])
	_box(r, Vector3(0.0, 0.88, 0.0), Vector3(0.36, 0.30, 0.36), mats["helmet"])
	var carry := _mesh_child(r, carry_box, _rubble_gold_mat, Vector3(0.0, 0.56, -0.34))
	carry.visible = false
	return {"root": r, "carry": carry}


func _build_tier1_wheelbarrow(parent: Node3D, mats: Dictionary, carry_box: BoxMesh) -> Dictionary:
	var r := _subnode(parent, "T1_Wheelbarrow")
	_box(r, Vector3(0.0, 0.44, 0.36), Vector3(0.42, 0.58, 0.32), mats["vest"])
	_box(r, Vector3(0.0, 0.88, 0.36), Vector3(0.36, 0.28, 0.36), mats["helmet"])
	_box(r, Vector3(0.0, 0.44, -0.26), Vector3(0.62, 0.30, 0.72), mats["steel"])
	var wheel := _box(r, Vector3(0.0, 0.20, -0.66), Vector3(0.18, 0.38, 0.38), mats["wheel"])
	var carry := _mesh_child(r, carry_box, _rubble_gold_mat, Vector3(0.0, 0.64, -0.26))
	carry.scale = Vector3(1.35, 1.15, 1.45)
	carry.visible = false
	return {"root": r, "carry": carry, "wheel": wheel}


func _build_tier2_cart(parent: Node3D, mats: Dictionary, carry_box: BoxMesh) -> Dictionary:
	var r := _subnode(parent, "T2_Cart")
	_box(r, Vector3(0.0, 0.40, 0.0), Vector3(0.92, 0.32, 1.46), mats["truck"])
	_box(r, Vector3(0.0, 0.78, -0.38), Vector3(0.84, 0.48, 0.56), mats["steel"])
	_box(r, Vector3(0.0, 1.10, -0.38), Vector3(0.24, 0.16, 0.24), _beacon_mat)
	var wf := _box(r, Vector3(0.0, 0.20, -0.48), Vector3(1.04, 0.38, 0.38), mats["wheel"])
	var wr := _box(r, Vector3(0.0, 0.20, 0.48), Vector3(1.04, 0.38, 0.38), mats["wheel"])
	var carry := _mesh_child(r, carry_box, _rubble_gold_mat, Vector3(0.0, 0.72, 0.30))
	carry.scale = Vector3(1.75, 1.25, 1.85)
	carry.visible = false
	return {"root": r, "carry": carry, "wheel_f": wf, "wheel_r": wr}


func _build_tier3_skiff(parent: Node3D, mats: Dictionary, carry_box: BoxMesh, tether_box: BoxMesh) -> Dictionary:
	var r := _subnode(parent, "T3_Skiff")
	_box(r, Vector3(0.0, 0.85, 0.0), Vector3(1.12, 0.34, 1.42), mats["skiff"])
	_box(r, Vector3(-0.56, 0.78, 0.0), Vector3(0.24, 0.24, 1.05), mats["cyan"])
	_box(r, Vector3(0.56, 0.78, 0.0), Vector3(0.24, 0.24, 1.05), mats["cyan"])
	var carry := _mesh_child(r, carry_box, _rubble_gold_mat, Vector3(0.0, 1.14, 0.08))
	carry.scale = Vector3(1.85, 1.35, 1.95)
	carry.visible = false
	var tether := _mesh_child(r, tether_box, _tether_mat, Vector3(0.0, 0.85, -0.8))
	tether.visible = false
	return {"root": r, "carry": carry, "tether": tether}


func _build_dugout_hoppers_and_conveyors(mats: Dictionary) -> void:
	for side_i: int in range(2):
		var sx: float = -15.2 if side_i == 0 else 15.2
		var dir_in: float = 1.0 if side_i == 0 else -1.0
		var hopper := _subnode(self, "ScrapHopper_%s" % ("L" if side_i == 0 else "R"))
		hopper.position = Vector3(sx, 0.0, 3.2)
		_box(hopper, Vector3(0.0, 0.72, 0.0), Vector3(1.85, 1.44, 2.25), mats["steel"])
		_box(hopper, Vector3(dir_in * 0.65, 0.96, 0.0), Vector3(0.68, 0.72, 1.55), _furnace_mat_l if side_i == 0 else _furnace_mat_r)
		_box(hopper, Vector3(-dir_in * 0.45, 1.75, 0.0), Vector3(0.55, 0.85, 0.55), mats["truck"])

		var conv := _subnode(hopper, "ConveyorBelt")
		conv.visible = false
		_box(conv, Vector3(dir_in * 2.2, 0.26, 0.0), Vector3(3.2, 0.22, 1.15), mats["belt"])
		for s_i: int in range(CONVEYOR_SLATS):
			var slat := _box(conv, Vector3(dir_in * (0.8 + float(s_i) * 0.50), 0.40, 0.0), Vector3(0.16, 0.06, 0.96), mats["stripe"])
			slat.set_meta("side_dir", dir_in)
			slat.set_meta("slat_idx", s_i)
			_conveyor_slats.append(slat)
		_conveyor_roots.append(conv)


func sync_from_salvage(salvage: RefCounted, dt: float) -> void:
	_ensure_built()
	var step_dt: float = clampf(dt, 0.0, 0.1)
	_time += step_dt
	if salvage == null:
		_hide_all()
		return

	var base_y: float = global_position.y
	var rubble_v: Variant = salvage.get("rubble_nodes")
	var r_vis: int = 0
	if rubble_v is Array:
		var r_arr: Array = rubble_v
		var r_n: int = mini(r_arr.size(), MAX_RUBBLE_NODES)
		for i: int in range(MAX_RUBBLE_NODES):
			var node: Node3D = _rubble_nodes[i]
			if i < r_n and r_arr[i] is Dictionary and bool(r_arr[i].get("active", false)):
				var rd: Dictionary = r_arr[i]
				var wp: Vector3 = rd.get("pos", Vector3.ZERO)
				var mass: float = maxf(1.0, float(rd.get("mass", rd.get("chunks", 1.0))))
				var sc: float = clampf(0.75 + mass * 0.16, 0.75, 1.85)
				node.position = Vector3(wp.x, maxf(0.0, wp.y - base_y), wp.z)
				node.scale = Vector3.ONE * sc
				node.rotation.y = _time * 0.9 + float(i) * 0.7
				node.visible = true
				r_vis += 1
			else:
				node.visible = false
	_active_rubble_vis = r_vis

	var eq_tier: int = clampi(int(salvage.get("equip_tier")), 0, 3)
	var workers_v: Variant = salvage.get("workers")
	var w_vis: int = 0
	if workers_v is Array:
		var w_arr: Array = workers_v
		var w_n: int = mini(w_arr.size(), MAX_SALVAGE_WORKERS)
		for i: int in range(MAX_SALVAGE_WORKERS):
			var slot: Dictionary = _worker_slots[i]
			var wroot: Node3D = slot["root"]
			if i < w_n and w_arr[i] is Dictionary and bool(w_arr[i].get("active", false)):
				_sync_worker_slot(slot, w_arr[i], eq_tier, base_y, step_dt, i)
				wroot.visible = true
				w_vis += 1
			else:
				wroot.visible = false
	_active_worker_vis = w_vis

	var conv_on: bool = bool(salvage.get("conveyor_active")) or eq_tier >= 2
	_conveyor_vis = conv_on
	for cr: Node3D in _conveyor_roots:
		cr.visible = conv_on
	if conv_on:
		var slide: float = fposmod(_time * 1.6, 0.50)
		for slat: Node3D in _conveyor_slats:
			var sdir: float = float(slat.get_meta("side_dir"))
			var sidx: int = int(slat.get_meta("slat_idx"))
			slat.position.x = sdir * (3.55 - (float(sidx) * 0.50 + slide))

	var pl: float = clampf(float(salvage.get("depot_pulse_l")), 0.0, 1.0)
	var pr: float = clampf(float(salvage.get("depot_pulse_r")), 0.0, 1.0)
	_furnace_mat_l.emission_energy_multiplier = 1.35 + pl * 2.8
	_furnace_mat_r.emission_energy_multiplier = 1.35 + pr * 2.8
	_beacon_mat.emission_energy_multiplier = 1.4 + 1.6 * (0.5 + 0.5 * sin(_time * 9.0))


func _sync_worker_slot(slot: Dictionary, wd: Dictionary, eq_tier: int, base_y: float, dt: float, idx: int) -> void:
	var wroot: Node3D = slot["root"]
	var wp: Vector3 = wd.get("pos", Vector3.ZERO)
	var st: int = int(wd.get("state", 0))
	var bob: float = sin(_time * 11.0 + float(idx)) * 0.06 if (st == 1 or st == 3) else 0.0
	if eq_tier == 3:
		bob = sin(_time * 4.5 + float(idx)) * 0.14
	wroot.position = Vector3(wp.x, maxf(0.0, wp.y - base_y) + bob, wp.z)
	wroot.rotation.y = float(wd.get("heading", wd.get("yaw", wd.get("facing", 0.0))))

	var shown: int = int(slot["shown_tier"])
	if shown != eq_tier:
		var tiers: Array = slot["tiers"]
		for t_i: int in range(tiers.size()):
			(tiers[t_i] as Node3D).visible = (t_i == eq_tier)
		slot["shown_tier"] = eq_tier

	var carried: int = int(wd.get("carried", 0))
	var carries: Array = slot["carries"]
	(carries[eq_tier] as Node3D).visible = (carried > 0)

	if st == 1 or st == 3:
		var wheels: Array = slot["wheels"]
		for wh: Node3D in wheels:
			wh.rotation.x -= dt * 10.5

	var tether: Node3D = slot["tether"]
	if eq_tier == 3 and st == 2:
		var tp: Vector3 = wd.get("pickup_pos", wd.get("target_pos", wp))
		var local_d: Vector3 = Vector3(tp.x - wp.x, 0.25 - 0.85, tp.z - wp.z)
		var dist: float = clampf(local_d.length(), 0.4, 7.5)
		tether.position = Vector3(0.0, 0.55, -dist * 0.5)
		tether.scale = Vector3(1.0, 1.0, dist)
		tether.visible = true
	else:
		tether.visible = false


func _hide_all() -> void:
	_active_rubble_vis = 0
	_active_worker_vis = 0
	_conveyor_vis = false
	for r: Node3D in _rubble_nodes:
		r.visible = false
	for s: Dictionary in _worker_slots:
		(s["root"] as Node3D).visible = false
	for c: Node3D in _conveyor_roots:
		c.visible = false


static func _subnode(parent: Node3D, node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	return n


static func _mesh_child(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _box(parent: Node3D, pos: Vector3, sz: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = sz
	return _mesh_child(parent, bm, mat, pos)


static func _matte_mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


static func _metal_mat(col: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	return m


static func _glow_mat(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.roughness = 0.24
	return m
