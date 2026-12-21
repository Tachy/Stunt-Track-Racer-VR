class_name GapPreview
extends MeshInstance3D
## Open track parts (a gap, suggested or drawn pieces) as flat ribbons in the 3D editor:
## unshaded vertex colours, faintly visible through the ground like the height line.

const LIFT := 0.3                  # above the plane, so the ribbon does not sink into the ground
const CENTRE_LIFT := 0.005         # centre line over the band (still flat within 1 cm)
const CENTRE_WIDTH := 0.5
const ANCHOR_LEN := 1.5            # extent of the anchor bar along the track
const XRAY_ALPHA := 0.35
const RING_RADIUS := TrackPath.ROAD_WIDTH     # crossing mark (as the plan drew it)
const RING_WIDTH := 1.5
const RING_SEGMENTS := 24

const PLACED := Color("#bbbb99")             # pieces of an open track / drawn into the gap
const SUGGEST := Color(1.0, 0.85, 0.2, 0.7)
const CLOSING := Color(0.3, 1.0, 0.4, 0.7)
const NO_FIT := Color(1.0, 0.25, 0.2, 0.7)
const ANCHOR := Color(1.0, 0.85, 0.2)


## Triangles of the band along `group` (pieces from pose pos/dir) at height y + LIFT.
## -> [PackedVector3Array verts, PackedColorArray cols]
static func ribbon(m: TrackEditorModel, pos: Vector2, dir: Vector2, group: Array, y: float, col: Color) -> Array:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var pts: Array[Vector2] = []
	var at := pos
	var heading := dir
	for p in group:
		var s := TrackEditorModel.sample(at, heading, p)
		for i in s.size():
			if pts.is_empty() or i > 0:
				pts.append(m.plan_to_path(s[i]))
		var e := TrackEditorModel.advance(at, heading, p)
		at = e[0]
		heading = e[1]
	var h := y + LIFT
	var dark := Color(col.r * 0.5, col.g * 0.5, col.b * 0.5, col.a)
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		if a.is_equal_approx(b):
			continue
		var side := (b - a).normalized().rotated(PI * 0.5)
		_quad(verts, cols, a, b, side * TrackPath.ROAD_WIDTH * 0.5, h, col)
		_quad(verts, cols, a, b, side * CENTRE_WIDTH * 0.5, h + CENTRE_LIFT, dark)
	return [verts, cols]


## A short cross bar over the road width at the anchor pose.
static func anchor_bar(m: TrackEditorModel, pos: Vector2, dir: Vector2, y: float) -> Array:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var a := m.plan_to_path(pos)
	var along := m.plan_to_path(pos + dir) - a
	along = along.normalized() * ANCHOR_LEN * 0.5
	var side := along.rotated(PI * 0.5).normalized() * TrackPath.ROAD_WIDTH * 0.6
	_quad(verts, cols, a - along, a + along, side, y + LIFT + CENTRE_LIFT * 2.0, ANCHOR)
	return [verts, cols]


## A flat ring (RING_RADIUS) around plan point pos at height y + LIFT, above
## the ribbons: where the open layout crosses itself.
static func ring(m: TrackEditorModel, pos: Vector2, y: float, col: Color) -> Array:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var c := m.plan_to_path(pos)
	var h := y + LIFT + CENTRE_LIFT * 3.0
	var r_in := RING_RADIUS - RING_WIDTH
	for k in RING_SEGMENTS:
		var a0 := Vector2.RIGHT.rotated(TAU * k / RING_SEGMENTS)
		var a1 := Vector2.RIGHT.rotated(TAU * (k + 1) / RING_SEGMENTS)
		var q: Array[Vector2] = [c + a0 * r_in, c + a0 * RING_RADIUS, c + a1 * RING_RADIUS, c + a1 * r_in]
		for i in [0, 1, 2, 0, 2, 3]:
			verts.append(Vector3(q[i].x, h, q[i].y))
			cols.append(col)
	return [verts, cols]


static func _quad(verts: PackedVector3Array, cols: PackedColorArray, a: Vector2, b: Vector2,
		half: Vector2, h: float, col: Color) -> void:
	var q: Array[Vector3] = [
		Vector3(a.x - half.x, h, a.y - half.y), Vector3(a.x + half.x, h, a.y + half.y),
		Vector3(b.x + half.x, h, b.y + half.y), Vector3(b.x - half.x, h, b.y - half.y)]
	for k in [0, 1, 2, 0, 2, 3]:
		verts.append(q[k])
		cols.append(col)


static func _material(xray: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if xray:
		mat.no_depth_test = true
		mat.albedo_color = Color(1, 1, 1, XRAY_ALPHA)
		mat.render_priority = 10
	return mat


## The model whose plan the parts are drawn in (set by the owner before show_parts).
var model: TrackEditorModel
var _xray: MeshInstance3D


func _init() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	material_override = _material(false)
	_xray = MeshInstance3D.new()
	_xray.material_override = _material(true)
	_xray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_xray)
	visible = false


## parts: [{pos, dir, group, y, col, anchor (optional bool: bar at the start
## pose), ring (optional bool: a crossing mark at pos, no group)}]; [] hides.
func show_parts(parts: Array) -> void:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	for part in parts:
		if part.get("ring", false):
			var rg := ring(model, part["pos"], part["y"], part["col"])
			verts.append_array(rg[0])
			cols.append_array(rg[1])
			continue
		var r := ribbon(model, part["pos"], part["dir"], part["group"], part["y"], part["col"])
		verts.append_array(r[0])
		cols.append_array(r[1])
		if part.get("anchor", false):
			var bar := anchor_bar(model, part["pos"], part["dir"], part["y"])
			verts.append_array(bar[0])
			cols.append_array(bar[1])
	if verts.is_empty():
		mesh = null
		_xray.mesh = null
		visible = false
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = am
	_xray.mesh = am
	visible = true

