class_name TubeClip
extends RefCounted
## Tunnels around loops: the way in, the loop and the way out run side by
## side, a little into each other. Where a wall or ceiling of one would stand
## inside another (a wall also where it touches it) it is left out, so they
## open into each other there. So do loops in a row: walls stay only where
## there is earth behind them. Where their roads and ceilings overlap those of
## the earlier loop stay.

const TOUCH := 0.02               # walls this close count as touching
const LAP := 0.005                # a cut part reaches this far past the wall it ends at
const END := 0.6                  # a tube counts this much longer where a loop begins or ends
const ROW := 0.05                 # roads and ceilings of loops in a row count as level

## What is cut. EDGE: the road's edge strip, only between loops in a row.
enum { WALL, CEILING, EDGE }
const NEAR := 8                   # segments along the road that never overlap

var _near := {}                   # segment -> [planes (outward), loops in a row,
                                  # how much longer at both ends, earlier] of those that cut it


func _init(path: TrackPath) -> void:
	for e in path.tubes:
		var tubes := {}           # segment -> [order, box, both ends, in a stunt, middle,
                                  # how much longer at both ends]
		for k in range(e.first, e.last):
			var i := posmod(k, path.n)
			var j := (i + 1) % path.n
			if path.tunnel[i] == 1 and path.tunnel[j] == 1:
				tubes[i] = _tube(k, path.tunnel_corners(i), path.tunnel_corners(j))
				tubes[i].append_array([path.loop_mask[i] == 1, (path.center[i] + path.center[j]) * 0.5,
					[END if _joint(path, i) else LAP, END if _joint(path, j) else LAP]])
		for i in tubes:
			var me: Array = tubes[i]
			for o: Array in tubes.values():
				if absi(o[0] - me[0]) >= NEAR and (o[1] as AABB).intersects(me[1]):
					if not _near.has(i):
						_near[i] = []
					_near[i].append([_planes(o[2], o[3], me[5]), o[4] and me[4], o[6], o[0] < me[0]])


## Whether a loop begins or ends at sample i.
static func _joint(path: TrackPath, i: int) -> bool:
	return path.loop_mask[i] != path.loop_mask[(i - 1 + path.n) % path.n]


## a, b: the cross-sections [bottom left, bottom right, top left, top right].
static func _tube(order: int, a: Array, b: Array) -> Array:
	var box := AABB(a[0], Vector3.ZERO)
	for p: Vector3 in a + b:
		box = box.expand(p)
	return [order, box.grow(END), a, b]


## The sides of the tube from a to b, outward: left, right, road, ceiling and
## both ends. Road and ceiling are twisted a little: their planes are exact
## along the edge towards `from`, the neighbour they cut.
static func _planes(a: Array, b: Array, from: Vector3) -> Array[Plane]:
	var mid := Vector3.ZERO
	for p: Vector3 in a + b:
		mid += p / 8.0
	var e := 0 if (from - mid).dot(a[1] - a[0]) < 0.0 else 1
	var planes: Array[Plane] = []
	for c in [[a[0], b[0], a[2]], [a[1], b[1], a[3]], [a[e], b[e], (a[1 - e] + b[1 - e]) * 0.5],
			[a[2 + e], b[2 + e], (a[3 - e] + b[3 - e]) * 0.5], [a[0], a[1], a[2]], [b[0], b[1], b[2]]]:
		var pl := Plane(c[0], c[1], c[2])
		planes.append(-pl if pl.is_point_over(mid) else pl)
	return planes


## Whether segment i lies beside another part of its loop.
func beside(i: int) -> bool:
	return _near.has(i)


## What is left of the flat polygon pts, part `kind` of segment i.
func rest(i: int, pts: PackedVector3Array, kind: int) -> Array[PackedVector3Array]:
	var left: Array[PackedVector3Array] = [pts]
	for other in _near.get(i, []):
		if kind == EDGE and not other[1] or kind != WALL and other[1] and not other[3]:
			continue
		var next: Array[PackedVector3Array] = []
		for poly in left:
			_outside(poly, other[0], [TOUCH if kind == WALL else -LAP, ROW if other[1] else -2.0 * LAP] + other[2], next)
		left = next
	return left


## The parts of poly outside the planes' body into out. grow: how much the body
## counts larger sideways, in height and at each end.
static func _outside(poly: PackedVector3Array, planes: Array[Plane], grow: Array, out: Array[PackedVector3Array]) -> void:
	var inside := poly
	var cut_off: Array[PackedVector3Array] = []
	for k in planes.size():
		var pl := planes[k]
		pl.d += float(grow[k / 2 if k < 4 else k - 2])
		var off := Geometry3D.clip_polygon(inside, -pl)
		inside = Geometry3D.clip_polygon(inside, pl)
		if inside.size() < 3:
			out.append(poly)      # it does not reach into the body: whole
			return
		if off.size() >= 3:
			cut_off.append(off)
	out.append_array(cut_off)
