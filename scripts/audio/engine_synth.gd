class_name EngineSynth
extends Node3D
## The sound of the car's open V8, played from the loops of the physical
## model (V8Tables): read by crank angle and blended between the neighbouring
## revs and loads, so revs and throttle follow without steps. `running` starts
## the engine (the starter turns it over, it catches with a flare of revs) or
## stops it (it runs down and dies). The driver hears the two cylinder banks
## left and right; optionally positional (opponent): then it is mono and
## reaches the listener through SoundPropagation (travel time, exact Doppler).

const RATE := 32000.0
const OPPONENT_RATE := 22050.0
const BLOCK := 64            # samples between two looks at revs and load

var rpm := V8Model.IDLE_RPM  # 1/min (Drivetrain)
var load := 0.0              # 0..1 as the cylinders feel it
var overrun := false         # the car pushes the engine: it pops
var boost := false
var muted := false
var running := false
## How far left and right are apart: 1 looking ahead, 0 looking sideways.
var width := 1.0
var tables: V8Tables         # default: V8Tables.shared

const CRANK_TIME := 0.7      # s the starter turns the engine over
const CRANK_RPM := 220.0
const STARTER_HZ := 150.0    # whine of the starter motor
const RUN_DOWN := 0.5        # s time constant of the engine dying
const FLARE_RPM := 1800.0    # extra revs when it catches
const LOAD_TIME := 0.015     # s the cylinders take to follow the throttle
const BOOST_GAIN := 1.2
const OVERRUN_RPM := 2200.0  # it pops above this only
const POPS := 4.0            # per second

var _was_running := false
var _crank := 0.0            # s of starter left
var _life := 0.0             # 0 dead .. 1 running
var _flare := 0.0            # rev flare when it catches
var _phase_starter := 0.0
var _cycle := 0.0            # crank angle in engine cycles (720 deg)
var _rpm := 0.0              # at the end of the last block
var _load := 0.0
var _gain := 0.0
var _width := 1.0
var _pop_at := -1.0          # sample of the bang being played, -1 none
var _pop_gain := 0.0
var _pop_pitch := 1.0
var _starter := 0.0          # loudness of the starter motor

var _rate := RATE
var _player: Node
var _playback: AudioStreamGeneratorPlayback
var _propagation: SoundPropagation
var _job := SynthJob.new()


func setup(positional: bool, volume_db := 0.0) -> EngineSynth:
	_rate = OPPONENT_RATE if positional else RATE
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = _rate
	gen.buffer_length = 0.12
	if positional:
		var p3 := AudioStreamPlayer3D.new()
		p3.stream = gen
		p3.volume_db = volume_db
		p3.unit_size = 12.0
		p3.max_distance = 400.0
		_player = p3
		_propagation = SoundPropagation.new(_rate)
	else:
		var p2 := AudioStreamPlayer.new()
		p2.stream = gen
		p2.volume_db = volume_db
		_player = p2
	_player.bus = &"Vehicles"   # Sfx.VEHICLE_BUS (tunnel echo)
	add_child(_player)
	return self


func _ready() -> void:
	if _player == null:
		setup(false)
	_player.play()
	_playback = _player.get_stream_playback()


func _process(_delta: float) -> void:
	if _playback == null:
		return
	var frames := _playback.get_frames_available()
	if frames <= 0:
		return
	_job.run(_compute.bind(_playback, frames, global_position, _listener()))


func _exit_tree() -> void:
	_job.finish()


## On a worker thread: the next samples as heard by the listener.
func _compute(playback: AudioStreamGeneratorPlayback, frames: int, source: Vector3, listener: Vector3) -> void:
	var out := generate(frames)
	if _propagation:
		var mono := PackedFloat32Array()
		mono.resize(frames)
		for i in frames:
			mono[i] = (out[i].x + out[i].y) * 0.5
		mono = _propagation.process(mono, source, listener)
		for i in frames:
			out[i] = Vector2(mono[i], mono[i])
	playback.push_buffer(out)


func _listener() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	return cam.global_position if cam else global_position


## The next `frames` samples as emitted at the car (x left, y right).
func generate(frames: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(frames)
	var dt := frames / _rate
	if running and not _was_running:
		_crank = CRANK_TIME
	_was_running = running
	var cranking := running and _crank > 0.0
	if cranking:
		_crank -= dt
		if _crank <= 0.0:
			_life = 1.0
			_flare = 1.0      # it catches
	elif not running:
		_crank = 0.0
		_life *= exp(-dt / RUN_DOWN)
	_flare *= exp(-dt * 3.0)
	# turned over by the starter: slow chugging; dying: the revs sink away
	var target_rpm := CRANK_RPM if cranking else maxf(rpm, V8Model.IDLE_RPM + FLARE_RPM * _flare) * (0.2 + 0.8 * _life)
	var target_gain := 0.0 if muted else (0.6 if cranking else _life * (BOOST_GAIN if boost else 1.0))
	var want_load := load if running and not cranking else 0.0
	var target_load := want_load + (_load - want_load) * exp(-dt / LOAD_TIME)
	if tables == null:
		tables = V8Tables.shared
	if tables:
		_play(out, target_rpm, target_load, target_gain)
		_pops(out, dt, cranking)
	var starter := 0.09 if cranking and not muted else 0.0
	if starter > 0.0 or _starter > 0.0:
		for i in frames:
			_phase_starter = fmod(_phase_starter + STARTER_HZ / _rate, 1.0)
			var s := (_phase_starter * 2.0 - 1.0) * lerpf(_starter, starter, float(i) / frames)
			out[i] += Vector2(s, s)
	_starter = starter
	_rpm = target_rpm
	_load = target_load
	_gain = target_gain
	_width = width
	return out


## Fills out from the four loops around the current revs and load.
func _play(out: PackedVector2Array, rpm1: float, load1: float, gain1: float) -> void:
	var frames := out.size()
	if _gain <= 0.0 and gain1 <= 1e-4:
		return
	var n_loads := V8Tables.LOADS.size()
	var from := 0
	while from < frames:
		var to := mini(from + BLOCK, frames)
		var a := float(from) / frames
		var b := float(to) / frames
		var r0 := lerpf(_rpm, rpm1, a)
		var r1 := lerpf(_rpm, rpm1, b)
		var l0 := lerpf(_load, load1, a)
		var l1 := lerpf(_load, load1, b)
		var ri := clampi(tables.rpms.bsearch(r0) - 1, 0, tables.rpms.size() - 2)
		var li := 0
		while li < n_loads - 2 and l0 > V8Tables.LOADS[li + 1]:
			li += 1
		# outside the revs of the grid: the last loop alone, played slower / faster
		var wr0 := _weight(r0, tables.rpms[ri], tables.rpms[ri + 1])
		var wr1 := _weight(r1, tables.rpms[ri], tables.rpms[ri + 1])
		var wl0 := _weight(l0, V8Tables.LOADS[li], V8Tables.LOADS[li + 1])
		var wl1 := _weight(l1, V8Tables.LOADS[li], V8Tables.LOADS[li + 1])
		var g0 := lerpf(_gain, gain1, a)
		var g1 := lerpf(_gain, gain1, b)
		var step := (r0 + r1) * 0.5 / 120.0 / _rate      # cycles per sample
		var count := to - from
		for k in 4:
			var kr := k >> 1
			var kl := k & 1
			var w0 := (wr0 if kr else 1.0 - wr0) * (wl0 if kl else 1.0 - wl0) * g0
			var w1 := (wr1 if kr else 1.0 - wr1) * (wl1 if kl else 1.0 - wl1) * g1
			if absf(w0) < 1e-5 and absf(w1) < 1e-5:
				continue
			var x := tables.loops[(ri + kr) * n_loads + li + kl]
			var size := x.size() - 1
			var n := tables.per_cycle[ri + kr]
			var pos := fposmod(_cycle, float(tables.cycles[ri + kr])) * n
			var dp := step * n
			var dw := (w1 - w0) / count
			for i in range(from, to):
				var p := int(pos)
				out[i] += x[p].lerp(x[p + 1], pos - p) * w0
				w0 += dw
				pos += dp
				if pos >= size:
					pos -= size
		_cycle += step * count
		from = to
	if width < 0.999 or _width < 0.999:
		for i in frames:
			var v := out[i]
			var mid := (v.x + v.y) * 0.5
			var side := (v.x - v.y) * 0.5 * lerpf(_width, width, float(i) / frames)
			out[i] = Vector2(mid + side, mid - side)


## Where v lies between a and b; slightly past them is fine (the next block
## takes the next pair), far outside is held.
func _weight(v: float, a: float, b: float) -> float:
	var w := (v - a) / (b - a)
	return w if w > -0.5 and w < 1.5 and v >= V8Tables.LOADS[0] else clampf(w, 0.0, 1.0)


## Overrun: now and then unburnt mixture goes off in a pipe.
func _pops(out: PackedVector2Array, dt: float, cranking: bool) -> void:
	var popping := overrun and running and not cranking and not muted and rpm > OVERRUN_RPM
	if _pop_at < 0.0:
		if not popping or randf() > POPS * dt:
			return
		_pop_at = 0.0
		_pop_gain = randf_range(0.4, 1.0)
		_pop_pitch = randf_range(0.8, 1.25)
	var x := tables.pop
	var dp := V8Model.RATE / _rate * _pop_pitch
	for i in out.size():
		var p := int(_pop_at)
		if p >= x.size() - 1:
			_pop_at = -1.0
			return
		out[i] += x[p].lerp(x[p + 1], _pop_at - p) * _pop_gain
		_pop_at += dp
