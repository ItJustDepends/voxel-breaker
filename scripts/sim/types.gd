class_name VoxelTypes
extends RefCounted

enum BrickKind {
	EMPTY = 0,
	STANDARD = 1,
	ARMORED = 2,
	EXPLOSIVE = 3,
	CORE = 4,
	INDESTRUCTIBLE = 5,
	REINFORCED = 6,
	SHIELD_GEN = 7,
	LOCK_NODE = 8,
	VAULT_GATE = 9,
	REGEN = 10,
	INFUSER = 11,
	PRISM = 12,
	BUMPER = 13,
	TURRET = 14,
	MAGMA_SLAG = 15,
	SPEED_ARMOR = 16,
	RESONANCE_CRYSTAL = 17,
}

enum WeaponArchetype {
	BAT = 0,
	SLEDGE = 1,
	RACKET = 2,
	GAUNTLETS = 3,
}

enum CorridorGateKind {
	HOOP_DAMAGE_2X = 0,
	HOOP_DAMAGE_4X = 1,
	GATE_SPEED_BOOST = 2,
	GATE_CHRONO_BRAKE = 3,
	RING_ELEM_INFUSE = 4,
}

enum ParachuteCrateKind {
	CRATE_SCRAP_BURST = 0,
	CRATE_ELEM_REFILL = 1,
	CRATE_SUPER_REACH = 2,
}

enum Element {
	NONE = 0,
	FIRE = 1,
	FROST = 2,
	LIGHTNING = 3,
	POISON = 4,
	VOID = 5,
}

enum ElemStatus {
	NONE = 0,
	BURNING = 1,
	FROZEN = 2,
	SHOCKED = 3,
	POISONED = 4,
}

enum AudioMaterial {
	STONE = 0,
	DIRT = 1,
	WOOD = 2,
	METAL = 3,
	GLASS = 4,
	EXPLOSIVE = 5,
	CORE = 6,
}

enum SwingPhase {
	IDLE = 0,
	WINDUP = 1,
	ACTIVE = 2,
	RECOVERY = 3,
}

enum HitGrade {
	NONE = 0,
	BUNT = 1,
	EARLY = 2,
	LATE = 3,
	GOOD = 4,
	SWEET_SPOT = 5,
}

enum GamePhase {
	TITLE = 0,
	SERVE = 1,
	PLAYING = 2,
	STAGE_CLEAR = 3,
	GAME_OVER = 4,
	VICTORY = 5,
	EXPANDING = 6,
}

enum CrewUnitId {
	ROOKIE_BATTER = 0,
	PITCHING_CANNON = 1,
	MAGNET_DRONE = 2,
	PRO_SLUGGER = 3,
	PYRO_PITCHER = 4,
	CRYO_GUNNER = 5,
	TESLA_COIL = 6,
	DEMO_SAPPER = 7,
	SPLIT_PROJECTOR = 8,
	ORBITAL_BEAM = 9,
}

enum FrenzyType {
	NONE = 0,
	DEMOLITION_FRENZY = 1,
	BALL_STORM = 2,
	CRATER_JACKPOT = 3,
	SLUGGER_FEVER = 4,
}

enum BiomeId {
	GOLDEN_VIADUCT = 0,
	INDUSTRIAL_DEPOT = 1,
	NORDIC_FROSTSPIRE = 2,
	CLOCKWORK_GORGE = 3,
	SUNSET_FORTRESS = 4,
}

enum TempoPreset {
	FAST = 0,
	BALANCED = 1,
	DELIBERATE = 2,
}

# World Grid (+50% Spacious Scale defaults + Max Tiered Backing 96x64x128 @ 0.46875 -> 192 chunks)
const GRID_W: int = 64
const GRID_H: int = 40
const GRID_D: int = 96
const MAX_GRID_W: int = 96
const MAX_GRID_H: int = 64
const MAX_GRID_D: int = 128
const GRID_VOXEL_SIZE: float = 0.46875
const GRID_ORIGIN: Vector3 = Vector3(-15.0, 0.0, -48.0)
const MAX_GRID_ORIGIN: Vector3 = Vector3(-22.5, 0.0, -63.0)
const CHUNK_SIZE: int = 16
const CHUNKS_X: int = 4
const CHUNKS_Y: int = 3
const CHUNKS_Z: int = 6
const TOTAL_CHUNKS: int = 72
const MAX_CHUNKS_X: int = 6
const MAX_CHUNKS_Y: int = 4
const MAX_CHUNKS_Z: int = 8
const MAX_TOTAL_CHUNKS: int = 192

# Court & Player Infield Bounds (+50% Grand Stadium: 30 x 20 x 58 u)
const COURT_MIN: Vector3 = Vector3(-15.0, 0.0, -48.0)
const COURT_MAX: Vector3 = Vector3(15.0, 20.0, 10.0)
const PLAYER_MIN_X: float = -13.8
const PLAYER_MAX_X: float = 13.8
const PLAYER_MIN_Z: float = -11.5
const PLAYER_MAX_Z: float = 6.5
const APRON_GROUND_Y: float = 0.9375
const PLAYER_SPAWN_POS: Vector3 = Vector3(0.0, 0.9375, 3.0)
const PLAYER_MAX_STEP_UP: float = 0.96
const FORECOURT_Z: float = -12.0
const STRIKE_Z: float = 0.0
const BALL_RADIUS: float = 0.42

# Entity Pool Caps (Incremental Pivot: up to 50 simultaneous balls + hired crew)
const MAX_BALLS: int = 3
const MAX_SIM_BALLS: int = 50
const MAX_SPLIT_GATES: int = 4
const MAX_CREW_VISUAL: int = 8
const MAX_CANNONS_VISUAL: int = 2
const MAX_DRONES_VISUAL: int = 2
const CREW_UNIT_COUNT: int = 10
const MAX_ORBS: int = 4
const MAX_HAZARDS: int = 6
const MAX_CORRIDOR_GATES: int = 4
const MAX_PARACHUTE_CRATES: int = 2
const SPEED_ARMOR_MIN_SPEED: float = 34.0
const RESONANCE_CRYSTAL_MAX_SPEED: float = 22.0

# Aiming Arc Limits
const AIM_YAW_MAX_DEG: float = 55.0
const AIM_PITCH_MIN_DEG: float = -28.0
const AIM_PITCH_MAX_DEG: float = 42.0

# Legacy strike-plane clamp aliases (preserved & scaled for compatibility)
const BAT_MIN_X: float = -13.8
const BAT_MAX_X: float = 13.8
const BAT_MIN_Y: float = 0.9375
const BAT_MAX_Y: float = 18.0

# VoxelGrid flag bits
const FLAG_DIRTY: int = 1
const FLAG_TERRAIN: int = 2
const FLAG_ANCHOR: int = 4
const FLAG_SHIELDED: int = 8
const FLAG_LOAD_BEARING: int = 16


class PlotTierSpec extends RefCounted:
	var tier: int = 0
	var name: String = "Timber Mill & Stone Compound"
	var grid_w: int = 64
	var grid_h: int = 48
	var grid_d: int = 80
	var active_min_cell: Vector3i = Vector3i(16, 0, 48)
	var active_max_cell: Vector3i = Vector3i(80, 48, 128)
	var origin: Vector3 = Vector3(-15.0, 0.0, -40.5)
	var court_min: Vector3 = Vector3(-15.0, 0.0, -40.5)
	var court_max: Vector3 = Vector3(15.0, 24.0, 10.0)
	var player_min_x: float = -13.8
	var player_max_x: float = 13.8
	var player_min_z: float = -11.5
	var player_max_z: float = 6.5
	var forecourt_z: float = -12.0

	static func for_tier(p_tier: int) -> PlotTierSpec:
		var clamped: int = clampi(p_tier, 0, 3)
		var spec := PlotTierSpec.new()
		spec.tier = clamped
		match clamped:
			0:
				spec.name = "Timber Mill & Stone Compound"
				spec.grid_w = 64
				spec.grid_h = 48
				spec.grid_d = 80
				spec.active_min_cell = Vector3i(16, 0, 48)
				spec.active_max_cell = Vector3i(80, 48, 128)
				spec.origin = Vector3(-15.0, 0.0, -40.5)
				spec.court_min = Vector3(-15.0, 0.0, -40.5)
				spec.court_max = Vector3(15.0, 24.0, 10.0)
				spec.player_min_x = -13.8
				spec.player_max_x = 13.8
				spec.player_min_z = -11.5
				spec.player_max_z = 6.5
				spec.forecourt_z = -12.0
			1:
				spec.name = "Industrial Refinery Complex"
				spec.grid_w = 80
				spec.grid_h = 48
				spec.grid_d = 96
				spec.active_min_cell = Vector3i(8, 0, 32)
				spec.active_max_cell = Vector3i(88, 48, 128)
				spec.origin = Vector3(-18.75, 0.0, -48.0)
				spec.court_min = Vector3(-18.75, 0.0, -48.0)
				spec.court_max = Vector3(18.75, 24.0, 10.5)
				spec.player_min_x = -16.2
				spec.player_max_x = 16.2
				spec.player_min_z = -12.0
				spec.player_max_z = 7.0
				spec.forecourt_z = -12.5
			2:
				spec.name = "Grand Citadel Stronghold"
				spec.grid_w = 96
				spec.grid_h = 64
				spec.grid_d = 112
				spec.active_min_cell = Vector3i(0, 0, 16)
				spec.active_max_cell = Vector3i(96, 64, 128)
				spec.origin = Vector3(-22.5, 0.0, -55.5)
				spec.court_min = Vector3(-22.5, 0.0, -55.5)
				spec.court_max = Vector3(22.5, 32.0, 11.0)
				spec.player_min_x = -18.0
				spec.player_max_x = 18.0
				spec.player_min_z = -12.5
				spec.player_max_z = 7.5
				spec.forecourt_z = -13.0
			_:
				spec.name = "Colossal Voxel Megacomplex"
				spec.grid_w = 96
				spec.grid_h = 64
				spec.grid_d = 128
				spec.active_min_cell = Vector3i(0, 0, 0)
				spec.active_max_cell = Vector3i(96, 64, 128)
				spec.origin = Vector3(-22.5, 0.0, -63.0)
				spec.court_min = Vector3(-22.5, 0.0, -63.0)
				spec.court_max = Vector3(22.5, 32.0, 11.5)
				spec.player_min_x = -18.5
				spec.player_max_x = 18.5
				spec.player_min_z = -13.0
				spec.player_max_z = 8.0
				spec.forecourt_z = -13.5
		return spec


class TempoConfig extends RefCounted:
	var preset: int = TempoPreset.BALANCED
	var code: String = "B"
	var label: String = "BALANCED"
	var outbound_base_speed: float = 19.8
	var outbound_max_speed: float = 30.0
	var return_speed_min: float = 11.2
	var return_speed_max: float = 15.8
	var return_gravity: float = 10.2
	var max_return_yaw_deg: float = 31.0
	var bunt_speed: float = 13.8
	var run_speed: float = 12.8
	var dash_speed: float = 26.0
	var sweet_spot_window: float = 0.068
	var good_window: float = 0.115
	var turret_fire_interval: float = 5.2
	var hazard_speed: float = 11.5
	var orb_speed: float = 7.5

	static func for_preset(p: int) -> TempoConfig:
		var clamped: int = clampi(p, TempoPreset.FAST, TempoPreset.DELIBERATE)
		var cfg := TempoConfig.new()
		cfg.preset = clamped
		match clamped:
			TempoPreset.FAST:
				cfg.code = "A"
				cfg.label = "FAST ARCADE"
				cfg.outbound_base_speed = 24.6
				cfg.outbound_max_speed = 36.0
				cfg.return_speed_min = 14.5
				cfg.return_speed_max = 20.0
				cfg.return_gravity = 12.6
				cfg.max_return_yaw_deg = 34.0
				cfg.bunt_speed = 15.8
				cfg.run_speed = 13.5
				cfg.dash_speed = 27.0
				cfg.sweet_spot_window = 0.055
				cfg.good_window = 0.095
				cfg.turret_fire_interval = 4.2
				cfg.hazard_speed = 14.0
				cfg.orb_speed = 8.5
			TempoPreset.DELIBERATE:
				cfg.code = "C"
				cfg.label = "DELIBERATE"
				cfg.outbound_base_speed = 16.4
				cfg.outbound_max_speed = 24.0
				cfg.return_speed_min = 8.8
				cfg.return_speed_max = 12.8
				cfg.return_gravity = 8.4
				cfg.max_return_yaw_deg = 28.0
				cfg.bunt_speed = 11.6
				cfg.run_speed = 12.0
				cfg.dash_speed = 24.5
				cfg.sweet_spot_window = 0.082
				cfg.good_window = 0.135
				cfg.turret_fire_interval = 6.4
				cfg.hazard_speed = 9.5
				cfg.orb_speed = 6.5
			_:
				cfg.code = "B"
				cfg.label = "BALANCED"
				cfg.outbound_base_speed = 19.8
				cfg.outbound_max_speed = 30.0
				cfg.return_speed_min = 11.2
				cfg.return_speed_max = 15.8
				cfg.return_gravity = 10.2
				cfg.max_return_yaw_deg = 31.0
				cfg.bunt_speed = 13.8
				cfg.run_speed = 12.8
				cfg.dash_speed = 26.0
				cfg.sweet_spot_window = 0.068
				cfg.good_window = 0.115
				cfg.turret_fire_interval = 5.2
				cfg.hazard_speed = 11.5
				cfg.orb_speed = 7.5
		return cfg


class MaterialDef extends RefCounted:
	var id: int = 0
	var kind: int = BrickKind.EMPTY
	var hp: int = 0
	var score: int = 0
	var explosion_radius: int = 0
	var color: Color = Color.WHITE
	var emissive: float = 0.0
	var roughness: float = 0.72
	var metallic: float = 0.0
	var hardness: int = 2
	var flammable: bool = false
	var conductive: bool = false
	var is_terrain: bool = false
	var element: int = Element.NONE
	var audio_mat: int = AudioMaterial.STONE
	var style_id: int = 0

	func _init(
		p_id: int = 0,
		p_kind: int = BrickKind.EMPTY,
		p_hp: int = 0,
		p_score: int = 0,
		p_explosion_radius: int = 0,
		p_color: Color = Color.WHITE,
		p_emissive: float = 0.0,
		p_roughness: float = 0.72,
		p_metallic: float = 0.0,
		p_hardness: int = 2,
		p_flammable: bool = false,
		p_conductive: bool = false,
		p_is_terrain: bool = false,
		p_element: int = Element.NONE,
		p_audio_mat: int = AudioMaterial.STONE,
		p_style_id: int = 0
	) -> void:
		id = p_id
		kind = p_kind
		hp = p_hp
		score = p_score
		explosion_radius = p_explosion_radius
		color = p_color
		emissive = p_emissive
		roughness = p_roughness
		metallic = p_metallic
		hardness = clampi(p_hardness, 1, 255)
		flammable = p_flammable
		conductive = p_conductive
		is_terrain = p_is_terrain
		element = p_element
		audio_mat = p_audio_mat
		style_id = p_style_id


class WeaponConfig extends RefCounted:
	var weapon_id: String = "slugger_bat"
	var name: String = "Slugger Bat"
	var archetype: int = WeaponArchetype.BAT
	var half_extents: Vector3 = Vector3(2.45, 2.10, 1.50)
	var swing_reach_xz: float = 2.45
	var swing_reach_y: float = 2.10
	var dash_reach_bonus: float = 0.45
	var air_slam_reach_bonus: float = 0.55
	var air_slam_speed_mult: float = 1.18
	var bunt_reach: float = 2.15
	var windup_time: float = 0.045
	var active_time: float = 0.14
	var recovery_time: float = 0.12
	var sweet_spot_window: float = 0.068
	var good_window: float = 0.115
	var base_speed: float = 24.0
	var sweet_speed_mult: float = 1.35
	var sweet_spot_dmg_mult: float = 1.20
	var bunt_speed: float = 16.5
	var hitstop_sweet: float = 0.070
	var hitstop_good: float = 0.032
	var hitstop_early_late: float = 0.024
	var aim_assist_deg: float = 3.0
	var serve_aim_assist_deg: float = 0.0
	var multi_hit_cap: int = 1
	var crater_bonus: float = 0.0
	var armor_pen_mult: float = 1.0
	var aoe_turret_deflect: bool = false
	var magnus_spin: bool = false
	var dual_elem_primer: bool = false

	static func slugger_bat() -> WeaponConfig:
		var cfg := WeaponConfig.new()
		cfg.weapon_id = "slugger_bat"
		cfg.name = "Demolition Bat"
		cfg.archetype = WeaponArchetype.BAT
		cfg.half_extents = Vector3(2.45, 2.10, 1.50)
		cfg.swing_reach_xz = 2.45
		cfg.swing_reach_y = 2.10
		cfg.dash_reach_bonus = 0.45
		cfg.air_slam_reach_bonus = 0.55
		cfg.air_slam_speed_mult = 1.18
		cfg.bunt_reach = 2.15
		cfg.windup_time = 0.045
		cfg.active_time = 0.14
		cfg.recovery_time = 0.12
		cfg.sweet_spot_window = 0.068
		cfg.good_window = 0.115
		cfg.base_speed = 24.0
		cfg.sweet_speed_mult = 1.35
		cfg.sweet_spot_dmg_mult = 1.20
		cfg.bunt_speed = 16.5
		cfg.hitstop_sweet = 0.070
		cfg.hitstop_good = 0.032
		cfg.hitstop_early_late = 0.024
		cfg.aim_assist_deg = 3.0
		cfg.serve_aim_assist_deg = 0.0
		cfg.multi_hit_cap = 1
		cfg.crater_bonus = 0.0
		cfg.armor_pen_mult = 1.0
		cfg.aoe_turret_deflect = false
		cfg.magnus_spin = false
		cfg.dual_elem_primer = false
		return cfg

	static func bulldozer_sledge() -> WeaponConfig:
		var cfg := slugger_bat()
		cfg.weapon_id = "bulldozer_sledge"
		cfg.name = "Demolition Sledge"
		cfg.archetype = WeaponArchetype.SLEDGE
		cfg.half_extents = Vector3(3.30, 2.84, 2.02)
		cfg.swing_reach_xz = 3.58
		cfg.swing_reach_y = 3.04
		cfg.bunt_reach = 2.90
		cfg.recovery_time = 0.138
		cfg.sweet_spot_dmg_mult = 1.0
		cfg.crater_bonus = 2.0
		cfg.armor_pen_mult = 1.30
		cfg.aoe_turret_deflect = true
		cfg.hitstop_sweet = 0.082
		return cfg

	static func ace_racket() -> WeaponConfig:
		var cfg := slugger_bat()
		cfg.weapon_id = "ace_racket"
		cfg.name = "Power Racket"
		cfg.archetype = WeaponArchetype.RACKET
		cfg.half_extents = Vector3(2.58, 2.20, 1.58)
		cfg.swing_reach_xz = 2.78
		cfg.swing_reach_y = 2.36
		cfg.recovery_time = 0.066
		cfg.sweet_spot_dmg_mult = 1.0
		cfg.multi_hit_cap = 3
		cfg.magnus_spin = true
		cfg.hitstop_sweet = 0.056
		return cfg

	static func alchemist_gauntlets() -> WeaponConfig:
		var cfg := slugger_bat()
		cfg.weapon_id = "alchemist_gauntlets"
		cfg.name = "Reactor Gauntlets"
		cfg.archetype = WeaponArchetype.GAUNTLETS
		cfg.recovery_time = 0.114
		cfg.sweet_spot_dmg_mult = 1.0
		cfg.dual_elem_primer = true
		return cfg

	static func for_archetype(arch: int) -> WeaponConfig:
		match arch:
			WeaponArchetype.SLEDGE:
				return bulldozer_sledge()
			WeaponArchetype.RACKET:
				return ace_racket()
			WeaponArchetype.GAUNTLETS:
				return alchemist_gauntlets()
			_:
				return slugger_bat()

	static func from_character_spec(spec: Dictionary) -> WeaponConfig:
		var arch: int = int(spec.get("archetype", WeaponArchetype.BAT))
		var cfg := for_archetype(arch)
		if not spec.is_empty():
			var wname: String = str(spec.get("weapon_name", cfg.name))
			if not wname.is_empty():
				cfg.name = wname
			var reach_m: float = clampf(float(spec.get("reach_mult", 1.0)), 0.7, 2.0)
			cfg.swing_reach_xz = 2.65 * reach_m
			cfg.swing_reach_y = 2.25 * reach_m
			cfg.half_extents = Vector3(2.45 * reach_m, 2.10 * reach_m, 1.50 * reach_m)
			cfg.recovery_time = 0.12 * clampf(float(spec.get("recovery_mult", 1.0)), 0.35, 2.0)
			cfg.sweet_spot_dmg_mult = maxf(0.5, float(spec.get("sweet_spot_mult", cfg.sweet_spot_dmg_mult)))
			cfg.crater_bonus = maxf(0.0, float(spec.get("crater_bonus", cfg.crater_bonus)))
			cfg.armor_pen_mult = maxf(1.0, float(spec.get("armor_pen_mult", cfg.armor_pen_mult)))
			cfg.multi_hit_cap = maxi(1, int(spec.get("multi_hit_cap", cfg.multi_hit_cap)))
			cfg.magnus_spin = bool(spec.get("magnus_spin", cfg.magnus_spin))
			cfg.aoe_turret_deflect = bool(spec.get("aoe_turret_deflect", cfg.aoe_turret_deflect))
			cfg.dual_elem_primer = bool(spec.get("dual_elem_primer", cfg.dual_elem_primer))
		return cfg


class BallState extends RefCounted:
	var id: int = 0
	var pos: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO
	var prev_pos: Vector3 = Vector3.ZERO
	var speed: float = 24.0
	var radius: float = BALL_RADIUS
	var pierce_charges: int = 0
	var meteor: bool = false
	var spin: Vector3 = Vector3.ZERO
	var active: bool = false
	var element: int = Element.NONE
	var elem_charges: int = 0
	var overcharged: bool = false
	var forecourt_bounces: int = 0
	var return_gravity: float = 13.0
	var recycle_timer: float = 0.0
	var is_split_echo: bool = false
	var echo_life: float = 0.0
	var dmg_mult: float = 1.0
	var worker_shot: bool = false
	var reserved_for_player: bool = false
	var split_gen: int = 0
	var last_hit_source: String = "none" # "player", "crew", "clone", "none"
	var missed_by_player: bool = false
	var flyby_cooldown: float = 0.0
	var impact_tier: int = 0 # 0=Standard, 1=Charged, 2=Perfect, 3=Meteor, 4=Cataclysm
	var evolution_id: String = ""
	var spin_y: float = 0.0 # Magnus lateral curveball spin (Ace Racket)
	var corridor_dmg_mult: float = 1.0 # Multiplier from Corridor Power-Up Hoops
	var corridor_gate_mask: int = 0 # Bitmask of triggered corridor gates per outbound flight
	var crater_bonus: float = 0.0 # Additive voxel crater bonus (e.g. Bulldozer Sledge +2.0)
	var armor_pen_mult: float = 1.0 # Armored target multiplier (e.g. Bulldozer Sledge 1.30)


class GoldenPinataState extends RefCounted:
	var active: bool = false
	var pos: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO
	var life: float = 0.0
	var max_life: float = 16.0
	var radius: float = 1.15
	var bob_phase: float = 0.0


class SplitGateState extends RefCounted:
	var active: bool = false
	var id: int = 0
	var pos: Vector3 = Vector3.ZERO
	var half_extents: Vector3 = Vector3(1.6, 1.4, 0.45)
	var mult: int = 2
	var move_phase: float = 0.0
	var cooldown: float = 0.0


class CrewMemberState extends RefCounted:
	var active: bool = false
	var unit_type: int = CrewUnitId.ROOKIE_BATTER
	var slot_idx: int = 0
	var pos: Vector3 = Vector3.ZERO
	var prev_pos: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO
	var aim_yaw: float = 0.0
	var swing_timer: float = 0.0
	var rank_tier: int = 0
	var stack_count: int = 1
	var lane_x: float = 0.0
	var element: int = Element.NONE


class ElemOrbState extends RefCounted:
	var pos: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO
	var element: int = Element.NONE
	var active: bool = false
	var life: float = 0.0


class HazardOrbState extends RefCounted:
	var pos: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO
	var prev_pos: Vector3 = Vector3.ZERO
	var active: bool = false
	var parried: bool = false
	var radius: float = 0.42
	var life: float = 0.0
	var source_cell: Vector3i = Vector3i.ZERO


class PlayerState extends RefCounted:
	var pos: Vector3 = PLAYER_SPAWN_POS
	var prev_pos: Vector3 = PLAYER_SPAWN_POS
	var vel: Vector3 = Vector3.ZERO
	var aim_yaw: float = 0.0
	var aim_pitch: float = 0.08
	var aim_world_point: Vector3 = Vector3(0.0, 5.5, -28.0)
	var grounded: bool = true
	var dashing: bool = false
	var dash_timer: float = 0.0
	var dash_cooldown: float = 0.0
	var air_slam: bool = false
	var lunge_timer: float = 0.0
	var bunt_held: bool = false
	var bat_element: int = Element.NONE
	var bat_elem_swings: int = 0
	var character_id: String = "slugger"


class StageMetadata extends RefCounted:
	var name: String = ""
	var subtitle: String = ""
	var biome_id: int = BiomeId.GOLDEN_VIADUCT
	var core_count: int = 4
	var seed: int = 1001
	var plot_tier: int = 2
	var material_tier: int = 1
	var stage_number: int = 1
	var district_id: String = ""
	var district_name: String = ""
	var district_building_name: String = ""
	var district_mechanic: String = ""

	func _init(
		p_name: String = "",
		p_subtitle: String = "",
		p_biome_id: int = BiomeId.GOLDEN_VIADUCT,
		p_core_count: int = 4,
		p_seed: int = 1001,
		p_plot_tier: int = 2,
		p_material_tier: int = 1,
		p_stage_number: int = 1
	) -> void:
		name = p_name
		subtitle = p_subtitle
		biome_id = p_biome_id
		core_count = p_core_count
		seed = p_seed
		plot_tier = p_plot_tier
		material_tier = p_material_tier
		stage_number = p_stage_number
