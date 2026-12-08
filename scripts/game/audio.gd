extends Node
## All sound is synthesised at startup (no audio files): short SFX plus two ambient loops.

const RATE := 22050

var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _ambient_night: AudioStreamPlayer
var _ambient_day: AudioStreamPlayer
var _next := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 11
	_streams["bite"] = _make(0.16, func(t, i): return (_noise() * 0.7 + sin(TAU * 90.0 * t) * 0.8) * exp(-t * 32.0))
	_streams["crit"] = _make(0.32, func(t, i): return (_noise() * 0.8 + sin(TAU * (70.0 - t * 60.0) * t) * 1.0) * exp(-t * 14.0))
	_streams["coin"] = _make(0.35, func(t, i): return (sin(TAU * 1320.0 * t) * exp(-t * 10.0) + sin(TAU * 1760.0 * t) * exp(-maxf(t - 0.07, 0.0) * 9.0) * float(t > 0.07)) * 0.45)
	_streams["cast"] = _make(0.5, func(t, i): return sin(TAU * (300.0 + 1400.0 * t) * t) * (1.0 - t / 0.5) * (0.6 + 0.4 * sin(TAU * 18.0 * t)) * 0.5)
	_streams["heal"] = _make(0.6, func(t, i): return (sin(TAU * 660.0 * t) + sin(TAU * 990.0 * t) * 0.6 + sin(TAU * 1320.0 * t) * 0.3) * exp(-t * 5.0) * smoothstep(0.0, 0.05, t) * 0.35)
	_streams["death"] = _make(1.1, func(t, i): return (sin(TAU * (180.0 - t * 120.0) * t) * 0.7 + _noise() * 0.25 * exp(-t * 3.0)) * exp(-t * 2.5))
	_streams["bubble"] = _make(0.08, func(t, i): return sin(TAU * (500.0 + 6000.0 * t) * t) * exp(-t * 40.0) * 0.5)
	_streams["click"] = _make(0.05, func(t, i): return sin(TAU * 1800.0 * t) * exp(-t * 90.0) * 0.4)
	_streams["splash"] = _make(0.6, func(t, i): return _noise() * exp(-t * 7.0) * 0.6 * smoothstep(0.0, 0.02, t))
	_streams["power"] = _make(0.7, func(t, i): return (_noise() * 0.5 * sin(PI * t / 0.7) + sin(TAU * 110.0 * t) * exp(-t * 4.0)) * 0.6)
	_streams["thud"] = _make(0.35, func(t, i): return sin(TAU * (70.0 - t * 40.0) * t) * exp(-t * 9.0))
	_streams["chest"] = _make(1.2, func(t, i):
		var creak := sin(TAU * (90.0 + 20.0 * sin(TAU * 7.0 * t)) * t) * float(t < 0.55) * 0.5
		var chime := (sin(TAU * 880.0 * t) + sin(TAU * 1320.0 * t)) * exp(-maxf(t - 0.55, 0.0) * 4.0) * float(t >= 0.55) * 0.35
		return creak + chime)
	_streams["buy"] = _make(0.3, func(t, i): return (sin(TAU * 880.0 * t) * float(t < 0.12) + sin(TAU * 1175.0 * t) * float(t >= 0.12)) * exp(-t * 6.0) * 0.4)
	_streams["evolve"] = _arpeggio([523.0, 659.0, 784.0, 1047.0], 0.1, 0.9)
	_streams["victory"] = _arpeggio([392.0, 523.0, 659.0, 784.0, 1047.0], 0.18, 2.5)
	_streams["defeat"] = _arpeggio([392.0, 330.0, 262.0, 196.0], 0.35, 2.5)
	for i in 12:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_ambient_night = AudioStreamPlayer.new()
	_ambient_night.stream = _ambient(false)
	_ambient_night.volume_db = -80
	add_child(_ambient_night)
	_ambient_day = AudioStreamPlayer.new()
	_ambient_day.stream = _ambient(true)
	_ambient_day.volume_db = -80
	add_child(_ambient_day)
	_ambient_night.play()
	_ambient_day.play()


func play(name: String, volume_db := 0.0, pitch := 1.0) -> void:
	if not _streams.has(name):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[name]
	p.volume_db = volume_db
	p.pitch_scale = pitch * _rng.randf_range(0.94, 1.06)
	p.play()


## Crossfade the ambient bed: 1 = day pad, 0 = night drone.
func set_mood(day: float, time := 1.5) -> void:
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_ambient_day, "volume_db", lerpf(-60.0, -14.0, day), time)
	tw.tween_property(_ambient_night, "volume_db", lerpf(-60.0, -10.0, 1.0 - day), time)


func _noise() -> float:
	return _rng.randf_range(-1.0, 1.0)


func _make(length: float, f: Callable) -> AudioStreamWAV:
	var n := int(length * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / RATE
		var v := clampf(float(f.call(t, i)), -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 30000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	return s


func _arpeggio(notes: Array, step: float, length: float) -> AudioStreamWAV:
	return _make(length, func(t, i):
		var v := 0.0
		for k in notes.size():
			var st: float = k * step
			if t >= st:
				var tt: float = t - st
				v += (sin(TAU * notes[k] * tt) + 0.3 * sin(TAU * notes[k] * 2.0 * tt)) * exp(-tt * 2.2) * 0.25
		return v)


func _ambient(day: bool) -> AudioStreamWAV:
	var length := 8.0
	var s: AudioStreamWAV
	if day:
		# soft major pad with a slow plucked arpeggio
		var chord := [261.6, 329.6, 392.0, 523.3]
		s = _make(length, func(t, i):
			var v := 0.0
			for f in chord:
				v += sin(TAU * f * t + sin(TAU * 0.25 * t) * 0.5) * 0.06
			var beat := fmod(t, 1.0)
			var note: float = chord[int(t) % chord.size()] * 2.0
			v += sin(TAU * note * beat) * exp(-beat * 4.0) * 0.12
			return v * (0.8 + 0.2 * sin(TAU * t / length)))
	else:
		# low detuned drone with a slow swell and distant drips
		s = _make(length, func(t, i):
			var v := sin(TAU * 55.0 * t) * 0.22 + sin(TAU * 55.7 * t) * 0.18 + sin(TAU * 82.4 * t) * 0.1
			v *= 0.7 + 0.3 * sin(TAU * t / length)
			var drip := fmod(t * 0.75, 1.0)
			v += sin(TAU * (900.0 + 2000.0 * drip) * drip) * exp(-drip * 60.0) * 0.08 * float(int(t * 0.75) % 2 == 0)
			return v)
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_end = int(length * RATE)
	return s
