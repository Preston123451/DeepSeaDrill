extends Node2D
## HUD, every menu (shops, rigs, museum, boardroom, settings...), popups, toasts, the map and the title screen.

const ROW_H := 17
const PANEL := Rect2(96, 24, 448, 312)
const VISIBLE_ROWS := 12
# mobile mode: a bigger panel with bigger rows
const M_ROW_H := 24
const M_PANEL := Rect2(14, 6, 612, 348)
const M_VISIBLE_ROWS := 10

var menu = null                # {title, build: Callable, sel, scroll, kind}
var menu_stack: Array = []
var popups: Array = []
var popup_t := 0.0
var toasts: Array = []
var banner_title := ""
var banner_sub := ""
var banner_t := 0.0
var map_open := false
var map_top := 0.0
var map_drag := -1.0
var t := 0.0
var rows_cache: Array = []
var touch_seen := false
var hover_slot := -1
var press_y := -1.0
var press_scroll := 0
var press_row := -1
var dragging := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func blocking() -> bool:
	return menu != null or popups.size() > 0 or map_open or G.mode != "play"


func touch_on() -> bool:
	var s := int(G.settings.touch)
	if s == 2:
		return false
	return s == 1 or touch_seen or G.mobile()


func big() -> bool:
	return G.mobile()


func _rh() -> int:
	return M_ROW_H if big() else ROW_H


func _panel() -> Rect2:
	return M_PANEL if big() else PANEL


# ================================================================ toasts / popups / banner
func toast(s: String, c: Color = Color.WHITE) -> void:
	toasts.append({"s": s, "c": c, "t": 5.0})
	if toasts.size() > 4:
		toasts.pop_front()


func popup(title: String, lines: Array, c: Color = Color("8fd3ff")) -> void:
	popups.append({"title": title, "lines": lines, "c": c})
	popup_t = 0.0


func banner(title: String, sub: String) -> void:
	banner_title = title
	banner_sub = sub
	banner_t = 3.5


func found_artifact(id: int) -> void:
	if not G.artifacts.has(id):
		G.artifacts.append(id)
	var a: Dictionary = G.ARTIFACTS[id]
	Sfx.play("fanfare")
	popup("ARTIFACT FOUND!", [a.name, "", "Bonus: " + a.desc, "It's on display in the Museum now.", "Artifacts are yours forever, even after you sell the company."], Color("ff6bd6"))
	G.check_achievements()
	G.save_game()


# ================================================================ menu system
func open(title: String, build: Callable, kind: String = "") -> void:
	press_y = -1.0
	if menu != null:
		menu_stack.append(menu)
	menu = {"title": title, "build": build, "sel": -1, "scroll": 0, "kind": kind}
	_rebuild()
	_fix_sel(1)
	Sfx.play("click")


func close_menu() -> void:
	if menu_stack.size() > 0:
		menu = menu_stack.pop_back()
		_rebuild()
	else:
		menu = null
		rows_cache = []
		if G.mode == "play":
			G.save_game()
	Sfx.play("click")


func close_all() -> void:
	press_y = -1.0
	menu_stack.clear()
	menu = null
	rows_cache = []


func _rebuild() -> void:
	if menu == null:
		rows_cache = []
		return
	rows_cache = menu.build.call()


func _selectable(i: int) -> bool:
	return i >= 0 and i < rows_cache.size() and not rows_cache[i].get("hdr", false) and rows_cache[i].get("f") != null


func _fix_sel(dir: int) -> void:
	if rows_cache.is_empty():
		menu.sel = -1
		return
	var s: int = clampi(menu.sel, 0, rows_cache.size() - 1)
	var tries := 0
	while not _selectable(s) and tries < rows_cache.size():
		s = (s + dir + rows_cache.size()) % rows_cache.size()
		tries += 1
	menu.sel = s if _selectable(s) else -1
	_scroll_to_sel()


func _scroll_to_sel() -> void:
	if menu.sel < 0:
		return
	if menu.sel < menu.scroll:
		menu.scroll = menu.sel
	elif menu.sel >= menu.scroll + _vis_rows():
		menu.scroll = menu.sel - _vis_rows() + 1
	menu.scroll = clampi(menu.scroll, 0, maxi(0, rows_cache.size() - _vis_rows()))


func _vis_rows() -> int:
	if menu != null and menu.kind == "title":
		return 6
	return M_VISIBLE_ROWS if big() else VISIBLE_ROWS


func _move_sel(dir: int) -> void:
	if menu.sel < 0:
		return
	var s: int = menu.sel
	for k in rows_cache.size():
		s = (s + dir + rows_cache.size()) % rows_cache.size()
		if _selectable(s):
			break
	menu.sel = s
	_scroll_to_sel()
	Sfx.play("click")


func _activate(i: int) -> void:
	if not _selectable(i):
		return
	var row: Dictionary = rows_cache[i]
	var f: Callable = row.f
	f.call()
	if menu != null:
		_rebuild()
		if menu.sel >= rows_cache.size() or not _selectable(menu.sel):
			_fix_sel(1)


func _adjust(i: int, dir: int) -> void:
	if i < 0 or i >= rows_cache.size():
		return
	var row: Dictionary = rows_cache[i]
	if row.has("adj"):
		var a: Callable = row.adj
		a.call(dir)
		_rebuild()
		Sfx.play("click")


func _menu_rect() -> Rect2:
	if menu != null and menu.kind == "title":
		if big():
			return Rect2(196, 160, 248, rows_cache.size() * M_ROW_H + 26)
		return Rect2(220, 176, 200, rows_cache.size() * ROW_H + 28)
	return _panel()


func _row_rect(i: int) -> Rect2:
	var r := _menu_rect()
	var top := r.position.y + (14.0 if menu.kind == "title" else 30.0)
	return Rect2(r.position.x + 8, top + (i - menu.scroll) * _rh(), r.size.x - 16, _rh() - 1)


func _close_rect() -> Rect2:
	var p := _panel()
	if big():
		return Rect2(p.end.x - 34, p.position.y + 3, 30, 24)
	return Rect2(p.end.x - 22, p.position.y + 4, 18, 16)


func _row_at(p: Vector2) -> int:
	if menu == null:
		return -1
	for i in range(menu.scroll, mini(rows_cache.size(), menu.scroll + _vis_rows())):
		if _row_rect(i).has_point(p):
			return i
	return -1


# ================================================================ input
func _input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch or ev is InputEventScreenDrag:
		touch_seen = true
	if G.main and G.main.updater and not (G.main.updater.state in ["", "checking"]):
		return
	if G.main and G.main.busy != "":
		return
	# --- popups first
	if popups.size() > 0:
		if popup_t > 0.35 and (ev.is_action_pressed("ui_accept") or ev.is_action_pressed("use") or ev.is_action_pressed("ui_cancel") or (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT)):
			popups.pop_front()
			popup_t = 0.0
			Sfx.play("click")
			get_viewport().set_input_as_handled()
		return
	# --- map
	if map_open:
		if ev.is_action_pressed("map") or ev.is_action_pressed("ui_cancel") or ev.is_action_pressed("menu"):
			map_open = false
			get_viewport().set_input_as_handled()
		elif ev is InputEventMouseButton:
			if ev.button_index == MOUSE_BUTTON_WHEEL_UP:
				map_top -= 12
			elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				map_top += 12
			elif ev.button_index == MOUSE_BUTTON_LEFT:
				if ev.pressed:
					if Rect2(560, 8, 72, 20).has_point(ev.position):
						map_open = false
					map_drag = ev.position.y
				else:
					map_drag = -1.0
		elif ev is InputEventMouseMotion and map_drag >= 0.0:
			map_top -= (ev.position.y - map_drag) / 2.0
			map_drag = ev.position.y
		return
	# --- menus
	if menu != null:
		if ev.is_action_pressed("ui_up", true):
			_move_sel(-1)
		elif ev.is_action_pressed("ui_down", true):
			_move_sel(1)
		elif ev.is_action_pressed("ui_left", true):
			_adjust(menu.sel, -1)
		elif ev.is_action_pressed("ui_right", true):
			_adjust(menu.sel, 1)
		elif ev.is_action_pressed("ui_accept", true) or ev.is_action_pressed("use", true):
			if menu.sel >= 0 and rows_cache[menu.sel].has("adj"):
				_adjust(menu.sel, 1)
			else:
				_activate(menu.sel)
		elif ev.is_action_pressed("ui_cancel") or ev.is_action_pressed("menu"):
			if menu.kind != "title":
				close_menu()
		elif ev is InputEventMouseMotion:
			if press_y >= 0.0:
				# drag to scroll (phones)
				if absf(ev.position.y - press_y) > 8.0:
					dragging = true
				if dragging:
					menu.scroll = clampi(press_scroll - int(round((ev.position.y - press_y) / _rh())), 0, maxi(0, rows_cache.size() - _vis_rows()))
			else:
				var i := _row_at(ev.position)
				if _selectable(i):
					menu.sel = i
		elif ev is InputEventMouseButton and ev.pressed:
			if ev.button_index == MOUSE_BUTTON_WHEEL_UP:
				menu.scroll = maxi(0, menu.scroll - 1)
			elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				menu.scroll = clampi(menu.scroll + 1, 0, maxi(0, rows_cache.size() - _vis_rows()))
			elif ev.button_index == MOUSE_BUTTON_LEFT:
				if menu.kind != "title" and (_close_rect().has_point(ev.position) or not _panel().has_point(ev.position)):
					close_menu()
				else:
					press_y = ev.position.y
					press_scroll = menu.scroll
					press_row = _row_at(ev.position)
					dragging = false
					if _selectable(press_row):
						menu.sel = press_row
		elif ev is InputEventMouseButton and not ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			var was := press_y >= 0.0 and not dragging
			press_y = -1.0
			dragging = false
			if was:
				var i := _row_at(ev.position)
				if i == press_row and _selectable(i):
					menu.sel = i
					if rows_cache[i].has("adj"):
						var r := _row_rect(i)
						_adjust(i, -1 if ev.position.x < r.position.x + r.size.x * 0.5 else 1)
					else:
						_activate(i)
		get_viewport().set_input_as_handled()
		return
	# --- gameplay HUD clicks (real mouse only; fingers are handled by touch.gd)
	if G.mode == "play" and ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT and ev.device != InputEvent.DEVICE_ID_EMULATION:
		var hit := hud_hit(ev.position)
		if hit != "":
			hud_action(hit)
			get_viewport().set_input_as_handled()


func hud_hit(p: Vector2) -> String:
	if _top_btn(0).has_point(p):
		return "map"
	if _top_btn(1).has_point(p):
		return "menu"
	for i in 6:
		if _slot_rect(i).has_point(p):
			return "item%d" % (i + 1) if i < 5 else "rig"
	return ""


func hud_action(a: String) -> void:
	if blocking():
		return
	match a:
		"map":
			open_map()
		"menu":
			open_pause()
		"use":
			G.play.interact()
		"rig":
			G.play.place_rig()
		_:
			if a.begins_with("item"):
				G.play.use_item(G.ITEM_ORDER[int(a.substr(4)) - 1])


func _slot_rect(i: int) -> Rect2:
	if big():
		return Rect2(204 + i * 38, 320, 34, 34)
	return Rect2(229 + i * 31, 326, 28, 28)


func _top_btn(i: int) -> Rect2:
	var h := 22.0 if big() else 14.0
	return Rect2(532 + i * 53, 84, 49, h)


func _process(delta: float) -> void:
	t += delta
	popup_t += delta
	banner_t = maxf(0.0, banner_t - delta)
	for x in toasts:
		x.t -= delta
	toasts = toasts.filter(func(x): return x.t > 0.0)
	if menu != null and Engine.get_process_frames() % 10 == 0:
		_rebuild()
	if G.mode == "play" and not blocking():
		if Input.is_action_just_pressed("use"):
			G.play.interact()
		elif Input.is_action_just_pressed("rig"):
			G.play.place_rig()
		elif Input.is_action_just_pressed("menu"):
			open_pause()
		elif Input.is_action_just_pressed("map"):
			open_map()
		for i in 5:
			if Input.is_action_just_pressed("item%d" % (i + 1)):
				G.play.use_item(G.ITEM_ORDER[i])
	if map_open:
		var sp := 0.0
		if Input.is_action_pressed("up") or Input.is_action_pressed("ui_up"):
			sp -= 1.0
		if Input.is_action_pressed("down") or Input.is_action_pressed("ui_down"):
			sp += 1.0
		map_top += sp * 160.0 * delta
	if Input.is_action_just_pressed("fullscreen") and not OS.has_feature("web"):
		G.settings.fullscreen = not G.settings.fullscreen
		G.apply_settings()
		G.save_settings()
	if G.play:
		G.play.frozen = blocking()
	queue_redraw()


func open_map() -> void:
	map_open = true
	map_top = G.play.pos.y / 16.0 - 75.0
	Sfx.play("click")


# ================================================================ row helpers
func _hdr(s: String) -> Dictionary:
	return {"t": s, "hdr": true}


func _info(s: String, r: String = "", c: Color = Color("c8d6e5")) -> Dictionary:
	return {"t": s, "r": r, "c": c}


func _btn(s: String, r: String, d: String, f: Callable, ok: bool = true, c: Color = Color.WHITE) -> Dictionary:
	return {"t": s, "r": r, "d": d, "f": f, "ok": ok, "c": c}


func _buy_fx(ok: bool) -> void:
	Sfx.play("buy" if ok else "error")


# ================================================================ title
func show_title() -> void:
	close_all()
	popups.clear()
	open("", _title_rows, "title")


func _title_rows() -> Array:
	var rows := []
	if G.has_save():
		rows.append(_btn("Continue", "", "", func(): G.main.continue_game()))
	rows.append(_btn("New Company", "", "", func():
		if G.has_save():
			confirm("Start over? Your old save will be replaced.", func(): G.main.start_new_game())
		else:
			G.main.start_new_game()))
	rows.append(_btn("Settings", "", "", func(): open("Settings", _settings_rows)))
	rows.append(_btn("How to Play", "", "", func(): open("How to Play", _help_rows)))
	if not OS.has_feature("web"):
		rows.append(_btn("Quit", "", "", func(): G.main.quit_game()))
	return rows


func confirm(q: String, yes: Callable) -> void:
	open("Are you sure?", func():
		return [_info(q, "", Color("ffe14d")), _info(""), _btn("Yes", "", "", func():
			close_menu()
			yes.call()), _btn("No", "", "", func(): close_menu())])


# ================================================================ pause menu
func open_pause() -> void:
	open("Paused", _pause_rows)


func _pause_rows() -> Array:
	var rows := [
		_btn("Resume", "", "", func(): close_menu()),
		_btn("Map", "", "See everywhere you've explored.", func():
			close_all()
			open_map()),
		_btn("Upgrades", "", "Upgrade your pod from anywhere (same as the Garage).", func(): open("Upgrades", _garage_rows), true, Color("ff8a5c")),
		_btn("Pets", "%d/%d" % [G.pets.size(), G.PETS.size()], "Level up your pets and pick who follows you.", func(): open("Pets", _pet_rows), true, Color("ffb3d9")),
		_btn("Rigs", G.money_str(G.rig_rate_total()) + "/s", "Upgrade your rigs from anywhere.", func(): open("Rig Office", _rig_rows)),
	]
	if G.perk(2):
		var v := G.cargo_value(0.8)
		rows.append(_btn("Cargo Teleporter", G.money_str(v), "Sell your cargo right now for 80% of the price.", func():
			var got := G.sell_cargo(0.8)
			if got > 0.0:
				Sfx.play("coin")
				toast("Sold cargo for " + G.money_str(got), Color("4fd86a")), v > 0.0))
	rows.append_array([
		_btn("Achievements", "%d/%d" % [G.achievements.size(), G.ACH.size()], "", func(): open("Achievements", _ach_rows)),
		_btn("Stats", "", "", func(): open("Stats", _stats_rows)),
		_btn("Settings", "", "", func(): open("Settings", _settings_rows)),
		_btn("How to Play", "", "", func(): open("How to Play", _help_rows)),
		_btn("Save & Quit to Title", "", "Your rigs keep earning while you're gone!", func(): G.main.to_title()),
	])
	return rows


func _settings_rows() -> Array:
	var s := G.settings
	var pct := func(v): return "< %d%% >" % int(round(float(v) * 100.0))
	var vol := func(k: String):
		return func(d: int):
			G.settings[k] = clampf(snappedf(float(G.settings[k]) + 0.1 * d, 0.1), 0.0, 1.0)
			G.apply_settings()
			G.save_settings()
	var rows := [
		{"t": "Main volume", "r": pct.call(s.master), "f": func(): pass, "adj": vol.call("master"), "d": "Left/right to change."},
		{"t": "Music", "r": pct.call(s.music), "f": func(): pass, "adj": vol.call("music"), "d": "Left/right to change."},
		{"t": "Sounds", "r": pct.call(s.sfx), "f": func(): pass, "adj": vol.call("sfx"), "d": "Left/right to change."},
		_btn("Screen shake", "On" if s.shake else "Off", "", func():
			G.settings.shake = not G.settings.shake
			G.save_settings()),
		_btn("Mobile mode", ["Auto", "On", "Off"][int(s.get("mobile", 0))] + ("  (on)" if int(s.get("mobile", 0)) == 0 and G.mobile() else ""), "Big buttons, big menus and a closer camera for phones. Auto turns it on for phones and tablets.", func():
			G.settings.mobile = (int(G.settings.get("mobile", 0)) + 1) % 3
			G.save_settings()
			if G.play:
				G.play.snap_cam()),
		_btn("Touch controls", ["Auto", "On", "Off"][int(s.touch)], "Auto shows them when you touch the screen.", func():
			G.settings.touch = (int(G.settings.touch) + 1) % 3
			G.save_settings()),
	]
	if not OS.has_feature("web"):
		rows.append(_btn("Fullscreen (F11)", "On" if s.fullscreen else "Off", "", func():
			G.settings.fullscreen = not G.settings.fullscreen
			G.apply_settings()
			G.save_settings()))
	rows.append(_btn("Back", "", "", func(): close_menu()))
	rows.append(_info("Version " + G.VERSION, "", Color("7d8ca3")))
	return rows


func _help_rows() -> Array:
	var lines := [
		["GOAL", "Dig ore, sell it, upgrade, and build rigs that earn money - even while you're away!"],
		["Move", "Arrows / WASD. Up or Space = fly (uses fuel)."],
		["Drill", "Push down, left or right into rock. Hold up against a ceiling to drill up."],
		["Use", "E or Enter: shops, outposts, miners, rigs."],
		["Rigs", "R builds a rig where you stand (needs a Rig Kit). Deeper = more money."],
		["Service", "Visit a rig and press E: instant cash and 2x speed for 5 minutes."],
		["Torpedoes", "F (or FIRE on touch) shoots torpedoes. Hold Down in the air to shoot down."],
		["Bosses", "8 bosses sleep in lairs (skulls on the map), one in every layer. Beat them for cash, a pet and a trophy!"],
		["Pets", "Pets follow you, zap critters and give bonuses. Eggs, pets and hats are at the Pet Shop."],
		["Upgrade", "Pause menu > Upgrades works anywhere. Pets level up in Pause > Pets."],
		["Items", "1 Dynamite  2 Repair  3 Fuel Can  4 Recall Beacon  5 Sonic Pulse"],
		["Map", "M shows everywhere you've been."],
		["Explore", "Find 12 artifacts, 8 stranded miners, 4 broken outposts and 8 bosses."],
		["Phones", "Settings > Mobile mode gives bigger buttons and menus."],
		["Danger", "Long falls, gas pockets, lava, heat and critters hurt your hull."],
		["Shares", "Sell your company in the Boardroom for shares: +5% money each, forever."],
		["Offline", "Rigs earn while the game is closed (Rig Office has upgrades for it)."],
	]
	var rows := []
	for l in lines:
		rows.append(_info(l[0], "", Color("ffe14d")))
		for w in Art.wrap(l[1], 400, 9):
			rows.append(_info("   " + w))
	rows.append(_btn("Back", "", "", func(): close_menu()))
	return rows


func _ach_rows() -> Array:
	var rows := []
	for a in G.ACH:
		var got := G.has_ach(a[0])
		var paint := ""
		for p in G.PAINTS:
			if p.ach == a[0]:
				paint = "  (unlocks %s paint)" % p.name
		rows.append({"t": ("[x] " if got else "[  ] ") + a[1], "r": "", "d": a[2] + paint, "f": func(): pass, "c": Color("ffe14d") if got else Color("9aa8bb")})
	return rows


func _stats_rows() -> Array:
	return [
		_info("Money earned this company", G.money_str(G.run_earned)),
		_info("Money earned all time", G.money_str(G.lifetime)),
		_info("Shares", str(G.shares)),
		_info("Companies sold", str(G.prestiges)),
		_info("Tiles dug", G._commas(int(G.stat("dug")))),
		_info("Ore mined", G._commas(int(G.stat("ore")))),
		_info("Chests opened", str(int(G.stat("chests")))),
		_info("Critters bumped", str(int(G.stat("critters")))),
		_info("Miners rescued (this company)", "%d/8" % G.miners_done.size()),
		_info("Bosses beaten (this company)", "%d/%d" % [G.bosses_done.size(), G.BOSSES.size()]),
		_info("Boss trophies", "%d/%d" % [G.trophies.size(), G.BOSSES.size()]),
		_info("Pets", "%d/%d" % [G.pets.size(), G.PETS.size()]),
		_info("Artifacts", "%d/12" % G.artifacts.size()),
		_info("Rigs built (all time)", str(int(G.stat("rigs_built")))),
		_info("Rig money (all time)", G.money_str(G.stat("rig_total"))),
		_info("Offline money (all time)", G.money_str(G.stat("offline_total"))),
		_info("Pod wrecks", str(int(G.stat("wrecks")))),
		_info("Daily streak", "%d days" % G.streak),
		_info("Play time (this company)", G.time_str(G.playtime)),
	]


# ================================================================ buildings
func open_building(id: String) -> void:
	match id:
		"fuel":
			open("Fuel Dock", _fuel_rows)
		"sell":
			open("Ore Exchange", _sell_rows)
		"garage":
			open("Garage", _garage_rows)
		"supply":
			open("Supply Shop", _supply_rows)
		"rigs":
			open("Rig Office", _rig_rows)
		"museum":
			open("Museum", _museum_rows)
		"board":
			open("Boardroom", _board_rows)
		"lift":
			open("Lift", _lift_rows.bind(-1))
		"pets":
			open("Pet Shop", _petshop_rows)


func _fuel_rows() -> Array:
	var need_f := G.max_fuel() - G.fuel
	var need_h := G.max_hp() - G.hp
	var cf := ceilf(need_f * G.FUEL_PRICE)
	var ch := ceilf(need_h * G.REPAIR_PRICE)
	return [
		_info("Fuel", "%d / %d" % [int(G.fuel), int(G.max_fuel())]),
		_info("Hull", "%d / %d" % [int(G.hp), int(G.max_hp())]),
		_hdr(""),
		_btn("Fill up fuel", G.money_str(cf), "%s per unit of fuel." % G.money_str(G.FUEL_PRICE), func(): _buy_fx(_refuel()), need_f > 0.5 and G.money >= 1.0),
		_btn("Repair hull", G.money_str(ch), "%s per point of hull." % G.money_str(G.REPAIR_PRICE), func(): _buy_fx(_repair()), need_h > 0.5 and G.money >= 1.0),
		_btn("Do both", G.money_str(cf + ch), "", func():
			var a := _refuel()
			var b := _repair()
			_buy_fx(a or b), (need_f > 0.5 or need_h > 0.5) and G.money >= 1.0),
	]


func _refuel() -> bool:
	var need := G.max_fuel() - G.fuel
	if need <= 0.5:
		return false
	var units := minf(need, floorf(G.money / G.FUEL_PRICE))
	if units <= 0.0:
		return false
	G.money -= ceilf(units * G.FUEL_PRICE)
	G.fuel = minf(G.max_fuel(), G.fuel + units)
	return true


func _repair() -> bool:
	var need := G.max_hp() - G.hp
	if need <= 0.5:
		return false
	var pts := minf(need, floorf(G.money / G.REPAIR_PRICE))
	if pts <= 0.0:
		return false
	G.money -= ceilf(pts * G.REPAIR_PRICE)
	G.hp = minf(G.max_hp(), G.hp + pts)
	return true


func _sell_rows() -> Array:
	var rows := []
	var total := G.cargo_value()
	rows.append(_btn("Sell everything", G.money_str(total), "Cash in all your ore.", func():
		var v := G.sell_cargo()
		if v > 0.0:
			Sfx.play("coin")
			toast("Sold for %s!" % G.money_str(v), Color("4fd86a"))
			G.play.add_float(G.play.pos + Vector2(0, -16), "+" + G.money_str(v), Color("4fd86a")), total > 0.0, Color("4fd86a")))
	rows.append(_hdr("Your cargo  (%d/%d)" % [G.cargo_count(), G.cargo_cap()]))
	if G.cargo.is_empty():
		rows.append(_info("   (empty - go dig some ore!)", "", Color("7d8ca3")))
	for id in G.ORE_ORDER:
		if G.cargo.has(id):
			rows.append(_info("   %s x%d" % [G.ORES[id].name, G.cargo[id]], G.money_str(G.ore_price(id) * int(G.cargo[id])), G.ORES[id].col))
	rows.append(_hdr("Market prices today"))
	for id in G.ORE_ORDER:
		if G._ore_layer(id) > G.deepest + 1:
			continue
		var m: float = G.market.get(id, 1.0)
		var tag := ("  RUSH x2!" if id == G.surge_ore else ("  +%d%%" % int(round((m - 1.0) * 100)) if m >= 1.0 else "  %d%%" % int(round((m - 1.0) * 100))))
		rows.append(_info("   " + G.ORES[id].name + tag, G.money_str(G.ore_price(id)), Color("ffd23f") if id == G.surge_ore else (Color("8ef04a") if m > 1.05 else (Color("ff8f6a") if m < 0.95 else Color("c8d6e5")))))
	return rows


func up_info(k: String) -> String:
	var l := G.lv(k)
	var n := l + 1
	match k:
		"drill":
			return "Digs %s and above. Next: %s." % [G.LAYERS[mini(7, l)].name, G.LAYERS[mini(7, n)].name] if l < 7 else "Digs everything. Faster and cuts boulders."
		"engine":
			return "Speed %d -> %d" % [int(G.speed()), int(70 + 10 * n)]
		"tank":
			return "Fuel %d -> %d" % [int(G.max_fuel()), int(20 + 14 * (n - 1))]
		"hull":
			return "Hull %d -> %d" % [int(G.max_hp()), int((30.0 + 24.0 * (n - 1)) * (1.0 + G.bonus("hull")))]
		"cargo":
			return "Cargo %d -> %d" % [G.cargo_cap(), 10 + 6 * (n - 1)]
		"lights":
			return "Light range %.1f -> %.1f" % [G.light_radius(), G.light_radius() + 1.3]
		"radiator":
			return "Heat resist %d -> %d. Magma Belt needs 3, Lost City/Void 2, Core 5." % [int(G.heat_resist()), int(G.heat_resist()) + 1]
		"scanner":
			return "Range %d -> %d tiles" % [int(G.scanner_radius()), int([0, 6, 9, 13, 17, 22][mini(5, n)] + G.bonus("scanner") * 4.0)]
		"nightshift":
			return "Offline earnings %d%% -> %d%%" % [int(G.offline_eff() * 100), int(minf(1.0, G.offline_eff() + 0.1) * 100)]
		"overtime":
			return "Offline time %dh -> %dh" % [int(G.offline_cap_hours()), int(G.offline_cap_hours()) + 1]
	return ""


func _up_row(k: String) -> Dictionary:
	var u: Dictionary = G.UPGRADES[k]
	var maxed := G.up_maxed(k)
	var cost := G.up_cost(k)
	return _btn("%s  Lv %d/%d" % [u.name, G.lv(k), u.max], "MAX" if maxed else G.money_str(cost), u.desc + "  " + ("" if maxed else up_info(k)), func():
		var ok := G.buy_upgrade(k)
		_buy_fx(ok)
		if ok:
			G.play.add_float(G.play.pos + Vector2(0, -16), "%s Lv %d!" % [u.name, G.lv(k)], Color("8fd3ff"))
			G.check_achievements(), not maxed and G.money >= cost)


func _garage_rows() -> Array:
	var rows := [_hdr("Upgrades")]
	for k in G.GARAGE:
		rows.append(_up_row(k))
	rows.append(_hdr("Paint job"))
	for i in G.PAINTS.size():
		var p: Dictionary = G.PAINTS[i]
		if G.paint_owned(i):
			rows.append(_btn(("> " if G.paint == i else "   ") + p.name, "ON" if G.paint == i else "", "", func():
				G.paint = i
				Sfx.play("buy"), true, p.a))
		else:
			var hint := ""
			for a in G.ACH:
				if a[0] == p.ach:
					hint = a[2]
			rows.append({"t": "   ??? (locked)", "r": "", "d": "Unlock: " + hint, "f": func(): Sfx.play("error"), "ok": false, "c": Color("7d8ca3")})
	return rows


func _supply_rows() -> Array:
	var rows := [_hdr("Items  (use with keys 1-5)")]
	for k in G.ITEM_ORDER:
		var it: Dictionary = G.ITEMS[k]
		var price: float = it.price
		rows.append(_btn("[%s] %s  (have %d)" % [it.key, it.name, int(G.items.get(k, 0))], G.money_str(price), it.desc, func():
			var ok := G.spend(price)
			if ok:
				G.items[k] = int(G.items.get(k, 0)) + 1
			_buy_fx(ok), G.money >= price, it.col))
	rows.append(_info("Pet eggs, pets and hats: see the Pet Shop next door!", "", Color("ffb3d9")))
	rows.append(_hdr("Rigs"))
	var full := G.rigs.size() + G.rig_kits >= G.max_rigs()
	var kp := G.rig_kit_price()
	rows.append(_btn("Rig Kit  (have %d)" % G.rig_kits, "MAX" if full else G.money_str(kp), "Press R underground to build a rig. Rigs earn money forever - deeper rigs earn a lot more! (%d/%d rigs)" % [G.rigs.size(), G.max_rigs()], func():
		var ok := not full and G.spend(kp)
		if ok:
			G.rig_kits += 1
		_buy_fx(ok), not full and G.money >= kp, Color("4fd86a")))
	return rows


func _rig_rows() -> Array:
	var rows := []
	rows.append(_info("Rigs earn", G.money_str(G.rig_rate_total()) + " / sec", Color("4fd86a")))
	rows.append(_info("While you're away", "%d%% for up to %dh" % [int(G.offline_eff() * 100), int(G.offline_cap_hours())]))
	rows.append(_up_row("nightshift"))
	rows.append(_up_row("overtime"))
	if G.rigs.size() > 0:
		var best := -1
		var best_c := INF
		for i in G.rigs.size():
			var c := G.rig_up_cost(G.rigs[i])
			if int(G.rigs[i].lvl) < G.rig_max_lvl() and c < best_c:
				best_c = c
				best = i
		if best >= 0:
			rows.append(_btn("Upgrade cheapest rig", G.money_str(best_c), "Hold Enter to keep buying.", func(): _buy_fx(G.upgrade_rig(best)), G.money >= best_c, Color("8ef04a")))
	rows.append(_hdr("Your rigs  (%d/%d, %d kits)" % [G.rigs.size(), G.max_rigs(), G.rig_kits]))
	if G.rigs.is_empty():
		rows.append(_info("   No rigs yet! Buy a Rig Kit, dig down, and press R.", "", Color("7d8ca3")))
	for i in G.rigs.size():
		var r: Dictionary = G.rigs[i]
		var maxed := int(r.lvl) >= G.rig_max_lvl()
		var cost := G.rig_up_cost(r)
		var now_r := G.rig_rate(r)
		var nxt := r.duplicate()
		nxt.lvl = int(r.lvl) + 1
		var boosted: bool = float(r.get("boost", 0.0)) > G.now()
		rows.append(_btn("Rig %d  %s  Lv %d%s" % [i + 1, G.LAYERS[int(r.layer)].name, int(r.lvl), "  2x!" if boosted else ""], "MAX" if maxed else G.money_str(cost),
			"Earns %s/s -> %s/s.  Ore bonus +%d%%.  Every 10 levels doubles it!" % [G.money_str(now_r), G.money_str(G.rig_rate(nxt)), int(float(r.bonus) * 100)],
			func(): _buy_fx(G.upgrade_rig(i)), not maxed and G.money >= cost))
	return rows


func pet_hatched(i: int, msg: String) -> void:
	if i < 0:
		return
	var p: Dictionary = G.PETS[i]
	Sfx.play("hatch")
	popup("NEW PET: %s!" % p.name, [msg, "", "%s: %s" % [p.name, G.pet_bonus_str(i, 1)], "Pets follow you around and zap critters.", "Level them up in the pause menu (Pets)."], Color("ffb3d9"))
	G.check_achievements()
	G.save_game()


func _petshop_rows() -> Array:
	var rows := [_hdr("Eggs")]
	var pool := G.egg_pool()
	if pool.is_empty():
		rows.append(_info("   You've hatched every egg pet!", "", Color("7d8ca3")))
	else:
		var ep := G.egg_price()
		rows.append(_btn("Mystery Egg", G.money_str(ep), "Hatches a pet you don't have yet (%d left in eggs). Pets give bonuses and zap critters!" % pool.size(), func():
			var ok := G.spend(ep)
			_buy_fx(ok)
			if ok:
				pet_hatched(G.hatch_egg(), "The egg wobbles... and hatches!"), G.money >= ep, Color("ffb3d9")))
	rows.append(_hdr("Pets for sale"))
	for i in G.SHOP_PETS:
		var p: Dictionary = G.PETS[i]
		if G.pets.has(i):
			rows.append(_info("   %s  (yours, Lv %d)" % [p.name, G.pet_level(i)], "OWNED", p.col))
			continue
		var price: float = p.price
		rows.append(_btn("%s the %s" % [p.name, {"turtle": "Turtle", "seahorse": "Seahorse", "mole": "Mole", "koi": "Koi"}.get(p.kind, "Pet")], G.money_str(price), p.name + ": " + G.pet_bonus_str(i, 1) + "  (gets better every level)", func():
			var ok := G.buy_shop_pet(i)
			_buy_fx(ok)
			if ok:
				pet_hatched(i, "%s is coming home with you!" % p.name), G.money >= price, p.col))
	rows.append(_hdr("Hats (for the pet that follows you)"))
	rows.append(_btn("   No hat", "ON" if G.pet_hat < 0 else "", "", func():
		G.pet_hat = -1
		Sfx.play("click")))
	for h in G.HATS.size():
		var hat: Dictionary = G.HATS[h]
		if G.hats.has(h):
			rows.append(_btn("   " + hat.name, "ON" if G.pet_hat == h else "wear", "", func():
				G.pet_hat = h
				Sfx.play("hatch"), true, Color("ffe14d")))
		else:
			var hp: float = hat.price
			rows.append(_btn("   " + hat.name, G.money_str(hp), "Just for looks. Your pet will love it!", func():
				var ok := G.buy_hat(h)
				_buy_fx(ok)
				if ok:
					toast("Your pet put on the %s!" % hat.name, Color("ffb3d9"))
					G.check_achievements(), G.money >= hp))
	rows.append(_hdr(""))
	rows.append(_btn("Your pets (level up)", "%d/%d" % [G.pets.size(), G.PETS.size()], "", func(): open("Pets", _pet_rows), true, Color("ffb3d9")))
	return rows


func _pet_rows() -> Array:
	var rows := [_info("Pets owned", "%d / %d" % [G.pets.size(), G.PETS.size()], Color("ffb3d9")),
		_info("All your pets give their bonus. One follows you and zaps.", "", Color("7d8ca3"))]
	for i in G.PETS.size():
		var p: Dictionary = G.PETS[i]
		var l := G.pet_level(i)
		if l <= 0:
			rows.append({"t": "??? (locked pet)", "r": "", "d": p.how, "f": func(): pass, "c": Color("7d8ca3")})
			continue
		var maxed := l >= G.PET_MAX
		var cost := G.pet_cost(i)
		var following := G.pet_active == i
		rows.append(_hdr(p.name + ("  (following you)" if following else "")))
		rows.append(_btn("   Level up  Lv %d/%d" % [l, G.PET_MAX], "MAX" if maxed else G.money_str(cost),
			"Now: %s%s" % [G.pet_bonus_str(i, l), "" if maxed else "   Next: " + G.pet_bonus_str(i, l + 1)], func():
				var ok := G.upgrade_pet(i)
				_buy_fx(ok)
				if ok:
					toast("%s is now Lv %d!" % [p.name, G.pet_level(i)], p.col)
					G.check_achievements(), not maxed and G.money >= cost, p.col))
		if not following:
			rows.append(_btn("   Take %s with you" % p.name, "", "Only one pet follows you at a time (they all give bonuses).", func():
				G.pet_active = i
				Sfx.play("hatch")))
	return rows


func _museum_rows() -> Array:
	var rows := [_info("Artifacts found", "%d / 12" % G.artifacts.size(), Color("ff6bd6"))]
	rows.append(_hdr("Boss trophies  (+%d%% money each, forever)" % int(G.TROPHY_BONUS * 100)))
	for i in G.BOSS_ORDER:
		var b: Dictionary = G.BOSSES[i]
		var got := G.trophies.has(i)
		var lname: String = G.LAYERS[G.layer_of(int(b.row))].name
		rows.append({"t": ("   " + b.name + " trophy") if got else "   ??? trophy", "r": "BEATEN" if got else "", "d": ("Beaten! Its lair is in the %s." % lname) if got else "Beat the boss in the %s." % lname, "f": func(): pass, "c": b.col if got else Color("7d8ca3")})
	rows.append(_hdr("Artifacts"))
	for i in G.ARTIFACTS.size():
		var a: Dictionary = G.ARTIFACTS[i]
		if G.artifacts.has(i):
			rows.append({"t": a.name, "r": "FOUND", "d": a.desc, "f": func(): pass, "c": Color("ff6bd6")})
		else:
			rows.append({"t": "???", "r": "", "d": "Hidden somewhere in " + a.where + ".", "f": func(): pass, "c": Color("7d8ca3")})
	return rows


func _board_rows() -> Array:
	var n := G.shares_for_run()
	var rows := [
		_info("Shares owned", str(G.shares), Color("ffe14d")),
		_info("Share bonus (all money)", "+%d%%" % (G.shares * 5)),
		_info("This company is worth", "%d shares" % n),
		_btn("SELL THE COMPANY", "+%d shares" % n,
			"Start a brand-new company in a brand-new world. You keep shares, artifacts, achievements and paints. Money, upgrades and rigs reset." if n > 0 else "Earn %s in this company to be worth your first share." % G.money_str(100000.0),
			func(): confirm("Sell the company for %d shares? Money, upgrades and rigs reset." % n, func(): G.main.do_prestige()), n > 0, Color("ffe14d")),
		_hdr("Board perks (unlock with shares)"),
	]
	for p in G.PERKS:
		var on := G.shares >= int(p.at)
		rows.append({"t": ("[x] " if on else "[  ] ") + p.name, "r": "%d shares" % int(p.at), "d": p.desc, "f": func(): pass, "c": Color("8ef04a") if on else Color("9aa8bb")})
	return rows


func _lift_rows(from_outpost: int) -> Array:
	var rows := []
	if from_outpost >= 0:
		rows.append(_btn("HQ (surface)", "", "Ride up to HQ.", func():
			close_all()
			G.play.spawn_at_hq()
			Sfx.play("warp")))
	for o in G.world.outposts:
		var i: int = o.i
		if i == from_outpost:
			continue
		var on := G.outposts_done.has(i)
		rows.append(_btn("%s  (%dm)" % [o.name, int((int(o.y) - G.SURFACE) * 2)], "" if on else "not restored", "Restored outposts are connected by the lift.", func():
			close_all()
			G.play.teleport(Vector2((int(o.x0) + 4) * 16 + 8, int(o.y) * 16 - 6.51)), on))
	if rows.is_empty() or (from_outpost < 0 and G.outposts_done.is_empty()):
		rows.append(_info("Find and restore outposts deep underground", "", Color("7d8ca3")))
		rows.append(_info("to ride the lift to them.", "", Color("7d8ca3")))
	return rows


func open_outpost(i: int) -> void:
	var o: Dictionary = G.world.outposts[i]
	open(o.name, _outpost_rows.bind(i))


func _outpost_rows(i: int) -> Array:
	var cost: float = G.OUTPOST_COST[i]
	if not G.outposts_done.has(i):
		return [
			_info("This outpost is broken down.", "", Color("aaaaaa")),
			_btn("Restore outpost", G.money_str(cost), "Gives you fuel, repairs, an ore exchange, a shop and a lift to HQ - right here!", func():
				if G.spend(cost):
					G.outposts_done.append(i)
					Sfx.play("fanfare")
					toast("%s is open for business!" % G.OUTPOST_NAMES[i], Color("ffe14d"))
					G.check_achievements()
					G.save_game()
				else:
					Sfx.play("error"), G.money >= cost, Color("ffe14d")),
		]
	var rows := _fuel_rows()
	rows.append(_hdr(""))
	rows.append(_btn("Ore Exchange", G.money_str(G.cargo_value()), "", func(): open("Ore Exchange", _sell_rows)))
	rows.append(_btn("Supply Shop", "", "", func(): open("Supply Shop", _supply_rows)))
	rows.append(_btn("Rig Office", G.money_str(G.rig_rate_total()) + "/s", "", func(): open("Rig Office", _rig_rows)))
	rows.append(_btn("Lift", "", "Ride to HQ or other outposts.", func(): open("Lift", _lift_rows.bind(i))))
	return rows


# ================================================================ drawing
func _draw() -> void:
	if G.mode == "title":
		_draw_title()
	elif G.mode == "play":
		_draw_hud()
		if banner_t > 0.0:
			var a := clampf(banner_t, 0.0, 1.0)
			Art.text(self, Vector2(320, 236), banner_title, 24, Color(1, 0.9, 0.5, a), 1, true, true)
			Art.text(self, Vector2(320, 254), banner_sub, 10, Color(1, 1, 1, a), 1)
	if map_open:
		_draw_map()
	if menu != null:
		_draw_menu()
	# toasts
	for i in toasts.size():
		var x: Dictionary = toasts[i]
		var a := clampf(x.t, 0.0, 1.0)
		var w := Art.width(x.s, 9) + 16
		draw_rect(Rect2(320 - w / 2, 104 + i * 18, w, 16), Color(0, 0, 0, 0.6 * a))
		var c: Color = x.c
		c.a = a
		Art.text(self, Vector2(320, 116 + i * 18), x.s, 9, c, 1)
	if popups.size() > 0:
		_draw_popup(popups[0])
	if G.mode == "title" and G.main and G.main.busy != "":
		draw_rect(Rect2(0, 0, 640, 360), Color(0, 0, 0, 0.7))
		Art.text(self, Vector2(320, 184), G.main.busy, 14, Color("ffe14d"), 1, true, true)


func _draw_menu() -> void:
	var r := _menu_rect()
	if menu.kind == "title":
		Art.panel(self, r, Color(0.05, 0.1, 0.18, 0.88), Color("ffc93c"))
	else:
		draw_rect(Rect2(0, 0, 640, 360), Color(0, 0, 0, 0.35))
		Art.panel(self, r)
		Art.text(self, r.position + Vector2(12, 20), menu.title, 15 if big() else 13, Color("ffe14d"), 0, true, true)
		var cr := _close_rect()
		Art.text(self, Vector2(cr.position.x - 8, r.position.y + 20), G.money_str(G.money), 13 if big() else 11, Color("8ef04a"), 2, true, true)
		draw_rect(cr, Color("a83a3a"))
		Art.text(self, cr.position + Vector2(cr.size.x / 2, cr.size.y - 4), "X", 14 if big() else 10, Color.WHITE, 1, false, true)
	var vis := _vis_rows()
	var bg := big()
	var ty := 17.0 if bg else 12.0
	for i in range(menu.scroll, mini(rows_cache.size(), menu.scroll + vis)):
		var row: Dictionary = rows_cache[i]
		var rr := _row_rect(i)
		var col: Color = row.get("c", Color.WHITE)
		if row.get("hdr", false):
			if str(row.t) != "":
				var hs := 11 if bg else 9
				Art.text(self, rr.position + Vector2(0, ty), row.t, hs, Color("8fd3ff"), 0, true, true)
				draw_line(rr.position + Vector2(Art.width(row.t, hs, true) + 6, ty - 4), rr.position + Vector2(rr.size.x, ty - 4), Color(0.56, 0.83, 1, 0.3), 1.0)
			continue
		var sel: bool = i == menu.sel
		var ok: bool = row.get("ok", true)
		if sel:
			draw_rect(rr, Color(1, 0.85, 0.3, 0.22))
			draw_rect(rr, Color(1, 0.85, 0.3, 0.7), false, 1.0)
		if not ok and row.get("f") != null:
			col = col.darkened(0.45)
		var size := (15 if bg else 12) if menu.kind == "title" else (12 if bg else 10)
		if menu.kind == "title":
			Art.text(self, rr.position + Vector2(rr.size.x / 2, ty + 1), row.t, size, col if not sel else Color("ffe14d"), 1, true, true)
		else:
			Art.text(self, rr.position + Vector2(4, ty), row.t, size, col)
		var rt: String = row.get("r", "")
		if rt != "":
			var rc := Color("8ef04a") if ok else Color("ff8f6a")
			if row.get("f") == null or not row.has("ok"):
				rc = Color("c8d6e5")
			Art.text(self, rr.position + Vector2(rr.size.x - 4, ty), rt, 12 if bg else 10, rc, 2)
	# scroll bar
	if rows_cache.size() > vis:
		var bar_h := (r.size.y - 80) * vis / rows_cache.size()
		var bar_y: float = r.position.y + 30 + (r.size.y - 80 - bar_h) * menu.scroll / maxf(1.0, rows_cache.size() - vis)
		draw_rect(Rect2(r.end.x - 6, bar_y, 3, bar_h), Color(1, 1, 1, 0.3))
	# description
	if menu.kind != "title":
		draw_line(Vector2(r.position.x + 8, r.end.y - 50), Vector2(r.end.x - 8, r.end.y - 50), Color(0.56, 0.83, 1, 0.3), 1.0)
		if menu.sel >= 0 and menu.sel < rows_cache.size():
			var d: String = rows_cache[menu.sel].get("d", "")
			var ds := 10 if bg else 9
			var lines := Art.wrap(d, r.size.x - 24, ds)
			for k in mini(2, lines.size()):
				Art.text(self, Vector2(r.position.x + 12, r.end.y - 35 + k * (13 if bg else 12)), lines[k], ds, Color("c8d6e5"))
		var hint := "Tap to choose   Drag to scroll   Tap X to close" if touch_on() else "Up/Down choose   Enter buy (hold to repeat)   Esc back"
		Art.text(self, Vector2(r.position.x + r.size.x / 2, r.end.y - 6), hint, 8, Color("7d8ca3"), 1)


func _draw_popup(p: Dictionary) -> void:
	draw_rect(Rect2(0, 0, 640, 360), Color(0, 0, 0, 0.5))
	var lines: Array = []
	for l in p.lines:
		lines.append_array(Art.wrap(str(l), 380, 10))
	var h := 70.0 + lines.size() * 14
	var r := Rect2(120, 180 - h / 2, 400, h)
	Art.panel(self, r, Color("16243a"), p.c)
	Art.text(self, Vector2(320, r.position.y + 24), p.title, 15, p.c, 1, true, true)
	for i in lines.size():
		Art.text(self, Vector2(320, r.position.y + 46 + i * 14), lines[i], 10, Color.WHITE, 1)
	if popup_t > 0.35:
		Art.text(self, Vector2(320, r.end.y - 10), "Tap / Enter to continue", 8, Color(1, 1, 1, 0.75 + 0.25 * sin(t * 4.0)), 1)


# ---------------------------------------------------------------- HUD
func _draw_hud() -> void:
	var pl: Node2D = G.play
	# money panel
	draw_rect(Rect2(4, 4, 178, 74), Color(0.03, 0.07, 0.13, 0.75))
	draw_rect(Rect2(4, 4, 178, 74), Color(0.56, 0.83, 1, 0.4), false, 1.0)
	Art.text(self, Vector2(10, 21), G.money_str(G.money), 15, Color("8ef04a"), 0, true, true)
	var rr := G.rig_rate_total()
	if rr > 0.0:
		Art.text(self, Vector2(176, 20), "+%s/s" % G.money_str(rr), 9, Color("4fd86a"), 2)
	var fuel_f := G.fuel / G.max_fuel()
	var low := fuel_f < 0.2 and fmod(t, 0.6) < 0.3
	Art.text(self, Vector2(10, 37), "FUEL", 7, Color("ffc93c") if not low else Color("ff4d4d"))
	Art.bar(self, Rect2(40, 31, 100, 6), fuel_f, Color("ffc93c") if not low else Color("ff4d4d"))
	Art.text(self, Vector2(176, 37), "%d" % int(ceil(G.fuel)), 8, Color.WHITE, 2)
	var hp_f := G.hp / G.max_hp()
	Art.text(self, Vector2(10, 49), "HULL", 7, Color("4fd86a"))
	Art.bar(self, Rect2(40, 43, 100, 6), hp_f, Color("4fd86a").lerp(Color("ff4d4d"), 1.0 - hp_f))
	Art.text(self, Vector2(176, 49), "%d" % int(ceil(G.hp)), 8, Color.WHITE, 2)
	var cg := float(G.cargo_count()) / G.cargo_cap()
	Art.text(self, Vector2(10, 61), "CARGO", 7, Color("8fd3ff"))
	Art.bar(self, Rect2(40, 55, 100, 6), cg, Color("8fd3ff") if cg < 1.0 else Color("ff8f6a"))
	Art.text(self, Vector2(176, 61), "%d/%d" % [G.cargo_count(), G.cargo_cap()], 8, Color.WHITE, 2)
	Art.text(self, Vector2(10, 73), "worth " + G.money_str(G.cargo_value()), 7, Color("c8d6e5"))
	# depth
	var lname: String = "Surface" if pl.row <= G.SURFACE else ("Ocean" if pl.in_water else G.LAYERS[pl.layer].name)
	Art.text(self, Vector2(8, 92), "%dm  %s" % [pl.depth_m(), lname], 9, Color.WHITE)
	if pl.heat_level > 0.0 and pl.row > 30:
		Art.text(self, Vector2(8, 106), "TOO HOT! Radiator Lv %d needed" % int(G.LAYERS[pl.layer].heat), 9, Color("ff6a1a") if fmod(t, 0.5) < 0.3 else Color("ffd23f"), 0, true, true)
	elif pl.in_lava:
		Art.text(self, Vector2(8, 106), "LAVA!", 10, Color("ff6a1a"), 0, true, true)
	# boss health
	var f: Node2D = G.main.fight
	if f.boss_active():
		var b: Dictionary = f.boss
		var info: Dictionary = G.BOSSES[int(b.i)]
		var br := Rect2(200, 8, 240, 10)
		Art.text(self, Vector2(320, 30 + br.size.y), info.name, 11, info.col.lightened(0.3), 1, true, true)
		draw_rect(br.grow(2), Color(0, 0, 0, 0.7))
		draw_rect(Rect2(br.position, Vector2(br.size.x * clampf(float(b.hp) / float(b.max), 0.0, 1.0), br.size.y)), Color("ff4d4d") if float(b.hp) < float(b.max) * 0.5 else info.col)
		draw_rect(br.grow(2), Color(1, 1, 1, 0.6), false, 1.0)
	# minimap
	_draw_minimap(Rect2(532, 6, 102, 74))
	for b in [["MAP" if touch_on() else "MAP (M)", _top_btn(0)], ["MENU", _top_btn(1)]]:
		draw_rect(b[1], Color(0.03, 0.07, 0.13, 0.8))
		draw_rect(b[1], Color(0.56, 0.83, 1, 0.5), false, 1.0)
		Art.text(self, b[1].position + Vector2(b[1].size.x / 2, b[1].size.y - 4), b[0], 9 if big() else 7, Color.WHITE, 1)
	# item slots
	for i in 6:
		var r := _slot_rect(i)
		draw_rect(r, Color(0.03, 0.07, 0.13, 0.75))
		draw_rect(r, Color(0.56, 0.83, 1, 0.4), false, 1.0)
		var n := 0
		var col := Color.WHITE
		var key := ""
		if i < 5:
			var k: String = G.ITEM_ORDER[i]
			n = int(G.items.get(k, 0))
			col = G.ITEMS[k].col
			key = G.ITEMS[k].key
			_item_icon(k, r.get_center() + Vector2(0, -1), col if n > 0 else col.darkened(0.6))
		else:
			n = G.rig_kits
			key = "R"
			col = Color("4fd86a")
			var c := r.get_center()
			draw_line(c + Vector2(-6, 6), c + Vector2(0, -6), col if n > 0 else col.darkened(0.6), 2.0)
			draw_line(c + Vector2(6, 6), c + Vector2(0, -6), col if n > 0 else col.darkened(0.6), 2.0)
		Art.text(self, r.position + Vector2(3, 9), key, 7, Color("c8d6e5"))
		Art.text(self, r.end - Vector2(3, 3), str(n), 8, Color.WHITE if n > 0 else Color("7d8ca3"), 2)
	# prompt
	if pl.prompt != "":
		var s: String = ("Tap USE: " if touch_on() else "[E] ") + pl.prompt
		var w := Art.width(s, 10) + 16
		draw_rect(Rect2(320 - w / 2, 298, w, 18), Color(0, 0, 0, 0.6))
		Art.text(self, Vector2(320, 311), s, 10, Color("ffe14d"), 1)


func _item_icon(k: String, c: Vector2, col: Color) -> void:
	match k:
		"dynamite":
			draw_rect(Rect2(c.x - 2, c.y - 5, 4, 10), col)
			draw_line(c + Vector2(0, -5), c + Vector2(3, -8), Color("ffd23f"), 1.0)
		"repair":
			draw_rect(Rect2(c.x - 5, c.y - 1.5, 10, 3), col)
			draw_rect(Rect2(c.x - 1.5, c.y - 5, 3, 10), col)
		"fuelcan":
			draw_rect(Rect2(c.x - 4, c.y - 4, 8, 9), col)
			draw_rect(Rect2(c.x + 1, c.y - 7, 3, 3), col)
		"beacon":
			draw_circle(c, 4, col)
			draw_arc(c, 7, -2.4, -0.7, 8, col, 1.0)
		"pulse":
			draw_arc(c, 3, 0, TAU, 12, col, 1.5)
			draw_arc(c, 6.5, 0, TAU, 16, col, 1.0)


func _draw_minimap(r: Rect2) -> void:
	var w: Node2D = G.world
	if w.map_tex == null:
		return
	draw_rect(r.grow(1), Color(0.56, 0.83, 1, 0.5))
	draw_rect(r, Color(0, 0, 0, 0.85))
	var pc: Vector2 = G.play.pos / 16.0
	var tw := r.size.x / 2.0
	var th := r.size.y / 2.0
	var sx := clampf(pc.x - tw / 2, 0, G.W - tw)
	var sy := clampf(pc.y - th / 2, 0, G.H - th)
	draw_texture_rect_region(w.map_tex, r, Rect2(sx, sy, tw, th))
	var pp := r.position + (pc - Vector2(sx, sy)) * 2.0
	if fmod(t, 0.6) < 0.4:
		draw_rect(Rect2(pp - Vector2(2, 2), Vector2(4, 4)), Color.WHITE)
	for rg in G.rigs:
		var q := r.position + (Vector2(int(rg.x), int(rg.y)) - Vector2(sx, sy)) * 2.0
		if r.has_point(q):
			draw_rect(Rect2(q - Vector2(1.5, 1.5), Vector2(3, 3)), Color("4fd86a"))


func _draw_map() -> void:
	var w: Node2D = G.world
	draw_rect(Rect2(0, 0, 640, 360), Color(0.02, 0.03, 0.06, 0.96))
	var vis_rows := 160.0
	map_top = clampf(map_top, -10.0, G.H - vis_rows + 4)
	var area := Rect2(20, 20, 400, 320)
	draw_rect(area.grow(2), Color(0.56, 0.83, 1, 0.5))
	draw_rect(area, Color.BLACK)
	var top := maxf(0.0, map_top)
	var off := (top - map_top) * 2.0
	draw_texture_rect_region(w.map_tex, Rect2(area.position.x, area.position.y + off, 400, 320 - off), Rect2(0, top, 200, vis_rows - (top - map_top)))
	var to_scr := func(tx: float, ty: float) -> Vector2: return area.position + Vector2(tx * 2.0, (ty - map_top) * 2.0)
	# markers
	var hq: Vector2 = to_scr.call(G.HQ_X, G.SURFACE)
	if area.has_point(hq):
		Art.text(self, hq + Vector2(0, -4), "HQ", 8, Color("ffe14d"), 1)
	for o in w.outposts:
		var i: int = o.i
		var seen_it: bool = w.seen[int(o.y) * G.W + int(o.x0) + 7] == 1
		if not seen_it and not G.outposts_done.has(i):
			continue
		var p: Vector2 = to_scr.call(int(o.x0) + 7, int(o.y))
		if area.has_point(p):
			draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), Color("ffe14d") if G.outposts_done.has(i) else Color("888888"))
			Art.text(self, p + Vector2(0, -5), o.name, 7, Color.WHITE, 1)
	for i in w.miners.size():
		var m: Vector2i = w.miners[i]
		if G.miners_done.has(i) or w.seen[m.y * G.W + m.x] == 0:
			continue
		var p: Vector2 = to_scr.call(m.x, m.y)
		if area.has_point(p):
			Art.text(self, p + Vector2(0, 3), "!", 9, Color("ff6b6b"), 1, true, true)
	for rg in G.rigs:
		var p: Vector2 = to_scr.call(int(rg.x), int(rg.y))
		if area.has_point(p):
			draw_rect(Rect2(p - Vector2(2, 2), Vector2(4, 4)), Color("4fd86a"))
	for l in w.lairs:
		if G.layer_of(int(l.cy)) > G.deepest + 1:
			continue
		var p: Vector2 = to_scr.call(int(l.cx), int(l.cy))
		if area.has_point(p):
			var done := G.bosses_done.has(int(l.i))
			draw_circle(p, 5, Color("e8e2d0") if not done else Color("666666"))
			draw_rect(Rect2(p.x - 1, p.y - 1, 2, 2), Color.BLACK)
			Art.text(self, p + Vector2(0, -7), G.BOSSES[int(l.i)].name if not done else "(beaten)", 7, Color("ff8f6a") if not done else Color("888888"), 1)
	var pp: Vector2 = to_scr.call(G.play.pos.x / 16.0, G.play.pos.y / 16.0)
	if area.has_point(pp):
		draw_circle(pp, 3.5 + sin(t * 6.0), Color.WHITE)
		draw_circle(pp, 2.0, G.PAINTS[G.paint].a)
	# legend
	var lx := 432.0
	Art.text(self, Vector2(lx, 36), "MAP", 16, Color("ffe14d"), 0, true, true)
	var ly := 56.0
	for i in G.LAYERS.size():
		var L: Dictionary = G.LAYERS[i]
		var reached := i <= G.deepest
		draw_rect(Rect2(lx, ly - 7, 8, 8), L.col if reached else Color("333333"))
		Art.text(self, Vector2(lx + 12, ly), (L.name if reached else "???") + "  %dm" % ((int(L.top) - G.SURFACE) * 2 if i > 0 else 0), 8, Color.WHITE if reached else Color("666666"))
		ly += 14
	ly += 6
	for leg in [[Color.WHITE, "You"], [Color("4fd86a"), "Your rigs"], [Color("ffe14d"), "Outpost"], [Color("ff6b6b"), "! Stranded miner"], [Color("ffd23f"), "Treasure"], [Color("ff6bd6"), "Artifact"], [Color("e8e2d0"), "Boss lair"]]:
		draw_rect(Rect2(lx, ly - 7, 8, 8), leg[0])
		Art.text(self, Vector2(lx + 12, ly), leg[1], 8, Color("c8d6e5"))
		ly += 13
	Art.text(self, Vector2(lx, 300), "Up/Down or drag to scroll", 8, Color("7d8ca3"))
	Art.text(self, Vector2(lx, 314), "Miners rescued: %d/8" % G.miners_done.size(), 8, Color("c8d6e5"))
	Art.text(self, Vector2(lx, 328), "Artifacts: %d/12" % G.artifacts.size(), 8, Color("c8d6e5"))
	draw_rect(Rect2(560, 8, 72, 20), Color("a83a3a"))
	Art.text(self, Vector2(596, 22), "CLOSE", 9, Color.WHITE, 1, false, true)


# ---------------------------------------------------------------- title screen
func _draw_title() -> void:
	# sky + sea
	for i in 12:
		var f := i / 12.0
		draw_rect(Rect2(0, f * 140, 640, 12), Color("3d8fd6").lerp(Color("bfe9ff"), f))
	draw_circle(Vector2(520, 50), 26, Color("fff6c4"))
	for k in 5:
		var cx := fmod(k * 173.0 + t * (6.0 + k), 800.0) - 80.0
		for j in 3:
			draw_circle(Vector2(cx + j * 13, 30 + (k % 3) * 20), 9 + (j % 2) * 3, Color(1, 1, 1, 0.85))
	for i in 22:
		var f := i / 22.0
		draw_rect(Rect2(0, 140 + f * 220, 640, 11), Color("2f8fd0").lerp(Color("071a3a"), f))
	var pts := PackedVector2Array()
	for x in range(0, 650, 8):
		pts.append(Vector2(x, 140 + sin(x * 0.05 + t * 2.0) * 2.0))
	draw_polyline(pts, Color(1, 1, 1, 0.7), 2.0)
	# seabed
	var sb := PackedVector2Array([Vector2(0, 360)])
	for x in range(0, 650, 20):
		sb.append(Vector2(x, 320 + sin(x * 0.02) * 10.0))
	sb.append(Vector2(640, 360))
	draw_colored_polygon(sb, Color("6b5434"))
	for k in 14:
		var bx := 20.0 + k * 47.0
		var prev := Vector2(bx, 330)
		for s in 6:
			var f := (s + 1) / 6.0
			var p := Vector2(bx, 330) + Vector2(sin(t * 1.5 + k + f * 3.0) * 6.0 * f, -50.0 * f)
			draw_line(prev, p, Color("2f9a55"), 3.0)
			prev = p
	# platform
	draw_rect(Rect2(150, 128, 340, 10), Color("6b7a8c"))
	for x in range(150, 490, 16):
		draw_rect(Rect2(x, 128, 8, 4), Color("ffc93c"))
	for x in [170, 300, 460]:
		draw_rect(Rect2(x, 138, 8, 190), Color("4a5666"))
	draw_rect(Rect2(474, 40, 6, 88), Color("ffc93c"))
	draw_line(Vector2(477, 42), Vector2(420, 50), Color("ffc93c"), 3.0)
	# the pod diving
	var pod_y := 200.0 + sin(t * 1.2) * 20.0
	var pod_x := 110.0 + sin(t * 0.7) * 30.0
	Art.draw_pod(self, Vector2(pod_x, pod_y), 1, Vector2i(0, 1), G.paint, t, false, true, 2.0)
	if G.pet_active >= 0 and G.pet_active < G.PETS.size():
		var pd: Dictionary = G.PETS[G.pet_active]
		Art.draw_pet(self, pd.kind, Vector2(pod_x - 34, pod_y - 26 + sin(t * 3.0) * 4.0), pd.col, t, 1, 2.0)
	for k in 6:
		var by := fmod(t * 40.0 + k * 30.0, 160.0)
		draw_arc(Vector2(pod_x - 4 + sin(t + k) * 6.0, pod_y - 20 - by), 2.0, 0, TAU, 8, Color(1, 1, 1, 0.5 * (1.0 - by / 160.0)), 1.0)
	# a rig on the seabed, pumping money
	var rp := Vector2(540, 322)
	draw_line(rp + Vector2(-12, 0), rp + Vector2(0, -26), Color("ffc93c"), 3.0)
	draw_line(rp + Vector2(12, 0), rp + Vector2(0, -26), Color("ffc93c"), 3.0)
	draw_rect(Rect2(rp.x - 2, rp.y - 22 + sin(t * 6.0) * 3.0, 4, 22), Color("8a8a96"))
	draw_circle(rp + Vector2(0, -28), 3, Color("4fd86a") if fmod(t, 1.0) < 0.5 else Color("1e7a3a"))
	var cy := fmod(t * 30.0, 90.0)
	Art.text(self, rp + Vector2(10, -34 - cy), "+$", 10, Color(0.56, 0.94, 0.29, 1.0 - cy / 90.0), 1, true, true)
	# logo
	Art.text(self, Vector2(320, 74), "DEEP SEA", 34, Color("ffe14d"), 1, true, true)
	Art.text(self, Vector2(320, 108), "DRILL CO.", 30, Color("ff8a5c"), 1, true, true)
	Art.text(self, Vector2(320, 124), "dig deep - build rigs - get rich (even while you sleep)", 9, Color("1b2a3a"), 1, false)
	Art.text(self, Vector2(634, 354), "v" + G.VERSION, 8, Color(1, 1, 1, 0.6), 2)
	if G.has_save() and G.lifetime > 0.0:
		Art.text(self, Vector2(6, 354), "Shares: %d" % G.shares, 8, Color(1, 1, 1, 0.6))
