class_name ShopDrawer
extends CanvasLayer

const Club := preload("res://scripts/ui/clubhouse.gd")

## Non-pausing right-hand Cookie-Clicker Shop Drawer (Tab / E / Y).
## 6 Crisp 1-Row Tabs: CREW | BALLS | ELEM | EXPAND | REFINE | ASCEND (incl. Obsidian Relic Vault).
## Progressive 5-currency header with hover multiplier tooltips, compound multi-currency cost pills,
## custom 32x32 IconFactory icons, 2x milestone progress bars, and zero per-frame StyleBox allocations.

const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const BalanceConfigScript := preload("res://scripts/config/balance_config.gd")
const EconomyCatalogScript := preload("res://scripts/incremental/economy_catalog.gd")
const EconomyStateScript := preload("res://scripts/incremental/economy_state.gd")
const CurrencyLedgerScript := preload("res://scripts/incremental/currency_ledger.gd")
const UpgradePreviewScript := preload("res://scripts/incremental/upgrade_preview.gd")
const UpgradeMilestonesScript := preload("res://scripts/incremental/upgrade_milestones.gd")
const UiUnlockDirectorScript := preload("res://scripts/ui/ui_unlock_director.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")

signal upgrade_bought(id: String, mode: int)
signal upgrade_pin_toggled(id: String)
signal upgrade_queue_added(id: String)
signal ascend_requested
signal farm_tier_toggled(farm: bool)
signal evolution_panel_requested
signal prestige_panel_requested
signal museum_panel_requested
signal closed

const DRAWER_WIDTH: float = 420.0
var _scroll: ScrollContainer
var _card_ring: StyleBoxFlat
const SLIDE_SPEED: float = 11.5

const COL_BG := Club.NAVY
const COL_CARD := Club.PANEL
const COL_CARD_AFFORD := Color(0.055, 0.155, 0.118, 0.97)
const COL_CARD_LOCKED := Color(0.068, 0.044, 0.068, 0.80)
const COL_CARD_MAX := Color(0.145, 0.108, 0.045, 0.94)
const COL_BORDER := Color(0.24, 0.42, 0.64, 0.76)
const COL_CYAN := Club.INFO
const COL_GOLD := Club.GOLD
const COL_GREEN := Club.INCOME
const COL_MAGENTA := Club.PRESTIGE
const COL_RELIC := Club.PRESTIGE
const COL_WARN := Club.WARN
const COL_TEXT := Color(0.96, 0.97, 1.0, 1.0)
const COL_MUTED := Color(0.64, 0.74, 0.86, 1.0)

var _open: bool = false
var _slide_t: float = 0.0
var _active_tab: String = "CREW"
var _buy_mode: int = EconomyStateScript.BUY_MODE_ONE
var _last_econ: EconomyStateScript = null
var _refresh_accum: float = 0.0

var _root: Control
var _panel: PanelContainer
var _scrap_box: Control
var _scrap_lbl: Label
var _rate_lbl: Label
var _shards_box: Control
var _shards_lbl: Label
var _essence_box: Control
var _essence_lbl: Label
var _permits_box: Control
var _permits_lbl: Label
var _relics_box: Control
var _relics_lbl: Label
var _farm_btn: Button
var _mode_btns: Dictionary = {}
var _tab_btns: Dictionary = {}
var _tab_containers: Dictionary = {}

# Section lock / header cards
var _elem_lock_card: PanelContainer
var _refine_lock_card: PanelContainer
var _relic_hdr_card: PanelContainer
var _relic_hdr_sub: Label

# Ascension preview widgets
var _asc_card: PanelContainer
var _asc_status_lbl: Label
var _asc_bonus_lbl: Label
var _asc_btn: Button

# Pre-allocated card widget map: id -> Dictionary of Control refs
var _cards: Dictionary = {}

# Milestone 4: Floating Upgrade Comparison Tooltip, Hold-to-Buy & Ascension Confirmation Modal
var _preview_tip: PanelContainer
var _prev_title_lbl: Label
var _prev_out_lbl: Label
var _prev_payback_lbl: Label
var _prev_eta_lbl: Label
var _prev_tier_lbl: Label
var _prev_track_lbl: Label
var _hovered_id: String = ""
var _hold_buy_id: String = ""
var _hold_timer: float = 0.0
var _asc_confirm_overlay: ColorRect
var _asc_confirm_body: Label
var _asc_confirm_ok_btn: Button

# Cached StyleBoxFlats (zero per-frame Resource allocations)
var _sb_drawer: StyleBoxFlat
var _sb_card_normal: StyleBoxFlat
var _sb_card_afford: StyleBoxFlat
var _sb_card_locked: StyleBoxFlat
var _sb_card_max: StyleBoxFlat
var _sb_card_pinned: StyleBoxFlat
var _sb_mini_on: StyleBoxFlat
var _sb_mini_off: StyleBoxFlat
var _sb_btn_buy_ok: StyleBoxFlat
var _sb_btn_buy_hover: StyleBoxFlat
var _sb_btn_buy_no: StyleBoxFlat
var _sb_btn_buy_max: StyleBoxFlat
var _sb_tab_on: StyleBoxFlat
var _sb_tab_off: StyleBoxFlat
var _sb_tab_afford: StyleBoxFlat
var _sb_tab_locked: StyleBoxFlat
var _sb_mode_on: StyleBoxFlat
var _sb_mode_off: StyleBoxFlat
var _sb_farm_auto: StyleBoxFlat
var _sb_farm_hold: StyleBoxFlat
var _sb_asc_card: StyleBoxFlat
var _sb_asc_btn_ok: StyleBoxFlat
var _sb_asc_btn_no: StyleBoxFlat


func _ready() -> void:
	layer = 15
	_card_ring = Club.focus_ring()
	_build_cached_styles()
	_build_ui()
	_apply_slide(0.0)
	_root.visible = false


func _process(delta: float) -> void:
	var target: float = 1.0 if _open else 0.0
	if _slide_t != target and Club.reduced(self):
		_slide_t = target
		_apply_slide(target)
		_root.visible = _open
	elif absf(_slide_t - target) > 0.002:
		_slide_t = lerpf(_slide_t, target, minf(1.0, delta * SLIDE_SPEED))
		if absf(_slide_t - target) <= 0.004:
			_slide_t = target
		_apply_slide(_slide_t)
		_root.visible = (_slide_t > 0.005)
	elif not _open and _root.visible:
		_root.visible = false

	# Live affordability refresh ~6 Hz while drawer is open
	if _open and _last_econ != null:
		if not _hold_buy_id.is_empty():
			_hold_timer -= delta
			if _hold_timer <= 0.0:
				if _cards.has(_hold_buy_id) and not (_cards[_hold_buy_id]["buy_btn"] as Button).disabled:
					upgrade_bought.emit(_hold_buy_id, _buy_mode)
					_hold_timer = 1.0 / 12.0
				else:
					_hold_buy_id = ""
		_refresh_accum += delta
		if _refresh_accum >= 0.16:
			_refresh_accum = 0.0
			refresh(_last_econ)
			if not _hovered_id.is_empty():
				_update_preview_tooltip(_hovered_id)


func is_open() -> bool:
	return _open


func toggle() -> void:
	if _open:
		close_drawer()
	else:
		open_drawer()


func open_drawer(econ: EconomyStateScript = null) -> void:
	if econ != null:
		_last_econ = econ
	if _open:
		if _last_econ != null:
			refresh(_last_econ)
		return
	_open = true
	_panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
	_panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED

	if _root != null:
		_root.visible = true
	_tab_btns[_active_tab].grab_focus()
	_refresh_accum = 0.0
	if _last_econ != null:
		refresh(_last_econ)


func close_drawer() -> void:
	if not _open:
		return
	_open = false
	_hold_buy_id = ""
	_hovered_id = ""
	if _preview_tip != null:
		_preview_tip.visible = false
	if _asc_confirm_overlay != null:
		_asc_confirm_overlay.visible = false
	_panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	_panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	closed.emit()


func refresh(econ: EconomyStateScript) -> void:
	if econ == null or _panel == null:
		return
	_last_econ = econ

	var ledger := econ.ledger
	_scrap_lbl.text = BigNumScript.fmt(econ.scrap)
	_rate_lbl.text = BigNumScript.fmt_rate(econ.ema_scrap_per_sec)
	_scrap_box.tooltip_text = _format_currency_tooltip(ledger, "scrap")

	var sh_on: bool = ledger.is_unlocked("shards")
	_shards_box.visible = sh_on
	if sh_on:
		_shards_lbl.text = "%d" % econ.core_shards
		_shards_box.tooltip_text = _format_currency_tooltip(ledger, "shards")

	var ess_on: bool = ledger.is_unlocked("essence")
	_essence_box.visible = ess_on
	if ess_on:
		_essence_lbl.text = BigNumScript.fmt(econ.essence)
		_essence_box.tooltip_text = _format_currency_tooltip(ledger, "essence")

	var prm_on: bool = ledger.is_unlocked("permits")
	_permits_box.visible = prm_on
	if prm_on:
		_permits_lbl.text = "%d" % econ.demolition_permits
		_permits_box.tooltip_text = _format_currency_tooltip(ledger, "permits")

	var rlc_on: bool = ledger.is_unlocked("relics")
	_relics_box.visible = rlc_on
	if rlc_on:
		_relics_lbl.text = "%d" % econ.relics
		_relics_box.tooltip_text = _format_currency_tooltip(ledger, "relics")

	# Auto-Advance / Farm Tier toggle visual
	if econ.farm_current_tier:
		_farm_btn.text = "FARM: ON"
		_farm_btn.add_theme_stylebox_override("normal", _sb_farm_hold)
		_farm_btn.add_theme_color_override("font_color", COL_GOLD)
	else:
		_farm_btn.text = "AUTO: ON"
		_farm_btn.add_theme_stylebox_override("normal", _sb_farm_auto)
		_farm_btn.add_theme_color_override("font_color", COL_GREEN)

	# Lock banners for ELEM, REFINE & Obsidian Relic Vault
	if _elem_lock_card != null:
		_elem_lock_card.visible = not ess_on
	if _refine_lock_card != null:
		_refine_lock_card.visible = (econ.highest_stage_cleared < 1)
	if _relic_hdr_sub != null:
		_relic_hdr_sub.text = (
			"PERMANENT MYTHIC RELICS · PERSIST ACROSS ALL ASCENSIONS"
			if rlc_on
			else "LOCKED: Ascend 1x & Clear Stage 4+ to earn Obsidian Relics"
		)

	# Track per-tab affordability for emerald tab highlights
	var tab_has_afford: Dictionary = {}
	for t: String in EconomyCatalogScript.TABS:
		tab_has_afford[t] = false

	_refresh_cards(econ, tab_has_afford)
	_refresh_ascension_preview(econ, tab_has_afford)
	_refresh_tab_buttons(econ, ess_on, tab_has_afford)


func _refresh_cards(econ: EconomyStateScript, tab_has_afford: Dictionary) -> void:
	var locked_shown: Dictionary = {}
	var visible_by_tab: Dictionary = {}
	for entry: Dictionary in EconomyCatalogScript.get_all_entries():
		var id: String = str(entry["id"])
		if not _cards.has(id):
			continue
		var card_ref: Dictionary = _cards[id]
		var is_ref: bool = bool(entry.get("is_refinery", false))
		var q: Dictionary = econ.get_refinery_quote(id) if is_ref else econ.get_buy_quote(id, _buy_mode)
		var can_afford: bool = bool(q.get("can_afford", false))
		var maxed: bool = bool(q.get("maxed", false))
		var unlocked: bool = bool(q.get("unlocked", false))
		var owned: int = int(q.get("owned", 0))
		var max_lv: int = int(q.get("max_level", 0))
		var count: int = int(q.get("count", 1))
		var cost_map: Dictionary = q.get("costs", {})

		var tab_name: String = str(entry["tab"])
		if can_afford:
			tab_has_afford[tab_name] = true

		var panel: PanelContainer = card_ref["panel"]
		var show_card: bool = unlocked or owned > 0
		if not show_card:
			if int(locked_shown.get(tab_name, 0)) < 1:
				show_card = true
				locked_shown[tab_name] = 1
		panel.visible = show_card
		if show_card:
			if not visible_by_tab.has(tab_name):
				visible_by_tab[tab_name] = [] as Array[Control]
			(visible_by_tab[tab_name] as Array[Control]).append(panel)

		if tab_name != _active_tab or not show_card:
			continue

		var lv_lbl: Label = card_ref["lv_lbl"]
		var eta_lbl: Label = card_ref.get("eta_lbl", null)
		var buy_btn: Button = card_ref["buy_btn"]
		var pin_btn: Button = card_ref.get("pin_btn", null)
		var ms_fill: ColorRect = card_ref.get("ms_fill", null)
		var ms_lbl: Label = card_ref.get("ms_lbl", null)
		var track_lbl: Label = card_ref.get("track_lbl", null)

		if is_ref:
			lv_lbl.text = "%dx smelted" % owned
		elif max_lv > 0:
			lv_lbl.text = "MAX" if maxed else ("LV %d/%d" % [owned, max_lv])
		else:
			lv_lbl.text = "x%d" % owned

		if ms_fill != null and ms_lbl != null:
			var mi: Dictionary = EconomyStateScript.milestone_info(owned)
			ms_fill.size.x = 128.0 * float(mi["ratio"])
			ms_lbl.text = "%d/%d -> 2x" % [owned, int(mi["next"])]

		if track_lbl != null:
			var next_tm: Dictionary = UpgradeMilestonesScript.get_next_milestone(id, owned) if (not maxed and unlocked) else {}
			if not next_tm.is_empty():
				track_lbl.text = "★ Lv%d %s · %d away" % [int(next_tm["level"]), str(next_tm["name"]), int(next_tm["remaining"])]
				track_lbl.visible = true
			else:
				track_lbl.visible = false

		if eta_lbl != null:
			if maxed or not unlocked:
				eta_lbl.visible = false
			else:
				var pv: Dictionary = UpgradePreviewScript.compute_upgrade_preview(econ, id, _buy_mode)
				var eta_s: float = float(pv.get("eta_affordable_sec", -1.0))
				var eta_txt: String = UpgradePreviewScript.format_eta_short(eta_s, can_afford)
				eta_lbl.text = eta_txt
				eta_lbl.visible = true
				eta_lbl.add_theme_color_override("font_color", COL_GREEN if can_afford else (COL_CYAN if eta_s > 0.0 else COL_MUTED))

		var pinned_v: Variant = econ.get("pinned_upgrades") if "pinned_upgrades" in econ else []
		var is_pinned: bool = (pinned_v is Array) and (pinned_v as Array).has(id)
		if pin_btn != null:
			pin_btn.text = "PIN*" if is_pinned else "PIN"
			pin_btn.add_theme_stylebox_override("normal", _sb_mini_on if is_pinned else _sb_mini_off)
			pin_btn.add_theme_color_override("font_color", COL_GOLD if is_pinned else COL_MUTED)

		var price_txt: String = _format_cost_map(cost_map)

		if maxed:
			panel.add_theme_stylebox_override("panel", _sb_card_max)
			lv_lbl.add_theme_color_override("font_color", COL_GOLD)
			buy_btn.text = "MAXED"
			buy_btn.disabled = true
			buy_btn.add_theme_color_override("font_color", COL_GOLD)
			buy_btn.add_theme_stylebox_override("normal", _sb_btn_buy_max)
			buy_btn.add_theme_stylebox_override("disabled", _sb_btn_buy_max)
		elif not unlocked:
			panel.add_theme_stylebox_override("panel", _sb_card_locked)
			lv_lbl.add_theme_color_override("font_color", COL_WARN)
			buy_btn.text = _locked_reason(entry)
			buy_btn.disabled = true
			buy_btn.add_theme_color_override("font_disabled_color", COL_WARN)
			buy_btn.add_theme_stylebox_override("normal", _sb_btn_buy_no)
			buy_btn.add_theme_stylebox_override("disabled", _sb_btn_buy_no)
		elif can_afford:
			panel.add_theme_stylebox_override("panel", _sb_card_pinned if is_pinned else _sb_card_afford)
			lv_lbl.add_theme_color_override("font_color", COL_GREEN)
			buy_btn.text = ("Refine · %s" % price_txt) if is_ref else ("Buy %d · %s" % [count, price_txt])
			buy_btn.disabled = false
			buy_btn.add_theme_color_override("font_color", Club.NAVY)
			buy_btn.add_theme_color_override("font_hover_color", Club.NAVY)
			buy_btn.add_theme_stylebox_override("normal", _sb_btn_buy_ok)
			buy_btn.add_theme_stylebox_override("hover", _sb_btn_buy_hover)
		else:
			panel.add_theme_stylebox_override("panel", _sb_card_pinned if is_pinned else _sb_card_normal)
			lv_lbl.add_theme_color_override("font_color", COL_CYAN if owned > 0 else COL_MUTED)
			buy_btn.text = ("Refine · %s" % price_txt) if is_ref else ("Buy %d · %s" % [count, price_txt])
			buy_btn.disabled = true
			buy_btn.add_theme_color_override("font_disabled_color", COL_MUTED)
			buy_btn.add_theme_stylebox_override("normal", _sb_btn_buy_no)
			buy_btn.add_theme_stylebox_override("disabled", _sb_btn_buy_no)

	_wire_card_focus_neighbors(visible_by_tab)


func _wire_card_focus_neighbors(visible_by_tab: Dictionary) -> void:
	for tab_key: Variant in visible_by_tab.keys():
		var list: Array[Control] = visible_by_tab[tab_key] as Array[Control]
		for i: int in range(list.size()):
			var cur: Control = list[i]
			var prev_p: NodePath = list[i - 1].get_path() if i > 0 else NodePath()
			var next_p: NodePath = list[i + 1].get_path() if i + 1 < list.size() else NodePath()
			cur.focus_neighbor_left = prev_p
			cur.focus_neighbor_right = next_p


func _refresh_ascension_preview(econ: EconomyStateScript, tab_has_afford: Dictionary) -> void:
	var pending: int = econ.calc_pending_permits()
	if pending > 0:
		tab_has_afford["ASCEND"] = true
	if _active_tab != "ASCEND":
		return
	var div_lv: int = econ.get_level("asc_permit_dividends")
	var div_mult: float = 1.0 + 0.25 * float(div_lv)
	var next_target_total: int = econ.total_permits_earned + pending + 1
	var next_threshold: float = maxf(
		EconomyStateScript.PERMIT_DIVISOR,
		pow(float(next_target_total) / div_mult, 3.0) * EconomyStateScript.PERMIT_DIVISOR
	)
	var basis: float = maxf(econ.lifetime_scrap, econ.run_scrap)
	var remaining: float = maxf(0.0, next_threshold - basis)
	_asc_status_lbl.text = "LIFETIME: %s / %s NEXT PERMIT   ·   ASCENSIONS: %d" % [
		BigNumScript.fmt(basis), BigNumScript.fmt(next_threshold), econ.total_ascensions
	]
	var asc_prev: Dictionary = UpgradePreviewScript.compute_ascension_preview(econ)
	var cur_bonus_pct: int = int(round((EconomyStateScript.permit_scrap_bonus_mult(econ.total_permits_earned) - 1.0) * 100.0))
	var next_bonus_pct: int = int(round((EconomyStateScript.permit_scrap_bonus_mult(int(asc_prev["new_total_permits"])) - 1.0) * 100.0))
	_asc_bonus_lbl.text = (
		"GAIN: +%d%% -> +%d%% SCRAP  ·  START: %d BAT/%d CAN + %s SCR  ·  BLITZ %.2fx\n"
		+ "RETAIN: Shards, Relics, Gear, Evos, Prestige, Synergies & Presets  ·  RESET: Scrap & Stage"
	) % [
		cur_bonus_pct, next_bonus_pct,
		int(asc_prev["starting_rookies"]), int(asc_prev["starting_cannons"]),
		BigNumScript.fmt(float(asc_prev["starting_scrap"])),
		float(asc_prev["veteran_blitz_mult"]),
	]
	if pending > 0:
		_asc_btn.text = "ASCEND (+%d PRM) · Next %s" % [
			pending, BigNumScript.fmt(next_threshold)
		]
		_asc_btn.disabled = false
		_asc_btn.add_theme_stylebox_override("normal", _sb_asc_btn_ok)
	else:
		_asc_btn.text = "NEED %s MORE (Next %s)" % [
			BigNumScript.fmt(remaining), BigNumScript.fmt(next_threshold)
		]
		_asc_btn.disabled = true
		_asc_btn.add_theme_stylebox_override("normal", _sb_asc_btn_no)
		_asc_btn.add_theme_stylebox_override("disabled", _sb_asc_btn_no)


func _refresh_tab_buttons(econ: EconomyStateScript, ess_on: bool, tab_has_afford: Dictionary) -> void:
	for t: String in EconomyCatalogScript.TABS:
		var tb: Button = _tab_btns[t]
		var tab_unlocked: bool = UiUnlockDirectorScript.is_shop_tab_unlocked(t, econ)
		tb.visible = tab_unlocked or (t == _active_tab)
		var lbl_txt: String = str(EconomyCatalogScript.TAB_LABELS.get(t, t))
		var is_locked_tab: bool = (
			(t == "ELEM" and not ess_on)
			or (t == "REFINE" and econ.highest_stage_cleared < 1)
		)
		var has_aff: bool = bool(tab_has_afford.get(t, false))
		if is_locked_tab and t != _active_tab:
			tb.text = lbl_txt
			tb.tooltip_text = "Clear Stage 2 to unlock Elemental Essence" if t == "ELEM" else "Clear Stage 1 to unlock the Refinery"
			tb.add_theme_stylebox_override("normal", _sb_tab_locked)
			tb.add_theme_color_override("font_color", Color(0.45, 0.52, 0.64, 0.85))
		elif t == _active_tab:
			tb.text = "• " + lbl_txt
			tb.tooltip_text = ""
			tb.add_theme_stylebox_override("normal", _sb_tab_on)
			tb.add_theme_color_override("font_color", Color.WHITE)
		elif has_aff:
			tb.text = "* " + lbl_txt
			tb.tooltip_text = "Upgrades available!"
			tb.add_theme_stylebox_override("normal", _sb_tab_afford)
			tb.add_theme_color_override("font_color", COL_GREEN)
		else:
			tb.text = lbl_txt
			tb.tooltip_text = ""
			tb.add_theme_stylebox_override("normal", _sb_tab_off)
			tb.add_theme_color_override("font_color", COL_MUTED)


func _format_cost_map(cost_map: Dictionary) -> String:
	if cost_map.is_empty():
		return "FREE"
	var parts := PackedStringArray()
	var order: PackedStringArray = ["scrap", "shards", "essence", "permits", "relics"]
	var tags: Dictionary = {
		"scrap": "SCR",
		"shards": "SHD",
		"essence": "ESS",
		"permits": "PRM",
		"relics": "RLC",
	}
	for cur_id: String in order:
		if cost_map.has(cur_id):
			var amt: float = float(cost_map[cur_id])
			if amt > 0.0:
				parts.append("%s %s" % [BigNumScript.fmt(amt), str(tags.get(cur_id, cur_id.to_upper()))])
	return " + ".join(parts) if parts.size() <= 1 else "\n+ ".join(parts)


func _locked_reason(entry: Dictionary) -> String:
	var req_id: String = str(entry.get("req_id", ""))
	if req_id == "elem_poison_unlock":
		return "LOCKED\nUnlock Poison"
	if req_id == "elem_void_unlock":
		return "LOCKED\nUnlock Void"
	var req_pa: int = int(entry.get("req_post_asc_stage", 0))
	if req_pa > 0:
		return "LOCKED\nAsc+Stg%d" % req_pa
	var req_cur: String = str(entry.get("req_currency", ""))
	if req_cur == "essence":
		return "LOCKED\nStage 2"
	if req_cur == "relics":
		return "LOCKED\nAsc+Stg4"
	var req_st: int = int(entry.get("req_stage", 0))
	if req_st > 0:
		return "LOCKED\nStage %d" % req_st
	var req_s: float = float(entry.get("unlock_scrap", 0.0))
	if req_s > 0.0:
		return "LOCKED\n%s" % BigNumScript.fmt(req_s * 0.5)
	return "LOCKED"


func _format_currency_tooltip(ledger: CurrencyLedgerScript, cur_id: String) -> String:
	if ledger == null:
		return ""
	var info: Dictionary = ledger.get_tooltip_breakdown(cur_id)
	var lines := PackedStringArray()
	lines.append("%s: %s" % [str(info.get("display_name", cur_id)), BigNumScript.fmt(float(info.get("balance", 0.0)))])
	lines.append("Rate: %s   |   Peak: %s" % [
		BigNumScript.fmt_rate(float(info.get("rate", 0.0))),
		BigNumScript.fmt_rate(float(info.get("peak_rate", 0.0))),
	])
	var mults: Dictionary = info.get("multipliers", {})
	var tot_m: float = float(mults.get("total", 1.0))
	if tot_m > 1.01:
		lines.append("Multiplier: %.2fx (Upgrades %.2fx, Permits %.2fx, Relics %.2fx)" % [
			tot_m,
			float(mults.get("upgrades", 1.0)),
			float(mults.get("permits", 1.0)),
			float(mults.get("relics", 1.0)),
		])
	var sources: Dictionary = info.get("sources", {})
	if not sources.is_empty():
		var src_parts := PackedStringArray()
		for k: Variant in sources.keys():
			if src_parts.size() >= 3:
				break
			src_parts.append("%s: %s" % [str(k), BigNumScript.fmt(float(sources[k]))])
		lines.append("Sources: " + ", ".join(src_parts))
	return "\n".join(lines)


func _select_tab(tab_name: String) -> void:
	_active_tab = tab_name
	_scroll.scroll_vertical = 0
	for t: String in EconomyCatalogScript.TABS:
		var box: VBoxContainer = _tab_containers[t]
		box.visible = (t == _active_tab)
	if _last_econ != null:
		refresh(_last_econ)


func _select_buy_mode(mode: int) -> void:
	_buy_mode = mode
	for m: int in _mode_btns.keys():
		var b: Button = _mode_btns[m]
		var active: bool = (m == _buy_mode)
		b.add_theme_stylebox_override("normal", _sb_mode_on if active else _sb_mode_off)
		b.add_theme_color_override("font_color", Color.WHITE if active else COL_MUTED)
	if _last_econ != null:
		refresh(_last_econ)


func _on_farm_toggle_pressed() -> void:
	if _last_econ == null:
		return
	_last_econ.farm_current_tier = not _last_econ.farm_current_tier
	farm_tier_toggled.emit(_last_econ.farm_current_tier)
	refresh(_last_econ)


func _on_buy_pressed(id: String) -> void:
	upgrade_bought.emit(id, _buy_mode)
	if _hovered_id == id and _last_econ != null:
		_update_preview_tooltip(id)


func _on_buy_down(id: String) -> void:
	_hold_buy_id = id
	_hold_timer = 0.35


func _on_buy_up() -> void:
	_hold_buy_id = ""


func _on_ascend_pressed() -> void:
	if _last_econ == null or _asc_confirm_overlay == null:
		ascend_requested.emit()
		return
	var asc_prev: Dictionary = UpgradePreviewScript.compute_ascension_preview(_last_econ)
	var pending: int = int(asc_prev["permits_gain"])
	if pending <= 0:
		return
	var cur_perm: int = _last_econ.total_permits_earned
	var new_perm: int = int(asc_prev["new_total_permits"])
	var cur_scrap_pct: int = int(round((EconomyStateScript.permit_scrap_bonus_mult(cur_perm) - 1.0) * 100.0))
	var new_scrap_pct: int = int(round((EconomyStateScript.permit_scrap_bonus_mult(new_perm) - 1.0) * 100.0))
	var cur_dmg_pct: int = cur_perm * 15 if cur_perm <= EconomyStateScript.PERMIT_SOFTCAP else int(round((15.0 + 0.75 * log(1.0 + float(cur_perm - EconomyStateScript.PERMIT_SOFTCAP))) * 100.0))
	var new_dmg_pct: int = new_perm * 15 if new_perm <= EconomyStateScript.PERMIT_SOFTCAP else int(round((15.0 + 0.75 * log(1.0 + float(new_perm - EconomyStateScript.PERMIT_SOFTCAP))) * 100.0))
	_asc_confirm_body.text = (
		"GAIN (Run #%d):\n"
		+ "  · +%d Demolition Permit%s (Total: %d)  |  Scrap +%d%% -> +%d%%  |  Dmg +%d%% -> +%d%%\n"
		+ "  · Starting Crew: %d Rookie Batter(s), %d Pitching Cannon(s) + %s Starting Scrap\n"
		+ "  · Veteran Blitz: %.2fx early-stage damage boost\n\n"
		+ "RETAIN:\n  · %s\n\n"
		+ "RESET:\n  · %s"
	) % [
		int(asc_prev["next_ascension_num"]),
		pending, "s" if pending > 1 else "", new_perm,
		cur_scrap_pct, new_scrap_pct, cur_dmg_pct, new_dmg_pct,
		int(asc_prev["starting_rookies"]), int(asc_prev["starting_cannons"]),
		BigNumScript.fmt(float(asc_prev["starting_scrap"])),
		float(asc_prev["veteran_blitz_mult"]),
		str(asc_prev["retained_summary"]),
		str(asc_prev["reset_summary"]),
	]
	_asc_confirm_overlay.visible = true
	if _asc_confirm_ok_btn != null:
		_asc_confirm_ok_btn.call_deferred("grab_focus")


func _on_ascend_confirmed() -> void:
	if _asc_confirm_overlay != null:
		_asc_confirm_overlay.visible = false
	ascend_requested.emit()


func _on_ascend_cancelled() -> void:
	if _asc_confirm_overlay != null:
		_asc_confirm_overlay.visible = false
	if _asc_btn != null:
		_asc_btn.call_deferred("grab_focus")


func _show_upgrade_preview(id: String) -> void:
	_hovered_id = id
	if not _open or _last_econ == null or _preview_tip == null:
		return
	_update_preview_tooltip(id)


func _hide_upgrade_preview(id: String) -> void:
	if _hovered_id == id:
		_hovered_id = ""
		if _preview_tip != null:
			_preview_tip.visible = false


func _update_preview_tooltip(id: String) -> void:
	if _preview_tip == null or _last_econ == null:
		return
	var entry: Dictionary = EconomyCatalogScript.get_entry(id)
	if entry.is_empty():
		_preview_tip.visible = false
		return
	var p: Dictionary = UpgradePreviewScript.compute_upgrade_preview(_last_econ, id, _buy_mode)
	var buy_cnt: int = int(p.get("buy_count", 1))
	var maxed: bool = bool(p.get("maxed", false))
	_prev_title_lbl.text = "%s (+%d)" % [str(entry.get("name", id)), buy_cnt] if not maxed else "%s (MAXED)" % str(entry.get("name", id))

	var unit: String = str(p.get("output_unit", ""))
	var cur_o: float = float(p.get("current_output", 0.0))
	var nxt_o: float = float(p.get("next_output", 0.0))
	var pct_g: float = float(p.get("pct_gain", 0.0))
	if maxed:
		_prev_out_lbl.text = "Output: %s %s (Max Rank)" % [BigNumScript.fmt(cur_o), unit]
		_prev_payback_lbl.text = "Payback: --"
		_prev_eta_lbl.text = "Status: MAXED"
		_prev_tier_lbl.visible = false
	else:
		_prev_out_lbl.text = "Output: %s -> %s %s (+%.1f%%)" % [BigNumScript.fmt(cur_o), BigNumScript.fmt(nxt_o), unit, pct_g]
		var pb: float = float(p.get("payback_sec", -1.0))
		_prev_payback_lbl.text = "Est. Payback: %s" % (BigNumScript.fmt_duration(pb) if pb > 0.0 else "Utility / Multiplier")
		var eta: float = float(p.get("eta_affordable_sec", -1.0))
		if bool(p.get("can_afford", false)) or (eta >= 0.0 and eta <= 0.1):
			_prev_eta_lbl.text = "Affordable: NOW!   ·   Next Milestone: Lv %d" % int(p.get("next_milestone_target", 10))
			_prev_eta_lbl.add_theme_color_override("font_color", COL_GREEN)
		elif eta > 0.0:
			_prev_eta_lbl.text = "Affordable in %s   ·   Next Milestone: Lv %d" % [BigNumScript.fmt_duration(eta), int(p.get("next_milestone_target", 10))]
			_prev_eta_lbl.add_theme_color_override("font_color", COL_CYAN)
		else:
			_prev_eta_lbl.text = "Next Milestone: Lv %d" % int(p.get("next_milestone_target", 10))
			_prev_eta_lbl.add_theme_color_override("font_color", COL_MUTED)
		var trig: bool = bool(p.get("triggers_visual_tier", false))
		var new_t: int = int(p.get("new_visual_tier", 0))
		if trig:
			_prev_tier_lbl.text = "★ VISUAL EVOLUTION -> TIER %d ON THIS BUY!" % (new_t + 1)
			_prev_tier_lbl.visible = true
		else:
			var owned: int = int(p.get("owned", 0))
			var next_v: int = BalanceConfigScript.get_next_milestone_target(owned, int(entry.get("max_level", 0)))
			if next_v > owned and BalanceConfigScript.get_visual_tier(next_v) > BalanceConfigScript.get_visual_tier(owned):
				_prev_tier_lbl.text = "★ Visual Evolution at Lv %d" % next_v
				_prev_tier_lbl.visible = true
			else:
				_prev_tier_lbl.visible = false
	_update_preview_track_milestones(id, int(p.get("owned", 0)), p.get("next_track_milestone", {}) as Dictionary)
	_preview_tip.visible = true


func _update_preview_track_milestones(id: String, owned: int, next_tm: Dictionary) -> void:
	if _prev_track_lbl == null:
		return
	var lines: PackedStringArray = []
	if not next_tm.is_empty():
		lines.append("NEXT Lv%d: %s (%d away) — %s" % [
			int(next_tm.get("level", 0)), str(next_tm.get("name", "")),
			int(next_tm.get("remaining", 0)), str(next_tm.get("desc", "")),
		])
	var unlocked_tms: Array[Dictionary] = UpgradeMilestonesScript.get_unlocked_milestones(id, owned)
	if not unlocked_tms.is_empty():
		var names: PackedStringArray = []
		for m: Dictionary in unlocked_tms:
			names.append("Lv%d %s" % [int(m.get("level", 0)), str(m.get("name", ""))])
		lines.append("UNLOCKED (%d): %s" % [unlocked_tms.size(), " · ".join(names)])
	_prev_track_lbl.text = "\n".join(lines)
	_prev_track_lbl.visible = not lines.is_empty()


func _apply_slide(t: float) -> void:
	if _panel == null:
		return
	var offset_x: float = lerpf(DRAWER_WIDTH + 24.0, 0.0, t)
	_panel.offset_left = -(DRAWER_WIDTH + 10.0) + offset_x
	_panel.offset_right = -10.0 + offset_x


func _build_cached_styles() -> void:
	_sb_drawer = _make_style(COL_BG, COL_GOLD, 12, 2, 10, 10, 10)
	_sb_card_normal = _make_style(COL_CARD, COL_BORDER, 9, 1, 10, 8, 2)
	_sb_card_afford = _make_style(COL_CARD_AFFORD, COL_GREEN, 9, 2, 10, 8, 4)
	_sb_card_locked = _make_style(COL_CARD_LOCKED, Color(COL_WARN.r, COL_WARN.g, COL_WARN.b, 0.55), 9, 1, 10, 8, 0)
	_sb_card_max = _make_style(COL_CARD_MAX, COL_GOLD, 9, 1, 10, 8, 2)
	_sb_card_pinned = _make_style(Color(0.085, 0.135, 0.195, 0.98), COL_GOLD, 9, 2, 10, 8, 4)
	_sb_mini_on = _make_style(Color(0.26, 0.19, 0.04, 0.96), COL_GOLD, 6, 1, 4, 2, 0)
	_sb_mini_off = _make_style(Color(0.06, 0.08, 0.14, 0.90), COL_BORDER, 6, 1, 4, 2, 0)

	_sb_btn_buy_ok = _make_style(COL_GOLD, Color("ffe8a3"), 7, 2, 8, 4, 3)
	_sb_btn_buy_hover = _make_style(Color("ffe294"), Color.WHITE, 7, 2, 8, 4, 4)
	_sb_btn_buy_no = _make_style(Color(0.08, 0.10, 0.16, 0.88), Color(0.26, 0.32, 0.44, 0.6), 7, 1, 8, 4, 0)
	_sb_btn_buy_max = _make_style(Color(0.26, 0.19, 0.05, 0.94), COL_GOLD, 7, 1, 8, 4, 0)

	_sb_tab_on = _make_style(Color(0.10, 0.22, 0.38, 0.98), COL_CYAN, 7, 2, 3, 4, 2)
	_sb_tab_off = _make_style(Color(0.05, 0.08, 0.14, 0.88), Color(0.20, 0.32, 0.48, 0.55), 7, 1, 3, 4, 0)
	_sb_tab_afford = _make_style(Color(0.06, 0.22, 0.15, 0.95), COL_GREEN, 7, 2, 3, 4, 2)
	_sb_tab_locked = _make_style(Color(0.06, 0.04, 0.08, 0.72), Color(COL_WARN.r, COL_WARN.g, COL_WARN.b, 0.38), 7, 1, 3, 4, 0)

	_sb_mode_on = _make_style(Color(0.12, 0.30, 0.48, 0.98), COL_CYAN, 6, 2, 5, 3, 0)
	_sb_mode_off = _make_style(Color(0.06, 0.08, 0.14, 0.88), Color(0.22, 0.32, 0.48, 0.5), 6, 1, 5, 3, 0)

	_sb_farm_auto = _make_style(Color(0.06, 0.22, 0.14, 0.95), COL_GREEN, 6, 1, 6, 3, 0)
	_sb_farm_hold = _make_style(Color(0.25, 0.16, 0.05, 0.95), COL_GOLD, 6, 1, 6, 3, 0)

	_sb_asc_card = _make_style(Color(0.14, 0.08, 0.24, 0.96), Club.PRESTIGE, 10, 2, 10, 8, 4)
	_sb_asc_btn_ok = _make_style(Color(0.32, 0.16, 0.52, 0.98), Club.PRESTIGE, 8, 2, 10, 8, 3)
	_sb_asc_btn_no = _make_style(Color(0.10, 0.09, 0.16, 0.88), Color(0.34, 0.28, 0.44, 0.6), 8, 1, 10, 8, 0)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "ShopDrawerRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_panel = PanelContainer.new()
	_panel.name = "DrawerPanel"
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -(DRAWER_WIDTH + 10.0)
	_panel.offset_right = -10.0
	_panel.offset_top = 10.0
	_panel.offset_bottom = -10.0
	_panel.add_theme_stylebox_override("panel", _sb_drawer)
	_root.add_child(_panel)

	var main_v := VBoxContainer.new()
	main_v.add_theme_constant_override("separation", 6)
	_panel.add_child(main_v)

	_build_header_and_currencies(main_v)
	_build_controls_and_tabs(main_v)
	_build_scroll_catalog(main_v)

	for child: Node in _panel.find_children("*", "Button", true, false):
		var btn := child as Button
		Club.dress(btn, false, true)
		if btn.has_meta("purchase"):
			btn.add_theme_font_size_override("font_size", 14)
		if not btn.has_theme_stylebox_override("hover"):
			btn.add_theme_stylebox_override("hover", Club.box(Club.PANEL, Club.GOLD, 6, 4, 2))

	_select_buy_mode(EconomyStateScript.BUY_MODE_ONE)
	_select_tab("CREW")
	_build_preview_tooltip()
	_build_ascension_confirm_modal()


func _build_header_and_currencies(main_v: VBoxContainer) -> void:
	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 8)
	main_v.add_child(hdr_row)
	hdr_row.add_child(_make_icon("scrap", 24))

	var title_v := VBoxContainer.new()
	title_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_v.add_theme_constant_override("separation", 0)
	hdr_row.add_child(title_v)
	title_v.add_child(_make_label("THE DUGOUT", 20, Club.GOLD))
	title_v.add_child(_make_label("Live demolition · Crew active", 12, Club.INCOME))

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(60, 34)
	close_btn.focus_mode = Control.FOCUS_ALL
	close_btn.add_theme_font_size_override("font_size", 11)
	close_btn.add_theme_color_override("font_color", COL_TEXT)
	close_btn.add_theme_stylebox_override("normal", _sb_mode_off)
	close_btn.add_theme_stylebox_override("hover", _sb_mode_on)
	close_btn.pressed.connect(close_drawer)
	hdr_row.add_child(close_btn)

	var cur_panel := PanelContainer.new()
	cur_panel.add_theme_stylebox_override("panel", _make_style(Color(0.024, 0.036, 0.072, 0.94), COL_BORDER, 9, 1, 9, 5, 0))
	main_v.add_child(cur_panel)

	var cur_row := HBoxContainer.new()
	cur_row.add_theme_constant_override("separation", 8)
	cur_panel.add_child(cur_row)

	var scrap_hb := HBoxContainer.new()
	scrap_hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scrap_hb.add_theme_constant_override("separation", 5)
	scrap_hb.mouse_filter = Control.MOUSE_FILTER_PASS
	cur_row.add_child(scrap_hb)
	_scrap_box = scrap_hb
	scrap_hb.add_child(_make_icon("scrap", 20))

	var scrap_v := VBoxContainer.new()
	scrap_v.add_theme_constant_override("separation", 0)
	scrap_hb.add_child(scrap_v)
	_scrap_lbl = _make_label("0", 15, COL_GOLD)
	scrap_v.add_child(_scrap_lbl)
	_rate_lbl = _make_label("+0/s", 10, COL_GREEN)
	scrap_v.add_child(_rate_lbl)

	_shards_box = _make_cur_pill(cur_row, "core_shard", COL_MAGENTA)
	_shards_lbl = _shards_box.get_child(1) as Label
	_shards_box.visible = false

	_essence_box = _make_cur_pill(cur_row, "essence", COL_CYAN)
	_essence_lbl = _essence_box.get_child(1) as Label
	_essence_box.visible = false

	_permits_box = _make_cur_pill(cur_row, "permit", COL_GOLD)
	_permits_lbl = _permits_box.get_child(1) as Label
	_permits_box.visible = false

	_relics_box = _make_cur_pill(cur_row, "relic", COL_RELIC)
	_relics_lbl = _relics_box.get_child(1) as Label
	_relics_box.visible = false


func _build_controls_and_tabs(main_v: VBoxContainer) -> void:
	var ctrl_row := HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 4)
	main_v.add_child(ctrl_row)

	var modes: Array = [
		[EconomyStateScript.BUY_MODE_ONE, "x1"],
		[EconomyStateScript.BUY_MODE_TEN, "x10"],
		[EconomyStateScript.BUY_MODE_NEXT_MILESTONE, "NEXT"],
		[EconomyStateScript.BUY_MODE_MAX, "MAX"],
	]
	for pair: Variant in modes:
		var m_val: int = int(pair[0])
		var m_txt: String = str(pair[1])
		var mb := Button.new()
		mb.text = m_txt
		mb.custom_minimum_size = Vector2(44, 30)
		mb.focus_mode = Control.FOCUS_ALL
		mb.add_theme_font_size_override("font_size", 11)
		mb.pressed.connect(_select_buy_mode.bind(m_val))
		ctrl_row.add_child(mb)
		_mode_btns[m_val] = mb

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl_row.add_child(spacer)

	_farm_btn = Button.new()
	_farm_btn.text = "AUTO: ON"
	_farm_btn.custom_minimum_size = Vector2(104, 30)
	_farm_btn.focus_mode = Control.FOCUS_ALL
	_farm_btn.add_theme_font_size_override("font_size", 11)
	_farm_btn.add_theme_stylebox_override("normal", _sb_farm_auto)
	_farm_btn.add_theme_color_override("font_color", COL_GREEN)
	_farm_btn.pressed.connect(_on_farm_toggle_pressed)
	ctrl_row.add_child(_farm_btn)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 3)
	main_v.add_child(tab_row)

	for tab_key: String in EconomyCatalogScript.TABS:
		var tb := Button.new()
		tb.text = str(EconomyCatalogScript.TAB_LABELS.get(tab_key, tab_key))
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.custom_minimum_size = Vector2(0, 32)
		tb.focus_mode = Control.FOCUS_ALL
		tb.add_theme_font_size_override("font_size", 10)
		tb.pressed.connect(_select_tab.bind(tab_key))
		tab_row.add_child(tb)
		_tab_btns[tab_key] = tb


func _build_scroll_catalog(main_v: VBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	_scroll = scroll
	scroll.follow_focus = true
	scroll.focus_mode = Control.FOCUS_NONE
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main_v.add_child(scroll)

	var scroll_host := VBoxContainer.new()
	scroll_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_host.add_theme_constant_override("separation", 6)
	scroll.add_child(scroll_host)

	for tab_key: String in EconomyCatalogScript.TABS:
		var tv := VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_theme_constant_override("separation", 6)
		tv.visible = (tab_key == _active_tab)
		scroll_host.add_child(tv)
		_tab_containers[tab_key] = tv

		if tab_key == "ELEM":
			_elem_lock_card = _build_info_banner(tv, "essence", COL_CYAN, "ELEMENTAL MASTERY TREE", "LOCKED: Clear Stage 2 to unlock Elemental Essence!")
		elif tab_key == "REFINE":
			_refine_lock_card = _build_info_banner(tv, "refinery", COL_GOLD, "CURRENCY REFINERY & TRANSMUTER", "LOCKED: Clear Stage 1 to fire up the Smelter!")
		elif tab_key == "ASCEND":
			_build_ascension_card(tv)

		var cards_grid := _card_grid(tv)
		var added_syn_hdr: bool = false
		var added_rel_hdr: bool = false
		for entry: Dictionary in EconomyCatalogScript.get_tab_entries(tab_key):
			var sec: String = str(entry.get("section", ""))
			if tab_key == "BALLS_BAT" and sec == "SYNERGIES" and not added_syn_hdr:
				added_syn_hdr = true
				_build_info_banner(tv, "upg_synergy", COL_CYAN, "CROSS-SYNERGY CONTRACTS", "Multiply Crew, Piñata, Collapse & Cataclysm output!")
			elif tab_key == "ASCEND" and sec == "RELICS" and not added_rel_hdr:
				added_rel_hdr = true
				_relic_hdr_card = _build_info_banner(tv, "relic", COL_RELIC, "OBSIDIAN RELIC VAULT", "LOCKED: Ascend 1x & Clear Stage 4+ to earn Obsidian Relics")
				_relic_hdr_sub = _relic_hdr_card.get_meta("sub_label") as Label
			if tv.get_child(-1) != cards_grid:
				cards_grid = _card_grid(tv)
			_build_entry_card(cards_grid, entry)


func _build_preview_tooltip() -> void:
	_preview_tip = PanelContainer.new()
	_preview_tip.name = "UpgradePreviewTooltip"
	_preview_tip.anchor_left = 1.0
	_preview_tip.anchor_right = 1.0
	_preview_tip.anchor_top = 0.0
	_preview_tip.anchor_bottom = 0.0
	_preview_tip.offset_left = -748.0
	_preview_tip.offset_top = 110.0
	_preview_tip.offset_right = -436.0
	_preview_tip.offset_bottom = 350.0
	_preview_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_tip.add_theme_stylebox_override("panel", _make_style(Color(0.032, 0.048, 0.098, 0.96), COL_CYAN, 10, 2, 12, 9, 6))
	_preview_tip.visible = false
	_root.add_child(_preview_tip)

	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 4)
	pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_tip.add_child(pv)
	_prev_title_lbl = _make_label("Upgrade Preview", 14, COL_GOLD)
	pv.add_child(_prev_title_lbl)
	_prev_out_lbl = _make_label("Output: --", 12, COL_TEXT)
	_prev_out_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(_prev_out_lbl)
	_prev_payback_lbl = _make_label("Est. Payback: --", 11, COL_MUTED)
	pv.add_child(_prev_payback_lbl)
	_prev_eta_lbl = _make_label("Affordable: NOW!", 11, COL_GREEN)
	pv.add_child(_prev_eta_lbl)
	_prev_tier_lbl = _make_label("★ VISUAL EVOLUTION AT LV 10!", 12, COL_GOLD)
	_prev_tier_lbl.visible = false
	pv.add_child(_prev_tier_lbl)
	_prev_track_lbl = _make_label("", 11, COL_GOLD)
	_prev_track_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prev_track_lbl.visible = false
	pv.add_child(_prev_track_lbl)


func _build_ascension_confirm_modal() -> void:
	_asc_confirm_overlay = ColorRect.new()
	_asc_confirm_overlay.name = "AscensionConfirmModal"
	_asc_confirm_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_asc_confirm_overlay.color = Color(0.01, 0.02, 0.05, 0.78)
	_asc_confirm_overlay.visible = false
	_root.add_child(_asc_confirm_overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_asc_confirm_overlay.add_child(center)

	var modal := PanelContainer.new()
	modal.custom_minimum_size = Vector2(540, 0)
	modal.add_theme_stylebox_override("panel", _make_style(Color(0.05, 0.07, 0.14, 0.98), COL_GOLD, 14, 2, 24, 18, 12))
	center.add_child(modal)

	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 12)
	modal.add_child(mv)

	var mhdr := HBoxContainer.new()
	mhdr.alignment = BoxContainer.ALIGNMENT_CENTER
	mhdr.add_theme_constant_override("separation", 8)
	mv.add_child(mhdr)
	mhdr.add_child(_make_icon("permit", 28))
	mhdr.add_child(_make_label("CONFIRM GOLDEN BLUEPRINT ASCENSION", 18, COL_GOLD))

	_asc_confirm_body = _make_label("", 13, COL_TEXT)
	_asc_confirm_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mv.add_child(_asc_confirm_body)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 14)
	mv.add_child(btn_row)

	_asc_confirm_ok_btn = Club.button("CONFIRM ASCENSION", Vector2(210, 44), 15, true)
	_asc_confirm_ok_btn.pressed.connect(_on_ascend_confirmed)
	btn_row.add_child(_asc_confirm_ok_btn)

	var cancel_btn := Club.button("CANCEL", Vector2(140, 44), 15, false)
	cancel_btn.pressed.connect(_on_ascend_cancelled)
	btn_row.add_child(cancel_btn)


func _make_cur_pill(parent: HBoxContainer, icon_id: String, col: Color) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 3)
	hb.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(hb)
	hb.add_child(_make_icon(icon_id, 16))
	hb.add_child(_make_label("0", 12, col))
	return hb


func _build_info_banner(parent: VBoxContainer, icon_id: String, accent: Color, title: String, sub: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _make_style(accent.darkened(0.82), accent, 9, 1, 10, 7, 0))
	parent.add_child(p)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	p.add_child(h)
	h.add_child(_make_icon(icon_id, 24))
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 1)
	h.add_child(v)
	v.add_child(_make_label(title, 12, accent.lightened(0.22)))
	var sub_lbl := _make_label(sub, 10, COL_MUTED)
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(sub_lbl)
	p.set_meta("sub_label", sub_lbl)
	return p


func _build_ascension_card(parent: VBoxContainer) -> void:
	_asc_card = PanelContainer.new()
	_asc_card.add_theme_stylebox_override("panel", _sb_asc_card)
	parent.add_child(_asc_card)

	var av := VBoxContainer.new()
	av.add_theme_constant_override("separation", 5)
	_asc_card.add_child(av)

	var hdr_row := HBoxContainer.new()
	hdr_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr_row.add_theme_constant_override("separation", 8)
	av.add_child(hdr_row)
	hdr_row.add_child(_make_icon("permit", 22))
	hdr_row.add_child(_make_label("GOLDEN BLUEPRINT ASCENSION", 15, COL_GOLD))

	_asc_status_lbl = _make_label("LIFETIME SCRAP: 0 · ASCENSIONS: 0", 11, COL_TEXT)
	_asc_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_asc_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	av.add_child(_asc_status_lbl)

	_asc_bonus_lbl = _make_label("PERMANENT PERMIT BONUS: +0% -> +0%", 11, COL_CYAN)
	_asc_bonus_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_asc_bonus_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	av.add_child(_asc_bonus_lbl)

	_asc_btn = Button.new()
	_asc_btn.text = "NEED 100M MORE (Next 100M)"
	_asc_btn.custom_minimum_size = Vector2(0, 36)
	_asc_btn.clip_text = true
	_asc_btn.focus_mode = Control.FOCUS_ALL
	_asc_btn.add_theme_font_size_override("font_size", 12)
	_asc_btn.add_theme_color_override("font_color", Color.WHITE)
	_asc_btn.add_theme_stylebox_override("normal", _sb_asc_btn_no)
	_asc_btn.pressed.connect(_on_ascend_pressed)
	av.add_child(_asc_btn)


func _card_grid(parent: Control) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 1
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	parent.add_child(grid)
	return grid


func _activate_card(event: InputEvent, btn: Button) -> void:
	if event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		if not btn.disabled:
			btn.pressed.emit()


func _build_entry_card(parent: GridContainer, entry: Dictionary) -> void:
	var id: String = str(entry["id"])
	var accent: Color = entry.get("accent", COL_CYAN)
	var icon_id: String = str(entry.get("icon", "scrap"))
	var max_lv: int = int(entry.get("max_level", 0))
	var is_ref: bool = bool(entry.get("is_refinery", false))

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size.y = 118
	card.focus_mode = Control.FOCUS_ALL
	var frame := Panel.new()
	frame.add_theme_stylebox_override("panel", _card_ring)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.visible = false
	card.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card.focus_entered.connect(frame.show)
	card.focus_exited.connect(frame.hide)
	card.add_theme_stylebox_override("panel", _sb_card_normal)
	parent.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 8)
	card.add_child(stack)
	card.move_child(frame, -1)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(row)

	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(46, 46)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.add_theme_stylebox_override("panel", _make_style(Color(0.032, 0.044, 0.082, 0.96), accent, 8, 2, 5, 5, 0))
	row.add_child(badge)
	badge.add_child(_make_icon(icon_id, 32))

	var info_v := VBoxContainer.new()
	info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_v.add_theme_constant_override("separation", 2)
	row.add_child(info_v)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	info_v.add_child(title_row)

	var name_lbl := _make_label(str(entry.get("name", id)), 15, Club.PAPER)
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(name_lbl)

	var lv_lbl := _make_label("x0", 13, COL_MUTED)
	title_row.add_child(lv_lbl)

	var eta_lbl := _make_label("", 11, COL_CYAN)
	eta_lbl.visible = false
	title_row.add_child(eta_lbl)

	var desc_lbl := _make_label(str(entry.get("desc", "")), 13, Club.MUTED)
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_v.add_child(desc_lbl)

	var ms_fill: ColorRect = null
	var ms_lbl: Label = null
	if max_lv == 0 and not is_ref:
		var ms_row := HBoxContainer.new()
		ms_row.add_theme_constant_override("separation", 6)
		info_v.add_child(ms_row)

		var ms_bg := ColorRect.new()
		ms_bg.custom_minimum_size = Vector2(128.0, 5.0)
		ms_bg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ms_bg.color = Color(0.11, 0.14, 0.22, 0.92)
		ms_row.add_child(ms_bg)

		ms_fill = ColorRect.new()
		ms_fill.size = Vector2(0.0, 5.0)
		ms_fill.color = accent
		ms_bg.add_child(ms_fill)

		ms_lbl = _make_label("0/10 -> 2x", 10, accent.lightened(0.18))
		ms_row.add_child(ms_lbl)

	var track_lbl := _make_label("", 10, COL_GOLD)
	track_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	track_lbl.visible = false
	info_v.add_child(track_lbl)

	var buy_btn := Button.new()
	buy_btn.text = "+1\n450 SCR"
	buy_btn.custom_minimum_size = Vector2(106, 42)
	buy_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	buy_btn.focus_mode = Control.FOCUS_NONE
	buy_btn.set_meta("purchase", true)
	card.gui_input.connect(_activate_card.bind(buy_btn))
	card.focus_entered.connect(func() -> void:
		_scroll.ensure_control_visible(card)
		_show_upgrade_preview(id)
	)
	card.focus_exited.connect(_hide_upgrade_preview.bind(id))
	card.mouse_entered.connect(_show_upgrade_preview.bind(id))
	card.mouse_exited.connect(_hide_upgrade_preview.bind(id))
	buy_btn.add_theme_font_size_override("font_size", 10)
	buy_btn.add_theme_color_override("font_color", Color.WHITE)
	buy_btn.add_theme_color_override("font_disabled_color", COL_MUTED)
	buy_btn.add_theme_stylebox_override("normal", _sb_btn_buy_no)
	buy_btn.add_theme_stylebox_override("disabled", _sb_btn_buy_no)
	buy_btn.pressed.connect(_on_buy_pressed.bind(id))
	buy_btn.button_down.connect(_on_buy_down.bind(id))
	buy_btn.button_up.connect(_on_buy_up)
	buy_btn.mouse_exited.connect(_on_buy_up)
	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 5)
	stack.add_child(action_row)
	buy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_row.add_child(buy_btn)

	var mini_btns: Dictionary = _build_card_pin_queue_btns(action_row, id, is_ref, str(entry.get("tab", "")))
	_cards[id] = {
		"panel": card,
		"lv_lbl": lv_lbl,
		"eta_lbl": eta_lbl,
		"buy_btn": buy_btn,
		"pin_btn": mini_btns["pin_btn"],
		"q_btn": mini_btns["q_btn"],
		"ms_fill": ms_fill,
		"ms_lbl": ms_lbl,
		"track_lbl": track_lbl,
	}


func _build_card_pin_queue_btns(action_row: HBoxContainer, id: String, is_ref: bool, tab_key: String) -> Dictionary:
	if is_ref or tab_key == "ASCEND":
		return {"pin_btn": null, "q_btn": null}
	var pin_btn := Button.new()
	pin_btn.text = "PIN"
	pin_btn.tooltip_text = "Pin upgrade to HUD tracker (max 2)"
	pin_btn.custom_minimum_size = Vector2(44, 38)
	pin_btn.focus_mode = Control.FOCUS_NONE
	pin_btn.add_theme_font_size_override("font_size", 10)
	pin_btn.add_theme_color_override("font_color", COL_MUTED)
	pin_btn.add_theme_stylebox_override("normal", _sb_mini_off)
	pin_btn.pressed.connect(func() -> void: upgrade_pin_toggled.emit(id))
	action_row.add_child(pin_btn)

	var q_btn := Button.new()
	q_btn.text = "+Q"
	q_btn.tooltip_text = "Append to Auto-Foreman Purchase Queue"
	q_btn.custom_minimum_size = Vector2(38, 38)
	q_btn.focus_mode = Control.FOCUS_NONE
	q_btn.add_theme_font_size_override("font_size", 10)
	q_btn.add_theme_color_override("font_color", COL_CYAN)
	q_btn.add_theme_stylebox_override("normal", _sb_mini_off)
	q_btn.pressed.connect(func() -> void: upgrade_queue_added.emit(id))
	action_row.add_child(q_btn)
	return {"pin_btn": pin_btn, "q_btn": q_btn}


func _make_icon(icon_id: String, sz: int) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = IconFactoryScript.get_icon(icon_id)
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(sz, sz)
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


func _make_style(
	bg: Color,
	border: Color,
	radius: int,
	border_w: int,
	pad_x: int,
	pad_y: int,
	shadow_sz: int = 0
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	if shadow_sz > 0:
		sb.shadow_size = shadow_sz
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
		sb.shadow_offset = Vector2(0, 3)
	return sb
