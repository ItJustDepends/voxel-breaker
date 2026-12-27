class_name TitleCardBuilder
extends RefCounted

## Milestone 23 (Release 23F): Commercial Steam Title Screen Presentation Builder.
## Builds:
##   1. Custom dimensional 3D-extruded voxel logo ("VOXEL SLUGGER") inside a riveted
##      physical stadium scoreboard plate with decorative baseball stitching & subtle glint.
##   2. Returning Career Summary Card (hidden on fresh saves, 5-color semantic hierarchy).
##   3. Distinctive Gold stitched primary PLAY / CONTINUE CAREER button (60px height).
## Strictly framed inside the left 55% column at 1280x800, leaving the right 45% open
## for TitleDioramaView (leaning batter & stadium backdrop). Zero per-frame allocs.

const Club := preload("res://scripts/ui/clubhouse.gd")
const BigNumScript := preload("res://scripts/incremental/big_num.gd")
const IconFactoryScript := preload("res://scripts/ui/icon_factory.gd")

const GLYPHS: Dictionary = {
	"V": ["10001", "10001", "10001", "01010", "00100"],
	"O": ["01110", "10001", "10001", "10001", "01110"],
	"X": ["10001", "01010", "00100", "01010", "10001"],
	"E": ["11111", "10000", "11110", "10000", "11111"],
	"L": ["10000", "10000", "10000", "10000", "11111"],
	"S": ["01111", "10000", "01110", "00001", "11110"],
	"U": ["10001", "10001", "10001", "10001", "01110"],
	"G": ["01111", "10000", "10111", "10001", "01110"],
	"R": ["11110", "10001", "11110", "10100", "10011"],
}


class _VoxelLogoPlate extends Control:
	var _glint_t: float = 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(452, 128)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		if Club.reduced(self):
			return
		_glint_t = fmod(_glint_t + delta * 0.42, 2.4)
		queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w <= 10.0 or h <= 10.0:
			return
		# 1. Riveted physical stadium scoreboard plate
		draw_rect(Rect2(3, 4, w - 4, h - 4), Color(0.01, 0.02, 0.05, 0.72), true)
		draw_rect(Rect2(0, 0, w, h), Color("0a172c"), true)
		draw_rect(Rect2(1, 1, w - 2, h - 2), Club.LINE, false, 2.0)
		draw_rect(Rect2(6, 6, w - 12, h - 12), Color(Club.GOLD.r, Club.GOLD.g, Club.GOLD.b, 0.34), false, 1.0)

		# Corner steel rivets
		for pt: Vector2 in [Vector2(11, 11), Vector2(w - 11, 11), Vector2(11, h - 11), Vector2(w - 11, h - 11)]:
			draw_circle(pt + Vector2(1, 1), 3.2, Color(0.02, 0.04, 0.08, 0.9))
			draw_circle(pt, 3.0, Color("6e88a6"))
			draw_circle(pt - Vector2(0.8, 0.8), 1.1, Club.PAPER)

		# Decorative baseball stitching along top & bottom plate edges
		var stitch_col := Color(0.95, 0.32, 0.30, 0.78)
		for sx: int in range(28, int(w) - 28, 16):
			draw_line(Vector2(sx, 10), Vector2(sx + 5, 6), stitch_col, 1.5, true)
			draw_line(Vector2(sx, h - 6), Vector2(sx + 5, h - 10), stitch_col, 1.5, true)

		# 2. Chunky 3D-extruded voxel lettering: VOXEL (top, cream) + SLUGGER (bottom, gold)
		var glint_x: float = lerpf(-80.0, w + 80.0, clampf(_glint_t / 1.1, 0.0, 1.0)) if _glint_t < 1.1 else -999.0
		_draw_voxel_word("VOXEL", 8.0, 20.0, Club.PAPER, Color("3c628a"), Color("182d47"), glint_x)
		_draw_voxel_word("SLUGGER", 8.5, 68.0, Club.GOLD, Color("b87318"), Color("5c3508"), glint_x)

	func _draw_voxel_word(word: String, cell: float, y0: float, face_col: Color, side_col: Color, deep_col: Color, glint_x: float) -> void:
		var letter_w: float = 5.0 * cell
		var gap: float = cell * 1.15
		var total_w: float = float(word.length()) * letter_w + float(maxi(0, word.length() - 1)) * gap
		var x0: float = (size.x - total_w) * 0.5
		for ci: int in range(word.length()):
			var ch: String = word.substr(ci, 1)
			var rows: Array = GLYPHS.get(ch, [])
			var lx: float = x0 + float(ci) * (letter_w + gap)
			for ry: int in range(rows.size()):
				var row_str: String = str(rows[ry])
				for rx: int in range(row_str.length()):
					if row_str.substr(rx, 1) != "1":
						continue
					var px: float = lx + float(rx) * cell
					var py: float = y0 + float(ry) * cell
					var tile_sz: float = cell - 1.0
					# Multi-layer 3D extrusion shadow
					draw_rect(Rect2(px + 3.5, py + 3.5, tile_sz, tile_sz), deep_col, true)
					draw_rect(Rect2(px + 1.8, py + 1.8, tile_sz, tile_sz), side_col, true)
					# Voxel face tile + top bevel highlight
					var fc: Color = face_col
					if absf(px - glint_x) < 28.0:
						var g_k: float = 1.0 - absf(px - glint_x) / 28.0
						fc = face_col.lerp(Color.WHITE, g_k * 0.65)
					draw_rect(Rect2(px, py, tile_sz, tile_sz), fc, true)
					draw_rect(Rect2(px, py, tile_sz, 2.0), fc.lightened(0.28), true)


class _StitchedPlayButton extends Button:
	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 140.0 or h < 36.0:
			return
		var seam_col := Color(0.76, 0.16, 0.14, 0.72)
		# Left & right stitched baseball flanks
		for side: int in [-1, 1]:
			var cx: float = 28.0 if side < 0 else (w - 28.0)
			for i: int in range(5):
				var sy: float = 13.0 + float(i) * ((h - 26.0) / 4.0)
				var curve_x: float = cx + float(side) * (sin(float(i) * 0.78) * 5.0)
				draw_line(
					Vector2(curve_x - 4.0, sy - 2.5),
					Vector2(curve_x + 4.0, sy + 2.5),
					seam_col,
					2.0,
					true
				)


static func build(parent: Control, callbacks: Dictionary) -> Dictionary:
	var overlay := ColorRect.new()
	overlay.name = "TitleOverlay"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color(0.010, 0.026, 0.062, 0.34)
	parent.add_child(overlay)

	var center := CenterContainer.new()
	center.anchor_left = 0.0
	center.anchor_right = 0.55
	center.anchor_top = 0.0
	center.anchor_bottom = 1.0
	overlay.add_child(center)

	var card := PanelContainer.new()
	card.name = "TitleHeroCard"
	card.custom_minimum_size.x = 508
	card.add_theme_stylebox_override("panel", Club.box(Color(Club.NAVY.r, Club.NAVY.g, Club.NAVY.b, 0.95), Club.GOLD, 26, 20, 2))
	center.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)

	# Stadium banner eyebrow
	var brand := HBoxContainer.new()
	brand.alignment = BoxContainer.ALIGNMENT_CENTER
	brand.add_theme_constant_override("separation", 10)
	v.add_child(brand)
	brand.add_child(_make_icon("ball_standard", 26))
	brand.add_child(Club.label("D E M O L I T I O N    C L U B", 14, Club.GOLD))
	brand.add_child(_make_icon("bat", 26))

	# Custom dimensional extruded voxel logo inside riveted scoreboard plate
	var logo_plate := _VoxelLogoPlate.new()
	logo_plate.name = "VoxelLogoPlate"
	v.add_child(logo_plate)

	var sub := Club.label("Swing for the cores. Build your crew.", 15, Club.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)

	# Returning Career Summary Card (hidden on fresh saves)
	var career_refs: Dictionary = _build_career_card(v)

	# Distinctive stitched Gold PLAY / CONTINUE CAREER button
	var play_btn := _StitchedPlayButton.new()
	play_btn.name = "TitlePlayButton"
	play_btn.text = "PLAY"
	play_btn.custom_minimum_size = Vector2(0, 60)
	play_btn.add_theme_font_size_override("font_size", 24)
	Club.dress(play_btn, true)
	if callbacks.has("play"):
		play_btn.pressed.connect(callbacks["play"] as Callable)
	v.add_child(play_btn)

	# 2x2 Clubhouse menu grid (Settings = index 0 for DPAD_DOWN contract)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	var names := ["Settings", "Controls", "Projectiles", "Player stats"]
	var icons := ["tempo", "bat", "ball_fire", "core_shard"]
	var settings_btn: Button = null
	for i: int in range(names.size()):
		var btn := Club.button(names[i], Vector2(204, 46), 16)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.icon = IconFactoryScript.get_icon(icons[i])
		btn.expand_icon = true
		btn.add_theme_constant_override("icon_max_width", 24)
		if i == 0:
			settings_btn = btn
			if callbacks.has("settings"):
				btn.pressed.connect(callbacks["settings"] as Callable)
		elif callbacks.has("guide"):
			btn.pressed.connect((callbacks["guide"] as Callable).bind(i))
		grid.add_child(btn)

	if settings_btn != null:
		play_btn.focus_neighbor_bottom = settings_btn.get_path()

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	v.add_child(mode_row)

	var training_btn := Club.button("TRAINING GROUNDS", Vector2(0, 42), 14)
	training_btn.name = "TitleTrainingButton"
	training_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	training_btn.icon = IconFactoryScript.get_icon("bat")
	training_btn.expand_icon = true
	training_btn.add_theme_constant_override("icon_max_width", 20)
	training_btn.add_theme_color_override("font_color", Club.GOLD)
	if callbacks.has("training_grounds"):
		training_btn.pressed.connect(callbacks["training_grounds"] as Callable)
	mode_row.add_child(training_btn)

	var daily_btn := Club.button(Club.daily_button_label(), Vector2(0, 42), 14)
	daily_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	daily_btn.icon = IconFactoryScript.get_icon("ball_meteor")
	daily_btn.expand_icon = true
	daily_btn.add_theme_constant_override("icon_max_width", 20)
	if callbacks.has("daily"):
		daily_btn.pressed.connect(callbacks["daily"] as Callable)
	mode_row.add_child(daily_btn)

	Club.seam(v)

	var pill_center := CenterContainer.new()
	v.add_child(pill_center)
	var steam_pill := PanelContainer.new()
	steam_pill.add_theme_stylebox_override("panel", Club.box(Color(0.028, 0.045, 0.085, 0.92), Club.LINE, 14, 5, 1))
	pill_center.add_child(steam_pill)
	var pill_row := HBoxContainer.new()
	pill_row.add_theme_constant_override("separation", 8)
	pill_row.alignment = BoxContainer.ALIGNMENT_CENTER
	steam_pill.add_child(pill_row)
	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(10, 10)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill_row.add_child(dot)
	var status_lbl := Club.label("OFFLINE MODE", 12, Club.MUTED)
	pill_row.add_child(status_lbl)

	return {
		"overlay": overlay,
		"card": card,
		"logo_plate": logo_plate,
		"play_btn": play_btn,
		"training_btn": training_btn,
		"daily_btn": daily_btn,
		"steam_dot": dot,
		"steam_label": status_lbl,
		"career_card": career_refs["card"],
		"career_stage_lbl": career_refs["stage_lbl"],
		"career_scrap_lbl": career_refs["scrap_lbl"],
		"career_crew_lbl": career_refs["crew_lbl"],
		"career_asc_lbl": career_refs["asc_lbl"],
		"last_career_sig": "",
	}


static func _build_career_card(parent: VBoxContainer) -> Dictionary:
	var panel := PanelContainer.new()
	panel.name = "CareerSummaryCard"
	panel.add_theme_stylebox_override("panel", Club.box(Color(0.045, 0.095, 0.175, 0.95), Club.INFO, 12, 8, 1))
	panel.visible = false
	parent.add_child(panel)

	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 4)
	panel.add_child(cv)

	var hdr := Club.label("ACTIVE CAREER SNAPSHOT", 11, Club.INFO)
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cv.add_child(hdr)

	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 12)
	g.add_theme_constant_override("v_separation", 2)
	cv.add_child(g)

	var stage_lbl := Club.label("STAGE 1", 12, Club.INFO)
	stage_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_child(stage_lbl)

	var scrap_lbl := Club.label("SCRAP 0", 12, Club.GOLD)
	scrap_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	scrap_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_child(scrap_lbl)

	var crew_lbl := Club.label("CREW 0", 12, Club.INCOME)
	crew_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_child(crew_lbl)

	var asc_lbl := Club.label("ASCENSIONS 0", 12, Club.PRESTIGE)
	asc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	asc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_child(asc_lbl)

	return {
		"card": panel,
		"stage_lbl": stage_lbl,
		"scrap_lbl": scrap_lbl,
		"crew_lbl": crew_lbl,
		"asc_lbl": asc_lbl,
	}


static func sync_career_summary(refs: Dictionary, sim: GameSim) -> void:
	if refs.is_empty():
		return
	var career_card: Control = refs.get("career_card", null) as Control
	var play_btn: Button = refs.get("play_btn", null) as Button
	if career_card == null or play_btn == null:
		return

	var econ := sim.economy if sim != null else null
	var has_career: bool = (
		econ != null
		and (econ.lifetime_scrap > 0.0 or econ.highest_stage_cleared > 0 or econ.total_ascensions > 0)
	)
	career_card.visible = has_career
	play_btn.text = "CONTINUE CAREER" if has_career else "PLAY"
	if not has_career:
		refs["last_career_sig"] = ""
		return

	var stg_num: int = maxi(1, sim.stage_number)
	var stg_name: String = str(sim.stage_meta.name) if sim.stage_meta != null and not str(sim.stage_meta.name).is_empty() else ("District %d" % stg_num)
	if stg_name.length() > 18:
		stg_name = stg_name.left(16) + ".."
	var crew_tot: int = econ.get_total_crew_count()
	var vet_cnt: int = 0
	if "crew_roster" in econ and econ.crew_roster != null:
		vet_cnt = econ.crew_roster.get_members().size()
	var sig: String = "%d|%s|%s|%d|%d|%d" % [
		stg_num, stg_name, BigNumScript.fmt(econ.scrap), crew_tot, vet_cnt, econ.total_ascensions
	]
	if sig == str(refs.get("last_career_sig", "")):
		return
	refs["last_career_sig"] = sig

	(refs["career_stage_lbl"] as Label).text = "STAGE %d · %s" % [stg_num, stg_name]
	(refs["career_scrap_lbl"] as Label).text = "SCRAP %s" % BigNumScript.fmt(econ.scrap)
	(refs["career_crew_lbl"] as Label).text = (
		"CREW %d · %d VET" % [crew_tot, vet_cnt] if vet_cnt > 0 else "CREW %d" % crew_tot
	)
	(refs["career_asc_lbl"] as Label).text = "ASCENSIONS %d" % econ.total_ascensions


static func _make_icon(icon_id: String, sz: int) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = IconFactoryScript.get_icon(icon_id)
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(sz, sz)
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr
