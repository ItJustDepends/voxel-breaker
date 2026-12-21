class_name CurrencyLedger
extends RefCounted

## Unified zero-allocation 5-Currency Ledger owning:
## C0 scrap   (Voxel Scrap)       - Always unlocked
## C1 shards  (Core Shards)       - Unlocked on first Core break / Stage 1 clear
## C2 essence (Elemental Essence) - Locked behind clearing Stage 2
## C3 permits (Demolition Permits)- Locked behind first Ascension (100M Scrap)
## C4 relics  (Obsidian Relics)   - Double-locked: Ascension >= 1 AND Stage 4+ clear

const IDS: PackedStringArray = ["scrap", "shards", "essence", "permits", "relics"]
const EMA_BUCKETS: int = 10
const SCRAP_WINDOW_SECS: int = 60
const SCRAP_BUCKET_IDS: PackedStringArray = ["manual", "crew", "elemental", "contracts"]
const SCRAP_BUCKET_LABELS: Dictionary = {
	"manual": "Manual Batting",
	"crew": "Hired Crew",
	"elemental": "Elemental & Reactions",
	"contracts": "Demolition Contracts",
}


class CurrencyAccount extends RefCounted:
	var id: String = "scrap"
	var display_name: String = "Voxel Scrap"
	var short_label: String = "SCR"
	var icon_id: String = "scrap"
	var accent_color: Color = Color(1.0, 0.88, 0.36, 1.0)
	var integer_only: bool = false
	var persists_ascension: bool = false

	var current: float = 0.0
	var run_earned: float = 0.0
	var lifetime_earned: float = 0.0
	var peak_balance: float = 0.0
	var unlocked: bool = false
	var discovered: bool = false
	var unlock_condition_desc: String = ""

	var ema_rate: float = 0.0
	var peak_rate: float = 0.0
	var _buckets: PackedFloat64Array = PackedFloat64Array()
	var _bucket_idx: int = 0
	var _bucket_timer: float = 0.0

	var source_breakdown: Dictionary = {}
	var mult_breakdown: Dictionary = {"base": 1.0, "total": 1.0}

	func _init(
		p_id: String = "scrap",
		p_name: String = "Voxel Scrap",
		p_short: String = "SCR",
		p_icon: String = "scrap",
		p_color: Color = Color(1.0, 0.88, 0.36, 1.0),
		p_int_only: bool = false,
		p_persists: bool = false,
		p_unlocked: bool = false,
		p_desc: String = ""
	) -> void:
		id = p_id
		display_name = p_name
		short_label = p_short
		icon_id = p_icon
		accent_color = p_color
		integer_only = p_int_only
		persists_ascension = p_persists
		unlocked = p_unlocked
		discovered = p_unlocked
		unlock_condition_desc = p_desc
		_buckets.resize(EMA_BUCKETS)
		_buckets.fill(0.0)

	func reset_rate() -> void:
		ema_rate = 0.0
		_buckets.fill(0.0)
		_bucket_idx = 0
		_bucket_timer = 0.0

	func record_credit(amount: float, source_tag: String) -> void:
		if amount <= 0.0 or is_nan(amount) or is_inf(amount):
			return
		var val: float = floor(amount + 0.0001) if integer_only else amount
		if val <= 0.0:
			return
		current += val
		run_earned += val
		lifetime_earned += val
		if current > peak_balance:
			peak_balance = current
		_buckets[_bucket_idx] += val
		if not source_tag.is_empty():
			source_breakdown[source_tag] = float(source_breakdown.get(source_tag, 0.0)) + val

	func tick(dt: float) -> void:
		if not unlocked or dt <= 0.0:
			return
		_bucket_timer += dt
		if _bucket_timer >= 1.0:
			_bucket_timer -= 1.0
			var sum: float = 0.0
			for i: int in range(EMA_BUCKETS):
				sum += _buckets[i]
			var window_rate: float = sum / float(EMA_BUCKETS)
			if ema_rate <= 0.001:
				ema_rate = window_rate
			else:
				ema_rate = lerpf(ema_rate, window_rate, 0.35)
			if ema_rate > peak_rate:
				peak_rate = ema_rate
			_bucket_idx = (_bucket_idx + 1) % EMA_BUCKETS
			_buckets[_bucket_idx] = 0.0

	func to_dict() -> Dictionary:
		return {
			"current": current,
			"run_earned": run_earned,
			"lifetime_earned": lifetime_earned,
			"peak_balance": peak_balance,
			"unlocked": unlocked,
			"discovered": discovered,
			"ema_rate": ema_rate,
			"peak_rate": peak_rate,
			"source_breakdown": source_breakdown.duplicate(true),
		}

	func from_dict(d: Dictionary) -> void:
		if d.is_empty():
			return
		current = maxf(0.0, float(d.get("current", 0.0)))
		if integer_only:
			current = floor(current + 0.0001)
		run_earned = maxf(0.0, float(d.get("run_earned", current)))
		lifetime_earned = maxf(current, float(d.get("lifetime_earned", current)))
		peak_balance = maxf(current, float(d.get("peak_balance", current)))
		unlocked = bool(d.get("unlocked", unlocked))
		discovered = bool(d.get("discovered", unlocked))
		ema_rate = maxf(0.0, float(d.get("ema_rate", 0.0)))
		peak_rate = maxf(ema_rate, float(d.get("peak_rate", ema_rate)))
		source_breakdown.clear()
		var sb: Variant = d.get("source_breakdown", {})
		if sb is Dictionary:
			for k: Variant in (sb as Dictionary).keys():
				source_breakdown[str(k)] = maxf(0.0, float((sb as Dictionary)[k]))
		_buckets.fill(0.0)
		_bucket_idx = 0
		_bucket_timer = 0.0


var _accounts: Dictionary = {}

# 4-bucket rolling 60s Scrap attribution ring (4 x 60 = 240 flat floats, zero alloc)
var _scrap_ring: PackedFloat64Array = PackedFloat64Array()
var _scrap_ring_idx: int = 0
var _scrap_ring_timer: float = 0.0
var _scrap_ring_elapsed_sec: int = 1
var best_scrap_per_sec: float = 0.0


func _init() -> void:
	_scrap_ring.resize(SCRAP_BUCKET_IDS.size() * SCRAP_WINDOW_SECS)
	_scrap_ring.fill(0.0)
	_build_accounts()


func _build_accounts() -> void:
	_accounts.clear()
	_accounts["scrap"] = CurrencyAccount.new(
		"scrap", "Voxel Scrap", "SCR", "scrap",
		Color(1.0, 0.88, 0.36, 1.0), false, false, true,
		"Always unlocked"
	)
	_accounts["shards"] = CurrencyAccount.new(
		"shards", "Core Shards", "SHD", "core_shard",
		Color(1.0, 0.34, 0.82, 1.0), true, true, false,
		"Break an Armored Core or clear Stage 1"
	)
	_accounts["essence"] = CurrencyAccount.new(
		"essence", "Elemental Essence", "ESS", "essence",
		Color(0.42, 0.94, 1.0, 1.0), false, false, false,
		"Clear Stage 2 to unlock"
	)
	_accounts["permits"] = CurrencyAccount.new(
		"permits", "Demolition Permits", "PRM", "permit",
		Color(1.0, 0.82, 0.22, 1.0), true, true, false,
		"Ascend at 100M Lifetime Scrap"
	)
	_accounts["relics"] = CurrencyAccount.new(
		"relics", "Obsidian Relics", "RLC", "relic",
		Color(1.0, 0.46, 0.18, 1.0), true, true, false,
		"Ascend 1x & Clear Stage 4+"
	)


func reset_all() -> void:
	_build_accounts()
	_reset_scrap_ring()
	best_scrap_per_sec = 0.0


static func classify_scrap_source(source_tag: String) -> String:
	var tag: String = source_tag.to_lower()
	if tag == "contracts" or tag == "contract":
		return "contracts"
	if (
		tag == "crew"
		or tag == "worker"
		or tag == "cannon"
		or tag == "drone"
		or tag == "sapper"
		or tag == "orbital"
		or tag == "auto_refinery"
		or tag == "offline"
	):
		return "crew"
	if (
		tag == "elemental"
		or tag == "reactions"
		or tag == "reaction"
		or tag == "poison"
		or tag == "void"
		or tag == "burn"
		or tag == "frost"
		or tag == "lightning"
		or tag == "shock"
		or tag == "flyby"
		or tag == "magma"
	):
		return "elemental"
	return "manual"


func _reset_scrap_ring() -> void:
	if _scrap_ring.size() != SCRAP_BUCKET_IDS.size() * SCRAP_WINDOW_SECS:
		_scrap_ring.resize(SCRAP_BUCKET_IDS.size() * SCRAP_WINDOW_SECS)
	_scrap_ring.fill(0.0)
	_scrap_ring_idx = 0
	_scrap_ring_timer = 0.0
	_scrap_ring_elapsed_sec = 1


func _record_scrap_bucket(amount: float, source_tag: String) -> void:
	if amount <= 0.0 or is_nan(amount) or is_inf(amount):
		return
	# Exclude offline lump-sum payouts from distorting live 60s Scrap/s rate & peak record
	if source_tag == "offline":
		return
	var bucket: String = classify_scrap_source(source_tag)
	var b_idx: int = 0
	match bucket:
		"crew":
			b_idx = 1
		"elemental":
			b_idx = 2
		"contracts":
			b_idx = 3
		_:
			b_idx = 0
	_scrap_ring[b_idx * SCRAP_WINDOW_SECS + _scrap_ring_idx] += amount


func get_account(id: String) -> CurrencyAccount:
	if _accounts.has(id):
		return _accounts[id]
	return _accounts["scrap"]


func has_account(id: String) -> bool:
	return _accounts.has(id)


func get_balance(id: String) -> float:
	if not _accounts.has(id):
		return 0.0
	return (_accounts[id] as CurrencyAccount).current


func is_unlocked(id: String) -> bool:
	if not _accounts.has(id):
		return false
	return (_accounts[id] as CurrencyAccount).unlocked


func is_discovered(id: String) -> bool:
	if not _accounts.has(id):
		return false
	var acct: CurrencyAccount = _accounts[id]
	return acct.unlocked or acct.discovered


func set_multiplier_breakdown(id: String, breakdown: Dictionary) -> void:
	if not _accounts.has(id):
		return
	var acct: CurrencyAccount = _accounts[id]
	acct.mult_breakdown = breakdown


func can_afford(cost_map: Dictionary) -> bool:
	if cost_map.is_empty():
		return true
	for k: Variant in cost_map.keys():
		var cur_id: String = str(k)
		var amt: float = float(cost_map[k])
		if amt <= 0.0:
			continue
		if not _accounts.has(cur_id):
			return false
		var acct: CurrencyAccount = _accounts[cur_id]
		if not acct.unlocked:
			return false
		if acct.current + 1e-6 < amt:
			return false
	return true


func spend(cost_map: Dictionary) -> bool:
	if not can_afford(cost_map):
		return false
	for k: Variant in cost_map.keys():
		var cur_id: String = str(k)
		var amt: float = float(cost_map[k])
		if amt <= 0.0:
			continue
		var acct: CurrencyAccount = _accounts[cur_id]
		if acct.integer_only:
			acct.current = maxf(0.0, floor(acct.current - round(amt) + 0.0001))
		else:
			acct.current = maxf(0.0, acct.current - amt)
	return true


func earn(id: String, base_amount: float, source_tag: String = "voxels", extra_mult: float = 1.0) -> float:
	if base_amount <= 0.0 or not _accounts.has(id):
		return 0.0
	var acct: CurrencyAccount = _accounts[id]
	if id == "shards" and not acct.unlocked:
		acct.unlocked = true
		acct.discovered = true
	if not acct.unlocked:
		return 0.0
	var total_mult: float = float(acct.mult_breakdown.get("total", 1.0)) * extra_mult
	var gained: float = base_amount * total_mult
	if acct.integer_only:
		gained = floor(gained + 0.0001)
	if gained <= 0.0 or is_nan(gained) or is_inf(gained):
		return 0.0
	acct.record_credit(gained, source_tag)
	if id == "scrap":
		_record_scrap_bucket(gained, source_tag)
	return gained


func grant_raw(id: String, amount: float, source_tag: String = "grant") -> float:
	if amount <= 0.0 or not _accounts.has(id):
		return 0.0
	var acct: CurrencyAccount = _accounts[id]
	var val: float = floor(amount + 0.0001) if acct.integer_only else amount
	if val <= 0.0 or is_nan(val) or is_inf(val):
		return 0.0
	if not acct.unlocked:
		acct.unlocked = true
		acct.discovered = true
	acct.record_credit(val, source_tag)
	if id == "scrap":
		_record_scrap_bucket(val, source_tag)
	return val


func evaluate_unlocks(
	highest_stage_cleared: int,
	total_ascensions: int,
	highest_post_asc_stage: int,
	lifetime_scrap: float
) -> Array[Dictionary]:
	var events: Array[Dictionary] = []

	var shards_acct: CurrencyAccount = _accounts["shards"]
	if not shards_acct.unlocked and (highest_stage_cleared >= 1 or shards_acct.lifetime_earned > 0.0 or shards_acct.current > 0.0):
		shards_acct.unlocked = true
		shards_acct.discovered = true
		events.append(_make_unlock_event(shards_acct))

	var ess_acct: CurrencyAccount = _accounts["essence"]
	if highest_stage_cleared >= 1:
		ess_acct.discovered = true
	if not ess_acct.unlocked and (highest_stage_cleared >= 2 or ess_acct.lifetime_earned > 0.0):
		ess_acct.unlocked = true
		ess_acct.discovered = true
		events.append(_make_unlock_event(ess_acct))

	var prm_acct: CurrencyAccount = _accounts["permits"]
	if lifetime_scrap >= 10000000.0 or total_ascensions >= 1:
		prm_acct.discovered = true
	if not prm_acct.unlocked and (total_ascensions >= 1 or prm_acct.lifetime_earned > 0.0 or prm_acct.current > 0.0):
		prm_acct.unlocked = true
		prm_acct.discovered = true
		events.append(_make_unlock_event(prm_acct))

	var rlc_acct: CurrencyAccount = _accounts["relics"]
	if total_ascensions >= 1:
		rlc_acct.discovered = true
	if not rlc_acct.unlocked and ((total_ascensions >= 1 and highest_post_asc_stage >= 4) or rlc_acct.lifetime_earned > 0.0 or rlc_acct.current > 0.0):
		rlc_acct.unlocked = true
		rlc_acct.discovered = true
		events.append(_make_unlock_event(rlc_acct))

	return events


func _make_unlock_event(acct: CurrencyAccount) -> Dictionary:
	return {
		"type": "currency_unlocked",
		"currency": acct.id,
		"display_name": acct.display_name,
		"icon_id": acct.icon_id,
		"color": acct.accent_color,
		"desc": acct.unlock_condition_desc,
	}


func tick(dt: float) -> void:
	for id: String in IDS:
		(_accounts[id] as CurrencyAccount).tick(dt)
	if dt <= 0.0:
		return
	_scrap_ring_timer += dt
	while _scrap_ring_timer >= 1.0:
		_scrap_ring_timer -= 1.0
		var window_sec: float = float(clampi(_scrap_ring_elapsed_sec, 1, SCRAP_WINDOW_SECS))
		var total_window: float = 0.0
		for i: int in range(_scrap_ring.size()):
			total_window += _scrap_ring[i]
		var cur_rate: float = total_window / window_sec
		var scrap_ema: float = (_accounts["scrap"] as CurrencyAccount).ema_rate
		var peak_cand: float = maxf(cur_rate, scrap_ema)
		if peak_cand > best_scrap_per_sec:
			best_scrap_per_sec = peak_cand
		_scrap_ring_idx = (_scrap_ring_idx + 1) % SCRAP_WINDOW_SECS
		for b: int in range(SCRAP_BUCKET_IDS.size()):
			_scrap_ring[b * SCRAP_WINDOW_SECS + _scrap_ring_idx] = 0.0
		_scrap_ring_elapsed_sec = mini(SCRAP_WINDOW_SECS, _scrap_ring_elapsed_sec + 1)


func get_production_report() -> Dictionary:
	var window_sec: float = clampf(float(_scrap_ring_elapsed_sec) + _scrap_ring_timer, 1.0, float(SCRAP_WINDOW_SECS))
	var sums: PackedFloat64Array = PackedFloat64Array()
	sums.resize(SCRAP_BUCKET_IDS.size())
	sums.fill(0.0)
	var total_sum: float = 0.0
	for b: int in range(SCRAP_BUCKET_IDS.size()):
		var base_off: int = b * SCRAP_WINDOW_SECS
		var b_sum: float = 0.0
		for s: int in range(SCRAP_WINDOW_SECS):
			b_sum += _scrap_ring[base_off + s]
		sums[b] = b_sum
		total_sum += b_sum

	var total_rate: float = total_sum / window_sec
	var peak_rate: float = maxf(best_scrap_per_sec, maxf(total_rate, (_accounts["scrap"] as CurrencyAccount).peak_rate))
	if peak_rate > best_scrap_per_sec:
		best_scrap_per_sec = peak_rate

	var breakdown: Array[Dictionary] = []
	for b: int in range(SCRAP_BUCKET_IDS.size()):
		var bid: String = SCRAP_BUCKET_IDS[b]
		var b_rate: float = sums[b] / window_sec
		var pct: float = (sums[b] / total_sum * 100.0) if total_sum > 1e-9 else 0.0
		breakdown.append({
			"id": bid,
			"label": str(SCRAP_BUCKET_LABELS[bid]),
			"rate": b_rate,
			"pct": pct,
		})

	return {
		"scrap_per_sec": total_rate,
		"scrap_per_min": total_rate * 60.0,
		"best_scrap_per_sec": best_scrap_per_sec,
		"breakdown": breakdown,
	}


func reset_for_ascension(retain_fractions: Dictionary = {}) -> void:
	for id: String in IDS:
		var acct: CurrencyAccount = _accounts[id]
		if acct.persists_ascension:
			acct.run_earned = 0.0
			acct.reset_rate()
		else:
			var frac: float = clampf(float(retain_fractions.get(id, 0.0)), 0.0, 1.0)
			acct.current = acct.current * frac
			if acct.integer_only:
				acct.current = floor(acct.current + 0.0001)
			acct.run_earned = 0.0
			acct.reset_rate()
			acct.source_breakdown.clear()
	_reset_scrap_ring()


func get_tooltip_breakdown(id: String) -> Dictionary:
	var acct: CurrencyAccount = get_account(id)
	return {
		"id": acct.id,
		"display_name": acct.display_name,
		"short_label": acct.short_label,
		"icon_id": acct.icon_id,
		"balance": acct.current,
		"run_earned": acct.run_earned,
		"lifetime_earned": acct.lifetime_earned,
		"rate": acct.ema_rate,
		"peak_rate": acct.peak_rate,
		"sources": acct.source_breakdown.duplicate(),
		"multipliers": acct.mult_breakdown.duplicate(),
		"unlocked": acct.unlocked,
		"unlock_desc": acct.unlock_condition_desc,
	}


func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for id: String in IDS:
		out[id] = (_accounts[id] as CurrencyAccount).to_dict()
	out["best_scrap_per_sec"] = best_scrap_per_sec
	return out


func from_dict(d: Dictionary) -> void:
	if d.is_empty():
		return
	for id: String in IDS:
		if d.has(id) and d[id] is Dictionary:
			(_accounts[id] as CurrencyAccount).from_dict(d[id] as Dictionary)
	var scrap_acct: CurrencyAccount = _accounts["scrap"]
	scrap_acct.unlocked = true
	scrap_acct.discovered = true
	_reset_scrap_ring()
	var saved_best: float = float(d.get("best_scrap_per_sec", scrap_acct.peak_rate))
	if is_nan(saved_best) or is_inf(saved_best):
		saved_best = 0.0
	best_scrap_per_sec = maxf(0.0, maxf(saved_best, scrap_acct.peak_rate))
