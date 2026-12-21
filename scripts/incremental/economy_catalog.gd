class_name EconomyCatalog
extends RefCounted

## Data-driven 5-Currency Incremental Demolition Upgrade Catalog across 6 crisp 1-row Tabs:
## CREW | BALLS (incl. Synergies) | ELEM (Elemental Mastery) | EXPAND | REFINE | ASCEND (Blueprints + Obsidian Relic Vault).
## Balanced for a deeply satisfying multi-hour incremental curve (~300x slower)
## with multi-currency compound cost maps and custom 32x32 IconFactory icon IDs.

const TABS: PackedStringArray = ["CREW", "BALLS_BAT", "ELEM", "EXPAND", "REFINE", "ASCEND"]

const TAB_LABELS: Dictionary = {
	"CREW": "CREW",
	"BALLS_BAT": "BALLS",
	"ELEM": "ELEM",
	"EXPAND": "EXPAND",
	"REFINE": "REFINE",
	"ASCEND": "ASCEND",
}

static var _all_entries: Array[Dictionary] = []
static var _by_id: Dictionary = {}
static var _by_tab: Dictionary = {}
static var _synergy_entries: Array[Dictionary] = []
static var _relic_entries: Array[Dictionary] = []
static var _initialized: bool = false


static func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true
	_all_entries = []
	_by_id = {}
	_by_tab = {}
	_synergy_entries = []
	_relic_entries = []
	for tab: String in TABS:
		_by_tab[tab] = [] as Array[Dictionary]

	# =========================================================================
	# TAB 1: CREW (10 Hired Crew Units matching VoxelTypes.CrewUnitId 0..9)
	# =========================================================================
	_add({
		"id": "crew_rookie_batter",
		"tab": "CREW",
		"name": "Rookie Batter",
		"desc": "Patrols outer infield lanes & bats returning balls into the fortress.",
		"currency": "scrap",
		"base_cost": 3200.0,
		"growth": 1.20,
		"max_level": 0,
		"unit_id": VoxelTypes.CrewUnitId.ROOKIE_BATTER,
		"unlock_scrap": 0.0,
		"icon": "crew_rookie",
		"icon_tag": "BAT",
		"accent": Color(0.28, 0.78, 1.0, 1.0),
	})
	_add({
		"id": "crew_pitching_cannon",
		"tab": "CREW",
		"name": "Pitching Cannon",
		"desc": "Auto-serves recycled balls & fires steady sideline barrages.",
		"currency": "scrap",
		"base_cost": 4800.0,
		"growth": 1.22,
		"max_level": 0,
		"unit_id": VoxelTypes.CrewUnitId.PITCHING_CANNON,
		"unlock_scrap": 0.0,
		"icon": "crew_cannon",
		"icon_tag": "CAN",
		"accent": Color(1.0, 0.74, 0.24, 1.0),
	})
	_add({
		"id": "crew_magnet_drone",
		"tab": "CREW",
		"name": "Scrap Magnet Drone",
		"desc": "Vacuums elemental orbs & harvests bonus rubble Scrap every second.",
		"currency": "scrap",
		"base_cost": 18000.0,
		"growth": 1.22,
		"max_level": 0,
		"unit_id": VoxelTypes.CrewUnitId.MAGNET_DRONE,
		"unlock_scrap": 2500.0,
		"icon": "crew_drone",
		"icon_tag": "DRN",
		"accent": Color(0.32, 0.96, 0.88, 1.0),
	})
	_add({
		"id": "crew_pro_slugger",
		"tab": "CREW",
		"name": "Pro Slugger",
		"desc": "Elite batter aiming Sweet-Spot crits directly at fortress Cores.",
		"currency": "scrap",
		"base_cost": 48000.0,
		"growth": 1.24,
		"max_level": 0,
		"unit_id": VoxelTypes.CrewUnitId.PRO_SLUGGER,
		"unlock_scrap": 10000.0,
		"icon": "crew_pro",
		"icon_tag": "PRO",
		"accent": Color(1.0, 0.42, 0.26, 1.0),
	})
	_add({
		"id": "crew_pyro_pitcher",
		"tab": "CREW",
		"name": "Pyro Pitcher",
		"desc": "Coats outbound balls in Fire & lobs incendiary mortar shots.",
		"currency": "scrap",
		"base_cost": 680000.0,
		"growth": 1.24,
		"max_level": 0,
		"unit_id": VoxelTypes.CrewUnitId.PYRO_PITCHER,
		"unlock_scrap": 100000.0,
		"icon": "crew_pyro",
		"icon_tag": "FIR",
		"accent": Color(1.0, 0.36, 0.12, 1.0),
	})
	_add({
		"id": "crew_cryo_gunner",
		"tab": "CREW",
		"name": "Cryo Gunner",
		"desc": "Freezes Turrets solid & infuses Frost Cryo-Brake into rallies.",
		"currency": "scrap",
		"base_cost": 4200000.0,
		"growth": 1.25,
		"max_level": 0,
		"unit_id": VoxelTypes.CrewUnitId.CRYO_GUNNER,
		"unlock_scrap": 600000.0,
		"icon": "crew_cryo",
		"icon_tag": "ICE",
		"accent": Color(0.42, 0.94, 1.0, 1.0),
	})
	_add({
		"id": "crew_tesla_coil",
		"tab": "CREW",
		"name": "Tesla Coil",
		"desc": "Strips shields & chains Lightning arcs across metallic fortresses.",
		"currency": "scrap",
		"base_cost": 28000000.0,
		"growth": 1.25,
		"max_level": 0,
		"unit_id": VoxelTypes.CrewUnitId.TESLA_COIL,
		"unlock_scrap": 4000000.0,
		"icon": "crew_tesla",
		"icon_tag": "ZAP",
		"accent": Color(0.84, 0.56, 1.0, 1.0),
	})
	_add({
		"id": "crew_demo_sapper",
		"tab": "CREW",
		"name": "Demolition Sapper",
		"desc": "Lobs explosive TNT barrels carving massive jagged craters.",
		"currency": "scrap",
		"base_cost": 190000000.0,
		"growth": 1.26,
		"max_level": 0,
		"unit_id": VoxelTypes.CrewUnitId.DEMO_SAPPER,
		"unlock_scrap": 25000000.0,
		"icon": "crew_sapper",
		"icon_tag": "TNT",
		"accent": Color(1.0, 0.54, 0.16, 1.0),
	})
	_add({
		"id": "crew_split_projector",
		"tab": "CREW",
		"name": "Split-Gate Projector",
		"desc": "Projects 2x-10x Prism Split Gates multiplying balls mid-flight!",
		"currency": "scrap",
		"base_cost": 1400000000.0,
		"growth": 1.27,
		"max_level": 0,
		"unit_id": VoxelTypes.CrewUnitId.SPLIT_PROJECTOR,
		"unlock_scrap": 180000000.0,
		"icon": "crew_split",
		"icon_tag": "2X",
		"accent": Color(1.0, 0.28, 0.78, 1.0),
	})
	_add({
		"id": "crew_orbital_beam",
		"tab": "CREW",
		"name": "Orbital Wrecking Beam",
		"desc": "Calls down sky-piercing mega-beams that cleave whole fortresses.",
		"currency": "scrap",
		"base_cost": 12000000000.0,
		"growth": 1.28,
		"max_level": 0,
		"unit_id": VoxelTypes.CrewUnitId.ORBITAL_BEAM,
		"unlock_scrap": 1200000000.0,
		"icon": "crew_orbital",
		"icon_tag": "ORB",
		"accent": Color(1.0, 0.90, 0.36, 1.0),
	})

	# =========================================================================
	# TAB 2: BALLS & BAT + CROSS-SYNERGIES (7 Core + 6 Synergies)
	# =========================================================================
	_add({
		"id": "upg_max_balls",
		"tab": "BALLS_BAT",
		"name": "Extra Ball Slot (+1)",
		"desc": "Adds +1 simultaneous ball in the arena (up to 50-ball storms!).",
		"currency": "scrap",
		"base_cost": 850.0,
		"growth": 2.45,
		"max_level": 49,
		"unit_id": -1,
		"unlock_scrap": 0.0,
		"icon": "ball_multi",
		"icon_tag": "ORB+",
		"accent": Color(0.24, 0.94, 1.0, 1.0),
	})
	_add({
		"id": "upg_ball_dmg",
		"tab": "BALLS_BAT",
		"name": "Tungsten Ball Core",
		"desc": "+30% impact damage for all balls & crew pitches per rank.",
		"currency": "scrap",
		"base_cost": 520.0,
		"growth": 1.42,
		"max_level": 0,
		"unit_id": -1,
		"unlock_scrap": 0.0,
		"icon": "upg_damage",
		"icon_tag": "DMG",
		"accent": Color(1.0, 0.62, 0.22, 1.0),
	})
	_add({
		"id": "upg_charge_swing",
		"tab": "BALLS_BAT",
		"name": "Cataclysm Slugger Bat",
		"desc": "+40% Player Swing & Hold-to-Charge Cataclysm blast power.",
		"currency": "scrap",
		"base_cost": 750.0,
		"growth": 1.55,
		"max_level": 0,
		"unit_id": -1,
		"unlock_scrap": 0.0,
		"icon": "charge_swing",
		"icon_tag": "PWR",
		"accent": Color(1.0, 0.84, 0.24, 1.0),
	})
	_add({
		"id": "upg_recycle_speed",
		"tab": "BALLS_BAT",
		"name": "Turbo Ball Loader",
		"desc": "Cuts ball recycle delay (1.5s down to 0.15s) for nonstop rallies.",
		"currency": "scrap",
		"base_cost": 950.0,
		"growth": 1.55,
		"max_level": 10,
		"unit_id": -1,
		"unlock_scrap": 0.0,
		"icon": "upg_recycle",
		"icon_tag": "SPD",
		"accent": Color(0.32, 0.96, 0.56, 1.0),
	})
	_add({
		"id": "upg_scrap_magnet",
		"tab": "BALLS_BAT",
		"name": "Salvage Refinery",
		"desc": "+18% Voxel Scrap yield from every brick, crater, and collapse (25 ranks).",
		"currency": "scrap",
		"base_cost": 1600.0,
		"growth": 1.72,
		"max_level": 25,
		"unit_id": -1,
		"unlock_scrap": 0.0,
		"icon": "scrap",
		"icon_tag": "SCR",
		"accent": Color(1.0, 0.80, 0.28, 1.0),
	})
	_add({
		"id": "upg_crater_radius",
		"tab": "BALLS_BAT",
		"name": "Seismic Crater Matrix",
		"desc": "+12% blast crater radius on explosive, Meteor & Cataclysm hits.",
		"currency": "scrap",
		"base_cost": 1800.0,
		"growth": 1.65,
		"max_level": 12,
		"unit_id": -1,
		"unlock_scrap": 400.0,
		"icon": "upg_crater",
		"icon_tag": "RAD",
		"accent": Color(1.0, 0.36, 0.18, 1.0),
	})
	_add({
		"id": "upg_hype_buff",
		"tab": "BALLS_BAT",
		"name": "Captain's Hype Horn",
		"desc": "Player Sweet-Spots supercharge Crew speed & Scrap (+25%/rank).",
		"currency": "scrap",
		"base_cost": 2400.0,
		"growth": 1.75,
		"max_level": 10,
		"unit_id": -1,
		"unlock_scrap": 600.0,
		"icon": "fever",
		"icon_tag": "HYP",
		"accent": Color(1.0, 0.28, 0.68, 1.0),
	})
	_add({
		"id": "upg_echo_clone",
		"tab": "BALLS_BAT",
		"name": "Echo Clone Projector",
		"desc": "Deploy a short-lived Echo Clone [Q/F/LB] to return distant balls (1->3 clones, 4.5s->9.0s).",
		"currency": "scrap",
		"base_cost": 1800.0,
		"growth": 3.20,
		"max_level": 5,
		"unit_id": -1,
		"unlock_scrap": 500.0,
		"icon": "echo_clone",
		"icon_tag": "ECH",
		"accent": Color(0.28, 0.94, 1.0, 1.0),
	})

	# 6 Cookie-Clicker Cross-Synergies (accessible in BALLS_BAT + get_tab_entries("SYNERGIES"))
	_add({
		"id": "syn_twin_cannons",
		"tab": "BALLS_BAT",
		"section": "SYNERGIES",
		"name": "Battery Drills",
		"desc": "Pitching Cannons gain +35% output (+8% per Rookie Batter) & faster fire cadence.",
		"currency": "scrap",
		"base_cost": 16000.0,
		"growth": 2.8,
		"max_level": 5,
		"unit_id": -1,
		"unlock_scrap": 4000.0,
		"icon": "upg_synergy",
		"icon_tag": "SYN",
		"accent": Color(0.32, 0.86, 1.0, 1.0),
	})
	_add({
		"id": "syn_pinata_luck",
		"tab": "BALLS_BAT",
		"section": "SYNERGIES",
		"name": "Golden Radar",
		"desc": "Golden Voxel Pinatas spawn faster & Frenzy lasts +20% longer.",
		"currency": "scrap",
		"base_cost": 180000.0,
		"growth": 3.0,
		"max_level": 5,
		"unit_id": -1,
		"unlock_scrap": 30000.0,
		"icon": "golden_pinata",
		"icon_tag": "GLD",
		"accent": Color(1.0, 0.84, 0.20, 1.0),
	})
	_add({
		"id": "syn_avalanche_bonus",
		"tab": "BALLS_BAT",
		"section": "SYNERGIES",
		"name": "Avalanche Dividend",
		"desc": "Structural collapses pay +125% extra Scrap per rank & shave Orbital CD.",
		"currency": "scrap",
		"base_cost": 22000.0,
		"growth": 2.8,
		"max_level": 5,
		"unit_id": -1,
		"unlock_scrap": 4000.0,
		"icon": "upg_crater",
		"icon_tag": "AVL",
		"accent": Color(1.0, 0.56, 0.18, 1.0),
	})
	_add({
		"id": "syn_slugger_captain",
		"tab": "BALLS_BAT",
		"section": "SYNERGIES",
		"name": "Slugger Captaincy",
		"desc": "Player Charge Swings inherit +15% of total Crew DPS per rank!",
		"currency": "scrap",
		"base_cost": 850000.0,
		"growth": 3.4,
		"max_level": 5,
		"unit_id": -1,
		"unlock_scrap": 150000.0,
		"icon": "bat",
		"icon_tag": "CPT",
		"accent": Color(1.0, 0.34, 0.58, 1.0),
	})
	_add({
		"id": "syn_thermal_forge",
		"tab": "BALLS_BAT",
		"section": "SYNERGIES",
		"name": "Thermal Forge",
		"desc": "Elemental Reactions pay +50% Scrap & boost Pyro/Cryo output.",
		"currency": "scrap",
		"base_cost": 2400000.0,
		"growth": 3.6,
		"max_level": 5,
		"unit_id": -1,
		"unlock_scrap": 400000.0,
		"icon": "ball_fire",
		"icon_tag": "THM",
		"accent": Color(1.0, 0.44, 0.18, 1.0),
	})
	_add({
		"id": "syn_superconduct_grid",
		"tab": "BALLS_BAT",
		"section": "SYNERGIES",
		"name": "Superconduct Grid",
		"desc": "Tesla Coils supercharge Split Gates (+20% Overcharge dmg/rank).",
		"currency": "scrap",
		"base_cost": 18000000.0,
		"growth": 3.8,
		"max_level": 5,
		"unit_id": -1,
		"unlock_scrap": 3000000.0,
		"icon": "ball_lightning",
		"icon_tag": "GRD",
		"accent": Color(0.84, 0.52, 1.0, 1.0),
	})

	# =========================================================================
	# TAB 3: ELEM (8 Elemental Mastery & Overclock Nodes — Locked Until Stage 2 Clear)
	# =========================================================================
	_add({
		"id": "elem_burn_depth",
		"tab": "ELEM",
		"name": "Wildfire Conflagration",
		"desc": "+1 Fire spread depth & +35% Burning DoT damage per rank.",
		"currency": "essence",
		"base_cost": 15.0,
		"costs": {"essence": 15.0},
		"growth": 1.75,
		"max_level": 5,
		"unit_id": -1,
		"req_currency": "essence",
		"icon": "ball_fire",
		"accent": Color(1.0, 0.36, 0.12, 1.0),
	})
	_add({
		"id": "elem_frost_shatter",
		"tab": "ELEM",
		"name": "Permafrost Brittle",
		"desc": "Boosts Frost shatter damage multiplier (+0.30x/lv) & freeze hold.",
		"currency": "essence",
		"base_cost": 20.0,
		"costs": {"essence": 20.0},
		"growth": 1.80,
		"max_level": 5,
		"unit_id": -1,
		"req_currency": "essence",
		"icon": "ball_frost",
		"accent": Color(0.42, 0.94, 1.0, 1.0),
	})
	_add({
		"id": "elem_arc_chain",
		"tab": "ELEM",
		"name": "Storm Arc Capacitor",
		"desc": "+2 Lightning chain jumps & +40% Shock arc damage per rank.",
		"currency": "essence",
		"base_cost": 25.0,
		"costs": {"essence": 25.0},
		"growth": 1.80,
		"max_level": 5,
		"unit_id": -1,
		"req_currency": "essence",
		"icon": "ball_lightning",
		"accent": Color(0.84, 0.56, 1.0, 1.0),
	})
	_add({
		"id": "elem_reaction_surge",
		"tab": "ELEM",
		"name": "Alchemical Resonance",
		"desc": "+50% Elemental Essence & Reaction Scrap yield per rank.",
		"currency": "essence",
		"base_cost": 35.0,
		"costs": {"essence": 35.0},
		"growth": 1.85,
		"max_level": 8,
		"unit_id": -1,
		"req_currency": "essence",
		"icon": "essence",
		"accent": Color(0.48, 0.96, 1.0, 1.0),
	})
	_add({
		"id": "elem_specialist_overclock",
		"tab": "ELEM",
		"name": "Specialist Overclock",
		"desc": "Pyro, Cryo & Tesla crew fire +35% faster & prime extra reactions.",
		"currency": "essence",
		"base_cost": 50.0,
		"costs": {"essence": 50.0},
		"growth": 1.90,
		"max_level": 5,
		"unit_id": -1,
		"req_currency": "essence",
		"icon": "crew_pyro",
		"accent": Color(1.0, 0.52, 0.20, 1.0),
	})
	_add({
		"id": "elem_bat_reservoir",
		"tab": "ELEM",
		"name": "Elemental Bat Reservoir",
		"desc": "+2 extra Elemental Bat charges whenever you catch an orb.",
		"currency": "essence",
		"base_cost": 30.0,
		"costs": {"essence": 30.0},
		"growth": 1.80,
		"max_level": 4,
		"unit_id": -1,
		"req_currency": "essence",
		"icon": "bat",
		"accent": Color(0.32, 0.90, 1.0, 1.0),
	})
	_add({
		"id": "elem_magma_harvest",
		"tab": "ELEM",
		"name": "Magma & Turret Siphon",
		"desc": "Doubles Essence & Scrap bursts on Magma Quench / Frozen Turret.",
		"currency": "essence",
		"base_cost": 45.0,
		"costs": {"essence": 45.0},
		"growth": 2.00,
		"max_level": 4,
		"unit_id": -1,
		"req_currency": "essence",
		"icon": "turret_fireball",
		"accent": Color(1.0, 0.40, 0.24, 1.0),
	})
	_add({
		"id": "elem_trinity_overclock",
		"tab": "ELEM",
		"name": "Trinity Overclock",
		"desc": "Compound: Sweet-Spots unleash dual-element reaction shockwaves!",
		"currency": "essence",
		"base_cost": 120.0,
		"costs": {"essence": 120.0, "shards": 10.0},
		"growth": 2.20,
		"max_level": 3,
		"unit_id": -1,
		"req_currency": "essence",
		"icon": "upg_synergy",
		"accent": Color(1.0, 0.34, 0.86, 1.0),
	})
	_add({
		"id": "elem_poison_unlock",
		"tab": "ELEM",
		"name": "Venom Alchemist",
		"desc": "Unlocks Poison element [4]: acid splashes corrode voxels & prime toxic reactions!",
		"currency": "essence",
		"base_cost": 18.0,
		"costs": {"essence": 18.0},
		"growth": 2.00,
		"max_level": 1,
		"unit_id": -1,
		"req_currency": "essence",
		"icon": "poison",
		"accent": Color(0.32, 0.96, 0.34, 1.0),
	})
	_add({
		"id": "elem_poison_corrosion",
		"tab": "ELEM",
		"name": "Corrosive Vitriol",
		"desc": "+35% Poison corrosion DPS & +0.6s acid duration per rank (10 ranks).",
		"currency": "essence",
		"base_cost": 22.0,
		"costs": {"essence": 22.0},
		"growth": 1.72,
		"max_level": 10,
		"unit_id": -1,
		"req_currency": "essence",
		"req_id": "elem_poison_unlock",
		"icon": "poison",
		"accent": Color(0.24, 0.90, 0.28, 1.0),
	})
	_add({
		"id": "elem_void_unlock",
		"tab": "ELEM",
		"name": "Singularity Engine",
		"desc": "Unlocks Void element [5]: impacts open gravity wells that bend balls, crush voxels & implode!",
		"currency": "essence",
		"base_cost": 60.0,
		"costs": {"essence": 60.0, "shards": 5.0},
		"growth": 2.00,
		"max_level": 1,
		"unit_id": -1,
		"req_currency": "essence",
		"icon": "void",
		"accent": Color(0.70, 0.44, 1.0, 1.0),
	})
	_add({
		"id": "elem_void_gravity",
		"tab": "ELEM",
		"name": "Event Horizon Lens",
		"desc": "+12% Void pull, +0.2s well lifetime & +0.25 implosion radius per rank (8 ranks).",
		"currency": "essence",
		"base_cost": 40.0,
		"costs": {"essence": 40.0},
		"growth": 1.80,
		"max_level": 8,
		"unit_id": -1,
		"req_currency": "essence",
		"req_id": "elem_void_unlock",
		"icon": "void",
		"accent": Color(0.56, 0.32, 0.96, 1.0),
	})

	# =========================================================================
	# TAB 4: EXPAND (Plot Tier Expansions + Auto-Advance + Tech Lab + Offline)
	# =========================================================================
	_add({
		"id": "exp_auto_advance",
		"tab": "EXPAND",
		"name": "Turbo Stage Advance",
		"desc": "Cuts stage-transition delay by 60% & adds +15% stage-clear Scrap bonus!",
		"currency": "scrap",
		"base_cost": 12000.0,
		"growth": 1.0,
		"max_level": 1,
		"unit_id": -1,
		"unlock_scrap": 0.0,
		"icon": "upg_auto",
		"icon_tag": "AUT",
		"accent": Color(0.28, 0.95, 0.56, 1.0),
	})
	_add({
		"id": "exp_offline_foreman",
		"tab": "EXPAND",
		"name": "Night-Shift Foreman",
		"desc": "Extends Offline Idle cap (4h -> 24h) & boosts offline Scrap yield.",
		"currency": "scrap",
		"base_cost": 15000.0,
		"growth": 2.8,
		"max_level": 8,
		"unit_id": -1,
		"unlock_scrap": 0.0,
		"icon": "upg_offline",
		"icon_tag": "OFF",
		"accent": Color(0.45, 0.82, 1.0, 1.0),
	})
	_add({
		"id": "exp_plot_tier_1",
		"tab": "EXPAND",
		"name": "Expand: Industrial Refinery",
		"desc": "Expands arena to Tier 1 (80x48x96) with 2.5x Scrap fortresses!",
		"currency": "shards",
		"base_cost": 15.0,
		"scrap_cost": 50000.0,
		"costs": {"shards": 15.0, "scrap": 50000.0},
		"growth": 1.0,
		"max_level": 1,
		"unit_id": -1,
		"unlock_scrap": 0.0,
		"icon": "upg_expand",
		"icon_tag": "T1",
		"accent": Color(1.0, 0.82, 0.24, 1.0),
	})
	_add({
		"id": "exp_plot_tier_2",
		"tab": "EXPAND",
		"name": "Expand: Grand Citadel",
		"desc": "Expands arena to Tier 2 (96x48x112) with 6x Scrap strongholds!",
		"currency": "shards",
		"base_cost": 60.0,
		"scrap_cost": 1500000.0,
		"costs": {"shards": 60.0, "scrap": 1500000.0},
		"growth": 1.0,
		"max_level": 1,
		"unit_id": -1,
		"unlock_scrap": 100000.0,
		"icon": "upg_expand",
		"icon_tag": "T2",
		"accent": Color(1.0, 0.52, 0.18, 1.0),
	})
	_add({
		"id": "exp_plot_tier_3",
		"tab": "EXPAND",
		"name": "Expand: Colossal Megacomplex",
		"desc": "Unlocks colossal Tier 3+ (96x48x128) Endless Megaplot (18x Scrap)!",
		"currency": "shards",
		"base_cost": 250.0,
		"scrap_cost": 45000000.0,
		"costs": {"shards": 250.0, "scrap": 45000000.0},
		"growth": 1.0,
		"max_level": 1,
		"unit_id": -1,
		"unlock_scrap": 3000000.0,
		"icon": "upg_expand",
		"icon_tag": "T3+",
		"accent": Color(1.0, 0.26, 0.68, 1.0),
	})
	_add({
		"id": "exp_elem_lab",
		"tab": "EXPAND",
		"name": "Elemental Tech Lab",
		"desc": "Spend Core Shards for +30% Elemental & Global Scrap multiplier.",
		"currency": "shards",
		"base_cost": 8.0,
		"costs": {"shards": 8.0},
		"growth": 1.85,
		"max_level": 10,
		"unit_id": -1,
		"unlock_scrap": 0.0,
		"icon": "core_shard",
		"icon_tag": "LAB",
		"accent": Color(1.0, 0.30, 0.82, 1.0),
	})

	# =========================================================================
	# TAB 5: REFINE (4 Escalating Refinery / Transmuter Contracts)
	# =========================================================================
	_add({
		"id": "ref_scrap_to_shards",
		"tab": "REFINE",
		"is_refinery": true,
		"name": "Smelt Core Shards (+5 SHD)",
		"desc": "Condenses surplus Voxel Scrap into +5 Core Shards (resets on Ascend).",
		"currency": "scrap",
		"base_cost": 250000.0,
		"costs": {"scrap": 250000.0},
		"grants": {"shards": 5.0},
		"growth": 1.65,
		"max_level": 0,
		"unit_id": -1,
		"req_stage": 1,
		"icon": "refinery",
		"accent": Color(1.0, 0.34, 0.82, 1.0),
	})
	_add({
		"id": "ref_shards_to_essence",
		"tab": "REFINE",
		"is_refinery": true,
		"name": "Distill Elemental Essence (+35 ESS)",
		"desc": "Crushes Core Shards into +35 pure Elemental Essence.",
		"currency": "shards",
		"base_cost": 8.0,
		"costs": {"shards": 8.0},
		"grants": {"essence": 35.0},
		"growth": 1.35,
		"max_level": 0,
		"unit_id": -1,
		"req_stage": 2,
		"req_currency": "essence",
		"icon": "essence",
		"accent": Color(0.42, 0.94, 1.0, 1.0),
	})
	_add({
		"id": "ref_scrap_to_essence",
		"tab": "REFINE",
		"is_refinery": true,
		"name": "Alchemical Crucible (+40 ESS)",
		"desc": "Refines bulk Voxel Scrap directly into +40 Elemental Essence.",
		"currency": "scrap",
		"base_cost": 2500000.0,
		"costs": {"scrap": 2500000.0},
		"grants": {"essence": 40.0},
		"growth": 1.55,
		"max_level": 0,
		"unit_id": -1,
		"req_stage": 3,
		"req_currency": "essence",
		"icon": "refinery",
		"accent": Color(0.48, 0.96, 0.86, 1.0),
	})
	_add({
		"id": "ref_essence_to_relic",
		"tab": "REFINE",
		"is_refinery": true,
		"name": "Forge Obsidian Relic (+1 RLC)",
		"desc": "Post-Ascension Stage 4+: Fuses Essence + Shards into +1 permanent Relic!",
		"currency": "essence",
		"base_cost": 500.0,
		"costs": {"essence": 500.0, "shards": 50.0},
		"grants": {"relics": 1.0},
		"growth": 1.80,
		"max_level": 0,
		"unit_id": -1,
		"req_asc": 1,
		"req_post_asc_stage": 4,
		"req_currency": "relics",
		"icon": "relic",
		"accent": Color(1.0, 0.46, 0.18, 1.0),
	})

	# =========================================================================
	# TAB 6: ASCEND (12 Golden Blueprint Permit Nodes + 6 Obsidian Relic Vault Nodes)
	# =========================================================================
	_add({
		"id": "asc_blueprint_mastery",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Golden Blueprints",
		"desc": "+50% permanent global Scrap yield across all runs.",
		"currency": "permits",
		"base_cost": 1.0,
		"growth": 1.65,
		"max_level": 20,
		"unit_id": -1,
		"icon": "upg_ascend",
		"accent": Color(1.0, 0.86, 0.26, 1.0),
	})
	_add({
		"id": "asc_starter_squad",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Veteran Crew Charter",
		"desc": "Start every Ascension with free Rookie Batters & a Cannon.",
		"currency": "permits",
		"base_cost": 2.0,
		"growth": 2.2,
		"max_level": 5,
		"unit_id": -1,
		"icon": "crew_rookie",
		"accent": Color(0.32, 0.88, 1.0, 1.0),
	})
	_add({
		"id": "asc_cataclysm_bat",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Mythril Slugger",
		"desc": "+40% permanent Player Charge Swing & Crater power.",
		"currency": "permits",
		"base_cost": 2.0,
		"growth": 1.8,
		"max_level": 10,
		"unit_id": -1,
		"icon": "charge_swing",
		"accent": Color(1.0, 0.56, 0.20, 1.0),
	})
	_add({
		"id": "asc_starter_balls",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Head-Start Armory",
		"desc": "Begin every Ascension with +2 permanent extra Max Balls.",
		"currency": "permits",
		"base_cost": 3.0,
		"growth": 2.5,
		"max_level": 5,
		"unit_id": -1,
		"icon": "ball_multi",
		"accent": Color(0.26, 0.96, 0.88, 1.0),
	})
	_add({
		"id": "asc_rapid_recycle",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Zero-Lag Hoppers",
		"desc": "Permanent -20% ball recycle cooldown per rank.",
		"currency": "permits",
		"base_cost": 3.0,
		"growth": 2.0,
		"max_level": 5,
		"unit_id": -1,
		"icon": "upg_recycle",
		"accent": Color(0.34, 0.96, 0.56, 1.0),
	})
	_add({
		"id": "asc_golden_age",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Golden Age",
		"desc": "+35% Golden Pinata payout & Frenzy duration permanently.",
		"currency": "permits",
		"base_cost": 4.0,
		"growth": 2.0,
		"max_level": 8,
		"unit_id": -1,
		"icon": "golden_pinata",
		"accent": Color(1.0, 0.84, 0.22, 1.0),
	})
	_add({
		"id": "asc_crew_training",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Championship Camp",
		"desc": "+25% permanent Hired Crew movement, swing & fire cadence.",
		"currency": "permits",
		"base_cost": 4.0,
		"growth": 1.8,
		"max_level": 10,
		"unit_id": -1,
		"icon": "crew_pro",
		"accent": Color(0.45, 0.78, 1.0, 1.0),
	})
	_add({
		"id": "asc_shard_harvester",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Core Harvester",
		"desc": "+1 bonus Core Shard earned on every cleared fortress.",
		"currency": "permits",
		"base_cost": 5.0,
		"growth": 2.0,
		"max_level": 8,
		"unit_id": -1,
		"icon": "core_shard",
		"accent": Color(1.0, 0.28, 0.72, 1.0),
	})
	_add({
		"id": "asc_split_overdrive",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Prism Overdrive",
		"desc": "Split Gates roll higher multipliers (up to 10x) & bonus Overcharge.",
		"currency": "permits",
		"base_cost": 6.0,
		"growth": 2.2,
		"max_level": 6,
		"unit_id": -1,
		"icon": "crew_split",
		"accent": Color(0.92, 0.36, 1.0, 1.0),
	})
	_add({
		"id": "asc_orbital_overclock",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Orbital Overclock",
		"desc": "-15% Orbital Wrecking Beam cooldown & +35% trench power.",
		"currency": "permits",
		"base_cost": 8.0,
		"growth": 2.2,
		"max_level": 6,
		"unit_id": -1,
		"icon": "crew_orbital",
		"accent": Color(1.0, 0.92, 0.42, 1.0),
	})
	_add({
		"id": "asc_permit_dividends",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Permit Dividends",
		"desc": "+25% more Demolition Permits earned on future Ascensions.",
		"currency": "permits",
		"base_cost": 10.0,
		"growth": 2.4,
		"max_level": 8,
		"unit_id": -1,
		"icon": "permit",
		"accent": Color(1.0, 0.78, 0.24, 1.0),
	})
	_add({
		"id": "asc_fast_expand",
		"tab": "ASCEND",
		"section": "PERMITS",
		"name": "Expedited Zoning",
		"desc": "Discounts Plot Tier Expansion costs by 35% per rank.",
		"currency": "permits",
		"base_cost": 12.0,
		"growth": 3.0,
		"max_level": 3,
		"unit_id": -1,
		"icon": "upg_expand",
		"accent": Color(0.32, 0.96, 0.72, 1.0),
	})

	# 6 Permanent Obsidian Relic Vault Nodes (Double-Locked: Ascension >= 1 + Stage 4+ clear)
	_add({
		"id": "rel_twin_pinata",
		"tab": "ASCEND",
		"section": "RELICS",
		"name": "Twin Pinata Crown",
		"desc": "Relic: Faster Golden Pinatas & +40% overlapping Frenzy duration!",
		"currency": "relics",
		"base_cost": 2.0,
		"costs": {"relics": 2.0},
		"growth": 2.5,
		"max_level": 3,
		"unit_id": -1,
		"req_asc": 1,
		"req_currency": "relics",
		"icon": "golden_pinata",
		"accent": Color(1.0, 0.50, 0.18, 1.0),
	})
	_add({
		"id": "rel_overcharge_cascade",
		"tab": "ASCEND",
		"section": "RELICS",
		"name": "Overcharge Cascade",
		"desc": "Relic: >50 ball Split Overcharge also boosts Crater Radius & Essence!",
		"currency": "relics",
		"base_cost": 3.0,
		"costs": {"relics": 3.0},
		"growth": 2.4,
		"max_level": 4,
		"unit_id": -1,
		"req_asc": 1,
		"req_currency": "relics",
		"icon": "upg_crater",
		"accent": Color(1.0, 0.42, 0.20, 1.0),
	})
	_add({
		"id": "rel_essence_memory",
		"tab": "ASCEND",
		"section": "RELICS",
		"name": "Essence Memory Stone",
		"desc": "Relic: Retain 30%/lv Elemental Essence & keep ELEM tree on Ascend!",
		"currency": "relics",
		"base_cost": 2.0,
		"costs": {"relics": 2.0},
		"growth": 2.2,
		"max_level": 3,
		"unit_id": -1,
		"req_asc": 1,
		"req_currency": "relics",
		"icon": "essence",
		"accent": Color(0.45, 0.92, 1.0, 1.0),
	})
	_add({
		"id": "rel_auto_refinery",
		"tab": "ASCEND",
		"section": "RELICS",
		"name": "Perpetual Auto-Refinery",
		"desc": "Relic: Passively transmutes 2%/s Scrap trickle into Shards & Essence!",
		"currency": "relics",
		"base_cost": 4.0,
		"costs": {"relics": 4.0},
		"growth": 2.6,
		"max_level": 3,
		"unit_id": -1,
		"req_asc": 1,
		"req_currency": "relics",
		"icon": "refinery",
		"accent": Color(1.0, 0.64, 0.22, 1.0),
	})
	_add({
		"id": "rel_prism_singularity",
		"tab": "ASCEND",
		"section": "RELICS",
		"name": "Prism Singularity",
		"desc": "Relic: Split Gates gain +1x multiplier & golden crit overdrive!",
		"currency": "relics",
		"base_cost": 5.0,
		"costs": {"relics": 5.0},
		"growth": 2.8,
		"max_level": 3,
		"unit_id": -1,
		"req_asc": 1,
		"req_currency": "relics",
		"icon": "crew_split",
		"accent": Color(1.0, 0.30, 0.78, 1.0),
	})
	_add({
		"id": "rel_mythic_armory",
		"tab": "ASCEND",
		"section": "RELICS",
		"name": "Mythic Obsidian Armory",
		"desc": "Relic: +100% ALL currency yields & unlocks Mythic Armory slots!",
		"currency": "relics",
		"base_cost": 8.0,
		"costs": {"relics": 8.0},
		"growth": 3.0,
		"max_level": 3,
		"unit_id": -1,
		"req_asc": 1,
		"req_currency": "relics",
		"icon": "relic",
		"accent": Color(1.0, 0.44, 0.16, 1.0),
	})


static func _add(entry: Dictionary) -> void:
	# Normalize costs Dictionary so every entry supports multi-currency atomic spending
	if not entry.has("costs"):
		var cur: String = str(entry.get("currency", "scrap"))
		var base_c: float = float(entry.get("base_cost", 10.0))
		var cmap: Dictionary = {cur: base_c}
		var extra_s: float = float(entry.get("scrap_cost", 0.0))
		if extra_s > 0.0 and cur != "scrap":
			cmap["scrap"] = extra_s
		entry["costs"] = cmap

	_all_entries.append(entry)
	var id: String = str(entry["id"])
	var tab: String = str(entry["tab"])
	_by_id[id] = entry
	var tab_list: Array[Dictionary] = _by_tab[tab]
	tab_list.append(entry)
	if str(entry.get("section", "")) == "SYNERGIES":
		_synergy_entries.append(entry)
	elif str(entry.get("section", "")) == "RELICS":
		_relic_entries.append(entry)


static func get_all_entries() -> Array[Dictionary]:
	_ensure_init()
	return _all_entries


static func get_tab_entries(tab: String) -> Array[Dictionary]:
	_ensure_init()
	if tab == "SYNERGIES":
		return _synergy_entries
	if tab == "RELICS":
		return _relic_entries
	if _by_tab.has(tab):
		return _by_tab[tab]
	return []


static func get_entry(id: String) -> Dictionary:
	_ensure_init()
	if _by_id.has(id):
		return _by_id[id]
	return {}
