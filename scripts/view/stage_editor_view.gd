class_name StageEditorView
extends Node3D

## Milestone 13 In-Game 3D Voxel Stage Editor Viewport & Orbit Camera.
## Renders StageEditorSession's 32x24x32 sparse canvas via a single pooled
## MultiMeshInstance3D, plus a glowing wireframe brush cursor, X-mirror ghost
## cursor, ground height guide, and smooth orbit camera. Zero draw calls when
## inactive; zero leaks under headless or Vulkan.

const EditorSession := preload("res://scripts/sim/stage_editor_session.gd")

const EDITOR_WORLD_POS := Vector3(0.0, 46.0, -24.0)
const VOXEL_SIZE: float = 0.50
const CANVAS_W: int = EditorSession.CANVAS_W
const CANVAS_H: int = EditorSession.CANVAS_H
const CANVAS_D: int = EditorSession.CANVAS_D
const MAX_VOXELS: int = CANVAS_W * CANVAS_H * CANVAS_D

var _built: bool = false
var _active: bool = false
var _time: float = 0.0
var _orbit_yaw: float = 0.48
var _orbit_pitch: float = 0.44
var _orbit_dist: float = 21.5
var _orbit_target_y: float = 4.2

var _voxel_mm: MultiMesh
var _voxel_mmi: MultiMeshInstance3D
var _cursor_root: Node3D
var _cursor_wire_mat: StandardMaterial3D
var _cursor_fill_mat: StandardMaterial3D
var _mirror_root: Node3D
var _mirror_wire_mat: StandardMaterial3D
var _ground_guide: MeshInstance3D
var _cursor_cell: Vector3i = Vector3i(16, 2, 16)
var _last_brush: int = EditorSession.Brush.SINGLE
var _last_mirror: bool = false


func _init() -> void:
	visible = false


func _ready() -> void:
	visible = _active


func is_active() -> bool:
	return _active


func set_active(enabled: bool, session: EditorSession = null) -> void:
	_ensure_built()
	_active = enabled
	visible = enabled
	if not enabled:
		if _voxel_mm != null:
			_voxel_mm.visible_instance_count = 0
		return
	_orbit_yaw = 0.48
	_orbit_pitch = 0.44
	_orbit_dist = 21.5
	_orbit_target_y = 4.2
	_time = 0.0
	if session != null:
		sync_from_session(session)


func get_rendered_voxel_count() -> int:
	if not _active or _voxel_mm == null:
		return 0
	return _voxel_mm.visible_instance_count


func sync_from_session(session: EditorSession) -> void:
	_ensure_built()
	if session == null or _voxel_mm == null:
		return
	var cells: Array[Dictionary] = session.get_render_cells()
	var count: int = mini(cells.size(), MAX_VOXELS)
	for i: int in range(count):
		var entry: Dictionary = cells[i]
		var c: Vector3i = entry["cell"]
		var col: Color = entry["color"]
		var pi: int = int(entry.get("palette_idx", 22))
		var emit_v: float = _palette_emissive(pi)
		_voxel_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, cell_to_local(c)))
		_voxel_mm.set_instance_color(i, col)
		_voxel_mm.set_instance_custom_data(i, Color(emit_v, 0.0, 0.0, 0.0))
	_voxel_mm.visible_instance_count = count if _active else 0
	set_cursor_visual(session.cursor_cell, session.brush, session.x_mirror, session.box_anchor)


func set_cursor_visual(
	cell: Vector3i,
	brush: int = 0,
	x_mirror: bool = false,
	box_anchor: Vector3i = Vector3i(-1, -1, -1)
) -> void:
	_ensure_built()
	_cursor_cell = _clamp_cell(cell)
	_last_brush = brush
	_last_mirror = x_mirror
	if _cursor_root == null or _mirror_root == null:
		return

	var span := Vector3.ONE
	var center_local: Vector3 = cell_to_local(_cursor_cell)
	if brush == EditorSession.Brush.CUBE_3X3:
		span = Vector3(3.0, 3.0, 3.0)
	elif brush == EditorSession.Brush.BOX_FILL and box_anchor.x >= 0:
		var a: Vector3i = _clamp_cell(box_anchor)
		var b: Vector3i = _cursor_cell
		var lo := Vector3i(mini(a.x, b.x), mini(a.y, b.y), mini(a.z, b.z))
		var hi := Vector3i(maxi(a.x, b.x), maxi(a.y, b.y), maxi(a.z, b.z))
		span = Vector3(float(hi.x - lo.x + 1), float(hi.y - lo.y + 1), float(hi.z - lo.z + 1))
		center_local = (cell_to_local(lo) + cell_to_local(hi)) * 0.5

	var pad: float = VOXEL_SIZE * 1.04
	_cursor_root.position = center_local
	_cursor_root.scale = span * pad

	var is_erase: bool = (brush == EditorSession.Brush.ERASE)
	var wire_col: Color = Color(1.0, 0.28, 0.22) if is_erase else Color(1.0, 0.88, 0.26)
	_cursor_wire_mat.albedo_color = wire_col
	_cursor_wire_mat.emission = wire_col
	_cursor_fill_mat.albedo_color = Color(wire_col.r, wire_col.g, wire_col.b, 0.20)

	if _ground_guide != null:
		_ground_guide.position = Vector3(center_local.x, 0.025, center_local.z)
		_ground_guide.scale = Vector3(span.x * pad, 1.0, span.z * pad)

	_mirror_root.visible = x_mirror
	if x_mirror:
		var m_cell := Vector3i((CANVAS_W - 1) - _cursor_cell.x, _cursor_cell.y, _cursor_cell.z)
		var m_center: Vector3 = cell_to_local(m_cell)
		if brush == EditorSession.Brush.BOX_FILL and box_anchor.x >= 0:
			var ma := Vector3i((CANVAS_W - 1) - _clamp_cell(box_anchor).x, _clamp_cell(box_anchor).y, _clamp_cell(box_anchor).z)
			var lo_m := Vector3i(mini(ma.x, m_cell.x), mini(ma.y, m_cell.y), mini(ma.z, m_cell.z))
			var hi_m := Vector3i(maxi(ma.x, m_cell.x), maxi(ma.y, m_cell.y), maxi(ma.z, m_cell.z))
			m_center = (cell_to_local(lo_m) + cell_to_local(hi_m)) * 0.5
		_mirror_root.position = m_center
		_mirror_root.scale = span * pad


func step_orbit(dt: float, look_delta: Vector2 = Vector2.ZERO, zoom_delta: float = 0.0, pan_y: float = 0.0) -> void:
	if not _active:
		return
	var step_dt: float = clampf(dt, 0.0, 0.1)
	_time += step_dt
	_orbit_yaw = wrapf(_orbit_yaw - look_delta.x, -PI, PI)
	_orbit_pitch = clampf(_orbit_pitch + look_delta.y, 0.12, 1.32)
	_orbit_dist = clampf(_orbit_dist + zoom_delta, 8.0, 38.0)
	_orbit_target_y = clampf(_orbit_target_y + pan_y * step_dt * 8.0, 1.0, 11.0)
	if _cursor_wire_mat != null:
		var pulse: float = 2.0 + sin(_time * 6.5) * 0.55
		_cursor_wire_mat.emission_energy_multiplier = pulse
		if _mirror_wire_mat != null:
			_mirror_wire_mat.emission_energy_multiplier = pulse * 0.85


func apply_camera(cam: Camera3D) -> void:
	if not _active or cam == null:
		return
	var focus: Vector3 = EDITOR_WORLD_POS + Vector3(0.0, _orbit_target_y, 0.0)
	var horiz: float = cos(_orbit_pitch) * _orbit_dist
	var offset := Vector3(sin(_orbit_yaw) * horiz, sin(_orbit_pitch) * _orbit_dist, cos(_orbit_yaw) * horiz)
	cam.look_at_from_position(focus + offset, focus, Vector3.UP)
	cam.fov = 56.0


func cell_to_local(cell: Vector3i) -> Vector3:
	return Vector3(
		(float(cell.x) - float(CANVAS_W) * 0.5 + 0.5) * VOXEL_SIZE,
		(float(cell.y) + 0.5) * VOXEL_SIZE,
		(float(cell.z) - float(CANVAS_D) * 0.5 + 0.5) * VOXEL_SIZE
	)


func cell_to_world(cell: Vector3i) -> Vector3:
	return EDITOR_WORLD_POS + cell_to_local(cell)


func world_to_cell(world_pos: Vector3) -> Vector3i:
	var lp: Vector3 = world_pos - EDITOR_WORLD_POS
	return _clamp_cell(Vector3i(
		int(floor(lp.x / VOXEL_SIZE + float(CANVAS_W) * 0.5)),
		int(floor(lp.y / VOXEL_SIZE)),
		int(floor(lp.z / VOXEL_SIZE + float(CANVAS_D) * 0.5))
	))


func raycast_cursor_cell(
	cam: Camera3D,
	screen_pos: Vector2,
	session: EditorSession = null,
	place_adjacent: bool = true
) -> Vector3i:
	if cam == null or not cam.is_inside_tree():
		return _cursor_cell
	var origin: Vector3 = cam.project_ray_origin(screen_pos)
	var dir: Vector3 = cam.project_ray_normal(screen_pos).normalized()
	if dir.length_squared() < 1e-6:
		return _cursor_cell

	if session != null:
		var step_len: float = VOXEL_SIZE * 0.35
		var max_dist: float = 64.0
		var prev_cell := Vector3i(-1, -1, -1)
		var dist: float = 0.5
		while dist <= max_dist:
			var wp: Vector3 = origin + dir * dist
			var lp: Vector3 = wp - EDITOR_WORLD_POS
			var cx: int = int(floor(lp.x / VOXEL_SIZE + float(CANVAS_W) * 0.5))
			var cy: int = int(floor(lp.y / VOXEL_SIZE))
			var cz: int = int(floor(lp.z / VOXEL_SIZE + float(CANVAS_D) * 0.5))
			var c := Vector3i(cx, cy, cz)
			if session.is_in_bounds(c):
				if session.get_voxel(c) > 0:
					if place_adjacent and prev_cell.x >= 0 and session.is_in_bounds(prev_cell) and session.get_voxel(prev_cell) == 0:
						return prev_cell
					return c
				prev_cell = c
			elif lp.y < 0.0:
				break
			dist += step_len

	var floor_plane := Plane(Vector3.UP, EDITOR_WORLD_POS.y)
	var hit: Variant = floor_plane.intersects_ray(origin, dir)
	if hit != null:
		var hp: Vector3 = hit
		var cell: Vector3i = world_to_cell(hp + Vector3(0.0, VOXEL_SIZE * 0.1, 0.0))
		return Vector3i(cell.x, 0, cell.z)
	return _cursor_cell


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	position = EDITOR_WORLD_POS
	_build_baseplate_and_grid()
	_build_voxel_multimesh()
	_build_cursors()


func _build_baseplate_and_grid() -> void:
	var w_span: float = float(CANVAS_W) * VOXEL_SIZE
	var d_span: float = float(CANVAS_D) * VOXEL_SIZE

	var plinth := MeshInstance3D.new()
	plinth.name = "EditorPlinth"
	var pb := BoxMesh.new()
	pb.size = Vector3(w_span + 0.8, 0.36, d_span + 0.8)
	plinth.mesh = pb
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.14, 0.16, 0.21)
	pm.roughness = 0.85
	plinth.material_override = pm
	plinth.position = Vector3(0.0, -0.18, 0.0)
	plinth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(plinth)

	var grid_mi := MeshInstance3D.new()
	grid_mi.name = "EditorGridLines"
	grid_mi.mesh = _build_grid_mesh(w_span, d_span)
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.vertex_color_use_as_albedo = true
	gm.no_depth_test = false
	grid_mi.material_override = gm
	grid_mi.position = Vector3(0.0, 0.008, 0.0)
	grid_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(grid_mi)


func _build_grid_mesh(w_span: float, d_span: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var half_w: float = w_span * 0.5
	var half_d: float = d_span * 0.5
	var minor_c := Color(0.32, 0.38, 0.48, 1.0)
	var major_c := Color(0.48, 0.58, 0.72, 1.0)
	var sym_c := Color(0.24, 0.92, 1.0, 1.0)

	for ix: int in range(0, CANVAS_W + 1, 2):
		var x: float = -half_w + float(ix) * VOXEL_SIZE
		var c: Color = sym_c if ix == (CANVAS_W / 2) else (major_c if ix % 8 == 0 else minor_c)
		st.set_color(c); st.add_vertex(Vector3(x, 0.0, -half_d))
		st.set_color(c); st.add_vertex(Vector3(x, 0.0, half_d))
	for iz: int in range(0, CANVAS_D + 1, 2):
		var z: float = -half_d + float(iz) * VOXEL_SIZE
		var c: Color = major_c if iz % 8 == 0 else minor_c
		st.set_color(c); st.add_vertex(Vector3(-half_w, 0.0, z))
		st.set_color(c); st.add_vertex(Vector3(half_w, 0.0, z))
	return st.commit()


func _build_voxel_multimesh() -> void:
	var ub := BoxMesh.new()
	ub.size = Vector3.ONE * (VOXEL_SIZE * 0.985)
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode blend_mix,depth_draw_opaque,cull_back,diffuse_lambert,specular_schlick_ggx;\nvarying flat vec3 v_col;varying flat float v_emit;varying flat vec3 v_wn;\nvoid vertex(){v_col=COLOR.rgb;v_emit=INSTANCE_CUSTOM.r;v_wn=normalize((MODEL_MATRIX*vec4(NORMAL,0.)).xyz);}\nvoid fragment(){float shade=1.0+v_wn.y*0.09-abs(v_wn.x)*0.04;ALBEDO=clamp(v_col*shade,vec3(0.),vec3(1.));ROUGHNESS=v_emit>0.1?0.22:0.78;METALLIC=0.05;SPECULAR=0.22;EMISSION=v_col*v_emit;}\n"
	var sm := ShaderMaterial.new()
	sm.shader = sh
	ub.material = sm

	_voxel_mm = MultiMesh.new()
	_voxel_mm.transform_format = MultiMesh.TRANSFORM_3D
	_voxel_mm.use_colors = true
	_voxel_mm.use_custom_data = true
	_voxel_mm.mesh = ub
	_voxel_mm.instance_count = MAX_VOXELS
	_voxel_mm.visible_instance_count = 0

	_voxel_mmi = MultiMeshInstance3D.new()
	_voxel_mmi.name = "EditorVoxelsMM"
	_voxel_mmi.multimesh = _voxel_mm
	_voxel_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_voxel_mmi.custom_aabb = AABB(Vector3(-10.0, -1.0, -10.0), Vector3(20.0, 16.0, 20.0))
	add_child(_voxel_mmi)


func _build_cursors() -> void:
	var wire_mesh: ArrayMesh = _build_unit_wire_cube()

	_cursor_wire_mat = StandardMaterial3D.new()
	_cursor_wire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_cursor_wire_mat.albedo_color = Color(1.0, 0.88, 0.26)
	_cursor_wire_mat.emission_enabled = true
	_cursor_wire_mat.emission = Color(1.0, 0.88, 0.26)
	_cursor_wire_mat.emission_energy_multiplier = 2.2

	_cursor_fill_mat = StandardMaterial3D.new()
	_cursor_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_cursor_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_cursor_fill_mat.albedo_color = Color(1.0, 0.88, 0.26, 0.20)
	_cursor_fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_cursor_root = Node3D.new()
	_cursor_root.name = "BrushCursor"
	var cw := MeshInstance3D.new()
	cw.mesh = wire_mesh
	cw.material_override = _cursor_wire_mat
	cw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cursor_root.add_child(cw)
	var cf := MeshInstance3D.new()
	var fb := BoxMesh.new()
	fb.size = Vector3.ONE * 0.96
	cf.mesh = fb
	cf.material_override = _cursor_fill_mat
	cf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cursor_root.add_child(cf)
	add_child(_cursor_root)

	_mirror_wire_mat = StandardMaterial3D.new()
	_mirror_wire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mirror_wire_mat.albedo_color = Color(0.24, 0.94, 1.0)
	_mirror_wire_mat.emission_enabled = true
	_mirror_wire_mat.emission = Color(0.24, 0.94, 1.0)
	_mirror_wire_mat.emission_energy_multiplier = 1.9

	_mirror_root = Node3D.new()
	_mirror_root.name = "MirrorGhostCursor"
	_mirror_root.visible = false
	var mw := MeshInstance3D.new()
	mw.mesh = wire_mesh
	mw.material_override = _mirror_wire_mat
	mw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mirror_root.add_child(mw)
	add_child(_mirror_root)

	_ground_guide = MeshInstance3D.new()
	_ground_guide.name = "CursorGroundGuide"
	var gb := BoxMesh.new()
	gb.size = Vector3(1.0, 0.02, 1.0)
	_ground_guide.mesh = gb
	var gm := StandardMaterial3D.new()
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.albedo_color = Color(1.0, 0.92, 0.35, 0.34)
	_ground_guide.material_override = gm
	_ground_guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ground_guide)


static func _build_unit_wire_cube() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var h: float = 0.5
	var corners: Array[Vector3] = [
		Vector3(-h, -h, -h), Vector3(h, -h, -h), Vector3(h, -h, h), Vector3(-h, -h, h),
		Vector3(-h, h, -h), Vector3(h, h, -h), Vector3(h, h, h), Vector3(-h, h, h),
	]
	var edges: PackedInt32Array = PackedInt32Array([
		0, 1, 1, 2, 2, 3, 3, 0,
		4, 5, 5, 6, 6, 7, 7, 4,
		0, 4, 1, 5, 2, 6, 3, 7,
	])
	for i: int in range(0, edges.size(), 2):
		st.add_vertex(corners[edges[i]])
		st.add_vertex(corners[edges[i + 1]])
	return st.commit()


static func _palette_emissive(pi: int) -> float:
	if pi == 243 or pi == 244:
		return 1.35
	if pi == 254:
		return 1.10
	if pi >= 250 and pi <= 253:
		return 0.85
	if pi == 241 or pi == 242:
		return 0.45
	return 0.0


static func _clamp_cell(c: Vector3i) -> Vector3i:
	return Vector3i(
		clampi(c.x, 0, CANVAS_W - 1),
		clampi(c.y, 0, CANVAS_H - 1),
		clampi(c.z, 0, CANVAS_D - 1)
	)
