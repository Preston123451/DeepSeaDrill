extends Node2D
## Darkness (deeper = darker; headlights, lava, crystals, rigs and outposts light things up),
## the ore scanner, and floating text drawn on top of everything in the world.

const TS := 16
var world: Node2D
var play: Node2D
var light := PackedFloat32Array()
var t := 0.0


func _process(delta: float) -> void:
	t += delta
	if visible:
		queue_redraw()


func _draw() -> void:
	if G.mode != "play":
		return
	var cam: Vector2 = play.cam
	var x0 := int(floor(cam.x / TS)) - 1
	var y0 := int(floor(cam.y / TS)) - 1
	var cols := 43
	var rows := 25
	light.resize(cols * rows)
	var pod_t: Vector2 = play.pos / TS
	var lr := G.light_radius()
	var W := G.W
	# ambient + headlights
	for j in rows:
		var y := y0 + j
		var amb := 1.0
		if y > G.SURFACE:
			amb = float(G.LAYERS[G.layer_of(y)].amb)
		for i in cols:
			var x := x0 + i
			var a := amb
			if y > G.SURFACE and x >= 0 and x < W:
				var sb: int = world.seabed[x]
				if y <= sb + 1:
					a = lerpf(1.0, 0.55, clampf(float(y - G.SURFACE) / 22.0, 0.0, 1.0))
				elif y < sb + 6:
					a = lerpf(0.55, amb, (y - sb - 1) / 5.0)
			var d := Vector2(x + 0.5, y + 0.5).distance_to(pod_t)
			var pl := clampf(1.25 - d / lr, 0.0, 1.0)
			light[j * cols + i] = maxf(a, pl)
	# emitters
	for j in range(-3, rows + 3):
		var y := y0 + j
		if y < 0 or y >= G.H:
			continue
		for i in range(-3, cols + 3):
			var x := x0 + i
			if x < 0 or x >= W:
				continue
			var v: int = world.tiles[y * W + x]
			if v == G.LAVA:
				_emit(x - x0, y - y0, 3.5, 0.9, cols, rows)
			elif v == G.CRYSTAL or v == G.ARTIFACT or v == 23 or v == 22:
				_emit(x - x0, y - y0, 2.5, 0.6, cols, rows)
			elif v == G.HEART:
				_emit(x - x0, y - y0, 9.0, 1.0, cols, rows)
	for r in G.rigs:
		_emit(int(r.x) - x0, int(r.y) - y0, 3.5, 0.75, cols, rows)
	for o in world.outposts:
		if G.outposts_done.has(int(o.i)):
			_emit(int(o.x0) + 7 - x0, int(o.y) - 3 - y0, 9.0, 1.0, cols, rows)
	for c in play.critters:
		if c.type == "wisp" or c.type == "slug":
			_emit(int(c.p.x / TS) - x0, int(c.p.y / TS) - y0, 2.0, 0.5, cols, rows)
	var fn: Node2D = G.main.fight if G.main else null
	if fn:
		if fn.boss_active():
			_emit(int(fn.boss.p.x / TS) - x0, int(fn.boss.p.y / TS) - y0, 6.0, 0.85, cols, rows)
		for tp in fn.torps:
			_emit(int(tp.p.x / TS) - x0, int(tp.p.y / TS) - y0, 2.0, 0.6, cols, rows)
		for s in fn.shots:
			_emit(int(s.p.x / TS) - x0, int(s.p.y / TS) - y0, 1.5, 0.6, cols, rows)
		if G.pet_active >= 0:
			_emit(int(fn.pet_p.x / TS) - x0, int(fn.pet_p.y / TS) - y0, 2.5, 0.55, cols, rows)
	# draw darkness
	var dark_col := Color(0.01, 0.01, 0.03)
	for j in rows:
		for i in cols:
			var l := light[j * cols + i]
			if l >= 0.98:
				continue
			var a := clampf(1.0 - l, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			dark_col.a = a * 0.96
			draw_rect(Rect2((x0 + i) * TS, (y0 + j) * TS, TS, TS), dark_col)
	# scanner blips
	var sr := G.scanner_radius()
	if sr > 0.0:
		var pc := Vector2i(int(pod_t.x), int(pod_t.y))
		var ri := int(sr)
		var pulse := 0.55 + 0.35 * sin(t * 4.0)
		for y in range(maxi(0, pc.y - ri), mini(G.H, pc.y + ri + 1)):
			for x in range(maxi(0, pc.x - ri), mini(W, pc.x + ri + 1)):
				var v: int = world.tiles[y * W + x]
				var col := Color()
				if G.ORES.has(v):
					col = G.ORES[v].col
				elif v == G.CHEST:
					col = Color("ffd23f")
				elif v == G.ARTIFACT:
					col = Color("ff6bd6")
				else:
					continue
				var dd := Vector2(x, y).distance_to(Vector2(pc))
				if dd > sr:
					continue
				var li := (y - y0) * cols + (x - x0)
				if x - x0 >= 0 and x - x0 < cols and y - y0 >= 0 and y - y0 < rows and light[li] > 0.6:
					continue
				col.a = pulse * (1.0 - dd / sr * 0.6)
				draw_rect(Rect2(x * TS + 5, y * TS + 5, 6, 6), col)
	# floating text
	for f in play.floats:
		var c: Color = f.c
		c.a = clampf(f.l, 0.0, 1.0)
		Art.text(self, f.p, f.s, 8, c, 1)


func _emit(ci: int, cj: int, r: float, strength: float, cols: int, rows: int) -> void:
	var ri := int(ceil(r))
	for j in range(maxi(0, cj - ri), mini(rows, cj + ri + 1)):
		for i in range(maxi(0, ci - ri), mini(cols, ci + ri + 1)):
			var d := Vector2(i - ci, j - cj).length()
			if d > r:
				continue
			var v := strength * (1.0 - d / r)
			var k := j * cols + i
			if v > light[k]:
				light[k] = v
