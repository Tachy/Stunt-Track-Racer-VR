class_name Excavation
extends RefCounted
## What is dug for loops and corkscrews that reach below the ground. If all of
## it stays below, the tunnel simply follows the road around them (`closed`;
## see TubeClip). If they reach out of the ground, open pits are dug that
## follow the outline of the road parts below the ground; the road stands on
## their floor as it does on the ground elsewhere and comes in and leaves
## through their ends (from a tunnel, a cut or over the edge). Stunts close to
## each other share one excavation.

const GAP := 0.3                  # between the road and a pit's walls and floor
const CAR_ROOM := 3.0             # above the road of a stunt
const MERGE := 10                 # samples: excavations closer than this become one
const MAX_REACH := 150            # samples searched for an end
const PANEL := 8.0                # the walls' colour changes every ... m
const ROOF := 1.0                 # ground above a closed one, beyond the tunnel's roof

## An open pit: its outline (x = along, y = side; see _local) and floor.
class Pit:
	var outline := PackedVector2Array()
	var floor_y := INF

var first := 0                    # samples of the two ends (first may be
var last := 0                     # < 0, last >= n: not wrapped)
var i0 := 0                       # stunt samples [i0, i1), not wrapped
var i1 := 0
var origin := Vector3.ZERO
var along := Vector3.ZERO         # level, in driving direction
var side := Vector3.ZERO          # level, to the right
var closed := false
var pits: Array[Pit] = []

var _below := false               # a stunt in here reaches below the ground


## The excavations of a track.
static func find(path: TrackPath) -> Array[Excavation]:
	var all: Array[Excavation] = []
	for p in path.pieces:
		if TrackPath.is_stunt(p):
			all.append(_around(path, int(p["i0"]), int(p["i1"])))
	var k := 0
	while k + 1 < all.size():
		if all[k + 1].first - all[k].last < MERGE:
			all[k] = _around(path, all[k].i0, all[k + 1].i1)
			all.remove_at(k + 1)
			k = maxi(k - 1, 0)
		else:
			k += 1
	# the last one of the lap may reach the first one
	while all.size() > 1 and all[0].first + path.n - all[-1].last < MERGE:
		all[0] = _around(path, all[-1].i0 - path.n, all[0].i1)
		all.pop_back()
	var out: Array[Excavation] = []
	for e in all:
		if e._below and e.last - e.first < path.n:
			if not e.closed:
				e._dig(path)
			out.append(e)
	return out


static func _around(path: TrackPath, from: int, to: int) -> Excavation:
	var e := Excavation.new()
	var n := path.n
	e.i0 = from
	e.i1 = to
	var before := posmod(from - 1, n)
	e.origin = path.center[posmod(from, n)]
	e.along = Vector3(path.forward[before].x, 0.0, path.forward[before].z).normalized()
	e.side = e.along.cross(Vector3.UP)
	# how far the parts below the ground reach, and how high all of it
	var x0 := 0.0
	var x1 := e._local(path.center[posmod(to, n)]).x
	var top := -INF
	for i in range(from, to):
		for p: Vector3 in e._section(path, posmod(i, n)):
			top = maxf(top, p.y)
			if p.y < -0.02:
				e._below = true
				var x := e._local(p).x
				x0 = minf(x0, x)
				x1 = maxf(x1, x)
	# the ends: the nearest samples outside of that
	e.first = from - 1
	while from - e.first < MAX_REACH and e._local(path.center[posmod(e.first, n)]).x > x0 - 2.0 * GAP:
		e.first -= 1
	e.last = to
	while e.last - to < MAX_REACH and e._local(path.center[posmod(e.last, n)]).x < x1 + 2.0 * GAP:
		e.last += 1
	for i in range(e.first, e.last + 1):
		if i < from or i >= to:
			top = maxf(top, path.center[posmod(i, n)].y + TrackPath.TUNNEL_HEIGHT)
	e.closed = top + ROOF + TrackPath.TUNNEL_ROOF <= 0.0
	return e


## Points around the road at sample q: both edges, on a stunt also the room
## for a car above them and the underside of the slab.
func _section(path: TrackPath, q: int) -> Array:
	var out := []
	for s in [-1.0, 1.0]:
		var c: Vector3 = path.center[q] + path.right[q] * path.tunnel_half_width(q) * float(s)
		out.append(c)
		if path.loop_mask[q] == 1:
			out.append(c + path.up[q] * CAR_ROOM)
			if path.up[q].y < TrackPath.DECK_ROLL:
				out.append(c - path.up[q] * TrackNode.DECK_THICKNESS)
	return out


## The pits: the road parts below the ground, seen from above.
func _dig(path: TrackPath) -> void:
	var shapes: Array[PackedVector2Array] = []
	var low := []      # [place, height] of the road edges down there
	for i in range(first, last):
		var pts := PackedVector2Array()
		var deep := false
		for q in [posmod(i, path.n), posmod(i + 1, path.n)]:
			var sec := _section(path, q)
			for p: Vector3 in sec:
				var l := _local(p)
				pts.append(Vector2(l.x, l.z))
				deep = deep or p.y < 0.0
				low.append([Vector2(l.x, l.z), p.y])
		if not deep:
			continue
		var hull := Geometry2D.convex_hull(pts)
		hull.resize(hull.size() - 1)       # (its last point is the first one)
		var grown := Geometry2D.offset_polygon(hull, GAP, Geometry2D.JOIN_MITER)
		if grown.is_empty():
			continue
		# join it with those it touches
		var one: PackedVector2Array = grown[0]
		var rest: Array[PackedVector2Array] = []
		for other in shapes:
			var m := _outer(Geometry2D.merge_polygons(one, other))
			if m.size() == 1:
				one = m[0]
			else:
				rest.append(other)
		rest.append(one)
		shapes = rest
	# cut off square at both ends
	var xa := _local(path.center[posmod(first, path.n)]).x
	var xb := _local(path.center[posmod(last, path.n)]).x
	var frame := PackedVector2Array([Vector2(xa, -1e4), Vector2(xb, -1e4), Vector2(xb, 1e4), Vector2(xa, 1e4)])
	for shape in shapes:
		for poly in _outer(Geometry2D.intersect_polygons(shape, frame)):
			var pit := Pit.new()
			pit.outline = _smooth(poly)
			for p in low:
				if p[1] < pit.floor_y and Geometry2D.is_point_in_polygon(p[0], poly):
					pit.floor_y = p[1]
			if pit.outline.size() >= 3 and pit.floor_y < 0.0:
				pit.floor_y -= GAP
				pits.append(pit)


## Polygons without the holes in them.
static func _outer(polys: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for p in polys:
		if not Geometry2D.is_polygon_clockwise(p):
			out.append(p)
	return out


## poly without points that hardly change its course (steps of the samples).
static func _smooth(poly: PackedVector2Array) -> PackedVector2Array:
	var out := poly.duplicate()
	var k := 0
	while k < out.size() and out.size() > 3:
		var a := out[(k - 1 + out.size()) % out.size()]
		var b := out[(k + 1) % out.size()]
		if Geometry2D.get_closest_point_to_segment(out[k], a, b).distance_to(out[k]) < 0.02:
			out.remove_at(k)
		else:
			k += 1
	return out


## Floor height of the pit at p, or 0 (the ground) outside.
func floor_at(p: Vector3) -> float:
	var l := _local(p)
	for pit in pits:
		if Geometry2D.is_point_in_polygon(Vector2(l.x, l.z), pit.outline):
			return pit.floor_y
	return 0.0


## x along, y height (of the world), z side.
func _local(p: Vector3) -> Vector3:
	var d := p - origin
	return Vector3(d.dot(along), p.y, d.dot(side))


func _world(v: Vector2, y: float) -> Vector3:
	var p := origin + along * v.x + side * v.y
	p.y = y
	return p


## The openings the pits leave in the ground (x, z).
func ground_holes() -> Array:
	var out := []
	for pit in pits:
		var hole := PackedVector2Array()
		for v in pit.outline:
			var p := _world(v, 0.0)
			hole.append(Vector2(p.x, p.z))
		out.append(hole)
	return out


# --- mesh ---------------------------------------------------------------------

## Walls and floors of the pits into kit, and their collision.
func emit(path: TrackPath, kit: MeshKit, wall_faces: PackedVector3Array, floor_faces: PackedVector3Array) -> void:
	for pit in pits:
		var m := pit.outline.size()
		var run := 0.0
		for k in m:
			var a := pit.outline[k]
			var b := pit.outline[(k + 1) % m]
			var foot := _world(a, 0.0)
			var dir := (_world(b, 0.0) - foot).normalized()
			var mouth := PackedVector2Array()
			for e in [first, last]:
				var q := posmod(e, path.n)
				var x := _local(path.center[q]).x
				if absf(a.x - x) < 0.01 and absf(b.x - x) < 0.01:
					mouth = _mouth(path, q, foot, dir, pit.floor_y)
					if not mouth.is_empty():
						_emit_sill(path, kit, wall_faces, q, pit.floor_y)
			_emit_wall(kit, wall_faces, foot, dir, a.distance_to(b), run, pit.floor_y, mouth)
			run += a.distance_to(b)
		var idx := Geometry2D.triangulate_polygon(pit.outline)
		for t in range(0, idx.size(), 3):
			var v := [_world(pit.outline[idx[t]], pit.floor_y), _world(pit.outline[idx[t + 1]], pit.floor_y), _world(pit.outline[idx[t + 2]], pit.floor_y)]
			kit.tri(v[0], v[1], v[2], Palette.GROUND)
			floor_faces.append_array(v)


## A wall from the floor to the ground, from foot over `length` along dir,
## less the mouth (distance along dir, height); panels counted from `run`
## along the outline, and a white band along the top like the cuts'.
func _emit_wall(kit: MeshKit, faces: PackedVector3Array, foot: Vector3, dir: Vector3, length: float, run: float, floor_y: float, mouth: PackedVector2Array) -> void:
	var band := maxf(-TrackNode.EDGE_BAND, floor_y)
	var a := 0.0
	while a < length - 1e-4:
		var panel := floori((run + a + 1e-3) / PANEL)
		var b := minf((panel + 1) * PANEL - run, length)
		for part in [[floor_y, band, Palette.WALL if panel % 2 == 0 else Palette.WALL_LIGHT], [band, 0.0, Palette.WALL_EDGE]]:
			var y0: float = part[0]
			var y1: float = part[1]
			if y1 - y0 < 1e-3:
				continue
			var poly := PackedVector2Array([Vector2(a, y0), Vector2(b, y0), Vector2(b, y1), Vector2(a, y1)])
			for rest in ([poly] if mouth.is_empty() else Geometry2D.clip_polygons(poly, mouth)):
				var idx := Geometry2D.triangulate_polygon(rest)
				for t in range(0, idx.size(), 3):
					var v := []
					for c in 3:
						var q: Vector2 = rest[idx[t + c]]
						var w := foot + dir * q.x
						w.y = q.y
						v.append(w)
					kit.tri(v[0], v[1], v[2], part[2])
					faces.append_array(v)
		a = b


## Where the tunnel or the cut at end sample q opens into the wall from foot
## along dir (distance, height), down to below the floor; empty for a road
## above the ground.
func _mouth(path: TrackPath, q: int, foot: Vector3, dir: Vector3, floor_y: float) -> PackedVector2Array:
	if path.tunnel[q] == 0 and path.cut[q] == 0:
		return PackedVector2Array()
	var c := path.tunnel_corners(q)
	var tl: Vector3 = c[2]
	var tr: Vector3 = c[3]
	if path.cut[q] == 1:
		var u := path.tunnel_up(q)
		tl = TrackPath.to_ground(c[0], u) + u
		tr = TrackPath.to_ground(c[1], u) + u
	var out := PackedVector2Array()
	for p: Vector3 in [c[0], c[1], tr, tl]:
		out.append(Vector2((p - foot).dot(dir), p.y))
	out.insert(1, Vector2(out[0].x, floor_y - 1.0))
	out.insert(2, Vector2(out[2].x, floor_y - 1.0))
	return out


## The wall below the road in a mouth.
func _emit_sill(path: TrackPath, kit: MeshKit, faces: PackedVector3Array, q: int, floor_y: float) -> void:
	var c := path.tunnel_corners(q)
	var l: Vector3 = c[0]
	var r: Vector3 = c[1]
	var lf := Vector3(l.x, floor_y, l.z)
	var rf := Vector3(r.x, floor_y, r.z)
	kit.quad(l, r, rf, lf, Palette.WALL)
	faces.append_array([l, r, rf, l, rf, lf])
