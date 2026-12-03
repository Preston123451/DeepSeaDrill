extends Node
## Tiny synth: makes every sound effect and the music at runtime. Music is built a little
## each frame so the game never freezes while it's generating (important on phones/web).

const RATE := 16000
var sounds := {}
var players: Array = []
var music: AudioStreamPlayer
var drill_player: AudioStreamPlayer
var sfx_vol := 0.8
var music_vol := 0.5
var songs := {}           # name -> AudioStreamWAV
var want_song := ""
var building := {}        # name -> {buf, i, spec}
var next_player := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	music = AudioStreamPlayer.new()
	add_child(music)
	drill_player = AudioStreamPlayer.new()
	add_child(drill_player)
	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	_make_sounds()


func set_volumes(m: float, s: float) -> void:
	music_vol = m
	sfx_vol = s
	music.volume_db = linear_to_db(maxf(0.0001, m * 0.6))
	drill_player.volume_db = linear_to_db(maxf(0.0001, s * 0.35))
	for p in players:
		p.volume_db = linear_to_db(maxf(0.0001, s * 0.7))


func play(name: String, pitch: float = 1.0) -> void:
	if not sounds.has(name) or sfx_vol <= 0.001:
		return
	var p: AudioStreamPlayer = players[next_player]
	next_player = (next_player + 1) % players.size()
	p.stream = sounds[name]
	p.pitch_scale = pitch * randf_range(0.97, 1.03)
	p.play()


func drill(on: bool, pitch: float = 1.0) -> void:
	if on:
		drill_player.pitch_scale = pitch
		if not drill_player.playing:
			drill_player.play()
	elif drill_player.playing:
		drill_player.stop()


# ---------------------------------------------------------------- synth helpers
func _wav(buf: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	return w


func _osc(wave: String, ph: float) -> float:
	var p := ph - floorf(ph)
	match wave:
		"square":
			return 1.0 if p < 0.5 else -1.0
		"pulse":
			return 1.0 if p < 0.25 else -1.0
		"tri":
			return 4.0 * absf(p - 0.5) - 1.0
		"saw":
			return 2.0 * p - 1.0
		"noise":
			return randf() * 2.0 - 1.0
	return sin(ph * TAU)


func _tone(buf: PackedFloat32Array, start: float, dur: float, f0: float, f1: float, wave: String, vol: float, decay: float = 4.0) -> void:
	var s := int(start * RATE)
	var n := int(dur * RATE)
	var ph := 0.0
	for i in n:
		if s + i >= buf.size():
			break
		var k := float(i) / n
		var f := lerpf(f0, f1, k)
		ph += f / RATE
		var env := exp(-k * decay) * minf(1.0, i / 80.0)
		buf[s + i] += _osc(wave, ph) * vol * env


func _make(dur: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(dur * RATE))
	return b


func _make_sounds() -> void:
	var b: PackedFloat32Array
	b = _make(0.12); _tone(b, 0, 0.12, 180, 90, "noise", 0.5, 6); _tone(b, 0, 0.1, 110, 70, "square", 0.25, 5); sounds["dig"] = _wav(b, false)
	b = _make(0.25); _tone(b, 0, 0.08, 880, 880, "square", 0.25, 2); _tone(b, 0.07, 0.18, 1320, 1320, "square", 0.25, 5); sounds["ore"] = _wav(b, false)
	b = _make(0.5)
	for i in 4:
		_tone(b, i * 0.07, 0.25, 990 + i * 220, 990 + i * 220, "square", 0.18, 5)
	sounds["coin"] = _wav(b, false)
	b = _make(0.35)
	for i in 3:
		_tone(b, i * 0.08, 0.2, 440 * pow(1.26, i), 440 * pow(1.26, i), "pulse", 0.25, 4)
	sounds["buy"] = _wav(b, false)
	b = _make(0.25); _tone(b, 0, 0.25, 160, 60, "saw", 0.45, 4); _tone(b, 0, 0.2, 300, 100, "noise", 0.3, 5); sounds["hurt"] = _wav(b, false)
	b = _make(0.9); _tone(b, 0, 0.9, 120, 30, "noise", 0.9, 5); _tone(b, 0, 0.5, 80, 30, "square", 0.4, 4); sounds["boom"] = _wav(b, false)
	b = _make(0.4); _tone(b, 0, 0.15, 220, 220, "square", 0.3, 3); _tone(b, 0.12, 0.2, 330, 330, "square", 0.3, 3); _tone(b, 0, 0.3, 900, 200, "noise", 0.15, 8); sounds["rig"] = _wav(b, false)
	b = _make(1.2)
	var notes := [523.0, 659.0, 784.0, 1047.0, 784.0, 1047.0]
	for i in notes.size():
		_tone(b, i * 0.12, 0.35, notes[i], notes[i], "square", 0.2, 3)
		_tone(b, i * 0.12, 0.35, notes[i] / 2, notes[i] / 2, "tri", 0.25, 3)
	sounds["fanfare"] = _wav(b, false)
	b = _make(0.2); _tone(b, 0, 0.2, 120, 110, "square", 0.3, 2); sounds["error"] = _wav(b, false)
	b = _make(0.05); _tone(b, 0, 0.05, 1200, 1100, "square", 0.15, 6); sounds["click"] = _wav(b, false)
	b = _make(0.5); _tone(b, 0, 0.5, 600, 100, "noise", 0.4, 5); sounds["splash"] = _wav(b, false)
	b = _make(0.6); _tone(b, 0, 0.6, 200, 1600, "sine", 0.5, 3); _tone(b, 0, 0.6, 205, 1650, "tri", 0.3, 3); sounds["pulse"] = _wav(b, false)
	b = _make(0.6)
	for i in 5:
		_tone(b, i * 0.06, 0.3, 700 + i * 180, 700 + i * 180, "tri", 0.3, 4)
	sounds["chest"] = _wav(b, false)
	b = _make(0.6); _tone(b, 0, 0.15, 784, 784, "square", 0.2, 2); _tone(b, 0.12, 0.15, 988, 988, "square", 0.2, 2); _tone(b, 0.24, 0.35, 1319, 1319, "square", 0.22, 3); sounds["ach"] = _wav(b, false)
	b = _make(0.15); _tone(b, 0, 0.15, 300, 500, "tri", 0.3, 3); sounds["bump"] = _wav(b, false)
	b = _make(0.7); _tone(b, 0, 0.7, 200, 1400, "sine", 0.35, 1); _tone(b, 0.1, 0.6, 400, 2000, "tri", 0.2, 2); sounds["warp"] = _wav(b, false)
	b = _make(0.3); _tone(b, 0, 0.3, 880, 440, "pulse", 0.2, 3); sounds["warn"] = _wav(b, false)
	b = _make(0.18); _tone(b, 0, 0.18, 500, 140, "noise", 0.35, 6); _tone(b, 0, 0.12, 320, 120, "square", 0.18, 5); sounds["shoot"] = _wav(b, false)
	b = _make(1.0); _tone(b, 0, 1.0, 90, 50, "saw", 0.5, 2); _tone(b, 0, 0.9, 140, 70, "square", 0.25, 3); _tone(b, 0, 1.0, 300, 80, "noise", 0.25, 3); sounds["roar"] = _wav(b, false)
	b = _make(0.12); _tone(b, 0, 0.12, 1800, 600, "square", 0.12, 5); _tone(b, 0, 0.1, 2400, 900, "noise", 0.08, 6); sounds["zap"] = _wav(b, false)
	b = _make(0.8)
	for i in 4:
		_tone(b, i * 0.1, 0.3, 660 * pow(1.19, i), 700 * pow(1.19, i), "tri", 0.3, 3)
	_tone(b, 0, 0.12, 300, 200, "noise", 0.3, 8)
	sounds["hatch"] = _wav(b, false)
	# drill loop
	b = _make(0.4)
	for i in b.size():
		var tt := float(i) / RATE
		b[i] = (_osc("saw", tt * 95.0) * 0.25 + _osc("square", tt * 190.0) * 0.08 + (randf() * 2.0 - 1.0) * 0.18) * (0.8 + 0.2 * sin(tt * TAU * 20.0))
	drill_player.stream = _wav(b, true)


# ---------------------------------------------------------------- music
const SONGS := {
	"surface": {"bpm": 104, "root": 57, "prog": [0, 5, 3, 4, 0, 5, 3, 7], "scale": [0, 2, 4, 7, 9], "bass": "tri", "lead": "pulse", "pad": 0.06},
	"deep": {"bpm": 76, "root": 45, "prog": [0, 0, 3, -2, 0, 0, 5, 3], "scale": [0, 3, 5, 7, 10], "bass": "tri", "lead": "tri", "pad": 0.09},
	"hot": {"bpm": 92, "root": 52, "prog": [0, 1, 0, -2, 0, 1, 3, 1], "scale": [0, 1, 4, 5, 7], "bass": "square", "lead": "pulse", "pad": 0.05},
	"boss": {"bpm": 140, "root": 45, "prog": [0, 0, 1, -2, 0, 0, 3, 1], "scale": [0, 1, 3, 5, 7], "bass": "saw", "lead": "square", "pad": 0.04},
	"void": {"bpm": 64, "root": 50, "prog": [0, 6, 4, 6, 0, 6, 3, 1], "scale": [0, 2, 3, 6, 7], "bass": "sine", "lead": "sine", "pad": 0.11},
}


func want(name: String) -> void:
	if name == want_song:
		return
	want_song = name
	if songs.has(name):
		_start(name)
	else:
		prebuild(name)


## Starts building a song in the background so it's ready when it's needed.
func prebuild(name: String) -> void:
	if not songs.has(name) and not building.has(name):
		var spec: Dictionary = SONGS[name]
		var beat := 60.0 / float(spec.bpm)
		var dur: float = beat * 4.0 * spec.prog.size()
		var buf := PackedFloat32Array()
		buf.resize(int(dur * RATE))
		building[name] = {"buf": buf, "i": 0, "spec": spec, "beat": beat, "seed": hash(name)}


func _start(name: String) -> void:
	if music.stream == songs[name] and music.playing:
		return
	music.stream = songs[name]
	music.play()


func _mfreq(n: float) -> float:
	return 440.0 * pow(2.0, (n - 69.0) / 12.0)


func _process(_d: float) -> void:
	if building.is_empty():
		return
	var name: String = building.keys()[0]
	var job: Dictionary = building[name]
	var buf: PackedFloat32Array = job.buf
	var spec: Dictionary = job.spec
	var beat: float = job.beat
	var chunk := 6000
	var i0: int = job.i
	var i1 := mini(buf.size(), i0 + chunk)
	var bar_len := beat * 4.0
	var scale: Array = spec.scale
	for i in range(i0, i1):
		var t := float(i) / RATE
		var bar := int(t / bar_len)
		var root := float(spec.root) + float(spec.prog[bar % spec.prog.size()])
		var tb := fmod(t, bar_len)
		var b16 := int(tb / (beat / 2.0))
		var tn := fmod(tb, beat / 2.0)
		var v := 0.0
		# bass on beats
		var tbeat := fmod(tb, beat)
		v += _osc(spec.bass, t * _mfreq(root - 12.0)) * 0.22 * exp(-tbeat * 3.0)
		# pad chord
		var pad: float = spec.pad
		v += (sin(t * TAU * _mfreq(root)) + sin(t * TAU * _mfreq(root + scale[2])) + sin(t * TAU * _mfreq(root + scale[3]))) * pad
		# arpeggio
		var pattern := [0, 2, 3, 4, 3, 2, 1, 2]
		var deg: int = pattern[(b16 + bar) % pattern.size()]
		var note := root + 12.0 + float(scale[deg % scale.size()])
		v += _osc(spec.lead, t * _mfreq(note)) * 0.07 * exp(-tn * 6.0)
		# soft hat
		if b16 % 2 == 1 and tn < 0.03:
			v += (randf() * 2.0 - 1.0) * 0.03
		buf[i] = v * 0.8
	job.i = i1
	if i1 >= buf.size():
		# smooth the loop seam
		for k in 400:
			var f := float(k) / 400.0
			buf[k] *= f
			buf[buf.size() - 1 - k] *= f
		songs[name] = _wav(buf, true)
		building.erase(name)
		if want_song == name:
			_start(name)
