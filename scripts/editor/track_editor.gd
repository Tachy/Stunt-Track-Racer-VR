class_name TrackEditor
extends Control
## Track editor (mouse + keyboard; in VR on a screen panel, VrEditorHost):
## one 3D view (HeightEditor3D) for building, deleting and the heights; the
## plan of the lap top left (PlanNav). Logic in TrackEditorModel; this node
## has the toolbar, the files and the keys and turns clicks into pieces.
## Building (the lap open; a new track starts in a top view):
##   click        start point / end of the start straight / place the
##                suggested piece (green: closes the lap or the gap)
##   Q / E        angle of the suggested curve down / up (Shift: radius); kept
##                until placed or the mouse moves on by STEP_KEEP
##   O, Shift+O   loop (shifted to the right / left)
##   K, Shift+K   corkscrew to the right / left, as long as the mouse is ahead
## Piece palette (PiecePalette, bar PALETTE_W wide at the right): four tiles,
##   track / curve, loop, corkscrew and drawbridge, each with a 3D miniature
##   that turns slowly while the mouse is over it. A click on the loop,
##   corkscrew or drawbridge tile (outside its buttons) places it at the open
##   end (loop / corkscrew like O / K; the drawbridge a straight with "bridge"
##   set, like B); the track / curve tile is the default mode and never places.
##   Buttons in the loop and corkscrew tiles toggle left / right and choose the
##   radius / length; the drawbridge's chooses its length (kept for the
##   session; O / K do not change them). With no open end the tiles are dimmed.
##   In VR the miniatures have real depth just in front of the screen sphere.
## Deleting: a click on the road marks its piece (with its run-out) or
## takes it off again, the marks staying one stretch; Shift+click a stretch; a right click on them (not dragged) or Del deletes
## them and leaves a gap (the rest of the lap stays where it is). The gap is
## filled like the end of a new track and closed onto its anchor (yellow
## mark); with a gap open only the pieces next to it can be deleted (they
## widen it). The cursor keys move the marked pieces of a closed lap a grid
## step (TrackEditorModel.nudge()). R reverses the lap, the start line stays.
## Heights (closed lap only): see HeightEditor3D; W, U, C, B and the cursor
## keys for the selected point / wave / hold / loop here.
## Esc / Ctrl+Z undo, Ctrl+Y redo (one history for all of it), T top view,
## Ctrl+S save. H (or the HELP button) shows / hides the keys (EditorHelp).

signal start_race(request: Dictionary)
signal leave

## Head start of curves with the radius of the latest one (screen pixels).
const RADIUS_STICK_PX := 9.0
## A curve stepped with Q / E is kept while the mouse stays this near (plan m).
const STEP_KEEP := 10.0
## Width of the palette bar (px).
const PALETTE_W := 190.0
const MENU_BUTTON := Color("#a83a32")   # leave the editor
const HELP_BUTTON := Color("#3d8a4a")   # help on / off
const FLASH_MS := 3000                  # a message in the status line stays this long

var model := TrackEditorModel.new()
var track_name := "MY TRACK"
## The mouse on the placing plane (plan point; null: off it).
var _mouse_plan: Variant = null
var _preview: Array = []
var _preview_closes := false
var _crossings := PackedVector2Array()
## The suggestion stepped with Q / E ([]: none) and where the mouse was then.
var _stepped: Array = []
var _stepped_at := Vector2.ZERO

var _h3d: HeightEditor3D
var _nav: PlanNav
## Where the 3D view goes (VR: VrEditorHost; else the editor's parent) and
## how the screen maps to it (VR: the panel; else the desktop camera).
var world_parent: Node
var view: EditorView
## VR: the part of the screen sphere in front for the controls and the plan
## (empty: the whole window).
var ui_rect := Rect2()
var _bar: HBoxContainer
## The piece palette (loops and corkscrews by click), a direct child at the viewport origin.
var _palette: PiecePalette
## The palette's miniatures are scheduled (set once, by the first _open_3d).
var _palette_setup := false
var _help: EditorHelp

var _name_edit: LineEdit
var _load_menu: OptionButton
var _status: Label
var _flash_until := 0                   # Time.get_ticks_msec(): the status line keeps a message till then
var _info: Label
## Id of the file the track was loaded from / last saved to ("" = none).
var _saved_id := ""
## Admin mode (--admin, run from the project only - an exported game cannot
## write res://): an official track is saved back to server/official, an
## example track (TrackLibrary.EXAMPLES) back to examples/.
var admin := OS.get_cmdline_user_args().has("--admin") and OS.has_feature("editor")
## Admin: the example track being edited (its id; "" = none).
var _example := ""


func _init(file_id := "") -> void:
	name = "TrackEditor"
	var data := _load_data(file_id)
	if not data.is_empty():
		model = TrackEditorModel.from_dict(data)
		track_name = str(data.get("name", track_name))
		_saved_id = file_id
		_example = file_id.trim_prefix(TrackLibrary.EXAMPLE_PREFIX) if TrackLibrary.is_example(file_id) else ""


## The editor file of track id ({}: none; official and example tracks in
## admin mode only).
func _load_data(id: String) -> Dictionary:
	if id == "":
		return {}
	if TrackLibrary.is_official(id):
		return TrackLibrary.load_official(id) if admin else {}
	if TrackLibrary.is_example(id):
		return TrackLibrary.load_example(id) if admin else {}
	var data := TrackLibrary.load_custom(id)
	data.erase("official")     # an own file is never an official track
	return data


func _ready() -> void:
	# not inside a Control: follow the window size by hand
	_fit_window()
	get_viewport().size_changed.connect(_fit_window)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_build_bar()
	_build_palette()
	_open_3d()
	XrManager.set_fade(0.0)
	Sfx.stop_music()      # the title music is for the menus only


## Where the controls (and the plan) go: ui_rect, else the whole window.
func _ui() -> Rect2:
	return ui_rect if ui_rect.has_area() else Rect2(Vector2.ZERO, get_viewport_rect().size)


## The editor fills the whole window (in VR the whole sphere: a click beside
## the controls goes to the 3D track).
func _fit_window() -> void:
	position = Vector2.ZERO
	size = get_viewport_rect().size
	if _status:
		_update()


## The palette bar at the right edge of the controls.
func _build_palette() -> void:
	_palette = PiecePalette.new()
	add_child(_palette)     # last child: on top of the help, a tile click never reaches the field
	_palette.tile_pressed.connect(_on_tile)


## A tile was clicked: a loop, corkscrew or drawbridge goes to the open end;
## the track / curve tile is the mode of the field (nothing to do).
func _on_tile(kind: String) -> void:
	if not PieceTiles.acts(model):
		_flash(Lang.t("TILES NEED AN OPEN END"))
		return
	if kind == "track":
		return
	_place(_palette.tiles.group(kind, model))


## Button of the top bar; tint = background colour (default theme if clear).
func _bar_button(label: String, action: Callable, tint := Color.TRANSPARENT) -> Button:
	var btn := Button.new()
	btn.text = Lang.t(label)
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(action)
	if tint.a > 0.0:
		for state in ["normal", "hover", "pressed"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = tint.lightened(0.15 if state == "hover" else 0.0).darkened(0.15 if state == "pressed" else 0.0)
			sb.set_corner_radius_all(3)
			sb.content_margin_left = 8
			sb.content_margin_right = 8
			btn.add_theme_stylebox_override(state, sb)
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
	return btn


func _build_bar() -> void:
	var bar := HBoxContainer.new()
	_bar = bar
	bar.add_theme_constant_override("separation", 8)
	add_child(bar)
	var title := Label.new()
	title.text = Lang.t("TRACK EDITOR") + (" (ADMIN)" if admin else "")
	bar.add_child(title)
	_load_menu = OptionButton.new()
	_load_menu.focus_mode = Control.FOCUS_NONE
	_load_menu.item_selected.connect(_act_load)
	bar.add_child(_load_menu)
	_fill_load_menu()
	bar.add_child(_bar_button("NEW", _act_new))
	_name_edit = LineEdit.new()
	_name_edit.text = track_name
	_name_edit.custom_minimum_size = Vector2(200, 0)
	_name_edit.max_length = 24
	_name_edit.text_changed.connect(func(t: String): track_name = t)
	bar.add_child(_name_edit)
	for b in [["SAVE", _act_save], ["DELETE", _act_delete], ["RENAME", _act_rename]]:
		bar.add_child(_bar_button(b[0], b[1]))
	bar.add_child(_bar_button("REVERSE", _act_reverse))
	bar.add_child(_bar_button("TEST DRIVE", _act_test))
	bar.add_child(_bar_button("HELP (H)", _toggle_help, HELP_BUTTON))
	bar.add_child(_bar_button("MENU", func(): leave.emit(), MENU_BUTTON))
	_info = Label.new()
	add_child(_info)
	_status = Label.new()
	add_child(_status)
	for l in [_info, _status]:     # readable over the 3D view
		l.add_theme_constant_override("outline_size", 5)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	# the plan of the lap (navigation)
	_nav = PlanNav.new()
	# the camera goes there (the plan gives a lap index; a piece not on the shown road: none)
	_nav.piece_clicked.connect(func(k: int): _h3d.select_piece(_h3d.road_index(k), true))
	add_child(_nav)
	_help = EditorHelp.new()
	add_child(_help)


## Admin: the official tracks first (to tune them) and the shipped example
## tracks; then the own ones. The item's metadata is the track id.
func _fill_load_menu() -> void:
	_load_menu.clear()
	_load_menu.add_item(Lang.t("LOAD ..."))
	for id in TrackLibrary.ORDER:
		if admin and TrackLibrary.is_official(id):
			_load_menu.add_item(Lang.t("OFFICIAL: %s") % TrackLibrary.display_name(id))
			_load_menu.set_item_metadata(_load_menu.item_count - 1, id)
	if admin:
		for ex in TrackLibrary.EXAMPLES:
			var id: String = TrackLibrary.EXAMPLE_PREFIX + ex
			_load_menu.add_item(Lang.t("EXAMPLE: %s") % TrackLibrary.display_name(id))
			_load_menu.set_item_metadata(_load_menu.item_count - 1, id)
	if DirAccess.dir_exists_absolute(TrackLibrary.CUSTOM_DIR):
		for f in DirAccess.get_files_at(TrackLibrary.CUSTOM_DIR):
			if f.ends_with(".json"):
				_load_menu.add_item(f.get_basename())
				_load_menu.set_item_metadata(_load_menu.item_count - 1, TrackLibrary.CUSTOM_PREFIX + f.get_basename())


# --- input ---------------------------------------------------------------------------

## The mouse goes to the 3D view (the controls take their own events first).
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		grab_focus()
	_h3d.handle(event)
	if event is InputEventMouseMotion and not model.closed:
		_update()        # the suggestion follows the mouse
	accept_event()       # not on to the desktop camera (right mouse = look around)


## The keys (before InputManager, which would leave on Esc).
func _input(event: InputEvent) -> void:
	# held down, only the cursor keys repeat (as real keys); Esc and the
	# others act once per press
	if not (event is InputEventKey) or not event.pressed \
			or (event.echo and not (event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN])):
		return
	if get_viewport().gui_get_focus_owner() == _name_edit:
		if event.keycode == KEY_ESCAPE:
			_name_edit.release_focus()
			get_viewport().set_input_as_handled()
		return
	if _key(event as InputEventKey):
		get_viewport().set_input_as_handled()
		_update()


## One key: true if it was used.
func _key(k: InputEventKey) -> bool:
	var h := _h3d
	var open := not model.closed and model.start_dir != Vector2.ZERO
	# keys that leave the model as it is, or update the view themselves
	match k.keycode:
		KEY_TAB:
			return true      # (no stages; nor does the focus go to the name field)
		KEY_H when not k.ctrl_pressed:
			_toggle_help()
			return true
		KEY_S when k.ctrl_pressed:
			_act_save()
			return true
		KEY_T:
			h.top_view()
			return true
		KEY_R when not k.ctrl_pressed and model.closed:
			_act_reverse()
			return true
		KEY_O when open:
			_place(model.loop_group(-1 if k.shift_pressed else 1))
			return true
		KEY_K when open and _mouse_plan != null:
			_place(model.corkscrew_group(-1 if k.shift_pressed else 1, _mouse_plan))
			return true
		KEY_Q, KEY_E when open:
			_step(k.keycode == KEY_E, k.shift_pressed)
			return true
		KEY_DELETE when h.pieces_marked.x >= 0 and h.hold.is_empty() and h.wave < 0:
			_delete_marked()
			return true
		KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN when model.closed and h.pieces_marked.x >= 0:
			_nudge(k.keycode)
			return true
	# keys that change the model: the 3D view follows
	match k.keycode:
		KEY_ESCAPE, KEY_Z when k.keycode == KEY_ESCAPE or k.ctrl_pressed:
			h.end_drags()       # a drag going on: its change so far is the step taken back
			if not model.undo():
				_flash(Lang.t("NOTHING TO UNDO"))
				return true
			_after_undo()
		KEY_Y when k.ctrl_pressed:
			h.end_drags()
			if not model.redo():
				return true
			_after_undo()
		KEY_DELETE:
			if not _delete_height():
				return true
		KEY_W when h.heights_on():
			if not h.add_wave_at_mouse():
				_flash(Lang.t("POINT AT THE ROAD FIRST"))
				return true
		KEY_U when h.heights_on():
			if not h.add_hold_at_mouse():
				_flash(Lang.t("POINT AT A STRAIGHT NEXT TO A BANKED CURVE"))
				return true
		KEY_C when h.heights_on():
			if h.point <= 0 or h.point >= model.points().size() - 1:
				_flash(Lang.t("SELECT A POINT FIRST"))
				return true
			model.toggle_corner(h.point)
		KEY_B when h.heights_on():
			if h.piece < 0:
				_flash(Lang.t("SELECT A PIECE FIRST"))
				return true
			if not model.toggle_flag(h.piece, "bridge"):
				_flash(Lang.t("NOT POSSIBLE HERE"))
				return true
		KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN when h.heights_on():
			_height_cursor_key(k)
		_:
			return false
	h.changed()
	return true


## The model went back / on in its history: what was selected may be gone.
func _after_undo() -> void:
	_h3d.wave = -1
	_h3d.hold = []
	_h3d.piece = -1
	_h3d.mark_pieces(-1)
	_h3d.select_point(mini(_h3d.point, model.points().size() - 1) if _h3d.heights_on() else -1)
	_stepped = []


## Del with no pieces marked: the selected hold point / wave, else the
## marked height points (the lap open: nothing - pieces only). False if
## there was nothing to delete.
func _delete_height() -> bool:
	var h := _h3d
	if not model.closed:
		_flash(Lang.t("SELECT A PIECE FIRST"))      # (the lap open: pieces only)
		return false
	if not h.hold.is_empty():
		model.delete_hold(h.hold[0], h.hold[1])
		h.hold = []
	elif h.wave >= 0 and h.wave < model.waves.size():
		model.delete_wave(h.wave)
		h.wave = -1
	elif not h.heights_on() or not model.delete_points(h.marked if not h.marked.is_empty() else [h.point]):
		_flash(Lang.t("SELECT A POINT FIRST"))
		return false
	else:
		h.select_point(-1)
	return true


## The cursor keys in the heights: the selected hold point / loop / wave /
## height point (Shift: x4).
func _height_cursor_key(k: InputEventKey) -> void:
	var h := _h3d
	var x4 := 4.0 if k.shift_pressed else 1.0
	var updown := k.keycode in [KEY_UP, KEY_DOWN]
	var sign := 1.0 if k.keycode in [KEY_UP, KEY_RIGHT] else -1.0
	if not h.hold.is_empty():
		if not updown:
			model.move_hold(h.hold[0], h.hold[1], model.hold_x(h.hold[0], h.hold[1]) + sign * x4)
	elif h.loop >= 0 and h.loop < model.pieces.size():
		if updown:
			var r := TrackEditorModel.loop_radius(model.pieces[h.loop]) + sign * TrackEditorModel.LOOP_R_STEP * x4
			if not model.set_loop_radius(h.loop, r):
				_flash(Lang.t("LOOP RADIUS: %d TO %d M") % [int(TrackEditorModel.LOOP_R_MIN), int(TrackEditorModel.LOOP_R_MAX)])
	elif h.wave >= 0 and h.wave < model.waves.size():
		var w: Array = model.waves[h.wave]
		var dx := 0.0 if updown else sign * x4
		var dh := sign * TrackEditorModel.WAVE_STEP if updown else 0.0
		h.wave = model.set_wave(h.wave, float(w[0]) + dx, float(w[2]) + dh)
	elif h.point >= 0:
		var q: Array = model.points()[h.point]
		var dx := 0.0 if updown else sign
		var dh := sign * TrackEditorModel.HEIGHT_STEP * x4 if updown else 0.0
		if h.marked.size() > 1:
			model.move_points(h.marked, dx, dh)
		else:
			model.move_point(h.point, float(q[0]) + dx, float(q[1]) + dh, true, TrackEditorModel.WALL_SNAP, true)


## Cursor keys: the marked pieces a grid step that way on the screen (the
## nearest plan axis), or on to the nearest step that fits
## (TrackEditorModel.nudge()).
func _nudge(key: int) -> void:
	var screen: Vector2 = {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}[key]
	var r := model.nudge(_h3d.pieces_marked.x, _h3d.pieces_marked.y, _h3d.plan_step(screen))
	if r.is_empty():
		_flash(Lang.t("NOT POSSIBLE - THE GAPS CANNOT BE FILLED"))
		return
	_h3d.piece = -1
	_h3d.mark_range(r["block"])
	_h3d.changed()


## The marked pieces dragged by offset (plan metres) and released: moved
## there, the gaps on both sides filled (TrackEditorModel.move_block());
## lap: the moved() result ({}: no fit - nothing changes).
func _drag_end_block(offset: Vector2, lap: Dictionary) -> void:
	var r := _h3d.pieces_marked
	if lap.is_empty() or not model.move_block(r.x, r.y, offset):
		_flash(Lang.t("NOT POSSIBLE - THE GAPS CANNOT BE FILLED"))
		return
	_h3d.piece = -1
	_h3d.mark_range(lap["block"])
	_h3d.changed()
	_update()


## The start line dragged to spot (TrackEditorModel.start_spot()) and
## released: moved there (TrackEditorModel.move_start()). The pieces are
## split / joined there, so the marks go.
func _drag_end_start(spot: Array) -> void:
	if spot.is_empty() or (int(spot[0]) == 0 and float(spot[1]) < 0.01):
		return      # nowhere / where it is
	if not model.move_start(spot[0], spot[1]):
		_flash(Lang.t("NOT POSSIBLE - TOO NEAR A HEIGHT POINT"))
		return
	_h3d.piece = -1
	_h3d.mark_pieces(-1)
	_h3d.changed()
	_update()


## Right click on the marked pieces / Del: they go and leave a gap (with a
## gap open: only those next to it, widening it).
func _delete_marked() -> void:
	var r := _h3d.pieces_marked
	if r.x < 0:
		return
	var had_gap := model.has_gap()
	if not model.delete(r.x, r.y):
		_flash(Lang.t("ONLY NEXT TO THE GAP") if had_gap else Lang.t("NOT POSSIBLE - THE WHOLE LAP"))
		return
	_h3d.piece = -1
	_h3d.mark_pieces(-1)
	_stepped = []
	_h3d.changed()
	_update()


## Q / E (up: E): the suggested curve's angle one step down / up; Shift: its
## radius (TrackEditorModel.stepped()). Kept until placed or the mouse moves
## on by STEP_KEEP.
func _step(up: bool, radius: bool) -> void:
	var base := _stepped if not _stepped.is_empty() else _preview
	if base.is_empty() or _preview_closes or not TrackEditorModel.is_curve(base[-1]) or _mouse_plan == null:
		return
	var d := 1 if up else -1
	_stepped = TrackEditorModel.stepped(base, 0 if radius else d, d if radius else 0, model.last_piece())
	_stepped_at = _mouse_plan


## A click on the placing plane (lap open): the start point, the end of the
## start straight, else the suggestion there.
func _placed_click(at: Vector2) -> void:
	_mouse_plan = at
	if not model.has_start:
		model.set_start(at.snapped(Vector2.ONE * TrackEditorModel.GRID))
	elif model.start_dir == Vector2.ZERO:
		model.place_first(at)
	else:
		_suggest()
		_place(_preview, _preview_closes)
		return
	_stepped = []
	_h3d.changed()
	_update()


## Places a group of pieces at the end of the head.
func _place(group: Array, closes := false) -> void:
	if group.is_empty():
		return
	model.place(group, closes)
	_stepped = []
	_h3d.changed()
	_update()
	if model.closed:
		_flash(Lang.t("LAP CLOSED - SAVE OR TEST DRIVE"))


# --- state -> picture -----------------------------------------------------------------

## The suggestion for the mouse: the stepped curve (kept while the mouse
## stays near), the closing pieces near the start / anchor (green), else
## the best fitting piece (TrackEditorModel.candidate()).
func _suggest() -> void:
	_preview = []
	_preview_closes = false
	if model.closed or not model.has_start or _mouse_plan == null:
		_stepped = []
		return
	var mouse: Vector2 = _mouse_plan
	if not _stepped.is_empty() and mouse.distance_to(_stepped_at) > STEP_KEEP:
		_stepped = []
	if not _stepped.is_empty():
		_preview = _stepped
		return
	if model.near_target(mouse):
		_preview = model.closing_group()
		_preview_closes = not _preview.is_empty()
	if _preview.is_empty():
		# zoomed in, another radius is easier to pick (the head start of the
		# radius kept is a fixed number of pixels)
		var px := _h3d.view.pixel_metres(_h3d.look_at_point())
		_preview = model.candidate(mouse, RADIUS_STICK_PX * px)


func _update() -> void:
	# the controls in _ui()
	var o := _ui().position
	var us := _ui().size
	_bar.position = o + Vector2(10, 8)
	_info.position = o + Vector2(12, 44)
	# desktop: at the right edge; VR: right of the controls' rectangle
	var px := ui_rect.end.x + 20.0 if ui_rect.has_area() else o.x + us.x - PALETTE_W - 10.0
	_palette.place_in(Rect2(px, o.y + 44.0, PALETTE_W, maxf(0.0, us.y - 88.0)))
	_palette.set_acts(PieceTiles.acts(model))
	_status.position = o + Vector2(12, us.y - 34)
	# the plan, the help under it down to the status line
	_nav.position = o + Vector2(10, 72)
	_nav.size = Vector2(maxf(220.0, us.x * 0.28), maxf(160.0, us.y * 0.34))
	var help_top := 72.0 + _nav.size.y + 8.0
	if _help.visible:
		# desktop: left of the palette bar (else it would lie over the lower tiles and
		# take their clicks); VR: the bar is outside the controls' rectangle anyway
		var help_w := us.x - 20.0 - (0.0 if ui_rect.has_area() else PALETTE_W + 10.0)
		_help.place(Rect2(o + Vector2(10, help_top), Vector2(maxf(0.0, help_w), us.y - help_top - 44.0)))
	if _h3d == null:
		return
	var m: Variant = _h3d.mouse_plan()
	if m != null:
		_mouse_plan = m
	_suggest()
	var first_dir := Vector2.ZERO
	if model.has_start and model.start_dir == Vector2.ZERO and _mouse_plan != null:
		var f := model.first_straight_for(_mouse_plan)
		if not f.is_empty():
			first_dir = f[0]
	_h3d.show_open(_preview, _preview_closes, first_dir)
	_crossings = model.crossings() if not model.closed else PackedVector2Array()
	_info.text = _info_text()
	if Time.get_ticks_msec() < _flash_until:
		return       # a message is shown
	if not model.has_start:
		_status.text = Lang.t("CLICK THE START POINT")
	elif model.start_dir == Vector2.ZERO:
		_status.text = Lang.t("CLICK THE END OF THE START STRAIGHT (ACROSS OR UP/DOWN)")
	elif model.closed:
		_status.text = Lang.t("LAP CLOSED - SAVE OR TEST DRIVE")
	elif model.has_gap():
		_status.text = Lang.t("FILL THE GAP TO THE YELLOW MARK - CLICK NEXT PIECES TO WIDEN IT")
	else:
		_status.text = Lang.t("CLICK = PLACE  Q/E = ANGLE  SHIFT+Q/E = RADIUS  ESC = UNDO")
	_status.text += "   " + Lang.t("H = HELP: KEYS AND MOUSE")


## The info line: length and pieces, the problems, then what is suggested,
## marked or selected.
func _info_text() -> String:
	var h := _h3d
	var heights := h.heights_on()
	var t := Lang.t("LENGTH %d M  PIECES %d") % [roundi(h.path.total_length if heights else model.total_length()),
		model.pieces.size() + model.tail.size()]
	if heights:
		var nc := h.problems.filter(func(o): return o["kind"] == "crossing").size()
		var ns := h.problems.filter(func(o): return o["kind"] == "steep").size()
		if nc > 0:
			t += "  " + Lang.t("CROSSINGS TOO LOW %d") % nc
		if ns > 0:
			t += "  " + Lang.t("TOO STEEP %d") % ns
	elif _crossings.size() > 0:
		t += "  " + Lang.t("CROSSINGS %d") % _crossings.size()
	var desc := []
	for p in _preview:
		desc.append(_piece_text(p))
	var r := h.pieces_marked
	var all := model.pieces + model.tail
	if desc.is_empty() and r.x >= 0 and r.y < all.size():
		# the marked pieces, as while building (a longer stretch: how many, how long)
		var ps := all.slice(r.x, r.y + 1)
		if ps.size() <= 3:
			for p in ps:
				desc.append(_piece_text(p))
		else:
			desc.append(Lang.t("%d PIECES MARKED  %d M") % [ps.size(), roundi(TrackEditorModel._group_length(ps))])
	if not desc.is_empty():
		return t + "   >  " + " + ".join(desc)
	return t + (_height_info() if heights else "")


## What is selected in the heights ("" if nothing), after the info line.
func _height_info() -> String:
	var h := _h3d
	var pts := model.points()
	var pt := h.point
	if h.loop >= 0 and h.loop < model.pieces.size():
		var r := TrackEditorModel.loop_radius(model.pieces[h.loop])
		return "   >  " + Lang.t("LOOP RADIUS %.1f M  HEIGHT %.1f M") % [r, 2.0 * r]
	if not h.hold.is_empty():
		var hp: Dictionary = model.pieces[h.hold[0]]
		return "   >  " + (Lang.t("BANKING HELD ON %d M AFTER THE CURVE") % roundi(float(hp.get("bank_out", 0.0))) if h.hold[1] == "out"
			else Lang.t("BANKING FROM %d M BEFORE THE CURVE") % roundi(float(hp.get("bank_in", 0.0))))
	if h.wave >= 0 and h.wave < model.waves.size():
		var w: Array = model.waves[h.wave]
		return "   >  " + Lang.t("WAVE AT %d M  HEIGHT %.1f M") % [roundi(float(w[0])), float(w[2])] + "  " \
			+ Lang.t("RIGHT EDGE" if int(w[1]) > 0 else "LEFT EDGE")
	if pt == 0 or pt == pts.size() - 1:
		return "   >  " + Lang.t("START HEIGHT %.1f M") % model.base
	if pt > 0:
		var t := "   >  " + Lang.t("POINT AT %d M  HEIGHT %.1f M") % [roundi(pts[pt][0]), float(pts[pt][1])]
		if h.marked.size() > 1:
			t += "  " + Lang.t("%d POINTS MARKED") % h.marked.size()
		if pts[pt][2]:
			t += "  " + Lang.t("CORNER")
		return t
	if h.piece >= 0 and h.piece < model.pieces.size():
		var p: Dictionary = model.pieces[h.piece]
		var t := "   >  #%d %s" % [h.piece, _piece_text(p)]
		if p.get("bridge", false):
			t += "  " + Lang.t("DRAWBRIDGE")
		return t
	return ""


static func _piece_text(p: Dictionary) -> String:
	match p.get("t", "S"):
		"S":
			return ("%s %.0f M" if fmod(float(p["l"]), 1.0) < 0.05 else "%s %.1f M") % [Lang.t("RUN-OUT") if p.get("auto", false) else Lang.t("STRAIGHT"), float(p["l"])]
		"O":
			return "%s R%.1f M" % [Lang.t("LOOP"), TrackEditorModel.loop_radius(p)]
		"K":
			return "%s %.0f M" % [Lang.t("CORKSCREW"), float(p.get("l", Corkscrew.L_DEFAULT))]
	return "%s %d° R%d (%d°)" % [p["t"], int(p.get("a", 90)), int(p.get("r", TrackPath.DEFAULT_RADIUS)),
		roundi(absf(float(p.get("bank", 0.0))))]


func _toggle_help() -> void:
	_help.visible = not _help.visible
	_update()


## A message in the status line: kept FLASH_MS (the updates after a key
## would replace it at once).
func _flash(text: String) -> void:
	_status.text = text
	_flash_until = Time.get_ticks_msec() + FLASH_MS


# --- actions ---------------------------------------------------------------------------

func _file_id() -> String:
	var clean := ""
	for ch in track_name.to_lower():
		clean += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "_"
	return TrackLibrary.CUSTOM_PREFIX + (clean if clean.strip_edges() != "" else "track")


func _act_save() -> void:
	if _example != "" and admin:
		_save_example()
		return
	if model.official != "":     # (loaded in admin mode only)
		_save_official()
		return
	DirAccess.make_dir_recursive_absolute(TrackLibrary.CUSTOM_DIR)
	var data := model.to_dict(track_name)
	if model.closed:
		data["def"] = model.to_def(track_name)
	var f := FileAccess.open(TrackLibrary.custom_path(_file_id()), FileAccess.WRITE)
	if f == null:
		_flash(Lang.t("COULD NOT SAVE"))
		return
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	_saved_id = _file_id()
	_fill_load_menu()
	_flash(Lang.t("SAVED: %s") % TrackLibrary.custom_path(_file_id()))


## Admin: an official track back to server/official/<id>.json (in the
## project: commit it; it becomes official online with the next release).
## The game uses it at once (test drive).
func _save_official() -> void:
	if not model.closed:
		_flash(Lang.t("CLOSE THE LAP FIRST"))
		return
	var id := model.official
	var data := model.to_dict(track_name)
	data["def"] = model.to_def(track_name)
	var f := FileAccess.open(TrackLibrary.official_path(id), FileAccess.WRITE)
	if f == null:
		_flash(Lang.t("COULD NOT SAVE"))
		return
	f.store_string(JSON.stringify(data, "  ", false))
	f.close()
	TrackLibrary.TRACKS = TrackLibrary._load_official()
	_saved_id = id
	_fill_load_menu()
	_flash(Lang.t("OFFICIAL TRACK SAVED: %s (COMMIT IT)") % TrackLibrary.official_path(id))


## Admin: an example track back to examples/<id>.json (commit it; new
## players get it with the next release) and the same file into the own
## tracks (replacing the copy there): the template and the playable track
## stay the same.
func _save_example() -> void:
	var path := TrackLibrary.example_path(_example)
	var own := TrackLibrary.custom_path(TrackLibrary.CUSTOM_PREFIX + _example)
	var data := model.to_dict(track_name)
	if model.closed:
		data["def"] = model.to_def(track_name)
	var text := JSON.stringify(data, "  ")
	DirAccess.make_dir_recursive_absolute(TrackLibrary.CUSTOM_DIR)
	for p in [path, own]:
		var f := FileAccess.open(p, FileAccess.WRITE)
		if f == null:
			_flash(Lang.t("COULD NOT SAVE"))
			return
		f.store_string(text)
		f.close()
	_saved_id = TrackLibrary.EXAMPLE_PREFIX + _example
	_fill_load_menu()
	_flash(Lang.t("EXAMPLE TRACK SAVED: %s (COMMIT IT)") % path + "  " + Lang.t("COPY: %s") % own)


## Renames the saved file of the loaded track to the name in the name field
## (the file keeps its content, unsaved changes stay in the editor).
func _act_rename() -> void:
	if model.official != "" or _example != "":
		_flash(Lang.t("NOT FOR AN OFFICIAL TRACK"))
		return
	var data := TrackLibrary.load_custom(_saved_id) if _saved_id != "" else {}
	if data.is_empty():
		_flash(Lang.t("NOT SAVED: %s") % track_name)
		return
	var new_id := _file_id()
	if new_id == _saved_id:
		_flash(Lang.t("TYPE THE NEW NAME FIRST"))
		return
	if FileAccess.file_exists(TrackLibrary.custom_path(new_id)):
		_flash(Lang.t("NAME ALREADY TAKEN: %s") % track_name)
		return
	data["name"] = track_name
	if data.has("def"):
		data["def"]["name"] = track_name
	var f := FileAccess.open(TrackLibrary.custom_path(new_id), FileAccess.WRITE)
	if f == null:
		_flash(Lang.t("COULD NOT SAVE"))
		return
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	LapRecords.rename(_saved_id, new_id)
	TrackLibrary.delete_custom(_saved_id)
	_saved_id = new_id
	_fill_load_menu()
	_flash(Lang.t("RENAMED: %s") % track_name)


## Deletes the saved file of the loaded track (after a question); the layout
## stays in the editor and can be saved again.
func _act_delete() -> void:
	if model.official != "" or _example != "":
		_flash(Lang.t("NOT FOR AN OFFICIAL TRACK"))
		return
	var id := _saved_id if _saved_id != "" else _file_id()
	if not FileAccess.file_exists(TrackLibrary.custom_path(id)):
		_flash(Lang.t("NOT SAVED: %s") % track_name)
		return
	var shown := str(TrackLibrary.load_custom(id).get("name", track_name))
	var dlg := ConfirmationDialog.new()
	dlg.dialog_text = Lang.t("DELETE THE TRACK \"%s\"?") % shown
	dlg.ok_button_text = Lang.t("DELETE")
	dlg.cancel_button_text = Lang.t("CANCEL")
	dlg.confirmed.connect(func():
		var ok := TrackLibrary.delete_custom(id)
		if ok:
			LapRecords.erase(id)
			_saved_id = ""
		_fill_load_menu()
		_flash(Lang.t("DELETED: %s") % shown if ok else Lang.t("COULD NOT DELETE")))
	dlg.visibility_changed.connect(func():
		if not dlg.visible:
			dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered()


func _act_load(index: int) -> void:
	if index <= 0:
		return
	var id := str(_load_menu.get_item_metadata(index))
	var data := _load_data(id)
	_load_menu.select(0)
	if data.is_empty():
		return
	model = TrackEditorModel.from_dict(data)
	track_name = str(data.get("name", track_name))
	_name_edit.text = track_name
	_saved_id = id
	_example = id.trim_prefix(TrackLibrary.EXAMPLE_PREFIX) if TrackLibrary.is_example(id) else ""
	_open_3d()


func _act_new() -> void:
	model = TrackEditorModel.new()
	_saved_id = ""
	_example = ""
	_open_3d()


## Reverses the direction of the closed lap (the start line stays; drag it
## onto a straight if a curve follows it now).
func _act_reverse() -> void:
	if not model.closed:
		_flash(Lang.t("CLOSE THE LAP FIRST"))
		return
	model.reverse()
	_h3d.piece = -1
	_h3d.mark_pieces(-1)
	_h3d.changed()
	_update()


func _act_test() -> void:
	if not model.closed:
		_flash(Lang.t("CLOSE THE LAP FIRST"))
		return
	_act_save()
	# admin: the official / example track itself (saved just now); else the own file
	var id := _file_id()
	if admin and model.official != "":
		id = model.official
	elif admin and _example != "":
		id = TrackLibrary.EXAMPLE_PREFIX + _example
	var req := {"track": id, "opponent": -1, "league": false, "holes": 0, "from_editor": id}
	# a height point selected (blue): the drive starts before it
	if _h3d.heights_on() and _h3d.point > 0 and _h3d.point < model.points().size() - 1:
		req["start_x"] = float(model.points()[_h3d.point][0])
	start_race.emit(req)


# --- the 3D view ----------------------------------------------------------------------

## The 3D view for the model (anew after loading / a new track).
func _open_3d() -> void:
	_close_3d()
	_mouse_plan = null
	_stepped = []
	if view == null:
		view = EditorView.new(XrManager.desktop_camera)
	XrManager.free_look = false
	_h3d = HeightEditor3D.new()
	_h3d.track_cursor = view.dome != null      # VR: the pointer is drawn in 3D
	_h3d.setup(model, view, track_name)
	# deferred: the parent may still be setting up its children (VR host)
	(world_parent if world_parent != null else get_parent()).add_child.call_deferred(_h3d)
	if _palette != null and not _palette_setup:
		_palette_setup = true
		# deferred as well: the miniatures hang on the view's camera / dome
		_palette.setup.call_deferred(view)
	_h3d.dragged.connect(func(): _info.text = _info_text())
	_h3d.edited.connect(_update)
	_h3d.selected.connect(_update)
	_h3d.placed_click.connect(_placed_click)
	_h3d.delete_clicked.connect(_delete_marked)
	_h3d.block_dragged.connect(_drag_end_block)
	_h3d.start_dragged.connect(_drag_end_start)
	_nav.model = model
	_nav.editor3d = _h3d
	_update()          # (the plan's size first)
	_nav.fit()


## The 3D editor (HeightEditor3D).
func height_editor() -> HeightEditor3D:
	return _h3d


## Whether screen point pos is on a control (VR: the pointer stays on the
## screen sphere there): the top bar, the navigation window, the piece palette,
## an open menu or dialog.
func ui_at(pos: Vector2) -> bool:
	for w in get_viewport().get_embedded_subwindows():
		if w.visible and Rect2(Vector2(w.position), Vector2(w.size)).has_point(pos):
			return true
	return _bar.get_global_rect().has_point(pos) or _nav.get_global_rect().has_point(pos) \
			or _palette.covers(pos)


## The palette tile at screen point pos ("" if none): in VR the pointer takes
## the miniature's depth there.
func palette_tile_at(pos: Vector2) -> String:
	return _palette.tile_at(pos) if _palette.visible else ""


func _close_3d() -> void:
	if _h3d:
		_h3d.queue_free()
		_h3d = null
	XrManager.free_look = true


func _exit_tree() -> void:
	_close_3d()
