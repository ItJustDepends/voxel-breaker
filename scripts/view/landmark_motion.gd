extends MultiMeshInstance3D
## Moving faceplates over destructible machinery & stage landmarks. All details share one draw call.
## Recheck the grid instead of keeping independent copies of destroyed parts.
const P := preload("res://scripts/levels/palettes.gd")
const OAK := Color("df9948")
const STEEL := Color("b1c5d6")
const GOLD := Color("ffca52")
const DARK := Color("364054")
const FROST_BANNER := Color("2e7cc4")
const CRIMSON_BANNER := Color("c9382a")
const MAX_PARTS: int = 256
var _count := 0


func _ready() -> void:
	var box := BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	box.material = mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = box
	multimesh.instance_count = MAX_PARTS
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _part(origin: Vector3, axes: Basis, size: Vector3, color: Color) -> void:
	if _count >= MAX_PARTS:
		return
	multimesh.set_instance_transform(_count, Transform3D(axes * Basis.from_scale(size), origin))
	multimesh.set_instance_color(_count, color)
	_count += 1


func _rotor(g: VoxelGrid, hub: Vector3i, radius: int, angle: float, timber := false) -> void:
	if g.get_mat(hub.x, hub.y, hub.z) != P.MAT_INDUSTRIAL_PIPE:
		return
	var ring := P.MAT_TIMBER_DARK if timber else P.MAT_SLATE_ROOF
	for dir in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.UP, Vector3i.DOWN]:
		var edge: Vector3i = hub + dir * radius + Vector3i.FORWARD
		if g.get_mat(edge.x, edge.y, edge.z) != ring:
			return
	var u := g.voxel_size
	var origin := g.cell_to_world_center(hub)
	var small := radius <= 3
	for i in 8:
		var axes := Basis(Vector3.BACK, angle + TAU * i / 8.0)
		var arm := axes.x * u
		_part(origin + arm * radius * 0.5, axes, Vector3(radius, 0.8, 0.65) * u, OAK if timber else STEEL)
		_part(origin + arm * radius, axes, Vector3(1.1, 1.0 if small else 2.1, 0.85) * u, STEEL if small else GOLD)
	_part(origin + Vector3.BACK * u * 0.65, Basis(Vector3.BACK, angle), Vector3(1.6, 1.6, 0.6) * u, DARK)


func _smoke(g: VoxelGrid, cap: Vector3i, time: float) -> void:
	if g.get_mat(cap.x - 2, cap.y, cap.z) == 0 or g.get_mat(cap.x + 2, cap.y, cap.z) == 0:
		return
	for i in 5:
		var t := fposmod(time * 0.34 + i * 0.2, 1.0)
		var pos := g.cell_to_world_center(cap) + Vector3(t * t * 5.0, 1.0 + t * 9.0, sin(t * 6.0)) * g.voxel_size
		_part(pos, Basis(Vector3.UP, t * 2.0), Vector3.ONE * g.voxel_size * 1.8 * sin(t * PI), Color("8993a2"))


func _banner_if_solid(g: VoxelGrid, anchor: Vector3i, time: float, cloth: Color, trim: Color) -> void:
	if not g.in_bounds(anchor.x, anchor.y, anchor.z) or g.get_mat(anchor.x, anchor.y, anchor.z) == 0:
		return
	var u := g.voxel_size
	var base := g.cell_to_world_center(anchor) + Vector3(0.0, u * 0.8, u * 0.7)
	var sway := sin(time * 3.4 + float(anchor.x) * 0.3) * 0.24
	var axes := Basis(Vector3.RIGHT, sway) * Basis(Vector3.UP, sway * 0.35)
	_part(base - Vector3(0.0, u * 1.6, 0.0), axes, Vector3(u * 1.4, u * 3.2, u * 0.28), cloth)
	_part(base - Vector3(0.0, u * 3.1, 0.0), axes, Vector3(u * 1.45, u * 0.55, u * 0.32), trim)


func _fan_if_solid(g: VoxelGrid, anchor: Vector3i, time: float, speed: float) -> void:
	if not g.in_bounds(anchor.x, anchor.y, anchor.z) or g.get_mat(anchor.x, anchor.y, anchor.z) == 0:
		return
	var u := g.voxel_size
	var origin := g.cell_to_world_center(anchor) + Vector3(0.0, 0.0, u * 0.65)
	for i in 4:
		var axes := Basis(Vector3.BACK, time * speed + float(i) * (PI * 0.5))
		_part(origin + axes.x * (u * 1.4), axes, Vector3(u * 2.6, u * 0.65, u * 0.3), STEEL)
	_part(origin, Basis.IDENTITY, Vector3(u * 1.1, u * 1.1, u * 0.5), DARK)


func sync(sim: GameSim, time: float, hidden: bool) -> void:
	_count = 0
	var grid := sim.grid
	if not hidden and sim.stage_meta != null and not sim.is_daily_challenge_active():
		var stage_base := sim.stage_meta.name.get_slice(" Mk.", 0)
		match stage_base:
			"Grand Timber Mill & Stone Compound":
				_rotor(grid, Vector3i(46, 15, 51), 9, time * 0.55, true)
				_rotor(grid, Vector3i(19, 16, 27), 3, -time * 3.1)
				_smoke(grid, Vector3i(10, 33, 18), time)
			"Fortified Brick Foundry":
				_smoke(grid, Vector3i(13, 36, 20), time)
				_smoke(grid, Vector3i(50, 32, 20), time + 0.4)
				_fan_if_solid(grid, Vector3i(31, 24, 42), time, 4.2)
			"Clockwork Canyon Bastion":
				_rotor(grid, Vector3i(37, 48, 43), 7, time * 0.9)
				_rotor(grid, Vector3i(54, 50, 43), 9, -time * 0.7)
				_rotor(grid, Vector3i(15, 24, 60), 8, -time * 0.5)
				_rotor(grid, Vector3i(79, 24, 60), 8, time * 0.5)
			_:
				if stage_base.contains("Frost"):
					_banner_if_solid(grid, Vector3i(16, 20, 34), time, FROST_BANNER, GOLD)
					_banner_if_solid(grid, Vector3i(48, 20, 34), time + 0.7, FROST_BANNER, GOLD)
				elif stage_base.contains("Refinery") or stage_base.contains("Depot"):
					_fan_if_solid(grid, Vector3i(24, 18, 36), time, 4.4)
					_fan_if_solid(grid, Vector3i(40, 18, 36), time, -3.8)
				elif stage_base.contains("Citadel") or stage_base.contains("Fortress") or stage_base.contains("Colossal"):
					_banner_if_solid(grid, Vector3i(20, 24, 34), time, CRIMSON_BANNER, GOLD)
					_banner_if_solid(grid, Vector3i(44, 24, 34), time + 0.5, CRIMSON_BANNER, GOLD)
	multimesh.visible_instance_count = _count
