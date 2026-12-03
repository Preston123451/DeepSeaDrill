extends Node2D
## The player's drill pod: driving, flying, drilling, hazards, critters, particles and interactions.

const TS := 16
const HW := 6.5           # half width of the pod's hitbox
const GRAV := 520.0

var world: Node2D
var fight: Node2D
var pos := Vector2()
var vel := Vector2()
var cam := Vector2()
var facing := 1
var on_ground := false
var blocked_x := 0
var blocked_up := false
var in_water := false
var was_in_water := false
var thrusting := false
var drilling := false
var drill_from := Vector2()
var drill_to := Vector2()
var drill_t := 0.0
var drill_dur := 0.0
var drill_tile := Vector2i()
var drill_dir := Vector2i(0, 1)
var hold_side := 0.0
var hold_up := 0.0
var t := 0.0
var shake := 0.0
var hurt_flash := 0.0
var critters: Array = []
var parts: Array = []
var floats: Array = []
var spawn_t := 0.0
var prompt := ""
var prompt_kind := ""
var prompt_arg = null
var heat_level := 0.0
var in_lava := false
var low_fuel_warned := false
var no_fuel_t := 0.0
var row := 0
var layer := 0
var frozen := false        # true while menus are open
var reveal_t := 0.0
var scripted_input := {}   # used by tests: action -> bool


func setup(w: Node2D) -> void:
	world = w


func spawn_at_hq() -> void:
	pos = Vector2(G.HQ_X * TS + 8, G.SURFACE * TS - HW - 0.01)
	vel = Vector2.ZERO
	drilling = false
	critters.clear()
	if fight:
		fight.on_teleport()
	snap_cam()


func snap_cam() -> void:
	cam = _cam_target()


func _cam_target() -> Vector2:
	var z := G.zoom()
	var c := pos - Vector2(320, 170) / z
	c.x = clampf(c.x, 0.0, G.W * TS - 640.0 / z)
	c.y = clampf(c.y, -100.0, G.H * TS - 360.0 / z)
	return c


# ================================================================ input helpers
func _pressed(a: String) -> bool:
	if G.test_mode and scripted_input.size() > 0:
		return bool(scripted_input.get(a, false))
	return Input.is_action_pressed(a)


func _axis() -> float:
	if G.test_mode and scripted_input.size() > 0:
		return (1.0 if scripted_input.get("right", false) else 0.0) - (1.0 if scripted_input.get("left", false) else 0.0)
	return Input.get_axis("left", "right")


# ================================================================ main loop
func _process(delta: float) -> void:
	t += delta
	if G.mode != "play":
		return
	var d := minf(delta, 1.0 / 30.0)
	if not frozen:
		step(d)
	_update_parts(d)
	cam = cam.lerp(_cam_target(), minf(1.0, d * 8.0))
	shake = maxf(0.0, shake - d * 2.5)
	hurt_flash = maxf(0.0, hurt_flash - d * 3.0)
	var so := Vector2.ZERO
	if shake > 0.0 and G.settings.shake:
		so = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * shake * 6.0
	var z := G.zoom()
	get_parent().scale = Vector2(z, z)
	get_parent().position = ((-cam + so) * z).round()
	queue_redraw()
	reveal_t += d
	if reveal_t > 0.15:
		reveal_t = 0.0
		world.reveal(int(pos.x / TS), int(pos.y / TS), int(G.light_radius()) + 1)
		world.flush_map()


func step(d: float) -> void:
	row = int(floor(pos.y / TS))
	layer = G.layer_of(row) if row > G.SURFACE else 0
	if row > world.seabed[clampi(int(pos.x / TS), 0, G.W - 1)] and layer > G.deepest:
		G.deepest = layer
		if G.ui:
			G.ui.banner(G.LAYERS[layer].name, "Depth %dm" % depth_m())
		Sfx.play("ach")
	if fight:
		fight.step(d)
	var regen := G.bonus("regen")
	if regen > 0.0 and G.hp > 0.0 and G.hp < G.max_hp():
		G.hp = minf(G.max_hp(), G.hp + regen * d)
	if drilling:
		_drill_step(d)
		_hazards(d)
		_critters_step(d)
		_find_prompt()
		return
	var ax := _axis()
	var up_p := _pressed("up")
	var down_p := _pressed("down")
	in_water = world.is_water_px(pos)
	if in_water != was_in_water and absf(vel.y) > 40.0:
		Sfx.play("splash")
		for i in 10:
			_part(pos + Vector2(randf_range(-6, 6), 0), Vector2(randf_range(-40, 40), randf_range(-90, -20)), Color(0.8, 0.9, 1, 0.9), 0.6, 2.0)
	was_in_water = in_water
	var grav := GRAV * (0.3 if in_water else 1.0)
	var maxs := G.speed() * (0.8 if in_water else 1.0) * (0.5 if in_lava else 1.0)
	if G.fuel <= 0.0:
		maxs *= 0.4
	if absf(ax) > 0.2:
		vel.x = move_toward(vel.x, signf(ax) * maxs, 900.0 * d)
		facing = int(signf(ax))
	else:
		vel.x = move_toward(vel.x, 0.0, (1000.0 if on_ground else 260.0) * d)
	thrusting = up_p and G.fuel > 0.0
	if thrusting:
		vel.y -= G.thrust() * d * (0.6 if in_water else 1.0)
		if randf() < 0.6:
			_part(pos + Vector2(randf_range(-4, 4), 7), Vector2(randf_range(-15, 15), randf_range(40, 80)), Color("ffb347") if not in_water else Color(0.8, 0.9, 1, 0.8), 0.3, 1.5)
	vel.y += grav * d
	if in_water:
		vel.y = clampf(vel.y, -G.max_rise() * 0.8, 110.0)
		vel.x *= 1.0 - d * 1.5
	else:
		vel.y = clampf(vel.y, -G.max_rise(), 430.0)
	# fuel
	var burn := 0.04
	if absf(ax) > 0.2:
		burn += 0.06
	if thrusting:
		burn += 0.25
	_use_fuel(burn * d)
	var impact := _move(d)
	if impact > 255.0 and not in_water:
		var dmg := (impact - 255.0) / 9.0
		damage(dmg, "fall")
		shake = minf(1.0, shake + dmg / 20.0)
		for i in 8:
			_part(pos + Vector2(randf_range(-6, 6), 7), Vector2(randf_range(-60, 60), randf_range(-60, -10)), G.LAYERS[layer].col, 0.5, 2.0)
	# drilling
	if G.fuel > 0.0:
		if on_ground and down_p and absf(ax) < 0.3:
			_try_drill(Vector2i(0, 1))
		elif absf(ax) > 0.2 and blocked_x == int(signf(ax)) and (on_ground or in_water):
			hold_side += d
			if hold_side > 0.06:
				_try_drill(Vector2i(int(signf(ax)), 0))
		else:
			hold_side = 0.0
		if up_p and blocked_up and not drilling:
			hold_up += d
			if hold_up > 0.25:
				_try_drill(Vector2i(0, -1))
		else:
			hold_up = 0.0
	_hazards(d)
	_critters_step(d)
	_find_prompt()
	_fuel_check(d)


func depth_m() -> int:
	return maxi(0, int((pos.y / TS - G.SURFACE) * 2.0))


func _use_fuel(v: float) -> void:
	G.fuel = maxf(0.0, G.fuel - v * G.fuel_mult())


func _fuel_check(d: float) -> void:
	var frac := G.fuel / G.max_fuel()
	if frac < 0.2 and not low_fuel_warned:
		low_fuel_warned = true
		G.ui.toast("Fuel low! Head back up to refuel.", Color("ffc93c"))
		Sfx.play("warn")
	if frac > 0.3:
		low_fuel_warned = false
	if G.fuel <= 0.0:
		if int(G.items.get("fuelcan", 0)) > 0:
			use_item("fuelcan")
			return
		no_fuel_t += d
		if no_fuel_t > 2.5:
			no_fuel_t = 0.0
			var fee := roundf(G.money * 0.1)
			G.money -= fee
			_go_home()
			G.fuel = G.max_fuel() * 0.5
			G.ui.popup("Out of fuel!", ["A tow boat dragged you back to HQ.", "Towing fee: %s" % G.money_str(fee), "Tip: Fuel Cans refill you anywhere."], Color("ffc93c"))
	else:
		no_fuel_t = 0.0


# ================================================================ collision
func _collides(p: Vector2) -> bool:
	var xa := int(floor((p.x - HW) / TS))
	var xb := int(floor((p.x + HW) / TS))
	var ya := int(floor((p.y - HW) / TS))
	var yb := int(floor((p.y + HW) / TS))
	if p.y - HW < -6 * TS:
		return true
	for y in range(ya, yb + 1):
		for x in range(xa, xb + 1):
			if world.solid(x, y):
				return true
	return false


func _move(d: float) -> float:
	var impact := 0.0
	blocked_x = 0
	blocked_up = false
	pos.x += vel.x * d
	if _collides(pos):
		if vel.x > 0.0:
			pos.x = floor((pos.x + HW) / TS) * TS - HW - 0.01
			blocked_x = 1
		elif vel.x < 0.0:
			pos.x = (floor((pos.x - HW) / TS) + 1.0) * TS + HW + 0.01
			blocked_x = -1
		vel.x = 0.0
	elif absf(_axis()) > 0.2:
		# pushing against a wall while standing still still counts as "blocked"
		var probe := pos + Vector2(signf(_axis()) * 1.0, 0)
		if _collides(probe):
			blocked_x = int(signf(_axis()))
	pos.y += vel.y * d
	on_ground = false
	if _collides(pos):
		if vel.y > 0.0:
			impact = vel.y
			pos.y = floor((pos.y + HW) / TS) * TS - HW - 0.01
			on_ground = true
		else:
			pos.y = (floor((pos.y - HW) / TS) + 1.0) * TS + HW + 0.01
			blocked_up = true
		vel.y = 0.0
	else:
		on_ground = _collides(pos + Vector2(0, 1.0))
		if _pressed("up") and _collides(pos + Vector2(0, -1.0)):
			blocked_up = true
	return impact


# ================================================================ drilling
func _try_drill(dir: Vector2i) -> void:
	var cx := int(floor(pos.x / TS))
	var cy := int(floor(pos.y / TS))
	var tx := cx + dir.x
	var ty := cy + dir.y
	var v: int = world.get_t(tx, ty)
	if not world.is_solid_t(v):
		return
	var h: int = world.hardness(tx, ty)
	if h >= 99:
		if dir.y == 1 and v == G.PLATFORM:
			return
		_say_once("That's too tough to drill.", Color("aaaaaa"))
		return
	if not G.can_dig(h):
		_say_once("Too hard! Upgrade your Drill (need Lv %d)." % (h - 1), Color("ff8f6a"))
		Sfx.play("error")
		return
	drilling = true
	drill_dir = dir
	drill_tile = Vector2i(tx, ty)
	drill_from = pos
	drill_to = Vector2(tx * TS + 8, ty * TS + TS - HW - 0.01)
	drill_t = 0.0
	drill_dur = G.dig_time(h) * (1.5 if dir.y == -1 else 1.0)
	vel = Vector2.ZERO
	Sfx.drill(true, 1.0 + 0.1 * G.lv("drill"))


var _said := ""
var _said_t := 0.0


func _say_once(s: String, c: Color) -> void:
	if s == _said and t - _said_t < 2.0:
		return
	_said = s
	_said_t = t
	add_float(pos + Vector2(0, -14), s, c)


func _drill_step(d: float) -> void:
	drill_t += d / drill_dur
	var f := clampf(drill_t, 0.0, 1.0)
	pos = drill_from.lerp(drill_to, f * f * (3.0 - 2.0 * f) * 0.85 if f < 1.0 else 1.0)
	thrusting = drill_dir.y == -1
	if randf() < 0.7:
		var tc := Vector2(drill_tile.x * TS + 8, drill_tile.y * TS + 8)
		_part(tc + Vector2(randf_range(-6, 6), randf_range(-6, 6)), Vector2(randf_range(-70, 70), randf_range(-100, 10)), _tile_color(drill_tile), 0.45, 2.0)
	if drill_t >= 1.0:
		drilling = false
		pos = drill_to
		Sfx.drill(false)
		_use_fuel(0.05 * world.hardness(drill_tile.x, drill_tile.y) + 0.03)
		finish_dig(drill_tile.x, drill_tile.y)
		# keep going if the button is still held
		hold_side = 0.06
		hold_up = 0.25


func _tile_color(tp: Vector2i) -> Color:
	var v: int = world.get_t(tp.x, tp.y)
	if G.ORES.has(v) and randf() < 0.5:
		return G.ORES[v].col
	return G.LAYERS[G.layer_of(tp.y)].col


func finish_dig(x: int, y: int, quiet: bool = false) -> void:
	var v: int = world.get_t(x, y)
	world.set_t(x, y, G.AIR)
	G.add_stat("dug")
	var tc := Vector2(x * TS + 8, y * TS + 8)
	if not quiet:
		Sfx.play("dig", randf_range(0.9, 1.1))
	if G.ORES.has(v):
		if G.cargo_count() < G.cargo_cap():
			G.cargo[v] = int(G.cargo.get(v, 0)) + 1
			G.add_stat("ore")
			if randf() < G.bonus("ore_luck") and G.cargo_count() < G.cargo_cap():
				G.cargo[v] = int(G.cargo[v]) + 1
				add_float(tc + Vector2(0, -10), "DOUBLE!", Color("ffe14d"))
			add_float(tc, "+" + G.ORES[v].name, G.ORES[v].col)
			Sfx.play("ore", 1.0 + 0.04 * G.ORE_ORDER.find(v))
			for i in 6:
				_part(tc, Vector2(randf_range(-50, 50), randf_range(-80, -20)), G.ORES[v].col, 0.7, 2.0)
		else:
			add_float(tc, "Cargo full!", Color("ff6b6b"))
			Sfx.play("error")
	match v:
		G.CHEST:
			open_chest(tc, G.layer_of(y))
		G.ARTIFACT:
			var id: int = world.artifacts.get(Vector2i(x, y), -1)
			if id >= 0:
				G.ui.found_artifact(id)
				if id == 11:
					_touch_heart()
		G.HEART:
			_touch_heart()
		G.GAS:
			explode(tc, 1, 0.25)
			add_float(tc, "GAS POCKET!", Color("9be36b"))


func open_chest(at: Vector2, l: int) -> void:
	var scale: float = [12.0, 45.0, 160.0, 550.0, 2000.0, 6000.0, 15000.0, 40000.0][l]
	var cash := roundf(scale * randf_range(20.0, 60.0) * G.share_mult() * (1.0 + G.bonus("loot")))
	G.add_money(cash)
	G.add_stat("chests")
	add_float(at, "Treasure! +" + G.money_str(cash), Color("ffd23f"))
	Sfx.play("chest")
	for i in 14:
		_part(at, Vector2(randf_range(-80, 80), randf_range(-120, -30)), Color("ffd23f"), 0.9, 2.0)
	var r := randf()
	if r < 0.3:
		var it: String = G.ITEM_ORDER[randi() % G.ITEM_ORDER.size()]
		G.items[it] = int(G.items.get(it, 0)) + 1
		add_float(at + Vector2(0, -12), "+1 " + G.ITEMS[it].name, G.ITEMS[it].col)
	elif r < 0.36:
		G.rig_kits += 1
		add_float(at + Vector2(0, -12), "+1 Rig Kit!", Color("4fd86a"))
	elif r < 0.38 and not G.egg_pool().is_empty():
		var pet := G.hatch_egg()
		G.ui.pet_hatched(pet, "There was an egg in the chest... it hatched!")


func _touch_heart() -> void:
	G.heart_touches += 1
	var cash := roundf(2000000.0 * G.share_mult() * G.heart_touches)
	G.add_money(cash)
	G.unlock("heart")
	shake = 1.0
	Sfx.play("fanfare")
	G.ui.popup("THE HEART OF THE WORLD", ["You made it to the very center of the world!", "The heart pulses with warm light...", "Reward: %s" % G.money_str(cash), "Now sell the company in the Boardroom for shares,", "and do it all again - even faster!"], Color("ffb347"))


func explode(at: Vector2, r: int, self_dmg: float) -> void:
	var cx := int(floor(at.x / TS))
	var cy := int(floor(at.y / TS))
	for yy in range(cy - r, cy + r + 1):
		for xx in range(cx - r, cx + r + 1):
			if r >= 2 and absi(xx - cx) == r and absi(yy - cy) == r:
				continue
			var v: int = world.get_t(xx, yy)
			if v == G.AIR or v == G.LAVA or world.hardness(xx, yy) >= 99:
				continue
			if v == G.ARTIFACT or v == G.HEART:
				continue   # artifacts are safe from explosions
			if v == G.GAS and not (xx == cx and yy == cy):
				world.set_t(xx, yy, G.DIRT)
			finish_dig(xx, yy, true)
	Sfx.play("boom")
	shake = 1.0
	for i in 40:
		var c: Color = [Color("ffd23f"), Color("ff8a2a"), Color("ff4d4d"), Color("555555")][randi() % 4]
		_part(at, Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized() * randf_range(40, 220), c, randf_range(0.4, 1.0), randf_range(2, 4))
	if self_dmg > 0.0 and pos.distance_to(at) < (r + 1.5) * TS:
		damage(G.max_hp() * self_dmg, "boom")
	for c in critters:
		if c.p.distance_to(at) < (r + 2) * TS:
			c.hp = 0
	if fight:
		fight.explosion(at, r)


# ================================================================ hazards and damage
func _hazards(d: float) -> void:
	# heat
	var heat := 0.0
	if row > 0:
		heat = float(G.LAYERS[layer].heat)
	heat_level = maxf(0.0, heat - G.heat_resist())
	if heat_level > 0.0 and row > world.seabed[clampi(int(pos.x / TS), 0, G.W - 1)]:
		damage(heat_level * 2.5 * d, "heat", true)
	# lava
	in_lava = false
	var xa := int(floor((pos.x - HW) / TS))
	var xb := int(floor((pos.x + HW) / TS))
	var ya := int(floor((pos.y - HW) / TS))
	var yb := int(floor((pos.y + HW) / TS))
	for y in range(ya, yb + 1):
		for x in range(xa, xb + 1):
			if world.get_t(x, y) == G.LAVA:
				in_lava = true
	if in_lava:
		damage(maxf(4.0, 22.0 - 3.0 * G.heat_resist()) * d, "lava", true)
		if randf() < 0.3:
			_part(pos + Vector2(randf_range(-6, 6), 4), Vector2(randf_range(-20, 20), randf_range(-60, -20)), Color("ff8a2a"), 0.5, 2.0)


var _hurt_snd := 0.0


func damage(v: float, why: String, quiet: bool = false) -> void:
	if v <= 0.0 or G.hp <= 0.0:
		return
	G.hp -= v
	hurt_flash = minf(1.0, hurt_flash + (0.05 if quiet else 0.6))
	if not quiet or t - _hurt_snd > 0.8:
		_hurt_snd = t
		Sfx.play("hurt")
	if G.hp <= 0.0:
		wreck(why)


func wreck(why: String) -> void:
	G.hp = 0.0
	G.add_stat("wrecks")
	G.unlock("oops")
	Sfx.play("boom")
	for i in 50:
		_part(pos, Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized() * randf_range(30, 200), [Color("ffd23f"), Color("ff4d4d"), G.PAINTS[G.paint].a][randi() % 3], 1.2, 3.0)
	var lost := G.cargo_count()
	G.cargo.clear()
	var whys := {"boss": "The boss got you! Upgrade Torpedoes and Hull, then try again.", "fall": "You fell too far.", "heat": "It got way too hot down there.", "lava": "You drove into lava!", "critter": "Critters smashed your pod.", "boom": "Kaboom!"}
	_go_home()
	G.hp = G.max_hp()
	G.fuel = G.max_fuel()
	G.ui.popup("Pod wrecked!", [str(whys.get(why, "Your pod broke down.")), "You lost %d ore from your cargo." % lost, "The rescue team fixed your pod for free.", "Tip: upgrade your Hull and Radiator in the Garage."], Color("ff6b6b"))


func _go_home() -> void:
	drilling = false
	Sfx.drill(false)
	spawn_at_hq()


func teleport(p: Vector2) -> void:
	drilling = false
	Sfx.drill(false)
	pos = p
	vel = Vector2.ZERO
	critters.clear()
	if fight:
		fight.on_teleport()
	snap_cam()
	Sfx.play("warp")


# ================================================================ items and rigs
func use_item(k: String) -> void:
	if int(G.items.get(k, 0)) <= 0:
		add_float(pos + Vector2(0, -14), "No %s! Buy some at the Supply Shop." % G.ITEMS[k].name, Color("ff8f6a"))
		Sfx.play("error")
		return
	match k:
		"dynamite":
			G.items[k] -= 1
			G.unlock("boom")
			explode(pos, 2, 0.0)
		"repair":
			if G.hp >= G.max_hp():
				add_float(pos + Vector2(0, -14), "Hull is already fixed.", Color("aaaaaa"))
				return
			G.items[k] -= 1
			G.hp = minf(G.max_hp(), G.hp + G.max_hp() * 0.5)
			add_float(pos + Vector2(0, -14), "Repaired!", Color("4fd86a"))
			Sfx.play("buy")
		"fuelcan":
			if G.fuel >= G.max_fuel() * 0.98:
				add_float(pos + Vector2(0, -14), "Tank is already full.", Color("aaaaaa"))
				return
			G.items[k] -= 1
			G.fuel = minf(G.max_fuel(), G.fuel + G.max_fuel() * 0.5)
			add_float(pos + Vector2(0, -14), "Refueled!", Color("ffc93c"))
			Sfx.play("buy")
		"beacon":
			G.items[k] -= 1
			_go_home()
			Sfx.play("warp")
			add_float(pos + Vector2(0, -14), "Home sweet home!", Color("3fd0ff"))
		"pulse":
			G.items[k] -= 1
			Sfx.play("pulse")
			shake = 0.4
			for i in 30:
				var a := i / 30.0 * TAU
				_part(pos, Vector2(cos(a), sin(a)) * 220.0, Color("c38bff"), 0.5, 2.5)
			for c in critters:
				if c.p.distance_to(pos) < 9 * TS:
					c.hp = 0
			if fight:
				fight.stun(pos, 9 * TS)


func can_place_rig() -> String:
	var cx := int(floor(pos.x / TS))
	var cy := int(floor(pos.y / TS))
	if G.rig_kits <= 0:
		return "You need a Rig Kit. Buy one at the Supply Shop."
	if G.rigs.size() >= G.max_rigs():
		return "You already have the most rigs (%d)." % G.max_rigs()
	if cy <= world.seabed[clampi(cx, 0, G.W - 1)] + 1 or in_water:
		return "Rigs must be built underground, below the seabed."
	if not on_ground:
		return "Land on solid ground first."
	if world.get_t(cx, cy) != G.AIR:
		return "There's no room here."
	for o in world.outposts:
		if absi(cy - int(o.y)) < 6 and cx >= int(o.x0) - 2 and cx <= int(o.x1) + 2:
			return "Too close to an outpost."
	for r in G.rigs:
		if absi(int(r.x) - cx) < 4 and absi(int(r.y) - cy) < 4:
			return "Too close to another rig."
	return ""


func place_rig() -> void:
	var why := can_place_rig()
	if why != "":
		add_float(pos + Vector2(0, -14), why, Color("ff8f6a"))
		Sfx.play("error")
		return
	var cx := int(floor(pos.x / TS))
	var cy := int(floor(pos.y / TS))
	var l := G.layer_of(cy)
	var ores: int = world.ore_near(cx, cy, 4)
	var b := minf(1.0, ores * 0.08)
	G.rig_kits -= 1
	G.rigs.append({"x": cx, "y": cy, "layer": l, "lvl": 1, "bonus": b, "boost": 0.0})
	G.add_stat("rigs_built")
	Sfx.play("rig")
	shake = 0.3
	var r: Dictionary = G.rigs[G.rigs.size() - 1]
	add_float(pos + Vector2(0, -16), "Rig built! +%s/s" % G.money_str(G.rig_rate(r)).trim_prefix(""), Color("4fd86a"))
	if b > 0.0:
		add_float(pos + Vector2(0, -28), "Ore nearby: +%d%% bonus" % int(b * 100), Color("ffe14d"))
	G.check_achievements()
	G.save_game()


# ================================================================ interaction prompts
func _find_prompt() -> void:
	prompt = ""
	prompt_kind = ""
	prompt_arg = null
	var cx := int(floor(pos.x / TS))
	var cy := int(floor(pos.y / TS))
	if cy == G.SURFACE - 1 and on_ground:
		for b in world.BUILDINGS:
			if cx >= int(b.x) and cx <= int(b.x) + 2:
				prompt = b.name
				prompt_kind = "building"
				prompt_arg = b.id
				return
	for o in world.outposts:
		if cy >= int(o.y) - 4 and cy < int(o.y) and cx >= int(o.x0) and cx <= int(o.x1):
			prompt = o.name
			prompt_kind = "outpost"
			prompt_arg = int(o.i)
			return
	for i in world.miners.size():
		if G.miners_done.has(i):
			continue
		var m: Vector2i = world.miners[i]
		if absi(m.x - cx) <= 1 and absi(m.y - cy) <= 1:
			prompt = "Rescue " + G.MINERS[i][0]
			prompt_kind = "miner"
			prompt_arg = i
			return
	for i in G.rigs.size():
		var r: Dictionary = G.rigs[i]
		if absi(int(r.x) - cx) <= 1 and absi(int(r.y) - cy) <= 1:
			if float(r.get("boost", 0.0)) > G.now():
				prompt = "Rig is boosted (%s left)" % G.time_str(float(r.boost) - G.now())
				prompt_kind = "rig_busy"
			else:
				prompt = "Service rig (2x for 5 min)"
				prompt_kind = "rig"
			prompt_arg = i
			return


func interact() -> void:
	match prompt_kind:
		"building":
			G.ui.open_building(str(prompt_arg))
		"outpost":
			G.ui.open_outpost(int(prompt_arg))
		"miner":
			rescue_miner(int(prompt_arg))
		"rig":
			var r: Dictionary = G.rigs[int(prompt_arg)]
			var bonus_cash := G.rig_rate(r, false) * 60.0
			r.boost = G.now() + 300.0
			G.add_money(bonus_cash)
			add_float(pos + Vector2(0, -16), "Serviced! +%s  (2x speed for 5 min)" % G.money_str(bonus_cash), Color("4fd86a"))
			Sfx.play("rig")
		"rig_busy":
			add_float(pos + Vector2(0, -16), "This rig is running great!", Color("aaaaaa"))


func rescue_miner(i: int) -> void:
	if G.miners_done.has(i):
		return
	G.miners_done.append(i)
	var cash := roundf(G.MINER_REWARD[i] * G.share_mult())
	G.add_money(cash)
	G.add_stat("rescued")
	Sfx.play("fanfare")
	G.ui.popup("%s rescued!" % G.MINERS[i][0], ["\"%s\"" % G.MINERS[i][1], "", "Reward: %s" % G.money_str(cash), "%s joins your crew: all rigs earn +5%%." % G.MINERS[i][0]], Color("6fe3c1"))
	G.check_achievements()


# ================================================================ critters
const CRITTERS := {
	"crab": {"hp": 2, "dmg": 4.0, "spd": 28.0, "fly": false, "col": Color("ff8a5c"), "loot": 15.0},
	"eel": {"hp": 2, "dmg": 3.0, "spd": 35.0, "fly": true, "col": Color("6fe3c1"), "loot": 12.0},
	"bat": {"hp": 3, "dmg": 9.0, "spd": 45.0, "fly": true, "col": Color("b4a7ff"), "loot": 120.0},
	"beetle": {"hp": 5, "dmg": 15.0, "spd": 30.0, "fly": false, "col": Color("c9b48a"), "loot": 500.0},
	"slug": {"hp": 6, "dmg": 26.0, "spd": 20.0, "fly": false, "col": Color("ff6a1a"), "loot": 2500.0},
	"drone": {"hp": 8, "dmg": 40.0, "spd": 50.0, "fly": true, "col": Color("e8c860"), "loot": 8000.0},
	"wisp": {"hp": 10, "dmg": 60.0, "spd": 55.0, "fly": true, "col": Color("d08bff"), "loot": 25000.0},
}
const LAYER_CRITTER := ["crab", "crab", "bat", "beetle", "slug", "drone", "wisp", "wisp"]


func _critters_step(d: float) -> void:
	spawn_t -= d
	if spawn_t <= 0.0:
		spawn_t = 1.5
		if critters.size() < 6 and not (fight and fight.boss_active()):
			_try_spawn()
	for c in critters:
		var info: Dictionary = CRITTERS[c.type]
		c.cd = maxf(0.0, c.cd - d)
		c.t += d
		if info.fly:
			var to: Vector2 = pos - c.p
			if to.length() < 8 * TS and to.length() > 1.0:
				c.v = c.v.lerp(to.normalized() * info.spd, d * 2.0)
			else:
				c.v = c.v.lerp(Vector2(cos(c.t * 0.7 + c.seed), sin(c.t * 1.1 + c.seed)) * info.spd * 0.6, d)
			var np: Vector2 = c.p + c.v * d
			if world.solid(int(floor(np.x / TS)), int(floor(np.y / TS))) or (c.type == "eel" and not world.is_water_px(np)):
				c.v = -c.v
			else:
				c.p = np
		else:
			c.v.y = minf(c.v.y + GRAV * d, 300.0)
			var nx: Vector2 = c.p + Vector2(c.dir * info.spd * d, 0)
			var fx := int(floor((nx.x + c.dir * 5) / TS))
			var fy := int(floor(c.p.y / TS))
			if world.solid(fx, fy) or not world.solid(fx, fy + 1):
				c.dir = -c.dir
			else:
				c.p.x = nx.x
			var ny: Vector2 = c.p + Vector2(0, c.v.y * d)
			if world.solid(int(floor(ny.x / TS)), int(floor((ny.y + 4) / TS))):
				c.v.y = 0.0
				c.p.y = floor((ny.y + 4) / TS) * TS - 4.01
			else:
				c.p = ny
		# hit the pod
		if c.hp > 0 and c.cd <= 0.0 and c.p.distance_to(pos) < 11.0:
			c.cd = 1.0
			damage(float(info.dmg), "critter")
			var push: Vector2 = (pos - c.p).normalized()
			vel += push * 160.0
			c.v = -push * 120.0
			c.hp -= 1 + G.lv("hull") / 2
			Sfx.play("bump")
			for i in 5:
				_part(c.p, Vector2(randf_range(-60, 60), randf_range(-60, 60)), info.col, 0.4, 2.0)
	for c in critters:
		if c.hp <= 0:
			var loot := roundf(float(CRITTERS[c.type].loot) * randf_range(0.8, 1.4) * G.share_mult() * (1.0 + G.bonus("loot")))
			G.add_money(loot)
			G.add_stat("critters")
			add_float(c.p, "+" + G.money_str(loot), Color("ffd23f"))
			for i in 10:
				_part(c.p, Vector2(randf_range(-80, 80), randf_range(-80, 40)), CRITTERS[c.type].col, 0.6, 2.0)
	critters = critters.filter(func(c): return c.hp > 0 and c.p.distance_to(pos) < 40 * TS)


func spawn_critter(kind: String, p: Vector2) -> void:
	var info: Dictionary = CRITTERS[kind]
	critters.append({"type": kind, "p": p, "v": Vector2.ZERO, "hp": int(info.hp), "dir": 1 if randf() < 0.5 else -1, "cd": 0.5, "t": 0.0, "seed": randf() * 10.0})


func _try_spawn() -> void:
	for attempt in 8:
		var a := randf() * TAU
		var dist := randf_range(13.0, 20.0) * TS
		var p := pos + Vector2(cos(a), sin(a)) * dist
		var tx := int(floor(p.x / TS))
		var ty := int(floor(p.y / TS))
		if tx < 1 or tx >= G.W - 1 or ty < 1 or ty >= G.H - 3:
			continue
		if world.get_t(tx, ty) != G.AIR:
			continue
		var kind: String
		if world.is_water(tx, ty):
			if ty < G.SURFACE + 4 or randf() < 0.5:
				continue
			kind = "eel"
		else:
			if ty <= world.seabed[tx] + 3:
				continue
			kind = LAYER_CRITTER[G.layer_of(ty)]
			if not CRITTERS[kind].fly and not world.solid(tx, ty + 1):
				continue
		var info: Dictionary = CRITTERS[kind]
		critters.append({"type": kind, "p": Vector2(tx * TS + 8, ty * TS + 8), "v": Vector2.ZERO, "hp": int(info.hp), "dir": 1 if randf() < 0.5 else -1, "cd": 0.0, "t": 0.0, "seed": randf() * 10.0})
		return


# ================================================================ particles + floating text
func _part(p: Vector2, v: Vector2, c: Color, life: float, size: float) -> void:
	if parts.size() > 400:
		return
	parts.append({"p": p, "v": v, "c": c, "l": life, "m": life, "s": size})


func add_float(p: Vector2, s: String, c: Color) -> void:
	floats.append({"p": p, "s": s, "c": c, "l": 1.6})
	if floats.size() > 12:
		floats.pop_front()


func _update_parts(d: float) -> void:
	for p in parts:
		p.v.y += 260.0 * d
		p.p += p.v * d
		p.l -= d
	parts = parts.filter(func(p): return p.l > 0.0)
	for f in floats:
		f.p.y -= 18.0 * d
		f.l -= d
	floats = floats.filter(func(f): return f.l > 0.0)


# ================================================================ drawing
func _draw() -> void:
	if G.mode != "play":
		return
	for c in critters:
		_draw_critter(c)
	Art.draw_pod(self, pos.round() + Vector2(0, -1), facing, drill_dir if drilling else Vector2i(facing, 0) if not _pressed("down") else Vector2i(0, 1), G.paint, t, thrusting and not drilling, drilling)
	if hurt_flash > 0.05:
		draw_rect(Rect2(pos - Vector2(8, 8), Vector2(16, 16)), Color(1, 0.2, 0.2, hurt_flash * 0.5))
	for p in parts:
		var a: float = clampf(p.l / p.m, 0.0, 1.0)
		var c: Color = p.c
		c.a *= a
		draw_rect(Rect2(p.p - Vector2(p.s, p.s) * 0.5, Vector2(p.s, p.s)), c)


func _draw_critter(c: Dictionary) -> void:
	var info: Dictionary = CRITTERS[c.type]
	var p: Vector2 = c.p.round()
	var col: Color = info.col
	if c.cd > 0.7:
		col = Color.WHITE
	match c.type:
		"crab", "beetle", "slug":
			draw_rect(Rect2(p.x - 5, p.y - 3, 10, 6), col)
			draw_rect(Rect2(p.x - 5, p.y - 3, 10, 2), col.lightened(0.3))
			var leg := sin(c.t * 14.0) * 1.5
			for k in 3:
				draw_line(Vector2(p.x - 4 + k * 4, p.y + 3), Vector2(p.x - 5 + k * 4 + leg, p.y + 5), col.darkened(0.4), 1.0)
			draw_rect(Rect2(p.x + 2 * c.dir, p.y - 5, 2, 2), Color.WHITE)
			if c.type == "crab":
				draw_circle(Vector2(p.x + 7 * c.dir, p.y - 2), 2, col.darkened(0.2))
			if c.type == "slug":
				draw_texture_rect(Art.glow(), Rect2(p - Vector2(12, 12), Vector2(24, 24)), false, Color(1, 0.5, 0.1, 0.4))
		"eel":
			var pts := PackedVector2Array()
			var dir := signf(c.v.x) if absf(c.v.x) > 1 else 1.0
			for k in 6:
				pts.append(p + Vector2(-k * 3.0 * dir, sin(c.t * 8.0 + k) * 2.0))
			draw_polyline(pts, col, 3.0)
			draw_circle(p + Vector2(1 * dir, -1), 1, Color.BLACK)
		"bat", "wisp", "drone":
			var flap := sin(c.t * 18.0) * 4.0
			if c.type == "wisp":
				draw_texture_rect(Art.glow(), Rect2(p - Vector2(14, 14), Vector2(28, 28)), false, Color(0.8, 0.5, 1, 0.6))
				draw_circle(p, 4, col)
				draw_circle(p, 2, Color.WHITE)
			elif c.type == "drone":
				draw_rect(Rect2(p.x - 5, p.y - 4, 10, 8), col)
				draw_rect(Rect2(p.x - 2, p.y - 1, 4, 3), Color("ff3b3b"))
				draw_line(Vector2(p.x - 7, p.y - 6), Vector2(p.x + 7, p.y - 6), Color("dddddd"), 1.0)
			else:
				draw_colored_polygon(PackedVector2Array([p, p + Vector2(-8, -flap), p + Vector2(-4, 2)]), col.darkened(0.2))
				draw_colored_polygon(PackedVector2Array([p, p + Vector2(8, -flap), p + Vector2(4, 2)]), col.darkened(0.2))
				draw_circle(p, 3, col)
				draw_rect(Rect2(p.x - 2, p.y - 1, 1, 1), Color("ff3b3b"))
				draw_rect(Rect2(p.x + 1, p.y - 1, 1, 1), Color("ff3b3b"))
