class_name PlanNav
extends Control
## Navigation window of the 3D height editor (top left): the plan coloured by
## height, the selected piece red, the problems, the start and the camera
## (where it stands and where it looks). An open track (no road built for
## it yet, or a gap): the model's pieces, flat (GapPreview.PLACED).
##   left click   select the piece there (lap index; the camera turns around it)
##   right mouse  push the plan, wheel: zoom

signal piece_clicked(k: int)

const BG := Color(0, 0, 0, 0.6)
const FRAME := Color(1, 1, 1, 0.35)
const CAMERA := Color("#4fd8ff")
const MIN_ZOOM := 0.02
const MAX_ZOOM := 8.0

var model: TrackEditorModel
var editor3d: HeightEditor3D
var zoom := 0.2                   # pixels per metre
var center := Vector2.ZERO        # plan point in the middle
var _panning := false
var _for := 0                     # what the cache below was made for (_source())
var _plan := PackedVector2Array() # plan point of every sample
var _order := PackedInt32Array()  # road samples (every second), low to high
## Open track: lap index of every sample of _plan, and the line pieces
## between them (pairs of indices into _plan).
var _piece := PackedInt32Array()
var _lines := PackedInt32Array()
## What moves with the camera, drawn every frame over the plan; the plan
## itself only when something in it changed (_shown: what it was drawn for).
var _overlay := Control.new()
var _shown: Array = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)


## Shows the whole track.
func fit() -> void:
	_cache()
	if _plan.is_empty():
		center = model.start      # nothing placed yet
		return
	var r := Rect2(_plan[0], Vector2.ZERO)
	for p in _plan:
		r = r.expand(p)
	center = r.get_center()
	zoom = clampf(minf(size.x / maxf(r.size.x + 40.0, 1.0), size.y / maxf(r.size.y + 40.0, 1.0)), MIN_ZOOM, MAX_ZOOM)


## Drawn from the built road: the lap is closed and built.
func _from_path() -> bool:
	return model.closed and editor3d.path != null


func _source() -> int:
	if _from_path():
		return ["path", editor3d.path.get_instance_id()].hash()
	return [model.pieces, model.tail, model.start, model.start_dir, model.tail_pos, model.tail_dir].hash()


func _cache() -> void:
	var src := _source()
	if src == _for:
		return
	_for = src
	if not _from_path():
		_cache_open()
		return
	var path := editor3d.path
	_plan.resize(path.n)
	for i in path.n:
		_plan[i] = model.path_to_plan(path.center[i])
	var by_height := PackedVector2Array()     # (height, sample)
	for i in range(0, path.n, 2):
		if path.road[i] == 1:
			by_height.append(Vector2(path.center[i].y, i))
	by_height.sort()
	_order.resize(by_height.size())
	for k in by_height.size():
		_order[k] = int(by_height[k].y)


## The model's head and tail pieces sampled in the plan.
func _cache_open() -> void:
	_plan.clear()
	_piece.clear()
	_lines.clear()
	_order.clear()
	var chains := [[model.start, model.start_dir, model.pieces, 0]]
	if model.has_gap():
		chains.append([model.tail_pos, model.tail_dir, model.tail, model.pieces.size()])
	for chain in chains:
		var pos: Vector2 = chain[0]
		var dir: Vector2 = chain[1]
		var list: Array = chain[2]
		for j in list.size():
			var first := _plan.size()
			for q in TrackEditorModel.sample(pos, dir, list[j]):
				_plan.append(q)
				_piece.append(int(chain[3]) + j)
			for i in range(first, _plan.size() - 1):
				_lines.append_array([i, i + 1])
			var e := TrackEditorModel.advance(pos, dir, list[j])
			pos = e[0]
			dir = e[1]


func to_screen(w: Vector2) -> Vector2:
	return (w - center) * zoom + size * 0.5


func to_world(s: Vector2) -> Vector2:
	return (s - size * 0.5) / zoom + center


## Nearest piece to a plan point (-1 if none within 20 m).
func piece_at(w: Vector2) -> int:
	_cache()
	var best := -1
	var best_d := 400.0
	for i in _plan.size():
		var d := _plan[i].distance_squared_to(w)
		if d < best_d:
			best_d = d
			best = i
	if best < 0:
		return -1
	return editor3d.path.piece_of[best] if _from_path() else _piece[best]


func _process(_dt: float) -> void:
	if not is_visible_in_tree() or editor3d == null:
		return
	_overlay.queue_redraw()     # the camera moves
	var now := [_source(), editor3d.problems, editor3d.piece, editor3d.pieces_marked, zoom, center, size]
	if now != _shown:
		_shown = now
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouse:
		accept_event()
	if event is InputEventMouseMotion:
		if _panning:
			center -= (event as InputEventMouseMotion).relative / zoom
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var k := piece_at(to_world(mb.position))
				if k >= 0:
					piece_clicked.emit(k)
		MOUSE_BUTTON_RIGHT:
			_panning = mb.pressed
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				var before := to_world(mb.position)
				zoom = clampf(zoom * (1.15 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15), MIN_ZOOM, MAX_ZOOM)
				center += before - to_world(mb.position)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	if editor3d == null:
		return
	_cache()
	if not _from_path():
		_draw_open()
		return
	var path := editor3d.path
	# drawn from low to high: at crossings the upper road covers the lower one
	var width := maxf(2.0, TrackPath.ROAD_WIDTH * zoom)
	var lines := PackedVector2Array()
	var cols := PackedColorArray()
	for i in _order:
		var j := i + 2 if i + 2 < path.n else 0
		lines.append(to_screen(_plan[i]))
		lines.append(to_screen(_plan[j]))
		cols.append(HeightEditor3D.PIECE_ON if path.piece_of[i] == editor3d.piece else HeightEditor3D.line_color(path.center[i].y))
	if not cols.is_empty():
		draw_multiline_colors(lines, cols, width)
	for o in editor3d.problems:
		draw_arc(to_screen(o["pos"]), maxf(6.0, TrackPath.ROAD_WIDTH * zoom), 0.0, TAU, 20,
			HeightEditor3D.PROBLEM_CROSSING if o["kind"] == "crossing" else HeightEditor3D.PROBLEM_STEEP, 2.0)


## An open track: its pieces in one colour, the selected and the marked ones
## red, the crossings of the layout circled red.
func _draw_open() -> void:
	var width := maxf(2.0, TrackPath.ROAD_WIDTH * zoom)
	var lines := PackedVector2Array()
	var cols := PackedColorArray()
	for k in range(0, _lines.size(), 2):
		var a := _lines[k]
		lines.append(to_screen(_plan[a]))
		lines.append(to_screen(_plan[_lines[k + 1]]))
		cols.append(open_color(_piece[a]))
	if not cols.is_empty():
		draw_multiline_colors(lines, cols, width)
	for c in model.crossings():
		draw_arc(to_screen(c), maxf(6.0, TrackPath.ROAD_WIDTH * zoom), 0.0, TAU, 20, HeightEditor3D.PROBLEM_CROSSING, 2.0)


## Colour of the piece of lap index k on an open track: red if marked or the
## selected one (editor3d.piece: an index into the shown road).
func open_color(k: int) -> Color:
	var m := editor3d.pieces_marked
	if (m.x >= 0 and k >= m.x and k <= m.y) or (editor3d.piece >= 0 and editor3d.road_index(k) == editor3d.piece):
		return HeightEditor3D.PIECE_ON
	return GapPreview.PLACED


func _draw_overlay() -> void:
	if editor3d == null:
		return
	# the selected point
	if editor3d.point >= 0 and editor3d.heights_on():
		var pp := editor3d.point_pos(editor3d.point)
		_overlay.draw_circle(to_screen(model.path_to_plan(pp)), 4.0, CAMERA)
	# start
	var s := to_screen(model.start)
	var n := model.start_dir.rotated(PI * 0.5) * maxf(6.0, TrackPath.HALF_WIDTH * zoom)
	_overlay.draw_line(s - n, s + n, Color.WHITE, 2.0)
	# the camera: where it stands and where it looks
	var e := editor3d.eye()
	var ce := to_screen(model.path_to_plan(e))
	var look := to_screen(model.path_to_plan(editor3d.look_at_point())) - ce
	if look.length() > 1.0:
		var d := look.normalized()
		var side := d.orthogonal() * 7.0
		_overlay.draw_colored_polygon(PackedVector2Array([ce + d * 12.0, ce + side, ce - side]), CAMERA)
		_overlay.draw_line(ce, ce + look, Color(CAMERA, 0.4), 1.0)
	else:
		_overlay.draw_circle(ce, 5.0, CAMERA)
	_overlay.draw_rect(Rect2(Vector2.ZERO, size), FRAME, false, 1.0)
