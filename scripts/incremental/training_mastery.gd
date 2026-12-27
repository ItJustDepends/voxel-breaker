class_name TrainingMastery
extends RefCounted

## Milestone 26 — Release 26B: Permanent Optional Training Grounds Mastery.
## Persists across Ascensions under "training_grounds". At Rank 0 grants exact 1.0x / 0.0s
## (zero progression balance drift); rewards practice & Derby medals with subtle feel bonuses.
## Pure RefCounted simulation module (zero Node or rendering dependencies).

const MAX_RANK: int = 5
const MEDAL_NAMES: Array[String] = ["NONE", "BRONZE", "SILVER", "GOLD"]
const RANK_TITLES: Array[String] = [
	"UNRANKED",
	"ROOKIE PROSPECT",
	"VARSITY HITTER",
	"ALL-STAR SLUGGER",
	"DERBY CHAMPION",
	"HALL OF FAME",
]
const RANK_SWING_MULTS: Array[float] = [1.0, 1.02, 1.04, 1.06, 1.08, 1.10]
const RANK_SCRAP_MULTS: Array[float] = [1.0, 1.0, 1.03, 1.05, 1.06, 1.08]
const RANK_SWEET_BONUSES: Array[float] = [0.0, 0.002, 0.002, 0.003, 0.004, 0.005]

var bp_total_hits: int = 0
var bp_total_sweet_spots: int = 0
var bp_best_streak: int = 0
var bp_best_score: int = 0
var derby_rounds_completed: int = 0
var derby_best_score: int = 0
var derby_best_distance_ft: float = 0.0
var derby_best_voxels: int = 0
var derby_best_medal: int = 0
var mastery_rank: int = 0


func reset() -> void:
	bp_total_hits = 0
	bp_total_sweet_spots = 0
	bp_best_streak = 0
	bp_best_score = 0
	derby_rounds_completed = 0
	derby_best_score = 0
	derby_best_distance_ft = 0.0
	derby_best_voxels = 0
	derby_best_medal = 0
	mastery_rank = 0


func _recompute_rank() -> void:
	if bp_total_hits >= 200 and derby_best_medal >= 3:
		mastery_rank = 5
	elif bp_total_hits >= 100:
		mastery_rank = 4
	elif bp_total_hits >= 50 or derby_best_medal >= 3:
		mastery_rank = 3
	elif bp_total_hits >= 25 or derby_best_medal >= 2:
		mastery_rank = 2
	elif bp_total_hits >= 10 or derby_best_medal >= 1:
		mastery_rank = 1
	else:
		mastery_rank = 0


func get_swing_power_mult() -> float:
	return RANK_SWING_MULTS[clampi(mastery_rank, 0, MAX_RANK)]


func get_manual_scrap_mult() -> float:
	return RANK_SCRAP_MULTS[clampi(mastery_rank, 0, MAX_RANK)]


func get_sweet_spot_bonus_sec() -> float:
	return RANK_SWEET_BONUSES[clampi(mastery_rank, 0, MAX_RANK)]


static func get_medal_name(m: int) -> String:
	return MEDAL_NAMES[clampi(m, 0, MEDAL_NAMES.size() - 1)]


func get_rank_summary() -> Dictionary:
	var rk: int = clampi(mastery_rank, 0, MAX_RANK)
	return {
		"mastery_rank": rk,
		"rank_title": RANK_TITLES[rk],
		"hall_of_fame": rk >= 5,
		"swing_power_mult": RANK_SWING_MULTS[rk],
		"manual_scrap_mult": RANK_SCRAP_MULTS[rk],
		"sweet_spot_bonus_sec": RANK_SWEET_BONUSES[rk],
		"unlocks_gold_trail": rk >= 3,
		"derby_best_medal": derby_best_medal,
		"derby_medal_name": get_medal_name(derby_best_medal),
		"bp_total_hits": bp_total_hits,
		"bp_total_sweet_spots": bp_total_sweet_spots,
		"bp_best_streak": bp_best_streak,
		"bp_best_score": bp_best_score,
		"derby_rounds_completed": derby_rounds_completed,
		"derby_best_score": derby_best_score,
		"derby_best_distance_ft": derby_best_distance_ft,
		"derby_best_voxels": derby_best_voxels,
	}


func merge_session_records(rec: Dictionary) -> Dictionary:
	var old_rank: int = mastery_rank
	if not rec.is_empty():
		var add_hits: int = maxi(0, int(rec.get("bp_hits", 0)))
		var add_sweets: int = maxi(0, int(rec.get("bp_sweet_spots", 0)))
		bp_total_hits = mini(1000000000, bp_total_hits + add_hits)
		bp_total_sweet_spots = mini(1000000000, bp_total_sweet_spots + add_sweets)
		bp_best_streak = maxi(bp_best_streak, clampi(int(rec.get("bp_best_streak", 0)), 0, 100000))
		bp_best_score = maxi(bp_best_score, clampi(int(rec.get("bp_best_score", 0)), 0, 1000000000))

		var d_score: int = clampi(int(rec.get("derby_best_score", 0)), 0, 1000000000)
		var d_medal: int = clampi(int(rec.get("derby_best_medal", 0)), 0, 3)
		var d_rounds: int = maxi(0, int(rec.get("derby_rounds_completed", 1 if d_score > 0 else 0)))
		var d_dist: float = float(rec.get("derby_longest_ft", rec.get("derby_best_distance_ft", 0.0)))
		if is_nan(d_dist) or is_inf(d_dist):
			d_dist = 0.0
		var d_vox: int = clampi(int(rec.get("derby_total_voxels", rec.get("derby_best_voxels", 0))), 0, 1000000000)

		derby_rounds_completed = mini(1000000, derby_rounds_completed + d_rounds)
		derby_best_score = maxi(derby_best_score, d_score)
		derby_best_distance_ft = maxf(derby_best_distance_ft, clampf(d_dist, 0.0, 2000.0))
		derby_best_voxels = maxi(derby_best_voxels, d_vox)
		derby_best_medal = maxi(derby_best_medal, d_medal)
		_recompute_rank()

	return {
		"old_rank": old_rank,
		"new_rank": mastery_rank,
		"ranked_up": mastery_rank > old_rank,
		"unlocked_gold_trail": mastery_rank >= 3 and old_rank < 3,
		"summary": get_rank_summary(),
	}


func to_dict() -> Dictionary:
	return {
		"bp_total_hits": bp_total_hits,
		"bp_total_sweet_spots": bp_total_sweet_spots,
		"bp_best_streak": bp_best_streak,
		"bp_best_score": bp_best_score,
		"derby_rounds_completed": derby_rounds_completed,
		"derby_best_score": derby_best_score,
		"derby_best_distance_ft": derby_best_distance_ft,
		"derby_best_voxels": derby_best_voxels,
		"derby_best_medal": derby_best_medal,
		"mastery_rank": mastery_rank,
	}


func from_dict(d: Dictionary) -> void:
	var clean: Dictionary = sanitize_dict(d)
	bp_total_hits = int(clean["bp_total_hits"])
	bp_total_sweet_spots = int(clean["bp_total_sweet_spots"])
	bp_best_streak = int(clean["bp_best_streak"])
	bp_best_score = int(clean["bp_best_score"])
	derby_rounds_completed = int(clean["derby_rounds_completed"])
	derby_best_score = int(clean["derby_best_score"])
	derby_best_distance_ft = float(clean["derby_best_distance_ft"])
	derby_best_voxels = int(clean["derby_best_voxels"])
	derby_best_medal = int(clean["derby_best_medal"])
	_recompute_rank()


static func sanitize_dict(raw: Variant) -> Dictionary:
	var empty: Dictionary = {
		"bp_total_hits": 0,
		"bp_total_sweet_spots": 0,
		"bp_best_streak": 0,
		"bp_best_score": 0,
		"derby_rounds_completed": 0,
		"derby_best_score": 0,
		"derby_best_distance_ft": 0.0,
		"derby_best_voxels": 0,
		"derby_best_medal": 0,
		"mastery_rank": 0,
	}
	if not (raw is Dictionary):
		return empty
	var src: Dictionary = raw as Dictionary
	var hits: int = clampi(int(src.get("bp_total_hits", 0)), 0, 1000000000)
	var sweets: int = clampi(int(src.get("bp_total_sweet_spots", 0)), 0, hits)
	var streak: int = clampi(int(src.get("bp_best_streak", 0)), 0, 100000)
	var bscore: int = clampi(int(src.get("bp_best_score", 0)), 0, 1000000000)
	var drounds: int = clampi(int(src.get("derby_rounds_completed", 0)), 0, 1000000)
	var dscore: int = clampi(int(src.get("derby_best_score", 0)), 0, 1000000000)
	var ddist_v: Variant = src.get("derby_best_distance_ft", 0.0)
	var ddist: float = float(ddist_v) if (ddist_v is float or ddist_v is int) else 0.0
	if is_nan(ddist) or is_inf(ddist):
		ddist = 0.0
	ddist = clampf(ddist, 0.0, 2000.0)
	var dvox: int = clampi(int(src.get("derby_best_voxels", 0)), 0, 1000000000)
	var dmedal: int = clampi(int(src.get("derby_best_medal", 0)), 0, 3)
	var rk: int = 0
	if hits >= 200 and dmedal >= 3:
		rk = 5
	elif hits >= 100:
		rk = 4
	elif hits >= 50 or dmedal >= 3:
		rk = 3
	elif hits >= 25 or dmedal >= 2:
		rk = 2
	elif hits >= 10 or dmedal >= 1:
		rk = 1
	return {
		"bp_total_hits": hits,
		"bp_total_sweet_spots": sweets,
		"bp_best_streak": streak,
		"bp_best_score": bscore,
		"derby_rounds_completed": drounds,
		"derby_best_score": dscore,
		"derby_best_distance_ft": ddist,
		"derby_best_voxels": dvox,
		"derby_best_medal": dmedal,
		"mastery_rank": rk,
	}
