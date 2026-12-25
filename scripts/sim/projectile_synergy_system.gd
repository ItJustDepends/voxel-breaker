class_name ProjectileSynergySystem
extends RefCounted

## Milestone 19: Emergent Projectile Synergies (6 high-impact combinations).
## Detects cross-projectile spatial primers AND hybrid ball impacts, executes bespoke
## 3D structural demolition effects (fissures, BFS hydro-arcs, delayed singularity
## detonations, scorching bore tunnels, cryo-lattice shatters, staggered cluster barrages),
## and records lifetime discoveries in CollectionTracker.
## Pure RefCounted (zero Node/rendering dependencies, zero new currencies).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")

const SYNERGY_IDS: PackedStringArray = [
	"THERMAL_FRACTURE",
	"HYDRO_ARC",
	"SINGULARITY_DETONATION",
	"MOLTEN_TUNNELER",
	"CRYO_SHATTER",
	"CLUSTER_BARRAGE",
]

const TAG_FIRE: int = 1 << 0
const TAG_ICE: int = 1 << 1
const TAG_ELECTRIC: int = 1 << 2
const TAG_WATER: int = 1 << 3
const TAG_GRAVITY: int = 1 << 4
const TAG_EXPLOSIVE: int = 1 << 5
const TAG_DRILL: int = 1 << 6
const TAG_HEAVY: int = 1 << 7
const TAG_SPLITTER: int = 1 << 8

const MAX_PRIMERS: int = 24
const PRIMER_TTL: float = 5.5
const SYNERGY_RADIUS: float = 5.2
const SYNERGY_RADIUS_SQ: float = 5.2 * 5.2
const VOID_WELL_RADIUS_SQ: float = 6.5 * 6.5
const SYNERGY_COOLDOWN: float = 1.4
const SINGULARITY_DELAY_SEC: float = 0.28
const SINGULARITY_RADIUS: float = 7.2
const CLUSTER_BOMB_RADIUS: float = 2.7
const TUNNEL_STEPS: int = 5
const TUNNEL_STEP_DIST: float = 2.2
const TUNNEL_RADIUS: float = 2.5
const HYDRO_MAX_HOPS: int = 14
const HYDRO_MAX_DIST: float = 14.0
const CRYO_SHATTER_MAX: int = 56
const CRYO_SHATTER_RADIUS: float = 5.5

const _RECIPES: Array[Dictionary] = [
	{
		"id": "THERMAL_FRACTURE",
		"name": "Thermal Fracture",
		"recipe": "FIRE + ICE",
		"clue": "Pair searing Fire with freezing Frost on the same wall.",
		"desc": "Splits masonry with a 3-point fault-line fissure, forces collapse & leaves Meltwater.",
		"color": Color("#FF8C42"),
		"tag_a": TAG_FIRE,
		"tag_b": TAG_ICE,
	},
	{
		"id": "HYDRO_ARC",
		"name": "Hydro-Arc Surge",
		"recipe": "ELECTRIC + WATER",
		"clue": "Strike wet, melted, or acid-soaked walls with Lightning.",
		"desc": "Conducts a 14-hop chain-lightning surge through connected masonry, blasting jump nodes.",
		"color": Color("#38E8FF"),
		"tag_a": TAG_ELECTRIC,
		"tag_b": TAG_WATER,
	},
	{
		"id": "SINGULARITY_DETONATION",
		"name": "Singularity Detonation",
		"recipe": "GRAVITY + EXPLOSIVE",
		"clue": "Detonate an Explosive or Overcharged strike inside a Void Gravity well.",
		"desc": "Implodes debris for 0.28s, then erupts in a colossal r=7.2 supernova (+55% Scrap).",
		"color": Color("#B85CFF"),
		"tag_a": TAG_GRAVITY,
		"tag_b": TAG_EXPLOSIVE,
	},
	{
		"id": "MOLTEN_TUNNELER",
		"name": "Molten Tunneler",
		"recipe": "DRILL + FIRE",
		"clue": "Combine high-velocity Pierce/Drill momentum with Fire.",
		"desc": "Bores a 5-step scorching lava tunnel deep along the ball's forward trajectory.",
		"color": Color("#FF5E1A"),
		"tag_a": TAG_DRILL,
		"tag_b": TAG_FIRE,
	},
	{
		"id": "CRYO_SHATTER",
		"name": "Cryo Shatter",
		"recipe": "ICE + HEAVY",
		"clue": "Smash chilled or frozen structures with a Heavy or Meteor strike.",
		"desc": "Pulverizes up to 56 brittle lattice voxels within 5.5u (+45% Scrap) & forces collapse.",
		"color": Color("#7CF0FF"),
		"tag_a": TAG_ICE,
		"tag_b": TAG_HEAVY,
	},
	{
		"id": "CLUSTER_BARRAGE",
		"name": "Cluster Barrage",
		"recipe": "SPLITTER + EXPLOSIVE",
		"clue": "Trigger an Explosive impact with a Split/Echo or Cluster projectile.",
		"desc": "Unleashes 5 staggered arcing incendiary sub-munitions across the surrounding structure.",
		"color": Color("#FFB82E"),
		"tag_a": TAG_SPLITTER,
		"tag_b": TAG_EXPLOSIVE,
	},
]

var _primers: Array[Dictionary] = []
var _primer_cursor: int = 0
var _cooldowns: Dictionary = {}
var _pending_delayed: Array[Dictionary] = []
var _seed_seq: int = 19001


static func get_catalog() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r: Dictionary in _RECIPES:
		out.append({
			"id": str(r["id"]),
			"name": str(r["name"]),
			"recipe": str(r["recipe"]),
			"clue": str(r["clue"]),
			"desc": str(r["desc"]),
			"color": r["color"],
		})
	return out


func reset() -> void:
	_primers.clear()
	_primer_cursor = 0
	_cooldowns.clear()
	_pending_delayed.clear()
	_seed_seq = 19001


func step(sim: Variant, dt: float, out_events: Array[Dictionary]) -> void:
	if dt <= 0.0:
		return
	for k: Variant in _cooldowns.keys():
		var rem: float = float(_cooldowns[k]) - dt
		if rem <= 0.0:
			_cooldowns.erase(k)
		else:
			_cooldowns[k] = rem

	if not _primers.is_empty():
		var i: int = _primers.size() - 1
		while i >= 0:
			var ttl: float = float(_primers[i]["ttl"]) - dt
			if ttl <= 0.0:
				_primers.remove_at(i)
			else:
				_primers[i]["ttl"] = ttl
			i -= 1

	if _pending_delayed.is_empty() or sim == null or sim.grid == null:
		return
	var remain: Array[Dictionary] = []
	for job: Dictionary in _pending_delayed:
		var delay: float = float(job["delay"]) - dt
		if delay > 0.0:
			job["delay"] = delay
			remain.append(job)
			continue
		_run_delayed_job(sim, job, out_events)
	_pending_delayed = remain


func process_impact(
	sim: Variant,
	ball: VoxelTypes.BallState,
	cell: Vector3i,
	world_pos: Vector3,
	hit_elem: int,
	evo_id: String,
	out_events: Array[Dictionary],
	ingestor: Variant
) -> String:
	if sim == null or sim.grid == null:
		return ""
	var tags: int = _classify_impact_tags(sim, ball, cell, world_pos, hit_elem, evo_id)
	if tags == 0:
		return ""

	var combined_tags: int = tags
	var matched_primer_idx: int = -1
	var matched_recipe: Dictionary = {}

	# 1. Check cross-projectile primers within SYNERGY_RADIUS first
	for p_idx: int in range(_primers.size()):
		var p: Dictionary = _primers[p_idx]
		if (p["pos"] as Vector3).distance_squared_to(world_pos) > SYNERGY_RADIUS_SQ:
			continue
		var p_tags: int = int(p["tags"])
		var rec: Dictionary = _find_matching_recipe(tags, p_tags)
		if not rec.is_empty():
			matched_primer_idx = p_idx
			matched_recipe = rec
			break

	# 2. Fallback: check hybrid ball / active VoidWell / grid-status self-synergy
	if matched_recipe.is_empty():
		matched_recipe = _find_matching_recipe(combined_tags, combined_tags)

	if not matched_recipe.is_empty():
		var sid: String = str(matched_recipe["id"])
		if matched_primer_idx >= 0 and matched_primer_idx < _primers.size():
			_primers.remove_at(matched_primer_idx)
		_cooldowns[sid] = SYNERGY_COOLDOWN
		_execute_synergy(sim, ball, cell, world_pos, matched_recipe, out_events, ingestor)
		return sid

	_push_primer(world_pos, tags)
	return ""


func _find_matching_recipe(tags_a: int, tags_b: int) -> Dictionary:
	for r: Dictionary in _RECIPES:
		var sid: String = str(r["id"])
		if _cooldowns.has(sid):
			continue
		var ta: int = int(r["tag_a"])
		var tb: int = int(r["tag_b"])
		if ((tags_a & ta) != 0 and (tags_b & tb) != 0) or ((tags_a & tb) != 0 and (tags_b & ta) != 0):
			return r
	return {}


func _push_primer(world_pos: Vector3, tags: int) -> void:
	var entry: Dictionary = {"pos": world_pos, "tags": tags, "ttl": PRIMER_TTL}
	if _primers.size() < MAX_PRIMERS:
		_primers.append(entry)
	else:
		_primers[_primer_cursor % MAX_PRIMERS] = entry
		_primer_cursor = (_primer_cursor + 1) % MAX_PRIMERS


func _classify_impact_tags(
	sim: Variant,
	ball: VoxelTypes.BallState,
	cell: Vector3i,
	world_pos: Vector3,
	hit_elem: int,
	evo_id: String
) -> int:
	var tags: int = 0
	var g: VoxelGrid = sim.grid
	if hit_elem == VoxelTypes.Element.FIRE or evo_id.begins_with("fire_"):
		tags |= TAG_FIRE
	if hit_elem == VoxelTypes.Element.FROST or evo_id.begins_with("frost_"):
		tags |= TAG_ICE
	if hit_elem == VoxelTypes.Element.LIGHTNING or evo_id.begins_with("volt_"):
		tags |= TAG_ELECTRIC
	if hit_elem == BalanceConfigScript.ELEM_POISON or evo_id.begins_with("poison_"):
		tags |= TAG_WATER
	if hit_elem == BalanceConfigScript.ELEM_VOID or evo_id.begins_with("void_"):
		tags |= TAG_GRAVITY

	# Check live VoidWell proximity for GRAVITY tag
	if (tags & TAG_GRAVITY) == 0 and sim.void_wells != null and sim.void_wells.get_active_count() > 0:
		for w_snap: Dictionary in sim.void_wells.get_active_wells():
			if (w_snap.get("pos", Vector3.ZERO) as Vector3).distance_squared_to(world_pos) <= VOID_WELL_RADIUS_SQ:
				tags |= TAG_GRAVITY
				break

	# Check hit cell / nearby grid state for ICE / WATER / EXPLOSIVE brick tags
	if g != null and g.in_bounds(cell.x, cell.y, cell.z):
		var ci: int = g.idx(cell.x, cell.y, cell.z)
		var est: int = g.elem_status[ci]
		if est == VoxelTypes.ElemStatus.FROZEN:
			tags |= TAG_ICE | TAG_WATER
		elif est == VoxelTypes.ElemStatus.BURNING:
			tags |= TAG_FIRE
		var mat_id: int = g.materials[ci]
		if mat_id > 0:
			var kind: int = VoxelPalettes.get_kind(mat_id)
			if kind == VoxelTypes.BrickKind.EXPLOSIVE:
				tags |= TAG_EXPLOSIVE
			elif mat_id == VoxelPalettes.MAT_ICE_ARMOR:
				tags |= TAG_ICE | TAG_WATER

	if (
		evo_id == "fire_explosive" or evo_id == "fire_cluster_bomb" or evo_id == "fire_supernova"
		or (ball != null and (ball.overcharged or ball.meteor or ball.crater_bonus >= 1.2))
	):
		tags |= TAG_EXPLOSIVE

	var char_id: String = sim.player.state.character_id if sim.player != null else ""
	if (
		evo_id == "frost_icicle" or evo_id == "frost_glacial_spear" or evo_id == "std_steel_ball"
		or char_id == "bulldozer"
		or (ball != null and (ball.pierce_charges > 0 or ball.speed >= 32.0))
	):
		tags |= TAG_DRILL

	if (
		evo_id == "std_steel_ball" or evo_id == "std_wrecking_ball" or evo_id == "std_planet_crusher"
		or char_id == "bulldozer"
		or (ball != null and (ball.meteor or ball.dmg_mult >= 2.0))
	):
		tags |= TAG_HEAVY

	if (
		evo_id == "fire_cluster_bomb" or char_id == "ace"
		or (ball != null and (ball.is_split_echo or ball.split_gen > 0))
	):
		tags |= TAG_SPLITTER

	return tags


func _record_discovery(sim: Variant, synergy_id: String) -> bool:
	if sim == null or sim.is_temporary_mode_active() or sim.economy == null or sim.economy.collection == null:
		return false
	var newly: bool = sim.economy.collection.record_synergy(synergy_id)
	if newly:
		sim.economy.recompute_stats()
	return newly


func _execute_synergy(
	sim: Variant,
	ball: VoxelTypes.BallState,
	cell: Vector3i,
	world_pos: Vector3,
	recipe: Dictionary,
	out_events: Array[Dictionary],
	ingestor: Variant
) -> void:
	var sid: String = str(recipe["id"])
	var newly: bool = _record_discovery(sim, sid)
	var destroyed: int = 0
	var bonus_scrap: float = 0.0
	var arc_points := PackedVector3Array()
	var tunnel_end: Vector3 = world_pos
	var sub_positions := PackedVector3Array()
	var phase: String = "trigger"

	match sid:
		"THERMAL_FRACTURE":
			destroyed = _exec_thermal_fracture(sim, world_pos, out_events, ingestor)
			bonus_scrap = _award_synergy_scrap(sim, destroyed, 1.35)
			_push_primer(world_pos, TAG_WATER)
		"HYDRO_ARC":
			var hres: Dictionary = _exec_hydro_arc(sim, cell, world_pos)
			destroyed = int(hres["destroyed"])
			arc_points = hres["arc_points"] as PackedVector3Array
			bonus_scrap = _award_synergy_scrap(sim, destroyed, 1.35)
		"SINGULARITY_DETONATION":
			phase = "implode"
			_pending_delayed.append({
				"kind": "singularity_detonate",
				"pos": world_pos,
				"delay": SINGULARITY_DELAY_SEC,
				"recipe": recipe,
			})
		"MOLTEN_TUNNELER":
			var tres: Dictionary = _exec_molten_tunneler(sim, ball, world_pos)
			destroyed = int(tres["destroyed"])
			tunnel_end = tres["tunnel_end"] as Vector3
			bonus_scrap = _award_synergy_scrap(sim, destroyed, 1.35)
		"CRYO_SHATTER":
			destroyed = _exec_cryo_shatter(sim, cell, world_pos, out_events, ingestor)
			bonus_scrap = _award_synergy_scrap(sim, destroyed, 1.45)
		"CLUSTER_BARRAGE":
			sub_positions = _queue_cluster_barrage(world_pos)
			bonus_scrap = _award_synergy_scrap(sim, 24, 1.25)

	out_events.append({
		"type": "projectile_synergy",
		"synergy_id": sid,
		"name": str(recipe["name"]),
		"recipe": str(recipe["recipe"]),
		"phase": phase,
		"pos": world_pos,
		"destroyed_count": destroyed,
		"bonus_scrap": bonus_scrap,
		"newly_discovered": newly,
		"arc_points": arc_points,
		"tunnel_end": tunnel_end,
		"sub_positions": sub_positions,
	})


func _exec_thermal_fracture(sim: Variant, world_pos: Vector3, out_events: Array[Dictionary], ingestor: Variant) -> int:
	var g: VoxelGrid = sim.grid
	var total: int = 0
	var offsets: Array[Vector3] = [Vector3(-2.4, 0.2, 0.0), Vector3.ZERO, Vector3(2.4, -0.2, 0.0)]
	for off: Vector3 in offsets:
		_seed_seq += 17
		var res: Dictionary = g.carve_crater(world_pos + off, 3.1, 46.0, VoxelTypes.Element.FIRE, _seed_seq)
		total += maxi(0, int(res.get("destroyed_count", 0)))
	if ingestor != null:
		ingestor.step_collapse(sim, 0.25, out_events, true)
	return total


func _exec_hydro_arc(sim: Variant, start_cell: Vector3i, world_pos: Vector3) -> Dictionary:
	var g: VoxelGrid = sim.grid
	var start_wp: Vector3 = g.cell_to_world_center(start_cell) if g.in_bounds(start_cell.x, start_cell.y, start_cell.z) else world_pos
	var arc_points := PackedVector3Array([start_wp])
	var visited: Dictionary = {}
	var queue: Array[Vector3i] = [start_cell]
	visited[start_cell] = true
	var destroyed: int = 0
	var hops: int = 0
	var dirs: Array[Vector3i] = [
		Vector3i(2, 0, 0), Vector3i(-2, 0, 0), Vector3i(0, 2, 0), Vector3i(0, -2, 0),
		Vector3i(0, 0, 2), Vector3i(0, 0, -2), Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1),
		Vector3i(2, 2, 0), Vector3i(-2, 2, 0), Vector3i(3, 0, 0), Vector3i(-3, 0, 0),
	]
	while not queue.is_empty() and hops < HYDRO_MAX_HOPS:
		var cur: Vector3i = queue.pop_front()
		for d: Vector3i in dirs:
			if hops >= HYDRO_MAX_HOPS:
				break
			var nxt: Vector3i = cur + d
			if visited.has(nxt) or not g.in_bounds(nxt.x, nxt.y, nxt.z):
				continue
			if not g.is_solid(nxt.x, nxt.y, nxt.z) or g.is_terrain_cell(nxt.x, nxt.y, nxt.z):
				continue
			var wp: Vector3 = g.cell_to_world_center(nxt)
			if wp.distance_to(start_wp) > HYDRO_MAX_DIST:
				continue
			visited[nxt] = true
			queue.append(nxt)
			arc_points.append(wp)
			_seed_seq += 23
			var res: Dictionary = g.carve_crater(wp, 1.9, 34.0, VoxelTypes.Element.LIGHTNING, _seed_seq)
			destroyed += maxi(0, int(res.get("destroyed_count", 0)))
			hops += 1
	return {"destroyed": destroyed, "arc_points": arc_points}


func _exec_molten_tunneler(sim: Variant, ball: VoxelTypes.BallState, world_pos: Vector3) -> Dictionary:
	var g: VoxelGrid = sim.grid
	var dir: Vector3 = ball.vel.normalized() if (ball != null and ball.vel.length_squared() > 0.25) else Vector3(0.0, 0.0, -1.0)
	if dir.z > -0.15:
		dir = Vector3(dir.x, dir.y, -0.65).normalized()
	var total: int = 0
	var end_p: Vector3 = world_pos
	for s: int in range(TUNNEL_STEPS):
		var p: Vector3 = world_pos + dir * (float(s) * TUNNEL_STEP_DIST)
		end_p = p
		_seed_seq += 29
		var res: Dictionary = g.carve_crater(p, TUNNEL_RADIUS, 44.0, VoxelTypes.Element.FIRE, _seed_seq)
		total += maxi(0, int(res.get("destroyed_count", 0)))
		var c: Vector3i = g.world_to_cell(p)
		for dz: int in range(-1, 2):
			for dy: int in range(-1, 2):
				for dx: int in range(-1, 2):
					var nx: int = c.x + dx; var ny: int = c.y + dy; var nz: int = c.z + dz
					if g.in_bounds(nx, ny, nz) and g.is_solid(nx, ny, nz) and not g.is_terrain_cell(nx, ny, nz):
						g.set_elem_status(nx, ny, nz, VoxelTypes.ElemStatus.BURNING, 5.0)
	return {"destroyed": total, "tunnel_end": end_p}


func _exec_cryo_shatter(sim: Variant, center_cell: Vector3i, world_pos: Vector3, out_events: Array[Dictionary], ingestor: Variant) -> int:
	var g: VoxelGrid = sim.grid
	var r_cells: int = maxi(2, int(ceil(CRYO_SHATTER_RADIUS / maxf(0.1, g.voxel_size))))
	var broken: int = 0
	var r_sq: float = CRYO_SHATTER_RADIUS * CRYO_SHATTER_RADIUS
	for dz: int in range(-r_cells, r_cells + 1):
		for dy: int in range(-r_cells, r_cells + 1):
			for dx: int in range(-r_cells, r_cells + 1):
				if broken >= CRYO_SHATTER_MAX:
					break
				var nx: int = center_cell.x + dx; var ny: int = center_cell.y + dy; var nz: int = center_cell.z + dz
				if not g.in_bounds(nx, ny, nz):
					continue
				var ci: int = g.idx(nx, ny, nz)
				var m: int = g.materials[ci]
				if m == 0 or (g.flags[ci] & VoxelTypes.FLAG_TERRAIN) != 0:
					continue
				if VoxelPalettes.get_kind(m) == VoxelTypes.BrickKind.INDESTRUCTIBLE:
					continue
				var wp: Vector3 = g.cell_to_world_center(Vector3i(nx, ny, nz))
				if wp.distance_squared_to(world_pos) > r_sq:
					continue
				g._remove_cell_fast(ci, nx, ny, nz, m, g.group_id[ci])
				broken += 1
			if broken >= CRYO_SHATTER_MAX:
				break
		if broken >= CRYO_SHATTER_MAX:
			break
	if broken > 0 and ingestor != null:
		g._destruction.mark_collapse_pending()
		ingestor.step_collapse(sim, 0.25, out_events, true)
	return broken


func _queue_cluster_barrage(world_pos: Vector3) -> PackedVector3Array:
	var sub_positions := PackedVector3Array()
	var offsets: Array[Vector3] = [
		Vector3(-2.6, 1.0, -0.6),
		Vector3(2.6, 1.0, -0.6),
		Vector3(-1.4, -0.8, -1.6),
		Vector3(1.4, -0.8, -1.6),
		Vector3(0.0, 1.6, -2.0),
	]
	for k: int in range(offsets.size()):
		var sp: Vector3 = world_pos + offsets[k]
		sub_positions.append(sp)
		_pending_delayed.append({
			"kind": "cluster_bomblet",
			"pos": sp,
			"delay": 0.10 + float(k) * 0.08,
		})
	return sub_positions


func _run_delayed_job(sim: Variant, job: Dictionary, out_events: Array[Dictionary]) -> void:
	var jkind: String = str(job["kind"])
	var jpos: Vector3 = job["pos"] as Vector3
	_seed_seq += 37
	if jkind == "singularity_detonate":
		var res: Dictionary = sim.grid.carve_crater(jpos, SINGULARITY_RADIUS, 72.0, BalanceConfigScript.ELEM_VOID, _seed_seq)
		var d_cnt: int = maxi(0, int(res.get("destroyed_count", 0)))
		var bonus_s: float = _award_synergy_scrap(sim, maxi(32, d_cnt), 1.55)
		var rec: Dictionary = job["recipe"] as Dictionary
		out_events.append({
			"type": "projectile_synergy",
			"synergy_id": "SINGULARITY_DETONATION",
			"name": str(rec["name"]),
			"recipe": str(rec["recipe"]),
			"phase": "detonate",
			"pos": jpos,
			"destroyed_count": d_cnt,
			"bonus_scrap": bonus_s,
			"newly_discovered": false,
			"arc_points": PackedVector3Array(),
			"tunnel_end": jpos,
			"sub_positions": PackedVector3Array(),
		})
		if sim._ingestor != null:
			sim._ingestor.step_collapse(sim, 0.25, out_events, true)
	elif jkind == "cluster_bomblet":
		var res2: Dictionary = sim.grid.carve_crater(jpos, CLUSTER_BOMB_RADIUS, 36.0, VoxelTypes.Element.FIRE, _seed_seq)
		var d2: int = maxi(0, int(res2.get("destroyed_count", 0)))
		if d2 > 0:
			_award_synergy_scrap(sim, d2, 1.15)
		out_events.append({
			"type": "explosion",
			"pos": jpos,
			"radius": CLUSTER_BOMB_RADIUS,
			"destroyed_count": d2,
			"rubble_positions": res2.get("rubble_positions", PackedVector3Array()),
			"rubble_colors": res2.get("rubble_colors", PackedColorArray()),
		})


func _award_synergy_scrap(sim: Variant, destroyed: int, mult: float) -> float:
	if destroyed > 0:
		sim.stage_voxels_destroyed += destroyed
		sim.score += destroyed * 25
		sim.high_score = maxi(sim.high_score, sim.score)
		if sim._ingestor != null:
			sim._ingestor.equipment_fx.record_voxels(sim, destroyed)
	var base_pts: float = maxf(28.0, float(destroyed) * 0.65 + 20.0 * float(sim.stage_number))
	var gained: float = sim._award_voxel_scrap(base_pts, mult, "elemental")
	sim.record_impact_scrap(gained, "Player")
	return gained
