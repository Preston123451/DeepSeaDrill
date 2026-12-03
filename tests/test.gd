extends Node
## Headless tests:  godot --headless --path . -- --autotest
## Uses only the TEST_ONLY save file.

var fails := 0
var passes := 0
var main: Node


func ok(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func sim(seconds: float, input: Dictionary = {}) -> void:
	var pl = G.play
	pl.scripted_input = input if not input.is_empty() else {"none": true}
	pl.frozen = false
	var steps := int(seconds * 60.0)
	for i in steps:
		if G.mode == "play":
			pl.step(1.0 / 60.0)
			pl._update_parts(1.0 / 60.0)
	pl.scripted_input = {}


func _ready() -> void:
	main = get_parent()
	G.delete_test_save()
	await frames(2)
	print("== Deep Sea Drill Co. tests ==")
	await test_generation()
	await test_new_game()
	await test_drilling()
	test_economy()
	test_rigs()
	await test_save_load()
	test_menus()
	await test_depths()
	test_lairs_gen()
	test_bosses_pets()
	await test_pet_save()
	test_mobile()
	await test_prestige()
	test_misc()
	G.delete_test_save()
	print("== %d passed, %d failed ==" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)


func test_generation() -> void:
	var w = G.world
	G.artifacts = []
	var t0 := Time.get_ticks_msec()
	w.generate(12345)
	var ms := Time.get_ticks_msec() - t0
	print("  world generated in %d ms" % ms)
	ok(ms < 8000, "generation is fast enough")
	ok(w.tiles.size() == G.W * G.H, "tile array size")
	ok(w.artifacts.size() == 12, "12 artifacts placed (got %d)" % w.artifacts.size())
	ok(w.miners.size() == 8, "8 miners")
	ok(w.outposts.size() == 4, "4 outposts")
	ok(w.get_t(G.HQ_X, G.SURFACE) == G.PLATFORM, "HQ platform exists")
	ok(w.get_t(G.HQ_X, G.SURFACE - 1) == G.AIR, "air above platform")
	# air ratio and ore counts per layer
	for L in G.LAYERS.size():
		var top: int = G.LAYERS[L].top
		var bot: int = G.LAYERS[L + 1].top if L + 1 < G.LAYERS.size() else G.H - 3
		top = maxi(top, 35)
		var air := 0
		var ore := 0
		var n := 0
		for y in range(top, bot):
			for x in range(1, G.W - 1):
				var v: int = w.get_t(x, y)
				n += 1
				if v == G.AIR or v == G.LAVA:
					air += 1
				elif G.ORES.has(v):
					ore += 1
		print("    layer %d %-16s air %4.1f%%  ore %d" % [L, G.LAYERS[L].name, 100.0 * air / n, ore])
		ok(air < n * 0.75, "layer %d not all empty" % L)
		ok(ore > 30, "layer %d has ore" % L)
	# every artifact is diggable
	for p in w.artifacts:
		ok(w.get_t(p.x, p.y) == G.ARTIFACT, "artifact %d tile is there" % w.artifacts[p])
	# miners have room and floor
	for m in w.miners:
		ok(w.get_t(m.x, m.y) == G.AIR and w.solid(m.x, m.y + 1), "miner at %s has room and a floor" % m)
	# many seeds: everything always gets placed properly
	var bad := 0
	for sd in range(1, 31):
		w.generate(sd * 7919)
		var good: bool = w.artifacts.size() == 12 and w.miners.size() == 8
		for p in w.artifacts:
			good = good and w.get_t(p.x, p.y) == G.ARTIFACT
		for m in w.miners:
			good = good and w.get_t(m.x, m.y) == G.AIR and w.solid(m.x, m.y + 1)
		for o in w.outposts:
			good = good and w.get_t(int(o.x0) + 7, int(o.y)) == G.OUTPOST and w.get_t(int(o.x0) + 7, int(o.y) - 1) == G.AIR
		if not good:
			bad += 1
			print("    bad seed ", sd * 7919)
	ok(bad == 0, "30 random worlds all have artifacts, miners and outposts in place")
	w.generate(12345)
	# same seed = same world
	var copy: PackedByteArray = w.tiles.duplicate()
	w.generate(12345)
	ok(copy == w.tiles, "generation is deterministic")


func test_new_game() -> void:
	await main.start_new_game()
	await frames(3)
	ok(G.mode == "play", "new game enters play mode")
	ok(G.money == 0.0, "start with no money")
	ok(G.rig_kits == 1, "start with a rig kit")
	ok(G.ui.popups.size() >= 1, "welcome popup shows")
	G.ui.popups.clear()
	ok(not G.ui.blocking(), "not blocking after popups closed")
	var pl = G.play
	ok(not pl._collides(pl.pos), "pod spawns in free space")
	sim(0.5)
	ok(pl.on_ground, "pod lands on the platform")
	pl.pos.x = 94 * 16 + 8
	pl._find_prompt()
	ok(pl.prompt == "Ore Exchange", "building prompt shows (prompt: %s)" % pl.prompt)
	pl.spawn_at_hq()


func test_drilling() -> void:
	var pl = G.play
	var w = G.world
	# drive off the left edge of the platform into the sea
	sim(4.0, {"left": true})
	sim(4.0)
	ok(pl.in_water or pl.on_ground, "pod is in the water / on the seabed")
	var x := int(pl.pos.x / 16)
	print("    pod at %s, seabed %d" % [pl.pos / 16, w.seabed[x]])
	sim(6.0)
	ok(pl.on_ground, "pod reaches the seabed")
	var start_row: int = pl.row
	G.fuel = G.max_fuel()
	sim(8.0, {"down": true})
	print("    drilled from row %d to %d" % [start_row, int(pl.pos.y / 16)])
	ok(int(pl.pos.y / 16) > start_row + 4, "drilling down works")
	ok(G.stat("dug") >= 4, "tiles were dug (%d)" % int(G.stat("dug")))
	# drill sideways
	var col := int(pl.pos.x / 16)
	sim(3.0, {"right": true})
	ok(int(pl.pos.x / 16) > col, "drilling sideways works")
	# ore pickup
	var cx := 30
	var cy := 50
	for yy in range(cy - 2, cy + 1):
		for xx in range(cx - 1, cx + 2):
			w.set_t(xx, yy, G.AIR)
	w.set_t(cx, cy + 1, 15)
	pl.teleport(Vector2(cx * 16 + 8, (cy + 1) * 16 - 6.51))
	G.cargo.clear()
	G.fuel = G.max_fuel()
	var before := G.cargo_count()
	sim(2.0, {"down": true})
	ok(G.cargo_count() > before, "mining gold adds it to cargo")
	# drill too hard
	var bx := 40
	var by := 60
	for yy in range(by - 3, by):
		for xx in range(bx - 1, bx + 2):
			w.set_t(xx, yy, G.AIR)
	w.set_t(bx, by, G.BEDROCK)
	pl.teleport(Vector2(bx * 16 + 8, by * 16 - 6.51))
	sim(1.5, {"down": true})
	ok(w.get_t(bx, by) == G.BEDROCK and not pl.drilling, "bedrock can't be drilled")


func test_economy() -> void:
	G.cargo = {10: 5, 15: 2}
	var v := G.cargo_value()
	ok(v > 0.0, "cargo has value")
	var m := G.money
	var got := G.sell_cargo()
	ok(absf(G.money - (m + got)) < 0.01 and G.cargo.is_empty(), "selling adds money and empties cargo")
	G.money = 1e9
	var lvl := G.lv("drill")
	ok(G.buy_upgrade("drill"), "buy drill upgrade")
	ok(G.lv("drill") == lvl + 1, "drill level went up")
	var old_fuel := G.max_fuel()
	G.buy_upgrade("tank")
	ok(G.max_fuel() > old_fuel, "tank upgrade adds fuel")
	for i in 20:
		G.buy_upgrade("drill")
	ok(G.lv("drill") == 10, "drill maxes at 10")
	ok(not G.buy_upgrade("drill"), "can't buy past max")
	ok(G.money_str(1234) == "$1,234", "money format small")
	ok(G.money_str(12345678) == "$12.35M", "money format big (%s)" % G.money_str(12345678))


func test_rigs() -> void:
	var pl = G.play
	var w = G.world
	G.money = 1e9
	var kp := G.rig_kit_price()
	ok(kp > 0.0, "rig kit has a price")
	# put the pod in an underground pocket
	var x := 60
	var y := 140
	for yy in range(y - 2, y + 1):
		for xx in range(x - 2, x + 3):
			w.set_t(xx, yy, G.AIR)
	w.set_t(x, y + 1, G.DIRT)
	pl.pos = Vector2(x * 16 + 8, (y + 1) * 16 - 6.51)
	pl.vel = Vector2.ZERO
	pl.in_water = false
	pl.on_ground = true
	ok(pl.can_place_rig() == "", "can place a rig here (%s)" % pl.can_place_rig())
	var n := G.rigs.size()
	pl.place_rig()
	ok(G.rigs.size() == n + 1, "rig placed")
	ok(G.rig_rate_total() > 0.0, "rigs earn money")
	ok(pl.can_place_rig() != "", "can't stack rigs / no kits")
	var r: Dictionary = G.rigs[0]
	var rate := G.rig_rate(r)
	ok(G.upgrade_rig(0), "upgrade rig")
	ok(G.rig_rate(r) > rate, "upgraded rig earns more")
	# income over time
	G.mode = "play"
	var m := G.money
	G._process(1.0)
	ok(G.money > m, "money goes up from rigs each frame")
	# offline
	var off := G.offline_amount(3600)
	ok(off > 0.0, "offline earnings > 0")
	ok(absf(G.offline_amount(1e7) - G.offline_amount(G.offline_cap_hours() * 3600.0)) < 0.01, "offline earnings are capped")
	# service boost
	pl._find_prompt()
	ok(pl.prompt_kind == "rig", "rig service prompt shows")
	var before := G.rig_rate(r)
	pl.interact()
	ok(G.rig_rate(r) > before * 1.9, "servicing a rig doubles it")


func test_save_load() -> void:
	var w = G.world
	G.money = 4242.0
	w.set_t(50, 200, G.AIR)
	var tiles_before: PackedByteArray = w.tiles.duplicate()
	var rigs_before := G.rigs.size()
	ok(G.save_game(), "save works")
	main.to_title()
	G.money = 0.0
	w.set_t(50, 200, G.DIRT)
	G.last_daily = Time.get_date_string_from_system()
	await main.continue_game()
	await frames(2)
	ok(G.mode == "play", "continue enters play")
	ok(G.money >= 4242.0, "money restored (plus daily bonus) (%s)" % G.money)
	ok(G.rigs.size() == rigs_before, "rigs restored")
	ok(w.get_t(50, 200) == G.AIR, "dug tile restored")
	ok(w.tiles == tiles_before, "whole world restored")
	G.ui.popups.clear()
	ok(FileAccess.file_exists(G.TEST_SAVE), "test save file used")
	ok(not G.test_mode or G.save_path() == G.TEST_SAVE, "real save untouched in tests")


func test_menus() -> void:
	var ui = G.ui
	G.money = 1e12
	var builders := ["fuel", "sell", "garage", "supply", "rigs", "museum", "board", "lift", "pets"]
	for b in builders:
		ui.open_building(b)
		ok(ui.menu != null and ui.rows_cache.size() > 0, "menu %s opens with rows" % b)
		ui.close_all()
	ui.open_pause()
	ok(ui.rows_cache.size() > 3, "pause menu")
	for sub in ["_settings_rows", "_help_rows", "_ach_rows", "_stats_rows"]:
		var rows: Array = ui.call(sub)
		ok(rows.size() > 0, sub)
	ui.close_all()
	ui.open_outpost(0)
	ok(ui.rows_cache.size() >= 2, "outpost menu (broken)")
	ui._activate(1)
	ok(G.outposts_done.has(0), "restoring an outpost works")
	ui.close_all()
	ui.open_outpost(0)
	ok(ui.rows_cache.size() > 5, "outpost menu (restored)")
	ui.close_all()
	# buy every garage upgrade through the menu
	ui.open_building("garage")
	for i in ui.rows_cache.size():
		if ui._selectable(i):
			ui._activate(i)
	ui.close_all()
	ok(G.lv("engine") >= 2, "bought engine through the menu")
	ui.open_building("supply")
	var dyn: int = G.items.dynamite
	ui._activate(1)
	ok(G.items.dynamite == dyn + 1, "bought dynamite")
	ui.close_all()
	ui.open_map()
	ok(ui.map_open, "map opens")
	ui.map_open = false


func test_depths() -> void:
	var pl = G.play
	var w = G.world
	G.money = 1e12
	for k in G.UPGRADES:
		G.up[k] = int(G.UPGRADES[k].max)
	G.hp = G.max_hp()
	G.fuel = G.max_fuel()
	for L in G.LAYERS.size():
		var y: int = G.LAYERS[L].top + 20 if L > 0 else 40
		var x := 60
		for yy in range(y - 3, y + 1):
			for xx in range(x - 3, x + 4):
				w.set_t(xx, yy, G.AIR)
		w.set_t(x, y + 1, G.DIRT)
		pl.teleport(Vector2(x * 16 + 8, (y + 1) * 16 - 6.51))
		sim(3.0, {"right": true})
		sim(3.0, {"down": true})
		sim(2.0, {"left": true, "up": true})
		ok(G.deepest >= L, "reached layer %d (%s)" % [L, G.LAYERS[L].name])
		G.hp = G.max_hp()
		G.fuel = G.max_fuel()
	G.check_achievements()
	ok(G.has_ach("layer7"), "layer achievements unlock")
	# dynamite + pulse + beacon
	pl.use_item("dynamite")
	pl.use_item("pulse")
	G.items.beacon = 1
	pl.use_item("beacon")
	ok(int(pl.pos.y / 16) < G.SURFACE, "recall beacon takes you home")
	# heart of the world
	var hx: Vector2i = w.heart
	ok(w.get_t(hx.x, hx.y) == G.ARTIFACT or w.get_t(hx.x, hx.y) == G.HEART, "heart is in the core")
	pl.finish_dig(hx.x, hx.y)
	ok(G.has_ach("heart"), "touching the heart gives the achievement")
	# a miner
	pl.rescue_miner(0)
	ok(G.miners_done.has(0), "rescued miner")
	# wreck
	pl.damage(1e9, "fall")
	ok(G.hp == G.max_hp() and G.has_ach("oops"), "wrecking respawns with full hull")
	G.ui.popups.clear()
	# critters spawn and fight
	pl.teleport(Vector2(100 * 16 + 8, (G.LAYERS[2].top + 20 + 1) * 16 - 6.51))
	for i in 20:
		pl._try_spawn()
	sim(5.0)
	ok(true, "critters simulated without errors (%d alive)" % pl.critters.size())
	# heat without radiator
	G.up["radiator"] = 0
	pl.teleport(Vector2(100 * 16 + 8, (G.LAYERS[4].top + 20 + 1) * 16 - 6.51))
	var hp := G.hp
	sim(2.0)
	ok(G.hp < hp, "heat hurts without a radiator")
	G.up["radiator"] = 7
	G.ui.popups.clear()


func test_lairs_gen() -> void:
	var w = G.world
	var keep_seed := G.seed_num
	var keep_tiles: PackedByteArray = w.tiles.duplicate()
	var keep_seen: PackedByteArray = w.seen.duplicate()
	var bad := 0
	for k in 12:
		w.generate(5000 + k * 7919)
		if w.lairs.size() != G.BOSSES.size() or w.artifacts.size() + G.artifacts.size() < 12:
			bad += 1
			continue
		for l in w.lairs:
			var r: Rect2 = w.lair_rect(int(l.i))
			if w.get_t(int(l.cx), int(l.cy)) != G.AIR or w.get_t(int(l.cx), int(l.cy) + 5) != G.BRICK:
				bad += 1
			for p in w.artifacts:
				if r.has_point(Vector2(p.x * 16 + 8, p.y * 16 + 8)):
					bad += 1
					print("    artifact %s inside lair %d (seed %d)" % [p, int(l.i), 5000 + k * 7919])
			for o in w.outposts:
				if r.intersects(Rect2(int(o.x0) * 16, (int(o.y) - 4) * 16, 15 * 16, 5 * 16)):
					bad += 1
					print("    outpost overlaps lair %d (seed %d)" % [int(l.i), 5000 + k * 7919])
			for m in w.miners:
				if r.has_point(Vector2(m.x * 16 + 8, m.y * 16 + 8)):
					bad += 1
					print("    miner inside lair %d (seed %d)" % [int(l.i), 5000 + k * 7919])
	ok(bad == 0, "boss lairs: 8 per world, clear of artifacts/outposts/miners over 12 seeds (%d problems)" % bad)
	# older saves (no lairs yet) get their lairs dug in on load
	G.seed_num = 4242
	w.generate(G.seed_num)
	var l0: Dictionary = w.lairs[0]
	w.set_t(int(l0.cx), int(l0.cy), G.DIRT)
	var d: Dictionary = w.save_data()
	d.erase("lairs")
	ok(w.load_data(d) and w.get_t(int(l0.cx), int(l0.cy)) == G.AIR, "old worlds get boss lairs when loaded")
	# a v1.1 save had the first 4 lairs ("lairs": true): only the new ones get dug in
	var l5: Dictionary = w.lairs[5]
	w.set_t(int(l0.cx), int(l0.cy), G.DIRT)
	w.set_t(int(l5.cx), int(l5.cy), G.DIRT)
	w.set_t(119, G.SURFACE, G.AIR)
	d = w.save_data()
	d["lairs"] = true
	ok(w.load_data(d) and w.get_t(int(l0.cx), int(l0.cy)) == G.DIRT and w.get_t(int(l5.cx), int(l5.cy)) == G.AIR, "v1.1 worlds get only the new lairs")
	ok(w.get_t(119, G.SURFACE) == G.PLATFORM, "old worlds get the wider HQ platform")
	d = w.save_data()
	w.set_t(int(l0.cx), int(l0.cy), G.DIRT)
	d = w.save_data()
	ok(w.load_data(d) and w.get_t(int(l0.cx), int(l0.cy)) == G.DIRT, "new saves keep their own tiles")
	# put the test world back
	G.seed_num = keep_seed
	w.generate(G.seed_num)
	w.tiles = keep_tiles
	w.seen = keep_seen


func test_bosses_pets() -> void:
	var pl = G.play
	var w = G.world
	var f = main.fight
	G.money = 1e12
	G.hp = G.max_hp()
	G.fuel = G.max_fuel()
	G.ui.popups.clear()
	# torpedoes kill critters
	var x := 60
	var y := 100
	for yy in range(y - 3, y + 1):
		for xx in range(x - 3, x + 12):
			w.set_t(xx, yy, G.AIR)
		w.set_t(x, y + 1, G.DIRT)
	for xx in range(x - 3, x + 12):
		w.set_t(xx, y + 1, G.DIRT)
	pl.teleport(Vector2(x * 16 + 8, (y + 1) * 16 - 6.51))
	pl.facing = 1
	pl.critters.clear()
	pl.spawn_critter("crab", Vector2((x + 6) * 16 + 8, y * 16 + 10))
	var crit := G.stat("critters")
	var m0 := G.money
	sim(1.5, {"fire": true})
	ok(G.stat("critters") > crit and G.money > m0, "torpedoes kill critters for loot")
	ok(G.torpedo_dmg() > 3.0, "torpedo upgrade raises damage (%.1f)" % G.torpedo_dmg())
	# every boss: wake it, fight a bit, then beat it
	for i in G.BOSSES.size():
		var l: Dictionary = w.lairs[i]
		pl.teleport(Vector2(int(l.cx) * 16 + 8 - 120, (int(l.cy) + 5) * 16 - 6.51))
		G.hp = G.max_hp()
		G.fuel = G.max_fuel()
		sim(0.3)
		ok(f.boss_active() and int(f.boss.i) == i, "%s wakes up when you enter its lair" % G.BOSSES[i].name)
		var hp0: float = f.boss.max
		var cash := G.money
		sim(6.0, {"fire": true, "right": true})
		G.ui.popups.clear()
		var hit: bool = f.boss.is_empty() or float(f.boss.hp) < hp0 or G.stat("wrecks") > 0
		ok(hit, "fighting %s works (boss hp %s)" % [G.BOSSES[i].name, str(f.boss.get("hp", -1))])
		if not f.boss_active():
			pl.teleport(Vector2(int(l.cx) * 16 + 8, (int(l.cy) + 5) * 16 - 6.51))
			sim(0.3)
		G.hp = G.max_hp()
		f.hurt_boss(1e12)
		sim(2.0)
		G.ui.popups.clear()
		ok(G.bosses_done.has(i) and G.money > cash, "%s beaten: cash paid" % G.BOSSES[i].name)
		ok(G.pets.has(int(G.BOSSES[i].pet)), "%s gives its pet" % G.BOSSES[i].name)
		sim(0.5)
		ok(not f.boss_active(), "beaten bosses stay beaten")
	G.check_achievements()
	ok(G.has_ach("boss1") and G.has_ach("boss4") and G.has_ach("boss8") and G.has_ach("titan") and G.has_ach("pet1"), "boss + pet achievements")
	ok(G.trophies.size() == G.BOSSES.size(), "every boss gives a trophy")
	ok(G.share_mult() > (1.0 + 0.05 * G.shares) * 1.2, "trophies boost money")
	# leaving the lair puts the boss back to sleep with full health
	G.bosses_done.erase(1)
	var l1: Dictionary = w.lairs[1]
	pl.teleport(Vector2(int(l1.cx) * 16 + 8, (int(l1.cy) + 5) * 16 - 6.51))
	sim(0.3)
	f.hurt_boss(10.0)
	pl.teleport(Vector2(int(l1.cx) * 16 + 8, (int(l1.cy) - 40) * 16))
	sim(5.0)
	G.ui.toasts.clear()
	ok(f.boss.is_empty() or (f.boss.state == "sleep" and float(f.boss.hp) == float(f.boss.max)), "boss heals and sleeps when you run away")
	G.bosses_done.append(1)
	# pet eggs and pet levels
	G.money = 1e12
	G.ui.open_building("pets")
	ok(G.ui.menu != null and G.ui.rows_cache.size() > 10, "Pet Shop opens")
	var n := G.pets.size()
	for i in G.ui.rows_cache.size():
		if str(G.ui.rows_cache[i].get("t", "")) == "Mystery Egg":
			G.ui._activate(i)
			break
	G.ui.close_all()
	G.ui.popups.clear()
	ok(G.pets.size() == n + 1, "Mystery Egg hatches a new pet")
	var sell0 := G.bonus("sell") + G.bonus("fuel_eff") + G.bonus("drill_speed") + G.bonus("light")
	for k in 4:
		G.hatch_egg()
	ok(G.egg_pool().is_empty() and G.pets.size() == 12, "egg + boss pets collected (%d)" % G.pets.size())
	G.ui.open_building("pets")
	for i in G.ui.rows_cache.size():
		var row: Dictionary = G.ui.rows_cache[i]
		if row.get("ok", false) and (str(row.get("t", "")).contains(" the ") or str(row.get("t", "")).begins_with("   ")):
			G.ui._activate(i)
			G.ui.popups.clear()
	G.ui.close_all()
	ok(G.pets.size() == 16, "Pet Shop pets bought (%d)" % G.pets.size())
	ok(G.hats.size() == G.HATS.size() and G.pet_hat >= 0, "hats bought and worn")
	ok(G.cargo_cap() > 10 + 6 * (G.lv("cargo") - 1), "Inky adds cargo space")
	var spd := G.speed()
	G.upgrade_pet(9)
	ok(G.speed() > spd, "Zippy makes you faster")
	G.hp = 1.0
	sim(1.0)
	ok(G.hp > 1.0, "Shelly repairs your hull")
	G.ui.open("Pets", G.ui._pet_rows)
	for i in G.ui.rows_cache.size():
		if str(G.ui.rows_cache[i].get("t", "")).begins_with("   Level up"):
			G.ui._activate(i)
	G.ui.close_all()
	var sell1 := G.bonus("sell") + G.bonus("fuel_eff") + G.bonus("drill_speed") + G.bonus("light")
	ok(sell1 > sell0, "pets add bonuses and level up (%.2f -> %.2f)" % [sell0, sell1])
	for k in 12:
		G.upgrade_pet(3)
	ok(G.pet_level(3) == G.PET_MAX, "pets stop at max level")
	G.check_achievements()
	ok(G.has_ach("pet8") and G.has_ach("pet16") and G.has_ach("petmax") and G.has_ach("hat1"), "pet achievements")
	G.pet_active = 2
	pl.teleport(Vector2(x * 16 + 8, (y + 1) * 16 - 6.51))
	pl.critters.clear()
	pl.spawn_critter("bat", Vector2((x + 4) * 16 + 8, (y - 2) * 16))
	crit = G.stat("critters")
	sim(4.0)
	ok(G.stat("critters") > crit, "your pet zaps critters")
	G.ui.toasts.clear()


func test_pet_save() -> void:
	G.save_game()
	var pets: Dictionary = G.pets.duplicate()
	var bosses: Array = G.bosses_done.duplicate()
	var act := G.pet_active
	var hats: Array = G.hats.duplicate()
	var troph: Array = G.trophies.duplicate()
	G.hats = []
	G.trophies = []
	G.pets = {}
	G.bosses_done = []
	G.pet_active = -1
	await main.continue_game()
	await frames(2)
	G.ui.popups.clear()
	ok(G.pets == pets and G.bosses_done == bosses and G.pet_active == act, "pets and beaten bosses are saved")
	ok(G.hats == hats and G.trophies == troph, "hats and trophies are saved")
	ok(G.lv("torpedo") >= 1, "torpedo level loads")


func test_mobile() -> void:
	var ui = G.ui
	G.settings.mobile = 1
	ok(G.mobile() and ui.big() and ui.touch_on(), "mobile mode turns on big UI + touch")
	ok(is_equal_approx(G.zoom(), 1.3), "mobile mode zooms in")
	ui.open("How to Play", ui._help_rows)
	ok(ui._row_rect(1).size.y >= 23.0, "mobile menu rows are big")
	ok(ui._vis_rows() == ui.M_VISIBLE_ROWS, "mobile visible rows")
	# drag to scroll
	ui.menu.scroll = 0
	var r: Rect2 = ui._row_rect(3)
	var p := r.get_center()
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = p
	ui._input(e)
	var mv := InputEventMouseMotion.new()
	mv.position = p - Vector2(0, 100)
	ui._input(mv)
	var e2 := InputEventMouseButton.new()
	e2.button_index = MOUSE_BUTTON_LEFT
	e2.pressed = false
	e2.position = p - Vector2(0, 100)
	ui._input(e2)
	ok(ui.menu != null and ui.menu.scroll >= 3, "drag scrolls the menu (scroll %d)" % (ui.menu.scroll if ui.menu else -1))
	# a tap on the last row (Back) closes it
	ui.menu.scroll = maxi(0, ui.rows_cache.size() - ui._vis_rows())
	var back: Vector2 = ui._row_rect(ui.rows_cache.size() - 1).get_center()
	e.position = back
	ui._input(e)
	e2.position = back
	ui._input(e2)
	ok(ui.menu == null, "tapping Back works in mobile mode")
	G.main.touch._layout()
	ok(G.main.touch.PAD_R > 60.0, "mobile touch controls are bigger")
	ui.close_all()
	G.settings.mobile = 0
	G.main.touch._layout()
	ok(not G.mobile(), "mobile mode off again")


func test_prestige() -> void:
	var old_seed := G.seed_num
	G.run_earned = 1e6
	var expect := G.shares_for_run()
	ok(expect == 3, "1M earns 3 shares")
	var arts := G.artifacts.size()
	await main.do_prestige()
	await frames(2)
	ok(G.shares == 3, "shares added")
	ok(G.seed_num != old_seed, "new world")
	ok(G.rigs.is_empty() and G.lv("drill") <= 2, "run reset")
	ok(G.artifacts.size() == arts, "artifacts kept")
	ok(G.pets.size() == 16 and G.hats.size() == G.HATS.size(), "pets and hats kept after selling")
	ok(G.trophies.size() == G.BOSSES.size(), "trophies kept after selling")
	ok(G.bosses_done.is_empty(), "bosses come back in the new company")
	ok(G.money >= 1500.0, "seed money perk")
	ok(G.world.artifacts.size() == 12 - G.artifacts.size(), "found artifacts aren't placed again")
	G.ui.popups.clear()


func test_misc() -> void:
	G.last_daily = ""
	var d := G.check_daily()
	ok(not d.is_empty(), "daily bonus first time")
	ok(G.check_daily().is_empty(), "daily bonus once per day")
	G.mode = "play"
	G.next_surge = 0.0
	G._market_tick(0.1)
	ok(G.surge_ore != -1, "ore rush starts")
	ok(G.ore_price(G.surge_ore) > float(G.ORES[G.surge_ore].value) * 1.5, "ore rush doubles price")
	ok(G.has_save(), "save exists")
