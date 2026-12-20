class_name ContractState
extends RefCounted

## Simulation-owned Demolition Contracts state machine (per Demolition-Contracts.md).
##
## Guarantees:
## - Deterministic offers per (stage_idx, stage_seed), up to 2 eligible contracts.
## - Prioritizes "return_to_sender" on the first eligible turret stage after turret fire.
## - Single-count progress per accepted attempt; stops counting immediately on completion.
## - Final-tick parry / direct hit counts BEFORE on_tick_end_check_eligibility() retires targets.
## - Pays floor(clear_scrap * 0.10) strictly ONCE per stage attempt (including farm repeats).
## - Cancels unfinished objectives on reload while preserving earned totals & preventing replays.
## - Feature toggle (contracts_enabled) and player setting (hide_contract_offers) leave
##   normal stage clear & auto-advance paths completely intact.

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")

const ID_RETURN_TO_SENDER: String = BalanceConfigScript.CONTRACT_ID_RETURN_TO_SENDER
const ID_THERMAL_SHOCK: String = BalanceConfigScript.CONTRACT_ID_THERMAL_SHOCK
const ID_CALLED_SHOT: String = BalanceConfigScript.CONTRACT_ID_CALLED_SHOT

const STATUS_NONE: String = "none"
const STATUS_OFFERED: String = "offered"
const STATUS_ACCEPTED: String = "accepted"
const STATUS_COMPLETED_PENDING_CLEAR: String = "completed_pending_clear"
const STATUS_SETTLED: String = "settled"
const STATUS_UNAVAILABLE: String = "unavailable"
const STATUS_SKIPPED: String = "skipped"

const MAX_SETTLED_HISTORY: int = 64

const CONTRACT_DEFS: Dictionary = {
	"return_to_sender": {
		"id": "return_to_sender",
		"title": "Return to Sender",
		"short_desc": "Parry a turret shot for bonus Scrap",
		"active_desc": "Parry a turret shot",
		"icon": "contract_parry",
		"secondary_icon": "contract_mine",
		"crew_qualifies": false,
		"goal": 1,
	},
	"thermal_shock": {
		"id": "thermal_shock",
		"title": "Thermal Shock",
		"short_desc": "Trigger Fire + Frost reaction (crew qualifies)",
		"active_desc": "Trigger Thermal Shock (crew qualifies)",
		"icon": "contract_thermal",
		"secondary_icon": "",
		"crew_qualifies": true,
		"goal": 1,
	},
	"called_shot": {
		"id": "called_shot",
		"title": "Called Shot",
		"short_desc": "Direct-hit marked target with player ball",
		"active_desc": "Direct-hit marked target",
		"icon": "contract_target",
		"secondary_icon": "",
		"crew_qualifies": false,
		"goal": 1,
	},
}

# Feature & UX toggles
var contracts_enabled: bool = true
var hide_contract_offers: bool = false

# Active stage attempt state (ephemeral — cancelled on reload)
var status: String = STATUS_NONE
var active_contract_id: String = ""
var active_attempt_id: String = ""
var offers: Array[Dictionary] = []
var progress: int = 0
var goal: int = 1
var unavailable_reason: String = ""
var called_shot_target: Dictionary = {}

# Last settlement banner metadata
var last_settled_attempt_id: String = ""
var last_settled_contract_id: String = ""
var last_settled_bonus_scrap: float = 0.0

# Persisted career counters & replay-prevention state
var attempt_seq: int = 0
var turret_contract_ever_offered: bool = false
var lifetime_completed: int = 0
var lifetime_bonus_scrap: float = 0.0
var completed_by_id: Dictionary = {}
var settled_attempt_ids: Array[String] = []


func configure_flags(enabled: bool, hide_offers: bool) -> void:
	contracts_enabled = enabled
	hide_contract_offers = hide_offers
	if not contracts_enabled:
		_clear_attempt_only()
	elif hide_contract_offers and status == STATUS_OFFERED:
		offers.clear()
		status = STATUS_NONE


func begin_stage_attempt(stage_idx: int, stage_seed: int, ctx: Dictionary) -> void:
	_clear_attempt_only()
	attempt_seq += 1
	active_attempt_id = "s%d_seed%d_a%d" % [stage_idx, stage_seed, attempt_seq]

	if not contracts_enabled or hide_contract_offers:
		return

	var has_live_turret: bool = bool(ctx.get("has_live_turret", false))
	var turret_fired_seen: bool = bool(ctx.get("turret_fired_seen", false))
	var has_parry: bool = bool(ctx.get("has_parry", true))
	var fire_unlocked: bool = bool(ctx.get("fire_unlocked", false))
	var frost_unlocked: bool = bool(ctx.get("frost_unlocked", false))
	var target_v: Variant = ctx.get("called_shot_target", {})
	var target_dict: Dictionary = (target_v as Dictionary).duplicate(true) if target_v is Dictionary else {}
	var has_called_shot: bool = bool(target_dict.get("active", false))

	called_shot_target = target_dict

	var eligible_ids: Array[String] = []
	if has_live_turret and turret_fired_seen and has_parry:
		eligible_ids.append(ID_RETURN_TO_SENDER)
	if fire_unlocked and frost_unlocked:
		eligible_ids.append(ID_THERMAL_SHOCK)
	if has_called_shot:
		eligible_ids.append(ID_CALLED_SHOT)

	if eligible_ids.is_empty():
		return

	var chosen_ids: Array[String] = _select_deterministic_offers(eligible_ids, stage_idx, stage_seed)
	if chosen_ids.is_empty():
		return

	offers.clear()
	for cid: String in chosen_ids:
		offers.append(_build_offer_dict(cid))
		if cid == ID_RETURN_TO_SENDER:
			turret_contract_ever_offered = true

	status = STATUS_OFFERED
	progress = 0
	goal = 1


func accept_offer(contract_id: String = "") -> bool:
	if not contracts_enabled or status != STATUS_OFFERED or offers.is_empty():
		return false

	var chosen: Dictionary = {}
	if contract_id.is_empty():
		chosen = offers[0]
	else:
		for o: Dictionary in offers:
			if str(o.get("id", "")) == contract_id:
				chosen = o
				break

	if chosen.is_empty():
		return false

	active_contract_id = str(chosen["id"])
	goal = maxi(1, int(chosen.get("goal", 1)))
	progress = 0
	unavailable_reason = ""
	status = STATUS_ACCEPTED
	return true


func skip_offers() -> void:
	if status == STATUS_OFFERED:
		offers.clear()
		active_contract_id = ""
		progress = 0
		status = STATUS_SKIPPED


func observe_event(ev: Dictionary) -> Dictionary:
	var no_change: Dictionary = {
		"changed": false,
		"completed": false,
		"contract_id": active_contract_id,
		"status": status,
		"progress": progress,
		"goal": goal,
	}
	if not contracts_enabled or status != STATUS_ACCEPTED or ev.is_empty():
		return no_change

	var ev_type: String = str(ev.get("type", ""))
	var matched: bool = false

	if active_contract_id == ID_RETURN_TO_SENDER and ev_type == "hazard_parried":
		if str(ev.get("source", "")) == "player":
			matched = true
	elif active_contract_id == ID_THERMAL_SHOCK and ev_type == "reaction":
		# Crew AND player Thermal Shock reactions both qualify.
		if str(ev.get("reaction", "")).to_upper() == "THERMAL_SHOCK":
			matched = true
	elif active_contract_id == ID_CALLED_SHOT and ev_type == "called_shot_hit":
		var is_player: bool = str(ev.get("source", "")) == "player"
		var is_direct: bool = bool(ev.get("direct", true))
		var cell_ok: bool = true
		if ev.has("cell") and bool(called_shot_target.get("active", false)):
			cell_ok = (Vector3i(ev["cell"]) == Vector3i(called_shot_target.get("cell", Vector3i(-1, -1, -1))))
		if is_player and is_direct and cell_ok:
			matched = true

	if not matched:
		return no_change

	progress = mini(goal, progress + 1)
	var completed: bool = progress >= goal
	if completed:
		status = STATUS_COMPLETED_PENDING_CLEAR

	return {
		"changed": true,
		"completed": completed,
		"contract_id": active_contract_id,
		"status": status,
		"progress": progress,
		"goal": goal,
	}


func on_tick_end_check_eligibility(has_live_turret: bool, called_shot_intact: bool) -> Dictionary:
	var no_change: Dictionary = {
		"changed": false,
		"status": status,
		"contract_id": active_contract_id,
		"reason": "",
	}
	if not contracts_enabled:
		return no_change

	# Completed or settled attempts are NEVER invalidated after objective success!
	if status == STATUS_COMPLETED_PENDING_CLEAR or status == STATUS_SETTLED:
		return no_change

	if status == STATUS_ACCEPTED:
		if active_contract_id == ID_RETURN_TO_SENDER and not has_live_turret:
			status = STATUS_UNAVAILABLE
			unavailable_reason = "No live turrets remaining"
			return {
				"changed": true,
				"status": status,
				"contract_id": active_contract_id,
				"reason": unavailable_reason,
			}
		if active_contract_id == ID_CALLED_SHOT and not called_shot_intact:
			status = STATUS_UNAVAILABLE
			unavailable_reason = "Target destroyed before direct hit"
			return {
				"changed": true,
				"status": status,
				"contract_id": active_contract_id,
				"reason": unavailable_reason,
			}
		return no_change

	if status == STATUS_OFFERED and not offers.is_empty():
		var kept: Array[Dictionary] = []
		var removed_any: bool = false
		for o: Dictionary in offers:
			var oid: String = str(o.get("id", ""))
			if oid == ID_RETURN_TO_SENDER and not has_live_turret:
				removed_any = true
				continue
			if oid == ID_CALLED_SHOT and not called_shot_intact:
				removed_any = true
				continue
			kept.append(o)
		if removed_any:
			offers = kept
			if offers.is_empty():
				status = STATUS_NONE
			return {
				"changed": true,
				"status": status,
				"contract_id": "",
				"reason": "Offer retired",
				"offers_remaining": offers.size(),
			}

	return no_change


func settle_on_stage_clear(clear_scrap: float) -> Dictionary:
	var empty_res: Dictionary = {
		"bonus_scrap": 0.0,
		"contract_id": "",
		"settled": false,
		"attempt_id": active_attempt_id,
	}
	if not contracts_enabled:
		return empty_res
	if status != STATUS_COMPLETED_PENDING_CLEAR:
		return empty_res
	if active_attempt_id.is_empty() or _is_attempt_settled(active_attempt_id):
		return empty_res

	var bonus: float = floor(maxf(0.0, clear_scrap) * BalanceConfigScript.CONTRACT_BONUS_RATE)
	var cid: String = active_contract_id
	var aid: String = active_attempt_id

	status = STATUS_SETTLED
	last_settled_attempt_id = aid
	last_settled_contract_id = cid
	last_settled_bonus_scrap = bonus

	settled_attempt_ids.append(aid)
	while settled_attempt_ids.size() > MAX_SETTLED_HISTORY:
		settled_attempt_ids.pop_front()

	lifetime_completed += 1
	lifetime_bonus_scrap += bonus
	completed_by_id[cid] = int(completed_by_id.get(cid, 0)) + 1

	return {
		"bonus_scrap": bonus,
		"contract_id": cid,
		"settled": true,
		"attempt_id": aid,
	}


func clear_for_reset() -> void:
	_clear_attempt_only()


func get_ui_snapshot() -> Dictionary:
	var offers_copy: Array[Dictionary] = []
	for o: Dictionary in offers:
		offers_copy.append(o.duplicate(true))
	var active_def: Dictionary = _build_offer_dict(active_contract_id) if not active_contract_id.is_empty() else {}
	return {
		"enabled": contracts_enabled,
		"hide_offers": hide_contract_offers,
		"status": status,
		"attempt_id": active_attempt_id,
		"active_contract_id": active_contract_id,
		"active_contract": active_def,
		"offers": offers_copy,
		"progress": progress,
		"goal": goal,
		"bonus_rate": BalanceConfigScript.CONTRACT_BONUS_RATE,
		"unavailable_reason": unavailable_reason,
		"called_shot_target": called_shot_target.duplicate(true),
		"last_settled_attempt_id": last_settled_attempt_id,
		"last_settled_contract_id": last_settled_contract_id,
		"last_settled_bonus_scrap": last_settled_bonus_scrap,
		"lifetime_completed": lifetime_completed,
		"lifetime_bonus_scrap": lifetime_bonus_scrap,
	}


func serialize() -> Dictionary:
	var settled_copy: Array[String] = []
	for aid: String in settled_attempt_ids:
		settled_copy.append(aid)
	return {
		"contracts_enabled": contracts_enabled,
		"hide_contract_offers": hide_contract_offers,
		"attempt_seq": attempt_seq,
		"turret_contract_ever_offered": turret_contract_ever_offered,
		"lifetime_completed": lifetime_completed,
		"lifetime_bonus_scrap": lifetime_bonus_scrap,
		"completed_by_id": completed_by_id.duplicate(true),
		"last_settled_attempt_id": last_settled_attempt_id,
		"last_settled_contract_id": last_settled_contract_id,
		"last_settled_bonus_scrap": last_settled_bonus_scrap,
		"settled_attempt_ids": settled_copy,
	}


func deserialize(data: Dictionary) -> void:
	# Always cancel any unfinished objective on load/reload while keeping earned rewards
	# and settled-attempt replay guards intact!
	_clear_attempt_only()
	if data.is_empty():
		return

	contracts_enabled = bool(data.get("contracts_enabled", true))
	hide_contract_offers = bool(data.get("hide_contract_offers", false))
	attempt_seq = maxi(0, int(data.get("attempt_seq", 0)))
	turret_contract_ever_offered = bool(data.get("turret_contract_ever_offered", false))
	lifetime_completed = maxi(0, int(data.get("lifetime_completed", 0)))

	var raw_bonus: float = float(data.get("lifetime_bonus_scrap", 0.0))
	lifetime_bonus_scrap = 0.0 if (is_nan(raw_bonus) or is_inf(raw_bonus)) else maxf(0.0, raw_bonus)

	last_settled_attempt_id = str(data.get("last_settled_attempt_id", ""))
	last_settled_contract_id = str(data.get("last_settled_contract_id", ""))
	var raw_last: float = float(data.get("last_settled_bonus_scrap", 0.0))
	last_settled_bonus_scrap = 0.0 if (is_nan(raw_last) or is_inf(raw_last)) else maxf(0.0, raw_last)

	completed_by_id.clear()
	var cbi: Variant = data.get("completed_by_id", {})
	if cbi is Dictionary:
		for k: Variant in (cbi as Dictionary).keys():
			completed_by_id[str(k)] = maxi(0, int((cbi as Dictionary)[k]))

	settled_attempt_ids.clear()
	var sids: Variant = data.get("settled_attempt_ids", [])
	if sids is Array:
		for item: Variant in (sids as Array):
			var s_item: String = str(item)
			if not s_item.is_empty() and not _is_attempt_settled(s_item):
				settled_attempt_ids.append(s_item)
	while settled_attempt_ids.size() > MAX_SETTLED_HISTORY:
		settled_attempt_ids.pop_front()
	if not last_settled_attempt_id.is_empty() and not _is_attempt_settled(last_settled_attempt_id):
		settled_attempt_ids.append(last_settled_attempt_id)


# --- Internal Helpers ---

func _clear_attempt_only() -> void:
	status = STATUS_NONE
	active_contract_id = ""
	active_attempt_id = ""
	offers.clear()
	progress = 0
	goal = 1
	unavailable_reason = ""
	called_shot_target = {}


func _is_attempt_settled(aid: String) -> bool:
	for s: String in settled_attempt_ids:
		if s == aid:
			return true
	return false


func _build_offer_dict(cid: String) -> Dictionary:
	var base: Dictionary = CONTRACT_DEFS.get(cid, {})
	if base.is_empty():
		return {}
	var d: Dictionary = base.duplicate(true)
	if cid == ID_CALLED_SHOT and bool(called_shot_target.get("active", false)):
		var lbl: String = str(called_shot_target.get("label", ""))
		if not lbl.is_empty():
			d["short_desc"] = "Direct-hit %s with player ball" % lbl
			d["active_desc"] = "Direct-hit %s" % lbl
		d["target_label"] = lbl
	return d


func _select_deterministic_offers(
	eligible_ids: Array[String],
	stage_idx: int,
	stage_seed: int
) -> Array[String]:
	var max_n: int = mini(BalanceConfigScript.CONTRACT_MAX_OFFERS, eligible_ids.size())
	var out: Array[String] = []
	var pool: Array[String] = eligible_ids.duplicate()

	# First eligible turret stage after player has seen a turret fire: prioritize Return to Sender!
	if not turret_contract_ever_offered and pool.has(ID_RETURN_TO_SENDER):
		out.append(ID_RETURN_TO_SENDER)
		pool.erase(ID_RETURN_TO_SENDER)

	var h: int = _hash_attempt(stage_idx, stage_seed)
	while out.size() < max_n and not pool.is_empty():
		var pick_idx: int = h % pool.size()
		out.append(pool[pick_idx])
		pool.remove_at(pick_idx)
		h = _hash_attempt(h, stage_seed + out.size() * 31)

	return out


static func _hash_attempt(a: int, b: int) -> int:
	var h: int = (a * 73856093) ^ (b * 19349663) ^ 0x5A17C3
	h = (h ^ (h >> 13)) * 1274126177
	return (h ^ (h >> 16)) & 0x7FFFFFFF
