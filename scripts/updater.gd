extends Node2D
## Auto-updater for exported builds (Windows + Linux).
##
## Safety rules:
##  - Only runs on the title screen, before a save is loaded (nothing can be mid-save).
##  - Never edits save files. It only COPIES them into user://backups/ before updating.
##  - The download is checked (exact size, valid zip/tar, real executable) and the new version
##    is test-launched headless before anything is replaced. Any failure keeps the old version.
##  - The game file swap is a rename (old -> .old) + copy, rolled back if the copy fails.
##  - Never runs from source / the Godot editor, or in automated tests. Press X to skip.

const REPO := "Preston123451/DeepSeaDrill"
const API_URL := "https://api.github.com/repos/%s/releases/latest" % REPO
const KEEP_BACKUPS := 5

var state := ""          # "", checking, prompt, downloading, installing, failed
var status := ""
var latest_tag := ""
var asset: Dictionary = {}
var prompt_t := 0.0
var http: HTTPRequest
var t := 0.0
var skip := false


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 100
	_cleanup_after_update()


func enabled() -> bool:
	if not OS.has_feature("template"):
		return false   # running from source / the editor: never touch anything
	var args := OS.get_cmdline_user_args()
	if args.has("--autotest") or args.has("--no-update") or OS.get_cmdline_args().has("--no-update"):
		return false
	return OS.has_feature("windows") or OS.has_feature("linuxbsd")


func _api_url() -> String:
	for a in OS.get_cmdline_args():
		if a.begins_with("--update-url="):
			return a.substr(13)
	return API_URL


static func parse_version(s: String) -> Array:
	var clean := s.strip_edges().trim_prefix("v").trim_prefix("V")
	var out := []
	for p in clean.split("."):
		out.append(int(p) if p.is_valid_int() else 0)
	while out.size() < 3:
		out.append(0)
	return out


static func is_newer(remote: String, local: String) -> bool:
	var a := parse_version(remote)
	var b := parse_version(local)
	for i in 3:
		if a[i] != b[i]:
			return a[i] > b[i]
	return false


func _platform_suffix() -> String:
	return "-Windows.zip" if OS.has_feature("windows") else "-Linux.tar.gz"


# ================================================================== title-screen flow
## Called by the title screen. Returns when the title menu may continue
## (no update, skipped, failed, or no internet). On success the game restarts itself.
func run_title_flow() -> void:
	if not enabled():
		return
	state = "checking"
	status = "Checking for updates..."
	var info: Dictionary = await _fetch_latest()
	if info.is_empty():
		state = ""
		return
	latest_tag = str(info.get("tag_name", ""))
	if not is_newer(latest_tag, G.VERSION):
		state = ""
		return
	for a in info.get("assets", []):
		if str(a.get("name", "")).ends_with(_platform_suffix()):
			asset = a
	if asset.is_empty():
		state = ""
		return
	# a short countdown so players can skip with X
	state = "prompt"
	prompt_t = 4.0
	while prompt_t > 0.0:
		await get_tree().process_frame
		prompt_t -= get_process_delta_time()
		if Input.is_action_just_pressed("ui_cancel"):
			state = ""
			G.ui.toast("Update skipped. You can update next time you start the game.", Color("a898c0"))
			return
		if Input.is_action_just_pressed("ui_accept"):
			break
	var ok: bool = await _download_and_install()
	if not ok:
		state = "failed"
		var wait := 0.0
		while wait < 4.0:
			await get_tree().process_frame
			wait += get_process_delta_time()
			if wait > 0.5 and (Input.is_action_just_pressed("ui_accept") or Input.is_action_just_pressed("ui_cancel")):
				break
		state = ""


func _fetch_latest() -> Dictionary:
	http = HTTPRequest.new()
	http.timeout = 6.0
	add_child(http)
	var err := http.request(_api_url(), ["User-Agent: DeepSeaDrill-Updater", "Accept: application/vnd.github+json"])
	if err != OK:
		http.queue_free()
		return {}
	var res: Array = await http.request_completed
	http.queue_free()
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS or int(res[1]) != 200:
		return {}
	var d = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	return d if typeof(d) == TYPE_DICTIONARY else {}


# ================================================================== download + install
func _upd_dir() -> String:
	return ProjectSettings.globalize_path("user://update")


func _fail(why: String) -> bool:
	status = why
	push_warning("Updater: " + why)
	return false


func _download_and_install() -> bool:
	var dir := _upd_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var pkg := dir.path_join("download.pkg")
	if FileAccess.file_exists(pkg):
		DirAccess.remove_absolute(pkg)
	# ---- download
	state = "downloading"
	status = "Downloading %s..." % latest_tag
	http = HTTPRequest.new()
	http.download_file = pkg
	http.timeout = 300.0
	http.use_threads = true
	add_child(http)
	if http.request(str(asset.get("browser_download_url", "")), ["User-Agent: DeepSeaDrill-Updater"]) != OK:
		http.queue_free()
		return _fail("Couldn't start the download. Playing the current version.")
	var res: Array = await http.request_completed
	http.queue_free()
	http = null
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS or int(res[1]) != 200:
		return _fail("Download failed (no internet?). Playing the current version.")
	var expected := int(asset.get("size", -1))
	var got := 0
	var f := FileAccess.open(pkg, FileAccess.READ)
	if f:
		got = f.get_length()
		f.close()
	if expected <= 0 or got != expected:
		return _fail("The download was incomplete. Playing the current version.")
	# ---- unpack + verify
	state = "installing"
	status = "Checking the new version..."
	await get_tree().process_frame
	var new_exe := _extract(pkg, dir)
	if new_exe == "":
		return _fail("The download looks broken. Playing the current version.")
	if OS.has_feature("linuxbsd"):
		OS.execute("chmod", ["+x", new_exe])
	var test_out := []
	var code := OS.execute(new_exe, ["--headless", "--quit-after", "30", "--no-update"], test_out, true)
	if code != 0:
		return _fail("The new version didn't start correctly. Playing the current version.")
	# ---- back up saves (copies only)
	status = "Backing up your save..."
	await get_tree().process_frame
	if not _backup_saves():
		return _fail("Couldn't back up your save, so the update was cancelled to keep it safe.")
	# ---- swap the game file
	status = "Installing %s..." % latest_tag
	await get_tree().process_frame
	var exe := OS.get_executable_path()
	var old := exe + ".old"
	if FileAccess.file_exists(old):
		DirAccess.remove_absolute(old)
	if DirAccess.rename_absolute(exe, old) != OK:
		return _fail("Can't write to the game folder. Download %s from GitHub instead." % latest_tag)
	if DirAccess.copy_absolute(new_exe, exe) != OK or not _looks_like_exe(exe):
		if FileAccess.file_exists(exe):
			DirAccess.remove_absolute(exe)
		DirAccess.rename_absolute(old, exe)   # roll back
		return _fail("Install failed, so nothing was changed. Playing the current version.")
	if OS.has_feature("linuxbsd"):
		OS.execute("chmod", ["+x", exe])
	var m := FileAccess.open("user://update/just_updated.txt", FileAccess.WRITE)
	if m:
		m.store_string("%s|%s" % [G.VERSION, latest_tag.trim_prefix("v")])
		m.close()
	status = "Updated! Restarting..."
	await get_tree().create_timer(0.6).timeout
	var relaunch := []
	if DisplayServer.get_name() == "headless":
		relaunch.append("--headless")   # (only happens in automated tests)
	OS.create_process(exe, relaunch)
	get_tree().quit()
	return true


func _extract(pkg: String, dir: String) -> String:
	var out_dir := dir.path_join("new")
	_rm_tree(out_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	if OS.has_feature("windows"):
		var zr := ZIPReader.new()
		if zr.open(pkg) != OK:
			return ""
		var target := ""
		for p in zr.get_files():
			if p.get_file() == "DeepSeaDrill.exe":
				target = p
		if target == "":
			zr.close()
			return ""
		var bytes := zr.read_file(target)
		zr.close()
		var dest := out_dir.path_join("DeepSeaDrill.exe")
		var w := FileAccess.open(dest, FileAccess.WRITE)
		if w == null:
			return ""
		w.store_buffer(bytes)
		w.close()
		return dest if _looks_like_exe(dest) else ""
	var code := OS.execute("tar", ["xzf", pkg, "-C", out_dir])
	if code != 0:
		return ""
	var found := _find_file(out_dir, "DeepSeaDrill.x86_64")
	return found if found != "" and _looks_like_exe(found) else ""


func _looks_like_exe(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var size := f.get_length()
	var head := f.get_buffer(4)
	f.close()
	if size < 10 * 1024 * 1024:
		return false
	if OS.has_feature("windows"):
		return head.size() >= 2 and head[0] == 0x4D and head[1] == 0x5A          # "MZ"
	return head.size() == 4 and head[0] == 0x7F and head[1] == 0x45 and head[2] == 0x4C and head[3] == 0x46   # ELF


func _find_file(root: String, name: String) -> String:
	var d := DirAccess.open(root)
	if d == null:
		return ""
	for fn in d.get_files():
		if fn == name:
			return root.path_join(fn)
	for sub in d.get_directories():
		var r := _find_file(root.path_join(sub), name)
		if r != "":
			return r
	return ""


func _rm_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for fn in d.get_files():
		DirAccess.remove_absolute(path.path_join(fn))
	for sub in d.get_directories():
		_rm_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)


## Copies the save + its backup into user://backups/<time>_v<version>/. Never moves or edits them.
func _backup_saves() -> bool:
	var files := []
	for p in [G.SAVE_PATH, G.BACKUP_PATH, G.SETTINGS_PATH]:
		if FileAccess.file_exists(p):
			files.append(p)
	if files.is_empty():
		return true
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var bdir := "user://backups/%s_v%s" % [stamp, G.VERSION]
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(bdir)) != OK:
		return false
	for p in files:
		var dest: String = bdir.path_join(str(p).get_file())
		if DirAccess.copy_absolute(ProjectSettings.globalize_path(p), ProjectSettings.globalize_path(dest)) != OK:
			return false
		var a := FileAccess.get_file_as_bytes(p)
		var b := FileAccess.get_file_as_bytes(dest)
		if a != b:
			return false
	_prune_backups()
	return true


func _prune_backups() -> void:
	var d := DirAccess.open("user://backups")
	if d == null:
		return
	var dirs := Array(d.get_directories())
	dirs.sort()
	while dirs.size() > KEEP_BACKUPS:
		_rm_tree(ProjectSettings.globalize_path("user://backups".path_join(dirs.pop_front())))


func _cleanup_after_update() -> void:
	if not OS.has_feature("template") or OS.get_cmdline_args().has("--no-update"):
		return
	var old := OS.get_executable_path() + ".old"
	if FileAccess.file_exists(old):
		DirAccess.remove_absolute(old)   # may fail on Windows if the old one is still closing; retried next launch
	var marker := "user://update/just_updated.txt"
	if FileAccess.file_exists(marker):
		var parts := FileAccess.get_file_as_string(marker).split("|")
		_rm_tree(_upd_dir())
		if parts.size() == 2:
			just_updated = "Updated to v%s! Your save is safe." % parts[1]
	elif DirAccess.dir_exists_absolute(_upd_dir()):
		_rm_tree(_upd_dir())


var just_updated := ""


# ================================================================== drawing
func _process(delta: float) -> void:
	t += delta
	_web_update_check()
	if state != "":
		queue_redraw()
	elif visible:
		queue_redraw()


func _draw() -> void:
	if state == "" or state == "checking":
		if state == "checking":
			Art.text(self, Vector2(8, 340), "Checking for updates...", 8, Color(1, 1, 1, 0.5))
		return
	draw_rect(Rect2(0, 0, 640, 360), Color(0.07, 0.05, 0.1, 0.82))
	draw_rect(Rect2(110, 110, 420, 140), Color("fffaf0"))
	draw_rect(Rect2(114, 114, 412, 132), Color("2a1830"))
	match state:
		"prompt":
			Art.text(self, Vector2(320, 138), "NEW VERSION: %s!" % latest_tag, 16, Color("ffe066"), 1, true, true)
			Art.text(self, Vector2(320, 180), "Updating in %d...  Your save stays safe." % int(ceilf(prompt_t)), 12, Color("fffaf0"), 1)
			Art.text(self, Vector2(320, 215), "Enter = update now     Esc = skip", 12, Color("a898c0"), 1)
		"downloading":
			Art.text(self, Vector2(320, 142), status, 12, Color("ffe066"), 1, true, true)
			var p := 0.0
			if http and http.get_body_size() > 0:
				p = clampf(float(http.get_downloaded_bytes()) / float(http.get_body_size()), 0.0, 1.0)
			draw_rect(Rect2(150, 175, 340, 18), Color("1d1424"))
			draw_rect(Rect2(152, 177, 336 * p, 14), Color("ff5fa2"))
			Art.text(self, Vector2(320, 220), "%d%%" % int(p * 100.0), 12, Color("fffaf0"), 1)
		"installing":
			Art.text(self, Vector2(320, 160), status, 12, Color("ffe066"), 1, true, true)
			for i in 3:
				draw_circle(Vector2(300 + i * 20, 200), 5, Color("ff5fa2") if int(t * 4.0) % 3 == i else Color("6a4a7a"))
		"failed":
			Art.text(self, Vector2(320, 145), "UPDATE NOT INSTALLED", 12, Color("ff8f6a"), 1, true, true)
			var lines: Array = Art.wrap(status, 380, 9)
			for i in lines.size():
				Art.text(self, Vector2(320, 180 + i * 14), lines[i], 9, Color("fffaf0"), 1)
			Art.text(self, Vector2(320, 235), "Your save was not touched.", 9, Color("8ef04a"), 1)


# ------------------------------------------------------------------ web / phone auto-update (v1.4)
## The page sets window.__sprUpdate = 1 when a new version has taken over (see export_presets.cfg).
## We reload on the title screen, so nobody loses progress mid-game.
var _web_win: JavaScriptObject
var _web_told := false


func _web_update_check() -> void:
	if not OS.has_feature("web") or G.test_mode or Engine.get_process_frames() % 30 != 0:
		return
	if _web_win == null:
		_web_win = JavaScriptBridge.get_interface("window")
	if _web_win == null or int(_web_win.__sprUpdate) != 1:
		return
	if G.mode == "title":
		_web_win.__sprUpdate = 2
		JavaScriptBridge.eval("location.reload()")
	elif not _web_told and G.ui != null:
		_web_told = true
		G.ui.toast("New version ready! Go to the title screen (or reopen) to get it.", Color("8ef04a"))
