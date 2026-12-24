extends MultiMeshInstance3D
## Moving faceplates over destructible machinery. All details share one draw call.
## Recheck the grid instead of keeping independent copies of destroyed parts.
const P := preload("res://scripts/levels/palettes.gd")
const OAK := Color("df9948")
const STEEL := Color("b1c5d6")
const GOLD := Color("ffca52")
const DARK := Color("364054")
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
	multimesh.instance_count = 128
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _part(origin: Vector3, axes: Basis, size: Vector3, color: Color) -> void:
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


func sync(sim: GameSim, time: float, hidden: bool) -> void:
	_count = 0
	var grid := sim.grid
	if not hidden and sim.stage_meta != null and not sim.is_daily_challenge_active():
		match sim.stage_meta.name.get_slice(" Mk.", 0):
			"Grand Timber Mill & Stone Compound":
				_rotor(grid, Vector3i(46, 15, 51), 9, time * 0.55, true)
				_rotor(grid, Vector3i(19, 16, 27), 3, -time * 3.1)
				_smoke(grid, Vector3i(10, 33, 18), time)
			"Fortified Brick Foundry":
				_smoke(grid, Vector3i(13, 36, 20), time)
				_smoke(grid, Vector3i(50, 32, 20), time + 0.4)
			"Clockwork Canyon Bastion":
				_rotor(grid, Vector3i(37, 48, 43), 7, time * 0.9)
				_rotor(grid, Vector3i(54, 50, 43), 9, -time * 0.7)
				_rotor(grid, Vector3i(15, 24, 60), 8, -time * 0.5)
				_rotor(grid, Vector3i(79, 24, 60), 8, time * 0.5)
	multimesh.visible_instance_count = _count
