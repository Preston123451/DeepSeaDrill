extends Node2D
## Builds the scene, and runs the big flows: title, new game, continue, selling the company, quitting.

var view: Node2D
var world: Node2D
var play: Node2D
var fight: Node2D
var dark: Node2D
var ui: Node2D
var touch: Node2D
var updater: Node2D
var busy := ""
var loaded_world := {}
var loaded_pod: Array = []


func _ready() -> void:
	G.main = self
	get_tree().auto_accept_quit = false
	view = Node2D.new()
	add_child(view)
	world = Node2D.new()
	world.set_script(load("res://scripts/world.gd"))
	view.add_child(world)
	play = Node2D.new()
	play.set_script(load("res://scripts/play.gd"))
	view.add_child(play)
	fight = Node2D.new()
	fight.set_script(load("res://scripts/fight.gd"))
	view.add_child(fight)
	fight.world = world
	fight.play = play
	play.fight = fight
	dark = Node2D.new()
	dark.set_script(load("res://scripts/dark.gd"))
	view.add_child(dark)
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	ui = Node2D.new()
	ui.set_script(load("res://scripts/ui.gd"))
	layer.add_child(ui)
	touch = Node2D.new()
	touch.set_script(load("res://scripts/touch.gd"))
	layer.add_child(touch)
	updater = Node2D.new()
	updater.set_script(load("res://scripts/updater.gd"))
	layer.add_child(updater)
	G.world = world
	G.play = play
	G.ui = ui
	play.setup(world)
	dark.world = world
	dark.play = play
	_set_world_visible(false)
	G.load_settings()
	if G.test_mode:
		var t := Node.new()
		t.set_script(load("res://tests/test.gd"))
		add_child(t)
		return
	var tour := _tour_arg()
	if tour >= 0:
		G.test_mode = true   # never touch the real save
		_tour(tour)
		return
	to_title()
	if updater.just_updated != "":
		ui.toast(updater.just_updated, Color("8ef04a"))
	_title_update_check()


func _title_update_check() -> void:
	await get_tree().process_frame
	await updater.run_title_flow()


func _set_world_visible(v: bool) -> void:
	world.visible = v
	play.visible = v
	dark.visible = v
	fight.visible = v


func _process(_d: float) -> void:
	if G.mode == "play":
		var d: int = play.row
		var song := "surface"
		if d > 330 and d < 510:
			song = "hot"
		elif d >= 510:
			song = "void"
		elif d > 60:
			song = "deep"
		if fight.boss_active():
			song = "boss"
		Sfx.want(song)


# ================================================================ flows
func to_title() -> void:
	if G.mode == "play":
		G.save_game()
	G.mode = "title"
	Sfx.drill(false)
	_set_world_visible(false)
	if G.has_save() and not G.loaded:
		# peek at the save so the title can show shares/paint
		var d := G.read_save()
		G.shares = int(d.get("shares", 0))
		G.paint = int(d.get("paint", 0))
		G.lifetime = float(d.get("lifetime", 0.0))
		G.pet_active = int(d.get("pet_active", -1))
		G.pet_hat = int(d.get("pet_hat", -1))
	ui.show_title()
	Sfx.want("surface")


func _wait_frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func start_new_game() -> void:
	busy = "Building a whole new world..."
	await _wait_frames(2)
	G.new_game()
	world.generate(G.seed_num)
	busy = ""
	_begin()
	play.spawn_at_hq()
	G.save_game()
	ui.popup("Welcome to Deep Sea Drill Co.!", [
		"You just bought a tiny drilling company in the middle of the ocean.",
		"Dive down, drill into the seabed and dig up ore.",
		"Sell it at the Ore Exchange, upgrade in the Garage.",
		"Build RIGS with R (you have 1 Rig Kit): they earn money forever,",
		"even when the game is closed!",
		"Arrows/WASD to move, Up to fly, push into rock to drill.",
	], Color("ffe14d"))


func continue_game() -> void:
	busy = "Loading your company..."
	await _wait_frames(2)
	var away := G.load_game()
	if away < 0.0:
		busy = ""
		ui.toast("Couldn't read the save file.", Color("ff6b6b"))
		return
	var ok: bool = world.load_data(loaded_world)
	busy = ""
	_begin()
	if loaded_pod.size() == 2 and ok:
		play.pos = Vector2(float(loaded_pod[0]), float(loaded_pod[1]))
		play.vel = Vector2.ZERO
		play.snap_cam()
		if play._collides(play.pos):
			play.spawn_at_hq()
	else:
		play.spawn_at_hq()
	if not ok:
		ui.toast("The world map couldn't be loaded, so it was rebuilt.", Color("ffc93c"))
	# offline earnings
	if away > 30.0:
		var amt := G.offline_amount(away)
		if amt > 0.0:
			G.add_money(amt)
			G.add_stat("offline_total", amt)
			var capped := away > G.offline_cap_hours() * 3600.0
			ui.popup("Welcome back!", [
				"You were away for %s." % G.time_str(away),
				"Your %d rigs earned:" % G.rigs.size(),
				G.money_str(amt),
				("(Rigs stop after %dh - get Overtime in the Rig Office!)" % int(G.offline_cap_hours())) if capped else "(at %d%% speed while you're away)" % int(G.offline_eff() * 100),
			], Color("8ef04a"))
		if away >= 8 * 3600:
			G.unlock("away8")
	_daily()


func _daily() -> void:
	var d := G.check_daily()
	if d.is_empty():
		return
	var gifts := []
	for k in d.gifts:
		var nm: String = G.ITEMS[k].name if G.ITEMS.has(k) else str(k).capitalize()
		gifts.append("%d %s" % [int(d.gifts[k]), nm])
	ui.popup("Daily bonus - day %d!" % int(d.day), [
		"Cash: %s" % G.money_str(d.cash),
		"Gifts: " + ", ".join(gifts),
		"Come back tomorrow for a bigger bonus (max at day 7).",
	], Color("ffd23f"))
	G.check_achievements()
	G.save_game()


func _begin() -> void:
	ui.close_all()
	G.mode = "play"
	_set_world_visible(true)
	G.check_achievements()


func do_prestige() -> void:
	ui.close_all()
	busy = "Selling the company..."
	G.mode = "title"
	_set_world_visible(false)
	await _wait_frames(2)
	var n := G.prestige()
	world.generate(G.seed_num)
	busy = ""
	_begin()
	play.spawn_at_hq()
	G.check_achievements()
	G.save_game()
	Sfx.play("fanfare")
	ui.popup("Company sold!", [
		"You got %d shares! You now own %d." % [n, G.shares],
		"Every share gives +5%% money from everything (+%d%% now)." % (G.shares * 5),
		"Here's a brand-new ocean with a brand-new world under it.",
		"Check the Boardroom for perks you've unlocked.",
	], Color("ffe14d"))


func quit_game() -> void:
	if G.mode == "play":
		G.save_game()
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if G.mode == "play" and not G.test_mode:
			G.save_game()


# ================================================================ screenshot tour (for checking the art; never used in normal play)
func _tour_arg() -> int:
	if OS.has_feature("web"):
		var v = JavaScriptBridge.eval("(new URLSearchParams(location.search)).get('tour') || ''", true)
		return int(v) if str(v).is_valid_int() else -1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tour="):
			return int(a.substr(7))
	return -1


func _tour_at(x: int, y: int) -> void:
	world.set_t(x, y, G.AIR)
	if not world.solid(x, y + 1):
		world.set_t(x, y + 1, G.DIRT)
	play.teleport(Vector2(x * 16 + 8, (y + 1) * 16 - 6.51))


func _tour_art(id: int) -> Vector2i:
	for p in world.artifacts:
		if world.artifacts[p] == id:
			return p
	return Vector2i(100, 100)


func _tour(n: int) -> void:
	if n == 0:
		to_title()
	else:
		G.new_game()
		G.seed_num = 777
		world.generate(G.seed_num)
		_begin()
		play.spawn_at_hq()
		G.money = 123456.0
		G.rig_kits = 3
		for k in ["drill", "radiator", "hull", "tank"]:
			G.up[k] = int(G.UPGRADES[k].max)
		G.up["lights"] = 5
		G.up["scanner"] = 3
		G.hp = G.max_hp()
		G.fuel = G.max_fuel() * 0.7
		G.cargo = {10: 4, 15: 2, 16: 1}
		var p: Vector2i
		match n:
			2:
				p = _tour_art(1)
				_tour_at(p.x - 2, p.y)
			3:
				p = _tour_art(4)
				_tour_at(p.x, p.y - 1)
			4:
				p = _tour_art(7)
				_tour_at(p.x, p.y - 1)
			5:
				p = _tour_art(8)
				_tour_at(p.x - 3, p.y)
			6:
				p = _tour_art(10)
				_tour_at(p.x, p.y - 1)
			7:
				_tour_at(world.heart.x - 6, world.heart.y - 1)
			8:
				ui.open_building("garage")
			9:
				for i in 5:
					G.rigs.append({"x": 40 + i * 20, "y": 60 + i * 40, "layer": G.layer_of(60 + i * 40), "lvl": 3 + i * 4, "bonus": 0.2, "boost": 0.0})
				ui.open_building("rigs")
			10:
				for y in range(0, 300, 3):
					world.reveal(100, y, 20)
				world.flush_map()
				G.deepest = 3
				ui.open_map()
			11:
				ui.popup("Welcome back!", ["You were away for 7h 12m.", "Your 5 rigs earned:", "$48.21K", "(at 60% speed while you're away)"], Color("8ef04a"))
			12:
				G.settings.touch = 1
				var m: Vector2i = world.miners[1]
				_tour_at(m.x - 1, m.y)
			14, 15, 16, 17, 21, 22, 23, 24:
				var bi := n - 14 if n < 21 else n - 17
				var l: Dictionary = world.lairs[bi]
				G.up["torpedo"] = 6
				for k in G.PETS.size():
					G.pets[k] = 3
				G.pet_active = [0, 2, 4, 7, 12, 13, 14, 15][bi]
				G.pet_hat = bi % G.HATS.size()
				world.reveal(int(l.cx), int(l.cy), 14)
				play.teleport(Vector2(int(l.cx) * 16 + 8 - 110, (int(l.cy) + 5) * 16 - 6.51))
				play.facing = 1
				for k in 40:
					play.step(1.0 / 60.0)
				fight.boss.hp = fight.boss.max * 0.62
				for k in 50:
					play.scripted_input = {"fire": true}
					play.step(1.0 / 60.0)
				play.scripted_input = {}
			18:
				for k in [0, 2, 4, 5]:
					G.pets[k] = 2 + k
				G.pet_active = 4
				ui.open("Pets", ui._pet_rows)
			25:
				G.pets[8] = 2
				G.hats = [0, 1, 2]
				G.pet_hat = 1
				G.pet_active = 8
				ui.open_building("pets")
			26:
				G.pets[11] = 4
				G.pet_active = 11
				G.pet_hat = 6
				play.pos.x = 116 * 16
				play.snap_cam()
			19, 20:
				G.settings.mobile = 1
				G.settings.touch = 1
				G.pets[1] = 2
				G.pet_active = 1
				play.snap_cam()
				if n == 20:
					ui.open_building("garage")
			13:
				G.up["lights"] = 1
				G.up["scanner"] = 0
				_tour_at(70, 100)
				G.rigs.append({"x": 72, "y": 100, "layer": 1, "lvl": 7, "bonus": 0.3, "boost": G.now() + 100})
				for i in 12:
					play._try_spawn()
	await _wait_frames(120)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__tour = 1", true)
