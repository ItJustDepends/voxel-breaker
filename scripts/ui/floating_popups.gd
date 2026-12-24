class_name FloatingPopups
extends Control

## 32-slot zero-allocation pooled 3D->2D floating Multi-Currency & Event popups.
## Aggregates rapid micro-hits and consecutive collapses within 0.45s & 4.5 world units
## into crisp legible totals with strict active-popup caps (10 Full / 5 Compact).

const BigNumScript := preload("res://scripts/incremental/big_num.gd")

const POOL_SIZE: int = 32
const MAX_ACTIVE_FULL: int = 10
const MAX_ACTIVE_COMPACT: int = 5
const AGG_WINDOW_SEC: float = 0.45
const AGG_DIST_SQ: float = 20.25 # 4.5^2

const COL_SCRAP := Color(1.0, 0.90, 0.42, 1.0)
const COL_SHARDS := Color(1.0, 0.34, 0.82, 1.0)
const COL_ESSENCE := Color(0.58, 0.88, 1.0, 1.0)
const COL_PERMITS := Color(1.0, 0.82, 0.22, 1.0)
const COL_RELICS := Color(1.0, 0.44, 0.18, 1.0)
const COL_CRIT := Color(1.0, 0.72, 0.16, 1.0)
const COL_COLLAPSE := Color(1.0, 0.48, 0.14, 1.0)
const COL_GOLDEN := Color(1.0, 0.96, 0.34, 1.0)
const COL_ORBITAL := Color(0.36, 0.96, 1.0, 1.0)
const COL_REACTION := Color(0.92, 0.54, 1.0, 1.0)

var _labels: Array[Label] = []
var _active: PackedByteArray = PackedByteArray()
var _world_pos: PackedVector3Array = PackedVector3Array()
var _age: PackedFloat32Array = PackedFloat32Array()
var _duration: PackedFloat32Array = PackedFloat32Array()
var _amount: PackedFloat64Array = PackedFloat64Array()
var _extra_count: PackedInt32Array = PackedInt32Array()
var _kind: PackedInt32Array = PackedInt32Array() # 0=scrap, 1=crit, 2=collapse, 3=reaction, 4=golden, 5=orbital, 6..9=currencies
var _last_agg_time: PackedFloat64Array = PackedFloat64Array()
var _clock: float = 0.0
var _cursor: int = 0
var _density: int = 2 # 0=Off, 1=Compact (big/core/currency/contract only), 2=Full


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_active.resize(POOL_SIZE)
	_active.fill(0)
	_world_pos.resize(POOL_SIZE)
	_age.resize(POOL_SIZE)
	_duration.resize(POOL_SIZE)
	_amount.resize(POOL_SIZE)
	_extra_count.resize(POOL_SIZE)
	_extra_count.fill(0)
	_kind.resize(POOL_SIZE)
	_last_agg_time.resize(POOL_SIZE)

	_labels.clear()
	for _i: int in range(POOL_SIZE):
		var lbl := Label.new()
		lbl.visible = false
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 18)
		lbl.add_theme_constant_override("outline_size", 4)
		lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.07, 0.92))
		add_child(lbl)
		_labels.append(lbl)


func set_density(density: int) -> void:
	_density = clampi(density, 0, 2)
	if _density == 0:
		clear_all()


func get_density() -> int:
	return _density


func spawn_scrap(pos: Vector3, amount: float, is_crit: bool = false) -> void:
	if _density == 0 or amount <= 0.0 or _labels.is_empty():
		return
	if _density == 1 and not is_crit:
		return
	var target_kind: int = 1 if is_crit else 0

	# Aggregate micro-hits within 80ms and 1.5 world units
	for i: int in range(POOL_SIZE):
		if _active[i] == 1 and _kind[i] == target_kind:
			if (_clock - _last_agg_time[i]) <= AGG_WINDOW_SEC:
				if _world_pos[i].distance_squared_to(pos) <= AGG_DIST_SQ:
					_amount[i] += amount
					_age[i] = minf(_age[i], 0.06)
					_last_agg_time[i] = _clock
					var lbl: Label = _labels[i]
					lbl.text = ("CRIT +%s!" % BigNumScript.fmt(_amount[i])) if is_crit else ("+%s" % BigNumScript.fmt(_amount[i]))
					return

	var slot: int = _alloc_slot()
	_active[slot] = 1
	_world_pos[slot] = pos + Vector3(0.0, 0.5, 0.0)
	_age[slot] = 0.0
	_duration[slot] = 1.05 if is_crit else 0.82
	_amount[slot] = amount
	_kind[slot] = target_kind
	_last_agg_time[slot] = _clock

	var out_lbl: Label = _labels[slot]
	out_lbl.text = ("CRIT +%s!" % BigNumScript.fmt(amount)) if is_crit else ("+%s" % BigNumScript.fmt(amount))
	out_lbl.add_theme_font_size_override("font_size", 22 if is_crit else 17)
	out_lbl.add_theme_color_override("font_color", COL_CRIT if is_crit else COL_SCRAP)
	out_lbl.modulate.a = 1.0
	out_lbl.visible = true


func spawn_collapse(pos: Vector3, scrap_amount: float, voxel_count: int) -> void:
	if _density == 0 or _labels.is_empty():
		return
	for i: int in range(POOL_SIZE):
		if _active[i] == 1 and _kind[i] == 2:
			if (_clock - _last_agg_time[i]) <= AGG_WINDOW_SEC and _world_pos[i].distance_squared_to(pos) <= AGG_DIST_SQ:
				_amount[i] += maxf(0.0, scrap_amount)
				_extra_count[i] += maxi(0, voxel_count)
				_age[i] = minf(_age[i], 0.12)
				_last_agg_time[i] = _clock
				_labels[i].text = ("COLLAPSE +%s!" % BigNumScript.fmt(_amount[i])) if _amount[i] > 0.0 else ("COLLAPSE %d VOX!" % _extra_count[i])
				return

	var slot: int = _alloc_slot()
	_active[slot] = 1
	_world_pos[slot] = pos + Vector3(0.0, 0.85, 0.0)
	_age[slot] = 0.0
	_duration[slot] = 1.25
	_amount[slot] = maxf(0.0, scrap_amount)
	_extra_count[slot] = maxi(0, voxel_count)
	_kind[slot] = 2
	_last_agg_time[slot] = _clock

	var lbl: Label = _labels[slot]
	lbl.text = ("COLLAPSE +%s!" % BigNumScript.fmt(_amount[slot])) if _amount[slot] > 0.0 else ("COLLAPSE %d VOX!" % _extra_count[slot])
	lbl.add_theme_font_size_override("font_size", 23)
	lbl.add_theme_color_override("font_color", COL_COLLAPSE)
	lbl.modulate.a = 1.0
	lbl.visible = true


func spawn_currency(pos: Vector3, currency_id: String, amount: float) -> void:
	if _density == 0 or amount <= 0.0 or _labels.is_empty():
		return
	match currency_id:
		"scrap":
			spawn_scrap(pos, amount, false)
		"shards":
			spawn_tagged(pos + Vector3(0.0, 0.35, 0.0), "+%s SHARD%s!" % [BigNumScript.fmt(amount), "S" if amount >= 2.0 else ""], COL_SHARDS, 23, 1.35, 6)
		"essence":
			spawn_tagged(pos + Vector3(0.0, 0.45, 0.0), "+%s ESSENCE!" % BigNumScript.fmt(amount), COL_ESSENCE, 22, 1.25, 7)
		"permits":
			spawn_tagged(pos + Vector3(0.0, 0.55, 0.0), "+%s PERMIT%s!" % [BigNumScript.fmt(amount), "S" if amount >= 2.0 else ""], COL_PERMITS, 26, 1.50, 8)
		"relics":
			spawn_tagged(pos + Vector3(0.0, 0.60, 0.0), "+%s RELIC%s!" % [BigNumScript.fmt(amount), "S" if amount >= 2.0 else ""], COL_RELICS, 27, 1.60, 9)
		_:
			spawn_scrap(pos, amount, false)


func spawn_tagged(pos: Vector3, text: String, color: Color, font_size: int = 24, duration: float = 1.25, kind_id: int = 2) -> void:
	if _density == 0 or _labels.is_empty():
		return
	var slot: int = _alloc_slot()
	_active[slot] = 1
	_world_pos[slot] = pos + Vector3(0.0, 0.85, 0.0)
	_age[slot] = 0.0
	_duration[slot] = duration
	_amount[slot] = 0.0
	_kind[slot] = kind_id
	_last_agg_time[slot] = _clock

	var lbl: Label = _labels[slot]
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	lbl.modulate.a = 1.0
	lbl.visible = true


func clear_all() -> void:
	for i: int in range(mini(POOL_SIZE, _active.size())):
		_active[i] = 0
		if i < _labels.size():
			_labels[i].visible = false


func step_and_project(camera: Camera3D, delta: float) -> void:
	_clock += delta
	if _labels.is_empty():
		return
	var has_cam: bool = (camera != null and is_instance_valid(camera))
	for i: int in range(POOL_SIZE):
		if _active[i] == 0:
			continue
		_age[i] += delta
		var dur: float = maxf(0.2, _duration[i])
		var lbl: Label = _labels[i]
		if _age[i] >= dur:
			_active[i] = 0
			lbl.visible = false
			continue

		if not has_cam:
			lbl.visible = false
			continue

		var t: float = _age[i] / dur
		var wp: Vector3 = _world_pos[i] + Vector3(0.0, t * 2.2, 0.0)
		if camera.is_position_behind(wp):
			lbl.visible = false
			continue

		var sp: Vector2 = camera.unproject_position(wp)
		lbl.visible = true
		var pop_s: float = lerpf(1.28, 1.0, minf(1.0, t * 5.0))
		lbl.scale = Vector2(pop_s, pop_s)
		lbl.position = sp - lbl.size * 0.5
		lbl.modulate.a = 1.0 if t < 0.65 else clampf((1.0 - t) / 0.35, 0.0, 1.0)


func get_active_count() -> int:
	var n: int = 0
	for i: int in range(mini(POOL_SIZE, _active.size())):
		if _active[i] == 1:
			n += 1
	return n


func _alloc_slot() -> int:
	var cap: int = MAX_ACTIVE_COMPACT if _density == 1 else MAX_ACTIVE_FULL
	var active_cnt: int = 0
	var oldest_active: int = -1
	var max_age: float = -1.0
	for i: int in range(POOL_SIZE):
		if _active[i] == 1:
			active_cnt += 1
			if _age[i] > max_age:
				max_age = _age[i]
				oldest_active = i
	if active_cnt >= cap and oldest_active >= 0:
		_cursor = (oldest_active + 1) % POOL_SIZE
		return oldest_active
	for i: int in range(POOL_SIZE):
		var idx: int = (_cursor + i) % POOL_SIZE
		if _active[idx] == 0:
			_cursor = (idx + 1) % POOL_SIZE
			return idx
	var fallback: int = maxi(0, oldest_active)
	_cursor = (fallback + 1) % POOL_SIZE
	return fallback
