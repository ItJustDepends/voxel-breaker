class_name BiomeAtmosphere
extends Node3D

## Per-biome lighting, procedural sky/fog, shadowless pooled weather GPUParticles3D,
## and periodic distant lightning flash for Clockwork Gorge across all 5 VoxelTypes.BiomeId values.
## Automatically skips GPU weather emission on headless Dummy runs for 0-leak CI safety.

const BIOME_PRESETS: Dictionary = {
	VoxelTypes.BiomeId.GOLDEN_VIADUCT: [
		Color(0.18, 0.44, 0.80), Color(0.86, 0.80, 0.68), Color(0.22, 0.20, 0.17), Color(0.50, 0.45, 0.38),
		Color(0.80, 0.76, 0.68), 0.0011, 0.70, Color(1.0, 0.94, 0.82), 2.15, Vector3(-38.0, 34.0, 0.0),
		Color(0.54, 0.78, 1.0), 0.44, Vector3(-18.0, -146.0, 0.0),
	],
	VoxelTypes.BiomeId.INDUSTRIAL_DEPOT: [
		Color(0.28, 0.38, 0.52), Color(0.68, 0.72, 0.76), Color(0.18, 0.19, 0.21), Color(0.46, 0.48, 0.50),
		Color(0.64, 0.69, 0.74), 0.0015, 0.78, Color(0.98, 0.96, 0.92), 1.85, Vector3(-48.0, 32.0, 0.0),
		Color(0.62, 0.76, 0.92), 0.46, Vector3(-22.0, -148.0, 0.0),
	],
	VoxelTypes.BiomeId.NORDIC_FROSTSPIRE: [
		Color(0.14, 0.36, 0.72), Color(0.76, 0.88, 0.98), Color(0.26, 0.34, 0.44), Color(0.66, 0.76, 0.86),
		Color(0.74, 0.86, 0.96), 0.0011, 0.76, Color(0.96, 0.98, 1.0), 2.05, Vector3(-34.0, 42.0, 0.0),
		Color(0.48, 0.78, 1.0), 0.52, Vector3(-20.0, -138.0, 0.0),
	],
	VoxelTypes.BiomeId.CLOCKWORK_GORGE: [
		Color(0.16, 0.44, 0.80), Color(0.90, 0.82, 0.64), Color(0.26, 0.20, 0.16), Color(0.56, 0.45, 0.34),
		Color(0.84, 0.76, 0.60), 0.0012, 0.68, Color(1.0, 0.92, 0.76), 2.18, Vector3(-40.0, -32.0, 0.0),
		Color(0.54, 0.78, 1.0), 0.42, Vector3(-18.0, 148.0, 0.0),
	],
	VoxelTypes.BiomeId.SUNSET_FORTRESS: [
		Color(0.14, 0.22, 0.46), Color(0.96, 0.58, 0.36), Color(0.20, 0.15, 0.16), Color(0.58, 0.38, 0.28),
		Color(0.84, 0.56, 0.40), 0.0013, 0.64, Color(1.0, 0.80, 0.58), 2.25, Vector3(-28.0, 38.0, 0.0),
		Color(0.46, 0.68, 0.98), 0.48, Vector3(-20.0, -142.0, 0.0),
	],
}

# Weather configs: [gravity, color, additive, box_scale, lifetime, damping]
const WEATHER_PRESETS: Dictionary = {
	VoxelTypes.BiomeId.GOLDEN_VIADUCT: [Vector3(0.35, -0.55, 0.25), Color(0.98, 0.86, 0.52, 0.85), false, 0.12, 6.5, 0.4],
	VoxelTypes.BiomeId.INDUSTRIAL_DEPOT: [Vector3(0.20, 1.35, -0.35), Color(1.0, 0.58, 0.16, 0.92), true, 0.11, 4.8, 0.3],
	VoxelTypes.BiomeId.NORDIC_FROSTSPIRE: [Vector3(-0.60, -2.55, 0.40), Color(0.90, 0.97, 1.0, 0.90), false, 0.13, 5.5, 0.2],
	VoxelTypes.BiomeId.CLOCKWORK_GORGE: [Vector3(-1.55, -0.75, 0.45), Color(0.92, 0.74, 0.38, 0.86), false, 0.12, 5.2, 0.35],
	VoxelTypes.BiomeId.SUNSET_FORTRESS: [Vector3(0.40, 0.95, -0.30), Color(1.0, 0.34, 0.52, 0.90), true, 0.11, 5.0, 0.3],
}

var _env: Environment
var _sky_mat: ProceduralSkyMaterial
var _key_light: DirectionalLight3D
var _rim_light: DirectionalLight3D
var _weather_gpu: GPUParticles3D
var _weather_proc: ParticleProcessMaterial
var _weather_mat: StandardMaterial3D
var _weather_box: BoxMesh
var _is_headless: bool = false
var _current_biome: int = -1

# Clockwork Gorge distant storm lightning flash state
var _base_rim_energy: float = 0.44
var _base_rim_color: Color = Color(0.54, 0.78, 1.0)
var _base_ambient: float = 0.70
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


func get_current_biome() -> int:
	return _current_biome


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


func tick(dt: float) -> void:
	if dt <= 0.0 or _current_biome != VoxelTypes.BiomeId.CLOCKWORK_GORGE:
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


func _apply_weather_preset(biome_id: int) -> void:
	if _weather_gpu == null or _weather_proc == null or _weather_mat == null:
		return
	var w: Array = WEATHER_PRESETS.get(biome_id, WEATHER_PRESETS[VoxelTypes.BiomeId.GOLDEN_VIADUCT])
	_weather_proc.gravity = w[0] as Vector3
	_weather_proc.damping_min = float(w[5])
	_weather_proc.damping_max = float(w[5]) + 0.35
	_weather_mat.albedo_color = w[1] as Color
	_weather_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if bool(w[2]) else BaseMaterial3D.BLEND_MODE_MIX
	var sz: float = float(w[3])
	_weather_box.size = Vector3(sz, sz, sz)
	_weather_gpu.lifetime = float(w[4])
