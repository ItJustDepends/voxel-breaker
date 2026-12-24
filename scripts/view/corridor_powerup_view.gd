class_name CorridorPowerupView
extends Node3D

## Pooled 3D renderer for Milestone 10 Corridor Power-Up Gates (damage hoops, speed/chrono
## chevron gates, elemental infuse rings) and descending Forecourt Parachute Supply Crates.
## Zero runtime node allocations, zero shadows, zero draw calls when inactive.

const MAX_GATES: int = 4
const MAX_CRATES: int = 2
const ArenaCamScript := preload("res://scripts/view/arena_camera.gd")
const CinematicsScript := preload("res://scripts/view/destruction_cinematics.gd")

# Gate kind IDs matching CorridorPowerupSystem (0=2X, 1=4X, 2=SPEED, 3=CHRONO, 4=ELEM_INFUSE)
const KIND_HOOP_2X: int = 0
const KIND_HOOP_4X: int = 1
const KIND_SPEED_BOOST: int = 2
const KIND_CHRONO_BRAKE: int = 3
const KIND_ELEM_INFUSE: int = 4

# Crate reward kinds (0=SCRAP_BURST, 1=ELEM_REFILL, 2=SUPER_REACH)
const CRATE_SCRAP: int = 0
const CRATE_ELEM: int = 1
const CRATE_REACH: int = 2

var _built: bool = false
var _time: float = 0.0

var _gate_roots: Array[Node3D] = []
var _gate_hoop_groups: Array[Node3D] = []
var _gate_hoop_inner: Array[MeshInstance3D] = []
var _gate_chevron_groups: Array[Node3D] = []
var _gate_infuse_groups: Array[Node3D] = []
var _gate_mats: Array[StandardMaterial3D] = []
var _gate_accent_mats: Array[StandardMaterial3D] = []
var _gate_kind_cache: PackedInt32Array = PackedInt32Array()
var _gate_pulse: PackedFloat32Array = PackedFloat32Array()

var _crate_roots: Array[Node3D] = []
var _crate_bodies: Array[Node3D] = []
var _crate_canopies: Array[Node3D] = []
var _crate_beacons: Array[MeshInstance3D] = []
var _crate_band_mats: Array[StandardMaterial3D] = []
var _crate_beacon_mats: Array[StandardMaterial3D] = []
var _crate_kind_cache: PackedInt32Array = PackedInt32Array()


func _ready() -> void:
	_ensure_built()


func clear() -> void:
	_ensure_built()
	_gate_kind_cache.fill(-1)
	_gate_pulse.fill(0.0)
	_crate_kind_cache.fill(-1)
	for g: Node3D in _gate_roots:
		g.visible = false
	for c: Node3D in _crate_roots:
		c.visible = false


func trigger_gate_flash(pos: Vector3) -> void:
	_ensure_built()
	var best_idx: int = -1
	var best_d2: float = 16.0
	for i: int in range(MAX_GATES):
		if not _gate_roots[i].visible:
			continue
		var d2: float = _gate_roots[i].position.distance_squared_to(pos)
		if d2 < best_d2:
			best_d2 = d2
			best_idx = i
	if best_idx >= 0:
		_gate_pulse[best_idx] = 1.0


func get_active_gate_count() -> int:
	var n: int = 0
	for g: Node3D in _gate_roots:
		if g.visible:
			n += 1
	return n


func get_active_crate_count() -> int:
	var n: int = 0
	for c: Node3D in _crate_roots:
		if c.visible:
			n += 1
	return n


func handle_m10_event(
	ev: Dictionary,
	ev_type: String,
	ppos: Vector3,
	vfx: DebrisVfx,
	aud: AudioManager,
	cam: ArenaCamScript,
	cin: CinematicsScript = null
) -> bool:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	match ev_type:
		"corridor_gate_triggered":
			trigger_gate_flash(pos)
			var kind: int = int(ev.get("kind", KIND_HOOP_2X))
			vfx.spawn_split_gate_flash(pos, 10 if kind == KIND_HOOP_4X else (5 if kind == KIND_HOOP_2X else 2))
			aud.play_corridor_boost(bool(ev.get("is_slow", false)), pos)
		"parachute_crate_collected":
			vfx.spawn_equipment_drop_burst(pos, "rare")
			aud.play_crate_pickup(pos)
			cam.add_trauma(0.18)
		"speed_armor_deflect":
			vfx.spawn_wall_bounce(pos, ev.get("normal", Vector3.BACK))
			aud.play_speed_deflect(pos)
		"resonance_shatter":
			vfx.spawn_reaction_burst("SHATTER_POINT", pos, float(ev.get("radius", 4.5)))
			aud.play_resonance_shatter(pos)
			cam.add_trauma(0.30)
			cam.add_fov_punch(1.30)
		"resonance_chime":
			vfx.spawn_brick_hit(pos, Color(0.75, 0.94, 1.0))
			aud.play_bumper(pos)
		"sledge_shockwave":
			vfx.spawn_legendary_aftershock(pos)
			aud.play_sledge_slam(pos)
			cam.add_trauma(0.30)
		"boss_intro":
			aud.play_boss_intro(); cam.add_trauma(0.34); cam.add_fov_punch(1.4)
		"boss_component_broken":
			var bp: Vector3 = ev.get("world_pos", pos)
			vfx.spawn_shockwave_ripple(bp, 7.5); vfx.spawn_collapse_dust_vents(bp, 5.5, 180)
			aud.play_cascade_bass(180, bp); cam.add_trauma(0.36); cam.add_fov_punch(1.35)
		"boss_phase_shift":
			var pp: Vector3 = ev.get("pos", Vector3(0.0, 6.0, -26.0))
			vfx.spawn_boss_phase_burst(pp); aud.play_boss_phase_shift(); cam.add_trauma(0.45); cam.add_fov_punch(1.65)
		"boss_defeated":
			var dp: Vector3 = ev.get("pos", Vector3(0.0, 6.0, -26.0))
			if cin != null: cin.trigger_collapse(420, false)
			vfx.spawn_boss_defeat_burst(dp); aud.play_boss_defeat(); cam.add_trauma(0.55); cam.add_fov_punch(1.95)
		"earthquake_tremor":
			vfx.spawn_collapse_dust_vents(ev.get("pos", Vector3(0.0, 1.5, -24.0)), 12.0, 160)
			aud.play_earthquake_tremor(); cam.add_trauma(0.32)
		"legendary_demo_order":
			vfx.spawn_legendary_demo_order(pos); aud.play_explosion_ext(pos, 1, 36); cam.add_trauma(0.32); cam.add_fov_punch(1.25)
		"legendary_thunderclap":
			vfx.spawn_legendary_thunderclap(ev.get("from", pos), ev.get("points", ev.get("targets", null)))
			aud.play_element_fx(VoxelTypes.Element.LIGHTNING, "arc", pos, 1.3, 4); cam.add_trauma(0.24)
		"legendary_aftershock":
			var ap: Vector3 = ev.get("pos", ppos)
			vfx.spawn_legendary_aftershock(ap); aud.play_shockwave_ripple(1.2, ap); cam.add_trauma(0.28)
		"equipment_dropped":
			vfx.spawn_equipment_drop_burst(ev.get("pos", ppos + Vector3(0.0, 1.8, 0.0)), str(ev.get("rarity", "legendary")))
			aud.play_evolution_unlock(); cam.add_trauma(0.22)
		_:
			return false
	return true


func play_archetype_bat_hit(archetype: int, pos: Vector3, vfx: DebrisVfx, aud: AudioManager) -> void:
	match archetype:
		1:
			vfx.spawn_shockwave_ripple(pos, 4.2, Color(1.0, 0.78, 0.24, 0.90))
			aud.play_sledge_slam(pos)
		2:
			aud.play_racket_volley(pos)
		3:
			aud.play_gauntlet_strike(pos)


func sync_from_snapshot(snap: Dictionary, dt: float) -> void:
	_ensure_built()
	var step_dt: float = clampf(dt, 0.0, 0.1)
	_time += step_dt
	var gates_v: Variant = snap.get("gates", [])
	var crates_v: Variant = snap.get("crates", [])
	_sync_gates(gates_v as Array if gates_v is Array else [], step_dt)
	_sync_crates(crates_v as Array if crates_v is Array else [])


func _sync_gates(gates: Array, dt: float) -> void:
	for i: int in range(MAX_GATES):
		_gate_pulse[i] = maxf(0.0, _gate_pulse[i] - dt * 3.2)
		var g_root: Node3D = _gate_roots[i]
		if i >= gates.size() or not (gates[i] is Dictionary):
			g_root.visible = false
			continue
		var d: Dictionary = gates[i] as Dictionary
		if not bool(d.get("active", false)):
			g_root.visible = false
			continue
		g_root.visible = true
		var pos: Vector3 = d.get("pos", Vector3.ZERO)
		var radius: float = clampf(float(d.get("radius", 1.85)), 0.8, 3.6)
		var kind: int = int(d.get("kind", KIND_HOOP_2X))
		var elem: int = int(d.get("element", 0))
		var pulse_sc: float = 1.0 + _gate_pulse[i] * 0.24
		g_root.position = pos + Vector3(0.0, sin(_time * 2.6 + float(i) * 1.4) * 0.14, 0.0)
		g_root.scale = Vector3.ONE * ((radius / 1.55) * pulse_sc)

		var cache_key: int = kind * 16 + elem
		if cache_key != _gate_kind_cache[i]:
			_gate_kind_cache[i] = cache_key
			_apply_gate_style(i, kind, elem)

		if kind == KIND_HOOP_2X or kind == KIND_HOOP_4X:
			_gate_hoop_groups[i].rotation.z = _time * (1.8 if kind == KIND_HOOP_4X else 1.0)
			_gate_hoop_inner[i].rotation.z = -_time * 2.6
		elif kind == KIND_SPEED_BOOST or kind == KIND_CHRONO_BRAKE:
			var chev_pulse: float = 0.5 + 0.5 * sin(_time * (8.5 if kind == KIND_SPEED_BOOST else 2.8) + float(i))
			_gate_chevron_groups[i].scale = Vector3(1.0 + chev_pulse * 0.08, 1.0, 1.0)
		else:
			_gate_infuse_groups[i].rotation.z = _time * 1.65


func _apply_gate_style(i: int, kind: int, elem: int) -> void:
	var is_hoop: bool = (kind == KIND_HOOP_2X or kind == KIND_HOOP_4X)
	var is_chev: bool = (kind == KIND_SPEED_BOOST or kind == KIND_CHRONO_BRAKE)
	var is_infuse: bool = not is_hoop and not is_chev
	_gate_hoop_groups[i].visible = is_hoop
	_gate_chevron_groups[i].visible = is_chev
	_gate_infuse_groups[i].visible = is_infuse
	_gate_hoop_inner[i].visible = (kind == KIND_HOOP_4X)

	var main_col: Color = Color(1.0, 0.84, 0.22, 0.90)
	var acc_col: Color = Color(1.0, 0.96, 0.60, 0.92)
	match kind:
		KIND_HOOP_4X:
			main_col = Color(1.0, 0.24, 0.88, 0.94)
			acc_col = Color(1.0, 0.86, 0.24, 0.96)
		KIND_SPEED_BOOST:
			main_col = Color(0.20, 0.96, 1.0, 0.92)
			acc_col = Color(0.75, 1.0, 1.0, 0.94)
		KIND_CHRONO_BRAKE:
			main_col = Color(0.32, 0.54, 1.0, 0.90)
			acc_col = Color(0.68, 0.86, 1.0, 0.92)
		KIND_ELEM_INFUSE:
			main_col = _elem_color(elem)
			acc_col = main_col.lightened(0.35)
	_gate_mats[i].albedo_color = main_col
	_gate_accent_mats[i].albedo_color = acc_col


func _sync_crates(crates: Array) -> void:
	for i: int in range(MAX_CRATES):
		var c_root: Node3D = _crate_roots[i]
		if i >= crates.size() or not (crates[i] is Dictionary):
			c_root.visible = false
			continue
		var d: Dictionary = crates[i] as Dictionary
		if not bool(d.get("active", false)):
			c_root.visible = false
			continue
		c_root.visible = true
		var pos: Vector3 = d.get("pos", Vector3.ZERO)
		var kind: int = int(d.get("kind", CRATE_SCRAP))
		c_root.position = Vector3(pos.x, 0.0, pos.z)
		_crate_bodies[i].position.y = pos.y
		var sway: float = sin(_time * 2.8 + float(i) * 1.9) * 0.16
		_crate_bodies[i].rotation = Vector3(sway * 0.45, _time * 0.9 + float(i), sway)
		_crate_canopies[i].visible = pos.y > (VoxelTypes.APRON_GROUND_Y + 0.65)

		var pulse: float = 0.5 + 0.5 * sin(_time * 5.2 + float(i))
		var b_sc: float = lerpf(0.92, 1.24, pulse)
		_crate_beacons[i].position = Vector3(0.0, VoxelTypes.APRON_GROUND_Y + 0.055, 0.0)
		_crate_beacons[i].scale = Vector3(b_sc, 1.0, b_sc)

		if kind != _crate_kind_cache[i]:
			_crate_kind_cache[i] = kind
			var col: Color = (
				Color(1.0, 0.84, 0.18, 1.0)
				if kind == CRATE_SCRAP
				else (Color(0.34, 0.96, 1.0, 1.0) if kind == CRATE_ELEM else Color(0.30, 1.0, 0.52, 1.0))
			)
			_crate_band_mats[i].albedo_color = col
			_crate_band_mats[i].emission = col
			_crate_beacon_mats[i].albedo_color = Color(col.r, col.g, col.b, 0.72)


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_gate_kind_cache.resize(MAX_GATES)
	_gate_kind_cache.fill(-1)
	_gate_pulse.resize(MAX_GATES)
	_gate_pulse.fill(0.0)
	_crate_kind_cache.resize(MAX_CRATES)
	_crate_kind_cache.fill(-1)
	_build_gate_pool()
	_build_crate_pool()


func _build_gate_pool() -> void:
	var outer_torus := _make_oct_ring(1.30, 1.56)
	var inner_torus := _make_oct_ring(0.92, 1.12)
	var pip_box := BoxMesh.new()
	pip_box.size = Vector3(0.30, 0.30, 0.30)
	var post_box := BoxMesh.new()
	post_box.size = Vector3(0.24, 2.90, 0.24)
	var bar_box := BoxMesh.new()
	bar_box.size = Vector3(1.50, 0.22, 0.22)

	for i: int in range(MAX_GATES):
		var root := Node3D.new()
		root.name = "CorridorGate_%d" % i
		root.visible = false
		add_child(root)
		_gate_roots.append(root)

		var mat := _make_glow_mat(Color(1.0, 0.84, 0.22, 0.90))
		var acc := _make_glow_mat(Color(1.0, 0.96, 0.60, 0.92))
		_gate_mats.append(mat)
		_gate_accent_mats.append(acc)

		# 1. Damage Hoop (2x / 4x)
		var hoop := Node3D.new()
		hoop.name = "HoopGroup"
		root.add_child(hoop)
		var h_out := _add_mi(hoop, outer_torus, mat, "OuterHoop")
		h_out.rotation.x = PI * 0.5
		var h_in := _add_mi(hoop, inner_torus, acc, "InnerHoop")
		h_in.rotation.x = PI * 0.5
		for k: int in range(4):
			var ang: float = float(k) * (TAU * 0.25)
			var pip := _add_mi(hoop, pip_box, acc, "HoopPip_%d" % k)
			pip.position = Vector3(cos(ang) * 1.72, sin(ang) * 1.72, 0.0)
			pip.rotation.z = ang + PI * 0.25
		_gate_hoop_groups.append(hoop)
		_gate_hoop_inner.append(h_in)

		# 2. Speed / Chrono Chevron Gate
		var chev := Node3D.new()
		chev.name = "ChevronGroup"
		chev.visible = false
		root.add_child(chev)
		for sx: float in [-1.52, 1.52]:
			var p := _add_mi(chev, post_box, mat, "Post")
			p.position = Vector3(sx, 0.0, 0.0)
		for row: int in range(-1, 2):
			var y_off: float = float(row) * 0.88
			var b_l := _add_mi(chev, bar_box, acc, "ChevL_%d" % row)
			b_l.position = Vector3(-0.62, y_off, 0.0)
			b_l.rotation.z = 0.42
			var b_r := _add_mi(chev, bar_box, acc, "ChevR_%d" % row)
			b_r.position = Vector3(0.62, y_off, 0.0)
			b_r.rotation.z = -0.42
		_gate_chevron_groups.append(chev)

		# 3. Elemental Infuse Ring
		var inf := Node3D.new()
		inf.name = "InfuseGroup"
		inf.visible = false
		root.add_child(inf)
		var i_ring := _add_mi(inf, outer_torus, mat, "InfuseRing")
		i_ring.rotation.x = PI * 0.5
		for k: int in range(4):
			var ang: float = float(k) * (TAU * 0.25) + PI * 0.25
			var orb := _add_mi(inf, pip_box, acc, "ElemOrb_%d" % k)
			orb.position = Vector3(cos(ang) * 1.44, sin(ang) * 1.44, 0.0)
			orb.scale = Vector3.ONE * 1.35
		_gate_infuse_groups.append(inf)


func _build_crate_pool() -> void:
	var crate_box := BoxMesh.new()
	crate_box.size = Vector3(0.76, 0.76, 0.76)
	var strap_x := BoxMesh.new()
	strap_x.size = Vector3(0.82, 0.16, 0.82)
	var strap_y := BoxMesh.new()
	strap_y.size = Vector3(0.16, 0.82, 0.82)
	var canopy_top := BoxMesh.new()
	canopy_top.size = Vector3(1.85, 0.24, 1.85)
	var canopy_rim := BoxMesh.new()
	canopy_rim.size = Vector3(2.25, 0.22, 2.25)
	var cord_box := BoxMesh.new()
	cord_box.size = Vector3(0.05, 1.55, 0.05)
	var beacon_ring := _make_oct_ring(0.85, 1.18)

	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.46, 0.34, 0.20)
	wood_mat.roughness = 0.85
	var canopy_mat := StandardMaterial3D.new()
	canopy_mat.albedo_color = Color(0.96, 0.93, 0.86)
	canopy_mat.roughness = 0.80
	var cord_mat := StandardMaterial3D.new()
	cord_mat.albedo_color = Color(0.28, 0.26, 0.24)

	for i: int in range(MAX_CRATES):
		var root := Node3D.new()
		root.name = "ParachuteCrate_%d" % i
		root.visible = false
		add_child(root)
		_crate_roots.append(root)

		var body := Node3D.new()
		body.name = "CrateBody"
		root.add_child(body)
		_crate_bodies.append(body)

		var band_mat := StandardMaterial3D.new()
		band_mat.albedo_color = Color(1.0, 0.84, 0.18)
		band_mat.emission_enabled = true
		band_mat.emission = Color(1.0, 0.84, 0.18)
		band_mat.emission_energy_multiplier = 2.4
		band_mat.roughness = 0.20
		_crate_band_mats.append(band_mat)

		_add_mi(body, crate_box, wood_mat, "CrateCube")
		_add_mi(body, strap_x, band_mat, "CrateStrapH")
		_add_mi(body, strap_y, band_mat, "CrateStrapV")

		var canopy := Node3D.new()
		canopy.name = "Canopy"
		body.add_child(canopy)
		var c_rim := _add_mi(canopy, canopy_rim, canopy_mat, "CanopyRim")
		c_rim.position = Vector3(0.0, 1.72, 0.0)
		var c_top := _add_mi(canopy, canopy_top, band_mat, "CanopyCrown")
		c_top.position = Vector3(0.0, 1.94, 0.0)
		for sx: float in [-0.62, 0.62]:
			for sz: float in [-0.62, 0.62]:
				var cord := _add_mi(canopy, cord_box, cord_mat, "Cord")
				cord.position = Vector3(sx * 0.72, 1.02, sz * 0.72)
				cord.rotation = Vector3(-sz * 0.34, 0.0, sx * 0.34)
		_crate_canopies.append(canopy)

		var b_mat := _make_glow_mat(Color(1.0, 0.84, 0.18, 0.72))
		_crate_beacon_mats.append(b_mat)
		var beacon := _add_mi(root, beacon_ring, b_mat, "GroundBeacon")
		beacon.position = Vector3(0.0, VoxelTypes.APRON_GROUND_Y + 0.055, 0.0)
		_crate_beacons.append(beacon)


static func _elem_color(elem: int) -> Color:
	match elem:
		VoxelTypes.Element.FIRE: return Color(1.0, 0.44, 0.10, 0.92)
		VoxelTypes.Element.FROST: return Color(0.42, 0.95, 1.0, 0.92)
		VoxelTypes.Element.LIGHTNING: return Color(0.78, 0.40, 1.0, 0.92)
		4: return Color(0.24, 0.98, 0.36, 0.92)
		5: return Color(0.70, 0.44, 1.0, 0.92)
		_: return Color(0.32, 0.96, 1.0, 0.92)


static func _make_oct_ring(inner_r: float, outer_r: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner_r
	t.outer_radius = outer_r
	t.rings = 8
	t.ring_segments = 4
	return t


static func _make_glow_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = col
	return m


static func _add_mi(parent: Node3D, mesh: Mesh, mat: Material, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
