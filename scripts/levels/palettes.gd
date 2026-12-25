class_name VoxelPalettes
extends RefCounted

const MAX_MATERIAL_ID: int = 63

# Material flag bitmask constants (stored in _mat_flags_bits)
const FLAG_BIT_TERRAIN: int = 1
const FLAG_BIT_FLAMMABLE: int = 2
const FLAG_BIT_CONDUCTIVE: int = 4

# --- Terrain Materials (1..12, is_terrain = true) ---
const MAT_BEDROCK: int = 1
const MAT_GRASS_TURF: int = 2
const MAT_TOPSOIL: int = 3
const MAT_GRAVEL: int = 4
const MAT_COBBLE: int = 5
const MAT_ASPHALT: int = 6
const MAT_CONCRETE: int = 7
const MAT_CLIFF_ROCK: int = 8
const MAT_SNOWPACK: int = 9
const MAT_PERMAFROST: int = 10
const MAT_ICE_SHEET: int = 11
const MAT_CHARRED_SOOT: int = 12

# --- Architectural Materials (13..24) ---
const MAT_BRICK_RED: int = 13
const MAT_TIMBER_OAK: int = 14
const MAT_TIMBER_DARK: int = 15
const MAT_STEEL_REBAR: int = 16
const MAT_GLASS: int = 17
const MAT_PLASTER: int = 18
const MAT_SANDSTONE: int = 19
const MAT_SLATE_ROOF: int = 20
const MAT_TERRACOTTA_ROOF: int = 21
const MAT_STONE_MASONRY: int = 22
const MAT_FOLIAGE_PINE: int = 23
const MAT_INDUSTRIAL_PIPE: int = 24

# --- Tactical, Explosive, Elemental, Adversarial & Core Materials (25..49) ---
const MAT_ARMORED_STEEL: int = 25
const MAT_REINFORCED: int = 26
const MAT_ICE_ARMOR: int = 27
const MAT_OBSIDIAN_TRIM: int = 28
const MAT_FUEL_BARREL: int = 29
const MAT_PROPANE_SILO: int = 30
const MAT_NITRO_PIPE: int = 31
const MAT_CORE_MAGENTA: int = 32
const MAT_CORE_CYAN: int = 33
const MAT_SHIELD_GEN_A: int = 34
const MAT_SHIELD_GEN_B: int = 35
const MAT_HOLO_BARRIER: int = 36
const MAT_LOCK_NODE: int = 37
const MAT_VAULT_GATE: int = 38
const MAT_REGEN_CRYSTAL: int = 39
const MAT_INFUSER_FIRE: int = 40
const MAT_INFUSER_FROST: int = 41
const MAT_INFUSER_VOLT: int = 42
const MAT_PRISM: int = 43
const MAT_BUMPER: int = 44
const MAT_TURRET: int = 45
const MAT_MAGMA_SLAG: int = 46
const MAT_WOOD_CRATE: int = 47
const MAT_HAZARD_CURB: int = 48
const MAT_BRICK_TAN: int = 49
const MAT_SPEED_ARMOR: int = 50
const MAT_RESONANCE_CRYSTAL: int = 51
const MAT_ROCKET_TANK: int = 52
const MAT_CRANE_CABLE: int = 53
const MAT_COPPER_CONDUIT: int = 54
const MAT_MACHINERY_ROTOR: int = 55

# Shader v_style constants (exact 1:1 match with shaders/voxel_teardown.gdshader)
const STYLE_STONE: int = 0
const STYLE_TERRAIN_SOFT: int = 1
const STYLE_WOOD: int = 2
const STYLE_METAL: int = 3
const STYLE_GLASS_ICE: int = 4
const STYLE_EXPLOSIVE: int = 5
const STYLE_CORE: int = 6
const STYLE_BEDROCK: int = 7
const STYLE_REINFORCED: int = 8
const STYLE_TECH_GATE: int = 9
const STYLE_REGEN: int = 10
const STYLE_INFUSER: int = 11
const STYLE_BUMPER: int = 12
const STYLE_TURRET: int = 13
const STYLE_MAGMA_SLAG: int = 14

static var _initialized: bool = false
static var _materials: Dictionary = {}
static var _empty_mat: VoxelTypes.MaterialDef = null

# Flat O(1) lookup tables indexed by material id (0..MAX_MATERIAL_ID)
static var _mat_lut: Array[VoxelTypes.MaterialDef] = []
static var _mat_kind: PackedByteArray = PackedByteArray()
static var _mat_hp: PackedByteArray = PackedByteArray()
static var _mat_hardness: PackedByteArray = PackedByteArray()
static var _mat_score: PackedInt32Array = PackedInt32Array()
static var _mat_exp_radius: PackedByteArray = PackedByteArray()
static var _mat_color: PackedColorArray = PackedColorArray()
static var _mat_emissive: PackedFloat32Array = PackedFloat32Array()
static var _mat_element: PackedByteArray = PackedByteArray()
static var _mat_audio: PackedByteArray = PackedByteArray()
static var _mat_style: PackedByteArray = PackedByteArray()
static var _mat_flags_bits: PackedByteArray = PackedByteArray()


static func ensure_initialized() -> void:
	if not _initialized:
		_ensure_init()


static func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true

	var lut_size: int = MAX_MATERIAL_ID + 1
	_mat_lut.resize(lut_size)
	_mat_kind.resize(lut_size)
	_mat_hp.resize(lut_size)
	_mat_hardness.resize(lut_size)
	_mat_score.resize(lut_size)
	_mat_exp_radius.resize(lut_size)
	_mat_color.resize(lut_size)
	_mat_emissive.resize(lut_size)
	_mat_element.resize(lut_size)
	_mat_audio.resize(lut_size)
	_mat_style.resize(lut_size)
	_mat_flags_bits.resize(lut_size)

	_mat_kind.fill(VoxelTypes.BrickKind.EMPTY)
	_mat_hp.fill(0)
	_mat_hardness.fill(1)
	_mat_score.fill(0)
	_mat_exp_radius.fill(0)
	_mat_emissive.fill(0.0)
	_mat_element.fill(VoxelTypes.Element.NONE)
	_mat_audio.fill(VoxelTypes.AudioMaterial.STONE)
	_mat_style.fill(STYLE_STONE)
	_mat_flags_bits.fill(0)

	_empty_mat = _make_mat(
		0, VoxelTypes.BrickKind.EMPTY, 0, 0, 0,
		Color(0.0, 0.0, 0.0, 0.0), 0.0, 1.0, 0.0,
		1, false, false, false,
		VoxelTypes.Element.NONE, VoxelTypes.AudioMaterial.STONE, STYLE_STONE
	)
	for i: int in range(lut_size):
		_mat_lut[i] = _empty_mat
		_mat_color[i] = _empty_mat.color

	var BK := VoxelTypes.BrickKind
	var EL := VoxelTypes.Element
	var AM := VoxelTypes.AudioMaterial

	# === TERRAIN (1..12) === (cooler, slightly darker permanent ground so buildings POP!)
	_register(_make_mat(MAT_BEDROCK, BK.INDESTRUCTIBLE, 255, 0, 0,
		Color("#2A2F38"), 0.0, 0.90, 0.12, 255, false, false, true, EL.NONE, AM.STONE, STYLE_BEDROCK))
	_register(_make_mat(MAT_GRASS_TURF, BK.STANDARD, 1, 10, 0,
		Color("#489638"), 0.0, 0.92, 0.0, 2, true, false, true, EL.NONE, AM.DIRT, STYLE_TERRAIN_SOFT))
	_register(_make_mat(MAT_TOPSOIL, BK.STANDARD, 1, 10, 0,
		Color("#724C32"), 0.0, 0.94, 0.0, 2, false, false, true, EL.NONE, AM.DIRT, STYLE_TERRAIN_SOFT))
	_register(_make_mat(MAT_GRAVEL, BK.STANDARD, 2, 15, 0,
		Color("#707276"), 0.0, 0.88, 0.0, 4, false, false, true, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_COBBLE, BK.STANDARD, 2, 15, 0,
		Color("#80807B"), 0.0, 0.84, 0.02, 4, false, false, true, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_ASPHALT, BK.STANDARD, 2, 15, 0,
		Color("#3A3F49"), 0.0, 0.86, 0.02, 4, false, false, true, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_CONCRETE, BK.STANDARD, 2, 20, 0,
		Color("#8D939C"), 0.0, 0.82, 0.04, 5, false, false, true, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_CLIFF_ROCK, BK.STANDARD, 2, 15, 0,
		Color("#7B6858"), 0.0, 0.86, 0.0, 5, false, false, true, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_SNOWPACK, BK.STANDARD, 1, 10, 0,
		Color("#EAF2FA"), 0.0, 0.90, 0.0, 2, false, false, true, EL.NONE, AM.DIRT, STYLE_TERRAIN_SOFT))
	_register(_make_mat(MAT_PERMAFROST, BK.STANDARD, 2, 15, 0,
		Color("#9BBFD6"), 0.0, 0.82, 0.05, 4, false, false, true, EL.NONE, AM.STONE, STYLE_TERRAIN_SOFT))
	_register(_make_mat(MAT_ICE_SHEET, BK.STANDARD, 1, 20, 0,
		Color("#8CE0F5"), 0.05, 0.14, 0.12, 1, false, false, true, EL.NONE, AM.GLASS, STYLE_GLASS_ICE))
	_register(_make_mat(MAT_CHARRED_SOOT, BK.STANDARD, 1, 10, 0,
		Color("#252324"), 0.0, 0.96, 0.0, 2, false, false, true, EL.NONE, AM.DIRT, STYLE_TERRAIN_SOFT))

	# === ARCHITECTURE (13..24) === (crisp vibrant target buildings popping off terrain)
	_register(_make_mat(MAT_BRICK_RED, BK.STANDARD, 1, 40, 0,
		Color("#C94A33"), 0.0, 0.82, 0.02, 3, false, false, false, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_TIMBER_OAK, BK.STANDARD, 1, 35, 0,
		Color("#BA783A"), 0.0, 0.76, 0.0, 2, true, false, false, EL.NONE, AM.WOOD, STYLE_WOOD))
	_register(_make_mat(MAT_TIMBER_DARK, BK.STANDARD, 1, 35, 0,
		Color("#68462C"), 0.0, 0.78, 0.0, 2, true, false, false, EL.NONE, AM.WOOD, STYLE_WOOD))
	_register(_make_mat(MAT_STEEL_REBAR, BK.ARMORED, 3, 120, 0,
		Color("#717F91"), 0.0, 0.30, 0.86, 8, false, true, false, EL.NONE, AM.METAL, STYLE_METAL))
	_register(_make_mat(MAT_GLASS, BK.STANDARD, 1, 50, 0,
		Color("#9EDBF7"), 0.10, 0.10, 0.12, 1, false, false, false, EL.NONE, AM.GLASS, STYLE_GLASS_ICE))
	_register(_make_mat(MAT_PLASTER, BK.STANDARD, 1, 35, 0,
		Color("#EFE0C4"), 0.0, 0.84, 0.0, 2, false, false, false, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_SANDSTONE, BK.STANDARD, 2, 50, 0,
		Color("#DBA968"), 0.0, 0.84, 0.0, 4, false, false, false, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_SLATE_ROOF, BK.STANDARD, 1, 40, 0,
		Color("#4E5D73"), 0.0, 0.80, 0.04, 3, false, false, false, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_TERRACOTTA_ROOF, BK.STANDARD, 1, 40, 0,
		Color("#DA5830"), 0.0, 0.80, 0.02, 3, false, false, false, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_STONE_MASONRY, BK.STANDARD, 2, 60, 0,
		Color("#989CA0"), 0.0, 0.82, 0.02, 5, false, false, false, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_FOLIAGE_PINE, BK.STANDARD, 1, 15, 0,
		Color("#236B30"), 0.0, 0.92, 0.0, 1, true, false, true, EL.NONE, AM.WOOD, STYLE_TERRAIN_SOFT))
	_register(_make_mat(MAT_INDUSTRIAL_PIPE, BK.STANDARD, 2, 75, 0,
		Color("#D69B2E"), 0.0, 0.34, 0.78, 5, false, true, false, EL.NONE, AM.METAL, STYLE_METAL))
	_register_tactical_materials()


static func _register_tactical_materials() -> void:
	var BK := VoxelTypes.BrickKind
	var EL := VoxelTypes.Element
	var AM := VoxelTypes.AudioMaterial

	# === TACTICAL, ARMORED, EXPLOSIVE, ELEMENTAL, ADVERSARIAL & CORES (25..51) ===
	_register(_make_mat(MAT_ARMORED_STEEL, BK.ARMORED, 3, 150, 0,
		Color("#8593A6"), 0.0, 0.28, 0.88, 9, false, true, false, EL.NONE, AM.METAL, STYLE_METAL))
	_register(_make_mat(MAT_REINFORCED, BK.REINFORCED, 5, 250, 0,
		Color("#5E6678"), 0.0, 0.72, 0.35, 11, false, true, false, EL.NONE, AM.METAL, STYLE_REINFORCED))
	_register(_make_mat(MAT_ICE_ARMOR, BK.ARMORED, 3, 140, 0,
		Color("#6EC9F2"), 0.15, 0.12, 0.15, 6, false, false, false, EL.NONE, AM.GLASS, STYLE_GLASS_ICE))
	_register(_make_mat(MAT_OBSIDIAN_TRIM, BK.INDESTRUCTIBLE, 255, 0, 0,
		Color("#232938"), 0.0, 0.82, 0.22, 255, false, false, false, EL.NONE, AM.METAL, STYLE_BEDROCK))
	_register(_make_mat(MAT_FUEL_BARREL, BK.EXPLOSIVE, 1, 180, 5,
		Color("#E63E2C"), 0.90, 0.34, 0.32, 2, true, false, false, EL.NONE, AM.EXPLOSIVE, STYLE_EXPLOSIVE))
	_register(_make_mat(MAT_PROPANE_SILO, BK.EXPLOSIVE, 1, 240, 7,
		Color("#FF7F1C"), 1.15, 0.32, 0.35, 2, true, false, false, EL.NONE, AM.EXPLOSIVE, STYLE_EXPLOSIVE))
	_register(_make_mat(MAT_NITRO_PIPE, BK.EXPLOSIVE, 1, 160, 4,
		Color("#F5B824"), 1.00, 0.34, 0.42, 2, true, true, false, EL.NONE, AM.EXPLOSIVE, STYLE_EXPLOSIVE))
	_register(_make_mat(MAT_CORE_MAGENTA, BK.CORE, 1, 1000, 0,
		Color("#FF14B4"), 3.30, 0.12, 0.25, 4, false, false, false, EL.NONE, AM.CORE, STYLE_CORE))
	_register(_make_mat(MAT_CORE_CYAN, BK.CORE, 1, 1000, 0,
		Color("#00F0FF"), 3.30, 0.12, 0.25, 4, false, false, false, EL.NONE, AM.CORE, STYLE_CORE))
	_register(_make_mat(MAT_SHIELD_GEN_A, BK.SHIELD_GEN, 2, 350, 0,
		Color("#22E88A"), 1.80, 0.28, 0.78, 5, false, true, false, EL.NONE, AM.METAL, STYLE_TECH_GATE))
	_register(_make_mat(MAT_SHIELD_GEN_B, BK.SHIELD_GEN, 2, 350, 0,
		Color("#FFD238"), 1.80, 0.28, 0.78, 5, false, true, false, EL.NONE, AM.METAL, STYLE_TECH_GATE))
	_register(_make_mat(MAT_HOLO_BARRIER, BK.STANDARD, 2, 90, 0,
		Color("#4CD8FF"), 1.20, 0.16, 0.20, 4, false, true, false, EL.NONE, AM.GLASS, STYLE_TECH_GATE))
	_register(_make_mat(MAT_LOCK_NODE, BK.LOCK_NODE, 2, 350, 0,
		Color("#FFB91C"), 1.95, 0.28, 0.78, 5, false, true, false, EL.NONE, AM.METAL, STYLE_TECH_GATE))
	_register(_make_mat(MAT_VAULT_GATE, BK.VAULT_GATE, 255, 0, 0,
		Color("#424A56"), 0.35, 0.32, 0.82, 255, false, true, false, EL.NONE, AM.METAL, STYLE_TECH_GATE))
	_register(_make_mat(MAT_REGEN_CRYSTAL, BK.REGEN, 3, 220, 0,
		Color("#4CEB9A"), 1.35, 0.14, 0.15, 5, false, false, false, EL.NONE, AM.GLASS, STYLE_REGEN))
	_register(_make_mat(MAT_INFUSER_FIRE, BK.INFUSER, 2, 200, 0,
		Color("#FF5818"), 2.40, 0.18, 0.35, 3, false, false, false, EL.FIRE, AM.GLASS, STYLE_INFUSER))
	_register(_make_mat(MAT_INFUSER_FROST, BK.INFUSER, 2, 200, 0,
		Color("#66F0FF"), 2.40, 0.18, 0.35, 3, false, false, false, EL.FROST, AM.GLASS, STYLE_INFUSER))
	_register(_make_mat(MAT_INFUSER_VOLT, BK.INFUSER, 2, 200, 0,
		Color("#C44DFF"), 2.40, 0.18, 0.35, 3, false, true, false, EL.LIGHTNING, AM.GLASS, STYLE_INFUSER))
	_register(_make_mat(MAT_PRISM, BK.PRISM, 1, 300, 0,
		Color("#E59BFF"), 2.10, 0.10, 0.18, 2, false, false, false, EL.NONE, AM.GLASS, STYLE_GLASS_ICE))
	_register(_make_mat(MAT_BUMPER, BK.BUMPER, 255, 0, 0,
		Color("#7DFF2E"), 1.50, 0.22, 0.45, 255, false, false, false, EL.NONE, AM.METAL, STYLE_BUMPER))
	_register(_make_mat(MAT_TURRET, BK.TURRET, 3, 450, 0,
		Color("#E83C1E"), 2.10, 0.32, 0.80, 6, false, true, false, EL.FIRE, AM.METAL, STYLE_TURRET))
	_register(_make_mat(MAT_MAGMA_SLAG, BK.MAGMA_SLAG, 4, 240, 0,
		Color("#D64016"), 1.95, 0.72, 0.18, 8, false, false, false, EL.FIRE, AM.STONE, STYLE_MAGMA_SLAG))
	_register(_make_mat(MAT_WOOD_CRATE, BK.STANDARD, 1, 30, 0,
		Color("#BC8B50"), 0.0, 0.78, 0.0, 1, true, false, false, EL.NONE, AM.WOOD, STYLE_WOOD))
	_register(_make_mat(MAT_HAZARD_CURB, BK.STANDARD, 2, 25, 0,
		Color("#DFB230"), 0.0, 0.80, 0.05, 4, false, false, true, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_BRICK_TAN, BK.STANDARD, 1, 40, 0,
		Color("#C7956B"), 0.0, 0.82, 0.02, 3, false, false, false, EL.NONE, AM.STONE, STYLE_STONE))
	_register(_make_mat(MAT_SPEED_ARMOR, BK.SPEED_ARMOR, 2, 260, 0,
		Color("#4E6888"), 0.35, 0.22, 0.92, 10, false, true, false, EL.NONE, AM.METAL, STYLE_REINFORCED))
	_register(_make_mat(MAT_RESONANCE_CRYSTAL, BK.RESONANCE_CRYSTAL, 1, 320, 0,
		Color("#52F5E8"), 2.40, 0.08, 0.18, 2, false, false, false, EL.NONE, AM.GLASS, STYLE_GLASS_ICE))
	_register(_make_mat(MAT_ROCKET_TANK, BK.EXPLOSIVE, 1, 220, 0,
		Color("#E8263A"), 1.25, 0.28, 0.65, 2, true, false, false, EL.NONE, AM.METAL, STYLE_EXPLOSIVE))
	_register(_make_mat(MAT_CRANE_CABLE, BK.STANDARD, 1, 180, 0,
		Color("#A8B4C4"), 0.15, 0.26, 0.90, 2, false, true, false, EL.NONE, AM.METAL, STYLE_METAL))
	_register(_make_mat(MAT_COPPER_CONDUIT, BK.REINFORCED, 4, 260, 0,
		Color("#E0843C"), 0.60, 0.24, 0.92, 8, false, true, false, EL.NONE, AM.METAL, STYLE_METAL))
	_register(_make_mat(MAT_MACHINERY_ROTOR, BK.REINFORCED, 2, 280, 0,
		Color("#B88A38"), 0.45, 0.24, 0.92, 6, false, true, false, EL.NONE, AM.METAL, STYLE_METAL))


static func _make_mat(
	p_id: int,
	p_kind: int,
	p_hp: int,
	p_score: int,
	p_exp_r: int,
	p_color: Color,
	p_emissive: float,
	p_roughness: float,
	p_metallic: float,
	p_hardness: int,
	p_flammable: bool,
	p_conductive: bool,
	p_is_terrain: bool,
	p_element: int,
	p_audio_mat: int,
	p_style_id: int
) -> VoxelTypes.MaterialDef:
	var m := VoxelTypes.MaterialDef.new()
	m.id = p_id
	m.kind = p_kind
	m.hp = p_hp
	m.score = p_score
	m.explosion_radius = p_exp_r
	m.color = p_color
	m.emissive = p_emissive
	m.roughness = p_roughness
	m.metallic = p_metallic
	m.hardness = clampi(p_hardness, 1, 255)
	m.flammable = p_flammable
	m.conductive = p_conductive
	m.is_terrain = p_is_terrain
	m.element = p_element
	m.audio_mat = p_audio_mat
	m.style_id = p_style_id
	return m


static func _register(mat: VoxelTypes.MaterialDef) -> void:
	var id: int = mat.id
	_materials[id] = mat
	if id >= 0 and id < _mat_lut.size():
		_mat_lut[id] = mat
		_mat_kind[id] = mat.kind
		_mat_hp[id] = clampi(mat.hp, 0, 255)
		_mat_hardness[id] = clampi(mat.hardness, 1, 255)
		_mat_score[id] = mat.score
		_mat_exp_radius[id] = clampi(mat.explosion_radius, 0, 255)
		_mat_color[id] = mat.color
		_mat_emissive[id] = mat.emissive
		_mat_element[id] = mat.element
		_mat_audio[id] = mat.audio_mat
		_mat_style[id] = clampi(mat.style_id, 0, 15)
		var fbits: int = 0
		if mat.is_terrain:
			fbits |= FLAG_BIT_TERRAIN
		if mat.flammable:
			fbits |= FLAG_BIT_FLAMMABLE
		if mat.conductive:
			fbits |= FLAG_BIT_CONDUCTIVE
		_mat_flags_bits[id] = fbits


static func get_material(id: int) -> VoxelTypes.MaterialDef:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_lut.size():
		return _mat_lut[id]
	return _empty_mat


static func get_all_materials() -> Dictionary:
	if not _initialized:
		_ensure_init()
	return _materials.duplicate()


static func get_kind(id: int) -> int:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_kind.size():
		return _mat_kind[id]
	return VoxelTypes.BrickKind.EMPTY


static func get_hp(id: int) -> int:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_hp.size():
		return _mat_hp[id]
	return 0


static func get_hardness(id: int) -> int:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_hardness.size():
		return _mat_hardness[id]
	return 1


static func get_score(id: int) -> int:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_score.size():
		return _mat_score[id]
	return 0


static func get_explosion_radius(id: int) -> int:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_exp_radius.size():
		return _mat_exp_radius[id]
	return 0


static func get_color(id: int) -> Color:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_color.size():
		return _mat_color[id]
	return Color.BLACK


static func get_emissive(id: int) -> float:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_emissive.size():
		return _mat_emissive[id]
	return 0.0


static func get_element(id: int) -> int:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_element.size():
		return _mat_element[id]
	return VoxelTypes.Element.NONE


static func get_audio_mat(id: int) -> int:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_audio.size():
		return _mat_audio[id]
	return VoxelTypes.AudioMaterial.STONE


static func get_style_id(id: int) -> int:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_style.size():
		return _mat_style[id]
	return STYLE_STONE


static func is_terrain(id: int) -> bool:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_flags_bits.size():
		return (_mat_flags_bits[id] & FLAG_BIT_TERRAIN) != 0
	return false


static func is_flammable(id: int) -> bool:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_flags_bits.size():
		return (_mat_flags_bits[id] & FLAG_BIT_FLAMMABLE) != 0
	return false


static func is_conductive(id: int) -> bool:
	if not _initialized:
		_ensure_init()
	if id >= 0 and id < _mat_flags_bits.size():
		return (_mat_flags_bits[id] & FLAG_BIT_CONDUCTIVE) != 0
	return false


static func find_nearest_architectural_mat(col: Color) -> int:
	if not _initialized:
		_ensure_init()
	# Matches arbitrary .vox RGBA colors against terrain & architectural materials (2..24, 47..49)
	var best_id: int = MAT_STONE_MASONRY
	var best_dist: float = INF
	for id: int in range(2, 25):
		var c: Color = _mat_color[id]
		var dr: float = (col.r - c.r) * 0.30
		var dg: float = (col.g - c.g) * 0.59
		var db: float = (col.b - c.b) * 0.11
		var d: float = dr * dr + dg * dg + db * db
		if d < best_dist:
			best_dist = d
			best_id = id
	for id: int in [MAT_WOOD_CRATE, MAT_HAZARD_CURB, MAT_BRICK_TAN]:
		var c: Color = _mat_color[id]
		var dr: float = (col.r - c.r) * 0.30
		var dg: float = (col.g - c.g) * 0.59
		var db: float = (col.b - c.b) * 0.11
		var d: float = dr * dr + dg * dg + db * db
		if d < best_dist:
			best_dist = d
			best_id = id
	return best_id
