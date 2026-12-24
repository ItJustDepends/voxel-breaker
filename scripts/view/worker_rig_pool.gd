class_name WorkerRigPool
extends Node3D

## Crafted MagicaVoxel-scale pooled 3D voxel rigs for the Incremental Demolition Crew & Arena Props:
## - 8 Moving AI Batters: Rookie Batters (peaked cap, striped blue jersey, gloves) & Pro Sluggers
##   (tactical visor helmet, shoulder pauldrons, crimson-gold jacket, chrome-gold power bat) + Rank Tiers 0..4
## - 2 Pitching Cannons: 4-wheel riveted carriage, dual recoil springs, glowing ammo hopper, flanged barrel
## - 2 Scrap Magnet Drones: 4 angled ducted rotor pods, top beacon antenna, pulsing cyan crystal core
## - Elemental Pylons (Pyro Mortar, Cryo Spire, Tesla Coil): stepped stone/brass pedestals + rotating crystal tops
## - Demolition Sapper: yellow hardhat specialist beside a striped TNT keg stack
## - 4 Prism Split Gates: voxel projector pillars + glowing energy lattice + bold 2x/3x/5x/10x badge
## - Golden Voxel Piñata: faceted HDR gold voxel star-crown + rotating diamond aura + 4 orbiting micro-cubes.
## - Echo Clones (up to 3): translucent cyan-rimmed holographic voxel batters + shrinking ground lifetime rings.

const UpgradeTierVisualsScript := preload("res://scripts/view/upgrade_tier_visuals.gd")

const MAX_AI_BATTERS: int = 8
const MAX_CANNONS: int = 2
const MAX_DRONES: int = 2
const MAX_SPLIT_GATES: int = 4
const MAX_ECHO_CLONES: int = 3
const SUB_VOX: float = 0.09

const RANK_COLORS: Array[Color] = [
	Color(0.78, 0.50, 0.24), # 0: Bronze
	Color(0.86, 0.90, 0.95), # 1: Silver
	Color(1.00, 0.84, 0.18), # 2: Gold
	Color(0.45, 0.95, 1.00), # 3: Diamond
	Color(0.92, 0.35, 1.00), # 4: Cosmic
]

var _built: bool = false
var _voxel_mat: ShaderMaterial
var _time: float = 0.0

# 8 Moving AI Batters (Rookie vs Pro sculpted sub-voxel meshes)
var _batter_roots: Array[Node3D] = []
var _batter_torsos: Array[Node3D] = []
var _batter_rookie_bodies: Array[MeshInstance3D] = []
var _batter_pro_bodies: Array[MeshInstance3D] = []
var _batter_bats: Array[Node3D] = []
var _batter_l_legs: Array[Node3D] = []
var _batter_r_legs: Array[Node3D] = []
var _batter_hat_mats: Array[StandardMaterial3D] = []
var _batter_bat_mats: Array[StandardMaterial3D] = []
var _batter_visor_nodes: Array[MeshInstance3D] = []
var _batter_crest_nodes: Array[MeshInstance3D] = []
var _batter_strides: PackedFloat32Array = PackedFloat32Array()
var _batter_style_cache: PackedInt32Array = PackedInt32Array()

# 3 Translucent Cyan Holographic Echo Clones
var _holo_mat: ShaderMaterial
var _echo_roots: Array[Node3D] = []
var _echo_torsos: Array[Node3D] = []
var _echo_bats: Array[Node3D] = []
var _echo_rings: Array[MeshInstance3D] = []
var _echo_ring_mats: Array[StandardMaterial3D] = []

# 2 Flank Pitching Cannons (6 physical barrel evolution tiers Lv 1..250)
var _cannon_roots: Array[Node3D] = []
var _cannon_barrels: Array[Node3D] = []
var _cannon_barrel_meshes: Array[MeshInstance3D] = []
var _cannon_barrel_tier_meshes: Array[ArrayMesh] = []
var _cannon_recoil: PackedFloat32Array = PackedFloat32Array()
var _cannon_visual_tier: int = 0

# 2 Hovering Quad-Pod Scrap Magnet Drones (escalating collector rings by tier)
var _drone_roots: Array[Node3D] = []
var _drone_pod_rotors: Array[Array] = []
var _drone_cores: Array[MeshInstance3D] = []
var _drone_core_mats: Array[StandardMaterial3D] = []
var _drone_outer_rings: Array[MeshInstance3D] = []
var _drone_halo_rings: Array[MeshInstance3D] = []
var _drone_ring_mats: Array[StandardMaterial3D] = []
var _drone_visual_tier: int = 0
var _crew_visual_tier: int = 0

# Sideline Specialists (Pyro Mortar, Cryo Spire, Tesla Coil, Demo Sapper)
var _pyro_pylon: Node3D
var _pyro_top: Node3D
var _cryo_pylon: Node3D
var _cryo_top: Node3D
var _tesla_pylon: Node3D
var _tesla_top: Node3D
var _sapper_node: Node3D
var _sapper_spark: MeshInstance3D

# 4 Floating Prism Split Gates
var _gate_roots: Array[Node3D] = []
var _gate_frame_mats: Array[StandardMaterial3D] = []
var _gate_pane_mats: Array[StandardMaterial3D] = []
var _gate_labels: Array[Label3D] = []
var _gate_mult_cache: PackedInt32Array = PackedInt32Array()

# Faceted Golden Voxel Piñata Star-Crown + 4 Orbiting Micro-Cubes
var _pinata_root: Node3D
var _pinata_star: Node3D
var _pinata_ring: MeshInstance3D
var _pinata_orbiters: Array[MeshInstance3D] = []


func _ready() -> void:
	_ensure_built()


func _ensure_built() -> void:
	if _built:
		return
	_built = true

	var shader_res: Resource = load("res://shaders/voxel_teardown.gdshader")
	if shader_res is Shader:
		_voxel_mat = ShaderMaterial.new()
		_voxel_mat.shader = shader_res as Shader
		_voxel_mat.set_shader_parameter("u_use_local_voxel_space", true)
		_voxel_mat.set_shader_parameter("u_voxel_size", SUB_VOX)
		_voxel_mat.set_shader_parameter("u_bevel_strength", 0.28)
		_voxel_mat.set_shader_parameter("u_ao_strength", 0.90)
		_voxel_mat.set_shader_parameter("u_dither_alpha", 1.0)

	_build_ai_batters()
	_build_echo_clones()
	_build_pitching_cannons()
	_build_magnet_drones()
	_build_sideline_specialists()
	_build_split_gates()
	_build_golden_pinata()


func _build_ai_batters() -> void:
	_batter_strides.resize(MAX_AI_BATTERS)
	_batter_strides.fill(0.0)
	_batter_style_cache.resize(MAX_AI_BATTERS)
	_batter_style_cache.fill(-1)

	# Build shared face-culled AO meshes once for Rookie torso+head, Pro torso+pauldron+head, and sculpted legs
	var rookie_mesh: ArrayMesh = _make_batter_body_mesh(false)
	var pro_mesh: ArrayMesh = _make_batter_body_mesh(true)
	var leg_mesh: ArrayMesh = _make_batter_leg_mesh()

	var cap_box := BoxMesh.new()
	cap_box.size = Vector3(0.39, 0.125, 0.38)
	var brim_box := BoxMesh.new()
	brim_box.size = Vector3(0.36, 0.05, 0.18)
	var visor_box := BoxMesh.new()
	visor_box.size = Vector3(0.34, 0.08, 0.08)
	var bat_handle := BoxMesh.new()
	bat_handle.size = Vector3(0.55, 0.11, 0.11)
	# Shared stepped barrel with inlays tinted by rank.
	var barrel_cells: Array = []
	for x: int in range(-7, 8):
		var tint := Color.WHITE
		if x == -6 or x == 5:
			tint = Color(0.21, 0.24, 0.31)
		elif x == 4 or x == 6:
			tint = Color(1.0, 0.84, 0.45)
		for y: int in range(-1, 2):
			for z: int in range(-1, 2):
				if (x < -3 or x == 7) and abs(y) + abs(z) > 1:
					continue
				barrel_cells.append([x, y, z, tint, 2, 0])
	var bat_barrel: ArrayMesh = _build_voxel_mesh(barrel_cells, 0.075)

	var grip_mat := StandardMaterial3D.new()
	grip_mat.albedo_color = Color(0.16, 0.15, 0.18)
	grip_mat.roughness = 0.78

	var visor_mat := StandardMaterial3D.new()
	visor_mat.albedo_color = Color(1.0, 0.84, 0.20)
	visor_mat.emission_enabled = true
	visor_mat.emission = Color(1.0, 0.78, 0.16)
	visor_mat.emission_energy_multiplier = 2.8

	var shared := {
		"rookie": rookie_mesh, "pro": pro_mesh, "leg": leg_mesh,
		"cap": cap_box, "brim": brim_box, "visor": visor_box,
		"handle": bat_handle, "barrel": bat_barrel,
		"grip_mat": grip_mat, "visor_mat": visor_mat,
	}
	for i: int in range(MAX_AI_BATTERS):
		_create_ai_batter_rig(i, shared)


func _create_ai_batter_rig(i: int, shared: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "AIBatter_%d" % i
	root.visible = false
	add_child(root)

	var hat_mat := StandardMaterial3D.new()
	hat_mat.albedo_color = RANK_COLORS[0]
	hat_mat.roughness = 0.32
	hat_mat.metallic = 0.65
	hat_mat.emission_enabled = true
	hat_mat.emission = RANK_COLORS[0]
	hat_mat.emission_energy_multiplier = 0.0

	var bat_mat := StandardMaterial3D.new()
	bat_mat.albedo_color = Color(0.84, 0.64, 0.36)
	bat_mat.vertex_color_use_as_albedo = true
	bat_mat.roughness = 0.48
	bat_mat.metallic = 0.20
	bat_mat.emission_enabled = true
	bat_mat.emission = RANK_COLORS[0]
	bat_mat.emission_energy_multiplier = 0.0

	var torso := Node3D.new()
	torso.position = Vector3(0.0, 0.64, 0.0)
	root.add_child(torso)

	var rookie_mi := MeshInstance3D.new()
	rookie_mi.mesh = shared["rookie"]
	if _voxel_mat != null:
		rookie_mi.material_override = _voxel_mat
	rookie_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	torso.add_child(rookie_mi)

	var pro_mi := MeshInstance3D.new()
	pro_mi.mesh = shared["pro"]
	if _voxel_mat != null:
		pro_mi.material_override = _voxel_mat
	pro_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	pro_mi.visible = false
	torso.add_child(pro_mi)

	# Peaked Rank Cap / Helmet Top + Front Brim
	var hat_mi := MeshInstance3D.new()
	hat_mi.mesh = shared["cap"]
	hat_mi.material_override = hat_mat
	hat_mi.position = Vector3(0.0, 0.86, 0.0)
	hat_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	torso.add_child(hat_mi)

	var brim_mi := MeshInstance3D.new()
	brim_mi.mesh = shared["brim"]
	brim_mi.material_override = hat_mat
	brim_mi.position = Vector3(0.0, 0.825, -0.24)
	torso.add_child(brim_mi)

	# Glowing tactical visor & helmet crest shown for Pro Sluggers
	var visor_mi := MeshInstance3D.new()
	visor_mi.mesh = shared["visor"]
	visor_mi.material_override = shared["visor_mat"]
	visor_mi.position = Vector3(0.0, 0.71, -0.165)
	visor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visor_mi.visible = false
	torso.add_child(visor_mi)

	var crest_box := BoxMesh.new()
	crest_box.size = Vector3(0.09, 0.14, 0.42)
	var crest_mi := MeshInstance3D.new()
	crest_mi.mesh = crest_box
	crest_mi.material_override = shared["visor_mat"]
	crest_mi.position = Vector3(0.0, 0.96, 0.02)
	crest_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	crest_mi.visible = false
	torso.add_child(crest_mi)

	# Sculpted two-piece Slugger Bat
	var bat_pivot := Node3D.new()
	bat_pivot.position = Vector3(0.32, 0.30, -0.16)
	torso.add_child(bat_pivot)

	var h_mi := MeshInstance3D.new()
	h_mi.mesh = shared["handle"]
	h_mi.material_override = shared["grip_mat"]
	h_mi.position = Vector3(0.28, 0.0, 0.0)
	bat_pivot.add_child(h_mi)

	var b_mi := MeshInstance3D.new()
	b_mi.mesh = shared["barrel"]
	b_mi.material_override = bat_mat
	b_mi.position = Vector3(1.06, 0.0, 0.0)
	b_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bat_pivot.add_child(b_mi)

	# Articulated voxel legs with boots
	var l_leg := Node3D.new()
	l_leg.position = Vector3(-0.14, 0.60, 0.0)
	root.add_child(l_leg)
	var l_mi := MeshInstance3D.new()
	l_mi.mesh = shared["leg"]
	l_mi.position = Vector3(-0.5, 0, -0.5) * SUB_VOX
	if _voxel_mat != null:
		l_mi.material_override = _voxel_mat
	l_leg.add_child(l_mi)

	var r_leg := Node3D.new()
	r_leg.position = Vector3(0.14, 0.60, 0.0)
	root.add_child(r_leg)
	var r_mi := MeshInstance3D.new()
	r_mi.mesh = shared["leg"]
	r_mi.position = l_mi.position
	if _voxel_mat != null:
		r_mi.material_override = _voxel_mat
	r_leg.add_child(r_mi)

	_batter_roots.append(root)
	_batter_torsos.append(torso)
	_batter_rookie_bodies.append(rookie_mi)
	_batter_pro_bodies.append(pro_mi)
	_batter_bats.append(bat_pivot)
	_batter_l_legs.append(l_leg)
	_batter_r_legs.append(r_leg)
	_batter_hat_mats.append(hat_mat)
	_batter_bat_mats.append(bat_mat)
	_batter_visor_nodes.append(visor_mi)
	_batter_crest_nodes.append(crest_mi)


func _build_echo_clones() -> void:
	var holo_shader := Shader.new()
	holo_shader.code = """shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded;
uniform vec3 u_holo_col = vec3(0.24, 0.96, 1.0);
varying vec3 v_world_p;
void vertex() {
	v_world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float fres = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.1);
	float scan = 0.5 + 0.5 * sin(v_world_p.y * 34.0 - TIME * 12.0);
	float pulse = 0.88 + 0.12 * sin(TIME * 7.0);
	vec3 rim = mix(u_holo_col * 0.65, vec3(0.75, 1.0, 1.0), fres);
	ALBEDO = rim * (1.25 + fres * 1.45) * pulse;
	ALPHA = clamp(0.24 + fres * 0.56 + scan * 0.10, 0.20, 0.88);
}
"""
	_holo_mat = ShaderMaterial.new()
	_holo_mat.shader = holo_shader

	var body_mesh: ArrayMesh = _make_batter_body_mesh(true)
	var leg_mesh: ArrayMesh = _make_batter_leg_mesh()
	var cap_box := BoxMesh.new()
	cap_box.size = Vector3(0.40, 0.13, 0.39)
	var bat_box := BoxMesh.new()
	bat_box.size = Vector3(1.55, 0.16, 0.16)
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.82
	ring_mesh.outer_radius = 0.98
	ring_mesh.rings = 8
	ring_mesh.ring_segments = 4

	for i: int in range(MAX_ECHO_CLONES):
		var root := Node3D.new()
		root.name = "EchoClone_%d" % i
		root.visible = false
		add_child(root)

		var torso := Node3D.new()
		torso.position = Vector3(0.0, 0.64, 0.0)
		root.add_child(torso)

		var body_mi := MeshInstance3D.new()
		body_mi.mesh = body_mesh
		body_mi.material_override = _holo_mat
		body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		torso.add_child(body_mi)

		var cap_mi := MeshInstance3D.new()
		cap_mi.mesh = cap_box
		cap_mi.material_override = _holo_mat
		cap_mi.position = Vector3(0.0, 0.86, 0.0)
		cap_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		torso.add_child(cap_mi)

		var bat_piv := Node3D.new()
		bat_piv.position = Vector3(0.32, 0.30, -0.16)
		torso.add_child(bat_piv)

		var bat_mi := MeshInstance3D.new()
		bat_mi.mesh = bat_box
		bat_mi.material_override = _holo_mat
		bat_mi.position = Vector3(0.76, 0.0, 0.0)
		bat_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bat_piv.add_child(bat_mi)

		for sx: float in [-0.14, 0.14]:
			var leg_mi := MeshInstance3D.new()
			leg_mi.mesh = leg_mesh
			leg_mi.material_override = _holo_mat
			leg_mi.position = Vector3(sx - 0.5 * SUB_VOX, 0.60, -0.5 * SUB_VOX)
			leg_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(leg_mi)

		var ring_mat := StandardMaterial3D.new()
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		ring_mat.albedo_color = Color(0.28, 0.96, 1.0, 0.82)

		var ring_mi := MeshInstance3D.new()
		ring_mi.mesh = ring_mesh
		ring_mi.material_override = ring_mat
		ring_mi.position = Vector3(0.0, 0.06, 0.0)
		ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(ring_mi)

		_echo_roots.append(root)
		_echo_torsos.append(torso)
		_echo_bats.append(bat_piv)
		_echo_rings.append(ring_mi)
		_echo_ring_mats.append(ring_mat)


func _make_batter_body_mesh(is_pro: bool) -> ArrayMesh:
	var cells: Array = []
	var jersey := Color(0.84, 0.20, 0.22) if is_pro else Color(0.22, 0.48, 0.88)
	var trim := Color(0.98, 0.80, 0.24) if is_pro else Color(0.95, 0.95, 0.96)
	var dark := Color(0.20, 0.14, 0.16) if is_pro else Color(0.14, 0.24, 0.42)
	var belt := Color(0.16, 0.14, 0.14)
	var skin := Color(0.86, 0.69, 0.54)
	var glove := Color(0.18, 0.19, 0.22)

	# Belt (y=0) + Torso (y=1..5)
	for x: int in range(-2, 3):
		for z: int in range(-1, 2):
			cells.append([x, 0, z, trim if (x == 0 and z == -1) else belt, 15, 0])
	for y: int in range(1, 6):
		for x: int in range(-2, 3):
			for z: int in range(-1, 2):
				var c: Color = jersey
				if z == 1 and abs(x) <= 1 and y >= 2:
					# Rookie 1 and pro 7, readable from the field.
					var ink: bool = (y == 5 or (y == 4 and x == 1) or (y <= 3 and x == 0)) if is_pro else (x == 0 or y == 2 or (y == 4 and x == -1))
					c = trim if ink else dark
				elif z == -1 and (y == 5 or (y == 4 and abs(x) == 1) or (y == 3 and x == 0)):
					c = trim
				elif x == 0 and z == -1:
					c = trim
				elif y == 5 and abs(x) == 2:
					c = dark
				cells.append([x, y, z, c, 15, 0])
	# Pro Slugger armored shoulder pauldrons & stubby voxel arms + gloves
	for s: int in [-3, 3]:
		if is_pro:
			cells.append([s, 5, 0, trim, 3, 0])
			cells.append([s, 4, 0, dark, 3, 0])
		else:
			cells.append([s, 4, 0, jersey, 15, 0])
		cells.append([s, 3, 0, skin, 15, 0])
		cells.append([s, 3, -1, trim, 15, 0])
		cells.append([s, 2, 0, glove, 15, 0])
		cells.append([s, 2, -1, glove, 15, 0])
		cells.append([s, 4, -1, jersey, 15, 0])
		if is_pro:
			cells.append([s, 5, -1, trim, 3, 0])
	# Raglan sleeves for rookies, plated arms and an outboard piston for veterans.
	for side: int in [-1,1]:
		for z in [-1,0,1]:
			if is_pro:
				cells.append([side*4,5,z,trim,3,0])
				cells.append([side*4,4,z,Color("354461"),3,0])
				cells.append([side*3,6,z,dark,3,0])
			else:
				cells.append([side*3,5,z,jersey,15,0])
				if z == 0:
					cells.append([side*3,3,1,trim,15,0])
		cells.append([side*3,4,1,jersey,15,0])
		cells.append([side*3,1,-1,glove,15,0])
		cells.append([side*3,2,-2,glove,15,0])
		if is_pro:
			cells.append([side*2,8,0,jersey,3,0])
			cells.append([side*2,7,1,dark,3,0])
			cells.append([side*2,7,-1,trim,3,0])
			cells.append([side*2,6,-1,dark,3,0])
	if is_pro:
		for y in range(1,4):
			cells.append([4,y,-1,trim if y==2 else dark,3,0])
			cells.append([4,y,0,Color("91b9ce"),3,0])
		cells.append([5,3,0,Color("6cfcff"),3,8])
		for x in range(-2,3):
			cells.append([x,5,-2,trim if x==0 else dark,3,0])
	else:
		for x in range(-2,3):
			cells.append([x,1,2,jersey,15,0])
			cells.append([x,8,-2,jersey,15,0])
	# Head (y=6..8)
	for y: int in range(6, 9):
		for x: int in range(-1, 2):
			for z: int in range(-1, 2):
				var face: Color = skin
				if z == 1 or (abs(x) == 1 and z == 0 and y > 6):
					face = dark
				elif y == 7 and z == -1 and abs(x) == 1:
					face = glove
				cells.append([x, y, z, face, 15, 0])
	for side: int in [-2, 2]:
		cells.append([side, 7, 0, trim if is_pro else skin, 15, 0])
		cells.append([side, 6, 0, dark if is_pro else jersey, 15, 0])
	return _build_voxel_mesh(cells, SUB_VOX)


func _make_batter_leg_mesh() -> ArrayMesh:
	var cells: Array = []
	var pants := Color(0.78, 0.76, 0.72)
	var boot := Color(0.16, 0.17, 0.20)
	var sole := Color(0.88, 0.40, 0.16)
	for y: int in range(-6, 1):
		for x: int in range(0, 2):
			for z: int in range(0, 2):
				var c: Color = pants if y >= -4 else (boot if y == -5 else sole)
				cells.append([x, y, z, Color(0.20, 0.26, 0.38) if y == -4 else c, 15, 0])
	cells.append([0, -5, -1, boot, 15, 0])
	cells.append([1, -5, -1, boot, 15, 0])
	cells.append([0, -6, -1, sole, 15, 0])
	cells.append([1, -6, -1, sole, 15, 0])
	return _build_voxel_mesh(cells, SUB_VOX)


func _build_pitching_cannons() -> void:
	_cannon_recoil.resize(MAX_CANNONS)
	_cannon_recoil.fill(0.0)

	var carriage_mesh: ArrayMesh = _make_cannon_carriage_mesh()
	_cannon_barrel_tier_meshes.clear()
	for t: int in range(6):
		_cannon_barrel_tier_meshes.append(_build_voxel_mesh(UpgradeTierVisualsScript.build_cannon_barrel_cells(t), 0.125))
	var barrel_mesh: ArrayMesh = _cannon_barrel_tier_meshes[0]

	var hopper_mat := StandardMaterial3D.new()
	hopper_mat.albedo_color = Color(0.32, 0.96, 1.0)
	hopper_mat.emission_enabled = true
	hopper_mat.emission = Color(0.28, 0.94, 1.0)
	hopper_mat.emission_energy_multiplier = 2.6
	var hopper_box := BoxMesh.new()
	hopper_box.size = Vector3(0.44, 0.42, 0.41)

	for i: int in range(MAX_CANNONS):
		var root := Node3D.new()
		root.name = "PitchingCannon_%d" % i
		root.visible = false
		add_child(root)

		var car_mi := MeshInstance3D.new()
		car_mi.mesh = carriage_mesh
		if _voxel_mat != null:
			car_mi.material_override = _voxel_mat
		car_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root.add_child(car_mi)

		# Glowing cyan ammo hopper mounted above carriage
		var hop_mi := MeshInstance3D.new()
		hop_mi.mesh = hopper_box
		hop_mi.material_override = hopper_mat
		hop_mi.position = Vector3(0.0, 1.34, 0.1725)
		hop_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(hop_mi)

		# Flanged brass/steel recoiling barrel + dual recoil springs
		var barrel_pivot := Node3D.new()
		barrel_pivot.position = Vector3(0.0, 0.92, 0.0)
		barrel_pivot.rotation_degrees = Vector3(12.0, 0.0, 0.0)
		root.add_child(barrel_pivot)

		var bar_mi := MeshInstance3D.new()
		bar_mi.mesh = barrel_mesh
		if _voxel_mat != null:
			bar_mi.material_override = _voxel_mat
		bar_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		barrel_pivot.add_child(bar_mi)

		_cannon_roots.append(root)
		_cannon_barrels.append(barrel_pivot)
		_cannon_barrel_meshes.append(bar_mi)


func _make_cannon_carriage_mesh() -> ArrayMesh:
	var cells: Array = []
	var steel := Color(0.34, 0.38, 0.45)
	var dark_steel := Color(0.20, 0.22, 0.26)
	var brass := Color(0.90, 0.70, 0.24)
	var wheel := Color(0.14, 0.15, 0.18)

	# 4 chunky voxel wheels with brass hubcaps
	for wx: int in [-5, 5]:
		for wz: int in [-4, 4]:
			for dy: int in range(5):
				for dz: int in range(-2,3):
					if (dy == 0 or dy == 4) and abs(dz) == 2:
						continue
					var is_hub: bool = absi(dy-2)+absi(dz) <= 1
					cells.append([wx, dy, wz + dz, brass if is_hub else wheel, 3, 0])
	# Riveted steel carriage deck + side trunnion cheeks
	for x: int in range(-4, 5):
		for z: int in range(-5, 6):
			cells.append([x, 2, z, steel, 3, 0])
			cells.append([x, 3, z, brass if (abs(x) == 4 and abs(z) == 5) else dark_steel, 3, 0])
	for y: int in range(4, 9):
		for z: int in range(-3, 4):
			var plate: Color = steel
			if y == 4:
				plate = brass if (z & 1) == 0 else dark_steel
			elif y == 8 or abs(z) == 3:
				plate = dark_steel
			for side: int in [-1, 1]:
				cells.append([4 * side, y, z, plate, 3, 0])
				if abs(y - 6) + abs(z) <= 1:
					cells.append([5 * side, y, z, brass if y == 6 and z == 0 else dark_steel, 3, 0])
	for side in [-1,1]:
		for z in [-4,4]:
			cells.append([6*side,2,z,dark_steel,3,0])
			for y in range(4,8):
				cells.append([4*side,y,z,brass if y%3==1 else steel,3,0])
		for z in range(-3,4):
			cells.append([side*5,8,z,brass if z%2==0 else dark_steel,3,0])
	# Baseball feed visible over the lip of the hopper.
	for x in [-1,1]:
		for y in [15,16]:
			for z in [1,2]:
				cells.append([x,y,z,Color("ef5140") if y==15 and z==2 else Color("fff1cf"),15,0])
	# Frame the illuminated magazine.
	for x: int in [-2, 2]:
		for z: int in [0, 3]:
			for y: int in range(10, 15):
				cells.append([x, y, z, brass if y == 14 else dark_steel, 3, 0])
		for z: int in [1, 2]:
			cells.append([x, 14, z, brass, 3, 0])
	# Hopper collar funnel
	for x: int in range(-2, 3):
		for z: int in range(0, 4):
			if abs(x) == 2 or z == 0 or z == 3:
				cells.append([x, 9, z, brass, 3, 0])
	return _build_voxel_mesh(cells, 0.115)


func _make_cannon_barrel_mesh() -> ArrayMesh:
	var cells: Array = []
	var brass := Color(0.92, 0.72, 0.24)
	var steel := Color(0.42, 0.46, 0.54)
	var spring := Color(0.76, 0.78, 0.82)
	# Flanged cannon barrel extending along -Z (z = +2..-11)
	for z: int in range(-11, 3):
		var is_flange: bool = (z == -11 or z == -10 or z == -5 or z == 2)
		var r: int = 2 if is_flange else 1
		for x: int in range(-r, r + 1):
			for y: int in range(-r, r + 1):
				if is_flange and abs(x) == 2 and abs(y) == 2:
					continue
				if z <= -10 and abs(x) + abs(y) <= 1:
					continue # Hollow muzzle bore
				var finish: Color = steel if is_flange else brass
				if z == -9 or z == -6:
					finish = Color(0.09, 0.12, 0.19)
				elif z == -11:
					finish = brass if x == 0 or y == 0 else spring
				cells.append([x, y, z, finish, 3, 0])
	# Dual side recoil spring coils flanking barrel
	for s: int in [-3, 3]:
		for z: int in range(-5, 2):
			cells.append([s, 0, z, spring if (z & 1) == 0 else steel, 3, 0])
	return _build_voxel_mesh(cells, 0.125)


func _build_magnet_drones() -> void:
	var drone_mesh: ArrayMesh = _make_drone_body_mesh()
	var rotor_blade := BoxMesh.new()
	rotor_blade.size = Vector3(0.56, 0.05, 0.10)
	var rotor_mat := StandardMaterial3D.new()
	rotor_mat.albedo_color = Color(0.96, 0.84, 0.26)
	rotor_mat.roughness = 0.28

	var core_box := BoxMesh.new()
	core_box.size = Vector3(0.40, 0.40, 0.40)
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(0.45, 0.98, 1.0)
	core_mat.emission_enabled = true
	core_mat.emission = Color(0.28, 0.94, 1.0)
	core_mat.emission_energy_multiplier = 3.2

	var beam_cyl := CylinderMesh.new()
	beam_cyl.top_radius = 0.15
	beam_cyl.bottom_radius = 0.64
	beam_cyl.height = 2.7
	beam_cyl.radial_segments = 8
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.albedo_color = Color(0.28, 0.94, 1.0, 0.24)

	const POD_OFFSETS: Array[Vector3] = [
		Vector3(-0.62, 0.16, -0.62),
		Vector3(0.62, 0.16, -0.62),
		Vector3(-0.62, 0.16, 0.62),
		Vector3(0.62, 0.16, 0.62),
	]

	for i: int in range(MAX_DRONES):
		var root := Node3D.new()
		root.name = "MagnetDrone_%d" % i
		root.visible = false
		add_child(root)

		var hull := MeshInstance3D.new()
		hull.mesh = drone_mesh
		if _voxel_mat != null:
			hull.material_override = _voxel_mat
		hull.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(hull)

		# Pulsing cyan crystal core under central frame + tier collector rings
		var d_core_mat := core_mat.duplicate() as StandardMaterial3D
		var core_mi := MeshInstance3D.new()
		core_mi.mesh = core_box
		core_mi.material_override = d_core_mat
		core_mi.position = Vector3(0.0, -0.04, 0.0)
		root.add_child(core_mi)

		var ring_mat := StandardMaterial3D.new()
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		ring_mat.albedo_color = Color(0.32, 0.94, 1.0, 0.72)

		var outer_torus := TorusMesh.new()
		outer_torus.inner_radius = 0.88
		outer_torus.outer_radius = 1.00
		outer_torus.rings = 8
		outer_torus.ring_segments = 4
		var outer_ring := MeshInstance3D.new()
		outer_ring.name = "DroneOuterRing"
		outer_ring.mesh = outer_torus
		outer_ring.material_override = ring_mat
		outer_ring.position = Vector3(0.0, 0.04, 0.0)
		outer_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		outer_ring.visible = false
		root.add_child(outer_ring)

		var halo_torus := TorusMesh.new()
		halo_torus.inner_radius = 1.12
		halo_torus.outer_radius = 1.24
		halo_torus.rings = 8
		halo_torus.ring_segments = 4
		var halo_ring := MeshInstance3D.new()
		halo_ring.name = "DroneHaloRing"
		halo_ring.mesh = halo_torus
		halo_ring.material_override = ring_mat
		halo_ring.position = Vector3(0.0, 0.28, 0.0)
		halo_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		halo_ring.visible = false
		root.add_child(halo_ring)

		# 4 spinning ducted pod rotors
		var pods: Array = []
		for po: Vector3 in POD_OFFSETS:
			var r_piv := Node3D.new()
			r_piv.position = po
			root.add_child(r_piv)
			var b1 := MeshInstance3D.new()
			b1.mesh = rotor_blade
			b1.material_override = rotor_mat
			r_piv.add_child(b1)
			var b2 := MeshInstance3D.new()
			b2.mesh = rotor_blade
			b2.material_override = rotor_mat
			b2.rotation_degrees = Vector3(0.0, 90.0, 0.0)
			r_piv.add_child(b2)
			pods.append(r_piv)

		var beam := MeshInstance3D.new()
		beam.mesh = beam_cyl
		beam.material_override = beam_mat
		beam.position = Vector3(0.0, -1.52, 0.0)
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(beam)

		_drone_roots.append(root)
		_drone_pod_rotors.append(pods)
		_drone_cores.append(core_mi)
		_drone_core_mats.append(d_core_mat)
		_drone_outer_rings.append(outer_ring)
		_drone_halo_rings.append(halo_ring)
		_drone_ring_mats.append(ring_mat)


func _make_drone_body_mesh() -> ArrayMesh:
	var cells: Array = []
	var hull := Color(0.24, 0.60, 0.86)
	var steel := Color(0.46, 0.52, 0.60)
	var gold := Color(0.95, 0.78, 0.24)
	# Central chassis ring + top beacon antenna
	for x: int in range(-2, 3):
		for z: int in range(-2, 3):
			if abs(x) == 2 and abs(z) == 2:
				continue
			cells.append([x, 1, z, hull, 3, 0])
			if abs(x) == 2 or abs(z) == 2:
				cells.append([x, 0, z, steel, 3, 0])
	# Top beacon antenna
	cells.append([0, 2, 0, steel, 3, 0])
	cells.append([0, 3, 0, steel, 3, 0])
	cells.append([0, 4, 0, gold, 6, 8])
	# 4 diagonal arms & ducted rotor rings
	for sx: int in [-1, 1]:
		for sz: int in [-1, 1]:
			for k: int in range(2, 5):
				cells.append([sx * k, 1, sz * k, steel, 3, 0])
			var cx: int = sx * 5
			var cz: int = sz * 5
			for dx: int in range(-2, 3):
				for dz: int in range(-2, 3):
					if abs(dx) == 2 or abs(dz) == 2:
						if abs(dx) == 2 and abs(dz) == 2:
							continue
						cells.append([cx + dx, 1, cz + dz, hull, 3, 0])
	return _build_voxel_mesh(cells, 0.12)


func _build_sideline_specialists() -> void:
	var ped_mesh: ArrayMesh = _make_pedestal_mesh()

	# 1. Pyro Mortar Pylon (stepped stone/brass pedestal + blazing floating magma crystal)
	var pyro_pair: Array = _make_elemental_pylon("PyroMortarPylon", ped_mesh, Color(1.0, 0.42, 0.08), 0)
	_pyro_pylon = pyro_pair[0] as Node3D
	_pyro_top = pyro_pair[1] as Node3D

	# 2. Cryo Turret Pylon (stepped pedestal + rotating faceted frost spire)
	var cryo_pair: Array = _make_elemental_pylon("CryoTurretPylon", ped_mesh, Color(0.45, 0.96, 1.0), 1)
	_cryo_pylon = cryo_pair[0] as Node3D
	_cryo_top = cryo_pair[1] as Node3D

	# 3. Tesla Coil Pylon (stepped pedestal + stacked copper coil + pulsing violet plasma orb)
	var tesla_pair: Array = _make_elemental_pylon("TeslaCoilPylon", ped_mesh, Color(0.80, 0.38, 1.0), 2)
	_tesla_pylon = tesla_pair[0] as Node3D
	_tesla_top = tesla_pair[1] as Node3D

	# 4. Demolition Sapper (yellow hardhat specialist + striped red/yellow TNT keg stack)
	_sapper_node = Node3D.new()
	_sapper_node.name = "DemoSapperStation"
	_sapper_node.visible = false
	add_child(_sapper_node)

	var sapper_mi := MeshInstance3D.new()
	sapper_mi.mesh = _make_sapper_station_mesh()
	if _voxel_mat != null:
		sapper_mi.material_override = _voxel_mat
	sapper_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_sapper_node.add_child(sapper_mi)

	var spark_box := BoxMesh.new()
	spark_box.size = Vector3(0.24, 0.24, 0.24)
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.albedo_color = Color(1.0, 0.85, 0.22)
	_sapper_spark = MeshInstance3D.new()
	_sapper_spark.mesh = spark_box
	_sapper_spark.material_override = spark_mat
	_sapper_spark.position = Vector3(0.48, 1.38, 0.0)
	_sapper_node.add_child(_sapper_spark)


func _make_pedestal_mesh() -> ArrayMesh:
	var cells: Array = []
	var stone := Color(0.54, 0.53, 0.50)
	var dark_stone := Color(0.36, 0.36, 0.38)
	var brass := Color(0.90, 0.70, 0.24)
	# Stepped 3-tier stone & brass pedestal
	for x: int in range(-4, 5):
		for z: int in range(-4, 5):
			cells.append([x, 0, z, dark_stone, 0, 0])
			if abs(x) <= 3 and abs(z) <= 3:
				cells.append([x, 1, z, stone, 0, 0])
				cells.append([x, 2, z, brass if (abs(x) == 3 and abs(z) == 3) else stone, 3 if (abs(x) == 3 and abs(z) == 3) else 0, 0])
	for y: int in range(3, 9):
		for x: int in range(-2, 3):
			for z: int in range(-2, 3):
				var is_trim: bool = (y == 8) or (abs(x) == 2 and abs(z) == 2)
				cells.append([x, y, z, brass if is_trim else stone, 3 if is_trim else 0, 0])
	return _build_voxel_mesh(cells, 0.145)


func _make_elemental_pylon(node_name: String, ped_mesh: ArrayMesh, glow_col: Color, variant: int) -> Array:
	var root := Node3D.new()
	root.name = node_name
	root.visible = false
	add_child(root)

	var ped_mi := MeshInstance3D.new()
	ped_mi.mesh = ped_mesh
	if _voxel_mat != null:
		ped_mi.material_override = _voxel_mat
	ped_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(ped_mi)

	var top_piv := Node3D.new()
	top_piv.position = Vector3(0.0, 2.05, 0.0)
	root.add_child(top_piv)

	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = glow_col.lightened(0.25)
	glow_mat.emission_enabled = true
	glow_mat.emission = glow_col
	glow_mat.emission_energy_multiplier = 3.2
	glow_mat.roughness = 0.14

	if variant == 0:
		# Pyro: interlocking blazing diamond flame cubes + twin rear pressurized fuel tanks
		var b := BoxMesh.new()
		b.size = Vector3(0.68, 0.68, 0.68)
		for rot: Vector3 in [Vector3(45, 0, 45), Vector3(0, 45, 0)]:
			var mi := MeshInstance3D.new()
			mi.mesh = b
			mi.material_override = glow_mat
			mi.rotation_degrees = rot
			top_piv.add_child(mi)
		var tank_mat := StandardMaterial3D.new()
		tank_mat.albedo_color = Color(0.84, 0.22, 0.14)
		tank_mat.metallic = 0.45
		tank_mat.roughness = 0.36
		var tank_cap_mat := StandardMaterial3D.new()
		tank_cap_mat.albedo_color = Color(0.92, 0.72, 0.24)
		tank_cap_mat.metallic = 0.80
		tank_cap_mat.roughness = 0.28
		var tank_box := BoxMesh.new()
		tank_box.size = Vector3(0.32, 0.86, 0.32)
		var tank_cap := BoxMesh.new()
		tank_cap.size = Vector3(0.36, 0.14, 0.36)
		for tx: float in [-0.24, 0.24]:
			var tm := MeshInstance3D.new()
			tm.mesh = tank_box
			tm.material_override = tank_mat
			tm.position = Vector3(tx, 0.96, 0.56)
			root.add_child(tm)
			var tc := MeshInstance3D.new()
			tc.mesh = tank_cap
			tc.material_override = tank_cap_mat
			tc.position = Vector3(tx, 1.42, 0.56)
			root.add_child(tc)
	elif variant == 1:
		# Cryo: tall faceted frost crystal spire + 2 side shards + wrapped cooling cryo-coils
		var spire := BoxMesh.new()
		spire.size = Vector3(0.42, 1.15, 0.42)
		var main_s := MeshInstance3D.new()
		main_s.mesh = spire
		main_s.material_override = glow_mat
		main_s.rotation_degrees = Vector3(0, 45, 0)
		top_piv.add_child(main_s)
		var side_b := BoxMesh.new()
		side_b.size = Vector3(0.26, 0.62, 0.26)
		for sx: float in [-0.36, 0.36]:
			var sm := MeshInstance3D.new()
			sm.mesh = side_b
			sm.material_override = glow_mat
			sm.position = Vector3(sx, -0.18, 0.0)
			sm.rotation_degrees = Vector3(0.0, 0.0, -sx * 45.0)
			top_piv.add_child(sm)
		var coil_ring := TorusMesh.new()
		coil_ring.inner_radius = 0.42
		coil_ring.outer_radius = 0.54
		coil_ring.rings = 8
		coil_ring.ring_segments = 4
		for cy_off: float in [0.62, 0.96, 1.30]:
			var cm := MeshInstance3D.new()
			cm.mesh = coil_ring
			cm.material_override = glow_mat
			cm.position = Vector3(0.0, cy_off, 0.0)
			cm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(cm)
	else:
		# Tesla: stacked copper coil rings + twin forked brass discharge horns + violet plasma orb
		var copper_mat := StandardMaterial3D.new()
		copper_mat.albedo_color = Color(0.86, 0.52, 0.24)
		copper_mat.metallic = 0.88
		copper_mat.roughness = 0.26
		var ring_b := BoxMesh.new()
		ring_b.size = Vector3(0.84, 0.14, 0.84)
		for ry: float in [-0.32, -0.06, 0.20]:
			var rm := MeshInstance3D.new()
			rm.mesh = ring_b
			rm.material_override = copper_mat
			rm.position = Vector3(0.0, ry, 0.0)
			top_piv.add_child(rm)
		var horn_b := BoxMesh.new()
		horn_b.size = Vector3(0.14, 0.64, 0.14)
		var tip_b := BoxMesh.new()
		tip_b.size = Vector3(0.20, 0.20, 0.20)
		for hx: float in [-1.0, 1.0]:
			var hm := MeshInstance3D.new()
			hm.mesh = horn_b
			hm.material_override = copper_mat
			hm.position = Vector3(hx * 0.48, 0.48, 0.0)
			hm.rotation_degrees = Vector3(0.0, 0.0, -hx * 28.0)
			top_piv.add_child(hm)
			var htip := MeshInstance3D.new()
			htip.mesh = tip_b
			htip.material_override = glow_mat
			htip.position = Vector3(hx * 0.64, 0.78, 0.0)
			top_piv.add_child(htip)
		var orb := BoxMesh.new()
		orb.size = Vector3(0.50, 0.50, 0.50)
		var om := MeshInstance3D.new()
		om.mesh = orb
		om.material_override = glow_mat
		om.position = Vector3(0.0, 0.56, 0.0)
		om.rotation_degrees = Vector3(45.0, 45.0, 0.0)
		top_piv.add_child(om)

	return [root, top_piv]


func _make_sapper_station_mesh() -> ArrayMesh:
	var cells: Array = []
	var vest := Color(0.95, 0.52, 0.10)
	var dark := Color(0.22, 0.24, 0.28)
	var skin := Color(0.84, 0.68, 0.54)
	var hardhat := Color(0.98, 0.84, 0.14)
	var tnt_red := Color(0.88, 0.18, 0.14)
	var tnt_band := Color(0.96, 0.82, 0.20)

	# Demolition Sapper figure on left (x = -5..-1)
	for y: int in range(0, 4):
		cells.append([-4, y, 0, dark, 15, 0])
		cells.append([-2, y, 0, dark, 15, 0])
	for y: int in range(4, 9):
		for x: int in range(-5, -1):
			for z: int in range(-1, 2):
				cells.append([x, y, z, vest if ((y == 5 or y == 7) or abs(x + 3) <= 1) else dark, 15, 0])
	for y: int in range(9, 12):
		for x: int in range(-4, -1):
			for z: int in range(-1, 2):
				cells.append([x, y, z, hardhat if y == 11 else skin, 15, 0])
	# Bright yellow hardhat brim
	for x: int in range(-5, 0):
		for z: int in range(-2, 2):
			cells.append([x, 12, z, hardhat, 15, 0])

	# Striped red/yellow TNT keg stack on right (x = 1..6)
	for y: int in range(0, 10):
		for x: int in range(2, 6):
			for z: int in range(-2, 2):
				if (x == 2 or x == 5) and (z == -2 or z == 1):
					continue
				var is_stripe: bool = (y == 2 or y == 5 or y == 8)
				cells.append([x, y, z, tnt_band if is_stripe else tnt_red, 5, 0])
	return _build_voxel_mesh(cells, 0.12)


func _build_split_gates() -> void:
	_gate_mult_cache.resize(MAX_SPLIT_GATES)
	_gate_mult_cache.fill(-1)

	var pillar_mesh: ArrayMesh = _make_gate_pillar_mesh()
	var bar_box := BoxMesh.new()
	bar_box.size = Vector3(2.15, 0.26, 0.28)
	var pane_box := BoxMesh.new()
	pane_box.size = Vector3(1.88, 1.88, 0.08)
	var lattice_v := BoxMesh.new()
	lattice_v.size = Vector3(0.06, 1.88, 0.10)
	var lattice_h := BoxMesh.new()
	lattice_h.size = Vector3(1.88, 0.06, 0.10)

	for i: int in range(MAX_SPLIT_GATES):
		var root := Node3D.new()
		root.name = "SplitGate_%d" % i
		root.visible = false
		add_child(root)

		var f_mat := StandardMaterial3D.new()
		f_mat.albedo_color = Color(0.24, 0.95, 1.0)
		f_mat.emission_enabled = true
		f_mat.emission = Color(0.24, 0.95, 1.0)
		f_mat.emission_energy_multiplier = 3.0
		f_mat.roughness = 0.18

		var p_mat := StandardMaterial3D.new()
		p_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		p_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		p_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		p_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		p_mat.albedo_color = Color(0.24, 0.95, 1.0, 0.22)

		# Detailed steel/brass voxel projector pillars on left & right
		for sx: float in [-1.04, 1.04]:
			var pil := MeshInstance3D.new()
			pil.mesh = pillar_mesh
			if _voxel_mat != null:
				pil.material_override = _voxel_mat
			pil.position = Vector3(sx, 0.0, 0.0)
			root.add_child(pil)

			# Glowing inner emitter strip
			var em := MeshInstance3D.new()
			var em_b := BoxMesh.new()
			em_b.size = Vector3(0.14, 1.92, 0.18)
			em.mesh = em_b
			em.material_override = f_mat
			em.position = Vector3(sx * 0.88, 0.0, 0.0)
			root.add_child(em)

		var top_b := MeshInstance3D.new()
		top_b.mesh = bar_box
		top_b.material_override = f_mat
		top_b.position = Vector3(0.0, 1.02, 0.0)
		root.add_child(top_b)

		var bot_b := MeshInstance3D.new()
		bot_b.mesh = bar_box
		bot_b.material_override = f_mat
		bot_b.position = Vector3(0.0, -1.02, 0.0)
		root.add_child(bot_b)

		# Translucent energy pane + crisp voxel lattice cross-lines
		var pane := MeshInstance3D.new()
		pane.mesh = pane_box
		pane.material_override = p_mat
		pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(pane)

		for off: float in [-0.46, 0.46]:
			var lv := MeshInstance3D.new()
			lv.mesh = lattice_v
			lv.material_override = f_mat
			lv.position = Vector3(off, 0.0, 0.0)
			root.add_child(lv)
			var lh := MeshInstance3D.new()
			lh.mesh = lattice_h
			lh.material_override = f_mat
			lh.position = Vector3(0.0, off, 0.0)
			root.add_child(lh)

		var lbl := Label3D.new()
		lbl.text = "2x"
		lbl.font_size = 96
		lbl.outline_size = 18
		lbl.outline_modulate = Color(0.04, 0.05, 0.08)
		lbl.modulate = Color(0.85, 1.0, 1.0)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.position = Vector3(0.0, 0.0, 0.14)
		root.add_child(lbl)

		_gate_roots.append(root)
		_gate_frame_mats.append(f_mat)
		_gate_pane_mats.append(p_mat)
		_gate_labels.append(lbl)


func _make_gate_pillar_mesh() -> ArrayMesh:
	var cells: Array = []
	var steel := Color(0.32, 0.36, 0.44)
	var brass := Color(0.90, 0.72, 0.24)
	for y: int in range(-8, 9):
		var is_cap: bool = (abs(y) >= 7)
		var w: int = 1 if is_cap else 0
		for x: int in range(-w, w + 1):
			for z: int in range(-w, w + 1):
				cells.append([x, y, z, brass if is_cap else steel, 3, 0])
	return _build_voxel_mesh(cells, 0.13)


func _build_golden_pinata() -> void:
	_pinata_root = Node3D.new()
	_pinata_root.name = "GoldenVoxelPinata"
	_pinata_root.visible = false
	add_child(_pinata_root)

	_pinata_star = Node3D.new()
	_pinata_root.add_child(_pinata_star)

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(1.0, 0.90, 0.24)
	gold_mat.metallic = 0.90
	gold_mat.roughness = 0.12
	gold_mat.emission_enabled = true
	gold_mat.emission = Color(1.0, 0.82, 0.16)
	gold_mat.emission_energy_multiplier = 3.5

	var crown_mat := StandardMaterial3D.new()
	crown_mat.albedo_color = Color(1.0, 0.96, 0.65)
	crown_mat.emission_enabled = true
	crown_mat.emission = Color(1.0, 0.88, 0.32)
	crown_mat.emission_energy_multiplier = 4.2

	var dark_hull := StandardMaterial3D.new()
	dark_hull.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark_hull.cull_mode = BaseMaterial3D.CULL_FRONT
	dark_hull.albedo_color = Color(0.14, 0.08, 0.02)

	# Faceted 3-axis HDR gold voxel star-crown + dark contrast silhouette
	var box_a := BoxMesh.new()
	box_a.size = Vector3(1.22, 1.22, 1.22)
	var out_a := BoxMesh.new()
	out_a.size = Vector3(1.36, 1.36, 1.36)
	for rot_deg: Vector3 in [Vector3.ZERO, Vector3(45.0, 45.0, 0.0), Vector3(0.0, 45.0, 45.0)]:
		var m := MeshInstance3D.new()
		m.mesh = box_a
		m.material_override = gold_mat
		m.rotation_degrees = rot_deg
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_pinata_star.add_child(m)

		var o := MeshInstance3D.new()
		o.mesh = out_a
		o.material_override = dark_hull
		o.rotation_degrees = rot_deg
		o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_pinata_star.add_child(o)

	# Rotating golden diamond aura ring
	var aura := TorusMesh.new()
	aura.inner_radius = 1.48
	aura.outer_radius = 1.68
	aura.rings = 4
	aura.ring_segments = 4
	var aura_mat := StandardMaterial3D.new()
	aura_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	aura_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	aura_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	aura_mat.albedo_color = Color(1.0, 0.88, 0.24, 0.82)
	_pinata_ring = MeshInstance3D.new()
	_pinata_ring.mesh = aura
	_pinata_ring.material_override = aura_mat
	_pinata_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pinata_root.add_child(_pinata_ring)

	# 4 orbiting golden micro-cubes swirling around the Piñata star
	var orb_box := BoxMesh.new()
	orb_box.size = Vector3(0.28, 0.28, 0.28)
	for k: int in range(4):
		var om := MeshInstance3D.new()
		om.name = "PinataOrbiter_%d" % k
		om.mesh = orb_box
		om.material_override = crown_mat
		om.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_pinata_root.add_child(om)
		_pinata_orbiters.append(om)


func trigger_cannon_recoil(slot_idx: int) -> void:
	_ensure_built()
	var idx: int = clampi(slot_idx, 0, MAX_CANNONS - 1)
	_cannon_recoil[idx] = 1.0


func set_visual_tiers(cannon_tier: int, drone_tier: int, crew_tier: int) -> void:
	_ensure_built()
	var ct: int = clampi(cannon_tier, 0, 5)
	if ct != _cannon_visual_tier:
		_cannon_visual_tier = ct
		if ct < _cannon_barrel_tier_meshes.size():
			for bmi: MeshInstance3D in _cannon_barrel_meshes:
				bmi.mesh = _cannon_barrel_tier_meshes[ct]

	var dt_v: int = clampi(drone_tier, 0, 5)
	if dt_v != _drone_visual_tier:
		_drone_visual_tier = dt_v
		var dspec: Dictionary = UpgradeTierVisualsScript.get_drone_tier_visual(dt_v)
		var r_sc: float = float(dspec["ring_scale"])
		var show_outer: bool = bool(dspec["show_outer_ring"])
		var show_halo: bool = bool(dspec["show_halo_ring"])
		var accent: Color = dspec["accent"]
		var core_e: float = float(dspec["core_energy"])
		for i: int in range(_drone_outer_rings.size()):
			_drone_outer_rings[i].visible = show_outer
			_drone_outer_rings[i].scale = Vector3(r_sc, 1.0, r_sc)
			_drone_halo_rings[i].visible = show_halo
			_drone_halo_rings[i].scale = Vector3(r_sc, 1.0, r_sc)
			_drone_ring_mats[i].albedo_color = Color(accent.r, accent.g, accent.b, 0.72)
			_drone_core_mats[i].emission = accent
			_drone_core_mats[i].emission_energy_multiplier = core_e

	var crt: int = clampi(crew_tier, 0, 5)
	if crt != _crew_visual_tier:
		_crew_visual_tier = crt
		_batter_style_cache.fill(-1)


func clear_all() -> void:
	_ensure_built()
	for r: Node3D in _batter_roots:
		r.visible = false
	for r: Node3D in _cannon_roots:
		r.visible = false
	for r: Node3D in _drone_roots:
		r.visible = false
	for r: Node3D in _gate_roots:
		r.visible = false
	for r: Node3D in _echo_roots:
		r.visible = false
	_pyro_pylon.visible = false
	_cryo_pylon.visible = false
	_tesla_pylon.visible = false
	_sapper_node.visible = false
	_pinata_root.visible = false


func sync_from_sim(sim: GameSim, dt: float) -> void:
	_ensure_built()
	if sim == null:
		return
	_time += dt

	var frac: float = clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)

	var used_batters: int = 0
	var used_cannons: int = 0
	var used_drones: int = 0

	if sim.workers != null:
		for m: VoxelTypes.CrewMemberState in sim.workers.crew:
			if m == null or not m.active:
				continue
			var vis_pos: Vector3 = m.prev_pos.lerp(m.pos, frac)
			var rank: int = clampi(m.rank_tier, 0, RANK_COLORS.size() - 1)
			if (m.unit_type == 0 or m.unit_type == 3) and used_batters < MAX_AI_BATTERS:
				_sync_ai_batter(used_batters, m.unit_type == 3, vis_pos, m.vel, m.aim_yaw, m.swing_timer, rank, dt)
				used_batters += 1
			elif m.unit_type == 1 and used_cannons < MAX_CANNONS:
				_sync_cannon(used_cannons, vis_pos, m.aim_yaw, dt)
				used_cannons += 1
			elif m.unit_type == 2 and used_drones < MAX_DRONES:
				_sync_drone(used_drones, vis_pos, dt)
				used_drones += 1

		var used_gates: int = 0
		for g: VoxelTypes.SplitGateState in sim.workers.split_gates:
			if used_gates >= MAX_SPLIT_GATES:
				break
			if g == null or not g.active:
				continue
			_sync_split_gate(used_gates, g.pos, g.half_extents, g.mult)
			used_gates += 1
		for gi: int in range(used_gates, MAX_SPLIT_GATES):
			_gate_roots[gi].visible = false
	else:
		for gi: int in range(MAX_SPLIT_GATES):
			_gate_roots[gi].visible = false

	for bi: int in range(used_batters, MAX_AI_BATTERS):
		_batter_roots[bi].visible = false
	for ci: int in range(used_cannons, MAX_CANNONS):
		_cannon_roots[ci].visible = false
	for di: int in range(used_drones, MAX_DRONES):
		_drone_roots[di].visible = false

	_sync_specialists(sim)

	# Sync Faceted Golden Voxel Piñata Star + 4 Orbiting Micro-Cubes
	var pinata: VoxelTypes.GoldenPinataState = sim.golden_pinata
	if pinata != null and pinata.active:
		var bob: float = sin(_time * 4.5 + pinata.bob_phase) * 0.25
		_pinata_root.visible = true
		_pinata_root.position = pinata.pos + Vector3(0.0, bob, 0.0)
		_pinata_star.rotation = Vector3(_time * 1.4, _time * 2.6, _time * 0.9)
		_pinata_ring.rotation = Vector3(PI * 0.5, _time * 3.2, 0.0)
		var pulse_sc: float = 1.0 + 0.10 * sin(_time * 8.0)
		_pinata_ring.scale = Vector3(pulse_sc, 1.0, pulse_sc)
		for k: int in range(_pinata_orbiters.size()):
			var ang: float = _time * 3.6 + float(k) * (TAU * 0.25)
			var orb_r: float = 1.85
			var oy: float = sin(_time * 5.0 + float(k) * 1.57) * 0.42
			_pinata_orbiters[k].position = Vector3(cos(ang) * orb_r, oy, sin(ang) * orb_r)
			_pinata_orbiters[k].rotation = Vector3(_time * 4.0, _time * 5.2, 0.0)
	elif _pinata_root.visible:
		_pinata_root.visible = false


func sync_echo_clones(clone_state: Dictionary, _dt: float) -> void:
	_ensure_built()
	var clones_var: Variant = clone_state.get("clones", [])
	var used: int = 0
	if clones_var is Array:
		for item: Variant in (clones_var as Array):
			if used >= MAX_ECHO_CLONES:
				break
			if not (item is Dictionary):
				continue
			var c: Dictionary = item as Dictionary
			if not bool(c.get("active", true)):
				continue
			var ttl: float = float(c.get("ttl", c.get("remaining", 0.0)))
			var max_ttl: float = maxf(0.1, float(c.get("max_ttl", c.get("duration", 4.5))))
			var life_ratio: float = clampf(ttl / max_ttl, 0.0, 1.0)
			if ttl <= 0.0:
				continue

			var root: Node3D = _echo_roots[used]
			root.visible = true
			var hover_y: float = sin(_time * 6.5 + float(used) * 2.1) * 0.045
			root.position = (c.get("pos", Vector3.ZERO) as Vector3) + Vector3(0.0, hover_y, 0.0)
			var yaw: float = float(c.get("aim_yaw", c.get("yaw", 0.0)))
			root.rotation = Vector3(0.0, yaw, 0.0)

			var sw_t: float = float(c.get("swing_timer", 0.0))
			var torso: Node3D = _echo_torsos[used]
			var bat: Node3D = _echo_bats[used]
			if sw_t > 0.0:
				var prog: float = clampf(1.0 - sw_t / 0.24, 0.0, 1.0)
				var whip: float = 1.0 - pow(1.0 - prog, 3.0)
				torso.rotation.y = deg_to_rad(lerpf(-46.0, 74.0, whip))
				bat.rotation_degrees = Vector3(0.0, lerpf(-100.0, 82.0, whip), 10.0)
			else:
				torso.rotation.y = deg_to_rad(-24.0 + sin(_time * 4.0 + float(used)) * 5.0)
				bat.rotation_degrees = Vector3(10.0, -76.0, 26.0)

			var ring_sc: float = lerpf(0.28, 1.15, life_ratio)
			_echo_rings[used].scale = Vector3(ring_sc, 1.0, ring_sc)
			_echo_rings[used].rotation.y = _time * 2.8 + float(used)
			var blink: float = (0.55 + 0.45 * sin(_time * 26.0)) if ttl < 1.0 else 1.0
			_echo_ring_mats[used].albedo_color = Color(0.28, 0.96, 1.0, clampf(0.32 + life_ratio * 0.55, 0.25, 0.90) * blink)
			used += 1

	for i: int in range(used, MAX_ECHO_CLONES):
		if _echo_roots[i].visible:
			_echo_roots[i].visible = false


func _sync_ai_batter(idx: int, is_pro: bool, pos: Vector3, vel: Vector3, yaw: float, swing_t: float, rank: int, dt: float) -> void:
	var root: Node3D = _batter_roots[idx]
	root.visible = true
	root.position = pos
	root.rotation = Vector3(0.0, yaw, 0.0)

	var style_key: int = (10 if is_pro else 0) + maxi(rank, mini(_crew_visual_tier, RANK_COLORS.size() - 1))
	if style_key != _batter_style_cache[idx]:
		_batter_style_cache[idx] = style_key
		root.scale = Vector3.ONE * (1.08 if is_pro else 0.96)
		var eff_rank: int = maxi(rank, mini(_crew_visual_tier, RANK_COLORS.size() - 1))
		_batter_rookie_bodies[idx].visible = not is_pro
		_batter_pro_bodies[idx].visible = is_pro
		_batter_visor_nodes[idx].visible = is_pro or (_crew_visual_tier >= 3)
		_batter_crest_nodes[idx].visible = is_pro or (_crew_visual_tier >= 2)
		var r_col: Color = RANK_COLORS[eff_rank]
		_batter_hat_mats[idx].albedo_color = r_col
		_batter_hat_mats[idx].emission = r_col
		_batter_hat_mats[idx].emission_energy_multiplier = 0.0 if eff_rank == 0 else (0.60 * float(eff_rank))
		_batter_bat_mats[idx].albedo_color = Color(0.98, 0.84, 0.28) if is_pro else (r_col if eff_rank >= 2 else Color(0.84, 0.64, 0.36))
		_batter_bat_mats[idx].metallic = 0.85 if (is_pro or eff_rank >= 2) else 0.15
		_batter_bat_mats[idx].emission = r_col
		_batter_bat_mats[idx].emission_energy_multiplier = 0.85 if is_pro else (0.0 if eff_rank < 2 else (0.65 * float(eff_rank - 1)))

	var spd: float = Vector2(vel.x, vel.z).length()
	if spd > 0.35:
		_batter_strides[idx] += spd * dt * 1.35
		var s: float = sin(_batter_strides[idx]) * 0.68
		_batter_l_legs[idx].rotation.x = s
		_batter_r_legs[idx].rotation.x = -s
	else:
		_batter_l_legs[idx].rotation.x = 0.0
		_batter_r_legs[idx].rotation.x = 0.0

	var torso: Node3D = _batter_torsos[idx]
	var bat: Node3D = _batter_bats[idx]
	if swing_t > 0.0:
		var prog: float = clampf(1.0 - swing_t / 0.24, 0.0, 1.0)
		var whip: float = 1.0 - pow(1.0 - prog, 3.0)
		torso.rotation.y = deg_to_rad(lerpf(-42.0, 68.0, whip))
		bat.rotation_degrees = Vector3(0.0, lerpf(-95.0, 78.0, whip), 12.0)
	else:
		var breath := sin(_time * (2.1 if is_pro else 3.6) + float(idx))
		torso.rotation.y = deg_to_rad((-31.0 if is_pro else -18.0) + breath * 4.0)
		bat.rotation_degrees = Vector3(8.0, -72.0, (38.0 if is_pro else 23.0) + breath * 3.0)


func _sync_cannon(idx: int, pos: Vector3, yaw: float, dt: float) -> void:
	var root: Node3D = _cannon_roots[idx]
	root.visible = true
	root.position = pos
	root.rotation = Vector3(0.0, yaw, 0.0)
	if _cannon_recoil[idx] > 0.0:
		_cannon_recoil[idx] = maxf(0.0, _cannon_recoil[idx] - dt * 5.2)
	_cannon_barrels[idx].position.z = _cannon_recoil[idx] * 0.44
	_cannon_barrels[idx].rotation.x = deg_to_rad(12.0) + _cannon_recoil[idx] * 0.12


func _sync_drone(idx: int, pos: Vector3, dt: float) -> void:
	var root: Node3D = _drone_roots[idx]
	root.visible = true
	root.position = pos + Vector3(0.0, sin(_time * 4.2 + float(idx) * 2.1) * 0.18, 0.0)
	for r_piv: Variant in _drone_pod_rotors[idx]:
		(r_piv as Node3D).rotation.y += dt * 26.0
	var pulse: float = 1.0 + 0.12 * sin(_time * 7.5 + float(idx))
	_drone_cores[idx].scale = Vector3.ONE * pulse
	if idx < _drone_outer_rings.size() and _drone_outer_rings[idx].visible:
		_drone_outer_rings[idx].rotation.y -= dt * 3.5
	if idx < _drone_halo_rings.size() and _drone_halo_rings[idx].visible:
		_drone_halo_rings[idx].rotation = Vector3(sin(_time * 2.5) * 0.25, _time * 4.2, cos(_time * 2.5) * 0.25)


func _sync_specialists(sim: GameSim) -> void:
	if sim.economy == null:
		_pyro_pylon.visible = false
		_cryo_pylon.visible = false
		_tesla_pylon.visible = false
		_sapper_node.visible = false
		return

	var counts: PackedInt32Array = sim.economy.unit_counts
	if counts.size() < 10:
		return

	var half_w: float = 14.0
	var ground_y: float = VoxelTypes.APRON_GROUND_Y
	if sim.grid != null:
		half_w = maxf(6.5, sim.grid.court_max.x - 0.8)

	var crew_arr: Array[VoxelTypes.CrewMemberState] = sim.workers.crew if sim.workers != null else []

	_pyro_pylon.visible = counts[4] > 0
	if _pyro_pylon.visible:
		_pyro_pylon.position = crew_arr[12].pos if (crew_arr.size() > 12 and crew_arr[12].active) else Vector3(-half_w, ground_y, 7.6)
		_pyro_top.position.y = 2.05 + sin(_time * 4.2) * 0.12
		_pyro_top.rotation.y = _time * 2.4

	_cryo_pylon.visible = counts[5] > 0
	if _cryo_pylon.visible:
		_cryo_pylon.position = crew_arr[13].pos if (crew_arr.size() > 13 and crew_arr[13].active) else Vector3(half_w, ground_y, 7.6)
		_cryo_top.position.y = 2.05 + sin(_time * 3.8 + 1.2) * 0.12
		_cryo_top.rotation.y = -_time * 2.0

	_tesla_pylon.visible = counts[6] > 0
	if _tesla_pylon.visible:
		_tesla_pylon.position = crew_arr[14].pos if (crew_arr.size() > 14 and crew_arr[14].active) else Vector3(-half_w, ground_y, 8.8)
		_tesla_top.rotation.y = _time * 3.8

	_sapper_node.visible = counts[7] > 0
	if _sapper_node.visible:
		_sapper_node.position = crew_arr[15].pos if (crew_arr.size() > 15 and crew_arr[15].active) else Vector3(half_w, ground_y, -4.2)
		var sp_sc: float = 0.7 + 0.55 * absf(sin(_time * 18.0))
		_sapper_spark.scale = Vector3.ONE * sp_sc


func _sync_split_gate(idx: int, pos: Vector3, half_ext: Vector3, mult: int) -> void:
	var root: Node3D = _gate_roots[idx]
	root.visible = true
	root.position = pos
	var sx: float = maxf(0.8, half_ext.x)
	var sy: float = maxf(0.8, half_ext.y)
	root.scale = Vector3(sx, sy, 1.0)

	if mult != _gate_mult_cache[idx]:
		_gate_mult_cache[idx] = mult
		var col := Color(0.24, 0.95, 1.0)
		if mult >= 10:
			col = Color(1.0, 0.25, 0.92)
		elif mult >= 5:
			col = Color(1.0, 0.84, 0.16)
		elif mult >= 3:
			col = Color(0.22, 0.96, 0.56)
		_gate_frame_mats[idx].albedo_color = col
		_gate_frame_mats[idx].emission = col
		_gate_pane_mats[idx].albedo_color = Color(col.r, col.g, col.b, 0.22)
		_gate_labels[idx].text = "%dx" % mult
		_gate_labels[idx].modulate = col.lightened(0.35)


func _build_voxel_mesh(cells: Array, vs: float) -> ArrayMesh:
	var occ: Dictionary = {}
	for c: Variant in cells:
		var arr: Array = c
		occ[Vector3i(int(arr[0]), int(arr[1]), int(arr[2]))] = true

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var custom0 := PackedByteArray()
	var indices := PackedInt32Array()

	const FACE_DIRS: Array[Vector3i] = [
		Vector3i(1, 0, 0),
		Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0),
		Vector3i(0, -1, 0),
		Vector3i(0, 0, 1),
		Vector3i(0, 0, -1),
	]
	const FACE_QUADS: Array = [
		[Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(1, 1, 1), Vector3(1, 0, 1), Vector3i(0, 1, 0), Vector3i(0, 0, 1)],
		[Vector3(0, 0, 1), Vector3(0, 1, 1), Vector3(0, 1, 0), Vector3(0, 0, 0), Vector3i(0, 1, 0), Vector3i(0, 0, -1)],
		[Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 1, 0), Vector3i(0, 0, 1), Vector3i(1, 0, 0)],
		[Vector3(0, 0, 1), Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3i(0, 0, -1), Vector3i(1, 0, 0)],
		[Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 1, 1), Vector3(0, 1, 1), Vector3i(1, 0, 0), Vector3i(0, 1, 0)],
		[Vector3(1, 0, 0), Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0)],
	]
	const CORNER_SIGNS: Array = [[-1, -1], [1, -1], [1, 1], [-1, 1]]
	const AO_LUT: Array[float] = [0.46, 0.66, 0.84, 1.0]

	for item: Variant in cells:
		var arr: Array = item
		var cx: int = int(arr[0])
		var cy: int = int(arr[1])
		var cz: int = int(arr[2])
		var col: Color = arr[3]
		var style_id: int = int(arr[4])
		var emit_tier: int = int(arr[5])
		var cell_v := Vector3i(cx, cy, cz)
		var base_p := Vector3(float(cx) - 0.5, float(cy) - 0.5, float(cz) - 0.5) * vs
		var seed_byte: int = ((cx * 73) ^ (cy * 193) ^ (cz * 83)) & 255
		var b_byte: int = (clampi(emit_tier, 0, 15) << 4)

		for f: int in range(6):
			var n_dir: Vector3i = FACE_DIRS[f]
			var nb: Vector3i = cell_v + n_dir
			if occ.has(nb):
				continue

			var fq: Array = FACE_QUADS[f]
			var u_dir: Vector3i = fq[4]
			var v_dir: Vector3i = fq[5]
			var n_vec := Vector3(float(n_dir.x), float(n_dir.y), float(n_dir.z))
			var ao_vals: Array[float] = [1.0, 1.0, 1.0, 1.0]
			var v_base: int = verts.size()

			for k: int in range(4):
				var cs: Array = CORNER_SIGNS[k]
				var su: int = int(cs[0])
				var sv: int = int(cs[1])
				var s1: int = 1 if occ.has(nb + u_dir * su) else 0
				var s2: int = 1 if occ.has(nb + v_dir * sv) else 0
				var cr: int = 1 if occ.has(nb + u_dir * su + v_dir * sv) else 0
				var ao_lvl: int = 0 if (s1 == 1 and s2 == 1) else (3 - (s1 + s2 + cr))
				ao_vals[k] = AO_LUT[ao_lvl]

				var corner_off: Vector3 = fq[k]
				verts.append(base_p + corner_off * vs)
				normals.append(n_vec)
				colors.append(Color(col.r, col.g, col.b, ao_vals[k]))
				custom0.append(style_id & 255)
				custom0.append(0)
				custom0.append(b_byte)
				custom0.append(seed_byte)

			if ao_vals[0] + ao_vals[2] > ao_vals[1] + ao_vals[3]:
				indices.append(v_base)
				indices.append(v_base + 1)
				indices.append(v_base + 2)
				indices.append(v_base)
				indices.append(v_base + 2)
				indices.append(v_base + 3)
			else:
				indices.append(v_base + 1)
				indices.append(v_base + 2)
				indices.append(v_base + 3)
				indices.append(v_base + 1)
				indices.append(v_base + 3)
				indices.append(v_base)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_CUSTOM0] = custom0
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	if not verts.is_empty():
		var format_flags: int = Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format_flags)
	return mesh
