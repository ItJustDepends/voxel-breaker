class_name VoidWellSystem
extends RefCounted

## Simulation-owned Void element gravity wells (ELEM_VOID = 5).
##
## A Void ball striking a voxel opens a short-lived gravity well at the impact point that:
##   1. Steers OUTBOUND balls (vel.z < 0) inside its radius toward the centre. Speed is
##      preserved and a ball is never flipped into a return trajectory, so the player's
##      return/intercept logic is untouched.
##   2. Crushes the nearest destructible voxels every VOID_CRUSH_INTERVAL seconds.
##   3. Implodes into a crater when it expires.
##
## Opening a well on/next to a voxel that already carries another element's status fires
## one Void reaction:
##   BURNING  -> SUPERNOVA      (near-instant, 1.5x radius Fire implosion)
##   FROZEN   -> SHATTER_POINT  (heavy damage to every frozen voxel in the well)
##   SHOCKED  -> EVENT_HORIZON  (bigger, stronger, longer well)
##   POISONED -> ACID_VORTEX    (wide poison splash + longer well)
##
## Deterministic: no RNG, fixed scan orders, fixed seeds. Zero Node dependencies.

const BC := preload("res://scripts/config/balance_config.gd")

const SUPERNOVA_FUSE_SEC: float = 0.25
const REACTION_SCORE: int = 450
const SINGULARITY_RADIUS_MULT: float = 1.25
const SINGULARITY_CRUSH_MULT: float = 0.75
const EVENT_HORIZON_BALL_ACCEL: float = 1.18
const DEVOURER_ECHO_COUNT: int = 2
const DEVOURER_ECHO_TTL: float = 1.35
const STATUS_SCAN_OFFSETS: Array[Vector3i] = [
	Vector3i(0, 0, 0),
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]


class Well extends RefCounted:
	var active: bool = false
	var id: int = 0
	var pos: Vector3 = Vector3.ZERO
	var cell: Vector3i = Vector3i.ZERO
	var ttl: float = 0.0
	var max_ttl: float = 0.0
	var age: float = 0.0
	var radius: float = 0.0
	var pull: float = 0.0
	var crush_timer: float = 0.0
	var implode_radius: float = 0.0
	var implode_power: float = 0.0
	var implode_element: int = 5
	var stacks: int = 1
	var reaction: String = ""
	var pulled_balls: int = 0
	var crushed_voxels: int = 0
	var evo_id: String = ""
	var crush_interval: float = BC.VOID_CRUSH_INTERVAL
	var accel_passing_balls: bool = false
	var spawn_devourer_echoes: bool = false
	var is_echo: bool = false
	var poison_dps_mult: float = 1.0
	var accel_ball_ids: PackedInt32Array = PackedInt32Array()


var _wells: Array[Well] = []
var _next_id: int = 1
var _seed_counter: int = 7001

static var _crush_offsets: Array[Vector3i] = []


func _init() -> void:
	# Pool capacity: base 3 + 1 Void Mantle bonus + 2 Devourer mini-echo wells
	for _i: int in range(BC.VOID_MAX_WELLS + 3):
		_wells.append(Well.new())
	_ensure_crush_offsets()


func clear() -> void:
	for w: Well in _wells:
		w.active = false
	_next_id = 1
	_seed_counter = 7001


func get_wells() -> Array[Well]:
	return _wells


func get_active_count() -> int:
	var n: int = 0
	for w: Well in _wells:
		if w.active:
			n += 1
	return n


## Opens (or reinforces) a gravity well. Returns sim events to ingest.
func spawn(
	grid: VoxelGrid,
	pos: Vector3,
	cell: Vector3i,
	gravity_rank: int,
	overcharged: bool = false,
	poison_dps_mult: float = 1.0,
	evo_id: String = "",
	extra_max_wells: int = 0,
	implode_power_mult: float = 1.0
) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if grid == null:
		return events

	# 1. Reinforce a nearby primary well instead of stacking a second one on top of it.
	var merge_sq: float = BC.VOID_WELL_MERGE_DIST * BC.VOID_WELL_MERGE_DIST
	for w: Well in _wells:
		if w.active and not w.is_echo and w.pos.distance_squared_to(pos) <= merge_sq:
			w.ttl = maxf(w.ttl, w.max_ttl * 0.75)
			w.stacks = mini(w.stacks + 1, BC.VOID_WELL_MAX_STACKS)
			events.append({
				"type": "void_well_merge",
				"pos": w.pos,
				"well_id": w.id,
				"stacks": w.stacks,
				"radius": w.radius,
			})
			return events

	# 2. Enforce primary well cap (BC.VOID_MAX_WELLS + Void Mantle bonus).
	var max_primary: int = clampi(BC.VOID_MAX_WELLS + maxi(0, extra_max_wells), 1, _wells.size())
	var active_primary: int = 0
	var oldest_primary: Well = null
	var free_slot: Well = null
	for w: Well in _wells:
		if not w.active:
			if free_slot == null:
				free_slot = w
		elif not w.is_echo:
			active_primary += 1
			if oldest_primary == null or w.ttl < oldest_primary.ttl:
				oldest_primary = w

	var slot: Well = free_slot
	if active_primary >= max_primary or slot == null:
		slot = oldest_primary if oldest_primary != null else _wells[0]
		_implode(grid, slot, events)

	var p: Dictionary = BC.void_well_params(gravity_rank)
	var is_sing: bool = (evo_id == "void_singularity" or evo_id == "void_event_horizon" or evo_id == "void_devourer")
	var is_eh: bool = (evo_id == "void_event_horizon" or evo_id == "void_devourer")
	var is_dev: bool = (evo_id == "void_devourer")
	var imp_m: float = maxf(1.0, implode_power_mult)

	slot.active = true
	slot.is_echo = false
	slot.id = _next_id
	_next_id += 1
	slot.pos = pos
	slot.cell = cell
	slot.max_ttl = float(p["duration"])
	slot.ttl = slot.max_ttl
	slot.age = 0.0
	slot.radius = float(p["radius"]) * (1.2 if overcharged else 1.0) * (SINGULARITY_RADIUS_MULT if is_sing else 1.0)
	slot.pull = float(p["pull"])
	slot.crush_interval = BC.VOID_CRUSH_INTERVAL * (SINGULARITY_CRUSH_MULT if is_sing else 1.0)
	slot.crush_timer = slot.crush_interval * 0.5
	slot.implode_radius = float(p["implode_radius"]) * (1.25 if overcharged else 1.0) * (1.0 + (imp_m - 1.0) * 0.45)
	slot.implode_power = float(p["implode_power"]) * imp_m
	slot.implode_element = BC.ELEM_VOID
	slot.stacks = 1
	slot.reaction = ""
	slot.pulled_balls = 0
	slot.crushed_voxels = 0
	slot.evo_id = evo_id
	slot.accel_passing_balls = is_eh
	slot.spawn_devourer_echoes = is_dev
	slot.poison_dps_mult = maxf(1.0, poison_dps_mult)
	slot.accel_ball_ids.clear()

	events.append({
		"type": "void_well_spawn",
		"pos": pos,
		"cell": cell,
		"well_id": slot.id,
		"radius": slot.radius,
		"duration": slot.max_ttl,
		"overcharged": overcharged,
		"evo_id": evo_id,
	})

	_try_reaction(grid, slot, poison_dps_mult, events)
	return events


func step(grid: VoxelGrid, balls: Array[VoxelTypes.BallState], dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if grid == null or dt <= 0.0:
		return events
	for w: Well in _wells:
		if not w.active:
			continue
		w.age += dt
		w.ttl -= dt
		_pull_balls(w, balls, dt)
		w.crush_timer -= dt
		if w.crush_timer <= 0.0:
			w.crush_timer += maxf(0.05, w.crush_interval)
			_crush(grid, w, events)
		if w.ttl <= 0.0:
			_implode(grid, w, events)
	return events


# --- Internals ---------------------------------------------------------------

func _pull_balls(w: Well, balls: Array[VoxelTypes.BallState], dt: float) -> void:
	var r_sq: float = w.radius * w.radius
	for b: VoxelTypes.BallState in balls:
		if not b.active or b.vel.z >= 0.0:
			continue
		var diff: Vector3 = w.pos - b.pos
		var d_sq: float = diff.length_squared()
		if d_sq > r_sq or d_sq < 1e-4:
			continue
		var speed: float = b.vel.length()
		if speed < 1e-3:
			continue
		var d: float = sqrt(d_sq)
		var falloff: float = 1.0 - d / w.radius
		var target_speed: float = speed
		if w.accel_passing_balls and not w.accel_ball_ids.has(b.id):
			w.accel_ball_ids.append(b.id)
			target_speed = minf(SweptPhysics.MAX_BALL_SPEED, speed * EVENT_HORIZON_BALL_ACCEL)
			b.speed = target_speed
		var new_dir: Vector3 = (b.vel / speed + (diff / d) * (w.pull * falloff * dt)).normalized()
		var new_vel: Vector3 = new_dir * target_speed
		if new_vel.z >= 0.0:
			new_vel.z = -absf(new_vel.z) - 1e-3
		b.vel = SweptPhysics.enforce_speed_and_min_vz(new_vel, target_speed)
		w.pulled_balls += 1


func _crush(grid: VoxelGrid, w: Well, events: Array[Dictionary]) -> void:
	var center: Vector3i = grid.world_to_cell(w.pos)
	var mat_kinds: PackedByteArray = VoxelPalettes._mat_kind
	var attempts: int = 0
	for off: Vector3i in _crush_offsets:
		if attempts >= BC.VOID_CRUSH_MAX_CELLS:
			break
		var c: Vector3i = center + off
		if not grid.in_bounds(c.x, c.y, c.z):
			continue
		var i: int = grid.idx(c.x, c.y, c.z)
		var mat_id: int = grid.materials[i]
		if mat_id == 0 or not VoxelGrid._is_kind_destructible(mat_kinds[mat_id]):
			continue
		if (grid.flags[i] & VoxelTypes.FLAG_SHIELDED) != 0:
			continue
		attempts += 1
		var res: Dictionary = grid.damage_cell(c, BC.VOID_CRUSH_DAMAGE)
		if bool(res.get("broken", false)):
			w.crushed_voxels += 1
			events.append(_make_break_event(res, w))


func _implode(grid: VoxelGrid, w: Well, events: Array[Dictionary]) -> void:
	if not w.active:
		return
	w.active = false
	var stack_mult: float = 1.0 + BC.VOID_IMPLODE_STACK_MULT * float(w.stacks - 1)
	var rad: float = w.implode_radius * stack_mult
	var res: Dictionary = grid.carve_crater(w.pos, rad, w.implode_power * stack_mult, w.implode_element, _next_seed())
	events.append({
		"type": "void_implode",
		"pos": w.pos,
		"cell": w.cell,
		"well_id": w.id,
		"radius": rad * grid.voxel_size,
		"stacks": w.stacks,
		"reaction": w.reaction,
		"element": w.implode_element,
		"destroyed_count": int(res.get("destroyed_count", 0)),
		"score_add": int(res.get("score_add", 0)),
		"dominant_audio_mat": int(res.get("dominant_audio_mat", VoxelTypes.AudioMaterial.STONE)),
		"rubble_positions": res.get("rubble_positions", PackedVector3Array()),
		"rubble_colors": res.get("rubble_colors", PackedColorArray()),
	})
	var unlocks: Variant = res.get("group_unlocks", [])
	if unlocks is Array:
		for gu: Variant in unlocks:
			if gu is Dictionary:
				events.append(gu as Dictionary)

	if w.spawn_devourer_echoes and not w.is_echo:
		_spawn_devourer_echo_wells(grid, w, events)


func _spawn_devourer_echo_wells(grid: VoxelGrid, parent: Well, events: Array[Dictionary]) -> void:
	var vs: float = grid.voxel_size
	var offsets: Array[Vector3] = [
		Vector3(-2.4 * vs, 0.4 * vs, -0.6 * vs),
		Vector3(2.4 * vs, 0.4 * vs, -0.6 * vs),
	]
	var echo_positions: Array[Vector3] = []
	var spawned: int = 0
	var triggered_reaction: String = parent.reaction

	for off: Vector3 in offsets:
		if spawned >= DEVOURER_ECHO_COUNT:
			break
		var free_w: Well = null
		for w: Well in _wells:
			if not w.active:
				free_w = w
				break
		if free_w == null:
			break
		var epos: Vector3 = parent.pos + off
		var ecell: Vector3i = grid.world_to_cell(epos)
		free_w.active = true
		free_w.is_echo = true
		free_w.id = _next_id
		_next_id += 1
		free_w.pos = epos
		free_w.cell = ecell
		free_w.max_ttl = DEVOURER_ECHO_TTL
		free_w.ttl = DEVOURER_ECHO_TTL
		free_w.age = 0.0
		free_w.radius = parent.radius * 0.65
		free_w.pull = parent.pull * 0.85
		free_w.crush_interval = maxf(0.10, parent.crush_interval)
		free_w.crush_timer = free_w.crush_interval * 0.5
		free_w.implode_radius = parent.implode_radius * 0.58
		free_w.implode_power = parent.implode_power * 0.75
		free_w.implode_element = BC.ELEM_VOID
		free_w.stacks = 1
		free_w.reaction = ""
		free_w.pulled_balls = 0
		free_w.crushed_voxels = 0
		free_w.evo_id = "void_event_horizon"
		free_w.accel_passing_balls = true
		free_w.spawn_devourer_echoes = false
		free_w.poison_dps_mult = parent.poison_dps_mult
		free_w.accel_ball_ids.clear()
		echo_positions.append(epos)
		spawned += 1
		events.append({
			"type": "void_well_spawn",
			"pos": epos,
			"cell": ecell,
			"well_id": free_w.id,
			"radius": free_w.radius,
			"duration": free_w.max_ttl,
			"overcharged": true,
			"is_echo": true,
		})
		if triggered_reaction.is_empty():
			# Guarantee a Void cross-reaction shockwave on Devourer implosion
			triggered_reaction = "SUPERNOVA"
			free_w.reaction = "SUPERNOVA"
			free_w.implode_element = VoxelTypes.Element.FIRE
			free_w.implode_radius *= 1.25
			events.append({
				"type": "reaction",
				"reaction": "SUPERNOVA",
				"pos": epos,
				"cell": ecell,
				"element": BC.ELEM_VOID,
				"trigger_element": VoxelTypes.Element.FIRE,
				"destroyed_count": 0,
				"score_add": REACTION_SCORE,
				"radius": free_w.radius,
				"well_id": free_w.id,
			})

	events.append({
		"type": "void_devourer_echo",
		"pos": parent.pos,
		"well_id": parent.id,
		"echo_count": spawned,
		"echo_positions": echo_positions,
		"reaction": triggered_reaction,
	})


func _try_reaction(grid: VoxelGrid, w: Well, poison_dps_mult: float, events: Array[Dictionary]) -> void:
	var status: int = VoxelTypes.ElemStatus.NONE
	var status_cell: Vector3i = w.cell
	for off: Vector3i in STATUS_SCAN_OFFSETS:
		var c: Vector3i = w.cell + off
		if not grid.in_bounds(c.x, c.y, c.z):
			continue
		var i: int = grid.idx(c.x, c.y, c.z)
		if grid.materials[i] == 0:
			continue
		var st: int = grid.elem_status[i]
		if st != VoxelTypes.ElemStatus.NONE:
			status = st
			status_cell = c
			break
	if status == VoxelTypes.ElemStatus.NONE:
		return

	var reaction: String = ""
	var trigger_elem: int = VoxelTypes.Element.NONE
	var destroyed: int = 0
	match status:
		VoxelTypes.ElemStatus.BURNING:
			reaction = "SUPERNOVA"
			trigger_elem = VoxelTypes.Element.FIRE
			w.implode_radius *= BC.REACTION_SUPERNOVA_RADIUS_MULT
			w.implode_element = VoxelTypes.Element.FIRE
			w.ttl = minf(w.ttl, SUPERNOVA_FUSE_SEC)
		VoxelTypes.ElemStatus.FROZEN:
			reaction = "SHATTER_POINT"
			trigger_elem = VoxelTypes.Element.FROST
			destroyed = _shatter_frozen(grid, w, events)
		VoxelTypes.ElemStatus.SHOCKED:
			reaction = "EVENT_HORIZON"
			trigger_elem = VoxelTypes.Element.LIGHTNING
			w.radius *= BC.REACTION_EVENT_HORIZON_RADIUS_MULT
			w.pull *= BC.REACTION_EVENT_HORIZON_PULL_MULT
			w.ttl += BC.REACTION_EVENT_HORIZON_EXTRA_SEC
			w.max_ttl += BC.REACTION_EVENT_HORIZON_EXTRA_SEC
		VoxelTypes.ElemStatus.POISONED:
			reaction = "ACID_VORTEX"
			trigger_elem = VoxelTypes.Element.POISON
			grid.apply_poison_splash(
				status_cell.x, status_cell.y, status_cell.z,
				BC.REACTION_ACID_VORTEX_RADIUS_VOXELS,
				BC.POISON_BASE_DPS * BC.REACTION_ACID_VORTEX_DPS_MULT * maxf(1.0, poison_dps_mult),
				BC.POISON_BASE_DURATION
			)
			w.ttl += BC.REACTION_ACID_VORTEX_EXTRA_SEC
			w.max_ttl += BC.REACTION_ACID_VORTEX_EXTRA_SEC
		_:
			return

	w.reaction = reaction
	events.append({
		"type": "reaction",
		"reaction": reaction,
		"pos": w.pos,
		"cell": status_cell,
		"element": BC.ELEM_VOID,
		"trigger_element": trigger_elem,
		"destroyed_count": destroyed,
		"score_add": REACTION_SCORE,
		"radius": w.radius,
		"well_id": w.id,
	})


func _shatter_frozen(grid: VoxelGrid, w: Well, events: Array[Dictionary]) -> int:
	var r_vox: float = w.radius / maxf(0.01, grid.voxel_size)
	var rc: int = int(ceil(r_vox))
	var r_sq: float = r_vox * r_vox
	var c0: Vector3i = w.cell
	var hits: int = 0
	var broken: int = 0
	for z: int in range(maxi(0, c0.z - rc), mini(grid.depth - 1, c0.z + rc) + 1):
		for y: int in range(maxi(0, c0.y - rc), mini(grid.height - 1, c0.y + rc) + 1):
			for x: int in range(maxi(0, c0.x - rc), mini(grid.width - 1, c0.x + rc) + 1):
				if hits >= BC.REACTION_SHATTER_POINT_MAX_CELLS:
					return broken
				var dx: int = x - c0.x
				var dy: int = y - c0.y
				var dz: int = z - c0.z
				if float(dx * dx + dy * dy + dz * dz) > r_sq:
					continue
				var i: int = grid.idx(x, y, z)
				if grid.materials[i] == 0 or grid.elem_status[i] != VoxelTypes.ElemStatus.FROZEN:
					continue
				hits += 1
				var res: Dictionary = grid.damage_cell(Vector3i(x, y, z), BC.REACTION_SHATTER_POINT_DAMAGE)
				if bool(res.get("broken", false)):
					broken += 1
					events.append(_make_break_event(res, w))
	return broken


static func _make_break_event(res: Dictionary, w: Well) -> Dictionary:
	return {
		"type": "void_crush_break",
		"cell": res.get("cell", Vector3i.ZERO),
		"pos": res.get("pos", w.pos),
		"well_pos": w.pos,
		"mat_id": res.get("mat_id", 0),
		"color": res.get("color", Color.WHITE),
		"kind": res.get("kind", VoxelTypes.BrickKind.STANDARD),
		"audio_mat": res.get("audio_mat", VoxelTypes.AudioMaterial.STONE),
		"score_add": int(res.get("score", 0)),
		"group_unlocks": res.get("group_unlocks", []),
	}


func _next_seed() -> int:
	_seed_counter = (_seed_counter * 1103515245 + 12345) & 0x7FFFFFFF
	return maxi(1, _seed_counter)


static func _ensure_crush_offsets() -> void:
	if not _crush_offsets.is_empty():
		return
	var r: float = BC.VOID_CRUSH_RADIUS_VOXELS
	var rc: int = int(ceil(r))
	var r_sq: float = r * r
	var tmp: Array[Vector3i] = []
	for z: int in range(-rc, rc + 1):
		for y: int in range(-rc, rc + 1):
			for x: int in range(-rc, rc + 1):
				if float(x * x + y * y + z * z) <= r_sq:
					tmp.append(Vector3i(x, y, z))
	tmp.sort_custom(_offset_less)
	_crush_offsets = tmp


static func _offset_less(a: Vector3i, b: Vector3i) -> bool:
	var da: int = a.x * a.x + a.y * a.y + a.z * a.z
	var db: int = b.x * b.x + b.y * b.y + b.z * b.z
	if da != db:
		return da < db
	if a.z != b.z:
		return a.z < b.z
	if a.y != b.y:
		return a.y < b.y
	return a.x < b.x
