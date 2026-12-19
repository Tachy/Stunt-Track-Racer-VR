class_name V8Tables
extends RefCounted
## Loops of the engine model (V8Model) for a grid of revs and loads, each a
## whole number of engine cycles (720 deg) starting at the same crank angle:
## EngineSynth reads them by crank angle and blends between neighbours.
## Rendered once on all cores and cached in user://.

## Bump when V8Model or the grid changes: the cache is keyed on it.
const VERSION := 3
const LOADS := [0.0, 0.4, 1.0]
const RPM_MIN := 700.0
const RPM_MAX := 7000.0
const RPM_STEPS := 31
const LOOP_TIME := 0.6            # s at least, so that no loop is heard as one
const POP_LENGTH := 2048

static var shared: V8Tables       # null until rendered

var rpms := PackedFloat32Array()  # exact: 120 * RATE / per_cycle
var per_cycle := PackedInt32Array()
var cycles := PackedInt32Array()
## loops[rpm index * LOADS.size() + load index]; one guard sample at the end.
var loops: Array[PackedVector2Array] = []
var pop := PackedVector2Array()   # a bang in the pipe on the overrun
var cancelled := false
var _mutex := Mutex.new()


func _init(wanted: PackedFloat32Array = grid(), loop_time := LOOP_TIME) -> void:
	for r in wanted:
		var n := roundi(120.0 / r * V8Model.RATE)
		per_cycle.append(n)
		rpms.append(120.0 * V8Model.RATE / n)
		cycles.append(maxi(4, ceili(loop_time * r / 120.0)))
	loops.resize(wanted.size() * LOADS.size())


static func grid() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in RPM_STEPS:
		out.append(RPM_MIN * pow(RPM_MAX / RPM_MIN, float(i) / (RPM_STEPS - 1)))
	return out


## From the cache, or rendered now (blocks: call from a thread).
func prepare() -> void:
	var path := "user://engine_v%d.pcm" % VERSION
	if _from_bytes(FileAccess.get_file_as_bytes(path)):
		return
	var id := WorkerThreadPool.add_group_task(_render_loop, loops.size(), -1, false, "engine sound")
	WorkerThreadPool.wait_for_group_task_completion(id)
	if cancelled:
		return
	render_pop()
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_buffer(_to_bytes())


## Everything in this thread (tests).
func render_all() -> void:
	for i in loops.size():
		_render_loop(i)
	render_pop()


func render_pop() -> void:
	var m := V8Model.new(5)
	m.render(64, 0.0, 0.0, 0.0, 0.0)
	m.pop(0, 25000.0)
	pop = m.render(POP_LENGTH, 0.0, 0.0, 0.0, 0.0)


func _render_loop(i: int) -> void:
	if cancelled:
		return
	var r := i / LOADS.size()
	var load: float = LOADS[i % LOADS.size()]
	var rpm := rpms[r]
	var n := per_cycle[r]
	var m := V8Model.new(11)      # the same engine in every loop
	m.render(n * 2, rpm, rpm, load, load)
	var x := m.render(n * (cycles[r] + 1), rpm, rpm, load, load)
	# the cycle after the last one fades into the first: no seam
	var last := n * cycles[r]
	for k in n:
		x[k] = x[last + k].lerp(x[k], float(k) / n)
	x.resize(last)
	x.append(x[0])
	_mutex.lock()
	loops[i] = x
	_mutex.unlock()


func _samples(i: int) -> int:
	var r := i / LOADS.size()
	return per_cycle[r] * cycles[r] + 1


func _to_bytes() -> PackedByteArray:
	var out := PackedByteArray()
	for x: PackedVector2Array in loops + [pop]:
		var at := out.size()
		out.resize(at + x.size() * 4)
		for k in x.size():
			out.encode_s16(at + k * 4, int(clampf(x[k].x, -1.0, 1.0) * 32000.0))
			out.encode_s16(at + k * 4 + 2, int(clampf(x[k].y, -1.0, 1.0) * 32000.0))
	return out


func _from_bytes(bytes: PackedByteArray) -> bool:
	var total := POP_LENGTH
	for i in loops.size():
		total += _samples(i)
	if bytes.size() != total * 4:
		return false
	var at := 0
	for i in loops.size() + 1:
		var x := PackedVector2Array()
		x.resize(_samples(i) if i < loops.size() else POP_LENGTH)
		for k in x.size():
			x[k] = Vector2(bytes.decode_s16(at), bytes.decode_s16(at + 2)) / 32000.0
			at += 4
		if i < loops.size():
			loops[i] = x
		else:
			pop = x
	return true
