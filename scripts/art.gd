extends Node
## Generated pixel art (tile textures) and text drawing helpers. Nothing is loaded from files.

var font: Font
var bold: FontVariation
var cache := {}


func _ready() -> void:
	font = ThemeDB.fallback_font
	bold = FontVariation.new()
	bold.base_font = font
	bold.variation_embolden = 0.9


# ---------------------------------------------------------------- text
func text(ci: CanvasItem, pos: Vector2, s: String, size: int = 10, col: Color = Color.WHITE, align: int = 0, outline: bool = true, heavy: bool = false) -> void:
	var f: Font = bold if heavy else font
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := pos
	if align == 1:
		p.x -= w / 2.0
	elif align == 2:
		p.x -= w
	p = p.round()
	if outline:
		ci.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(2, size / 4), Color(0, 0, 0, 0.85 * col.a))
	ci.draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func width(s: String, size: int = 10, heavy: bool = false) -> float:
	var f: Font = bold if heavy else font
	return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func wrap(s: String, max_w: float, size: int = 10) -> Array:
	var out := []
	for para in s.split("\n"):
		var line := ""
		for word in para.split(" "):
			var test := word if line == "" else line + " " + word
			if width(test, size) > max_w and line != "":
				out.append(line)
				line = word
			else:
				line = test
		out.append(line)
	return out


func panel(ci: CanvasItem, r: Rect2, col: Color = Color("16243a"), edge: Color = Color("8fd3ff")) -> void:
	ci.draw_rect(r.grow(2), Color(0, 0, 0, 0.5))
	ci.draw_rect(r, col)
	ci.draw_rect(r, edge, false, 2.0)
	ci.draw_rect(Rect2(r.position + Vector2(2, 2), Vector2(r.size.x - 4, 3)), Color(1, 1, 1, 0.06))


func bar(ci: CanvasItem, r: Rect2, frac: float, col: Color, back: Color = Color(0, 0, 0, 0.55)) -> void:
	ci.draw_rect(r.grow(1), Color(0, 0, 0, 0.7))
	ci.draw_rect(r, back)
	ci.draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(frac, 0.0, 1.0), r.size.y)), col)
	ci.draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(frac, 0.0, 1.0), 1)), Color(1, 1, 1, 0.3))


# ---------------------------------------------------------------- tiles
func _rng(key: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash(key)
	return r


func _px(img: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, c)


func _dirt(img: Image, base: Color, r: RandomNumberGenerator, rough: float = 0.09) -> void:
	for y in 16:
		for x in 16:
			var n := r.randf_range(-rough, rough)
			var c := base.lightened(n) if n > 0 else base.darkened(-n)
			img.set_pixel(x, y, c)
	for i in 4:
		var px := r.randi_range(1, 14)
		var py := r.randi_range(1, 14)
		_px(img, px, py, base.darkened(0.25))
		_px(img, px + 1, py, base.darkened(0.18))
		_px(img, px, py - 1, base.lightened(0.15))


func tex(t: int, layer: int, v: int = 0) -> Texture2D:
	var key := "%d:%d:%d" % [t, layer, v]
	if cache.has(key):
		return cache[key]
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var r := _rng(key)
	var L: Dictionary = G.LAYERS[layer]
	var base: Color = L.col
	match t:
		G.DIRT:
			_dirt(img, base, r)
		-1:   # dug-out background wall
			_dirt(img, L.back, r, 0.06)
			for i in 3:
				_px(img, r.randi_range(0, 15), r.randi_range(0, 15), L.back.lightened(0.08))
		G.BOULDER:
			_dirt(img, base, r)
			var rock := Color("7d7f86").lerp(base, 0.25)
			for y in 16:
				for x in 16:
					var d := Vector2(x - 7.5, y - 8.5).length()
					if d < 7.2:
						var c := rock.darkened(0.25) if d > 6.0 else rock.lightened(0.12 - d * 0.03)
						if r.randf() < 0.12:
							c = c.darkened(0.12)
						img.set_pixel(x, y, c)
			for i in 5:
				_px(img, 4 + i, 4 + (i % 2), rock.lightened(0.35))
		G.BEDROCK:
			_dirt(img, Color("2a2a33"), r, 0.12)
			for i in 6:
				var x0 := r.randi_range(0, 15)
				var y0 := r.randi_range(0, 15)
				for k in 4:
					_px(img, x0 + k, y0 + (k % 2), Color("15151b"))
		G.PLATFORM, G.OUTPOST:
			var steel := Color("6b7a8c") if t == G.PLATFORM else Color("5a6878")
			for y in 16:
				for x in 16:
					var c := steel
					if y < 4 and t == G.PLATFORM:
						c = Color("ffc93c") if ((x + y) / 4) % 2 == 0 else Color("2a2a33")
					elif y == 4 or y == 15 or x == 0:
						c = steel.darkened(0.35)
					elif (x == 3 or x == 12) and (y == 7 or y == 12):
						c = steel.lightened(0.4)
					img.set_pixel(x, y, c)
		G.GAS:
			_dirt(img, base, r)
			for i in 6:
				var cx := r.randi_range(3, 12)
				var cy := r.randi_range(3, 12)
				var rad := r.randi_range(1, 2)
				for y in range(-rad, rad + 1):
					for x in range(-rad, rad + 1):
						if x * x + y * y <= rad * rad:
							_px(img, cx + x, cy + y, Color("9be36b").lerp(base, 0.3))
		G.CHEST:
			_dirt(img, base, r)
			for y in range(5, 15):
				for x in range(2, 14):
					var c := Color("8b5a2b")
					if y == 5 or y == 14 or x == 2 or x == 13:
						c = Color("4a2c12")
					elif y == 8:
						c = Color("ffd23f")
					elif (y + x) % 5 == 0:
						c = Color("7a4c22")
					img.set_pixel(x, y, c)
			for y in range(8, 11):
				for x in range(7, 9):
					img.set_pixel(x, y, Color("fff27a"))
		G.ARTIFACT:
			_dirt(img, base.darkened(0.2), r)
			var gc := Color("ff6bd6")
			for y in 16:
				for x in 16:
					var d := absf(x - 7.5) + absf(y - 7.5)
					if d < 6.0:
						img.set_pixel(x, y, gc.lightened(0.5 - d * 0.08))
					elif d < 7.0:
						img.set_pixel(x, y, gc.darkened(0.3))
		G.WOOD:
			for y in 16:
				for x in 16:
					var c := Color("6e4a2a")
					if y % 5 == 0:
						c = Color("3f2914")
					elif r.randf() < 0.1:
						c = c.darkened(0.15)
					img.set_pixel(x, y, c)
			_px(img, 2, 2, Color("b0b0b0"))
			_px(img, 13, 7, Color("b0b0b0"))
		G.BRICK:
			var bc := base.lightened(0.1)
			for y in 16:
				for x in 16:
					var row := y / 4
					var off := 4 if row % 2 == 1 else 0
					var c := bc
					if y % 4 == 3 or (x + off) % 8 == 7:
						c = bc.darkened(0.45)
					elif r.randf() < 0.15:
						c = bc.darkened(0.08)
					img.set_pixel(x, y, c)
		G.CRYSTAL:
			var cc := Color("7fd8ff") if layer != 2 or v % 2 == 0 else Color("e28cff")
			_dirt(img, base.darkened(0.3), r)
			for k in 3:
				var cx := r.randi_range(3, 12)
				for y in range(2 + k * 2, 16):
					var half := (y - 2 - k * 2) / 3
					for x in range(cx - half, cx + half + 1):
						_px(img, x, y, cc.lightened(0.3) if x == cx else cc.darkened(0.1 * absf(x - cx)))
		G.FOSSIL:
			_dirt(img, base, r)
			var bone := Color("f2e6c4")
			for i in range(3, 13):
				_px(img, i, 8 + (1 if i % 4 == 0 else 0), bone)
				_px(img, i, 9, bone.darkened(0.15))
			for e in [[2, 6], [2, 11], [13, 6], [13, 11]]:
				_px(img, e[0], e[1], bone)
				_px(img, e[0] + (1 if e[0] < 8 else -1), e[1], bone)
		_:
			if G.ORES.has(t):
				_dirt(img, base, r)
				var oc: Color = G.ORES[t].col
				var nuggets := 4 + r.randi_range(0, 2)
				for i in nuggets:
					var cx := r.randi_range(3, 12)
					var cy := r.randi_range(3, 12)
					var sz := r.randi_range(1, 2)
					for y in range(-sz, sz + 1):
						for x in range(-sz, sz + 1):
							if absi(x) + absi(y) <= sz + 0:
								_px(img, cx + x, cy + y, oc.darkened(0.25) if y > 0 else oc)
					_px(img, cx - 1, cy - 1, oc.lightened(0.6))
			else:
				_dirt(img, base, r)
	var it := ImageTexture.create_from_image(img)
	cache[key] = it
	return it


## Small round glow texture used for lights and sparkles.
func glow() -> Texture2D:
	if cache.has("glow"):
		return cache["glow"]
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	var t := ImageTexture.create_from_image(img)
	cache["glow"] = t
	return t


# ---------------------------------------------------------------- the pod
func draw_pod(ci: CanvasItem, c: Vector2, facing: int, drill_dir: Vector2i, paint_i: int, t: float, thrust_on: bool, drilling: bool, scale_f: float = 1.0) -> void:
	var p: Dictionary = G.PAINTS[clampi(paint_i, 0, G.PAINTS.size() - 1)]
	var a: Color = p.a
	var b: Color = p.b
	if p.name == "Rainbow":
		a = Color.from_hsv(fmod(t * 0.3, 1.0), 0.6, 1.0)
		b = Color.from_hsv(fmod(t * 0.3 + 0.5, 1.0), 0.7, 0.8)
	var s := scale_f
	var tf := Transform2D(0.0, Vector2(s, s), 0.0, c)
	ci.draw_set_transform_matrix(tf)
	var shake := Vector2(randf_range(-0.6, 0.6), randf_range(-0.6, 0.6)) if drilling else Vector2.ZERO
	# flame
	if thrust_on:
		var fl := 4.0 + sin(t * 40.0) * 1.5
		ci.draw_colored_polygon(PackedVector2Array([Vector2(-5, 6), Vector2(-2, 6), Vector2(-3.5, 6 + fl + 3)]), Color("ffb347"))
		ci.draw_colored_polygon(PackedVector2Array([Vector2(2, 6), Vector2(5, 6), Vector2(3.5, 6 + fl + 3)]), Color("ffb347"))
		ci.draw_colored_polygon(PackedVector2Array([Vector2(-4.5, 6), Vector2(-2.5, 6), Vector2(-3.5, 6 + fl)]), Color("fff27a"))
		ci.draw_colored_polygon(PackedVector2Array([Vector2(2.5, 6), Vector2(4.5, 6), Vector2(3.5, 6 + fl)]), Color("fff27a"))
	# drill
	var spin := fmod(t * (30.0 if drilling else 4.0), 1.0)
	var dd := drill_dir
	if dd == Vector2i.ZERO:
		dd = Vector2i(facing, 0)
	var dv := Vector2(dd)
	var perp := Vector2(-dv.y, dv.x)
	var base_c := dv * 6.0 + shake
	var tip := dv * 12.5 + shake
	var dc := Color("d8dde6")
	ci.draw_colored_polygon(PackedVector2Array([base_c + perp * 4.0, base_c - perp * 4.0, tip]), dc)
	for k in 3:
		var f := (float(k) + spin) / 3.0
		var q := base_c.lerp(tip, f)
		var w := 4.0 * (1.0 - f)
		ci.draw_line(q + perp * w, q - perp * w + dv * 1.5, Color("6d7380"), 1.0)
	# body
	ci.draw_rect(Rect2(-7, -6, 14, 11), b)
	ci.draw_rect(Rect2(-6, -7, 12, 10), a)
	ci.draw_rect(Rect2(-6, -7, 12, 2), a.lightened(0.35))
	# window
	var wx := 1.0 * facing
	ci.draw_rect(Rect2(-3 + wx, -5, 6, 4), Color("1b2a3a"))
	ci.draw_rect(Rect2(-2 + wx, -4, 2, 1), Color("bff6ff"))
	# treads
	ci.draw_rect(Rect2(-7, 4, 14, 3), Color("2a2a33"))
	for k in 4:
		var tx := -6.0 + fmod(k * 3.5 + t * (6.0 if absf(G.play.vel.x) > 5.0 else 0.0) * facing, 14.0)
		ci.draw_rect(Rect2(tx, 5, 1.5, 1.5), Color("8a8a96"))
	# antenna light
	ci.draw_line(Vector2(-4 * facing, -7), Vector2(-4 * facing, -10), b, 1.0)
	ci.draw_circle(Vector2(-4 * facing, -10.5), 1.2, Color("ff4d4d") if fmod(t, 1.0) < 0.5 else Color("ffd0d0"))
	ci.draw_set_transform_matrix(Transform2D())


## Draws a pet (about 12px big at s = 1). kind comes from G.PETS.
func draw_pet(ci: CanvasItem, kind: String, p: Vector2, col: Color, t: float, face: int = 1, s: float = 1.0) -> void:
	var f := float(face)
	var dark := col.darkened(0.45)
	match kind:
		"puffer":
			var r := (5.0 + sin(t * 3.0) * 0.6) * s
			for k in 8:
				var a := k / 8.0 * TAU + t * 0.5
				ci.draw_line(p + Vector2(cos(a), sin(a)) * r, p + Vector2(cos(a), sin(a)) * (r + 2.5 * s), dark, 1.0)
			ci.draw_circle(p, r, col)
			ci.draw_circle(p + Vector2(0, 2) * s, r * 0.6, col.lightened(0.4))
			_eye(ci, p + Vector2(2 * f, -1.5) * s, 1.4, s, f)
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-r * f, 0), p + Vector2((-r - 4 * s) * f, -3 * s), p + Vector2((-r - 4 * s) * f, 3 * s)]), dark)
		"crab", "kingcrab":
			var leg := sin(t * 10.0) * 1.2 * s
			for k in 3:
				ci.draw_line(p + Vector2(-4 + k * 4, 2) * s, p + Vector2(-5 + k * 4, 5) * s + Vector2(leg, 0), dark, 1.0)
			ci.draw_rect(Rect2(p + Vector2(-5, -2) * s, Vector2(10, 5) * s), col)
			ci.draw_rect(Rect2(p + Vector2(-5, -2) * s, Vector2(10, 1.5) * s), col.lightened(0.3))
			for side in [-1.0, 1.0]:
				ci.draw_circle(p + Vector2(7 * side, -2 + sin(t * 4.0 + side) * 1.0) * s, 2.2 * s, col.darkened(0.15))
			_eye(ci, p + Vector2(-2, -4) * s, 1.1, s, f)
			_eye(ci, p + Vector2(2, -4) * s, 1.1, s, f)
			if kind == "kingcrab":
				ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-3, -6) * s, p + Vector2(-3, -9) * s, p + Vector2(-1.5, -7.5) * s, p + Vector2(0, -10) * s, p + Vector2(1.5, -7.5) * s, p + Vector2(3, -9) * s, p + Vector2(3, -6) * s]), Color("ffd23f"))
		"jelly":
			ci.draw_texture_rect(glow(), Rect2(p - Vector2(10, 10) * s, Vector2(20, 20) * s), false, Color(col.r, col.g, col.b, 0.4))
			for k in 4:
				var x := (-3 + k * 2) * s
				var pts := PackedVector2Array()
				for j in 4:
					pts.append(p + Vector2(x + sin(t * 5.0 + k + j) * 1.0 * s, (1 + j * 2.0) * s))
				ci.draw_polyline(pts, col.lightened(0.3), 1.0)
			ci.draw_circle(p + Vector2(0, -1) * s, 4.5 * s, col)
			ci.draw_rect(Rect2(p + Vector2(-4.5, -1) * s, Vector2(9, 2.5) * s), col)
			_eye(ci, p + Vector2(-1.5, -1.5) * s, 1.0, s, f)
			_eye(ci, p + Vector2(1.5, -1.5) * s, 1.0, s, f)
		"fish":
			var wig := sin(t * 8.0) * 1.5 * s
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-4 * f, 0) * s, p + Vector2(-8 * f * s, -3.5 * s + wig), p + Vector2(-8 * f * s, 3.5 * s + wig)]), dark)
			ci.draw_circle(p, 4.5 * s, col)
			ci.draw_circle(p + Vector2(1.5 * f, 1.5) * s, 2.5 * s, col.lightened(0.35))
			_eye(ci, p + Vector2(2 * f, -1.2) * s, 1.4, s, f)
			ci.draw_line(p + Vector2(-1, -4.5) * s, p + Vector2(-3 * f, -7) * s, dark, 1.5)
		"golem":
			ci.draw_texture_rect(glow(), Rect2(p - Vector2(10, 10) * s, Vector2(20, 20) * s), false, Color(col.r, col.g, col.b, 0.35))
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6) * s, p + Vector2(5, -2) * s, p + Vector2(4, 4) * s, p + Vector2(-4, 4) * s, p + Vector2(-5, -2) * s]), col)
			ci.draw_line(p + Vector2(0, -6) * s, p + Vector2(0, 4) * s, col.lightened(0.5), 1.0)
			ci.draw_rect(Rect2(p + Vector2(-2.5, -1.5) * s, Vector2(1.5, 1.5) * s), Color("123047"))
			ci.draw_rect(Rect2(p + Vector2(1, -1.5) * s, Vector2(1.5, 1.5) * s), Color("123047"))
		"wyrm":
			var prev := p
			for k in range(1, 5):
				var q := p + Vector2(-k * 3.0 * f, sin(t * 6.0 - k) * 2.0) * s
				ci.draw_line(prev, q, col.darkened(0.1 * k), (4.0 - k * 0.5) * s)
				prev = q
			ci.draw_circle(p, 3.5 * s, col)
			ci.draw_circle(p + Vector2(1.5 * f, -1) * s, 1.0 * s, Color("ffe14d"))
			if fmod(t, 1.5) < 0.3:
				ci.draw_circle(p + Vector2(4.5 * f, 0.5) * s, 1.2 * s, Color("ffd23f"))
		"levi":
			ci.draw_texture_rect(glow(), Rect2(p - Vector2(11, 11) * s, Vector2(22, 22) * s), false, Color(col.r, col.g, col.b, 0.35))
			var tail := sin(t * 4.0) * 2.0 * s
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-5 * f, 0) * s, p + Vector2(-9 * f * s, -4 * s + tail), p + Vector2(-9 * f * s, 3 * s + tail)]), dark)
			ci.draw_rect(Rect2(p + Vector2(-5, -3.5) * s, Vector2(10, 7) * s), col)
			ci.draw_circle(p + Vector2(5 * f, 0) * s, 3.5 * s, col)
			ci.draw_rect(Rect2(p + Vector2(-4, 1) * s, Vector2(8, 2.5) * s), col.lightened(0.35))
			_eye(ci, p + Vector2(4.5 * f, -1) * s, 1.1, s, f)
			for k in 3:
				ci.draw_circle(p + Vector2((-2 + k * 2.5) * f, -4.5) * s, 0.8 * s, Color("fff7c2"))

		"turtle":
			var leg := sin(t * 5.0) * 1.0 * s
			for sd in [-1.0, 1.0]:
				ci.draw_rect(Rect2(p + Vector2(sd * 4 - 1.5, 2) * s + Vector2(0, leg * sd), Vector2(3, 2.5) * s), col.darkened(0.2))
			ci.draw_circle(p + Vector2(6 * f, -1) * s, 2.5 * s, col.lightened(0.2))
			ci.draw_circle(p, 5.0 * s, Color("8a5a2a"))
			ci.draw_rect(Rect2(p + Vector2(-5, 0) * s, Vector2(10, 3) * s), Color("8a5a2a"))
			for k in 3:
				ci.draw_circle(p + Vector2(-2.5 + k * 2.5, -1.5) * s, 1.2 * s, Color("c8a05a"))
			_eye(ci, p + Vector2(6.8 * f, -1.8) * s, 0.9, s, f)
		"seahorse":
			var bob := sin(t * 4.0) * 1.0 * s
			var q := p + Vector2(0, bob)
			var pts := PackedVector2Array()
			for k in 6:
				pts.append(q + Vector2(sin(k * 0.6) * 2.5 * -f, -4 + k * 2.0) * s)
			ci.draw_polyline(pts, col, 3.0 * s)
			ci.draw_arc(q + Vector2(-1.5 * f, 7) * s, 1.8 * s, 0, PI * 1.5, 8, col, 2.0)
			ci.draw_circle(q + Vector2(0, -5) * s, 2.8 * s, col)
			ci.draw_rect(Rect2(q + Vector2((1.5 if face > 0 else -4.5), -5.8) * s, Vector2(3, 1.6) * s), col.darkened(0.2))
			_eye(ci, q + Vector2(0.6 * f, -5.6) * s, 1.0, s, f)
		"mole":
			ci.draw_circle(p, 5.0 * s, col)
			ci.draw_circle(p + Vector2(4 * f, 1) * s, 2.2 * s, Color("ffb3c8"))
			for sd in [-1.0, 1.0]:
				ci.draw_rect(Rect2(p + Vector2(sd * 4.5 - 1.5, 3) * s, Vector2(3, 2) * s), Color("ffb3c8"))
			ci.draw_rect(Rect2(p + Vector2(0.5 * f - 1.5, -2.5) * s, Vector2(3, 1) * s), Color("1a1410"))
			ci.draw_line(p + Vector2(-3, -5) * s, p + Vector2(-1, -7) * s + Vector2(0, sin(t * 6.0)), Color("ffd23f"), 1.0)
		"koi":
			var wig := sin(t * 7.0) * 1.5 * s
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-4 * f, 0) * s, p + Vector2(-9 * f * s, -4 * s + wig), p + Vector2(-9 * f * s, 4 * s + wig)]), Color.WHITE)
			ci.draw_circle(p, 4.5 * s, Color.WHITE)
			ci.draw_circle(p + Vector2(-1.5 * f, -1) * s, 2.5 * s, col)
			ci.draw_circle(p + Vector2(2 * f, 1.5) * s, 1.8 * s, col)
			_eye(ci, p + Vector2(2.5 * f, -1.2) * s, 1.1, s, f)
			ci.draw_line(p + Vector2(4 * f, 1) * s, p + Vector2(6.5 * f, 3) * s, Color("ffd23f"), 1.0)
		"squid":
			for k in 4:
				var pts := PackedVector2Array()
				for j in 4:
					pts.append(p + Vector2((-3 + k * 2) + sin(t * 6.0 + k + j) * 1.0, 1 + j * 2.0) * s)
				ci.draw_polyline(pts, col.darkened(0.2), 1.5)
			ci.draw_circle(p, 4.0 * s, col)
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-4, 0) * s, p + Vector2(0, -9) * s, p + Vector2(4, 0) * s]), col)
			_eye(ci, p + Vector2(-1.6, -0.5) * s, 1.1, s, f)
			_eye(ci, p + Vector2(1.6, -0.5) * s, 1.1, s, f)
		"bonedragon":
			var prev := p
			for k in range(1, 5):
				var q := p + Vector2(-k * 3.0 * f, sin(t * 6.0 - k) * 2.0) * s
				ci.draw_line(prev, q, col.darkened(0.1 * k), 2.0 * s)
				ci.draw_line(q + Vector2(0, -2) * s, q + Vector2(0, 2) * s, col, 1.0)
				prev = q
			ci.draw_circle(p, 3.5 * s, col)
			ci.draw_rect(Rect2(p + Vector2((1 if face > 0 else -5), 0.5) * s, Vector2(4, 2) * s), col.darkened(0.15))
			ci.draw_circle(p + Vector2(1.2 * f, -1) * s, 1.1 * s, Color("ff4d4d"))
			ci.draw_line(p + Vector2(-1.5 * f, -3) * s, p + Vector2(-3.5 * f, -6) * s, col, 1.0)
		"sphinx":
			ci.draw_texture_rect(glow(), Rect2(p - Vector2(10, 10) * s, Vector2(20, 20) * s), false, Color(1, 0.85, 0.4, 0.3))
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-5, -3) * s, p + Vector2(-3, -7) * s, p + Vector2(3, -7) * s, p + Vector2(5, -3) * s, p + Vector2(4, 5) * s, p + Vector2(-4, 5) * s]), Color("2f6f73"))
			ci.draw_rect(Rect2(p + Vector2(-3, -6) * s, Vector2(6, 8) * s), col)
			ci.draw_rect(Rect2(p + Vector2(-2.5, -3) * s, Vector2(2, 1) * s), Color("3fd0ff"))
			ci.draw_rect(Rect2(p + Vector2(0.5, -3) * s, Vector2(2, 1) * s), Color("3fd0ff"))
			ci.draw_circle(p + Vector2(0, -7) * s, 1.0 * s, Color("ff4d4d"))
		"titan":
			ci.draw_texture_rect(glow(), Rect2(p - Vector2(11, 11) * s, Vector2(22, 22) * s), false, Color(1, 0.7, 0.3, 0.4))
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6) * s, p + Vector2(5, -2) * s, p + Vector2(4, 5) * s, p + Vector2(-4, 5) * s, p + Vector2(-5, -2) * s]), Color("8a5a2a"))
			ci.draw_circle(p + Vector2(0, 1) * s, (1.8 + sin(t * 6.0) * 0.4) * s, Color("fff7c2"))
			ci.draw_rect(Rect2(p + Vector2(-3, -3) * s, Vector2(2, 1.2) * s), Color("ffb347"))
			ci.draw_rect(Rect2(p + Vector2(1, -3) * s, Vector2(2, 1.2) * s), Color("ffb347"))
	if G.pet_hat >= 0 and draw_hats:
		draw_hat(ci, G.pet_hat, p + Vector2(0, float(HAT_Y.get(kind, -6.0))) * s, s, t)


const HAT_Y := {"puffer": -6.0, "crab": -4.5, "kingcrab": -9.5, "jelly": -5.0, "fish": -4.5, "golem": -6.0, "wyrm": -3.5, "levi": -4.0,
	"turtle": -4.5, "seahorse": -8.0, "mole": -5.0, "koi": -4.5, "squid": -8.5, "bonedragon": -3.5, "sphinx": -7.5, "titan": -6.0}
var draw_hats := true


## Hat sitting on a point (the top of a pet's head).
func draw_hat(ci: CanvasItem, h: int, top: Vector2, s: float = 1.0, t: float = 0.0) -> void:
	match h:
		0:  # flower
			for k in 5:
				var a := k / 5.0 * TAU
				ci.draw_circle(top + Vector2(2.5 + cos(a) * 1.6, -1 + sin(a) * 1.6) * s, 1.1 * s, Color("ff8fc8"))
			ci.draw_circle(top + Vector2(2.5, -1) * s, 0.9 * s, Color("ffe14d"))
		1:  # party hat
			ci.draw_colored_polygon(PackedVector2Array([top + Vector2(-3, 0) * s, top + Vector2(0, -8) * s, top + Vector2(3, 0) * s]), Color("3fd0ff"))
			ci.draw_line(top + Vector2(-1.5, -4) * s, top + Vector2(1.5, -4) * s, Color("ffe14d"), 1.0)
			ci.draw_circle(top + Vector2(0, -8) * s, 1.3 * s, Color("ff4d6a"))
		2:  # shades
			var e := top + Vector2(0, 3.5) * s
			ci.draw_rect(Rect2(e + Vector2(-4.5, -1) * s, Vector2(3.5, 2.2) * s), Color("111111"))
			ci.draw_rect(Rect2(e + Vector2(1, -1) * s, Vector2(3.5, 2.2) * s), Color("111111"))
			ci.draw_line(e + Vector2(-1, -0.6) * s, e + Vector2(1, -0.6) * s, Color("111111"), 1.0)
		3:  # top hat
			ci.draw_rect(Rect2(top + Vector2(-4.5, -1) * s, Vector2(9, 1.5) * s), Color("1a1a24"))
			ci.draw_rect(Rect2(top + Vector2(-3, -8) * s, Vector2(6, 7) * s), Color("1a1a24"))
			ci.draw_rect(Rect2(top + Vector2(-3, -3) * s, Vector2(6, 1.2) * s), Color("ff4d4d"))
		4:  # pirate hat
			ci.draw_colored_polygon(PackedVector2Array([top + Vector2(-6, 0) * s, top + Vector2(-3, -5) * s, top + Vector2(3, -5) * s, top + Vector2(6, 0) * s]), Color("1a1a24"))
			ci.draw_circle(top + Vector2(0, -2.5) * s, 1.2 * s, Color.WHITE)
		5:  # viking helmet
			ci.draw_circle(top + Vector2(0, 0) * s, 4.0 * s, Color("9aa8bb"))
			ci.draw_rect(Rect2(top + Vector2(-4, 0) * s, Vector2(8, 1.5) * s), Color("c9a66b"))
			for sd in [-1.0, 1.0]:
				ci.draw_colored_polygon(PackedVector2Array([top + Vector2(sd * 3.5, -1) * s, top + Vector2(sd * 7, -6) * s, top + Vector2(sd * 4.5, -2.5) * s]), Color("f0ead8"))
		6:  # crown
			ci.draw_colored_polygon(PackedVector2Array([top + Vector2(-4, 0) * s, top + Vector2(-4, -4) * s, top + Vector2(-2, -2) * s, top + Vector2(0, -5) * s, top + Vector2(2, -2) * s, top + Vector2(4, -4) * s, top + Vector2(4, 0) * s]), Color("ffd23f"))
			ci.draw_circle(top + Vector2(0, -1.5) * s, 0.9 * s, Color("ff4d6a"))
		7:  # halo
			ci.draw_arc(top + Vector2(0, -4 + sin(t * 3.0) * 0.8) * s, 4.0 * s, 0, TAU, 16, Color("fff7a0"), 1.5)


func _eye(ci: CanvasItem, at: Vector2, r: float, s: float, f: float) -> void:
	ci.draw_circle(at, r * s, Color.WHITE)
	ci.draw_circle(at + Vector2(0.4 * f, 0) * s, r * 0.55 * s, Color.BLACK)
