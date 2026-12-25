class_name DailySluggerGenerator
extends RefCounted

## Milestone 22: "THE DAILY SLUGGER" Offline Newspaper Edition Generator.
## Pure RefCounted simulation module (zero Node or rendering dependencies).

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const CrewRosterScript := preload("res://scripts/incremental/crew_roster_system.gd")

const KICKERS: Array[String] = [
	"Management suspects excessive use of explosives.",
	"City zoning board requests a brief pause on homers.",
	"Local glassmakers report record quarterly earnings.",
	"Groundskeeper insists the crater on third base is regulation.",
	"Insurance adjusters seen fleeing the stadium parking lot.",
]


static func _fmt_duration(seconds_away: float) -> String:
	var sec: int = maxi(0, int(round(seconds_away)))
	var hrs: int = sec / 3600
	var mins: int = (sec % 3600) / 60
	if hrs > 0:
		return "%dh %02dm" % [hrs, mins]
	if mins > 0:
		return "%dm %02ds" % [mins, sec % 60]
	return "%ds" % sec


static func generate_edition(
	seconds_away: float,
	scrap_earned: float,
	breakdown: Dictionary,
	roster: CrewRosterScript = null
) -> Dictionary:
	var scrap_clean: float = maxf(0.0, scrap_earned)
	var vox_est: int = maxi(0, int(breakdown.get("voxels_destroyed", int(floor(scrap_clean * 0.15)))))
	var buildings: int = maxi(0, int(breakdown.get("buildings_leveled", maxi(1 if scrap_clean >= 500.0 else 0, vox_est / 1200))))
	var best_collapse: int = maxi(0, int(breakdown.get("largest_collapse", mini(450, vox_est / 6))))

	var promos: Array[String] = []
	var star_name: String = ""
	if roster != null:
		promos = roster.grant_offline_xp(seconds_away, vox_est)
		var all_emp: Array[Dictionary] = roster.get_roster()
		if not all_emp.is_empty():
			star_name = str(all_emp[0].get("name", ""))

	var headline: String = "CREW CLEARS %s SCRAP ON OVERNIGHT SHIFT!" % BigNumScript.fmt(scrap_clean)
	if not promos.is_empty():
		headline = promos[0].to_upper()
	elif buildings >= 3:
		headline = "WRECKING CREW LEVELS %d BUILDINGS WHILE BOSS SLEPT!" % buildings
	elif not star_name.is_empty():
		headline = "%s LEADS SHIFT TO %s SCRAP HAUL!" % [star_name.to_upper(), BigNumScript.fmt(scrap_clean)]

	var bullets: Array[String] = [
		"Salvage Ledger: +%s Scrap hauled into the vault." % BigNumScript.fmt(scrap_clean),
		"Demolition Output: %d voxels cleared across %d building%s." % [vox_est, buildings, "" if buildings == 1 else "s"],
	]
	if best_collapse > 0:
		bullets.append("Top Structural Collapse: %d-voxel cascade recorded." % best_collapse)
	for pr: String in promos:
		if bullets.size() < 5:
			bullets.append("Roster Promotion: %s" % pr)
	if promos.is_empty() and not star_name.is_empty():
		bullets.append("Shift MVP: %s kept the batting cages humming." % star_name)

	var k_idx: int = int(abs(int(floor(seconds_away)) + vox_est + buildings)) % KICKERS.size()
	return {
		"masthead": "THE DAILY SLUGGER",
		"dateline": "AWAY %s · BALLPARK DEMOLITION EXTRA" % _fmt_duration(seconds_away),
		"headline": headline,
		"bullets": bullets,
		"kicker": KICKERS[k_idx],
	}
