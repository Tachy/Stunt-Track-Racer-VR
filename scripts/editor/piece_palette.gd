class_name PiecePalette
extends Control
## The piece palette of the track editor: a column of four tiles at the right
## (track / curve, loop, corkscrew, drawbridge). Each tile is a square with a
## real 3D road miniature (PieceMini) standing in it. At the bottom of the loop
## and the corkscrew tile a button toggles left / right (the miniature mirrors)
## and a dropdown chooses the size; the drawbridge tile has the dropdown only.
## A click on a tile outside its buttons emits tile_pressed. The squares stay
## clear in 2D (only a frame and a caption): on the desktop the 2D UI is drawn
## over the 3D view, so a filled square would hide the miniature.
## The miniatures are children of the camera (desktop) or of the screen
## sphere's frame (VR: view.dome), with physics interpolation off and a fixed
## local transform: desktop in front of the camera on the ray through the
## tile's centre; VR in the tile's direction, a bit in front of the sphere
## (real depth, stereo). So they move with the view in the same frame (no lag:
## physics interpolation is on project-wide, and a world node set in _process
## would trail the camera). The local transforms are computed again only when
## the layout, the window size or the camera's projection changes.
## Drawn over the rest: the miniatures' materials go into the transparent pass
## after the VR screen sphere (render_priority above its 20, which is drawn
## without depth test) and write and test depth among themselves, so a
## miniature hides its own far side, but not what is behind it on the sphere.
## Coordinates: place_in's rect and all positions are those of the palette's
## parent (the editor, which fills its viewport), i.e. viewport pixels.

signal tile_pressed(kind: String)

## Desktop: distance of a miniature in front of the camera (m).
const DESK_DEPTH := 1.0
## VR: a miniature stands at this part of the sphere's radius (in front of it).
const MINI_DEPTH_FACTOR := 0.95
## Part of the miniature part's width / height a miniature spans (the turning
## footprint circle across, the tilted height up and down).
const FILL_W := 0.96
const FILL_H := 0.92
## The miniatures lean their top towards the viewer (rad): seen at a slant from
## above (40 deg).
const TILT := 0.7
## The angle each miniature rests at (rad): a long piece runs up across the
## tile's diagonal, a loop shows its round side.
const REST_YAW := {"track": 0.9, "loop": 0.9, "cork": 0.9, "bridge": 0.9}
## Space between the tiles, the height of a tile's buttons and their inset (px).
const GAP := 8.0
const DROP_H := 28.0
const PAD := 6.0
## Height of the caption strip at the top of a tile (px).
const CAPTION_H := 18.0
const BUTTON_FONT := 12
## Render priority of the miniatures: after the VR screen sphere (20).
const MINI_PRIORITY := 21
## How much a miniature fades while the tiles do not act.
const DIM_FADE := 0.6
## How much the 2D parts fade then.
const DIM_ALPHA := 0.45
const CAPTION_SIZE := 12
const FRAME_COLOR := Color(1, 1, 1, 0.35)
const LIT_COLOR := Color(1.0, 0.82, 0.2)

static var _on_top_shader: Shader

var tiles := PieceTiles.new()
var view: EditorView
## The miniature of each tile kind.
var minis := {}
var loop_menu: OptionButton
var cork_menu: OptionButton
var bridge_menu: OptionButton
## The left / right buttons of the loop and the corkscrew tile.
var loop_side_btn: Button
var cork_side_btn: Button

## The node the miniatures hang on: the camera (desktop) or the dome (VR).
var _anchor: Node3D
var _rect := Rect2()
## What the miniatures' local transforms were computed for (see _layout_key).
var _placed_for: Variant = null
var _squares := {}
## Per kind: the part of the square the miniature stands in (below the
## caption, above the buttons).
var _mini_rects := {}
## Per kind: the turning footprint's diameter and the height on the screen
## (tilted, the pedestal included) in mini units, and the lift (mini units) that centres it.
var _fit := {}
var _lift := {}
var _acts := true
var _hover := ""


func _init() -> void:
	name = "PiecePalette"
	mouse_filter = Control.MOUSE_FILTER_STOP     # clicks on the bar do not reach the field
	process_priority = 200                       # after the editor's layout of the frame
	loop_side_btn = _side_button(_on_loop_side)
	loop_menu = _menu(PieceTiles.loop_sizes(), tiles.loop_r, "RADIUS %d M")
	loop_menu.item_selected.connect(_on_loop)
	cork_side_btn = _side_button(_on_cork_side)
	cork_menu = _menu(PieceTiles.cork_sizes(), tiles.cork_len, "LENGTH %d M")
	cork_menu.item_selected.connect(_on_cork)
	bridge_menu = _menu(PieceTiles.bridge_sizes(), tiles.bridge_len, "LENGTH %d M")
	bridge_menu.item_selected.connect(_on_bridge)
	_side_texts()


## A dropdown of sizes (metres), the current one selected. Its clicks stay
## with it (no placing, nothing in the field).
func _menu(sizes: Array, current: float, label: String) -> OptionButton:
	var m := OptionButton.new()
	m.focus_mode = Control.FOCUS_NONE
	m.add_theme_font_size_override("font_size", BUTTON_FONT)
	m.fit_to_longest_item = false     # the tile sets its width
	m.clip_text = true
	for s in sizes:
		m.add_item(_size_text(label, s))
	m.select(maxi(0, sizes.find(current)))
	add_child(m)
	return m


## The left / right button of a tile.
func _side_button(action: Callable) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", BUTTON_FONT)
	b.clip_text = true
	b.pressed.connect(action)
	add_child(b)
	return b


## The side buttons show the side chosen.
func _side_texts() -> void:
	loop_side_btn.text = Lang.t("LEFT") if tiles.loop_side < 0 else Lang.t("RIGHT")
	cork_side_btn.text = Lang.t("LEFT") if tiles.cork_side < 0 else Lang.t("RIGHT")


## The text of a dropdown entry (literal keys, so the translation check finds them).
static func _size_text(label: String, s: float) -> String:
	if label == "RADIUS %d M":
		return Lang.t("RADIUS %d M") % roundi(s)
	return Lang.t("LENGTH %d M") % roundi(s)


## The caption of a tile.
static func _caption(kind: String) -> String:
	match kind:
		"loop":
			return Lang.t("LOOP")
		"cork":
			return Lang.t("CORKSCREW")
		"bridge":
			return Lang.t("DRAWBRIDGE")
	return Lang.t("TRACK / CURVE")


## Builds the miniatures on the view's camera (desktop) or dome (VR).
func setup(v: EditorView) -> void:
	view = v
	_anchor = v.dome if v.dome != null else v.camera
	for kind in PieceTiles.KINDS:
		_make(kind)


## Builds the miniature of kind (once; again only when its side or size changes).
func _make(kind: String) -> void:
	var mini := PieceMini.build(tiles.pieces(kind), 1.0, PieceTiles.lead_out(kind))
	mini.name = "Mini_" + kind
	_on_top(mini)
	var e := mini.extent()
	var pedestal := PieceMini.BASE * mini.body.scale.x     # the support walls below the deck
	# seen tilted by TILT (and turning about the vertical): the height on the screen is the
	# deck's height plus the footprint's diagonal leaning into the depth
	var diag := Vector2(e.size.x, e.size.z).length()
	var shown := (e.size.y + pedestal) * cos(TILT) + diag * sin(TILT)
	_fit[kind] = Vector2(diag, shown)
	mini.rest_yaw = REST_YAW[kind]
	mini.body.rotation.y = mini.rest_yaw
	_lift[kind] = pedestal * 0.5
	mini.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_anchor.add_child(mini)
	minis[kind] = mini
	_dim(mini)
	_placed_for = null     # its local transform is set on the next frame


## Throws the miniatures of kinds away and builds them anew (a side or size changed).
func _rebuild(kinds: Array) -> void:
	for kind in kinds:
		var old: PieceMini = minis.get(kind)
		if old != null:
			if old.is_inside_tree():
				old.get_parent().remove_child(old)
				old.queue_free()
			else:
				old.free()
		if _anchor != null:
			_make(kind)


func _on_loop(i: int) -> void:
	tiles.loop_r = PieceTiles.loop_sizes()[i]
	_rebuild(["loop"])


func _on_cork(i: int) -> void:
	tiles.cork_len = PieceTiles.cork_sizes()[i]
	_rebuild(["cork"])


func _on_bridge(i: int) -> void:
	tiles.bridge_len = PieceTiles.bridge_sizes()[i]
	_rebuild(["bridge"])


func _on_loop_side() -> void:
	tiles.loop_side = -tiles.loop_side
	_side_texts()
	_rebuild(["loop"])


func _on_cork_side() -> void:
	tiles.cork_side = -tiles.cork_side
	_side_texts()
	_rebuild(["cork"])


## The point on the sphere point's ray from the sphere's centre where a
## miniature stands (MINI_DEPTH_FACTOR of the radius): the pointer over a tile.
static func mini_point(centre: Vector3, sphere_pt: Vector3) -> Vector3:
	return centre + (sphere_pt - centre) * MINI_DEPTH_FACTOR


## The side of a square in r: four squares and the gaps fit.
func _layout_side(r: Rect2) -> float:
	return maxf(0.0, minf(r.size.x, (r.size.y - 3.0 * GAP) / 4.0))


## The buttons inside the tile of kind, left to right.
func buttons(kind: String) -> Array:
	match kind:
		"loop":
			return [loop_side_btn, loop_menu]
		"cork":
			return [cork_side_btn, cork_menu]
		"bridge":
			return [bridge_menu]
	return []


## Lays the tiles out top-down in r (one column of squares; the buttons of a
## tile in a row at its bottom, the side button the narrower one).
func place_in(r: Rect2) -> void:
	if r == _rect:
		return
	_rect = r
	position = r.position
	size = r.size
	var s := _layout_side(r)
	var x := r.position.x + (r.size.x - s) * 0.5
	var y := r.position.y
	for kind in PieceTiles.KINDS:
		var sq := Rect2(x, y, s, s)
		_squares[kind] = sq
		var btns := buttons(kind)
		var bottom := PAD + (DROP_H + PAD if not btns.is_empty() else 0.0)
		_mini_rects[kind] = Rect2(x, y + CAPTION_H, s, maxf(0.0, s - CAPTION_H - bottom))
		var bx := x + PAD
		var by := y + s - PAD - DROP_H
		var free_w := maxf(0.0, s - PAD * float(btns.size() + 1))
		for b in btns:
			var w := free_w if btns.size() == 1 else (free_w * 0.66 if b is OptionButton else free_w * 0.34)
			(b as Control).position = Vector2(bx, by) - r.position
			(b as Control).size = Vector2(w, DROP_H)
			bx += w + PAD
		y += s + GAP
	queue_redraw()


## The square of a tile (viewport pixels).
func tile_rect(kind: String) -> Rect2:
	return _squares.get(kind, Rect2())


## The part of a tile's square its miniature stands in (viewport pixels).
func mini_rect(kind: String) -> Rect2:
	return _mini_rects.get(kind, Rect2())


## The tile at pos, "" if none (and over one of its buttons: those are
## controls; and under an open dropdown list - in VR the pointer sits at the
## miniatures' depth over it).
func tile_at(pos: Vector2) -> String:
	if _list_at(pos):
		return ""
	for kind in PieceTiles.KINDS:
		if (_squares.get(kind, Rect2()) as Rect2).has_point(pos):
			for b in buttons(kind):
				if (b as Control).visible and Rect2((b as Control).position + position, (b as Control).size).has_point(pos):
					return ""
			return kind
	return ""


## Whether pos is on the bar (an open dropdown list is an embedded window: ui_at sees it).
func covers(pos: Vector2) -> bool:
	return visible and _rect.has_point(pos)


## The tile under the mouse ("" if none).
func hovered() -> String:
	return _hover


## Tiles act (an open end) or are drawn dimmed.
func set_acts(on: bool) -> void:
	if on == _acts:
		return
	_acts = on
	modulate.a = 1.0 if on else DIM_ALPHA
	for kind in minis:
		_dim(minis[kind])
	queue_redraw()


## Fades and darkens a miniature while the tiles do not act (the road's own
## material by its instance uniform "fade", others by the instance's transparency).
func _dim(mini: PieceMini) -> void:
	var fade := 0.0 if _acts else DIM_FADE
	for gi in _geometry(mini):
		var mi := gi as MeshInstance3D
		var m: Material = mi.get_active_material(0) if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0 else null
		if m is ShaderMaterial and (m as ShaderMaterial).shader == _on_top_shader:
			(gi as GeometryInstance3D).set_instance_shader_parameter("fade", fade)
		else:
			(gi as GeometryInstance3D).transparency = fade


## Where the miniature of kind stands in the world (its body centred there;
## the pedestal lift comes on top): local_spot on the camera / the dome.
func mini_spot(kind: String) -> Transform3D:
	var anchor: Node3D = _anchor if _anchor != null else (view.dome if view.dome != null else view.camera)
	return EditorView._xf(anchor) * local_spot(kind)


## Where the miniature of kind stands, local to the camera (desktop) or the
## dome (VR), its body centred there: desktop on the ray through the tile's centre,
## DESK_DEPTH in front of the camera, facing it (squashed against the slant
## of the image plane off the window's middle); VR in the tile's direction from the
## sphere's centre at MINI_DEPTH_FACTOR of its radius, facing the centre.
## The tile's miniature part (mini_rect) is the reference: its centre, and
## scaled (_pixels) so the turning miniature fills it; leaning back by TILT.
func local_spot(kind: String) -> Transform3D:
	var mr: Rect2 = _mini_rects.get(kind, Rect2())
	var c := mr.get_center()
	var px := _pixels(kind)
	if view.dome == null:
		var cam := view.camera
		if not cam.is_inside_tree():
			return Transform3D.IDENTITY      # no viewport yet (as _layout_key)
		var dir := cam.project_local_ray_normal(c)
		var at := dir * DESK_DEPTH
		# Facing the ray, as if the camera looked straight at it. Off the
		# window's middle (angle a) the image plane is slanted to the ray, so
		# the image comes out stretched by 1 / cos(a) towards the middle
		# (about 1.5 times at the right edge): the miniature is squashed by
		# cos(a) along that direction to make up for it. Across, a pixel
		# covers pixel_metres * cos(a) there (the depth along the view).
		var ca := dir.dot(Vector3.FORWARD)
		var h := cam.get_viewport().get_visible_rect().size.y
		var k := px * HeightRibbon.metres_per_pixels(1.0, DESK_DEPTH, cam.fov, h) * ca
		var b := Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.RIGHT, TILT)
		var rad := Vector3.FORWARD - dir * ca
		if rad.length_squared() > 1e-8:
			rad = rad.normalized()
			var squash := func(v: Vector3) -> Vector3: return v + rad * (rad.dot(v) * (ca - 1.0))
			b = Basis(squash.call(b.x), squash.call(b.y), squash.call(b.z))
		return Transform3D(b, at).scaled_local(Vector3.ONE * k)
	var d := view._dir(c)
	var depth := view.radius * MINI_DEPTH_FACTOR
	var kv := px * deg_to_rad(view.deg_per_px) * depth
	var b := Basis.looking_at(d, Vector3.UP) * Basis(Vector3.RIGHT, TILT)
	return Transform3D(b, d * depth).scaled_local(Vector3.ONE * kv)


## Screen pixels of one mini unit: the largest scale at which the turning
## footprint fits the part's width and the tilted height its height.
func _pixels(kind: String) -> float:
	var mr: Rect2 = _mini_rects.get(kind, Rect2())
	var f: Vector2 = _fit.get(kind, Vector2.ONE)
	return minf(mr.size.x * FILL_W / maxf(f.x, 0.001), mr.size.y * FILL_H / maxf(f.y, 0.001))


## What the local transforms depend on: the layout, the window size and the
## camera's projection (desktop) or the sphere's pixel angle (VR).
func _layout_key() -> Array:
	if view.dome != null:
		return [_rect, view.radius, view.deg_per_px, view.size_px]
	var cam := view.camera
	var vs := cam.get_viewport().get_visible_rect().size if cam.is_inside_tree() else Vector2.ZERO
	return [_rect, vs, cam.fov, cam.projection, cam.size, cam.keep_aspect]


## Sets each miniature's local transform (with its pedestal lift).
func _place_minis() -> void:
	for kind in minis:
		(minis[kind] as PieceMini).transform = local_spot(kind) * Transform3D(Basis.IDENTITY, Vector3(0, _lift[kind], 0))


func _process(dt: float) -> void:
	if view == null:
		return
	var key := _layout_key()
	if key != _placed_for:
		_placed_for = key
		_place_minis()
	var shown := is_visible_in_tree()
	for kind in minis:
		var mini: PieceMini = minis[kind]
		mini.visible = shown and not _under_list(kind)
		if mini.visible:
			mini.spin(dt, kind == _hover)


## Whether an open dropdown list covers pos.
func _list_at(pos: Vector2) -> bool:
	for m in [loop_menu, cork_menu, bridge_menu]:
		if m == null:
			continue
		var pop: PopupMenu = (m as OptionButton).get_popup()
		if pop.visible and Rect2(Vector2(pop.position), Vector2(pop.size)).has_point(pos):
			return true
	return false


## Whether an open dropdown list lies over the tile (in VR the miniature would
## be drawn over it).
func _under_list(kind: String) -> bool:
	for m in [loop_menu, cork_menu, bridge_menu]:
		var pop: PopupMenu = (m as OptionButton).get_popup()
		if pop.visible and Rect2(Vector2(pop.position), Vector2(pop.size)).intersects(_squares.get(kind, Rect2())):
			return true
	return false


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_set_hover(tile_at((event as InputEventMouseMotion).position + position))
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var kind := tile_at(mb.position + position)
			if kind != "":
				tile_pressed.emit(kind)
		accept_event()


func _exit_tree() -> void:
	for mini in minis.values():
		if is_instance_valid(mini):
			mini.queue_free()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_set_hover("")


func _set_hover(kind: String) -> void:
	if kind != _hover:
		_hover = kind
		queue_redraw()


## Frames and captions; the inside of a square stays clear for the miniature.
## The track / curve tile is always lit, the others while the mouse is over them.
func _draw() -> void:
	var font := get_theme_default_font()
	for kind in PieceTiles.KINDS:
		var sq: Rect2 = _squares.get(kind, Rect2())
		if not sq.has_area():
			continue
		var local := Rect2(sq.position - position, sq.size)
		var lit: bool = kind == "track" or kind == _hover
		draw_rect(local, LIT_COLOR if lit else FRAME_COLOR, false, 3.0 if lit else 1.5)
		var at := local.position + Vector2(0, CAPTION_SIZE + 4)
		draw_string_outline(font, at, _caption(kind), HORIZONTAL_ALIGNMENT_CENTER, local.size.x, CAPTION_SIZE, 4, Color(0, 0, 0, 0.8))
		draw_string(font, at, _caption(kind), HORIZONTAL_ALIGNMENT_CENTER, local.size.x, CAPTION_SIZE, Color.WHITE)


## The geometry below n.
static func _geometry(n: Node) -> Array:
	var out := []
	for ch in n.get_children():
		if ch is GeometryInstance3D:
			out.append(ch)
		out.append_array(_geometry(ch))
	return out


## Puts the miniature's materials into the transparent pass after the VR
## screen sphere: the road's own (opaque) material becomes a copy that is
## drawn there with alpha 1 and still writes and tests depth (the miniature
## hides its own far side); see-through parts come after it.
static func _on_top(mini: PieceMini) -> void:
	for gi in _geometry(mini):
		var g := gi as GeometryInstance3D
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if g.material_override != null:
			g.material_override = _on_top_material(g.material_override)
		elif g is MeshInstance3D and (g as MeshInstance3D).mesh != null:
			var mi := g as MeshInstance3D
			for s in mi.mesh.get_surface_count():
				var m := mi.get_active_material(s)
				if m != null:
					mi.set_surface_override_material(s, _on_top_material(m))


static func _on_top_material(m: Material) -> Material:
	if m == MeshKit.material():
		if _on_top_shader == null:
			_on_top_shader = Shader.new()
			_on_top_shader.code = MeshKit.SHADER \
				.replace("render_mode cull_disabled,", "render_mode blend_mix, depth_draw_always, cull_disabled,") \
				.replace("varying vec3 v_albedo;", "varying vec3 v_albedo;\ninstance uniform float fade = 0.0;") \
				.replace("ALBEDO = v_albedo;", "ALBEDO = v_albedo * (1.0 - 0.5 * fade);") \
				.replace("SPECULAR = 0.0;", "SPECULAR = 0.0;\n\tALPHA = 1.0 - fade;")
		var top := ShaderMaterial.new()
		top.shader = _on_top_shader
		top.render_priority = MINI_PRIORITY
		return top
	var d := m.duplicate() as Material
	if d is BaseMaterial3D and (d as BaseMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		(d as BaseMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		(d as BaseMaterial3D).depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
		d.render_priority = MINI_PRIORITY
	else:
		d.render_priority = MINI_PRIORITY + 1
	return d
