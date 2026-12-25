class_name ContractCard
extends Control

const Club := preload("res://scripts/ui/clubhouse.gd")

## Non-pausing Demolition Contract HUD Card & Separate Payout Banner.
## Mounted in HudController near the Stage Objective (strictly clear of the center
## aim crosshair, lower landing ring, and right-hand workshop; legible at 1280x800).
## Supports 1-offer and 2-offer choices via mouse click, keyboard (C/V/X), and gamepad (D-Pad).
## Zero per-frame StyleBox or Node allocations.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")
const HudOverlaysScript := preload("res://scripts/ui/hud_overlays.gd")

signal contract_accept_requested(contract_id: String)
signal contract_skip_requested

const COL_BG := Color(0.038, 0.056, 0.112, 0.94)
const COL_BG_ROW := Color(0.058, 0.084, 0.155, 0.94)
const COL_BG_ROW_SEL := Color(0.072, 0.155, 0.215, 0.98)
const COL_BG_DONE := Color(0.045, 0.175, 0.215, 0.96)
const COL_BG_PAYOUT := Color(0.050, 0.165, 0.130, 0.97)
const COL_BG_UNAVAIL := Color(0.075, 0.078, 0.112, 0.90)

const COL_BORDER := Color(0.24, 0.44, 0.68, 0.80)
const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_RED := Color(1.0, 0.34, 0.36, 1.0)
const COL_TEXT := Color(0.96, 0.97, 1.0, 1.0)
const COL_MUTED := Color(0.68, 0.78, 0.90, 1.0)

const CONTRACT_META: Dictionary = {
	"return_to_sender": {
		"title": "Return to Sender",
		"offer_desc": "Parry a turret shot for +10% stage clear Scrap",
		"active_desc": "Parry a turret shot",
		"icon_a": "contract_mine",
		"icon_b": "contract_parry",
	},
	"thermal_shock": {
		"title": "Thermal Shock",
		"offer_desc": "Trigger Fire + Frost reaction (crew qualifies)",
		"active_desc": "Trigger Thermal Shock (crew qualifies)",
		"icon_a": "contract_thermal",
		"icon_b": "",
	},
	"called_shot": {
		"title": "Called Shot",
		"offer_desc": "Direct player hit on marked tower target",
		"active_desc": "Direct hit on marked target",
		"icon_a": "contract_target",
		"icon_b": "",
	},
}

var _card_wrap: MarginContainer
var _card_panel: PanelContainer
var _hdr_row: HBoxContainer
var _hdr_badge: Label
var _hdr_reward: Label
var _compact_pill_lbl: Label

# Offer section (up to 2 pre-allocated offer rows)
var _offer_box: VBoxContainer
var _offer_rows: Array[Dictionary] = []
var _offer_hint_row: HBoxContainer
var _skip_btn: Button

# Active / Completed / Unavailable tracker section
var _active_box: VBoxContainer
var _act_icon_a: TextureRect
var _act_arrow: Label
var _act_icon_b: TextureRect
var _act_title: Label
var _act_desc: Label
var _act_status: Label

# Separate Contract Complete Payout Banner (upper-left Contract slot, clear of Stage Banner & ShopDrawer)
var _payout_wrap: MarginContainer
var _payout_panel: PanelContainer
var _payout_title: Label
var _payout_sub: Label
var _payout_timer: float = 0.0
var _payout_active: bool = false

# Cached styles
var _sb_card_offer: StyleBoxFlat
var _sb_card_active: StyleBoxFlat
var _sb_card_done: StyleBoxFlat
var _sb_card_unavail: StyleBoxFlat
var _sb_row_norm: StyleBoxFlat
var _sb_row_sel: StyleBoxFlat
var _sb_btn_acc: StyleBoxFlat
var _sb_btn_acc_h: StyleBoxFlat
var _sb_btn_skip: StyleBoxFlat
var _sb_btn_skip_h: StyleBoxFlat

# State & dirty-tracking
var _offer_ids: Array[String] = []
var _selected_idx: int = 0
var _last_sig: String = ""
var _last_status: String = "none"
var _unavail_timer: float = 0.0
var _pulse_t: float = 0.0
var _card_has_offer: bool = false
var _combat_collapsed: bool = false
var _user_expanded_offer: bool = false


func _ready() -> void:
	_ensure_built()


func _ensure_built() -> void:
	if _card_wrap != null:
		return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_cached_styles()
	_build_ui()


func _process(delta: float) -> void:
	_pulse_t += delta
	if _unavail_timer > 0.0:
		_unavail_timer = maxf(0.0, _unavail_timer - delta)
		if _card_panel != null and _last_status == "unavailable":
			_card_panel.modulate.a = 1.0 if _unavail_timer > 0.6 else clampf(_unavail_timer / 0.6, 0.0, 1.0)
			if _unavail_timer <= 0.0:
				_card_wrap.visible = false
	if _payout_timer > 0.0:
		_payout_timer = maxf(0.0, _payout_timer - delta)
		if not _payout_active:
			_payout_wrap.visible = true
			_payout_active = true
		_payout_panel.modulate.a = 1.0 if _payout_timer > 0.55 else clampf(_payout_timer / 0.55, 0.0, 1.0)
	elif _payout_active:
		_payout_wrap.visible = false
		_payout_active = false


func has_active_offer() -> bool:
	return _card_has_offer and not _offer_ids.is_empty()


func is_combat_collapsed() -> bool:
	return _combat_collapsed


func get_selected_offer_id() -> String:
	if _offer_ids.is_empty():
		return ""
	return _offer_ids[clampi(_selected_idx, 0, _offer_ids.size() - 1)]


func cycle_offer_selection(dir: int = 1) -> void:
	if _combat_collapsed and _card_has_offer:
		_user_expanded_offer = true
		_last_sig = ""
		_apply_offer_collapse_mode(false)
		return
	if _offer_ids.size() <= 1:
		return
	_selected_idx = posmod(_selected_idx + dir, _offer_ids.size())
	_refresh_offer_selection_visuals()


func show_payout_banner(contract_title: String, bonus_scrap: float) -> void:
	_ensure_built()
	if _payout_wrap == null or bonus_scrap <= 0.0:
		return
	var title_clean: String = contract_title if not contract_title.is_empty() else "Demolition Contract"
	_payout_title.text = "CONTRACT COMPLETE · +%s SCRAP" % BigNumScript.fmt(bonus_scrap)
	_payout_sub.text = "%s  ·  10%% STAGE CLEAR BONUS CREDITED" % title_clean.to_upper()
	_payout_timer = 3.4
	_payout_panel.modulate.a = 1.0
	_payout_wrap.visible = true
	_payout_active = true


func update_from_snapshot(snap: Dictionary, is_live_play: bool, _shop_open: bool = false, in_active_combat: bool = false, suppressed: bool = false) -> void:
	_ensure_built()
	if _card_wrap == null:
		return
	if not is_live_play or snap.is_empty():
		if _last_status != "none":
			_last_status = "none"
			_last_sig = ""
			_card_has_offer = false
			_combat_collapsed = false
			_user_expanded_offer = false
			_offer_ids.clear()
			_card_wrap.visible = false
		return

	var status: String = str(snap.get("status", "none"))
	if status != "offered" or not in_active_combat:
		_user_expanded_offer = false
	var want_collapse: bool = (status == "offered" and in_active_combat and not _user_expanded_offer)
	var cid: String = str(snap.get("active_contract_id", snap.get("contract_id", "")))
	var progress: int = int(snap.get("progress", 0))
	var target: int = maxi(1, int(snap.get("goal", snap.get("target", 1))))
	var offers_raw: Variant = snap.get("offers", [])
	var offers: Array = (offers_raw as Array) if offers_raw is Array else []
	var cs_label: String = str(snap.get("called_shot_label", ""))
	if cs_label.is_empty():
		var cst: Variant = snap.get("called_shot_target", {})
		if cst is Dictionary:
			cs_label = str((cst as Dictionary).get("label", ""))
	var unavail_reason: String = str(snap.get("unavailable_reason", ""))

	# Build lightweight dirty signature (zero allocations outside state transitions)
	var offer_sig: String = ""
	if status == "offered":
		for i: int in range(mini(2, offers.size())):
			var item: Variant = offers[i]
			offer_sig += (str((item as Dictionary).get("id", "")) if item is Dictionary else str(item)) + ","
	var sig: String = "%s|%s|%d/%d|%s|%s|%s|%d|%d" % [status, cid, progress, target, offer_sig, cs_label, unavail_reason, 1 if want_collapse else 0, 1 if suppressed else 0]
	if sig == _last_sig:
		return
	_last_sig = sig
	_last_status = status

	match status:
		"offered":
			_apply_offered_state(offers, cs_label, want_collapse)
		"accepted":
			_apply_active_state(cid, progress, target, cs_label, false)
		"completed_pending_clear":
			_apply_active_state(cid, target, target, cs_label, true)
		"unavailable":
			_apply_unavailable_state(cid, unavail_reason)
		_:
			_card_has_offer = false
			_apply_offer_collapse_mode(false)
			_offer_ids.clear()
			_card_wrap.visible = false
	if suppressed:
		_card_wrap.visible = false


func _apply_offer_collapse_mode(collapsed: bool) -> void:
	_combat_collapsed = collapsed
	if _hdr_row != null:
		_hdr_row.visible = not collapsed
	if _compact_pill_lbl != null:
		_compact_pill_lbl.visible = collapsed
	if _offer_box != null and _card_has_offer:
		_offer_box.visible = not collapsed
	if _card_panel != null:
		_card_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE if collapsed else Control.MOUSE_FILTER_STOP


func _apply_offered_state(offers: Array, cs_label: String, want_collapse: bool = false) -> void:
	_offer_ids.clear()
	for i: int in range(mini(2, offers.size())):
		var item: Variant = offers[i]
		var oid: String = str((item as Dictionary).get("id", "")) if item is Dictionary else str(item)
		if not oid.is_empty():
			_offer_ids.append(oid)

	if _offer_ids.is_empty():
		_card_has_offer = false
		_apply_offer_collapse_mode(false)
		_card_wrap.visible = false
		return

	_card_has_offer = true
	_selected_idx = clampi(_selected_idx, 0, _offer_ids.size() - 1)
	_unavail_timer = 0.0
	_card_panel.modulate.a = 1.0
	_card_panel.add_theme_stylebox_override("panel", _sb_card_offer)
	_hdr_badge.text = "CONTRACT OFFER" if _offer_ids.size() == 1 else "CONTRACT OFFERS (CHOOSE 1)"
	_hdr_badge.add_theme_color_override("font_color", COL_GOLD)
	_hdr_reward.text = "+10% CLEAR SCRAP"
	_hdr_reward.add_theme_color_override("font_color", COL_GREEN)

	_offer_box.visible = not want_collapse
	_active_box.visible = false

	for i: int in range(2):
		var row: Dictionary = _offer_rows[i]
		var panel: PanelContainer = row["panel"]
		if i < _offer_ids.size():
			var oid: String = _offer_ids[i]
			var meta: Dictionary = _get_meta(oid, offers[i] if i < offers.size() else null, cs_label)
			panel.visible = true
			(row["title"] as Label).text = str(meta["title"])
			(row["desc"] as Label).text = str(meta["offer_desc"])
			var icon_a_id: String = str(meta["icon_a"])
			var icon_b_id: String = str(meta["icon_b"])
			(row["icon_a"] as TextureRect).texture = IconFactoryScript.get_icon(icon_a_id)
			var has_pair: bool = not icon_b_id.is_empty()
			(row["arrow"] as Label).visible = has_pair
			(row["icon_b"] as TextureRect).visible = has_pair
			if has_pair:
				(row["icon_b"] as TextureRect).texture = IconFactoryScript.get_icon(icon_b_id)
			var btn: Button = row["btn"]
			btn.text = "ACCEPT [C]" if _offer_ids.size() == 1 else ("ACCEPT" if i != _selected_idx else "ACCEPT [C]")
		else:
			panel.visible = false

	_refresh_offer_selection_visuals()
	_apply_offer_collapse_mode(want_collapse)
	_card_wrap.visible = true


func _refresh_offer_selection_visuals() -> void:
	for i: int in range(mini(2, _offer_ids.size())):
		var row: Dictionary = _offer_rows[i]
		var is_sel: bool = (i == _selected_idx)
		(row["panel"] as PanelContainer).add_theme_stylebox_override("panel", _sb_row_sel if is_sel else _sb_row_norm)
		var btn: Button = row["btn"]
		btn.text = "ACCEPT [C]" if is_sel else "ACCEPT"


func _apply_active_state(cid: String, progress: int, target: int, cs_label: String, completed: bool) -> void:
	_card_has_offer = false
	_apply_offer_collapse_mode(false)
	_offer_ids.clear()
	_unavail_timer = 0.0
	_card_panel.modulate.a = 1.0
	_card_panel.add_theme_stylebox_override("panel", _sb_card_done if completed else _sb_card_active)

	var meta: Dictionary = _get_meta(cid, null, cs_label)
	_hdr_badge.text = "CONTRACT READY" if completed else "ACTIVE CONTRACT"
	_hdr_badge.add_theme_color_override("font_color", COL_CYAN if completed else COL_GOLD)
	_hdr_reward.text = "+10% CLEAR SCRAP"
	_hdr_reward.add_theme_color_override("font_color", COL_CYAN if completed else COL_GREEN)

	_offer_box.visible = false
	_active_box.visible = true

	var icon_a_id: String = str(meta["icon_a"])
	var icon_b_id: String = str(meta["icon_b"])
	_act_icon_a.texture = IconFactoryScript.get_icon(icon_a_id)
	var has_pair: bool = not icon_b_id.is_empty()
	_act_arrow.visible = has_pair
	_act_icon_b.visible = has_pair
	if has_pair:
		_act_icon_b.texture = IconFactoryScript.get_icon(icon_b_id)

	_act_title.text = str(meta["title"])
	_act_title.add_theme_color_override("font_color", COL_CYAN if completed else COL_TEXT)
	if completed:
		_act_desc.text = "Clear the stage to collect"
		_act_desc.add_theme_color_override("font_color", COL_TEXT)
		_act_status.text = "✓"
		_act_status.add_theme_color_override("font_color", COL_CYAN)
	else:
		_act_desc.text = "%s · %d/%d" % [str(meta["active_desc"]), progress, target]
		_act_desc.add_theme_color_override("font_color", COL_MUTED)
		_act_status.text = "%d/%d" % [progress, target]
		_act_status.add_theme_color_override("font_color", COL_GOLD)

	_card_wrap.visible = true


func _apply_unavailable_state(cid: String, reason: String = "") -> void:
	_card_has_offer = false
	_apply_offer_collapse_mode(false)
	_offer_ids.clear()
	_unavail_timer = 2.8
	_card_panel.modulate.a = 1.0
	_card_panel.add_theme_stylebox_override("panel", _sb_card_unavail)

	var meta: Dictionary = _get_meta(cid, null, "")
	_hdr_badge.text = "CONTRACT UNAVAILABLE"
	_hdr_badge.add_theme_color_override("font_color", COL_MUTED)
	_hdr_reward.text = "NO PENALTY"
	_hdr_reward.add_theme_color_override("font_color", COL_MUTED)

	_offer_box.visible = false
	_active_box.visible = true
	_act_icon_a.texture = IconFactoryScript.get_icon(str(meta["icon_a"]))
	_act_arrow.visible = false
	_act_icon_b.visible = false
	_act_title.text = str(meta["title"])
	_act_title.add_theme_color_override("font_color", COL_MUTED)
	_act_desc.text = ("%s · Normal stage rewards" % reason) if not reason.is_empty() else "Target gone · Normal stage rewards"
	_act_desc.add_theme_color_override("font_color", COL_MUTED)
	_act_status.text = "--"
	_act_status.add_theme_color_override("font_color", COL_MUTED)
	_card_wrap.visible = true


func _get_meta(cid: String, raw_offer: Variant, cs_label: String) -> Dictionary:
	var base: Dictionary = (CONTRACT_META.get(cid, {
		"title": "Demolition Contract",
		"offer_desc": "Complete objective for +10% stage clear Scrap",
		"active_desc": "Complete contract objective",
		"icon_a": "contract_target",
		"icon_b": "",
	}) as Dictionary).duplicate()
	if raw_offer is Dictionary:
		var d: Dictionary = raw_offer as Dictionary
		if d.has("title") and not str(d["title"]).is_empty():
			base["title"] = str(d["title"])
		if d.has("offer_desc") and not str(d["offer_desc"]).is_empty():
			base["offer_desc"] = str(d["offer_desc"])
		elif d.has("desc") and not str(d["desc"]).is_empty():
			base["offer_desc"] = str(d["desc"])
		if d.has("active_desc") and not str(d["active_desc"]).is_empty():
			base["active_desc"] = str(d["active_desc"])
	if cid == "called_shot" and not cs_label.is_empty():
		base["offer_desc"] = "Direct player hit: %s" % cs_label
		base["active_desc"] = "Direct hit: %s" % cs_label
	return base


func _on_offer_btn_pressed(idx: int) -> void:
	if idx >= 0 and idx < _offer_ids.size():
		contract_accept_requested.emit(_offer_ids[idx])


func _build_cached_styles() -> void:
	var ms := HudOverlaysScript.make_style
	_sb_card_offer = ms.call(COL_BG, COL_GOLD, 10, 2, 10, 8, 5)
	_sb_card_active = ms.call(COL_BG, COL_CYAN, 10, 2, 10, 8, 4)
	_sb_card_done = ms.call(COL_BG_DONE, COL_CYAN, 10, 2, 10, 8, 6)
	_sb_card_unavail = ms.call(COL_BG_UNAVAIL, Color(0.32, 0.38, 0.50, 0.65), 10, 1, 10, 8, 2)
	_sb_row_norm = ms.call(COL_BG_ROW, COL_BORDER, 7, 1, 8, 5, 0)
	_sb_row_sel = ms.call(COL_BG_ROW_SEL, COL_CYAN, 7, 2, 8, 5, 0)
	_sb_btn_acc = ms.call(Color(0.06, 0.28, 0.22, 0.96), COL_CYAN, 6, 1, 8, 3, 0)
	_sb_btn_acc_h = ms.call(Color(0.10, 0.42, 0.34, 1.0), Color.WHITE, 6, 1, 8, 3, 0)
	_sb_btn_skip = ms.call(Color(0.10, 0.12, 0.19, 0.92), Color(0.36, 0.44, 0.58, 0.72), 6, 1, 8, 3, 0)
	_sb_btn_skip_h = ms.call(Color(0.18, 0.20, 0.30, 0.96), COL_TEXT, 6, 1, 8, 3, 0)


func _build_ui() -> void:
	# Positioned bottom-left above CommandDeckBar (1280x800 safe: x=14..352, y=544..746),
	# strictly clear of top HUD, center crosshair, OnboardingGuide, CommandDeckBar & 420px Dugout sidebar.
	_card_wrap = MarginContainer.new()
	_card_wrap.name = "ContractCardWrap"
	_card_wrap.anchor_left = 0.0
	_card_wrap.anchor_right = 0.0
	_card_wrap.anchor_top = 1.0
	_card_wrap.anchor_bottom = 1.0
	_card_wrap.offset_left = 14
	_card_wrap.offset_top = -256
	_card_wrap.offset_right = 352
	_card_wrap.offset_bottom = -54
	_card_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_wrap.visible = false
	add_child(_card_wrap)

	_card_panel = PanelContainer.new()
	_card_panel.custom_minimum_size = Vector2(332, 0)
	_card_panel.size_flags_vertical = Control.SIZE_SHRINK_END
	_card_panel.add_theme_stylebox_override("panel", _sb_card_offer)
	_card_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_card_wrap.add_child(_card_panel)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 6)
	root_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_panel.add_child(root_v)

	# Header strip
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_v.add_child(hdr)
	_hdr_row = hdr
	_hdr_badge = HudOverlaysScript.make_label("CONTRACT OFFER", 11, COL_GOLD)
	hdr.add_child(_hdr_badge)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_child(sp)
	_hdr_reward = HudOverlaysScript.make_label("+10% CLEAR SCRAP", 11, COL_GREEN)
	hdr.add_child(_hdr_reward)

	# Slim 1-line active-combat pill (shown instead of tall offer rows when balls are flying)
	_compact_pill_lbl = HudOverlaysScript.make_label("CONTRACT OFFER · [C] ACCEPT · [X] VIEW · [V] SKIP", 10, COL_GOLD)
	_compact_pill_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compact_pill_lbl.visible = false
	root_v.add_child(_compact_pill_lbl)

	_build_offer_rows(root_v)
	_build_active_tracker(root_v)
	_build_payout_banner()


func _build_offer_rows(root_v: VBoxContainer) -> void:
	_offer_box = VBoxContainer.new()
	_offer_box.add_theme_constant_override("separation", 5)
	_offer_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_v.add_child(_offer_box)

	_offer_rows.clear()
	for i: int in range(2):
		var rp := PanelContainer.new()
		rp.add_theme_stylebox_override("panel", _sb_row_norm)
		rp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_offer_box.add_child(rp)

		var rh := HBoxContainer.new()
		rh.add_theme_constant_override("separation", 6)
		rh.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rp.add_child(rh)

		var icon_a := HudOverlaysScript.make_icon("contract_mine", 24)
		rh.add_child(icon_a)
		var arrow := HudOverlaysScript.make_label("→", 13, COL_CYAN)
		arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rh.add_child(arrow)
		var icon_b := HudOverlaysScript.make_icon("contract_parry", 24)
		rh.add_child(icon_b)

		var txt_v := VBoxContainer.new()
		txt_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		txt_v.add_theme_constant_override("separation", 1)
		txt_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rh.add_child(txt_v)

		var t_lbl := HudOverlaysScript.make_label("Return to Sender", 13, COL_TEXT)
		t_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		txt_v.add_child(t_lbl)
		var d_lbl := HudOverlaysScript.make_label("Parry a turret shot", 11, COL_MUTED)
		d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		txt_v.add_child(d_lbl)

		var acc_btn := Button.new()
		acc_btn.text = "ACCEPT [C]"
		acc_btn.focus_mode = Control.FOCUS_NONE
		acc_btn.custom_minimum_size = Vector2(78, 28)
		acc_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		acc_btn.add_theme_font_size_override("font_size", 10)
		acc_btn.add_theme_color_override("font_color", Color.WHITE)
		acc_btn.add_theme_stylebox_override("normal", _sb_btn_acc)
		acc_btn.add_theme_stylebox_override("hover", _sb_btn_acc_h)
		var row_idx: int = i
		acc_btn.pressed.connect(func() -> void: _on_offer_btn_pressed(row_idx))
		Club.dress(acc_btn, false, true)
		rh.add_child(acc_btn)

		_offer_rows.append({
			"panel": rp,
			"icon_a": icon_a,
			"arrow": arrow,
			"icon_b": icon_b,
			"title": t_lbl,
			"desc": d_lbl,
			"btn": acc_btn,
		})

	_offer_hint_row = HBoxContainer.new()
	_offer_hint_row.add_theme_constant_override("separation", 6)
	_offer_hint_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_offer_box.add_child(_offer_hint_row)

	var hint_lbl := HudOverlaysScript.make_label("[C/D-Up] Accept · [X/D-LR] Pick · [V/D-Dn] Skip", 10, COL_MUTED)
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_offer_hint_row.add_child(hint_lbl)

	_skip_btn = Button.new()
	_skip_btn.text = "SKIP [V]"
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.custom_minimum_size = Vector2(62, 22)
	_skip_btn.add_theme_font_size_override("font_size", 10)
	_skip_btn.add_theme_color_override("font_color", COL_MUTED)
	_skip_btn.add_theme_stylebox_override("normal", _sb_btn_skip)
	_skip_btn.add_theme_stylebox_override("hover", _sb_btn_skip_h)
	_skip_btn.pressed.connect(func() -> void: contract_skip_requested.emit())
	Club.dress(_skip_btn, false, true)
	_offer_hint_row.add_child(_skip_btn)


func _build_active_tracker(root_v: VBoxContainer) -> void:
	_active_box = VBoxContainer.new()
	_active_box.add_theme_constant_override("separation", 4)
	_active_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_active_box.visible = false
	root_v.add_child(_active_box)

	var ah := HBoxContainer.new()
	ah.add_theme_constant_override("separation", 7)
	ah.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_active_box.add_child(ah)

	_act_icon_a = HudOverlaysScript.make_icon("contract_mine", 26)
	ah.add_child(_act_icon_a)
	_act_arrow = HudOverlaysScript.make_label("→", 14, COL_CYAN)
	_act_arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_act_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ah.add_child(_act_arrow)
	_act_icon_b = HudOverlaysScript.make_icon("contract_parry", 26)
	ah.add_child(_act_icon_b)

	var av := VBoxContainer.new()
	av.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	av.add_theme_constant_override("separation", 1)
	av.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ah.add_child(av)
	_act_title = HudOverlaysScript.make_label("Return to Sender", 13, COL_TEXT)
	_act_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	av.add_child(_act_title)
	_act_desc = HudOverlaysScript.make_label("Parry a turret shot · 0/1", 11, COL_MUTED)
	_act_desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	av.add_child(_act_desc)

	_act_status = HudOverlaysScript.make_label("0/1", 18, COL_GOLD)
	_act_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_act_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ah.add_child(_act_status)


func _build_payout_banner() -> void:
	_payout_wrap = MarginContainer.new()
	_payout_wrap.name = "ContractPayoutWrap"
	_payout_wrap.anchor_left = 0.0
	_payout_wrap.anchor_right = 0.0
	_payout_wrap.anchor_top = 1.0
	_payout_wrap.anchor_bottom = 1.0
	_payout_wrap.offset_left = 14
	_payout_wrap.offset_top = -132
	_payout_wrap.offset_right = 418
	_payout_wrap.offset_bottom = -58
	_payout_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_payout_wrap.visible = false
	add_child(_payout_wrap)

	_payout_panel = PanelContainer.new()
	_payout_panel.custom_minimum_size = Vector2(332, 0)
	_payout_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_payout_panel.add_theme_stylebox_override("panel", HudOverlaysScript.make_style(COL_BG_PAYOUT, COL_CYAN, 10, 2, 14, 7, 6))
	_payout_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_payout_wrap.add_child(_payout_panel)

	var ph := HBoxContainer.new()
	ph.add_theme_constant_override("separation", 8)
	ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_payout_panel.add_child(ph)
	ph.add_child(HudOverlaysScript.make_icon("contract_parry", 24))
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 1)
	pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ph.add_child(pv)
	_payout_title = HudOverlaysScript.make_label("CONTRACT COMPLETE · +0 SCRAP", 15, COL_CYAN)
	pv.add_child(_payout_title)
	_payout_sub = HudOverlaysScript.make_label("RETURN TO SENDER  ·  10% STAGE CLEAR BONUS CREDITED", 10, COL_GOLD)
	pv.add_child(_payout_sub)
