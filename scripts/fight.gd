extends Node2D
## Torpedoes, boss fights (and the bosses' shots), and the pet that follows your pod around.

const TS := 16

var world: Node2D
var play: Node2D
var torps: Array = []      # {p, v, l}
var shots: Array = []      # {p, v, l, dmg, col, r, g}
var zaps: Array = []       # {a, b, l, c}
var fire_cd := 0.0
var boss := {}             # the boss near you (empty = none)
var t := 0.0
var pet_p := Vector2()
var pet_cd := 0.0
var pet_face := 1


func _process(delta: float) -> void:
	t += delta
	if G.mode != "play":
		return
	var d := minf(delta, 1.0 / 30.0)
	for z in zaps:
		z.l -= d
	zaps = zaps.filter(func(z): return z.l > 0.0)
	queue_redraw()


func on_teleport() -> void:
	torps.clear()
	shots.clear()
	pet_p = play.pos


func boss_active() -> bool:
	return not boss.is_empty() and boss.state != "sleep"


## Called every game step by play.gd (so tests and pausing work the same way).
func step(d: float) -> void:
	fire_cd -= d
	if play._pressed("fire") and fire_cd <= 0.0 and not play.drilling:
		fire()
	_torps_step(d)
	_boss_step(d)
	_shots_step(d)
	_pet_step(d)


# ================================================================ torpedoes
func fire() -> void:
	var dir := Vector2(play.facing, 0)
	if play._pressed("down") and not play.on_ground:
		dir = Vector2(0, 1)
	torps.append({"p": play.pos + dir * 8.0, "v": dir * 330.0 + Vector2(play.vel.x * 0.3, 0), "l": 1.1})
	fire_cd = 0.3 / (1.0 + G.bonus("fire_rate"))
	play._use_fuel(0.08)
	play.vel -= dir * 18.0
	Sfx.play("shoot", randf_range(0.95, 1.1))


func _torps_step(d: float) -> void:
	var dmg := G.torpedo_dmg()
	for tp in torps:
		tp.p += tp.v * d
		tp.l -= d
		if randf() < 0.7:
			play._part(tp.p - tp.v.normalized() * 4.0, Vector2(randf_range(-10, 10), randf_range(-20, 0)), Color(0.85, 0.95, 1, 0.7), 0.35, 1.5)
		var hit := false
		for c in play.critters:
			if c.hp > 0 and c.p.distance_to(tp.p) < 10.0:
				c.hp -= dmg
				hit = true
				break
		if not hit and boss_active() and _boss_hit(tp.p, 4.0):
			hurt_boss(dmg)
			hit = true
		if not hit and world.solid(int(floor(tp.p.x / TS)), int(floor(tp.p.y / TS))):
			hit = true
		if hit:
			tp.l = 0.0
			for i in 6:
				play._part(tp.p, Vector2(randf_range(-70, 70), randf_range(-70, 30)), [Color("ffd23f"), Color("ff8a2a"), Color.WHITE][i % 3], 0.35, 2.0)
	torps = torps.filter(func(tp): return tp.l > 0.0)


## Dynamite and gas explosions hurt bosses too.
func explosion(at: Vector2, r: int) -> void:
	if boss_active() and _boss_hit(at, (r + 1.5) * TS):
		hurt_boss(G.torpedo_dmg() * 10.0)


## Sonic Pulse stuns a nearby boss.
func stun(at: Vector2, radius: float) -> void:
	if boss_active() and _boss_hit(at, radius):
		boss.stun = 2.5
		play.add_float(boss.p + Vector2(0, -24), "STUNNED!", Color("c38bff"))


# ================================================================ bosses
func _lair(i: int) -> Dictionary:
	return world.lairs[i] if i < world.lairs.size() else {}


func _home(i: int) -> Vector2:
	var l := _lair(i)
	var c := Vector2(int(l.cx) * TS + 8, int(l.cy) * TS + 8)
	if G.BOSSES[i].kind == "crab":
		return Vector2(c.x, (int(l.cy) + 5) * TS - 12)
	return c


func _bounds(i: int) -> Rect2:
	var l := _lair(i)
	return Rect2((int(l.cx) - 11) * TS, (int(l.cy) - 5) * TS, 23 * TS, 10 * TS - 4)


func _spawn_boss(i: int) -> void:
	var b: Dictionary = G.BOSSES[i]
	var hp: float = float(b.hp)
	boss = {"i": i, "p": _home(i), "v": Vector2.ZERO, "hp": hp, "max": hp, "state": "sleep", "st": 0.0, "cd": 2.0,
		"hurt": 0.0, "stun": 0.0, "face": -1, "ccd": 0.0, "away": 0.0, "segs": [], "trail": [], "atk": "", "n": 0, "hide": false}
	Sfx.prebuild("boss")
	if SNAKES.has(b.kind):
		var n: int = {"wyrm": 9, "levi": 12, "dragon": 10}[b.kind]
		for k in n:
			boss.segs.append(boss.p + Vector2(k * 8, 0))


func _boss_step(d: float) -> void:
	if world.lairs.is_empty():
		return
	# find a lair near you with a living boss
	if boss.is_empty():
		for l in world.lairs:
			var i: int = l.i
			if G.bosses_done.has(i):
				continue
			if play.pos.distance_to(Vector2(int(l.cx) * TS, int(l.cy) * TS)) < 30 * TS:
				_spawn_boss(i)
				break
		if boss.is_empty():
			return
	var i: int = boss.i
	var info: Dictionary = G.BOSSES[i]
	var home := _home(i)
	var far: bool = play.pos.distance_to(home) > 36 * TS
	if boss.state == "sleep":
		if far:
			boss = {}
			return
		if world.lair_rect(i).has_point(play.pos):
			boss.state = "idle"
			boss.cd = 1.2
			G.ui.banner(info.name, "BOSS FIGHT!  Fire torpedoes with " + ("FIRE" if G.ui.touch_on() else "F"))
			Sfx.play("roar")
			play.shake = 0.8
		return
	if boss.state == "dead":
		boss.st += d
		if randf() < 0.4:
			play._part(boss.p + Vector2(randf_range(-20, 20), randf_range(-16, 16)), Vector2(randf_range(-120, 120), randf_range(-120, 40)), [Color("ffd23f"), Color("ff8a2a"), info.col][randi() % 3], 0.7, 3.0)
		if boss.st > 1.6:
			_defeated(i)
		return
	# leaving the lair for a while makes the boss heal up and go back to sleep
	if not world.lair_rect(i).grow(4 * TS).has_point(play.pos):
		boss.away += d
		if boss.away > 4.0:
			G.ui.toast("%s healed up and went back to sleep..." % info.name, Color("aaaaaa"))
			_spawn_boss(i)
			shots.clear()
			if far:
				boss = {}
			return
	else:
		boss.away = 0.0
	boss.hurt = maxf(0.0, boss.hurt - d * 4.0)
	boss.ccd = maxf(0.0, boss.ccd - d)
	if boss.stun > 0.0:
		boss.stun -= d
		boss.v = boss.v.lerp(Vector2.ZERO, d * 4.0)
		_contact()
		return
	var rage := 1.35 if boss.hp < boss.max * 0.5 else 1.0
	if info.kind == "titan" and boss.hp < boss.max * 0.25:
		rage = 1.65
	boss.st += d
	match info.kind:
		"crab":
			_crab(d, rage)
		_:
			_mover(d, rage, info.kind)
	var bb := _bounds(i)
	boss.p.x = clampf(boss.p.x, bb.position.x, bb.end.x)
	boss.p.y = clampf(boss.p.y, bb.position.y, bb.end.y)
	if not boss.segs.is_empty():
		_follow_segs()
	_contact()


func _attack_ready(d: float, rage: float) -> bool:
	if boss.state != "idle":
		return false
	boss.cd -= d * rage
	return boss.cd <= 0.0


func _go(state: String, atk: String = "") -> void:
	boss.state = state
	boss.st = 0.0
	if atk != "":
		boss.atk = atk


func _to_player() -> Vector2:
	return (play.pos - boss.p).normalized()


func _crab(d: float, rage: float) -> void:
	var floor_y := _home(boss.i).y
	match boss.state:
		"idle":
			boss.face = 1 if play.pos.x > boss.p.x else -1
			boss.v.x = move_toward(boss.v.x, boss.face * 45.0 * rage, 200.0 * d)
			if _attack_ready(d, rage):
				_go("tele", ["charge", "shoot", "jump"][randi() % 3])
		"tele":
			boss.v.x = 0.0
			if boss.st > 0.6:
				match boss.atk:
					"charge":
						boss.v.x = boss.face * 250.0 * rage
						_go("act")
					"shoot":
						_spread(5 if rage > 1.0 else 3, 0.35, 150.0, 1.0)
						_end_attack(1.6)
					"jump":
						boss.v.y = -330.0
						boss.v.x = boss.face * 80.0
						_go("act")
		"act":
			if boss.atk == "charge":
				if boss.st > 0.9 or _at_wall():
					play.shake = 0.4
					_end_attack(1.4)
	# gravity
	boss.v.y += 700.0 * d
	boss.p += boss.v * d
	if boss.p.y >= floor_y:
		boss.p.y = floor_y
		if boss.v.y > 200.0 and boss.atk == "jump" and boss.state == "act":
			play.shake = 0.6
			Sfx.play("boom", 1.4)
			for s in [-1.0, 1.0]:
				_shot(boss.p + Vector2(s * 12.0, 6.0), Vector2(s * 170.0, 0), 0.8, 4.0, 0.0)
			if rage > 1.0:
				_spread(4, 0.6, 140.0, 0.8)
			_end_attack(1.4)
		boss.v.y = 0.0


const POOLS := {
	"golem": ["slam", "shoot", "summon", "slam"],
	"kraken": ["ink", "charge", "summon", "ink"],
	"guardian": ["teleport", "ring", "summon", "shoot", "teleport"],
	"titan": ["slam", "rain", "ring", "fire", "summon", "charge"],
	"wyrm": ["fire", "charge", "rain"],
	"levi": ["ring", "charge", "fire", "summon"],
	"dragon": ["fire", "charge", "rain", "ring"],
}
const MINIONS := {"golem": "bat", "kraken": "crab", "guardian": "drone", "titan": "wisp", "levi": "wisp", "wyrm": "slug", "dragon": "beetle"}
const SNAKES := ["wyrm", "levi", "dragon"]


## Floating bosses (golem, kraken, guardian, titan) and snake bosses (wyrm, leviathan, dragon).
func _mover(d: float, rage: float, kind: String) -> void:
	var snake: bool = SNAKES.has(kind)
	match boss.state:
		"idle":
			if snake:
				var ang: float = t * (0.9 if kind == "levi" else 1.2)
				var want: Vector2 = play.pos + Vector2(cos(ang) * 90.0, sin(ang * 1.3) * 50.0 - 20.0)
				boss.v = boss.v.lerp((want - boss.p).limit_length((70.0 if kind == "levi" else 90.0) * rage), d * 2.0)
				boss.face = 1 if boss.v.x > 0 else -1
			else:
				var hover := {"golem": 56.0, "kraken": 40.0, "guardian": 70.0, "titan": 60.0}
				var spd := {"golem": 60.0, "kraken": 55.0, "guardian": 45.0, "titan": 50.0}
				var want := Vector2(play.pos.x + sin(t * 0.8) * 40.0, play.pos.y - float(hover.get(kind, 56.0)))
				boss.v = boss.v.lerp((want - boss.p).limit_length(float(spd.get(kind, 60.0)) * rage), d * 2.0)
				boss.face = 1 if play.pos.x > boss.p.x else -1
			boss.p += boss.v * d
			if _attack_ready(d, rage):
				var pool: Array = POOLS[kind]
				_go("tele", pool[randi() % pool.size()])
		"tele":
			boss.v = boss.v.lerp(Vector2.ZERO, d * 6.0)
			boss.p += boss.v * d
			if boss.st > (0.6 if snake else 0.55):
				_launch(rage, kind)
		"act":
			_act(d, rage, kind)


func _launch(rage: float, kind: String) -> void:
	var angry := rage > 1.0
	match boss.atk:
		"slam":
			boss.v = Vector2(0, 420.0)
			_go("act")
		"shoot":
			_spread(5 if angry else 3, 0.25, 170.0, 1.0)
			_end_attack(1.5)
		"ink":
			_spread(7 if angry else 5, 0.3, 135.0, 1.0, Color("3a1a4a"))
			_end_attack(1.5)
		"fire":
			_spread(7 if angry else 5, 0.22, 165.0, 1.0)
			_end_attack(1.4)
		"ring":
			_ring(16 if angry else 12, 130.0, 1.0)
			_end_attack(1.6)
		"summon":
			var m: String = MINIONS.get(kind, "bat")
			for k in (3 if angry else 2):
				play.spawn_critter(m, boss.p + Vector2(-30 + k * 30, 0))
			_end_attack(2.2)
		"charge":
			boss.v = _to_player() * 300.0 * rage
			_go("act")
		"rain":
			boss.n = 0
			_go("act")
		"teleport":
			boss.hide = true
			Sfx.play("warp", 0.8)
			_go("act")


func _act(d: float, rage: float, kind: String) -> void:
	var bb := _bounds(boss.i)
	match boss.atk:
		"slam":
			boss.p += boss.v * d
			if boss.p.y >= bb.end.y - 10.0:
				play.shake = 0.8
				Sfx.play("boom", 1.2)
				_ring(12 if rage > 1.0 else 8, 140.0, 1.0)
				_end_attack(1.5)
		"charge":
			boss.p += boss.v * d
			if boss.st > 0.75:
				_end_attack(1.2)
		"rain":
			boss.v = boss.v.lerp(Vector2.ZERO, d * 4.0)
			if boss.st > 0.15 * boss.n:
				boss.n += 1
				_shot(Vector2(randf_range(bb.position.x, bb.end.x), bb.position.y + 4.0), Vector2(randf_range(-20, 20), 150.0), 1.0, 5.0, 0.0)
			if boss.n >= (10 if rage > 1.0 else 7):
				_end_attack(1.5)
		"teleport":
			if boss.st > 0.6:
				var side := -1.0 if randf() < 0.5 else 1.0
				boss.p = play.pos + Vector2(side * 90.0, -50.0)
				boss.v = Vector2.ZERO
				boss.hide = false
				_ring(10 if rage > 1.0 else 7, 120.0, 1.0)
				_end_attack(1.3)


func _end_attack(cd: float) -> void:
	_go("idle")
	boss.cd = cd + randf() * 0.8


func _at_wall() -> bool:
	var bb := _bounds(boss.i)
	return boss.p.x <= bb.position.x + 1.0 or boss.p.x >= bb.end.x - 1.0


func _follow_segs() -> void:
	var prev: Vector2 = boss.p
	var gap := 11.0 if G.BOSSES[boss.i].kind == "levi" else 9.0
	for k in boss.segs.size():
		var s: Vector2 = boss.segs[k]
		var to := s - prev
		if to.length() > gap:
			s = prev + to.normalized() * gap
		boss.segs[k] = s
		prev = s


func _boss_hit(p: Vector2, extra: float) -> bool:
	if boss.get("hide", false):
		return false
	var r: float = G.BOSSES[boss.i].r
	if p.distance_to(boss.p) < r + extra:
		return true
	for k in boss.segs.size():
		if p.distance_to(boss.segs[k]) < r * (0.8 - 0.03 * k) + extra:
			return true
	return false


func _contact() -> void:
	if boss.ccd > 0.0 or not _boss_hit(play.pos, 5.0):
		return
	boss.ccd = 1.0
	play.damage(float(G.BOSSES[boss.i].dmg), "boss")
	var push: Vector2 = (play.pos - boss.p).normalized()
	play.vel += push * 220.0
	play.shake = minf(1.0, play.shake + 0.4)


func hurt_boss(v: float) -> void:
	if not boss_active() or boss.state == "dead" or boss.get("hide", false):
		return
	boss.hp -= v
	boss.hurt = 1.0
	play.add_float(boss.p + Vector2(randf_range(-10, 10), -20), "-" + _num(v), Color("ffe14d"))
	if boss.hp <= 0.0:
		boss.hp = 0.0
		_go("dead")
		shots.clear()
		Sfx.play("boom", 0.7)
		play.shake = 1.0


func _num(v: float) -> String:
	if v >= 1000.0:
		return G.money_str(v).trim_prefix("$")
	return str(int(ceil(v)))


func _defeated(i: int) -> void:
	var info: Dictionary = G.BOSSES[i]
	var at: Vector2 = boss.p
	boss = {}
	G.bosses_done.append(i)
	G.add_stat("bosses")
	var new_trophy := not G.trophies.has(i)
	if new_trophy:
		G.trophies.append(i)
	var cash := roundf(float(info.cash) * G.share_mult())
	G.add_money(cash)
	play.explode(at, 1, 0.0)
	for k in 30:
		play._part(at, Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized() * randf_range(60, 240), Color("ffd23f"), 1.2, 3.0)
	Sfx.play("fanfare")
	var pet: int = info.pet
	var pet_name: String = G.PETS[pet].name
	var lines := ["%s is beaten!" % info.name, "Reward: %s" % G.money_str(cash)]
	if G.give_pet(pet):
		lines.append_array(["", "A baby %s hatched from the lair!" % pet_name, "%s is your pet now: %s" % [pet_name, G.pet_bonus_str(pet, 1)], "Upgrade pets from the pause menu (Pets)."])
	elif G.pet_level(pet) < G.PET_MAX:
		G.pets[pet] = G.pet_level(pet) + 1
		lines.append("%s got stronger: now Lv %d!" % [pet_name, G.pet_level(pet)])
	if new_trophy:
		lines.append("New trophy in the Museum: +%d%% money forever!" % int(G.TROPHY_BONUS * 100))
	if i == 7:
		lines.append("You beat the FINAL BOSS. You are a legend of the deep!")
	lines.append("It'll be back if you sell the company.")
	G.ui.popup("BOSS DEFEATED!", lines, Color("ffb347"))
	G.check_achievements()
	G.save_game()


func _shot(p: Vector2, v: Vector2, life: float, r: float, g: float, col = null) -> void:
	var info: Dictionary = G.BOSSES[boss.i]
	shots.append({"p": p, "v": v, "l": life * 3.0, "dmg": float(info.dmg) * 0.6, "col": col if col != null else info.col.lightened(0.3), "r": r, "g": g})


func _spread(n: int, step_a: float, speed: float, life: float, col = null) -> void:
	var base := _to_player().angle()
	for k in n:
		var a := base + (k - (n - 1) / 2.0) * step_a
		_shot(boss.p, Vector2(cos(a), sin(a)) * speed, life, 4.0, 0.0, col)
	Sfx.play("shoot", 0.6)


func _ring(n: int, speed: float, life: float) -> void:
	for k in n:
		var a := k / float(n) * TAU + t
		_shot(boss.p, Vector2(cos(a), sin(a)) * speed, life, 4.0, 0.0)
	Sfx.play("pulse", 0.7)


func _shots_step(d: float) -> void:
	for s in shots:
		s.v.y += float(s.g) * d
		s.p += s.v * d
		s.l -= d
		if s.p.distance_to(play.pos) < float(s.r) + 6.0:
			s.l = 0.0
			play.damage(float(s.dmg), "boss")
			play.vel += s.v.normalized() * 90.0
		elif world.solid(int(floor(s.p.x / TS)), int(floor(s.p.y / TS))):
			s.l = 0.0
	shots = shots.filter(func(s): return s.l > 0.0)


# ================================================================ pet
func _pet_step(d: float) -> void:
	if G.pet_active < 0:
		return
	var target: Vector2 = play.pos + Vector2(-18.0 * play.facing, -16.0 + sin(t * 3.0) * 3.0)
	if pet_p.distance_to(target) > 300.0:
		pet_p = target
	var old := pet_p
	pet_p = pet_p.lerp(target, minf(1.0, d * 5.0))
	if absf(pet_p.x - old.x) > 0.2:
		pet_face = 1 if pet_p.x > old.x else -1
	pet_cd -= d
	if pet_cd > 0.0:
		return
	var lvl := G.pet_level(G.pet_active)
	var col: Color = G.PETS[G.pet_active].col
	# zap the boss, or the nearest critter
	if boss_active() and boss.state != "dead" and pet_p.distance_to(boss.p) < 10 * TS:
		hurt_boss(G.torpedo_dmg() * (0.4 + 0.06 * lvl))
		_zap(boss.p, col)
		pet_cd = 1.6
		return
	var best = null
	var bd := 7.0 * TS
	for c in play.critters:
		if c.hp > 0 and c.p.distance_to(pet_p) < bd:
			bd = c.p.distance_to(pet_p)
			best = c
	if best != null:
		best.hp -= maxf(1.0, G.torpedo_dmg() * 0.5)
		_zap(best.p, col)
		pet_cd = maxf(0.8, 2.2 - 0.12 * lvl)
	else:
		pet_cd = 0.3


func _zap(to: Vector2, col: Color) -> void:
	zaps.append({"a": pet_p, "b": to, "l": 0.25, "c": col})
	Sfx.play("zap", randf_range(0.9, 1.2))


# ================================================================ drawing
func _draw() -> void:
	if G.mode != "play":
		return
	if not boss.is_empty():
		_draw_boss()
	_draw_lair_signs()
	for s in shots:
		var c: Color = s.col
		draw_texture_rect(Art.glow(), Rect2(s.p - Vector2(9, 9), Vector2(18, 18)), false, Color(c.r, c.g, c.b, 0.5))
		draw_circle(s.p, float(s.r), c)
		draw_circle(s.p, float(s.r) * 0.5, Color.WHITE)
	for tp in torps:
		var dir: Vector2 = tp.v.normalized()
		draw_line(tp.p - dir * 5.0, tp.p + dir * 3.0, Color("c8d6e5"), 3.0)
		draw_circle(tp.p + dir * 3.0, 1.5, Color("ff4d4d"))
		draw_texture_rect(Art.glow(), Rect2(tp.p - Vector2(6, 6), Vector2(12, 12)), false, Color(1, 0.8, 0.4, 0.5))
	if G.pet_active >= 0:
		var pd: Dictionary = G.PETS[G.pet_active]
		Art.draw_pet(self, pd.kind, pet_p.round(), pd.col, t, pet_face)
	for z in zaps:
		var c: Color = z.c
		c.a = clampf(z.l * 4.0, 0.0, 1.0)
		var a: Vector2 = z.a
		var b: Vector2 = z.b
		var pts := PackedVector2Array([a])
		for k in range(1, 5):
			pts.append(a.lerp(b, k / 5.0) + Vector2(randf_range(-4, 4), randf_range(-4, 4)))
		pts.append(b)
		draw_polyline(pts, c, 2.0)
		draw_polyline(pts, Color(1, 1, 1, c.a), 1.0)


func _draw_lair_signs() -> void:
	var cam: Vector2 = play.cam
	for l in world.lairs:
		var i: int = l.i
		if G.bosses_done.has(i):
			continue
		for side in [-1, 1]:
			var p := Vector2((int(l.cx) + side * 12) * TS + 8, int(l.cy) * TS + 6)
			if absf(p.x - (cam.x + 320)) > 400 or absf(p.y - (cam.y + 180)) > 240:
				continue
			_skull(p, 1.0)


func _skull(p: Vector2, s: float) -> void:
	draw_circle(p, 5.0 * s, Color("e8e2d0"))
	draw_rect(Rect2(p + Vector2(-3, 2) * s, Vector2(6, 4) * s), Color("e8e2d0"))
	draw_circle(p + Vector2(-2, 0) * s, 1.4 * s, Color("1a1410"))
	draw_circle(p + Vector2(2, 0) * s, 1.4 * s, Color("1a1410"))
	draw_line(p + Vector2(-1, 4.5) * s, p + Vector2(-1, 6) * s, Color("1a1410"), 1.0)
	draw_line(p + Vector2(1, 4.5) * s, p + Vector2(1, 6) * s, Color("1a1410"), 1.0)


func _draw_boss() -> void:
	var info: Dictionary = G.BOSSES[boss.i]
	var p: Vector2 = boss.p.round()
	var col: Color = info.col
	if boss.hurt > 0.5:
		col = Color.WHITE
	elif boss.state == "tele" and fmod(t, 0.2) < 0.1:
		col = col.lightened(0.5)
	elif boss.state == "dead":
		col = col.lerp(Color.BLACK, clampf(boss.st / 1.6, 0.0, 0.8))
	var f := float(boss.face)
	var dark := col.darkened(0.4)
	if boss.get("hide", false):
		for k in 6:
			var a := t * 6.0 + k * TAU / 6.0
			draw_circle(p + Vector2(cos(a), sin(a)) * (10.0 + boss.st * 30.0), 2.0, Color(info.col.r, info.col.g, info.col.b, 0.6))
		return
	if boss.state != "sleep":
		draw_texture_rect(Art.glow(), Rect2(p - Vector2(40, 40), Vector2(80, 80)), false, Color(info.col.r, info.col.g, info.col.b, 0.25))
	match info.kind:
		"crab":
			var leg := sin(t * 12.0) * 2.0 if absf(boss.v.x) > 5.0 else 0.0
			for k in 4:
				for s in [-1.0, 1.0]:
					var x0: float = p.x + s * (6 + k * 4)
					draw_line(Vector2(x0, p.y + 4), Vector2(x0 + s * 6 + leg * s, p.y + 12), dark, 2.0)
			draw_rect(Rect2(p.x - 18, p.y - 8, 36, 14), col)
			draw_rect(Rect2(p.x - 18, p.y - 8, 36, 4), col.lightened(0.3))
			draw_rect(Rect2(p.x - 14, p.y + 6, 28, 2), dark)
			# claws
			for s in [-1.0, 1.0]:
				var open := 3.0 + (sin(t * 6.0) * 2.0 if boss.state == "tele" else 0.0)
				var c := Vector2(p.x + s * 24, p.y - 6)
				draw_line(Vector2(p.x + s * 16, p.y - 2), c, dark, 3.0)
				draw_circle(c, 6.0, col)
				draw_colored_polygon(PackedVector2Array([c + Vector2(s * 3, -1), c + Vector2(s * 10, -open - 3), c + Vector2(s * 9, -1)]), col.darkened(0.15))
			# eyes on stalks + crown
			for s in [-1.0, 1.0]:
				draw_line(Vector2(p.x + s * 5, p.y - 8), Vector2(p.x + s * 6, p.y - 14), dark, 2.0)
				draw_circle(Vector2(p.x + s * 6, p.y - 15), 3.0, Color.WHITE)
				draw_circle(Vector2(p.x + s * 6 + f, p.y - 15), 1.5, Color.BLACK)
			draw_colored_polygon(PackedVector2Array([Vector2(p.x - 7, p.y - 19), Vector2(p.x - 7, p.y - 25), Vector2(p.x - 3.5, p.y - 21), Vector2(p.x, p.y - 27), Vector2(p.x + 3.5, p.y - 21), Vector2(p.x + 7, p.y - 25), Vector2(p.x + 7, p.y - 19)]), Color("ffd23f"))
		"kraken":
			var q := p + Vector2(0, sin(t * 2.0) * 3.0)
			for k in 6:
				var x0 := -12.0 + k * 4.8
				var pts := PackedVector2Array()
				for j in 6:
					pts.append(q + Vector2(x0 + sin(t * 4.0 + k + j * 0.8) * (2.0 + j), 6.0 + j * 4.0))
				draw_polyline(pts, dark if k % 2 == 0 else col.darkened(0.2), 3.0)
			draw_circle(q, 14.0, col)
			draw_colored_polygon(PackedVector2Array([q + Vector2(-14, -2), q + Vector2(0, -30), q + Vector2(14, -2)]), col)
			draw_circle(q + Vector2(0, -6), 9.0, col.lightened(0.2))
			for k in 5:
				draw_circle(q + Vector2(-8 + k * 4, -18 + absi(k - 2) * 3), 1.5, col.lightened(0.5))
			for sd in [-1.0, 1.0]:
				draw_circle(q + Vector2(sd * 6, 0), 4.0, Color.WHITE)
				draw_circle(q + Vector2(sd * 6 + f, 1), 2.0, Color.BLACK)
		"guardian":
			var q := p + Vector2(0, sin(t * 1.5) * 3.0)
			draw_texture_rect(Art.glow(), Rect2(q - Vector2(30, 30), Vector2(60, 60)), false, Color(1, 0.85, 0.4, 0.3))
			# headdress
			draw_colored_polygon(PackedVector2Array([q + Vector2(-18, -6), q + Vector2(-12, -24), q + Vector2(12, -24), q + Vector2(18, -6), q + Vector2(14, 16), q + Vector2(-14, 16)]), Color("2f6f73"))
			for k in 4:
				draw_line(q + Vector2(-16 + k * 2, -2 + k * 5), q + Vector2(16 - k * 2, -2 + k * 5), col, 2.0)
			draw_rect(Rect2(q.x - 10, q.y - 20, 20, 26), col)
			draw_rect(Rect2(q.x - 10, q.y - 20, 20, 4), col.lightened(0.3))
			var glow_c := Color("3fd0ff") if boss.state != "sleep" else Color("335566")
			draw_rect(Rect2(q.x - 7, q.y - 12, 5, 3), glow_c)
			draw_rect(Rect2(q.x + 2, q.y - 12, 5, 3), glow_c)
			draw_rect(Rect2(q.x - 2, q.y - 4, 4, 9), Color("2f6f73"))
			draw_circle(q + Vector2(0, -24), 3.0, Color("ff4d4d"))
			for sd in [-1.0, 1.0]:
				var hand := q + Vector2(sd * 26, 4 + sin(t * 3.0 + sd) * 4.0)
				draw_rect(Rect2(hand.x - 5, hand.y - 5, 10, 10), col.darkened(0.2))
				draw_circle(hand, 2.5, Color("3fd0ff"))
		"golem", "titan":
			var big := 1.0 if info.kind == "golem" else 1.45
			var bob := sin(t * 2.0) * 2.0
			var q := p + Vector2(0, bob)
			if info.kind == "titan":
				draw_set_transform(q, 0.0, Vector2(big, big))
				q = Vector2.ZERO
			for s in [-1.0, 1.0]:
				var hand := q + Vector2(s * 24, 6 + sin(t * 3.0 + s) * 3.0)
				draw_colored_polygon(PackedVector2Array([hand + Vector2(-5, -5), hand + Vector2(5, -5), hand + Vector2(6, 4), hand + Vector2(-6, 4)]), dark)
			draw_colored_polygon(PackedVector2Array([q + Vector2(0, -20), q + Vector2(16, -8), q + Vector2(14, 14), q + Vector2(-14, 14), q + Vector2(-16, -8)]), col)
			draw_colored_polygon(PackedVector2Array([q + Vector2(0, -20), q + Vector2(16, -8), q + Vector2(0, -2), q + Vector2(-16, -8)]), col.lightened(0.35))
			for k in 3:
				draw_colored_polygon(PackedVector2Array([q + Vector2(-10 + k * 10, -18), q + Vector2(-7 + k * 10, -30 - (k % 2) * 6), q + Vector2(-4 + k * 10, -18)]), col.lightened(0.5))
			var eye_c := Color("ff4d4d") if boss.state != "sleep" else Color("335566")
			draw_rect(Rect2(q.x - 8, q.y - 4, 5, 3), eye_c)
			draw_rect(Rect2(q.x + 3, q.y - 4, 5, 3), eye_c)
			draw_line(q + Vector2(-6, 6), q + Vector2(6, 6), Color("123047"), 2.0)
			if info.kind == "titan":
				draw_circle(q + Vector2(0, 4), 4.0 + sin(t * 6.0), Color("fff7c2"))
				for k in 4:
					var a := t + k * TAU / 4.0
					draw_line(q + Vector2(cos(a), sin(a)) * 6.0, q + Vector2(cos(a), sin(a)) * 13.0, Color(1, 0.8, 0.3, 0.8), 1.5)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		"wyrm", "levi", "dragon":
			var levi: bool = info.kind == "levi"
			var bones: bool = info.kind == "dragon"
			var r: float = info.r
			for k in range(boss.segs.size() - 1, -1, -1):
				var s: Vector2 = boss.segs[k]
				var rr := r * (0.85 - 0.04 * k)
				draw_circle(s, rr, dark if k % 2 == 0 else col.darkened(0.25))
				if bones:
					draw_line(s + Vector2(0, -rr - 3), s + Vector2(0, rr + 3), col.lightened(0.2), 2.0)
					draw_circle(s, rr * 0.45, Color("2a2420"))
				elif levi:
					draw_circle(s + Vector2(0, rr * 0.4), rr * 0.5, col.lightened(0.3))
				elif k % 2 == 0:
					draw_colored_polygon(PackedVector2Array([s + Vector2(-3, -rr + 1), s + Vector2(0, -rr - 5), s + Vector2(3, -rr + 1)]), Color("ffd23f"))
			draw_circle(p, r, col)
			var dir: Vector2 = boss.v.normalized() if boss.v.length() > 5.0 else Vector2(f, 0)
			var side := Vector2(-dir.y, dir.x)
			draw_circle(p + dir * r * 0.6, r * 0.65, col.lightened(0.15))
			for s in [-1.0, 1.0]:
				var e: Vector2 = p + dir * r * 0.5 + side * s * r * 0.45
				draw_circle(e, 3.0, Color("ffe14d") if not levi else Color("fff7c2"))
				draw_circle(e + dir, 1.4, Color.BLACK)
			if levi:
				for s in [-1.0, 1.0]:
					draw_line(p - dir * 4.0 + side * s * r, p - dir * 14.0 + side * s * (r + 8.0), col.lightened(0.4), 2.0)
			else:
				for s in [-1.0, 1.0]:
					draw_line(p - dir * 2.0 + side * s * r * 0.7, p - dir * 12.0 + side * s * (r + 6.0), Color("ffd23f"), 2.0)
			if boss.state == "tele":
				draw_circle(p + dir * (r + 3.0), 4.0 + sin(t * 30.0) * 1.5, Color("ffd23f"))
	if boss.state == "sleep":
		for k in 3:
			var z := fmod(t * 0.8 + k * 0.33, 1.0)
			Art.text(self, p + Vector2(12 + z * 14, -24 - z * 22), "z" if k % 2 == 0 else "Z", int(7 + z * 6), Color(1, 1, 1, 1.0 - z), 1)
	if boss.stun > 0.0:
		for k in 3:
			var a := t * 5.0 + k * TAU / 3.0
			draw_circle(p + Vector2(cos(a) * 14.0, -26 + sin(a) * 4.0), 2.0, Color("ffe14d"))
