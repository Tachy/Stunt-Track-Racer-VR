extends Node3D
## Scripted checks of the 3D track editor in a real window (autoloads, the
## desktop camera, rendering). One case per function, each printing
## "OK <case>" or "FAIL <case> ...". Run:
##   timeout 120 "$GODOT" --rendering-driver vulkan --xr-mode off --path . \
##     res://tests/editor_scene_check.tscn -- --no-xr [--case=<name>]
## Without --case every case runs.

const CASES := ["new_track", "gap_cut", "loaded_gap", "frame_with_road", "edit_flow", "new_track_build", "move_flow", "official_roundtrip", "drag_history", "open_lap_marks", "click_focus", "piece_marks", "palette", "open_road", "grid_stays"]

var _fails: Array = []


func _ready() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--case="):
			only = a.substr(7)
	await get_tree().process_frame
	for c in CASES:
		if only != "" and c != only:
			continue
		_fails = []
		match c:
			"new_track":
				await case_new_track()
			"gap_cut":
				await case_gap_cut()
			"loaded_gap":
				await case_loaded_gap()
			"frame_with_road":
				await case_frame_with_road()
			"edit_flow":
				await case_edit_flow()
			"new_track_build":
				await case_new_track_build()
			"move_flow":
				await case_move_flow()
			"official_roundtrip":
				await case_official_roundtrip()
			"drag_history":
				await case_drag_history()
			"open_lap_marks":
				await case_open_lap_marks()
			"click_focus":
				await case_click_focus()
			"piece_marks":
				await case_piece_marks()
			"palette":
				await case_palette()
			"open_road":
				await case_open_road()
			"grid_stays":
				await case_grid_stays()
		if _fails.is_empty():
			print("OK ", c)
		else:
			print("FAIL ", c, ": ", "; ".join(_fails))
	get_tree().quit()


func check(cond: bool, what: String) -> void:
	if not cond:
		_fails.append(what)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## A HeightEditor3D on the desktop camera, in the tree.
func _editor(m: TrackEditorModel) -> HeightEditor3D:
	var h := HeightEditor3D.new()
	h.setup(m, EditorView.new(XrManager.desktop_camera), "check")
	add_child(h)
	await _frames(3)
	return h


## Waits until the editor's worker-thread build is done (at most ~5 s).
func _settle(h: HeightEditor3D) -> void:
	for i in 300:
		await get_tree().process_frame
		if h._job < 0 and not h._full_pending and h._open_job < 0 and h._open_want == h._open_key:
			return
	check(false, "the editor's builds did not settle in 300 frames")


## Waits until the camera has travelled to its target (at most ~5 s).
func _camera_still(h: HeightEditor3D) -> void:
	for i in 300:
		await get_tree().process_frame
		if h._c == h._target_c and h._d == h._target_d:
			return


func _move_mouse(h: HeightEditor3D, pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	h.handle(mm)


func _click(h: HeightEditor3D, pos: Vector2) -> void:
	_move_mouse(h, pos)
	for down in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.position = pos
		mb.pressed = down
		h.handle(mb)


static func _triangles(n: Node) -> int:
	var count := 0
	for ch in n.get_children():
		if ch is MeshInstance3D and ch.mesh != null:
			for s in ch.mesh.get_surface_count():
				var arr: Array = ch.mesh.surface_get_arrays(s)
				var idx: Variant = arr[Mesh.ARRAY_INDEX]
				count += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		count += _triangles(ch)
	return count


## The whole editor (TrackEditor with its 3D view) on model m (null: a new
## track); input goes through the viewport (push_input).
func _track_editor(m: TrackEditorModel) -> TrackEditor:
	var te := TrackEditor.new()
	if m != null:
		te.model = m
	add_child(te)
	await _frames(3)
	return te


func _push(ev: InputEvent) -> void:
	get_viewport().push_input(ev)


func _push_move(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	_push(mm)


func _push_click(pos: Vector2, button := MOUSE_BUTTON_LEFT, shift := false) -> void:
	_push_move(pos)
	for down in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = button
		mb.position = pos
		mb.global_position = pos
		mb.pressed = down
		mb.shift_pressed = shift
		_push(mb)


## Longer than the editor waits for a double click after a click.
func _wait_double() -> void:
	await get_tree().create_timer(HeightEditor3D.DOUBLE_CLICK_WAIT + 0.2).timeout


## A double click: press, release, press (double_click), release.
func _push_double(pos: Vector2) -> void:
	_push_move(pos)
	for second in [false, true]:
		for down in [true, false]:
			var mb := InputEventMouseButton.new()
			mb.button_index = MOUSE_BUTTON_LEFT
			mb.position = pos
			mb.global_position = pos
			mb.pressed = down
			mb.double_click = second and down
			_push(mb)


func _push_button(pos: Vector2, down: bool) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.position = pos
	mb.global_position = pos
	mb.pressed = down
	_push(mb)


func _push_key(key: Key, shift := false, ctrl := false) -> void:
	for down in [true, false]:
		var k := InputEventKey.new()
		k.keycode = key
		k.pressed = down
		k.shift_pressed = shift
		k.ctrl_pressed = ctrl
		_push(k)


## Screen position on piece i of the shown road (null: none): along it where
## the screen shows that piece and no height point is under the mouse.
func _road_screen(te: TrackEditor, i: int) -> Variant:
	var h := te.height_editor()
	var pc: Dictionary = h.path.pieces[i]
	for f in [0.5, 0.35, 0.65, 0.2, 0.8]:
		var c := h.path.center[int(lerpf(float(pc["i0"]), float(pc["i1"]), f))]
		var pos: Variant = h.view.to_screen(h._to_view(c))
		if _on_screen(te, pos) and h._point_at(pos) < 0:
			var hit: Variant = h._road_hit(pos)
			if hit != null and h.path.piece_of[hit[1]] == i:
				return pos
	return null


## Screen position of plan point w on the placing plane (null: off).
func _plan_screen(h: HeightEditor3D, w: Vector2) -> Variant:
	var q := h.model.plan_to_path(w)
	return h.view.to_screen(Vector3(q.x, h.place_y(), q.y))


func _on_screen(te: TrackEditor, pos: Variant) -> bool:
	return pos != null and get_viewport().get_visible_rect().has_point(pos) and not te.ui_at(pos)


func _example() -> TrackEditorModel:
	return TrackEditorModel.from_dict(TrackLibrary.load_example("loop_and_jump"))


# --- cases ------------------------------------------------------------------------------

## A new, empty track: no road, the camera looks straight down, the placing
## plane under the screen centre is the plan point the camera looks at.
func case_new_track() -> void:
	var m := TrackEditorModel.new()
	var h: HeightEditor3D = await _editor(m)
	check(h.path == null, "no road built")
	check(h._pitch == HeightEditor3D.PITCH_TOP, "top view (pitch %.4f)" % h._pitch)
	var centre := get_viewport().get_visible_rect().size * 0.5
	_move_mouse(h, centre)
	var at: Variant = h.mouse_plan()
	var look := m.path_to_plan(h.look_at_point())
	check(at != null, "the mouse ray meets the placing plane")
	if at != null:
		check((at as Vector2).distance_to(look) < 1.0, "under the centre: %s, looked at: %s" % [at, look])
	# a click there: placed_click with that plan point
	var clicked := []
	h.placed_click.connect(func(w: Vector2): clicked.append(w))
	_click(h, centre)
	check(clicked.size() == 1 and at != null and (clicked[0] as Vector2).distance_to(at) < 0.01, "placed_click %s" % [clicked])
	# the first piece turns the frame (start direction): the picture stays
	var side := centre + Vector2(250, 120)
	_move_mouse(h, side)
	var before: Variant = h.mouse_plan()
	m.set_start(Vector2.ZERO)
	m.place_first(Vector2(220, -30))     # along +x: the frame turns by 90 deg
	check(m.frame_key().z != 0.0, "the frame turned")
	await _frames(1)
	_move_mouse(h, side)
	var after: Variant = h.mouse_plan()
	check(before != null and after != null and (before as Vector2).distance_to(after) < 1.0,
		"same plan point off the centre after the frame turned (%s / %s)" % [before, after])
	h.queue_free()
	await _frames(2)


## A closed lap, one piece deleted: the built road stays (path set), the
## deleted piece is cut out of it, height points can no longer be taken.
func case_gap_cut() -> void:
	var m := _example()
	var h: HeightEditor3D = await _editor(m)
	await _settle(h)
	var before := _triangles(h._content)
	var sp: Variant = h.view.to_screen(h.point_pos(0))
	check(sp != null, "start point on the screen")
	if sp == null:
		h.queue_free()
		return
	_click(h, sp)
	check(h.point == 0, "closed lap: a click takes the point (%d)" % h.point)
	h.select_point(-1)
	check(m.delete(3, 3), "piece 3 deleted")
	h.changed()
	await _settle(h)
	check(h.path != null, "the built road stays")
	var after := _triangles(h._content)
	check(after < before, "fewer triangles (%d -> %d)" % [before, after])
	_click(h, sp)
	check(h.point == -1, "gap open: the click takes no point (%d)" % h.point)
	h.queue_free()
	await _frames(2)


## The ground grid shows with a built road too, stays when the lap is opened
## and reaches open parts far from the road.
func case_grid_stays() -> void:
	var m := _example()
	var h: HeightEditor3D = await _editor(m)
	await _settle(h)
	check(h.path != null and _grid_shown(h), "closed lap: the grid shows")
	check(m.delete(3, 3), "piece 3 deleted")
	h.changed()
	await _settle(h)
	check(_grid_shown(h), "gap open: the grid shows")
	m.place([TrackEditorModel.straight(4000.0)])
	h.changed()
	await _frames(3)
	check(_grid_shown(h), "an open part far away: the grid shows")
	var e: Vector2 = m.end_pose()[0]
	var grid := h.get_node_or_null("Grid") as MeshInstance3D
	if grid:
		var at := grid.transform.affine_inverse() * Vector3(m.plan_to_path(e).x, 0.05, m.plan_to_path(e).y)
		check(grid.mesh.get_aabb().grow(0.1).has_point(at), "the grid reaches the far end")
	h.queue_free()
	await _frames(2)


func _grid_shown(h: HeightEditor3D) -> bool:
	var grids := h.find_children("Grid", "MeshInstance3D", true, false)
	return grids.size() == 1 and (grids[0] as MeshInstance3D).is_visible_in_tree()


## A track saved with a gap and loaded again: nothing closed built, the head
## and the tail are shown as open road (the anchor bar flat).
func case_loaded_gap() -> void:
	var src := _example()
	src.delete(3, 4)
	var m := TrackEditorModel.from_dict(src.to_dict("check"))
	check(m.has_gap(), "loaded with a gap")
	var h: HeightEditor3D = await _editor(m)
	await _settle(h)
	check(h.path == null, "no road built")
	var head: Array = GapPreview.ribbon(m, m.start, m.start_dir, m.pieces, m.base, GapPreview.PLACED)
	var tail: Array = GapPreview.ribbon(m, m.tail_pos, m.tail_dir, m.tail, m.base, GapPreview.PLACED)
	check((head[0] as PackedVector3Array).size() > 0 and (tail[0] as PackedVector3Array).size() > 0, "head and tail have ribbons")
	var gp: GapPreview = null
	for ch in h.get_children():
		if ch is GapPreview:
			gp = ch
	check(gp != null and gp.visible and gp.mesh != null, "preview shown")
	if gp != null and gp.mesh != null:
		var n := (gp.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		# head and tail are shown as road (built): the anchor bar and the crossing rings stay flat
		var want := 6
		for c in m.crossings():      # (and a ring at each crossing of the layout)
			want += (GapPreview.ring(m, c, m.base, GapPreview.NO_FIT)[0] as PackedVector3Array).size()
		check(n == want, "anchor and crossing rings drawn (%d / %d corners, %d crossings)" % [n, want, m.crossings().size()])
	check(h._open_roads.size() == 2, "head and tail shown as open road (%d)" % h._open_roads.size())
	_check_open_road(h, m.start, m.start_dir, "loaded gap head", false)
	_check_open_road(h, m.tail_pos, m.tail_dir, "loaded gap tail", false)
	await _frames(30)
	XrManager.save_screenshot("user://screenshots/editor_loaded_gap.png")
	h.queue_free()
	await _frames(2)


## A closed lap is shown; the frame changes (the lap is reversed) while the
## old road is still shown: the camera target moves along with the road
## (the picture does not jump), it is not taken from the old-frame bounds.
func case_frame_with_road() -> void:
	var m := _example()
	var h: HeightEditor3D = await _editor(m)
	await _settle(h)
	check(h.path != null, "road shown")
	var old_key := m.frame_key()
	var old_centre: Vector3 = h._content.transform * h.path.bounds().get_center()
	check(m.reverse(), "lap reversed")
	check(m.frame_key() != old_key, "the frame changed")
	h.changed()       # the old road is still shown (the rebuild runs on the worker)
	var want: Vector3 = RoadMap.reframe(old_key, m.frame_key()) * old_centre
	check(h._target_c.distance_to(want) < 0.01, "target moved with the road (%s / %s)" % [h._target_c, want])
	h.queue_free()
	await _frames(2)


## The whole editor on a closed lap: a click marks a piece, a right click
## deletes it (a gap), Shift+click + Del widen the gap on the tail side, E
## steps the suggested curve, a click near the anchor closes the gap, undo
## brings the whole lap back; Tab does nothing.
func case_edit_flow() -> void:
	var m := _example()
	var whole: Array = m.to_dict("check")["pieces"]
	var te: TrackEditor = await _track_editor(m)
	var h := te.height_editor()
	await _settle(h)
	# the camera onto piece 3
	h.select_piece(3, true)
	await _camera_still(h)
	# a click on piece 3: it is marked with its run-out
	var p3: Variant = _road_screen(te, 3)
	check(_on_screen(te, p3), "piece 3 on the screen (%s)" % [p3])
	if not _on_screen(te, p3):
		te.queue_free()
		return
	_push_click(p3)
	check(h.pieces_marked == m.group_range(3), "piece 3 marked (%s / %s)" % [h.pieces_marked, m.group_range(3)])
	# a right click on it: deleted, a gap
	_push_click(p3, MOUSE_BUTTON_RIGHT)
	check(m.has_gap(), "right click: a gap")
	await _settle(h)
	# Shift+click on the first piece after the gap (on the shown road) + Del: the tail is shorter
	var tail_n := m.tail.size()
	var first_tail: int = (h.built_for["pieces"] as Array).size() - tail_n
	var pt: Variant = _road_screen(te, first_tail)
	check(_on_screen(te, pt), "first tail piece on the screen (%s)" % [pt])
	if _on_screen(te, pt):
		_push_click(pt, MOUSE_BUTTON_LEFT, true)
		var want := m.group_range(m.pieces.size())
		check(h.pieces_marked == want, "tail piece marked (%s / %s)" % [h.pieces_marked, want])
		_push_key(KEY_DELETE)
		check(m.tail.size() == tail_n - (want.y - want.x + 1), "Del widened the gap (tail %d -> %d)" % [tail_n, m.tail.size()])
		await _settle(h)
	# E twice: the suggested curve two angles up
	var e := m.end_pose()
	var ahead: Vector2 = (e[0] as Vector2) + (e[1] as Vector2) * 40.0 + (e[1] as Vector2).rotated(PI * 0.5) * 12.0
	var pa: Variant = _plan_screen(h, ahead)
	check(_on_screen(te, pa), "suggestion spot on the screen (%s)" % [pa])
	_push_move(pa if pa != null else Vector2.ZERO)
	var before: Array = te._preview.duplicate(true)
	check(not before.is_empty() and TrackEditorModel.is_curve(before[-1]), "a curve suggested (%s)" % [before])
	if not before.is_empty() and TrackEditorModel.is_curve(before[-1]):
		var a0 := TrackEditorModel.ANGLES.find(int(before[-1]["a"]))
		_push_key(KEY_E)
		_push_key(KEY_E)
		var after: Array = te._preview
		var a1 := TrackEditorModel.ANGLES.find(int(after[-1]["a"])) if not after.is_empty() and TrackEditorModel.is_curve(after[-1]) else -1
		check(a0 <= TrackEditorModel.ANGLES.size() - 3 and a1 == a0 + 2, "E x2: angle %d -> %d" % [a0, a1])
	await _frames(30)
	XrManager.save_screenshot("user://screenshots/editor_edit_flow.png")
	# a click near the anchor (in the gap): the green closing suggestion closes it
	var near: Vector2 = m.tail_pos - m.tail_dir * 12.0
	var pn: Variant = _plan_screen(h, near)
	check(_on_screen(te, pn), "anchor on the screen (%s)" % [pn])
	if _on_screen(te, pn):
		_push_move(pn)
		check(te._preview_closes, "closing suggested near the anchor")
		_push_click(pn)
		check(m.closed, "the gap closed")
	# undo: the closing, the widening, the deleting - the whole lap again
	for i in 3:
		_push_key(KEY_Z, false, true)
	check(m.closed and m.to_dict("check")["pieces"] == whole, "Ctrl+Z x3: the whole lap again")
	# Tab: nothing (no stages any more)
	var state := m.to_dict("check")
	_push_key(KEY_TAB)
	check(m.to_dict("check") == state and te.height_editor() == h and get_viewport().gui_get_focus_owner() == te,
		"Tab does nothing (focus: %s)" % get_viewport().gui_get_focus_owner())
	te.queue_free()
	await _frames(2)


## The whole editor on a new track: three clicks give the start, the start
## straight and a curve; Esc takes the curve back.
func case_new_track_build() -> void:
	var te: TrackEditor = await _track_editor(null)
	var m := te.model
	var h := te.height_editor()
	var centre := get_viewport().get_visible_rect().size * 0.5
	_push_click(centre)
	check(m.has_start, "click 1: start point")
	await _frames(2)
	var ps: Variant = _plan_screen(h, m.start + Vector2(0, -80))
	check(_on_screen(te, ps), "start straight spot on the screen (%s)" % [ps])
	if _on_screen(te, ps):
		_push_click(ps)
	check(m.start_dir != Vector2.ZERO and m.pieces.size() == 1, "click 2: the start straight (%d pieces)" % m.pieces.size())
	await _frames(2)
	var e := m.end_pose()
	var at: Vector2 = (e[0] as Vector2) + (e[1] as Vector2) * 40.0 + (e[1] as Vector2).rotated(PI * 0.5) * 12.0
	var pc: Variant = _plan_screen(h, at)
	check(_on_screen(te, pc), "curve spot on the screen (%s)" % [pc])
	if _on_screen(te, pc):
		_push_click(pc)
	check(m.pieces.size() >= 2 and TrackEditorModel.is_curve(m.pieces[-1]), "click 3: a curve (%s)" % [m.pieces])
	_push_key(KEY_ESCAPE)
	check(m.pieces.size() == 1, "Esc: the curve is gone (%d pieces)" % m.pieces.size())
	# R6: built far beyond the first ground area, the ground and its grid follow
	var grid_before := h._grid_center
	m.place([TrackEditorModel.straight(1800.0)])
	h.changed()
	check(h._ground_covers() and h._grid_center != grid_before, "the ground follows (%s -> %s)" % [grid_before, h._grid_center])
	te.queue_free()
	await _frames(2)


## Screen position of world point v moved by plan vector d (same height).
func _moved_screen(h: HeightEditor3D, v: Vector3, d: Vector2) -> Variant:
	var q := h.model.plan_to_path(h.model.path_to_plan(v) + d)
	return h.view.to_screen(Vector3(q.x, v.y, q.y))


## The camera's eye in plan coordinates (the same spot whatever the frame).
func _eye_plan(h: HeightEditor3D) -> Vector2:
	return h.model.path_to_plan(h.eye())


## Whether the lap ends where it starts (TrackEditorModel._closes()).
func _lap_ends_at_start(m: TrackEditorModel) -> bool:
	var e: Array = m.poses()[m.pieces.size()]
	return (e[0] as Vector2).distance_to(m.start) < 0.01 and (e[1] as Vector2).distance_to(m.start_dir) < 0.01


## The whole editor on a closed lap: the marked pieces dragged 20 m (the
## moved lap previewed, the road kept until the release), undo; the start
## line dragged 10 m along the start straight (the frame changes, the camera
## does not jump); the Up key nudges the marked pieces away from the viewer.
## (The model fills gaps with straights and its curves: a lone straight
## cannot go sideways. So pieces 2 to 7 - marked by a click on piece 2 and a
## Shift+click on piece 7 - are dragged 20 m on along the start direction,
## and the nudged piece is one that fits a step away from the viewer.)
func case_move_flow() -> void:
	var m := _example()
	var old: Array = m.to_dict("check")["pieces"]
	var te: TrackEditor = await _track_editor(m)
	var h := te.height_editor()
	await _settle(h)
	h.select_piece(2, true)
	await _camera_still(h)
	var p2: Variant = _road_screen(te, 2)
	check(_on_screen(te, p2), "piece 2 on the screen (%s)" % [p2])
	if not _on_screen(te, p2):
		te.queue_free()
		return
	_push_click(p2)
	var r2 := m.group_range(2)
	check(h.pieces_marked == r2, "piece 2 marked (%s / %s)" % [h.pieces_marked, r2])
	# pressed on it and moved less than CLICK_SLOP: a click (it is taken off), no drag
	await _wait_double()
	_push_button(p2, true)
	_push_move(p2 + Vector2(2, 1))
	_push_button(p2 + Vector2(2, 1), false)
	check(h.pieces_marked.x < 0 and h._move == "" and m.to_dict("check")["pieces"] == old,
		"a click without moving takes the mark off (%s)" % [h.pieces_marked])
	await _wait_double()
	_push_click(p2)
	check(h.pieces_marked == r2, "marked again (%s)" % [h.pieces_marked])
	await _wait_double()
	h.select_piece(7, true)
	await _camera_still(h)
	var p7: Variant = _road_screen(te, 7)
	check(_on_screen(te, p7), "piece 7 on the screen (%s)" % [p7])
	if _on_screen(te, p7):
		_push_click(p7, MOUSE_BUTTON_LEFT, true)
	check(h.pieces_marked == Vector2i(2, 7), "pieces 2 to 7 marked (%s)" % [h.pieces_marked])
	# drag them 20 m (on the plane at the road height under the mouse)
	var grab: Variant = p7 if _on_screen(te, p7) else Vector2.ZERO
	var hit: Variant = h._road_hit(grab)
	var at: Vector3 = h._to_view(hit[0]) if hit != null else Vector3.ZERO
	var shift: Vector2 = (m.poses()[2][1] as Vector2) * 20.0
	var to: Variant = _moved_screen(h, at, shift)
	check(hit != null and _on_screen(te, to), "drag target on the screen (%s)" % [to])
	if hit != null and _on_screen(te, to):
		var road_before: Node = h._content
		_push_move(grab)
		_push_button(grab, true)
		_push_move(grab.lerp(to, 0.5))
		_push_move(to)
		check(m.to_dict("check")["pieces"] == old, "while dragging the model is unchanged")
		check(h._open.visible and h._open.mesh != null, "the moved lap is previewed")
		check(h._move_offset.distance_to(shift) < 1.01 and h._move_offset == h._move_offset.round(),
			"offset in whole metres (%s / %s)" % [h._move_offset, shift])
		check(not h._move_lap.is_empty(), "the gaps can be filled")
		await _frames(30)
		check(h._content == road_before, "the road stays until the release")
		XrManager.save_screenshot("user://screenshots/editor_move_flow.png")
		var eye := _eye_plan(h)
		_push_button(to, false)
		check(m.closed and m.to_dict("check")["pieces"] != old, "released: the pieces moved")
		check(_lap_ends_at_start(m), "the moved lap closes")
		check(_eye_plan(h).distance_to(eye) < 0.01, "the camera does not jump (%s / %s)" % [eye, _eye_plan(h)])
		check(h._full_pending or h._job >= 0, "a full rebuild follows")
		await _settle(h)
		# undo: the old pieces
		_push_key(KEY_Z, false, true)
		check(m.closed and m.to_dict("check")["pieces"] == old, "Ctrl+Z: the old pieces")
		await _settle(h)
	# the start line 10 m along the start straight
	h.mark_pieces(-1)
	h.select_piece(0, true)
	await _camera_still(h)
	var s0: Vector3 = h._to_view(h.path.center[0] + h.path.right[0] * h.path.half_width[0] * 0.9)     # beside the start point (it wins in the middle)
	var ps: Variant = h.view.to_screen(s0)
	var pe: Variant = _moved_screen(h, s0, m.start_dir * 10.0)
	check(_on_screen(te, ps) and _on_screen(te, pe), "start line on the screen (%s, %s)" % [ps, pe])
	if _on_screen(te, ps) and _on_screen(te, pe):
		var start := m.start
		var sdir := m.start_dir
		var key := m.frame_key()
		_push_move(ps)
		_push_button(ps, true)
		_push_move(ps.lerp(pe, 0.5))
		_push_move(pe)
		check(m.start == start, "while dragging the start stays")
		var eye := _eye_plan(h)
		_push_button(pe, false)
		check(m.start.distance_to(start + sdir * 10.0) < 0.01, "the start moved 10 m (%s -> %s)" % [start, m.start])
		check(m.frame_key() != key, "the frame changed")
		check(_eye_plan(h).distance_to(eye) < 0.01, "the camera does not jump (%s / %s)" % [eye, _eye_plan(h)])
		check(_lap_ends_at_start(m), "the lap still closes")
		await _settle(h)
	# Up with a marked piece: nudged away from the viewer
	var axis := h.plan_step(Vector2.UP)
	var view_dir := m.path_to_plan(h.look_at_point()) - _eye_plan(h)
	check(axis.dot(view_dir) > 0.0, "Up is the plan axis away from the viewer (%s, view %s)" % [axis, view_dir])
	# a piece that fits a step that way and can be clicked on the screen
	var nk := -1
	var q2: Variant = null
	for k in m.pieces.size():
		var g := m.group_range(k)
		var fits := false
		for n in range(1, TrackEditorModel.NUDGE_STEPS + 1):
			if not m.moved(g.x, g.y, axis * TrackEditorModel.GRID * n).is_empty():
				fits = true
				break
		if not fits:
			continue
		h.select_piece(k, true)
		await _camera_still(h)
		q2 = _road_screen(te, k)
		if _on_screen(te, q2):
			nk = k
			break
	check(nk >= 0, "a piece that fits a step that way, on the screen")
	if _on_screen(te, q2):
		_push_click(q2)
		var mk := h.pieces_marked
		check(mk == m.group_range(nk), "piece %d marked (%s)" % [nk, mk])
		var before: Array = m.to_dict("check")["pieces"]
		var pose0: Vector2 = m.poses()[mk.x][0]
		axis = h.plan_step(Vector2.UP)
		view_dir = m.path_to_plan(h.look_at_point()) - _eye_plan(h)
		_push_key(KEY_UP)
		check(m.to_dict("check")["pieces"] != before, "Up: nudged (pieces changed)")
		var mk2 := h.pieces_marked
		check(mk2.x >= 0, "still marked (%s)" % [mk2])
		if mk2.x >= 0:
			var step: Vector2 = (m.poses()[mk2.x][0] as Vector2) - pose0
			check(step.dot(view_dir) > 0.0 and step.normalized().distance_to(axis) < 0.001,
				"away from the viewer along a plan axis (step %s, view %s)" % [step, view_dir])
		check(_lap_ends_at_start(m), "the nudged lap closes")
	te.queue_free()
	await _frames(2)


## Every official track loads into the model and saves back (through a
## temporary file in user://) with the same editor data: format unchanged.
func case_official_roundtrip() -> void:
	var tmp := "user://official_roundtrip_tmp.json"
	for id in TrackLibrary.ORDER:
		var data := TrackLibrary.load_official(id)
		check(not data.is_empty(), "%s loads" % id)
		if data.is_empty():
			continue
		data.erase("def")
		if not data.has("waves"):     # older files: saving writes the (empty) list
			data["waves"] = []
		var m := TrackEditorModel.from_dict(data)
		var f := FileAccess.open(tmp, FileAccess.WRITE)
		f.store_string(JSON.stringify(m.to_dict(str(data.get("name", id))), "  ", false))
		f.close()
		var back = JSON.parse_string(FileAccess.get_file_as_string(tmp))
		check(back is Dictionary and back == data, "%s: saved data equals the file" % id)
		if back is Dictionary and back != data:
			for k in data:
				if not back.has(k) or back[k] != data[k]:
					_fails.append("%s differs in key %s" % [id, k])
			for k in back:
				if not data.has(k):
					_fails.append("%s gained key %s" % [id, k])
	if FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(tmp)


## The whole editor on a closed lap: a click on a height point without
## moving it adds no undo step and keeps what could be redone; Ctrl+Z in the
## middle of dragging a point takes the drag back and ends it (the mouse
## moves on without effect), Ctrl+Y brings it again.
func case_drag_history() -> void:
	var m := _example()
	var te: TrackEditor = await _track_editor(m)
	var h := te.height_editor()
	await _settle(h)
	var i := 1
	h.select_point(i, true)
	await _camera_still(h)
	h.select_point(-1)
	var sp: Variant = h.view.to_screen(h.point_pos(i))
	check(_on_screen(te, sp) and h._point_at(sp) == i, "point %d on the screen (%s)" % [i, sp])
	if not (_on_screen(te, sp) and h._point_at(sp) == i):
		te.queue_free()
		return
	# something to redo
	check(m.toggle_corner(i), "a kink set")
	_push_key(KEY_Z, false, true)
	var hist := m._history.size()
	check(m._redo_list.size() == 1, "Ctrl+Z: one redo")
	# a click on the point: selected, no undo step, the redo stays
	_push_click(sp)
	check(h.point == i, "the click selects the point (%d)" % h.point)
	check(m._history.size() == hist and m._redo_list.size() == 1, "no undo step, redo kept (%d / %d)" % [m._history.size(), m._redo_list.size()])
	_push_key(KEY_Y, false, true)
	check(m._redo_list.is_empty() and m._history.size() == hist + 1, "Ctrl+Y still redoes the kink")
	# a drag, Ctrl+Z in the middle
	var q0: Array = m.points()[i].duplicate()
	_push_move(sp)
	_push_button(sp, true)
	_push_move(sp + Vector2(0, -20))
	_push_move(sp + Vector2(0, -40))
	check(m.points()[i] != q0, "dragging moves the point (%s -> %s)" % [q0, m.points()[i]])
	var moved: Array = m.points()[i].duplicate()
	_push_key(KEY_Z, false, true)
	check(h._drag < 0 and not h.dragging(), "Ctrl+Z ends the drag")
	check(m.points()[i] == q0, "and takes it back (%s)" % [m.points()[i]])
	_push_move(sp + Vector2(0, -80))
	_push_button(sp + Vector2(0, -80), false)
	check(m.points()[i] == q0, "the mouse moving on changes nothing (%s)" % [m.points()[i]])
	_push_key(KEY_Y, false, true)
	check(m.points()[i] == moved, "Ctrl+Y: the drag again (%s / %s)" % [m.points()[i], moved])
	te.queue_free()
	await _frames(2)


## The whole editor on an open lap: the crossings of the layout are marked
## (rings in the 3D view, circles in the plan), the plan colours the marked
## pieces and the selected one, Del with nothing marked asks for a piece,
## the zoom stops where the placing plane is still reached and the VR
## pointer depth is the placing plane's beside the road.
func case_open_lap_marks() -> void:
	# a figure eight, open (crosses itself once)
	var m := TrackEditorModel.new()
	m.set_start(Vector2(0, 0))
	m.place_first(Vector2(0, -200))
	for p in [TrackEditorModel.curve("L", 90, 55), TrackEditorModel.curve("L", 90, 55), TrackEditorModel.curve("L", 90, 55),
			TrackEditorModel.straight(220)]:
		m.place(m.group_for(p))
	check(m.crossings().size() >= 1, "the layout crosses itself")
	var te: TrackEditor = await _track_editor(m)
	var h := te.height_editor()
	await _settle(h)
	te._update()
	var gp := h._open
	var rings := 0
	for c in m.crossings():
		rings += (GapPreview.ring(m, c, h.place_y(), GapPreview.NO_FIT)[0] as PackedVector3Array).size()
	var parts := 0
	for g in [m.pieces]:
		parts += (GapPreview.ribbon(m, m.start, m.start_dir, g, h.place_y(), GapPreview.PLACED)[0] as PackedVector3Array).size()
	var n := (gp.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() if gp.mesh != null else 0
	# (the placed pieces themselves are shown as open road, not as flat ribbons)
	check(rings > 0 and n == rings, "the crossing rings are drawn in 3D (%d corners, rings %d)" % [n, rings])
	check(h._open_roads.size() == 1 and parts > 0 and _triangles(h._open_roads[0]["node"]) > 0,
		"the placed pieces are shown as open road (%d)" % h._open_roads.size())
	h.mark_range(Vector2i(-1, -1))
	# Del with nothing marked: the lap is open - pieces only
	_push_key(KEY_DELETE)
	check(te._status.text == Lang.t("SELECT A PIECE FIRST"), "Del, nothing marked: '%s'" % te._status.text)
	# zoom out as far as it goes: the plane under the screen centre is reached
	for k in 60:
		h.zoom(1.15)
	h._retarget()
	await _camera_still(h)
	check(h._zoom_dist <= HeightEditor3D.OPEN_MAX_DIST, "zoom stops at %.0f m (%.0f)" % [HeightEditor3D.OPEN_MAX_DIST, h._zoom_dist])
	var centre := get_viewport().get_visible_rect().size * 0.5
	check(h.view.plane_hit(centre, h.place_y()) != null, "the placing plane is reached under the centre")
	# VR pointer depth beside the road: on the placing plane
	h.track_cursor = true
	var off := centre + Vector2(37, 23)
	_push_move(off)
	var hit: Variant = h.view.plane_hit(off, h.place_y())
	var from: Vector3 = h.view.ray(off)[0]
	check(hit != null and absf(h.cursor_depth - from.distance_to(hit)) < 0.5,
		"pointer depth on the placing plane (%.1f / %s)" % [h.cursor_depth, from.distance_to(hit) if hit != null else -1.0])
	h.track_cursor = false
	await _frames(5)
	XrManager.save_screenshot("user://screenshots/editor_open_lap_marks.png")
	te.queue_free()
	await _frames(2)


## A click on a piece or a point: once no double click can follow, the
## camera turns around it and zooms onto it (a piece: by its size, a long
## one farther away; a point: FOCUS_DIST), the wheel's distance is dropped;
## dragging a point leaves the camera; a double click on a point kinks it
## (as C), the next one takes the kink back, and the camera stays.
func case_click_focus() -> void:
	var m := _example()
	var te: TrackEditor = await _track_editor(m)
	var h := te.height_editor()
	await _settle(h)
	await _camera_still(h)
	# a piece, after zooming with the wheel
	h.zoom(1.5)
	var k := -1
	var sp: Variant = null
	for c in h.path.pieces.size():
		sp = _road_screen(te, c)
		if sp != null:
			k = c
			break
	check(sp != null, "a piece on the screen")
	if sp == null:
		te.queue_free()
		return
	var before: Variant = h.focus()
	_push_click(sp)
	check(h.focus() == before, "right after the click the camera waits (a double click may follow)")
	await _wait_double()
	var pc: Dictionary = h.path.pieces[k]
	var mid := h._to_view(h.path.center[(int(pc["i0"]) + int(pc["i1"])) / 2])
	check(h.focus() != null and (h.focus() as Vector3).distance_to(mid) < 0.01, "click on a piece: the camera turns around it (%s / %s)" % [h.focus(), mid])
	check(h._zoom_dist <= 0.0 and is_equal_approx(h._target_d, h._piece_dist(k)), "and zooms onto it (%f / %f)" % [h._target_d, h._piece_dist(k)])
	var long_k := -1
	var short_k := -1
	for i in h.path.pieces.size():
		var p: Dictionary = m.pieces[i]
		if p.get("t", "S") == "S" and (long_k < 0 or float(p.get("l", 0.0)) > float(m.pieces[long_k].get("l", 0.0))):
			long_k = i
		if TrackEditorModel.is_curve(p) and (short_k < 0 or TrackEditorModel.piece_length(p) < TrackEditorModel.piece_length(m.pieces[short_k])):
			short_k = i
	# every piece, the last one before the start line too (it ends where
	# the lap closes, past the last road point)
	var last := h.path.pieces.size() - 1
	check(int(h.path.pieces[last]["i1"]) >= h.path.center.size() - 1, "the last piece reaches the lap's end")
	for c in h.path.pieces.size():
		check(h._piece_dist(c) >= HeightEditor3D.PIECE_DIST_MIN, "piece %d seen from %f m" % [c, h._piece_dist(c)])
	check(long_k >= 0 and short_k >= 0 and TrackEditorModel.piece_length(m.pieces[long_k]) > TrackEditorModel.piece_length(m.pieces[short_k]) \
			and h._piece_dist(long_k) > h._piece_dist(short_k), "a long piece is seen from farther away than a short one")
	await _camera_still(h)
	# a point
	var i := 1
	var pp: Variant = h.view.to_screen(h._to_view(h.point_pos(i)))
	check(_on_screen(te, pp) and h._point_at(pp) == i, "point %d on the screen" % i)
	if not (_on_screen(te, pp) and h._point_at(pp) == i):
		te.queue_free()
		return
	_push_click(pp)
	await _wait_double()
	check(h.point == i and h.focus() != null and (h.focus() as Vector3).distance_to(h._to_view(h.point_pos(i))) < 0.01, "click on a point: the camera turns around it")
	check(is_equal_approx(h._target_d, HeightEditor3D.FOCUS_DIST), "at FOCUS_DIST (%f)" % h._target_d)
	await _camera_still(h)
	# dragging another point: the camera stays
	var j := 2
	var f0: Variant = h.focus()
	var jp: Variant = h.view.to_screen(h._to_view(h.point_pos(j)))
	check(_on_screen(te, jp) and h._point_at(jp) == j, "point %d on the screen" % j)
	if not (_on_screen(te, jp) and h._point_at(jp) == j):
		te.queue_free()
		return
	var q0: Array = m.points()[j].duplicate()
	_push_move(jp)
	_push_button(jp, true)
	_push_move(jp + Vector2(0, -30))
	_push_button(jp + Vector2(0, -30), false)
	check(m.points()[j] != q0, "the point was dragged")
	check(h.focus() == f0, "dragging a point leaves the camera (%s / %s)" % [h.focus(), f0])
	await _settle(h)
	# a double click: kink on, again: off
	jp = h.view.to_screen(h._to_view(h.point_pos(j)))
	var corner: bool = m.points()[j][2]
	var hist := m._history.size()
	_push_double(jp)
	check(bool(m.points()[j][2]) != corner, "double click: kink toggled (%s)" % [m.points()[j]])
	await _wait_double()
	check(h.focus() == f0, "a double click leaves the camera (%s / %s)" % [h.focus(), f0])
	check(m._history.size() == hist + 1, "one undo step (%d -> %d)" % [hist, m._history.size()])
	await _settle(h)
	jp = h.view.to_screen(h._to_view(h.point_pos(j)))
	_push_double(jp)
	check(bool(m.points()[j][2]) == corner, "double click again: back (%s)" % [m.points()[j]])
	te.queue_free()
	await _frames(2)


## A click on a piece marks it alone or takes it off, the marks stay one
## stretch: the piece next to them joins, their first or last leaves, one
## inside or farther away is marked alone; Shift+click still marks a
## stretch; beside the road: none.
func case_piece_marks() -> void:
	var m := _example()
	var te: TrackEditor = await _track_editor(m)
	var h := te.height_editor()
	await _settle(h)
	# the groups (a piece with its run-out) along the lap
	var groups: Array = []
	var k := 0
	while k < m.pieces.size():
		var r := m.group_range(k)
		groups.append(r)
		k = r.y + 1
	check(groups.size() >= 6, "enough groups (%d)" % groups.size())
	if groups.size() < 6:
		te.queue_free()
		return
	var g: Callable = func(a: int, b: int) -> Vector2i: return Vector2i(groups[a].x, groups[b].y)
	h.mark_pieces(groups[2].x)
	check(h.pieces_marked == g.call(2, 2), "a click marks the piece (%s)" % h.pieces_marked)
	h.mark_pieces(groups[3].x)
	check(h.pieces_marked == g.call(2, 3), "the next one joins (%s)" % h.pieces_marked)
	h.mark_pieces(groups[1].y)
	check(h.pieces_marked == g.call(1, 3), "the one before joins (%s)" % h.pieces_marked)
	h.mark_pieces(groups[3].x)
	check(h.pieces_marked == g.call(1, 2), "the last leaves (%s)" % h.pieces_marked)
	h.mark_pieces(groups[1].x)
	check(h.pieces_marked == g.call(2, 2), "the first leaves (%s)" % h.pieces_marked)
	h.mark_pieces(groups[2].x)
	check(h.pieces_marked.x < 0, "the only one leaves: none (%s)" % h.pieces_marked)
	h.mark_pieces(groups[1].x)
	h.mark_pieces(groups[2].x)
	h.mark_pieces(groups[3].x)
	h.mark_pieces(groups[2].x)
	check(h.pieces_marked == g.call(2, 2), "one inside: that one alone (%s)" % h.pieces_marked)
	h.mark_pieces(groups[5].x)
	check(h.pieces_marked == g.call(5, 5), "one farther away: that one alone (%s)" % h.pieces_marked)
	h.mark_pieces(groups[2].x, true)
	check(h.pieces_marked == g.call(2, 5), "Shift: a stretch (%s)" % h.pieces_marked)
	h.mark_pieces(-1)
	check(h.pieces_marked.x < 0, "beside the road: none")
	# through the mouse: a click on a piece, again: off
	var sp: Variant = null
	for c in h.path.pieces.size():
		sp = _road_screen(te, c)
		if sp != null:
			break
	check(sp != null, "a piece on the screen")
	if sp != null:
		_push_click(sp)
		check(h.pieces_marked.x >= 0, "a click marks it")
		await _wait_double()
		_push_click(sp)
		check(h.pieces_marked.x < 0, "a click again takes it off (%s)" % h.pieces_marked)
	te.queue_free()
	await _frames(2)


## Each miniature's origin projects onto the centre of its tile's miniature part (<= 5 px).
func _check_spots(h: HeightEditor3D, pal: PiecePalette, tag: String) -> void:
	for kind in PieceTiles.KINDS:
		var o: Vector3 = pal.mini_spot(kind).origin
		var sp: Vector2 = h.view.camera.unproject_position(o)
		var off := sp.distance_to(pal.mini_rect(kind).get_center())
		check(off <= 5.0, "%s spot projects on its tile%s (%.1f px off)" % [kind, tag, off])


## The miniatures as drawn (their interpolated transform) stay on their tiles
## while the camera moves: each frame turn and zoom a step (the camera still
## travelling), and after that frame is drawn check that every miniature's
## origin (less its pedestal lift) projects within 2 px of its tile's centre.
func _check_fixed_while_moving(h: HeightEditor3D, pal: PiecePalette) -> void:
	var cam: Camera3D = h.view.camera
	var worst := 0.0
	var worst_kind := ""
	for i in 24:
		h.turn(Vector2(12.0, 2.0 if i < 12 else -2.0))
		h.zoom(0.96 if i < 12 else 1.04)
		await RenderingServer.frame_post_draw
		for kind in pal.minis:
			var mini: PieceMini = pal.minis[kind]
			if not mini.visible:
				continue
			var o: Vector3 = mini.get_global_transform_interpolated() * Vector3(0, -float(pal._lift[kind]), 0)
			var off := cam.unproject_position(o).distance_to(pal.mini_rect(kind).get_center())
			if off > worst:
				worst = off
				worst_kind = kind
	check(worst <= 2.0, "moving camera: the drawn miniatures stay on their tiles (worst %s %.1f px off)" % [worst_kind, worst])
	print("  palette jitter check: worst %s %.2f px" % [worst_kind, worst])


## Centre of a tile's button (viewport pixels).
static func _button_spot(b: Control) -> Vector2:
	return b.get_global_rect().get_center()


## The palette bar in the whole editor: four tiles. Loop / corkscrew /
## drawbridge by click, their side buttons and sizes (the buttons place
## nothing), undo / redo, the track / curve tile places nothing, the hover
## turns a miniature, before the start straight and on a closed lap the tiles
## are dimmed and a click flashes a hint, with a gap open a tile places at the
## head end; each miniature stays on its tile, also while the camera moves.
func case_palette() -> void:
	var te: TrackEditor = await _track_editor(null)
	var m := te.model
	var h := te.height_editor()
	var pal: PiecePalette = te._palette
	await _frames(3)
	check(pal.minis.size() == 4, "four miniatures (%d)" % pal.minis.size())
	for kind in pal.minis:
		check(pal.minis[kind].get_parent() == h.view.camera, "%s: hangs on the camera" % kind)
	# a new track: start and start straight
	_push_click(get_viewport().get_visible_rect().size * 0.5)
	await _frames(2)
	# before the start straight: the start point is set, the tiles do not act
	check(m.has_start and m.start_dir == Vector2.ZERO and m.pieces.is_empty(), "start point only (%d pieces)" % m.pieces.size())
	te._update()
	check(pal.modulate.a < 1.0, "before the start straight: the palette is dimmed (%.2f)" % pal.modulate.a)
	await _frames(2)
	var no_start := m.pieces.duplicate(true)
	_push_click(pal.mini_rect("loop").get_center())
	await _frames(2)
	check(m.pieces == no_start and m.start_dir == Vector2.ZERO, "before the start straight: a click changes nothing")
	check(te._status.text == Lang.t("TILES NEED AN OPEN END"), "before the start straight: the hint (%s)" % te._status.text)
	await _wait_double()
	var ps: Variant = _plan_screen(h, m.start + Vector2(0, -80))
	if _on_screen(te, ps):
		_push_click(ps)
	await _frames(3)
	check(m.start_dir != Vector2.ZERO and m.pieces.size() == 1, "start straight built (%d)" % m.pieces.size())
	await _wait_double()
	check(pal.tile_rect("loop").has_area(), "tile squares laid out")
	check(is_equal_approx(pal.modulate.a, 1.0), "open end: the palette is lit (%.2f)" % pal.modulate.a)
	# the miniatures stand on their tiles (desktop projection), also after zooming
	_check_spots(h, pal, "")
	# ... and as drawn, frame by frame, while the camera turns and zooms
	await _check_fixed_while_moving(h, pal)
	h.zoom(0.6)
	await _camera_still(h)
	await _frames(3)
	_check_spots(h, pal, " (zoomed)")
	# help open: its panel stays left of the bar, a tile click still places the loop
	_push_key(KEY_H)
	await _frames(3)
	te._update()
	check(te._help.visible, "help is open")
	check(te._help.get_global_rect().end.x <= pal.tile_rect("loop").position.x, "help ends left of the tiles (%s / %s)" % [te._help.get_global_rect(), pal.tile_rect("loop")])
	# loop, default side (right) and size
	var n := m.pieces.size()
	_push_click(pal.mini_rect("loop").get_center())
	await _frames(2)
	check(m.pieces.size() > n and m.pieces[-1].get("t", "S") == "O" and m.pieces[-1].get("side", 0) == 1,
		"loop: a loop on the right (%s)" % [m.pieces[-1]])
	var after_loop := m.pieces.size()
	check(after_loop == n + 1 or after_loop == n + 2, "only the loop (+ maybe a run-out) placed (%d -> %d)" % [n, after_loop])
	_push_key(KEY_H)
	await _frames(3)
	check(not te._help.visible, "help closed again")
	await _wait_double()
	# the loop's side button: a click toggles to the left, places nothing
	var snap := m.pieces.duplicate(true)
	var loop_mini: Node = pal.minis["loop"]
	_push_click(_button_spot(pal.loop_side_btn))
	await _frames(2)
	check(pal.tiles.loop_side == -1 and pal.loop_side_btn.text == Lang.t("LEFT"), "side button: loop left (%d, %s)" % [pal.tiles.loop_side, pal.loop_side_btn.text])
	check(pal.minis["loop"] != loop_mini, "side button: the loop miniature rebuilt (mirrored)")
	check(m.pieces == snap and h.pieces_marked.x < 0, "side button: nothing placed, nothing marked")
	check(te.ui_at(_button_spot(pal.loop_side_btn)) and pal.tile_at(_button_spot(pal.loop_side_btn)) == "", "side button: a control, not the tile")
	# the size button opens its list (nothing placed); radius 20 chosen
	_push_click(_button_spot(pal.loop_menu))
	await _frames(2)
	check(pal.loop_menu.get_popup().visible, "size button: its list is open")
	check(m.pieces == snap, "size button: nothing placed")
	check(te.ui_at(pal.loop_menu.get_popup().position + Vector2i(4, 4)), "ui_at covers the open list")
	pal.loop_menu.get_popup().hide()
	await _frames(2)
	var i20: int = PieceTiles.loop_sizes().find(20.0)
	pal.loop_menu.select(i20)
	pal.loop_menu.item_selected.emit(i20)
	await _wait_double()
	_push_click(pal.mini_rect("loop").get_center())
	await _frames(2)
	var lp: Dictionary = m.pieces[-1]
	check(lp.get("t", "S") == "O" and lp.get("side", 0) == -1 and absf(TrackEditorModel.loop_radius(lp) - 20.0) < 0.01,
		"loop left with radius 20 (%s)" % [lp])
	await _wait_double()
	# corkscrew 140, toggled left and back to the right
	_push_click(_button_spot(pal.cork_side_btn))
	await _frames(2)
	_push_click(_button_spot(pal.cork_side_btn))
	await _frames(2)
	check(pal.tiles.cork_side == 1, "corkscrew side: right again")
	var i140: int = PieceTiles.cork_sizes().find(140.0)
	pal.cork_menu.select(i140)
	pal.cork_menu.item_selected.emit(i140)
	await _wait_double()
	var before_cork := m.pieces.duplicate(true)
	_push_click(pal.mini_rect("cork").get_center())
	await _frames(2)
	var kp: Dictionary = m.pieces[-1]
	check(kp.get("t", "S") == "K" and kp.get("side", 0) == 1 and absf(float(kp.get("l", 0.0)) - 140.0) < 0.01, "corkscrew right, length 140 (%s)" % [kp])
	var with_cork := m.pieces.duplicate(true)
	_push_key(KEY_Z, false, true)
	await _frames(2)
	check(m.pieces == before_cork, "Ctrl+Z: the pieces equal the state before the corkscrew")
	_push_key(KEY_Y, false, true)
	await _frames(2)
	check(m.pieces == with_cork, "Ctrl+Y: back")
	await _wait_double()
	# the drawbridge, 80 m
	var i80: int = PieceTiles.bridge_sizes().find(80.0)
	pal.bridge_menu.select(i80)
	pal.bridge_menu.item_selected.emit(i80)
	var before_bridge := m.pieces.duplicate(true)
	_push_click(pal.mini_rect("bridge").get_center())
	await _frames(2)
	var bp: Dictionary = m.pieces[-1]
	check(m.pieces.size() == before_bridge.size() + 1 and bp.get("t", "S") == "S" and bp.get("bridge", false) and absf(float(bp.get("l", 0.0)) - 80.0) < 0.01,
		"drawbridge: an 80 m straight with the flag (%s)" % [bp])
	_push_key(KEY_Z, false, true)
	await _frames(2)
	check(m.pieces == before_bridge, "Ctrl+Z: the drawbridge taken back in one step")
	_push_key(KEY_Y, false, true)
	await _frames(2)
	# ui_at, the track / curve tile places nothing
	check(te.ui_at(pal.tile_rect("track").get_center()), "ui_at on a tile")
	snap = m.pieces.duplicate(true)
	_push_click(pal.tile_rect("track").get_center())
	await _frames(2)
	check(m.pieces == snap, "track / curve tile: nothing changed")
	await _wait_double()
	# hover turns the miniature
	var mini: PieceMini = pal.minis["cork"]
	var yaw0 := mini.body.rotation.y
	_push_move(pal.mini_rect("cork").get_center())
	await get_tree().create_timer(0.5).timeout
	check(pal.hovered() == "cork", "hovered: %s" % pal.hovered())
	check(absf(angle_difference(mini.body.rotation.y, yaw0)) > 0.05, "hover: the miniature turned (%.3f -> %.3f)" % [yaw0, mini.body.rotation.y])
	_push_move(Vector2(300, 400))
	await get_tree().create_timer(4.0).timeout
	check(absf(angle_difference(mini.body.rotation.y, mini.rest_yaw)) < 0.01, "off: back at rest (%.3f)" % mini.body.rotation.y)
	await _frames(3)
	DirAccess.make_dir_recursive_absolute("user://screenshots")
	var shot := get_viewport().get_texture().get_image()
	shot.save_png("user://screenshots/palette_check.png")
	var extra := OS.get_environment("PALETTE_SHOT")
	if extra != "":
		shot.save_png(extra)
	# close the lap: the tiles do not act, a click flashes the hint
	while m.pieces.size() > 1:
		_push_key(KEY_Z, false, true)
		await _frames(1)
	for p in [TrackEditorModel.curve("L", 90, 55), TrackEditorModel.curve("L", 90, 55), TrackEditorModel.straight(120), TrackEditorModel.curve("L", 90, 55), TrackEditorModel.curve("L", 90, 55)]:
		m.place(m.group_for(p))
	var cg := m.closing_group()
	check(not cg.is_empty(), "a closing group exists")
	te._place(cg, true)
	await _frames(2)
	check(m.closed, "the lap is closed")
	var closed_pieces := m.pieces.duplicate(true)
	await _wait_double()
	_push_click(pal.mini_rect("loop").get_center())
	await _frames(2)
	check(m.pieces == closed_pieces, "closed: a click changes nothing")
	check(te._status.text == Lang.t("TILES NEED AN OPEN END"), "closed: the hint (%s)" % te._status.text)
	check(pal.modulate.a < 1.0, "closed: the palette is dimmed by the editor (%.2f)" % pal.modulate.a)
	# a gap open: a tile click places at the head end
	await _settle(h)
	var pg: Variant = _road_screen(te, 3)
	check(_on_screen(te, pg), "piece 3 on the screen (%s)" % [pg])
	if _on_screen(te, pg):
		_push_click(pg)
		_push_click(pg, MOUSE_BUTTON_RIGHT)
		check(m.has_gap(), "a gap opened")
		await _settle(h)
		await _wait_double()
		te._update()
		check(is_equal_approx(pal.modulate.a, 1.0), "gap open: the palette is lit (%.2f)" % pal.modulate.a)
		var gap_pieces := m.pieces.duplicate(true)
		var gap_tail := m.tail.duplicate(true)
		_push_click(pal.mini_rect("loop").get_center())
		await _frames(2)
		check(m.pieces.size() > gap_pieces.size() and m.pieces[-1].get("t", "S") == "O" and m.pieces[-1].get("side", 0) == -1,
			"gap open: the loop (left, as set) is the last head piece (%s)" % [m.pieces[-1]])
		check(m.tail == gap_tail, "gap open: the tail is unchanged")
		await _wait_double()
		_push_key(KEY_Z, false, true)
		await _frames(2)
		check(m.pieces == gap_pieces and m.tail == gap_tail, "gap open: one undo step takes the loop back")
	te.queue_free()
	await _frames(2)


## Placed pieces of an open lap are real road at once (an open TrackPath,
## see-through), flat at the placing height: on a new track and in a gap of a
## closed lap. The placed pieces show no flat ribbon once built, a marked one
## its red ribbon; a click on a placed loop marks it; undo takes it out.
func case_open_road() -> void:
	var te: TrackEditor = await _track_editor(null)
	var m := te.model
	var h := te.height_editor()
	m.set_start(Vector2(0, 0))
	m.place_first(Vector2(0, -200))
	h.changed()
	for p in [{"t": "O", "side": 1, "r": 12}, TrackEditorModel.straight(40), {"t": "K", "side": 1, "l": 100},
			TrackEditorModel.straight(40)]:
		te._place(m.group_for(p))
	await _settle(h)
	check(h.path == null, "new track: nothing closed built")
	_check_open_road(h, m.start, m.start_dir, "new track", true)
	check(_open_has(h, "K"), "new track: the corkscrew is in the open road")
	check(_ribbon_corners(h, GapPreview.PLACED) == 0, "new track: no flat ribbon under the built road (%d)" % _ribbon_corners(h, GapPreview.PLACED))
	# the lap is reversed (start direction turned round): the road follows the frame
	m.start_dir = -m.start_dir
	h.changed()
	await _settle(h)
	_check_open_road(h, m.start, m.start_dir, "start direction reversed", false)
	m.start_dir = -m.start_dir
	h.changed()
	await _settle(h)
	# the frame changes (start moved): the open road moves along with the plan
	var a0 := _open_first(h, m.start)
	m.start += Vector2(30, 10)
	h.changed()
	await _settle(h)
	var a1 := _open_first(h, m.start)
	var want := m.plan_to_path(m.start)
	check(Vector2(a1.x, a1.z).distance_to(want) < 0.1, "start moved: the open road follows (%s / %s, was %s)" % [a1, want, a0])
	h._pitch = 0.45
	h._yaw = 2.3
	h._retarget()
	await _camera_still(h)
	await _frames(10)
	var shot := OS.get_environment("OPEN_ROAD_SHOT")
	if shot != "":
		get_viewport().get_texture().get_image().save_png(shot)
	te.queue_free()
	await _frames(2)
	# a gap in a closed lap: a loop placed into it
	var m2 := _example()
	te = await _track_editor(m2)
	h = te.height_editor()
	await _settle(h)
	check(m2.delete(3, 3), "piece 3 deleted")
	h.changed()
	te._update()
	await _settle(h)
	check(h.path != null and m2.has_gap(), "gap open, the old road shown")
	var before := m2.pieces.size()
	te._place(m2.group_for({"t": "O", "side": 1, "r": 12}))
	var lk := m2.pieces.size() - 1
	check(lk >= before and m2.pieces[lk].get("t", "") == "O", "the loop placed into the gap")
	await _settle(h)
	var k := h._road_prefix()
	var pose: Array = m2.poses()[k]
	_check_open_road(h, pose[0], pose[1], "gap", true)
	check(_ribbon_corners(h, GapPreview.PLACED) == 0, "gap: no flat ribbon under the built road (%d)" % _ribbon_corners(h, GapPreview.PLACED))
	# a click on the loop (on the placing plane inside its footprint) marks it
	# (Shift: the loop sits next to the anchor, where a plain click takes the
	# green closing suggestion)
	var lp: Array = m2.poses()[lk]
	var spot: Vector2 = (lp[0] as Vector2) + (lp[1] as Vector2) * 7.0
	var q := m2.plan_to_path(spot)
	h._focus_on(Vector3(q.x, h.place_y(), q.y), 150.0)
	await _camera_still(h)
	await _wait_double()
	var sp: Variant = _plan_screen(h, spot)
	check(_on_screen(te, sp), "the loop on the screen (%s)" % [sp])
	if _on_screen(te, sp):
		_push_click(sp, MOUSE_BUTTON_LEFT, true)
		await _frames(2)
		check(h.pieces_marked.x >= 0 and h.pieces_marked.x <= lk and h.pieces_marked.y >= lk, "the click marks the loop (%s, loop %d)" % [h.pieces_marked, lk])
		check(_ribbon_corners(h, HeightEditor3D.PIECE_ON) > 0, "the marked loop has its red ribbon")
		h.mark_range(Vector2i(-1, -1))
	await _wait_double()
	_push_key(KEY_Z, false, true)
	check(m2.pieces.size() == before, "Ctrl+Z takes the loop back (%d / %d)" % [m2.pieces.size(), before])
	check(not _open_has(h, "O", true), "at once: no loop is shown as road (the build is still the old one)")
	await _settle(h)
	check(not _open_has(h, "O"), "and the open road has no loop any more")
	# quick placing: the built prefix stays shown, only the new piece is a flat ribbon
	te._place(m2.group_for({"t": "O", "side": 1, "r": 12}))
	await _settle(h)
	te._place(m2.group_for(TrackEditorModel.straight(40)))
	var last := m2.pieces.size() - 1
	var lpose: Array = m2.poses()[last]
	var one: int = (GapPreview.ribbon(m2, lpose[0], lpose[1], [m2.pieces[last]], h.place_y(), GapPreview.PLACED)[0] as PackedVector3Array).size() / 2    # (half the corners: the dark centre strip)
	check(_open_has(h, "O", true), "quick placing: the built prefix (loop) stays shown")
	check(_ribbon_corners(h, GapPreview.PLACED) == one and one > 0,
		"quick placing: a flat ribbon only for the new piece (%d / %d corners)" % [_ribbon_corners(h, GapPreview.PLACED), one])
	await _settle(h)
	check(_ribbon_corners(h, GapPreview.PLACED) == 0, "built: no flat ribbon any more (%d)" % _ribbon_corners(h, GapPreview.PLACED))
	te.queue_free()
	await _frames(2)


## The open road chain that starts at plan point pos: exists with triangles,
## its first sample at pos at the placing height, heading along dir; tall: a
## loop in it reaches more than 10 m above the placing height.
func _check_open_road(h: HeightEditor3D, pos: Vector2, dir: Vector2, tag: String, tall: bool) -> void:
	var e: Dictionary = {}
	for r in h._open_roads:
		if (r["pos"] as Vector2).is_equal_approx(pos):
			e = r
	check(not e.is_empty(), "%s: an open road starts at the chain start (%d roads)" % [tag, h._open_roads.size()])
	if e.is_empty():
		return
	var node: Node3D = e["node"]
	var path: TrackPath = e["path"]
	check(node.is_inside_tree() and _triangles(node) > 0, "%s: the open road has triangles (%d)" % [tag, _triangles(node)])
	var a := h.model.plan_to_path(pos)
	var p0 := node.transform * path.center[0]
	var y := h.place_y()
	check(p0.distance_to(Vector3(a.x, y, a.y)) < 0.1, "%s: first sample at the chain start (%s / %s)" % [tag, p0, Vector3(a.x, y, a.y)])
	var p1 := node.transform * path.center[1]
	var d := h.model.plan_to_path(pos + dir) - a
	check(Vector2(p1.x - p0.x, p1.z - p0.z).normalized().dot(d.normalized()) > 0.99, "%s: heading along the chain (%s / %s)" % [tag, p1 - p0, d])
	var top := -INF
	for c in path.center:
		top = maxf(top, (node.transform * c).y)
	if tall:
		check(top > y + 10.0, "%s: the loop rises above the placing height (%.1f / %.1f)" % [tag, top, y])


## First sample of the open road starting at plan point pos (path coordinates).
func _open_first(h: HeightEditor3D, pos: Vector2) -> Vector3:
	for r in h._open_roads:
		if (r["pos"] as Vector2).is_equal_approx(pos):
			return (r["node"] as Node3D).transform * (r["path"] as TrackPath).center[0]
	return Vector3(INF, INF, INF)


## Whether a piece of type t is in the shown open road.
func _open_has(h: HeightEditor3D, t: String, only_shown := false) -> bool:
	for r in h._open_roads:
		if only_shown and not (r["node"] as Node3D).visible:
			continue
		for pc in (r["path"] as TrackPath).pieces:
			if pc["type"] == t:
				return true
	return false


## Corners of the flat ribbons drawn in colour col.
func _ribbon_corners(h: HeightEditor3D, col: Color) -> int:
	if h._open.mesh == null:
		return 0
	var n := 0
	for c in h._open.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR] as PackedColorArray:
		if c.is_equal_approx(col):
			n += 1
	return n
