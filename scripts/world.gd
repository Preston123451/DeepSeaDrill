extends Node2D
## The world: generation (layers, caves, ores, structures), tile access, the map, and drawing.

const TS := 16

const BUILDINGS := [
	{"id": "lift", "name": "Lift", "x": 85, "col": Color("8fd3ff")},
	{"id": "fuel", "name": "Fuel Dock", "x": 89, "col": Color("ffc93c")},
	{"id": "sell", "name": "Ore Exchange", "x": 93, "col": Color("4fd86a")},
	{"id": "garage", "name": "Garage", "x": 97, "col": Color("ff8a5c")},
	{"id": "supply", "name": "Supply Shop", "x": 101, "col": Color("ff6bd6")},
	{"id": "rigs", "name": "Rig Office", "x": 105, "col": Color("c9a66b")},
	{"id": "museum", "name": "Museum", "x": 109, "col": Color("b4a7ff")},
	{"id": "board", "name": "Boardroom", "x": 113, "col": Color("ffe14d")},
	{"id": "pets", "name": "Pet Shop", "x": 117, "col": Color("ffb3d9")},
]

const SHIP := [
	"W..............W",
	"WWiiiiiiiiiiiiWW",
	".WiiiiiiiiiiiiW.",
	".WWiiCiiiiCiiWW.",
	"..WWWWWWWWWWWW..",
	"...WWWWWWWWWW...",
]
const DINO := [
	"...........FF...",
	"..........FFFF..",
	"FF.......FF.F...",
	".FFFFFFFFFF.....",
	"..FFFFFFFF......",
	"...F.F..F.F.....",
	"...F.F..F.F.....",
]
const MINER_ROWS := [40, 105, 190, 280, 372, 466, 546, 598]

var tiles := PackedByteArray()
var seen := PackedByteArray()
var seabed := PackedInt32Array()
var artifacts := {}        # Vector2i -> artifact index
var miners: Array = []     # Vector2i per miner
var outposts: Array = []   # {name, x0, x1, y}
var heart := Vector2i(-1, -1)
var lairs: Array = []      # {i, cx, cy} - boss lairs
var rng := RandomNumberGenerator.new()
var map_img: Image
var map_tex: ImageTexture
var map_dirty := false
var t := 0.0
var fish: Array = []
var bubbles: Array = []


# ================================================================ tile access
func get_t(x: int, y: int) -> int:
	if y < 0:
		return G.AIR
	if x < 0 or x >= G.W or y >= G.H:
		return G.BEDROCK
	return tiles[y * G.W + x]


func set_t(x: int, y: int, v: int) -> void:
	if x < 0 or x >= G.W or y < 0 or y >= G.H:
		return
	tiles[y * G.W + x] = v
	if seen[y * G.W + x] == 1:
		_map_px(x, y)
		map_dirty = true


static func is_solid_t(v: int) -> bool:
	return v != G.AIR and v != G.LAVA


func solid(x: int, y: int) -> bool:
	return is_solid_t(get_t(x, y))


func is_water(x: int, y: int) -> bool:
	return y > G.SURFACE and x >= 0 and x < G.W and y <= seabed[x] and get_t(x, y) == G.AIR


func is_water_px(p: Vector2) -> bool:
	if p.y < (G.SURFACE + 0.6) * TS:
		return false
	return is_water(int(floor(p.x / TS)), int(floor(p.y / TS)))


func hardness(x: int, y: int) -> int:
	var v := get_t(x, y)
	if v == G.BEDROCK or v == G.PLATFORM or v == G.OUTPOST or v == G.AIR or v == G.LAVA:
		return 99
	var h: int = G.LAYERS[G.layer_of(y)].hard
	match v:
		G.BOULDER:
			return h + 3
		G.BRICK, G.CRYSTAL:
			return h + 1
		G.WOOD:
			return 1
	return h


func ore_near(x: int, y: int, r: int) -> int:
	var n := 0
	for yy in range(y - r, y + r + 1):
		for xx in range(x - r, x + r + 1):
			var v := get_t(xx, yy)
			if G.ORES.has(v):
				n += 1
	return n


# ================================================================ generation
func _put(x: int, y: int, v: int) -> void:
	if x <= 0 or x >= G.W - 1 or y < 0 or y >= G.H - 3:
		return
	tiles[y * G.W + x] = v


func _fill(x0: int, y0: int, w: int, h: int, v: int) -> void:
	for y in range(y0, y0 + h):
		for x in range(x0, x0 + w):
			_put(x, y, v)


func _ellipse(cx: int, cy: int, rx: float, ry: float, v: int) -> void:
	for y in range(cy - int(ry) - 1, cy + int(ry) + 2):
		for x in range(cx - int(rx) - 1, cx + int(rx) + 2):
			var dx := (x - cx) / rx
			var dy := (y - cy) / ry
			if dx * dx + dy * dy < 1.0:
				_put(x, y, v)


func _art(x: int, y: int, id: int) -> void:
	if G.artifacts.has(id):
		_put(x, y, G.CHEST)
	else:
		_put(x, y, G.ARTIFACT)
		artifacts[Vector2i(x, y)] = id


func _vein(x: int, y: int, ore: int, n: int) -> void:
	_put(x, y, ore)
	var cx := x
	var cy := y
	for i in n:
		cx += rng.randi_range(-1, 1)
		cy += rng.randi_range(-1, 1)
		if get_t(cx, cy) == G.DIRT:
			_put(cx, cy, ore)


func generate(s: int) -> void:
	rng.seed = s
	var W := G.W
	var H := G.H
	tiles = PackedByteArray()
	tiles.resize(W * H)
	tiles.fill(0)
	seen = PackedByteArray()
	seen.resize(W * H)
	seen.fill(0)
	artifacts = {}
	miners = []
	outposts = []
	lairs = []
	var n1 := FastNoiseLite.new()
	n1.seed = s
	n1.frequency = 0.04
	var cave := FastNoiseLite.new()
	cave.seed = s + 11
	cave.frequency = 0.055
	cave.fractal_octaves = 3
	var worm := FastNoiseLite.new()
	worm.seed = s + 23
	worm.frequency = 0.02
	worm.fractal_octaves = 2
	seabed.resize(W)
	for x in W:
		var b := 22.0 + n1.get_noise_1d(x) * 5.0
		if x < 45:
			b -= (45 - x) * 0.08
		elif x > 150:
			b += minf((x - 150) * 0.3, 12.0)
		var dh := absf(x - G.HQ_X)
		if dh < 20:
			b = lerpf(22.0, b, dh / 20.0)
		seabed[x] = int(round(b))
	# ---- rock and caves
	for y in H:
		var thr := 0.36 - float(y) / H * 0.12
		if y >= 510 and y < 588:
			thr = 0.03
		elif y >= 588:
			thr = 0.45
		for x in W:
			var i := y * W + x
			if x == 0 or x == W - 1 or y >= H - 3:
				tiles[i] = G.BEDROCK
				continue
			var sb := seabed[x]
			if y <= sb:
				continue
			var d := y - sb
			if d > 5:
				if cave.get_noise_2d(x, y * 1.4) > thr:
					continue
				if d > 10 and absf(worm.get_noise_2d(x, y)) < 0.03:
					continue
			tiles[i] = G.DIRT
	# ---- ore, boulders, gas
	var boulder_ch := [0.012, 0.02, 0.025, 0.03, 0.03, 0.03, 0.02, 0.02]
	for y in H:
		var L := G.layer_of(y)
		var table: Array = G.LAYER_ORES[L]
		for x in range(1, W - 1):
			var i := y * W + x
			if tiles[i] != G.DIRT:
				continue
			var d := y - seabed[x]
			if d < 1:
				continue
			if L == 0 and d < 12 and rng.randf() < (0.03 if x < 70 else 0.006):
				_vein(x, y, 13, 1)
				continue
			var r := rng.randf()
			var acc := 0.0
			var placed := false
			for p in table:
				acc += float(p[1])
				if r < acc:
					_vein(x, y, int(p[0]), rng.randi_range(1, 3))
					placed = true
					break
			if placed:
				continue
			var r2 := rng.randf()
			if d > 3 and r2 < boulder_ch[L]:
				tiles[i] = G.BOULDER
			elif L >= 1 and L <= 6 and r2 > 0.995:
				tiles[i] = G.GAS
	# ---- chests on cave floors, lava in hot layers
	for y in range(1, H - 4):
		for x in range(1, W - 1):
			var i := y * W + x
			var v := tiles[i]
			var d := y - seabed[x]
			if v == G.DIRT and d > 4 and tiles[i - W] == G.AIR and rng.randf() < 0.012:
				tiles[i] = G.CHEST
			elif v == G.AIR and d > 6 and ((y >= 335 and y < 420) or y >= 590) and is_solid_t(tiles[i + W]) and rng.randf() < 0.6:
				tiles[i] = G.LAVA
	for k in 7:
		var x := rng.randi_range(5, W - 6)
		if absi(x - G.HQ_X) > 6:
			_put(x, seabed[x] + 1, G.CHEST)
	_structures()
	# ---- HQ platform
	for x in range(G.PLAT_X0, G.PLAT_X1 + 1):
		tiles[G.SURFACE * W + x] = G.PLATFORM
	# the ocean is already explored
	for x in W:
		for y in range(0, seabed[x] + 2):
			seen[y * W + x] = 1
	_build_map()


func _structures() -> void:
	var W := G.W
	# ---- shipwrecks (east)
	var ships := [146, 164, 182]
	var compass_ship := rng.randi_range(0, 2)
	for si in ships.size():
		var sx: int = ships[si] + rng.randi_range(-3, 3)
		var x0 := sx - 8
		var y0 := seabed[sx] - 2
		var first_c := true
		for ry in SHIP.size():
			var row: String = SHIP[ry]
			for rx in row.length():
				var ch := row[rx]
				var x := x0 + rx
				var y := y0 + ry
				if ch == "W":
					_put(x, y, G.WOOD)
				elif ch == "i":
					_put(x, y, G.AIR)
				elif ch == "C":
					if si == compass_ship and first_c:
						_art(x, y, 0)
					else:
						_put(x, y, G.CHEST)
					first_c = false
	# ---- kelp cave (west) with the Mermaid's Comb
	var kx := rng.randi_range(16, 36)
	var ky := seabed[kx] + 9
	_ellipse(kx, ky, 6.5, 3.2, G.AIR)
	for y in range(seabed[kx] + 1, ky):
		_put(kx, y, G.AIR)
		_put(kx + 1, y, G.AIR)
	for a in 24:
		var ang := a / 24.0 * TAU
		var px := kx + int(round(cos(ang) * 7.5))
		var py := ky + int(round(sin(ang) * 4.0))
		if get_t(px, py) == G.DIRT and rng.randf() < 0.6:
			_put(px, py, 13)
	_art(kx + 3, ky + 2, 1)
	# ---- whispering shell
	var wx := rng.randi_range(52, 78) if rng.randf() < 0.5 else rng.randi_range(122, 140)
	var wy := seabed[wx] + rng.randi_range(18, 30)
	_ellipse(wx, wy, 4.5, 2.4, G.AIR)
	_art(wx, wy + 1, 2)
	_put(wx - 2, wy + 2, 13)
	_put(wx + 2, wy + 2, 13)
	# ---- old mine (clay) with the Ancient Drill Bit
	var mx := rng.randi_range(30, 170)
	var my := rng.randi_range(95, 140)
	_fill(mx - 5, my - 4, 11, 1, G.WOOD)
	_fill(mx - 4, my - 3, 9, 4, G.AIR)
	_fill(mx - 5, my - 3, 1, 4, G.WOOD)
	_fill(mx + 5, my - 3, 1, 4, G.WOOD)
	_fill(mx - 5, my + 1, 11, 1, G.WOOD)
	_art(mx, my, 3)
	_put(mx - 3, my, G.CHEST)
	_put(mx + 3, my, 14)
	# ---- geodes (crystal caverns)
	for gi in 6:
		var gx := rng.randi_range(18, 182)
		var gy := rng.randi_range(165, 228)
		for y in range(gy - 5, gy + 6):
			for x in range(gx - 5, gx + 6):
				var d := Vector2(x - gx, y - gy).length()
				if d < 2.4:
					_put(x, y, G.AIR)
				elif d < 3.4:
					_put(x, y, [16, 15, 14, 18, 16][rng.randi_range(0, 4)])
				elif d < 4.6:
					_put(x, y, G.CRYSTAL)
		if gi == 0:
			_art(gx, gy + 2, 4)
	# extra crystal clusters for sparkle
	for k in 60:
		var cx := rng.randi_range(5, 194)
		var cy := rng.randi_range(152, 238)
		if get_t(cx, cy) == G.DIRT and get_t(cx, cy - 1) == G.AIR:
			_put(cx, cy, G.CRYSTAL)
	# ---- dinosaur skeletons, egg nest, petrified heart (fossil deep)
	for di in 3:
		var dx0 := rng.randi_range(10, 170)
		var dy0 := rng.randi_range(250, 315)
		for ry in DINO.size():
			var row: String = DINO[ry]
			for rx in row.length():
				if row[rx] == "F":
					_put(dx0 + rx, dy0 + ry, G.FOSSIL)
	var ex := rng.randi_range(20, 180)
	var ey := rng.randi_range(262, 318)
	_fill(ex - 3, ey - 2, 7, 3, G.AIR)
	_fill(ex - 3, ey + 1, 7, 1, G.FOSSIL)
	_art(ex, ey, 5)
	var hx := rng.randi_range(20, 180)
	var hy := rng.randi_range(262, 318)
	for y in range(hy - 4, hy + 5):
		for x in range(hx - 6, hx + 7):
			var dd := Vector2((x - hx) / 6.0, (y - hy) / 4.0).length()
			if dd < 0.7:
				_put(x, y, G.AIR)
			elif dd < 1.0:
				_put(x, y, G.FOSSIL)
	_art(hx, hy + 2, 6)
	# ---- lava shrine (magma belt)
	var sx2 := rng.randi_range(25, 175)
	var sy2 := rng.randi_range(362, 400)
	_fill(sx2 - 7, sy2 - 4, 15, 5, G.AIR)
	_fill(sx2 - 7, sy2, 15, 1, G.LAVA)
	_fill(sx2 - 7, sy2 + 1, 15, 2, G.DIRT)
	_fill(sx2 - 1, sy2, 3, 1, G.BRICK)
	_fill(sx2 - 7, sy2 - 5, 15, 1, G.BRICK)
	_art(sx2, sy2 - 1, 7)
	# ---- the Lost City
	var houses := []
	for k in 11:
		var hw := rng.randi_range(9, 15)
		var hh := rng.randi_range(6, 9)
		var hx0 := rng.randi_range(4, W - 5 - hw)
		var hy0 := rng.randi_range(428, 502 - hh)
		houses.append(Rect2i(hx0, hy0, hw, hh))
		_fill(hx0, hy0, hw, hh, G.BRICK)
		_fill(hx0 + 1, hy0 + 1, hw - 2, hh - 2, G.AIR)
		# doors on both sides
		_put(hx0, hy0 + hh - 2, G.AIR)
		_put(hx0, hy0 + hh - 3, G.AIR)
		_put(hx0 + hw - 1, hy0 + hh - 2, G.AIR)
		_put(hx0 + hw - 1, hy0 + hh - 3, G.AIR)
		_put(hx0 + 2, hy0 + hh - 2, G.CHEST)
		_put(hx0 + hw - 3, hy0 + 1, 21)
		if rng.randf() < 0.5:
			_put(hx0 + hw / 2, hy0 + hh - 2, 21)
	var h0: Rect2i = houses[0]
	_art(h0.position.x + h0.size.x / 2, h0.position.y + h0.size.y - 2, 9)
	# temple
	var tx := rng.randi_range(20, W - 42)
	var ty := rng.randi_range(440, 486)
	for k in 4:
		_fill(tx - 2 + k * 2, ty - k * 2, 25 - k * 4, 2, G.BRICK)
	_fill(tx, ty + 2, 21, 10, G.BRICK)
	_fill(tx + 1, ty + 3, 19, 8, G.AIR)
	for c in [5, 9, 11, 15]:
		_fill(tx + c, ty + 3, 1, 6, G.BRICK)
	_put(tx, ty + 10, G.AIR)
	_put(tx, ty + 9, G.AIR)
	_put(tx + 20, ty + 10, G.AIR)
	_put(tx + 20, ty + 9, G.AIR)
	_fill(tx + 8, ty + 10, 5, 1, G.BRICK)
	_art(tx + 10, ty + 9, 8)
	_put(tx + 2, ty + 10, G.CHEST)
	_put(tx + 18, ty + 10, G.CHEST)
	_put(tx + 3, ty + 10, 21)
	_put(tx + 17, ty + 10, 21)
	# ---- floating islands in the Void
	for k in 8:
		var ix := rng.randi_range(25, 175)
		var iy := rng.randi_range(522, 576)
		var irx := rng.randf_range(4.0, 7.5)
		_ellipse(ix, iy, irx + 4.0, 6.0, G.AIR)
		_ellipse(ix, iy, irx, 2.6, G.DIRT)
		for y in range(iy - 2, iy + 3):
			for x in range(ix - int(irx), ix + int(irx) + 1):
				if get_t(x, y) == G.DIRT and rng.randf() < 0.3:
					_put(x, y, 22 if rng.randf() < 0.7 else 19)
		if k == 0:
			_art(ix, iy - 2, 10)
		elif rng.randf() < 0.6:
			_put(ix + 1, iy - 2, G.CHEST)
	# ---- the heart of the world
	var cx2 := G.W / 2
	var cy2 := 606
	_ellipse(cx2, cy2, 14.0, 7.5, G.AIR)
	for y in range(cy2 + 3, cy2 + 8):
		for x in range(cx2 - 14, cx2 + 15):
			if get_t(x, y) == G.AIR:
				_put(x, y, G.LAVA)
	_fill(cx2 - 2, cy2 + 3, 5, 6, G.BRICK)
	heart = Vector2i(cx2, cy2 + 2)
	if G.artifacts.has(11):
		_put(heart.x, heart.y, G.HEART)
	else:
		_art(heart.x, heart.y, 11)
	# a way down into the core chamber from the sides
	for x in range(cx2 - 30, cx2 - 13):
		_put(x, cy2 - 2, G.AIR)
		_put(x, cy2 - 1, G.AIR)
	# ---- outposts
	for oi in 4:
		var oy: int = G.OUTPOST_ROWS[oi]
		var ox := rng.randi_range(25, 160)
		for tries in 12:
			if not _near_artifact(ox + 7, oy - 2, 12):
				break
			ox = rng.randi_range(25, 160)
		_fill(ox, oy - 4, 15, 4, G.AIR)
		_fill(ox, oy, 15, 1, G.OUTPOST)
		outposts.append({"name": G.OUTPOST_NAMES[oi], "x0": ox, "x1": ox + 14, "y": oy, "i": oi})
	# ---- stranded miners
	for mi in 8:
		var row: int = MINER_ROWS[mi]
		var mx2 := rng.randi_range(15, 185)
		for tries in 12:
			var bad := _near_artifact(mx2, row, 5)
			for o in outposts:
				if absi(row - int(o.y)) < 8 and mx2 >= int(o.x0) - 4 and mx2 <= int(o.x1) + 4:
					bad = true
			if not bad:
				break
			mx2 = rng.randi_range(15, 185)
		_fill(mx2 - 1, row - 1, 3, 2, G.AIR)
		for x in range(mx2 - 1, mx2 + 2):
			if not is_solid_t(get_t(x, row + 1)):
				_put(x, row + 1, G.DIRT)
		miners.append(Vector2i(mx2, row))
	_place_lairs()
	# nothing may ever cover up an artifact
	for p in artifacts:
		tiles[p.y * G.W + p.x] = G.ARTIFACT


# ---- boss lairs (placed last, so older worlds keep the same layout)
func _place_lairs() -> void:
	for bi in G.BOSSES.size():
		var cy: int = G.BOSSES[bi].row
		var cx := rng.randi_range(24, 176)
		for tries in 30:
			var bad := _near_artifact(cx, cy, 17)
			for o in outposts:
				if absi(cy - int(o.y)) < 13 and cx >= int(o.x0) - 15 and cx <= int(o.x1) + 15:
					bad = true
			for m in miners:
				if absi(m.x - cx) < 17 and absi(m.y - cy) < 10:
					bad = true
			if absi(cx - heart.x) < 34 and absi(cy - heart.y) < 18:
				bad = true
			for o in lairs:
				if absi(int(o.cx) - cx) < 30 and absi(int(o.cy) - cy) < 14:
					bad = true
			if not bad:
				break
			cx = rng.randi_range(24, 176)
		lairs.append({"i": bi, "cx": cx, "cy": cy})
		carve_lair(lairs[bi])


func carve_lair(l: Dictionary) -> void:
	var cx: int = l.cx
	var cy: int = l.cy
	for y in range(cy - 6, cy + 5):
		for x in range(cx - 13, cx + 14):
			var dx := (x - cx) / 13.0
			var dy := (y - cy) / 6.5 if y < cy else 0.0
			if dx * dx + dy * dy > 1.0:
				continue
			var v := get_t(x, y)
			if v == G.ARTIFACT or v == G.HEART or v == G.OUTPOST or v == G.BEDROCK:
				continue
			_put(x, y, G.AIR)
	for x in range(cx - 13, cx + 14):
		var v := get_t(x, cy + 5)
		if v != G.ARTIFACT and v != G.HEART and v != G.OUTPOST and v != G.BEDROCK:
			_put(x, cy + 5, G.BRICK)
	# little brick pillars at the edges so it looks like a lair
	for side in [-1, 1]:
		for y in range(cy + 1, cy + 5):
			var x: int = cx + side * 12
			if get_t(x, y) != G.ARTIFACT:
				_put(x, y, G.BRICK)


func lair_rect(i: int) -> Rect2:
	var l: Dictionary = lairs[i]
	return Rect2((int(l.cx) - 12) * TS, (int(l.cy) - 6) * TS, 25 * TS, 11 * TS)


func _near_artifact(x: int, y: int, r: int) -> bool:
	for p in artifacts:
		if absi(p.x - x) <= r and absi(p.y - y) <= r:
			return true
	return false


# ================================================================ map
func _map_col(x: int, y: int) -> Color:
	var v := get_t(x, y)
	var L := G.layer_of(y)
	if v == G.AIR:
		if is_water(x, y):
			return Color("1d5fa8")
		if y <= G.SURFACE:
			return Color("7ec8f0")
		return G.LAYERS[L].back.lightened(0.15)
	if G.ORES.has(v):
		return G.ORES[v].col
	match v:
		G.LAVA:
			return Color("ff6a1a")
		G.CHEST:
			return Color("ffd23f")
		G.ARTIFACT:
			return Color("ff6bd6")
		G.PLATFORM, G.OUTPOST:
			return Color("c9d3df")
		G.BEDROCK:
			return Color("15151b")
		G.CRYSTAL:
			return Color("7fd8ff")
		G.BRICK:
			return G.LAYERS[L].col.lightened(0.2)
		G.WOOD:
			return Color("6e4a2a")
		G.BOULDER:
			return Color("7d7f86")
	return G.LAYERS[L].col.darkened(0.25)


func _map_px(x: int, y: int) -> void:
	if map_img:
		map_img.set_pixel(x, y, _map_col(x, y))


func _build_map() -> void:
	map_img = Image.create(G.W, G.H, false, Image.FORMAT_RGBA8)
	map_img.fill(Color(0, 0, 0, 0))
	for y in G.H:
		for x in G.W:
			if seen[y * G.W + x] == 1:
				map_img.set_pixel(x, y, _map_col(x, y))
	map_tex = ImageTexture.create_from_image(map_img)


## Marks tiles around (cx, cy) as seen; returns true if anything new was revealed.
func reveal(cx: int, cy: int, r: int) -> void:
	var r2 := r * r
	for y in range(maxi(0, cy - r), mini(G.H, cy + r + 1)):
		for x in range(maxi(0, cx - r), mini(G.W, cx + r + 1)):
			if (x - cx) * (x - cx) + (y - cy) * (y - cy) > r2:
				continue
			var i := y * G.W + x
			if seen[i] == 0:
				seen[i] = 1
				_map_px(x, y)
				map_dirty = true


func flush_map() -> void:
	if map_dirty and map_tex:
		map_tex.update(map_img)
		map_dirty = false


# ================================================================ save / load
func save_data() -> Dictionary:
	return {
		"seed": G.seed_num,
		"tiles": Marshalls.raw_to_base64(tiles.compress(FileAccess.COMPRESSION_DEFLATE)),
		"seen": Marshalls.raw_to_base64(seen.compress(FileAccess.COMPRESSION_DEFLATE)),
		"lairs": lairs.size(),
		"plat": G.PLAT_X1,
	}


func load_data(d: Dictionary) -> bool:
	generate(G.seed_num)
	if d.is_empty() or int(d.get("seed", -1)) != G.seed_num:
		return false
	var tb := Marshalls.base64_to_raw(str(d.get("tiles", "")))
	var sb := Marshalls.base64_to_raw(str(d.get("seen", "")))
	var t2 := tb.decompress(G.W * G.H, FileAccess.COMPRESSION_DEFLATE)
	var s2 := sb.decompress(G.W * G.H, FileAccess.COMPRESSION_DEFLATE)
	if t2.size() != G.W * G.H or s2.size() != G.W * G.H:
		return false
	tiles = t2
	seen = s2
	# worlds saved before some bosses existed: dig their lairs in now
	var have = d.get("lairs", 0)
	var n: int = (4 if have else 0) if typeof(have) == TYPE_BOOL else int(have)
	for l in lairs:
		if int(l.i) >= n:
			carve_lair(l)
	# the HQ platform got wider (Pet Shop)
	for x in range(G.PLAT_X0, G.PLAT_X1 + 1):
		if tiles[G.SURFACE * G.W + x] == G.AIR:
			tiles[G.SURFACE * G.W + x] = G.PLATFORM
	_build_map()
	return true


# ================================================================ drawing
func _process(delta: float) -> void:
	t += delta
	if visible:
		_fish_tick(delta)
		queue_redraw()


func _fish_tick(delta: float) -> void:
	var cam: Vector2 = G.play.cam
	if fish.size() < 8:
		var fx := cam.x + randf_range(-40, 680)
		var col := int(clampf(fx / TS, 1, G.W - 2))
		var fy := randf_range((G.SURFACE + 2) * TS, seabed[col] * TS)
		if fy > (G.SURFACE + 2) * TS:
			fish.append({"p": Vector2(fx, fy), "v": randf_range(12, 30) * (1 if randf() < 0.5 else -1), "c": [Color("ffb347"), Color("ff6bd6"), Color("fff27a"), Color("8fd3ff")][randi() % 4], "s": randf_range(0.7, 1.3)})
	for f in fish:
		f.p.x += f.v * delta
		f.p.y += sin(t * 2.0 + f.p.x * 0.05) * 6.0 * delta
	fish = fish.filter(func(f): return absf(f.p.x - (cam.x + 320)) < 520)
	if randf() < delta * 3.0:
		var bx := cam.x + randf_range(0, 640)
		var col2 := int(clampf(bx / TS, 1, G.W - 2))
		bubbles.append({"p": Vector2(bx, seabed[col2] * TS + 12), "l": 0.0})
	for b in bubbles:
		b.p.y -= 22.0 * delta
		b.p.x += sin(t * 3.0 + b.l * 5.0) * 0.3
		b.l += delta
	bubbles = bubbles.filter(func(b): return b.p.y > (G.SURFACE + 0.6) * TS and b.l < 12.0)


func _draw() -> void:
	var cam: Vector2 = G.play.cam
	var W := G.W
	var x0 := maxi(0, int(floor(cam.x / TS)) - 1)
	var x1 := mini(W - 1, int(floor((cam.x + 640.0) / TS)) + 1)
	var y0 := int(floor(cam.y / TS)) - 1
	var y1 := int(floor((cam.y + 360.0) / TS)) + 1
	var sea_top := (G.SURFACE + 0.5) * TS
	# ---- sky
	if cam.y < sea_top:
		var bands := 8
		var top := cam.y - 30.0
		for i in bands:
			var f := float(i) / bands
			var c := Color("3d8fd6").lerp(Color("bfe9ff"), f)
			var by := top + (sea_top - top) * f
			draw_rect(Rect2(cam.x - 20, by, 690, (sea_top - top) / bands + 1), c)
		draw_circle(Vector2(cam.x * 0.9 + 520, -30), 22, Color("fff6c4"))
		draw_circle(Vector2(cam.x * 0.9 + 520, -30), 28, Color(1, 1, 0.8, 0.25))
		for k in 6:
			var cx := fmod(k * 173.0 + t * (4.0 + k), 1400.0) - 200.0 + cam.x * 0.7
			var cy := -60.0 + (k % 3) * 22.0
			for j in 3:
				draw_circle(Vector2(cx + j * 12, cy + (2 if j == 1 else 0) * -3), 9 + (j % 2) * 3, Color(1, 1, 1, 0.85))
		# far islands
		for k in 3:
			var ix := -300.0 + k * 1300.0 + cam.x * 0.6
			draw_colored_polygon(PackedVector2Array([Vector2(ix, sea_top), Vector2(ix + 40, sea_top - 34), Vector2(ix + 90, sea_top - 46), Vector2(ix + 150, sea_top)]), Color("5b8f7a"))
	# ---- water
	for x in range(x0, x1 + 1):
		var bot := (seabed[x] + 1) * TS
		if bot < cam.y or sea_top > cam.y + 380:
			continue
		var y_a := maxf(sea_top, cam.y - 16)
		var y_b := minf(float(bot), cam.y + 380)
		var steps := 4
		for k in steps:
			var ya := y_a + (y_b - y_a) * k / steps
			var yb := y_a + (y_b - y_a) * (k + 1) / steps
			var depth := ((ya + yb) * 0.5 - sea_top) / (24.0 * TS)
			draw_rect(Rect2(x * TS, ya, TS, yb - ya + 1), Color("2f8fd0").lerp(Color("0b2a5a"), clampf(depth, 0, 1)))
	if cam.y < sea_top + 20:
		var pts := PackedVector2Array()
		var xx := cam.x - 16
		while xx < cam.x + 660:
			pts.append(Vector2(xx, sea_top + sin(xx * 0.05 + t * 2.0) * 1.5))
			xx += 8
		draw_polyline(pts, Color(1, 1, 1, 0.6), 1.5)
	# light rays in the water
	if cam.y < 30 * TS:
		for k in 5:
			var rx := cam.x + fmod(k * 157.0 + t * 6.0, 700.0) - 40
			draw_colored_polygon(PackedVector2Array([Vector2(rx, sea_top), Vector2(rx + 18, sea_top), Vector2(rx + 70, sea_top + 260), Vector2(rx + 40, sea_top + 260)]), Color(1, 1, 1, 0.04))
	# kelp
	for x in range(x0, x1 + 1):
		if x < 70 and (x * 7919) % 5 < 2:
			var base := Vector2(x * TS + 8, seabed[x] * TS + 16)
			var h := 30.0 + float((x * 31) % 40)
			var prev := base
			for s in 6:
				var f := (s + 1) / 6.0
				var p := base + Vector2(sin(t * 1.5 + x + f * 3.0) * 6.0 * f, -h * f)
				draw_line(prev, p, Color("2f9a55"), 3.0)
				prev = p
	for b in bubbles:
		draw_arc(b.p, 1.6, 0, TAU, 8, Color(1, 1, 1, 0.5), 1.0)
	for f in fish:
		var dir := 1.0 if f.v > 0 else -1.0
		var s: float = f.s
		draw_colored_polygon(PackedVector2Array([f.p + Vector2(5 * dir, 0) * s, f.p + Vector2(-2 * dir, -3) * s, f.p + Vector2(-2 * dir, 3) * s]), f.c)
		draw_colored_polygon(PackedVector2Array([f.p + Vector2(-2 * dir, 0) * s, f.p + Vector2(-6 * dir, -3) * s, f.p + Vector2(-6 * dir, 3) * s]), f.c.darkened(0.2))
	# ---- tiles
	for y in range(maxi(0, y0), mini(G.H - 1, y1) + 1):
		var L := G.layer_of(y)
		var lcol: Color = G.LAYERS[L].col
		for x in range(x0, x1 + 1):
			var v := tiles[y * W + x]
			var p := Vector2(x * TS, y * TS)
			if v == G.AIR:
				if y > seabed[x]:
					draw_texture(Art.tex(-1, L, (x * 7 + y * 13) % 3), p, Color(0.62, 0.62, 0.68))
				continue
			if v == G.LAVA:
				draw_texture(Art.tex(-1, L, 0), p)
				var top_air := get_t(x, y - 1) == G.AIR
				var wave := sin(t * 3.0 + x * 0.9) * 1.5 if top_air else 0.0
				draw_rect(Rect2(p.x, p.y + 3 + wave, TS, TS - 3 - wave), Color("ff5a1a"))
				draw_rect(Rect2(p.x, p.y + 3 + wave, TS, 2), Color("ffd23f"))
				draw_rect(Rect2(p.x + fmod(t * 9.0 + x * 5, 14.0), p.y + 9, 2, 2), Color("ffe680"))
				continue
			if v == G.HEART:
				draw_texture(Art.tex(-1, L, 0), p)
				continue
			draw_texture(Art.tex(v, L, (x * 7 + y * 13) % 4 if v == G.DIRT else 0), p)
			if v == G.PLATFORM or v == G.OUTPOST or v == G.BEDROCK:
				continue
			# cave edges
			if not is_solid_t(get_t(x, y - 1)):
				draw_rect(Rect2(p.x, p.y, TS, 2), lcol.lightened(0.28) if y > seabed[x] + 1 or L > 0 else Color("e8d6a0"))
			if not is_solid_t(get_t(x, y + 1)):
				draw_rect(Rect2(p.x, p.y + TS - 2, TS, 2), lcol.darkened(0.45))
			if not is_solid_t(get_t(x - 1, y)):
				draw_rect(Rect2(p.x, p.y, 1, TS), lcol.darkened(0.35))
			if not is_solid_t(get_t(x + 1, y)):
				draw_rect(Rect2(p.x + TS - 1, p.y, 1, TS), lcol.darkened(0.35))
			if v == G.ARTIFACT:
				var a := 0.4 + 0.3 * sin(t * 4.0)
				draw_texture_rect(Art.glow(), Rect2(p - Vector2(8, 8), Vector2(32, 32)), false, Color(1, 0.5, 0.9, a))
	_draw_hq(cam)
	_draw_outposts()
	_draw_rigs()
	_draw_miners()
	if heart.x >= 0 and get_t(heart.x, heart.y) == G.HEART:
		var hp := Vector2(heart.x * TS + 8, heart.y * TS + 8)
		var pulse := 1.0 + 0.12 * sin(t * 3.0)
		draw_texture_rect(Art.glow(), Rect2(hp - Vector2(40, 40) * pulse, Vector2(80, 80) * pulse), false, Color(1, 0.7, 0.2, 0.7))
		draw_circle(hp, 7 * pulse, Color("ffb347"))
		draw_circle(hp, 4.5 * pulse, Color("fff27a"))


func _draw_hq(cam: Vector2) -> void:
	var gy := G.SURFACE * TS
	if cam.y > gy + 40 or cam.y + 360 < gy - 120:
		return
	if cam.x > (G.PLAT_X1 + 4) * TS or cam.x + 640 < (G.PLAT_X0 - 4) * TS:
		return
	# pillars into the water
	for x in [G.PLAT_X0 + 1, G.PLAT_X0 + 12, G.PLAT_X1 - 12, G.PLAT_X1 - 1]:
		draw_rect(Rect2(x * TS + 4, gy + 16, 8, (seabed[x] - G.SURFACE) * TS), Color("4a5666"))
		draw_rect(Rect2(x * TS + 4, gy + 16, 2, (seabed[x] - G.SURFACE) * TS), Color("6b7a8c"))
	# crane
	var cx := (G.PLAT_X1 - 1) * TS
	draw_rect(Rect2(cx, gy - 110, 6, 110), Color("ffc93c"))
	draw_line(Vector2(cx + 3, gy - 108), Vector2(cx - 60, gy - 100), Color("ffc93c"), 3.0)
	draw_line(Vector2(cx - 50, gy - 100), Vector2(cx - 50, gy - 60 + sin(t) * 4.0), Color("2a2a33"), 1.0)
	draw_rect(Rect2(cx - 54, gy - 60 + sin(t) * 4.0, 8, 6), Color("8a8a96"))
	# flag
	var fx := (G.PLAT_X0 + 0.5) * TS
	draw_line(Vector2(fx, gy), Vector2(fx, gy - 70), Color("dddddd"), 2.0)
	var wave := sin(t * 4.0) * 2.0
	draw_colored_polygon(PackedVector2Array([Vector2(fx, gy - 70), Vector2(fx + 30, gy - 66 + wave), Vector2(fx + 30, gy - 52 + wave), Vector2(fx, gy - 56)]), Color("3fa9f5"))
	Art.text(self, Vector2(fx + 3, gy - 59 + wave), "DSD", 7, Color.WHITE, 0, false, true)
	for b in BUILDINGS:
		var bx: float = int(b.x) * TS
		var col: Color = b.col
		var r := Rect2(bx + 2, gy - 44, 44, 44)
		draw_rect(r, Color("2f3b4c"))
		draw_rect(Rect2(bx + 2, gy - 44, 44, 4), col)
		draw_colored_polygon(PackedVector2Array([Vector2(bx - 1, gy - 44), Vector2(bx + 24, gy - 56), Vector2(bx + 49, gy - 44)]), col.darkened(0.3))
		draw_rect(Rect2(bx + 17, gy - 24, 14, 24), Color("141c28"))
		draw_rect(Rect2(bx + 18, gy - 23, 12, 2), col.darkened(0.2))
		draw_rect(Rect2(bx + 6, gy - 34, 8, 8), Color("ffe9a8") if fmod(t + bx, 4.0) > 0.3 else Color("c8b070"))
		draw_rect(Rect2(bx + 34, gy - 34, 8, 8), Color("ffe9a8"))
		_icon(b.id, Vector2(bx + 24, gy - 46), col)
		Art.text(self, Vector2(bx + 24, gy - 60), b.name, 7, Color.WHITE, 1, true)


func _icon(id: String, c: Vector2, col: Color) -> void:
	match id:
		"sell":
			Art.text(self, c + Vector2(0, 3), "$", 9, Color("fff27a"), 1, false, true)
		"fuel":
			draw_rect(Rect2(c.x - 3, c.y - 4, 6, 7), Color("ff4d4d"))
		"garage":
			draw_line(c + Vector2(-3, 3), c + Vector2(3, -3), Color("dddddd"), 2.0)
		"supply":
			draw_rect(Rect2(c.x - 3, c.y - 3, 6, 6), Color("ff6bd6"))
		"rigs":
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -5), c + Vector2(-4, 3), c + Vector2(4, 3)]), Color("2a2a33"))
		"museum":
			draw_circle(c, 3, Color("ff6bd6"))
		"board":
			draw_rect(Rect2(c.x - 4, c.y - 2, 8, 5), Color("ffe14d"))
		"lift":
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, 4), c + Vector2(-3, 0), c + Vector2(3, 0)]), Color("8fd3ff"))
		"pets":
			draw_circle(c + Vector2(0, 1.5), 2.5, Color("ff6bd6"))
			for k in 3:
				draw_circle(c + Vector2(-3 + k * 3, -2.5), 1.2, Color("ff6bd6"))


func _draw_outposts() -> void:
	var cam: Vector2 = G.play.cam
	for o in outposts:
		var oy: float = int(o.y) * TS
		if absf(oy - (cam.y + 180)) > 300:
			continue
		var on: bool = G.outposts_done.has(int(o.i))
		var x0: float = int(o.x0) * TS
		var hut := Rect2(x0 + 72, oy - 40, 56, 40)
		draw_rect(hut, Color("3d4b5e") if on else Color("2a2f38"))
		draw_rect(Rect2(hut.position, Vector2(56, 4)), Color("ffc93c") if on else Color("5a5a5a"))
		draw_rect(Rect2(x0 + 92, oy - 22, 14, 22), Color("141c28"))
		if on:
			var lamp := Vector2(x0 + 100, oy - 50)
			draw_texture_rect(Art.glow(), Rect2(lamp - Vector2(60, 60), Vector2(120, 120)), false, Color(1, 0.9, 0.6, 0.35))
			draw_circle(lamp, 3, Color("fff27a"))
			draw_rect(Rect2(x0 + 20, oy - 30, 10, 30), Color("ff4d4d"))
			draw_rect(Rect2(x0 + 22, oy - 26, 6, 6), Color("ffe9a8"))
		else:
			draw_line(Vector2(x0 + 75, oy - 38), Vector2(x0 + 120, oy - 6), Color("5a5a5a"), 2.0)
		Art.text(self, Vector2(x0 + 100, oy - 46), o.name + ("" if on else " (broken)"), 7, Color("ffe14d") if on else Color("aaaaaa"), 1)


func _draw_rigs() -> void:
	var cam: Vector2 = G.play.cam
	for r in G.rigs:
		var p := Vector2(int(r.x) * TS + 8, int(r.y) * TS + 16)
		if absf(p.x - (cam.x + 320)) > 360 or absf(p.y - (cam.y + 180)) > 220:
			continue
		var boosted: bool = float(r.get("boost", 0.0)) > G.now()
		if boosted:
			draw_texture_rect(Art.glow(), Rect2(p - Vector2(24, 34), Vector2(48, 48)), false, Color(0.4, 1, 0.5, 0.45))
		draw_line(p + Vector2(-7, 0), p + Vector2(0, -15), Color("ffc93c"), 2.0)
		draw_line(p + Vector2(7, 0), p + Vector2(0, -15), Color("ffc93c"), 2.0)
		draw_line(p + Vector2(-4, -6), p + Vector2(4, -6), Color("ffc93c"), 1.0)
		var bob := sin(t * 6.0 + int(r.x)) * 2.0
		draw_rect(Rect2(p.x - 1, p.y - 13 + bob, 2, 13), Color("8a8a96"))
		draw_colored_polygon(PackedVector2Array([p + Vector2(-3, bob), p + Vector2(3, bob), p + Vector2(0, 5 + bob)]), Color("d8dde6"))
		draw_circle(p + Vector2(0, -16), 1.8, Color("4fd86a") if fmod(t + int(r.y), 1.0) < 0.5 else Color("1e7a3a"))
		Art.text(self, p + Vector2(0, -20), "Lv%d" % int(r.lvl), 6, Color("ffe14d"), 1)


func _draw_miners() -> void:
	var cam: Vector2 = G.play.cam
	for i in miners.size():
		if G.miners_done.has(i):
			continue
		var m: Vector2i = miners[i]
		var p := Vector2(m.x * TS + 8, m.y * TS + 16)
		if absf(p.x - (cam.x + 320)) > 360 or absf(p.y - (cam.y + 180)) > 220:
			continue
		var wave := sin(t * 6.0) * 3.0
		draw_rect(Rect2(p.x - 3, p.y - 10, 6, 8), Color("ff8a2a"))
		draw_rect(Rect2(p.x - 3, p.y - 3, 2, 3), Color("2f3b4c"))
		draw_rect(Rect2(p.x + 1, p.y - 3, 2, 3), Color("2f3b4c"))
		draw_circle(p + Vector2(0, -13), 3, Color("f2c9a0"))
		draw_rect(Rect2(p.x - 4, p.y - 17, 8, 3), Color("ffe14d"))
		draw_circle(p + Vector2(3, -16), 1.2, Color("fff27a"))
		draw_line(p + Vector2(3, -9), p + Vector2(7, -14 + wave), Color("f2c9a0"), 1.5)
		Art.text(self, p + Vector2(0, -22 + sin(t * 3.0) * 1.5), "HELP!", 7, Color("ff6b6b"), 1)
