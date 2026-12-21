class_name TurretHazardSystem
extends RefCounted

## Simulation-owned Adversarial Turrets & HazardOrb lifecycle:
## - Per-turret telegraph & firing cadence
## - Incoming hazard flight, dash-invulnerable player collision, & backline cleanup
## - Counter-parried fireball flight, crater blast, Core Shard & group-unlock awards
## - Fly-by Lightning hazard zapping
##
## Intentionally stores NO back-reference to GameSim (acyclic RefCounted, zero Node deps).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const ContractStateScript := preload("res://scripts/sim/contract_state.gd")

const TURRET_TELEGRAPH_TIME: float = 0.9

var _turret_timers: Dictionary = {}
var _turret_telegraphed: Dictionary = {}
var turret_fired_seen: bool = false


func clear_stage_state() -> void:
	_turret_timers.clear()
	_turret_telegraphed.clear()


func clear_hazards(hazards: Array[VoxelTypes.HazardOrbState]) -> void:
	for h: VoxelTypes.HazardOrbState in hazards:
		h.active = false
		h.parried = false
		h.life = 0.0


func step(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	_step_turrets(sim, dt, out_events)
	_step_hazards(sim, dt, out_events)


func step_lightning_flyby_hazards(sim: Variant, out_events: Array[Dictionary]) -> void:
	var rad_sq: float = BalanceConfigScript.LIGHTNING_FLYBY_RADIUS * BalanceConfigScript.LIGHTNING_FLYBY_RADIUS
	var grid: VoxelGrid = sim.grid
	for b: VoxelTypes.BallState in sim.balls:
		if not b.active or b.element != BalanceConfigScript.ELEM_LIGHTNING:
			continue
		for h: VoxelTypes.HazardOrbState in sim.hazards:
			if not h.active or h.parried:
				continue
			if b.pos.distance_squared_to(h.pos) <= rad_sq:
				h.active = false
				out_events.append({
					"type": "lightning_flyby",
					"from": b.pos,
					"to": h.pos,
					"cell": grid.world_to_cell(h.pos),
					"ball_id": b.id,
					"intensity": 1.25,
					"hazard_zapped": true,
				})
				out_events.append({
					"type": "hazard_impact",
					"pos": h.pos,
					"parried": false,
				})


func _step_turrets(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	var grid: VoxelGrid = sim.grid
	var rate_mult: float = maxf(0.1, float(sim.get_active_modifier_turret_rate_mult()))
	var eff_dt: float = dt * rate_mult
	var turrets: PackedInt32Array = grid.get_turret_cells()
	var w: int = grid.width
	var slice: int = w * grid.height
	for k: int in range(turrets.size()):
		var tidx: int = turrets[k]
		if tidx < 0 or tidx >= grid.materials.size() or grid.materials[tidx] == 0:
			_turret_timers.erase(tidx)
			_turret_telegraphed.erase(tidx)
			continue
		if sim.elemental.is_cell_frozen(grid, tidx):
			continue

		if not _turret_timers.has(tidx):
			_turret_timers[tidx] = 2.0 + float(k % 4) * 1.15
			_turret_telegraphed[tidx] = false

		var rem: float = float(_turret_timers[tidx]) - eff_dt
		var cz: int = tidx / slice
		var rem_i: int = tidx - cz * slice
		var cy: int = rem_i / w
		var cx: int = rem_i - cy * w
		var tcell := Vector3i(cx, cy, cz)
		var tpos: Vector3 = grid.cell_to_world_center(tcell)

		if rem <= TURRET_TELEGRAPH_TIME and not bool(_turret_telegraphed.get(tidx, false)):
			_turret_telegraphed[tidx] = true
			out_events.append({
				"type": "turret_telegraph",
				"cell": tcell,
				"pos": tpos,
			})

		if rem <= 0.0:
			_turret_timers[tidx] = sim.tempo.turret_fire_interval
			_turret_telegraphed[tidx] = false
			_spawn_hazard_orb(sim, tcell, tpos, out_events)
		else:
			_turret_timers[tidx] = rem


func _step_hazards(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	var grid: VoxelGrid = sim.grid
	var p_center: Vector3 = sim.player.state.pos + Vector3(0.0, 1.0, 0.0)
	var cmin: Vector3 = sim._court_min()
	var cmax: Vector3 = sim._court_max()

	for h: VoxelTypes.HazardOrbState in sim.hazards:
		if not h.active:
			continue
		h.prev_pos = h.pos
		h.life -= dt
		if h.life <= 0.0:
			h.active = false
			continue

		h.pos += h.vel * dt

		if h.parried:
			var hcell: Vector3i = grid.world_to_cell(h.pos)
			var hit_solid: bool = grid.in_bounds(hcell.x, hcell.y, hcell.z) and grid.is_solid(hcell.x, hcell.y, hcell.z)
			var out_of_bounds: bool = (
				h.pos.z <= cmin.z + 0.4
				or h.pos.x <= cmin.x + 0.2
				or h.pos.x >= cmax.x - 0.2
				or h.pos.y <= cmin.y + 0.2
				or h.pos.y >= cmax.y - 0.2
			)
			if hit_solid or out_of_bounds:
				h.active = false
				_resolve_parried_hazard_impact(sim, h, hcell, out_events)
		else:
			if not sim.player.state.dashing and h.pos.distance_squared_to(p_center) <= 0.85 * 0.85:
				h.active = false
				sim._break_player_combo(out_events)
				sim.economy.rally_fever = maxf(1.0, sim.economy.rally_fever * 0.75)
				out_events.append({
					"type": "player_hazard_hit",
					"pos": h.pos,
				})
				continue
			if (
				h.pos.z >= cmax.z
				or h.pos.y <= VoxelTypes.APRON_GROUND_Y
				or h.pos.x <= cmin.x
				or h.pos.x >= cmax.x
			):
				h.active = false
				out_events.append({
					"type": "hazard_impact",
					"pos": h.pos,
					"parried": false,
				})


func _resolve_parried_hazard_impact(
	sim: Variant,
	h: VoxelTypes.HazardOrbState,
	hcell: Vector3i,
	out_events: Array[Dictionary]
) -> void:
	var grid: VoxelGrid = sim.grid
	var par_base_r: float = 4.5
	var par_bonus: float = par_base_r * (sim._get_effective_crater_mult() - 1.0)
	var par_eff_r: float = clampf(par_base_r + par_bonus, par_base_r, BalanceConfigScript.CRATER_MAX_RADIUS)
	var cres: Dictionary = grid.carve_crater(
		h.pos,
		par_base_r,
		12.0,
		VoxelTypes.Element.FIRE,
		int(sim.stage_elapsed * 100.0) + hcell.x,
		Vector3.ZERO,
		h.vel,
		par_bonus
	)
	var destroyed_cnt: int = int(cres.get("destroyed_count", 0))
	var crater_score: int = int(cres.get("score_add", 0))
	var dom_audio: int = int(cres.get("dominant_audio_mat", VoxelTypes.AudioMaterial.STONE))
	var r_pos: PackedVector3Array = cres.get("rubble_positions", PackedVector3Array())
	var r_col: PackedColorArray = cres.get("rubble_colors", PackedColorArray())
	if crater_score > 0:
		sim.score += crater_score
		sim.high_score = maxi(sim.high_score, sim.score)
		sim._award_voxel_scrap(float(maxi(4, destroyed_cnt)) * 0.45, 1.25)

	var core_breaks: Variant = cres.get("core_breaks", [])
	if core_breaks is Array:
		for cb: Variant in core_breaks:
			if cb is Dictionary:
				var cbd: Dictionary = cb
				var cb_awarded: int = sim._register_brick_break_score(1000)
				var cb_scrap: float = sim._award_voxel_scrap(25.0, 1.25)
				var before_cb: Dictionary = sim._ingestor.capture_unlock_snapshot(sim)
				sim.economy.add_core_shards(1, "cores")
				var cb_pos: Vector3 = cbd.get("pos", h.pos)
				out_events.append({
					"type": "currency_gain",
					"currency": "shards",
					"amount": 1.0,
					"pos": cb_pos,
					"source": "cores",
				})
				sim._ingestor.append_unlock_events(sim, before_cb, sim.economy.evaluate_currency_unlocks(), out_events)
				out_events.append({
					"type": "brick_break",
					"pos": cb_pos,
					"mat_id": int(cbd.get("mat_id", 0)),
					"color": cbd.get("color", Color.MAGENTA),
					"kind": VoxelTypes.BrickKind.CORE,
					"combo": sim.combo,
					"score_add": cb_awarded,
					"scrap_add": cb_scrap,
				})

	var unlocks: Variant = cres.get("group_unlocks", [])
	if unlocks is Array:
		for ul: Variant in unlocks:
			if ul is Dictionary:
				out_events.append(ul)

	out_events.append({
		"type": "explosion",
		"pos": h.pos,
		"radius": par_eff_r * grid.voxel_size,
		"chain_depth": 0,
		"destroyed_count": destroyed_cnt,
		"score_add": crater_score,
		"dominant_audio_mat": dom_audio,
		"rubble_positions": r_pos,
		"rubble_colors": r_col,
	})
	out_events.append({
		"type": "hazard_impact",
		"pos": h.pos,
		"parried": true,
	})


func _spawn_hazard_orb(
	sim: Variant,
	cell: Vector3i,
	pos: Vector3,
	out_events: Array[Dictionary]
) -> void:
	for h: VoxelTypes.HazardOrbState in sim.hazards:
		if not h.active:
			var target: Vector3 = sim.player.state.pos + Vector3(0.0, 1.15, 0.0)
			var dir: Vector3 = (target - pos).normalized()
			if dir.z < 0.25:
				dir = Vector3(dir.x, dir.y, 0.4).normalized()
			h.active = true
			h.parried = false
			h.source_cell = cell
			h.pos = pos + Vector3(0.0, 0.0, 0.5)
			h.prev_pos = h.pos
			h.vel = dir * sim.tempo.hazard_speed
			h.radius = VoxelTypes.BALL_RADIUS
			h.life = 7.0
			out_events.append({
				"type": "turret_fire",
				"cell": cell,
				"pos": pos,
			})
			var was_seen: bool = turret_fired_seen
			turret_fired_seen = true
			if not was_seen and (
				sim.contracts.status == ContractStateScript.STATUS_NONE
				or (sim.contracts.status == ContractStateScript.STATUS_OFFERED and not sim.contracts.turret_contract_ever_offered)
			):
				sim._begin_stage_contracts(out_events)
			return
