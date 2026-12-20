class_name Corkscrew
## Shape of the corkscrew piece ("K"): the road turns once around itself and
## comes out in the same direction, SHIFT to the side. With phi running from
## 0 to a full turn the road is always pushed the way its "up" points (first
## up, then over to the side, down at the top ...): the car is pressed into
## the road all the way if it is fast enough. Were the exit in line with the
## entry, the road would have to start off sideways, away from the wheels.
##
## The turn sets in and fades out gently - except where another corkscrew
## turning the same way follows directly: there the road turns on as evenly
## as at the top.

const HEIGHT := 12.0
const SHIFT := 40.0             # (on the plan's grid)
## Length in the direction of travel.
const L_MIN := 80.0
const L_MAX := 160.0
const L_DEFAULT := 100.0
const L_STEP := 10.0
## Share of the length over which the turn sets in (and fades out).
const EASE := 0.2
const N := 800

static var _shapes := {}                      # (length, before, after) -> Corkscrew
static var _lock := Mutex.new()               # (the editor builds tracks in a thread)

var length: float                             # in the direction of travel
var way: float                                # length of the road itself
var _phi := PackedFloat64Array()              # all at k / N of the length
var _high := PackedFloat64Array()
var _side := PackedFloat64Array()
var _climb := PackedFloat64Array()            # stretch of the plain curve: upwards ...
var _stretch := 1.0                           # ... and sideways
var _us := PackedFloat64Array()               # u at k / N of the way


## The corkscrew `l` metres long; before / after: length of the corkscrew
## turning the same way that joins there directly (0: none).
static func shape(l: float, before := 0.0, after := 0.0) -> Corkscrew:
	var key := Vector3(l, before, after)
	_lock.lock()
	var c: Corkscrew = _shapes.get(key)
	if c == null:
		c = Corkscrew.new(l, before, after)
		_shapes[key] = c
	_lock.unlock()
	return c


## The shape of piece k in a list of track pieces (lap: the last one is
## followed by the first).
static func of(pieces: Array, k: int, lap: bool) -> Corkscrew:
	var size := pieces.size()
	var before := _joined(pieces, k, posmod(k - 1, size)) if lap or k > 0 else 0.0
	var after := _joined(pieces, k, (k + 1) % size) if lap or k < size - 1 else 0.0
	return shape(float(pieces[k].get("l", L_DEFAULT)), before, after)


static func _joined(pieces: Array, k: int, other: int) -> float:
	var q: Dictionary = pieces[other]
	if other == k or q.get("t", "S") != "K" or signf(float(q.get("side", 1))) != signf(float(pieces[k].get("side", 1))):
		return 0.0
	return float(q.get("l", L_DEFAULT))


func _init(l: float, before: float, after: float) -> void:
	length = l
	# turns per length: at the ends (0, or between those of the two that join), in the middle
	var first := 0.5 * (1.0 + l / before) if before > 0.0 else 0.0
	var last := 0.5 * (1.0 + l / after) if after > 0.0 else 0.0
	var mid := (1.0 - 0.5 * EASE * (first + last)) / (1.0 - EASE)
	var turned := PackedFloat64Array([0.0])
	for k in N:
		var u := (k + 0.5) / N
		turned.append(turned[k] + lerpf(first, mid, smoothstep(0.0, EASE, u)) + lerpf(0.0, last - mid, smoothstep(1.0 - EASE, 1.0, u)))
	for k in N + 1:
		_phi.append(TAU * turned[k] / turned[N])
	# The climb's stretch goes smoothly from a to a + b, so that the top is
	# HEIGHT high and the exit level with the entry.
	var up := Vector2.ZERO          # climb to the top for a = 1 and for b = 1
	var down := Vector2.ZERO
	var across := 0.0
	for k in N:
		var phi := 0.5 * (_phi[k] + _phi[k + 1])
		var part := Vector2(1.0, smoothstep(0.0, 1.0, (k + 0.5) / N)) * sin(phi) / N
		if phi < PI:
			up += part
		else:
			down += part
		across += (1.0 - cos(phi)) / N
	var det := up.x * down.y - up.y * down.x
	var a := HEIGHT * (down.y + up.y) / det
	var b := -HEIGHT * (up.x + down.x) / det
	_stretch = SHIFT / across
	_high.append(0.0)
	_side.append(0.0)
	for k in N:
		var phi := 0.5 * (_phi[k] + _phi[k + 1])
		_high.append(_high[k] + (a + b * smoothstep(0.0, 1.0, (k + 0.5) / N)) * sin(phi) / N)
		_side.append(_side[k] + _stretch * (1.0 - cos(phi)) / N)
	for k in N + 1:
		_climb.append(a + b * smoothstep(0.0, 1.0, float(k) / N))
	var sum := PackedFloat64Array([0.0])
	for k in N:
		sum.append(sum[k] + point(float(k) / N, 1.0).distance_to(point(float(k + 1) / N, 1.0)))
	way = sum[N]
	var j := 0
	for k in N + 1:
		var want := way * k / N
		while j < N - 1 and sum[j + 1] < want:
			j += 1
		_us.append((j + clampf((want - sum[j]) / (sum[j + 1] - sum[j]), 0.0, 1.0)) / N)


static func _at(table: PackedFloat64Array, u: float) -> float:
	var x := clampf(u, 0.0, 1.0) * N
	var k := mini(int(x), N - 1)
	return lerpf(table[k], table[k + 1], x - k)


## Place relative to the start, at u: (forward, up, sideways).
func point(u: float, side: float) -> Vector3:
	return Vector3(length * u, _at(_high, u), side * _at(_side, u))


## Which way the road is bent at u, across the direction of travel: (up,
## sideways) - where its "up" points, too.
func lift(u: float, side: float) -> Vector2:
	var phi := _at(_phi, u)
	return Vector2(_at(_climb, u) * cos(phi), side * _stretch * sin(phi)).normalized()


## u where the share w (0..1) of the road is driven.
func u_at(w: float) -> float:
	return _at(_us, w)
