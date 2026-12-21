class_name IconFactory
extends RefCounted

## Zero-external-asset procedural 32x32 voxel/pixel icon generator.
## Renders crisp 1px-outlined, multi-tone shaded Steam-indie icons onto a reusable
## RGBA8 byte canvas and caches resulting ImageTextures statically (headless-safe, 0 leaks).

const ICON_SIZE: int = 32
const OUTLINE_R: int = 16
const OUTLINE_G: int = 18
const OUTLINE_B: int = 28

const ALL_ICON_IDS: PackedStringArray = [
	# Balls & Projectiles
	"ball_standard",
	"ball_fire",
	"ball_frost",
	"ball_lightning",
	"ball_meteor",
	"ball_multi",
	"turret_fireball",
	# Currencies, Combat & HUD
	"scrap",
	"core_shard",
	"essence",
	"permit",
	"relic",
	"fever",
	"dash",
	"golden_pinata",
	"core_pip_on",
	"core_pip_off",
	"bat",
	"charge_swing",
	"bunt",
	"tempo",
	# Hired Crew Units
	"crew_rookie",
	"crew_cannon",
	"crew_drone",
	"crew_pro",
	"crew_pyro",
	"crew_cryo",
	"crew_tesla",
	"crew_sapper",
	"crew_split",
	"crew_orbital",
	# Shop Upgrades
	"upg_damage",
	"upg_crater",
	"upg_recycle",
	"upg_synergy",
	"upg_expand",
	"upg_ascend",
	"upg_offline",
	"upg_auto",
	"refinery",
	# Milestone 3: Poison, Echo Clone & Demolition Contracts
	"poison",
	"void",
	"echo_clone",
	"contract_mine",
	"contract_parry",
	"contract_thermal",
	"contract_target",
]

static var _cache: Dictionary = {}
static var _buf: PackedByteArray = PackedByteArray()
static var _mask: PackedByteArray = PackedByteArray()


static func get_icon(id: String) -> ImageTexture:
	var key: String = _resolve_alias(id)
	if _cache.has(key):
		return _cache[key] as ImageTexture
	var tex: ImageTexture = _build_icon(key)
	_cache[key] = tex
	return tex


static func get_all_icon_ids() -> PackedStringArray:
	return ALL_ICON_IDS


static func clear_cache() -> void:
	_cache.clear()


static func _resolve_alias(id: String) -> String:
	match id:
		"ball_volt", "ball_shock":
			return "ball_lightning"
		"ball_poison", "elem_poison":
			return "poison"
		"ball_void", "elem_void":
			return "void"
		"upg_max_balls":
			return "ball_multi"
		"upg_ball_dmg":
			return "upg_damage"
		"upg_crater_radius":
			return "upg_crater"
		"upg_recycle_speed":
			return "upg_recycle"
		"upg_charge_mult":
			return "charge_swing"
		"upg_team_hype":
			return "upg_synergy"
		_:
			return id


static func _begin_canvas() -> void:
	if _buf.size() != ICON_SIZE * ICON_SIZE * 4:
		_buf.resize(ICON_SIZE * ICON_SIZE * 4)
		_mask.resize(ICON_SIZE * ICON_SIZE)
	_buf.fill(0)
	_mask.fill(0)


static func _px(x: int, y: int, r: int, g: int, b: int, a: int = 255, mark_val: int = 1) -> void:
	if x < 0 or x >= ICON_SIZE or y < 0 or y >= ICON_SIZE:
		return
	var p: int = y * ICON_SIZE + x
	var o: int = p * 4
	if a >= 255:
		_buf[o] = r
		_buf[o + 1] = g
		_buf[o + 2] = b
		_buf[o + 3] = 255
	else:
		var dst_a: int = _buf[o + 3]
		if dst_a == 0:
			_buf[o] = r
			_buf[o + 1] = g
			_buf[o + 2] = b
			_buf[o + 3] = a
		else:
			var inv: int = 255 - a
			_buf[o] = mini(255, (r * a + _buf[o] * inv) >> 8)
			_buf[o + 1] = mini(255, (g * a + _buf[o + 1] * inv) >> 8)
			_buf[o + 2] = mini(255, (b * a + _buf[o + 2] * inv) >> 8)
			_buf[o + 3] = mini(255, a + ((dst_a * inv) >> 8))
	if mark_val > _mask[p]:
		_mask[p] = mark_val


static func _rect(x0: int, y0: int, w: int, h: int, r: int, g: int, b: int, a: int = 255, mark_val: int = 1) -> void:
	var sx: int = maxi(0, x0)
	var sy: int = maxi(0, y0)
	var ex: int = mini(ICON_SIZE, x0 + w)
	var ey: int = mini(ICON_SIZE, y0 + h)
	for y: int in range(sy, ey):
		var row: int = y * ICON_SIZE
		for x: int in range(sx, ex):
			var p: int = row + x
			var o: int = p * 4
			if a >= 255:
				_buf[o] = r
				_buf[o + 1] = g
				_buf[o + 2] = b
				_buf[o + 3] = 255
			else:
				_px(x, y, r, g, b, a, mark_val)
				continue
			if mark_val > _mask[p]:
				_mask[p] = mark_val


static func _disc(cx: float, cy: float, rad: float, r: int, g: int, b: int, a: int = 255, mark_val: int = 1) -> void:
	var r2: float = rad * rad
	var sx: int = maxi(0, int(floor(cx - rad)))
	var ex: int = mini(ICON_SIZE - 1, int(ceil(cx + rad)))
	var sy: int = maxi(0, int(floor(cy - rad)))
	var ey: int = mini(ICON_SIZE - 1, int(ceil(cy + rad)))
	for y: int in range(sy, ey + 1):
		var dy: float = float(y) + 0.5 - cy
		var dy2: float = dy * dy
		for x: int in range(sx, ex + 1):
			var dx: float = float(x) + 0.5 - cx
			if dx * dx + dy2 <= r2:
				_px(x, y, r, g, b, a, mark_val)


static func _shaded_sphere(
	cx: float,
	cy: float,
	rad: float,
	dark: Color,
	mid: Color,
	bright: Color,
	spec: Color = Color(1.0, 1.0, 1.0, 1.0)
) -> void:
	var r2: float = rad * rad
	var inv_r: float = 1.0 / maxf(0.1, rad)
	var sx: int = maxi(0, int(floor(cx - rad)))
	var ex: int = mini(ICON_SIZE - 1, int(ceil(cx + rad)))
	var sy: int = maxi(0, int(floor(cy - rad)))
	var ey: int = mini(ICON_SIZE - 1, int(ceil(cy + rad)))
	for y: int in range(sy, ey + 1):
		var ny: float = (float(y) + 0.5 - cy) * inv_r
		var ny2: float = ny * ny
		for x: int in range(sx, ex + 1):
			var nx: float = (float(x) + 0.5 - cx) * inv_r
			var d2: float = nx * nx + ny2
			if d2 > 1.0:
				continue
			var nz: float = sqrt(maxf(0.0, 1.0 - d2))
			# Top-left directional light (-0.52, -0.58, 0.63)
			var lit: float = -nx * 0.52 - ny * 0.58 + nz * 0.63
			var col: Color
			if lit > 0.86:
				col = spec
			elif lit > 0.54:
				col = bright
			elif lit > 0.16:
				col = mid
			else:
				col = dark
			_px(x, y, int(col.r * 255.0), int(col.g * 255.0), int(col.b * 255.0), 255, 1)


static func _ring(cx: float, cy: float, r_in: float, r_out: float, r: int, g: int, b: int, a: int = 255, mark_val: int = 1) -> void:
	var r_in2: float = r_in * r_in
	var r_out2: float = r_out * r_out
	var sx: int = maxi(0, int(floor(cx - r_out)))
	var ex: int = mini(ICON_SIZE - 1, int(ceil(cx + r_out)))
	var sy: int = maxi(0, int(floor(cy - r_out)))
	var ey: int = mini(ICON_SIZE - 1, int(ceil(cy + r_out)))
	for y: int in range(sy, ey + 1):
		var dy: float = float(y) + 0.5 - cy
		var dy2: float = dy * dy
		for x: int in range(sx, ex + 1):
			var dx: float = float(x) + 0.5 - cx
			var d2: float = dx * dx + dy2
			if d2 >= r_in2 and d2 <= r_out2:
				_px(x, y, r, g, b, a, mark_val)


static func _diamond(cx: int, cy: int, rx: int, ry: int, r: int, g: int, b: int, a: int = 255, mark_val: int = 1) -> void:
	var inv_rx: float = 1.0 / float(maxi(1, rx))
	var inv_ry: float = 1.0 / float(maxi(1, ry))
	for y: int in range(maxi(0, cy - ry), mini(ICON_SIZE, cy + ry + 1)):
		var fy: float = absf(float(y - cy)) * inv_ry
		for x: int in range(maxi(0, cx - rx), mini(ICON_SIZE, cx + rx + 1)):
			if absf(float(x - cx)) * inv_rx + fy <= 1.001:
				_px(x, y, r, g, b, a, mark_val)


static func _line(x0: int, y0: int, x1: int, y1: int, thickness: int, r: int, g: int, b: int, a: int = 255, mark_val: int = 1) -> void:
	var dx: int = x1 - x0
	var dy: int = y1 - y0
	var steps: int = maxi(absi(dx), absi(dy))
	if steps == 0:
		_rect(x0, y0, thickness, thickness, r, g, b, a, mark_val)
		return
	var half: int = thickness / 2
	for s: int in range(steps + 1):
		var t: float = float(s) / float(steps)
		var px_i: int = int(round(float(x0) + float(dx) * t))
		var py_i: int = int(round(float(y0) + float(dy) * t))
		_rect(px_i - half, py_i - half, thickness, thickness, r, g, b, a, mark_val)


static func _iso_cube(
	cx: int,
	cy: int,
	rx: int,
	ry: int,
	h: int,
	top_col: Color,
	left_col: Color,
	right_col: Color,
	bevel_col: Color
) -> void:
	var tr: int = int(top_col.r * 255.0); var tg: int = int(top_col.g * 255.0); var tb: int = int(top_col.b * 255.0)
	var lr: int = int(left_col.r * 255.0); var lg: int = int(left_col.g * 255.0); var lb: int = int(left_col.b * 255.0)
	var rr: int = int(right_col.r * 255.0); var rg: int = int(right_col.g * 255.0); var rb: int = int(right_col.b * 255.0)
	var br: int = int(bevel_col.r * 255.0); var bg: int = int(bevel_col.g * 255.0); var bb: int = int(bevel_col.b * 255.0)

	# Top isometric diamond
	var top_cy: int = cy - h / 2
	_diamond(cx, top_cy, rx, ry, tr, tg, tb)

	# Left & Right extruded side walls
	for dx: int in range(-rx, rx + 1):
		var slope_y: int = int(round((1.0 - absf(float(dx)) / float(maxi(1, rx))) * float(ry)))
		var start_y: int = top_cy + slope_y
		var end_y: int = start_y + h
		for y: int in range(start_y, end_y + 1):
			if dx < 0:
				_px(cx + dx, y, lr, lg, lb)
			elif dx > 0:
				_px(cx + dx, y, rr, rg, rb)
			else:
				_px(cx, y, br, bg, bb)

	# Crisp specular bevel ridge along front top edges
	_line(cx - rx + 1, top_cy, cx, top_cy + ry, 1, br, bg, bb)
	_line(cx, top_cy + ry, cx + rx - 1, top_cy, 1, br, bg, bb)


static func _apply_outline() -> void:
	# 1px dark obsidian outline around every solid pixel (mark == 1)
	var mask: PackedByteArray = _mask
	var buf: PackedByteArray = _buf
	for y: int in range(ICON_SIZE):
		var row: int = y * ICON_SIZE
		for x: int in range(ICON_SIZE):
			var p: int = row + x
			if mask[p] != 0:
				continue
			var touch: bool = (
				(x > 0 and mask[p - 1] == 1)
				or (x + 1 < ICON_SIZE and mask[p + 1] == 1)
				or (y > 0 and mask[p - ICON_SIZE] == 1)
				or (y + 1 < ICON_SIZE and mask[p + ICON_SIZE] == 1)
			)
			if touch:
				var o: int = p * 4
				buf[o] = OUTLINE_R
				buf[o + 1] = OUTLINE_G
				buf[o + 2] = OUTLINE_B
				buf[o + 3] = 255


static func _finish_canvas() -> ImageTexture:
	var img: Image = Image.create_from_data(ICON_SIZE, ICON_SIZE, false, Image.FORMAT_RGBA8, _buf)
	return ImageTexture.create_from_image(img)


static func _build_icon(id: String) -> ImageTexture:
	_begin_canvas()
	match id:
		"ball_standard":
			_draw_ball_standard()
		"ball_fire":
			_draw_ball_fire()
		"ball_frost":
			_draw_ball_frost()
		"ball_lightning":
			_draw_ball_lightning()
		"ball_meteor":
			_draw_ball_meteor()
		"ball_multi":
			_draw_ball_multi()
		"turret_fireball":
			_draw_turret_fireball()
		"scrap":
			_draw_scrap()
		"core_shard":
			_draw_core_shard()
		"essence":
			_draw_essence()
		"permit":
			_draw_permit()
		"relic":
			_draw_relic()
		"fever":
			_draw_fever()
		"dash":
			_draw_dash()
		"golden_pinata":
			_draw_golden_pinata()
		"core_pip_on":
			_draw_core_pip(true)
		"core_pip_off":
			_draw_core_pip(false)
		"bat":
			_draw_bat(false)
		"charge_swing":
			_draw_bat(true)
		"bunt":
			_draw_bunt()
		"tempo":
			_draw_tempo()
		"crew_rookie":
			_draw_crew_rookie()
		"crew_cannon":
			_draw_crew_cannon()
		"crew_drone":
			_draw_crew_drone()
		"crew_pro":
			_draw_crew_pro()
		"crew_pyro":
			_draw_crew_pyro()
		"crew_cryo":
			_draw_crew_cryo()
		"crew_tesla":
			_draw_crew_tesla()
		"crew_sapper":
			_draw_crew_sapper()
		"crew_split":
			_draw_crew_split()
		"crew_orbital":
			_draw_crew_orbital()
		"upg_damage":
			_draw_upg_damage()
		"upg_crater":
			_draw_upg_crater()
		"upg_recycle":
			_draw_upg_recycle()
		"upg_synergy":
			_draw_upg_synergy()
		"upg_expand":
			_draw_upg_expand()
		"upg_ascend":
			_draw_upg_ascend()
		"upg_offline":
			_draw_upg_offline()
		"upg_auto":
			_draw_upg_auto()
		"refinery":
			_draw_refinery()
		"poison":
			_draw_poison()
		"void":
			_draw_void()
		"echo_clone":
			_draw_echo_clone()
		"contract_mine":
			_draw_contract_mine()
		"contract_parry":
			_draw_contract_parry()
		"contract_thermal":
			_draw_contract_thermal()
		"contract_target":
			_draw_contract_target()
		_:
			# Safe non-null fallback to Scrap voxel cube
			_draw_scrap()
	return _finish_canvas()


# =============================================================================
# BALLS & PROJECTILES
# =============================================================================

static func _draw_ball_standard() -> void:
	_shaded_sphere(16.0, 16.0, 10.5, Color(0.14, 0.36, 0.56), Color(0.28, 0.78, 0.94), Color(0.74, 0.96, 1.0), Color(1.0, 1.0, 1.0))
	# Crisp metallic equatorial seam + specular glints
	_line(8, 18, 23, 14, 2, 200, 248, 255)
	_rect(11, 10, 3, 2, 255, 255, 255)
	_px(10, 12, 255, 255, 255)
	_apply_outline()


static func _draw_ball_fire() -> void:
	# Sweeping voxel flame tail rising up-right
	_line(14, 15, 27, 5, 5, 215, 52, 22)
	_line(16, 18, 28, 12, 4, 235, 86, 20)
	_line(10, 11, 20, 4, 4, 225, 68, 22)
	_line(14, 15, 25, 7, 3, 255, 160, 28)
	_line(16, 17, 25, 12, 2, 255, 208, 60)
	# Blazing sphere core
	_shaded_sphere(13.0, 18.5, 8.8, Color(0.76, 0.16, 0.08), Color(0.98, 0.44, 0.08), Color(1.0, 0.84, 0.22), Color(1.0, 0.98, 0.82))
	_rect(10, 15, 3, 3, 255, 252, 210)
	_apply_outline()
	# Hot floating embers
	_rect(25, 3, 2, 2, 255, 220, 80, 235, 2)
	_px(28, 8, 255, 150, 40, 220, 2)


static func _draw_ball_frost() -> void:
	# 4 crystalline ice spikes behind sphere
	_diamond(16, 16, 13, 3, 120, 228, 255)
	_diamond(16, 16, 3, 13, 120, 228, 255)
	_line(7, 7, 25, 25, 2, 175, 242, 255)
	_line(25, 7, 7, 25, 2, 175, 242, 255)
	# Faceted octagonal ice core
	_diamond(16, 16, 9, 9, 52, 154, 218)
	_shaded_sphere(16.0, 16.0, 7.6, Color(0.20, 0.56, 0.86), Color(0.45, 0.88, 1.0), Color(0.84, 0.98, 1.0), Color(1.0, 1.0, 1.0))
	_rect(12, 12, 3, 2, 255, 255, 255)
	_px(19, 19, 220, 250, 255)
	_apply_outline()
	# Frost sparkle pixels
	_px(6, 10, 255, 255, 255, 230, 2)
	_px(25, 22, 220, 250, 255, 230, 2)


static func _draw_ball_lightning() -> void:
	# Electric violet-white orb
	_shaded_sphere(16.0, 16.0, 8.8, Color(0.32, 0.14, 0.68), Color(0.62, 0.34, 0.98), Color(0.88, 0.72, 1.0), Color(1.0, 1.0, 1.0))
	# Crackling yellow zigzag arcs
	_line(5, 9, 11, 12, 2, 255, 234, 70)
	_line(11, 12, 8, 17, 2, 255, 248, 150)
	_line(20, 11, 26, 7, 2, 255, 234, 70)
	_line(22, 17, 27, 22, 2, 255, 234, 70)
	_line(14, 24, 18, 28, 2, 255, 244, 120)
	_line(14, 10, 18, 16, 2, 255, 255, 240)
	_line(18, 16, 14, 22, 2, 255, 245, 130)
	_apply_outline()
	_px(27, 6, 255, 255, 210, 240, 2)
	_px(4, 10, 255, 255, 210, 240, 2)


static func _draw_ball_meteor() -> void:
	# Blazing diagonal comet ring + trail
	_line(17, 15, 28, 4, 4, 235, 96, 18)
	_line(15, 17, 26, 6, 2, 255, 216, 86)
	_ring(13.5, 18.5, 9.5, 11.4, 255, 164, 34)
	_shaded_sphere(13.5, 18.5, 8.2, Color(0.78, 0.28, 0.04), Color(1.0, 0.62, 0.10), Color(1.0, 0.90, 0.36), Color(1.0, 1.0, 0.90))
	_rect(10, 15, 3, 2, 255, 255, 235)
	_apply_outline()
	_rect(26, 12, 2, 2, 255, 210, 70, 230, 2)
	_rect(6, 8, 2, 2, 255, 185, 50, 220, 2)


static func _draw_ball_multi() -> void:
	# Motion streaks behind trio
	_line(4, 24, 10, 19, 2, 255, 120, 220)
	_line(18, 5, 13, 10, 2, 255, 224, 96)
	# Back-top gold ball
	_shaded_sphere(11.0, 11.0, 6.2, Color(0.68, 0.42, 0.06), Color(0.98, 0.78, 0.16), Color(1.0, 0.94, 0.56))
	# Back-right magenta ball
	_shaded_sphere(22.0, 13.0, 6.2, Color(0.58, 0.10, 0.48), Color(0.96, 0.24, 0.78), Color(1.0, 0.68, 0.94))
	# Front-bottom cyan ball
	_shaded_sphere(15.5, 21.5, 6.8, Color(0.10, 0.44, 0.68), Color(0.24, 0.88, 1.0), Color(0.78, 0.98, 1.0))
	_apply_outline()


static func _draw_turret_fireball() -> void:
	# Menacing crimson-magma spiked hazard orb
	_diamond(16, 16, 13, 4, 185, 28, 28)
	_diamond(16, 16, 4, 13, 185, 28, 28)
	_line(6, 6, 26, 26, 3, 150, 22, 24)
	_line(26, 6, 6, 26, 3, 150, 22, 24)
	_shaded_sphere(16.0, 16.0, 8.6, Color(0.28, 0.08, 0.10), Color(0.72, 0.14, 0.14), Color(1.0, 0.42, 0.10), Color(1.0, 0.92, 0.36))
	# Glowing molten eye/core
	_diamond(16, 16, 4, 4, 255, 220, 64)
	_rect(15, 15, 2, 2, 255, 255, 220)
	_apply_outline()


# =============================================================================
# CURRENCIES, COMBAT & HUD
# =============================================================================

static func _draw_scrap() -> void:
	# Isometric 3D beveled amber/copper voxel scrap cube
	_iso_cube(
		16, 17, 10, 5, 11,
		Color(1.0, 0.82, 0.30),  # bright gold-amber top
		Color(0.86, 0.50, 0.14), # warm copper left
		Color(0.58, 0.28, 0.08), # deep bronze right
		Color(1.0, 0.96, 0.72)   # crisp bevel highlight
	)
	# Corner gleam pixels on top face
	_rect(14, 9, 4, 2, 255, 248, 195)
	_px(12, 11, 255, 232, 130)
	_apply_outline()


static func _draw_core_shard() -> void:
	# Glowing faceted magenta-cyan diamond crystal shard
	_diamond(16, 16, 9, 13, 196, 26, 160)
	# Left cyan-violet facet
	for y: int in range(4, 28):
		var half_w: int = int(round((1.0 - absf(float(y - 16)) / 13.0) * 9.0))
		for x: int in range(16 - half_w, 16):
			if y < 16:
				_px(x, y, 120, 244, 255)
			else:
				_px(x, y, 56, 176, 235)
		for x: int in range(16, 16 + half_w + 1):
			if y < 16:
				_px(x, y, 255, 92, 224)
			else:
				_px(x, y, 186, 22, 146)
	# White-hot vertical prism ridge + core gleam
	_line(16, 5, 16, 26, 2, 255, 240, 255)
	_diamond(16, 14, 3, 4, 255, 255, 255)
	_apply_outline()
	_px(7, 8, 220, 255, 255, 240, 2)
	_px(25, 22, 255, 190, 250, 240, 2)


static func _draw_essence() -> void:
	# Glowing tri-elemental Essence crystal flask/orb (Fire orange + Frost cyan + Volt violet)
	_rect(13, 4, 6, 3, 210, 224, 240) # brass/glass stopper neck
	_rect(14, 7, 4, 3, 152, 226, 255)
	_disc(16.0, 18.0, 9.5, 42, 62, 102) # glass vessel rim
	# Swirling tri-element core inside vessel
	_disc(13.0, 19.0, 5.2, 255, 112, 28) # Fire lower-left swirl
	_disc(19.0, 18.5, 5.2, 46, 228, 255) # Frost lower-right swirl
	_disc(16.0, 14.0, 4.8, 178, 92, 255) # Lightning upper swirl
	_diamond(16, 17, 4, 4, 255, 252, 228) # radiant fusion center
	_rect(11, 13, 2, 3, 255, 255, 255) # curved glass specular highlight
	_apply_outline()
	_px(6, 12, 120, 244, 255, 235, 2)
	_px(25, 11, 255, 190, 72, 235, 2)


static func _draw_relic() -> void:
	# Ancient Obsidian Relic: beveled dark-basalt monolith with glowing gold-violet rune crest
	_diamond(16, 16, 11, 13, 36, 34, 52)
	_rect(9, 7, 14, 18, 50, 46, 70)
	_rect(10, 7, 12, 3, 86, 82, 116) # top bevel highlight
	# Ornate gold corner clasps
	_rect(8, 6, 4, 4, 236, 182, 42)
	_rect(20, 6, 4, 4, 236, 182, 42)
	_rect(8, 22, 4, 4, 206, 144, 26)
	_rect(20, 22, 4, 4, 206, 144, 26)
	# Glowing mythic gold-violet central sigil
	_diamond(16, 16, 6, 7, 182, 64, 255)
	_diamond(16, 16, 4, 5, 255, 214, 72)
	_rect(15, 14, 2, 4, 255, 255, 235)
	_apply_outline()
	_px(16, 3, 255, 238, 128, 240, 2)


static func _draw_permit() -> void:
	# Crimson award ribbon tails behind gold seal
	_rect(10, 20, 4, 9, 196, 36, 56)
	_rect(18, 20, 4, 9, 164, 24, 44)
	_px(11, 28, 235, 72, 88)
	_px(19, 28, 210, 56, 72)
	# Embossed golden wax-seal medallion
	_disc(16.0, 14.0, 9.5, 188, 122, 18)
	_disc(16.0, 14.0, 8.0, 245, 188, 38)
	_ring(16.0, 14.0, 6.4, 7.6, 255, 232, 118)
	# Crisp 4-point star emblem in center
	_diamond(16, 14, 5, 2, 255, 250, 210)
	_diamond(16, 14, 2, 5, 255, 250, 210)
	_rect(15, 13, 2, 2, 255, 255, 255)
	_apply_outline()


static func _draw_fever() -> void:
	# Intense rising triple flame (crimson outer -> orange mid -> bright gold/white core)
	_diamond(9, 20, 5, 8, 215, 42, 26)
	_diamond(23, 20, 5, 8, 215, 42, 26)
	_diamond(16, 16, 8, 13, 232, 62, 20)
	_diamond(16, 18, 6, 10, 255, 144, 24)
	_diamond(10, 21, 3, 5, 255, 162, 32)
	_diamond(22, 21, 3, 5, 255, 162, 32)
	_diamond(16, 20, 4, 7, 255, 224, 68)
	_diamond(16, 22, 2, 4, 255, 255, 220)
	_apply_outline()
	_rect(15, 2, 2, 2, 255, 235, 110, 230, 2)


static func _draw_dash() -> void:
	# Speed streaks
	_line(3, 10, 11, 10, 2, 60, 215, 255)
	_line(4, 16, 13, 16, 2, 120, 240, 255)
	_line(3, 22, 10, 22, 2, 48, 175, 235)
	# Sleek angled electric-cyan lightning bolt
	_line(21, 4, 12, 15, 4, 48, 216, 255)
	_line(12, 15, 22, 15, 4, 110, 242, 255)
	_line(22, 15, 13, 27, 4, 34, 186, 245)
	# Inner white-hot highlight core
	_line(20, 6, 14, 14, 2, 225, 255, 255)
	_line(14, 15, 20, 15, 2, 255, 255, 255)
	_line(20, 16, 14, 25, 2, 210, 250, 255)
	_apply_outline()


static func _draw_golden_pinata() -> void:
	# Gleaming 8-point golden voxel star piñata
	_diamond(16, 16, 11, 5, 224, 156, 20)
	_diamond(16, 16, 5, 11, 224, 156, 20)
	_rect(10, 10, 12, 12, 250, 198, 42)
	_diamond(16, 15, 7, 7, 255, 226, 86)
	_rect(12, 11, 4, 3, 255, 252, 200)
	# Festive stripe accents across star
	_line(11, 18, 21, 18, 2, 255, 86, 168)
	_line(12, 20, 20, 20, 1, 74, 235, 255)
	_apply_outline()
	# Orbiting golden micro-cube sparkles
	_rect(4, 5, 3, 3, 255, 236, 98, 255, 2)
	_rect(25, 6, 2, 2, 255, 255, 220, 245, 2)
	_rect(24, 24, 3, 3, 255, 215, 64, 255, 2)


static func _draw_core_pip(active: bool) -> void:
	if active:
		_diamond(16, 16, 11, 11, 186, 24, 152)
		_diamond(16, 16, 8, 8, 255, 66, 214)
		_diamond(16, 15, 5, 5, 255, 184, 248)
		_rect(14, 13, 3, 3, 255, 255, 255)
		_apply_outline()
		_px(6, 7, 130, 250, 255, 240, 2)
		_px(25, 24, 255, 170, 245, 240, 2)
	else:
		_diamond(16, 16, 11, 11, 48, 54, 72)
		_diamond(16, 16, 8, 8, 28, 32, 46)
		# Dark crack through empty core socket
		_line(12, 10, 17, 16, 2, 74, 82, 104)
		_line(17, 16, 14, 22, 2, 74, 82, 104)
		_apply_outline()


static func _draw_bat(charged: bool) -> void:
	if charged:
		# Radiating golden charge shock arcs
		_ring(19.0, 12.0, 10.2, 12.0, 255, 198, 42)
		_ring(19.0, 12.0, 7.6, 8.8, 255, 244, 156)
	# Diagonal maple bat (handle bottom-left -> thick barrel top-right)
	# Pommel & taped grip
	_disc(6.5, 25.5, 2.4, 228, 178, 52)
	_line(7, 25, 13, 19, 3, 46, 52, 68)
	_line(9, 23, 12, 20, 1, 96, 108, 134)
	# Tapered maple barrel
	_line(13, 19, 18, 14, 4, 204, 138, 66)
	_line(18, 14, 25, 7, 6, 232, 172, 92)
	_line(17, 13, 24, 6, 2, 255, 226, 158)
	# Glowing sweet-spot band (cyan standard, blazing gold when charged)
	if charged:
		_line(19, 9, 23, 13, 3, 255, 236, 74)
		_line(20, 9, 23, 12, 1, 255, 255, 240)
	else:
		_line(19, 9, 23, 13, 3, 48, 236, 255)
		_line(20, 9, 23, 12, 1, 225, 255, 255)
	_apply_outline()
	if charged:
		_rect(25, 16, 2, 2, 255, 248, 160, 240, 2)
		_rect(12, 4, 2, 2, 255, 226, 88, 240, 2)


static func _draw_bunt() -> void:
	# Glowing cyan defensive guard barrier arc
	_rect(5, 7, 22, 4, 48, 212, 255)
	_rect(7, 8, 18, 2, 195, 250, 255)
	# Braced horizontal bat behind shield
	_rect(4, 15, 7, 4, 52, 58, 76)
	_rect(11, 14, 16, 6, 226, 162, 82)
	_rect(11, 14, 16, 2, 255, 216, 138)
	_rect(19, 14, 4, 6, 64, 238, 255)
	# Deflected orange impact spark bouncing off shield
	_diamond(16, 5, 3, 3, 255, 214, 66)
	_line(16, 5, 22, 3, 1, 255, 245, 160)
	_apply_outline()


static func _draw_tempo() -> void:
	# Stopwatch / speedometer housing
	_rect(13, 3, 6, 3, 192, 206, 224)
	_disc(16.0, 17.5, 10.8, 72, 86, 112)
	_disc(16.0, 17.5, 9.0, 24, 32, 48)
	# Colored gauge arc (cyan -> gold -> crimson)
	_ring(16.0, 17.5, 6.2, 8.0, 56, 224, 255)
	_rect(16, 9, 9, 5, 255, 198, 42)
	_rect(21, 14, 4, 6, 242, 68, 72)
	# Red speed needle + center pin
	_line(16, 17, 22, 12, 2, 255, 76, 76)
	_disc(16.0, 17.5, 2.2, 235, 244, 255)
	_apply_outline()


# =============================================================================
# 10 HIRED CREW UNITS
# =============================================================================

static func _draw_crew_rookie() -> void:
	# Mini crossed maple bat behind helmet
	_line(6, 26, 26, 6, 4, 224, 164, 86)
	_line(7, 25, 11, 21, 3, 52, 58, 74)
	# Royal-blue batting helmet with curved brim & white emblem
	_disc(15.0, 16.0, 8.2, 36, 108, 224)
	_rect(9, 18, 17, 4, 52, 142, 255)
	_rect(10, 11, 6, 3, 124, 204, 255)
	_rect(14, 13, 3, 3, 255, 255, 255)
	_apply_outline()


static func _draw_crew_cannon() -> void:
	# Angled brass/iron cannon barrel
	_line(8, 20, 22, 10, 7, 134, 98, 44)
	_line(9, 18, 21, 9, 3, 218, 174, 78)
	# Flanged muzzle ring
	_line(20, 7, 25, 13, 3, 245, 206, 92)
	# Glowing cyan ball firing from muzzle
	_shaded_sphere(26.0, 8.0, 3.6, Color(0.14, 0.52, 0.80), Color(0.36, 0.92, 1.0), Color(0.92, 1.0, 1.0))
	# Spoked wooden carriage wheel
	_disc(13.0, 22.5, 5.4, 138, 82, 38)
	_disc(13.0, 22.5, 3.2, 68, 42, 22)
	_rect(12, 21, 2, 3, 224, 186, 86)
	_apply_outline()


static func _draw_crew_drone() -> void:
	# Downward translucent cyan tractor beam
	_diamond(16, 25, 5, 4, 62, 226, 255, 170, 2)
	# Twin rotor arms + 4 rotor pods
	_line(5, 10, 27, 10, 2, 112, 128, 152)
	_rect(3, 8, 6, 3, 176, 226, 255)
	_rect(23, 8, 6, 3, 176, 226, 255)
	# Armored drone chassis + glowing cyan core
	_rect(9, 11, 14, 8, 68, 82, 106)
	_rect(10, 11, 12, 3, 126, 146, 176)
	_disc(16.0, 15.5, 3.4, 52, 238, 255)
	_rect(15, 14, 2, 2, 255, 255, 255)
	_apply_outline()


static func _draw_crew_pro() -> void:
	# Gleaming golden bat behind pro helmet
	_line(6, 26, 26, 6, 4, 248, 198, 48)
	_line(20, 10, 25, 6, 2, 255, 250, 200)
	# Crimson-and-gold pro visor helmet
	_disc(15.0, 16.0, 8.4, 198, 28, 52)
	_rect(11, 9, 8, 3, 255, 204, 52) # gold top crest
	_rect(10, 16, 14, 4, 52, 234, 255) # tactical visor
	_rect(12, 16, 6, 2, 215, 255, 255)
	_rect(9, 20, 16, 3, 238, 176, 36)
	_apply_outline()


static func _draw_crew_pyro() -> void:
	# Rising flame crest on top
	_diamond(16, 8, 6, 6, 255, 110, 24)
	_diamond(16, 9, 3, 4, 255, 232, 76)
	# Heavy orange-red pyro mortar launcher/helmet
	_rect(8, 13, 16, 13, 208, 62, 22)
	_rect(9, 13, 14, 4, 255, 136, 34)
	_rect(11, 18, 10, 4, 255, 218, 72) # furnace visor slit
	_rect(13, 19, 6, 2, 255, 252, 210)
	_rect(7, 24, 18, 3, 96, 44, 34)
	_apply_outline()


static func _draw_crew_cryo() -> void:
	# Ice crystal spire crest
	_diamond(16, 7, 5, 5, 152, 242, 255)
	# Slate-and-cyan cryo cannon / frost visor
	_rect(7, 12, 18, 13, 56, 112, 156)
	_rect(8, 12, 16, 4, 128, 218, 255)
	_rect(10, 17, 12, 4, 42, 238, 255)
	_rect(12, 18, 6, 2, 240, 255, 255)
	# Twin frost nozzle spikes
	_rect(5, 14, 3, 7, 178, 246, 255)
	_rect(24, 14, 3, 7, 178, 246, 255)
	_apply_outline()


static func _draw_crew_tesla() -> void:
	# Stone/steel pedestal + copper coil rings
	_rect(9, 24, 14, 4, 96, 108, 128)
	_rect(13, 13, 6, 12, 168, 92, 44)
	_rect(10, 16, 12, 2, 236, 156, 72)
	_rect(10, 20, 12, 2, 236, 156, 72)
	# Violet-white conductor dome
	_shaded_sphere(16.0, 9.5, 5.0, Color(0.42, 0.22, 0.84), Color(0.76, 0.54, 1.0), Color(0.96, 0.92, 1.0))
	# Crackling yellow arcs
	_line(5, 8, 10, 10, 2, 255, 238, 76)
	_line(22, 10, 27, 7, 2, 255, 238, 76)
	_line(22, 13, 27, 16, 2, 255, 246, 140)
	_apply_outline()


static func _draw_crew_sapper() -> void:
	# Live fuse & bright spark on top
	_line(16, 9, 20, 5, 2, 212, 186, 134)
	# Striped crimson-and-yellow TNT barrel
	_rect(8, 10, 16, 18, 204, 34, 38)
	_rect(9, 10, 5, 18, 238, 68, 64) # left highlight
	_rect(8, 16, 16, 5, 255, 206, 42) # yellow hazard band
	_rect(11, 17, 10, 3, 42, 36, 34)  # TNT dark label bar
	# Iron barrel hoops
	_rect(7, 11, 18, 2, 94, 106, 124)
	_rect(7, 25, 18, 2, 94, 106, 124)
	_apply_outline()
	# Bright sparking fuse star
	_diamond(22, 5, 3, 3, 255, 244, 120, 255, 2)
	_rect(21, 4, 2, 2, 255, 255, 255, 255, 2)


static func _draw_crew_split() -> void:
	# Incoming beam from left -> 3 divergent beams to right!
	_line(3, 16, 12, 16, 3, 235, 250, 255)
	_line(19, 14, 28, 7, 3, 255, 208, 56)   # top gold beam
	_line(19, 16, 29, 16, 3, 56, 238, 255)  # mid cyan beam
	_line(19, 18, 28, 25, 3, 255, 76, 212)  # bottom magenta beam
	# Glowing cyan/gold prism crystal gate in center
	_diamond(15, 16, 6, 10, 62, 224, 255)
	_diamond(15, 16, 3, 6, 255, 252, 235)
	_rect(13, 5, 5, 2, 245, 194, 48)
	_rect(13, 25, 5, 2, 245, 194, 48)
	_apply_outline()


static func _draw_crew_orbital() -> void:
	# Sky-piercing golden-cyan orbital laser beam
	_rect(12, 10, 8, 19, 48, 216, 255)
	_rect(14, 10, 4, 19, 255, 246, 178)
	_rect(15, 10, 2, 19, 255, 255, 255)
	# Orbital satellite wing array at top
	_rect(4, 5, 7, 4, 62, 128, 214)
	_rect(21, 5, 7, 4, 62, 128, 214)
	_rect(11, 4, 10, 7, 238, 186, 48)
	_rect(13, 5, 6, 3, 255, 238, 142)
	# Ground blast flare at base
	_diamond(16, 27, 8, 3, 255, 216, 78)
	_apply_outline()


# =============================================================================
# 8 SHOP UPGRADE GLYPHS
# =============================================================================

static func _draw_upg_damage() -> void:
	# Crimson-gold kinetic impact starburst + cracked voxel
	_diamond(16, 16, 12, 12, 224, 48, 42)
	_line(6, 6, 26, 26, 3, 255, 162, 34)
	_line(26, 6, 6, 26, 3, 255, 162, 34)
	_diamond(16, 16, 7, 7, 255, 222, 68)
	_diamond(16, 16, 4, 4, 255, 255, 235)
	_apply_outline()


static func _draw_upg_crater() -> void:
	# Dramatic voxel crater rim + central orange blast + flying chunks
	_ring(16.0, 20.0, 6.5, 10.5, 146, 118, 92)
	_disc(16.0, 20.0, 6.5, 255, 118, 24)
	_disc(16.0, 20.0, 3.6, 255, 234, 88)
	# Flying rock chunks erupting upward
	_rect(7, 7, 4, 4, 188, 154, 118)
	_rect(14, 4, 4, 4, 214, 176, 134)
	_rect(22, 8, 4, 4, 168, 136, 104)
	_line(16, 16, 9, 10, 2, 255, 184, 52)
	_line(16, 16, 23, 11, 2, 255, 184, 52)
	_apply_outline()


static func _draw_upg_recycle() -> void:
	# Emerald-cyan kinetic recycling arrows around glowing scrap spark
	_ring(16.0, 16.0, 7.2, 10.4, 34, 214, 142)
	# Break ring into 2 directional arcs with bold arrowheads
	_rect(14, 4, 5, 4, 132, 255, 200)
	_line(19, 5, 22, 9, 2, 132, 255, 200)
	_line(19, 10, 22, 9, 2, 132, 255, 200)
	_rect(13, 24, 5, 4, 56, 234, 255)
	_line(13, 27, 10, 23, 2, 56, 234, 255)
	_line(13, 22, 10, 23, 2, 56, 234, 255)
	# Inner amber scrap spark
	_diamond(16, 16, 4, 4, 255, 212, 64)
	_rect(15, 15, 2, 2, 255, 255, 225)
	_apply_outline()


static func _draw_upg_synergy() -> void:
	# Glowing triangle linking cyan, gold, and magenta synergy orbs
	_line(16, 7, 8, 22, 2, 226, 246, 255)
	_line(16, 7, 24, 22, 2, 226, 246, 255)
	_line(8, 22, 24, 22, 2, 226, 246, 255)
	_shaded_sphere(16.0, 7.5, 4.4, Color(0.76, 0.48, 0.08), Color(1.0, 0.84, 0.22), Color(1.0, 0.98, 0.78))
	_shaded_sphere(8.5, 22.0, 4.4, Color(0.10, 0.48, 0.74), Color(0.28, 0.90, 1.0), Color(0.84, 1.0, 1.0))
	_shaded_sphere(23.5, 22.0, 4.4, Color(0.62, 0.12, 0.52), Color(0.98, 0.30, 0.82), Color(1.0, 0.78, 0.96))
	_apply_outline()


static func _draw_upg_expand() -> void:
	# Center isometric voxel plot tile
	_iso_cube(
		16, 17, 6, 3, 5,
		Color(0.34, 0.84, 0.44),
		Color(0.56, 0.42, 0.26),
		Color(0.40, 0.28, 0.18),
		Color(0.72, 0.98, 0.74)
	)
	# 4 bold emerald outward expansion corner arrows
	_line(5, 5, 10, 10, 2, 62, 242, 138)
	_rect(4, 4, 4, 2, 168, 255, 200); _rect(4, 4, 2, 4, 168, 255, 200)
	_line(27, 5, 22, 10, 2, 62, 242, 138)
	_rect(24, 4, 4, 2, 168, 255, 200); _rect(26, 4, 2, 4, 168, 255, 200)
	_line(5, 27, 10, 22, 2, 62, 242, 138)
	_rect(4, 26, 4, 2, 168, 255, 200); _rect(4, 24, 2, 4, 168, 255, 200)
	_line(27, 27, 22, 22, 2, 62, 242, 138)
	_rect(24, 26, 4, 2, 168, 255, 200); _rect(26, 24, 2, 4, 168, 255, 200)
	_apply_outline()


static func _draw_upg_ascend() -> void:
	# Radiant golden triple-chevron wing crest rising toward a star
	_line(6, 25, 16, 17, 3, 224, 152, 24)
	_line(26, 25, 16, 17, 3, 224, 152, 24)
	_line(7, 19, 16, 11, 3, 255, 198, 42)
	_line(25, 19, 16, 11, 3, 255, 198, 42)
	_line(9, 13, 16, 6, 3, 255, 242, 134)
	_line(23, 13, 16, 6, 3, 255, 242, 134)
	# Crown star
	_diamond(16, 5, 3, 3, 255, 255, 240)
	_apply_outline()


static func _draw_upg_offline() -> void:
	# Warm brass-and-cyan crescent moon + sleeping clockwork gear
	_disc(15.0, 16.0, 9.5, 245, 196, 56)
	_disc(19.5, 13.0, 7.6, 0, 0, 0, 255, 0) # carve clean crescent
	# Re-clear carved pixels cleanly so outline traces true crescent
	for y: int in range(3, 24):
		for x: int in range(11, 29):
			var dx: float = float(x) + 0.5 - 19.5
			var dy: float = float(y) + 0.5 - 13.0
			if dx * dx + dy * dy <= 7.4 * 7.4:
				var p: int = y * ICON_SIZE + x
				_mask[p] = 0
				var o: int = p * 4
				_buf[o] = 0; _buf[o + 1] = 0; _buf[o + 2] = 0; _buf[o + 3] = 0
	# Bright cyan-white star + golden scrap spark inside crescent hollow
	_diamond(22, 11, 3, 3, 110, 242, 255)
	_rect(21, 10, 2, 2, 255, 255, 255)
	_rect(23, 20, 4, 4, 255, 212, 68)
	_apply_outline()


static func _draw_upg_auto() -> void:
	# Automated cyan-gold cogwheel + crisp auto-aim reticle
	_rect(14, 4, 4, 24, 152, 174, 202)
	_rect(4, 14, 24, 4, 152, 174, 202)
	_line(7, 7, 25, 25, 3, 132, 154, 184)
	_line(25, 7, 7, 25, 3, 132, 154, 184)
	_disc(16.0, 16.0, 8.6, 86, 108, 138)
	_disc(16.0, 16.0, 5.8, 28, 42, 64)
	# Glowing cyan-gold targeting core
	_ring(16.0, 16.0, 3.2, 4.8, 52, 232, 255)
	_rect(15, 15, 2, 2, 255, 224, 68)
	_apply_outline()


static func _draw_refinery() -> void:
	# Brass smelting crucible pouring radiant cyan-gold transmuted energy + rising sparks
	_rect(8, 12, 16, 13, 152, 102, 42) # crucible body
	_rect(9, 12, 5, 13, 224, 168, 66)  # warm brass left highlight
	_rect(6, 10, 20, 3, 245, 198, 76)  # wide lip rim
	_rect(10, 25, 12, 3, 98, 64, 28)   # heavy foundry base
	# Molten glowing gold-cyan pool inside rim
	_rect(9, 9, 14, 3, 255, 212, 64)
	_rect(12, 9, 8, 2, 118, 248, 255)
	# Twin alchemy/transmute chevron arcs rising above crucible
	_line(11, 7, 16, 3, 2, 96, 238, 255)
	_line(16, 3, 21, 7, 2, 255, 218, 78)
	_diamond(16, 18, 3, 3, 255, 224, 86)
	_apply_outline()
	_px(7, 6, 255, 236, 120, 240, 2)
	_px(24, 6, 130, 250, 255, 240, 2)


# =============================================================================
# MILESTONE 3: POISON, ECHO CLONE & DEMOLITION CONTRACTS
# =============================================================================

static func _draw_poison() -> void:
	# Glowing venomous emerald-lime acid orb with rising toxic bubbles & drip droplets
	_shaded_sphere(16.0, 17.5, 9.2, Color(0.08, 0.36, 0.12), Color(0.22, 0.84, 0.24), Color(0.68, 1.0, 0.38), Color(0.94, 1.0, 0.82))
	# Toxic bio-droplet swirl & bubbles inside orb
	_disc(12.5, 16.0, 2.4, 210, 255, 128)
	_disc(19.0, 20.5, 2.0, 140, 248, 86)
	_rect(14, 13, 2, 2, 248, 255, 224)
	# Rising venom bubbles above sphere
	_disc(12.0, 6.5, 2.4, 86, 236, 78)
	_px(11, 6, 235, 255, 200)
	_disc(21.0, 8.0, 2.8, 128, 252, 92)
	_px(20, 7, 240, 255, 210)
	# Dripping acid trail at bottom
	_rect(14, 26, 3, 3, 76, 224, 68)
	_apply_outline()
	_px(25, 13, 185, 255, 110, 235, 2)
	_px(6, 14, 150, 255, 92, 225, 2)


static func _draw_void() -> void:
	# Black singularity core with a tilted violet accretion ring and infalling sparks
	_ring(16.0, 16.0, 10.0, 13.0, 112, 52, 210, 230)
	_ring(16.0, 16.0, 7.5, 10.0, 176, 112, 255)
	_shaded_sphere(16.0, 16.0, 7.0, Color(0.02, 0.01, 0.05), Color(0.08, 0.03, 0.16), Color(0.24, 0.10, 0.42), Color(0.78, 0.60, 1.0))
	_disc(16.0, 16.0, 3.2, 6, 2, 14)
	# Accretion band cutting across the core
	_line(4, 19, 28, 13, 2, 214, 176, 255)
	_line(6, 19, 26, 14, 1, 250, 240, 255)
	# Infalling sparks
	_px(5, 6, 230, 200, 255)
	_px(26, 25, 210, 170, 255)
	_px(27, 7, 190, 140, 255)
	_apply_outline()


static func _draw_echo_clone() -> void:
	# Rear ghostly holographic afterimage (deep cyan-blue)
	_disc(10.0, 9.5, 3.6, 34, 136, 204)
	_rect(7, 13, 6, 9, 28, 114, 182)
	_rect(7, 22, 2, 5, 24, 96, 156)
	_rect(11, 22, 2, 5, 24, 96, 156)
	# Front bright holographic Echo Clone batter silhouette + swinging cyan arc
	_ring(20.0, 14.0, 8.2, 10.2, 74, 242, 255, 215, 2)
	_disc(18.0, 9.5, 4.0, 88, 240, 255)
	_rect(17, 8, 3, 2, 235, 255, 255) # bright visor glint
	_rect(15, 14, 7, 9, 44, 206, 244)
	_rect(16, 14, 3, 8, 152, 250, 255)
	_rect(15, 23, 3, 5, 36, 174, 222)
	_rect(19, 23, 3, 5, 36, 174, 222)
	# Glowing holographic bat extended forward
	_line(21, 16, 28, 9, 3, 168, 252, 255)
	_line(22, 15, 28, 9, 1, 255, 255, 255)
	_apply_outline()


static func _draw_contract_mine() -> void:
	# High-contrast RED MINE silhouette for Demolition Contract visual demonstration
	# 8 sharp naval/turret mine spikes
	_diamond(16, 16, 14, 3, 220, 32, 38)
	_diamond(16, 16, 3, 14, 220, 32, 38)
	_line(6, 6, 26, 26, 3, 198, 24, 34)
	_line(26, 6, 6, 26, 3, 198, 24, 34)
	# Heavy crimson-red iron mine sphere
	_shaded_sphere(16.0, 16.0, 8.8, Color(0.46, 0.05, 0.08), Color(0.88, 0.14, 0.18), Color(1.0, 0.36, 0.28), Color(1.0, 0.86, 0.72))
	# Glowing red-hot danger center eye
	_disc(16.0, 16.0, 3.2, 255, 86, 64)
	_rect(15, 15, 2, 2, 255, 238, 196)
	_apply_outline()


static func _draw_contract_parry() -> void:
	# High-contrast CYAN COUNTERSHOT silhouette: deflected shield arc + blazing cyan return bolt
	# Curved cyan parry impact arc on left-bottom
	_line(5, 22, 11, 13, 3, 46, 224, 255)
	_line(11, 13, 17, 25, 3, 46, 224, 255)
	_line(7, 21, 11, 15, 2, 210, 255, 255)
	# Glowing cyan countershot bolt rocketing up-right
	_line(11, 16, 26, 6, 4, 38, 212, 255)
	_line(12, 16, 25, 7, 2, 220, 255, 255)
	# Crisp arrowhead tip
	_line(20, 6, 27, 6, 3, 74, 242, 255)
	_line(26, 6, 26, 13, 3, 74, 242, 255)
	_rect(24, 6, 3, 3, 255, 255, 255)
	# Bright parry clash spark at reflection vertex
	_diamond(11, 16, 4, 4, 255, 255, 255)
	_apply_outline()
	_px(27, 15, 120, 248, 255, 235, 2)
	_px(16, 6, 120, 248, 255, 235, 2)


static func _draw_contract_thermal() -> void:
	# Colliding Fire (left orange) + Frost (right cyan) halves with white-hot Thermal Shock burst
	_disc(11.5, 16.5, 7.6, 242, 86, 24)
	_disc(10.5, 15.5, 4.4, 255, 194, 54)
	_disc(20.5, 16.5, 7.6, 38, 198, 255)
	_disc(21.5, 15.5, 4.4, 176, 248, 255)
	# Central cracking thermal shockwave lightning seam
	_line(16, 5, 14, 13, 2, 255, 255, 255)
	_line(14, 13, 18, 19, 2, 255, 255, 255)
	_line(18, 19, 16, 27, 2, 255, 255, 255)
	_diamond(16, 16, 4, 4, 255, 252, 224)
	_apply_outline()


static func _draw_contract_target() -> void:
	# Precision gold/cyan Called Shot reticle locked onto a structural tower window
	# Tower window voxel silhouette behind reticle
	_rect(9, 8, 14, 16, 78, 92, 120)
	_rect(11, 10, 10, 12, 34, 46, 70)
	_rect(12, 11, 8, 4, 255, 196, 52) # lit window pane
	# Bold cyan-gold sniper bullseye ring & crosshairs
	_ring(16.0, 16.0, 8.2, 10.4, 56, 236, 255)
	_line(16, 3, 16, 9, 2, 255, 214, 56)
	_line(16, 23, 16, 29, 2, 255, 214, 56)
	_line(3, 16, 9, 16, 2, 255, 214, 56)
	_line(23, 16, 29, 16, 2, 255, 214, 56)
	_diamond(16, 16, 3, 3, 255, 236, 96)
	_rect(15, 15, 2, 2, 255, 255, 255)
	_apply_outline()


