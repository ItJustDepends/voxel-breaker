class_name UpgradeMilestones
extends RefCounted

## Milestone 21B: Single-source-of-truth Upgrade Milestone Tracks.
## Grants meaningful mechanical & visual breakthroughs at Lv 5 / 10 / 15 / 25 / 50 / 75 / 100
## so every early and mid-game upgrade tier feels transformative, not just +10% numbers.
## Pure RefCounted (zero Node/rendering dependencies).

const MILESTONE_TRACKS: Dictionary = {
	"upg_ball_dmg": [
		{"level": 5, "name": "Heavy Knockback", "desc": "+15% knockback impulse on impact"},
		{"level": 10, "name": "First-Layer Penetration", "desc": "+1 pierce charge through outer walls"},
		{"level": 15, "name": "Larger Impact Craters", "desc": "+0.55 crater radius on every strike"},
		{"level": 25, "name": "Shockwave Generation", "desc": "+12% radial shockwave power"},
		{"level": 50, "name": "Structural Fracture Propagation", "desc": "+20% structural fracture power"},
		{"level": 75, "name": "Multi-Layer Penetration", "desc": "+2 total pierce charges"},
		{"level": 100, "name": "Seismic Impacts", "desc": "+1.4 total crater radius & seismic blast"},
	],
	"upg_charge_swing": [
		{"level": 5, "name": "Quick Wind-Up", "desc": "Crisper charged swing release feel"},
		{"level": 10, "name": "Sweet-Spot Overdrive", "desc": "+15% knockback & shockwave on swings"},
		{"level": 15, "name": "Sonic Crack", "desc": "+0.35 bonus crater radius on swings"},
		{"level": 25, "name": "Grand Slam Shockwave", "desc": "+18% radial shockwave power"},
		{"level": 50, "name": "Cataclysm Edge", "desc": "+1 pierce charge on charged swings"},
		{"level": 75, "name": "Structural Cleave", "desc": "+25% fracture propagation"},
		{"level": 100, "name": "World-Shaker Swing", "desc": "+1.0 total swing crater radius"},
	],
	"upg_recycle_speed": [
		{"level": 5, "name": "Quick Return Loop", "desc": "Faster forecourt ball turnaround"},
		{"level": 10, "name": "Spring-Loaded Hopper", "desc": "Snappier multi-ball recycling"},
		{"level": 25, "name": "Pneumatic Feeder", "desc": "High-cadence volley replenishment"},
		{"level": 50, "name": "Turbo Conveyor", "desc": "Near-instant ball circulation"},
		{"level": 100, "name": "Perpetual Battery", "desc": "Maximum swarm ball uptime"},
	],
	"upg_scrap_magnet": [
		{"level": 5, "name": "Wide Salvage Pull", "desc": "+5% salvage recovery bonus"},
		{"level": 10, "name": "Rubble Sifter", "desc": "+10% total salvage recovery"},
		{"level": 25, "name": "Industrial Vacuum", "desc": "+18% total salvage recovery"},
		{"level": 50, "name": "Ore Refinery Core", "desc": "+28% total salvage recovery"},
		{"level": 100, "name": "Singularity Harvester", "desc": "+40% total salvage recovery"},
	],
	"upg_crater_radius": [
		{"level": 5, "name": "Breaching Charge", "desc": "+0.35 bonus crater radius"},
		{"level": 10, "name": "Concussive Blast", "desc": "+15% shockwave power"},
		{"level": 25, "name": "Demolition Bore", "desc": "+0.70 total bonus crater radius"},
		{"level": 50, "name": "Tectonic Rupture", "desc": "+25% fracture propagation"},
		{"level": 100, "name": "Cataclysmic Yield", "desc": "+1.25 total bonus crater radius"},
	],
	"crew_rookie_batter": [
		{"level": 5, "name": "Fast Ball Retrieval", "desc": "Faster back-line ball recovery"},
		{"level": 10, "name": "Outfield Hustle", "desc": "Quicker intercept positioning"},
		{"level": 25, "name": "Relay Throws", "desc": "High-tempo return volleys"},
		{"level": 50, "name": "Farm System Surge", "desc": "Relentless back-line coverage"},
		{"level": 100, "name": "All-Star Bullpen", "desc": "Peak rookie squad synergy"},
	],
	"crew_pitching_cannon": [
		{"level": 5, "name": "Calibrated Barrel", "desc": "Steadier sideline barrage cadence"},
		{"level": 10, "name": "Twin-Feed Magazine", "desc": "Sustained multi-ball pressure"},
		{"level": 25, "name": "Siege Battery", "desc": "Heavy structural bombardment"},
		{"level": 50, "name": "Gatling Launcher", "desc": "Continuous wall-shredding volley"},
		{"level": 100, "name": "Hyper-Artillery", "desc": "Peak automated cannon storm"},
	],
	"crew_magnet_drone": [
		{"level": 5, "name": "Salvage Sweeper", "desc": "+8% drone salvage recovery"},
		{"level": 10, "name": "Orbital Vacuum", "desc": "+15% total drone salvage"},
		{"level": 25, "name": "Debris Processor", "desc": "+24% total drone salvage"},
		{"level": 50, "name": "Autonomous Dredger", "desc": "+36% total drone salvage"},
		{"level": 100, "name": "Swarm Collector", "desc": "+50% total drone salvage"},
	],
	"crew_pro_slugger": [
		{"level": 5, "name": "Cleanup Hitter", "desc": "Heavier pro follow-up drives"},
		{"level": 10, "name": "Power Alley", "desc": "Targeted core-seeking returns"},
		{"level": 25, "name": "Slugger Dynasty", "desc": "High-velocity line-drive barrage"},
		{"level": 50, "name": "Hall of Fame", "desc": "Massive pro batter impact"},
		{"level": 100, "name": "Immortal Lineup", "desc": "Peak demolition crew firepower"},
	],
}


static func get_next_milestone(upgrade_id: String, current_level: int) -> Dictionary:
	var track_v: Variant = MILESTONE_TRACKS.get(upgrade_id, null)
	if not (track_v is Array):
		return {}
	for item: Variant in (track_v as Array):
		var m: Dictionary = item as Dictionary
		var req_lv: int = int(m["level"])
		if current_level < req_lv:
			return {
				"level": req_lv,
				"name": str(m["name"]),
				"desc": str(m["desc"]),
				"remaining": req_lv - maxi(0, current_level),
			}
	return {}


static func get_unlocked_milestones(upgrade_id: String, current_level: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var track_v: Variant = MILESTONE_TRACKS.get(upgrade_id, null)
	if not (track_v is Array):
		return out
	for item: Variant in (track_v as Array):
		var m: Dictionary = item as Dictionary
		if current_level >= int(m["level"]):
			out.append({
				"level": int(m["level"]),
				"name": str(m["name"]),
				"desc": str(m["desc"]),
			})
	return out


static func compute_combat_bonuses(econ: Variant) -> Dictionary:
	if econ == null:
		return {
			"pierce_bonus": 0,
			"crater_bonus": 0.0,
			"knockback_mult": 1.0,
			"shockwave_mult": 1.0,
			"fracture_mult": 1.0,
			"salvage_mult": 1.0,
		}
	var dmg_lv: int = econ.get_level("upg_ball_dmg")
	var swg_lv: int = econ.get_level("upg_charge_swing")
	var crt_lv: int = econ.get_level("upg_crater_radius")
	var mag_lv: int = econ.get_level("upg_scrap_magnet")
	var drn_lv: int = econ.get_level("crew_magnet_drone")

	var pierce_bonus: int = (2 if dmg_lv >= 75 else (1 if dmg_lv >= 10 else 0)) + (1 if swg_lv >= 50 else 0)
	var crater_bonus: float = (
		(1.40 if dmg_lv >= 100 else (0.55 if dmg_lv >= 15 else 0.0))
		+ (1.00 if swg_lv >= 100 else (0.35 if swg_lv >= 15 else 0.0))
		+ (1.25 if crt_lv >= 100 else (0.70 if crt_lv >= 25 else (0.35 if crt_lv >= 5 else 0.0)))
	)
	var knockback_mult: float = (1.15 if dmg_lv >= 5 else 1.0) * (1.15 if swg_lv >= 10 else 1.0)
	var shockwave_mult: float = (1.12 if dmg_lv >= 25 else 1.0) * (1.18 if swg_lv >= 25 else 1.0) * (1.15 if crt_lv >= 10 else 1.0)
	var fracture_mult: float = (1.20 if dmg_lv >= 50 else 1.0) * (1.25 if swg_lv >= 75 else 1.0) * (1.25 if crt_lv >= 50 else 1.0)
	var mag_salvage: float = 0.40 if mag_lv >= 100 else (0.28 if mag_lv >= 50 else (0.18 if mag_lv >= 25 else (0.10 if mag_lv >= 10 else (0.05 if mag_lv >= 5 else 0.0))))
	var drn_salvage: float = 0.50 if drn_lv >= 100 else (0.36 if drn_lv >= 50 else (0.24 if drn_lv >= 25 else (0.15 if drn_lv >= 10 else (0.08 if drn_lv >= 5 else 0.0))))
	return {
		"pierce_bonus": pierce_bonus,
		"crater_bonus": crater_bonus,
		"knockback_mult": knockback_mult,
		"shockwave_mult": shockwave_mult,
		"fracture_mult": fracture_mult,
		"salvage_mult": 1.0 + mag_salvage + drn_salvage,
	}
