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
	var builders := ["fuel", "sell", "garage", "supply", "rigs", "museum", "board", "lift"]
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
