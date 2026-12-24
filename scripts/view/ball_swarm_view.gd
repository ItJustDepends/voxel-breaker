class_name BallSwarmView
extends RefCounted

## Four base MultiMeshes plus one shared batch per active shell type for the 50-ball renderer and return-only 3D telegraph view.
## Attaches BallCoreMM, BallOutlineMM, BallShadowMM, BallTrailMM, PrimaryBallLight,
## ReturnLandingZone, FirstHopMarker, ReturnArcPips, and SecondaryReturnDotsMM directly onto
## parent_arena to preserve scene-tree node paths.

const Models := preload("res://scripts/view/projectile_models.gd")
const ProjectileEvolutionScript := preload("res://scripts/incremental/projectile_evolution.gd")
var _shell_batches: Array[MultiMesh] = []
var _shell_counts := PackedInt32Array()
var _hazard_meshes: Array[ArrayMesh] = []

const MAX_BALLS: int = VoxelTypes.MAX_SIM_BALLS
const MAX_ORBS: int = VoxelTypes.MAX_ORBS
const MAX_HAZARDS: int = VoxelTypes.MAX_HAZARDS
const MAX_CORE_BEACONS: int = 16
const BALL_TRAIL_LEN: int = 12
const RETURN_ARC_PIPS: int = 16
const MAX_SECONDARY_DOTS: int = 3
const ELEM_POISON: int = 4
const ELEM_VOID: int = 5
const COL_OUTLINE_DEFAULT := Color(0.03, 0.04, 0.07)
const COL_OUTLINE_POISON := Color(0.03, 0.16, 0.04)
const COL_OUTLINE_VOID := Color(0.62, 0.42, 1.0)

var _ball_core_mm: MultiMesh
var _ball_core_inst: MultiMeshInstance3D
var _ball_outline_mm: MultiMesh
var _ball_outline_inst: MultiMeshInstance3D
var _ball_shadow_mm: MultiMesh
var _ball_shadow_inst: MultiMeshInstance3D
var _primary_ball_light: OmniLight3D
var _ball_squash: PackedFloat32Array = PackedFloat32Array()

var _trail_mm: MultiMesh
var _trail_inst: MultiMeshInstance3D
var _trail_pos: PackedVector3Array = PackedVector3Array()
var _trail_heads: PackedInt32Array = PackedInt32Array()
var _trail_active_balls: PackedByteArray = PackedByteArray()

var _landing_root: Node3D
var _landing_outer: MeshInstance3D
var _landing_inner: MeshInstance3D
var _landing_outer_mat: StandardMaterial3D
var _landing_inner_mat: StandardMaterial3D
var _first_hop_marker: MeshInstance3D
var _last_landing_tier: int = -1
var _arc_pip_mm: MultiMesh
var _arc_pip_inst: MultiMeshInstance3D
var _secondary_dots_mm: MultiMesh
var _secondary_dots_inst: MultiMeshInstance3D

# Drifting Elemental Orbs (4 pooled), Turret Fireballs (6 pooled) & Core Beacons (2 draw calls)
var _orb_nodes: Array[MeshInstance3D] = []
var _orb_mats: Array[StandardMaterial3D] = []
var _orb_elem_cache: PackedInt32Array = PackedInt32Array()
var _hazard_nodes: Array[MeshInstance3D] = []
var _hazard_parried_cache: PackedInt32Array = PackedInt32Array()
var _core_halo_mm: MultiMesh
var _core_halo_inst: MultiMeshInstance3D
var _core_pillar_mm: MultiMesh
var _core_pillar_inst: MultiMeshInstance3D
var _called_shot_root: Node3D
var _called_shot_ring: MeshInstance3D
var _called_shot_mat: StandardMaterial3D
var _called_shot_spire_mat: StandardMaterial3D
var _called_shot_mode_cache: int = -1
var _trail_time: float = 0.0
var _cosmetic_trail_id: String = "default"
var _colorblind_mode: bool = false
var _cb_marker_mm: MultiMesh
var _cb_marker_inst: MultiMeshInstance3D


func setup(parent_arena: Node3D) -> void:
	_build_multiball_and_trail(parent_arena)
	_build_colorblind_markers(parent_arena)
	_build_return_telegraphs(parent_arena)
	_build_core_beacons(parent_arena)
	_build_called_shot_beacon(parent_arena)
	_build_orbs_and_hazards(parent_arena)


func set_cosmetic_trail(trail_id: String) -> void:
	match trail_id:
		"neon_plasma", "gold_bullion", "prismatic", "void_starlight":
			_cosmetic_trail_id = trail_id
		_:
			_cosmetic_trail_id = "default"


func set_colorblind_mode(enabled: bool) -> void:
	_colorblind_mode = enabled
	if not _colorblind_mode and _cb_marker_mm != null:
		_cb_marker_mm.visible_instance_count = 0


func reset() -> void:
	_last_landing_tier = -1
	_called_shot_mode_cache = -1
	for batch: MultiMesh in _shell_batches:
		batch.visible_instance_count = 0
	for node: MeshInstance3D in _hazard_nodes:
		node.visible = false
	_ball_squash.fill(0.0)
	_trail_heads.fill(0)
	_trail_active_balls.fill(0)
	_orb_elem_cache.fill(-1)
	_hazard_parried_cache.fill(-1)
	_ball_core_mm.visible_instance_count = 0
	_ball_outline_mm.visible_instance_count = 0
	_ball_shadow_mm.visible_instance_count = 0
	_trail_mm.visible_instance_count = 0
	_primary_ball_light.visible = false
	_landing_root.visible = false
	_first_hop_marker.visible = false
	_arc_pip_mm.visible_instance_count = 0
	_secondary_dots_mm.visible_instance_count = 0
	_core_halo_mm.visible_instance_count = 0
	_core_pillar_mm.visible_instance_count = 0
	if _called_shot_root != null:
		_called_shot_root.visible = false
	if _cb_marker_mm != null:
		_cb_marker_mm.visible_instance_count = 0


func bump_squash(ball_id: int, amount: float) -> void:
	var idx: int = clampi(ball_id, 0, MAX_BALLS - 1)
	_ball_squash[idx] = maxf(_ball_squash[idx], amount)


func update_balls_and_trails(sim: GameSim, dt: float) -> void:
	_trail_time += dt
	var balls_list: Array = sim.balls if not sim.balls.is_empty() else ([sim.ball] if sim.ball != null else [])
	var frac: float = clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
	var interp_ok: bool = (sim.phase == VoxelTypes.GamePhase.PLAYING and sim.hitstop_timer <= 0.0)
	var n_balls: int = mini(balls_list.size(), MAX_BALLS)

	var active_total: int = 0
	for i: int in range(n_balls):
		var b_chk: VoxelTypes.BallState = balls_list[i] as VoxelTypes.BallState
		if b_chk != null and (b_chk.active or (i == 0 and sim.phase == VoxelTypes.GamePhase.SERVE)):
			active_total += 1

	var trail_len_eff: int = 12 if active_total <= 5 else (8 if active_total <= 15 else (6 if active_total <= 30 else 4))
	var inv_trail: float = 1.0 / float(trail_len_eff)

	_shell_counts.fill(0)
	var core_write: int = 0
	var shadow_write: int = 0
	var trail_write: int = 0
	var cb_write: int = 0
	var primary_light_set: bool = false

	for b_idx: int in range(n_balls):
		var b: VoxelTypes.BallState = balls_list[b_idx] as VoxelTypes.BallState
		var show_ball: bool = (b != null) and (b.active or (b_idx == 0 and sim.phase == VoxelTypes.GamePhase.SERVE))
		if not show_ball:
			_trail_active_balls[b_idx] = 0
			continue

		var vis_pos: Vector3 = b.prev_pos.lerp(b.pos, frac) if (b.active and interp_ok) else b.pos
		_ball_squash[b_idx] = maxf(0.0, _ball_squash[b_idx] - dt * 6.8)

		var spd: float = b.vel.length()
		var evo_spec: Dictionary = ProjectileEvolutionScript.get_node(b.evolution_id) if not b.evolution_id.is_empty() else {}
		var has_evo: bool = not evo_spec.is_empty()
		var evo_scale: float = clampf(float(evo_spec.get("scale_mult", 1.0)), 0.85, 1.75) if has_evo else 1.0
		var evo_tier: int = int(evo_spec.get("tier", 0)) if has_evo else 0
		var ball_basis := Basis.IDENTITY
		var echo_sc: float = (0.84 if b.is_split_echo else 1.0) * evo_scale
		if spd > 1.0:
			var dir: Vector3 = b.vel / spd
			var up_ref: Vector3 = Vector3.UP if absf(dir.y) < 0.96 else Vector3.RIGHT
			var basis_align := Basis.looking_at(dir, up_ref)
			var stretch: float = clampf(1.0 + (spd - 18.0) * 0.011, 1.0, 1.30)
			var impact_sq: float = 1.0 - _ball_squash[b_idx] * 0.24
			var z_sc: float = stretch * impact_sq * echo_sc
			var xy_sc: float = (1.0 / sqrt(maxf(0.45, stretch * impact_sq))) * echo_sc
			ball_basis = basis_align * Basis.from_scale(Vector3(xy_sc, xy_sc, z_sc))
		elif echo_sc != 1.0:
			ball_basis = Basis.IDENTITY * echo_sc

		var b_col: Color = ball_accent_color(b.element, b.meteor)
		if b.is_split_echo and not b.meteor and b.element == VoxelTypes.Element.NONE:
			b_col = Color(0.76, 0.52, 1.0)
		var trail_accent: Color = b_col
		if has_evo:
			var evo_core: Color = evo_spec.get("core_color", b_col)
			b_col = b_col.lerp(evo_core, 0.55) if b.meteor else evo_core
			trail_accent = evo_spec.get("trail_color", b_col)
		var emit_pow: float = (4.2 if b.meteor else (3.4 if b.overcharged else (2.4 if b.is_split_echo else 2.8))) + float(evo_tier) * 0.35

		var is_poison_ball: bool = (b.element == ELEM_POISON and not b.meteor)
		var xform := Transform3D(ball_basis, vis_pos)
		var kind := Models.kind_for(b)
		# Roll about the flight axis without rotating the stretched trail or hitbox.
		var roll_speed := -2.6 if kind == Models.Kind.VOID else (4.6 if kind == Models.Kind.VOLT else 1.8)
		var roll := (_trail_time * roll_speed + float(b_idx)*0.73) if spd>1.0 else 0.0
		var shell := Transform3D(ball_basis * Basis(Vector3.BACK,roll),vis_pos)
		_shell_batches[kind].set_instance_transform(_shell_counts[kind], shell)
		_shell_counts[kind] += 1
		_ball_core_mm.set_instance_transform(core_write, xform)
		_ball_core_mm.set_instance_color(core_write, b_col)
		_ball_core_mm.set_instance_custom_data(core_write, Color(emit_pow, 0.0, 0.0, 0.0))
		_ball_outline_mm.set_instance_transform(core_write, xform)
		_ball_outline_mm.set_instance_color(core_write, COL_OUTLINE_POISON if is_poison_ball else (COL_OUTLINE_VOID if (b.element == ELEM_VOID and not b.meteor) else COL_OUTLINE_DEFAULT))
		core_write += 1

		if _colorblind_mode and b.element > 0 and cb_write < MAX_BALLS:
			var cb_rot: float = float(b.element) * (PI * 0.25) + _trail_time * (1.8 if b.element == ELEM_POISON else (-3.2 if b.element == ELEM_VOID else 0.0))
			var cb_sc := Vector3(1.15 if b.element == VoxelTypes.Element.FIRE else 0.92, 0.92 if b.element != VoxelTypes.Element.LIGHTNING else 1.45, 0.92)
			var cb_basis: Basis = Basis(Vector3.UP, cb_rot) * Basis(Vector3.RIGHT, PI * 0.5 if b.element == VoxelTypes.Element.FROST else 0.0) * Basis.from_scale(cb_sc)
			_cb_marker_mm.set_instance_transform(cb_write, Transform3D(cb_basis, vis_pos + Vector3(0.0, VoxelTypes.BALL_RADIUS * evo_scale + 0.34, 0.0)))
			_cb_marker_mm.set_instance_color(cb_write, _colorblind_accent(b.element))
			cb_write += 1

		if not primary_light_set and (b.reserved_for_player or b_idx == 0):
			primary_light_set = true
			_primary_ball_light.visible = true
			_primary_ball_light.position = vis_pos
			_primary_ball_light.light_color = b_col
			_primary_ball_light.light_energy = (2.4 if b.meteor else 1.6) + float(evo_tier) * 0.25

		if b.vel.z > 0.3 or active_total <= 10:
			var ground_y: float = sample_ground_y_safe(sim.grid, vis_pos.x, vis_pos.z, vis_pos.y + 0.5)
			var height_above: float = maxf(0.0, vis_pos.y - ground_y)
			var h_norm: float = clampf(height_above / 14.0, 0.0, 1.0)
			var sh_sc: float = lerpf(0.85, 1.75, h_norm) * echo_sc
			_ball_shadow_mm.set_instance_transform(shadow_write, Transform3D(Basis.IDENTITY.scaled(Vector3(sh_sc, 1.0, sh_sc)), Vector3(vis_pos.x, ground_y + 0.035, vis_pos.z)))
			_ball_shadow_mm.set_instance_color(shadow_write, Color(0.02, 0.02, 0.04, lerpf(0.72, 0.20, h_norm)))
			shadow_write += 1

		if b.active and spd > 0.5:
			trail_write = _append_ball_trail(b, b_idx, vis_pos, echo_sc, trail_accent, has_evo, evo_tier, trail_len_eff, inv_trail, trail_write)
		else:
			_trail_active_balls[b_idx] = 0

	if not primary_light_set:
		_primary_ball_light.visible = false
	for kind: int in range(_shell_batches.size()):
		_shell_batches[kind].visible_instance_count = _shell_counts[kind]
	_ball_core_mm.visible_instance_count = core_write
	_ball_outline_mm.visible_instance_count = core_write
	_ball_shadow_mm.visible_instance_count = shadow_write
	_trail_mm.visible_instance_count = trail_write
	if _cb_marker_mm != null:
		_cb_marker_mm.visible_instance_count = cb_write if _colorblind_mode else 0


func _append_ball_trail(
	b: VoxelTypes.BallState,
	b_idx: int,
	vis_pos: Vector3,
	ball_sc: float,
	trail_col: Color,
	has_evo: bool,
	evo_tier: int,
	trail_len_eff: int,
	inv_trail: float,
	trail_write: int
) -> int:
	var base_off: int = b_idx * BALL_TRAIL_LEN
	if _trail_active_balls[b_idx] == 0:
		_trail_active_balls[b_idx] = 1
		for k: int in range(BALL_TRAIL_LEN):
			_trail_pos[base_off + k] = vis_pos
		_trail_heads[b_idx] = 0
	var head: int = (_trail_heads[b_idx] + BALL_TRAIL_LEN - 1) % BALL_TRAIL_LEN
	_trail_heads[b_idx] = head
	_trail_pos[base_off + head] = vis_pos

	var sc_cap: float = (1.06 if b.meteor else 0.86) * ball_sc
	var is_poison: bool = (b.element == ELEM_POISON and not b.meteor)
	var is_void: bool = (b.element == ELEM_VOID and not b.meteor)
	for k: int in range(trail_len_eff):
		var r_idx: int = (head + k) % BALL_TRAIL_LEN
		var f: float = 1.0 - float(k) * inv_trail
		var sc: float = maxf(0.10, f * sc_cap)
		var t_pos: Vector3 = _trail_pos[base_off + r_idx]
		var t_col := Color(trail_col.r, trail_col.g, trail_col.b, f * (0.58 if has_evo else 0.48))
		if is_poison:
			var age_f: float = 1.0 - f
			var bub: float = sin(_trail_time * 14.0 + float(b_idx) * 2.1 + float(k) * 1.35)
			t_pos += Vector3(bub * 0.055 * age_f, age_f * 0.24 + absf(bub) * 0.05, 0.0)
			sc *= (0.86 + 0.30 * absf(bub))
			var p_base: Color = trail_col if has_evo else Color(0.36, 1.0, 0.42)
			t_col = Color(lerpf(p_base.r * 0.35, p_base.r, f), lerpf(p_base.g * 0.72, p_base.g, f), lerpf(p_base.b * 0.40, p_base.b, f), f * 0.58)
		elif is_void:
			var age_v: float = 1.0 - f
			var ang_v: float = _trail_time * 11.0 + float(b_idx) * 1.7 + float(k) * 0.9
			t_pos += Vector3(cos(ang_v), sin(ang_v), 0.0) * (0.16 * age_v)
			sc *= lerpf(1.0, 0.55, age_v)
			t_col = Color(lerpf(0.10, 0.74, f), lerpf(0.02, 0.46, f), lerpf(0.22, 1.0, f), f * 0.62)
		elif has_evo and evo_tier >= 2 and _cosmetic_trail_id == "default":
			var pulse: float = 0.5 + 0.5 * sin(_trail_time * 16.0 + float(k) * 1.15 + float(b_idx))
			sc *= (0.94 + float(evo_tier) * 0.08 * pulse)
		elif _cosmetic_trail_id != "default":
			var c_res: Array = _apply_cosmetic_trail(t_pos, sc, f, b_idx, k)
			t_pos = c_res[0]
			sc = float(c_res[1])
			t_col = c_res[2]
		_trail_mm.set_instance_transform(trail_write, Transform3D(Basis.IDENTITY * sc, t_pos))
		_trail_mm.set_instance_color(trail_write, t_col)
		trail_write += 1
	return trail_write


func update_return_telegraphs(sim: GameSim, time_elapsed: float) -> void:
	# Show 3D ground landing ring and 16-pip dotted arc only on active returns (vel.z > 0.5).
	var returning: bool = (
		sim.phase == VoxelTypes.GamePhase.PLAYING
		and sim.time_to_impact >= 0.0
		and sim.time_to_impact < 7.5
	)
	if not returning:
		if _landing_root.visible:
			_landing_root.visible = false
		if _first_hop_marker.visible:
			_first_hop_marker.visible = false
		if _arc_pip_mm.visible_instance_count != 0:
			_arc_pip_mm.visible_instance_count = 0
		if _secondary_dots_mm.visible_instance_count != 0:
			_secondary_dots_mm.visible_instance_count = 0
		return

	var land_pos: Vector3 = sim.landing_ground_pos
	var ground_y: float = sample_ground_y_safe(sim.grid, land_pos.x, land_pos.z, land_pos.y + 1.0)
	_landing_root.visible = true
	_landing_root.position = Vector3(land_pos.x, ground_y + 0.045, land_pos.z)

	var tti_norm: float = clampf(sim.time_to_impact / 0.95, 0.0, 1.0)
	var inner_sc: float = lerpf(0.55, 2.20, tti_norm)
	_landing_inner.scale = Vector3(inner_sc, 1.0, inner_sc)

	var tier: int = 2 if sim.sweet_spot_imminent else (1 if sim.time_to_impact < 0.30 else 0)
	if tier == 2:
		var p_sc: float = 1.0 + 0.09 * sin(time_elapsed * 38.0)
		_landing_outer.scale = Vector3(p_sc, 1.0, p_sc)
	elif _last_landing_tier == 2:
		_landing_outer.scale = Vector3.ONE

	if tier != _last_landing_tier:
		_last_landing_tier = tier
		if tier == 2:
			_landing_outer_mat.albedo_color = Color(1.0, 0.90, 0.16, 1.0)
			_landing_inner_mat.albedo_color = Color(1.0, 0.98, 0.45, 1.0)
		elif tier == 1:
			_landing_outer_mat.albedo_color = Color(1.0, 0.70, 0.18, 0.95)
			_landing_inner_mat.albedo_color = Color(1.0, 0.84, 0.36, 0.96)
		else:
			_landing_outer_mat.albedo_color = Color(0.18, 0.92, 1.0, 0.90)
			_landing_inner_mat.albedo_color = Color(0.45, 0.98, 1.0, 0.95)

	_first_hop_marker.visible = sim.has_first_hop
	if sim.has_first_hop:
		var hop_p: Vector3 = sim.first_hop_pos
		var hop_y: float = sample_ground_y_safe(sim.grid, hop_p.x, hop_p.z, hop_p.y + 1.0)
		_first_hop_marker.position = Vector3(hop_p.x, hop_y + 0.06, hop_p.z)

	var arc_pts: PackedVector3Array = sim.return_arc_points
	var pip_col: Color = _landing_inner_mat.albedo_color
	if not arc_pts.is_empty():
		var count: int = mini(arc_pts.size(), RETURN_ARC_PIPS)
		for i: int in range(count):
			var u: float = float(i + 1) / float(count + 1)
			var sc: float = lerpf(0.65, 1.15, u)
			_arc_pip_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY * sc, arc_pts[i]))
			_arc_pip_mm.set_instance_color(i, Color(pip_col.r, pip_col.g, pip_col.b, lerpf(0.32, 0.88, u)))
		_arc_pip_mm.visible_instance_count = count
	elif sim.ball != null and sim.ball.active:
		var start_p: Vector3 = sim.ball.pos
		var end_p: Vector3 = sim.projected_intercept_3d
		for i: int in range(RETURN_ARC_PIPS):
			var u: float = float(i + 1) / float(RETURN_ARC_PIPS + 1)
			var pt: Vector3 = start_p.lerp(end_p, u)
			var sc: float = lerpf(0.60, 1.10, u)
			_arc_pip_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY * sc, pt))
			_arc_pip_mm.set_instance_color(i, Color(pip_col.r, pip_col.g, pip_col.b, lerpf(0.28, 0.82, u)))
		_arc_pip_mm.visible_instance_count = RETURN_ARC_PIPS
	else:
		_arc_pip_mm.visible_instance_count = 0

	# Dim ground landing dots for up to 3 secondary unreserved returning balls.
	var sec_write: int = 0
	var p_z: float = sim.player.state.pos.z if (sim.player != null and sim.player.state != null) else 2.5
	for b_sec: VoxelTypes.BallState in sim.balls:
		if sec_write >= MAX_SECONDARY_DOTS:
			break
		if b_sec == null or not b_sec.active or b_sec.vel.z <= 1.0 or b_sec.reserved_for_player:
			continue
		if b_sec.pos.z >= p_z:
			continue
		var dt_est: float = clampf((p_z - b_sec.pos.z) / maxf(2.0, b_sec.vel.z), 0.05, 2.5)
		var est_x: float = b_sec.pos.x + b_sec.vel.x * dt_est
		var est_z: float = clampf(b_sec.pos.z + b_sec.vel.z * dt_est, VoxelTypes.FORECOURT_Z, p_z + 2.0)
		if Vector2(est_x - land_pos.x, est_z - land_pos.z).length_squared() < 2.25:
			continue
		var gy: float = sample_ground_y_safe(sim.grid, est_x, est_z, 4.0)
		_secondary_dots_mm.set_instance_transform(sec_write, Transform3D(Basis.IDENTITY, Vector3(est_x, gy + 0.04, est_z)))
		_secondary_dots_mm.set_instance_color(sec_write, Color(0.28, 0.88, 1.0, 0.34))
		sec_write += 1
	_secondary_dots_mm.visible_instance_count = sec_write


func _build_multiball_and_trail(parent_arena: Node3D) -> void:
	_ball_squash.resize(MAX_BALLS)
	_ball_squash.fill(0.0)

	var big_aabb := AABB(Vector3(-28.0, -2.0, -68.0), Vector3(56.0, 38.0, 86.0))
	var shell_mat := StandardMaterial3D.new()
	shell_mat.vertex_color_use_as_albedo = true
	shell_mat.vertex_color_is_srgb = true
	shell_mat.roughness = 0.48
	shell_mat.emission_enabled = true
	shell_mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	shell_mat.emission = Color.WHITE
	shell_mat.emission_energy_multiplier = 0.55
	_shell_counts.resize(Models.Kind.MINE)
	for kind: int in range(Models.LABELS.size()):
		var model := Models.build(kind, shell_mat)
		if kind >= Models.Kind.MINE:
			_hazard_meshes.append(model)
			continue
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = model
		batch.instance_count = MAX_BALLS
		batch.visible_instance_count = 0
		var inst := MultiMeshInstance3D.new()
		inst.name = "BallShell" + Models.LABELS[kind]
		inst.multimesh = batch
		inst.custom_aabb = big_aabb
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent_arena.add_child(inst)
		_shell_batches.append(batch)

	# 1. BallCoreMM (50 instanced HDR balls with per-ball color and emissive strength)
	var core_sphere := SphereMesh.new()
	core_sphere.radius = VoxelTypes.BALL_RADIUS * 0.74
	core_sphere.height = core_sphere.radius * 2.0
	core_sphere.radial_segments = 14
	core_sphere.rings = 8

	var core_shader := Shader.new()
	core_shader.code = """shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;
varying flat vec3 v_col;
varying flat float v_emit;
void vertex() {
	v_col = COLOR.rgb;
	v_emit = INSTANCE_CUSTOM.r;
}
void fragment() {
	ALBEDO = mix(vec3(1.0), v_col, 0.25);
	ROUGHNESS = 0.14;
	METALLIC = 0.08;
	EMISSION = v_col * v_emit;
}
"""
	var core_mat := ShaderMaterial.new()
	core_mat.shader = core_shader
	core_sphere.material = core_mat

	_ball_core_mm = MultiMesh.new()
	_ball_core_mm.transform_format = MultiMesh.TRANSFORM_3D
	_ball_core_mm.use_colors = true
	_ball_core_mm.use_custom_data = true
	_ball_core_mm.mesh = core_sphere
	_ball_core_mm.instance_count = MAX_BALLS
	_ball_core_mm.visible_instance_count = 0

	_ball_core_inst = MultiMeshInstance3D.new()
	_ball_core_inst.name = "BallCoreMM"
	_ball_core_inst.multimesh = _ball_core_mm
	_ball_core_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ball_core_inst.custom_aabb = big_aabb
	parent_arena.add_child(_ball_core_inst)

	_build_ball_outline_shadow_and_trail(parent_arena, big_aabb)


func _build_ball_outline_shadow_and_trail(parent_arena: Node3D, big_aabb: AABB) -> void:
	# 2. BallOutlineMM (50 instanced inverted hulls behind the cutouts; obsidian default, dark acid for Poison)
	var outline_sphere := SphereMesh.new()
	outline_sphere.radius = VoxelTypes.BALL_RADIUS * 0.81
	outline_sphere.height = outline_sphere.radius * 2.0
	outline_sphere.radial_segments = 12
	outline_sphere.rings = 8
	var outline_mat := StandardMaterial3D.new()
	outline_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	outline_mat.vertex_color_use_as_albedo = true
	outline_mat.albedo_color = Color.WHITE
	outline_sphere.material = outline_mat

	_ball_outline_mm = MultiMesh.new()
	_ball_outline_mm.transform_format = MultiMesh.TRANSFORM_3D
	_ball_outline_mm.use_colors = true
	_ball_outline_mm.mesh = outline_sphere
	_ball_outline_mm.instance_count = MAX_BALLS
	_ball_outline_mm.visible_instance_count = 0

	_ball_outline_inst = MultiMeshInstance3D.new()
	_ball_outline_inst.name = "BallOutlineMM"
	_ball_outline_inst.multimesh = _ball_outline_mm
	_ball_outline_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ball_outline_inst.custom_aabb = big_aabb
	parent_arena.add_child(_ball_outline_inst)

	# 3. BallShadowMM (50 instanced ground drop-shadow discs for returning balls)
	var shadow_disc := CylinderMesh.new()
	shadow_disc.top_radius = VoxelTypes.BALL_RADIUS * 1.38
	shadow_disc.bottom_radius = VoxelTypes.BALL_RADIUS * 1.38
	shadow_disc.height = 0.018
	shadow_disc.radial_segments = 12
	var sh_mat := StandardMaterial3D.new()
	sh_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sh_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sh_mat.vertex_color_use_as_albedo = true
	sh_mat.albedo_color = Color.WHITE
	shadow_disc.material = sh_mat

	_ball_shadow_mm = MultiMesh.new()
	_ball_shadow_mm.transform_format = MultiMesh.TRANSFORM_3D
	_ball_shadow_mm.use_colors = true
	_ball_shadow_mm.mesh = shadow_disc
	_ball_shadow_mm.instance_count = MAX_BALLS
	_ball_shadow_mm.visible_instance_count = 0

	_ball_shadow_inst = MultiMeshInstance3D.new()
	_ball_shadow_inst.name = "BallShadowMM"
	_ball_shadow_inst.multimesh = _ball_shadow_mm
	_ball_shadow_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ball_shadow_inst.custom_aabb = big_aabb
	parent_arena.add_child(_ball_shadow_inst)

	# Single dynamic OmniLight3D tracking ONLY the primary player-targeted ball
	_primary_ball_light = OmniLight3D.new()
	_primary_ball_light.name = "PrimaryBallLight"
	_primary_ball_light.light_color = Color(0.42, 0.94, 1.0)
	_primary_ball_light.light_energy = 1.65
	_primary_ball_light.omni_range = 8.5
	_primary_ball_light.shadow_enabled = false
	_primary_ball_light.visible = false
	parent_arena.add_child(_primary_ball_light)

	# 4. BallTrailMM (Shared voxelized cube trail across up to 50 balls, dynamically scales 12 -> 4)
	var trail_box := BoxMesh.new()
	trail_box.size = Vector3.ONE * (VoxelTypes.BALL_RADIUS * 1.15)
	var trail_mat := StandardMaterial3D.new()
	trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	trail_mat.vertex_color_use_as_albedo = true
	trail_mat.albedo_color = Color.WHITE
	trail_box.material = trail_mat

	_trail_mm = MultiMesh.new()
	_trail_mm.transform_format = MultiMesh.TRANSFORM_3D
	_trail_mm.use_colors = true
	_trail_mm.mesh = trail_box
	_trail_mm.instance_count = MAX_BALLS * BALL_TRAIL_LEN
	_trail_mm.visible_instance_count = 0

	_trail_inst = MultiMeshInstance3D.new()
	_trail_inst.name = "BallTrailMM"
	_trail_inst.multimesh = _trail_mm
	_trail_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail_inst.custom_aabb = big_aabb
	parent_arena.add_child(_trail_inst)

	_trail_pos.resize(MAX_BALLS * BALL_TRAIL_LEN)
	_trail_pos.fill(Vector3(0.0, 2.0, -4.0))
	_trail_heads.resize(MAX_BALLS)
	_trail_heads.fill(0)
	_trail_active_balls.resize(MAX_BALLS)
	_trail_active_balls.fill(0)


func _build_colorblind_markers(parent_arena: Node3D) -> void:
	var marker_torus := TorusMesh.new()
	marker_torus.inner_radius = 0.14
	marker_torus.outer_radius = 0.24
	marker_torus.rings = 4
	marker_torus.ring_segments = 4
	var cb_mat := StandardMaterial3D.new()
	cb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cb_mat.vertex_color_use_as_albedo = true
	cb_mat.albedo_color = Color.WHITE
	marker_torus.material = cb_mat

	_cb_marker_mm = MultiMesh.new()
	_cb_marker_mm.transform_format = MultiMesh.TRANSFORM_3D
	_cb_marker_mm.use_colors = true
	_cb_marker_mm.mesh = marker_torus
	_cb_marker_mm.instance_count = MAX_BALLS
	_cb_marker_mm.visible_instance_count = 0

	_cb_marker_inst = MultiMeshInstance3D.new()
	_cb_marker_inst.name = "ColorblindMarkerMM"
	_cb_marker_inst.multimesh = _cb_marker_mm
	_cb_marker_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cb_marker_inst.custom_aabb = AABB(Vector3(-28.0, -2.0, -68.0), Vector3(56.0, 38.0, 86.0))
	parent_arena.add_child(_cb_marker_inst)


func _apply_cosmetic_trail(t_pos: Vector3, sc: float, f: float, b_idx: int, k: int) -> Array:
	var phase: float = _trail_time * 9.0 + float(b_idx) * 1.7 + float(k) * 0.65
	match _cosmetic_trail_id:
		"neon_plasma":
			var c: Color = Color(0.18, 0.96, 1.0).lerp(Color(1.0, 0.20, 0.92), 1.0 - f)
			return [t_pos, sc * (1.0 + 0.14 * sin(phase)), Color(c.r, c.g, c.b, f * 0.58)]
		"gold_bullion":
			var glint: float = 0.5 + 0.5 * sin(phase * 1.6)
			var c: Color = Color(1.0, 0.80, 0.16).lerp(Color(1.0, 0.98, 0.62), glint)
			return [t_pos + Vector3(0.0, (1.0 - f) * 0.08, 0.0), sc * (0.94 + 0.24 * glint), Color(c.r, c.g, c.b, f * 0.60)]
		"prismatic":
			var hue: float = fposmod(_trail_time * 0.65 + float(k) * 0.085 + float(b_idx) * 0.07, 1.0)
			var c: Color = Color.from_hsv(hue, 0.88, 1.0)
			return [t_pos, sc * 1.08, Color(c.r, c.g, c.b, f * 0.58)]
		"void_starlight":
			var tw: float = 0.5 + 0.5 * sin(phase * 2.1)
			var c: Color = Color(0.32, 0.12, 0.72).lerp(Color(0.86, 0.92, 1.0), tw * f)
			var drift := Vector3(cos(phase) * 0.05 * (1.0 - f), sin(phase) * 0.05 * (1.0 - f), 0.0)
			return [t_pos + drift, sc * (0.82 + 0.36 * tw), Color(c.r, c.g, c.b, f * 0.60)]
		_:
			return [t_pos, sc, Color(0.32, 0.96, 1.0, f * 0.48)]


static func _colorblind_accent(elem: int) -> Color:
	# Okabe-Ito high-contrast palette for distinct element identification
	match elem:
		VoxelTypes.Element.FIRE:
			return Color(0.90, 0.62, 0.00) # Orange
		VoxelTypes.Element.FROST:
			return Color(0.35, 0.70, 0.90) # Sky Blue
		VoxelTypes.Element.LIGHTNING:
			return Color(0.95, 0.90, 0.25) # Yellow
		ELEM_POISON:
			return Color(0.80, 0.47, 0.65) # Reddish-Purple high-contrast marker
		ELEM_VOID:
			return Color(0.00, 0.45, 0.70) # Okabe-Ito Blue
		_:
			return Color(1.0, 1.0, 1.0)


func _build_return_telegraphs(parent_arena: Node3D) -> void:
	_landing_root = Node3D.new()
	_landing_root.name = "ReturnLandingZone"
	_landing_root.visible = false
	parent_arena.add_child(_landing_root)

	var backing_ring := TorusMesh.new()
	backing_ring.inner_radius = 1.98
	backing_ring.outer_radius = 2.38
	backing_ring.rings = 8
	backing_ring.ring_segments = 4
	var backing_mat := StandardMaterial3D.new()
	backing_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	backing_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	backing_mat.albedo_color = Color(0.04, 0.05, 0.07, 0.72)
	var backing_mi := MeshInstance3D.new()
	backing_mi.mesh = backing_ring
	backing_mi.material_override = backing_mat
	backing_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_landing_root.add_child(backing_mi)

	var outer_ring := TorusMesh.new()
	outer_ring.inner_radius = 2.08
	outer_ring.outer_radius = 2.28
	outer_ring.rings = 8
	outer_ring.ring_segments = 4
	_landing_outer_mat = StandardMaterial3D.new()
	_landing_outer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_landing_outer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_landing_outer_mat.albedo_color = Color(0.18, 0.92, 1.0, 0.92)
	_landing_outer = MeshInstance3D.new()
	_landing_outer.mesh = outer_ring
	_landing_outer.material_override = _landing_outer_mat
	_landing_outer.position = Vector3(0.0, 0.02, 0.0)
	_landing_outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_landing_root.add_child(_landing_outer)

	var inner_ring := TorusMesh.new()
	inner_ring.inner_radius = 0.86
	inner_ring.outer_radius = 1.02
	inner_ring.rings = 8
	inner_ring.ring_segments = 4
	_landing_inner_mat = StandardMaterial3D.new()
	_landing_inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_landing_inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_landing_inner_mat.albedo_color = Color(0.32, 0.98, 1.0, 0.96)
	_landing_inner = MeshInstance3D.new()
	_landing_inner.mesh = inner_ring
	_landing_inner.material_override = _landing_inner_mat
	_landing_inner.position = Vector3(0.0, 0.035, 0.0)
	_landing_inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_landing_root.add_child(_landing_inner)

	var hop_mesh := BoxMesh.new()
	hop_mesh.size = Vector3(0.42, 0.08, 0.42)
	var hop_mat := StandardMaterial3D.new()
	hop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hop_mat.albedo_color = Color(1.0, 0.92, 0.32)
	_first_hop_marker = MeshInstance3D.new()
	_first_hop_marker.name = "FirstHopMarker"
	_first_hop_marker.mesh = hop_mesh
	_first_hop_marker.material_override = hop_mat
	_first_hop_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_first_hop_marker.visible = false
	parent_arena.add_child(_first_hop_marker)

	var pip_box := BoxMesh.new()
	pip_box.size = Vector3(0.20, 0.20, 0.20)
	var pip_mat := StandardMaterial3D.new()
	pip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pip_mat.vertex_color_use_as_albedo = true
	pip_mat.albedo_color = Color.WHITE
	pip_box.material = pip_mat

	_arc_pip_mm = MultiMesh.new()
	_arc_pip_mm.transform_format = MultiMesh.TRANSFORM_3D
	_arc_pip_mm.use_colors = true
	_arc_pip_mm.mesh = pip_box
	_arc_pip_mm.instance_count = RETURN_ARC_PIPS
	_arc_pip_mm.visible_instance_count = 0

	_arc_pip_inst = MultiMeshInstance3D.new()
	_arc_pip_inst.name = "ReturnArcPips"
	_arc_pip_inst.multimesh = _arc_pip_mm
	_arc_pip_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arc_pip_inst.custom_aabb = AABB(Vector3(-28.0, -1.0, -68.0), Vector3(56.0, 26.0, 86.0))
	parent_arena.add_child(_arc_pip_inst)

	var sec_ring := TorusMesh.new()
	sec_ring.inner_radius = 0.65
	sec_ring.outer_radius = 0.88
	sec_ring.rings = 8
	sec_ring.ring_segments = 4
	var sec_mat := StandardMaterial3D.new()
	sec_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sec_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sec_mat.vertex_color_use_as_albedo = true
	sec_mat.albedo_color = Color.WHITE
	sec_ring.material = sec_mat

	_secondary_dots_mm = MultiMesh.new()
	_secondary_dots_mm.transform_format = MultiMesh.TRANSFORM_3D
	_secondary_dots_mm.use_colors = true
	_secondary_dots_mm.mesh = sec_ring
	_secondary_dots_mm.instance_count = MAX_SECONDARY_DOTS
	_secondary_dots_mm.visible_instance_count = 0

	_secondary_dots_inst = MultiMeshInstance3D.new()
	_secondary_dots_inst.name = "SecondaryReturnDotsMM"
	_secondary_dots_inst.multimesh = _secondary_dots_mm
	_secondary_dots_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_secondary_dots_inst.custom_aabb = AABB(Vector3(-28.0, -1.0, -68.0), Vector3(56.0, 26.0, 86.0))
	parent_arena.add_child(_secondary_dots_inst)


func _build_core_beacons(parent_arena: Node3D) -> void:
	var halo_mesh := TorusMesh.new()
	halo_mesh.inner_radius = 0.44
	halo_mesh.outer_radius = 0.56
	halo_mesh.rings = 4
	halo_mesh.ring_segments = 4

	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo_mat.no_depth_test = true
	halo_mat.vertex_color_use_as_albedo = true
	halo_mat.albedo_color = Color.WHITE
	halo_mesh.material = halo_mat

	_core_halo_mm = MultiMesh.new()
	_core_halo_mm.transform_format = MultiMesh.TRANSFORM_3D
	_core_halo_mm.use_colors = true
	_core_halo_mm.mesh = halo_mesh
	_core_halo_mm.instance_count = MAX_CORE_BEACONS
	_core_halo_mm.visible_instance_count = 0

	_core_halo_inst = MultiMeshInstance3D.new()
	_core_halo_inst.name = "CoreBeaconBrackets"
	_core_halo_inst.multimesh = _core_halo_mm
	_core_halo_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_core_halo_inst.custom_aabb = AABB(Vector3(-28.0, -1.0, -68.0), Vector3(56.0, 28.0, 86.0))
	parent_arena.add_child(_core_halo_inst)

	var pillar_mesh := BoxMesh.new()
	pillar_mesh.size = Vector3(0.15, 1.0, 0.15)
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pillar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pillar_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pillar_mat.vertex_color_use_as_albedo = true
	pillar_mat.albedo_color = Color.WHITE
	pillar_mesh.material = pillar_mat

	_core_pillar_mm = MultiMesh.new()
	_core_pillar_mm.transform_format = MultiMesh.TRANSFORM_3D
	_core_pillar_mm.use_colors = true
	_core_pillar_mm.mesh = pillar_mesh
	_core_pillar_mm.instance_count = MAX_CORE_BEACONS
	_core_pillar_mm.visible_instance_count = 0

	_core_pillar_inst = MultiMeshInstance3D.new()
	_core_pillar_inst.name = "CoreBeaconPillars"
	_core_pillar_inst.multimesh = _core_pillar_mm
	_core_pillar_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_core_pillar_inst.custom_aabb = AABB(Vector3(-28.0, -1.0, -68.0), Vector3(56.0, 32.0, 86.0))
	parent_arena.add_child(_core_pillar_inst)


func _build_called_shot_beacon(parent_arena: Node3D) -> void:
	_called_shot_root = Node3D.new()
	_called_shot_root.name = "CalledShotBeacon"
	_called_shot_root.visible = false
	parent_arena.add_child(_called_shot_root)

	_called_shot_mat = StandardMaterial3D.new()
	_called_shot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_called_shot_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_called_shot_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_called_shot_mat.no_depth_test = true
	_called_shot_mat.albedo_color = Color(1.0, 0.86, 0.18, 0.90)

	_called_shot_spire_mat = StandardMaterial3D.new()
	_called_shot_spire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_called_shot_spire_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_called_shot_spire_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_called_shot_spire_mat.albedo_color = Color(1.0, 0.86, 0.18, 0.34)

	# 4 corner L-brackets framing the called-shot structural voxel facing +Z
	var h_bar := BoxMesh.new()
	h_bar.size = Vector3(0.32, 0.08, 0.08)
	var v_bar := BoxMesh.new()
	v_bar.size = Vector3(0.08, 0.32, 0.08)
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var hb := MeshInstance3D.new()
			hb.mesh = h_bar
			hb.material_override = _called_shot_mat
			hb.position = Vector3(sx * 0.42, sy * 0.54, 0.32)
			hb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_called_shot_root.add_child(hb)

			var vb := MeshInstance3D.new()
			vb.mesh = v_bar
			vb.material_override = _called_shot_mat
			vb.position = Vector3(sx * 0.54, sy * 0.42, 0.32)
			vb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_called_shot_root.add_child(vb)

	# Inner rotating diamond reticle
	var ring := TorusMesh.new()
	ring.inner_radius = 0.34
	ring.outer_radius = 0.42
	ring.rings = 4
	ring.ring_segments = 4
	_called_shot_ring = MeshInstance3D.new()
	_called_shot_ring.mesh = ring
	_called_shot_ring.material_override = _called_shot_mat
	_called_shot_ring.position = Vector3(0.0, 0.0, 0.34)
	_called_shot_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_called_shot_root.add_child(_called_shot_ring)

	# Thin vertical locator spire above target
	var spire_box := BoxMesh.new()
	spire_box.size = Vector3(0.11, 2.2, 0.11)
	var spire := MeshInstance3D.new()
	spire.mesh = spire_box
	spire.material_override = _called_shot_spire_mat
	spire.position = Vector3(0.0, 1.55, 0.0)
	spire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_called_shot_root.add_child(spire)


func update_called_shot_beacon(grid: VoxelGrid, contract_snap: Dictionary, time_elapsed: float) -> void:
	if _called_shot_root == null:
		return
	if grid == null or contract_snap.is_empty() or not grid.is_called_shot_target_intact():
		if _called_shot_root.visible:
			_called_shot_root.visible = false
		return

	var status: String = str(contract_snap.get("status", "none"))
	var mode: int = 0 # 0 = hidden, 1 = offered, 2 = accepted
	if status == "accepted" and str(contract_snap.get("active_contract_id", "")) == "called_shot":
		mode = 2
	elif status == "offered":
		var offers_var: Variant = contract_snap.get("offers", [])
		if offers_var is Array:
			for off_v: Variant in (offers_var as Array):
				if off_v is Dictionary and str((off_v as Dictionary).get("id", "")) == "called_shot":
					mode = 1
					break

	if mode == 0:
		if _called_shot_root.visible:
			_called_shot_root.visible = false
		return

	var target_info: Dictionary = grid.get_called_shot_target()
	if not bool(target_info.get("active", false)):
		_called_shot_root.visible = false
		return

	_called_shot_root.visible = true
	_called_shot_root.position = target_info.get("world_pos", Vector3.ZERO)
	var pulse: float = 0.5 + 0.5 * sin(time_elapsed * (7.2 if mode == 2 else 4.8))
	var sc: float = lerpf(0.94, 1.18, pulse)
	_called_shot_root.scale = Vector3.ONE * sc
	_called_shot_ring.rotation = Vector3(PI * 0.5, 0.0, time_elapsed * (2.6 if mode == 2 else 1.4))

	if mode != _called_shot_mode_cache:
		_called_shot_mode_cache = mode
		if mode == 2:
			_called_shot_mat.albedo_color = Color(0.24, 0.98, 1.0, 0.95)
			_called_shot_spire_mat.albedo_color = Color(0.24, 0.98, 1.0, 0.36)
		else:
			_called_shot_mat.albedo_color = Color(1.0, 0.86, 0.18, 0.88)
			_called_shot_spire_mat.albedo_color = Color(1.0, 0.86, 0.18, 0.28)


func _build_orbs_and_hazards(parent_arena: Node3D) -> void:
	_orb_elem_cache.resize(MAX_ORBS)
	_orb_elem_cache.fill(-1)

	var orb_box := BoxMesh.new()
	orb_box.size = Vector3(0.46, 0.46, 0.46)
	var orb_outline := BoxMesh.new()
	orb_outline.size = Vector3(0.54, 0.54, 0.54)
	var dark_hull := StandardMaterial3D.new()
	dark_hull.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark_hull.cull_mode = BaseMaterial3D.CULL_FRONT
	dark_hull.albedo_color = Color(0.04, 0.04, 0.06)

	for i: int in range(MAX_ORBS):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.5, 0.15)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.5, 0.15)
		mat.emission_energy_multiplier = 3.0
		mat.roughness = 0.12

		var mi := MeshInstance3D.new()
		mi.name = "ElementalOrb_%d" % i
		mi.mesh = orb_box
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false

		var out := MeshInstance3D.new()
		out.mesh = orb_outline
		out.material_override = dark_hull
		out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_child(out)

		parent_arena.add_child(mi)
		_orb_nodes.append(mi)
		_orb_mats.append(mat)

	_hazard_parried_cache.resize(MAX_HAZARDS)
	_hazard_parried_cache.fill(-1)

	for i: int in range(MAX_HAZARDS):
		var mi := MeshInstance3D.new()
		mi.name = "TurretHazard_%d" % i
		mi.mesh = _hazard_meshes[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		parent_arena.add_child(mi)
		_hazard_nodes.append(mi)


func update_core_beacons(sim: GameSim, time_elapsed: float) -> void:
	if sim.grid == null or sim.grid.remaining_cores <= 0:
		if _core_halo_mm.visible_instance_count != 0:
			_core_halo_mm.visible_instance_count = 0
			_core_pillar_mm.visible_instance_count = 0
		return

	var cores: Array[Vector3] = sim.grid.get_core_world_positions()
	var count: int = mini(cores.size(), MAX_CORE_BEACONS)
	if count <= 0:
		_core_halo_mm.visible_instance_count = 0
		_core_pillar_mm.visible_instance_count = 0
		return

	var base_rot := Basis(Vector3.RIGHT, PI * 0.5)
	for i: int in range(count):
		var cp: Vector3 = cores[i]
		var phase: float = time_elapsed * 4.6 + float(i) * 1.15
		var pulse: float = 0.5 + 0.5 * sin(phase)
		var halo_sc: float = lerpf(0.90, 1.32, pulse)
		var spin_basis: Basis = Basis(Vector3.BACK, time_elapsed * 1.6 + float(i) * 0.8) * base_rot * halo_sc

		var is_alt: bool = (i & 1) == 1
		var h_col: Color = (
			Color(0.24, 0.96, 1.0, lerpf(0.32, 0.52, pulse))
			if is_alt
			else Color(1.0, 0.24, 0.88, lerpf(0.34, 0.55, pulse))
		)
		_core_halo_mm.set_instance_transform(i, Transform3D(spin_basis, cp))
		_core_halo_mm.set_instance_color(i, h_col)

		var pillar_h: float = lerpf(2.0, 3.0, pulse)
		var p_basis: Basis = Basis.IDENTITY.scaled(Vector3(1.0, pillar_h, 1.0))
		var p_col := Color(h_col.r, h_col.g, h_col.b, lerpf(0.14, 0.26, pulse))
		_core_pillar_mm.set_instance_transform(i, Transform3D(p_basis, Vector3(cp.x, cp.y + pillar_h * 0.5 + 0.4, cp.z)))
		_core_pillar_mm.set_instance_color(i, p_col)

	_core_halo_mm.visible_instance_count = count
	_core_pillar_mm.visible_instance_count = count


func update_orbs_and_hazards(sim: GameSim, time_elapsed: float) -> void:
	for i: int in range(MAX_ORBS):
		var orb: VoxelTypes.ElemOrbState = sim.orbs[i] if i < sim.orbs.size() else null
		var active: bool = (orb != null and orb.active)
		_orb_nodes[i].visible = active
		if not active:
			continue
		_orb_nodes[i].position = orb.pos + Vector3(0.0, sin(time_elapsed * 6.0 + float(i)) * 0.14, 0.0)
		_orb_nodes[i].rotation = Vector3(time_elapsed * 2.2, time_elapsed * 3.4, time_elapsed * 1.4)
		if orb.element != _orb_elem_cache[i]:
			_orb_elem_cache[i] = orb.element
			var col: Color = ball_accent_color(orb.element, false)
			_orb_mats[i].albedo_color = col
			_orb_mats[i].emission = col

	var frac: float = clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
	for i: int in range(MAX_HAZARDS):
		var haz: VoxelTypes.HazardOrbState = sim.hazards[i] if i < sim.hazards.size() else null
		var active: bool = (haz != null and haz.active)
		_hazard_nodes[i].visible = active
		if not active:
			continue
		_hazard_nodes[i].position = haz.prev_pos.lerp(haz.pos, frac)
		var direction := haz.vel.normalized() if haz.vel.length_squared() > 0.0001 else Vector3.FORWARD
		var up := Vector3.UP if absf(direction.y) < 0.96 else Vector3.RIGHT
		_hazard_nodes[i].basis = Basis.looking_at(direction, up) * Basis(Vector3.BACK, time_elapsed * 2.5 + float(i))
		var p_flag: int = 1 if haz.parried else 0
		if p_flag != _hazard_parried_cache[i]:
			_hazard_parried_cache[i] = p_flag
			_hazard_nodes[i].mesh = _hazard_meshes[p_flag]


static func sample_ground_y_safe(grid: VoxelGrid, wx: float, wz: float, max_y: float) -> float:
	if grid != null:
		return grid.sample_ground_y(wx, wz, max_y)
	return VoxelTypes.APRON_GROUND_Y if wz >= VoxelTypes.FORECOURT_Z else 0.0


static func ball_accent_color(elem: int, meteor: bool) -> Color:
	if meteor:
		return Color(1.0, 0.72, 0.14)
	match elem:
		VoxelTypes.Element.FIRE:
			return Color(1.0, 0.44, 0.10)
		VoxelTypes.Element.FROST:
			return Color(0.42, 0.96, 1.0)
		VoxelTypes.Element.LIGHTNING:
			return Color(0.78, 0.40, 1.0)
		ELEM_POISON:
			return Color(0.22, 0.98, 0.34)
		ELEM_VOID:
			return Color(0.70, 0.44, 1.0)
		_:
			return Color(0.32, 0.96, 1.0)
