class_name BiomeAtmosphere
extends Node3D

## Per-biome high-contrast lighting, procedural sky/fog, shadowless pooled weather GPUParticles3D,
## periodic Clockwork Gorge storm flashes, and living perimeter biome environmental motion
## (swaying pines/banners, spinning refinery fans, ticking clockwork cogs, flickering braziers).
## Skips GPU weather emission on headless Dummy runs for 0-leak CI safety.

const BIOME_PRESETS: Dictionary = {
	VoxelTypes.BiomeId.GOLDEN_VIADUCT: [
		Color(0.08, 0.25, 0.62), Color(0.84, 0.68, 0.46), Color(0.13, 0.11, 0.10), Color(0.38, 0.31, 0.23),
		Color(0.70, 0.61, 0.48), 0.0012, 0.42, Color(1.0, 0.86, 0.62), 2.35, Vector3(-28.0, 40.0, 0.0),
		Color(0.42, 0.68, 0.98), 0.36, Vector3(-18.0, -140.0, 0.0),
	],
	VoxelTypes.BiomeId.INDUSTRIAL_DEPOT: [
		Color(0.10, 0.16, 0.28), Color(0.56, 0.54, 0.54), Color(0.10, 0.11, 0.13), Color(0.32, 0.33, 0.36),
		Color(0.46, 0.49, 0.54), 0.0016, 0.44, Color(1.0, 0.88, 0.72), 2.15, Vector3(-34.0, 36.0, 0.0),
		Color(0.44, 0.64, 0.90), 0.36, Vector3(-22.0, -144.0, 0.0),
	],
	VoxelTypes.BiomeId.NORDIC_FROSTSPIRE: [
		Color(0.04, 0.10, 0.24), Color(0.34, 0.48, 0.64), Color(0.08, 0.13, 0.21), Color(0.24, 0.34, 0.44),
		Color(0.34, 0.46, 0.58), 0.0012, 0.36, Color(1.0, 0.90, 0.72), 2.40, Vector3(-26.0, 48.0, 0.0),
		Color(0.32, 0.62, 0.98), 0.34, Vector3(-18.0, -132.0, 0.0),
	],
	VoxelTypes.BiomeId.CLOCKWORK_GORGE: [
		Color(0.06, 0.19, 0.46), Color(0.80, 0.60, 0.38), Color(0.14, 0.10, 0.08), Color(0.40, 0.29, 0.20),
		Color(0.66, 0.54, 0.38), 0.0013, 0.40, Color(1.0, 0.85, 0.60), 2.35, Vector3(-28.0, -38.0, 0.0),
		Color(0.40, 0.68, 0.98), 0.38, Vector3(-18.0, 142.0, 0.0),
	],
	VoxelTypes.BiomeId.SUNSET_FORTRESS: [
		Color(0.05, 0.09, 0.26), Color(0.88, 0.44, 0.20), Color(0.11, 0.07, 0.09), Color(0.44, 0.23, 0.15),
		Color(0.68, 0.38, 0.24), 0.0014, 0.34, Color(1.0, 0.70, 0.42), 2.40, Vector3(-26.0, 42.0, 0.0),
		Color(0.34, 0.56, 0.94), 0.38, Vector3(-20.0, -138.0, 0.0),
	],
}

# Weather configs: [gravity, color, additive, box_scale, lifetime, damping]
const WEATHER_PRESETS: Dictionary = {
	VoxelTypes.BiomeId.GOLDEN_VIADUCT: [Vector3(0.45, -0.55, 0.25), Color(0.98, 0.86, 0.52, 0.85), false, 0.12, 6.5, 0.4],
	VoxelTypes.BiomeId.INDUSTRIAL_DEPOT: [Vector3(0.30, 1.35, -0.35), Color(1.0, 0.58, 0.16, 0.92), true, 0.11, 4.8, 0.3],
	VoxelTypes.BiomeId.NORDIC_FROSTSPIRE: [Vector3(-1.35, -2.55, 0.50), Color(0.90, 0.97, 1.0, 0.90), false, 0.13, 5.5, 0.2],
	VoxelTypes.BiomeId.CLOCKWORK_GORGE: [Vector3(-1.95, -0.75, 0.55), Color(0.92, 0.74, 0.38, 0.86), false, 0.12, 5.2, 0.35],
	VoxelTypes.BiomeId.SUNSET_FORTRESS: [Vector3(0.65, 1.05, -0.35), Color(1.0, 0.38, 0.22, 0.90), true, 0.11, 5.0, 0.3],
}

const ENV_MOTION_CAP: int = 160

var _env: Environment
var _sky_mat: ProceduralSkyMaterial
var _key_light: DirectionalLight3D
var _rim_light: DirectionalLight3D
var _weather_gpu: GPUParticles3D
var _weather_proc: ParticleProcessMaterial
var _weather_mat: StandardMaterial3D
var _weather_box: BoxMesh
var _weather_base_grav: Vector3 = Vector3(0.35, -0.55, 0.25)
var _env_mm: MultiMesh
var _env_mmi: MultiMeshInstance3D
var _is_headless: bool = false
var _bg_paused: bool = false
var _current_biome: int = -1
var _time: float = 0.0

# Clockwork Gorge distant storm lightning flash state
var _base_rim_energy: float = 0.38
var _base_rim_color: Color = Color(0.44, 0.68, 0.96)
var _base_ambient: float = 0.50
var _flash_cd: float = 6.5
var _flash_t: float = 0.0
var _rng := RandomNumberGenerator.new()


func setup(env: Environment, sky_mat: ProceduralSkyMaterial, key_light: DirectionalLight3D, rim_light: DirectionalLight3D) -> void:
	_env = env
	_sky_mat = sky_mat
	_key_light = key_light
	_rim_light = rim_light
	_rng.seed = 20261224
	_is_headless = (DisplayServer.get_name() == "headless")
	if not _is_headless and _weather_gpu == null:
		_build_weather_particles()
	if _env_mmi == null:
		_build_env_motion_multimesh()


func get_current_biome() -> int:
	return _current_biome


func get_env_motion_count() -> int:
	return _env_mm.visible_instance_count if _env_mm != null else 0


func set_background_paused(paused: bool) -> void:
	_bg_paused = paused
	if _weather_gpu != null:
		_weather_gpu.emitting = not paused


func is_background_paused() -> bool:
	return _bg_paused


func apply_biome(biome_id: int) -> void:
	var p: Array = BIOME_PRESETS.get(biome_id, BIOME_PRESETS[VoxelTypes.BiomeId.GOLDEN_VIADUCT])
	_current_biome = biome_id
	_base_ambient = float(p[6])
	_base_rim_color = p[10] as Color
	_base_rim_energy = float(p[11])
	_flash_t = 0.0
	_flash_cd = _rng.randf_range(5.2, 9.0)

	if _sky_mat != null:
		_sky_mat.sky_top_color = p[0]
		_sky_mat.sky_horizon_color = p[1]
		_sky_mat.ground_bottom_color = p[2]
		_sky_mat.ground_horizon_color = p[3]
		_sky_mat.sky_curve = 0.14
		_sky_mat.ground_curve = 0.08
		_sky_mat.sun_angle_max = 18.0
		_sky_mat.sun_curve = 0.09
	if _env != null:
		_env.fog_light_color = p[4]
		_env.fog_density = float(p[5])
		_env.ambient_light_energy = _base_ambient
	if _key_light != null:
		_key_light.light_color = p[7]
		_key_light.light_energy = float(p[8])
		_key_light.rotation_degrees = p[9]
	if _rim_light != null:
		_rim_light.light_color = _base_rim_color
		_rim_light.light_energy = _base_rim_energy
		_rim_light.rotation_degrees = p[12]

	_apply_weather_preset(biome_id)
	_update_env_motion()


func tick(dt: float) -> void:
	if dt <= 0.0 or _bg_paused:
		return
	_time += dt

	# Living wind gust drift on weather particles
	if _weather_proc != null:
		var gust_x: float = sin(_time * 0.72) * 0.85 + sin(_time * 1.95) * 0.35
		var gust_z: float = cos(_time * 0.54) * 0.40
		_weather_proc.gravity = _weather_base_grav + Vector3(gust_x, 0.0, gust_z)

	_update_env_motion()

	if _current_biome != VoxelTypes.BiomeId.CLOCKWORK_GORGE:
		return
	if _flash_t > 0.0:
		_flash_t = maxf(0.0, _flash_t - dt * 5.8)
		var f: float = _flash_t * _flash_t
		if _rim_light != null:
			_rim_light.light_color = _base_rim_color.lerp(Color(0.86, 0.94, 1.0), f)
			_rim_light.light_energy = _base_rim_energy + f * 1.45
		if _env != null:
			_env.ambient_light_energy = _base_ambient + f * 0.28
		return
	_flash_cd -= dt
	if _flash_cd <= 0.0:
		_flash_cd = _rng.randf_range(5.8, 10.5)
		_flash_t = 1.0


func _build_weather_particles() -> void:
	_weather_gpu = GPUParticles3D.new()
	_weather_gpu.name = "BiomeWeatherParticles"
	_weather_gpu.amount = 140
	_weather_gpu.lifetime = 5.5
	_weather_gpu.preprocess = 1.8
	_weather_gpu.emitting = true
	_weather_gpu.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_weather_gpu.position = Vector3(0.0, 12.5, -18.0)
	_weather_gpu.visibility_aabb = AABB(Vector3(-32.0, -14.0, -48.0), Vector3(64.0, 32.0, 80.0))

	_weather_proc = ParticleProcessMaterial.new()
	_weather_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_weather_proc.emission_box_extents = Vector3(24.0, 10.0, 30.0)
	_weather_proc.angular_velocity_min = -45.0
	_weather_proc.angular_velocity_max = 45.0
	_weather_proc.scale_min = 0.65
	_weather_proc.scale_max = 1.35
	_weather_gpu.process_material = _weather_proc

	_weather_box = BoxMesh.new()
	_weather_box.size = Vector3(0.12, 0.12, 0.12)
	_weather_mat = StandardMaterial3D.new()
	_weather_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_weather_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_weather_mat.albedo_color = Color(0.98, 0.86, 0.52, 0.85)
	_weather_box.material = _weather_mat
	_weather_gpu.draw_pass_1 = _weather_box
	add_child(_weather_gpu)


func _build_env_motion_multimesh() -> void:
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.82
	mat.metallic = 0.12
	bm.material = mat

	_env_mm = MultiMesh.new()
	_env_mm.transform_format = MultiMesh.TRANSFORM_3D
	_env_mm.use_colors = true
	_env_mm.mesh = bm
	_env_mm.instance_count = ENV_MOTION_CAP
	_env_mm.visible_instance_count = 0

	_env_mmi = MultiMeshInstance3D.new()
	_env_mmi.name = "BiomeEnvironmentalMotion"
	_env_mmi.multimesh = _env_mm
	_env_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_env_mmi.custom_aabb = AABB(Vector3(-42.0, -2.0, -68.0), Vector3(84.0, 34.0, 84.0))
	add_child(_env_mmi)


func _apply_weather_preset(biome_id: int) -> void:
	if _weather_gpu == null or _weather_proc == null or _weather_mat == null:
		return
	var w: Array = WEATHER_PRESETS.get(biome_id, WEATHER_PRESETS[VoxelTypes.BiomeId.GOLDEN_VIADUCT])
	_weather_base_grav = w[0] as Vector3
	_weather_proc.gravity = _weather_base_grav
	_weather_proc.damping_min = float(w[5])
	_weather_proc.damping_max = float(w[5]) + 0.35
	_weather_mat.albedo_color = w[1] as Color
	_weather_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if bool(w[2]) else BaseMaterial3D.BLEND_MODE_MIX
	var sz: float = float(w[3])
	_weather_box.size = Vector3(sz, sz, sz)
	_weather_gpu.lifetime = float(w[4])


func _update_env_motion() -> void:
	if _env_mm == null or _current_biome < 0:
		return
	var idx: int = 0
	var t: float = _time
	match _current_biome:
		VoxelTypes.BiomeId.GOLDEN_VIADUCT:
			idx = _emit_swaying_pines(idx, t, Color(0.14, 0.50, 0.19), Color(0.36, 0.22, 0.12))
			idx = _emit_swaying_banners(idx, t, Color(0.88, 0.22, 0.16), Color(0.98, 0.80, 0.22))
		VoxelTypes.BiomeId.NORDIC_FROSTSPIRE:
			idx = _emit_swaying_pines(idx, t, Color(0.76, 0.86, 0.94), Color(0.24, 0.32, 0.40))
			idx = _emit_swaying_banners(idx, t, Color(0.18, 0.46, 0.78), Color(0.82, 0.92, 0.98))
		VoxelTypes.BiomeId.INDUSTRIAL_DEPOT:
			idx = _emit_refinery_fans(idx, t)
		VoxelTypes.BiomeId.CLOCKWORK_GORGE:
			idx = _emit_clockwork_cogs(idx, t)
		VoxelTypes.BiomeId.SUNSET_FORTRESS:
			idx = _emit_swaying_banners(idx, t, Color(0.78, 0.18, 0.14), Color(1.0, 0.62, 0.16))
			idx = _emit_brazier_flames(idx, t)
	_env_mm.visible_instance_count = mini(idx, ENV_MOTION_CAP)


func _put_part(idx: int, pos: Vector3, basis: Basis, sz: Vector3, col: Color) -> int:
	if idx >= ENV_MOTION_CAP:
		return idx
	_env_mm.set_instance_transform(idx, Transform3D(basis * Basis.from_scale(sz), pos))
	_env_mm.set_instance_color(idx, col)
	return idx + 1


func _emit_swaying_pines(idx: int, t: float, foliage: Color, trunk: Color) -> int:
	const Z_SLOTS: Array[float] = [-16.0, -28.0, -40.0]
	for side: float in [-1.0, 1.0]:
		for k: int in range(Z_SLOTS.size()):
			var bx: float = side * (20.5 + float(k % 2) * 2.4)
			var bz: float = Z_SLOTS[k]
			var sway: float = sin(t * 1.65 + bx * 0.35 + bz * 0.22) * 0.095
			var gust: float = sin(t * 0.55 + float(k)) * 0.045
			var b := Basis(Vector3.FORWARD, sway + gust)
			idx = _put_part(idx, Vector3(bx, 1.5, bz), Basis.IDENTITY, Vector3(0.65, 3.0, 0.65), trunk)
			idx = _put_part(idx, Vector3(bx, 3.7, bz) + b.y * 0.4, b, Vector3(2.3, 2.1, 2.3), foliage)
			idx = _put_part(idx, Vector3(bx, 5.5, bz) + b.y * 0.85, b, Vector3(1.5, 1.7, 1.5), foliage.lightened(0.10))
	return idx


func _emit_swaying_banners(idx: int, t: float, cloth: Color, trim: Color) -> int:
	const Z_SLOTS: Array[float] = [-12.0, -32.0]
	for side: float in [-1.0, 1.0]:
		for k: int in range(Z_SLOTS.size()):
			var bx: float = side * 18.2
			var bz: float = Z_SLOTS[k]
			var wave: float = sin(t * 3.1 + side * 1.4 + float(k) * 1.8) * 0.22
			var b_cloth := Basis(Vector3.RIGHT, wave) * Basis(Vector3.UP, wave * 0.35)
			idx = _put_part(idx, Vector3(bx, 3.4, bz), Basis.IDENTITY, Vector3(0.28, 6.8, 0.28), Color(0.28, 0.30, 0.36))
			idx = _put_part(idx, Vector3(bx, 5.2, bz + 0.55), b_cloth, Vector3(0.18, 2.9, 1.15), cloth)
			idx = _put_part(idx, Vector3(bx, 3.8, bz + 0.72), b_cloth, Vector3(0.20, 0.45, 1.18), trim)
	return idx


func _emit_refinery_fans(idx: int, t: float) -> int:
	const Z_SLOTS: Array[float] = [-16.0, -34.0]
	var duct_steel := Color(0.22, 0.25, 0.30)
	var footing := Color(0.32, 0.34, 0.38)
	var flange := Color(0.42, 0.46, 0.52)
	for side: float in [-1.0, 1.0]:
		for k: int in range(Z_SLOTS.size()):
			var hub_y: float = 6.2 + float(k) * 1.8
			var bx: float = side * 19.8
			var bz: float = Z_SLOTS[k]
			var hub := Vector3(bx, hub_y, bz)
			var spin: float = t * (3.6 if side > 0.0 else -3.1) + float(k) * 1.1
			# Grounded concrete footing & vertical steel exhaust duct tower anchored at y=0
			idx = _put_part(idx, Vector3(bx + side * 0.9, 0.7, bz), Basis.IDENTITY, Vector3(2.8, 1.4, 3.6), footing)
			var shaft_h: float = hub_y + 1.6
			idx = _put_part(idx, Vector3(bx + side * 0.9, shaft_h * 0.5, bz), Basis.IDENTITY, Vector3(1.9, shaft_h, 3.2), duct_steel)
			# Recessed steel fan cowling frame bolted onto the inward face of the duct tower
			idx = _put_part(idx, Vector3(bx, hub_y + 2.15, bz), Basis.IDENTITY, Vector3(0.75, 0.45, 4.4), flange)
			idx = _put_part(idx, Vector3(bx, hub_y - 2.15, bz), Basis.IDENTITY, Vector3(0.75, 0.45, 4.4), flange)
			idx = _put_part(idx, Vector3(bx, hub_y, bz - 2.15), Basis.IDENTITY, Vector3(0.75, 4.0, 0.45), flange)
			idx = _put_part(idx, Vector3(bx, hub_y, bz + 2.15), Basis.IDENTITY, Vector3(0.75, 4.0, 0.45), flange)
			idx = _put_part(idx, hub, Basis.IDENTITY, Vector3(0.95, 1.15, 1.15), Color(0.28, 0.31, 0.36))
			for b_i: int in range(4):
				var b := Basis(Vector3.RIGHT, spin + float(b_i) * (PI * 0.5))
				idx = _put_part(idx, hub + b.y * 1.15, b, Vector3(0.24, 1.85, 0.58), Color(0.72, 0.76, 0.82))
	return idx


func _emit_clockwork_cogs(idx: int, t: float) -> int:
	const POSITIONS: Array = [
		[Vector3(-21.0, 8.5, -20.0), 1.0],
		[Vector3(21.0, 8.5, -20.0), -1.0],
		[Vector3(-22.5, 12.5, -38.0), -0.8],
		[Vector3(22.5, 12.5, -38.0), 0.8],
	]
	var stone_pier := Color(0.46, 0.40, 0.34)
	var iron_frame := Color(0.22, 0.24, 0.29)
	# Crisp escapement tick step (ticks 2x/sec like a giant clocktower!)
	var step_n: float = floor(t * 2.0)
	var frac: float = smoothstep(0.0, 0.26, fposmod(t * 2.0, 1.0))
	var tick_ang: float = (step_n + frac) * (TAU / 12.0)
	for entry: Array in POSITIONS:
		var hub: Vector3 = entry[0]
		var dir_s: float = float(entry[1])
		var side_x: float = signf(hub.x)
		var ang: float = tick_ang * dir_s
		# Grounded stone canyon pier + heavy iron axle pylon anchored down to y=0
		var pier_h: float = hub.y * 0.60
		idx = _put_part(idx, Vector3(hub.x + side_x * 1.1, pier_h * 0.5, hub.z), Basis.IDENTITY, Vector3(2.8, pier_h, 3.8), stone_pier)
		var frame_h: float = hub.y * 0.45 + 1.4
		idx = _put_part(idx, Vector3(hub.x + side_x * 1.0, pier_h + frame_h * 0.5, hub.z - 1.2), Basis.IDENTITY, Vector3(1.2, frame_h, 0.9), iron_frame)
		idx = _put_part(idx, Vector3(hub.x + side_x * 1.0, pier_h + frame_h * 0.5, hub.z + 1.2), Basis.IDENTITY, Vector3(1.2, frame_h, 0.9), iron_frame)
		idx = _put_part(idx, Vector3(hub.x + side_x * 0.55, hub.y, hub.z), Basis.IDENTITY, Vector3(2.2, 0.85, 0.85), iron_frame)
		idx = _put_part(idx, hub, Basis(Vector3.RIGHT, ang), Vector3(0.65, 1.8, 1.8), Color(0.86, 0.66, 0.24))
		for tooth: int in range(6):
			var b := Basis(Vector3.RIGHT, ang + float(tooth) * (TAU / 6.0))
			idx = _put_part(idx, hub + b.y * 2.0, b, Vector3(0.55, 2.6, 0.75), Color(0.76, 0.56, 0.20))
	return idx


func _emit_brazier_flames(idx: int, t: float) -> int:
	const Z_SLOTS: Array[float] = [-16.0, -28.0, -40.0]
	for side: float in [-1.0, 1.0]:
		for k: int in range(Z_SLOTS.size()):
			var p := Vector3(side * 18.8, 3.2, Z_SLOTS[k])
			var flick: float = 0.82 + 0.34 * sin(t * 11.5 + float(k) * 2.3 + side)
			var rot := Basis(Vector3.UP, t * 2.6 + float(k))
			# Grounded fortress stone pedestal column from y=0 up to brazier bowl
			idx = _put_part(idx, Vector3(p.x, 1.4, p.z), Basis.IDENTITY, Vector3(1.3, 2.8, 1.3), Color(0.28, 0.22, 0.24))
			idx = _put_part(idx, p, Basis.IDENTITY, Vector3(1.1, 0.9, 1.1), Color(0.20, 0.16, 0.18))
			idx = _put_part(idx, p + Vector3(0.0, 0.85 * flick, 0.0), rot, Vector3(0.75, 1.35 * flick, 0.75), Color(1.0, 0.52, 0.12))
	return idx
