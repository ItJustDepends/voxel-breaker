class_name CrewRosterSystem
extends RefCounted

## Milestone 22: Named Crew Roster ("Hank"!), XP, Rank Promotions, Traits & Ascension Veterans.
## Pure RefCounted simulation module (zero Node or rendering dependencies).

const MAX_PROFILES: int = 12
const MAX_FAVORITES: int = 3

const ROSTER_NAMES: Array[String] = [
	"Hank",
	"Marge",
	"Sal",
	"Rocco",
	"Tessa",
	"Dottie",
	"Buster",
	"Cleo",
	"Otis",
	"Vinnie",
	"Nora",
	"Gabe",
]

const ROSTER_COLORS: Array[String] = [
	"#F59E0B",
	"#38BDF8",
	"#F97316",
	"#A78BFA",
	"#34D399",
	"#FB7185",
	"#FACC15",
	"#22D3EE",
	"#FB923C",
	"#C084FC",
	"#4ADE80",
	"#F472B6",
]

const TRAITS: Array[Dictionary] = [
	{"id": "demolitionist", "name": "Demolitionist", "desc": "+12% collapse impact"},
	{"id": "slugger", "name": "Slugger", "desc": "+10% crit"},
	{"id": "salvager", "name": "Salvager", "desc": "+10% scrap"},
	{"id": "showboat", "name": "Showboat", "desc": "+15% crowd cheer"},
	{"id": "precision", "name": "Precision", "desc": "+12% core dmg"},
]

const VALID_TRAIT_IDS: PackedStringArray = [
	"demolitionist",
	"slugger",
	"salvager",
	"showboat",
	"precision",
]

var _profiles: Array[Dictionary] = []
var _next_recruit_seq: int = 0


func reset() -> void:
	_profiles.clear()
	_next_recruit_seq = 0


static func rank_for_level(lv: int) -> String:
	if lv >= 10:
		return "Legend"
	if lv >= 6:
		return "Foreman"
	if lv >= 3:
		return "Senior"
	return "Rookie"


static func role_label_for_unit(unit_type: int) -> String:
	match unit_type:
		VoxelTypes.CrewUnitId.ROOKIE_BATTER:
			return "Batter"
		VoxelTypes.CrewUnitId.PITCHING_CANNON:
			return "Cannoneer"
		VoxelTypes.CrewUnitId.MAGNET_DRONE:
			return "Salvager"
		VoxelTypes.CrewUnitId.PRO_SLUGGER:
			return "Slugger"
		VoxelTypes.CrewUnitId.DEMO_SAPPER:
			return "Sapper"
		VoxelTypes.CrewUnitId.ORBITAL_BEAM:
			return "Spotter"
		_:
			return "Specialist"


static func xp_for_level(lv: int) -> int:
	var n: int = maxi(1, lv)
	return 100 * n * n


static func level_from_xp(xp_val: int) -> int:
	var lv: int = 1
	var xp_clean: int = maxi(0, xp_val)
	while lv < 50 and xp_clean >= xp_for_level(lv):
		lv += 1
	return lv


func _used_names() -> Dictionary:
	var used: Dictionary = {}
	for p: Dictionary in _profiles:
		used[str(p.get("name", ""))] = true
	return used


func _pick_next_name_index() -> int:
	var used: Dictionary = _used_names()
	for i: int in range(ROSTER_NAMES.size()):
		var idx: int = (_next_recruit_seq + i) % ROSTER_NAMES.size()
		if not used.has(ROSTER_NAMES[idx]):
			return idx
	return _next_recruit_seq % ROSTER_NAMES.size()


func _make_profile(unit_type: int) -> Dictionary:
	var n_idx: int = _pick_next_name_index()
	var t_idx: int = _next_recruit_seq % TRAITS.size()
	var tr: Dictionary = TRAITS[t_idx]
	var emp_name: String = ROSTER_NAMES[n_idx]
	_next_recruit_seq += 1
	return {
		"id": "emp_%s_%d" % [emp_name.to_lower(), _next_recruit_seq],
		"name": emp_name,
		"unit_type": clampi(unit_type, 0, 12),
		"color_hex": ROSTER_COLORS[n_idx],
		"trait_id": str(tr["id"]),
		"trait_name": str(tr["name"]),
		"trait_desc": str(tr["desc"]),
		"xp": 0,
		"level": 1,
		"rank_title": "Rookie",
		"voxels_destroyed": 0,
		"collapses_caused": 0,
		"best_collapse": 0,
		"ascensions_served": 0,
		"favorited": false,
	}


func ensure_recruited(unit_type: int, count: int) -> Dictionary:
	if count <= 0:
		return {}
	var existing_for_type: int = 0
	var first_match: Dictionary = {}
	for p: Dictionary in _profiles:
		if int(p.get("unit_type", -1)) == unit_type:
			existing_for_type += 1
			if first_match.is_empty():
				first_match = p
	var target_for_type: int = mini(3, maxi(1, (count + 4) / 5))
	var newest: Dictionary = first_match
	while existing_for_type < target_for_type and _profiles.size() < MAX_PROFILES:
		var prof: Dictionary = _make_profile(unit_type)
		_profiles.append(prof)
		newest = prof
		existing_for_type += 1
	return newest.duplicate(true)


func toggle_favorite(emp_id: String) -> bool:
	var target_id: String = emp_id.strip_edges()
	var fav_count: int = 0
	for p: Dictionary in _profiles:
		if bool(p.get("favorited", false)):
			fav_count += 1
	for i: int in range(_profiles.size()):
		if str(_profiles[i].get("id", "")) == target_id:
			var cur: bool = bool(_profiles[i].get("favorited", false))
			if cur:
				_profiles[i]["favorited"] = false
				return false
			if fav_count >= MAX_FAVORITES:
				return false
			_profiles[i]["favorited"] = true
			return true
	return false


func get_favorites() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p: Dictionary in _profiles:
		if bool(p.get("favorited", false)):
			out.append(p.duplicate(true))
	return out


func get_roster() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p: Dictionary in _profiles:
		out.append(p.duplicate(true))
	return out


func on_ascension_reset() -> Array[Dictionary]:
	var retained: Array[Dictionary] = []
	for p: Dictionary in _profiles:
		if bool(p.get("favorited", false)):
			var copy: Dictionary = p.duplicate(true)
			copy["ascensions_served"] = maxi(0, int(copy.get("ascensions_served", 0))) + 1
			retained.append(copy)
	_profiles = retained
	return get_roster()


func record_contribution(
	unit_type: int,
	voxels: int,
	collapse_size: int,
	out_events: Array[Dictionary] = []
) -> Dictionary:
	var idx: int = -1
	for i: int in range(_profiles.size()):
		if int(_profiles[i].get("unit_type", -1)) == unit_type:
			idx = i
			break
	if idx < 0:
		if _profiles.size() >= MAX_PROFILES:
			return {}
		_profiles.append(_make_profile(unit_type))
		idx = _profiles.size() - 1

	var p: Dictionary = _profiles[idx]
	var vox: int = maxi(0, voxels)
	var col: int = maxi(0, collapse_size)
	p["voxels_destroyed"] = int(p.get("voxels_destroyed", 0)) + vox
	if col > 0:
		p["collapses_caused"] = int(p.get("collapses_caused", 0)) + 1
		p["best_collapse"] = maxi(int(p.get("best_collapse", 0)), col)

	var xp_gain: int = maxi(1, vox / 4) + col * 2
	var old_rank: String = str(p.get("rank_title", "Rookie"))
	var new_xp: int = int(p.get("xp", 0)) + xp_gain
	var new_lv: int = level_from_xp(new_xp)
	var new_rank: String = rank_for_level(new_lv)
	p["xp"] = new_xp
	p["level"] = new_lv
	p["rank_title"] = new_rank
	_profiles[idx] = p

	if new_rank != old_rank:
		out_events.append({
			"type": "crew_promoted",
			"emp_id": str(p["id"]),
			"name": str(p["name"]),
			"rank_title": new_rank,
			"role": role_label_for_unit(unit_type),
			"level": new_lv,
		})
	if col >= 60:
		out_events.append({
			"type": "crew_celebrate",
			"emp_id": str(p["id"]),
			"name": str(p["name"]),
			"collapse_size": col,
		})
	return p.duplicate(true)


func grant_offline_xp(seconds: float, voxels: int) -> Array[String]:
	var headlines: Array[String] = []
	if _profiles.is_empty() or (seconds <= 0.0 and voxels <= 0):
		return headlines
	var per_emp_vox: int = maxi(0, voxels / maxi(1, _profiles.size()))
	var per_emp_xp: int = maxi(1, int(floor(maxf(0.0, seconds) * 0.25)) + per_emp_vox / 4)
	for i: int in range(_profiles.size()):
		var p: Dictionary = _profiles[i]
		var old_rank: String = str(p.get("rank_title", "Rookie"))
		var new_xp: int = int(p.get("xp", 0)) + per_emp_xp
		var new_lv: int = level_from_xp(new_xp)
		var new_rank: String = rank_for_level(new_lv)
		p["xp"] = new_xp
		p["level"] = new_lv
		p["rank_title"] = new_rank
		p["voxels_destroyed"] = int(p.get("voxels_destroyed", 0)) + per_emp_vox
		_profiles[i] = p
		if new_rank != old_rank:
			var role_lbl: String = role_label_for_unit(int(p.get("unit_type", 0)))
			headlines.append("%s promoted to %s %s!" % [str(p["name"]), new_rank, role_lbl])
	return headlines


func to_dict() -> Dictionary:
	return {
		"next_seq": _next_recruit_seq,
		"profiles": get_roster(),
	}


func from_dict(d: Dictionary) -> void:
	reset()
	if d.is_empty():
		return
	_next_recruit_seq = maxi(0, int(d.get("next_seq", 0)))
	var raw_v: Variant = d.get("profiles", [])
	if not (raw_v is Array):
		return
	var favs: int = 0
	for item: Variant in (raw_v as Array):
		if _profiles.size() >= MAX_PROFILES or not (item is Dictionary):
			continue
		var src: Dictionary = item as Dictionary
		var ename: String = str(src.get("name", "Hank")).strip_edges().left(24)
		if ename.is_empty():
			ename = "Hank"
		var tid: String = str(src.get("trait_id", "demolitionist")).strip_edges().to_lower()
		var tr_dict: Dictionary = TRAITS[0]
		for tr: Dictionary in TRAITS:
			if str(tr["id"]) == tid:
				tr_dict = tr
				break
		var xp_v: int = maxi(0, int(src.get("xp", 0)))
		var lv_v: int = clampi(level_from_xp(xp_v), 1, 50)
		var is_fav: bool = bool(src.get("favorited", false)) and favs < MAX_FAVORITES
		if is_fav:
			favs += 1
		var emp_id: String = str(src.get("id", "emp_%s_%d" % [ename.to_lower(), _profiles.size() + 1])).strip_edges().left(32)
		_profiles.append({
			"id": emp_id,
			"name": ename,
			"unit_type": clampi(int(src.get("unit_type", 0)), 0, 12),
			"color_hex": str(src.get("color_hex", ROSTER_COLORS[0])).strip_edges().left(16),
			"trait_id": str(tr_dict["id"]),
			"trait_name": str(tr_dict["name"]),
			"trait_desc": str(tr_dict["desc"]),
			"xp": xp_v,
			"level": lv_v,
			"rank_title": rank_for_level(lv_v),
			"voxels_destroyed": maxi(0, int(src.get("voxels_destroyed", 0))),
			"collapses_caused": maxi(0, int(src.get("collapses_caused", 0))),
			"best_collapse": maxi(0, int(src.get("best_collapse", 0))),
			"ascensions_served": maxi(0, int(src.get("ascensions_served", 0))),
			"favorited": is_fav,
		})
	_next_recruit_seq = maxi(_next_recruit_seq, _profiles.size())
