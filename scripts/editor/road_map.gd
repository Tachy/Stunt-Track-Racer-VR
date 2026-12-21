class_name RoadMap
extends RefCounted
## Where the pieces of the road shown in the 3D editor are in the model now
## (no autoloads: tested headless). The shown road was built for `built`
## (TrackEditorModel.to_dict() of the last closed lap); with the lap open the
## model has dropped pieces of it: its head still starts like it, its tail
## (a gap open) is still the road's end. Lap index: TrackEditorModel.piece_at().


## Pieces at the head of the model that are on the shown road.
static func prefix(built: Dictionary, m: TrackEditorModel) -> int:
	var old: Array = built.get("pieces", [])
	var k := 0
	while k < old.size() and k < m.pieces.size() and old[k] == m.pieces[k]:
		k += 1
	return k


## Whether the model's tail is the end of the shown road's lap.
static func tail_on_road(built: Dictionary, m: TrackEditorModel) -> bool:
	var old: Array = built.get("pieces", [])
	var n := m.tail.size()
	return not built.is_empty() and old.size() - n >= prefix(built, m) and old.slice(old.size() - n) == m.tail


## Pieces of the shown road that are no longer in the model (indices into
## built's pieces): after the common head, up to the tail.
static func gone(built: Dictionary, m: TrackEditorModel) -> PackedInt32Array:
	var old: Array = built.get("pieces", [])
	var out := PackedInt32Array()
	for i in range(prefix(built, m), old.size() - (m.tail.size() if tail_on_road(built, m) else 0)):
		out.append(i)
	return out


## Lap index of piece i of the shown road; -1 if that piece is no longer in
## the model.
static func lap_index(built: Dictionary, m: TrackEditorModel, i: int) -> int:
	if i < prefix(built, m):
		return i
	var old_n: int = (built.get("pieces", []) as Array).size()
	var first_tail := old_n - m.tail.size()
	if m.has_gap() and tail_on_road(built, m) and i >= first_tail:
		return m.pieces.size() + i - first_tail
	return -1


## Piece of the shown road for lap index k (-1: not on it - a flat ribbon).
static func road_index(built: Dictionary, m: TrackEditorModel, k: int) -> int:
	if k < prefix(built, m):
		return k
	var n := m.pieces.size()
	if k >= n and m.has_gap() and tail_on_road(built, m):
		return (built.get("pieces", []) as Array).size() - m.tail.size() + k - n
	return -1


## How path coordinates of frame `from` map to those of frame `to`
## (TrackEditorModel.frame_key(): start x, y and the angle of the start direction).
static func reframe(from: Vector3, to: Vector3) -> Transform3D:
	if from == to:
		return Transform3D.IDENTITY
	var f := func(v: Vector3) -> Vector3:
		var w := Vector2(from.x, from.y) + Vector2(v.x, v.z).rotated(from.z)
		var q := (w - Vector2(to.x, to.y)).rotated(-to.z)
		return Vector3(q.x, v.y, q.y)
	var o: Vector3 = f.call(Vector3.ZERO)
	return Transform3D(Basis(f.call(Vector3.RIGHT) - o, Vector3.UP, f.call(Vector3.BACK) - o), o)
