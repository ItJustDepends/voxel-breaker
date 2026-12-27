extends SceneTree

## Run with --headless --script res://tests/run_career_opening.gd
## Two fresh careers, no save access. Exercise real physics rather than the
## progression model. Print timings for comparison without enforcing a speed limit.
const Manager := preload("res://scripts/sim/manager_mode_controller.gd")
const HZ := 120
const DT := 1.0 / HZ
const PURCHASES := [
	"upg_ball_dmg", "upg_charge_swing", "upg_crater_radius", "crew_rookie_batter",
	"crew_pitching_cannon", "upg_max_balls", "upg_ball_dmg", "crew_pitching_cannon",
]


func _init() -> void:
	var managed := _play(true)
	var unattended := _play(false)
	quit(0 if managed and unattended else 1)


func _play(shop: bool) -> bool:
	var sim := GameSim.new()
	sim.start_new_run()
	var controller := Manager.new()
	controller.toggle_mode()
	var label := "Manager" if shop else "No purchases"
	var next_purchase := 0
	var stage_start := 0.0
	for tick in range(60 * 60 * HZ):
		controller.step_manager_auto_play(sim, DT)
		sim.step(DT)
		var elapsed := (tick + 1) * DT
		if shop and tick % (5 * HZ) == 0 and next_purchase < PURCHASES.size():
			var item: String = PURCHASES[next_purchase]
			if sim.try_buy_upgrade(item, 1).get("ok", false):
				print("%s | %.1fs | bought %s" % [label, elapsed, item])
				next_purchase += 1
		if sim.phase == VoxelTypes.GamePhase.PLAYING and sim.active_ball_count == 0 \
				and sim.economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) == 0:
			push_error("%s lost the last ball without returning to Serve" % label)
			return false
		if sim.phase in [VoxelTypes.GamePhase.EXPANDING, VoxelTypes.GamePhase.STAGE_CLEAR]:
			var site_dur: float = elapsed - stage_start
			var ms_cnt: int = sim._ingestor.demo_phases.milestones.get_completed_count()
			print("%s | site %d | %.1fs | cumulative %.1fs | milestones %d/5" % [
				label, sim.stage_number, site_dur, elapsed, ms_cnt])
			if ms_cnt < 5:
				push_error("%s cleared site %d with only %d/5 building milestones" % [label, sim.stage_number, ms_cnt])
				return false
			if shop and sim.stage_number == 2 and site_dur < 240.0:
				push_error("%s cleared site 2 too fast (%.1fs < 240.0s anti-snowball guard)" % [label, site_dur])
				return false
			if sim.stage_number == 2:
				return true
			stage_start = elapsed
			sim.next_stage()
	push_error("%s did not clear two sites in 60 simulated minutes" % label)
	return false

