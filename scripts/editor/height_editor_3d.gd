class_name HeightEditor3D
extends Node3D
## The track editor's 3D view (desktop and VR): the track with a
## see-through ground and tunnels, the height line and its points drawn on
## the road, the camera circling the point or piece clicked last or the
## piece clicked (XrManager's rig: the HMD adds the
## head's own movement in VR).
##   left click   a point: select it (blue) and drag it (along the lap and up
##                / down, on the vertical surface over the plan -
##                HeightRibbon); the road: mark its piece with its run-out
##                or take it off (red, one stretch - mark_pieces; Shift: a
##                stretch up to it, beside the road: none).
##                A click (not dragged) on a point or a piece turns the
##                camera around it and zooms onto it (a piece: by its
##                size). An open track: beside the road, on a new
##                track everywhere and while the suggestion closes the gap
##                (green) placed_click - TrackEditor places.
##   Shift+click  a point: all points from the one marked last up to it
##                (as in the plan); Ctrl+click: marked too / no longer
##                (blue). Dragging a
##                marked point moves all marked ones together (their
##                distances and heights to each other stay).
##   double click a point: kink on / off (as C); the road: a new point
##                there (not selected)
##   right click  a point: delete it; a marked piece: delete_clicked (the
##                marked go); dragged: turn the camera
##   middle mouse dragged: moves the camera and the point it turns around
##   W            a wave on the edge of the road under the mouse (TrackPath
##                "waves"); a click on its orange mark selects it and drags
##                it along the lap (its height: the cursor keys only), a
##                right click removes it
##   U            on a straight next to a banked curve: the curve's banking
##                is held on up to the point under the mouse, the run-out
##                begins there (the nearer curve's side); its purple mark is
##                selected and dragged like a wave's
##   loop mark    (green, on top of each loop) a click selects the loop;
##                its radius: the cursor keys (TrackEditor)
##   wheel        camera distance
## The point logic is TrackEditorModel's (snapping to walls at 80 deg,
## undo). While a point is dragged the line follows at once, the road
## PREVIEW_RATE times a second (built in a worker thread).
## An open track (a new one, or a gap after deleting): no rebuild - the road
## built last stays with the deleted pieces cut out (GapMask), the open parts
## are flat ribbons (GapPreview); the height tools do nothing then. Nothing
## closed built yet: no road; the camera starts straight down. The ground grid
## always shows.

## A point moved while dragging (the line follows, the road a bit later).
signal dragged
## Points changed for good (drag released, point added or deleted).
signal edited
## A point or a piece was selected.
signal selected
## A left click on an open track that met the placing plane (plan point).
signal placed_click(at: Vector2)
## A right click (not turning) on one of the marked pieces.
signal delete_clicked
## The marked pieces dragged by offset (whole plan metres) and released;
## lap: the lap that gives (TrackEditorModel.moved(); {}: no fit there).
signal block_dragged(offset: Vector2, lap: Dictionary)
## The start line dragged to spot (TrackEditorModel.start_spot(), [] none) and released.
signal start_dragged(spot: Array)

const WALL_LINE := Color("#ffd400")     # vertical walls and their lower points
const POINT_ON := Color("#4fd8ff")      # selected point
const WAVE_MARK := Color("#ff8a3d")     # a wave on the edge of the road
const HOLD_MARK := Color("#b46cff")     # where a held banking runs out
const LOOP_MARK := Color("#3ddc6a")     # on top of a loop: its radius
const PIECE_ON := Color("#e0302a")      # selected piece (also in the plan)
const PROBLEM_CROSSING := Color(1.0, 0.25, 0.2)
const PROBLEM_STEEP := Color(1.0, 0.6, 0.1)
const PREVIEW_RATE := 4.0               # road rebuilds per second while dragging
const LINE_LIFT := 0.35                 # the line above the road (m)
const LINE_WIDTH := 1.5
const LINE_STEP := 2.0                  # profile metres per line piece ...
const LINE_STEP_MAX := 10.0             # ... longer on long spline segments,
const LINE_STEPS := 120.0               # at most this many per segment
const ARROW_SPACING := 40.0             # driving direction: an arrow every ... m
const ARROW_LENGTH := 8.0
const ARROW_WIDTH := 5.5
const POINT_PX := 11.0                  # point size on the screen (pixels)
const PICK_PX := 12.0                   # a click this near a point takes it ...
const OCCLUDE_MARGIN := 0.2             # ... unless another road hides it (by more than this, m;
const SKY_DEPTH := 2000.0               # VR pointer over nothing: this far (m)
const OWN_ROAD := 20.0                  # a road this near along the lap is its own)
const ROAD_CHUNK := 32                  # road segments per box (_road_hit_ray)
const CLICK_SLOP := 4.0                 # px a click may move (else: turning, dragging)
const START_MARK := 1.5                 # the start line across the road: this long (m) ...
const START_GRAB_PX := 10.0             # ... and grabbed this near (pixels; at least START_MARK)
const XRAY_ALPHA := 0.35                # line and points through walls and ground
const FOCUS_DIST := 140.0               # camera distance onto a clicked point
const PIECE_DIST_MIN := 60.0            # ... onto a clicked piece at least
const DOUBLE_CLICK_WAIT := 0.5          # a click turns the camera after this (s), unless it became a double click
const CAM_SPEED := 5.0                  # camera travel (1/s)
const PITCH_MIN := -0.6                 # below the (see-through) ground
const PITCH_TOP := 1.5700               # straight down (the plan view)
const PITCH_MAX := PITCH_TOP
const EMPTY_AREA := 400.0               # nothing placed yet: this much around the start (m)
const GRID_STEP := TrackEditorModel.GRID_LINES                 # ground grid (plan metres)
const GRID_REACH := 1500.0              # from its centre, at least
const GRID_MARGIN := 200.0              # the grid is laid anew this near its edge
const GRID_COLOR := Color(1, 1, 1, 0.22)
## Farthest camera with the lap open: the placing plane in the middle of the
## view stays well within EditorView.PLANE_REACH (also towards the edges).
const OPEN_MAX_DIST := EditorView.PLANE_REACH * 0.5

var model: TrackEditorModel
var view: EditorView
## The track as built last (lags behind a dragged point) and its height
## surface; null: nothing closed built yet. With the lap open: the last closed
## build (in the frame of built_for).
var path: TrackPath
var ribbon: HeightRibbon
## model.to_dict() the shown road was built from ({}: none).
var built_for: Dictionary = {}
## Box around every ROAD_CHUNK road segments of `path`: a mouse ray only has
## to look at the segments whose box it meets.
var _road_boxes: Array[AABB] = []
var point := -1                   # selected point (index in model.points())
## All marked points (indices in model.points(), with `point`); more than one:
## they move together. _mark_anchor: where Shift+click marks from.
var marked: Array = []
var _mark_anchor := -1
var wave := -1                    # selected wave (index in model.waves)
var _wave_drag := false           # the selected wave follows the mouse
## Selected hold point of a held banking: [piece, side] ([]: none).
var hold: Array = []
var _hold_drag := false
var loop := -1                    # selected loop (piece index; -1: none)
var piece := -1                   # selected piece (index into path.pieces)
## Marked pieces, lap index (TrackEditorModel.piece_at) first and last (x < 0:
## none), and the piece Shift+click marks a stretch from.
var pieces_marked := Vector2i(-1, -1)
var _piece_anchor := -1
## Problems of the built track: [{pos: plan point, kind, at: path point}].
var problems: Array = []
## Where the camera turns around (the point or piece clicked last, or the
## piece selected; null: the whole track) and how far
## it stays from it.
var _pivot: Variant = null
var _focus_dist := FOCUS_DIST
## A click's camera turn, waiting until no double click can follow it any
## more: [pivot, distance] ([]: none) and the time left (s).
var _click_focus: Array = []
var _click_focus_t := 0.0

var _hover := -1
## VR: how far along the mouse ray the pointer is drawn (its direction is
## the pointer's own, fixed to the viewer): the dragged point, the point or
## the road under it, the ground, else the sky far away - at the depth of
## what it points at, so both eyes agree. Worked out anew whenever the mouse
## or the camera moves.
var track_cursor := false
var cursor_depth := SKY_DEPTH
var _mouse := Vector2(-1, -1)
var _cursor_from := Transform3D()   # camera the depth was worked out for
var _drag := -1
var _drag_off := Vector2.ZERO     # point minus mouse on the surface (x, h)
var _drag_px := Vector2.ZERO      # where the drag began (screen)
var _drag_moved := false
## A plain click on one of several marked points: without dragging it
## selects that point alone on release.
var _drag_single := false
## Moving the marked pieces ("block") or the start line ("start") with the
## left button (closed lap): on the horizontal plane at _move_y; _move_from
## the plan point where it began. The model changes on the release only.
var _move := ""
var _move_px := Vector2.ZERO
var _move_y := 0.0
var _move_from := Vector2.ZERO
var _move_moved := false
var _move_offset := Vector2.ZERO  # whole plan metres
var _move_lap: Dictionary = {}    # TrackEditorModel.moved() for the offset ({}: no fit)
var _move_spot: Array = []        # TrackEditorModel.start_spot() ([]: none)
var _right_moved := 0.0           # mouse travel with the right button down (px)
var _right_down := false
var _turning := false
var _panning := false             # middle mouse button down

# camera
var _yaw := 0.7
var _pitch := 0.6
var _zoom_dist := 0.0             # set by the wheel (0: automatic)
var _c := Vector3.ZERO            # look-at point and distance now ...
var _d := 0.0
var _target_c := Vector3.ZERO     # ... and where the camera travels to
var _target_d := 0.0

# the built track, rebuilt in a worker thread
var _track_name := "t"
var _content: Node3D
## The shown road's [piece count, profile length, frame key] (closed builds
## only, else []): the height tools work while the model still matches it.
var _shown_plan: Array = []
## Pieces of built_for cut out of the shown road (null: nothing cut).
var _shown_gone: Variant = null
## model.frame_key() the camera and the shown world are placed for.
var _frame := Vector3.ZERO
## The ground grid, the plan point it is laid around and how far it reaches.
var _grid: MeshInstance3D
var _grid_center := Vector2.ZERO
var _grid_reach := GRID_REACH
# the open parts: flat ribbons, and what was asked to be shown last
var _open: GapPreview
var _preview: Array = []
var _preview_closes := false
var _preview_dir := Vector2.ZERO
var _job := -1
var _job_full := false
var _job_out: Dictionary = {}
var _dirty := false               # a dragged point moved since the last rebuild
var _full_pending := false        # rebuild with the checks when the job is done
var _rebuild_t := 0.0
## The placed pieces of the open lap as road (open TrackPath, see-through,
## flat at the placing height), built on the worker thread: one per chain
## [{path, node, pos, dir (plan pose of its first piece), y, base}], hung on
## _open_holder; placed from the plan pose (so it follows frame changes).
var _open_holder: Node3D
var _open_roads: Array = []
var _open_key: Array = []         # what _open_roads is built for (_open_chains())
var _open_want: Array = []        # what is wanted now
var _open_job := -1
var _open_job_key: Array = []
var _open_out: Array = []
var _open_fp := 0                 # fingerprint of what _open_want was computed for
var _open_check := true           # _open_want / _open_key may differ (compare in _poll_open)
var _open_shown: Array = []       # per chain of _open_want: its first pieces shown as road
var _open_match_dirty := true     # _open_shown is to be computed anew

# overlay: line (+ selected piece, problems) and points, each drawn twice:
# depth-tested and faint through everything
var _line_mesh := ArrayMesh.new()
var _point_mesh := ArrayMesh.new()
var _line_dirty := true
var _static_dirty := true        # selected piece / problems changed
var _static_v := PackedVector3Array()
var _static_c := PackedColorArray()
var _seg_cache: Array = []         # [corners, colours] of the line per spline segment


func setup(m: TrackEditorModel, v: EditorView, track_name: String) -> void:
	model = m
	view = v
	_track_name = track_name
	name = "HeightEditor3D"
	for mesh in [_line_mesh, _point_mesh]:
		for xray in [false, true]:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = _overlay_material(xray)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
	_open = GapPreview.new()
	_open.model = model
	add_child(_open)
	_open_holder = Node3D.new()
	_open_holder.name = "OpenRoad"
	add_child(_open_holder)
	_frame = model.frame_key()
	if model.closed:
		# the first build at once (the height surface needs the path)
		var out := _build(model.to_def(track_name), model, true)
		out.merge(_closed_info())
		_take(out)
	else:
		_take_empty()
	_retarget()
	if path == null:
		top_view()


## The ground grid reaches the road and the open parts: laid anew around them
## once they come within GRID_MARGIN of its edge (without a road the ground too).
func _ground_covers() -> bool:
	var b := _grid_bounds()
	var c := model.plan_to_path(_grid_center)
	for k in 8:
		var v := b.get_endpoint(k)
		# (the grid is square in the plan, the bounds in path coordinates: the
		# circle inside the square)
		if Vector2(v.x - c.x, v.z - c.y).length() > _grid_reach - GRID_MARGIN:
			return false
	return true


## What the grid has to reach (path coordinates).
func _grid_bounds() -> AABB:
	return _bounds() if model.closed else _bounds().merge(_open_bounds())


static func _overlay_material(xray: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if xray:
		mat.no_depth_test = true
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1, 1, 1, XRAY_ALPHA)
		mat.render_priority = 10
	return mat


## Colour of the height line:
## bright over the 3D track - pale above the ground, ochre to rust below.
static func line_color(h: float) -> Color:
	if h < 0.0:
		return Color("#f0b860").lerp(Color("#c0582a"), clampf(-h / 60.0, 0.0, 1.0))
	return Color("#d8e8a0").lerp(Color.WHITE, clampf(h / 30.0, 0.0, 1.0))


func dragging() -> bool:
	return _drag >= 0 or _wave_drag or _hold_drag or _move != ""


# --- building the track ------------------------------------------------------------

## Worker thread: the track and its world from a definition (no scene tree,
## no physics). full: the checks too. gone: pieces cut out of the road.
static func _build(def: Dictionary, m: TrackEditorModel, full: bool, gone := PackedInt32Array()) -> Dictionary:
	var p := TrackPath.new(def)
	var node := Node3D.new()
	node.name = "Track3D"
	var road := TrackNode.new().build(p, true)
	GapMask.cut_out(road, p, gone)       # the road only, not the ground around it
	node.add_child(road)
	EnvironmentBuilder.build(node, 0, p.bounds(), p.ground_holes(), TrackNode.SEE_THROUGH_ALPHA)
	var out := {"path": p, "node": node, "boxes": road_boxes(p), "full": full}
	if full:
		var probs := m.problems(p)
		for o in probs:
			o["at"] = _nearest_center(p, m.plan_to_path(o["pos"]))
		out["problems"] = probs
	return out


static func _nearest_center(p: TrackPath, plan: Vector2) -> Vector3:
	var best := 0
	var best_d := INF
	for i in p.n:
		var d := Vector2(p.center[i].x, p.center[i].z).distance_squared_to(plan)
		if d < best_d:
			best_d = d
			best = i
	return p.center[best]


## What a build of the closed model is for (taken on the main thread).
func _closed_info() -> Dictionary:
	return {"for": model.to_dict(_track_name), "plan": _plan_key(), "frame": model.frame_key()}


func _plan_key() -> Array:
	return [model.pieces.size(), model.profile_length(), model.frame_key()]


## Height tools work: the lap is closed and the shown road is its plan.
func heights_on() -> bool:
	return model.closed and path != null and ribbon != null and _shown_plan == _plan_key()


func _take(out: Dictionary) -> void:
	if _content:
		_content.queue_free()
	_content = out["node"]
	# built in another frame (the start moved meanwhile): kept where it is in the plan
	_content.transform = RoadMap.reframe(out["frame"], model.frame_key())
	add_child(_content)
	path = out["path"]
	_lay_grid()
	_road_boxes = out["boxes"]
	_shown_gone = out.get("gone", null)
	if out.has("for"):
		built_for = out["for"]
	var plan: Array = out.get("plan", [])
	if out.has("problems"):
		problems = out["problems"]
	elif plan.is_empty():
		problems = []      # the lap open: no checks
	if not plan.is_empty() and (ribbon == null or out["full"]):
		ribbon = HeightRibbon.new(path)      # the plan may be new (not while dragging)
	_shown_plan = plan
	_line_dirty = true
	_static_dirty = true
	show_open(_preview, _preview_closes, _preview_dir)


## Nothing closed built yet: the see-through ground at y = 0, around the open
## parts.
func _take_empty() -> void:
	var node := Node3D.new()
	node.name = "Track3D"
	var b := _open_bounds()
	EnvironmentBuilder.build(node, 0, b, [], TrackNode.SEE_THROUGH_ALPHA)
	var no_boxes: Array[AABB] = []
	_take({"node": node, "path": null, "boxes": no_boxes, "frame": model.frame_key()})


## Lays the ground grid around the road and the open parts, unless the one
## there still reaches them.
func _lay_grid() -> void:
	if _grid and _ground_covers():
		return
	if _grid:
		remove_child(_grid)
		_grid.queue_free()
	var b := _grid_bounds()
	_grid_center = (model.path_to_plan(b.get_center()) / GRID_STEP).round() * GRID_STEP
	var half := Vector2(b.size.x, b.size.z).length() * 0.5
	_grid_reach = maxf(GRID_REACH, ceilf((half + 2.0 * GRID_MARGIN) / GRID_STEP) * GRID_STEP)
	_grid = _grid_mesh()
	add_child(_grid)


## Grid lines on the ground every GRID_STEP plan metres around _grid_center.
func _grid_mesh() -> MeshInstance3D:
	var verts := PackedVector3Array()
	var c := _grid_center
	var k := _grid_reach
	var t := -k
	while t <= k:
		for ab in [[Vector2(t, -k), Vector2(t, k)], [Vector2(-k, t), Vector2(k, t)]]:
			for w: Vector2 in ab:
				var q := model.plan_to_path(c + w)
				verts.append(Vector3(q.x, 0.05, q.y))
		t += GRID_STEP
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = GRID_COLOR
	var mi := MeshInstance3D.new()
	mi.name = "Grid"
	mi.mesh = am
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## The model's frame changed (start moved, lap reversed, first piece placed):
## camera and shown world turn / move along, so the picture does not jump.
func _follow_frame() -> void:
	var key := model.frame_key()
	if key == _frame:
		return
	var t := RoadMap.reframe(_frame, key)
	_frame = key
	_c = t * _c
	_target_c = t * _target_c
	if _pivot != null:
		_pivot = t * (_pivot as Vector3)
	var d := t.basis * Vector3(sin(_yaw), 0.0, cos(_yaw))
	_yaw = atan2(d.x, d.z)
	if _content:
		_content.transform = t * _content.transform
	if _grid:
		_grid.transform = t * _grid.transform
	_static_dirty = true       # (drawn through _content's transform)
	_line_dirty = true
	show_open(_preview, _preview_closes, _preview_dir)


## Pieces at the head of the model that are on the shown road (RoadMap).
func _road_prefix() -> int:
	return RoadMap.prefix(built_for, model)


## Whether the model's tail is the end of the shown road's lap.
func _tail_on_road() -> bool:
	return RoadMap.tail_on_road(built_for, model)


## Pieces of the shown road that are no longer in the model.
func _gone() -> PackedInt32Array:
	return RoadMap.gone(built_for, model)


## Lap index of piece i of the shown road (-1: no longer in the model).
func _lap_index(i: int) -> int:
	return RoadMap.lap_index(built_for, model, i)


## Piece of the shown road for lap index k (-1: not on it - a flat ribbon).
func road_index(k: int) -> int:
	return RoadMap.road_index(built_for, model, k)


## Lap index of the piece under the screen position (-1: none): on the shown
## road, else (the lap open) on a flat ribbon at the placing plane.
func _lap_piece_at(pos: Vector2) -> int:
	var hit: Variant = _road_hit(pos)
	if hit != null:
		var k := _lap_index(path.piece_of[hit[1]])
		if k >= 0:
			return k
	if model.closed and path != null:
		return -1
	var at: Variant = _plan_at(pos)
	if at == null:
		return -1
	var j := model.piece_at(at)
	# a piece on the road counts by the road only (not by the plane under it)
	return j if j >= 0 and (path == null or road_index(j) < 0) else -1


## A click on the piece of lap index k (with its run-out,
## TrackEditorModel.group_range). The marks stay one stretch: the piece next
## to them joins, their first or last leaves (the only one: none), one inside
## them or farther away is marked alone. span (Shift): the stretch from the
## piece marked last up to it. k < 0: none.
func mark_pieces(k: int, span := false) -> void:
	var count := model.pieces.size() + model.tail.size()
	if k < 0 or k >= count:
		mark_range(Vector2i(-1, -1))
		return
	var r := model.group_range(k)
	var pm := pieces_marked
	if span and _piece_anchor >= 0 and _piece_anchor < count:
		var a := model.group_range(_piece_anchor)
		mark_range(Vector2i(mini(a.x, r.x), maxi(a.y, r.y)), _piece_anchor)
	elif pm.x < 0:
		mark_range(r, k)
	elif r == pm:
		mark_range(Vector2i(-1, -1))                  # the only one leaves
	elif r.x == pm.y + 1:
		mark_range(Vector2i(pm.x, r.y), k)            # the next one joins
	elif r.y == pm.x - 1:
		mark_range(Vector2i(r.x, pm.y), k)            # the one before joins
	elif r.x == pm.x and r.y < pm.y:
		mark_range(Vector2i(r.y + 1, pm.y))           # the first leaves
	elif r.y == pm.y and r.x > pm.x:
		mark_range(Vector2i(pm.x, r.x - 1))           # the last leaves
	else:
		mark_range(r, k)                              # inside or farther away: alone


## Marks the pieces r.x .. r.y (lap index; x < 0: none); Shift+click marks a
## stretch from `anchor` (default: r.x).
func mark_range(r: Vector2i, anchor := -2) -> void:
	if _move == "block":
		_move = ""        # the marks changed under the drag (a key): it ends here
	pieces_marked = r if r.x >= 0 else Vector2i(-1, -1)
	_piece_anchor = -1 if r.x < 0 else (anchor if anchor >= -1 else r.x)
	_static_dirty = true
	_line_dirty = true
	show_open(_preview, _preview_closes, _preview_dir)
	selected.emit()


func _piece_marked(k: int) -> bool:
	return pieces_marked.x >= 0 and k >= pieces_marked.x and k <= pieces_marked.y


## Cursor key direction on the screen (x right, y down) as a plan axis
## (marked pieces are moved by the plan grid): the axis nearest to it as the
## camera looks now.
func plan_step(screen_dir: Vector2) -> Vector2:
	var f := Vector2(-sin(_yaw), -cos(_yaw))       # screen up, in path coordinates
	var r := Vector2(-f.y, f.x)                    # screen right
	var d := r * screen_dir.x - f * screen_dir.y
	var w := model.path_to_plan(Vector3(d.x, 0.0, d.y)) - model.path_to_plan(Vector3.ZERO)
	return Vector2(signf(w.x), 0.0) if absf(w.x) >= absf(w.y) else Vector2(0.0, signf(w.y))


## Height of the placing plane: with the lap open and a road shown, the road's
## centre height where the first deleted piece began; else the base height.
func place_y() -> float:
	if model.closed or path == null or built_for.is_empty():
		return model.base
	var k := _road_prefix()
	if k < path.pieces.size():
		return path.center[int(path.pieces[k]["i0"])].y
	return model.base


## Plan point under the mouse on the placing plane (null if none).
func mouse_plan() -> Variant:
	return _plan_at(_mouse) if _mouse.x >= 0.0 else null


func _plan_at(pos: Vector2) -> Variant:
	var hit: Variant = view.plane_hit(pos, place_y())
	return model.path_to_plan(hit) if hit != null else null


## The open parts as flat ribbons: head and tail pieces not on the shown road
## (a new track, a loaded gap, pieces drawn into the gap), `preview` after the
## head (green when it closes the lap) and the gap's anchor. Kept and drawn
## anew when the model or the road changes. Marked pieces in PIECE_ON.
## first_dir: the direction of the start straight while it is not placed yet.
func show_open(preview: Array, closes: bool, first_dir := Vector2.ZERO) -> void:
	_preview = preview
	_preview_closes = closes
	_preview_dir = first_dir
	var parts := []
	_update_open_want()
	_place_open_roads()
	if not model.closed:
		var y := place_y()
		# the pieces shown as road get no flat ribbon (the marked ones keep theirs)
		var ci := 0
		var k := _road_prefix()
		if k < model.pieces.size():
			var pose: Array = model.poses()[k]
			_chain_parts(parts, pose[0], pose[1], model.pieces.slice(k), k, y, _shown_of(ci))
			ci += 1
		if model.has_gap():
			parts.append({"pos": model.tail_pos, "dir": model.tail_dir, "group": [], "y": y,
				"col": GapPreview.PLACED, "anchor": true})
			if not _tail_on_road():
				_chain_parts(parts, model.tail_pos, model.tail_dir, model.tail, model.pieces.size(), y, _shown_of(ci))
		if not preview.is_empty():
			var e := model.end_pose()
			var dir: Vector2 = e[1] if e[1] != Vector2.ZERO else first_dir
			if dir != Vector2.ZERO:
				parts.append({"pos": e[0], "dir": dir, "group": preview, "y": y,
					"col": GapPreview.CLOSING if closes else GapPreview.SUGGEST})
		# where the layout crosses itself (the heights settle it once closed)
		for c in model.crossings():
			parts.append({"pos": c, "y": y, "col": GapPreview.NO_FIT, "ring": true})
	elif _move != "" and _move_moved:
		_move_parts(parts)
	_open.show_parts(parts)


## The drag of the marked pieces or the start line as flat ribbons: the moved
## pieces and the pieces that fill the gaps (green; red where they do not
## fit: the marked pieces where the mouse is), the start line where it would
## go (green).
func _move_parts(parts: Array) -> void:
	if _move == "start":
		if not _move_spot.is_empty():
			var sp := model.spot_pose(_move_spot)
			var y := _road_y(model.piece_x(int(_move_spot[0])) + float(_move_spot[1]))
			parts.append({"pos": (sp[0] as Vector2) - (sp[1] as Vector2) * START_MARK * 0.5, "dir": sp[1],
				"group": [TrackEditorModel.straight(START_MARK)], "y": y, "col": GapPreview.CLOSING})
		return
	if _move_offset == Vector2.ZERO:
		return
	var r := pieces_marked
	if _move_lap.is_empty():
		var bp: Array = model.poses()[r.x]
		parts.append({"pos": (bp[0] as Vector2) + _move_offset, "dir": bp[1],
			"group": model.pieces.slice(r.x, r.y + 1), "y": _move_y, "col": GapPreview.NO_FIT})
		return
	var block: Vector2i = _move_lap["block"]
	var fill: Array = _move_lap["fill"]
	var dragged_ones := model.pieces.slice(r.x, r.y + 1)
	var pos: Vector2 = _move_lap["start"]
	var dir: Vector2 = _move_lap["start_dir"]
	var lap: Array = _move_lap["pieces"]
	for k in lap.size():
		var p: Dictionary = lap[k]
		# (block x < 0: the moved pieces run across the start - the same dictionaries)
		var on := fill.has(k) or (block.x >= 0 and k >= block.x and k <= block.y) \
				or (block.x < 0 and dragged_ones.any(func(q): return is_same(q, p)))
		if on:
			parts.append({"pos": pos, "dir": dir, "group": [p], "y": _move_y, "col": GapPreview.CLOSING})
		var e := TrackEditorModel.advance(pos, dir, p)
		pos = e[0]
		dir = e[1]


## Height of the shown road's centre at profile x (current frame).
func _road_y(x: float) -> float:
	var i := clampi(path.px.bsearch(x, false) - 1, 0, path.n - 1)
	return _to_view(path.center[i]).y


## The pieces of `group` (lap index `first` on) from pose pos / dir as flat
## ribbons: one part per run of marked / not marked pieces. The first
## `shown` pieces are shown as road: only their marked ones get a ribbon.
func _chain_parts(parts: Array, pos: Vector2, dir: Vector2, group: Array, first: int, y: float, shown := 0) -> void:
	var run := []
	var run_col := Color.TRANSPARENT      # (transparent: the run is not drawn)
	var at := pos
	var heading := dir
	for j in group.size():
		var col := Color.TRANSPARENT
		if _piece_marked(first + j):
			col = PIECE_ON
		elif j >= shown:
			col = GapPreview.PLACED
		if not run.is_empty() and col != run_col:
			if run_col.a > 0.0:
				parts.append({"pos": pos, "dir": dir, "group": run, "y": y, "col": run_col})
			run = []
			pos = at
			dir = heading
		run_col = col
		run.append(group[j])
		var e := TrackEditorModel.advance(at, heading, group[j])
		at = e[0]
		heading = e[1]
	if not run.is_empty() and run_col.a > 0.0:
		parts.append({"pos": pos, "dir": dir, "group": run, "y": y, "col": run_col})


## The model changed outside (keys, undo): line, road and camera follow.
func changed() -> void:
	_move = ""            # a drag of pieces or the start line ends (the model is another)
	end_drags()
	_follow_frame()
	if not _ground_covers():
		if path == null:
			_take_empty()      # a new track grew towards the edge of the ground
		else:
			_lay_grid()
	rebuild(true)
	_line_dirty = true
	_static_dirty = true
	show_open(_preview, _preview_closes, _preview_dir)
	_retarget()


## A drag of a height point, wave or hold point ends where it is (a key
## changed the model under it: the indices it holds may be gone).
func end_drags() -> void:
	if _drag < 0 and not _wave_drag and not _hold_drag:
		return
	_drag = -1
	_wave_drag = false
	_hold_drag = false
	model.end_drag()


## Rebuild the road (full: with the checks - after an edit).
func rebuild(full := true) -> void:
	if full:
		_full_pending = true
	else:
		_dirty = true


func _start_job(full: bool) -> void:
	_job_full = full
	if model.closed:
		var def := model.to_def(_track_name)
		var info := _closed_info()
		# the checks read the frame: a private copy (the live model may change meanwhile)
		var copy := TrackEditorModel.from_dict(info["for"])
		_job = WorkerThreadPool.add_task(func():
			var out := _build(def, copy, full)
			out.merge(info)
			_job_out = out)
		return
	if built_for.is_empty():
		if path != null:
			_take_empty()
		return
	# the lap open: the last closed build stays, the pieces gone cut out of it
	var gone := _gone()
	if typeof(_shown_gone) == TYPE_PACKED_INT32_ARRAY and _shown_gone == gone:
		return
	var old := TrackEditorModel.from_dict(built_for)
	var def := old.to_def(_track_name)
	var frame := old.frame_key()
	_job = WorkerThreadPool.add_task(func():
		var out := _build(def, old, false, gone)
		out.merge({"gone": gone, "frame": frame})
		_job_out = out)


func _poll_job() -> void:
	if _job >= 0 and WorkerThreadPool.is_task_completed(_job):
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
		_take(_job_out)
		_job_out = {}
		if _job_full:
			edited.emit()        # the checks are new: the info line follows
	if _job >= 0:
		return
	if _full_pending and _drag < 0:
		_full_pending = false
		_dirty = false
		_start_job(true)
	elif _dirty and _rebuild_t >= 1.0 / PREVIEW_RATE:
		_dirty = false
		_rebuild_t = 0.0
		_start_job(false)


## The open lap's placed pieces that are not on the shown road, as chains to
## build as road: [place_y, [[plan pos, plan dir, pieces (copies)], ...]]
## ([]: none - the lap closed or nothing placed beyond the road).
func _open_chains() -> Array:
	if model.closed:
		return []
	var chains := []
	var k := _road_prefix()
	if k < model.pieces.size():
		var pose: Array = model.poses()[k]
		chains.append([pose[0], pose[1], model.pieces.slice(k).duplicate(true)])
	if model.has_gap() and not _tail_on_road():
		chains.append([model.tail_pos, model.tail_dir, model.tail.duplicate(true)])
	return [] if chains.is_empty() else [place_y(), chains]


## Worker thread: the chains of _open_chains() as open roads, flat at its
## height. The road is built at base >= PieceMini.BASE (lower puts a tunnel
## around a flat road) and moved down onto the height (_place_open_roads).
static func _build_open(key: Array) -> Array:
	var y: float = key[0]
	var base := maxf(y, PieceMini.BASE)
	var out := []
	for ch: Array in key[1]:
		var p := TrackPath.new({"name": "open", "base": base, "pieces": ch[2], "heights": []}, true)
		var node := TrackNode.new().build(p, true)
		if y < base:
			_cut_below(node, base - y)
		out.append({"path": p, "node": node, "pos": ch[0], "dir": ch[1], "y": y, "base": base})
	return out


## Drops the triangles of the road's meshes that lie wholly below `level` (in
## the node's frame): the road built at base 5 m and moved down onto a lower
## placing height would otherwise have its pillars reach under the ground.
## (Triangles crossing the level stay.)
static func _cut_below(node: Node3D, level: float) -> void:
	for c in node.get_children():
		var mi := c as MeshInstance3D
		if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		var arrays: Array = mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var keep := PackedInt32Array()
		for t in range(0, v.size() - 2, 3):
			if maxf(v[t].y, maxf(v[t + 1].y, v[t + 2].y)) >= level:
				keep.append(t)
		if keep.size() * 3 == v.size():
			continue
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR]:
			var src = arrays[slot]
			if src == null:
				continue
			var dst = src.duplicate()
			dst.resize(keep.size() * 3)
			for q in keep.size():
				for k in 3:
					dst[q * 3 + k] = src[keep[q] + k]
			out[slot] = dst
		var mat := mi.mesh.surface_get_material(0)
		var m := ArrayMesh.new()
		if keep.size() > 0:
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
			m.surface_set_material(0, mat)
		mi.mesh = m


## _open_want anew when the model (or what the road is built for) changed:
## compared by a cheap hash, not by building the chains on every mouse move.
func _update_open_want() -> void:
	var fp := hash([model.pieces, model.tail, model.tail_pos, model.tail_dir, model.start, model.start_dir,
			model.closed, model.base, _road_prefix(), _tail_on_road(), place_y()])
	if fp != _open_fp:
		_open_fp = fp
		_open_want = _open_chains()
		_open_check = true
		_open_match_dirty = true
	if _open_match_dirty:
		_open_match_dirty = false
		_match_open()


## Which built open roads still match what is wanted: a road is shown for a
## chain of _open_want only while its pieces are a prefix of that chain (same
## start pose and height); else it is hidden (an undone piece, a changed start).
## _open_shown: per chain of _open_want, the pieces shown as road.
func _match_open() -> void:
	var wc: Array = [] if _open_want.is_empty() else _open_want[1]
	_open_shown = []
	_open_shown.resize(wc.size())
	_open_shown.fill(0)
	var taken := []
	taken.resize(wc.size())
	taken.fill(false)
	for j in _open_roads.size():
		var node := _open_roads[j]["node"] as Node3D
		node.visible = false
		if _open_key.is_empty() or _open_want.is_empty() or not is_equal_approx(_open_key[0], _open_want[0]):
			continue
		var kc: Array = _open_key[1][j]
		for i in wc.size():
			if not taken[i] and _is_prefix_chain(kc, wc[i]):
				taken[i] = true
				_open_shown[i] = (kc[2] as Array).size()
				node.visible = true
				break


static func _is_prefix_chain(a: Array, b: Array) -> bool:
	if a[0] != b[0] or a[1] != b[1] or (a[2] as Array).size() > (b[2] as Array).size():
		return false
	for k in (a[2] as Array).size():
		if a[2][k] != b[2][k]:
			return false
	return true


func _shown_of(chain: int) -> int:
	return int(_open_shown[chain]) if chain < _open_shown.size() else 0


## The open roads where their chains start in the current frame: TrackPath's
## first sample is its origin, heading -z.
func _place_open_roads() -> void:
	for r: Dictionary in _open_roads:
		var a := model.plan_to_path(r["pos"])
		var d := model.plan_to_path((r["pos"] as Vector2) + (r["dir"] as Vector2)) - a
		(r["node"] as Node3D).transform = Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.y)),
				Vector3(a.x, float(r["y"]) - float(r["base"]), a.y))


## Builds the open roads anew when the placed pieces changed (one job at a
## time; meanwhile the old ones and the flat ribbons show). With nothing open
## any more they go - once the lap is closed, when its build is shown.
func _poll_open() -> void:
	if _open_job >= 0:
		if not WorkerThreadPool.is_task_completed(_open_job):
			return
		WorkerThreadPool.wait_for_task_completion(_open_job)
		_open_job = -1
		var out := _open_out
		_open_out = []
		_take_open(out, _open_job_key)
		_open_check = true
	if not _open_check:
		return
	if _open_want == _open_key:
		_open_check = false
		return
	if _open_want.is_empty():
		if _job < 0 and not _full_pending:
			_take_open([], [])
		return
	var key := _open_want
	_open_job_key = key
	_open_job = WorkerThreadPool.add_task(func(): _open_out = _build_open(key))


func _take_open(out: Array, key: Array) -> void:
	for r: Dictionary in _open_roads:
		(r["node"] as Node).queue_free()
	_open_roads = out
	_open_key = key
	_open_match_dirty = true
	for r: Dictionary in out:
		_open_holder.add_child(r["node"])
	show_open(_preview, _preview_closes, _preview_dir)      # (places them; the ribbons follow)


func _exit_tree() -> void:
	if _open_job >= 0:
		WorkerThreadPool.wait_for_task_completion(_open_job)
		_open_job = -1
		for r: Dictionary in _open_out:
			(r["node"] as Node).free()
	if _job >= 0:
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
		if _job_out.has("node"):
			(_job_out["node"] as Node).free()


# --- selection and camera -------------------------------------------------------------

## 3D position of point i of model.points() (on the line).
func point_pos(i: int) -> Vector3:
	var q: Array = model.points()[i]
	return ribbon.point_at(float(q[0]), float(q[1])) + Vector3.UP * LINE_LIFT


## Selects point i (blue). move_camera (a double click on it): the camera
## turns around it from now on; else it stays where it is.
func select_point(i: int, move_camera := false) -> void:
	point = i
	wave = -1
	hold = []
	loop = -1
	marked = [i] if i >= 0 else []
	_mark_anchor = i
	if i >= 0:
		_unmark_pieces()
		piece = _piece_at_x(float(model.points()[i][0]))
		if move_camera:
			_focus_on(_to_view(point_pos(i)), FOCUS_DIST)
	_line_dirty = true
	_static_dirty = true
	selected.emit()


## No pieces marked any more (a point, wave, hold or loop is selected).
func _unmark_pieces() -> void:
	if pieces_marked.x >= 0:
		pieces_marked = Vector2i(-1, -1)
		_piece_anchor = -1
		show_open(_preview, _preview_closes, _preview_dir)


## Marks piece k (B drawbridge, info line). move_camera: the camera turns
## around the piece's middle from now on - for callers that pick a piece from
## outside the view (the tests); a click in the 3D view moves the camera
## itself (_focus_after_click).
func select_piece(k: int, move_camera := false) -> void:
	piece = k
	point = -1
	marked = []
	wave = -1
	hold = []
	loop = -1
	if move_camera:
		focus_piece(k)
	_line_dirty = true
	_static_dirty = true
	selected.emit()


## Piece at profile x (loops have no length there).
func _piece_at_x(x: float) -> int:
	for k in path.pieces.size():
		var pc: Dictionary = path.pieces[k]
		if not TrackPath.is_stunt(pc) and x >= float(pc["x0"]) and x < float(pc["x0"]) + float(pc["length"]):
			return k
	return path.pieces.size() - 1


## Selects the hold point [piece, side] (purple mark; []: none).
func select_hold(h: Array) -> void:
	hold = h
	wave = -1
	loop = -1
	point = -1
	marked = []
	if not h.is_empty():
		_unmark_pieces()
		piece = h[0]
	_line_dirty = true
	_static_dirty = true
	selected.emit()


## 3D position of a hold mark ([piece, side, x]): on the middle of the road.
func hold_pos(mark: Array) -> Vector3:
	var i := path._index_at_x(float(mark[2]))
	return path.center[i] + path.up[i] * LINE_LIFT


## U: a hold point where the mouse is on the road; selected. False if the
## mouse is not on a straight next to a banked curve.
func add_hold_at_mouse() -> bool:
	if not heights_on():
		return false
	var hit: Variant = _road_hit(_mouse) if _mouse.x >= 0.0 else null
	if hit == null:
		return false
	var h := model.add_hold(_x_of_hit(hit[0], hit[1]))
	if h.is_empty():
		return false
	select_hold(h)
	rebuild(true)
	edited.emit()
	return true


## Hold mark under the screen position ([] if none): [piece, side].
func _hold_at(pos: Vector2) -> Array:
	var best: Array = []
	if not heights_on():
		return best
	var best_d := PICK_PX
	for mk in model.hold_marks():
		var sp: Variant = view.to_screen(hold_pos(mk))
		if sp != null and (sp as Vector2).distance_to(pos) < best_d:
			best_d = (sp as Vector2).distance_to(pos)
			best = [mk[0], mk[1]]
	return best


## Dragging the selected hold point along its straight.
func _hold_to(pos: Vector2) -> void:
	if hold.is_empty():
		return
	var r := view.ray(pos)
	var h: Variant = ribbon.hit(r[0], r[1], model.hold_x(hold[0], hold[1]))
	if h == null:
		return
	model.move_hold(hold[0], hold[1], (h as Vector2).x, false)
	rebuild(false)
	_line_dirty = true
	dragged.emit()


## Selects loop k (piece index, green mark on its top; -1: none).
func select_loop(k: int) -> void:
	loop = k
	wave = -1
	hold = []
	point = -1
	marked = []
	if k >= 0:
		_unmark_pieces()
		piece = k
	_line_dirty = true
	_static_dirty = true
	selected.emit()


## Loop pieces of the track as built (indices into path.pieces).
func _loops() -> Array:
	var out := []
	for k in path.pieces.size():
		if path.pieces[k]["type"] == "O":
			out.append(k)
	return out


## 3D position of the mark of loop k: over the top of the loop (outside).
func loop_pos(k: int) -> Vector3:
	var pc: Dictionary = path.pieces[k]
	var i := (int(pc["i0"]) + int(pc["i1"])) / 2
	return path.center[i] - path.up[i] * 1.5


## Loop mark under the screen position (-1 if none).
func _loop_at(pos: Vector2) -> int:
	var best := -1
	if not heights_on():
		return best
	var best_d := PICK_PX * 1.5
	for k in _loops():
		var sp: Variant = view.to_screen(loop_pos(k))
		if sp != null and (sp as Vector2).distance_to(pos) < best_d:
			best_d = (sp as Vector2).distance_to(pos)
			best = k
	return best


## Selects wave k (orange mark; -1: none).
func select_wave(k: int) -> void:
	wave = k
	hold = []
	loop = -1
	point = -1
	marked = []
	if k >= 0:
		_unmark_pieces()
		piece = _piece_at_x(float(model.waves[k][0]))
	_line_dirty = true
	_static_dirty = true
	selected.emit()


## 3D position of the mark of wave k: on its edge of the road.
func wave_pos(k: int) -> Vector3:
	var w: Array = model.waves[k]
	var i := path._index_at_x(float(w[0]))
	return path.center[i] + path.right[i] * path.half_width[i] * float(w[1]) + path.up[i] * LINE_LIFT


## W: a wave where the mouse is on the road, on the edge of the half it
## points at; selected. False if the mouse is not on the road.
func add_wave_at_mouse() -> bool:
	if not heights_on():
		return false
	var hit: Variant = _road_hit(_mouse) if _mouse.x >= 0.0 else null
	if hit == null:
		return false
	var i: int = hit[1]
	var side := 1 if ((hit[0] as Vector3) - path.center[i]).dot(path.right[i]) >= 0.0 else -1
	var k := model.add_wave(_x_of_hit(hit[0], hit[1]), side)
	if k < 0:
		return false
	select_wave(k)
	rebuild(true)
	edited.emit()
	return true


## Dragging the selected wave: along the lap to where the mouse is (on the
## surface over the plan, as a dragged point); its height stays.
func _wave_to(pos: Vector2) -> void:
	if wave < 0 or wave >= model.waves.size():
		return
	var w: Array = model.waves[wave]
	var r := view.ray(pos)
	var h: Variant = ribbon.hit(r[0], r[1], float(w[0]))
	if h == null:
		return
	wave = model.set_wave(wave, (h as Vector2).x, float(w[2]), false)
	rebuild(false)
	_line_dirty = true
	dragged.emit()


## Wave mark under the screen position (-1 if none).
func _wave_at(pos: Vector2) -> int:
	var best := -1
	if not heights_on():
		return best
	var best_d := PICK_PX
	for k in model.waves.size():
		var sp: Variant = view.to_screen(wave_pos(k))
		if sp != null and (sp as Vector2).distance_to(pos) < best_d:
			best_d = (sp as Vector2).distance_to(pos)
			best = k
	return best


## Ctrl+click (toggle) / Shift+click (span) on point i: marks it
## too or no longer, or all points from the one marked last up to it. Not
## the start and end of the lap.
func mark_point(i: int, span: bool) -> void:
	var last := model.points().size() - 1
	if i <= 0 or i >= last:
		return
	_unmark_pieces()
	marked = marked.filter(func(j): return j > 0 and j < last)
	if span and _mark_anchor > 0 and _mark_anchor < last:
		for j in range(mini(_mark_anchor, i), maxi(_mark_anchor, i) + 1):
			if not marked.has(j):
				marked.append(j)
		point = i
	elif marked.has(i):
		marked.erase(i)
		if point == i:
			point = marked[-1] if not marked.is_empty() else -1
	else:
		marked.append(i)
		point = i
		_mark_anchor = i
	if point >= 0:
		piece = _piece_at_x(float(model.points()[point][0]))
	_line_dirty = true
	_static_dirty = true
	selected.emit()


## What the camera turns around: _pivot (the point double-clicked last, or
## the middle of the piece selected with move_camera - it stays put
## while that point is dragged); null: the whole track.
func focus() -> Variant:
	return _pivot


func _auto_dist() -> float:
	if focus() != null:
		return _focus_dist
	var b := _bounds()
	return maxf(b.size.x, b.size.z) * 0.9 + 60.0


## What the camera shows without a focus: the built road, else the open parts
## (path coordinates).
func _bounds() -> AABB:
	return _content.transform * path.bounds() if path != null and _content else _open_bounds()


## A point of the shown road (built in an older frame, maybe) in the current
## model frame, which the camera lives in.
func _to_view(v: Vector3) -> Vector3:
	return _content.transform * v if _content else v


## Plan bounds of the model's pieces (head and tail) in path coordinates at
## y = 0; nothing placed: EMPTY_AREA around the start.
func _open_bounds() -> AABB:
	var b: Variant = null
	for chain in [[model.start, model.start_dir, model.pieces], [model.tail_pos, model.tail_dir, model.tail]]:
		var pos: Vector2 = chain[0]
		var dir: Vector2 = chain[1]
		for p in chain[2]:
			for q in TrackEditorModel.sample(pos, dir, p, 10.0):
				var v := model.plan_to_path(q)
				var v3 := Vector3(v.x, 0.0, v.y)
				b = AABB(v3, Vector3.ZERO) if b == null else (b as AABB).expand(v3)
			var e := TrackEditorModel.advance(pos, dir, p)
			pos = e[0]
			dir = e[1]
	if b == null:
		var o := model.plan_to_path(model.start)
		return AABB(Vector3(o.x - EMPTY_AREA * 0.5, 0.0, o.y - EMPTY_AREA * 0.5), Vector3(EMPTY_AREA, 0.0, EMPTY_AREA))
	return b


## The camera turns around p from now on, dist away (the wheel's distance
## is dropped).
func _focus_on(p: Vector3, dist: float) -> void:
	_pivot = p
	_focus_dist = dist
	_zoom_dist = 0.0
	_retarget()


## The camera turns around the middle of piece k of the shown road and sees
## all of it (no-op for k outside the road).
func focus_piece(k: int) -> void:
	var f := _piece_focus(k)
	if not f.is_empty():
		_focus_on(f[0], f[1])


## Pivot and distance onto piece k of the shown road ([]: k is not on it).
func _piece_focus(k: int) -> Array:
	if path == null or k < 0 or k >= path.pieces.size():
		return []
	var pc: Dictionary = path.pieces[k]
	return [_to_view(path.center[(int(pc["i0"]) + int(pc["i1"])) / 2]), _piece_dist(k)]


## A click turns the camera onto [pivot, distance] (f; [] none) once no
## double click can follow it any more.
func _focus_after_click(f: Array) -> void:
	_click_focus = f
	_click_focus_t = DOUBLE_CLICK_WAIT


## Camera distance that shows all of piece k of the shown road: by its size,
## at least about a road's width around it.
func _piece_dist(k: int) -> float:
	var pc: Dictionary = path.pieces[k]
	var b := AABB(path.center[int(pc["i0"])], Vector3.ZERO)
	for i in range(int(pc["i0"]), int(pc["i1"])):
		b = b.expand(path.center[i])
	b = b.expand(path.center[int(pc["i1"]) % path.center.size()])     # its end (the last piece's: the lap's start)
	var ext := maxf(b.size.x, maxf(b.size.y, b.size.z))
	return clampf(ext * 1.3 + 40.0, PIECE_DIST_MIN, _max_dist())


func _retarget() -> void:
	var f: Variant = focus()
	_target_c = f if f != null else _bounds().get_center()
	_zoom_dist = minf(_zoom_dist, _max_dist())      # (zoomed out while closed, then a piece deleted)
	_target_d = minf(_zoom_dist if _zoom_dist > 0.0 else _auto_dist(), _max_dist())
	if _d <= 0.0:      # first view: no travel
		_c = _target_c
		_d = _target_d


## Eye position of the camera now.
func eye() -> Vector3:
	return _c + Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch)) * _d


## The point the camera looks at now.
func look_at_point() -> Vector3:
	return _c


## The camera looks straight down (the plan view, north up as in the plan:
## the yaw is the frame's angle, see _place_camera).
func top_view() -> void:
	_pitch = PITCH_TOP
	_yaw = model.frame_key().z


func turn(relative: Vector2) -> void:
	_yaw -= relative.x * 0.01
	_pitch = clampf(_pitch + relative.y * 0.01, PITCH_MIN, PITCH_MAX)


## Middle mouse: the camera and the point it turns around move across the
## view (the look-at point follows the mouse). From the whole track on, the
## camera keeps its distance.
func pan(relative: Vector2) -> void:
	var b := Basis.looking_at(_c - eye() if (_c - eye()).length_squared() > 1e-6 else Vector3.FORWARD, Vector3.UP)
	var d := (-b.x * relative.x + b.y * relative.y) * view.pixel_metres(_c)
	if _pivot == null and _zoom_dist <= 0.0:
		_zoom_dist = _target_d
	_pivot = (_pivot if _pivot != null else _target_c) + d
	_c += d
	_retarget()


## Wheel: factor < 1 closer, > 1 farther.
func zoom(factor: float) -> void:
	_zoom_dist = clampf((_auto_dist() if _zoom_dist <= 0.0 else _zoom_dist) * factor, 8.0, _max_dist())
	_target_d = _zoom_dist


## Farthest camera distance: with the lap open the placing plane must stay
## within EditorView.PLANE_REACH of the eye.
func _max_dist() -> float:
	return 5000.0 if model.closed else OPEN_MAX_DIST


func _place_camera() -> void:
	# the eye looks at the pivot, turning up / down with it too (VR: the head
	# looks around from there, 6DOF on top)
	var e := eye()
	var look := _c - e
	if look.length_squared() <= 1e-6:
		look = Vector3.FORWARD
	# straight down: "up" on the screen is forward, turned by the yaw (as just
	# before the top, so turning the camera there still turns the picture)
	var up := Vector3.FORWARD.rotated(Vector3.UP, _yaw) if look.normalized().y < -0.99999 else Vector3.UP
	XrManager.set_base(Transform3D(Basis.looking_at(look, up), e))


func _process(dt: float) -> void:
	_rebuild_t += dt
	if not _click_focus.is_empty():
		_click_focus_t -= dt
		if _click_focus_t <= 0.0:
			var f := _click_focus
			_click_focus = []
			_focus_on(f[0], f[1])
	_follow_frame()
	_poll_job()
	_poll_open()
	if not _c.is_equal_approx(_target_c) or not is_equal_approx(_d, _target_d):
		var k := 1.0 - exp(-dt * CAM_SPEED)
		_c = _c.lerp(_target_c, k)
		_d = lerpf(_d, _target_d, k)
		if _c.distance_to(_target_c) < 0.05 and absf(_d - _target_d) < 0.05:
			_c = _target_c
			_d = _target_d
	_place_camera()
	if track_cursor and not XrManager.base_transform().is_equal_approx(_cursor_from):
		_update_cursor()      # the track moved under the pointer
	if _line_dirty:
		_line_dirty = false
		_draw_line()
	_draw_points()     # every frame: their size follows the camera


# --- input -------------------------------------------------------------------------------

## Mouse in the 3D view (not over the editor's controls). True if used.
func handle(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_mouse = mm.position
		if _drag >= 0:
			_drag_to(mm.position)
		elif _move != "":
			_move_to(mm.position)
		elif _wave_drag:
			_wave_to(mm.position)
		elif _hold_drag:
			_hold_to(mm.position)
		elif _panning:
			pan(mm.relative)
		elif _right_down:
			# by the mouse's own travel: in VR the pointer stays put meanwhile
			_right_moved += mm.relative.length()
			if _turning or _right_moved >= CLICK_SLOP:
				_turning = true
				turn(mm.relative)
		_update_cursor()
		return true
	if not (event is InputEventMouseButton):
		return false
	var mb := event as InputEventMouseButton
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if mb.double_click:
					_click_focus = []      # the click before became a double click: no camera turn
				_left_click(mb.position, mb.double_click, mb.shift_pressed, mb.ctrl_pressed)
			elif _move != "":
				_end_move()
			elif _wave_drag or _hold_drag:
				_wave_drag = false
				_hold_drag = false
				model.end_drag()
				rebuild(true)
				edited.emit()
			elif _drag >= 0:
				if _drag_single and not _drag_moved:
					select_point(_drag)       # a click on one of several: that one alone
				if not _drag_moved:
					_focus_after_click([_to_view(point_pos(_drag)), FOCUS_DIST])     # the camera turns around it
				_drag = -1
				model.end_drag()
				_update_cursor()
				rebuild(true)
				_line_dirty = true
		MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_right_down = true
				_turning = false
				_right_moved = 0.0
			else:
				if not _turning:
					var i := _point_at(mb.position)
					var wk := _wave_at(mb.position) if i < 0 else -1
					if wk >= 0 and model.delete_wave(wk):
						wave = -1
						rebuild(true)
						edited.emit()
					var hk := _hold_at(mb.position) if i < 0 and wk < 0 else []
					if not hk.is_empty() and model.delete_hold(hk[0], hk[1]):
						hold = []
						rebuild(true)
						edited.emit()
					if i >= 0 and model.delete_point(i):
						point = -1
						marked = []
						_hover = -1
						rebuild(true)
						_line_dirty = true
						edited.emit()
					if i < 0 and wk < 0 and hk.is_empty() and _piece_marked(_lap_piece_at(mb.position)):
						delete_clicked.emit()      # the marked pieces go (TrackEditor)
				_right_down = false
				_turning = false
		MOUSE_BUTTON_MIDDLE:
			_panning = mb.pressed
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				zoom(0.87 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.15)
		_:
			return false
	return true


func _left_click(pos: Vector2, double: bool, shift := false, ctrl := false) -> void:
	if not model.closed:
		# a gap open: a click on a piece marks it (only those next to the gap
		# can go); beside the road, and on a new track, it places - and while
		# the suggestion closes the gap (green) a plain click takes it, also
		# over the road around the anchor (Shift+click still marks there)
		var k := _lap_piece_at(pos) if model.has_gap() and (shift or not _preview_closes) else -1
		if k >= 0:
			mark_pieces(k, shift)
			return
		var at: Variant = _plan_at(pos)
		if at != null:
			if pieces_marked.x >= 0:
				mark_pieces(-1)
			placed_click.emit(at)
		return
	var i := _point_at(pos)
	if i < 0 and not double:
		var lk := _loop_at(pos)
		if lk >= 0:
			select_loop(lk)
			return
		var wk := _wave_at(pos)
		if wk >= 0:
			select_wave(wk)
			model.begin_drag()      # an undo step once it moves
			_wave_drag = true
			return
		var hk := _hold_at(pos)
		if not hk.is_empty():
			select_hold(hk)
			model.begin_drag()
			_hold_drag = true
			return
	if i >= 0 and double:
		# a double click kinks the point (as C) or takes the kink back; the
		# first click of it already turned the camera onto the point
		if i > 0 and i < model.points().size() - 1 and model.toggle_corner(i):
			_line_dirty = true
			rebuild(true)
			edited.emit()
		return
	if i >= 0:
		if (shift or ctrl) and not double:
			mark_point(i, shift)
			if marked.has(i):
				model.begin_drag()
				_begin_drag(i, pos)
			return
		model.begin_drag()     # an undo step once the point moves
		if marked.size() > 1 and marked.has(i) and not double:
			point = i
			_begin_drag(i, pos)
			_drag_single = true
			return
		_start_drag(i, pos)
		return
	if not double and not shift and not ctrl and _begin_move(pos):
		return     # (a click without moving marks on the release)
	var hit: Variant = _road_hit(pos)
	if hit != null and double and heights_on():
		var x := _x_of_hit(hit[0], hit[1])
		var j := model.add_point(x, HeightSpline.height(model.points(), x))
		if j >= 0:
			# only added: a click on it selects it (and moves the camera)
			if point >= j:
				point += 1       # the selected point keeps its place
			for n in marked.size():
				if marked[n] >= j:
					marked[n] += 1
			_line_dirty = true
			rebuild(true)
			edited.emit()
		return
	_road_click(pos, shift)


## A click on the road marks its piece (selected too, for B and the info
## line); beside the road: unmarks.
func _road_click(pos: Vector2, shift: bool) -> void:
	var k := _lap_piece_at(pos)
	if k >= 0 and heights_on():
		select_piece(k)
	if k >= 0:
		# (a flat piece not on the shown road: the camera stays)
		_focus_after_click(_piece_focus(road_index(k)))
	mark_pieces(k, shift)


## Whether screen position pos is on the start line (the mark across the
## road at the start).
func _on_start_line(pos: Vector2) -> bool:
	var hit: Variant = _road_hit(pos)
	if hit == null:
		return false
	var d: Vector3 = (hit[0] as Vector3) - path.center[0]
	var grab := maxf(START_MARK, START_GRAB_PX * view.pixel_metres(_to_view(hit[0])))
	return absf(d.dot(path.forward[0])) < grab and absf(d.dot(path.right[0])) <= path.half_width[0] \
			and absf(d.dot(path.up[0])) < 1.0


## Left button down (closed lap): on the start line it begins dragging that,
## on a marked piece the marked ones. False if neither.
func _begin_move(pos: Vector2) -> bool:
	if not heights_on():
		return false
	if _on_start_line(pos):
		_move = "start"
		_move_y = _to_view(path.center[0]).y
	elif pieces_marked.x >= 0 and _piece_marked(_lap_piece_at(pos)):
		_move = "block"
		_move_y = _to_view(_road_hit(pos)[0]).y
	else:
		return false
	var at: Variant = view.plane_hit(pos, _move_y)
	if at == null:
		_move = ""
		return false
	_move_from = model.path_to_plan(at)
	_move_px = pos
	_move_moved = false
	_move_offset = Vector2.ZERO
	_move_lap = {}
	_move_spot = []
	return true


func _move_to(pos: Vector2) -> void:
	if not _move_moved and pos.distance_to(_move_px) < CLICK_SLOP:
		return
	_move_moved = true
	var at: Variant = view.plane_hit(pos, _move_y)
	if at == null:
		return
	var w := model.path_to_plan(at)
	if _move == "start":
		_move_spot = model.start_spot(w)
	else:
		var off := (w - _move_from).round()     # whole metres
		if off == _move_offset:
			return
		_move_offset = off
		_move_lap = model.moved(pieces_marked.x, pieces_marked.y, off) if off != Vector2.ZERO else {}
	show_open(_preview, _preview_closes, _preview_dir)


## Left button up: the drag is done (TrackEditor changes the model); without
## moving it was a click.
func _end_move() -> void:
	var what := _move
	_move = ""
	show_open(_preview, _preview_closes, _preview_dir)
	if not _move_moved:
		_road_click(_move_px, false)
	elif what == "start":
		start_dragged.emit(_move_spot)
	elif _move_offset != Vector2.ZERO:
		block_dragged.emit(_move_offset, _move_lap)


func _start_drag(i: int, pos: Vector2) -> void:
	select_point(i)
	_begin_drag(i, pos)


## Point i (and the others marked with it) follows the mouse from now on.
func _begin_drag(i: int, pos: Vector2) -> void:
	_drag = i
	_drag_px = pos
	_drag_moved = false
	_drag_single = false
	_drag_off = Vector2.ZERO
	var q: Array = model.points()[i]
	var r := view.ray(pos)
	var h: Variant = ribbon.hit(r[0], r[1], float(q[0]))
	if h != null:
		_drag_off = Vector2(float(q[0]), float(q[1])) - h


## The point under the mouse (hover) and, in VR, the pointer's depth (see
## cursor_depth) - after the mouse or the camera moved.
func _update_cursor() -> void:
	_cursor_from = XrManager.base_transform()
	if _mouse.x < 0.0:
		return
	if _drag < 0 and not _turning:
		_hover = _point_at(_mouse)
	if not track_cursor:
		return
	var r := view.ray(_mouse)
	var from: Vector3 = r[0]
	var dir: Vector3 = r[1]
	if _drag >= 0:
		cursor_depth = from.distance_to(point_pos(_drag))
	elif _hover >= 0:
		cursor_depth = from.distance_to(point_pos(_hover))
	else:
		var hit: Variant = _road_hit_ray(from, dir)
		var plane: Variant = view.plane_hit(_mouse, place_y()) if hit == null and not model.closed else null
		if hit != null:
			cursor_depth = from.distance_to(hit[0])
		elif plane != null:
			cursor_depth = from.distance_to(plane)      # the placing plane (lap open)
		elif absf(dir.y) > 1e-4 and -from.y / dir.y > 0.0:
			cursor_depth = minf(-from.y / dir.y, SKY_DEPTH)     # the ground
		else:
			cursor_depth = SKY_DEPTH


func _drag_to(pos: Vector2) -> void:
	var q: Array = model.points()[_drag]
	var r := view.ray(pos)
	var h: Variant = ribbon.hit(r[0], r[1], float(q[0]))
	if h == null:
		return
	var at: Vector2 = h + _drag_off
	if pos.distance_to(_drag_px) >= CLICK_SLOP:
		_drag_moved = true
	if marked.size() > 1 and marked.has(_drag):
		if _drag_moved:
			model.move_points(marked, at.x - float(q[0]), at.y - float(q[1]), false)
			_line_dirty = true
			_dirty = true
			dragged.emit()
		return
	# snapping to / off a wall: WALL_SNAP, or 10 pixels' worth far away
	var snap := maxf(TrackEditorModel.WALL_SNAP, 10.0 * view.pixel_metres(point_pos(_drag)))
	model.move_point(_drag, at.x, at.y, false, snap)
	_line_dirty = true
	_dirty = true
	dragged.emit()


## Point under the screen position (-1 if none). A point behind the road the
## mouse is on does not count: at a crossing a click on the upper road must
## not take a point of the road below (it shows through, but is not there).
func _point_at(pos: Vector2) -> int:
	if not heights_on():
		return -1
	var pts := model.points()
	var near := []          # [screen distance, index] within PICK_PX
	for i in pts.size():
		var s: Variant = view.to_screen(point_pos(i))
		if s == null:
			continue
		var d := (s as Vector2).distance_to(pos)
		if d < PICK_PX:
			near.append([d, i])
	if near.is_empty():
		return -1
	near.sort_custom(func(a, b): return a[0] < b[0])
	var eye_pos: Vector3 = view.ray(pos)[0]
	for c in near:
		# hidden only by another part of the lap (a crossing): the ray from
		# the eye to it meets a road before it that is far from it along the
		# lap. Its own road around it (the upper end of its pit or jump) does
		# not count - the point shows through there and is meant to be taken
		var p := point_pos(c[1])
		var hit: Variant = _road_hit_ray(eye_pos, (p - eye_pos).normalized())
		if hit == null or eye_pos.distance_to(hit[0]) > eye_pos.distance_to(p) - OCCLUDE_MARGIN \
				or ribbon.lap_distance(_x_of_hit(hit[0], hit[1]), float(pts[c[1]][0])) < OWN_ROAD:
			return c[1]
	return -1


## Profile x of a point p on the road between sample i and the next one
## (from _road_hit): on that very road - at a crossing not the other one,
## however near its centre line is.
func _x_of_hit(p: Vector3, i: int) -> float:
	var j := (i + 1) % path.n
	var a := path.center[i]
	var ab := path.center[j] - a
	var u := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0) if ab.length_squared() > 1e-8 else 0.0
	var xj := path.px[j] if j > 0 else path.profile_length     # the lap ends at the start
	return lerpf(path.px[i], xj, u)


## The road under the screen position: [point in path coordinates (the
## frame the shown road was built in), sample index] or null.
func _road_hit(pos: Vector2) -> Variant:
	if path == null:
		return null
	var r := view.ray(pos)
	var to_path := _content.transform.affine_inverse() if _content else Transform3D.IDENTITY
	return _road_hit_ray(to_path * (r[0] as Vector3), to_path.basis * (r[1] as Vector3))


static func road_boxes(p: TrackPath) -> Array[AABB]:
	var out: Array[AABB] = []
	for first in range(0, p.n, ROAD_CHUNK):
		var box := AABB(p.center[first], Vector3.ZERO)
		for k in range(first, mini(first + ROAD_CHUNK, p.n) + 1):     # with the end of the last segment
			var i := k % p.n
			var side := p.right[i] * p.half_width[i]
			box = box.expand(p.center[i] - side).expand(p.center[i] + side)
		out.append(box.grow(0.1))
	return out


## Road segments a ray may meet (by the boxes around them).
func _segments_on_ray(from: Vector3, dir: Vector3) -> PackedInt32Array:
	var out := PackedInt32Array()
	for b in _road_boxes.size():
		if _road_boxes[b].has_point(from) or _road_boxes[b].intersects_ray(from, dir) != null:
			for i in range(b * ROAD_CHUNK, mini((b + 1) * ROAD_CHUNK, path.n)):
				out.append(i)
	return out


## The first road a ray from `from` along dir meets: [world point, sample
## index] or null.
func _road_hit_ray(from: Vector3, dir: Vector3) -> Variant:
	var best: Variant = null
	var best_d := INF
	for i in _segments_on_ray(from, dir):
		# no road: gaps, and the vertical walls of pits and jumps (the
		# segment across a wall would stand in the wall and hide its foot point)
		if path.road[i] == 0 or path.step[i] == 1:
			continue
		# nor the pieces cut out of the shown road (a gap)
		if _shown_gone != null and (_shown_gone as PackedInt32Array).has(path.piece_of[i]):
			continue
		var j := (i + 1) % path.n
		var li := path.center[i] - path.right[i] * path.half_width[i]
		var ri := path.center[i] + path.right[i] * path.half_width[i]
		var lj := path.center[j] - path.right[j] * path.half_width[j]
		var rj := path.center[j] + path.right[j] * path.half_width[j]
		for tri in [[li, lj, rj], [li, rj, ri]]:
			var p: Variant = Geometry3D.ray_intersects_triangle(from, dir, tri[0], tri[1], tri[2])
			if p != null:
				var d := from.distance_squared_to(p)
				if d < best_d:
					best_d = d
					best = [p, i]
	return best


# --- overlay ------------------------------------------------------------------------------

## The six corners of a flat band from a to b, w wide across the plan
## normal n (unlit overlay: no normals needed).
static func _band(a: Vector3, b: Vector3, n: Vector2, w: float) -> PackedVector3Array:
	var s := Vector3(n.x, 0.0, n.y) * w * 0.5
	return PackedVector3Array([a - s, b - s, b + s, a - s, b + s, a + s])


static func _six(col: Color) -> PackedColorArray:
	return PackedColorArray([col, col, col, col, col, col])


## The height line (walls yellow) and the selected piece and the problems
## (kept until they change). The line is kept per spline segment: while a
## point is dragged only the segments its move reaches are drawn anew.
func _draw_line() -> void:
	if _static_dirty:
		_static_dirty = false
		_draw_static()
	var v := PackedVector3Array()
	var c := PackedColorArray()
	if heights_on():
		_line_segments(v, c)
	else:
		_seg_cache = []      # no height line on an open track
	v.append_array(_static_v)
	c.append_array(_static_c)
	_line_mesh.clear_surfaces()
	if v.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_COLOR] = c
	_line_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## The height line's corners and colours (kept per spline segment).
func _line_segments(v: PackedVector3Array, c: PackedColorArray) -> void:
	var pts := model.points()
	var nseg := pts.size() - 1
	var first := 0
	var last := nseg - 1
	if _drag >= 0 and _seg_cache.size() == nseg:
		# point i changes the tangents at i-1 .. i+1: segments i-2 .. i+1
		var lo := _drag
		var hi := _drag
		if marked.size() > 1 and marked.has(_drag):
			lo = marked.min()
			hi = marked.max()
		first = maxi(0, lo - 2)
		last = mini(nseg - 1, hi + 1)
	else:
		_seg_cache.resize(nseg)
	for k in range(first, last + 1):
		_seg_cache[k] = _segment_line(pts, k)
	for s in _seg_cache:
		v.append_array(s[0])
		c.append_array(s[1])


## The line along spline segment k (a wall: the yellow vertical one), as
## [corners, colours].
func _segment_line(pts: Array, k: int) -> Array:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var lift := Vector3.UP * LINE_LIFT
	var x0 := float(pts[k][0])
	var x1 := float(pts[k + 1][0])
	if HeightSpline.is_wall(pts, k):
		var n := ribbon.tangent_at(x0).orthogonal()
		v.append_array(_band(ribbon.point_at(x0, float(pts[k][1])) + lift, ribbon.point_at(x0, float(pts[k + 1][1])) + lift, n, LINE_WIDTH))
		c.append_array(_six(WALL_LINE))
		return [v, c]
	var herm := HeightSpline.segment_hermite(pts, k)
	# long segments in longer steps (at most LINE_STEPS of them): smooth
	# enough, and quick to draw anew while dragging
	var step := clampf((x1 - x0) / LINE_STEPS, LINE_STEP, LINE_STEP_MAX)
	var x := x0
	var prev := ribbon.point_at(x0, HeightSpline.hermite_at(herm, x0)) + lift
	while x < x1 - 1e-4:
		# on a grid along the lap (rounding must not keep x where it is)
		var nx := (floorf(x / step + 1e-6) + 1.0) * step
		x = minf(nx if nx > x + 1e-3 else x + step, x1)
		var h := HeightSpline.hermite_at(herm, x)
		var cur := ribbon.point_at(x, h) + lift
		v.append_array(_band(prev, cur, ribbon.tangent_at(x).orthogonal(), LINE_WIDTH))
		c.append_array(_six(line_color(h)))
		prev = cur
	# arrows in the driving direction, on a grid along the lap (they stay
	# where they are while a point is dragged)
	var xa := ceilf(x0 / ARROW_SPACING) * ARROW_SPACING
	while xa < x1:
		if xa - x0 > ARROW_LENGTH and x1 - xa > ARROW_LENGTH:
			_arrow(v, c, herm, xa)
		xa += ARROW_SPACING
	return [v, c]


## An arrow on the line at profile x, pointing along the lap (and up or
## down the slope there), darker than the line.
func _arrow(v: PackedVector3Array, c: PackedColorArray, herm: Array, x: float) -> void:
	var lift := Vector3.UP * (LINE_LIFT + 0.08)
	var h := HeightSpline.hermite_at(herm, x)
	var p := ribbon.point_at(x, h) + lift
	var d := (ribbon.point_at(x + 0.5, HeightSpline.hermite_at(herm, x + 0.5)) \
		- ribbon.point_at(x - 0.5, HeightSpline.hermite_at(herm, x - 0.5))).normalized()
	var n := ribbon.tangent_at(x).orthogonal()
	var s := Vector3(n.x, 0.0, n.y) * ARROW_WIDTH * 0.5
	var tip := p + d * ARROW_LENGTH * 0.6
	var back := p - d * ARROW_LENGTH * 0.4
	var notch := p - d * ARROW_LENGTH * 0.1     # an arrowhead with a notch
	var col := line_color(h).darkened(0.8)
	v.append_array(PackedVector3Array([back - s, tip, notch, notch, tip, back + s]))
	c.append_array(_six(col))


## The selected and the marked pieces on the shown road (red strips along
## both road edges, the line stays visible between them), the start line and rings around the
## problems; through _content's transform (the road may be built in an older
## frame).
func _draw_static() -> void:
	var kit := MeshKit.new()
	if path != null:
		var on := {}
		if piece >= 0 and piece < path.pieces.size():
			on[piece] = true
		if pieces_marked.x >= 0:
			for k in range(pieces_marked.x, pieces_marked.y + 1):
				var ri := road_index(k)
				if ri >= 0 and ri < path.pieces.size():
					on[ri] = true
		for k in on:
			_piece_strips(kit, k)
		if model.closed:
			_start_line(kit)
	for o in problems:
		var at: Vector3 = o["at"]
		var ring := PackedVector3Array()
		for k in 24:
			var a := TAU * k / 24.0
			ring.append(at + Vector3(cos(a), 0.0, sin(a)) * TrackPath.ROAD_WIDTH * 1.2 + Vector3.UP * 1.0)
		kit.tube(ring, 0.5, 4, PROBLEM_CROSSING if o["kind"] == "crossing" else PROBLEM_STEEP, true)
	_static_v = kit.verts
	if _content and _content.transform != Transform3D.IDENTITY:
		_static_v = _content.transform * _static_v
	_static_c = kit.colors


## Red strips along both edges of piece k of the shown road.
func _piece_strips(kit: MeshKit, k: int) -> void:
	var pc: Dictionary = path.pieces[k]
	for i in range(int(pc["i0"]), int(pc["i1"])):
		if path.step[i] == 1:
			continue     # across a wall (pit, jump): the strips break off there
		var j := mini(i + 1, path.n - 1)
		var lift_i := path.up[i] * 0.12
		var lift_j := path.up[j] * 0.12
		for side: float in [-1.0, 1.0]:
			var a_i := path.center[i] + path.right[i] * side * path.half_width[i] + lift_i
			var a_j := path.center[j] + path.right[j] * side * path.half_width[j] + lift_j
			var b_i := a_i - path.right[i] * side * 1.6
			var b_j := a_j - path.right[j] * side * 1.6
			kit.quad(a_i, a_j, b_j, b_i, PIECE_ON)


## The start line: a band across the road at the start (dragged along the
## straights with the left button).
func _start_line(kit: MeshKit) -> void:
	var c := path.center[0] + path.up[0] * 0.12
	var side := path.right[0] * path.half_width[0]
	var along := path.forward[0] * START_MARK * 0.5
	kit.quad(c - side - along, c - side + along, c + side + along, c + side - along, PIECE_ON)


## The points: squares (corners: diamonds) of a constant size on the screen.
func _draw_points() -> void:
	_point_mesh.clear_surfaces()
	if not heights_on():
		return
	var kit := MeshKit.new()
	var pts := model.points()
	for i in pts.size():
		var p := point_pos(i)
		var s := POINT_PX * view.pixel_metres(p)
		var col := Color.WHITE
		if (HeightSpline.is_wall(pts, i - 1) and float(pts[i][1]) < float(pts[i - 1][1])) \
				or (HeightSpline.is_wall(pts, i) and float(pts[i][1]) < float(pts[i + 1][1])):
			col = WALL_LINE      # the lower point of a wall
		if i == point or i == _drag or marked.has(i):
			col = POINT_ON       # blue: selected only
		if i == _hover:
			s *= 1.4             # under the mouse: a bit bigger
		if pts[i][2]:
			_diamond(kit, p, s * 0.75, col)
		else:
			kit.box(p, Vector3.ONE * s, col)
	for k in model.waves.size():
		var wp := wave_pos(k)
		var ws := POINT_PX * view.pixel_metres(wp)
		_diamond(kit, wp, ws * 0.9, POINT_ON if k == wave else WAVE_MARK)
	for mk in model.hold_marks():
		var hp := hold_pos(mk)
		var hs := POINT_PX * view.pixel_metres(hp)
		var on: bool = not hold.is_empty() and hold[0] == mk[0] and hold[1] == mk[1]
		_diamond(kit, hp, hs * 0.9, POINT_ON if on else HOLD_MARK)
	for k in _loops():
		var lp := loop_pos(k)
		_diamond(kit, lp, POINT_PX * view.pixel_metres(lp) * 1.3, POINT_ON if k == loop else LOOP_MARK)
	kit.build(_point_mesh)


static func _diamond(kit: MeshKit, c: Vector3, r: float, col: Color) -> void:
	var v := [c + Vector3(r, 0, 0), c + Vector3(0, 0, r), c + Vector3(-r, 0, 0), c + Vector3(0, 0, -r)]
	var top := c + Vector3(0, r, 0)
	var bottom := c - Vector3(0, r, 0)
	for k in 4:
		kit.tri(v[k], v[(k + 1) % 4], top, col)
		kit.tri(v[(k + 1) % 4], v[k], bottom, col)
