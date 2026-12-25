class_name EvolutionImpactResolver
extends RefCounted

## Milestone 5 Projectile Evolution special impact resolver (all 18 nodes across 5 trees),
## special brick impact handlers (Infuser, Prism, Regen, Void/Poison/Elemental),
## orb vacuuming, and ball spawning/recycling/cannon volley helpers.
## Pure RefCounted simulation sub-system (zero Node deps, zero back-references to GameSim).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const EquipmentEffectSystemScript := preload("res://scripts/sim/equipment_effect_system.gd")

const ORB_CATCH_RADIUS_SQ: float = 1.65 * 1.65


func handle_special_brick_impact(
	sim: Variant,
	ev: Dictionary,
	broken: bool,
	out_events: Array[Dictionary],
	ingestor: Variant
) -> void:
	var cell: Vector3i = ev.get("cell", Vector3i.ZERO)
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	var kind: int = int(ev.get("kind", VoxelTypes.BrickKind.STANDARD))
	var mat_id: int = int(ev.get("mat_id", 0))
	var ball_id: int = int(ev.get("ball_id", 0))
	var striking_ball: VoxelTypes.BallState = sim._get_ball_by_id(ball_id)

	if kind == VoxelTypes.BrickKind.INFUSER and mat_id != 0:
		var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
		var inf_elem: int = mat.element
		if inf_elem != VoxelTypes.Element.NONE:
			if striking_ball != null and striking_ball.active:
				striking_ball.element = inf_elem
				striking_ball.elem_charges = mini(8, 6 if broken else 5)
				striking_ball.evolution_id = sim.economy.get_active_evolution_id(inf_elem)
			out_events.append({
				"type": "element_imbue",
				"element": inf_elem,
				"pos": pos,
				"ball_id": ball_id,
			})
			if broken:
				spawn_elem_orb(sim, pos, inf_elem)
				var splash_evs: Array[Dictionary] = sim.elemental.apply_element_hit(sim.grid, cell, pos, inf_elem, false)
				ingestor.ingest_secondary_events(sim, splash_evs, out_events, true)

	if broken and kind == VoxelTypes.BrickKind.PRISM:
		spawn_prism_ball(sim, pos, striking_ball, out_events)

	if not broken and kind == VoxelTypes.BrickKind.REGEN:
		sim.elemental.register_regen_damaged(sim.grid, cell)

	var evo_id: String = str(ev.get("evolution_id", ""))
	if evo_id.is_empty() and striking_ball != null:
		evo_id = striking_ball.evolution_id
	if not evo_id.is_empty():
		apply_evolution_impact_special(sim, evo_id, cell, pos, out_events, ingestor)

	var hit_elem: int = int(ev.get("element", VoxelTypes.Element.NONE))
	if sim.synergies != null:
		sim.synergies.process_impact(sim, striking_ball, cell, pos, hit_elem, evo_id, out_events, ingestor)

	if hit_elem != VoxelTypes.Element.NONE:
		var overcharged: bool = bool(ev.get("overcharged", false))
		if hit_elem == BalanceConfigScript.ELEM_VOID:
			var void_evo: String = evo_id if evo_id.begins_with("void_") else (sim.economy.get_active_evolution_id(BalanceConfigScript.ELEM_VOID) if sim.economy != null else "")
			var extra_wells: int = sim.economy.cached_void_max_wells_bonus if sim.economy != null else 0
			var imp_mult: float = sim.economy.cached_void_implode_mult if sim.economy != null else 1.0
			var void_evs: Array[Dictionary] = sim.void_wells.spawn(
				sim.grid, pos, cell, sim.economy.get_void_gravity_rank(), overcharged,
				sim.economy.get_poison_dps_mult(), void_evo, extra_wells, imp_mult
			)
			ingestor.ingest_secondary_events(sim, void_evs, out_events, true)
		elif hit_elem == BalanceConfigScript.ELEM_POISON:
			var p_rad: float = BalanceConfigScript.POISON_SPLASH_RADIUS * (1.25 if overcharged else 1.0)
			var p_elem_m: float = float(sim.economy.get_prestige_bonuses().get("elem_dmg_mult", 1.0)) if sim.economy != null else 1.0
			var p_dps: float = BalanceConfigScript.POISON_BASE_DPS * sim.economy.get_poison_dps_mult() * p_elem_m
			var p_cnt: int = sim.grid.apply_poison_splash(
				cell.x, cell.y, cell.z, p_rad, p_dps, BalanceConfigScript.POISON_BASE_DURATION
			)
			if p_cnt > 0:
				out_events.append({
					"type": "poison_splash",
					"pos": pos,
					"cell": cell,
					"radius": p_rad * sim.grid.voxel_size,
					"count": p_cnt,
					"intensity": 1.35 if overcharged else 1.0,
				})
		else:
			var elem_evs: Array[Dictionary] = sim.elemental.apply_element_hit(sim.grid, cell, pos, hit_elem, overcharged)
			ingestor.ingest_secondary_events(sim, elem_evs, out_events, true)
		if striking_ball != null:
			striking_ball.overcharged = false
			if striking_ball.elem_charges > 0:
				striking_ball.elem_charges -= 1
				if striking_ball.elem_charges <= 0:
					striking_ball.element = VoxelTypes.Element.NONE
					striking_ball.evolution_id = sim.economy.get_active_evolution_id(VoxelTypes.Element.NONE)


func apply_evolution_impact_special(
	sim: Variant,
	evo_id: String,
	cell: Vector3i,
	pos: Vector3,
	out_events: Array[Dictionary],
	ingestor: Variant
) -> void:
	var spec: Dictionary = ProjectileEvolutionScript.get_node(evo_id)
	if spec.is_empty():
		return
	var tier: int = clampi(int(spec.get("tier", 1)), 1, 3)
	var elem: int = int(spec.get("element", 0))
	var special: String = str(spec.get("special", ""))
	var c_mult: float = maxf(1.0, float(spec.get("crater_mult", 1.0))) * sim._get_effective_crater_mult()
	var p_elem_mult: float = float(sim.economy.get_prestige_bonuses().get("elem_dmg_mult", 1.0)) if (elem != VoxelTypes.Element.NONE and sim.economy != null) else 1.0
	var d_mult: float = maxf(1.0, float(spec.get("dmg_mult", 1.0))) * p_elem_mult
	var grid: VoxelGrid = sim.grid
	var vs: float = grid.voxel_size

	out_events.append({
		"type": "evolution_impact",
		"evo_id": evo_id,
		"pos": pos,
		"tier": tier,
		"element": elem,
		"special": special,
	})

	match special:
		"napalm_pool", "wildfire_spread", "solar_inferno_flare":
			var spread_r: int = 2 if tier == 1 else (3 if tier == 2 else 4)
			for dz: int in range(-spread_r, spread_r + 1):
				for dy: int in range(-1, 2):
					for dx: int in range(-spread_r, spread_r + 1):
						var nx: int = cell.x + dx
						var ny: int = cell.y + dy
						var nz: int = cell.z + dz
						if grid.in_bounds(nx, ny, nz) and grid.is_solid(nx, ny, nz) and not grid.is_terrain_cell(nx, ny, nz):
							grid.set_elem_status(nx, ny, nz, VoxelTypes.ElemStatus.BURNING, 4.5 + float(tier))
			if special == "solar_inferno_flare":
				_carve_evo_crater(sim, pos + Vector3(0.0, 0.0, -vs * 1.5), minf(6.5, 4.0 * c_mult), 36.0 * d_mult, VoxelTypes.Element.FIRE, out_events, ingestor)
		"blast_concussion":
			_carve_evo_crater(sim, pos + Vector3(0.0, 0.0, -vs), minf(5.0, 2.6 * c_mult), 24.0 * d_mult, VoxelTypes.Element.FIRE, out_events, ingestor)
		"cluster_bomblets", "supernova_shockwave":
			var sub_r: float = minf(6.0, (2.6 if tier == 2 else 3.8) * c_mult)
			var sub_pow: float = (26.0 if tier == 2 else 42.0) * d_mult
			var offset_d: float = (2.2 if tier == 2 else 3.0) * vs
			for k: int in range(3):
				var ang: float = float(k) * (TAU / 3.0)
				var sub_pos: Vector3 = pos + Vector3(cos(ang) * offset_d, sin(ang) * offset_d * 0.65, -vs * 1.2)
				_carve_evo_crater(sim, sub_pos, sub_r, sub_pow, VoxelTypes.Element.FIRE, out_events, ingestor)
		"icicle_pierce", "glacial_lance", "absolute_zero_shatter":
			_apply_frost_evo_special(sim, special, cell, pos, d_mult, out_events)
		"chain_arc", "tesla_storm_pulse", "thunder_god_smite":
			_apply_volt_evo_special(sim, special, cell, pos, c_mult, d_mult, out_events, ingestor)
		"acid_armor_melt", "plague_contagion", "biohazard_cloud":
			var p_rad: float = 2.6 if tier == 1 else (3.6 if tier == 2 else 4.8)
			var p_dps: float = BalanceConfigScript.POISON_BASE_DPS * sim.economy.get_poison_dps_mult() * (1.5 if tier == 1 else (2.2 if tier == 2 else 3.2))
			grid.apply_poison_splash(cell.x, cell.y, cell.z, p_rad, p_dps, BalanceConfigScript.POISON_BASE_DURATION + float(tier) * 1.5)
			if special == "biohazard_cloud":
				_carve_evo_crater(sim, pos + Vector3(0.0, 0.0, -vs), minf(6.0, 3.6 * c_mult), 32.0 * d_mult, BalanceConfigScript.ELEM_POISON, out_events, ingestor)
		"heavy_momentum", "wrecking_cleave", "planet_crusher_quake":
			_apply_standard_evo_special(sim, special, cell, pos, c_mult, d_mult, out_events, ingestor)
		"void_singularity", "void_event_horizon", "void_devourer":
			# Core Void evolution behavior executes directly in VoidWellSystem.spawn() / step() / _implode().
			pass


func _apply_frost_evo_special(
	sim: Variant,
	special: String,
	cell: Vector3i,
	pos: Vector3,
	d_mult: float,
	out_events: Array[Dictionary]
) -> void:
	var grid: VoxelGrid = sim.grid
	if special == "icicle_pierce" or special == "glacial_lance":
		var depth_n: int = 2 if special == "icicle_pierce" else 5
		var pierce_dmg: int = maxi(2, int(roundf(4.0 * d_mult)))
		for step_z: int in range(1, depth_n + 1):
			var nz: int = cell.z - step_z
			if grid.in_bounds(cell.x, cell.y, nz) and grid.is_solid(cell.x, cell.y, nz):
				grid.set_elem_status(cell.x, cell.y, nz, VoxelTypes.ElemStatus.FROZEN, 5.0)
				var dres: Dictionary = grid.damage_cell(Vector3i(cell.x, cell.y, nz), pierce_dmg, false)
				if bool(dres.get("broken", false)):
					sim.stage_voxels_destroyed += 1
					sim._award_voxel_scrap(EquipmentEffectSystemScript.base_voxel_scrap_for_event(dres), 1.0, "elemental")
		return
	# absolute_zero_shatter: freeze 4-cell dome and shatter every frozen non-terrain voxel inside it
	var r: int = 4
	var shattered: int = 0
	for dz: int in range(-r, r + 1):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if dx * dx + dy * dy + dz * dz > r * r:
					continue
				var nx: int = cell.x + dx
				var ny: int = cell.y + dy
				var nz: int = cell.z + dz
				if not grid.in_bounds(nx, ny, nz) or not grid.is_solid(nx, ny, nz) or grid.is_terrain_cell(nx, ny, nz):
					continue
				var fi: int = grid.idx(nx, ny, nz)
				if grid.elem_status[fi] == VoxelTypes.ElemStatus.FROZEN:
					var sres: Dictionary = grid.damage_cell(Vector3i(nx, ny, nz), 999, false)
					if bool(sres.get("broken", false)):
						shattered += 1
				else:
					grid.set_elem_status(nx, ny, nz, VoxelTypes.ElemStatus.FROZEN, 6.0)
	if shattered > 0:
		sim.stage_voxels_destroyed += shattered
		sim._award_voxel_scrap(float(shattered) * 0.65, 1.25, "elemental")
		out_events.append({
			"type": "explosion",
			"pos": pos,
			"radius": float(r) * grid.voxel_size,
			"chain_depth": 0,
			"destroyed_count": shattered,
			"score_add": shattered * 25,
		})


func _apply_volt_evo_special(
	sim: Variant,
	special: String,
	cell: Vector3i,
	pos: Vector3,
	c_mult: float,
	d_mult: float,
	out_events: Array[Dictionary],
	ingestor: Variant
) -> void:
	var arc_evs: Array[Dictionary] = sim.elemental.apply_element_hit(sim.grid, cell, pos, VoxelTypes.Element.LIGHTNING, true)
	ingestor.ingest_secondary_events(sim, arc_evs, out_events, true)
	if special == "tesla_storm_pulse":
		var grid: VoxelGrid = sim.grid
		var zapped: int = 0
		for dz: int in range(-3, 4):
			for dx: int in range(-3, 4):
				if zapped >= 4:
					return
				var nx: int = cell.x + dx
				var nz: int = cell.z + dz
				if (dx != 0 or dz != 0) and grid.in_bounds(nx, cell.y, nz) and grid.is_solid(nx, cell.y, nz) and not grid.is_terrain_cell(nx, cell.y, nz):
					var zres: Dictionary = grid.damage_cell(Vector3i(nx, cell.y, nz), maxi(3, int(roundf(5.0 * d_mult))), false)
					if bool(zres.get("broken", false)):
						sim.stage_voxels_destroyed += 1
					zapped += 1
	elif special == "thunder_god_smite":
		_carve_evo_crater(sim, pos + Vector3(0.0, 1.2, 0.0), minf(7.5, 4.6 * c_mult), 48.0 * d_mult, VoxelTypes.Element.LIGHTNING, out_events, ingestor)


func _apply_standard_evo_special(
	sim: Variant,
	special: String,
	cell: Vector3i,
	pos: Vector3,
	c_mult: float,
	d_mult: float,
	out_events: Array[Dictionary],
	ingestor: Variant
) -> void:
	var grid: VoxelGrid = sim.grid
	var vs: float = grid.voxel_size
	if special == "heavy_momentum":
		var nz: int = cell.z - 1
		if grid.in_bounds(cell.x, cell.y, nz) and grid.is_solid(cell.x, cell.y, nz):
			var hres: Dictionary = grid.damage_cell(Vector3i(cell.x, cell.y, nz), maxi(4, int(roundf(6.0 * d_mult))), false)
			if bool(hres.get("broken", false)):
				sim.stage_voxels_destroyed += 1
	elif special == "wrecking_cleave":
		_carve_evo_crater(sim, pos + Vector3(0.0, 0.0, -vs * 1.5), minf(6.5, 3.4 * c_mult), 36.0 * d_mult, VoxelTypes.Element.NONE, out_events, ingestor)
	elif special == "planet_crusher_quake":
		_carve_evo_crater(sim, pos + Vector3(0.0, 0.0, -vs * 2.5), minf(9.5, 5.8 * c_mult), 64.0 * d_mult, VoxelTypes.Element.NONE, out_events, ingestor)
		ingestor.step_collapse(sim, 0.10, out_events, true)


func _carve_evo_crater(
	sim: Variant,
	center_world: Vector3,
	radius_voxels: float,
	power: float,
	elem: int,
	out_events: Array[Dictionary],
	ingestor: Variant
) -> void:
	var grid: VoxelGrid = sim.grid
	var eff_r: float = clampf(radius_voxels, 1.0, BalanceConfigScript.CRATER_MAX_RADIUS)
	var seed_i32: int = int(sim._rng.randi() & 0x7FFFFFFF)
	var cres: Dictionary = grid.carve_crater(center_world, eff_r, power, elem, seed_i32 if seed_i32 != 0 else 1)
	var cnt: int = int(cres.get("destroyed_count", 0))
	var sc: int = int(cres.get("score_add", 0))
	if cnt > 0 or sc > 0:
		sim.stage_voxels_destroyed += maxi(0, cnt)
		sim.score += sc
		sim.high_score = maxi(sim.high_score, sim.score)
		var scrap_g: float = sim._award_voxel_scrap(float(maxi(2, cnt)) * 0.45, 1.0, "manual" if elem == VoxelTypes.Element.NONE else "elemental")
		out_events.append({
			"type": "explosion",
			"pos": center_world,
			"radius": eff_r * grid.voxel_size,
			"chain_depth": 1,
			"destroyed_count": cnt,
			"score_add": sc,
			"scrap_add": scrap_g,
			"rubble_positions": cres.get("rubble_positions", PackedVector3Array()),
			"rubble_colors": cres.get("rubble_colors", PackedColorArray()),
		})
	var core_breaks: Variant = cres.get("core_breaks", [])
	if core_breaks is Array:
		for cb: Variant in core_breaks:
			if cb is Dictionary:
				var cbd: Dictionary = cb as Dictionary
				var cb_ev: Dictionary = {
					"type": "brick_break",
					"pos": cbd.get("pos", center_world),
					"mat_id": int(cbd.get("mat_id", 0)),
					"color": cbd.get("color", Color.MAGENTA),
					"kind": VoxelTypes.BrickKind.CORE,
					"combo": sim.combo,
					"score_add": sim._register_brick_break_score(1000, true),
					"scrap_add": sim._award_voxel_scrap(25.0, 1.0, "manual"),
				}
				ingestor.award_special_break_currencies(sim, cb_ev, out_events)
				out_events.append(cb_ev)
	var unlocks: Variant = cres.get("group_unlocks", [])
	if unlocks is Array:
		for ul: Variant in unlocks:
			if ul is Dictionary:
				out_events.append(ul as Dictionary)


func spawn_prism_ball(
	sim: Variant,
	pos: Vector3,
	source_ball: VoxelTypes.BallState,
	out_events: Array[Dictionary]
) -> void:
	for b: VoxelTypes.BallState in sim.balls:
		if not b.active:
			var base_vel: Vector3 = source_ball.vel if source_ball != null else Vector3(0.0, 2.0, -24.0)
			var base_spd: float = source_ball.speed if source_ball != null else sim.weapon.base_speed
			var split_dir: Vector3 = base_vel.normalized().rotated(Vector3.UP, deg_to_rad(22.0))
			b.active = true
			b.is_split_echo = true
			b.echo_life = 10.0
			b.pos = pos + split_dir * 0.45
			b.prev_pos = b.pos
			b.speed = base_spd
			b.vel = SweptPhysics.enforce_speed_and_min_vz(split_dir * base_spd, base_spd)
			b.radius = VoxelTypes.BALL_RADIUS
			b.return_gravity = sim.tempo.return_gravity
			b.pierce_charges = 0
			b.meteor = false
			b.forecourt_bounces = 0
			b.overcharged = false
			b.dmg_mult = source_ball.dmg_mult if source_ball != null else sim.economy.cached_ball_dmg
			b.last_hit_source = source_ball.last_hit_source if source_ball != null else "player"
			b.missed_by_player = false
			b.flyby_cooldown = 0.0
			b.impact_tier = mini(2, source_ball.impact_tier) if source_ball != null else 0
			if source_ball != null:
				b.element = source_ball.element
				b.elem_charges = source_ball.elem_charges
				b.evolution_id = source_ball.evolution_id
			else:
				b.element = VoxelTypes.Element.NONE
				b.elem_charges = 0
				b.evolution_id = sim.economy.get_active_evolution_id(VoxelTypes.Element.NONE)
			sim.active_ball_count = sim._count_active_balls()
			out_events.append({
				"type": "prism_split",
				"pos": pos,
				"active_balls": sim.active_ball_count,
			})
			return


func spawn_elem_orb(sim: Variant, pos: Vector3, element: int) -> void:
	for o: VoxelTypes.ElemOrbState in sim.orbs:
		if not o.active:
			o.active = true
			o.pos = pos
			o.element = element
			o.life = 6.5
			var to_player_x: float = clampf((sim.player.state.pos.x - pos.x) * 0.14, -2.8, 2.8)
			var to_player_y: float = clampf(((sim.player.state.pos.y + 1.2) - pos.y) * 0.18, -1.8, 1.8)
			o.vel = Vector3(to_player_x, to_player_y, sim.tempo.orb_speed)
			return


func step_orbs(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	var p_center: Vector3 = sim.player.state.pos + Vector3(0.0, 1.05, 0.0)
	var cmax: Vector3 = sim._court_max()
	for o: VoxelTypes.ElemOrbState in sim.orbs:
		if not o.active:
			continue
		o.life -= dt
		if o.life <= 0.0 or o.pos.z > cmax.z:
			o.active = false
			continue
		o.vel.y = lerpf(o.vel.y, clampf((p_center.y - o.pos.y) * 1.4, -2.5, 2.5), clampf(dt * 2.5, 0.0, 1.0))
		o.pos += o.vel * dt
		if o.pos.distance_squared_to(p_center) <= ORB_CATCH_RADIUS_SQ:
			o.active = false
			sim.player.state.bat_element = o.element
			sim.player.state.bat_elem_swings = 2 + sim.economy.cached_elem_bat_charge_bonus
			out_events.append({
				"type": "orb_caught",
				"element": o.element,
				"pos": o.pos,
			})


func spawn_frenzy_bonus_balls(sim: Variant, serve_pos: Vector3, launch_vel: Vector3) -> void:
	var bonus: int = sim.get_active_modifier_bonus_balls()
	if bonus <= 0:
		return
	var base_dir: Vector3 = launch_vel.normalized()
	var spd: float = sim.weapon.base_speed
	var spawned: int = 0
	for i: int in range(1, sim.balls.size()):
		if spawned >= bonus:
			break
		var b: VoxelTypes.BallState = sim.balls[i]
		if b.active:
			continue
		spawned += 1
		var sign_s: float = -1.0 if (spawned % 2) == 1 else 1.0
		var ang_deg: float = (9.0 + float((spawned - 1) / 2) * 6.0) * sign_s
		var fdir: Vector3 = base_dir.rotated(Vector3.UP, deg_to_rad(ang_deg)).normalized()
		if fdir.z > -0.35:
			fdir = Vector3(fdir.x, fdir.y, -0.55).normalized()
		b.active = true
		b.is_split_echo = false
		b.recycle_timer = 0.0
		b.last_hit_source = "player"
		b.missed_by_player = false
		b.pos = serve_pos + Vector3(sign_s * 0.45, 0.05, -0.15)
		b.prev_pos = b.pos
		b.speed = spd
		b.vel = SweptPhysics.enforce_speed_and_min_vz(fdir * spd, spd)
		b.radius = VoxelTypes.BALL_RADIUS
		b.return_gravity = sim.tempo.return_gravity
		b.overcharged = (sim.active_modifier_id == "overcharged")
		b.evolution_id = sim.economy.get_active_evolution_id(b.element)
	sim.active_ball_count = sim._count_active_balls()


func step_ball_recycling(
	sim: Variant,
	dt: float,
	core_positions: Array[Vector3],
	out_events: Array[Dictionary]
) -> void:
	var max_owned: int = mini(VoxelTypes.MAX_SIM_BALLS, sim.economy.get_effective_max_balls() + sim.get_active_modifier_bonus_balls())
	if sim.trials != null and sim.trials.get_max_balls_cap() > 0:
		max_owned = mini(max_owned, sim.trials.get_max_balls_cap())
	var active_owned: int = 0
	for b: VoxelTypes.BallState in sim.balls:
		if b.active and not b.is_split_echo:
			active_owned += 1
		elif not b.active and b.recycle_timer > 0.0:
			b.recycle_timer = maxf(0.0, b.recycle_timer - dt)

	if sim._extra_ball_launch_cd > 0.0:
		sim._extra_ball_launch_cd = maxf(0.0, sim._extra_ball_launch_cd - dt)
	if (
		sim.economy.get_unit_count(VoxelTypes.CrewUnitId.PITCHING_CANNON) <= 0
		and active_owned > 0
		and active_owned < max_owned
		and sim._extra_ball_launch_cd <= 0.0
	):
		for b: VoxelTypes.BallState in sim.balls:
			if not b.active and b.recycle_timer <= 0.0:
				var sp: Vector3 = sim.player.get_serve_ball_pos() + Vector3(sim._rng.randf_range(-0.6, 0.6), 0.15, -0.3)
				var tgt: Vector3 = core_positions[sim._rng.randi() % core_positions.size()] if not core_positions.is_empty() else Vector3(0.0, 4.0, sim._court_min().z + 8.0)
				var dir: Vector3 = (tgt - sp).normalized()
				if dir.z > -0.35:
					dir = Vector3(dir.x, dir.y, -0.55).normalized()
				b.active = true
				b.is_split_echo = false
				b.worker_shot = false
				b.last_hit_source = "player"
				b.missed_by_player = false
				b.flyby_cooldown = 0.0
				b.impact_tier = 0
				b.overcharged = (sim.active_modifier_id == "overcharged")
				b.evolution_id = sim.economy.get_active_evolution_id(b.element)
				b.pos = sp
				b.prev_pos = sp
				b.speed = sim.weapon.base_speed
				b.vel = SweptPhysics.enforce_speed_and_min_vz(dir * b.speed, b.speed)
				b.radius = VoxelTypes.BALL_RADIUS
				b.return_gravity = sim.tempo.return_gravity
				b.dmg_mult = maxf(1.0, sim.economy.cached_ball_dmg)
				b.forecourt_bounces = 0
				b.split_gen = 0
				sim._extra_ball_launch_cd = maxf(0.04, 0.28 / maxf(1.0, sim.economy.get_recycle_speed_mult()))
				out_events.append({
					"type": "cannon_fire",
					"slot": 0,
					"pos": sp,
					"dir": dir,
					"ball_id": b.id,
				})
				break


func launch_initial_cannon_volley(sim: Variant) -> void:
	var cap: int = mini(VoxelTypes.MAX_SIM_BALLS, mini(sim.economy.get_effective_max_balls(), 4) + sim.get_active_modifier_bonus_balls())
	var cores: Array[Vector3] = sim.grid.get_core_world_positions()
	var cmin: Vector3 = sim._court_min()
	var team_batters: int = (
		sim.economy.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER)
		+ sim.economy.get_unit_count(VoxelTypes.CrewUnitId.PRO_SLUGGER)
	)
	var team_dmg_mult: float = 1.0 + 0.12 * float(team_batters)
	var twin_mult: float = maxf(1.0, sim.economy.get_twin_cannons_mult())
	for i: int in range(cap):
		var b: VoxelTypes.BallState = sim.balls[i]
		var sx: float = lerpf(-4.5, 4.5, 0.5 if cap == 1 else float(i) / float(cap - 1))
		var lp := Vector3(sx, VoxelTypes.APRON_GROUND_Y + 1.5, 1.5)
		var tgt: Vector3 = cores[i % cores.size()] if not cores.is_empty() else Vector3(sx * 0.5, 4.2, cmin.z + 8.0)
		var dir: Vector3 = (tgt - lp).normalized()
		if dir.z > -0.35:
			dir = Vector3(dir.x, dir.y, -0.55).normalized()
		b.active = true
		b.is_split_echo = false
		b.recycle_timer = 0.0
		b.worker_shot = true
		b.last_hit_source = "crew"
		b.missed_by_player = false
		b.flyby_cooldown = 0.0
		b.impact_tier = 0
		b.evolution_id = sim.economy.get_active_evolution_id(b.element)
		b.pos = lp
		b.prev_pos = lp
		b.speed = sim.tempo.outbound_base_speed
		b.vel = SweptPhysics.enforce_speed_and_min_vz(dir * b.speed, b.speed)
		b.radius = VoxelTypes.BALL_RADIUS
		b.return_gravity = sim.tempo.return_gravity
		b.dmg_mult = maxf(2.0, sim.economy.cached_ball_dmg * 2.0 * team_dmg_mult * twin_mult)
		b.forecourt_bounces = 0
		b.split_gen = 0
	sim.active_ball_count = sim._count_active_balls()
