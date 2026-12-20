extends RefCounted

## Shared, face-culled projectile shells. Local -Z is the leading face.
## The ball's bright central mesh is visible through gaps in the armour.
enum Kind { LEAGUE, EMBER, GLACIER, VOLT, ECHO, METEOR, MINE, COUNTER }
const LABELS := ["League", "Ember", "Glacier", "Volt", "Echo", "Meteor", "Mine", "Counter"]
const INK := Color("182039")
const WHITE := Color("fff4d8")
const GOLD := Color("ffb231")
const RED := Color("e03334")
const CYAN := Color("51edff")
const PURPLE := Color("984afb")
const ICE := Color("d7faff")
const STEEL := Color("536084")


static func kind_for(ball: VoxelTypes.BallState) -> int:
	if ball.meteor:
		return Kind.METEOR
	match ball.element:
		VoxelTypes.Element.FIRE: return Kind.EMBER
		VoxelTypes.Element.FROST: return Kind.GLACIER
		VoxelTypes.Element.LIGHTNING: return Kind.VOLT
		VoxelTypes.Element.VOID: return Kind.ECHO
	return Kind.ECHO if ball.is_split_echo else Kind.LEAGUE


static func build(kind: int, material: Material) -> ArrayMesh:
	var cells := {}
	for z: int in range(-4, 5):
		for y: int in range(-4, 5):
			for x: int in range(-4, 5):
				var p := Vector3i(x, y, z)
				var d := p.length_squared()
				if d > 19 or (d < 6 and kind < Kind.MINE):
					continue
				var ax := absi(x)
				var ay := absi(y)
				var az := absi(z)
				var c := INK
				match kind:
					Kind.LEAGUE:
						# Two curved red seams with short cross stitches.
						var seam := 1 + (y * y) / 5
						c = WHITE
						if ax == seam or (ax == seam + 1 and ay % 2 == 0):
							c = RED
						elif ay == 4:
							c = Color("f4c894")
					Kind.EMBER:
						c = RED if d > 13 else GOLD
						if ax + ay <= 2 and az >= 2:
							continue
						if ax == ay or z == 2:
							c = Color("ff7415")
					Kind.GLACIER:
						if ax + ay + az > 6 or (ax + ay <= 1 and az > 1):
							continue
						c = ICE if ax == 0 or ay == 0 or az == 0 else Color("398bd9")
					Kind.VOLT:
						if az > 1 and x == clampi(y / 2, -1, 1):
							continue
						c = GOLD if az == 0 else (PURPLE if ax + ay < 5 else INK)
					Kind.ECHO:
						if az == 1 or (ax + ay <= 2 and az > 1):
							continue
						c = Color("ebbfff") if az == 0 else PURPLE
					Kind.METEOR:
						if az > 1 and (x == y or x == -y):
							continue
						c = GOLD if az == 1 else (Color("683329") if d < 16 else INK)
					Kind.MINE, Kind.COUNTER:
						var friendly := kind == Kind.COUNTER
						c = STEEL if az == 0 else INK
						if ax + ay <= 2:
							c = CYAN if friendly else RED
							if ax + ay == 0:
								c = WHITE if friendly else GOLD
						elif ax == ay or az == 2:
							c = ICE if friendly else Color("ff5727")
				cells[p] = c
	# Silhouettes stay recognizable at a distance, even without trails.
	for turn: int in range(4):
		var arm: Vector3i = [Vector3i.RIGHT, Vector3i.UP, Vector3i.LEFT, Vector3i.DOWN][turn]
		var cross := Vector3i(-arm.y, arm.x, 0)
		match kind:
			Kind.EMBER:
				for i: int in range(6):
					cells[arm * (3 if i < 3 else 2) + Vector3i.BACK * (i + 1)] = GOLD if i < 3 else RED
			Kind.GLACIER:
				cells[arm * 5] = CYAN
				for side: int in [-1, 1]:
					cells[arm * 4 + cross * side] = ICE
			Kind.VOLT:
				cells[arm * 4] = GOLD
				cells[arm * 4 + cross] = GOLD
				cells[arm * 5 + cross] = WHITE
			Kind.ECHO:
				for i: int in range(-2, 3):
					cells[arm * 4 + cross * i] = Color("e1acff")
			Kind.METEOR:
				for i: int in range(-1, 2):
					cells[arm * 4 + cross * i] = GOLD
					cells[arm * 4 + cross * i + Vector3i.BACK] = INK
			Kind.MINE:
				for i: int in range(2, 5):
					cells[(arm + cross) * i] = RED if i == 4 else STEEL
					cells[arm * i + cross * (i - 1)] = INK
			Kind.COUNTER:
				for i: int in range(1, 5):
					cells[arm * 4 + Vector3i.BACK * i] = CYAN if i == 4 else ICE
	return _mesh(cells, material, VoxelTypes.BALL_RADIUS / (5.1 if kind >= Kind.MINE else 4.6))


static func _mesh(cells: Dictionary, material: Material, unit: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for cell: Vector3i in cells:
		for dir: Vector3i in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK]:
			if cells.has(cell + dir):
				continue
			var n := Vector3(dir)
			var u := Vector3.UP if dir.y == 0 else Vector3.RIGHT
			var v := n.cross(u)
			var center := Vector3(cell) + n * 0.5
			var start := verts.size()
			for offset: Vector3 in [-u-v, u-v, u+v, -u+v]:
				verts.append((center + offset * 0.5) * unit)
				normals.append(n)
				colors.append(cells[cell])
			for index: int in [0, 2, 1, 0, 3, 2]:
				indices.append(start + index)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	result.surface_set_material(0, material)
	return result
