class_name PinataFrenzySystem
extends RefCounted

## Simulation-owned Golden Voxel Piñata spawning, flight arc, player-ball snipe,
## and Frenzy / Crater Jackpot reward resolution.
## Intentionally stores NO strong back-reference to GameSim (zero Node deps).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")

var _spawn_timer: float = 42.0


func reset_active(pinata: VoxelTypes.GoldenPinataState) -> void:
	if pinata != null:
		pinata.active = false


func step(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	var pinata: VoxelTypes.GoldenPinataState = sim.golden_pinata
	if not pinata.active:
		_spawn_timer -= dt
		if _spawn_timer <= 0.0:
			var twin_mult: float = 0.55 if sim.economy.cached_relic_twin_pinata > 0 else 1.0
			_spawn_timer = sim._rng.randf_range(45.0, 75.0) * sim.economy.cached_pinata_interval_mult * twin_mult
			var pspec: VoxelTypes.PlotTierSpec = VoxelTypes.PlotTierSpec.for_tier(sim.plot_tier)
			var from_left: bool = (sim._rng.randf() < 0.5)
			var start_x: float = (pspec.player_min_x + 1.2) if from_left else (pspec.player_max_x - 1.2)
			var span_x: float = (pspec.player_max_x - pspec.player_min_x) - 2.4
			var dur: float = 15.0
			pinata.active = true
			pinata.life = dur
			pinata.max_life = dur
			pinata.bob_phase = 0.0
			pinata.radius = 1.20
			pinata.pos = Vector3(start_x, 3.0, clampf(pspec.forecourt_z + 2.5, -13.0, -5.5))
			pinata.vel = Vector3((span_x / dur) * (1.0 if from_left else -1.0), 0.0, 0.0)
			out_events.append({
				"type": "golden_pinata_spawn",
				"pos": pinata.pos,
			})
		return

	pinata.life -= dt
	pinata.bob_phase += dt * 3.0
	pinata.pos.x += pinata.vel.x * dt
	pinata.pos.y = 3.0 + sin(pinata.bob_phase) * 0.75
	if pinata.life <= 0.0:
		pinata.active = false
		return

	# Player-struck outbound balls can ALSO snipe the Golden Voxel Piñata!
	for b: VoxelTypes.BallState in sim.balls:
		if not b.active or b.worker_shot or b.vel.z >= 0.0:
			continue
		var hit_r: float = pinata.radius + b.radius + 0.35
		if b.pos.distance_squared_to(pinata.pos) <= hit_r * hit_r:
			pinata.active = false
			var pev: Dictionary = {
				"type": "golden_pinata_smashed",
				"pos": pinata.pos,
				"source": "ball",
			}
			resolve_reward(sim, pev, out_events)
			return


func resolve_reward(sim: Variant, ev: Dictionary, out_events: Array[Dictionary]) -> void:
	var roll: float = sim._rng.randf()
	var ftype: int = VoxelTypes.FrenzyType.DEMOLITION_FRENZY
	var dur: float = 30.0
	var flabel: String = "DEMOLITION FRENZY 7x!"
	var jackpot_scrap: float = 0.0

	if roll < 0.45:
		ftype = VoxelTypes.FrenzyType.DEMOLITION_FRENZY
		dur = 30.0
		flabel = "DEMOLITION FRENZY 7x!"
	elif roll < 0.70:
		ftype = VoxelTypes.FrenzyType.BALL_STORM
		dur = 15.0
		flabel = "GOLDEN BALL STORM!"
	elif roll < 0.90:
		ftype = VoxelTypes.FrenzyType.CRATER_JACKPOT
		dur = 12.0
		flabel = "CRATER JACKPOT!"
		jackpot_scrap = _apply_crater_jackpot(sim, ev, out_events)
	else:
		ftype = VoxelTypes.FrenzyType.SLUGGER_FEVER
		dur = 15.0
		flabel = "SLUGGER FEVER 50x!"

	var twin_dur_mult: float = 1.35 if sim.economy.cached_relic_twin_pinata > 0 else 1.0
	sim.economy.activate_frenzy(ftype, dur * twin_dur_mult)

	# Award Elemental Essence bonus from Golden Piñata once Essence is unlocked!
	var pinata_ess: float = sim.economy.add_essence(8.0 * float(maxi(1, sim.plot_tier + 1)), "pinata", 1.0)
	if pinata_ess > 0.0:
		ev["essence_add"] = pinata_ess
		out_events.append({
			"type": "currency_gain",
			"currency": "essence",
			"amount": pinata_ess,
			"pos": ev.get("pos", Vector3.ZERO),
			"source": "pinata",
		})

	ev["frenzy_type"] = ftype
	ev["frenzy_label"] = flabel
	ev["duration"] = dur * twin_dur_mult
	ev["scrap_add"] = jackpot_scrap
	out_events.append(ev)


func _apply_crater_jackpot(
	sim: Variant,
	ev: Dictionary,
	out_events: Array[Dictionary]
) -> float:
	var bank_part: float = sim.economy.scrap * 0.12
	var rate_part: float = sim.economy.ema_scrap_per_sec * 45.0
	var raw_jp: float = maxf(
		75.0 * float(sim.stage_number),
		minf(bank_part, rate_part) if (bank_part > 0.0 and rate_part > 0.0) else maxf(bank_part, rate_part)
	)
	var jackpot_scrap: float = sim.economy.add_pinata_jackpot_scrap(raw_jp)
	if jackpot_scrap > 0.0:
		out_events.append({
			"type": "currency_gain",
			"currency": "scrap",
			"amount": jackpot_scrap,
			"pos": ev.get("pos", Vector3.ZERO),
			"source": "pinata",
		})

	# Drop a massive Golden Nuke Barrel onto the densest Core / structure!
	var grid: VoxelGrid = sim.grid
	var cores: Array[Vector3] = grid.get_core_world_positions()
	var nuke_pos: Vector3 = cores[0] if not cores.is_empty() else Vector3(0.0, 5.0, sim._court_min().z + 10.0)
	var nuke_base_r: float = 9.0
	var nuke_bonus: float = nuke_base_r * (sim._get_effective_crater_mult() - 1.0)
	var nuke_eff_r: float = clampf(nuke_base_r + nuke_bonus, nuke_base_r, BalanceConfigScript.CRATER_MAX_RADIUS)
	var nres: Dictionary = grid.carve_crater(
		nuke_pos,
		nuke_base_r,
		30.0,
		VoxelTypes.Element.FIRE,
		sim._rng.randi(),
		Vector3.ZERO,
		Vector3.ZERO,
		nuke_bonus
	)
	out_events.append({
		"type": "explosion",
		"pos": nuke_pos,
		"radius": nuke_eff_r * grid.voxel_size,
		"chain_depth": 0,
		"destroyed_count": int(nres.get("destroyed_count", 48)),
		"score_add": int(nres.get("score_add", 1500)),
		"scrap_add": jackpot_scrap,
		"rubble_positions": nres.get("rubble_positions", PackedVector3Array()),
		"rubble_colors": nres.get("rubble_colors", PackedColorArray()),
	})
	return jackpot_scrap
