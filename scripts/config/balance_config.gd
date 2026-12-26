class_name BalanceConfig
extends RefCounted

## Single centralized source of truth for game balance, grid/plot dimensions,
## economy scaling curves, tempo presets, and physics reachability bounds.
##
## All values mirror the live runtime definitions across:
##   - scripts/sim/types.gd
##   - scripts/incremental/economy_catalog.gd
##   - scripts/incremental/economy_state.gd
##   - scripts/incremental/save_manager.gd
##   - scripts/levels/diorama_kit.gd
##   - scripts/sim/swept_physics.gd
##   - scripts/sim/voxel_grid.gd

# =============================================================================
# 1. WORLD GRID & CHUNK DIMENSIONS
# =============================================================================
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

const APRON_GROUND_Y: float = 0.9375
const PLAYER_SPAWN_POS: Vector3 = Vector3(0.0, 0.9375, 3.0)
const PLAYER_MAX_STEP_UP: float = 0.96
const FORECOURT_Z: float = -12.0
const STRIKE_Z: float = 0.0
const BALL_RADIUS: float = 0.42
const MAX_SIM_BALLS: int = 50
const MAX_SPLIT_GATES: int = 4
const CREW_UNIT_COUNT: int = 10

# =============================================================================
# 2. PLOT TIER SPECIFICATIONS (Tier 0 .. Tier 3+)
# =============================================================================
const PLOT_TIER_MIN: int = 0
const PLOT_TIER_MAX: int = 3

const PLOT_TIERS: Array[Dictionary] = [
	{
		"tier": 0,
		"name": "Timber Mill & Stone Compound",
		"grid_w": 64,
		"grid_h": 48,
		"grid_d": 80,
		"active_min_cell": Vector3i(16, 0, 48),
		"active_max_cell": Vector3i(80, 48, 128),
		"origin": Vector3(-15.0, 0.0, -40.5),
		"court_min": Vector3(-15.0, 0.0, -40.5),
		"court_max": Vector3(15.0, 24.0, 10.0),
		"half_w": 15.0,
		"player_min_x": -13.8,
		"player_max_x": 13.8,
		"player_min_z": -11.5,
		"player_max_z": 6.5,
		"forecourt_z": -12.0,
		"foul_z_cell": 61,
		"scrap_mult": 1.0,
		"unlock_cost": {},
	},
	{
		"tier": 1,
		"name": "Industrial Refinery Complex",
		"grid_w": 80,
		"grid_h": 48,
		"grid_d": 96,
		"active_min_cell": Vector3i(8, 0, 32),
		"active_max_cell": Vector3i(88, 48, 128),
		"origin": Vector3(-18.75, 0.0, -48.0),
		"court_min": Vector3(-18.75, 0.0, -48.0),
		"court_max": Vector3(18.75, 24.0, 10.5),
		"half_w": 18.75,
		"player_min_x": -16.2,
		"player_max_x": 16.2,
		"player_min_z": -12.0,
		"player_max_z": 7.0,
		"forecourt_z": -12.5,
		"foul_z_cell": 76,
		"scrap_mult": 1.25,
		"unlock_cost": {"shards": 15.0, "scrap": 18_000_000.0},
	},
	{
		"tier": 2,
		"name": "Grand Citadel Stronghold",
		"grid_w": 96,
		"grid_h": 64,
		"grid_d": 112,
		"active_min_cell": Vector3i(0, 0, 16),
		"active_max_cell": Vector3i(96, 64, 128),
		"origin": Vector3(-22.5, 0.0, -55.5),
		"court_min": Vector3(-22.5, 0.0, -55.5),
		"court_max": Vector3(22.5, 32.0, 11.0),
		"half_w": 22.5,
		"player_min_x": -18.0,
		"player_max_x": 18.0,
		"player_min_z": -12.5,
		"player_max_z": 7.5,
		"forecourt_z": -13.0,
		"foul_z_cell": 91,
		"scrap_mult": 1.65,
		"unlock_cost": {"shards": 60.0, "scrap": 75_000_000.0},
	},
	{
		"tier": 3,
		"name": "Colossal Voxel Megacomplex",
		"grid_w": 96,
		"grid_h": 64,
		"grid_d": 128,
		"active_min_cell": Vector3i(0, 0, 0),
		"active_max_cell": Vector3i(96, 64, 128),
		"origin": Vector3(-22.5, 0.0, -63.0),
		"court_min": Vector3(-22.5, 0.0, -63.0),
		"court_max": Vector3(22.5, 32.0, 11.5),
		"half_w": 22.5,
		"player_min_x": -18.5,
		"player_max_x": 18.5,
		"player_min_z": -13.0,
		"player_max_z": 8.0,
		"forecourt_z": -13.5,
		"foul_z_cell": 106,
		"scrap_mult": 4.0,
		"unlock_cost": {"shards": 250.0, "scrap": 350_000_000.0},
	},
]

# =============================================================================
# 3. ASCENSION & DEMOLITION PERMIT CURVE
# =============================================================================
const ASCENSION_SCRAP_BASE: float = 100_000_000.0 # 100M lifetime Scrap for 1st Demolition Permit
const ASCENSION_PERMIT_EXPONENT: float = 3.0
const MAX_SAFE_PERMITS: float = 9.0e15
const PERMIT_SOFTCAP_COUNT: int = 100
const PERMIT_SOFTCAP_LOG_SCALE: float = 0.50
const PERMIT_DIVIDEND_PER_LEVEL: float = 0.25
const PERMIT_SCRAP_BONUS_PER_PERMIT: float = 0.10
const PERMIT_DMG_BONUS_PER_PERMIT: float = 0.15
const MILESTONE_STEPS: PackedInt32Array = [10, 25, 50, 100, 150, 200, 300, 500]

# Currency progression milestones
const ESSENCE_UNLOCK_STAGE: int = 2
const POST_ASC_RELIC_MIN_STAGE: int = 4
const STAGE_CLEAR_BASE_SHARDS: int = 3
const STAGE_CLEAR_SHARDS_PER_STAGE: int = 2
const STAGE_CLEAR_SHARDS_PER_TIER: int = 3
const STAGE_FIRST_CLEAR_SHARD_MULT: int = 3
const POST_ASC_FIRST_CLEAR_RELIC_MULT: int = 2

# =============================================================================
# 4. STAGE HP MULTIPLIER CURVE (Release 23C Multi-Minute Siege Curve)
# =============================================================================
const STAGE_HP_CURVE: PackedFloat32Array = [5.0, 98.0, 240.0, 380.0, 620.0]
const CORE_SIEGE_HP_CURVE: PackedInt32Array = [22, 34, 52, 76, 108]
const CORE_SIEGE_HP_CAP: int = 180
const STAGE0_SOFT_WOOD_HP_CAP: int = 5
const STAGE_HP_LATE_BASE: float = 2.2
const STAGE_HP_LATE_MAX_EXP: int = 10
const MATERIAL_TIER_HP_BASE: float = 1.6
const MATERIAL_TIER_HP_MAX_EXP: int = 8
const STRUCTURE_HP_CAP: int = 250
const TERRAIN_HP_STAGE_STEP: float = 0.45
const TERRAIN_HP_MULT_MAX: float = 5.0
const TERRAIN_HP_CAP: int = 12

# =============================================================================
# 5. BASE MATERIAL SCRAP TABLE
# =============================================================================
const BASE_SCRAP_SOFT_STANDARD: float = 0.055 # Wood / Dirt standard voxels
const BASE_SCRAP_DEFAULT: float = 0.055

const BASE_SCRAP_BY_KIND: Dictionary = {
	VoxelTypes.BrickKind.STANDARD: 0.068,
	VoxelTypes.BrickKind.ARMORED: 0.070,
	VoxelTypes.BrickKind.REINFORCED: 0.10,
	VoxelTypes.BrickKind.REGEN: 0.10,
	VoxelTypes.BrickKind.VAULT_GATE: 0.10,
	VoxelTypes.BrickKind.INFUSER: 0.14,
	VoxelTypes.BrickKind.PRISM: 0.14,
	VoxelTypes.BrickKind.EXPLOSIVE: 0.18,
	VoxelTypes.BrickKind.TURRET: 0.18,
	VoxelTypes.BrickKind.MAGMA_SLAG: 0.18,
	VoxelTypes.BrickKind.SHIELD_GEN: 0.18,
	VoxelTypes.BrickKind.LOCK_NODE: 0.18,
	VoxelTypes.BrickKind.CORE: 1.8,
}

# =============================================================================
# 6. COLLAPSE, REACTION, FRENZY & RECYCLE MULTIPLIERS
# =============================================================================
const COLLAPSE_SCRAP_MULT_BASE: float = 0.85
const COLLAPSE_SCRAP_MULT_PER_AVALANCHE_LV: float = 1.25

# Unified base operational Scrap/s per hired crew unit (before milestones, worker speed,
# global Scrap multiplier, stage material tier, twin cannons & recycle speed).
# Single source of truth shared by EconomyState, WorkerSim, UpgradePreview, and progression sim.
const CREW_BASE_SPS: PackedFloat32Array = [
	2.1,      # 0 ROOKIE_BATTER
	5.4,      # 1 PITCHING_CANNON
	3.2,      # 2 MAGNET_DRONE
	1.8,      # 3 PRO_SLUGGER
	1.4,      # 4 PYRO_PITCHER
	3.2,      # 5 CRYO_GUNNER
	9.5,      # 6 TESLA_COIL
	32.0,     # 7 DEMO_SAPPER
	125.0,    # 8 SPLIT_PROJECTOR
	620.0,    # 9 ORBITAL_BEAM
]

const REACTION_SCRAP_MULT_BASE: float = 0.60
const REACTION_SCRAP_MULT_PER_THERMAL_LV: float = 0.28
const REACTION_SCRAP_MULT_PER_LAB_LV: float = 0.10
const REACTION_SCRAP_MULT_PER_SURGE_LV: float = 0.16

const FRENZY_DEFAULT_DURATION_SEC: float = 6.0
const FRENZY_MIN_DURATION_SEC: float = 4.0
const FRENZY_MAX_CONCURRENT: int = 4
const FRENZY_DEMOLITION_SCRAP_MULT: float = 7.0
const FRENZY_BALL_STORM_BONUS_BALLS: int = 15
const FRENZY_CRATER_JACKPOT_RADIUS_MULT: float = 1.85
const FRENZY_CRATER_JACKPOT_SCRAP_MULT: float = 3.0
const FRENZY_SLUGGER_FEVER_SWING_MULT: float = 50.0

const RALLY_FEVER_MIN: float = 1.0
const RALLY_FEVER_MAX: float = 10.0
const RALLY_FEVER_IDLE_GRACE_SEC: float = 6.0
const RALLY_FEVER_DECAY_PER_SEC: float = 0.25

const RECYCLE_COOLDOWN_BASE_SEC: float = 1.5
const RECYCLE_COOLDOWN_MIN_SEC: float = 0.12
const RECYCLE_COOLDOWN_DECAY_PER_LV: float = 0.80

# =============================================================================
# 7. OFFLINE IDLE CAPS
# =============================================================================
const OFFLINE_MIN_PAYOUT_SEC: float = 30.0
const OFFLINE_BASE_HOURS: float = 4.0
const OFFLINE_HOURS_PER_FOREMAN_LV: float = 2.5
const OFFLINE_MAX_HOURS: float = 24.0
const OFFLINE_BASE_EFFICIENCY: float = 0.60
const OFFLINE_EFFICIENCY_PER_FOREMAN_LV: float = 0.05
const OFFLINE_MAX_EFFICIENCY: float = 1.0

# =============================================================================
# 8. TEMPO PRESETS (FAST / BALANCED / DELIBERATE)
# =============================================================================
const TEMPO_PRESETS: Dictionary = {
	VoxelTypes.TempoPreset.FAST: {
		"preset": VoxelTypes.TempoPreset.FAST,
		"code": "A",
		"label": "FAST ARCADE",
		"outbound_base_speed": 18.6,
		"outbound_max_speed": 29.0,
		"return_speed_min": 11.2,
		"return_speed_max": 15.6,
		"return_gravity": 9.6,
		"max_return_yaw_deg": 34.0,
		"bunt_speed": 12.4,
		"run_speed": 13.5,
		"dash_speed": 27.0,
		"sweet_spot_window": 0.055,
		"good_window": 0.095,
		"turret_fire_interval": 4.2,
		"hazard_speed": 14.0,
		"orb_speed": 8.5,
	},
	VoxelTypes.TempoPreset.BALANCED: {
		"preset": VoxelTypes.TempoPreset.BALANCED,
		"code": "B",
		"label": "BALANCED",
		"outbound_base_speed": 14.8,
		"outbound_max_speed": 24.0,
		"return_speed_min": 8.8,
		"return_speed_max": 12.2,
		"return_gravity": 7.8,
		"max_return_yaw_deg": 31.0,
		"bunt_speed": 10.8,
		"run_speed": 12.8,
		"dash_speed": 26.0,
		"sweet_spot_window": 0.068,
		"good_window": 0.115,
		"turret_fire_interval": 5.2,
		"hazard_speed": 11.5,
		"orb_speed": 7.5,
	},
	VoxelTypes.TempoPreset.DELIBERATE: {
		"preset": VoxelTypes.TempoPreset.DELIBERATE,
		"code": "C",
		"label": "DELIBERATE",
		"outbound_base_speed": 12.4,
		"outbound_max_speed": 19.5,
		"return_speed_min": 7.0,
		"return_speed_max": 9.8,
		"return_gravity": 6.4,
		"max_return_yaw_deg": 28.0,
		"bunt_speed": 9.2,
		"run_speed": 12.0,
		"dash_speed": 24.5,
		"sweet_spot_window": 0.082,
		"good_window": 0.135,
		"turret_fire_interval": 6.4,
		"hazard_speed": 9.5,
		"orb_speed": 6.5,
	},
}

# =============================================================================
# 9. PHYSICS REACH BOUNDS & DESTRUCTION CADENCE
# =============================================================================
const MAX_SUB_BOUNCES: int = 4
const MIN_VZ_ANGLE_DEG: float = 15.0
const SIN_MIN_VZ_ANGLE: float = 0.25881904510252074 # sin(deg_to_rad(15.0))
const SURFACE_EPSILON: float = 0.001
const LONG_SWEEP_CELL_THRESHOLD: int = 256

const FORECOURT_HOP_MIN_VY: float = 5.5
const FORECOURT_HOP_APEX_MIN: float = 2.35
const FORECOURT_HOP_APEX_MAX: float = 3.25
const RETURN_TARGET_Y_MIN: float = 1.55
const RETURN_TARGET_Y_MAX: float = 2.95
const RETURN_SPEED_MIN: float = 8.8
const RETURN_SPEED_MAX: float = 12.2
const MAX_BALL_SPEED: float = 42.0
const BUMPER_SPEED_MULT: float = 1.25
const BUMPER_RETURN_BOOST_MULT: float = 1.15
const FROST_CRYO_BRAKE_MULT: float = 0.82
const HUMAN_REACT_BUDGET: float = 0.22
const MIN_RETURN_VZ: float = 4.0

const AIM_YAW_MAX_DEG: float = 55.0
const AIM_PITCH_MIN_DEG: float = -28.0
const AIM_PITCH_MAX_DEG: float = 42.0

const EXPLOSION_INITIAL_DELAY: float = 0.035
const EXPLOSION_CHAIN_DELAY: float = 0.055
const COLLAPSE_CHECK_INTERVAL: float = 0.080
const MAX_CRATERS_PER_FRAME: int = 6
const FALLING_BODY_VOXEL_THRESHOLD: int = 36

# Ball-Impact Crater Radius Ladder & Inward Penetration (Teardown Demolition)
const CRATER_RADIUS_STANDARD: float = 1.45
const CRATER_RADIUS_CHARGED: float = 2.45
const CRATER_RADIUS_PERFECT: float = 3.25
const CRATER_RADIUS_METEOR: float = 5.4
const CRATER_RADIUS_CATACLYSM: float = 8.5
const CRATER_INWARD_PENETRATION_FRAC: float = 0.48
const CRATER_MAX_RADIUS: float = 14.0

# =============================================================================
# 10. MILESTONE 3: ELEMENTS, POISON, FLY-BY LIGHTNING, ECHO CLONE & CONTRACTS
# =============================================================================
const ELEM_NONE: int = 0
const ELEM_FIRE: int = 1
const ELEM_FROST: int = 2
const ELEM_LIGHTNING: int = 3
const ELEM_POISON: int = 4
const ELEM_STATUS_POISONED: int = 4
const ELEM_VOID: int = 5

# In-flight Lightning Fly-By Shock (Rust ball_physics.rs HIT_LIGHTNING_FLYBY = 6)
const HIT_LIGHTNING_FLYBY: int = 6
const LIGHTNING_FLYBY_RADIUS: float = 1.85
const LIGHTNING_FLYBY_COOLDOWN: float = 0.09
const LIGHTNING_FLYBY_TRAVEL_DIST: float = 3.5
const LIGHTNING_FLYBY_DAMAGE: int = 1

# Poison Corrosion DoT & Cross-Element Reaction Tuning
const POISON_SPLASH_RADIUS: float = 1.85
const POISON_BASE_DPS: float = 2.4
const POISON_BASE_DURATION: float = 5.5
const POISON_DPS_PER_RANK: float = 0.35
const POISON_SPREAD_CHANCE: float = 0.22
const POISON_MAX_ACTIVE_CELLS: int = 256
const POISON_MAX_SPREAD_GEN: int = 2
const REACTION_TOXIC_IGNITION_RADIUS: float = 3.2
const REACTION_TOXIC_IGNITION_POWER: float = 10.5
const REACTION_ACID_ARC_JUMPS: int = 5
const REACTION_CRYO_BLIGHT_DMG_MULT: float = 2.5

# Void Gravity Wells (ELEM_VOID = 5). Radii in world units unless suffixed _VOXELS.
const VOID_MAX_WELLS: int = 3
const VOID_WELL_RADIUS: float = 3.6
const VOID_WELL_DURATION: float = 2.2
const VOID_WELL_MERGE_DIST: float = 1.5
const VOID_WELL_MAX_STACKS: int = 3
const VOID_PULL_STRENGTH: float = 6.0
const VOID_CRUSH_INTERVAL: float = 0.30
const VOID_CRUSH_RADIUS_VOXELS: float = 2.2
const VOID_CRUSH_MAX_CELLS: int = 5
const VOID_CRUSH_DAMAGE: int = 1
const VOID_IMPLODE_RADIUS_VOXELS: float = 3.2
const VOID_IMPLODE_POWER: float = 9.0
const VOID_IMPLODE_STACK_MULT: float = 0.15
const VOID_PULL_PER_RANK: float = 0.12
const VOID_DURATION_PER_RANK: float = 0.20
const VOID_IMPLODE_RADIUS_PER_RANK: float = 0.25
const VOID_GRAVITY_MAX_RANK: int = 8
# Void reactions (Void well spawned on a voxel already holding another element's status)
const REACTION_SUPERNOVA_RADIUS_MULT: float = 1.5
const REACTION_SHATTER_POINT_DAMAGE: int = 3
const REACTION_SHATTER_POINT_MAX_CELLS: int = 48
const REACTION_EVENT_HORIZON_RADIUS_MULT: float = 1.35
const REACTION_EVENT_HORIZON_PULL_MULT: float = 1.6
const REACTION_EVENT_HORIZON_EXTRA_SEC: float = 1.0
const REACTION_ACID_VORTEX_RADIUS_VOXELS: float = 3.0
const REACTION_ACID_VORTEX_DPS_MULT: float = 1.5
const REACTION_ACID_VORTEX_EXTRA_SEC: float = 0.5

# Echo Clone Rank Table (upg_echo_clone ranks 0..5)
const ECHO_CLONE_RANKS: Array[Dictionary] = [
	{"unlocked": false, "rank": 0, "max_clones": 0, "duration": 0.0, "cooldown": 7.5, "power_mult": 0.0},
	{"unlocked": true, "rank": 1, "max_clones": 1, "duration": 4.5, "cooldown": 7.5, "power_mult": 0.85},
	{"unlocked": true, "rank": 2, "max_clones": 1, "duration": 5.6, "cooldown": 6.2, "power_mult": 0.98},
	{"unlocked": true, "rank": 3, "max_clones": 2, "duration": 6.8, "cooldown": 5.0, "power_mult": 1.10},
	{"unlocked": true, "rank": 4, "max_clones": 2, "duration": 7.9, "cooldown": 4.0, "power_mult": 1.22},
	{"unlocked": true, "rank": 5, "max_clones": 3, "duration": 9.0, "cooldown": 3.0, "power_mult": 1.35},
]

# Demolition Contracts & Back-Line Helper Offset
const CONTRACT_BONUS_RATE: float = 0.10
const CONTRACT_MAX_OFFERS: int = 2
const CONTRACT_ID_RETURN_TO_SENDER: String = "return_to_sender"
const CONTRACT_ID_THERMAL_SHOCK: String = "thermal_shock"
const CONTRACT_ID_CALLED_SHOT: String = "called_shot"
const BACKLINE_HELPER_Z_OFFSET: float = 1.6

# =============================================================================
# 11. MILESTONE 4: VISUAL TIERS, COSMETIC TRAILS, COLORBLIND & CINEMATICS
# =============================================================================
const VISUAL_TIER_THRESHOLDS: PackedInt32Array = [1, 10, 25, 50, 100, 250]

const COSMETIC_TRAILS: Array[Dictionary] = [
	{
		"id": "default",
		"name": "Standard Chalk",
		"desc": "Crisp classic slugger ball ribbon.",
		"unlock_condition": "Unlocked by default",
		"primary_color": Color(0.95, 0.96, 1.0, 1.0),
		"secondary_color": Color(0.55, 0.80, 1.0, 0.85),
		"glow_intensity": 1.0,
		"is_prismatic": false,
		"default_unlocked": true,
	},
	{
		"id": "neon_plasma",
		"name": "Neon Plasma",
		"desc": "Electric cyan-magenta ionized wake.",
		"unlock_condition": "Clear Stage 2 or reach 100K Lifetime Scrap",
		"primary_color": Color(0.18, 0.96, 1.0, 1.0),
		"secondary_color": Color(1.0, 0.24, 0.82, 0.92),
		"glow_intensity": 1.65,
		"is_prismatic": false,
		"default_unlocked": false,
	},
	{
		"id": "gold_bullion",
		"name": "Gold Bullion",
		"desc": "Molten solar-gold ribbon forged from pure Scrap.",
		"unlock_condition": "Reach 10M Lifetime Scrap or clear Stage 4",
		"primary_color": Color(1.0, 0.84, 0.22, 1.0),
		"secondary_color": Color(1.0, 0.52, 0.10, 0.90),
		"glow_intensity": 1.75,
		"is_prismatic": false,
		"default_unlocked": false,
	},
	{
		"id": "prismatic",
		"name": "Prismatic Spectrum",
		"desc": "Refracted rainbow cascade cycling across every hit.",
		"unlock_condition": "Complete 1st Ascension",
		"primary_color": Color(1.0, 0.40, 0.88, 1.0),
		"secondary_color": Color(0.32, 0.96, 0.88, 0.95),
		"glow_intensity": 1.90,
		"is_prismatic": true,
		"default_unlocked": false,
	},
	{
		"id": "void_starlight",
		"name": "Void Starlight",
		"desc": "Deep obsidian-violet starlight streak from the Relic Vault.",
		"unlock_condition": "Earn an Obsidian Relic (Post-Ascension Stage 4+)",
		"primary_color": Color(0.72, 0.42, 1.0, 1.0),
		"secondary_color": Color(0.18, 0.08, 0.36, 0.95),
		"glow_intensity": 2.0,
		"is_prismatic": false,
		"default_unlocked": false,
	},
]

const COLORBLIND_ELEM_GLYPHS: Dictionary = {
	0: {"glyph": "●", "short": "STD", "label": "Standard", "accent": Color(0.95, 0.96, 0.98, 1.0)},
	1: {"glyph": "▲", "short": "FIR", "label": "Fire", "accent": Color(1.0, 0.44, 0.14, 1.0)},
	2: {"glyph": "◆", "short": "ICE", "label": "Frost", "accent": Color(0.38, 0.92, 1.0, 1.0)},
	3: {"glyph": "⚡", "short": "ZAP", "label": "Lightning", "accent": Color(0.98, 0.88, 0.24, 1.0)},
	4: {"glyph": "✚", "short": "PSN", "label": "Poison", "accent": Color(0.42, 0.98, 0.36, 1.0)},
	5: {"glyph": "◎", "short": "VOD", "label": "Void", "accent": Color(0.70, 0.44, 1.0, 1.0)},
}

# Destruction Cinematics & Camera Juice Caps
const COLLAPSE_PULLBACK_MIN_VOXELS: int = 120
const COLLAPSE_EPIC_MIN_VOXELS: int = 350
const FINAL_CORE_SLOWMO_SCALE: float = 0.28
const FINAL_CORE_SLOWMO_DUR: float = 0.28
const FARM_CINEMATIC_SCALE: float = 0.30

# =============================================================================
# HELPER FUNCTIONS
# =============================================================================

static func get_plot_tier(tier_idx: int) -> Dictionary:
	return PLOT_TIERS[clampi(tier_idx, PLOT_TIER_MIN, PLOT_TIER_MAX)]


static func get_plot_tier_scrap_mult(tier_idx: int) -> float:
	return float(PLOT_TIERS[clampi(tier_idx, PLOT_TIER_MIN, PLOT_TIER_MAX)]["scrap_mult"])


static func permit_scrap_bonus_mult(total_permits_earned: int) -> float:
	var p: int = maxi(0, total_permits_earned)
	if p <= PERMIT_SOFTCAP_COUNT:
		return 1.0 + PERMIT_SCRAP_BONUS_PER_PERMIT * float(p)
	return 1.0 + PERMIT_SCRAP_BONUS_PER_PERMIT * float(PERMIT_SOFTCAP_COUNT) + PERMIT_SOFTCAP_LOG_SCALE * log(1.0 + float(p - PERMIT_SOFTCAP_COUNT))


## Lifetime Scrap required to reach the next Demolition Permit (total_permits_earned + 1).
## Formula: max(ASCENSION_SCRAP_BASE, ((total_permits_earned + 1) / div_mult)^3 * ASCENSION_SCRAP_BASE).
static func next_permit_scrap_threshold(
	total_permits_earned: int,
	permit_dividends_lv: int = 0
) -> float:
	var target_permits: float = float(maxi(0, total_permits_earned) + 1)
	var div_mult: float = 1.0 + PERMIT_DIVIDEND_PER_LEVEL * float(maxi(0, permit_dividends_lv))
	var ratio: float = target_permits / maxf(1.0, div_mult)
	return maxf(ASCENSION_SCRAP_BASE, pow(ratio, ASCENSION_PERMIT_EXPONENT) * ASCENSION_SCRAP_BASE)


static func calc_eligible_permits(
	basis_scrap: float,
	permit_dividends_lv: int = 0
) -> int:
	if is_nan(basis_scrap) or basis_scrap + 1e-6 < ASCENSION_SCRAP_BASE:
		return 0
	var div_mult: float = 1.0 + PERMIT_DIVIDEND_PER_LEVEL * float(maxi(0, permit_dividends_lv))
	var raw_total: float = MAX_SAFE_PERMITS if is_inf(basis_scrap) else (pow(basis_scrap / ASCENSION_SCRAP_BASE, 1.0 / ASCENSION_PERMIT_EXPONENT) * div_mult + 1e-9)
	return int(floor(clampf(raw_total, 0.0, MAX_SAFE_PERMITS)))


static func remaining_scrap_for_next_permit(
	lifetime_scrap: float,
	total_permits_earned: int,
	permit_dividends_lv: int = 0
) -> float:
	var threshold: float = next_permit_scrap_threshold(total_permits_earned, permit_dividends_lv)
	return maxf(0.0, threshold - maxf(0.0, lifetime_scrap))


static func stage_hp_multiplier(stage_num: int, material_tier: int = 1) -> float:
	var s: int = maxi(0, stage_num)
	var mt: int = maxi(1, material_tier)
	var stage_mult: float
	if s < STAGE_HP_CURVE.size():
		stage_mult = STAGE_HP_CURVE[s]
	else:
		stage_mult = pow(STAGE_HP_LATE_BASE, float(mini(s, STAGE_HP_LATE_MAX_EXP)))
	return stage_mult * pow(MATERIAL_TIER_HP_BASE, float(clampi(mt - 1, 0, MATERIAL_TIER_HP_MAX_EXP)))


static func terrain_hp_multiplier(stage_num: int) -> float:
	return clampf(1.0 + float(maxi(0, stage_num)) * TERRAIN_HP_STAGE_STEP, 1.0, TERRAIN_HP_MULT_MAX)


static func base_scrap_for_kind(
	kind: int,
	audio_mat: int = VoxelTypes.AudioMaterial.STONE
) -> float:
	if kind == VoxelTypes.BrickKind.STANDARD:
		if audio_mat == VoxelTypes.AudioMaterial.WOOD or audio_mat == VoxelTypes.AudioMaterial.DIRT:
			return BASE_SCRAP_SOFT_STANDARD
		return float(BASE_SCRAP_BY_KIND[VoxelTypes.BrickKind.STANDARD])
	return float(BASE_SCRAP_BY_KIND.get(kind, BASE_SCRAP_DEFAULT))


## Smooth diminishing-returns effective voxel count for structural collapse Scrap.
## Linear up to 40 voxels, then sqrt scaling: 40 -> 40, 400 -> ~135, 1400 -> ~224.
static func effective_collapse_scrap_voxels(voxel_count: int) -> float:
	var n: float = float(maxi(0, voxel_count))
	if n <= 40.0:
		return n
	return 40.0 + sqrt(n - 40.0) * 5.0


static func offline_cap_hours(foreman_lv: int) -> float:
	return clampf(
		OFFLINE_BASE_HOURS + OFFLINE_HOURS_PER_FOREMAN_LV * float(maxi(0, foreman_lv)),
		OFFLINE_BASE_HOURS,
		OFFLINE_MAX_HOURS
	)


static func offline_efficiency(foreman_lv: int) -> float:
	return clampf(
		OFFLINE_BASE_EFFICIENCY + OFFLINE_EFFICIENCY_PER_FOREMAN_LV * float(maxi(0, foreman_lv)),
		OFFLINE_BASE_EFFICIENCY,
		OFFLINE_MAX_EFFICIENCY
	)


static func get_tempo_preset(preset: int) -> Dictionary:
	var clamped: int = clampi(preset, VoxelTypes.TempoPreset.FAST, VoxelTypes.TempoPreset.DELIBERATE)
	return TEMPO_PRESETS[clamped]


static func get_echo_clone_rank(rank: int) -> Dictionary:
	return ECHO_CLONE_RANKS[clampi(rank, 0, ECHO_CLONE_RANKS.size() - 1)].duplicate()


## Void Gravity Well parameters for an elem_void_gravity rank (0..VOID_GRAVITY_MAX_RANK).
static func void_well_params(gravity_rank: int) -> Dictionary:
	var r: float = float(clampi(gravity_rank, 0, VOID_GRAVITY_MAX_RANK))
	return {
		"radius": VOID_WELL_RADIUS,
		"duration": VOID_WELL_DURATION + VOID_DURATION_PER_RANK * r,
		"pull": VOID_PULL_STRENGTH * (1.0 + VOID_PULL_PER_RANK * r),
		"implode_radius": VOID_IMPLODE_RADIUS_VOXELS + VOID_IMPLODE_RADIUS_PER_RANK * r,
		"implode_power": VOID_IMPLODE_POWER,
	}


static func poison_dps_multiplier(corrosion_rank: int) -> float:
	return 1.0 + POISON_DPS_PER_RANK * float(maxi(0, corrosion_rank))


## Maps an upgrade/unit level to its Physical Visual Evolution Tier (0..5):
## Lv 1..9 -> 0, 10..24 -> 1, 25..49 -> 2, 50..99 -> 3, 100..249 -> 4, 250+ -> 5.
static func get_visual_tier(level: int) -> int:
	var lv: int = maxi(0, level)
	for i: int in range(VISUAL_TIER_THRESHOLDS.size() - 1, -1, -1):
		if lv >= VISUAL_TIER_THRESHOLDS[i]:
			return i
	return 0


## Returns the next major milestone target level (10 / 25 / 50 / 100 / 250, then
## every +250 multiple), clamped to max_level when max_level > 0.
static func get_next_milestone_target(current_level: int, max_level: int = 0) -> int:
	var lv: int = maxi(0, current_level)
	if max_level > 0 and lv >= max_level:
		return max_level
	var target: int = 0
	for i: int in range(1, VISUAL_TIER_THRESHOLDS.size()):
		var step_lv: int = VISUAL_TIER_THRESHOLDS[i]
		if lv < step_lv:
			target = step_lv
			break
	if target <= 0:
		target = ((lv / 250) + 1) * 250
	if max_level > 0:
		target = mini(target, max_level)
	return target


static func get_cosmetic_trail(trail_id: String) -> Dictionary:
	for t: Dictionary in COSMETIC_TRAILS:
		if str(t["id"]) == trail_id:
			return t
	return COSMETIC_TRAILS[0]


static func get_colorblind_glyph(element: int) -> Dictionary:
	return COLORBLIND_ELEM_GLYPHS.get(element, COLORBLIND_ELEM_GLYPHS[0])


static func get_crater_radius_for_tier(impact_tier: int) -> float:
	match clampi(impact_tier, 0, 4):
		1:
			return CRATER_RADIUS_CHARGED
		2:
			return CRATER_RADIUS_PERFECT
		3:
			return CRATER_RADIUS_METEOR
		4:
			return CRATER_RADIUS_CATACLYSM
		_:
			return CRATER_RADIUS_STANDARD


static func get_crater_power_mult_for_tier(impact_tier: int) -> float:
	match clampi(impact_tier, 0, 4):
		1:
			return 1.6
		2:
			return 2.0
		3:
			return 3.2
		4:
			return 4.8
		_:
			return 1.0
