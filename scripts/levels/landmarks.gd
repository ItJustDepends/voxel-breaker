extends RefCounted
## All architecture is authored into the bulk edit before objectives and HP scaling.
## Nothing here draws a replacement model over the live grid.
const P := preload("res://scripts/levels/palettes.gd")
const OAK := P.MAT_TIMBER_OAK
const WOOD := P.MAT_TIMBER_DARK
const IRON := P.MAT_SLATE_ROOF
const BRASS := P.MAT_INDUSTRIAL_PIPE
const LIGHT := P.MAT_GLASS
const RED := P.MAT_TERRACOTTA_ROOF
# Structural frost uses the white plaster and glass palette. Snowpack is terrain.
const SNOW := P.MAT_PLASTER
const ICE := P.MAT_GLASS

# Front-facing spoked wheel with solid axle, double rim and projecting paddles.
static func _wheel(g: VoxelGrid, x: int, y: int, z: int, r: int, timber := false) -> void:
	var rim := WOOD if timber else IRON
	var face := OAK if timber else BRASS
	for i in range(-r - 1, r + 2):
		for j in range(-r - 1, r + 2):
			var radius := roundi(Vector2(i, j).length())
			var spoke := i * j == 0 or absi(i) - absi(j) in [0, 1]
			if radius == r or radius == r - 1 or (radius < r and spoke):
				g.set_voxel(x + i, y + j, z, rim)
				g.set_voxel(x + i, y + j, z + 1, face if radius != r else rim)
			if radius == r + 1 and (absi(i) + absi(j)) % 3 != 0 and Vector2(maxi(0, absi(i) - 1), absi(j)).length() < r + 0.5:
				g.fill_box(x + i, y + j, z - 1, x + i, y + j, z + 1, face)
			if radius <= 1:
				g.fill_box(x + i, y + j, z, x + i, y + j, z + 2, rim)
	g.set_voxel(x, y, z + 2, BRASS)


static func _tank(g: VoxelGrid, x: int, base: int, z: int, r: int, h: int, paint: int) -> void:
	# Hollow shells expose the riser and internal condenser plates on breach.
	for y in range(h):
		var ring := y == 0 or y == h - 2 or y % 6 == 1
		for i in range(-r, r + 1):
			for j in range(-r, r + 1):
				var d := roundi(Vector2(i, j).length())
				if d == r or (d < r and y == h - 1):
					g.set_voxel(x + i, base + y, z + j, IRON if ring else paint)
				elif d < r and y % 6 == 3 and j == 0:
					g.set_voxel(x + i, base + y, z, BRASS)
	g.fill_box(x, base, z, x, base + h, z, BRASS)
	g.fill_box(x - 1, base + h, z - 1, x + 1, base + h, z + 1, IRON)
	g.fill_box(x, base, z + r + 1, x, base + h - 1, z + r + 1, BRASS)


static func mill(g: VoxelGrid) -> void:
	# Millrace, projecting axle through the arch and a raised timber flume.
	g.fill_box(36, 4, 48, 56, 4, 51, LIGHT)
	for x in [36, 56]:
		g.fill_box(x, 4, 47, x, 6, 51, WOOD)
	g.fill_box(45, 14, 46, 47, 16, 49, WOOD)
	_wheel(g, 46, 15, 49, 9, true)
	g.fill_box(53, 23, 30, 56, 24, 49, OAK)
	g.fill_box(54, 24, 30, 55, 24, 49, LIGHT)
	for z in [33, 43]:
		g.fill_box(55, 4, z, 55, 22, z, WOOD)
	# Sawmill line, upper saw, hoist and bundled roundwood.
	g.fill_box(11, 13, 25, 21, 14, 26, WOOD)
	_wheel(g, 19, 16, 25, 3)
	g.fill_box(19, 16, 23, 19, 16, 25, IRON)
	g.fill_box(19, 13, 23, 19, 16, 23, WOOD)
	g.fill_box(12, 14, 29, 20, 17, 29, 0)
	for x in [12, 16, 20]:
		g.fill_box(x, 14, 31, x, 18, 31, WOOD)
	for row in 3:
		for log_id in range(4 - row):
			var x := 9 + log_id * 3 + row
			g.fill_box(x, 4 + row * 2, 32, x + 2, 5 + row * 2, 37, WOOD)
			g.fill_box(x + 1, 4 + row * 2, 37, x + 1, 5 + row * 2, 37, OAK)
	g.fill_box(24, 20, 20, 24, 28, 20, WOOD)
	g.fill_box(24, 28, 20, 34, 28, 20, WOOD)
	g.fill_box(32, 21, 20, 32, 27, 20, IRON)
	g.fill_box(30, 18, 19, 34, 20, 21, P.MAT_WOOD_CRATE)
	g.fill_box(9, 20, 17, 11, 32, 19, P.MAT_BRICK_RED)
	g.fill_box(8, 32, 16, 12, 33, 20, IRON)
	g.fill_box(10, 31, 18, 10, 33, 18, 0)


static func foundry(g: VoxelGrid) -> void:
	# Kiln throat and roller bed run through the casting hall.
	_tank(g, 31, 19, 35, 7, 10, P.MAT_BRICK_RED)
	_tank(g, 31, 29, 35, 4, 5, P.MAT_BRICK_TAN)
	g.fill_box(26, 6, 42, 37, 12, 45, 0)
	g.fill_box(26, 13, 45, 37, 13, 45, IRON)
	for x in range(25, 39):
		var top := 14 - absi(x - 32) / 3
		g.fill_box(x, top, 45, x, top + 1, 45, P.MAT_BRICK_TAN)
		g.fill_box(x, 6, 41, x, top - 1, 41, RED if x % 3 else BRASS)
	g.fill_box(25, 13, 44, 38, 14, 44, IRON)
	for x in [25, 38]:
		g.fill_box(x, 5, 45, x, 12, 45, IRON)
	for z in range(32, 52):
		g.fill_box(28, 6, z, 35, 6, z, IRON if z % 2 else P.MAT_CONCRETE)
		if z % 3 == 0:
			g.fill_box(30, 7, z, 33, 7, z + 1, RED)
			for x in [28, 35]:
				g.fill_box(x, 4, z, x, 5, z, IRON)
	for x in [26, 37]:
		g.fill_box(x, 5, 33, x, 15, 34, BRASS)
		g.fill_box(x - 1, 10, 32, x + 1, 12, 35, IRON)


static func refinery(g: VoxelGrid) -> void:
	# Twin fractionating columns and off-axis cracking tower.
	for x in [8, 71]:
		_tank(g, x, 4, 10, 4, 38 if x == 8 else 30, P.MAT_PLASTER)
		g.fill_box(x, 29, 10, x, 29, 29, BRASS)
		g.fill_box(mini(x, 39), 29, 29, maxi(x, 39), 29, 29, BRASS)
	g.fill_box(30, 34, 18, 51, 34, 23, IRON)
	_tank(g, 36, 35, 21, 7, 11, P.MAT_CONCRETE)
	_tank(g, 48, 35, 20, 4, 7, RED)
	for x in [31, 48]:
		_tank(g, x, 19, 17, 3, 10, P.MAT_PLASTER)
		g.fill_box(x, 27, 20, x, 27, 31, BRASS)
	for x in range(32, 49, 4):
		g.fill_box(x, 5, 44, x + 1, 9, 45, IRON)
		g.fill_box(x, 9, 46, x + 1, 9, 46, LIGHT)
	g.fill_box(31, 7, 49, 48, 12, 49, 0)


static func viaduct(g: VoxelGrid) -> void:
	# Rails on sleepers, ore hoppers and a red steam locomotive.
	for x in range(6, 74, 3):
		g.fill_box(x, 23, 54, x, 24, 59, WOOD)
	for z in [55, 58]:
		g.fill_box(6, 25, z, 73, 25, z, IRON)
	for x in [10, 24, 38, 52]:
		g.fill_box(x, 28, 54, x + 11, 28, 59, IRON)
		for dx in [2, 9]:
			g.fill_box(x + dx - 1, 26, 55, x + dx + 1, 27, 58, IRON)
			g.set_voxel(x + dx, 26, 59, BRASS)
		if x < 52:
			g.fill_box(x, 29, 54, x + 11, 32, 59, RED)
			g.fill_box(x + 1, 30, 55, x + 10, 32, 58, P.MAT_CLIFF_ROCK)
			for dx in [0, 5, 11]:
				g.fill_box(x + dx, 29, 60, x + dx, 32, 60, IRON)
		else:
			g.fill_box(52, 29, 54, 57, 35, 59, RED)
			g.fill_box(53, 32, 54, 56, 34, 59, LIGHT)
			g.fill_box(51, 36, 53, 58, 36, 60, IRON)
			g.fill_box(58, 29, 55, 66, 32, 58, IRON)
			g.fill_box(63, 33, 56, 64, 36, 57, IRON)
			g.fill_box(62, 36, 55, 65, 36, 58, BRASS)
			g.fill_box(64, 29, 55, 64, 32, 58, BRASS)
	for x in [13, 65]:
		g.fill_box(x, 18, 30, x, 28, 30, IRON)
		_wheel(g, x, 23, 31, 4, true)
		g.fill_box(x, 5, 24, x, 13, 24, WOOD)
		g.fill_box(x - 2, 10, 23, x + 2, 12, 25, P.MAT_WOOD_CRATE)


static func _spire(g: VoxelGrid, x: int, base: int, z: int, height: int, width: int) -> void:
	for y in height:
		var r := roundi(width * pow(1.0 - float(y) / height, 0.8))
		for i in range(-r, r + 1):
			for j in range(-r, r + 1):
				if absi(i) + absi(j) > r + r / 2:
					continue
				var edge := maxi(absi(i), absi(j)) >= r - 1 or absi(i) + absi(j) >= r + r / 2 - 1
				if edge or y == 0:
					var rib := i * j == 0 or absi(i) == absi(j)
					g.set_voxel(x + i, base + y, z + j, SNOW if rib else ICE)


static func citadel(g: VoxelGrid) -> void:
	# Faceted asymmetric crown, frozen cascades and hanging ice teeth.
	for x in [15, 81]:
		_spire(g, x, 29, 45, 18 if x == 15 else 13, 6)
		_spire(g, x, 34, 21, 16 if x == 15 else 23, 6)
		_spire(g, x, 5, 45, 17, 3)
		g.fill_box(x - 2, 5, 42, x + 2, 7, 48, ICE)
	_spire(g, 46, 40, 21, 23, 10)
	_spire(g, 34, 40, 29, 13, 4)
	_spire(g, 60, 40, 29, 17, 4)
	for x in [31, 47, 64]:
		g.fill_box(x - 1, 15 if x == 47 else 5, 37, x + 1, 39, 37, P.MAT_ICE_ARMOR)
	# Pointed traceries stand proud of the regenerating crystal panes.
	for center in [39, 55]:
		for dx in range(-6, 7):
			var peak := 36 - absi(dx)
			g.fill_box(center + dx, peak, 37, center + dx, peak + 1, 37, SNOW)
			if dx in [-6, 0, 6]:
				g.fill_box(center + dx, 20, 37, center + dx, peak, 37, ICE)
	for x in [31, 47, 64]:
		_spire(g, x, 39, 37, 9, 2)
	for x in [26, 69]:
		for dx in range(-2, 3):
			g.fill_box(x + dx, 4, 42, x + dx, 31 - absi(dx), 43, ICE if dx % 2 else SNOW)
			g.fill_box(x + dx, 29, 34, x + dx, 31, 42, ICE)
		g.fill_box(mini(x, 47), 30, 34, maxi(x, 47), 31, 34, ICE)
	for x in range(9, 87, 3):
		g.fill_box(x, 20 - (x % 5), 71, x, 22, 71, ICE)
	for x in [36, 43, 52, 59]:
		g.fill_box(x, 20, 28, x, 34, 28, P.MAT_ICE_ARMOR)
		_spire(g, x, 28, 28, 9, 3)
		g.fill_box(x - 1, 5, 26, x + 1, 12, 28, ICE)
		_spire(g, x, 13, 27, 5, 2)


static func clockworks(g: VoxelGrid) -> void:
	# Escapement on the roof, chains to the drawbridge and indoor flywheels.
	for x in [37, 54]:
		var y := 48 if x == 37 else 50
		g.fill_box(x - 1, 41, 28, x + 1, y, 30, IRON)
		g.fill_box(x, y, 31, x, y, 40, BRASS)
		_wheel(g, x, y, 41, 7 if x == 37 else 9)
	for x in [15, 79]:
		g.fill_box(x, 24, 56, x, 24, 57, BRASS)
		_wheel(g, x, 24, 58, 8)
		g.fill_box(x, 19, 34, x, 29, 34, WOOD)
		_wheel(g, x, 24, 35, 5)
	for x in [40, 54]:
		g.fill_box(x, 16, 62, x, 27, 62, IRON)
		g.fill_box(x - 1, 16, 61, x + 1, 19, 63, BRASS)
	for x in [38, 55]:
		g.fill_box(x, 5, 29, x, 36, 29, BRASS)
		_wheel(g, x, 13, 30, 5)
		_wheel(g, x, 29, 30, 5)


static func megacomplex(g: VoxelGrid) -> void:
	# Stacked process decks with handrails, drop lines and reactor vessels.
	for y in [34, 44]:
		g.fill_box(12, y, 50, 82, y, 55, IRON)
		for x in range(12, 83, 5):
			g.fill_box(x, y + 1, 56, x, y + 3, 56, BRASS)
		g.fill_box(12, y + 3, 56, 82, y + 3, 56, BRASS)
		for x in [22, 47, 72]:
			g.fill_box(x, y, 36, x + 1, y, 49, BRASS)
	for x in [13, 82]:
		_tank(g, x, 35, 58, 5, 18, P.MAT_PLASTER)
		g.fill_box(x, 51, 26, x, 51, 53, BRASS)
		g.fill_box(x, 39, 26, x, 50, 26, BRASS)
		_tank(g, x, 5, 55, 3, 11, RED)
	for x in [34, 61]:
		g.fill_box(x, 4, 56, x + 1, 44, 57, IRON)
		_tank(g, x, 42, 17, 4, 19, RED)
		_tank(g, x + 3 if x == 34 else x - 3, 21, 27, 3, 14, P.MAT_PLASTER)
	_tank(g, 47, 42, 24, 8, 13, P.MAT_CONCRETE)
	g.fill_box(34, 58, 17, 61, 58, 17, BRASS)
	g.fill_box(47, 55, 17, 47, 58, 17, BRASS)
	for x in [37, 47, 57]:
		g.fill_box(x, 5, 16, x, 18, 16, BRASS)
		g.fill_box(x - 2, 9, 14, x + 2, 12, 18, IRON)
