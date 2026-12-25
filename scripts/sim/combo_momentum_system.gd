class_name ComboMomentumSystem
extends RefCounted

## Milestone 17: Combo Escalation Ladder (10x / 25x / 50x / 100x / 250x).
## Pure RefCounted (zero Node/rendering dependencies).
##   10x  -> Tier 1: +10% active Scrap multiplier
##   25x  -> Tier 2: +25% ball speed boost on player returns
##   50x  -> Tier 3: Explosive impacts (+1.6 bonus crater radius on player hits)
##   100x -> Tier 4: Temporary Multiball Frenzy (+6 bonus active balls for 12s, <= 50 cap)
##   250x -> Tier 5: Stadium-Wide Demolition Event (twin seismic strikes + tremor + +50% burst Scrap)

const TIER_THRESHOLDS: Array[int] = [0, 5, 25, 50, 100, 250]
const TIER_LABELS: Array[String] = [
	"",
	"5x +10% SCR",
	"25x +25% SPD",
	"50x EXPLOSIVE",
	"100x FRENZY",
	"250x CATACLYSM",
]

const SCRAP_BOOST_MULT: float = 1.10
const SPEED_BOOST_MULT: float = 1.25
const EXPLOSIVE_CRATER_BONUS: float = 1.6
const MULTIBALL_DURATION: float = 12.0
const MULTIBALL_BONUS_COUNT: int = 6
const EARLY_TIER_GRACE_SEC: float = 4.5
const EARLY_REIGNITE_COMBO: int = 3
const CATACLYSM_BLAST_RADIUS: float = 6.2
const CATACLYSM_BLAST_POWER: float = 64.0
const CATACLYSM_SCRAP_BONUS_MULT: float = 1.50

var tier: int = 0
var multiball_timer: float = 0.0
var bonus_balls_active: int = 0
var grace_timer: float = 0.0
var grace_active: bool = false
var _cataclysm_triggered: bool = false


func reset() -> void:
	tier = 0
	multiball_timer = 0.0
	bonus_balls_active = 0
	grace_timer = 0.0
	grace_active = false
	_cataclysm_triggered = false


func on_combo_broken() -> void:
	if tier == 1:
		grace_timer = EARLY_TIER_GRACE_SEC
		grace_active = true
	tier = 0
	_cataclysm_triggered = false


func get_scrap_mult() -> float:
	return SCRAP_BOOST_MULT if (tier >= 1 or grace_active) else 1.0


func get_ball_speed_mult() -> float:
	return SPEED_BOOST_MULT if tier >= 2 else 1.0


func get_explosive_crater_bonus() -> float:
	return EXPLOSIVE_CRATER_BONUS if tier >= 3 else 0.0


func get_threshold() -> int:
	return TIER_THRESHOLDS[clampi(tier, 0, TIER_THRESHOLDS.size() - 1)]


func get_label() -> String:
	return TIER_LABELS[clampi(tier, 0, TIER_LABELS.size() - 1)]


func get_snapshot() -> Dictionary:
	return {
		"tier": tier,
		"threshold": get_threshold(),
		"label": get_label(),
		"multiball_timer": multiball_timer,
		"bonus_balls": bonus_balls_active,
		"grace_timer": grace_timer,
		"grace_active": grace_active,
	}


func step(dt: float) -> void:
	if dt <= 0.0:
		return
	if grace_timer > 0.0:
		grace_timer = maxf(0.0, grace_timer - dt)
		if grace_timer <= 0.0:
			grace_active = false
	if multiball_timer > 0.0:
		multiball_timer = maxf(0.0, multiball_timer - dt)
		bonus_balls_active = MULTIBALL_BONUS_COUNT if multiball_timer > 0.0 else 0


func evaluate_combo(
	sim: Variant,
	combo_val: int,
	impact_pos: Vector3,
	out_events: Array[Dictionary]
) -> int:
	if combo_val <= 0:
		on_combo_broken()
		return 0
	var target_tier: int = 0
	for t: int in range(1, TIER_THRESHOLDS.size()):
		if combo_val >= TIER_THRESHOLDS[t]:
			target_tier = t
	if grace_active and tier == 0 and target_tier == 0 and combo_val >= EARLY_REIGNITE_COMBO:
		target_tier = 1
	if target_tier <= tier:
		return tier

	var prev_tier: int = tier
	grace_timer = 0.0
	grace_active = false
	for t: int in range(prev_tier + 1, target_tier + 1):
		tier = t
		out_events.append({
			"type": "combo_tier_reached",
			"tier": t,
			"threshold": TIER_THRESHOLDS[t],
			"label": TIER_LABELS[t],
			"pos": impact_pos,
		})
		if t == 4:
			multiball_timer = MULTIBALL_DURATION
			bonus_balls_active = MULTIBALL_BONUS_COUNT
			_spawn_temp_bonus_balls(sim, MULTIBALL_BONUS_COUNT)
		elif t == 5 and not _cataclysm_triggered:
			_cataclysm_triggered = true
			_trigger_stadium_demolition_event(sim, impact_pos, out_events)
	return tier


func _spawn_temp_bonus_balls(sim: Variant, count: int) -> void:
	if sim == null or count <= 0:
		return
	var spawned: int = 0
	var serve_pos: Vector3 = sim.player.get_serve_ball_pos()
	var base_spd: float = sim.tempo.outbound_base_speed if sim.tempo != null else 30.0
	var dmg_m: float = maxf(1.0, sim.economy.cached_ball_dmg * sim.economy.get_veteran_blitz_mult(sim.stage_number))
	for b: VoxelTypes.BallState in sim.balls:
		if spawned >= count:
			break
		if b.active:
			continue
		var spread_x: float = (float(spawned) - float(count - 1) * 0.5) * 0.14
		var dir := Vector3(spread_x, 0.14 + float(spawned % 2) * 0.06, -1.0).normalized()
		b.active = true
		b.is_split_echo = true
		b.echo_life = MULTIBALL_DURATION
		b.recycle_timer = 0.0
		b.pos = serve_pos + Vector3(spread_x * 2.4, 0.25, -0.4)
		b.prev_pos = b.pos
		b.speed = base_spd * get_ball_speed_mult()
		b.vel = dir * b.speed
		b.radius = VoxelTypes.BALL_RADIUS
		b.return_gravity = sim.tempo.return_gravity if sim.tempo != null else 13.0
		b.worker_shot = false
		b.last_hit_source = "player"
		b.missed_by_player = false
		b.overcharged = true
		b.meteor = false
		b.pierce_charges = 1
		b.crater_bonus = sim.weapon.crater_bonus + get_explosive_crater_bonus()
		b.armor_pen_mult = sim.weapon.armor_pen_mult
		b.dmg_mult = dmg_m
		spawned += 1
	sim.active_ball_count = sim._count_active_balls()


func _trigger_stadium_demolition_event(
	sim: Variant,
	impact_pos: Vector3,
	out_events: Array[Dictionary]
) -> void:
	if sim == null or sim.grid == null:
		return
	var g: VoxelGrid = sim.grid
	var cx_l: float = g.origin.x + float(g.width) * 0.32 * g.voxel_size
	var cx_r: float = g.origin.x + float(g.width) * 0.68 * g.voxel_size
	var cy: float = g.origin.y + float(g.height) * 0.30 * g.voxel_size
	var cz: float = g.origin.z + float(g.depth) * 0.48 * g.voxel_size
	var strikes: Array[Vector3] = [Vector3(cx_l, cy, cz), Vector3(cx_r, cy, cz)]

	var total_destroyed: int = 0
	var rubble_positions := PackedVector3Array()
	var rubble_colors := PackedColorArray()
	for idx_s: int in range(strikes.size()):
		var spos: Vector3 = strikes[idx_s]
		var res: Dictionary = g.carve_crater(
			spos, CATACLYSM_BLAST_RADIUS, CATACLYSM_BLAST_POWER,
			VoxelTypes.Element.FIRE, 25001 + sim.sim_tick + idx_s * 97
		)
		total_destroyed += maxi(0, int(res.get("destroyed_count", 0)))
		var rp: Variant = res.get("rubble_positions", PackedVector3Array())
		var rc: Variant = res.get("rubble_colors", PackedColorArray())
		if rp is PackedVector3Array and rc is PackedColorArray:
			var rpa: PackedVector3Array = rp as PackedVector3Array
			var rca: PackedColorArray = rc as PackedColorArray
			for k: int in range(mini(rpa.size(), 90)):
				if rubble_positions.size() >= 180:
					break
				rubble_positions.append(rpa[k])
				rubble_colors.append(rca[k] if k < rca.size() else Color.ORANGE)

	if total_destroyed > 0:
		sim.stage_voxels_destroyed += total_destroyed
		sim.score += total_destroyed * 25
		sim.high_score = maxi(sim.high_score, sim.score)
		if sim._ingestor != null:
			sim._ingestor.equipment_fx.record_voxels(sim, total_destroyed)

	var base_burst: float = maxf(60.0, float(total_destroyed) * 0.85 + 80.0 * float(sim.stage_number))
	var bonus_scrap: float = sim._award_voxel_scrap(base_burst, CATACLYSM_SCRAP_BONUS_MULT, "manual")
	sim.record_impact_scrap(bonus_scrap, "Player")

	var center_pos: Vector3 = impact_pos if impact_pos.length_squared() > 0.01 else Vector3(g.origin.x + float(g.width) * 0.5 * g.voxel_size, cy, cz)
	out_events.append({
		"type": "stadium_demolition_event",
		"pos": center_pos,
		"destroyed_count": total_destroyed,
		"bonus_scrap": bonus_scrap,
		"rubble_positions": rubble_positions,
		"rubble_colors": rubble_colors,
	})
	if sim._ingestor != null:
		sim._ingestor.step_collapse(sim, 0.25, out_events, true)
