class_name UpgradeTierVisuals
extends RefCounted

## Procedural physical upgrade transformation meshes and tier palettes (Lv 1 / 10 / 25 / 50 / 100 / 250).
## Zero external assets: returns face-culled sub-voxel cell lists and tier visual parameters for
## Pitching Cannons (6 tiers), Player Bat & Armor (6 tiers), Magnet Drones, and Orbital Beams.

const VISUAL_TIER_THRESHOLDS: Array[int] = [1, 10, 25, 50, 100, 250]

const TIER_ACCENTS: Array[Color] = [
	Color(0.84, 0.66, 0.36), # Tier 0 (Lv 1+): Brass / Maple
	Color(0.76, 0.84, 0.94), # Tier 1 (Lv 10+): Reinforced Steel / Alloy
	Color(1.00, 0.74, 0.20), # Tier 2 (Lv 25+): Pneumatic / Hydraulic Gold
	Color(0.30, 0.94, 1.00), # Tier 3 (Lv 50+): Artillery / Plasma Cyan
	Color(0.68, 0.42, 1.00), # Tier 4 (Lv 100+): Electromagnetic Rail Violet
	Color(1.00, 0.88, 0.34), # Tier 5 (Lv 250+): Quantum / Plasma Supergold
]


static func tier_for_level(level: int) -> int:
	var lv: int = maxi(0, level)
	var t: int = 0
	for i: int in range(1, VISUAL_TIER_THRESHOLDS.size()):
		if lv >= VISUAL_TIER_THRESHOLDS[i]:
			t = i
	return t


static func get_tier_accent(tier: int) -> Color:
	return TIER_ACCENTS[clampi(tier, 0, TIER_ACCENTS.size() - 1)]


static func build_cannon_barrel_cells(tier: int) -> Array:
	var t: int = clampi(tier, 0, 5)
	var cells: Array = []
	var brass := Color(0.92, 0.72, 0.24)
	var steel := Color(0.42, 0.46, 0.54)
	var dark_steel := Color(0.18, 0.20, 0.26)
	var chrome := Color(0.78, 0.84, 0.90)
	var accent: Color = get_tier_accent(t)

	if t == 0:
		# Tier 0 (Lv 1): Classic flanged brass/steel barrel + side recoil springs
		for z: int in range(-11, 3):
			var is_flange: bool = (z == -11 or z == -10 or z == -5 or z == 2)
			var r: int = 2 if is_flange else 1
			for x: int in range(-r, r + 1):
				for y: int in range(-r, r + 1):
					if is_flange and abs(x) == 2 and abs(y) == 2:
						continue
					if z <= -10 and abs(x) + abs(y) <= 1:
						continue
					var finish: Color = steel if is_flange else brass
					if z == -9 or z == -6:
						finish = Color(0.09, 0.12, 0.19)
					elif z == -11:
						finish = brass if x == 0 or y == 0 else chrome
					cells.append([x, y, z, finish, 3, 0])
		for s: int in [-3, 3]:
			for z: int in range(-5, 2):
				cells.append([s, 0, z, chrome if (z & 1) == 0 else steel, 3, 0])
	elif t == 1:
		# Tier 1 (Lv 10): Reinforced heavy riveted steel cannon + muzzle brake collar
		for z: int in range(-12, 3):
			var is_flange: bool = (z == -12 or z == -11 or z == -7 or z == -3 or z == 2)
			var r: int = 2 if is_flange else 1
			for x: int in range(-r, r + 1):
				for y: int in range(-r, r + 1):
					if is_flange and abs(x) == 2 and abs(y) == 2:
						continue
					if z <= -11 and abs(x) + abs(y) <= 1:
						continue
					var finish: Color = chrome if is_flange else dark_steel
					if z == -12 and (x == 0 or y == 0):
						finish = brass
					cells.append([x, y, z, finish, 3, 0])
		for s: int in [-3, 3]:
			for z: int in range(-7, 2):
				cells.append([s, 0, z, steel if (z & 1) == 0 else dark_steel, 3, 0])
				cells.append([s, -1, z, brass if z == -7 else dark_steel, 3, 0])
	elif t == 2:
		# Tier 2 (Lv 25): Twin pneumatic parallel barrels + bronze pressure manifold
		for bx: int in [-2, 2]:
			for z: int in range(-12, 3):
				var is_ring: bool = (z == -12 or z == -6 or z == 1)
				for dx: int in range(-1, 2):
					for dy: int in range(-1, 2):
						if not is_ring and abs(dx) == 1 and abs(dy) == 1:
							continue
						if z == -12 and dx == 0 and dy == 0:
							continue
						var c: Color = accent if is_ring else steel
						cells.append([bx + dx, dy, z, c, 3, 2 if is_ring else 0])
		for z: int in range(-6, 3):
			cells.append([0, 0, z, dark_steel, 3, 0])
			cells.append([0, 1, z, brass if (z & 1) == 0 else dark_steel, 3, 0])
	elif t == 3:
		# Tier 3 (Lv 50): Industrial triple-brace heavy artillery + cyan cooling vents
		for z: int in range(-13, 3):
			var is_rib: bool = (z == -13 or z == -9 or z == -5 or z == 2)
			for x: int in range(-2, 3):
				for y: int in range(-2, 3):
					if abs(x) == 2 and abs(y) == 2:
						continue
					if z <= -12 and abs(x) <= 1 and abs(y) <= 1:
						continue
					var c: Color = dark_steel
					var em: int = 0
					if is_rib:
						c = chrome if abs(x) + abs(y) >= 2 else steel
					elif abs(x) == 2 and (z & 1) == 0:
						c = accent
						em = 8
					elif y == 2 and x == 0:
						c = brass
					cells.append([x, y, z, c, 3, em])
		for s: int in [-3, 3]:
			for z: int in range(-8, 2):
				cells.append([s, -1, z, brass if z == -8 else dark_steel, 3, 0])
	elif t == 4:
		# Tier 4 (Lv 100): Electromagnetic split-railgun twin rails + pulsing magnetic coils
		for z: int in range(-14, 3):
			var is_coil: bool = (z == -11 or z == -7 or z == -3 or z == 1)
			for rx: int in [-2, 2]:
				for y: int in range(-1, 2):
					var c: Color = chrome if y == 0 else dark_steel
					cells.append([rx, y, z, c, 3, 0])
			if is_coil:
				for x: int in range(-3, 4):
					cells.append([x, 2, z, accent if abs(x) <= 1 else dark_steel, 3, 10 if abs(x) <= 1 else 0])
					cells.append([x, -2, z, accent if abs(x) <= 1 else dark_steel, 3, 10 if abs(x) <= 1 else 0])
			if z >= -12:
				cells.append([0, 0, z, accent, 6, 12])
		for x: int in range(-2, 3):
			for y: int in range(-2, 3):
				cells.append([x, y, 2, dark_steel, 3, 0])
	else:
		# Tier 5 (Lv 250): Plasma accelerator quad-rail supercannon + blazing containment core
		for z: int in range(-15, 3):
			var is_ring: bool = (z == -13 or z == -9 or z == -5 or z == -1 or z == 2)
			for rx: int in [-2, 2]:
				for ry: int in [-2, 2]:
					cells.append([rx, ry, z, dark_steel if (z & 1) == 0 else chrome, 3, 0])
			if is_ring:
				for x: int in range(-3, 4):
					for y: int in range(-3, 4):
						if abs(x) == 3 and abs(y) == 3:
							continue
						if abs(x) <= 1 and abs(y) <= 1:
							continue
						var is_tip: bool = (abs(x) == 3 or abs(y) == 3)
						cells.append([x, y, z, accent if is_tip else dark_steel, 3, 12 if is_tip else 0])
			if z >= -13:
				cells.append([0, 0, z, Color(1.0, 0.94, 0.52), 6, 14])
	return cells


static func build_player_bat_cells(tier: int) -> Array:
	var t: int = clampi(tier, 0, 5)
	var cells: Array = []
	var col_belt := Color(0.18, 0.14, 0.12)
	var col_glove := Color(0.18, 0.19, 0.24)
	var col_wrap := Color(0.92, 0.90, 0.86)
	var col_brass := Color(0.92, 0.72, 0.24)
	var col_wood := Color(0.82, 0.60, 0.34)
	var col_wood_tip := Color(0.92, 0.72, 0.42)
	var col_alloy := Color(0.70, 0.76, 0.84)
	var col_alloy_dark := Color(0.24, 0.28, 0.36)
	var col_obsidian := Color(0.12, 0.13, 0.18)
	var col_jacket_dark := Color(0.11, 0.17, 0.28)
	var accent: Color = get_tier_accent(t)

	# Flanged pommel knob (x=0)
	var pommel_col: Color = accent if t >= 3 else col_brass
	for y: int in range(-1, 2):
		for z: int in range(-1, 2):
			if abs(y) + abs(z) <= 1:
				cells.append([0, y, z, pommel_col, 3, 6 if t >= 4 else 0])
	# Spiral-wrapped grip (x=1..6)
	for x: int in range(1, 7):
		cells.append([x, 0, 0, col_belt if (x & 1) == 0 else col_glove, 15, 0])
		if x == 2 or x == 4 or x == 6:
			cells.append([x, 0, 1 if (x % 4 == 0) else -1, col_wrap, 15, 0])
	# Collar ring (x=7)
	for y: int in range(-1, 2):
		for z: int in range(-1, 2):
			if abs(y) + abs(z) <= 1:
				cells.append([7, y, z, pommel_col, 3, 0])
	# Tapered neck (x=8..11)
	var neck_col: Color = col_wood if t == 0 else (col_alloy if t == 1 else col_alloy_dark)
	var neck_st: int = 2 if t == 0 else 3
	for x: int in range(8, 12):
		for y: int in range(-1, 2):
			for z: int in range(-1, 2):
				if abs(y) + abs(z) <= 1:
					cells.append([x, y, z, neck_col, neck_st, 0])

	# Barrel (x=12..22+, leaving x=16..18 recessed for glowing BatSweetSpotBand)
	var max_x: int = 23 if t <= 1 else (24 if t <= 3 else 25)
	for x: int in range(12, max_x):
		if x >= 16 and x <= 18:
			continue
		var is_ring: bool = (x == 15 or x == 19)
		var is_cap: bool = (x == max_x - 1)
		for y: int in range(-1, 2):
			for z: int in range(-1, 2):
				if is_cap and abs(y) + abs(z) > 1:
					continue
				var c: Color = col_wood
				var st: int = 2
				var em: int = 0
				if t == 0:
					c = col_brass if (is_ring or is_cap) else (col_wood_tip if x >= 20 else col_wood)
					st = 3 if (is_ring or is_cap) else 2
					if x in [12, 21]:
						c = col_jacket_dark
					elif not is_ring and not is_cap and y == 1:
						c = col_wood_tip
				elif t == 1:
					# Alloy bat: titanium cylinder + chrome rings
					c = col_brass if is_ring else (col_alloy_dark if x in [12, 21] else col_alloy)
					st = 3
				elif t == 2:
					# Hydraulic Maul: heavy piston head + hazard gold collars
					c = accent if (is_ring or is_cap) else (col_alloy if y == 1 else col_alloy_dark)
					st = 3
				elif t == 3:
					# Plasma Buster: split vented barrel with glowing cyan vents
					c = accent if (is_ring or (x >= 20 and abs(y) == 1 and z == 0)) else col_obsidian
					st = 3
					if is_ring or (x >= 20 and abs(y) == 1 and z == 0):
						em = 10
				else:
					# Quantum Breaker (Tiers 4-5): obsidian/gold blade-barrel + glowing core prongs
					c = accent if (is_ring or is_cap or (x >= 20 and abs(y) == 1)) else col_obsidian
					st = 3
					if is_ring or is_cap or (x >= 20 and abs(y) == 1):
						em = 12
				cells.append([x, y, z, c, st, em])

	# Tier-specific exterior attachments
	if t == 2:
		# Hydraulic piston side struts along x=13..22
		for sy: int in [-2, 2]:
			for x: int in range(13, 23):
				cells.append([x, sy, 0, col_brass if (x == 14 or x == 21) else col_alloy, 3, 0])
	elif t == 3:
		# Plasma buster forked emitter fins
		for sz: int in [-2, 2]:
			for x: int in range(14, 24):
				cells.append([x, 0, sz, accent if x >= 21 else col_alloy_dark, 3, 10 if x >= 21 else 0])
	elif t >= 4:
		# Quantum breaker quad harmonic prongs + energy tip
		for sy: int in [-2, 2]:
			for x: int in range(13, 25):
				cells.append([x, sy, 0, accent if x >= 20 else col_obsidian, 3, 12 if x >= 20 else 0])
		for sz: int in [-2, 2]:
			for x: int in range(19, 25):
				cells.append([x, 0, sz, Color(1.0, 0.94, 0.56) if t >= 5 else accent, 6, 13])

	# Distinct silhouettes even with bloom disabled.
	if t == 1:
		for x in [14,21]:
			for side in [-2,2]:
				cells.append([x,side,0,col_alloy_dark,3,0])
	elif t == 2:
		for x in [14,21]:
			for side in [-3,3]:
				cells.append([x,side,0,col_obsidian,3,0])
	elif t == 3:
		for x in range(17,22):
			for side in [-2,2]:
				cells.append([x,side,0,col_alloy_dark if x%2 else accent,3,5])
	elif t >= 4:
		for side in [-1,1]:
			for x in range(18,24):
				cells.append([x,side*3,0,accent if x%2 else col_obsidian,3,8])
			if t == 5:
				for x in range(21,26):
					cells.append([x,side*4,0,col_brass if x<24 else accent,6,10])
				cells.append([26,side*3,0,accent,6,12])
	return cells


static func build_player_armor_addon_cells(tier: int) -> Array:
	var t: int = clampi(tier, 0, 5)
	if t <= 0:
		return []
	var cells: Array = []
	var steel := Color(0.72, 0.78, 0.86)
	var dark := Color(0.16, 0.19, 0.26)
	var accent: Color = get_tier_accent(t)
	var em: int = 0 if t < 3 else (9 if t == 3 else 12)

	# Escalating armored shoulder pauldrons mounted on torso flanks (x = +-4)
	for side: int in [-4, 4]:
		cells.append([side, 5, 0, steel if t == 1 else accent, 3, em])
		cells.append([side, 6, 0, dark if t <= 2 else accent, 3, em])
		if t >= 2:
			cells.append([side, 5, -1, dark, 3, 0])
			cells.append([side, 5, 1, dark, 3, 0])
			cells.append([side, 6, 1, accent, 3, em])
		if t >= 3:
			cells.append([side + signi(side), 6, 0, accent, 3, em])
		if t >= 4:
			cells.append([side, 7, 0, Color(1.0, 0.92, 0.48) if t >= 5 else accent, 6, 13])
			cells.append([side, 7, 1, dark, 3, 0])

		if t >= 3:
			for y in range(3,6):
				cells.append([side,y,2,steel if y==4 else dark,3,0])
		if t >= 4:
			for y in range(6,9 if t==4 else 11):
				cells.append([side,y,3,accent if y%2 else dark,3,em])
		if t == 5:
			for y in range(7,10):
				cells.append([side+signi(side),y,3,accent,6,12])
	return cells


static func get_drone_tier_visual(tier: int) -> Dictionary:
	var t: int = clampi(tier, 0, 5)
	return {
		"ring_scale": 1.0 + float(t) * 0.14,
		"show_outer_ring": t >= 1,
		"show_halo_ring": t >= 3,
		"accent": get_tier_accent(t),
		"core_energy": 3.0 + float(t) * 0.65,
	}


static func get_orbital_tier_visual(tier: int) -> Dictionary:
	var t: int = clampi(tier, 0, 5)
	var col := Color(0.85, 0.96, 1.0, 0.95)
	var light_col := Color(0.75, 0.95, 1.0)
	match t:
		1:
			col = Color(0.45, 0.96, 1.0, 0.96)
			light_col = Color(0.45, 0.96, 1.0)
		2:
			col = Color(1.0, 0.86, 0.28, 0.96)
			light_col = Color(1.0, 0.84, 0.24)
		3:
			col = Color(0.42, 0.98, 0.96, 0.98)
			light_col = Color(0.32, 0.98, 1.0)
		4:
			col = Color(0.82, 0.48, 1.0, 0.98)
			light_col = Color(0.78, 0.44, 1.0)
		5:
			col = Color(1.0, 0.94, 0.52, 1.0)
			light_col = Color(1.0, 0.90, 0.36)
	return {
		"width_scale": 3.2 + float(t) * 0.42,
		"beam_color": col,
		"light_color": light_col,
		"light_energy": 12.0 + float(t) * 1.4,
		"extra_ring": t >= 2,
	}


static func evaluate_tier_changes(
	bat_lv: int,
	cannon_lv: int,
	drone_lv: int,
	crew_lv: int,
	orbital_lv: int,
	cache: PackedInt32Array
) -> Dictionary:
	# Pure acyclic tier transition detector; cache layout: [0]=bat, [1]=cannon, [2]=drone, [3]=crew, [4]=orbital.
	var bat_t: int = tier_for_level(bat_lv)
	var cannon_t: int = tier_for_level(cannon_lv)
	var drone_t: int = tier_for_level(drone_lv)
	var crew_t: int = tier_for_level(crew_lv)
	var orbital_t: int = tier_for_level(orbital_lv)

	var bat_changed: bool = (bat_t != cache[0])
	var bat_evolved: bool = (cache[0] >= 0 and bat_t > cache[0])
	var crew_changed: bool = (cannon_t != cache[1] or drone_t != cache[2] or crew_t != cache[3])
	var crew_evolved: int = -1
	if cache[1] >= 0 and cannon_t > cache[1]:
		crew_evolved = maxi(crew_evolved, cannon_t)
	if cache[2] >= 0 and drone_t > cache[2]:
		crew_evolved = maxi(crew_evolved, drone_t)
	if cache[3] >= 0 and crew_t > cache[3]:
		crew_evolved = maxi(crew_evolved, crew_t)

	cache[0] = bat_t
	cache[1] = cannon_t
	cache[2] = drone_t
	cache[3] = crew_t
	cache[4] = orbital_t
	return {
		"bat_changed": bat_changed,
		"bat_evolved": bat_evolved,
		"crew_changed": crew_changed,
		"crew_evolved": crew_evolved,
	}
