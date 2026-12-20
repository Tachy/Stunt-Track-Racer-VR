class_name Corkscrew
## Shape of the corkscrew piece ("K"): the road turns once around itself and
## comes out in the same direction, SHIFT to the side. With phi running from
## 0 to a full turn the road is always pushed the way its "up" points (first
## up, then over to the side, down at the top ...): the car is pressed into
## the road all the way if it is fast enough. Were the exit in line with the
## entry, the road would have to start off sideways, away from the wheels.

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

static var _side := PackedFloat64Array()      # sideways 0..1 and height 0..1 at k / N
static var _high := PackedFloat64Array()
static var _stretch := Vector2.ONE            # (height, sideways) of the plain curve
static var _by_way := {}                      # length -> [u at k / N of the way, way]


## Share of the full turn done at u (0..1 of the length): even in the middle,
## smoothstep flanks.
static func turn(u: float) -> float:
	if u > 0.5:
		return 1.0 - turn(1.0 - u)
	var t := minf(u / EASE, 1.0)
	return (EASE * (t * t * t - 0.5 * t * t * t * t) + maxf(u - EASE, 0.0)) / (1.0 - EASE)


static func _build() -> void:
	var y := 0.0
	var z := 0.0
	var ys := PackedFloat64Array([0.0])
	var zs := PackedFloat64Array([0.0])
	for k in N:
		var phi := TAU * turn((k + 0.5) / N)
		y += sin(phi)
		z += 1.0 - cos(phi)
		ys.append(y)
		zs.append(z)
	_stretch = Vector2(HEIGHT / ys[N / 2], SHIFT / z)
	var top := ys[N / 2]
	for k in N + 1:
		ys[k] /= top
		zs[k] /= z
	_high = ys
	_side = zs


static func _at(table: PackedFloat64Array, u: float) -> float:
	var x := clampf(u, 0.0, 1.0) * N
	var k := mini(int(x), N - 1)
	return lerpf(table[k], table[k + 1], x - k)


## Place relative to the start, at u: (forward, up, sideways).
static func point(u: float, length: float, side: float) -> Vector3:
	if _side.is_empty():
		_build()
	return Vector3(length * u, HEIGHT * _at(_high, u), side * SHIFT * _at(_side, u))


## Which way the road is bent at u, across the direction of travel: (up,
## sideways) - where its "up" points, too.
static func lift(u: float, side: float) -> Vector2:
	if _side.is_empty():
		_build()
	var phi := TAU * turn(u)
	return Vector2(_stretch.x * cos(phi), side * _stretch.y * sin(phi)).normalized()


static func _way(length: float) -> Array:
	if not _by_way.has(length):
		var sum := PackedFloat64Array([0.0])
		for k in N:
			sum.append(sum[k] + point(float(k) / N, length, 1.0).distance_to(point(float(k + 1) / N, length, 1.0)))
		var us := PackedFloat64Array()
		var j := 0
		for k in N + 1:
			var want := sum[N] * k / N
			while j < N - 1 and sum[j + 1] < want:
				j += 1
			us.append((j + clampf((want - sum[j]) / (sum[j + 1] - sum[j]), 0.0, 1.0)) / N)
		_by_way[length] = [us, sum[N]]
	return _by_way[length]


## Length of the road itself.
static func way(length: float) -> float:
	return _way(length)[1]


## u where the share w (0..1) of the road is driven.
static func u_at(w: float, length: float) -> float:
	return _at(_way(length)[0], w)
