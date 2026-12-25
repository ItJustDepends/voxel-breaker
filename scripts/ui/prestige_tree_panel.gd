class_name PrestigeTreePanel
extends CanvasLayer

## Non-pausing Milestone 7 3-Branch Prestige Skill Tree & Programmable Foreman overlay (F8).
## Sub-tab 0: 3-column Demolition / Automation / Elemental Permit skill tree + 100% Free Respec.
## Sub-tab 1: Programmable Auto-Foreman rules console. Crisp at 1280x800; every fn <= 150 lines.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const PrestigeTreeScript := preload("res://scripts/incremental/prestige_tree.gd")
const AutoForemanScript := preload("res://scripts/incremental/auto_foreman.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")
const Club := preload("res://scripts/ui/clubhouse.gd")

signal prestige_node_buy_requested(node_id: String)
signal prestige_respec_requested
signal foreman_config_changed(cfg: Dictionary)
signal foreman_queue_removed(idx: int)
signal foreman_queue_cleared
signal closed

const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_MUTED := Color(0.65, 0.75, 0.88, 1.0)
const COL_LOCKED := Color(0.45, 0.52, 0.64, 0.9)

const BRANCH_META: Dictionary = {
	"demolition": {"title": "DEMOLITION", "color": Color(1.0, 0.48, 0.16, 1.0)},
	"automation": {"title": "AUTOMATION", "color": Color(0.28, 0.95, 0.56, 1.0)},
	"elemental": {"title": "ELEMENTAL", "color": Color(0.22, 0.92, 1.0, 1.0)},
}
const REFINERY_THRESHOLDS: PackedFloat64Array = [100000.0, 500000.0, 2500000.0, 10000000.0, 100000000.0]

var _open: bool = false
var _active_subtab: int = 0
var _last_econ: EconomyStateScript = null
var _refresh_accum: float = 0.0
var _syncing_foreman: bool = false

var _root: Control
var _panel: PanelContainer
var _permits_lbl: Label
var _respec_btn: Button
var _subtab_btns: Array[Button] = []
var _tree_page: Control
var _foreman_page: Control
var _node_cards: Dictionary = {} # node_id -> Dictionary

# Foreman console controls
var _fm_lock_banner: PanelContainer
var _fm_enable_chk: CheckButton
var _fm_prio_opt: OptionButton
var _fm_res_slider: HSlider
var _fm_res_pct_lbl: Label
var _fm_ms_chk: CheckButton
var _fm_crew_opt: OptionButton
var _fm_adv_chk: CheckButton
var _fm_ref_chk: CheckButton
var _fm_ref_thresh_opt: OptionButton
var _fm_status_lbl: Label
var _fm_queue_hdr_lbl: Label
var _fm_queue_box: GridContainer
var _fm_queue_clear_btn: Button
var _last_queue_sig: String = "__init__"

var _sb_card_locked: StyleBoxFlat
var _sb_card_avail: StyleBoxFlat
var _sb_card_max: StyleBoxFlat
var _sb_tab_on: StyleBoxFlat
var _sb_tab_off: StyleBoxFlat
var _sb_btn_buy: StyleBoxFlat
var _sb_btn_max: StyleBoxFlat
var _sb_btn_locked: StyleBoxFlat


func _ready() -> void:
	layer = 18
	_build_styles()
	_build_ui()
	_root.visible = false


func _process(delta: float) -> void:
	if not _open or _last_econ == null:
		return
	_refresh_accum += delta
	if _refresh_accum >= 0.25:
		_refresh_accum = 0.0
		refresh(_last_econ)


func is_open() -> bool:
	return _open


func toggle(econ: EconomyStateScript = null) -> void:
	if _open:
		close_panel()
	else:
		open_panel(econ)


func open_panel(econ: EconomyStateScript = null, tab_idx: int = -1) -> void:
	_open = true
	if econ != null:
		_last_econ = econ
	if tab_idx >= 0 and tab_idx <= 1:
		select_subtab(tab_idx)
	if _root != null:
		_root.visible = true
	_refresh_accum = 0.0
	if _last_econ != null:
		refresh(_last_econ)


func close_panel() -> void:
	if not _open:
		return
	_open = false
	if _root != null:
		_root.visible = false
	closed.emit()


func select_subtab(idx: int) -> void:
	_active_subtab = clampi(idx, 0, 1)
	if _tree_page != null:
		_tree_page.visible = (_active_subtab == 0)
	if _foreman_page != null:
		_foreman_page.visible = (_active_subtab == 1)
	for i: int in range(_subtab_btns.size()):
		var on: bool = (i == _active_subtab)
		_subtab_btns[i].add_theme_stylebox_override("normal", _sb_tab_on if on else _sb_tab_off)
		_subtab_btns[i].add_theme_color_override("font_color", Club.GOLD if on else Club.MUTED)
	if _last_econ != null:
		refresh(_last_econ)


func refresh(econ: EconomyStateScript) -> void:
	if econ == null or _panel == null:
		return
	_last_econ = econ
	var invested: int = 0
	for nd: Dictionary in PrestigeTreeScript.get_all_nodes():
		var nid: String = str(nd.get("id", ""))
		invested += PrestigeTreeScript.get_total_invested_cost(nid, econ.get_prestige_rank(nid))
	_permits_lbl.text = "PERMITS: %d AVAILABLE  ·  %d INVESTED  ·  %d LIFETIME" % [
		econ.demolition_permits,
		invested,
		econ.total_permits_earned,
	]
	_respec_btn.disabled = (invested <= 0)
	_respec_btn.text = "FREE RESPEC (+%d PRM)" % invested if invested > 0 else "FREE RESPEC"

	for nd: Dictionary in PrestigeTreeScript.get_all_nodes():
		var nid: String = str(nd.get("id", ""))
		if _node_cards.has(nid):
			_refresh_node_card(econ, nd, _node_cards[nid] as Dictionary)
	_refresh_foreman_controls(econ)


func _refresh_node_card(econ: EconomyStateScript, nd: Dictionary, ref: Dictionary) -> void:
	var nid: String = str(nd.get("id", ""))
	var rk: int = econ.get_prestige_rank(nid)
	var max_rk: int = int(nd.get("max_rank", 1))
	var parent_id: String = str(nd.get("parent_id", ""))
	var parent_ok: bool = parent_id.is_empty() or econ.get_prestige_rank(parent_id) > 0
	var maxed: bool = (rk >= max_rk)
	var can_buy: bool = econ.can_buy_prestige_node(nid)
	var cost: int = PrestigeTreeScript.get_node_cost(nid, rk)

	var card: PanelContainer = ref["panel"]
	var rk_lbl: Label = ref["rk_lbl"]
	var btn: Button = ref["btn"]
	rk_lbl.text = "RK %d/%d" % [rk, max_rk]

	if maxed:
		card.add_theme_stylebox_override("panel", _sb_card_max)
		rk_lbl.add_theme_color_override("font_color", COL_GOLD)
		btn.text = "MAXED"
		btn.disabled = true
		btn.add_theme_stylebox_override("normal", _sb_btn_max)
		btn.add_theme_stylebox_override("disabled", _sb_btn_max)
	elif not parent_ok:
		var pname: String = str(PrestigeTreeScript.get_node(parent_id).get("name", parent_id))
		card.add_theme_stylebox_override("panel", _sb_card_locked)
		rk_lbl.add_theme_color_override("font_color", COL_MUTED)
		btn.text = "REQUIRES %s" % pname.to_upper()
		btn.disabled = true
		btn.add_theme_stylebox_override("normal", _sb_btn_locked)
		btn.add_theme_stylebox_override("disabled", _sb_btn_locked)
	elif can_buy:
		card.add_theme_stylebox_override("panel", _sb_card_avail)
		rk_lbl.add_theme_color_override("font_color", COL_GREEN)
		btn.text = "UPGRADE · %d PRM" % cost
		btn.disabled = false
		btn.add_theme_stylebox_override("normal", _sb_btn_buy)
	else:
		card.add_theme_stylebox_override("panel", _sb_card_locked)
		rk_lbl.add_theme_color_override("font_color", COL_CYAN if rk > 0 else COL_MUTED)
		btn.text = "NEED %d PRM" % cost
		btn.disabled = true
		btn.add_theme_stylebox_override("normal", _sb_btn_locked)
		btn.add_theme_stylebox_override("disabled", _sb_btn_locked)


func _refresh_foreman_controls(econ: EconomyStateScript) -> void:
	var unlocked: bool = (econ.total_ascensions >= 1 or econ.get_prestige_rank("pt_auto_foreman") > 0)
	var ref_unlocked: bool = (econ.get_prestige_rank("pt_auto_refinery") > 0)
	_fm_lock_banner.visible = not unlocked
	var cfg: Dictionary = AutoForemanScript.sanitize_config(econ.foreman_config)
	_syncing_foreman = true
	_fm_enable_chk.disabled = not unlocked
	_fm_enable_chk.button_pressed = bool(cfg["enabled"])
	_fm_prio_opt.disabled = not unlocked
	_fm_prio_opt.selected = maxi(0, AutoForemanScript.VALID_PRIORITIES.find(str(cfg["priority"])))
	_fm_res_slider.editable = unlocked
	var res_pct: float = float(cfg["min_reserve_pct"])
	_fm_res_slider.value = res_pct
	_fm_res_pct_lbl.text = "%d%%" % int(round(res_pct * 100.0))
	_fm_ms_chk.disabled = not unlocked
	_fm_ms_chk.button_pressed = bool(cfg["buy_milestones_only"])
	_fm_crew_opt.disabled = not unlocked
	_fm_crew_opt.selected = maxi(0, AutoForemanScript.VALID_CREW_PREFS.find(str(cfg["preferred_crew"])))
	_fm_adv_chk.disabled = not unlocked
	_fm_adv_chk.button_pressed = bool(cfg["auto_stage_advance"])
	_fm_ref_chk.disabled = not (unlocked and ref_unlocked)
	_fm_ref_chk.button_pressed = bool(cfg["auto_refinery_enabled"]) and ref_unlocked
	_fm_ref_thresh_opt.disabled = not (unlocked and ref_unlocked)
	var cur_th: float = float(cfg["refinery_scrap_threshold"])
	var best_idx: int = 1
	for i: int in range(REFINERY_THRESHOLDS.size()):
		if absf(REFINERY_THRESHOLDS[i] - cur_th) < 1.0:
			best_idx = i
			break
	_fm_ref_thresh_opt.selected = best_idx
	_fm_status_lbl.text = (
		"STATUS: ACTIVE (1 Hz Auto-Buyer · Daily Challenge Excluded)"
		if (unlocked and bool(cfg["enabled"]))
		else ("STATUS: STANDBY — Toggle Enable to automate purchases" if unlocked else "STATUS: LOCKED — Ascend 1x or unlock Auto-Foreman")
	)
	_fm_status_lbl.add_theme_color_override("font_color", COL_GREEN if (unlocked and bool(cfg["enabled"])) else COL_MUTED)
	_refresh_foreman_queue(cfg.get("purchase_queue", []))
	_syncing_foreman = false


func _refresh_foreman_queue(queue_v: Variant) -> void:
	if _fm_queue_hdr_lbl == null or _fm_queue_box == null:
		return
	var q: Array = queue_v as Array if queue_v is Array else []
	var sig: String = "|".join(PackedStringArray(q.map(func(x: Variant) -> String: return str(x))))
	_fm_queue_hdr_lbl.text = "PURCHASE QUEUE (%d / 8)  ·  Foreman holds Scrap for head target" % q.size()
	if _fm_queue_clear_btn != null:
		_fm_queue_clear_btn.disabled = q.is_empty()
	if sig == _last_queue_sig:
		return
	_last_queue_sig = sig
	for ch: Node in _fm_queue_box.get_children():
		ch.queue_free()
	if q.is_empty():
		_fm_queue_box.add_child(Club.label("Queue empty — click [+Q] on any Shop card to prioritize it.", 11, COL_MUTED))
		return
	for i: int in range(mini(q.size(), 8)):
		var uid: String = str(q[i])
		var entry: Dictionary = EconomyCatalogScript.get_entry(uid)
		var nm: String = str(entry.get("name", uid))
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 6)
		var lbl := Club.label("%d. %s" % [i + 1, nm], 12, COL_GOLD if i == 0 else Club.PAPER)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var rm := Club.button("×", Vector2(28, 22), 11)
		rm.focus_mode = Control.FOCUS_NONE
		var idx_copy: int = i
		rm.pressed.connect(func() -> void: foreman_queue_removed.emit(idx_copy))
		row.add_child(rm)
		_fm_queue_box.add_child(row)


func _emit_foreman_config() -> void:
	if _syncing_foreman:
		return
	var prio_idx: int = clampi(_fm_prio_opt.selected, 0, AutoForemanScript.VALID_PRIORITIES.size() - 1)
	var crew_idx: int = clampi(_fm_crew_opt.selected, 0, AutoForemanScript.VALID_CREW_PREFS.size() - 1)
	var th_idx: int = clampi(_fm_ref_thresh_opt.selected, 0, REFINERY_THRESHOLDS.size() - 1)
	var cfg: Dictionary = {
		"enabled": _fm_enable_chk.button_pressed,
		"priority": AutoForemanScript.VALID_PRIORITIES[prio_idx],
		"min_reserve_pct": _fm_res_slider.value,
		"buy_milestones_only": _fm_ms_chk.button_pressed,
		"preferred_crew": AutoForemanScript.VALID_CREW_PREFS[crew_idx],
		"auto_stage_advance": _fm_adv_chk.button_pressed,
		"auto_refinery_enabled": _fm_ref_chk.button_pressed,
		"refinery_scrap_threshold": REFINERY_THRESHOLDS[th_idx],
	}
	foreman_config_changed.emit(cfg)


func _build_styles() -> void:
	_sb_card_locked = Club.box(Color(0.06, 0.08, 0.14, 0.92), Color(0.22, 0.28, 0.40, 0.7), 9, 6, 1)
	_sb_card_avail = Club.box(Color(0.05, 0.17, 0.12, 0.96), COL_GREEN, 9, 6, 2)
	_sb_card_max = Club.box(Color(0.18, 0.13, 0.04, 0.98), COL_GOLD, 9, 6, 2)
	_sb_tab_on = Club.box(Club.PANEL, Club.GOLD, 12, 6, 2)
	_sb_tab_off = Club.box(Club.NAVY, Club.LINE, 12, 6, 1)
	_sb_btn_buy = Club.box(Color(0.08, 0.34, 0.18, 0.98), COL_GREEN, 6, 4, 2)
	_sb_btn_max = Club.box(Color(0.32, 0.22, 0.04, 0.98), COL_GOLD, 6, 4, 2)
	_sb_btn_locked = Club.box(Color(0.10, 0.12, 0.18, 0.90), COL_LOCKED, 6, 4, 1)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "PrestigeTreePanelRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(1060, 0)
	_panel.add_theme_stylebox_override("panel", Club.box(Club.NAVY, Club.GOLD, 16, 12, 2))
	center.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_panel.add_child(v)

	_build_header(v)
	_build_tree_page(v)
	_build_foreman_page(v)
	select_subtab(0)


func _build_header(parent: VBoxContainer) -> void:
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	parent.add_child(hdr)
	var icon := TextureRect.new()
	icon.texture = IconFactoryScript.get_icon("permit")
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(26, 26)
	hdr.add_child(icon)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_theme_constant_override("separation", 1)
	hdr.add_child(tv)
	tv.add_child(Club.label("PRESTIGE SKILL TREE  &  PROGRAMMABLE FOREMAN", 18, Club.GOLD))
	_permits_lbl = Club.label("PERMITS: 0 AVAILABLE", 12, COL_CYAN)
	tv.add_child(_permits_lbl)
	_respec_btn = Club.button("FREE RESPEC", Vector2(174, 34), 12)
	_respec_btn.focus_mode = Control.FOCUS_NONE
	_respec_btn.pressed.connect(func() -> void: prestige_respec_requested.emit())
	hdr.add_child(_respec_btn)
	var close_btn := Club.button("Close [F8]", Vector2(106, 34), 13)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(close_panel)
	hdr.add_child(close_btn)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 10)
	parent.add_child(tab_row)
	_subtab_btns.clear()
	for i: int in range(2):
		var tb := Club.button("PRESTIGE TREE (12 NODES)" if i == 0 else "PROGRAMMABLE FOREMAN", Vector2(0, 34), 13)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.focus_mode = Control.FOCUS_NONE
		tb.pressed.connect(select_subtab.bind(i))
		tab_row.add_child(tb)
		_subtab_btns.append(tb)


func _build_tree_page(parent: VBoxContainer) -> void:
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 10)
	parent.add_child(cols)
	_tree_page = cols
	_node_cards.clear()

	for b: String in PrestigeTreeScript.BRANCHES:
		var bcol := VBoxContainer.new()
		bcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bcol.add_theme_constant_override("separation", 6)
		cols.add_child(bcol)
		var bmeta: Dictionary = BRANCH_META.get(b, {"title": b.to_upper(), "color": COL_GOLD})
		var bh := Club.label(str(bmeta["title"]) + " BRANCH", 13, bmeta["color"] as Color)
		bh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bcol.add_child(bh)
		var b_nodes: Array[Dictionary] = PrestigeTreeScript.get_branch_nodes(b)
		b_nodes.sort_custom(func(a: Dictionary, b_d: Dictionary) -> bool: return int(a.get("tier", 0)) < int(b_d.get("tier", 0)))
		for nd: Dictionary in b_nodes:
			bcol.add_child(_build_node_card(nd))


func _build_node_card(nd: Dictionary) -> PanelContainer:
	var nid: String = str(nd.get("id", ""))
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(318, 108)
	card.add_theme_stylebox_override("panel", _sb_card_locked)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	card.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	v.add_child(top)
	var nl := Club.label(str(nd.get("name", nid)), 13, Club.PAPER)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nl)
	var rkl := Club.label("RK 0/%d" % int(nd.get("max_rank", 1)), 12, COL_MUTED)
	top.add_child(rkl)
	var dl := Club.label(str(nd.get("desc", "")), 11, Club.MUTED)
	dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(dl)
	var btn := Button.new()
	btn.text = "UPGRADE"
	btn.custom_minimum_size = Vector2(0, 26)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.pressed.connect(func() -> void: prestige_node_buy_requested.emit(nid))
	v.add_child(btn)
	_node_cards[nid] = {"panel": card, "rk_lbl": rkl, "btn": btn}
	return card


func _build_foreman_page(parent: VBoxContainer) -> void:
	var fp := VBoxContainer.new()
	fp.add_theme_constant_override("separation", 10)
	fp.visible = false
	parent.add_child(fp)
	_foreman_page = fp

	_fm_lock_banner = PanelContainer.new()
	_fm_lock_banner.add_theme_stylebox_override("panel", Club.box(Color(0.20, 0.12, 0.04, 0.94), COL_GOLD, 12, 8, 1))
	fp.add_child(_fm_lock_banner)
	_fm_lock_banner.add_child(Club.label("LOCKED: Complete 1 Ascension OR unlock 'Auto-Foreman' in the Automation Branch to activate!", 13, COL_GOLD))

	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 16, 12, 1))
	fp.add_child(box)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 6)
	box.add_child(grid)

	grid.add_child(Club.label("Enable Programmable Foreman", 14, Club.PAPER))
	_fm_enable_chk = CheckButton.new()
	_fm_enable_chk.focus_mode = Control.FOCUS_NONE
	_fm_enable_chk.toggled.connect(func(_v: bool) -> void: _emit_foreman_config())
	grid.add_child(_fm_enable_chk)

	grid.add_child(Club.label("Upgrade Purchase Priority", 14, Club.PAPER))
	_fm_prio_opt = OptionButton.new()
	for p: String in ["Balanced", "Crew", "Balls & Bat", "Elemental", "Expansion"]:
		_fm_prio_opt.add_item(p)
	_fm_prio_opt.focus_mode = Control.FOCUS_NONE
	_fm_prio_opt.item_selected.connect(func(_i: int) -> void: _emit_foreman_config())
	grid.add_child(_fm_prio_opt)

	grid.add_child(Club.label("Minimum Scrap Reserve (%)", 14, Club.PAPER))
	var res_row := HBoxContainer.new()
	res_row.add_theme_constant_override("separation", 10)
	grid.add_child(res_row)
	_fm_res_slider = HSlider.new()
	_fm_res_slider.min_value = 0.0
	_fm_res_slider.max_value = 0.80
	_fm_res_slider.step = 0.05
	_fm_res_slider.value = 0.20
	_fm_res_slider.custom_minimum_size = Vector2(220, 24)
	_fm_res_slider.focus_mode = Control.FOCUS_NONE
	_fm_res_slider.value_changed.connect(func(v: float) -> void:
		_fm_res_pct_lbl.text = "%d%%" % int(round(v * 100.0))
		_emit_foreman_config()
	)
	res_row.add_child(_fm_res_slider)
	_fm_res_pct_lbl = Club.label("20%", 14, COL_GOLD)
	res_row.add_child(_fm_res_pct_lbl)

	grid.add_child(Club.label("Buy Milestones Only (2x Jumps)", 14, Club.PAPER))
	_fm_ms_chk = CheckButton.new()
	_fm_ms_chk.focus_mode = Control.FOCUS_NONE
	_fm_ms_chk.toggled.connect(func(_v: bool) -> void: _emit_foreman_config())
	grid.add_child(_fm_ms_chk)

	grid.add_child(Club.label("Preferred Crew Focus", 14, Club.PAPER))
	_fm_crew_opt = OptionButton.new()
	for c: String in ["All Crew", "Batters", "Cannons", "Drones", "Elemental Specialists"]:
		_fm_crew_opt.add_item(c)
	_fm_crew_opt.focus_mode = Control.FOCUS_NONE
	_fm_crew_opt.item_selected.connect(func(_i: int) -> void: _emit_foreman_config())
	grid.add_child(_fm_crew_opt)

	grid.add_child(Club.label("Auto-Advance Cleared Stages", 14, Club.PAPER))
	_fm_adv_chk = CheckButton.new()
	_fm_adv_chk.focus_mode = Control.FOCUS_NONE
	_fm_adv_chk.toggled.connect(func(_v: bool) -> void: _emit_foreman_config())
	grid.add_child(_fm_adv_chk)

	grid.add_child(Club.label("Auto-Refinery (Requires Tier 4 Node)", 14, Club.PAPER))
	_fm_ref_chk = CheckButton.new()
	_fm_ref_chk.focus_mode = Control.FOCUS_NONE
	_fm_ref_chk.toggled.connect(func(_v: bool) -> void: _emit_foreman_config())
	grid.add_child(_fm_ref_chk)

	grid.add_child(Club.label("Refinery Scrap Threshold", 14, Club.PAPER))
	_fm_ref_thresh_opt = OptionButton.new()
	for t: float in REFINERY_THRESHOLDS:
		_fm_ref_thresh_opt.add_item("%s Scrap" % BigNumScript.fmt(t))
	_fm_ref_thresh_opt.focus_mode = Control.FOCUS_NONE
	_fm_ref_thresh_opt.item_selected.connect(func(_i: int) -> void: _emit_foreman_config())
	grid.add_child(_fm_ref_thresh_opt)

	_fm_status_lbl = Club.label("STATUS: STANDBY", 13, COL_MUTED)
	fp.add_child(_fm_status_lbl)

	var q_panel := PanelContainer.new()
	q_panel.add_theme_stylebox_override("panel", Club.box(Club.PANEL, Club.LINE, 12, 8, 1))
	fp.add_child(q_panel)
	var qv := VBoxContainer.new()
	qv.add_theme_constant_override("separation", 6)
	q_panel.add_child(qv)
	var qhdr := HBoxContainer.new()
	qhdr.add_theme_constant_override("separation", 8)
	qv.add_child(qhdr)
	_fm_queue_hdr_lbl = Club.label("PURCHASE QUEUE (0 / 8)", 12, COL_GOLD)
	_fm_queue_hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qhdr.add_child(_fm_queue_hdr_lbl)
	_fm_queue_clear_btn = Club.button("Clear Queue", Vector2(106, 26), 11)
	_fm_queue_clear_btn.focus_mode = Control.FOCUS_NONE
	_fm_queue_clear_btn.disabled = true
	_fm_queue_clear_btn.pressed.connect(func() -> void: foreman_queue_cleared.emit())
	qhdr.add_child(_fm_queue_clear_btn)
	_fm_queue_box = GridContainer.new()
	_fm_queue_box.columns = 2
	_fm_queue_box.add_theme_constant_override("h_separation", 14)
	_fm_queue_box.add_theme_constant_override("v_separation", 4)
	qv.add_child(_fm_queue_box)
