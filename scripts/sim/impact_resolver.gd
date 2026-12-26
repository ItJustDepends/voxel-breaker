class_name ImpactResolver
extends RefCounted

## Voxel impact resolution, Rust batch hit unpacking, evolution & prestige hit modifiers,
## crater/unlock event emission, split-gate crossing, and lightning fly-by shock scanning.
## Pure RefCounted simulation module (zero Node or rendering dependencies).

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
const BossControllerScript := preload("res://scripts/sim/boss_controller.gd")
const MaterialResistanceSystemScript := preload("res://scripts/sim/material_resistance_system.gd")
const EquipmentEffectSystemScript := preload("res://scripts/sim/equipment_effect_system.gd")

const SIN_MIN_VZ_ANGLE: float = 0.25881904510252074
const HIT_WALL: int = 1
const HIT_VOXEL: int = 2
const HIT_MISS: int = 3
const HIT_FORECOURT_HOP: int = 4
const HIT_SPLIT_GATE: int = 5
const HIT_LIGHTNING_FLYBY: int = BalanceConfigScript.HIT_LIGHTNING_FLYBY
const HIT_RESONANCE_SHATTER: int = 7
const HIT_SPEED_DEFLECT: int = 8
const HIT_RESONANCE_CHIME: int = 9
const RESONANCE_SHATTER_RADIUS: float = 4.5
const SURFACE_EPSILON: float = 0.001
const MAX_BALL_SPEED: float = 42.0
const BUMPER_SPEED_MULT: float = 1.25
const BUMPER_RETURN_BOOST_MULT: float = 1.15


static func resolve_voxel_impact_outcome(
	ball: VoxelTypes.BallState,
	best_cell: Vector3i,
	best_normal: Vector3,
	is_forecourt_floor: bool,
	grid: VoxelGrid,
	events: Array[Dictionary],
	overcharge_dmg_mult: float,
	crater_radius_mult: float,
	boss_ctrl: BossControllerScript,
	prestige_combat: Vector4
) -> Dictionary:
	var pre_mat: int = grid.get_mat(best_cell.x, best_cell.y, best_cell.z) if grid != null else 0
	var pre_kind: int = VoxelPalettes.get_kind(pre_mat)
	var impact_spd: float = maxf(ball.speed, ball.vel.length())
	if pre_kind == VoxelTypes.BrickKind.SPEED_ARMOR and impact_spd < VoxelTypes.SPEED_ARMOR_MIN_SPEED:
		events.append({
			"type": "speed_armor_deflect",
			"cell": best_cell,
			"pos": ball.pos,
			"normal": best_normal,
			"mat_id": pre_mat,
			"ball_id": ball.id,
			"speed": impact_spd,
			"min_speed": VoxelTypes.SPEED_ARMOR_MIN_SPEED,
		})
		ball.pos += best_normal * SURFACE_EPSILON
		return {"action": 2, "reflected": ball.vel.bounce(best_normal), "ret_boost": 1.0}
	if pre_kind == VoxelTypes.BrickKind.RESONANCE_CRYSTAL:
		if impact_spd <= VoxelTypes.RESONANCE_CRYSTAL_MAX_SPEED:
			_resolve_resonance_shatter(ball, grid, best_cell, ball.pos, best_normal, pre_mat, events)
			if ball.pierce_charges > 0:
				ball.pierce_charges -= 1
				if ball.pierce_charges <= 0:
					ball.meteor = false
				ball.pos += ball.vel.normalized() * SURFACE_EPSILON
				return {"action": 1}
			ball.pos += best_normal * SURFACE_EPSILON
			return {"action": 2, "reflected": ball.vel.bounce(best_normal), "ret_boost": 1.0}
		events.append({
			"type": "resonance_chime",
			"cell": best_cell,
			"pos": ball.pos,
			"normal": best_normal,
			"mat_id": pre_mat,
			"ball_id": ball.id,
			"speed": impact_spd,
			"max_speed": VoxelTypes.RESONANCE_CRYSTAL_MAX_SPEED,
		})
		ball.pos += best_normal * SURFACE_EPSILON
		return {"action": 2, "reflected": ball.vel.bounce(best_normal), "ret_boost": 1.0}

	var dmg_res: Dictionary = apply_voxel_hit_events(
		ball, grid, best_cell, ball.pos, events, overcharge_dmg_mult,
		best_normal, ball.vel, crater_radius_mult, boss_ctrl, prestige_combat
	)
	var broken: bool = bool(dmg_res.get("broken", false))
	var hit_kind: int = int(dmg_res.get("kind", VoxelTypes.BrickKind.STANDARD))

	if is_forecourt_floor and not broken:
		ball.forecourt_bounces += 1
		if ball.forecourt_bounces >= 2:
			ball.active = false
			if not ball.is_split_echo:
				events.append({"type": "ball_missed", "pos": ball.pos, "ball_id": ball.id, "reason": "double_bounce", "recycle": true})
			return {"action": 0}

	if broken and ball.pierce_charges > 0:
		ball.pierce_charges -= 1
		if ball.pierce_charges <= 0:
			ball.meteor = false
		ball.pos += ball.vel.normalized() * SURFACE_EPSILON
		return {"action": 1}

	var bounce_normal: Vector3 = best_normal
	if hit_kind == VoxelTypes.BrickKind.MAGMA_SLAG and not broken and ball.element != VoxelTypes.Element.FROST:
		var h: int = (best_cell.x * 73856093) ^ (best_cell.y * 19349663) ^ (best_cell.z * 83492791)
		bounce_normal = (best_normal + Vector3((float(h & 31) / 31.0 - 0.5) * 0.36, (float((h >> 5) & 31) / 31.0 - 0.5) * 0.28, 0.0)).normalized()

	ball.pos += best_normal * SURFACE_EPSILON
	var reflected: Vector3 = ball.vel.bounce(bounce_normal)
	var ret_boost: float = 1.0
	if hit_kind == VoxelTypes.BrickKind.BUMPER:
		if reflected.z <= 0.0:
			ball.speed = minf(ball.speed * BUMPER_SPEED_MULT, MAX_BALL_SPEED)
		else:
			ret_boost = BUMPER_RETURN_BOOST_MULT

	if is_forecourt_floor:
		events.append({"type": "forecourt_hop", "pos": ball.pos, "ball_id": ball.id})
	return {"action": 2, "reflected": reflected, "ret_boost": ret_boost}


static func emit_wall_bounce_events(ball: VoxelTypes.BallState, normal: Vector3, is_forecourt_ground: bool, events: Array[Dictionary]) -> void:
	events.append({"type": "wall_bounce", "pos": ball.pos, "normal": normal, "ball_id": ball.id, "forecourt_hop": is_forecourt_ground})
	if is_forecourt_ground:
		events.append({"type": "forecourt_hop", "pos": ball.pos, "ball_id": ball.id})


static func emit_miss_event(ball: VoxelTypes.BallState, reason: String, events: Array[Dictionary]) -> void:
	ball.active = false
	if not ball.is_split_echo:
		events.append({"type": "ball_missed", "pos": ball.pos, "ball_id": ball.id, "reason": reason, "recycle": true})


static func impact_inward_vel(
	pre_vel: Vector3,
	post_vel: Vector3,
	hit_normal: Vector3
) -> Vector3:
	if hit_normal.length_squared() > 1e-6:
		if pre_vel.length_squared() > 0.01 and pre_vel.dot(hit_normal) < -0.05:
			return pre_vel
		if post_vel.length_squared() > 0.01 and post_vel.dot(hit_normal) < -0.05:
			return post_vel
		var spd: float = maxf(1.0, maxf(pre_vel.length(), post_vel.length()))
		return -hit_normal.normalized() * spd
	return pre_vel if pre_vel.length_squared() > 0.01 else post_vel


static func unpack_rust_hits(
	res: Dictionary,
	balls: Array[VoxelTypes.BallState],
	rb_idx_map: PackedInt32Array,
	rb_vel: PackedVector3Array,
	grid: VoxelGrid,
	split_gates: Array[VoxelTypes.SplitGateState],
	active_count: int,
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0,
	crater_radius_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	prestige_combat: Vector4 = Vector4(1.0, 0.0, 2.5, 1.0)
) -> void:
	var hit_ball_idx: PackedInt32Array = res.get("hit_ball_idx", PackedInt32Array())
	var hit_type: PackedInt32Array = res.get("hit_type", PackedInt32Array())
	var hit_cell_idx: PackedInt32Array = res.get("hit_cell_idx", PackedInt32Array())
	var hit_pos: PackedVector3Array = res.get("hit_pos", PackedVector3Array())
	var hit_normal: PackedVector3Array = res.get("hit_normal", PackedVector3Array())
	var hit_extra: PackedInt32Array = res.get("hit_extra_i32", PackedInt32Array())

	var gw: int = grid.width
	var stride_z: int = gw * grid.height
	var n_hits: int = hit_ball_idx.size()

	for hi: int in range(n_hits):
		var local_b: int = hit_ball_idx[hi]
		if local_b < 0 or local_b >= active_count:
			continue
		var ball: VoxelTypes.BallState = balls[rb_idx_map[local_b]]
		var htype: int = hit_type[hi]
		var hpos: Vector3 = hit_pos[hi]
		var hnorm: Vector3 = hit_normal[hi]
		var extra: int = hit_extra[hi]

		match htype:
			HIT_WALL:
				events.append({
					"type": "wall_bounce",
					"pos": hpos,
					"normal": hnorm,
					"ball_id": ball.id,
					"forecourt_hop": false,
				})
			HIT_FORECOURT_HOP:
				events.append({
					"type": "wall_bounce",
					"pos": hpos,
					"normal": hnorm,
					"ball_id": ball.id,
					"forecourt_hop": true,
				})
				events.append({
					"type": "forecourt_hop",
					"pos": hpos,
					"ball_id": ball.id,
				})
			HIT_MISS:
				ball.active = false
				if not ball.is_split_echo:
					events.append({
						"type": "ball_missed",
						"pos": hpos,
						"ball_id": ball.id,
						"reason": "double_bounce" if extra == 1 else "backline",
						"recycle": true,
					})
			HIT_SPLIT_GATE:
				handle_split_gate_crossing(ball, hpos, extra, split_gates, balls, events, overcharge_dmg_mult)
			HIT_LIGHTNING_FLYBY:
				var fcell := Vector3i(extra & 0xFF, (extra >> 8) & 0xFF, (extra >> 16) & 0xFF)
				if not grid.in_bounds(fcell.x, fcell.y, fcell.z):
					var fcidx: int = hit_cell_idx[hi]
					if fcidx >= 0 and fcidx < grid.materials.size():
						var cz_f: int = fcidx / stride_z
						var rem_f: int = fcidx - cz_f * stride_z
						fcell = Vector3i(rem_f % gw, rem_f / gw, cz_f)
				apply_lightning_flyby_shock(ball, grid, fcell, hpos, events, overcharge_dmg_mult, boss_ctrl, prestige_combat.w)
			HIT_RESONANCE_SHATTER:
				var r_cell: Vector3i = _cell_from_idx(hit_cell_idx[hi], gw, stride_z, grid.materials.size())
				if r_cell.x >= 0:
					_resolve_resonance_shatter(ball, grid, r_cell, hpos, hnorm, extra, events)
			HIT_SPEED_DEFLECT:
				var sd_cell: Vector3i = _cell_from_idx(hit_cell_idx[hi], gw, stride_z, grid.materials.size())
				events.append({
					"type": "speed_armor_deflect",
					"cell": sd_cell,
					"pos": hpos,
					"normal": hnorm,
					"mat_id": extra,
					"ball_id": ball.id,
					"speed": ball.speed,
					"min_speed": VoxelTypes.SPEED_ARMOR_MIN_SPEED,
				})
			HIT_RESONANCE_CHIME:
				var rc_cell: Vector3i = _cell_from_idx(hit_cell_idx[hi], gw, stride_z, grid.materials.size())
				events.append({
					"type": "resonance_chime",
					"cell": rc_cell,
					"pos": hpos,
					"normal": hnorm,
					"mat_id": extra,
					"ball_id": ball.id,
					"speed": ball.speed,
					"max_speed": VoxelTypes.RESONANCE_CRYSTAL_MAX_SPEED,
				})
			HIT_VOXEL:
				var cidx: int = hit_cell_idx[hi]
				if cidx >= 0 and cidx < grid.materials.size():
					var cz: int = cidx / stride_z
					var rem: int = cidx - cz * stride_z
					var cy: int = rem / gw
					var cx: int = rem - cy * gw
					var in_vel: Vector3 = impact_inward_vel(rb_vel[local_b], ball.vel, hnorm)
					apply_voxel_hit_events(
						ball, grid, Vector3i(cx, cy, cz), hpos, events,
						overcharge_dmg_mult, hnorm, in_vel, crater_radius_mult, boss_ctrl, prestige_combat
					)


static func _cell_from_idx(cidx: int, gw: int, stride_z: int, max_len: int) -> Vector3i:
	if cidx < 0 or cidx >= max_len:
		return Vector3i(-1, -1, -1)
	var cz: int = cidx / stride_z
	var rem: int = cidx - cz * stride_z
	return Vector3i(rem % gw, rem / gw, cz)


static func _resolve_resonance_shatter(
	ball: VoxelTypes.BallState,
	grid: VoxelGrid,
	cell: Vector3i,
	hit_pos: Vector3,
	hit_normal: Vector3,
	mat_id: int,
	events: Array[Dictionary]
) -> void:
	if grid == null or not grid.in_bounds(cell.x, cell.y, cell.z):
		return
	var eff_mat: int = mat_id if mat_id > 0 else grid.get_mat(cell.x, cell.y, cell.z)
	if eff_mat == 0:
		return
	var score_val: int = VoxelPalettes.get_score(eff_mat)
	var col: Color = VoxelPalettes.get_color(eff_mat)
	var center_w: Vector3 = grid.cell_to_world_center(cell)
	var raw_seed: int = int(((cell.x * 73856093) ^ (cell.y * 19349663) ^ (cell.z * 83492791) ^ (ball.id * 977)) & 0x7FFFFFFF)
	var crater_seed: int = raw_seed if raw_seed > 0 else 1
	# Resolve the direct hit separately so crater neighbors are counted only once.
	if grid.get_mat(cell.x, cell.y, cell.z) == VoxelPalettes.MAT_RESONANCE_CRYSTAL:
		grid.damage_cell(cell, 1, true)
	var crater: Dictionary = grid.carve_crater(
		center_w, RESONANCE_SHATTER_RADIUS, 48.0, ball.element,
		crater_seed, hit_normal, ball.vel, maxf(0.0, ball.crater_bonus)
	)
	var extra_cnt: int = maxi(0, int(crater.get("destroyed_count", 0)))
	var brk_ev: Dictionary = {
		"type": "brick_break",
		"cell": cell,
		"pos": center_w,
		"mat_id": eff_mat,
		"color": col,
		"kind": VoxelTypes.BrickKind.RESONANCE_CRYSTAL,
		"score": score_val,
		"audio_mat": VoxelTypes.AudioMaterial.GLASS,
		"source": "ball",
		"hit_source": ball.last_hit_source,
		"direct": true,
		"ball_id": ball.id,
		"element": ball.element,
		"overcharged": ball.overcharged,
		"impact_tier": ball.impact_tier,
		"evolution_id": ball.evolution_id,
		"dmg_mult": ball.dmg_mult * maxf(1.0, ball.corridor_dmg_mult),
		"worker_shot": ball.worker_shot,
		"extra_broken": extra_cnt,
		"crater_cells": [],
	}
	if crater.has("rubble_positions"):
		brk_ev["rubble_positions"] = crater["rubble_positions"]
		brk_ev["rubble_colors"] = crater.get("rubble_colors", PackedColorArray())
	events.append(brk_ev)
	events.append({
		"type": "resonance_shatter",
		"cell": cell,
		"pos": center_w,
		"normal": hit_normal,
		"mat_id": eff_mat,
		"ball_id": ball.id,
		"radius": RESONANCE_SHATTER_RADIUS,
		"destroyed_count": 1 + extra_cnt,
	})
	append_crater_and_unlock_events({"crater": crater}, ball, center_w, events)


static func forward_tactical_events(phys_events: Array[Dictionary], out_events: Array[Dictionary]) -> void:
	for ev: Dictionary in phys_events:
		var t: String = str(ev.get("type", ""))
		if t == "speed_armor_deflect" or t == "resonance_chime" or t == "resonance_shatter" or t == "rocket_tank_hit" or t == "rotor_hit" or t == "window_shatter" or t == "rebar_exposed" or t == "overpenetration_bore" or t == "legendary_splinter" or t == "legendary_bell_ringer" or t == "legendary_demo_derby":
			out_events.append(ev)


static func get_evolution_impact_mods(ball: VoxelTypes.BallState, grid: VoxelGrid, cell: Vector3i) -> Vector3:
	if ball.evolution_id.is_empty():
		return Vector3(1.0, 1.0, 0.0)
	var spec: Dictionary = ProjectileEvolutionScript.get_node(ball.evolution_id)
	if spec.is_empty():
		return Vector3(1.0, 1.0, 0.0)
	var d_mult: float = maxf(1.0, float(spec.get("dmg_mult", 1.0)))
	var c_mult: float = maxf(1.0, float(spec.get("crater_mult", 1.0)))
	var force_flag: float = 1.0 if ball.evolution_id == "std_planet_crusher" else 0.0
	if int(spec.get("element", -1)) == VoxelTypes.Element.FROST and grid.in_bounds(cell.x, cell.y, cell.z):
		if grid.elem_status[grid.idx(cell.x, cell.y, cell.z)] == VoxelTypes.ElemStatus.FROZEN:
			d_mult *= 1.5
	return Vector3(d_mult, c_mult, force_flag)


static func is_armored_target(grid: VoxelGrid, cell: Vector3i, boss_ctrl: BossControllerScript) -> bool:
	if boss_ctrl != null and boss_ctrl.is_active():
		return true
	if grid == null or not grid.in_bounds(cell.x, cell.y, cell.z):
		return false
	var mat_id: int = grid.materials[grid.idx(cell.x, cell.y, cell.z)]
	if mat_id == 0:
		return false
	var kind: int = VoxelPalettes.get_kind(mat_id)
	if (
		kind == VoxelTypes.BrickKind.ARMORED
		or kind == VoxelTypes.BrickKind.REINFORCED
		or kind == VoxelTypes.BrickKind.SHIELD_GEN
		or kind == VoxelTypes.BrickKind.LOCK_NODE
		or kind == VoxelTypes.BrickKind.TURRET
		or kind == VoxelTypes.BrickKind.MAGMA_SLAG
		or kind == VoxelTypes.BrickKind.REGEN
		or kind == VoxelTypes.BrickKind.SPEED_ARMOR
	):
		return true
	var mat: VoxelTypes.MaterialDef = VoxelPalettes.get_material(mat_id)
	return mat != null and (mat.hardness >= 3 or mat.audio_mat == VoxelTypes.AudioMaterial.METAL)


static func compute_prestige_hit_mods(
	ball: VoxelTypes.BallState,
	grid: VoxelGrid,
	best_cell: Vector3i,
	hit_pos: Vector3,
	boss_ctrl: BossControllerScript,
	prestige_combat: Vector4
) -> Vector2:
	var p_mult: float = 1.0
	if prestige_combat.x > 1.0 and is_armored_target(grid, best_cell, boss_ctrl):
		p_mult *= prestige_combat.x
	if prestige_combat.w > 1.0 and ball.element != VoxelTypes.Element.NONE:
		p_mult *= prestige_combat.w
	var is_crit: float = 0.0
	var crit_chance: float = prestige_combat.y
	if crit_chance > 0.0:
		var h: int = (
			(best_cell.x * 73856093)
			^ (best_cell.y * 19349663)
			^ (best_cell.z * 83492791)
			^ (ball.id * 2654435761)
			^ (int(roundf(hit_pos.x * 31.0)) * 12582917)
			^ (int(roundf(hit_pos.z * 31.0)) * 4256233)
		)
		var roll: float = float(h & 0xFFFF) / 65536.0
		if roll < crit_chance:
			is_crit = 1.0
			p_mult *= maxf(1.0, prestige_combat.z)
	return Vector2(p_mult, is_crit)


static func append_crater_and_unlock_events(
	dmg_res: Dictionary,
	ball: VoxelTypes.BallState,
	hit_pos: Vector3,
	events: Array[Dictionary]
) -> void:
	var unlocks_var: Variant = dmg_res.get("group_unlocks", [])
	if unlocks_var is Array:
		for gu_var: Variant in unlocks_var:
			if gu_var is Dictionary:
				events.append(gu_var as Dictionary)

	var crater_var: Variant = dmg_res.get("crater", null)
	if crater_var is Dictionary:
		var crater_dict: Dictionary = crater_var as Dictionary
		var cbs_var: Variant = crater_dict.get("core_breaks", [])
		if cbs_var is Array:
			for cb_var: Variant in cbs_var:
				if cb_var is Dictionary:
					var cb: Dictionary = cb_var as Dictionary
					events.append({
						"type": "brick_break",
						"pos": cb.get("pos", hit_pos),
						"mat_id": int(cb.get("mat_id", 0)),
						"color": cb.get("color", Color.MAGENTA),
						"kind": VoxelTypes.BrickKind.CORE,
						"audio_mat": VoxelTypes.AudioMaterial.CORE,
						"source": "ball",
						"score": 1000,
						"ball_id": ball.id,
						"dmg_mult": ball.dmg_mult,
						"core_cluster_destroyed": bool(cb.get("core_cluster_destroyed", true)),
						"remaining_cores": int(cb.get("remaining_cores", 0)),
					})
		var rtp_var: Variant = crater_dict.get("rocket_tank_positions", [])
		if rtp_var is Array:
			for rp_v: Variant in (rtp_var as Array):
				if rp_v is Vector3:
					events.append({
						"type": "rocket_tank_hit",
						"pos": rp_v,
						"mat_id": VoxelPalettes.MAT_ROCKET_TANK,
						"ball_id": ball.id,
					})
		var rot_var: Variant = crater_dict.get("rotor_positions", [])
		if rot_var is Array:
			for rop_v: Variant in (rot_var as Array):
				if rop_v is Vector3:
					events.append({
						"type": "rotor_hit",
						"pos": rop_v,
						"mat_id": VoxelPalettes.MAT_MACHINERY_ROTOR,
						"ball_id": ball.id,
					})


static func apply_voxel_hit_events(
	ball: VoxelTypes.BallState,
	grid: VoxelGrid,
	best_cell: Vector3i,
	hit_pos: Vector3,
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0,
	hit_normal: Vector3 = Vector3.ZERO,
	impact_vel: Vector3 = Vector3.ZERO,
	crater_radius_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	prestige_combat: Vector4 = Vector4(1.0, 0.0, 2.5, 1.0),
	econ: Variant = null
) -> Dictionary:
	var tier: int = clampi(ball.impact_tier, 0, 4)
	if ball.meteor and tier < 3:
		tier = 3
	var pre_mat: int = grid.get_mat(best_cell.x, best_cell.y, best_cell.z) if grid != null else 0
	var pen_tier: int = MaterialResistanceSystemScript.compute_penetration_tier(econ, ball)
	if econ != null and econ.has_legendary_effect("heavy_slow_penetration"):
		pen_tier = mini(3, pen_tier + 1)
	var mat_dmg_mult: float = MaterialResistanceSystemScript.get_damage_mult(pre_mat, pen_tier, ball.element, ball.evolution_id)
	var leg_acc_mult: float = EquipmentEffectSystemScript.compute_accountant_dmg_mult(econ)
	var evo_mods: Vector3 = get_evolution_impact_mods(ball, grid, best_cell)
	var boss_dmg_mult: float = boss_ctrl.get_damage_mult_for_hit(hit_pos) if (boss_ctrl != null and boss_ctrl.is_active()) else 1.0
	var p_mods: Vector2 = compute_prestige_hit_mods(ball, grid, best_cell, hit_pos, boss_ctrl, prestige_combat)
	var is_crit: bool = p_mods.y > 0.5
	var armor_pen: float = maxf(1.0, ball.armor_pen_mult) if (ball.armor_pen_mult > 1.0 and is_armored_target(grid, best_cell, boss_ctrl)) else 1.0
	var corridor_m: float = maxf(1.0, ball.corridor_dmg_mult)
	var eff_mult: float = ball.dmg_mult * corridor_m * armor_pen * evo_mods.x * boss_dmg_mult * p_mods.x * mat_dmg_mult * leg_acc_mult
	if overcharge_dmg_mult > 1.0 and (ball.overcharged or ball.element == VoxelTypes.Element.LIGHTNING):
		eff_mult *= overcharge_dmg_mult
	var starter := minf(1.0, crater_radius_mult)
	var is_fresh_chip: bool = (econ == null or int(econ.total_ascensions) == 0) and crater_radius_mult <= 1.05 and tier == 0 and not ball.meteor
	if is_fresh_chip and crater_radius_mult < 0.85:
		pen_tier = 0
	eff_mult *= starter
	var allow_force: bool = (ball.meteor or tier >= 3 or evo_mods.z > 0.5) and boss_dmg_mult >= 0.75 and starter >= 0.5
	var dmg: int = 99 if allow_force else maxi(1, int(roundf(eff_mult)))
	if is_fresh_chip and grid != null and pre_mat > 0:
		var pre_kind: int = VoxelPalettes.get_kind(pre_mat)
		var pre_grade: int = MaterialResistanceSystemScript.classify_material(pre_mat)
		if pre_kind == VoxelTypes.BrickKind.STANDARD and pre_grade <= MaterialResistanceSystemScript.Grade.CONCRETE:
			var cell_hp: int = grid.get_hp(best_cell.x, best_cell.y, best_cell.z)
			if cell_hp > 0 and cell_hp <= 6:
				dmg = maxi(dmg, cell_hp)
	var base_radius: float = BalanceConfigScript.get_crater_radius_for_tier(tier)
	var power_mult: float = BalanceConfigScript.get_crater_power_mult_for_tier(tier) * corridor_m * armor_pen * evo_mods.x * boss_dmg_mult * p_mods.x
	var eff_crater_mult: float = maxf(1.0, crater_radius_mult) * evo_mods.y
	var footprint := clampf(crater_radius_mult, 0.16, 1.0)
	if is_fresh_chip:
		footprint = minf(footprint, 0.72)
	base_radius *= footprint
	var crater_bonus: float = base_radius * (eff_crater_mult - 1.0) + maxf(0.0, ball.crater_bonus) * footprint
	var crater_power: float = (16.5 + float(maxi(1, dmg)) * 4.5) * power_mult * footprint
	var pen_vel: Vector3 = impact_inward_vel(impact_vel, ball.vel, hit_normal)
	var dmg_res: Dictionary = grid.apply_ball_impact(
		best_cell, hit_pos, dmg, allow_force, ball.element, ball.overcharged,
		hit_normal, pen_vel, base_radius, crater_power, crater_bonus
	)

	var broken: bool = bool(dmg_res.get("broken", false))
	var hit_kind: int = int(dmg_res.get("kind", VoxelTypes.BrickKind.STANDARD))
	var is_shielded: bool = bool(dmg_res.get("shielded", false))
	var mat_id: int = int(dmg_res.get("mat_id", 0))
	var extra_broken: int = maxi(0, int(dmg_res.get("extra_broken", 0)))

	if is_crit and not is_shielded and (broken or bool(dmg_res.get("hit", false))):
		events.append({
			"type": "crit_demolition",
			"pos": dmg_res.get("pos", hit_pos),
			"cell": best_cell,
			"mult": maxf(1.0, prestige_combat.z),
			"ball_id": ball.id,
		})

	if is_shielded:
		events.append({
			"type": "shield_deflect",
			"cell": best_cell,
			"pos": dmg_res.get("pos", hit_pos),
			"mat_id": mat_id,
			"ball_id": ball.id,
			"hit_source": ball.last_hit_source,
			"direct": true,
		})
	elif broken:
		var brk_ev: Dictionary = {
			"type": "brick_break",
			"cell": best_cell,
			"pos": dmg_res.get("pos", hit_pos),
			"mat_id": mat_id,
			"color": dmg_res.get("color", Color.WHITE),
			"kind": hit_kind,
			"score": dmg_res.get("score", 100),
			"audio_mat": dmg_res.get("audio_mat", VoxelTypes.AudioMaterial.STONE),
			"dominant_audio_mat": int(dmg_res.get("dominant_audio_mat", dmg_res.get("audio_mat", VoxelTypes.AudioMaterial.STONE))),
			"source": "ball",
			"hit_source": ball.last_hit_source,
			"direct": true,
			"ball_id": ball.id,
			"element": ball.element,
			"overcharged": ball.overcharged,
			"crit": is_crit,
			"impact_tier": tier,
			"evolution_id": ball.evolution_id,
			"dmg_mult": ball.dmg_mult,
			"worker_shot": ball.worker_shot,
			"extra_broken": extra_broken,
			"crater_cells": dmg_res.get("crater_cells", []),
			"core_cluster_destroyed": bool(dmg_res.get("core_cluster_destroyed", false)),
			"remaining_cores": int(dmg_res.get("remaining_cores", grid.remaining_cores)),
		}
		if dmg_res.has("rubble_positions"):
			brk_ev["rubble_positions"] = dmg_res["rubble_positions"]
			brk_ev["rubble_colors"] = dmg_res.get("rubble_colors", PackedColorArray())
		events.append(brk_ev)
	elif bool(dmg_res.get("hit", false)):
		var hit_ev: Dictionary = {
			"type": "brick_hit",
			"cell": best_cell,
			"pos": dmg_res.get("pos", hit_pos),
			"mat_id": mat_id,
			"kind": hit_kind,
			"hp_left": dmg_res.get("hp_left", 1),
			"audio_mat": dmg_res.get("audio_mat", VoxelTypes.AudioMaterial.STONE),
			"hit_source": ball.last_hit_source,
			"direct": true,
			"ball_id": ball.id,
			"element": ball.element,
			"overcharged": ball.overcharged,
			"crit": is_crit,
			"impact_tier": tier,
			"evolution_id": ball.evolution_id,
			"extra_broken": extra_broken,
			"dmg_mult": ball.dmg_mult,
		}
		if dmg_res.has("rubble_positions"):
			hit_ev["rubble_positions"] = dmg_res["rubble_positions"]
			hit_ev["rubble_colors"] = dmg_res.get("rubble_colors", PackedColorArray())
		events.append(hit_ev)

	if hit_kind == VoxelTypes.BrickKind.BUMPER:
		events.append({
			"type": "bumper_hit",
			"cell": best_cell,
			"pos": dmg_res.get("pos", hit_pos),
			"ball_id": ball.id,
		})

	append_crater_and_unlock_events(dmg_res, ball, hit_pos, events)
	if not is_shielded and (broken or bool(dmg_res.get("hit", false))):
		_shatter_nearby_windows(grid, best_cell, hit_pos, base_radius + crater_bonus, events)
		var eff_mat: int = mat_id if mat_id > 0 else pre_mat
		MaterialResistanceSystemScript.apply_post_impact_behaviors(
			grid, best_cell, hit_pos, pen_vel, eff_mat, broken, pen_tier, events
		)
		if broken and econ != null and econ.has_legendary_effect("wood_cascading_fracture") and MaterialResistanceSystemScript.classify_material(eff_mat) == MaterialResistanceSystemScript.Grade.WOOD:
			EquipmentEffectSystemScript.trigger_splinter_cascade(grid, best_cell, hit_pos, events)
	return dmg_res


static func _shatter_nearby_windows(
	grid: VoxelGrid,
	center_cell: Vector3i,
	hit_pos: Vector3,
	impact_radius_vox: float,
	events: Array[Dictionary]
) -> void:
	if grid == null:
		return
	var shock_r: float = maxf(3.0, impact_radius_vox * 1.45)
	var shock_r_sq: float = shock_r * shock_r
	var half_box: int = clampi(int(ceil(shock_r)), 6, 8)
	var x0: int = maxi(0, center_cell.x - half_box)
	var x1: int = mini(grid.width - 1, center_cell.x + half_box)
	var y0: int = maxi(1, center_cell.y - half_box)
	var y1: int = mini(grid.height - 1, center_cell.y + half_box)
	var z0: int = maxi(0, center_cell.z - half_box)
	var z1: int = mini(grid.depth - 1, center_cell.z + half_box)
	var w: int = grid.width
	var slice: int = grid._slice_stride
	var mats: PackedByteArray = grid.materials
	var flgs: PackedByteArray = grid.flags
	var gids: PackedByteArray = grid.group_id
	var glass_id: int = VoxelPalettes.MAT_GLASS
	var shield_mask: int = VoxelGrid.FLAG_SHIELDED

	var shattered_positions := PackedVector3Array()
	var sum_pos := Vector3.ZERO
	for nz: int in range(z0, z1 + 1):
		var dz: float = float(nz - center_cell.z)
		var dz2: float = dz * dz
		if dz2 > shock_r_sq:
			continue
		var z_off: int = nz * slice
		for ny: int in range(y0, y1 + 1):
			var dy: float = float(ny - center_cell.y)
			var dyz2: float = dz2 + dy * dy
			if dyz2 > shock_r_sq:
				continue
			var yz_off: int = z_off + ny * w
			for nx: int in range(x0, x1 + 1):
				var dx: float = float(nx - center_cell.x)
				if dyz2 + dx * dx > shock_r_sq:
					continue
				var ci: int = yz_off + nx
				if mats[ci] != glass_id or (flgs[ci] & shield_mask) != 0:
					continue
				grid._remove_cell_fast(ci, nx, ny, nz, glass_id, gids[ci])
				var wp: Vector3 = grid.cell_to_world_center(Vector3i(nx, ny, nz))
				shattered_positions.append(wp)
				sum_pos += wp
				if shattered_positions.size() >= 16:
					break
			if shattered_positions.size() >= 16:
				break
		if shattered_positions.size() >= 16:
			break

	if not shattered_positions.is_empty():
		var centroid: Vector3 = sum_pos / float(shattered_positions.size()) if shattered_positions.size() > 0 else hit_pos
		events.append({
			"type": "window_shatter",
			"pos": centroid,
			"positions": shattered_positions,
			"count": shattered_positions.size(),
		})


static func handle_split_gate_crossing(
	ball: VoxelTypes.BallState,
	gate_pos: Vector3,
	gate_id: int,
	split_gates: Array[VoxelTypes.SplitGateState],
	balls: Array[VoxelTypes.BallState],
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0
) -> void:
	var mult: int = 2
	for g: VoxelTypes.SplitGateState in split_gates:
		if g != null and g.active and g.id == gate_id:
			mult = maxi(2, g.mult)
			g.cooldown = 0.25
			break

	var want_clones: int = mult - 1
	var spawned: int = 0
	var base_dir: Vector3 = ball.vel.normalized()
	var spd: float = maxf(ball.speed, ball.vel.length())

	var player_gate_bonus: float = 2.0 if not ball.worker_shot else 1.0
	var grid_mult: float = maxf(1.0, overcharge_dmg_mult)
	ball.dmg_mult = minf(ball.dmg_mult * player_gate_bonus * grid_mult, 250.0)
	if grid_mult > 1.0:
		ball.overcharged = true

	for slot: VoxelTypes.BallState in balls:
		if spawned >= want_clones:
			break
		if slot.active:
			continue
		spawned += 1
		var sign_s: float = -1.0 if (spawned % 2) == 1 else 1.0
		var fan_deg: float = (8.0 + float((spawned - 1) / 2) * 5.5) * sign_s
		var c_dir: Vector3 = base_dir.rotated(Vector3.UP, deg_to_rad(fan_deg)).normalized()
		if c_dir.z > -0.26:
			c_dir = Vector3(c_dir.x, c_dir.y, -0.30).normalized()

		slot.active = true
		slot.is_split_echo = true
		slot.echo_life = 6.5
		slot.split_gen = maxi(1, ball.split_gen)
		slot.worker_shot = ball.worker_shot
		slot.last_hit_source = ball.last_hit_source
		slot.missed_by_player = false
		slot.reserved_for_player = false
		slot.pos = gate_pos + c_dir * 0.45
		slot.prev_pos = slot.pos
		slot.speed = spd
		slot.vel = enforce_speed_and_min_vz(c_dir * spd, spd)
		slot.radius = ball.radius
		slot.return_gravity = ball.return_gravity
		slot.dmg_mult = ball.dmg_mult
		slot.element = ball.element
		slot.elem_charges = mini(3, ball.elem_charges)
		slot.overcharged = ball.overcharged
		slot.pierce_charges = mini(1, ball.pierce_charges)
		slot.meteor = false
		slot.impact_tier = mini(2, ball.impact_tier)
		slot.evolution_id = ball.evolution_id
		slot.forecourt_bounces = 0

	if spawned < want_clones:
		var excess_ratio: float = float(mult) / float(1 + spawned)
		ball.dmg_mult = minf(ball.dmg_mult * excess_ratio, 250.0)

	events.append({
		"type": "split_gate",
		"pos": gate_pos,
		"mult": mult,
		"spawned": spawned,
		"ball_id": ball.id,
		"gate_id": gate_id,
		"player_shot": not ball.worker_shot,
	})


static func check_split_gate_crossing_gd(
	ball: VoxelTypes.BallState,
	disp: Vector3,
	split_gates: Array[VoxelTypes.SplitGateState],
	all_balls: Array[VoxelTypes.BallState],
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0
) -> void:
	if split_gates.is_empty() or ball.vel.z >= -0.5 or ball.split_gen != 0:
		return
	var pad := Vector3(ball.radius, ball.radius, ball.radius)
	for g: VoxelTypes.SplitGateState in split_gates:
		if g == null or not g.active:
			continue
		if segment_intersects_aabb(ball.pos, disp, g.pos - g.half_extents - pad, g.pos + g.half_extents + pad):
			ball.split_gen = 1
			handle_split_gate_crossing(ball, g.pos, g.id, split_gates, all_balls, events, overcharge_dmg_mult)
			return


static func apply_lightning_flyby_shock(
	ball: VoxelTypes.BallState,
	grid: VoxelGrid,
	cell: Vector3i,
	hit_pos: Vector3,
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	elem_dmg_mult: float = 1.0
) -> void:
	if not grid.in_bounds(cell.x, cell.y, cell.z) or not grid.is_solid(cell.x, cell.y, cell.z):
		return
	var evo_flyby_mult: float = 1.0
	if not ball.evolution_id.is_empty():
		var espec: Dictionary = ProjectileEvolutionScript.get_node(ball.evolution_id)
		if not espec.is_empty():
			evo_flyby_mult = maxf(1.0, float(espec.get("dmg_mult", 1.0)))
	var boss_mult: float = boss_ctrl.get_damage_mult_for_hit(hit_pos) if (boss_ctrl != null and boss_ctrl.is_active()) else 1.0
	var chip_dmg: int = maxi(
		1,
		int(roundf(float(BalanceConfigScript.LIGHTNING_FLYBY_DAMAGE) * maxf(1.0, ball.dmg_mult) * maxf(1.0, overcharge_dmg_mult) * evo_flyby_mult * boss_mult * maxf(1.0, elem_dmg_mult)))
	)
	var dmg_res: Dictionary = grid.damage_cell(cell, chip_dmg, false)
	var target_pos: Vector3 = dmg_res.get("pos", hit_pos)
	events.append({
		"type": "lightning_flyby",
		"from": ball.pos,
		"to": target_pos,
		"cell": cell,
		"mat_id": int(dmg_res.get("mat_id", 0)),
		"ball_id": ball.id,
		"intensity": clampf(ball.speed / 28.0, 0.5, 1.5),
		"hit_source": ball.last_hit_source,
	})
	if bool(dmg_res.get("broken", false)):
		events.append({
			"type": "brick_break",
			"cell": cell,
			"pos": target_pos,
			"mat_id": int(dmg_res.get("mat_id", 0)),
			"color": dmg_res.get("color", Color(0.75, 0.55, 1.0)),
			"kind": int(dmg_res.get("kind", VoxelTypes.BrickKind.STANDARD)),
			"score": int(dmg_res.get("score", 100)),
			"audio_mat": int(dmg_res.get("audio_mat", VoxelTypes.AudioMaterial.STONE)),
			"source": "ball",
			"hit_source": ball.last_hit_source,
			"direct": false,
			"flyby": true,
			"ball_id": ball.id,
			"element": BalanceConfigScript.ELEM_LIGHTNING,
			"overcharged": false,
			"dmg_mult": ball.dmg_mult,
			"worker_shot": ball.worker_shot,
		})
	elif bool(dmg_res.get("hit", false)):
		events.append({
			"type": "brick_hit",
			"cell": cell,
			"pos": target_pos,
			"mat_id": int(dmg_res.get("mat_id", 0)),
			"kind": int(dmg_res.get("kind", VoxelTypes.BrickKind.STANDARD)),
			"hp_left": int(dmg_res.get("hp_left", 1)),
			"audio_mat": int(dmg_res.get("audio_mat", VoxelTypes.AudioMaterial.STONE)),
			"hit_source": ball.last_hit_source,
			"direct": false,
			"flyby": true,
			"ball_id": ball.id,
			"element": BalanceConfigScript.ELEM_LIGHTNING,
		})
	var unlocks_var: Variant = dmg_res.get("group_unlocks", [])
	if unlocks_var is Array:
		for gu_var: Variant in unlocks_var:
			if gu_var is Dictionary:
				events.append(gu_var as Dictionary)


static func scan_lightning_flyby_gd(
	ball: VoxelTypes.BallState,
	grid: VoxelGrid,
	dt: float,
	events: Array[Dictionary],
	overcharge_dmg_mult: float = 1.0,
	boss_ctrl: BossControllerScript = null,
	elem_dmg_mult: float = 1.0
) -> void:
	if ball.flyby_cooldown > 0.0:
		ball.flyby_cooldown = maxf(0.0, ball.flyby_cooldown - dt)
	if ball.element != BalanceConfigScript.ELEM_LIGHTNING or ball.flyby_cooldown > 0.0 or grid == null:
		return
	var rad: float = BalanceConfigScript.LIGHTNING_FLYBY_RADIUS
	var vs: float = grid.voxel_size
	var inv_vs: float = 1.0 / vs
	var orig: Vector3 = grid.origin
	var min_x: int = maxi(0, int(floor((ball.pos.x - rad - orig.x) * inv_vs)))
	var max_x: int = mini(grid.width - 1, int(floor((ball.pos.x + rad - orig.x) * inv_vs)))
	var min_y: int = maxi(1, int(floor((ball.pos.y - rad - orig.y) * inv_vs)))
	var max_y: int = mini(grid.height - 1, int(floor((ball.pos.y + rad - orig.y) * inv_vs)))
	var min_z: int = maxi(0, int(floor((ball.pos.z - rad - orig.z) * inv_vs)))
	var max_z: int = mini(grid.depth - 1, int(floor((ball.pos.z + rad - orig.z) * inv_vs)))
	if min_x > max_x or min_y > max_y or min_z > max_z:
		return

	var mats: PackedByteArray = grid.materials
	var kinds: PackedByteArray = VoxelPalettes._mat_kind
	var gw: int = grid.width
	var stride_z: int = gw * grid.height
	var best_d_sq: float = rad * rad
	var found: bool = false
	var best_cell := Vector3i.ZERO
	var best_pos := Vector3.ZERO

	for cz: int in range(min_z, max_z + 1):
		var wz: float = orig.z + (float(cz) + 0.5) * vs
		var dz: float = wz - ball.pos.z
		var dz_sq: float = dz * dz
		var z_off: int = cz * stride_z
		for cy: int in range(min_y, max_y + 1):
			var wy: float = orig.y + (float(cy) + 0.5) * vs
			var dy: float = wy - ball.pos.y
			var dyz_sq: float = dz_sq + dy * dy
			if dyz_sq >= best_d_sq:
				continue
			var row_off: int = z_off + cy * gw
			for cx: int in range(min_x, max_x + 1):
				var mid: int = mats[row_off + cx]
				if mid == 0:
					continue
				var k: int = kinds[mid]
				if (
					k == VoxelTypes.BrickKind.INDESTRUCTIBLE
					or k == VoxelTypes.BrickKind.VAULT_GATE
					or k == VoxelTypes.BrickKind.BUMPER
					or k == VoxelTypes.BrickKind.SPEED_ARMOR
					or k == VoxelTypes.BrickKind.RESONANCE_CRYSTAL
				):
					continue
				var wx: float = orig.x + (float(cx) + 0.5) * vs
				var dx: float = wx - ball.pos.x
				var d_sq: float = dyz_sq + dx * dx
				if d_sq < best_d_sq:
					best_d_sq = d_sq
					best_cell = Vector3i(cx, cy, cz)
					best_pos = Vector3(wx, wy, wz)
					found = true

	if found:
		ball.flyby_cooldown = BalanceConfigScript.LIGHTNING_FLYBY_COOLDOWN
		apply_lightning_flyby_shock(ball, grid, best_cell, best_pos, events, overcharge_dmg_mult, boss_ctrl, elem_dmg_mult)


static func enforce_speed_and_min_vz(vel: Vector3, target_speed: float) -> Vector3:
	var speed: float = target_speed if target_speed > 0.0 else vel.length()
	if speed <= 1e-6:
		return Vector3.ZERO
	var v: Vector3 = vel
	var len_sq: float = v.length_squared()
	var target_sq: float = speed * speed
	if len_sq <= 1e-8:
		v = Vector3(0.0, 0.0, -speed)
	elif absf(len_sq - target_sq) > 1e-4 * target_sq:
		v = v * (speed / sqrt(len_sq))
	var min_vz: float = SIN_MIN_VZ_ANGLE * speed
	if absf(v.z) < min_vz:
		var new_vz: float = (-1.0 if v.z < 0.0 else 1.0) * min_vz
		var target_xy: float = sqrt(maxf(0.0, target_sq - new_vz * new_vz))
		var xy_len_sq: float = v.x * v.x + v.y * v.y
		if xy_len_sq > 1e-8:
			var xy_scale: float = target_xy / sqrt(xy_len_sq)
			v = Vector3(v.x * xy_scale, v.y * xy_scale, new_vz)
		else:
			v = Vector3(target_xy, 0.0, new_vz)
	return v


static func segment_intersects_aabb(start: Vector3, disp: Vector3, bmin: Vector3, bmax: Vector3) -> bool:
	var t_min: float = 0.0
	var t_max: float = 1.0
	for ax: int in range(3):
		var d: float = disp[ax]
		var s: float = start[ax]
		if absf(d) < 1e-8:
			if s < bmin[ax] or s > bmax[ax]:
				return false
		else:
			var inv_d: float = 1.0 / d
			var t1: float = (bmin[ax] - s) * inv_d
			var t2: float = (bmax[ax] - s) * inv_d
			if t1 > t2:
				var tmp: float = t1; t1 = t2; t2 = tmp
			if t1 > t_min: t_min = t1
			if t2 < t_max: t_max = t2
			if t_min > t_max:
				return false
	return t_max >= 0.0 and t_min <= 1.0
