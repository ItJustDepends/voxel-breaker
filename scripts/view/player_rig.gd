class_name PlayerRig
extends Node3D

## Procedural articulated MagicaVoxel-scale voxel batter (~1.85 u tall, 0.10 u sub-voxels).
## Zero external .glb assets: face-culled limb ArrayMeshes with baked 4-corner AO sharing
## shaders/voxel_teardown.gdshader (local voxel space + 4x4 Bayer proximity dither fade).

const UpgradeTierVisualsScript := preload("res://scripts/view/upgrade_tier_visuals.gd")

const SUB_VOXEL: float = 0.085
const CHARACTER_HEIGHT: float = 1.85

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
	# Rich sunlit MagicaVoxel varsity-demolition hero palette
	var col_jacket := Color(0.16, 0.25, 0.40)
	var col_jacket_dark := Color(0.11, 0.17, 0.28)
	var col_jacket_trim := Color(0.96, 0.76, 0.22)
	var col_cream := Color(0.94, 0.91, 0.84)
	var col_vest := Color(0.24, 0.32, 0.44)
	var col_belt := Color(0.18, 0.14, 0.12)
	var col_buckle := Color(0.95, 0.78, 0.24)
	var col_pants := Color(0.80, 0.78, 0.73)
	var col_pad := Color(0.22, 0.26, 0.34)
	var col_boot := Color(0.15, 0.16, 0.20)
	var col_sole := Color(0.92, 0.40, 0.14)
	var col_helmet := Color(0.14, 0.24, 0.40)
	var col_helmet_stripe := Color(0.98, 0.80, 0.24)
	var col_skin := Color(0.86, 0.69, 0.54)
	var col_wrap := Color(0.92, 0.90, 0.86)
	var col_glove := Color(0.18, 0.19, 0.24)
	var col_steel := Color(0.58, 0.62, 0.68)
	var col_pipe := Color(0.42, 0.46, 0.52)
	var col_wood := Color(0.82, 0.60, 0.34)
	var col_wood_tip := Color(0.92, 0.72, 0.42)
	var col_brass := Color(0.92, 0.72, 0.24)

	# 1. Pelvis
	_pelvis = Node3D.new()
	_pelvis.name = "PelvisPivot"
	_pelvis.position = Vector3(0.0, 0.76, 0.0)
	add_child(_pelvis)

	# 2. Layered Varsity / Demolition Jacket Torso (0.085 u sub-voxels)
	_torso = Node3D.new()
	_torso.name = "TorsoPivot"
	_torso.position = Vector3(0.0, 0.04, 0.0)
	_pelvis.add_child(_torso)

	var torso_cells: Array = []
	# Utility belt (y=0) with gold front buckle + side pouches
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
	# Layered varsity jacket torso (y=1..6) with cream/gold chest emblem, armored shoulders & back #7 badge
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
					# Sculpted armored shoulder pauldrons
					c = col_pad if y == 5 else col_jacket_trim
					st = 3
				elif y == 6 and abs(x) <= 2:
					c = col_jacket_dark
				elif z == -1 and y >= 2 and y <= 5 and abs(x) <= 1:
					# Front varsity chest vest & emblem
					c = col_jacket_dark
					if y == 5 or (y == 4 and x == -1) or (y == 3 and x == 0) or (y == 2 and x == 1):
						c = col_cream
				elif z == 1 and y >= 2 and y <= 5 and abs(x) <= 1:
					# Back-of-jacket gold varsity stripe visible over-the-shoulder
					c = col_jacket_trim if (y == 5 or (x == 0 and y >= 2)) else col_jacket_dark
				elif abs(x) == 2 and z == 0:
					c = col_cream if (y == 3 or y == 4) else col_jacket
				torso_cells.append([x, y, z, c, st, 0])
	# Raised harness straps frame the jersey number.
	for side: int in [-2, 2]:
		for y: int in range(2, 6):
			torso_cells.append([side, y, -2, col_brass if y == 4 else col_belt, 3 if y == 4 else 15, 0])
	# Raised varsity collar (y=7)
	for x: int in range(-1, 2):
		for z: int in range(-1, 2):
			if x == 0 and z == 0:
				continue
			torso_cells.append([x, 7, z, col_cream if z == -1 else col_jacket_dark, 15, 0])
	_add_voxel_limb(_torso, "TorsoMesh", torso_cells, Vector3(0.0, 0.01, 0.0))

	# Pre-built escalating armor pauldron addon meshes (Tiers 0..5, swapped O(1) on upgrade milestones)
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

	# 3. Sculpted Batting Helmet (curved crown, front brim, left ear-flap, gold crown stripe, glowing visor)
	_head = Node3D.new()
	_head.name = "HeadPivot"
	_head.position = Vector3(0.0, 0.66, 0.0)
	_torso.add_child(_head)

	var head_cells: Array = []
	for y: int in range(0, 5):
		for x: int in range(-2, 3):
			for z: int in range(-2, 3):
				# Round top crown corners so helmet silhouette feels genuinely crafted
				if y == 4 and (abs(x) == 2 or abs(z) == 2):
					continue
				if y == 3 and abs(x) == 2 and abs(z) == 2:
					continue
				if y == 0 and abs(x) == 2 and z < 0:
					continue
				var is_helmet: bool = (y >= 1) or (z >= 1) or (x == -2 and y == 1 and z >= -1)
				var c: Color = col_helmet if is_helmet else col_skin
				var st: int = 15
				if is_helmet and x == 0 and (y >= 3 or z == 2):
					c = col_helmet_stripe
				elif y == 0 and z == 2:
					c = col_jacket_dark
				elif y == 1 and z < 0:
					c = col_glove
				elif x == -2 and y == 0 and z == 0:
					# Classic batter's protective left ear-flap guard
					c = col_helmet
				elif y == 1 and z == 2 and abs(x) <= 1:
					c = col_cream
				head_cells.append([x, y, z, c, st, 0])
	# Ear guards with brass pivots, inset below the crown.
	for side: int in [-1, 1]:
		for y: int in range(1, 3):
			head_cells.append([3 * side, y, 0, col_brass if y == 1 else col_jacket_dark, 3, 0])
		head_cells.append([3 * side, 1, 1, col_helmet, 15, 0])
	# Curved front helmet brim (-Z)
	for x: int in range(-2, 3):
		head_cells.append([x, 2, -3, col_helmet, 15, 0])
		if abs(x) <= 1:
			head_cells.append([x, 2, -4, col_helmet_stripe if x == 0 else col_helmet, 15, 0])
	_add_voxel_limb(_head, "HelmetMesh", head_cells, Vector3(0.0, 0.02, 0.0))

	# Glowing curved visor slit right beneath the helmet brim
	var visor_mi := MeshInstance3D.new()
	visor_mi.name = "HelmetVisor"
	var visor_box := BoxMesh.new()
	visor_box.size = Vector3(SUB_VOXEL * 3.7, SUB_VOXEL * 0.68, SUB_VOXEL * 0.50)
	visor_mi.mesh = visor_box
	visor_mi.material_override = _visor_mat
	visor_mi.position = Vector3(0.0, SUB_VOXEL * 1.0, -SUB_VOXEL * 2.65)
	visor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_head.add_child(visor_mi)

	# Escalating tier helmet crest fin (visible at visual tier >= 2)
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

	# 4. Detailed Glass-Tube Elemental Canister Backpack (brass caps, side pipes, glowing core + 3 bars)
	_pack_pivot = Node3D.new()
	_pack_pivot.name = "ElementalPack"
	_pack_pivot.position = Vector3(0.0, 0.34, 0.20)
	_torso.add_child(_pack_pivot)

	var pack_cells: Array = []
	# Top & bottom octagonal brass pressure end-caps
	for y_cap: int in [-3, 3]:
		for x: int in range(-2, 3):
			for z: int in range(0, 3):
				if abs(x) == 2 and z == 2:
					continue
				var rim: Color = col_brass if abs(x) < 2 else col_jacket_dark
				pack_cells.append([x, y_cap, z, rim, 3, 0])
	# Steel canister cage rails + twin side shoulder conduit pipes
	for y: int in range(-2, 3):
		pack_cells.append([-2, y, 0, col_steel, 3, 0])
		pack_cells.append([2, y, 0, col_steel, 3, 0])
		pack_cells.append([-2, y, 1, col_pipe, 3, 0])
		pack_cells.append([2, y, 1, col_pipe, 3, 0])
		for side: int in [-2, 2]:
			pack_cells.append([side, y, 2, col_brass if abs(y) == 2 else col_jacket_dark, 3, 0])
			if abs(y) < 2:
				pack_cells.append([side + signi(side), y, 1, col_sole if y == 0 else col_pipe, 3, 0])
	# Twin conduit pipes curving forward over shoulders
	for s: int in [-2, 2]:
		pack_cells.append([s, 3, -1, col_pipe, 3, 0])
		pack_cells.append([s, 2, -1, col_pipe, 3, 0])
	_add_voxel_limb(_pack_pivot, "PackFrameMesh", pack_cells, Vector3.ZERO)

	# Glowing central glass-voxel elemental core cylinder inside the brass caps
	var core_mi := MeshInstance3D.new()
	core_mi.name = "PackElementCore"
	var core_box := BoxMesh.new()
	core_box.size = Vector3(SUB_VOXEL * 2.8, SUB_VOXEL * 4.8, SUB_VOXEL * 1.55)
	core_mi.mesh = core_box
	core_mi.material_override = _glow_core_mat
	core_mi.position = Vector3(0.0, 0.0, SUB_VOXEL * 0.72)
	core_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pack_pivot.add_child(core_mi)

	# 3 recessed horizontal charge-segment indicator bars on the back face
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

	# 5. Sculpted Legs & Cleat Boots (knee pads, ankle cuffs, contrast orange cleat soles)
	var thigh_cells: Array = []
	for y: int in range(-4, 1):
		for x: int in range(0, 2):
			for z: int in range(0, 2):
				var c: Color = col_pad if (y == -4 and z == 0) else col_pants
				thigh_cells.append([x, y, z, c, 15, 0])

	var shin_cells: Array = []
	for y: int in range(-4, 1):
		for x: int in range(0, 2):
			for z: int in range(0, 2):
				var c: Color = col_pants
				if y == -2:
					c = col_cream # Ankle cuff
				elif y == -3:
					c = col_boot
				elif y == -4:
					c = col_sole
				shin_cells.append([x, y, z, c, 15, 0])
	# Wraparound shin protection and reinforced toe boxes.
	for x: int in range(2):
		shin_cells.append([x, -1, -1, col_pad, 3, 0])
		shin_cells.append([x, -3, -2, col_boot, 15, 0])
		shin_cells.append([x, -3, 2, col_boot, 15, 0])
	# Sculpted boot toe-cap extending forward (-Z)
	for x: int in range(0, 2):
		shin_cells.append([x, -3, -1, col_boot, 15, 0])
		shin_cells.append([x, -4, -1, col_sole, 15, 0])
		shin_cells.append([x, -4, -2, col_sole, 15, 0])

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

	# 6. Articulated Arms (varsity sleeves, wrist wraps, batting gloves)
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
				var c: Color = col_skin
				if y == -2:
					c = col_wrap
				elif y <= -3:
					c = col_glove
				forearm_cells.append([x, y, z, c, 15, 0])

	var arm_off := Vector3(-SUB_VOXEL * 0.5, 0.0, -SUB_VOXEL * 0.5)

	_r_shoulder = Node3D.new()
	_r_shoulder.name = "RightShoulderPivot"
	_r_shoulder.position = Vector3(0.34, 0.50, 0.0)
	_torso.add_child(_r_shoulder)
	_add_voxel_limb(_r_shoulder, "RightUpperArm", upper_arm_cells, arm_off)

	_r_elbow = Node3D.new()
	_r_elbow.name = "RightElbowPivot"
	_r_elbow.position = Vector3(0.0, -0.26, 0.0)
	_r_shoulder.add_child(_r_elbow)
	_add_voxel_limb(_r_elbow, "RightForearm", forearm_cells, arm_off)

	_l_shoulder = Node3D.new()
	_l_shoulder.name = "LeftShoulderPivot"
	_l_shoulder.position = Vector3(-0.34, 0.50, 0.0)
	_torso.add_child(_l_shoulder)
	_add_voxel_limb(_l_shoulder, "LeftUpperArm", upper_arm_cells, arm_off)

	_l_elbow = Node3D.new()
	_l_elbow.name = "LeftElbowPivot"
	_l_elbow.position = Vector3(0.0, -0.26, 0.0)
	_l_shoulder.add_child(_l_elbow)
	_add_voxel_limb(_l_elbow, "LeftForearm", forearm_cells, arm_off)

	# 7. Pre-built 6-Tier Physical Slugger Bat Meshes (wood -> alloy -> hydraulic maul -> plasma buster -> quantum breaker)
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

	# Glowing recessed Sweet-Spot / Elemental Shock-Ring Band (x = 16..18)
	var band_mi := MeshInstance3D.new()
	band_mi.name = "BatSweetSpotBand"
	var band_box := BoxMesh.new()
	band_box.size = Vector3(SUB_VOXEL * 3.05, SUB_VOXEL * 3.15, SUB_VOXEL * 3.15)
	band_mi.mesh = band_box
	band_mi.material_override = _bat_band_mat
	band_mi.position = Vector3(SUB_VOXEL * 17.0, 0.0, 0.0)
	band_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_bat_arm_pivot.add_child(band_mi)

	# Glowing longitudinal elemental barrel inlay strips (shows Fire/Frost/Lightning/Poison clearly)
	var inlay_box_y := BoxMesh.new()
	inlay_box_y.size = Vector3(SUB_VOXEL * 8.4, SUB_VOXEL * 3.22, SUB_VOXEL * 0.62)
	var inlay_y := MeshInstance3D.new()
	inlay_y.name = "BatElemInlayY"
	inlay_y.mesh = inlay_box_y
	inlay_y.material_override = _bat_band_mat
	inlay_y.position = Vector3(SUB_VOXEL * 16.8, 0.0, 0.0)
	inlay_y.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bat_arm_pivot.add_child(inlay_y)

	var inlay_box_z := BoxMesh.new()
	inlay_box_z.size = Vector3(SUB_VOXEL * 8.4, SUB_VOXEL * 0.62, SUB_VOXEL * 3.22)
	var inlay_z := MeshInstance3D.new()
	inlay_z.name = "BatElemInlayZ"
	inlay_z.mesh = inlay_box_z
	inlay_z.material_override = _bat_band_mat
	inlay_z.position = Vector3(SUB_VOXEL * 16.8, 0.0, 0.0)
	inlay_z.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bat_arm_pivot.add_child(inlay_z)

	_bat_tip_marker = Node3D.new()
	_bat_tip_marker.name = "BatTipMarker"
	_bat_tip_marker.position = Vector3(SUB_VOXEL * 21.0, 0.0, 0.0)
	_bat_arm_pivot.add_child(_bat_tip_marker)

	# Bunt translucent guard barrier along barrel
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

	# Stepped-voxel swing smear ribbons (horizontal normal swing + vertical Air-Slam)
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
	if _charge_ring != null:
		_charge_ring.visible = false
	set_camera_distance_fade(1.0)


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
		_armor_addon_inst.visible = (t >= 1)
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

	var p: VoxelTypes.PlayerState = sim.player.state
	_time += dt

	# Smooth 120Hz -> 90/144Hz interpolation for zero micro-judder
	var vis_pos: Vector3 = p.pos
	if sim.phase == VoxelTypes.GamePhase.PLAYING and sim.hitstop_timer <= 0.0:
		var frac: float = clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
		vis_pos = p.prev_pos.lerp(p.pos, frac)
	position = vis_pos
	rotation = Vector3(0.0, p.aim_yaw, 0.0)

	# Detect dash & jump/land transitions for juicy squash/stretch + voxel boot-dust
	if p.dashing and not _was_dashing:
		_squash_y = 0.88
		_dash_dust_timer = 0.0
		if debris_vfx != null:
			var dash_dir := Vector3(p.vel.x, 0.0, p.vel.z)
			if dash_dir.length_squared() < 0.01:
				dash_dir = -global_basis.z
			debris_vfx.spawn_boot_dust(vis_pos, dash_dir.normalized(), 7, true)
	elif not p.grounded and _was_grounded and p.vel.y > 1.5:
		# Jump takeoff stretch
		_squash_y = 1.14
		if debris_vfx != null:
			debris_vfx.spawn_boot_dust(vis_pos, Vector3.ZERO, 5, false)
	elif p.grounded and not _was_grounded:
		# Landing compression
		_squash_y = 0.82
		if debris_vfx != null:
			debris_vfx.spawn_boot_dust(vis_pos, Vector3.ZERO, 6, false)

	if p.dashing and debris_vfx != null:
		_dash_dust_timer -= dt
		if _dash_dust_timer <= 0.0:
			_dash_dust_timer = 0.045
			debris_vfx.spawn_boot_dust(vis_pos, Vector3(p.vel.x, 0.0, p.vel.z).normalized(), 3, false)

	_was_grounded = p.grounded
	_was_dashing = p.dashing

	# Critically-damped squash/stretch spring back to 1.0
	var sq_force: float = (1.0 - _squash_y) * 180.0 - _squash_vel * 18.0
	_squash_vel += sq_force * dt
	_squash_y = clampf(_squash_y + _squash_vel * dt, 0.76, 1.22)
	var inv_xz: float = 1.0 / sqrt(maxf(0.5, _squash_y))
	_pelvis.scale = Vector3(inv_xz, _squash_y, inv_xz)

	# Project horizontal velocity into character local space (forward = -Z, right = +X)
	var local_vel: Vector3 = global_basis.inverse() * Vector3(p.vel.x, 0.0, p.vel.z)
	var horiz_speed: float = Vector2(p.vel.x, p.vel.z).length()
	var move_ratio: float = clampf(horiz_speed / 11.5, 0.0, 1.4)

	# Velocity lean (pitch forward/back, roll left/right)
	var target_pitch: float = clampf(-local_vel.z * 0.020, -0.32, 0.34)
	var target_roll: float = clampf(-local_vel.x * 0.022, -0.30, 0.30)
	if p.dashing:
		target_pitch *= 1.65
		target_roll *= 1.55
	var lean_t: float = clampf(dt * 14.0, 0.0, 1.0)
	_lean_pitch = lerpf(_lean_pitch, target_pitch, lean_t)
	_lean_roll = lerpf(_lean_roll, target_roll, lean_t)

	# Legs & Pelvis animation (Run / Dash / Jump / Idle crouch)
	var pelvis_y: float = 0.76
	if p.grounded:
		if horiz_speed > 0.45:
			var prev_sin: float = sin(_stride_phase)
			_stride_phase += horiz_speed * dt * 1.18
			var cur_sin: float = sin(_stride_phase)
			# Subtle running footstep dust on stride crossings
			if debris_vfx != null and ((prev_sin <= 0.0 and cur_sin > 0.0) or (prev_sin >= 0.0 and cur_sin < 0.0)):
				if horiz_speed > 7.5:
					_step_dust_side = 1 - _step_dust_side
					var foot_off := Vector3(-0.15 if _step_dust_side == 0 else 0.15, 0.0, 0.0)
					debris_vfx.spawn_boot_dust(vis_pos + global_basis * foot_off, Vector3.ZERO, 2, false)

			var stride_amp: float = clampf(move_ratio, 0.25, 1.15) * 0.74
			var l_ang: float = cur_sin * stride_amp
			var r_ang: float = -cur_sin * stride_amp
			_l_hip.rotation = Vector3(l_ang, 0.0, 0.0)
			_r_hip.rotation = Vector3(r_ang, 0.0, 0.0)
			_l_knee.rotation = Vector3(maxf(0.0, -cur_sin) * 1.05 + 0.14, 0.0, 0.0)
			_r_knee.rotation = Vector3(maxf(0.0, cur_sin) * 1.05 + 0.14, 0.0, 0.0)
			pelvis_y = 0.75 + absf(cur_sin) * 0.085 * minf(move_ratio, 1.0)
		else:
			# Athletic ready crouch
			var breath: float = sin(_time * 3.0) * 0.015
			var crouch_drop: float = 0.10 if p.bunt_held else 0.03
			pelvis_y = 0.74 - crouch_drop + breath
			var knee_bend: float = 0.46 if p.bunt_held else 0.24
			_l_hip.rotation = Vector3(-knee_bend * 0.55, 0.08, -0.06)
			_r_hip.rotation = Vector3(-knee_bend * 0.55, -0.08, 0.06)
			_l_knee.rotation = Vector3(knee_bend, 0.0, 0.0)
			_r_knee.rotation = Vector3(knee_bend, 0.0, 0.0)
	else:
		# Airborne knee tuck
		var tuck: float = clampf(0.55 + p.vel.y * 0.03, 0.28, 0.92)
		_l_hip.rotation = Vector3(-tuck * 0.75, 0.0, -0.08)
		_r_hip.rotation = Vector3(-tuck * 0.45, 0.0, 0.08)
		_l_knee.rotation = Vector3(tuck * 1.15, 0.0, 0.0)
		_r_knee.rotation = Vector3(tuck * 0.90, 0.0, 0.0)
		pelvis_y = 0.78

	_pelvis.position.y = pelvis_y
	_pelvis.rotation = Vector3(_lean_pitch * 0.45, 0.0, _lean_roll * 0.5)

	# Upper-body Batting Swing / Air-Slam / Bunt / Idle Choreography
	var swing_prog: float = clampf(sim.swing_progress, 0.0, 1.0)
	var torso_yaw_deg: float = -26.0
	var bat_yaw_deg: float = -78.0
	var bat_pitch_deg: float = 10.0
	var bat_roll_deg: float = 32.0
	var smear_alpha: float = 0.0
	var is_air_slam: bool = p.air_slam or (not p.grounded and sim.swing_phase != VoxelTypes.SwingPhase.IDLE)

	if p.bunt_held and sim.swing_phase == VoxelTypes.SwingPhase.IDLE:
		torso_yaw_deg = 0.0
		bat_yaw_deg = 0.0
		bat_pitch_deg = 0.0
		bat_roll_deg = 0.0
		_bat_arm_pivot.position = Vector3(-0.95, 0.34, -0.68)
		_bunt_barrier.visible = true
	else:
		_bunt_barrier.visible = false
		_bat_arm_pivot.position = Vector3(0.28, 0.36, -0.16)
		match sim.swing_phase:
			VoxelTypes.SwingPhase.WINDUP:
				var e: float = swing_prog * swing_prog
				torso_yaw_deg = lerpf(-26.0, -52.0, e)
				if is_air_slam:
					bat_yaw_deg = lerpf(-78.0, -10.0, e)
					bat_roll_deg = lerpf(32.0, 115.0, e)
				else:
					bat_yaw_deg = lerpf(-78.0, -112.0, e)
					bat_roll_deg = lerpf(32.0, 48.0, e)
			VoxelTypes.SwingPhase.ACTIVE:
				var inv: float = 1.0 - swing_prog
				var whip: float = 1.0 - inv * inv * inv
				torso_yaw_deg = lerpf(-52.0, 82.0, whip)
				if is_air_slam:
					bat_yaw_deg = lerpf(-10.0, 35.0, whip)
					bat_roll_deg = lerpf(115.0, -58.0, whip)
					bat_pitch_deg = lerpf(-12.0, 26.0, whip)
				else:
					bat_yaw_deg = lerpf(-112.0, 88.0, whip)
					bat_roll_deg = lerpf(48.0, -14.0, whip)
					bat_pitch_deg = lerpf(12.0, -8.0, whip)
				smear_alpha = sin(swing_prog * PI) * 0.92
			VoxelTypes.SwingPhase.RECOVERY:
				var inv: float = 1.0 - swing_prog
				var back: float = 1.0 - inv * inv
				torso_yaw_deg = lerpf(82.0, -26.0, back)
				bat_yaw_deg = lerpf(88.0, -78.0, back)
				bat_roll_deg = lerpf(-14.0, 32.0, back)
				bat_pitch_deg = lerpf(-8.0, 10.0, back)
				smear_alpha = maxf(0.0, (1.0 - swing_prog * 3.0) * 0.35)
			_:
				var sway: float = sin(_time * 3.2) * 3.5
				if _charge_ratio > 0.02:
					# Deep coiled Cataclysm Charge stance + rising tremor as charge approaches 1.0
					var cr: float = _charge_ratio
					var vib: float = sin(_time * 65.0) * 2.8 * cr
					torso_yaw_deg = lerpf(-26.0, -68.0, cr) + vib
					bat_yaw_deg = lerpf(-78.0, -128.0, cr) + vib * 0.7
					bat_roll_deg = lerpf(32.0, 56.0, cr)
					bat_pitch_deg = lerpf(10.0, 22.0, cr)
				else:
					torso_yaw_deg = -26.0 + sway * 0.5
					bat_yaw_deg = -78.0 + sway
					bat_roll_deg = 32.0 + sway * 0.5
					bat_pitch_deg = 10.0 + (12.0 if not p.grounded else 0.0)

	# Hitstop impact contact tremor
	var tremor_x: float = 0.0
	var tremor_y: float = 0.0
	if sim.hitstop_timer > 0.0:
		tremor_x = sin(_time * 185.0) * 0.035
		tremor_y = cos(_time * 210.0) * 0.035

	_torso.rotation = Vector3(_lean_pitch * 0.55 + tremor_x, deg_to_rad(torso_yaw_deg), _lean_roll * 0.5 + tremor_y)
	_bat_arm_pivot.rotation_degrees = Vector3(bat_pitch_deg, bat_yaw_deg, bat_roll_deg)

	# Head tracks crosshair pitch & counter-rotates against torso twist so batter watches the ball!
	var head_yaw: float = clampf(-deg_to_rad(torso_yaw_deg) * 0.68, -0.85, 0.85)
	var head_pitch: float = clampf(p.aim_pitch * 0.65, -0.35, 0.50)
	_head.rotation = Vector3(head_pitch, head_yaw, 0.0)

	# Position shoulders/elbows dynamically for crisp two-handed batting silhouette
	if p.bunt_held and sim.swing_phase == VoxelTypes.SwingPhase.IDLE:
		_r_shoulder.rotation_degrees = Vector3(72.0, -18.0, 12.0)
		_r_elbow.rotation_degrees = Vector3(32.0, 0.0, 0.0)
		_l_shoulder.rotation_degrees = Vector3(72.0, 18.0, -12.0)
		_l_elbow.rotation_degrees = Vector3(32.0, 0.0, 0.0)
	else:
		var swing_arm_f: float = clampf((bat_yaw_deg + 112.0) / 200.0, 0.0, 1.0)
		_r_shoulder.rotation_degrees = Vector3(lerpf(42.0, 82.0, swing_arm_f), lerpf(-28.0, 26.0, swing_arm_f), -18.0)
		_r_elbow.rotation_degrees = Vector3(lerpf(62.0, 18.0, swing_arm_f), 0.0, 0.0)
		_l_shoulder.rotation_degrees = Vector3(lerpf(56.0, 74.0, swing_arm_f), lerpf(42.0, -12.0, swing_arm_f), 22.0)
		_l_elbow.rotation_degrees = Vector3(lerpf(52.0, 24.0, swing_arm_f), 0.0, 0.0)

	# Update Diegetic Backpack Element Core + Charge Bars + Bat Band + Smear Color
	_sync_elemental_visuals(sim, p, smear_alpha, is_air_slam)
	_sync_charge_aura()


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
