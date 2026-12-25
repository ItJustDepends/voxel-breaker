class_name AutoForeman
extends RefCounted

## Milestone 7: Programmable Auto-Foreman (1 Hz smart auto-purchaser & auto-refinery).
## Pure RefCounted simulation module (zero Node or rendering dependencies).

const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")

const STEP_INTERVAL_SEC: float = 1.0
const BUY_MODE_ONE: int = 1
const BUY_MODE_NEXT_MILESTONE: int = -2
const VALID_PRIORITIES: PackedStringArray = ["balanced", "crew", "balls", "elemental", "expansion"]
const VALID_CREW_PREFS: PackedStringArray = ["all", "batters", "cannons", "drones", "specialists"]
const MAX_QUEUE_LEN: int = 8

const CREW_GROUP_MAP: Dictionary = {
	"batters": ["crew_rookie_batter", "crew_pro_slugger"],
	"cannons": ["crew_pitching_cannon", "crew_orbital_beam"],
	"drones": ["crew_magnet_drone", "crew_split_projector"],
	"specialists": ["crew_pyro_pitcher", "crew_cryo_gunner", "crew_tesla_coil", "crew_demo_sapper"],
}

var enabled: bool = false
var priority: String = "balanced"
var min_reserve_pct: float = 0.20
var buy_milestones_only: bool = false
var preferred_crew: String = "all"
var auto_stage_advance: bool = true
var auto_refinery_enabled: bool = false
var refinery_scrap_threshold: float = 500000.0
var purchase_queue: Array[String] = []

var _tick_accum: float = 0.0


static func default_config() -> Dictionary:
	return {
		"enabled": false,
		"priority": "balanced",
		"min_reserve_pct": 0.20,
		"buy_milestones_only": false,
		"preferred_crew": "all",
		"auto_stage_advance": true,
		"auto_refinery_enabled": false,
		"refinery_scrap_threshold": 500000.0,
		"purchase_queue": [],
	}


static func sanitize_config(raw: Dictionary) -> Dictionary:
	var cfg: Dictionary = default_config()
	if raw.is_empty():
		return cfg
	cfg["enabled"] = bool(raw.get("enabled", false))
	var prio: String = str(raw.get("priority", "balanced")).strip_edges().to_lower()
	cfg["priority"] = prio if VALID_PRIORITIES.has(prio) else "balanced"
	var res_pct: float = float(raw.get("min_reserve_pct", 0.20))
	if is_nan(res_pct) or is_inf(res_pct):
		res_pct = 0.20
	cfg["min_reserve_pct"] = clampf(res_pct, 0.0, 0.80)
	cfg["buy_milestones_only"] = bool(raw.get("buy_milestones_only", false))
	var cpref: String = str(raw.get("preferred_crew", "all")).strip_edges().to_lower()
	cfg["preferred_crew"] = cpref if VALID_CREW_PREFS.has(cpref) else "all"
	cfg["auto_stage_advance"] = bool(raw.get("auto_stage_advance", true))
	cfg["auto_refinery_enabled"] = bool(raw.get("auto_refinery_enabled", false))
	var rthresh: float = float(raw.get("refinery_scrap_threshold", 500000.0))
	if is_nan(rthresh) or is_inf(rthresh):
		rthresh = 500000.0
	cfg["refinery_scrap_threshold"] = maxf(1000.0, rthresh)
	var clean_q: Array[String] = []
	var raw_q: Variant = raw.get("purchase_queue", [])
	if raw_q is Array:
		for item: Variant in (raw_q as Array):
			if clean_q.size() >= MAX_QUEUE_LEN:
				break
			var uid: String = str(item).strip_edges()
			if _is_queueable_upgrade(uid):
				clean_q.append(uid)
	cfg["purchase_queue"] = clean_q
	return cfg


static func _is_queueable_upgrade(id: String) -> bool:
	if id.is_empty():
		return false
	var entry: Dictionary = EconomyCatalogScript.get_entry(id)
	if entry.is_empty() or bool(entry.get("is_refinery", false)):
		return false
	return str(entry.get("tab", "")) != "ASCEND"


func enqueue_upgrade(id: String) -> bool:
	var uid: String = id.strip_edges()
	if purchase_queue.size() >= MAX_QUEUE_LEN or not _is_queueable_upgrade(uid):
		return false
	purchase_queue.append(uid)
	return true


func dequeue_at(idx: int) -> bool:
	if idx < 0 or idx >= purchase_queue.size():
		return false
	purchase_queue.remove_at(idx)
	return true


func clear_queue() -> void:
	purchase_queue.clear()


func is_unlocked(econ: Variant) -> bool:
	if econ == null:
		return false
	return econ.total_ascensions >= 1 or econ.get_prestige_rank("pt_auto_foreman") > 0


func step(econ: Variant, dt: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if econ == null or dt <= 0.0:
		return events
	if not enabled or not is_unlocked(econ):
		return events

	_tick_accum += dt
	if _tick_accum < STEP_INTERVAL_SEC:
		return events
	_tick_accum = fmod(_tick_accum, STEP_INTERVAL_SEC)

	econ.auto_advance_enabled = auto_stage_advance

	var buy_ev: Dictionary = _try_auto_buy_best(econ)
	if not buy_ev.is_empty():
		events.append(buy_ev)

	if auto_refinery_enabled and econ.get_prestige_rank("pt_auto_refinery") > 0:
		var ref_ev: Dictionary = _try_auto_refine(econ)
		if not ref_ev.is_empty():
			events.append(ref_ev)

	return events


func _try_auto_buy_best(econ: Variant) -> Dictionary:
	# Honor explicit player Purchase Queue first (holds Scrap until head is affordable)
	while not purchase_queue.is_empty():
		var head_id: String = purchase_queue[0]
		var entry: Dictionary = EconomyCatalogScript.get_entry(head_id)
		var max_lv: int = int(entry.get("max_level", 0)) if not entry.is_empty() else 0
		if not _is_queueable_upgrade(head_id) or (max_lv > 0 and econ.get_level(head_id) >= max_lv):
			purchase_queue.remove_at(0)
			continue
		var q_quote: Dictionary = econ.get_buy_quote(head_id, BUY_MODE_ONE)
		if not bool(q_quote.get("can_afford", false)) or not _within_reserve(econ, q_quote.get("costs", {})):
			return {}
		var q_res: Dictionary = econ.try_buy(head_id, BUY_MODE_ONE)
		if not bool(q_res.get("ok", false)):
			return {}
		purchase_queue.remove_at(0)
		return {
			"type": "foreman_auto_buy",
			"id": head_id,
			"name": str(entry.get("name", head_id)),
			"bought": int(q_res.get("bought", 1)),
			"new_level": int(q_res.get("new_level", 0)),
			"currency": str(q_res.get("currency", "scrap")),
			"cost": float(q_res.get("cost", 0.0)),
			"from_queue": true,
		}

	var best_id: String = ""
	var best_name: String = ""
	var best_mode: int = BUY_MODE_ONE
	var best_score: float = INF
	var prio_tab: String = _priority_to_tab(priority)

	for entry: Dictionary in EconomyCatalogScript.get_all_entries():
		if bool(entry.get("is_refinery", false)):
			continue
		var tab: String = str(entry.get("tab", ""))
		if tab == "ASCEND":
			continue
		var eid: String = str(entry.get("id", ""))
		if tab == "CREW" and not _matches_crew_pref(eid):
			continue
		var max_lv: int = int(entry.get("max_level", 0))
		var mode: int = BUY_MODE_NEXT_MILESTONE if (buy_milestones_only and (max_lv == 0 or max_lv > 5)) else BUY_MODE_ONE
		var quote: Dictionary = econ.get_buy_quote(eid, mode)
		if not bool(quote.get("can_afford", false)):
			continue
		var cost_map: Dictionary = quote.get("costs", {})
		if not _within_reserve(econ, cost_map):
			continue
		var norm_cost: float = _cost_budget_ratio(econ, cost_map)
		var weight: float = 0.25 if (not prio_tab.is_empty() and tab == prio_tab) else 1.0
		var score: float = norm_cost * weight
		if score < best_score:
			best_score = score
			best_id = eid
			best_name = str(entry.get("name", eid))
			best_mode = mode

	if best_id.is_empty():
		return {}
	var res: Dictionary = econ.try_buy(best_id, best_mode)
	if not bool(res.get("ok", false)):
		return {}
	return {
		"type": "foreman_auto_buy",
		"id": best_id,
		"name": best_name,
		"bought": int(res.get("bought", 1)),
		"new_level": int(res.get("new_level", 0)),
		"currency": str(res.get("currency", "scrap")),
		"cost": float(res.get("cost", 0.0)),
	}


func _try_auto_refine(econ: Variant) -> Dictionary:
	if econ.scrap < refinery_scrap_threshold:
		return {}
	for entry: Dictionary in EconomyCatalogScript.get_tab_entries("REFINE"):
		var rid: String = str(entry.get("id", ""))
		var q: Dictionary = econ.get_refinery_quote(rid)
		if not bool(q.get("can_afford", false)):
			continue
		var cost_map: Dictionary = q.get("costs", {})
		if not _within_reserve(econ, cost_map):
			continue
		var res: Dictionary = econ.try_buy_refinery(rid)
		if bool(res.get("ok", false)):
			return {
				"type": "foreman_auto_refine",
				"id": rid,
				"name": str(entry.get("name", rid)),
				"grants": res.get("grants", {}),
				"total_transmutes": int(res.get("total_transmutes", 0)),
			}
	return {}


func _priority_to_tab(prio: String) -> String:
	match prio:
		"crew":
			return "CREW"
		"balls":
			return "BALLS_BAT"
		"elemental":
			return "ELEM"
		"expansion":
			return "EXPAND"
		_:
			return ""


func _matches_crew_pref(crew_id: String) -> bool:
	if preferred_crew == "all":
		return true
	var allowed: Array = CREW_GROUP_MAP.get(preferred_crew, [])
	return allowed.has(crew_id)


func _within_reserve(econ: Variant, cost_map: Dictionary) -> bool:
	var spendable_frac: float = clampf(1.0 - min_reserve_pct, 0.20, 1.0)
	for k: Variant in cost_map.keys():
		var cur: String = str(k)
		var cost_amt: float = float(cost_map[k])
		if cost_amt <= 0.0:
			continue
		var bal: float = econ.get_currency_balance(cur)
		if cost_amt > bal * spendable_frac + 1e-6:
			return false
	return true


func _cost_budget_ratio(econ: Variant, cost_map: Dictionary) -> float:
	var worst: float = 0.0
	for k: Variant in cost_map.keys():
		var cur: String = str(k)
		var cost_amt: float = float(cost_map[k])
		var bal: float = maxf(1.0, econ.get_currency_balance(cur))
		worst = maxf(worst, cost_amt / bal)
	return worst


func to_dict() -> Dictionary:
	return sanitize_config({
		"enabled": enabled,
		"priority": priority,
		"min_reserve_pct": min_reserve_pct,
		"buy_milestones_only": buy_milestones_only,
		"preferred_crew": preferred_crew,
		"auto_stage_advance": auto_stage_advance,
		"auto_refinery_enabled": auto_refinery_enabled,
		"refinery_scrap_threshold": refinery_scrap_threshold,
		"purchase_queue": purchase_queue.duplicate(),
	})


func from_dict(d: Dictionary) -> void:
	var cfg: Dictionary = sanitize_config(d)
	enabled = bool(cfg["enabled"])
	priority = str(cfg["priority"])
	min_reserve_pct = float(cfg["min_reserve_pct"])
	buy_milestones_only = bool(cfg["buy_milestones_only"])
	preferred_crew = str(cfg["preferred_crew"])
	auto_stage_advance = bool(cfg["auto_stage_advance"])
	auto_refinery_enabled = bool(cfg["auto_refinery_enabled"])
	refinery_scrap_threshold = float(cfg["refinery_scrap_threshold"])
	purchase_queue.clear()
	for qid: Variant in (cfg["purchase_queue"] as Array):
		purchase_queue.append(str(qid))
	_tick_accum = 0.0
