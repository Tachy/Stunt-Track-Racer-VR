extends Node3D
## Scripted checks of the 3D track editor in a real window (autoloads, the
## desktop camera, rendering). One case per function, each printing
## "OK <case>" or "FAIL <case> ...". Run:
##   timeout 120 "$GODOT" --rendering-driver vulkan --xr-mode off --path . \
##     res://tests/editor_scene_check.tscn -- --no-xr [--case=<name>]
## Without --case every case runs.

const CASES := ["new_track", "gap_cut", "loaded_gap", "frame_with_road", "edit_flow", "new_track_build"]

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
		if h._job < 0 and not h._full_pending:
			return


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


## A track saved with a gap and loaded again: nothing closed built, the head
## and the tail are drawn as flat ribbons (with the anchor bar).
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
		var want := (head[0] as PackedVector3Array).size() + (tail[0] as PackedVector3Array).size() + 6
		check(n == want, "head, tail and anchor drawn (%d / %d corners)" % [n, want])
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
	var want: Vector3 = HeightEditor3D._reframe(old_key, m.frame_key()) * old_centre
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
	# the camera onto piece 3 (as a click in the plan top left does)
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
