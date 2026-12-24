extends SceneTree
## Headless regression for authored landmarks, interiors and gameplay cells.
const VoxelGridScript := preload("res://scripts/sim/voxel_grid.gd")
const StageBuilderScript := preload("res://scripts/levels/stage_builder.gd")
const GameSimScript := preload("res://scripts/sim/game_sim.gd")
const VoxelChunkViewScript := preload("res://scripts/view/voxel_chunk_view.gd")
const PlayerRigScript := preload("res://scripts/view/player_rig.gd")

const SAMPLES := [
	[Vector3i(46, 15, 51), Vector3i(19, 16, 27)],
	[Vector3i(31, 24, 42), Vector3i(26, 10, 33)],
	[Vector3i(8, 29, 10), Vector3i(31, 24, 17)],
	[Vector3i(63, 35, 56), Vector3i(13, 23, 33)],
	[Vector3i(46, 62, 21), Vector3i(43, 22, 28)],
	[Vector3i(54, 50, 43), Vector3i(38, 13, 32)],
	[Vector3i(47, 58, 17), Vector3i(47, 10, 16)]
]

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var failures := 0
	for stage in SAMPLES.size():
		var grid := VoxelGridScript.new()
		var meta := StageBuilderScript.build_incremental_stage(stage, -1, 1, grid)
		if grid.get_core_world_positions().size() != meta.core_count:
			push_error("Core count changed on %s" % meta.name)
			failures += 1
		for cell: Vector3i in SAMPLES[stage]:
			var before := grid.remaining_structure_voxels
			grid.damage_cell(cell, 1000000, true)
			if grid.get_mat(cell.x, cell.y, cell.z) != 0 or grid.remaining_structure_voxels != before - 1:
				push_error("Expected destructible structure on %s at %s" % [meta.name, cell])
				failures += 1
	var sim := GameSimScript.new()
	sim.load_incremental_stage(0, 0, 1, false)
	var view := VoxelChunkViewScript.new()
	root.add_child(view)
	view.sync_machinery(sim, 1.0, false)
	var batch := view._machinery.multimesh
	var intact := batch.visible_instance_count
	sim.grid.damage_cell(SAMPLES[0][0], 1000000, true)
	view.sync_machinery(sim, 1.1, false)
	if intact <= 5 or batch.visible_instance_count >= intact:
		push_error("Wheel should stop when its axle breaks")
		failures += 1
	view.sync_machinery(sim, 1.2, true)
	if batch.visible_instance_count != 0:
		push_error("Machinery should hide during X - ray")
		failures += 1
	sim.load_incremental_stage(5, 2, 2, false)
	view.sync_machinery(sim, 1.3, false)
	if batch.visible_instance_count == 0:
		push_error("Clockwork motion missing at higher material tiers")
		failures += 1
	view.free()
	var player := PlayerRigScript.new()
	root.add_child(player)
	for tier in 6:
		for weapon in [1, 2, 3, 0]:
			player.set_weapon_archetype(weapon)
			player.set_visual_tier(tier)
			if player._armor_addon_inst.visible != (tier > 0 and weapon != 1):
				push_error("Tier armor conflicts with character equipment")
				failures += 1
	player.free()
	print("Landmark failures ", failures)
	quit(int(failures > 0))
