extends Node3D
## Scripted checks of the 3D track editor in a real window (autoloads, the
## desktop camera, rendering). One case per function, each printing
## "OK <case>" or "FAIL <case> ...". Run:
##   timeout 120 "$GODOT" --rendering-driver vulkan --xr-mode off --path . \
##     res://tests/editor_scene_check.tscn -- --no-xr [--case=<name>]
## Without --case every case runs.

const CASES := ["new_track", "gap_cut", "loaded_gap", "frame_with_road"]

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
