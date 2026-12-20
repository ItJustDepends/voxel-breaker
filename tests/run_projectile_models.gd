extends SceneTree

const Swarm := preload("res://scripts/view/ball_swarm_view.gd")
const Models := preload("res://scripts/view/projectile_models.gd")
var errors := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		printerr("FAILED ", label)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var arena := Node3D.new()
	root.add_child(arena)
	var view := Swarm.new()
	view.setup(arena)
	var sim := GameSim.new()
	sim.load_incremental_stage(6, 3, 1, false)
	sim.phase = VoxelTypes.GamePhase.PLAYING
	for i: int in range(Swarm.MAX_BALLS):
		var b: VoxelTypes.BallState = sim.balls[i]
		b.active = true
		b.pos = Vector3(i * 0.1, 3, -10)
		b.prev_pos = b.pos
		b.vel = Vector3.UP * 30 if i % 2 else Vector3.FORWARD * 25
		b.element = i % 6 if i % 6 < 4 else 0
		b.is_split_echo = i % 6 == 4
		b.meteor = i % 6 == 5
		check(Models.kind_for(b) == i % 6, "ball mapping %d" % i)
	view.update_balls_and_trails(sim, 0.016)
	var counts := [9, 9, 8, 8, 8, 8]
	for i: int in range(counts.size()):
		var batch := view._shell_batches[i]
		check(batch.visible_instance_count == counts[i], Models.LABELS[i])
		check(batch.mesh.get_surface_count() == 1, "one surface per type")
		check(batch.get_instance_transform(0).is_finite(), "vertical shot basis")
		print(Models.LABELS[i], " triangles ", batch.mesh.surface_get_array_index_len(0) / 3)
	for b: VoxelTypes.BallState in sim.balls:
		b.meteor = true
	view.update_balls_and_trails(sim, 0.016)
	check(view._shell_batches[Models.Kind.METEOR].visible_instance_count == Swarm.MAX_BALLS, "meteor priority")
	check(view._shell_batches[Models.Kind.EMBER].visible_instance_count == 0, "empty batch")
	var h: VoxelTypes.HazardOrbState = sim.hazards[0]
	h.active = true
	h.vel = Vector3.ZERO
	for reflected: bool in [false, true, false]:
		h.parried = reflected
		view.update_orbs_and_hazards(sim, 1.0)
		check(view._hazard_nodes[0].mesh == view._hazard_meshes[int(reflected)], "parry and reuse")
	view.reset()
	for batch: MultiMesh in view._shell_batches:
		check(batch.visible_instance_count == 0, "clear shell")
	check(not view._hazard_nodes[0].visible, "clear turret shot")
	arena.free()
	print("Projectile model failures ", errors)
	quit(1 if errors else 0)
