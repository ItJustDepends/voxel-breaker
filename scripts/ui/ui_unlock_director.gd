class_name UiUnlockDirector
extends RefCounted

## Milestone 23 (Release 23E): Progressive Menu Unlocking & Clean Onboarding Director.
## Reveals Dugout tabs and CommandDeck panels organically alongside player milestones:
##   - Start: CREW + BALLS_BAT (Dugout), DUGOUT [Tab] only on CommandDeckBar
##   - 1st Worker: STATS [F4]
##   - 1st Building: REFINE, EXPAND, CLUBHOUSE [F9]
##   - 1st Elemental Unlock: ELEM, EVOLVE [F7]
##   - 1st Ascension Window: ASCEND, PRESTIGE [F8]
##   - Later Progression: TRIALS [F10]
## Pure RefCounted module (zero Node or rendering dependencies).

const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")

const SHOP_TABS: PackedStringArray = ["CREW", "BALLS_BAT", "ELEM", "EXPAND", "REFINE", "ASCEND"]
const DECK_PANELS: PackedStringArray = ["shop", "foreman", "evolve", "prestige", "museum", "trials"]

const TAB_UNLOCK_TITLES: Dictionary = {
	"REFINE": "SALVAGE & REFINERY",
	"EXPAND": "PLOT EXPANSION",
	"ELEM": "ELEMENTAL MASTERY",
	"ASCEND": "ASCENSION & PERMITS",
}
const PANEL_UNLOCK_TITLES: Dictionary = {
	"foreman": "STATS & CREW ANALYTICS",
	"museum": "CLUBHOUSE, GEAR & MUSEUM",
	"evolve": "ELEMENTS & EVOLUTIONS",
	"prestige": "PRESTIGE & AUTO-FOREMAN",
	"trials": "MASTERY TRIALS & ENDGAME",
}

var _seeded: bool = false
var _seen_tabs: Dictionary = {}
var _seen_panels: Dictionary = {}


static func is_shop_tab_unlocked(tab_id: String, econ: EconomyStateScript) -> bool:
	match tab_id:
		"CREW", "BALLS_BAT":
			return true
		"REFINE", "EXPAND":
			return econ == null or econ.highest_stage_cleared >= 1 or econ.total_ascensions >= 1 or econ.lifetime_scrap >= 50_000_000.0
		"ELEM":
			return econ == null or econ.essence > 0.0 or econ.highest_stage_cleared >= 2 or econ.total_ascensions >= 1 or econ.lifetime_scrap >= 50_000_000.0
		"ASCEND":
			return econ == null or econ.lifetime_scrap >= 50_000_000.0 or econ.total_ascensions >= 1 or econ.total_permits_earned > 0
		_:
			return true


static func is_deck_panel_unlocked(panel_id: String, econ: EconomyStateScript) -> bool:
	match panel_id:
		"shop":
			return true
		"foreman":
			return econ == null or econ.get_total_crew_count() >= 1 or econ.highest_stage_cleared >= 1 or econ.lifetime_scrap >= 50_000_000.0
		"museum":
			return econ == null or econ.highest_stage_cleared >= 1 or not econ.equipment_owned.is_empty() or not econ.bosses_defeated.is_empty() or econ.lifetime_scrap >= 50_000_000.0
		"evolve":
			return econ == null or econ.essence > 0.0 or econ.highest_stage_cleared >= 2 or not econ.evolutions_unlocked.is_empty() or econ.lifetime_scrap >= 50_000_000.0
		"prestige":
			return econ == null or econ.lifetime_scrap >= 50_000_000.0 or econ.total_ascensions >= 1 or econ.total_permits_earned > 0
		"trials":
			return econ == null or econ.total_ascensions >= 1 or econ.highest_stage_cleared >= 5 or econ.lifetime_scrap >= 100_000_000_000.0
		_:
			return true


static func get_unlocked_shop_tabs(econ: EconomyStateScript) -> PackedStringArray:
	var out := PackedStringArray()
	for tid: String in SHOP_TABS:
		if is_shop_tab_unlocked(tid, econ):
			out.append(tid)
	return out


static func get_unlocked_deck_panels(econ: EconomyStateScript) -> PackedStringArray:
	var out := PackedStringArray()
	for pid: String in DECK_PANELS:
		if is_deck_panel_unlocked(pid, econ):
			out.append(pid)
	return out


func is_seeded() -> bool:
	return _seeded


func seed_from_economy(econ: EconomyStateScript) -> void:
	_seen_tabs.clear()
	_seen_panels.clear()
	if econ == null:
		_seeded = false
		return
	for tid: String in SHOP_TABS:
		if is_shop_tab_unlocked(tid, econ):
			_seen_tabs[tid] = true
	for pid: String in DECK_PANELS:
		if is_deck_panel_unlocked(pid, econ):
			_seen_panels[pid] = true
	_seeded = true


func poll_new_unlocks(econ: EconomyStateScript) -> Array[Dictionary]:
	var newly_unlocked: Array[Dictionary] = []
	if econ == null:
		return newly_unlocked
	if not _seeded:
		seed_from_economy(econ)
		return newly_unlocked

	for tid: String in SHOP_TABS:
		if not _seen_tabs.has(tid) and is_shop_tab_unlocked(tid, econ):
			_seen_tabs[tid] = true
			newly_unlocked.append({
				"id": tid,
				"title": str(TAB_UNLOCK_TITLES.get(tid, tid)),
				"kind": "tab",
			})
	for pid: String in DECK_PANELS:
		if not _seen_panels.has(pid) and is_deck_panel_unlocked(pid, econ):
			_seen_panels[pid] = true
			newly_unlocked.append({
				"id": pid,
				"title": str(PANEL_UNLOCK_TITLES.get(pid, pid.to_upper())),
				"kind": "panel",
			})
	return newly_unlocked
