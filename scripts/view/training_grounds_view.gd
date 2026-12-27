class_name TrainingGroundsView
extends Node3D

## Milestone 26B / 27A: Dedicated 3D Voxel Baseball Training Facility View.
## Visible ONLY while sim.batting_cage.active and activity != DEMOLITION_LAB
## (immediately hides in Career, Title, and Demolition Lab).
## Grounded on local y=0 (APRON_GROUND_Y), outfield turf at local y=+0.955 (above grid y=3),
## shadow-off, zero per-frame allocs, zero leaks.

const BattingCageScript := preload("res://scripts/sim/batting_cage_state.gd")
const MEDAL_LABELS: Array[String] = ["TARGET: 9K BRZ · 16K SLV · 22K GLD", "BRONZE MEDAL (9K+)", "SILVER MEDAL (16K+)", "GOLD MEDAL CHAMPION (22K+)"]
const OUTFIELD_Y: float = 0.955

var _built: bool = false
var _time: float = 0.0
var _wheel_spin_speed: float = 0.0
var _wheel_l: Node3D = null
var _wheel_r: Node3D = null
var _strobe_mat: StandardMaterial3D = null
var _radar_label: Label3D = null
var _last_radar_text: String = ""
var _sb_labels: Array[Label3D] = []
var _sb_lines: PackedStringArray = PackedStringArray(["", "", "", ""])
var _bleacher_count: int = 0
var _turf_strip_count: int = 0


func _ready() -> void:
	_ensure_built()
	visible = false


func is_facility_visible() -> bool:
	return visible


func get_scoreboard_lines() -> PackedStringArray:
	return _sb_lines.duplicate()


func get_machine_wheel_spin() -> float:
	return _wheel_spin_speed


func get_radar_text() -> String:
	return _last_radar_text


func get_turf_strip_count() -> int:
	_ensure_built()
	return _turf_strip_count


func get_bleacher_row_count() -> int:
	_ensure_built()
	return _bleacher_count


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_sb_labels.clear()
	_bleacher_count = 0
	_turf_strip_count = 0
	var mats: Dictionary = _create_materials()
	_build_ballpark_field_markings(mats)
	_build_cage_fencing(mats)
	_build_tiered_bleachers(mats)
	_build_stadium_light_banks(mats)
	_build_pitching_machine(mats)
	_build_distance_markers_and_foul_poles(mats)
	_build_outfield_scoreboard(mats)


func _create_materials() -> Dictionary:
	_strobe_mat = _glow_mat(Color(1.0, 0.56, 0.12), 1.8)
	var mesh_mat := StandardMaterial3D.new()
	mesh_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh_mat.albedo_color = Color(0.64, 0.72, 0.80, 0.14)
	mesh_mat.roughness = 0.72
	mesh_mat.metallic = 0.55

	var cone_mat := StandardMaterial3D.new()
	cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cone_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	cone_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cone_mat.albedo_color = Color(1.0, 0.96, 0.82, 0.065)

	return {
		"steel": _metal_mat(Color(0.36, 0.42, 0.50), 0.80, 0.38),
		"navy": _matte_mat(Color(0.11, 0.17, 0.30), 0.82),
		"gold": _metal_mat(Color(0.96, 0.76, 0.18), 0.84, 0.26),
		"orange_wheel": _glow_mat(Color(1.0, 0.54, 0.10), 1.35),
		"rubber": _matte_mat(Color(0.14, 0.15, 0.18), 0.92),
		"ball": _matte_mat(Color(0.96, 0.94, 0.88), 0.62),
		"lamp": _glow_mat(Color(1.0, 0.96, 0.84), 2.8),
		"board_bg": _matte_mat(Color(0.08, 0.12, 0.20), 0.88),
		"grass_light": _matte_mat(Color(0.24, 0.68, 0.24), 0.92),
		"grass_dark": _matte_mat(Color(0.14, 0.48, 0.18), 0.94),
		"dirt": _matte_mat(Color(0.68, 0.44, 0.26), 0.94),
		"chalk": _matte_mat(Color(0.97, 0.97, 0.95), 0.76),
		"wood": _matte_mat(Color(0.66, 0.46, 0.26), 0.84),
		"fan_red": _matte_mat(Color(0.84, 0.24, 0.22), 0.78),
		"fan_cyan": _matte_mat(Color(0.20, 0.68, 0.86), 0.78),
		"fan_gold": _matte_mat(Color(0.94, 0.78, 0.22), 0.78),
		"wire": mesh_mat,
		"cone": cone_mat,
	}


func _build_ballpark_field_markings(mats: Dictionary) -> void:
	var field := _subnode(self, "BallparkFieldMarkings")

	# 1. Vibrant Two-Tone Mowed Striped Outfield Grass (local y = OUTFIELD_Y, z-fighting-free)
	var strip_count: int = 10
	var strip_depth: float = 2.25
	for i: int in range(strip_count):
		var sz: float = -13.2 - float(i) * strip_depth
		var smat: Material = mats["grass_light"] if (i % 2 == 0) else mats["grass_dark"]
		_box(field, Vector3(0.0, OUTFIELD_Y, sz), Vector3(27.8, 0.02, strip_depth - 0.02), smat)
		_turf_strip_count += 1

	# 2. Classic Infield Dirt Diamond, Batter's Circle & Pitcher's Dirt Mound
	_box(field, Vector3(0.0, 0.015, -4.8), Vector3(13.2, 0.02, 12.2), mats["dirt"])
	_box(field, Vector3(0.0, 0.018, 0.8), Vector3(4.6, 0.02, 4.0), mats["dirt"])
	_box(field, Vector3(0.0, OUTFIELD_Y + 0.08, -13.5), Vector3(4.6, 0.18, 4.2), mats["dirt"])
	_box(field, Vector3(0.0, OUTFIELD_Y + 0.18, -13.5), Vector3(3.2, 0.10, 3.0), mats["dirt"])

	# 3. Home Plate Pentagon (white voxel home plate + angled point) & Left/Right Chalk Batter's Boxes
	_box(field, Vector3(0.0, 0.030, 0.72), Vector3(0.76, 0.024, 0.44), mats["chalk"])
	var hp_tip := _box(field, Vector3(0.0, 0.030, 1.02), Vector3(0.54, 0.024, 0.54), mats["chalk"])
	hp_tip.rotation.y = deg_to_rad(45.0)
	for sx: float in [-1.25, 1.25]:
		_box(field, Vector3(sx, 0.026, -0.35), Vector3(1.18, 0.018, 0.10), mats["chalk"])
		_box(field, Vector3(sx, 0.026, 1.95), Vector3(1.18, 0.018, 0.10), mats["chalk"])
		_box(field, Vector3(sx - 0.56, 0.026, 0.80), Vector3(0.10, 0.018, 2.38), mats["chalk"])
		_box(field, Vector3(sx + 0.56, 0.026, 0.80), Vector3(0.10, 0.018, 2.38), mats["chalk"])

	# 4. Crisp White 1st, 2nd & 3rd Canvas Base Pads
	var base_pts: Array[Vector3] = [
		Vector3(8.6, 0.038, -7.8),
		Vector3(0.0, OUTFIELD_Y + 0.038, -17.6),
		Vector3(-8.6, 0.038, -7.8),
	]
	for bp: Vector3 in base_pts:
		var pad := _box(field, bp, Vector3(0.72, 0.05, 0.72), mats["chalk"])
		pad.rotation.y = deg_to_rad(45.0)

	# 5. Bright Painted Chalk Foul Lines from Home Plate to Twin Golden Foul Poles
	for side: float in [-1.0, 1.0]:
		var p_home := Vector3(side * 0.42, 0.028, 0.78)
		var p_edge := Vector3(side * 5.2, 0.028, -11.4)
		_place_line_strip(field, p_home, p_edge, 0.14, mats["chalk"])
		var p_out0 := Vector3(side * 5.5, OUTFIELD_Y + 0.024, -12.1)
		var p_pole := Vector3(side * 14.3, OUTFIELD_Y + 0.024, -35.6)
		_place_line_strip(field, p_out0, p_pole, 0.16, mats["chalk"])


func _build_tiered_bleachers(mats: Dictionary) -> void:
	var stands := _subnode(self, "TieredBleachers")
	var fan_mats: Array[Material] = [mats["fan_red"], mats["fan_cyan"], mats["fan_gold"], mats["navy"]]
	for side: float in [-1.0, 1.0]:
		var stand_root := _subnode(stands, "Bleacher_%s" % ("L" if side < 0.0 else "R"))
		for row: int in range(4):
			var rx: float = side * (16.8 + float(row) * 1.25)
			var ry: float = 0.65 + float(row) * 0.85
			_box(stand_root, Vector3(rx, ry * 0.5, -14.0), Vector3(1.15, ry, 28.0), mats["navy"])
			_box(stand_root, Vector3(rx, ry + 0.08, -14.0), Vector3(0.95, 0.14, 27.6), mats["wood"])
			_bleacher_count += 1
			for s_i: int in range(7):
				if ((row * 3 + s_i + (1 if side > 0.0 else 0)) % 2) == 0:
					var fz: float = -25.0 + float(s_i) * 3.8 + float(row) * 0.45
					var fm: Material = fan_mats[(row + s_i) % fan_mats.size()]
					_box(stand_root, Vector3(rx, ry + 0.48, fz), Vector3(0.46, 0.64, 0.50), fm)
		# Front & back steel safety guardrails
		_box(stand_root, Vector3(side * 16.2, 1.35, -14.0), Vector3(0.12, 0.12, 28.0), mats["steel"])
		_box(stand_root, Vector3(side * 21.3, 4.15, -14.0), Vector3(0.14, 0.90, 28.0), mats["steel"])


func _build_cage_fencing(mats: Dictionary) -> void:
	var fence := _subnode(self, "CageFencing")
	var post_box := BoxMesh.new()
	post_box.size = Vector3(0.24, 5.4, 0.24)
	var rail_box := BoxMesh.new()
	rail_box.size = Vector3(0.14, 0.14, 40.0)
	var wire_panel := BoxMesh.new()
	wire_panel.size = Vector3(0.06, 5.0, 40.0)
	for sx: float in [-14.6, 14.6]:
		for k: int in range(9):
			var pz: float = -34.0 + float(k) * 5.0
			_mesh_child(fence, post_box, mats["steel"], Vector3(sx, 2.7, pz))
		_mesh_child(fence, rail_box, mats["steel"], Vector3(sx, 5.35, -14.0))
		_mesh_child(fence, rail_box, mats["steel"], Vector3(sx, 2.65, -14.0))
		_mesh_child(fence, wire_panel, mats["wire"], Vector3(sx, 2.6, -14.0))

	# Behind-batter backstop cage
	var back_rail := BoxMesh.new()
	back_rail.size = Vector3(15.4, 0.16, 0.16)
	var back_wire := BoxMesh.new()
	back_wire.size = Vector3(15.2, 5.0, 0.06)
	for bx: float in [-7.6, -3.8, 0.0, 3.8, 7.6]:
		_mesh_child(fence, post_box, mats["steel"], Vector3(bx, 2.7, 7.5))
	_mesh_child(fence, back_rail, mats["steel"], Vector3(0.0, 5.35, 7.5))
	_mesh_child(fence, back_rail, mats["gold"], Vector3(0.0, 2.7, 7.5))
	_mesh_child(fence, back_wire, mats["wire"], Vector3(0.0, 2.6, 7.5))


func _build_stadium_light_banks(mats: Dictionary) -> void:
	var bank_positions: Array[Vector3] = [
		Vector3(-15.2, 0.0, -34.0),
		Vector3(15.2, 0.0, -34.0),
		Vector3(-15.2, 0.0, -2.0),
		Vector3(15.2, 0.0, -2.0),
	]
	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.7
	cone_mesh.bottom_radius = 5.4
	cone_mesh.height = 14.5
	cone_mesh.radial_segments = 8
	for i: int in range(bank_positions.size()):
		var bp: Vector3 = bank_positions[i]
		var inward_x: float = 1.0 if bp.x < 0.0 else -1.0
		var tower := _subnode(self, "LightBank_%d" % i)
		tower.position = bp
		_box(tower, Vector3(0.0, 7.6, 0.0), Vector3(0.55, 15.2, 0.55), mats["steel"])
		_box(tower, Vector3(inward_x * 0.45, 15.4, 0.0), Vector3(1.1, 2.2, 3.6), mats["navy"])
		for row: int in range(2):
			for col: int in range(4):
				var ly: float = 14.85 + float(row) * 0.95
				var lz: float = -1.2 + float(col) * 0.80
				_box(tower, Vector3(inward_x * 1.05, ly, lz), Vector3(0.22, 0.42, 0.48), mats["lamp"])
		var cone := _mesh_child(tower, cone_mesh, mats["cone"], Vector3(inward_x * 4.4, 9.2, 0.0))
		cone.rotation.z = deg_to_rad(inward_x * 26.0)


func _build_pitching_machine(mats: Dictionary) -> void:
	# 2.2x prominent mound pitching machine mounted atop the raised pitcher's dirt mound
	var mach := _subnode(self, "MoundPitchingMachine")
	mach.position = Vector3(0.0, OUTFIELD_Y + 0.22, -13.5)
	# Heavy steel tripod chassis & gold trim plate
	_box(mach, Vector3(0.0, 0.22, 0.0), Vector3(2.8, 0.44, 2.4), mats["steel"])
	_box(mach, Vector3(0.0, 1.35, 0.0), Vector3(2.05, 1.85, 1.75), mats["navy"])
	_box(mach, Vector3(0.0, 1.35, 0.92), Vector3(1.65, 0.34, 0.14), mats["gold"])
	# Tall stacked white baseball feeder hopper
	_box(mach, Vector3(0.0, 2.85, -0.35), Vector3(1.28, 1.30, 1.15), mats["steel"])
	for row: int in range(2):
		for bx: float in [-0.30, 0.0, 0.30]:
			_box(mach, Vector3(bx, 3.55 + float(row) * 0.24, -0.35), Vector3(0.24, 0.24, 0.24), mats["ball"])
	# Oversized spinning bright-orange/gold dual launch wheels
	_wheel_l = _box(mach, Vector3(-0.62, 1.95, 1.08), Vector3(0.38, 1.10, 1.10), mats["orange_wheel"])
	_wheel_r = _box(mach, Vector3(0.62, 1.95, 1.08), Vector3(0.38, 1.10, 1.10), mats["orange_wheel"])
	# Flashing amber->gold strobe mast
	_box(mach, Vector3(0.0, 2.72, 0.85), Vector3(0.22, 0.92, 0.22), mats["steel"])
	_box(mach, Vector3(0.0, 3.28, 0.85), Vector3(0.52, 0.42, 0.52), _strobe_mat)
	# Glowing Label3D radar speed sign facing the batter
	_box(mach, Vector3(0.0, 0.62, 0.96), Vector3(1.90, 0.68, 0.16), mats["board_bg"])
	_radar_label = _make_label3d("88 MPH", 64, Color(1.0, 0.88, 0.22))
	_radar_label.position = Vector3(0.0, 0.62, 1.08)
	mach.add_child(_radar_label)
	_last_radar_text = "88 MPH"


func _build_distance_markers_and_foul_poles(mats: Dictionary) -> void:
	var markers := _subnode(self, "DistanceMarkers")
	var dists: Array[Array] = [
		["150 FT", -16.0],
		["250 FT", -22.5],
		["350 FT", -29.0],
		["450 FT", -35.2],
	]
	for entry: Array in dists:
		var txt: String = str(entry[0])
		var mz: float = float(entry[1])
		for sx: float in [-13.6, 13.6]:
			var post := _subnode(markers, "Dist_%s_%s" % [txt.replace(" ", ""), "L" if sx < 0.0 else "R"])
			post.position = Vector3(sx, OUTFIELD_Y, mz)
			_box(post, Vector3(0.0, 1.4, 0.0), Vector3(0.18, 2.8, 0.18), mats["steel"])
			_box(post, Vector3(0.0, 2.85, 0.0), Vector3(2.1, 0.85, 0.18), mats["navy"])
			var lbl := _make_label3d(txt, 72, Color(1.0, 0.88, 0.26))
			lbl.position = Vector3(0.0, 2.85, 0.12)
			post.add_child(lbl)

	# Twin Golden Foul Poles + Banners
	for sx: float in [-14.4, 14.4]:
		var fp := _subnode(markers, "FoulPole_%s" % ("L" if sx < 0.0 else "R"))
		fp.position = Vector3(sx, OUTFIELD_Y, -35.8)
		_box(fp, Vector3(0.0, 6.2, 0.0), Vector3(0.30, 12.4, 0.30), mats["gold"])
		var dir_in: float = 1.0 if sx < 0.0 else -1.0
		_box(fp, Vector3(dir_in * 0.52, 8.2, 0.0), Vector3(0.85, 4.6, 0.08), mats["gold"])


func _build_outfield_scoreboard(mats: Dictionary) -> void:
	var sb := _subnode(self, "OutfieldScoreboard")
	sb.position = Vector3(0.0, 11.5, -36.8)
	_box(sb, Vector3(-6.2, -5.75, -0.35), Vector3(0.62, 11.5, 0.62), mats["steel"])
	_box(sb, Vector3(6.2, -5.75, -0.35), Vector3(0.62, 11.5, 0.62), mats["steel"])
	_box(sb, Vector3(0.0, 0.0, -0.25), Vector3(14.8, 5.4, 0.60), mats["steel"])
	_box(sb, Vector3(0.0, 0.0, 0.08), Vector3(14.0, 4.6, 0.10), mats["board_bg"])
	_box(sb, Vector3(0.0, 2.52, 0.10), Vector3(14.4, 0.32, 0.16), mats["gold"])

	var specs: Array[Array] = [
		[1.55, 118, Color(1.0, 0.86, 0.24)],
		[0.48, 92, Color(0.95, 0.97, 1.0)],
		[-0.55, 86, Color(0.32, 0.94, 1.0)],
		[-1.58, 76, Color(0.42, 0.96, 0.58)],
	]
	for i: int in range(specs.size()):
		var sp: Array = specs[i]
		var lbl := _make_label3d("", int(sp[1]), sp[2])
		lbl.position = Vector3(0.0, float(sp[0]), 0.18)
		sb.add_child(lbl)
		_sb_labels.append(lbl)


func sync_from_sim(sim: GameSim, dt: float) -> void:
	_ensure_built()
	var cage: Variant = sim.get("batting_cage") if sim != null else null
	var show_facility: bool = (
		cage is Object
		and bool((cage as Object).get("active"))
		and int((cage as Object).get("activity")) != BattingCageScript.Activity.DEMOLITION_LAB
	)
	if visible != show_facility:
		visible = show_facility
	if not show_facility:
		_wheel_spin_speed = 0.0
		return

	var step_dt: float = clampf(dt, 0.0, 0.1)
	_time += step_dt
	var act_v: Variant = (cage as Object).get("activities")
	var act_id: int = int((cage as Object).get("activity"))
	var windup_t: float = clampf(float((act_v as Object).get("pitch_windup_t")), 0.0, 1.0) if act_v is Object else 0.0

	_wheel_spin_speed = lerpf(5.0, 32.0, windup_t)
	if _wheel_l != null and _wheel_r != null:
		_wheel_l.rotation.x += _wheel_spin_speed * step_dt
		_wheel_r.rotation.x -= _wheel_spin_speed * step_dt
	if _strobe_mat != null:
		var strobe_col: Color = Color(1.0, 0.52, 0.12).lerp(Color(1.0, 0.92, 0.24), windup_t)
		var pulse: float = 0.5 + 0.5 * sin(_time * (14.0 if windup_t > 0.1 else 3.5))
		_strobe_mat.albedo_color = strobe_col
		_strobe_mat.emission = strobe_col
		_strobe_mat.emission_energy_multiplier = lerpf(1.2, 3.8, maxf(windup_t, pulse * 0.4))

	if _radar_label != null and act_v is Object:
		var snap: Dictionary = (act_v as Object).get_activity_snapshot()
		var mph_val: int = int(snap.get("pitch_speed_mph", 88))
		var r_txt: String = "%d MPH" % mph_val
		if _last_radar_text != r_txt:
			_last_radar_text = r_txt
			_radar_label.text = r_txt

	_sync_scoreboard_text(sim, act_id, act_v)


func _sync_scoreboard_text(sim: GameSim, act_id: int, act_v: Variant) -> void:
	var l0: String = "BATTING PRACTICE"
	var l1: String = "STREAK 0  ·  SCORE 0"
	var l2: String = "STEP INTO THE BOX — READY"
	var l3: String = "TRAINING GROUNDS"

	if act_v is Object:
		var ao: Object = act_v
		if act_id == BattingCageScript.Activity.HOME_RUN_DERBY:
			var pnum: int = int(ao.get("derby_pitch_num"))
			var dsc: int = int(ao.get("derby_score"))
			var hrs: int = int(ao.get("derby_home_runs"))
			var lng: int = int(round(float(ao.get("derby_longest_ft"))))
			l0 = "HOME RUN DERBY · PITCH %d/10" % mini(10, pnum)
			l1 = "SCORE %d  ·  HR %d  ·  LONG %d FT" % [dsc, hrs, lng]
			var med: int = clampi(int(ao.get("derby_medal")), 0, 3)
			l3 = MEDAL_LABELS[med]
		else:
			var strk: int = int(ao.get("bp_streak"))
			var best: int = int(ao.get("bp_best_streak"))
			var bsc: int = int(ao.get("bp_score"))
			l1 = "STREAK %d  ·  BEST %d  ·  SCORE %d" % [strk, best, bsc]

		var grade: String = str(ao.get("bp_last_grade"))
		var mph: int = int(round(float(ao.get("bp_last_exit_mph"))))
		var dist_ft: int = int(round(float(ao.get("bp_last_distance_ft"))))
		if not grade.is_empty() and mph > 0:
			l2 = "%s! %d MPH · %d FT" % [grade.to_upper(), mph, dist_ft]

	if sim != null and sim.economy != null and sim.economy.meta != null:
		var tm_v: Variant = sim.economy.meta.get("training_mastery")
		if tm_v is Object:
			var rank: int = int((tm_v as Object).get("mastery_rank"))
			if rank >= 5:
				l3 = "★ HALL OF FAME ★  ·  " + l3
			elif rank > 0:
				l3 = "MASTERY RANK %d  ·  " % rank + l3

	var next_lines: PackedStringArray = PackedStringArray([l0, l1, l2, l3])
	for i: int in range(mini(_sb_labels.size(), next_lines.size())):
		if _sb_lines[i] != next_lines[i]:
			_sb_lines[i] = next_lines[i]
			_sb_labels[i].text = next_lines[i]


static func _place_line_strip(parent: Node3D, a: Vector3, b: Vector3, width: float, mat: Material) -> void:
	var diff: Vector3 = b - a
	var seg_len: float = diff.length()
	if seg_len < 0.05:
		return
	var mi := _box(parent, (a + b) * 0.5, Vector3(width, 0.018, seg_len), mat)
	mi.rotation.y = atan2(diff.x, diff.z)


static func _make_label3d(txt: String, font_sz: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = txt
	l.font_size = font_sz
	l.pixel_size = 0.0085
	l.modulate = col
	l.outline_size = 10
	l.outline_modulate = Color(0.04, 0.06, 0.10, 0.95)
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return l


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
