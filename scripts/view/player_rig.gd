class_name PlayerRig
extends Node3D

## Procedural articulated MagicaVoxel-scale voxel batter (~1.85 u tall, 0.10 u sub-voxels).
## Zero external .glb assets: face-culled limb ArrayMeshes with baked 4-corner AO sharing
## shaders/voxel_teardown.gdshader (local voxel space + 4x4 Bayer proximity dither fade).

const UpgradeTierVisualsScript := preload("res://scripts/view/upgrade_tier_visuals.gd")

const SUB_VOXEL: float = 0.085
const CHARACTER_HEIGHT: float = 1.85
const MAX_DASH_GHOSTS: int = 3
const DASH_GHOST_LIFE: float = 0.22
const DASH_LEAN_PITCH: float = 0.628 # 36 degrees aerodynamic sprint/dash lean
const HERO_POSE_DUR: float = 0.14

# Element & Meteor visual colors
const COL_DEFAULT := Color(0.28, 0.94, 1.0)
const COL_FIRE := Color(1.0, 0.42, 0.08)
const COL_FROST := Color(0.45, 0.94, 1.0)
const COL_LIGHTNING := Color(0.76, 0.36, 1.0)
const COL_POISON := Color(0.24, 0.96, 0.34)
const COL_VOID := Color(0.70, 0.44, 1.0)
const COL_METEOR := Color(1.0, 0.80, 0.16)

var _built: bool = false
var _char_mat: ShaderMaterial
var _glow_core_mat: StandardMaterial3D
var _bat_band_mat: StandardMaterial3D
var _visor_mat: StandardMaterial3D
var _smear_mat: StandardMaterial3D
var _bunt_mat: StandardMaterial3D
var _bar_mats: Array[StandardMaterial3D] = []

# Articulated skeleton pivots
var _pelvis: Node3D
var _torso: Node3D
var _head: Node3D
var _pack_pivot: Node3D
var _l_hip: Node3D
var _l_knee: Node3D
var _r_hip: Node3D
var _r_knee: Node3D
var _l_shoulder: Node3D
var _l_elbow: Node3D
var _r_shoulder: Node3D
var _r_elbow: Node3D
var _bat_arm_pivot: Node3D
var _bat_tip_marker: Node3D
var _smear_horiz: MeshInstance3D
var _smear_vert: MeshInstance3D
var _bunt_barrier: MeshInstance3D
var _charge_ring: MeshInstance3D
var _charge_ring_mat: StandardMaterial3D
var _bat_mesh_inst: MeshInstance3D
var _bat_tier_meshes: Array[ArrayMesh] = []
var _bat_band_inst: MeshInstance3D
var _bat_inlay_y_inst: MeshInstance3D
var _bat_inlay_z_inst: MeshInstance3D
var _sledge_inst: MeshInstance3D
var _racket_root: Node3D
var _racket_strings_mat: StandardMaterial3D
var _gauntlet_r_root: Node3D
var _gauntlet_l_root: Node3D
var _bulldozer_pauldrons: MeshInstance3D
var _ace_visor_root: Node3D
var _alchemist_vials_root: Node3D
var _weapon_archetype: int = 0
var _character_id: String = "slugger"
var _armor_addon_inst: MeshInstance3D
var _armor_tier_meshes: Array[ArrayMesh] = []
var _helmet_crest_inst: MeshInstance3D
var _helmet_crest_mat: StandardMaterial3D
var _visual_tier: int = 0

# Procedural animation state
var _time: float = 0.0
var _charge_ratio: float = 0.0
var _stride_phase: float = 0.0
var _lean_pitch: float = 0.0
var _lean_roll: float = 0.0
var _squash_y: float = 1.0
var _squash_vel: float = 0.0
var _was_grounded: bool = true
var _was_dashing: bool = false
var _last_dither_alpha: float = 1.0
var _last_visual_tier: int = -1
var _last_charge_bars: int = -1
var _dash_dust_timer: float = 0.0
var _step_dust_side: int = 0
var _hero_pose_timer: float = 0.0
var _hero_pose_meteor: bool = false
var _land_crouch_t: float = 0.0
var _dash_ghosts: Array[MeshInstance3D] = []
var _dash_ghost_mats: Array[StandardMaterial3D] = []
var _dash_ghost_age: PackedFloat32Array = PackedFloat32Array()
var _dash_ghost_cursor: int = 0
var _dash_ghost_cd: float = 0.0
var _last_accent_col: Color = COL_DEFAULT
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_ensure_built()


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_rng.randomize()
	_setup_materials()
	_build_skeleton_and_meshes()


func _setup_materials() -> void:
	var shader_res: Resource = load("res://shaders/voxel_teardown.gdshader")
	if shader_res is Shader:
		_char_mat = ShaderMaterial.new()
		_char_mat.shader = shader_res as Shader
		_char_mat.set_shader_parameter("u_use_local_voxel_space", true)
		_char_mat.set_shader_parameter("u_voxel_size", SUB_VOXEL)
		_char_mat.set_shader_parameter("u_bevel_strength", 0.28)
		_char_mat.set_shader_parameter("u_ao_strength", 0.92)
		_char_mat.set_shader_parameter("u_dither_alpha", 1.0)

	_glow_core_mat = StandardMaterial3D.new()
	_glow_core_mat.albedo_color = COL_DEFAULT
	_glow_core_mat.emission_enabled = true
	_glow_core_mat.emission = COL_DEFAULT
	_glow_core_mat.emission_energy_multiplier = 2.6
	_glow_core_mat.roughness = 0.14

	_bat_band_mat = StandardMaterial3D.new()
	_bat_band_mat.albedo_color = COL_DEFAULT
	_bat_band_mat.emission_enabled = true
	_bat_band_mat.emission = COL_DEFAULT
	_bat_band_mat.emission_energy_multiplier = 2.8
	_bat_band_mat.roughness = 0.18

	_visor_mat = StandardMaterial3D.new()
	_visor_mat.albedo_color = COL_DEFAULT
	_visor_mat.emission_enabled = true
	_visor_mat.emission = COL_DEFAULT
	_visor_mat.emission_energy_multiplier = 2.2
	_visor_mat.roughness = 0.12

	_bar_mats.clear()
	for _i: int in range(3):
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(0.16, 0.20, 0.26)
		bm.emission_enabled = true
		bm.emission = COL_DEFAULT
		bm.emission_energy_multiplier = 0.0
		bm.roughness = 0.25
		_bar_mats.append(bm)

	_smear_mat = StandardMaterial3D.new()
	_smear_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_smear_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_smear_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_smear_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_smear_mat.vertex_color_use_as_albedo = true
	_smear_mat.albedo_color = Color(0.35, 0.95, 1.0, 0.0)

	_bunt_mat = StandardMaterial3D.new()
	_bunt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bunt_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bunt_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_bunt_mat.albedo_color = Color(0.28, 0.90, 1.0, 0.36)

	_charge_ring_mat = StandardMaterial3D.new()
	_charge_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_charge_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_charge_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_charge_ring_mat.albedo_color = Color(1.0, 0.86, 0.24, 0.0)


func _build_skeleton_and_meshes() -> void:
	var pal: Dictionary = {
		"jacket": Color(0.16, 0.25, 0.40),
		"jacket_dark": Color(0.11, 0.17, 0.28),
		"jacket_trim": Color(0.96, 0.76, 0.22),
		"cream": Color(0.94, 0.91, 0.84),
		"belt": Color(0.18, 0.14, 0.12),
		"buckle": Color(0.95, 0.78, 0.24),
		"pants": Color(0.80, 0.78, 0.73),
		"pad": Color(0.22, 0.26, 0.34),
		"boot": Color(0.15, 0.16, 0.20),
		"sole": Color(0.92, 0.40, 0.14),
		"helmet": Color(0.14, 0.24, 0.40),
		"helmet_stripe": Color(0.98, 0.80, 0.24),
		"skin": Color(0.86, 0.69, 0.54),
		"wrap": Color(0.92, 0.90, 0.86),
		"glove": Color(0.18, 0.19, 0.24),
		"steel": Color(0.58, 0.62, 0.68),
		"pipe": Color(0.42, 0.46, 0.52),
		"brass": Color(0.92, 0.72, 0.24),
	}

	_pelvis = Node3D.new()
	_pelvis.name = "PelvisPivot"
	_pelvis.position = Vector3(0.0, 0.76, 0.0)
	add_child(_pelvis)

	_build_torso_and_armor(pal)
	_build_head_and_visor(pal)
	_build_backpack_and_charge_bars(pal)
	_build_legs(pal)
	_build_arms_and_bat(pal)
	_build_archetype_weapons_and_gear(pal)

	# Rising golden-cyan octagonal power aura ring while holding LMB Cataclysm Charge
	var ch_torus := TorusMesh.new()
	ch_torus.inner_radius = 0.72
	ch_torus.outer_radius = 0.88
	ch_torus.rings = 8
	ch_torus.ring_segments = 4
	_charge_ring = MeshInstance3D.new()
	_charge_ring.name = "ChargeAuraRing"
	_charge_ring.mesh = ch_torus
	_charge_ring.material_override = _charge_ring_mat
	_charge_ring.position = Vector3(0.0, 0.12, 0.0)
	_charge_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_charge_ring.visible = false
	add_child(_charge_ring)
	_build_dash_ghosts()


func _build_dash_ghosts() -> void:
	_dash_ghosts.clear()
	_dash_ghost_mats.clear()
	_dash_ghost_age.resize(MAX_DASH_GHOSTS)
	_dash_ghost_age.fill(DASH_GHOST_LIFE + 1.0)
	var ghost_box := BoxMesh.new()
	ghost_box.size = Vector3(0.62, 1.48, 0.44)
	for i: int in range(MAX_DASH_GHOSTS):
		var gm := StandardMaterial3D.new()
		gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		gm.albedo_color = Color(0.28, 0.94, 1.0, 0.0)
		var mi := MeshInstance3D.new()
		mi.name = "DashGhost_%d" % i
		mi.mesh = ghost_box
		mi.material_override = gm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.top_level = true
		mi.visible = false
		add_child(mi)
		_dash_ghosts.append(mi)
		_dash_ghost_mats.append(gm)


func _build_torso_and_armor(pal: Dictionary) -> void:
	var col_jacket: Color = pal["jacket"]
	var col_jacket_dark: Color = pal["jacket_dark"]
	var col_jacket_trim: Color = pal["jacket_trim"]
	var col_cream: Color = pal["cream"]
	var col_belt: Color = pal["belt"]
	var col_buckle: Color = pal["buckle"]
	var col_pad: Color = pal["pad"]
	var col_brass: Color = pal["brass"]

	_torso = Node3D.new()
	_torso.name = "TorsoPivot"
	_torso.position = Vector3(0.0, 0.04, 0.0)
	_pelvis.add_child(_torso)

	var torso_cells: Array = []
	for x: int in range(-3, 4):
		for z: int in range(-1, 2):
			if abs(x) == 3 and abs(z) == 1:
				continue
			var c: Color = col_belt
			var st: int = 15
			if z == -1 and abs(x) <= 1:
				c = col_buckle
				st = 3
			elif abs(x) == 3 and z == 0:
				c = col_pad
			torso_cells.append([x, 0, z, c, st, 0])
	for y: int in range(1, 7):
		for x: int in range(-3, 4):
			for z: int in range(-1, 2):
				if abs(x) == 3 and y <= 4:
					continue
				if abs(x) == 3 and abs(z) == 1:
					continue
				var c: Color = col_jacket
				var st: int = 15
				if abs(x) == 3 and y >= 5:
					c = col_pad if y == 5 else col_jacket_trim
					st = 3
				elif y == 6 and abs(x) <= 2:
					c = col_jacket_dark
				elif z == -1 and y >= 2 and y <= 5 and abs(x) <= 1:
					c = col_jacket_dark
					if y == 5 or (y == 4 and x == -1) or (y == 3 and x == 0) or (y == 2 and x == 1):
						c = col_cream
				elif z == 1 and y >= 2 and y <= 5 and abs(x) <= 1:
					c = col_jacket_trim if (y == 5 or (x == 0 and y >= 2)) else col_jacket_dark
				elif abs(x) == 2 and z == 0:
					c = col_cream if (y == 3 or y == 4) else col_jacket
				torso_cells.append([x, y, z, c, st, 0])
	for side: int in [-2, 2]:
		for y: int in range(2, 6):
			torso_cells.append([side, y, -2, col_brass if y == 4 else col_belt, 3 if y == 4 else 15, 0])
	for x: int in range(-1, 2):
		for z: int in range(-1, 2):
			if x == 0 and z == 0:
				continue
			torso_cells.append([x, 7, z, col_cream if z == -1 else col_jacket_dark, 15, 0])
	_add_voxel_limb(_torso, "TorsoMesh", torso_cells, Vector3(0.0, 0.01, 0.0))

	_armor_tier_meshes.clear()
	for t: int in range(6):
		var a_cells: Array = UpgradeTierVisualsScript.build_player_armor_addon_cells(t)
		_armor_tier_meshes.append(_build_voxel_limb_mesh(a_cells, SUB_VOXEL) if not a_cells.is_empty() else ArrayMesh.new())
	_armor_addon_inst = MeshInstance3D.new()
	_armor_addon_inst.name = "ArmorTierAddon"
	_armor_addon_inst.mesh = _armor_tier_meshes[0]
	if _char_mat != null:
		_armor_addon_inst.material_override = _char_mat
	_armor_addon_inst.position = Vector3(0.0, 0.01, 0.0)
	_armor_addon_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_armor_addon_inst.visible = false
	_torso.add_child(_armor_addon_inst)


func _build_head_and_visor(pal: Dictionary) -> void:
	var col_helmet: Color = pal["helmet"]
	var col_helmet_stripe: Color = pal["helmet_stripe"]
	var col_skin: Color = pal["skin"]
	var col_jacket_dark: Color = pal["jacket_dark"]
	var col_glove: Color = pal["glove"]
	var col_cream: Color = pal["cream"]
	var col_brass: Color = pal["brass"]

	_head = Node3D.new()
	_head.name = "HeadPivot"
	_head.position = Vector3(0.0, 0.66, 0.0)
	_torso.add_child(_head)

	var head_cells: Array = []
	for y: int in range(0, 5):
		for x: int in range(-2, 3):
			for z: int in range(-2, 3):
				if y == 4 and (abs(x) == 2 or abs(z) == 2):
					continue
				if y == 3 and abs(x) == 2 and abs(z) == 2:
					continue
				if y == 0 and abs(x) == 2 and z < 0:
					continue
				var is_helmet: bool = (y >= 1) or (z >= 1) or (x == -2 and y == 1 and z >= -1)
				var c: Color = col_helmet if is_helmet else col_skin
				if is_helmet and x == 0 and (y >= 3 or z == 2):
					c = col_helmet_stripe
				elif y == 0 and z == 2:
					c = col_jacket_dark
				elif y == 1 and z < 0:
					c = col_glove
				elif x == -2 and y == 0 and z == 0:
					c = col_helmet
				elif y == 1 and z == 2 and abs(x) <= 1:
					c = col_cream
				head_cells.append([x, y, z, c, 15, 0])
	for side: int in [-1, 1]:
		for y: int in range(1, 3):
			head_cells.append([3 * side, y, 0, col_brass if y == 1 else col_jacket_dark, 3, 0])
		head_cells.append([3 * side, 1, 1, col_helmet, 15, 0])
	for x: int in range(-2, 3):
		head_cells.append([x, 2, -3, col_helmet, 15, 0])
		if abs(x) <= 1:
			head_cells.append([x, 2, -4, col_helmet_stripe if x == 0 else col_helmet, 15, 0])
	# Rear stripe wraps into vented ear guards.
	for side: int in [-1,1]:
		head_cells.append([side*3,0,0,col_helmet,3,0])
		head_cells.append([side*3,0,-1,col_helmet_stripe,3,0])
		head_cells.append([side*3,1,-1,col_jacket_dark,3,0])
		head_cells.append([side,1,3,col_jacket_dark,3,0])
		head_cells.append([side,0,3,col_brass,3,0])
	_add_voxel_limb(_head, "HelmetMesh", head_cells, Vector3(0.0, 0.02, 0.0))

	var visor_mi := MeshInstance3D.new()
	visor_mi.name = "HelmetVisor"
	var visor_box := BoxMesh.new()
	visor_box.size = Vector3(SUB_VOXEL * 3.7, SUB_VOXEL * 0.68, SUB_VOXEL * 0.50)
	visor_mi.mesh = visor_box
	visor_mi.material_override = _visor_mat
	visor_mi.position = Vector3(0.0, SUB_VOXEL * 1.0, -SUB_VOXEL * 2.65)
	visor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_head.add_child(visor_mi)

	_helmet_crest_mat = StandardMaterial3D.new()
	_helmet_crest_mat.albedo_color = UpgradeTierVisualsScript.get_tier_accent(2)
	_helmet_crest_mat.metallic = 0.65
	_helmet_crest_mat.roughness = 0.24
	_helmet_crest_mat.emission_enabled = true
	_helmet_crest_mat.emission = UpgradeTierVisualsScript.get_tier_accent(2)
	_helmet_crest_mat.emission_energy_multiplier = 1.4
	var crest_box := BoxMesh.new()
	crest_box.size = Vector3(SUB_VOXEL * 0.95, SUB_VOXEL * 1.55, SUB_VOXEL * 4.4)
	_helmet_crest_inst = MeshInstance3D.new()
	_helmet_crest_inst.name = "HelmetTierCrest"
	_helmet_crest_inst.mesh = crest_box
	_helmet_crest_inst.material_override = _helmet_crest_mat
	_helmet_crest_inst.position = Vector3(0.0, SUB_VOXEL * 4.75, SUB_VOXEL * 0.15)
	_helmet_crest_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_helmet_crest_inst.visible = false
	_head.add_child(_helmet_crest_inst)


func _build_backpack_and_charge_bars(pal: Dictionary) -> void:
	var col_brass: Color = pal["brass"]
	var col_jacket_dark: Color = pal["jacket_dark"]
	var col_steel: Color = pal["steel"]
	var col_pipe: Color = pal["pipe"]
	var col_sole: Color = pal["sole"]

	_pack_pivot = Node3D.new()
	_pack_pivot.name = "ElementalPack"
	_pack_pivot.position = Vector3(0.0, 0.34, 0.20)
	_torso.add_child(_pack_pivot)

	var pack_cells: Array = []
	for y_cap: int in [-3, 3]:
		for x: int in range(-2, 3):
			for z: int in range(0, 3):
				if abs(x) == 2 and z == 2:
					continue
				pack_cells.append([x, y_cap, z, col_brass if abs(x) < 2 else col_jacket_dark, 3, 0])
	for y: int in range(-2, 3):
		pack_cells.append([-2, y, 0, col_steel, 3, 0])
		pack_cells.append([2, y, 0, col_steel, 3, 0])
		pack_cells.append([-2, y, 1, col_pipe, 3, 0])
		pack_cells.append([2, y, 1, col_pipe, 3, 0])
		for side: int in [-2, 2]:
			pack_cells.append([side, y, 2, col_brass if abs(y) == 2 else col_jacket_dark, 3, 0])
			if abs(y) < 2:
				pack_cells.append([side + signi(side), y, 1, col_sole if y == 0 else col_pipe, 3, 0])
	for s: int in [-2, 2]:
		pack_cells.append([s, 3, -1, col_pipe, 3, 0])
		pack_cells.append([s, 2, -1, col_pipe, 3, 0])
	_add_voxel_limb(_pack_pivot, "PackFrameMesh", pack_cells, Vector3.ZERO)

	var core_mi := MeshInstance3D.new()
	core_mi.name = "PackElementCore"
	var core_box := BoxMesh.new()
	core_box.size = Vector3(SUB_VOXEL * 2.8, SUB_VOXEL * 4.8, SUB_VOXEL * 1.55)
	core_mi.mesh = core_box
	core_mi.material_override = _glow_core_mat
	core_mi.position = Vector3(0.0, 0.0, SUB_VOXEL * 0.72)
	core_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pack_pivot.add_child(core_mi)

	var bar_box := BoxMesh.new()
	bar_box.size = Vector3(SUB_VOXEL * 2.5, SUB_VOXEL * 0.55, SUB_VOXEL * 0.34)
	for b: int in range(3):
		var bar_mi := MeshInstance3D.new()
		bar_mi.name = "ChargeBar_%d" % b
		bar_mi.mesh = bar_box
		bar_mi.material_override = _bar_mats[b]
		bar_mi.position = Vector3(0.0, (float(b) - 1.0) * SUB_VOXEL * 1.15, SUB_VOXEL * 1.65)
		bar_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_pack_pivot.add_child(bar_mi)


func _build_legs(pal: Dictionary) -> void:
	var col_pad: Color = pal["pad"]
	var col_pants: Color = pal["pants"]
	var col_cream: Color = pal["cream"]
	var col_boot: Color = pal["boot"]
	var col_sole: Color = pal["sole"]

	var thigh_cells: Array = []
	for y: int in range(-4, 1):
		for x: int in range(0, 2):
			for z: int in range(0, 2):
				thigh_cells.append([x, y, z, col_pad if (y == -4 and z == 0) else col_pants, 15, 0])

	var shin_cells: Array = []
	for y: int in range(-4, 1):
		for x: int in range(0, 2):
			for z: int in range(0, 2):
				var c: Color = col_cream if y == -2 else (col_boot if y == -3 else (col_sole if y == -4 else col_pants))
				shin_cells.append([x, y, z, c, 15, 0])
	for x: int in range(2):
		shin_cells.append([x, -1, -1, col_pad, 3, 0])
		shin_cells.append([x, -3, -2, col_boot, 15, 0])
		shin_cells.append([x, -3, 2, col_boot, 15, 0])
		shin_cells.append([x, -3, -1, col_boot, 15, 0])
		shin_cells.append([x, -4, -1, col_sole, 15, 0])
		shin_cells.append([x, -4, -2, col_sole, 15, 0])

		shin_cells.append([x,-2,-1,col_cream,15,0])
		shin_cells.append([x,-4,2,col_sole,15,0])
		shin_cells.append([x,-3,-3,col_cream,15,0])
		shin_cells.append([x,-4,-3,col_boot,15,0])
	var leg_mesh_off := Vector3(-SUB_VOXEL * 0.5, 0.0, -SUB_VOXEL * 0.5)
	_l_hip = Node3D.new()
	_l_hip.name = "LeftHipPivot"
	_l_hip.position = Vector3(-0.15, -0.02, 0.0)
	_pelvis.add_child(_l_hip)
	_add_voxel_limb(_l_hip, "LeftThigh", thigh_cells, leg_mesh_off)

	_l_knee = Node3D.new()
	_l_knee.name = "LeftKneePivot"
	_l_knee.position = Vector3(0.0, -0.36, 0.0)
	_l_hip.add_child(_l_knee)
	_add_voxel_limb(_l_knee, "LeftShinBoot", shin_cells, leg_mesh_off)

	_r_hip = Node3D.new()
	_r_hip.name = "RightHipPivot"
	_r_hip.position = Vector3(0.15, -0.02, 0.0)
	_pelvis.add_child(_r_hip)
	_add_voxel_limb(_r_hip, "RightThigh", thigh_cells, leg_mesh_off)

	_r_knee = Node3D.new()
	_r_knee.name = "RightKneePivot"
	_r_knee.position = Vector3(0.0, -0.36, 0.0)
	_r_hip.add_child(_r_knee)
	_add_voxel_limb(_r_knee, "RightShinBoot", shin_cells, leg_mesh_off)


func _build_arms_and_bat(pal: Dictionary) -> void:
	var col_jacket: Color = pal["jacket"]
	var col_jacket_trim: Color = pal["jacket_trim"]
	var col_cream: Color = pal["cream"]
	var col_skin: Color = pal["skin"]
	var col_wrap: Color = pal["wrap"]
	var col_glove: Color = pal["glove"]

	var upper_arm_cells: Array = []
	for y: int in range(-3, 1):
		for x: int in range(0, 2):
			for z: int in range(0, 2):
				var c: Color = col_jacket_trim if y == 0 else (col_cream if y in [-1, -3] else col_jacket)
				upper_arm_cells.append([x, y, z, c, 15, 0])

	var forearm_cells: Array = []
	for y: int in range(-4, 0):
		for x: int in range(0, 2):
			for z: int in range(0, 2):
				var c: Color = col_wrap if y == -2 else (col_glove if y <= -3 else col_skin)
				forearm_cells.append([x, y, z, c, 15, 0])

	# Striped shoulder caps and curled fingers travel with each elbow.
	for x in range(2):
		for z in [-1,2]:
			upper_arm_cells.append([x,0,z,col_jacket_trim,3,0])
			upper_arm_cells.append([x,-1,z,col_jacket,3,0])
		forearm_cells.append([x,-4,-1,col_glove,15,0])
		forearm_cells.append([x,-3,-1,col_jacket_trim,15,0])
	forearm_cells.append([0,-3,2,col_glove,15,0])
	var arm_off := Vector3(-SUB_VOXEL * 0.5, 0.0, -SUB_VOXEL * 0.5)
	_r_shoulder = Node3D.new()
	_r_shoulder.name = "RightShoulderPivot"
	_r_shoulder.position = Vector3(0.37, 0.50, 0.0)
	_torso.add_child(_r_shoulder)
	_add_voxel_limb(_r_shoulder, "RightUpperArm", upper_arm_cells, arm_off)

	_r_elbow = Node3D.new()
	_r_elbow.name = "RightElbowPivot"
	_r_elbow.position = Vector3(0.0, -0.26, 0.0)
	_r_shoulder.add_child(_r_elbow)
	_add_voxel_limb(_r_elbow, "RightForearm", forearm_cells, arm_off)

	_l_shoulder = Node3D.new()
	_l_shoulder.name = "LeftShoulderPivot"
	_l_shoulder.position = Vector3(-0.37, 0.50, 0.0)
	_torso.add_child(_l_shoulder)
	_add_voxel_limb(_l_shoulder, "LeftUpperArm", upper_arm_cells, arm_off)

	_l_elbow = Node3D.new()
	_l_elbow.name = "LeftElbowPivot"
	_l_elbow.position = Vector3(0.0, -0.26, 0.0)
	_l_shoulder.add_child(_l_elbow)
	_add_voxel_limb(_l_elbow, "LeftForearm", forearm_cells, arm_off)

	_bat_arm_pivot = Node3D.new()
	_bat_arm_pivot.name = "BatArmPivot"
	_bat_arm_pivot.position = Vector3(0.28, 0.36, -0.18)
	_torso.add_child(_bat_arm_pivot)

	_bat_tier_meshes.clear()
	for t: int in range(6):
		_bat_tier_meshes.append(_build_voxel_limb_mesh(UpgradeTierVisualsScript.build_player_bat_cells(t), SUB_VOXEL))
	_bat_mesh_inst = MeshInstance3D.new()
	_bat_mesh_inst.name = "VoxelBatMesh"
	_bat_mesh_inst.mesh = _bat_tier_meshes[0]
	if _char_mat != null:
		_bat_mesh_inst.material_override = _char_mat
	_bat_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_bat_arm_pivot.add_child(_bat_mesh_inst)

	_bat_band_inst = MeshInstance3D.new()
	_bat_band_inst.name = "BatSweetSpotBand"
	var band_box := BoxMesh.new()
	band_box.size = Vector3(SUB_VOXEL * 3.05, SUB_VOXEL * 3.15, SUB_VOXEL * 3.15)
	_bat_band_inst.mesh = band_box
	_bat_band_inst.material_override = _bat_band_mat
	_bat_band_inst.position = Vector3(SUB_VOXEL * 17.0, 0.0, 0.0)
	_bat_band_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_bat_arm_pivot.add_child(_bat_band_inst)

	var inlay_box_y := BoxMesh.new()
	inlay_box_y.size = Vector3(SUB_VOXEL * 8.4, SUB_VOXEL * 3.22, SUB_VOXEL * 0.62)
	_bat_inlay_y_inst = MeshInstance3D.new()
	_bat_inlay_y_inst.name = "BatElemInlayY"
	_bat_inlay_y_inst.mesh = inlay_box_y
	_bat_inlay_y_inst.material_override = _bat_band_mat
	_bat_inlay_y_inst.position = Vector3(SUB_VOXEL * 16.8, 0.0, 0.0)
	_bat_inlay_y_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bat_arm_pivot.add_child(_bat_inlay_y_inst)

	var inlay_box_z := BoxMesh.new()
	inlay_box_z.size = Vector3(SUB_VOXEL * 8.4, SUB_VOXEL * 0.62, SUB_VOXEL * 3.22)
	_bat_inlay_z_inst = MeshInstance3D.new()
	_bat_inlay_z_inst.name = "BatElemInlayZ"
	_bat_inlay_z_inst.mesh = inlay_box_z
	_bat_inlay_z_inst.material_override = _bat_band_mat
	_bat_inlay_z_inst.position = Vector3(SUB_VOXEL * 16.8, 0.0, 0.0)
	_bat_inlay_z_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bat_arm_pivot.add_child(_bat_inlay_z_inst)

	_bat_tip_marker = Node3D.new()
	_bat_tip_marker.name = "BatTipMarker"
	_bat_tip_marker.position = Vector3(SUB_VOXEL * 21.0, 0.0, 0.0)
	_bat_arm_pivot.add_child(_bat_tip_marker)

	_bunt_barrier = MeshInstance3D.new()
	_bunt_barrier.name = "BuntGuardBarrier"
	var bunt_box := BoxMesh.new()
	bunt_box.size = Vector3(2.15, 0.86, 0.12)
	_bunt_barrier.mesh = bunt_box
	_bunt_barrier.material_override = _bunt_mat
	_bunt_barrier.position = Vector3(0.0, 0.36, -0.78)
	_bunt_barrier.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bunt_barrier.visible = false
	_torso.add_child(_bunt_barrier)

	_smear_horiz = MeshInstance3D.new()
	_smear_horiz.name = "SwingSmearHoriz"
	_smear_horiz.mesh = _create_stepped_smear_mesh(0.95, 2.25, deg_to_rad(-25.0), deg_to_rad(145.0), 14)
	_smear_horiz.material_override = _smear_mat
	_smear_horiz.position = Vector3(0.12, 0.34, -0.22)
	_smear_horiz.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smear_horiz.visible = false
	_torso.add_child(_smear_horiz)

	_smear_vert = MeshInstance3D.new()
	_smear_vert.name = "SwingSmearVert"
	_smear_vert.mesh = _create_stepped_smear_mesh(0.95, 2.35, deg_to_rad(-45.0), deg_to_rad(125.0), 14)
	_smear_vert.material_override = _smear_mat
	_smear_vert.position = Vector3(0.18, 0.42, -0.22)
	_smear_vert.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	_smear_vert.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smear_vert.visible = false
	_torso.add_child(_smear_vert)


func _build_archetype_weapons_and_gear(pal: Dictionary) -> void:
	# 1. Bulldozer: Heavy Demolition Sledgehammer + broad hazard-striped industrial pauldrons
	_sledge_inst = _add_voxel_limb(_bat_arm_pivot, "VoxelSledgeMesh", _build_sledge_cells(pal), Vector3.ZERO)
	_sledge_inst.visible = false
	_bulldozer_pauldrons = _add_voxel_limb(_torso, "BulldozerPauldrons", _build_bulldozer_pauldron_cells(pal), Vector3(0.0, 0.01, 0.0))
	_bulldozer_pauldrons.visible = false

	# 2. Ace: High-Tech Power Racket + aerodynamic sleek visor & helmet speed-fins
	_racket_root = Node3D.new()
	_racket_root.name = "VoxelRacketRig"
	_racket_root.visible = false
	_bat_arm_pivot.add_child(_racket_root)
	_add_voxel_limb(_racket_root, "RacketFrameMesh", _build_racket_cells(pal), Vector3.ZERO)
	_racket_strings_mat = StandardMaterial3D.new()
	_racket_strings_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_racket_strings_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_racket_strings_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_racket_strings_mat.albedo_color = Color(0.32, 0.96, 1.0, 0.72)
	var str_plane := BoxMesh.new()
	str_plane.size = Vector3(SUB_VOXEL * 8.2, SUB_VOXEL * 5.8, SUB_VOXEL * 0.25)
	var str_mi := MeshInstance3D.new()
	str_mi.name = "RacketEnergyStrings"
	str_mi.mesh = str_plane
	str_mi.material_override = _racket_strings_mat
	str_mi.position = Vector3(SUB_VOXEL * 16.5, 0.0, 0.0)
	str_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_racket_root.add_child(str_mi)

	_ace_visor_root = Node3D.new()
	_ace_visor_root.name = "AceSleekVisorRig"
	_ace_visor_root.visible = false
	_head.add_child(_ace_visor_root)
	var wrap_box := BoxMesh.new()
	wrap_box.size = Vector3(SUB_VOXEL * 5.6, SUB_VOXEL * 1.15, SUB_VOXEL * 1.45)
	var wrap_mi := MeshInstance3D.new()
	wrap_mi.mesh = wrap_box
	wrap_mi.material_override = _visor_mat
	wrap_mi.position = Vector3(0.0, SUB_VOXEL * 1.35, -SUB_VOXEL * 2.35)
	wrap_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ace_visor_root.add_child(wrap_mi)
	var fin_box := BoxMesh.new()
	fin_box.size = Vector3(SUB_VOXEL * 0.55, SUB_VOXEL * 1.85, SUB_VOXEL * 3.4)
	for sx: float in [-1.0, 1.0]:
		var fin := MeshInstance3D.new()
		fin.mesh = fin_box
		fin.material_override = _bat_band_mat
		fin.position = Vector3(sx * SUB_VOXEL * 2.45, SUB_VOXEL * 3.55, SUB_VOXEL * 1.4)
		fin.rotation_degrees = Vector3(18.0, 0.0, -sx * 14.0)
		fin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ace_visor_root.add_child(fin)

	# 3. Alchemist: Twin Glowing Reactor Gauntlets + dual-element vial pack addons
	var g_cells: Array = _build_gauntlet_cells(pal)
	var g_core_box := BoxMesh.new()
	g_core_box.size = Vector3(SUB_VOXEL * 2.8, SUB_VOXEL * 1.8, SUB_VOXEL * 2.8)
	_gauntlet_r_root = _make_gauntlet_node(_r_elbow, "RightReactorGauntlet", g_cells, g_core_box)
	_gauntlet_l_root = _make_gauntlet_node(_l_elbow, "LeftReactorGauntlet", g_cells, g_core_box)

	_alchemist_vials_root = Node3D.new()
	_alchemist_vials_root.name = "AlchemistVials"
	_alchemist_vials_root.visible = false
	_pack_pivot.add_child(_alchemist_vials_root)
	var vial_box := BoxMesh.new()
	vial_box.size = Vector3(SUB_VOXEL * 1.35, SUB_VOXEL * 4.4, SUB_VOXEL * 1.35)
	for sx: float in [-1.0, 1.0]:
		var v_mi := MeshInstance3D.new()
		v_mi.mesh = vial_box
		v_mi.material_override = _glow_core_mat if sx < 0.0 else _bat_band_mat
		v_mi.position = Vector3(sx * SUB_VOXEL * 3.1, 0.0, SUB_VOXEL * 0.95)
		v_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_alchemist_vials_root.add_child(v_mi)


func _make_gauntlet_node(parent_elbow: Node3D, node_name: String, cells: Array, core_box: BoxMesh) -> Node3D:
	var root := Node3D.new()
	root.name = node_name
	root.position = Vector3(0.0, -SUB_VOXEL * 3.2, 0.0)
	root.visible = false
	parent_elbow.add_child(root)
	_add_voxel_limb(root, "GauntletShell", cells, Vector3(-SUB_VOXEL * 0.5, 0.0, -SUB_VOXEL * 0.5))
	var core := MeshInstance3D.new()
	core.mesh = core_box
	core.material_override = _bat_band_mat
	core.position = Vector3(0.0, -SUB_VOXEL * 1.2, 0.0)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(core)
	return root


func _build_sledge_cells(pal: Dictionary) -> Array:
	var cells: Array = []
	var steel: Color = pal["steel"]
	var pipe: Color = pal["pipe"]
	var hazard: Color = Color(0.98, 0.76, 0.12)
	var dark: Color = pal["jacket_dark"]
	for x: int in range(0, 21):
		cells.append([x, 0, 0, dark if x < 6 else pipe, 3, 0])
	for x: int in range(18, 24):
		for y: int in range(-4, 5):
			for z: int in range(-2, 3):
				if abs(y) == 4 and (abs(z) == 2 or x in [18, 23]):
					continue
				var c: Color = hazard if (abs(y) == 3 and (x + z) % 2 == 0) else (steel if abs(y) >= 3 else dark)
				cells.append([x, y, z, c, 3, 0])
	return cells


func _build_bulldozer_pauldron_cells(pal: Dictionary) -> Array:
	var cells: Array = []
	var hazard: Color = Color(0.98, 0.74, 0.10)
	var steel: Color = pal["steel"]
	var dark: Color = pal["jacket_dark"]
	for sx: int in [-1, 1]:
		for dx: int in range(3, 6):
			for y: int in range(4, 8):
				for z: int in range(-2, 3):
					if dx == 5 and abs(z) == 2:
						continue
					var c: Color = hazard if (y == 6 or (y == 5 and (dx + z) % 2 == 0)) else (steel if y >= 5 else dark)
					cells.append([sx * dx, y, z, c, 3, 0])
	for x: int in range(-2, 3):
		cells.append([x, 5, -2, steel, 3, 0])
		cells.append([x, 4, -2, hazard if abs(x) == 1 else dark, 3, 0])
	return cells


func _build_racket_cells(pal: Dictionary) -> Array:
	var cells: Array = []
	var frame: Color = Color(0.94, 0.96, 1.0)
	var trim: Color = Color(0.18, 0.88, 1.0)
	var grip: Color = pal["glove"]
	for x: int in range(0, 8):
		cells.append([x, 0, 0, grip if x < 6 else frame, 15, 0])
	for t: int in range(0, 4):
		cells.append([8 + t, 1 + t, 0, trim if t == 2 else frame, 3, 0])
		cells.append([8 + t, -(1 + t), 0, trim if t == 2 else frame, 3, 0])
	for x: int in range(12, 22):
		for y: int in [-4, 4]:
			cells.append([x, y, 0, trim if (x == 16 or x == 17) else frame, 3, 0])
	for y: int in range(-3, 4):
		cells.append([22, y, 0, frame, 3, 0])
		cells.append([11, y, 0, frame, 3, 0])
	return cells


func _build_gauntlet_cells(pal: Dictionary) -> Array:
	var cells: Array = []
	var brass: Color = pal["brass"]
	var dark: Color = Color(0.14, 0.16, 0.22)
	for x: int in range(-1, 3):
		for y: int in range(-3, 2):
			for z: int in range(-1, 3):
				if (x in [-1, 2]) and (z in [-1, 2]) and y == 1:
					continue
				var c: Color = brass if (y == 1 or y == -3 or (x in [-1, 2] and z == 0)) else dark
				cells.append([x, y, z, c, 3, 0])
	return cells


func reset_pose(world_pos: Vector3, yaw: float) -> void:
	_ensure_built()
	position = world_pos
	rotation = Vector3(0.0, yaw, 0.0)
	_stride_phase = 0.0
	_lean_pitch = 0.0
	_lean_roll = 0.0
	_squash_y = 1.0
	_squash_vel = 0.0
	_was_grounded = true
	_was_dashing = false
	_smear_horiz.visible = false
	_smear_vert.visible = false
	_bunt_barrier.visible = false
	_charge_ratio = 0.0
	_hero_pose_timer = 0.0
	_land_crouch_t = 0.0
	_dash_ghost_cd = 0.0
	for i: int in range(_dash_ghosts.size()):
		_dash_ghost_age[i] = DASH_GHOST_LIFE + 1.0
		_dash_ghosts[i].visible = false
	if _charge_ring != null:
		_charge_ring.visible = false
	set_camera_distance_fade(1.0)


func trigger_hero_hit_pose(is_meteor: bool = false, debris_vfx: DebrisVfx = null) -> void:
	_ensure_built()
	_hero_pose_timer = HERO_POSE_DUR
	_hero_pose_meteor = is_meteor
	_squash_y = 1.12 if is_meteor else 1.08
	if debris_vfx != null:
		var ring_col: Color = COL_METEOR if is_meteor else Color(1.0, 0.90, 0.24, 0.96)
		debris_vfx.emit_feet_shockwave(global_position, ring_col)


func get_active_dash_ghost_count() -> int:
	var n: int = 0
	for g: MeshInstance3D in _dash_ghosts:
		if g.visible:
			n += 1
	return n


func set_charge_ratio(ratio: float) -> void:
	_ensure_built()
	_charge_ratio = clampf(ratio, 0.0, 1.0)


func set_visual_tier(tier: int) -> void:
	_ensure_built()
	var t: int = clampi(tier, 0, 5)
	if t == _visual_tier:
		return
	_visual_tier = t
	if _bat_mesh_inst != null and t < _bat_tier_meshes.size():
		_bat_mesh_inst.mesh = _bat_tier_meshes[t]
	if _armor_addon_inst != null and t < _armor_tier_meshes.size():
		_armor_addon_inst.mesh = _armor_tier_meshes[t]
		_armor_addon_inst.visible = t >= 1 and _weapon_archetype != 1
	if _helmet_crest_inst != null:
		_helmet_crest_inst.visible = (t >= 2)
		if t >= 2:
			var accent: Color = UpgradeTierVisualsScript.get_tier_accent(t)
			_helmet_crest_mat.albedo_color = accent
			_helmet_crest_mat.emission = accent
			_helmet_crest_mat.emission_energy_multiplier = 1.2 + float(t - 2) * 0.65
			var sc_y: float = 1.0 + float(t - 2) * 0.22
			_helmet_crest_inst.scale = Vector3(1.0, sc_y, 1.0)


func get_visual_tier() -> int:
	return _visual_tier


func set_weapon_archetype(archetype: int, char_id: String = "slugger") -> void:
	_ensure_built()
	var arch: int = clampi(archetype, 0, 3)
	var cid: String = char_id if not char_id.is_empty() else "slugger"
	if arch == _weapon_archetype and cid == _character_id:
		return
	_weapon_archetype = arch
	_character_id = cid
	var is_bat: bool = (arch == 0)
	var is_sledge: bool = (arch == 1)
	var is_racket: bool = (arch == 2)
	var is_gauntlets: bool = (arch == 3)
	if _bat_mesh_inst != null:
		_bat_mesh_inst.visible = is_bat
	if _bat_band_inst != null:
		_bat_band_inst.visible = is_bat
	if _bat_inlay_y_inst != null:
		_bat_inlay_y_inst.visible = is_bat
	if _bat_inlay_z_inst != null:
		_bat_inlay_z_inst.visible = is_bat
	if _sledge_inst != null:
		_sledge_inst.visible = is_sledge
	if _bulldozer_pauldrons != null:
		_bulldozer_pauldrons.visible = is_sledge
	if _armor_addon_inst != null:
		_armor_addon_inst.visible = _visual_tier >= 1 and not is_sledge
	if _racket_root != null:
		_racket_root.visible = is_racket
	if _ace_visor_root != null:
		_ace_visor_root.visible = is_racket
	if _gauntlet_r_root != null:
		_gauntlet_r_root.visible = is_gauntlets
	if _gauntlet_l_root != null:
		_gauntlet_l_root.visible = is_gauntlets
	if _alchemist_vials_root != null:
		_alchemist_vials_root.visible = is_gauntlets
	# Distinct silhouette proportions per character
	scale = Vector3(1.12, 1.04, 1.12) if is_sledge else (Vector3(0.96, 1.03, 0.96) if is_racket else Vector3.ONE)


func get_weapon_archetype() -> int:
	return _weapon_archetype


func get_character_id() -> String:
	return _character_id


func sync_archetype_from_sim(sim: GameSim) -> void:
	if sim == null:
		return
	var arch: int = 0
	var cid: String = "slugger"
	if sim.economy != null:
		var spec: Dictionary = sim.economy.get_active_character_spec()
		if not spec.is_empty():
			arch = int(spec.get("archetype", 0))
			cid = str(spec.get("id", "slugger"))
	elif sim.weapon_solver != null and sim.weapon_solver.config != null:
		arch = int(sim.weapon_solver.config.archetype)
	set_weapon_archetype(arch, cid)


func set_camera_distance_fade(alpha: float) -> void:
	_ensure_built()
	var clamped: float = clampf(alpha, 0.15, 1.0)
	if absf(clamped - _last_dither_alpha) > 0.008:
		_last_dither_alpha = clamped
		if _char_mat != null:
			_char_mat.set_shader_parameter("u_dither_alpha", clamped)


func get_bat_tip_world_pos() -> Vector3:
	_ensure_built()
	return _bat_tip_marker.global_position


func get_serve_toss_world_pos() -> Vector3:
	_ensure_built()
	return global_position + Vector3(0.0, 1.25, 0.0) - global_basis.z * 1.15


func warm_up() -> void:
	_ensure_built()
	if _char_mat != null:
		_char_mat.set_shader_parameter("u_dither_alpha", 1.0)


func sync_from_sim(sim: GameSim, dt: float, debris_vfx: DebrisVfx = null) -> void:
	_ensure_built()
	if sim == null or sim.player == null or sim.player.state == null:
		return
	sync_archetype_from_sim(sim)

	var p: VoxelTypes.PlayerState = sim.player.state
	_time += dt

	# Smooth 120Hz -> 90/144Hz interpolation for zero micro-judder
	var vis_pos: Vector3 = p.pos
	if sim.phase == VoxelTypes.GamePhase.PLAYING and sim.hitstop_timer <= 0.0:
		var frac: float = clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
		vis_pos = p.prev_pos.lerp(p.pos, frac)
	position = vis_pos
	rotation = Vector3(0.0, p.aim_yaw, 0.0)

	# Detect dash & jump/land transitions for juicy squash/stretch + voxel boot-dust + afterimages
	if p.dashing and not _was_dashing:
		_squash_y = 0.84
		_dash_dust_timer = 0.0
		_dash_ghost_cd = 0.0
		_spawn_dash_ghost(vis_pos)
		if debris_vfx != null:
			var dash_dir := Vector3(p.vel.x, 0.0, p.vel.z)
			if dash_dir.length_squared() < 0.01:
				dash_dir = -global_basis.z
			debris_vfx.spawn_boot_dust(vis_pos, dash_dir.normalized(), 8, true)
	elif not p.grounded and _was_grounded and p.vel.y > 1.5:
		# Takeoff spring stretch + upward burst
		_squash_y = 1.18
		_land_crouch_t = 0.0
		if debris_vfx != null:
			debris_vfx.spawn_boot_dust(vis_pos, Vector3.ZERO, 6, false)
	elif p.grounded and not _was_grounded:
		# Crisp landing compression squash + boot dust puff
		_squash_y = 0.74
		_land_crouch_t = 0.16
		if debris_vfx != null:
			debris_vfx.spawn_boot_dust(vis_pos, Vector3.ZERO, 8, false)

	if p.dashing:
		_dash_ghost_cd -= dt
		if _dash_ghost_cd <= 0.0:
			_dash_ghost_cd = 0.055
			_spawn_dash_ghost(vis_pos)
		if debris_vfx != null:
			_dash_dust_timer -= dt
			if _dash_dust_timer <= 0.0:
				_dash_dust_timer = 0.045
				debris_vfx.spawn_boot_dust(vis_pos, Vector3(p.vel.x, 0.0, p.vel.z).normalized(), 3, false)

	_tick_dash_ghosts(dt)
	_hero_pose_timer = maxf(0.0, _hero_pose_timer - dt)
	_land_crouch_t = maxf(0.0, _land_crouch_t - dt)
	_was_grounded = p.grounded
	_was_dashing = p.dashing

	# Critically-damped squash/stretch spring back to 1.0
	var sq_force: float = (1.0 - _squash_y) * 185.0 - _squash_vel * 18.0
	_squash_vel += sq_force * dt
	_squash_y = clampf(_squash_y + _squash_vel * dt, 0.72, 1.24)
	var inv_xz: float = 1.0 / sqrt(maxf(0.5, _squash_y))
	_pelvis.scale = Vector3(inv_xz, _squash_y, inv_xz)

	# Project horizontal velocity into character local space (forward = -Z, right = +X)
	var local_vel: Vector3 = global_basis.inverse() * Vector3(p.vel.x, 0.0, p.vel.z)
	var horiz_speed: float = Vector2(p.vel.x, p.vel.z).length()
	var move_ratio: float = clampf(horiz_speed / 11.5, 0.0, 1.4)

	# Velocity lean (aggressive 36 deg forward aerodynamic lean during dash!)
	var target_pitch: float = clampf(-local_vel.z * 0.028, -0.36, 0.42)
	var target_roll: float = clampf(-local_vel.x * 0.026, -0.34, 0.34)
	if p.dashing:
		target_pitch = DASH_LEAN_PITCH
		target_roll = clampf(-local_vel.x * 0.032, -0.44, 0.44)
	var lean_t: float = clampf(dt * 15.0, 0.0, 1.0)
	_lean_pitch = lerpf(_lean_pitch, target_pitch, lean_t)
	_lean_roll = lerpf(_lean_roll, target_roll, lean_t)

	_sync_lower_body_pose(sim, p, vis_pos, horiz_speed, move_ratio, dt, debris_vfx)
	_sync_upper_body_swing(sim, p, horiz_speed, move_ratio)
	_sync_charge_aura()


func _spawn_dash_ghost(world_pos: Vector3) -> void:
	if _dash_ghosts.is_empty():
		return
	var idx: int = _dash_ghost_cursor
	_dash_ghost_cursor = (_dash_ghost_cursor + 1) % MAX_DASH_GHOSTS
	var g: MeshInstance3D = _dash_ghosts[idx]
	var gm: StandardMaterial3D = _dash_ghost_mats[idx]
	var b := Basis(Vector3.UP, rotation.y) * Basis(Vector3.RIGHT, DASH_LEAN_PITCH * 0.85)
	g.global_transform = Transform3D(b, world_pos + Vector3(0.0, 0.92, 0.0))
	gm.albedo_color = Color(_last_accent_col.r, _last_accent_col.g, _last_accent_col.b, 0.48)
	_dash_ghost_age[idx] = 0.0
	g.visible = true


func _tick_dash_ghosts(dt: float) -> void:
	for i: int in range(_dash_ghosts.size()):
		if not _dash_ghosts[i].visible:
			continue
		_dash_ghost_age[i] += dt
		var t: float = _dash_ghost_age[i] / DASH_GHOST_LIFE
		if t >= 1.0:
			_dash_ghosts[i].visible = false
			continue
		var c: Color = _dash_ghost_mats[i].albedo_color
		c.a = (1.0 - t) * 0.46
		_dash_ghost_mats[i].albedo_color = c
		_dash_ghosts[i].scale = Vector3(1.0 - t * 0.14, 1.0 - t * 0.08, 1.0 - t * 0.14)


func _sync_lower_body_pose(
	sim: GameSim,
	p: VoxelTypes.PlayerState,
	vis_pos: Vector3,
	horiz_speed: float,
	move_ratio: float,
	dt: float,
	debris_vfx: DebrisVfx
) -> void:
	var pelvis_y: float = 0.76
	var pelvis_z: float = 0.0
	var hip_yaw: float = 0.0
	var land_dip: float = (_land_crouch_t / 0.16) * 0.14 if _land_crouch_t > 0.0 else 0.0

	if p.grounded:
		if horiz_speed > 0.45:
			var prev_sin: float = sin(_stride_phase)
			_stride_phase += horiz_speed * dt * 1.24
			var cur_sin: float = sin(_stride_phase)
			if debris_vfx != null and ((prev_sin <= 0.0 and cur_sin > 0.0) or (prev_sin >= 0.0 and cur_sin < 0.0)):
				if horiz_speed > 6.5:
					_step_dust_side = 1 - _step_dust_side
					var foot_off := Vector3(-0.15 if _step_dust_side == 0 else 0.15, 0.0, 0.0)
					debris_vfx.spawn_boot_dust(vis_pos + global_basis * foot_off, Vector3.ZERO, 2, false)
			var stride_amp: float = clampf(move_ratio, 0.30, 1.22) * 0.88
			_l_hip.rotation = Vector3(cur_sin * stride_amp, 0.0, 0.0)
			_r_hip.rotation = Vector3(-cur_sin * stride_amp, 0.0, 0.0)
			_l_knee.rotation = Vector3(maxf(0.0, -cur_sin) * 1.18 + 0.16 + land_dip * 1.8, 0.0, 0.0)
			_r_knee.rotation = Vector3(maxf(0.0, cur_sin) * 1.18 + 0.16 + land_dip * 1.8, 0.0, 0.0)
			pelvis_y = 0.74 + absf(cur_sin) * 0.105 * minf(move_ratio, 1.0) - land_dip
			hip_yaw = cur_sin * 0.14 * minf(move_ratio, 1.0)
		else:
			var breath: float = sin(_time * 3.0) * 0.015
			var charge_sink: float = _charge_ratio * 0.08
			pelvis_y = 0.74 - (0.10 if p.bunt_held else 0.03) - charge_sink - land_dip + breath
			var knee_bend: float = (0.48 if p.bunt_held else 0.24) + _charge_ratio * 0.30 + land_dip * 2.2
			# Back-foot stance shift while coiling charge
			var back_shift: float = _charge_ratio * 0.26
			_l_hip.rotation = Vector3(-knee_bend * 0.55 - back_shift * 0.4, 0.10, -0.08)
			_r_hip.rotation = Vector3(-knee_bend * 0.55 + back_shift * 0.5, -0.14 - back_shift * 0.4, 0.08)
			_l_knee.rotation = Vector3(knee_bend, 0.0, 0.0)
			_r_knee.rotation = Vector3(knee_bend + back_shift * 0.4, 0.0, 0.0)
	else:
		# Athletic tucked airborne pose with lead-knee drive
		var tuck: float = clampf(0.62 + p.vel.y * 0.035, 0.32, 1.02)
		_l_hip.rotation = Vector3(-tuck * 0.88, 0.0, -0.10)
		_r_hip.rotation = Vector3(-tuck * 0.42, 0.0, 0.10)
		_l_knee.rotation = Vector3(tuck * 1.28, 0.0, 0.0)
		_r_knee.rotation = Vector3(tuck * 0.92, 0.0, 0.0)
		pelvis_y = 0.80

	# Kinetic chain: hips fire first ahead of shoulders during swing + forward weight lunge
	if sim.swing_phase == VoxelTypes.SwingPhase.ACTIVE:
		var prog: float = clampf(sim.swing_progress, 0.0, 1.0)
		var hip_snap: float = 1.0 - pow(1.0 - minf(1.0, prog * 1.45), 3.0)
		hip_yaw += deg_to_rad(lerpf(-26.0, 34.0, hip_snap))
		pelvis_z = -0.18 * hip_snap
	elif _charge_ratio > 0.02:
		hip_yaw += deg_to_rad(-22.0 * _charge_ratio)
		pelvis_z = 0.10 * _charge_ratio
	elif _hero_pose_timer > 0.0:
		hip_yaw += deg_to_rad(30.0)
		pelvis_z = -0.16

	_pelvis.position = Vector3(0.0, pelvis_y, pelvis_z)
	_pelvis.rotation = Vector3(_lean_pitch * 0.52, hip_yaw, _lean_roll * 0.5)


func _sync_upper_body_swing(sim: GameSim, p: VoxelTypes.PlayerState, horiz_speed: float, move_ratio: float) -> void:
	var swing_prog: float = clampf(sim.swing_progress, 0.0, 1.0)
	var torso_yaw_deg: float = -26.0
	var bat_yaw_deg: float = -78.0
	var bat_pitch_deg: float = 10.0
	var bat_roll_deg: float = 32.0
	var smear_alpha: float = 0.0
	var is_air_slam: bool = p.air_slam or (not p.grounded and sim.swing_phase != VoxelTypes.SwingPhase.IDLE)
	var is_running_idle: bool = (
		p.grounded and horiz_speed > 0.8 and not p.bunt_held
		and sim.swing_phase == VoxelTypes.SwingPhase.IDLE and _charge_ratio <= 0.02 and _hero_pose_timer <= 0.0
	)

	if p.bunt_held and sim.swing_phase == VoxelTypes.SwingPhase.IDLE:
		torso_yaw_deg = 0.0; bat_yaw_deg = 0.0; bat_pitch_deg = 0.0; bat_roll_deg = 0.0
		_bat_arm_pivot.position = Vector3(-0.95, 0.34, -0.68)
		_bunt_barrier.visible = true
	else:
		_bunt_barrier.visible = false
		_bat_arm_pivot.position = Vector3(0.28, 0.36, -0.16)
		if _hero_pose_timer > 0.0 and sim.swing_phase != VoxelTypes.SwingPhase.WINDUP:
			# Held dramatic hero follow-through pose after Sweet-Spot / Meteor strike!
			torso_yaw_deg = 74.0 if _hero_pose_meteor else 66.0
			bat_yaw_deg = 92.0
			bat_roll_deg = -24.0
			bat_pitch_deg = -18.0
			smear_alpha = (_hero_pose_timer / HERO_POSE_DUR) * 0.55
		else:
			match sim.swing_phase:
				VoxelTypes.SwingPhase.WINDUP:
					var e: float = swing_prog * swing_prog
					torso_yaw_deg = lerpf(-26.0, -52.0, e)
					bat_yaw_deg = lerpf(-78.0, -10.0 if is_air_slam else -116.0, e)
					bat_roll_deg = lerpf(32.0, 118.0 if is_air_slam else 52.0, e)
				VoxelTypes.SwingPhase.ACTIVE:
					var inv: float = 1.0 - swing_prog
					var whip: float = 1.0 - inv * inv * inv
					torso_yaw_deg = lerpf(-52.0, 68.0, whip)
					bat_yaw_deg = lerpf(-10.0 if is_air_slam else -116.0, 38.0 if is_air_slam else 94.0, whip)
					bat_roll_deg = lerpf(118.0 if is_air_slam else 52.0, -60.0 if is_air_slam else -18.0, whip)
					bat_pitch_deg = lerpf(-12.0 if is_air_slam else 12.0, 26.0 if is_air_slam else -12.0, whip)
					smear_alpha = sin(swing_prog * PI) * 0.94
				VoxelTypes.SwingPhase.RECOVERY:
					var inv: float = 1.0 - swing_prog
					var back: float = 1.0 - inv * inv
					torso_yaw_deg = lerpf(68.0, -26.0, back)
					bat_yaw_deg = lerpf(94.0, -78.0, back)
					bat_roll_deg = lerpf(-18.0, 32.0, back)
					bat_pitch_deg = lerpf(-12.0, 10.0, back)
					smear_alpha = maxf(0.0, (1.0 - swing_prog * 3.0) * 0.35)
				_:
					var sway: float = sin(_time * 3.2) * 3.5
					if _charge_ratio > 0.02:
						var cr: float = _charge_ratio
						var vib: float = sin(_time * 74.0) * 3.4 * cr
						torso_yaw_deg = lerpf(-26.0, -64.0, cr) + vib
						bat_yaw_deg = lerpf(-78.0, -132.0, cr) + vib * 0.8
						bat_roll_deg = lerpf(32.0, 58.0, cr)
						bat_pitch_deg = lerpf(10.0, 24.0, cr)
					elif is_running_idle:
						# Counter-rotating athletic torso & shoulder drive while sprinting
						var run_twist: float = -sin(_stride_phase) * 16.0 * minf(move_ratio, 1.1)
						torso_yaw_deg = -18.0 + run_twist
						bat_yaw_deg = -76.0 + run_twist * 0.65
						bat_roll_deg = 36.0 + absf(sin(_stride_phase)) * 8.0
						bat_pitch_deg = 14.0
					else:
						torso_yaw_deg = -26.0 + sway * 0.5
						bat_yaw_deg = -78.0 + sway
						bat_roll_deg = 32.0 + sway * 0.5
						bat_pitch_deg = 10.0 + (14.0 if not p.grounded else 0.0)

	var tremor_x: float = (sin(_time * 185.0) * 0.035 if sim.hitstop_timer > 0.0 else 0.0) + (sin(_time * 68.0) * 0.018 * _charge_ratio)
	var tremor_y: float = (cos(_time * 210.0) * 0.035 if sim.hitstop_timer > 0.0 else 0.0) + (cos(_time * 78.0) * 0.015 * _charge_ratio)
	_torso.rotation = Vector3(_lean_pitch * 0.55 + tremor_x, deg_to_rad(torso_yaw_deg), _lean_roll * 0.5 + tremor_y)
	_bat_arm_pivot.rotation_degrees = Vector3(bat_pitch_deg, bat_yaw_deg, bat_roll_deg)

	_head.rotation = Vector3(clampf(p.aim_pitch * 0.65, -0.35, 0.50), clampf(-deg_to_rad(torso_yaw_deg) * 0.68, -0.85, 0.85), 0.0)

	if p.bunt_held and sim.swing_phase == VoxelTypes.SwingPhase.IDLE:
		_r_shoulder.rotation_degrees = Vector3(72.0, -18.0, 12.0)
		_r_elbow.rotation_degrees = Vector3(32.0, 0.0, 0.0)
		_l_shoulder.rotation_degrees = Vector3(72.0, 18.0, -12.0)
		_l_elbow.rotation_degrees = Vector3(32.0, 0.0, 0.0)
	elif is_running_idle:
		# Deeper opposing athletic arm pump while running
		var pump: float = sin(_stride_phase) * 34.0 * minf(move_ratio, 1.15)
		_r_shoulder.rotation_degrees = Vector3(44.0 + pump * 0.65, -24.0, -16.0)
		_r_elbow.rotation_degrees = Vector3(64.0 + maxf(0.0, pump) * 0.45, 0.0, 0.0)
		_l_shoulder.rotation_degrees = Vector3(32.0 - pump, 18.0, 20.0)
		_l_elbow.rotation_degrees = Vector3(58.0 + maxf(0.0, -pump) * 0.55, 0.0, 0.0)
	else:
		var swing_arm_f: float = clampf((bat_yaw_deg + 116.0) / 210.0, 0.0, 1.0)
		_r_shoulder.rotation_degrees = Vector3(lerpf(42.0, 86.0, swing_arm_f), lerpf(-28.0, 28.0, swing_arm_f), -18.0)
		_r_elbow.rotation_degrees = Vector3(lerpf(62.0, 16.0, swing_arm_f), 0.0, 0.0)
		_l_shoulder.rotation_degrees = Vector3(lerpf(56.0, 78.0, swing_arm_f), lerpf(42.0, -14.0, swing_arm_f), 22.0)
		_l_elbow.rotation_degrees = Vector3(lerpf(52.0, 20.0, swing_arm_f), 0.0, 0.0)

	_sync_elemental_visuals(sim, p, smear_alpha, is_air_slam)


func _sync_charge_aura() -> void:
	if _charge_ring == null:
		return
	if _charge_ratio <= 0.02:
		if _charge_ring.visible:
			_charge_ring.visible = false
		return
	_charge_ring.visible = true
	var cr: float = _charge_ratio
	var rise_y: float = lerpf(0.14, 1.42, cr) + sin(_time * 18.0) * 0.05
	var sc: float = lerpf(0.85, 1.55, cr) + (0.12 * sin(_time * 32.0) if cr >= 0.95 else 0.0)
	_charge_ring.position = Vector3(0.0, rise_y, 0.0)
	_charge_ring.rotation = Vector3(0.0, _time * lerpf(3.0, 9.5, cr), 0.0)
	_charge_ring.scale = Vector3(sc, 1.0, sc)
	var ch_col: Color = Color(0.28, 0.95, 1.0).lerp(Color(1.0, 0.86, 0.16), cr)
	_charge_ring_mat.albedo_color = Color(ch_col.r, ch_col.g, ch_col.b, lerpf(0.28, 0.92, cr))
	# Intensify bat barrel glow smoothly during charge
	_bat_band_mat.albedo_color = ch_col
	_bat_band_mat.emission = ch_col
	_bat_band_mat.emission_energy_multiplier = lerpf(2.8, 6.2, cr)
	_last_visual_tier = -1


func _sync_elemental_visuals(sim: GameSim, p: VoxelTypes.PlayerState, smear_alpha: float, is_air_slam: bool) -> void:
	var active_elem: int = p.bat_element
	if active_elem == VoxelTypes.Element.NONE and sim.ball != null and sim.ball.active:
		active_elem = sim.ball.element
	var meteor_ready: bool = sim.meteor_active or (sim.ball != null and sim.ball.meteor)

	var visual_tier: int = 100 if meteor_ready else (50 if sim.sweet_spot_imminent else active_elem)
	var accent_col: Color = _element_color(active_elem, meteor_ready, sim.sweet_spot_imminent)
	_last_accent_col = accent_col

	if visual_tier != _last_visual_tier:
		_last_visual_tier = visual_tier
		var emit_mult: float = 3.8 if meteor_ready else (3.2 if sim.sweet_spot_imminent else 2.6)
		_glow_core_mat.albedo_color = accent_col
		_glow_core_mat.emission = accent_col
		_glow_core_mat.emission_energy_multiplier = emit_mult
		_bat_band_mat.albedo_color = accent_col
		_bat_band_mat.emission = accent_col
		_bat_band_mat.emission_energy_multiplier = emit_mult + 0.3
		_visor_mat.albedo_color = accent_col
		_visor_mat.emission = accent_col
		_visor_mat.emission_energy_multiplier = 2.2

	# 3 Diegetic charge bars: show bat_elem_swings when infused, else sweet_spot_streak (0..3)
	var bars_lit: int = clampi(p.bat_elem_swings, 0, 3) if p.bat_element != VoxelTypes.Element.NONE else clampi(sim.sweet_spot_streak, 0, 3)
	if meteor_ready:
		bars_lit = 3
	var bar_key: int = bars_lit * 200 + visual_tier
	if bar_key != _last_charge_bars:
		_last_charge_bars = bar_key
		for b: int in range(3):
			var bm: StandardMaterial3D = _bar_mats[b]
			if b < bars_lit:
				bm.albedo_color = accent_col
				bm.emission = accent_col
				bm.emission_energy_multiplier = 2.8
			else:
				bm.albedo_color = Color(0.14, 0.17, 0.22)
				bm.emission_energy_multiplier = 0.0

	# Swing smear arc
	if smear_alpha > 0.02:
		_smear_mat.albedo_color = Color(accent_col.r, accent_col.g, accent_col.b, smear_alpha)
		_smear_horiz.visible = not is_air_slam
		_smear_vert.visible = is_air_slam
	else:
		if _smear_horiz.visible:
			_smear_horiz.visible = false
		if _smear_vert.visible:
			_smear_vert.visible = false


func _element_color(elem: int, meteor: bool, sweet_imminent: bool) -> Color:
	if meteor:
		return COL_METEOR
	if sweet_imminent:
		return Color(1.0, 0.90, 0.24)
	match elem:
		VoxelTypes.Element.FIRE:
			return COL_FIRE
		VoxelTypes.Element.FROST:
			return COL_FROST
		VoxelTypes.Element.LIGHTNING:
			return COL_LIGHTNING
		4:
			return COL_POISON
		5:
			return COL_VOID
		_:
			return COL_DEFAULT


func _add_voxel_limb(parent: Node3D, node_name: String, cells: Array, offset: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = _build_voxel_limb_mesh(cells, SUB_VOXEL)
	if _char_mat != null:
		mi.material_override = _char_mat
	mi.position = offset
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _build_voxel_limb_mesh(cells: Array, vs: float) -> ArrayMesh:
	var occ: Dictionary = {}
	for c: Variant in cells:
		var arr: Array = c
		occ[Vector3i(int(arr[0]), int(arr[1]), int(arr[2]))] = true

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var custom0 := PackedByteArray()
	var indices := PackedInt32Array()

	# 6 cardinal faces: normal, tangent u, tangent v, 4 corner offsets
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
	const CORNER_SIGNS: Array = [
		[-1, -1],
		[1, -1],
		[1, 1],
		[-1, 1],
	]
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

			# Diagonal quad flip prevents AO triangle pinching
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


func _create_stepped_smear_mesh(inner_r: float, outer_r: float, start_ang: float, end_ang: float, segs: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	for i: int in range(segs + 1):
		var u: float = float(i) / float(segs)
		var ang: float = lerpf(start_ang, end_ang, u)
		var c: float = cos(ang)
		var s: float = sin(ang)
		# Crisp stepped voxel alpha feel
		var alpha: float = floor(sin(u * PI) * 5.0 + 0.5) / 5.0
		verts.append(Vector3(c * inner_r, 0.0, -s * inner_r))
		colors.append(Color(1.0, 1.0, 1.0, alpha * 0.28))
		verts.append(Vector3(c * outer_r, 0.0, -s * outer_r))
		colors.append(Color(1.0, 1.0, 1.0, alpha * 0.96))

	for i: int in range(segs):
		var b: int = i * 2
		indices.append(b)
		indices.append(b + 1)
		indices.append(b + 2)
		indices.append(b + 1)
		indices.append(b + 3)
		indices.append(b + 2)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
