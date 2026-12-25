extends RefCounted

const NAVY := Color("0c1b33")
const PANEL := Color("142c49")
const GOLD := Color("ffce57")
const PAPER := Color("fff4da")
const SKY := Color("85dafa")
const MUTED := Color("b2c9df")
const LINE := Color("385677")

# Release 23B strict 5-color semantic hierarchy (GOLD = purchases/primary,
# INCOME = green income/positive, INFO = blue info/nav, PRESTIGE = purple ascension, WARN = red warnings)
const INCOME := Color("48f28f")
const INFO := Color("68c8ff")
const PRESTIGE := Color("b87cff")
const WARN := Color("ff5a5f")


static func box(fill: Color, edge: Color, pad_x := 12, pad_y := 6, width := 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(width)
	style.set_corner_radius_all(8)
	style.content_margin_left = pad_x
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	return style


static func seam(parent: Control) -> void:
	var strip := Control.new()
	strip.custom_minimum_size.y = 10
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(strip)
	strip.draw.connect(func() -> void:
		strip.draw_line(Vector2(0, 5), Vector2(strip.size.x, 5), LINE, 2)
		for x: int in range(6, int(strip.size.x) - 4, 14):
			strip.draw_line(Vector2(x - 2, 8), Vector2(x + 2, 2), GOLD, 2, true)
	)


static func reduced(node: Node) -> bool:
	var manager := node.get_node_or_null("/root/SettingsManager")
	return manager != null and manager.get_value("reduce_menu_motion", false)


static func focus_ring() -> StyleBoxFlat:
	var ring := box(Color.TRANSPARENT, PAPER, 0, 0, 3)
	ring.draw_center = false
	ring.set_expand_margin_all(2)
	return ring


static func dress(btn: Button, primary := false, keep_styles := false) -> void:
	if not keep_styles:
		var normal := box(GOLD if primary else PANEL, Color("ffdd87") if primary else LINE, 14, 7)
		normal.border_width_bottom = 4
		normal.border_color = Color("c58b23") if primary else Color("355474")
		btn.add_theme_stylebox_override("normal", normal)
		btn.add_theme_stylebox_override("hover", box(Color("ffe294") if primary else Color("244866"), GOLD, 14, 7, 2))
		for state: String in ["font_color", "font_focus_color", "font_hover_color"]:
			btn.add_theme_color_override(state, NAVY if primary else PAPER)
		btn.add_theme_color_override("font_pressed_color", NAVY)
	btn.add_theme_stylebox_override("pressed", box(GOLD if not keep_styles else Color("315678"), PAPER, 6, 4, 2))
	btn.add_theme_stylebox_override("focus", focus_ring())
	btn.button_down.connect(func() -> void:
		if not reduced(btn):
			btn.pivot_offset = btn.size * 0.5
			btn.scale = Vector2.ONE * 0.97
	)
	btn.button_up.connect(func() -> void: btn.scale = Vector2.ONE)
	btn.visibility_changed.connect(func() -> void: btn.scale = Vector2.ONE)
	btn.pressed.connect(func() -> void:
		var manager := btn.get_node_or_null("/root/SettingsManager")
		if manager != null and not btn.has_meta("purchase"):
			manager.play_menu_confirm()
	)


static func button(caption: String, minimum: Vector2, font_size: int, primary := false) -> Button:
	var btn := Button.new()
	btn.text = caption
	btn.custom_minimum_size = minimum
	btn.add_theme_font_size_override("font_size", font_size)
	dress(btn, primary)
	return btn


static func label(caption: String, px: int, color := PAPER) -> Label:
	var l := Label.new()
	l.text = caption
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", px)
	return l


static func trail_accent(trail_id: String) -> Color:
	match trail_id:
		"neon_plasma":
			return Color(0.24, 0.94, 1.0, 1.0)
		"gold_bullion":
			return GOLD
		"prismatic":
			return Color(1.0, 0.48, 0.88, 1.0)
		"void_starlight":
			return Color(0.76, 0.52, 1.0, 1.0)
		_:
			return PAPER


static func poison_guide_entry() -> Array:
	return ["Venom", "Poison acid splashes corrode voxels over time & prime toxic reactions."]


static func void_guide_entry() -> Array:
	return ["Singularity", "Void impacts open gravity wells that bend balls, crush voxels, then implode."]


static func daily_button_label(date_utc: String = "") -> String:
	var d: String = date_utc.strip_edges()
	return "DAILY CHALLENGE · %s" % d if not d.is_empty() else "DAILY CHALLENGE (FIXED LOADOUT)"
