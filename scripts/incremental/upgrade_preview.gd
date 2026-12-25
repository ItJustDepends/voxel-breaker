class_name UpgradePreview
extends RefCounted

## Pure O(1) upgrade preview, Buy-to-Next-Milestone calculator, and Ascension ETA estimator.
## Strictly read-only: NEVER mutates EconomyState or CurrencyLedger.

const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const UpgradeMilestonesScript := preload("res://scripts/incremental/upgrade_milestones.gd")

# Single source of truth mirrored directly from BalanceConfig.CREW_BASE_SPS
const CREW_BASE_SPS: PackedFloat32Array = BalanceConfigScript.CREW_BASE_SPS


## Computes a Buy-to-Next-Milestone quote (10 / 25 / 50 / 100 / 250 / +250 multiples,
## clamped to max_level) without mutating EconomyState.
static func compute_next_milestone_buy(econ: EconomyStateScript, upgrade_id: String) -> Dictionary:
	var entry: Dictionary = EconomyCatalogScript.get_entry(upgrade_id)
	if econ == null or entry.is_empty() or bool(entry.get("is_refinery", false)):
		return {
			"ok": false,
			"id": upgrade_id,
			"owned": 0,
			"target_level": 0,
			"count": 0,
			"currency": "scrap",
			"cost": 0.0,
			"costs": {},
			"can_afford": false,
			"triggers_visual_tier": false,
			"current_visual_tier": 0,
			"new_visual_tier": 0,
		}

	var owned: int = econ.get_level(upgrade_id)
	var max_lv: int = int(entry.get("max_level", 0))
	var cur_tier: int = BalanceConfigScript.get_visual_tier(owned)
	if max_lv > 0 and owned >= max_lv:
		return {
			"ok": false,
			"id": upgrade_id,
			"owned": owned,
			"target_level": owned,
			"count": 0,
			"currency": str(entry.get("currency", "scrap")),
			"cost": 0.0,
			"costs": {},
			"can_afford": false,
			"triggers_visual_tier": false,
			"current_visual_tier": cur_tier,
			"new_visual_tier": cur_tier,
		}

	var target_lv: int = BalanceConfigScript.get_next_milestone_target(owned, max_lv)
	var count: int = maxi(1, target_lv - owned)
	var q: Dictionary = econ.get_buy_quote(upgrade_id, count)
	var new_tier: int = BalanceConfigScript.get_visual_tier(owned + int(q.get("count", count)))
	return {
		"ok": true,
		"id": upgrade_id,
		"owned": owned,
		"target_level": owned + int(q.get("count", count)),
		"count": int(q.get("count", count)),
		"currency": str(q.get("currency", entry.get("currency", "scrap"))),
		"cost": float(q.get("cost", 0.0)),
		"costs": (q.get("costs", {}) as Dictionary).duplicate(),
		"can_afford": bool(q.get("can_afford", false)),
		"triggers_visual_tier": new_tier > cur_tier,
		"current_visual_tier": cur_tier,
		"new_visual_tier": new_tier,
	}


## Computes exact before/after output preview, payback time, ETA until affordable,
## next milestone target, and visual tier evolution flag in O(1) without mutating econ.
static func compute_upgrade_preview(
	econ: EconomyStateScript,
	upgrade_id: String,
	buy_count: int = 1,
	current_scrap_rate: float = -1.0
) -> Dictionary:
	var entry: Dictionary = EconomyCatalogScript.get_entry(upgrade_id)
	if econ == null or entry.is_empty():
		return _empty_preview(upgrade_id)

	var owned: int = econ.get_level(upgrade_id)
	var max_lv: int = int(entry.get("max_level", 0))
	var quote: Dictionary = econ.get_buy_quote(upgrade_id, buy_count)
	var count: int = int(quote.get("count", 0))
	var maxed: bool = bool(quote.get("maxed", false))
	var primary_cur: String = str(quote.get("currency", entry.get("currency", "scrap")))
	var total_cost: float = float(quote.get("cost", 0.0))
	var cost_map: Dictionary = (quote.get("costs", {}) as Dictionary).duplicate()
	var can_afford: bool = bool(quote.get("can_afford", false))

	var eff_scrap_rate: float = _resolve_scrap_rate(econ, current_scrap_rate)
	var eval_count: int = maxi(1, count) if not maxed else 0
	var metrics: Dictionary = _eval_upgrade_output(econ, entry, owned, eval_count, eff_scrap_rate)

	var cur_out: float = float(metrics["current_output"])
	var next_out: float = float(metrics["next_output"])
	var delta_out: float = next_out - cur_out
	var pct_gain: float = float(metrics["pct_gain"])
	var est_sps_delta: float = float(metrics["est_sps_delta"])
	var unit_label: String = str(metrics["unit"])

	var payback_sec: float = -1.0
	if primary_cur == "scrap" and total_cost > 0.0 and est_sps_delta > 1e-6:
		payback_sec = total_cost / est_sps_delta

	var eta_sec: float = _compute_eta_affordable(econ, primary_cur, total_cost, can_afford, eff_scrap_rate)
	var ms: Dictionary = compute_next_milestone_buy(econ, upgrade_id)

	var cur_tier: int = BalanceConfigScript.get_visual_tier(owned)
	var new_tier: int = BalanceConfigScript.get_visual_tier(owned + count)
	var next_tm: Dictionary = UpgradeMilestonesScript.get_next_milestone(upgrade_id, owned)
	var unlocked_tms: Array[Dictionary] = UpgradeMilestonesScript.get_unlocked_milestones(upgrade_id, owned)

	return {
		"ok": not maxed and count > 0,
		"id": upgrade_id,
		"owned": owned,
		"buy_count": count,
		"max_level": max_lv,
		"maxed": maxed,
		"currency": primary_cur,
		"current_output": cur_out,
		"next_output": next_out,
		"delta_output": delta_out,
		"pct_gain": pct_gain,
		"output_unit": unit_label,
		"total_cost": total_cost,
		"costs": cost_map,
		"can_afford": can_afford,
		"payback_sec": payback_sec,
		"eta_affordable_sec": eta_sec,
		"next_milestone_target": int(ms["target_level"]),
		"next_milestone_count": int(ms["count"]),
		"next_milestone_cost": float(ms["cost"]),
		"triggers_visual_tier": new_tier > cur_tier,
		"current_visual_tier": cur_tier,
		"new_visual_tier": new_tier,
		"next_track_milestone": next_tm,
		"unlocked_track_milestones": unlocked_tms.size(),
	}


## Formats a concise upcoming UpgradeMilestones teaser ("NEXT Lv10: First-Layer Penetration (3 away)").
static func format_milestone_teaser(econ: EconomyStateScript, upgrade_id: String) -> String:
	if econ == null:
		return ""
	var owned: int = econ.get_level(upgrade_id)
	var next_tm: Dictionary = UpgradeMilestonesScript.get_next_milestone(upgrade_id, owned)
	if next_tm.is_empty():
		return ""
	return "NEXT Lv%d: %s (%d away)" % [
		int(next_tm.get("level", 0)),
		str(next_tm.get("name", "")),
		int(next_tm.get("remaining", 0)),
	]


## Estimates Scrap remaining, progress ratio, and time (seconds) to the next Demolition Permit.
static func estimate_time_to_next_ascension(
	econ: EconomyStateScript,
	current_scrap_rate: float = -1.0
) -> Dictionary:
	if econ == null:
		return {
			"pending_permits": 0,
			"target_permit_index": 1,
			"next_threshold": BalanceConfigScript.ASCENSION_SCRAP_BASE,
			"remaining_scrap": BalanceConfigScript.ASCENSION_SCRAP_BASE,
			"progress_ratio": 0.0,
			"scrap_per_sec": 0.0,
			"eta_sec": -1.0,
			"can_ascend_now": false,
		}

	var div_lv: int = econ.get_level("asc_permit_dividends")
	var pending: int = econ.calc_pending_permits()
	var current_total: int = econ.total_permits_earned + pending
	var next_threshold: float = BalanceConfigScript.next_permit_scrap_threshold(current_total, div_lv)
	var prev_threshold: float = (
		0.0 if current_total <= 0
		else BalanceConfigScript.next_permit_scrap_threshold(current_total - 1, div_lv)
	)
	var basis: float = maxf(econ.lifetime_scrap, econ.run_scrap)
	var remaining: float = maxf(0.0, next_threshold - basis)
	var span: float = maxf(1.0, next_threshold - prev_threshold)
	var ratio: float = clampf((basis - prev_threshold) / span, 0.0, 1.0)
	var eff_rate: float = _resolve_scrap_rate(econ, current_scrap_rate)
	var eta_sec: float = 0.0 if remaining <= 0.0 else (remaining / eff_rate if eff_rate > 1e-6 else -1.0)

	return {
		"pending_permits": pending,
		"target_permit_index": current_total + 1,
		"next_threshold": next_threshold,
		"remaining_scrap": remaining,
		"progress_ratio": ratio,
		"scrap_per_sec": eff_rate,
		"eta_sec": eta_sec,
		"can_ascend_now": pending > 0,
	}


## Formats a short human-readable Buy-Until-Affordable ETA badge ("READY!", "~14s", "~2m 10s", "~1h 05m", "--").
static func format_eta_short(eta_sec: float, can_afford: bool = false) -> String:
	if can_afford:
		return "READY!"
	if is_nan(eta_sec) or is_inf(eta_sec) or eta_sec < 0.0:
		return "--"
	if eta_sec <= 0.5:
		return "READY!"
	var total: int = int(ceil(eta_sec))
	if total < 60:
		return "~%ds" % total
	if total < 3600:
		return "~%dm %02ds" % [total / 60, total % 60]
	if total < 86400:
		return "~%dh %02dm" % [total / 3600, (total % 3600) / 60]
	return ">24h"


## Read-only Ascension Preview computing exact GAIN / RETAIN / RESET values for UI cards & confirmation modal.
static func compute_ascension_preview(econ: EconomyStateScript) -> Dictionary:
	if econ == null:
		return {
			"can_ascend": false,
			"permits_gain": 0,
			"new_total_permits": 0,
			"next_ascension_num": 1,
			"starting_rookies": 1,
			"starting_cannons": 0,
			"starting_scrap": 200.0,
			"veteran_blitz_mult": 1.35,
			"retained_summary": "Core Shards, Permits, Relics, Gear, Evolutions, Prestige Tree, Synergies & Presets",
			"reset_summary": "Current Scrap, Hired Crew & Stage/Plot Tier (back to Stage 1)",
		}
	var pending: int = econ.calc_pending_permits()
	var next_asc: int = econ.total_ascensions + 1
	var starter_lv: int = econ.get_level("asc_starter_squad")
	var start_rookies: int = starter_lv + mini(next_asc, 3)
	var start_cannons: int = mini(2, starter_lv) + (1 if next_asc >= 2 else 0)
	var start_scrap: float = floor(200.0 * pow(float(next_asc), 1.45))
	var blitz_mult: float = 1.0 + 0.35 * float(mini(next_asc, 4))
	return {
		"can_ascend": pending > 0,
		"permits_gain": pending,
		"new_total_permits": econ.total_permits_earned + pending,
		"next_ascension_num": next_asc,
		"starting_rookies": start_rookies,
		"starting_cannons": start_cannons,
		"starting_scrap": start_scrap,
		"veteran_blitz_mult": blitz_mult,
		"retained_summary": "Core Shards (%d), Permits, Relics (%d), Gear, Evolutions, Prestige Tree, Synergies & Presets" % [
			econ.core_shards, econ.relics
		],
		"reset_summary": "Current Scrap, Hired Crew (replaced by Starting Crew) & Stage/Plot Tier (back to Stage 1)",
	}


# --- Pure Analytical Output Evaluators ---

static func _resolve_scrap_rate(econ: EconomyStateScript, override_rate: float) -> float:
	if override_rate >= 0.0:
		return override_rate
	var report: Dictionary = econ.ledger.get_production_report()
	var win_rate: float = float(report.get("scrap_per_sec", 0.0))
	return maxf(econ.ema_scrap_per_sec, win_rate)


static func _compute_eta_affordable(
	econ: EconomyStateScript,
	currency: String,
	total_cost: float,
	can_afford: bool,
	eff_scrap_rate: float
) -> float:
	if can_afford:
		return 0.0
	var bal: float = econ.get_currency_balance(currency)
	var deficit: float = maxf(0.0, total_cost - bal)
	if deficit <= 1e-6:
		return 0.0
	var rate: float = eff_scrap_rate if currency == "scrap" else econ.ledger.get_account(currency).ema_rate
	if rate <= 1e-6:
		return -1.0
	return deficit / rate


static func _eval_upgrade_output(
	econ: EconomyStateScript,
	entry: Dictionary,
	owned: int,
	delta_lv: int,
	eff_scrap_rate: float
) -> Dictionary:
	var id: String = str(entry.get("id", ""))
	var next_lv: int = owned + delta_lv
	var unit_id: int = int(entry.get("unit_id", -1))

	# 1. Hired Crew Units (exact milestone * speed * global Scrap mult * recycle/twin-cannon throughput)
	if unit_id >= 0 and unit_id < CREW_BASE_SPS.size():
		var base_sps: float = CREW_BASE_SPS[unit_id]
		var recycle_boost: float = pow(econ.get_recycle_speed_mult(), 0.35)
		var foreman_boost: float = 1.0 + 0.15 * float(econ.get_level("exp_offline_foreman"))
		var twin_mult: float = econ.get_twin_cannons_mult() if unit_id == VoxelTypes.CrewUnitId.PITCHING_CANNON else 1.0
		var global_scale: float = econ.cached_scrap_mult * econ.cached_worker_speed_mult * recycle_boost * foreman_boost * twin_mult
		var cur_ms: float = float(EconomyStateScript.milestone_info(owned)["mult"])
		var nxt_ms: float = float(EconomyStateScript.milestone_info(next_lv)["mult"])
		var cur_o: float = float(owned) * base_sps * cur_ms * global_scale
		var nxt_o: float = float(next_lv) * base_sps * nxt_ms * global_scale
		var d_o: float = maxf(0.0, nxt_o - cur_o)
		var denom: float = maxf(cur_o, eff_scrap_rate)
		var pct: float = (d_o / denom * 100.0) if denom > 1e-6 else 100.0
		return {"current_output": cur_o, "next_output": nxt_o, "pct_gain": pct, "est_sps_delta": d_o, "unit": "SCR/s"}

	# 2. Direct Global Scrap Multipliers
	match id:
		"upg_scrap_magnet":
			var c_lv: int = mini(owned, 25)
			var n_lv: int = mini(next_lv, 25)
			var c_m: float = pow(1.18, float(c_lv)) * float(EconomyStateScript.milestone_info(c_lv)["mult"])
			var n_m: float = pow(1.18, float(n_lv)) * float(EconomyStateScript.milestone_info(n_lv)["mult"])
			return _mult_ratio_result(c_m, n_m, econ.cached_scrap_mult, eff_scrap_rate, "x")
		"exp_elem_lab":
			return _mult_ratio_result(1.0 + 0.30 * float(owned), 1.0 + 0.30 * float(next_lv), econ.cached_scrap_mult, eff_scrap_rate, "x")
		"asc_blueprint_mastery":
			return _mult_ratio_result(1.0 + 0.50 * float(owned), 1.0 + 0.50 * float(next_lv), econ.cached_scrap_mult, eff_scrap_rate, "x")
		"rel_mythic_armory":
			return _mult_ratio_result(1.0 + float(owned), 1.0 + float(next_lv), econ.cached_scrap_mult, eff_scrap_rate, "x")
		"exp_plot_tier_1", "exp_plot_tier_2", "exp_plot_tier_3":
			var cur_t: int = econ.plot_tier_unlocked
			var tgt_t: int = 1 if id == "exp_plot_tier_1" else (2 if id == "exp_plot_tier_2" else 3)
			var c_m: float = BalanceConfigScript.get_plot_tier_scrap_mult(cur_t)
			var n_m: float = BalanceConfigScript.get_plot_tier_scrap_mult(maxi(cur_t, tgt_t))
			return _mult_ratio_result(c_m, n_m, econ.cached_scrap_mult, eff_scrap_rate, "x")

		# 3. Core Ball & Bat Upgrades
		"upg_max_balls":
			var c_b: float = float(econ.cached_max_balls)
			var n_b: float = float(clampi(econ.cached_max_balls + delta_lv, 1, VoxelTypes.MAX_SIM_BALLS))
			var pct: float = ((n_b - c_b) / maxf(1.0, c_b)) * 100.0
			return {"current_output": c_b, "next_output": n_b, "pct_gain": pct, "est_sps_delta": eff_scrap_rate * (n_b - c_b) / maxf(1.0, c_b) * 0.70, "unit": "BALLS"}
		"upg_ball_dmg":
			var c_f: float = pow(1.30, float(owned)) * float(EconomyStateScript.milestone_info(owned)["mult"])
			var n_f: float = pow(1.30, float(next_lv)) * float(EconomyStateScript.milestone_info(next_lv)["mult"])
			var cur_dmg: float = econ.cached_ball_dmg
			var nxt_dmg: float = cur_dmg * (n_f / maxf(1e-6, c_f))
			var pct: float = ((nxt_dmg - cur_dmg) / maxf(1e-6, cur_dmg)) * 100.0
			return {"current_output": cur_dmg, "next_output": nxt_dmg, "pct_gain": pct, "est_sps_delta": eff_scrap_rate * (pct / 100.0) * 0.65, "unit": "DMG"}
		"upg_charge_swing":
			var c_f: float = pow(1.40, float(owned)) * float(EconomyStateScript.milestone_info(owned)["mult"])
			var n_f: float = pow(1.40, float(next_lv)) * float(EconomyStateScript.milestone_info(next_lv)["mult"])
			var cur_sw: float = econ.cached_player_swing_mult
			var nxt_sw: float = cur_sw * (n_f / maxf(1e-6, c_f))
			var pct: float = ((nxt_sw - cur_sw) / maxf(1e-6, cur_sw)) * 100.0
			return {"current_output": cur_sw, "next_output": nxt_sw, "pct_gain": pct, "est_sps_delta": eff_scrap_rate * (pct / 100.0) * 0.45, "unit": "x"}
		"upg_crater_radius":
			var c_r: float = 1.0 + 0.12 * float(owned)
			var n_r: float = 1.0 + 0.12 * float(next_lv)
			var pct: float = ((n_r - c_r) / maxf(1e-6, c_r)) * 100.0
			return {"current_output": econ.cached_crater_mult, "next_output": econ.cached_crater_mult * (n_r / c_r), "pct_gain": pct, "est_sps_delta": eff_scrap_rate * (pct / 100.0) * 0.50, "unit": "x"}
		"upg_recycle_speed":
			var c_cd: float = econ.cached_recycle_cd
			var n_cd: float = clampf(c_cd * pow(0.80, float(delta_lv)), 0.12, 1.5)
			var pct: float = ((c_cd - n_cd) / maxf(0.01, c_cd)) * 100.0
			return {"current_output": c_cd, "next_output": n_cd, "pct_gain": pct, "est_sps_delta": eff_scrap_rate * (pct / 100.0) * 0.35, "unit": "s"}
		"upg_echo_clone":
			var c_p: Dictionary = BalanceConfigScript.get_echo_clone_rank(owned)
			var n_p: Dictionary = BalanceConfigScript.get_echo_clone_rank(next_lv)
			var c_val: float = float(c_p["max_clones"]) * float(c_p["power_mult"])
			var n_val: float = float(n_p["max_clones"]) * float(n_p["power_mult"])
			var pct: float = ((n_val - c_val) / maxf(0.01, c_val) * 100.0) if c_val > 0.0 else 100.0
			return {"current_output": c_val, "next_output": n_val, "pct_gain": pct, "est_sps_delta": eff_scrap_rate * 0.18 * float(delta_lv), "unit": "x"}
		"elem_poison_corrosion":
			var c_p: float = BalanceConfigScript.poison_dps_multiplier(owned)
			var n_p: float = BalanceConfigScript.poison_dps_multiplier(next_lv)
			var pct: float = ((n_p - c_p) / maxf(1e-6, c_p)) * 100.0
			return {"current_output": c_p, "next_output": n_p, "pct_gain": pct, "est_sps_delta": 0.0, "unit": "x"}
		"elem_void_gravity":
			var c_v: float = float(BalanceConfigScript.void_well_params(owned)["pull"])
			var n_v: float = float(BalanceConfigScript.void_well_params(next_lv)["pull"])
			var pct: float = ((n_v - c_v) / maxf(1e-6, c_v)) * 100.0
			return {"current_output": c_v, "next_output": n_v, "pct_gain": pct, "est_sps_delta": 0.0, "unit": "x"}
		"exp_offline_foreman":
			var c_h: float = BalanceConfigScript.offline_cap_hours(owned)
			var n_h: float = BalanceConfigScript.offline_cap_hours(next_lv)
			var pct: float = ((n_h - c_h) / maxf(1.0, c_h)) * 100.0
			return {"current_output": c_h, "next_output": n_h, "pct_gain": pct, "est_sps_delta": 0.0, "unit": "h"}
		"syn_twin_cannons":
			var rookies: int = mini(50, econ.get_unit_count(VoxelTypes.CrewUnitId.ROOKIE_BATTER))
			var c_v: float = 1.0 + float(owned) * (0.35 + 0.08 * float(rookies))
			var n_v: float = 1.0 + float(next_lv) * (0.35 + 0.08 * float(rookies))
			var pct: float = ((n_v - c_v) / maxf(1.0, c_v)) * 100.0
			return {"current_output": c_v, "next_output": n_v, "pct_gain": pct, "est_sps_delta": eff_scrap_rate * (pct / 100.0) * 0.35, "unit": "x"}
		"syn_avalanche_bonus":
			var c_v: float = BalanceConfigScript.COLLAPSE_SCRAP_MULT_BASE + BalanceConfigScript.COLLAPSE_SCRAP_MULT_PER_AVALANCHE_LV * float(owned)
			var n_v: float = BalanceConfigScript.COLLAPSE_SCRAP_MULT_BASE + BalanceConfigScript.COLLAPSE_SCRAP_MULT_PER_AVALANCHE_LV * float(next_lv)
			var pct: float = ((n_v - c_v) / c_v) * 100.0
			return {"current_output": c_v, "next_output": n_v, "pct_gain": pct, "est_sps_delta": eff_scrap_rate * (pct / 100.0) * 0.30, "unit": "x"}
		"syn_thermal_forge":
			var c_v: float = econ.cached_reaction_scrap_mult
			var n_v: float = c_v + 0.75 * float(delta_lv)
			var pct: float = ((n_v - c_v) / maxf(1.0, c_v)) * 100.0
			return {"current_output": c_v, "next_output": n_v, "pct_gain": pct, "est_sps_delta": eff_scrap_rate * (pct / 100.0) * 0.20, "unit": "x"}
		"asc_crew_training":
			var c_v: float = 1.0 + 0.25 * float(owned)
			var n_v: float = 1.0 + 0.25 * float(next_lv)
			var pct: float = ((n_v - c_v) / c_v) * 100.0
			return {"current_output": econ.cached_worker_speed_mult, "next_output": econ.cached_worker_speed_mult * (n_v / c_v), "pct_gain": pct, "est_sps_delta": 0.0, "unit": "x"}
		_:
			# Generic rank-based preview for remaining unlocks/synergies/permits/relics
			var c_lv: float = float(owned)
			var n_lv: float = float(next_lv)
			var pct: float = ((n_lv - c_lv) / maxf(1.0, c_lv) * 100.0) if c_lv > 0.0 else 100.0
			return {"current_output": c_lv, "next_output": n_lv, "pct_gain": pct, "est_sps_delta": 0.0, "unit": "LV"}


static func _mult_ratio_result(
	cur_factor: float,
	next_factor: float,
	current_total_mult: float,
	eff_scrap_rate: float,
	unit_str: String
) -> Dictionary:
	var ratio: float = next_factor / maxf(1e-6, cur_factor)
	var cur_out: float = current_total_mult
	var nxt_out: float = current_total_mult * ratio
	var pct: float = (ratio - 1.0) * 100.0
	var sps_delta: float = maxf(0.0, eff_scrap_rate * (ratio - 1.0))
	return {
		"current_output": cur_out,
		"next_output": nxt_out,
		"pct_gain": pct,
		"est_sps_delta": sps_delta,
		"unit": unit_str,
	}


static func _empty_preview(upgrade_id: String) -> Dictionary:
	return {
		"ok": false,
		"id": upgrade_id,
		"owned": 0,
		"buy_count": 0,
		"max_level": 0,
		"maxed": false,
		"currency": "scrap",
		"current_output": 0.0,
		"next_output": 0.0,
		"delta_output": 0.0,
		"pct_gain": 0.0,
		"output_unit": "",
		"total_cost": 0.0,
		"costs": {},
		"can_afford": false,
		"payback_sec": -1.0,
		"eta_affordable_sec": -1.0,
		"next_milestone_target": 0,
		"next_milestone_count": 0,
		"next_milestone_cost": 0.0,
		"triggers_visual_tier": false,
		"current_visual_tier": 0,
		"new_visual_tier": 0,
		"next_track_milestone": {},
		"unlocked_track_milestones": 0,
	}
