class_name PieceMini
extends Node3D
## A small road miniature of some pieces, built with the track's own road
## builder, for the piece palette of the track editor. The body is centred on
## the origin and scaled so its largest extent is the wanted size.

## Turn speed while hovered: one turn in 4 s.
const TURN_SPEED := TAU / 4.0
## Length of the straights before and after the pieces (corkscrews need neighbours).
const LEAD := 8.0
## Height of the road above the ground (low values put a tunnel around the road,
## also under the banked tile curve: 3 m is not enough).
const BASE := 5.0
## Rough height of the walls above the deck.
const WALL := 1.0

## The angle the miniature rests at when the mouse is not over it.
var rest_yaw := 0.5
## Holds the road; turned about its y axis.
var body: Node3D

var _extent := AABB()


## The miniature of pieces. Its height or, while it turns, its horizontal
## footprint (the diagonal of the box) is at most size long. The road is built
## see-through (the editor's mode), so it carries no collision. lead_out: the
## straight after the pieces (0: none, so a curve at the end reads as the end).
static func build(pieces: Array, size: float, lead_out := LEAD) -> PieceMini:
	var mini := PieceMini.new()
	mini.body = Node3D.new()
	mini.add_child(mini.body)
	var path := path_of(pieces, lead_out)
	var road := TrackNode.new().build(path, true)
	mini.body.add_child(road)
	var box := _bounds(path)
	# the body turns about y: the footprint circle (the diagonal) must fit, not the box
	var big := maxf(box.size.y, Vector2(box.size.x, box.size.z).length())
	var k := size / maxf(big, 0.001)
	var c := box.get_center()
	road.position = -c
	mini.body.scale = Vector3.ONE * k
	mini._extent = AABB(-box.size * 0.5 * k, box.size * k)
	mini.body.rotation.y = mini.rest_yaw
	return mini


## The open path a miniature is built from: a LEAD straight, the pieces, then
## lead_out metres of straight (none if 0).
static func path_of(pieces: Array, lead_out := LEAD) -> TrackPath:
	var all := [TrackEditorModel.straight(LEAD)] + pieces
	if lead_out > 0.0:
		all.append(TrackEditorModel.straight(lead_out))
	return TrackPath.new({"name": "mini", "base": BASE, "pieces": all, "heights": []}, true)


## The box around the road deck: its edges and the wall tops, taken from the
## samples (the pillars below the deck are left out, so a flat piece stays flat).
static func _bounds(path: TrackPath) -> AABB:
	var box := AABB(path.center[0], Vector3.ZERO)
	for i in path.n:
		var side: Vector3 = path.right[i] * path.half_width[i]
		box = box.expand(path.center[i] + side)
		box = box.expand(path.center[i] - side)
		box = box.expand(path.center[i] + path.up[i] * WALL)
	return box


## Turns the miniature: while hovered at a full turn in 4 s, else back to the rest angle.
func spin(dt: float, hovered: bool) -> void:
	if hovered:
		body.rotation.y = wrapf(body.rotation.y + TURN_SPEED * dt, -PI, PI)
	else:
		var d := angle_difference(body.rotation.y, rest_yaw)
		body.rotation.y = rest_yaw if absf(d) <= TURN_SPEED * dt else body.rotation.y + signf(d) * TURN_SPEED * dt


## The scaled bounds of the road at rest yaw 0, local to this node (centred on the origin).
func extent() -> AABB:
	return _extent
