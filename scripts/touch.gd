extends Node2D
## On-screen controls for phones and tablets: a D-pad, FLY and USE buttons, and tappable item slots.

const PAD := Vector2(74, 282)
const PAD_R := 54.0
const FLY := Vector2(556, 296)
const USE := Vector2(604, 244)

var fingers := {}       # index -> {"kind": "pad"/"fly", "acts": []}
var held := {}          # action -> count
var pad_vec := Vector2.ZERO


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func active() -> bool:
	return G.ui != null and G.ui.touch_on() and G.mode == "play" and not G.ui.blocking()


func _input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch:
		if ev.pressed:
			if not active():
				return
			_press(ev.index, ev.position)
		else:
			_release(ev.index)
	elif ev is InputEventScreenDrag:
		if fingers.has(ev.index) and fingers[ev.index].kind == "pad":
			_set_pad(ev.index, ev.position)


func _press(i: int, p: Vector2) -> void:
	if p.distance_to(PAD) < PAD_R + 18:
		fingers[i] = {"kind": "pad", "acts": []}
		_set_pad(i, p)
		get_viewport().set_input_as_handled()
		return
	if p.distance_to(FLY) < 28:
		fingers[i] = {"kind": "fly", "acts": ["up"]}
		_hold("up", 1)
		get_viewport().set_input_as_handled()
		return
	if p.distance_to(USE) < 24:
		G.ui.hud_action("use")
		get_viewport().set_input_as_handled()
		return
	var hit: String = G.ui.hud_hit(p)
	if hit != "":
		G.ui.hud_action(hit)
		get_viewport().set_input_as_handled()


func _set_pad(i: int, p: Vector2) -> void:
	var v := p - PAD
	var acts := []
	if v.length() > 12.0:
		var n := v.normalized()
		if n.x > 0.38:
			acts.append("right")
		elif n.x < -0.38:
			acts.append("left")
		if n.y > 0.5:
			acts.append("down")
		elif n.y < -0.5:
			acts.append("up")
	pad_vec = v.limit_length(PAD_R * 0.6)
	var old: Array = fingers[i].acts
	for a in old:
		if not acts.has(a):
			_hold(a, -1)
	for a in acts:
		if not old.has(a):
			_hold(a, 1)
	fingers[i].acts = acts


func _release(i: int) -> void:
	if not fingers.has(i):
		return
	for a in fingers[i].acts:
		_hold(a, -1)
	if fingers[i].kind == "pad":
		pad_vec = Vector2.ZERO
	fingers.erase(i)


func _hold(a: String, d: int) -> void:
	held[a] = maxi(0, int(held.get(a, 0)) + d)
	if held[a] > 0:
		Input.action_press(a)
	else:
		Input.action_release(a)


func release_all() -> void:
	for i in fingers.keys():
		_release(i)


func _process(_d: float) -> void:
	if not active() and not fingers.is_empty():
		release_all()
	queue_redraw()


func _draw() -> void:
	if not active():
		return
	var a := 0.35
	draw_circle(PAD, PAD_R, Color(0, 0, 0, 0.25))
	draw_arc(PAD, PAD_R, 0, TAU, 40, Color(1, 1, 1, a), 2.0)
	for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var c: Vector2 = PAD + d * (PAD_R - 16)
		var perp := Vector2(-d.y, d.x)
		draw_colored_polygon(PackedVector2Array([c + d * 8, c - d * 4 + perp * 8, c - d * 4 - perp * 8]), Color(1, 1, 1, a + 0.15))
	draw_circle(PAD + pad_vec, 16, Color(1, 1, 1, 0.3))
	var fly_on := int(held.get("up", 0)) > 0
	draw_circle(FLY, 26, Color(1, 0.7, 0.3, 0.45 if fly_on else 0.25))
	draw_arc(FLY, 26, 0, TAU, 32, Color(1, 1, 1, a), 2.0)
	Art.text(self, FLY + Vector2(0, 4), "FLY", 11, Color.WHITE, 1, true, true)
	var has_prompt: bool = G.play.prompt != ""
	draw_circle(USE, 20, Color(1, 0.9, 0.3, 0.55) if has_prompt else Color(0, 0, 0, 0.25))
	draw_arc(USE, 20, 0, TAU, 32, Color(1, 1, 1, a), 2.0)
	Art.text(self, USE + Vector2(0, 4), "USE", 10, Color.WHITE, 1, true, true)
