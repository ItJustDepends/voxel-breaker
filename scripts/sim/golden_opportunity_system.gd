class_name GoldenOpportunitySystem
extends RefCounted

## Milestone 17: Random Golden Opportunities embedded inside surviving building surfaces.
## Spawns 1 of 4 high-reward embedded targets every 22-36s (1.8x faster during Gold Rush),
## claimed when any ball impact or crater hits within 3.2u of target.pos.
## Pure RefCounted (zero Node/rendering dependencies, zero new currencies).

enum OpportunityKind {
	NONE = 0,
	GOLDEN_CORE = 1,
	UNSTABLE_REACTOR = 2,
	SUPPLY_CACHE = 3,
	TREASURE_VAULT = 4,
}

const KIND_NAMES: Array[String] = [
	"",
	"GOLDEN CORE",
	"UNSTABLE REACTOR",
	"SUPPLY CACHE",
	"TREASURE VAULT",
]

const SPAWN_INTERVAL_MIN: float = 22.0
const SPAWN_INTERVAL_MAX: float = 36.0
const TARGET_TTL: float = 18.0
const CLAIM_RADIUS: float = 3.2
const CLAIM_RADIUS_SQ: float = 3.2 * 3.2
const REACTOR_BLAST_RADIUS: float = 5.5
const REACTOR_BLAST_POWER: float = 56.0
const SUPPLY_CACHE_DURATION: float = 12.0
const SUPPLY_CACHE_TEMP_BALLS: int = 4
const MAX_FINITE_SCRAP_PAYOUT: float = 1e15

var active: bool = false
var kind: int = OpportunityKind.NONE
var target_name: String = ""
var pos: Vector3 = Vector3.ZERO
var cell: Vector3i = Vector3i(-1, -1, -1)
var ttl: float = 0.0
var max_ttl: float = TARGET_TTL
var radius: float = CLAIM_RADIUS
var spawn_timer: float = 26.0
var supply_cache_timer: float = 0.0

var _pending_blasts: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func reset(stage_seed: int = 1001) -> void:
	active = false
	kind = OpportunityKind.NONE
	target_name = ""
	pos = Vector3.ZERO
	cell = Vector3i(-1, -1, -1)
	ttl = 0.0
	max_ttl = TARGET_TTL
	radius = CLAIM_RADIUS
	supply_cache_timer = 0.0
	_pending_blasts.clear()
	_rng.seed = (stage_seed * 2654435761) ^ 0x51A7E17
	spawn_timer = _rng.randf_range(SPAWN_INTERVAL_MIN, SPAWN_INTERVAL_MAX)


func is_supply_cache_active() -> bool:
	return supply_cache_timer > 0.0


func get_snapshot() -> Dictionary:
	return {
		"active": active,
		"kind": kind,
		"name": target_name,
		"pos": pos,
		"ttl": ttl,
		"max_ttl": max_ttl,
		"radius": radius,
	}


func step(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if dt <= 0.0 or sim == null or sim.grid == null:
		return
	if supply_cache_timer > 0.0:
		supply_cache_timer = maxf(0.0, supply_cache_timer - dt)
	_step_pending_blasts(sim, dt, out_events)

	if active:
		ttl -= dt
		if ttl <= 0.0:
			_clear_active_target()
			spawn_timer = _rng.randf_range(SPAWN_INTERVAL_MIN, SPAWN_INTERVAL_MAX)
		return

	var rate_mult: float = 1.8 if str(sim.active_modifier_id) == "gold_rush" else 1.0
	spawn_timer -= dt * rate_mult
	if spawn_timer <= 0.0:
		if not spawn_opportunity(sim, OpportunityKind.NONE, out_events):
			spawn_timer = 4.0


func spawn_opportunity(
	sim: Variant,
	forced_kind: int = OpportunityKind.NONE,
	out_events: Array[Dictionary] = []
) -> bool:
	if sim == null or sim.grid == null:
		return false
	var picked: Dictionary = _pick_exposed_surface_cell(sim.grid)
	if not bool(picked.get("ok", false)):
		return false

	var chosen_kind: int = forced_kind
	if chosen_kind < OpportunityKind.GOLDEN_CORE or chosen_kind > OpportunityKind.TREASURE_VAULT:
		chosen_kind = _rng.randi_range(OpportunityKind.GOLDEN_CORE, OpportunityKind.TREASURE_VAULT)

	active = true
	kind = chosen_kind
	target_name = KIND_NAMES[chosen_kind]
	cell = picked["cell"] as Vector3i
	pos = picked["pos"] as Vector3
	max_ttl = TARGET_TTL
	ttl = TARGET_TTL
	radius = CLAIM_RADIUS

	out_events.append({
		"type": "golden_opportunity_spawned",
		"kind": kind,
		"name": target_name,
		"pos": pos,
		"ttl": ttl,
	})
	return true


func try_claim_at(sim: Variant, hit_pos: Vector3, out_events: Array[Dictionary]) -> bool:
	if not active or sim == null or sim.grid == null:
		return false
	if hit_pos.distance_squared_to(pos) > CLAIM_RADIUS_SQ:
		return false

	var claimed_kind: int = kind
	var claimed_name: String = target_name
	var claimed_pos: Vector3 = pos
	_clear_active_target()
	spawn_timer = _rng.randf_range(SPAWN_INTERVAL_MIN, SPAWN_INTERVAL_MAX)

	var scrap_bonus: float = 0.0
	var shards_bonus: int = 0
	var relics_bonus: int = 0
	var detail: String = ""

	match claimed_kind:
		OpportunityKind.GOLDEN_CORE:
			var raw_pts: float = clampf(
				maxf(120.0, float(sim.stage_number) * 75.0 + sim.economy.ema_scrap_per_sec * 0.25),
				120.0,
				50000.0
			)
			scrap_bonus = minf(MAX_FINITE_SCRAP_PAYOUT, sim._award_voxel_scrap(raw_pts, 2.5, "manual"))
			sim.record_impact_scrap(scrap_bonus, "Player")
			detail = "GOLDEN JACKPOT!"
		OpportunityKind.UNSTABLE_REACTOR:
			var offsets: Array[Vector3] = [
				Vector3.ZERO,
				Vector3(-1.4, 0.5, -0.8),
				Vector3(1.4, -0.3, -0.8),
			]
			for i: int in range(offsets.size()):
				_pending_blasts.append({
					"pos": claimed_pos + offsets[i],
					"delay": float(i) * 0.16,
					"seed": 77101 + sim.sim_tick + i * 131,
				})
			_step_pending_blasts(sim, 0.0, out_events)
			detail = "3x CHAIN REACTOR!"
		OpportunityKind.SUPPLY_CACHE:
			supply_cache_timer = SUPPLY_CACHE_DURATION
			if sim.player.state.bat_element == VoxelTypes.Element.NONE:
				sim.player.state.bat_element = VoxelTypes.Element.FIRE
			sim.player.state.bat_elem_swings = maxi(sim.player.state.bat_elem_swings, 6)
			_spawn_cache_balls(sim, SUPPLY_CACHE_TEMP_BALLS)
			detail = "SUPER-CHARGE +4 BALLS!"
		OpportunityKind.TREASURE_VAULT:
			shards_bonus = _rng.randi_range(3, 8)
			sim.economy.add_core_shards(shards_bonus, "golden_vault")
			if sim.economy.ledger != null and sim.economy.ledger.is_unlocked("relics"):
				relics_bonus = _rng.randi_range(1, 2)
				sim.economy.ledger.grant_raw("relics", float(relics_bonus), "golden_vault")
				detail = "+%d SHARDS +%d RELICS" % [shards_bonus, relics_bonus]
			else:
				detail = "+%d CORE SHARDS" % shards_bonus

	out_events.append({
		"type": "golden_opportunity_claimed",
		"kind": claimed_kind,
		"name": claimed_name,
		"pos": claimed_pos,
		"scrap_bonus": scrap_bonus,
		"shards_bonus": shards_bonus,
		"relics_bonus": relics_bonus,
		"detail": detail,
	})
	return true


func _clear_active_target() -> void:
	active = false
	kind = OpportunityKind.NONE
	target_name = ""
	ttl = 0.0
	cell = Vector3i(-1, -1, -1)


func _step_pending_blasts(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if _pending_blasts.is_empty():
		return
	var remain: Array[Dictionary] = []
	for item: Dictionary in _pending_blasts:
		var next_delay: float = float(item["delay"]) - dt
		if next_delay > 0.0:
			item["delay"] = next_delay
			remain.append(item)
			continue
		var bpos: Vector3 = item["pos"] as Vector3
		var bseed: int = int(item["seed"])
		var res: Dictionary = sim.grid.carve_crater(
			bpos, REACTOR_BLAST_RADIUS, REACTOR_BLAST_POWER,
			VoxelTypes.Element.FIRE, bseed
		)
		var d_cnt: int = maxi(0, int(res.get("destroyed_count", 0)))
		if d_cnt > 0:
			sim.stage_voxels_destroyed += d_cnt
			sim.score += d_cnt * 20
			sim.high_score = maxi(sim.high_score, sim.score)
			var sc: float = sim._award_voxel_scrap(float(d_cnt) * 0.55, 1.4, "manual")
			sim.record_impact_scrap(sc, "Player")
			if sim._ingestor != null:
				sim._ingestor.equipment_fx.record_voxels(sim, d_cnt)
		out_events.append({
			"type": "explosion",
			"pos": bpos,
			"radius": REACTOR_BLAST_RADIUS,
			"destroyed_count": d_cnt,
			"rubble_positions": res.get("rubble_positions", PackedVector3Array()),
			"rubble_colors": res.get("rubble_colors", PackedColorArray()),
		})
	_pending_blasts = remain


func _spawn_cache_balls(sim: Variant, count: int) -> void:
	var spawned: int = 0
	var serve_pos: Vector3 = sim.player.get_serve_ball_pos()
	var base_spd: float = sim.tempo.outbound_base_speed if sim.tempo != null else 30.0
	var dmg_m: float = maxf(1.0, sim.economy.cached_ball_dmg * sim.economy.get_veteran_blitz_mult(sim.stage_number))
	for b: VoxelTypes.BallState in sim.balls:
		if spawned >= count:
			break
		if b.active:
			continue
		var sx: float = (float(spawned) - float(count - 1) * 0.5) * 0.16
		b.active = true
		b.is_split_echo = true
		b.echo_life = SUPPLY_CACHE_DURATION
		b.recycle_timer = 0.0
		b.pos = serve_pos + Vector3(sx * 2.0, 0.25, -0.35)
		b.prev_pos = b.pos
		b.speed = base_spd
		b.vel = Vector3(sx, 0.15, -1.0).normalized() * base_spd
		b.radius = VoxelTypes.BALL_RADIUS
		b.return_gravity = sim.tempo.return_gravity if sim.tempo != null else 13.0
		b.worker_shot = false
		b.last_hit_source = "player"
		b.missed_by_player = false
		b.overcharged = true
		b.element = sim.player.state.bat_element
		b.elem_charges = 4
		b.dmg_mult = dmg_m
		spawned += 1
	sim.active_ball_count = sim._count_active_balls()


func _pick_exposed_surface_cell(grid: VoxelGrid) -> Dictionary:
	var w: int = grid.width
	var h: int = grid.height
	var d: int = grid.depth
	var slice: int = grid._slice_stride
	var mats: PackedByteArray = grid.materials
	var flgs: PackedByteArray = grid.flags
	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var min_y: int = mini(4, maxi(1, h - 2))

	var candidates: Array[Vector3i] = []
	for z: int in range(d - 2, 1, -2):
		for y: int in range(min_y, h - 1, 2):
			for x: int in range(2, w - 2, 2):
				var i: int = x + y * w + z * slice
				var m: int = mats[i]
				if m == 0 or (flgs[i] & VoxelTypes.FLAG_TERRAIN) != 0:
					continue
				if mat_kinds[m] == VoxelTypes.BrickKind.INDESTRUCTIBLE:
					continue
				var exposed: bool = (
					mats[i + slice] == 0
					or mats[i + w] == 0
					or mats[i - 1] == 0
					or mats[i + 1] == 0
				)
				if exposed:
					candidates.append(Vector3i(x, y, z))
					if candidates.size() >= 64:
						break
			if candidates.size() >= 64:
				break
		if candidates.size() >= 64:
			break

	if candidates.is_empty():
		return {"ok": false}
	var c: Vector3i = candidates[_rng.randi_range(0, candidates.size() - 1)]
	return {
		"ok": true,
		"cell": c,
		"pos": grid.cell_to_world_center(c),
	}
