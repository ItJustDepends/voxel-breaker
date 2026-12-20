class_name HudController
extends CanvasLayer

const Club := preload("res://scripts/ui/clubhouse.gd")

## Live in-game HUD orchestrator (Top Bar, 5-Currency Strip, Crosshair, ContractCard, FloatingPopups).
## Overlays/callouts live in HudOverlays; zero per-frame allocations.

const BigNum := preload("res://scripts/incremental/big_num.gd")
const FloatingPopupsScript := preload("res://scripts/ui/floating_popups.gd")
const IF := preload("res://scripts/ui/icon_factory.gd")
const HO := preload("res://scripts/ui/hud_overlays.gd")
const ContractCardScript := preload("res://scripts/ui/contract_card.gd")

signal play_requested
signal next_stage_requested
signal restart_requested
signal settings_requested
signal guide_requested(page: int)
signal shop_requested
signal contract_accept_requested(contract_id: String)
signal contract_skip_requested

const MAX_CORE_PIPS: int = 12
const MAX_ELEM_PIPS: int = 6
const EXTRA_CUR_IDS: PackedStringArray = ["shards", "essence", "permits", "relics"]

const COL_BG := Color(0.042, 0.056, 0.105, 0.90)
const COL_BORDER := Color(0.24, 0.44, 0.68, 0.76)
const COL_CYAN := Color(0.22, 0.92, 1.0, 1.0)
const COL_GOLD := Color(1.0, 0.82, 0.24, 1.0)
const COL_ORANGE := Color(1.0, 0.48, 0.14, 1.0)
const COL_FIRE := Color(1.0, 0.36, 0.10, 1.0)
const COL_FROST := Color(0.42, 0.94, 1.0, 1.0)
const COL_LIGHTNING := Color(0.84, 0.56, 1.0, 1.0)
const COL_POISON := Color(0.32, 0.96, 0.36, 1.0)
const COL_MAGENTA := Color(1.0, 0.26, 0.72, 1.0)
const COL_GREEN := Color(0.28, 0.95, 0.56, 1.0)
const COL_TEXT := Color(0.96, 0.97, 1.0, 1.0)
const COL_MUTED := Color(0.65, 0.75, 0.88, 1.0)

var _root: Control
var _popups: FloatingPopupsScript
var _overlays: HO
var _contract_card: ContractCardScript
var _top_bar: MarginContainer
var _scrap_box: Control
var _scrap_val: Label
var _scrap_rate_val: Label
var _cur_boxes: Dictionary = {}
var _cur_vals: Dictionary = {}
var _cur_last_vis: Dictionary = {}
var _cur_last_str: Dictionary = {}
var _combo_pill: PanelContainer
var _combo_label: Label
var _balls_icon: TextureRect
var _balls_label: Label
var _rally_fill: ColorRect
var _rally_label: Label
var _stage_label: Label
var _cores_pill: PanelContainer
var _cores_label: Label
var _core_pips: Array[TextureRect] = []
var _structure_label: Label
var _frenzy_panel: PanelContainer
var _frenzy_label: Label
var _frenzy_fill: ColorRect
var _shop_btn: Button
var _weapon_icon: TextureRect
var _weapon_label: Label
var _meteor_pips: Array[Panel] = []
var _weapon_panel: PanelContainer
var _elem_panel: PanelContainer
var _elem_icon: TextureRect
var _elem_label: Label
var _elem_pips: Array[Panel] = []
var _dash_panel: PanelContainer
var _dash_label: Label
var _clone_panel: PanelContainer
var _clone_label: Label
var _tempo_panel: PanelContainer
var _tempo_label: Label
var _crosshair_root: Control
var _xhair_top: ColorRect
var _xhair_bottom: ColorRect
var _xhair_left: ColorRect
var _xhair_right: ColorRect
var _xhair_dot: ColorRect
var _xhair_hit_label: Label
var _xhair_charge_row: HBoxContainer
var _xhair_charge_pips: Array[ColorRect] = []
var _xhair_charge_bg: Panel
var _xhair_charge_fill: ColorRect
var _xhair_charge_lbl: Label
var _xhair_hit_timer: float = 0.0
var _xhair_hit_active: bool = false
var _xhair_bloom: float = 0.0
var _tex: Dictionary = {}
var _sb: Dictionary = {}
var _c: Dictionary = {}
var _cached_stage_upper: String = "ARENA"
var _tooltip_accum: float = 0.0
var _pulse_time: float = 0.0
var _upgrade_ready: bool = false
var _shop_open_state: bool = false
var _cores_flash_timer: float = 0.0
var _cores_flashing: bool = false
var _focus_blocked: bool = false


func _ready() -> void:
	layer = 10
	_build_cached_styles()
	_build_ui()


func _build_cached_styles() -> void:
	for k: String in ["core_pip_on", "core_pip_off", "ball_standard", "ball_fire", "ball_frost", "ball_lightning", "poison", "ball_meteor", "ball_multi", "bat"]:
		_tex[k] = IF.get_icon(k)
	var ms := HO.make_style; var tr := Color.TRANSPARENT
	_sb = {
		"wep_n": ms.call(COL_BG, COL_BORDER, 9, 2, 10, 5, 3), "wep_m": ms.call(Color(0.22, 0.09, 0.04, 0.94), COL_ORANGE, 9, 2, 10, 5, 4),
		"pip_0": ms.call(Color(0.2, 0.25, 0.35, 0.72), tr, 3, 0, 0, 0), "pip_g": ms.call(COL_GOLD, tr, 3, 0, 0, 0), "pip_o": ms.call(COL_ORANGE, tr, 3, 0, 0, 0),
		"el_0": ms.call(COL_BG, COL_BORDER, 9, 2, 9, 5, 3), "el_f": ms.call(Color(0.22, 0.07, 0.03, 0.94), COL_FIRE, 9, 2, 9, 5, 4),
		"el_i": ms.call(Color(0.04, 0.16, 0.24, 0.94), COL_FROST, 9, 2, 9, 5, 4), "el_l": ms.call(Color(0.15, 0.06, 0.26, 0.94), COL_LIGHTNING, 9, 2, 9, 5, 4),
		"el_p": ms.call(Color(0.04, 0.2, 0.08, 0.94), COL_POISON, 9, 2, 9, 5, 4),
		"ep_f": ms.call(COL_FIRE, tr, 3, 0, 0, 0), "ep_i": ms.call(COL_FROST, tr, 3, 0, 0, 0), "ep_l": ms.call(COL_LIGHTNING, tr, 3, 0, 0, 0), "ep_p": ms.call(COL_POISON, tr, 3, 0, 0, 0),
		"dsh_1": ms.call(Color(0.05, 0.17, 0.25, 0.92), COL_CYAN, 8, 2, 9, 4, 2), "dsh_0": ms.call(Color(0.06, 0.08, 0.14, 0.8), Color(0.25, 0.32, 0.45, 0.55), 8, 1, 9, 4),
		"tmp_a": ms.call(Color(0.2, 0.1, 0.04, 0.9), COL_GOLD, 8, 1, 9, 4, 2), "tmp_b": ms.call(Color(0.04, 0.15, 0.16, 0.9), COL_GREEN, 8, 1, 9, 4, 2), "tmp_c": ms.call(Color(0.08, 0.09, 0.22, 0.9), COL_LIGHTNING, 8, 1, 9, 4, 2),
		"sh_1": ms.call(Color(0.06, 0.3, 0.17, 0.98), COL_GREEN, 9, 2, 10, 5, 4), "sh_1h": ms.call(Color(0.11, 0.44, 0.24, 1.0), Color.WHITE, 9, 2, 10, 5, 5),
		"sh_0": ms.call(Color(0.06, 0.1, 0.19, 0.94), COL_CYAN, 9, 2, 10, 5, 3), "sh_0h": ms.call(Color(0.1, 0.2, 0.34, 0.98), Color.WHITE, 9, 2, 10, 5, 4),
		"frnz": ms.call(Color(0.24, 0.16, 0.02, 0.94), COL_GOLD, 10, 2, 14, 5, 5),
	}

func _process(delta: float) -> void:
	_pulse_time += delta; _tooltip_accum += delta
	if _xhair_hit_timer > 0.0:
		_xhair_hit_timer = maxf(0.0, _xhair_hit_timer - delta)
		if not _xhair_hit_active: _xhair_hit_label.visible = true; _xhair_hit_active = true
		_xhair_hit_label.modulate.a = clampf(_xhair_hit_timer / 0.18, 0.0, 1.0)
	elif _xhair_hit_active: _xhair_hit_label.visible = false; _xhair_hit_active = false
	if _xhair_bloom > 0.01:
		_xhair_bloom = maxf(0.0, _xhair_bloom - delta * 6.5); _apply_crosshair_gap(6.0 + _xhair_bloom * 8.0)
	if _shop_btn != null and _upgrade_ready:
		var g: float = 0.86 + 0.14 * sin(_pulse_time * 6.0); _shop_btn.modulate = Color(g, 1.0, g, 1.0)
	elif _shop_btn != null and _shop_btn.modulate != Color.WHITE: _shop_btn.modulate = Color.WHITE
	if _cores_flash_timer > 0.0:
		_cores_flash_timer = maxf(0.0, _cores_flash_timer - delta)
		_cores_pill.modulate = Color.WHITE.lerp(COL_GOLD, (_cores_flash_timer / 0.35) * 0.65); _cores_flashing = true
	elif _cores_flashing and _cores_pill != null: _cores_pill.modulate = Color.WHITE; _cores_flashing = false

func update_floating_popups(camera: Camera3D, delta: float) -> void:
	if _popups != null: _popups.step_and_project(camera, delta)

func set_shop_open_state(open: bool) -> void:
	_shop_open_state = open
	if _overlays != null:
		_overlays.visible = not open
	if _shop_open_state and _crosshair_root != null: _crosshair_root.visible = false; _c["xh_vis"] = 0

func set_focus_blocked(blocked: bool) -> void:
	_focus_blocked = blocked
	if _crosshair_root != null and _focus_blocked: _crosshair_root.visible = false; _c["xh_vis"] = 0
	if not _focus_blocked and _overlays != null: _overlays.focus_active_button(int(_c.get("phase", -1)))

func refresh_steam_status() -> void:
	if _overlays != null: _overlays.refresh_steam_status()

func show_achievement_toast(achievement_id: String) -> void:
	if _overlays != null: _overlays.show_achievement_toast(achievement_id)

func show_offline_banner(seconds: float, scrap_earned: float) -> void:
	if _overlays != null: _overlays.show_offline_banner(seconds, scrap_earned)

func show_currency_unlock_banner(display_name: String, icon_id: String, desc: String, accent: Color = COL_GOLD) -> void:
	if _overlays != null: _overlays.show_currency_unlock_banner(display_name, icon_id, desc, accent)

func show_stage_banner(stage_num: int, stage_title_upper: String, core_count: int) -> void:
	if _overlays != null: _overlays.show_stage_banner(stage_num, stage_title_upper, core_count)

func show_tempo_toast(code: String, label: String, preset: int) -> void:
	var col: Color = COL_GOLD if preset == VoxelTypes.TempoPreset.FAST else (COL_LIGHTNING if preset == VoxelTypes.TempoPreset.DELIBERATE else COL_GREEN)
	trigger_callout("TEMPO %s: %s" % [code, label], col, 4, 1.1)

func trigger_callout(text: String, color: Color, priority: int = 1, duration: float = 0.95) -> void:
	if _overlays != null: _overlays.trigger_callout(text, color, priority, duration)

func get_contract_card() -> ContractCardScript:
	return _contract_card

func _trigger_hit_confirm(color: Color) -> void:
	if _xhair_hit_label == null: return
	_xhair_hit_label.add_theme_color_override("font_color", color)
	_xhair_hit_timer = 0.22; _xhair_hit_label.visible = true; _xhair_hit_label.modulate.a = 1.0; _xhair_hit_active = true


# --- Per-Frame Sim Sync ---

func update_from_sim(sim: GameSim, events: Array[Dictionary]) -> void:
	if sim == null or _root == null: return
	var econ: Variant = sim.get("economy") if "economy" in sim else null
	var rem_cores: int = sim.grid.remaining_cores if sim.grid != null else 0
	var tot_cores: int = sim.grid.total_cores if sim.grid != null else 0
	var rem_destr: int = sim.grid.remaining_destructible if sim.grid != null else 0
	var plot_tier: int = int(sim.grid.get("plot_tier")) if (sim.grid != null and "plot_tier" in sim.grid) else 0
	if not events.is_empty() and _overlays != null:
		for ev: Dictionary in events:
			var et: String = str(ev.get("type", ""))
			if et == "bat_hit" or et == "hazard_parried": _xhair_bloom = 1.0
			if et == "brick_break" and int(ev.get("kind", 0)) == VoxelTypes.BrickKind.CORE: _cores_flash_timer = 0.35
			if (et == "contract_settled" or et == "contract_complete") and _contract_card != null:
				_contract_card.show_payout_banner(str(ev.get("title", "")), float(ev.get("bonus_scrap", 0.0)))
			var hcol: Color = _overlays.handle_event_callout(ev, rem_cores, plot_tier, _popups)
			if hcol.a > 0.01: _trigger_hit_confirm(hcol)
	var phase: int = sim.phase; _c["phase"] = phase
	var show_hud_i: int = 1 if phase != VoxelTypes.GamePhase.TITLE else 0
	if show_hud_i != int(_c.get("hud_vis", -1)): _c["hud_vis"] = show_hud_i; _top_bar.visible = (show_hud_i == 1)
	var is_live: bool = (phase == VoxelTypes.GamePhase.SERVE or phase == VoxelTypes.GamePhase.PLAYING or phase == VoxelTypes.GamePhase.EXPANDING)
	var show_xh: int = 1 if (not _focus_blocked and not _shop_open_state and is_live) else 0
	if show_xh != int(_c.get("xh_vis", -1)): _c["xh_vis"] = show_xh; _crosshair_root.visible = (show_xh == 1)
	if sim.swing_phase == VoxelTypes.SwingPhase.ACTIVE and _xhair_bloom < 0.75: _xhair_bloom = 0.75; _apply_crosshair_gap(6.0 + _xhair_bloom * 8.0)
	_sync_charge_meter(sim)
	var scrap_val_num: float = _sync_currency_bar(sim, econ)
	_sync_combat_and_stage(sim, econ, rem_cores, tot_cores, rem_destr, plot_tier, phase, is_live, scrap_val_num, int(econ.get("core_shards")) if econ != null else 0)

func _sync_charge_meter(sim: GameSim) -> void:
	var cr: float = clampf(float(sim.get("charge_ratio")) if "charge_ratio" in sim else 0.0, 0.0, 1.0)
	var pct: int = int(roundf(cr * 100.0))
	if pct == int(_c.get("chg_pct", -1)): return
	_c["chg_pct"] = pct; var show_bar: bool = (cr > 0.02)
	_xhair_charge_bg.visible = show_bar; _xhair_charge_lbl.visible = show_bar
	if show_bar:
		_xhair_charge_fill.size.x = 76.0 * cr
		var col: Color = COL_GOLD if cr >= 0.85 else (COL_ORANGE if cr >= 0.45 else COL_CYAN)
		_xhair_charge_fill.color = col; _xhair_charge_lbl.text = "CATACLYSM!" if cr >= 0.85 else ("POWER SWING" if cr >= 0.45 else "CHARGING"); _fc(_xhair_charge_lbl, col)


func _sync_currency_bar(sim: GameSim, econ: Variant) -> float:
	var ledger: Variant = econ.get("ledger") if (econ != null and "ledger" in econ) else null
	var scrap_val_num: float = float(econ.get("scrap")) if econ != null else float(sim.score)
	var rate_val_num: float = float(econ.get("ema_scrap_per_sec")) if econ != null else 0.0

	var s_str: String = BigNum.fmt(scrap_val_num)
	if s_str != str(_c.get("scr_s", "")): _c["scr_s"] = s_str; _scrap_val.text = s_str
	var r_str: String = BigNum.fmt_rate(rate_val_num)
	if r_str != str(_c.get("rat_s", "")): _c["rat_s"] = r_str; _scrap_rate_val.text = r_str
	var refresh_tips: bool = (ledger != null and _tooltip_accum >= 0.5)
	if refresh_tips: _tooltip_accum = 0.0; _scrap_box.tooltip_text = HO.format_currency_tooltip(ledger, "scrap")
	for cid: String in EXTRA_CUR_IDS:
		var bal: float = float(ledger.call("get_balance", cid)) if ledger != null else (float(econ.get("core_shards")) if (cid == "shards" and econ != null) else 0.0)
		var vis_i: int = 1 if ((ledger != null and bool(ledger.call("is_unlocked", cid))) or bal > 0.0) else 0
		if vis_i != int(_cur_last_vis.get(cid, -1)): _cur_last_vis[cid] = vis_i; (_cur_boxes[cid] as Control).visible = (vis_i == 1)
		var b_str: String = BigNum.fmt(bal) if cid == "essence" else ("%d" % int(round(bal)))
		if b_str != str(_cur_last_str.get(cid, "")): _cur_last_str[cid] = b_str; (_cur_vals[cid] as Label).text = b_str
		if refresh_tips and vis_i == 1: (_cur_boxes[cid] as Control).tooltip_text = HO.format_currency_tooltip(ledger, cid)
	return scrap_val_num

func _sync_combat_and_stage(sim: GameSim, econ: Variant, rem_cores: int, tot_cores: int, rem_destr: int, plot_tier: int, phase: int, is_live: bool, scrap_val_num: float, shards_num: int) -> void:
	if sim.combo != int(_c.get("cmb", -1)):
		_c["cmb"] = sim.combo; _combo_pill.visible = (sim.combo >= 2)
		if sim.combo >= 2:
			_combo_label.text = "x%d" % sim.combo
			var ig: int = 1 if sim.combo >= 10 else 0
			if ig != int(_c.get("cmb_g", -1)): _c["cmb_g"] = ig; _fc(_combo_label, COL_GOLD if ig == 1 else COL_CYAN)
	var active_elem: int = VoxelTypes.Element.NONE; var active_charges: int = 0
	var pb: VoxelTypes.BallState = sim.ball
	if pb != null and pb.active and pb.element != VoxelTypes.Element.NONE and pb.elem_charges > 0:
		active_elem = pb.element; active_charges = pb.elem_charges
	elif sim.player != null and sim.player.state.bat_element != VoxelTypes.Element.NONE and sim.player.state.bat_elem_swings > 0:
		active_elem = sim.player.state.bat_element; active_charges = sim.player.state.bat_elem_swings
	var max_b: int = int(econ.call("get_effective_max_balls")) if (econ != null and econ.has_method("get_effective_max_balls")) else VoxelTypes.MAX_BALLS
	if sim.active_ball_count != int(_c.get("ab", -1)) or max_b != int(_c.get("mb", -1)):
		_c["ab"] = sim.active_ball_count; _c["mb"] = max_b; _balls_label.text = "%d / %d" % [sim.active_ball_count, max_b]
	var bkey: int = (100 if sim.meteor_active else 0) + (20 if sim.active_ball_count >= 2 else 0) + active_elem
	if bkey != int(_c.get("bik", -1)): _c["bik"] = bkey; _balls_icon.texture = _pick_ball_texture(sim.meteor_active, active_elem, sim.active_ball_count)
	var rv: float = float(econ.get("rally_fever")) if econ != null else 1.0
	var rt: int = int(roundf(rv * 10.0))
	if rt != int(_c.get("rt", -1)):
		_c["rt"] = rt; _rally_fill.size.x = 114.0 * clampf((rv - 1.0) / 9.0, 0.0, 1.0); _rally_label.text = "FEVER %.1fx" % rv
		var rc: Color = COL_GOLD if rv >= 5.0 else (COL_ORANGE if rv >= 2.5 else COL_CYAN)
		_rally_fill.color = rc; _fc(_rally_label, rc)
	var upg_b: bool = bool(econ.call("has_any_affordable_upgrade")) if (econ != null and econ.has_method("has_any_affordable_upgrade")) else false
	var upg_i: int = 1 if upg_b else 0
	if upg_i != int(_c.get("upg", -1)):
		_c["upg"] = upg_i; _upgrade_ready = upg_b; _shop_btn.text = "UPGRADE!\nTab / Y" if upg_b else "SHOP\nTab / Y"
		_shop_btn.add_theme_stylebox_override("normal", _sb["sh_1"] if upg_b else _sb["sh_0"])
		_shop_btn.add_theme_stylebox_override("hover", _sb["sh_1h"] if upg_b else _sb["sh_0h"])
		_fc(_shop_btn, Color.WHITE if upg_b else COL_CYAN)
	var snum: int = int(sim.get("stage_number")) if "stage_number" in sim else (sim.stage_index + 1)
	var mtier: int = int(sim.get("material_tier")) if "material_tier" in sim else 1
	var s_chg: bool = (snum != int(_c.get("sn", -1)) or plot_tier != int(_c.get("pt", -1)) or mtier != int(_c.get("mt", -1)) or sim.stage_name != str(_c.get("st_n", "")))
	if s_chg:
		_c["sn"] = snum; _c["pt"] = plot_tier; _c["mt"] = mtier; _c["st_n"] = sim.stage_name
		_cached_stage_upper = sim.stage_name.to_upper() if not sim.stage_name.is_empty() else "ARENA"
		_stage_label.text = "T%d   /   STAGE %d   ·   %s" % [plot_tier, snum, _cached_stage_upper]
	var dtot: int = maxi(1, tot_cores)
	if rem_cores != int(_c.get("rc", -1)) or dtot != int(_c.get("tc", -1)):
		if int(_c.get("rc", -1)) > 0 and rem_cores < int(_c.get("rc", -1)): _cores_flash_timer = 0.35
		_c["rc"] = rem_cores; _c["tc"] = dtot; _cores_label.text = "CORES %d/%d" % [rem_cores, dtot]
		var ptot: int = mini(dtot, _core_pips.size())
		var lit: int = clampi(int(ceil(float(rem_cores) * float(ptot) / float(dtot))), 0, ptot) if dtot > _core_pips.size() else rem_cores
		for i: int in range(_core_pips.size()):
			_core_pips[i].visible = (i < ptot)
			if i < ptot: _core_pips[i].texture = _tex["core_pip_on"] if i < lit else _tex["core_pip_off"]
	var idestr: int = maxi(1, sim.initial_destructible)
	if rem_destr != int(_c.get("rd", -1)) or idestr != int(_c.get("id", -1)):
		_c["rd"] = rem_destr; _c["id"] = idestr
		_structure_label.text = "STRUCTURE %d%%  ·  %s VOXELS" % [clampi(int(roundf((float(rem_destr) / float(idestr)) * 100.0)), 0, 100), BigNum.fmt(float(rem_destr))]
	_sync_frenzy_and_right(sim, econ, active_elem, active_charges)
	if _contract_card != null:
		var c_obj: Variant = sim.get("contracts") if "contracts" in sim else null
		_contract_card.update_from_snapshot(c_obj.call("get_ui_snapshot") if (c_obj != null and c_obj.has_method("get_ui_snapshot")) else {}, is_live, _shop_open_state)
	if _overlays != null:
		_overlays.sync_phase_and_cues(phase, sim.sweet_spot_imminent, snum, _cached_stage_upper, dtot, s_chg, is_live, _focus_blocked or _shop_open_state, sim, scrap_val_num, shards_num)

func _sync_frenzy_and_right(sim: GameSim, econ: Variant, active_elem: int, active_charges: int) -> void:
	var has_f: bool = false; var f_txt: String = ""; var f_frac: float = 0.0
	if econ != null:
		var fr: Variant = econ.get("active_frenzies")
		if fr is Array and not (fr as Array).is_empty():
			var f0: Dictionary = (fr as Array)[0]; var rem_t: float = float(f0.get("remaining", 0.0))
			if rem_t > 0.0:
				has_f = true; f_frac = clampf(rem_t / maxf(1.0, float(f0.get("duration", 30.0))), 0.0, 1.0)
				f_txt = "%s  %.1fs" % [_frenzy_name(int(f0.get("type", 0))), rem_t]
	var fvi: int = 1 if has_f else 0
	if fvi != int(_c.get("fv", -1)): _c["fv"] = fvi; _frenzy_panel.visible = has_f
	if has_f:
		if f_txt != str(_c.get("ft", "")): _c["ft"] = f_txt; _frenzy_label.text = f_txt
		_frenzy_fill.size.x = 240.0 * f_frac
	var mi: int = 1 if sim.meteor_active else 0
	if mi != int(_c.get("mi", -1)):
		_c["mi"] = mi; _c["st"] = -1; _weapon_icon.texture = _tex["ball_meteor"] if sim.meteor_active else _tex["bat"]
		_weapon_label.text = "METEOR!" if sim.meteor_active else "SLUGGER"
		_fc(_weapon_label, COL_ORANGE if sim.meteor_active else COL_TEXT); _psb(_weapon_panel, "wep_m" if sim.meteor_active else "wep_n")
	var st: int = clampi(sim.sweet_spot_streak, 0, 3)
	if st != int(_c.get("st", -1)):
		_c["st"] = st
		for i: int in range(_meteor_pips.size()): _psb(_meteor_pips[i], "pip_o" if sim.meteor_active else ("pip_g" if i < st else "pip_0"))
	if active_elem != int(_c.get("el", -1)) or active_charges != int(_c.get("ec", -1)):
		_c["el"] = active_elem; _c["ec"] = active_charges; _update_element_ui(active_elem, active_charges)
	var xk: int = (10 if sim.meteor_active else 0) + active_elem
	if xk != int(_c.get("xk", -1)):
		_c["xk"] = xk; var xc: Color = COL_ORANGE if sim.meteor_active else _element_color(active_elem)
		_xhair_top.color = xc; _xhair_bottom.color = xc; _xhair_left.color = xc; _xhair_right.color = xc; _xhair_dot.color = Color.WHITE
	var dcd: float = sim.player.state.dash_cooldown if sim.player != null else 0.0
	var dt: int = 0 if dcd <= 0.001 else int(ceil(dcd * 10.0))
	if dt != int(_c.get("dt", -2)):
		_c["dt"] = dt; _dash_label.text = "DASH READY" if dt == 0 else ("DASH %.1fs" % (float(dt) * 0.1))
		_fc(_dash_label, COL_CYAN if dt == 0 else COL_MUTED); _psb(_dash_panel, "dsh_1" if dt == 0 else "dsh_0")
	if _clone_panel != null and econ != null and econ.has_method("get_echo_clone_params"):
		var ep: Dictionary = econ.call("get_echo_clone_params"); var unlocked: bool = bool(ep.get("unlocked", false))
		var ev_i: int = 1 if unlocked else 0
		if ev_i != int(_c.get("cl_v", -1)): _c["cl_v"] = ev_i; _clone_panel.visible = unlocked
		if unlocked:
			var c_cd: float = float(sim.get("echo_clone_cooldown")) if "echo_clone_cooldown" in sim else 0.0
			var c_act: int = int(sim.get("active_echo_clone_count")) if "active_echo_clone_count" in sim else 0
			var c_max: int = int(ep.get("max_clones", 1))
			var ct: int = (0 if c_cd <= 0.01 else int(ceil(c_cd * 10.0))) * 100 + c_act * 10 + c_max
			if ct != int(_c.get("cl_t", -1)):
				_c["cl_t"] = ct; var rdy: bool = (c_cd <= 0.01 and c_act < c_max)
				_clone_label.text = ("CLONE [Q] %d/%d" % [c_act, c_max]) if rdy else ("CLONE %.1fs" % c_cd if c_cd > 0.01 else "CLONE MAX %d/%d" % [c_act, c_max])
				_fc(_clone_label, COL_CYAN if rdy else COL_MUTED); _psb(_clone_panel, "dsh_1" if rdy else "dsh_0")
	if sim.tempo_preset != int(_c.get("tp", -1)) and sim.tempo != null:
		_c["tp"] = sim.tempo_preset; _tempo_label.text = "%s · %s [F1-F3]" % [sim.tempo.code, sim.tempo.label]
		var is_a: bool = sim.tempo_preset == VoxelTypes.TempoPreset.FAST; var is_c: bool = sim.tempo_preset == VoxelTypes.TempoPreset.DELIBERATE
		_fc(_tempo_label, COL_GOLD if is_a else (COL_LIGHTNING if is_c else COL_GREEN))
		_psb(_tempo_panel, "tmp_a" if is_a else ("tmp_c" if is_c else "tmp_b"))

func _update_element_ui(elem: int, charges: int) -> void:
	var pip_k: String = "pip_0"; var pan_k: String = "el_0"; var txt: String = "NEUTRAL"; var col: Color = COL_MUTED; var tex: ImageTexture = _tex["ball_standard"]
	if elem == VoxelTypes.Element.FIRE: tex = _tex["ball_fire"]; txt = "FIRE"; col = COL_FIRE; pan_k = "el_f"; pip_k = "ep_f"
	elif elem == VoxelTypes.Element.FROST: tex = _tex["ball_frost"]; txt = "FROST"; col = COL_FROST; pan_k = "el_i"; pip_k = "ep_i"
	elif elem == VoxelTypes.Element.LIGHTNING: tex = _tex["ball_lightning"]; txt = "SHOCK"; col = COL_LIGHTNING; pan_k = "el_l"; pip_k = "ep_l"
	elif elem == 4: tex = _tex["poison"]; txt = "POISON"; col = COL_POISON; pan_k = "el_p"; pip_k = "ep_p"
	_elem_icon.texture = tex; _elem_label.text = txt; _fc(_elem_label, col); _psb(_elem_panel, pan_k)
	var cc: int = clampi(charges, 0, MAX_ELEM_PIPS); var ec: Color = _element_color(elem)
	for i: int in range(_elem_pips.size()): _psb(_elem_pips[i], pip_k if i < cc else "pip_0")
	_xhair_charge_row.visible = (elem != VoxelTypes.Element.NONE and cc > 0)
	for i: int in range(_xhair_charge_pips.size()): _xhair_charge_pips[i].visible = (i < cc); _xhair_charge_pips[i].color = ec

func _fc(c: Control, col: Color) -> void:
	c.add_theme_color_override("font_color", col)

func _psb(c: Control, key: String) -> void:
	c.add_theme_stylebox_override("panel", _sb[key])


func _apply_crosshair_gap(gap: float) -> void:
	_xhair_top.position = Vector2(-1.0, -gap - 7.0)
	_xhair_bottom.position = Vector2(-1.0, gap)
	_xhair_left.position = Vector2(-gap - 7.0, -1.0)
	_xhair_right.position = Vector2(gap, -1.0)


# --- UI Construction ---

func _build_ui() -> void:
	_root = Control.new(); _root.name = "HudRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); _root.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(_root)
	_popups = FloatingPopupsScript.new(); _popups.name = "FloatingPopups"; _root.add_child(_popups)
	_build_crosshair(); _build_top_bar()
	_contract_card = ContractCardScript.new(); _contract_card.name = "ContractCard"
	_contract_card.contract_accept_requested.connect(contract_accept_requested.emit)
	_contract_card.contract_skip_requested.connect(contract_skip_requested.emit)
	_root.add_child(_contract_card)
	_overlays = HO.new(); _overlays.name = "HudOverlays"
	_overlays.play_requested.connect(play_requested.emit)
	_overlays.next_stage_requested.connect(next_stage_requested.emit)
	_overlays.restart_requested.connect(restart_requested.emit)
	_overlays.settings_requested.connect(settings_requested.emit)
	_overlays.guide_requested.connect(guide_requested.emit)
	_root.add_child(_overlays)

func _build_crosshair() -> void:
	var ign := Control.MOUSE_FILTER_IGNORE
	_crosshair_root = Control.new(); _crosshair_root.name = "AimCrosshair"
	_crosshair_root.anchor_left = 0.5; _crosshair_root.anchor_right = 0.5; _crosshair_root.anchor_top = 0.5; _crosshair_root.anchor_bottom = 0.5
	_crosshair_root.mouse_filter = ign; _crosshair_root.visible = false; _root.add_child(_crosshair_root)
	_xhair_dot = _make_rect(Vector2(2, 2), Vector2(-1, -1), Color.WHITE, _crosshair_root)
	_xhair_top = _make_rect(Vector2(2, 7), Vector2.ZERO, COL_CYAN, _crosshair_root)
	_xhair_bottom = _make_rect(Vector2(2, 7), Vector2.ZERO, COL_CYAN, _crosshair_root)
	_xhair_left = _make_rect(Vector2(7, 2), Vector2.ZERO, COL_CYAN, _crosshair_root)
	_xhair_right = _make_rect(Vector2(7, 2), Vector2.ZERO, COL_CYAN, _crosshair_root)
	_apply_crosshair_gap(6.0)
	_xhair_hit_label = HO.make_label("x", 26, COL_GOLD); _xhair_hit_label.position = Vector2(-9, -20); _xhair_hit_label.visible = false; _xhair_hit_label.mouse_filter = ign; _crosshair_root.add_child(_xhair_hit_label)
	_xhair_charge_row = _make_hbox(_crosshair_root, 3); _xhair_charge_row.position = Vector2(-24, 18); _xhair_charge_row.custom_minimum_size = Vector2(48, 6); _xhair_charge_row.alignment = BoxContainer.ALIGNMENT_CENTER; _xhair_charge_row.visible = false
	_xhair_charge_pips.clear()
	for _i: int in range(MAX_ELEM_PIPS):
		var cr := _make_rect(Vector2(5, 4), Vector2.ZERO, COL_CYAN, _xhair_charge_row); cr.custom_minimum_size = Vector2(5, 4); cr.visible = false; _xhair_charge_pips.append(cr)
	_xhair_charge_bg = Panel.new(); _xhair_charge_bg.position = Vector2(-40, 28); _xhair_charge_bg.size = Vector2(80, 8)
	_xhair_charge_bg.add_theme_stylebox_override("panel", HO.make_style(Color(0.03, 0.04, 0.09, 0.88), COL_BORDER, 3, 1, 0, 0)); _xhair_charge_bg.mouse_filter = ign; _xhair_charge_bg.visible = false; _crosshair_root.add_child(_xhair_charge_bg)
	_xhair_charge_fill = _make_rect(Vector2(0, 4), Vector2(2, 2), COL_CYAN, _xhair_charge_bg)
	_xhair_charge_lbl = HO.make_label("CHARGING", 10, COL_CYAN); _xhair_charge_lbl.position = Vector2(-44, 38); _xhair_charge_lbl.size = Vector2(88, 14); _xhair_charge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; _xhair_charge_lbl.mouse_filter = ign; _xhair_charge_lbl.visible = false; _crosshair_root.add_child(_xhair_charge_lbl)

func _build_top_bar() -> void:
	_top_bar = MarginContainer.new(); _top_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_top_bar.add_theme_constant_override("margin_left", 14); _top_bar.add_theme_constant_override("margin_right", 14); _top_bar.add_theme_constant_override("margin_top", 10)
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE; _root.add_child(_top_bar)
	var hbox := _make_hbox(_top_bar, 10)
	var left_v := _make_vbox(hbox, 5)
	var scrap_panel := _make_panel(left_v, HO.make_style(COL_BG, COL_GOLD, 10, 2, 12, 6, 4)); scrap_panel.custom_minimum_size = Vector2(256, 0)
	var scrap_v := _make_vbox(scrap_panel, 2); var scrap_hdr := _make_hbox(scrap_v, 7)
	scrap_hdr.add_child(HO.make_label("VOXEL SCRAP", 11, COL_MUTED))
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; scrap_hdr.add_child(sp)
	for cm: Variant in [["shards", "core_shard", COL_MAGENTA], ["essence", "essence", COL_CYAN], ["permits", "permit", COL_GOLD], ["relics", "relic", Color(1.0, 0.46, 0.18, 1.0)]]:
		var hb := _make_hbox(scrap_hdr, 3); hb.mouse_filter = Control.MOUSE_FILTER_PASS; hb.visible = false
		hb.add_child(HO.make_icon(str(cm[1]), 15)); var lbl := HO.make_label("0", 12, cm[2])
		hb.add_child(lbl); _cur_boxes[str(cm[0])] = hb; _cur_vals[str(cm[0])] = lbl
	var srow := _make_hbox(scrap_v, 7); srow.mouse_filter = Control.MOUSE_FILTER_PASS; _scrap_box = srow
	srow.add_child(HO.make_icon("scrap", 24)); _scrap_val = HO.make_label("0", 25, COL_GOLD); srow.add_child(_scrap_val)
	_scrap_rate_val = HO.make_label("+0/s", 13, COL_GREEN); _scrap_rate_val.size_flags_vertical = Control.SIZE_SHRINK_END; srow.add_child(_scrap_rate_val)
	_combo_pill = _make_panel(srow, HO.make_style(Color(0.08, 0.18, 0.28, 0.94), COL_CYAN, 6, 1, 6, 1)); _combo_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER; _combo_pill.visible = false
	_combo_label = HO.make_label("x2", 13, COL_CYAN); _combo_pill.add_child(_combo_label)
	var sub_l := _make_hbox(left_v, 6)
	var bpan := _make_panel(sub_l, HO.make_style(Color(0.05, 0.13, 0.23, 0.92), COL_CYAN, 8, 1, 8, 3, 2))
	var brow := _make_hbox(bpan, 5); _balls_icon = HO.make_icon("ball_standard", 18); brow.add_child(_balls_icon); _balls_label = HO.make_label("1 / 1", 12, COL_CYAN); brow.add_child(_balls_label)
	var rpan := _make_panel(sub_l, HO.make_style(COL_BG, COL_BORDER, 8, 1, 8, 3, 2))
	var rrow := _make_hbox(rpan, 6); rrow.add_child(HO.make_icon("fever", 17)); var rv := _make_vbox(rrow, 2)
	_rally_label = HO.make_label("FEVER 1.0x", 10, COL_CYAN); rv.add_child(_rally_label)
	var rbg := _make_rect(Vector2(114, 4), Vector2.ZERO, Color(0.12, 0.16, 0.24, 0.92), rv); rbg.custom_minimum_size = Vector2(114, 4)
	_rally_fill = _make_rect(Vector2(0, 4), Vector2.ZERO, COL_CYAN, rbg)
	var center_v := _make_vbox(hbox, 4); center_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL; center_v.alignment = BoxContainer.ALIGNMENT_CENTER
	var span := _make_panel(center_v, HO.make_style(COL_BG, COL_BORDER, 9, 2, 14, 4, 3)); span.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_label = _clbl(span, "T0 · TIMBER MILL & STONE COMPOUND — STAGE 1", 12, COL_TEXT)
	_stage_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_cores_pill = _make_panel(center_v, HO.make_style(Color(0.18, 0.04, 0.16, 0.94), COL_MAGENTA, 12, 2, 12, 4, 4)); _cores_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var cv := _make_vbox(_cores_pill, 2); cv.alignment = BoxContainer.ALIGNMENT_CENTER; var crow := _make_hbox(cv, 8); crow.alignment = BoxContainer.ALIGNMENT_CENTER
	_cores_label = HO.make_label("CORES 6/6", 13, Color(1.0, 0.74, 0.94)); crow.add_child(_cores_label)
	var cprow := _make_hbox(crow, 3); cprow.alignment = BoxContainer.ALIGNMENT_CENTER; cprow.size_flags_vertical = Control.SIZE_SHRINK_CENTER; _core_pips.clear()
	for _i: int in range(MAX_CORE_PIPS):
		var cpip := HO.make_icon("core_pip_on", 15); cpip.visible = false; cprow.add_child(cpip); _core_pips.append(cpip)
	_structure_label = _clbl(cv, "STRUCTURE 100%  ·  0 VOXELS", 11, COL_MUTED)
	_frenzy_panel = _make_panel(center_v, _sb["frnz"]); _frenzy_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER; _frenzy_panel.visible = false
	var fh := _make_hbox(_frenzy_panel, 8); fh.add_child(HO.make_icon("golden_pinata", 22)); var fv := _make_vbox(fh, 3)
	_frenzy_label = _clbl(fv, "7x DEMOLITION FRENZY  30.0s", 12, COL_GOLD)
	var fbg := _make_rect(Vector2(240, 5), Vector2.ZERO, Color(0.14, 0.10, 0.03, 0.92), fv); fbg.custom_minimum_size = Vector2(240, 5)
	_frenzy_fill = _make_rect(Vector2(240, 5), Vector2.ZERO, COL_GOLD, fbg)
	var right_v := _make_vbox(hbox, 5); var rrow_top := _make_hbox(right_v, 6)
	_shop_btn = Button.new(); _shop_btn.text = "SHOP\nTab / Y"; _shop_btn.icon = IF.get_icon("scrap"); _shop_btn.expand_icon = true; _shop_btn.custom_minimum_size = Vector2(116, 44); _shop_btn.focus_mode = Control.FOCUS_NONE
	_shop_btn.add_theme_font_size_override("font_size", 11); _fc(_shop_btn, COL_CYAN); _shop_btn.add_theme_stylebox_override("normal", _sb["sh_0"]); _shop_btn.add_theme_stylebox_override("hover", _sb["sh_0h"])
	_shop_btn.pressed.connect(shop_requested.emit); Club.dress(_shop_btn, false, true)
	rrow_top.add_child(_shop_btn)
	_elem_panel = _make_panel(rrow_top, _sb["el_0"]); var eh := _make_hbox(_elem_panel, 6); _elem_icon = HO.make_icon("ball_standard", 20); eh.add_child(_elem_icon)
	var ev := _make_vbox(eh, 4); _elem_label = _clbl(ev, "NEUTRAL", 11, COL_MUTED); _elem_pips = _make_pips(ev, MAX_ELEM_PIPS, 3, Vector2(8, 6))
	_weapon_panel = _make_panel(rrow_top, _sb["wep_n"]); var wh := _make_hbox(_weapon_panel, 6); _weapon_icon = HO.make_icon("bat", 20); wh.add_child(_weapon_icon)
	var wv := _make_vbox(wh, 4); _weapon_label = _clbl(wv, "SLUGGER", 11, COL_TEXT); _meteor_pips = _make_pips(wv, 3, 4, Vector2(18, 6))
	var mbtn := HO.make_button("MENU", COL_BORDER, Vector2(80, 44), 14); mbtn.focus_mode = Control.FOCUS_NONE; mbtn.pressed.connect(settings_requested.emit); rrow_top.add_child(mbtn)
	var drow := _make_hbox(right_v, 6); drow.alignment = BoxContainer.ALIGNMENT_END
	var tp: Array = _make_pill(drow, "tmp_b", "tempo", "B · BALANCED [F1-F3]", COL_GREEN); _tempo_panel = tp[0]; _tempo_label = tp[1]
	var dp: Array = _make_pill(drow, "dsh_1", "dash", "DASH READY", COL_CYAN); _dash_panel = dp[0]; _dash_label = dp[1]
	var cp: Array = _make_pill(drow, "dsh_1", "echo_clone", "CLONE [Q]", COL_CYAN); _clone_panel = cp[0]; _clone_label = cp[1]; _clone_panel.visible = false

func _clbl(parent: Control, txt: String, sz: int, col: Color) -> Label:
	var l := HO.make_label(txt, sz, col); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; parent.add_child(l); return l

func _make_pips(parent: Control, n: int, sep: int, sz: Vector2) -> Array[Panel]:
	var row := _make_hbox(parent, sep); row.alignment = BoxContainer.ALIGNMENT_CENTER; var out: Array[Panel] = []
	for _i: int in range(n): var p := Panel.new(); p.custom_minimum_size = sz; row.add_child(p); out.append(p)
	return out

func _make_pill(parent: Control, sb_k: String, icon_id: String, txt: String, col: Color) -> Array:
	var p := _make_panel(parent, _sb[sb_k]); var h := _make_hbox(p, 5); h.add_child(HO.make_icon(icon_id, 15))
	var l := HO.make_label(txt, 11, col); h.add_child(l); return [p, l]


func _make_hbox(p: Control, sep: int) -> HBoxContainer:
	var b := HBoxContainer.new(); b.add_theme_constant_override("separation", sep); b.mouse_filter = Control.MOUSE_FILTER_IGNORE; p.add_child(b); return b

func _make_vbox(p: Control, sep: int) -> VBoxContainer:
	var b := VBoxContainer.new(); b.add_theme_constant_override("separation", sep); b.mouse_filter = Control.MOUSE_FILTER_IGNORE; p.add_child(b); return b

func _make_panel(p: Control, st: StyleBoxFlat) -> PanelContainer:
	var c := PanelContainer.new(); c.add_theme_stylebox_override("panel", st); c.mouse_filter = Control.MOUSE_FILTER_IGNORE; p.add_child(c); return c

func _make_rect(sz: Vector2, pos: Vector2, col: Color, p: Control) -> ColorRect:
	var r := ColorRect.new(); r.size = sz; r.position = pos; r.color = col; r.mouse_filter = Control.MOUSE_FILTER_IGNORE; p.add_child(r); return r

func _pick_ball_texture(meteor: bool, elem: int, count: int) -> ImageTexture:
	if meteor: return _tex["ball_meteor"]
	if elem == VoxelTypes.Element.FIRE: return _tex["ball_fire"]
	if elem == VoxelTypes.Element.FROST: return _tex["ball_frost"]
	if elem == VoxelTypes.Element.LIGHTNING: return _tex["ball_lightning"]
	if elem == 4: return _tex["poison"]
	return _tex["ball_multi"] if count >= 2 else _tex["ball_standard"]

static func _element_color(elem: int) -> Color:
	if elem == VoxelTypes.Element.FIRE: return COL_FIRE
	if elem == VoxelTypes.Element.FROST: return COL_FROST
	if elem == VoxelTypes.Element.LIGHTNING: return COL_LIGHTNING
	if elem == 4: return COL_POISON
	return COL_CYAN

static func _frenzy_name(f_type: int) -> String:
	match f_type:
		VoxelTypes.FrenzyType.DEMOLITION_FRENZY: return "7x DEMOLITION FRENZY"
		VoxelTypes.FrenzyType.BALL_STORM: return "+15 BALL STORM"
		VoxelTypes.FrenzyType.CRATER_JACKPOT: return "CRATER JACKPOT"
		VoxelTypes.FrenzyType.SLUGGER_FEVER: return "50x SLUGGER FEVER"
		_: return "GOLDEN FRENZY"
