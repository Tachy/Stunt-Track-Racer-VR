class_name TrackEditorModel
extends RefCounted
## Plan-view logic of the track editor (no UI, no autoloads: tested
## headless). A chain of catalogue pieces from a start pose; the piece that
## best fits the mouse; automatic run-out straights where the banking
## changes; the solver that closes the lap exactly. Pieces use the
## TrackLibrary format, so a closed layout is a drivable track.
## Plan coordinates: x = world x, y = world z (TrackPath convention).

const ANGLES := [30, 45, 60, 90, 120]
const RADII := [40, 55, 75, 100]
## Banking from the radius (deg), tight curves steep. Left curves bank the
## other way (negative), as in the league tracks.
const BANK_BY_RADIUS := {40: 36.0, 55: 30.0, 75: 24.0, 100: 18.0}
const GRID := 5.0
## The lines of the ground grid; straights along its axes end exactly on one
## when the mouse is within GRID_PULL of it.
const GRID_LINES := 50.0
const GRID_PULL := 2.5
const MIN_STRAIGHT := 10.0
## Run-out straight for a full change of banking (+36 -> -36 deg); smaller
## changes get a share of it (at least MIN_STRAIGHT).
const TRANSITION_FULL := 40.0
## Straight between two loops shifted to opposite sides: back to back they
## would run through each other.
const LOOP_GAP := 30.0
## Loop radius (the piece's "r", set in the height stage): range and step.
const LOOP_R_MIN := 8.0
const LOOP_R_MAX := 30.0
const LOOP_R_STEP := 0.5
## Mouse this near the start: the closing pieces are offered.
const CLOSE_RADIUS := 60.0
## Curves of the radius of the latest curve win by this much (m, default of
## candidate()): the ends of flat curves with different radii lie only a few
## metres apart. The editor scales it with the zoom.
const RADIUS_STICK := 10.0
const DEFAULT_BASE := 6.0
## Cursor keys move marked pieces by GRID; with no fit there, up to this many
## steps on.
const NUDGE_STEPS := 20

var start := Vector2.ZERO
var has_start := false
## Zero until the first straight (which fixes the direction) is placed.
var start_dir := Vector2.ZERO
## TrackLibrary piece dicts; "g" = placement group (one click: the piece and
## its automatic run-out), "auto" = run-out added by the editor.
var pieces: Array = []
var closed := false
var _next_group := 0
## Height of the start and of the end of the lap (track "base"), the free
## points of the height profile ([x, h, corner], see TrackPath "heights") and
## the lap's profile.
var base := DEFAULT_BASE
var heights: Array = []
## Waves on one edge of the road ([x, side, h], see TrackPath "waves"),
## sorted by x.
var waves: Array = []
## An official track (TrackLibrary, server/official): its id ("" for an
## own track) and the rest of its definition - name, theme, boost values,
## division - kept as they are (to_def).
var official := ""
var meta: Dictionary = {}
## Gap cut into a closed lap (cut()): `pieces` is the part from the start to
## the gap, `tail` the part after it, starting at the pose tail_pos/tail_dir
## (the anchor the gap is closed to). _cut: what joining the gap needs
## ("heights"/"waves": the profile points after the gap, x from the anchor).
var tail: Array = []
var tail_pos := Vector2.ZERO
var tail_dir := Vector2.ZERO
var _cut: Dictionary = {}
## One undo history for everything (record(), undo(), redo()): snapshots of
## the whole editable state, oldest first.
const HISTORY_MAX := 200
var _history: Array = []
var _redo_list: Array = []
var _drag_from: Dictionary = {}     # state before a running drag ({}: none; begin_drag())
## crossings() of the layout with this hash.
var _crossings := PackedVector2Array()
var _crossings_key := -1


# --- geometry (mirrors TrackPath._layout) ------------------------------------------

static func is_curve(p: Dictionary) -> bool:
	return p.get("t", "S") == "L" or p.get("t", "S") == "R"


## Pose after piece p from (pos, dir): [pos, dir].
static func advance(pos: Vector2, dir: Vector2, p: Dictionary) -> Array:
	var t: String = p.get("t", "S")
	if t == "S":
		return [pos + dir * float(p.get("l", 40.0)), dir]
	if t == "K":
		return [pos + dir * float(p.get("l", Corkscrew.L_DEFAULT)) + dir.rotated(PI * 0.5) * float(p.get("side", 1)) * Corkscrew.SHIFT, dir]
	if t == "O":
		return [pos + dir.rotated(PI * 0.5) * float(p.get("side", 1)) * TrackPath.LOOP_SHIFT, dir]
	var r := float(p.get("r", TrackPath.DEFAULT_RADIUS))
	var a := deg_to_rad(float(p.get("a", 90.0)))
	var sgn := 1.0 if t == "R" else -1.0
	var c := pos + dir.rotated(PI * 0.5) * r * sgn
	return [c + (pos - c).rotated(sgn * a), dir.rotated(sgn * a)]


## Points along piece p (about every `step` m), including both ends. joined:
## the shape of a corkscrew next to others (shape_of); null: on its own.
static func sample(pos: Vector2, dir: Vector2, p: Dictionary, step := 2.0, joined: Corkscrew = null) -> PackedVector2Array:
	var out := PackedVector2Array()
	var t: String = p.get("t", "S")
	if t == "S":
		var l := float(p.get("l", 40.0))
		var m := maxi(1, ceili(l / step))
		for k in m + 1:
			out.append(pos + dir * l * float(k) / m)
		return out
	if t == "K":
		var run := float(p.get("l", Corkscrew.L_DEFAULT))
		var mk := maxi(8, ceili(run / step))
		var shape := joined if joined != null else Corkscrew.shape(run)
		for k in mk + 1:
			var at := shape.point(float(k) / mk, float(p.get("side", 1)))
			out.append(pos + dir * at.x + dir.rotated(PI * 0.5) * at.z)
		return out
	if t == "O":
		var side := float(p.get("side", 1))
		for k in 41:
			var u := k / 40.0
			var fwd := loop_radius(p) * sin(TAU * u)
			var off := side * TrackPath.LOOP_SHIFT * (1.0 - cos(PI * u)) * 0.5
			out.append(pos + dir * fwd + dir.rotated(PI * 0.5) * off)
		return out
	var r := float(p.get("r", TrackPath.DEFAULT_RADIUS))
	var a := deg_to_rad(float(p.get("a", 90.0)))
	var sgn := 1.0 if t == "R" else -1.0
	var c := pos + dir.rotated(PI * 0.5) * r * sgn
	var m2 := maxi(2, ceili(r * a / step))
	for k in m2 + 1:
		out.append(c + (pos - c).rotated(sgn * a * float(k) / m2))
	return out


## The shape of piece k of the lap if it is a corkscrew (it turns on into one
## next to it), else null.
func shape_of(k: int) -> Corkscrew:
	return Corkscrew.of(pieces, k, closed) if pieces[k].get("t", "S") == "K" else null


static func piece_length(p: Dictionary) -> float:
	var t: String = p.get("t", "S")
	if t == "S":
		return float(p.get("l", 40.0))
	if t == "K":
		return Corkscrew.shape(float(p.get("l", Corkscrew.L_DEFAULT))).way
	if t == "O":
		return 2.0 * PI * loop_radius(p)
	return float(p.get("r", TrackPath.DEFAULT_RADIUS)) * deg_to_rad(float(p.get("a", 90.0)))


## Radius of loop piece p (TrackPath.LOOP_RADIUS unless set).
static func loop_radius(p: Dictionary) -> float:
	return float(p.get("r", TrackPath.LOOP_RADIUS))


static func bank_for(t: String, radius: int) -> float:
	var b: float = BANK_BY_RADIUS.get(radius, 30.0)
	return b if t == "R" else -b


static func curve(t: String, angle: int, radius: int) -> Dictionary:
	return {"t": t, "r": radius, "a": angle, "bank": bank_for(t, radius)}


static func straight(l: float) -> Dictionary:
	return {"t": "S", "l": l}


static func snap(l: float) -> float:
	return maxf(MIN_STRAIGHT, roundf(l / GRID) * GRID)


## Length of a straight from pos along dir with the mouse `along` ahead: in
## GRID steps; along an axis of the ground grid up to a grid line near the
## mouse (after diagonal pieces pos lies off the grid, and with GRID steps
## alone every further end would too).
static func straight_length(pos: Vector2, dir: Vector2, along: float) -> float:
	var x_axis := absf(dir.x) > absf(dir.y)
	if absf(dir.y if x_axis else dir.x) < 0.001:
		var from := pos.x if x_axis else pos.y
		var s := signf(dir.x if x_axis else dir.y)
		var l := (roundf((from + s * along) / GRID_LINES) * GRID_LINES - from) * s
		if absf(l - along) <= GRID_PULL and l >= MIN_STRAIGHT:
			return l
	return snap(along)


## Length of the run-out straight needed between `last` and `next` (0 = none):
## between curves banked differently. Loops and corkscrews join anything
## directly (but see LOOP_GAP).
static func transition_length(last: Dictionary, next: Dictionary) -> float:
	if last.is_empty():
		return 0.0
	if next.get("t", "S") == "O" and last.get("t", "S") == "O":
		return LOOP_GAP if int(next.get("side", 1)) != int(last.get("side", 1)) else 0.0
	if not is_curve(next) or not is_curve(last):
		return 0.0
	var change := absf(float(last.get("bank", 0.0)) - float(next.get("bank", 0.0)))
	if change < 0.5:
		return 0.0
	return snap(TRANSITION_FULL * change / 72.0)


# --- state ---------------------------------------------------------------------------

func end_pose() -> Array:
	var pos := start
	var dir := start_dir
	for p in pieces:
		var e := advance(pos, dir, p)
		pos = e[0]
		dir = e[1]
	return [pos, dir]


## The piece the next one follows (with the head of a gap empty: the end of
## the lap, i.e. of the tail).
func last_piece() -> Dictionary:
	if not pieces.is_empty():
		return pieces[-1]
	return tail[-1] if not tail.is_empty() else {}


func total_length() -> float:
	var l := 0.0
	for p in pieces + tail:
		l += piece_length(p)
	return l


## The pieces one click would add for `next`: an automatic run-out (if the
## banking changes) and the piece itself.
func group_for(next: Dictionary, after: Dictionary = {}) -> Array:
	return group_after(next, after if not after.is_empty() else last_piece())


## `next` preceded by the automatic run-out that follows from `last` (if any).
static func group_after(next: Dictionary, last: Dictionary) -> Array:
	var g := []
	var tl := transition_length(last, next)
	if tl > 0.0:
		var s := straight(tl)
		s["auto"] = true
		g.append(s)
	g.append(next)
	return g


## `group` with its curve (last piece) stepped `d_angle` places through ANGLES
## and `d_radius` places through RADII (clamped), run-out recomputed after
## `after`. A group that does not end in a curve comes back unchanged.
static func stepped(group: Array, d_angle: int, d_radius: int, after: Dictionary) -> Array:
	if group.is_empty() or not is_curve(group[-1]):
		return group
	var c: Dictionary = group[-1]
	var ia := clampi(ANGLES.find(int(c["a"])) + d_angle, 0, ANGLES.size() - 1)
	var ir := clampi(RADII.find(int(c["r"])) + d_radius, 0, RADII.size() - 1)
	return group_after(curve(str(c["t"]), ANGLES[ia], RADII[ir]), after)


func set_start(p: Vector2) -> void:
	record()
	start = p
	has_start = true
	start_dir = Vector2.ZERO
	pieces.clear()
	closed = false


## Before the first straight: direction (axis only) and length from the mouse.
func first_straight_for(mouse: Vector2) -> Array:
	var d := mouse - start
	if d.length() < 1.0:
		return []
	var dir := Vector2(signf(d.x), 0.0) if absf(d.x) >= absf(d.y) else Vector2(0.0, signf(d.y))
	return [dir, straight_length(start, dir, absf(d.dot(dir)))]


## Best group of pieces for the mouse point: [] if nothing fits. stick: the
## head start (m) of curves with the radius of the latest curve.
func candidate(mouse: Vector2, stick := RADIUS_STICK) -> Array:
	if not has_start or closed:
		return []
	if start_dir == Vector2.ZERO:
		var f := first_straight_for(mouse)
		return [straight(f[1])] if not f.is_empty() else []
	var e := end_pose()
	var pos: Vector2 = e[0]
	var dir: Vector2 = e[1]
	# the mouse marks where the piece ends: the curve whose end is nearest
	# (by the exit direction alone, curves of one angle and different radii
	# all point the same way and the wide ones were hardly ever chosen);
	# the radius of the latest curve is kept unless the mouse clearly asks
	# for another one
	var keep := 0
	for i in range(pieces.size() - 1, -1, -1):
		if is_curve(pieces[i]):
			keep = int(pieces[i]["r"])
			break
	var best := []
	var best_err := INF
	var best_dist := INF
	for t in ["L", "R"]:
		for a in ANGLES:
			for r in RADII:
				var g := group_for(curve(t, a, r))
				var pe := pos
				var de := dir
				for p in g:
					var adv := advance(pe, de, p)
					pe = adv[0]
					de = adv[1]
				var dist := pe.distance_to(mouse)
				var err := dist + (stick if keep != 0 and r != keep else 0.0)
				if err < best_err:
					best_err = err
					best_dist = dist
					best = g
	# straight on: its length follows the mouse, so only the sideways
	# distance counts
	var along := (mouse - pos).dot(dir)
	if along > 0.0 and absf(dir.cross(mouse - pos)) <= best_dist:
		return [straight(straight_length(pos, dir, along))]
	return best


## Places a group (from candidate() / closing_group() / loop_group() ...).
func place(group: Array, closes := false, rec := true) -> void:
	if group.is_empty():
		return
	if rec:
		record()
	for p in group:
		var q: Dictionary = p.duplicate()
		q["g"] = _next_group
		pieces.append(q)
	_next_group += 1
	if closes:
		if not _cut.is_empty():
			_join()
		closed = true


## The first straight fixes the direction too.
func place_first(mouse: Vector2) -> void:
	var f := first_straight_for(mouse)
	if f.is_empty():
		return
	record()
	start_dir = f[0]
	place([straight(f[1])], false, false)


## A loop (with the straight before it if needed), to the left or right.
## The radius is stored only when it differs from the default.
func loop_group(side: int, radius := TrackPath.LOOP_RADIUS) -> Array:
	var p := {"t": "O", "side": side}
	if not is_equal_approx(radius, TrackPath.LOOP_RADIUS):
		p["r"] = radius
	return group_for(p)


## A corkscrew to the left or right, as long as the mouse is ahead.
func corkscrew_group(side: int, mouse: Vector2) -> Array:
	var e := end_pose()
	return corkscrew_group_len(side, (mouse - (e[0] as Vector2)).dot(e[1]))


## A corkscrew of the given length (snapped and clamped), to the left or right.
func corkscrew_group_len(side: int, length: float) -> Array:
	return group_for({"t": "K", "side": side,
		"l": clampf(snappedf(length, Corkscrew.L_STEP), Corkscrew.L_MIN, Corkscrew.L_MAX)})


## The state an undo step brings back (deep copies).
func _state() -> Dictionary:
	return {"start": start, "start_dir": start_dir, "has_start": has_start, "closed": closed,
		"base": base, "pieces": pieces.duplicate(true), "heights": heights.duplicate(true),
		"waves": waves.duplicate(true), "tail": tail.duplicate(true), "tail_pos": tail_pos,
		"tail_dir": tail_dir, "_cut": _cut.duplicate(true), "_next_group": _next_group,
		"official": official, "meta": meta.duplicate(true)}


func _restore(s: Dictionary) -> void:
	start = s["start"]
	start_dir = s["start_dir"]
	has_start = s["has_start"]
	closed = s["closed"]
	base = s["base"]
	pieces = (s["pieces"] as Array).duplicate(true)
	heights = (s["heights"] as Array).duplicate(true)
	waves = (s["waves"] as Array).duplicate(true)
	tail = (s["tail"] as Array).duplicate(true)
	tail_pos = s["tail_pos"]
	tail_dir = s["tail_dir"]
	_cut = (s["_cut"] as Dictionary).duplicate(true)
	_next_group = s["_next_group"]
	official = s["official"]
	meta = (s["meta"] as Dictionary).duplicate(true)


## Takes a snapshot of the state before an edit (every mutator does this
## itself; a drag calls begin_drag() instead and then edits with
## record := false). A new edit drops what could be redone.
func record() -> void:
	_commit_drag()
	_push_history(_state())


func _push_history(s: Dictionary) -> void:
	_history.append(s)
	if _history.size() > HISTORY_MAX:
		_history.pop_front()
	_redo_list.clear()


## A drag (a height point, a wave, a hold point) begins: the state before it
## is kept aside and becomes one undo step only once the drag changed
## something - at end_drag(), or before the next edit, undo or redo. A press
## without a change leaves the history (and what could be redone) alone.
func begin_drag() -> void:
	_commit_drag()
	_drag_from = _state()


## The drag is over (see begin_drag()).
func end_drag() -> void:
	_commit_drag()


func _commit_drag() -> void:
	if _drag_from.is_empty():
		return
	var s := _drag_from
	_drag_from = {}
	if s != _state():
		_push_history(s)


## Takes the last edit back (Esc, Ctrl+Z); false if there is none.
func undo() -> bool:
	_commit_drag()
	if _history.is_empty():
		return false
	_redo_list.append(_state())
	_restore(_history.pop_back())
	return true


## Does the last undone edit again (Ctrl+Y); false if there is none.
func redo() -> bool:
	_commit_drag()
	if _redo_list.is_empty():
		return false
	_history.append(_state())
	_restore(_redo_list.pop_back())
	return true


# --- cutting a gap into the lap ------------------------------------------------------

func has_gap() -> bool:
	return not tail.is_empty()


## Piece under the plan point w (-1 if none). Lap index: the head pieces
## 0 .. pieces.size()-1, then (gap open) the tail pieces after them.
func piece_at(w: Vector2) -> int:
	var pos := start
	var dir := start_dir
	var best := -1
	var best_d := TrackPath.ROAD_WIDTH
	for k in pieces.size():
		for q in sample(pos, dir, pieces[k], 2.0, shape_of(k)):
			var d := q.distance_to(w)
			if d < best_d:
				best_d = d
				best = k
		var e := advance(pos, dir, pieces[k])
		pos = e[0]
		dir = e[1]
	pos = tail_pos
	dir = tail_dir
	for j in tail.size():
		for q in sample(pos, dir, tail[j]):
			var d := q.distance_to(w)
			if d < best_d:
				best_d = d
				best = pieces.size() + j
		var e := advance(pos, dir, tail[j])
		pos = e[0]
		dir = e[1]
	return best


## First and last piece a click on piece k (lap index) marks: the piece with
## the automatic run-out placed along with it (not the rest of its placement
## group - the pieces closing a lap are one group, but each its own piece).
## The run-out lies before its piece, in a reversed lap after it. Never
## reaches across an open gap.
func group_range(k: int) -> Vector2i:
	var n := pieces.size()
	var all := pieces + tail
	var g = all[k].get("g", null)
	var r := Vector2i(k, k)
	if g == null:
		return r
	var auto: bool = all[k].get("auto", false)
	for nb in [k + 1, k - 1] if auto else [k - 1, k + 1]:
		if nb >= 0 and nb < all.size() and (not has_gap() or (nb < n) == (k < n)) \
				and all[nb].get("g", null) == g \
				and (not auto or not all[nb].get("auto", false)) and (auto or all[nb].get("auto", false)):
			r = Vector2i(mini(k, nb), maxi(k, nb))
			break
	return r


## Removes pieces first..last of the closed lap: the rest after them stays
## where it is (the tail), the gap is drawn anew from the end of the head
## and closed onto the tail like a lap onto its start. Profile points in the
## gap go, those after it move along with the tail. Not the whole lap.
func cut(first: int, last: int) -> bool:
	if not closed or not _cut.is_empty() or first < 0 or last >= pieces.size() or first > last \
			or (first == 0 and last == pieces.size() - 1):
		return false
	record()
	var x0 := piece_x(first)
	var x1 := piece_x(last + 1)
	var pos := start
	var dir := start_dir
	for k in last + 1:
		var e := advance(pos, dir, pieces[k])
		pos = e[0]
		dir = e[1]
	var head_h := []
	var tail_h := []
	for q in heights:
		var x := float(q[0])
		if x <= x0 + 0.01:
			head_h.append(q)
		elif x >= x1 - 0.01:
			var r: Array = q.duplicate()
			r[0] = x - x1
			tail_h.append(r)
	var head_w := []
	var tail_w := []
	for w in waves:
		var x := float(w[0])
		if x <= x0 + 0.01:
			head_w.append(w)
		elif x >= x1 - 0.01:
			var r: Array = w.duplicate()
			r[0] = x - x1
			tail_w.append(r)
	_cut = {"heights": tail_h, "waves": tail_w}
	waves = head_w
	tail = pieces.slice(last + 1)
	tail_pos = pos
	tail_dir = dir
	pieces = pieces.slice(0, first)
	heights = head_h
	closed = false
	return true


## Is the stretch first..last (lap index) next to an open gap: it ends at the
## head's end or starts at the tail's start, and does not reach across.
func next_to_gap(first: int, last: int) -> bool:
	var n := pieces.size()
	if not has_gap() or first < 0 or first > last or last >= n + tail.size():
		return false
	return last == n - 1 or first == n


## Widens the open gap by removing the stretch first..last next to it (lap
## index): head side - the pieces and the profile points / waves behind them
## go; tail side - the pieces go and the anchor moves on past them. False
## (nothing changed) if there is no gap, the stretch is not next to it or
## nothing would be left of the lap.
func widen(first: int, last: int) -> bool:
	if not next_to_gap(first, last):
		return false
	var n := pieces.size()
	var removed := last - first + 1
	if n + tail.size() - removed <= 0:
		return false
	record()
	if last == n - 1:
		var x0 := piece_x(first)
		heights = heights.filter(func(q): return float(q[0]) <= x0 + 0.01)
		waves = waves.filter(func(q): return float(q[0]) <= x0 + 0.01)
		pieces = pieces.slice(0, first)
		return true
	var count := last - n + 1
	var plen := 0.0
	var pos := tail_pos
	var dir := tail_dir
	for j in count:
		plen += profile_len(tail[j])
		var e := advance(pos, dir, tail[j])
		pos = e[0]
		dir = e[1]
	for key in ["heights", "waves"]:
		var rest := []
		for q in _cut.get(key, []):
			if float(q[0]) >= plen - 0.01:
				var r: Array = (q as Array).duplicate()
				r[0] = float(r[0]) - plen
				rest.append(r)
		_cut[key] = rest
	tail = tail.slice(count)
	tail_pos = pos
	tail_dir = dir
	return true


## Deletes the stretch first..last (lap index): in a closed lap it cuts a
## gap, next to an open gap it widens it. False elsewhere (also a new track).
func delete(first: int, last: int) -> bool:
	if closed:
		return cut(first, last)
	if has_gap():
		return widen(first, last)
	return false


## The gap is closed: the tail joins the head again (and its profile points
## follow it to its new place along the lap).
func _join() -> void:
	var x := profile_length()
	for q in _cut.get("heights", []):
		var r: Array = (q as Array).duplicate()
		r[0] = float(r[0]) + x
		heights.append(r)
	for w in _cut.get("waves", []):
		var r: Array = (w as Array).duplicate()
		r[0] = float(r[0]) + x
		waves.append(r)
	pieces.append_array(tail)
	tail.clear()
	_cut = {}
	_tidy_heights()
	_tidy_waves()


# --- closing the lap -----------------------------------------------------------------

## Where closing leads: the anchor of the gap, else the start ([pos, dir]).
func close_target() -> Array:
	return [tail_pos, tail_dir] if has_gap() else [start, start_dir]


## Pieces that lead exactly back onto the start (position and direction),
## or onto the anchor of a gap: one or two catalogue curves with straights
## before, between and after; two of those straights are solved for (any
## length), the shortest solution wins. [] if there is none.
func closing_group() -> Array:
	if closed or (pieces.size() < 2 and _cut.is_empty()):
		return []
	var e := end_pose()
	var tg := close_target()
	var g = _bridge(e[0], e[1], last_piece(), tg[0], tg[1], tail[0] if has_gap() else {})
	return g if g != null else []


## Pieces from the pose (p0, d0) after piece `last` exactly onto the pose
## (target, tdir) before piece `next` (empty: none): one straight, or one or
## two catalogue curves with straights before, between and after them (the
## shortest solution). first_min: least length of a straight at the start
## (0: none needed). [] if the poses already meet, null if nothing fits.
func _bridge(p0: Vector2, d0: Vector2, last: Dictionary, target: Vector2, tdir: Vector2,
		next: Dictionary, first_min := 0.0) -> Variant:
	var need := d0.angle_to(tdir)
	var best := []
	var best_len := INF
	# already in line with the target: one straight (or nothing)
	if absf(need) < 1e-3 and absf(d0.cross(target - p0)) < 0.05:
		var along := (target - p0).dot(d0)
		if absf(along) < 0.05 and first_min <= 0.0 and transition_length(last, next) <= 0.0:
			return []
		if along >= maxf(first_min, 0.05) - 0.01:
			return [straight(snappedf(along, 0.01))]
	var curves := []
	for t in ["L", "R"]:
		for a in ANGLES:
			for r in RADII:
				curves.append(curve(t, a, r))
	for c1 in curves:
		if _turn_matches(_turn(c1), need):
			_try_close([c1], p0, d0, last, target, next, first_min, best, best_len)
			if not best.is_empty():
				best_len = _group_length(best)
	for c1 in curves:
		for c2 in curves:
			if _turn_matches(_turn(c1) + _turn(c2), need):
				_try_close([c1, c2], p0, d0, last, target, next, first_min, best, best_len)
				if not best.is_empty():
					best_len = _group_length(best)
	return best if not best.is_empty() else null


static func _turn(c: Dictionary) -> float:
	return deg_to_rad(float(c["a"])) * (1.0 if c["t"] == "R" else -1.0)


static func _turn_matches(turn: float, need: float) -> bool:
	return absf(wrapf(turn - need, -PI, PI)) < 1e-3


static func _group_length(g: Array) -> float:
	var l := 0.0
	for p in g:
		l += piece_length(p)
	return l


## Curves cs with straight slots before / between / after them: every slot
## has its minimum (run-out rules); two slots get solved extra length so the
## chain ends on the target. Writes the shortest solution into best.
func _try_close(cs: Array, p0: Vector2, d0: Vector2, last: Dictionary, target: Vector2, next: Dictionary,
		first_min: float, best: Array, best_len: float) -> void:
	var slots := cs.size() + 1
	var mins := []
	mins.append(maxf(transition_length(last, cs[0]), first_min))
	for k in range(1, cs.size()):
		mins.append(transition_length(cs[k - 1], cs[k]))
	# the run-out into the piece after the target (a gap's tail, a moved stretch)
	mins.append(transition_length(cs[-1], next) if not next.is_empty() else 0.0)
	# direction of every slot and the end point with all slots at their minimum
	var dirs := []
	var pos := p0
	var dir := d0
	for k in slots:
		dirs.append(dir)
		pos += dir * float(mins[k])
		if k < cs.size():
			var adv := advance(pos, dir, cs[k])
			pos = adv[0]
			dir = adv[1]
	var gap: Vector2 = target - pos
	for i in slots:
		for j in range(i + 1, slots):
			var u: Vector2 = dirs[i]
			var v: Vector2 = dirs[j]
			var det := u.cross(v)
			if absf(det) < 1e-6:
				continue
			# x*u + y*v = gap
			var x := gap.cross(v) / det
			var y := u.cross(gap) / det
			# (a slot exactly at its minimum comes out a hair negative in
			# 32 bit: typical when a gap is closed with the pieces cut out)
			if x < -0.01 or y < -0.01:
				continue
			var lens := mins.duplicate()
			lens[i] = float(lens[i]) + maxf(x, 0.0)
			lens[j] = float(lens[j]) + maxf(y, 0.0)
			var g := []
			for k in slots:
				if float(lens[k]) > 0.01:
					g.append(straight(snappedf(float(lens[k]), 0.01)))
				if k < cs.size():
					g.append(cs[k])
			var l := _group_length(g)
			if l < best_len:
				best_len = l
				best.clear()
				best.append_array(g)


## Whether the mouse is near enough to the start (or a gap's anchor) to
## offer closing.
func near_target(mouse: Vector2) -> bool:
	return has_start and (not pieces.is_empty() or not _cut.is_empty()) \
		and mouse.distance_to(close_target()[0]) < CLOSE_RADIUS


# --- moving a stretch and the start line -------------------------------------------------

## Pose [pos, dir] at the start of every piece, and at the end of the last.
func poses() -> Array:
	var out := []
	var pos := start
	var dir := start_dir
	for p in pieces:
		out.append([pos, dir])
		var e := advance(pos, dir, p)
		pos = e[0]
		dir = e[1]
	out.append([pos, dir])
	return out


## A plain straight (no drawbridge): may be lengthened,
## shortened, split or joined.
static func _plain_straight(p: Dictionary) -> bool:
	return p.get("t", "S") == "S" and not p.get("bridge", false)


## The closed lap with pieces first..last moved by `offset` (plan, the
## pieces keep their direction), the gaps before and after them filled like
## a closing gap (closing_group()). A plain straight next to the stretch is
## solved anew with the gap (longer, shorter or gone) - not the one the
## start line stands on; the one before it only so that a straight stays at
## the start. {} if a gap cannot be filled, else
##   start, start_dir, pieces  the new lap (the moved pieces are the same
##                             dictionaries, the new ones new),
##   fill                      indices of the new pieces,
##   block                     first and last index of the moved pieces
##                             (x < 0: they run across the start),
##   remap                     [old straight, new straight or {}, from its end]
##                             for the profile points of the replaced straights.
func moved(first: int, last: int, offset: Vector2) -> Dictionary:
	var n := pieces.size()
	if not closed or first < 0 or last >= n or first > last or last - first + 1 >= n:
		return {}
	var ps := poses()
	var before := (first - 1 + n) % n
	var after := (last + 1) % n
	var outside := n - (last - first + 1)
	var take_b := after != 0 and _plain_straight(pieces[after]) and outside > 1
	var take_a := _plain_straight(pieces[before]) and outside - (1 if take_b else 0) > 1
	# the fixed part: f0 .. f1 (cyclic)
	var f0 := (after + 1) % n if take_b else after
	var f1 := (before - 1 + n) % n if take_a else before
	var fixed := []
	var k := f0
	while true:
		fixed.append(pieces[k])
		if k == f1:
			break
		k = (k + 1) % n
	var f1_end: Array = ps[f1 + 1]
	var blk_start: Vector2 = ps[first][0] + offset
	var blk_end: Vector2 = ps[last + 1][0] + offset
	var first_min := MIN_STRAIGHT if take_a and before == 0 else 0.0
	var gap_a = _bridge(f1_end[0], f1_end[1], pieces[f1], blk_start, ps[first][1], pieces[first], first_min)
	if gap_a == null:
		return {}
	var gap_b = _bridge(blk_end, ps[last + 1][1], pieces[last], ps[f0][0], ps[f0][1], pieces[f0])
	if gap_b == null:
		return {}
	# own copies (a solution may hold one curve twice)
	gap_a = gap_a.map(func(p): return p.duplicate())
	gap_b = gap_b.map(func(p): return p.duplicate())
	var block := pieces.slice(first, last + 1)
	var seq: Array = fixed + gap_a + block + gap_b
	var fill := {}
	for i in gap_a.size():
		fill[fixed.size() + i] = true
		gap_a[i]["g"] = _next_group
	for i in gap_b.size():
		fill[fixed.size() + gap_a.size() + block.size() + i] = true
		gap_b[i]["g"] = _next_group + 1
	# the start line: on the start straight, or (taken into the gap) on the
	# straight that begins the gap now
	var s0 := -1
	for i in seq.size():
		if is_same(seq[i], pieces[0]):
			s0 = i
	if s0 < 0:
		s0 = fixed.size()
	# the pose at the start of every piece of seq, from the fixed part's start
	var pos: Vector2 = ps[f0][0]
	var dir: Vector2 = ps[f0][1]
	for i in s0:
		var e := advance(pos, dir, seq[i])
		pos = e[0]
		dir = e[1]
	var out: Array = seq.slice(s0) + seq.slice(0, s0)
	var new_fill := []
	for i in fill:
		new_fill.append((int(i) - s0 + seq.size()) % seq.size())
	var b0: int = (fixed.size() + gap_a.size() - s0 + seq.size()) % seq.size()
	var b1: int = b0 + block.size() - 1
	var remap := []
	if take_a:
		remap.append([pieces[before], gap_a[0] if not gap_a.is_empty() and gap_a[0]["t"] == "S" else {}, false])
	if take_b:
		remap.append([pieces[after], gap_b[-1] if not gap_b.is_empty() and gap_b[-1]["t"] == "S" else {}, true])
	return {"start": pos, "start_dir": dir, "pieces": out, "fill": new_fill,
		"block": Vector2i(b0, b1) if b1 < out.size() else Vector2i(-1, -1), "remap": remap}


## Moves pieces first..last by offset (moved()); their profile points go
## along, those of a replaced straight stay where they are on the new one (as
## far as it is long). False if a gap cannot be filled.
func move_block(first: int, last: int, offset: Vector2) -> bool:
	var r := moved(first, last, offset)
	if r.is_empty():
		return false
	record()
	var bound := _bind_heights()
	var wbound := _bind_waves()
	for b in bound + wbound:
		for m in r["remap"]:
			if not is_same(b[0], m[0]):
				continue
			var nw: Dictionary = m[1]
			if nw.is_empty():
				b[0] = null
				continue
			var off := float(b[1])
			if m[2]:      # the straight after the stretch: its end stays put
				off = float(nw["l"]) - (float(m[0]["l"]) - off)
			b[0] = nw if off >= 0.5 and off <= float(nw["l"]) - 0.5 else null
			b[1] = off
	start = r["start"]
	start_dir = r["start_dir"]
	pieces = r["pieces"]
	_next_group += 2
	_place_heights(bound)
	_place_waves(wbound)
	return true


## Cursor keys: moves pieces first..last one GRID step in direction dir, or
## (no fit there) to the nearest step further on that fits, at most
## NUDGE_STEPS away. The moved() result (with "offset"), {} if none fits.
func nudge(first: int, last: int, dir: Vector2) -> Dictionary:
	for n in range(1, NUDGE_STEPS + 1):
		var off := dir * GRID * n
		var r := moved(first, last, off)
		if not r.is_empty():
			move_block(first, last, off)
			r["offset"] = off
			return r
	return {}


## Whether the start line may stand on piece k, o metres into it: on a plain
## straight, with at least MIN_STRAIGHT of it before (or none: its start)
## and after the line.
func _start_ok(k: int, o: float) -> bool:
	if k < 0 or k >= pieces.size() or not _plain_straight(pieces[k]):
		return false
	var l := float(pieces[k]["l"])
	if o < 0.01:
		return l >= MIN_STRAIGHT - 0.01
	return o >= MIN_STRAIGHT - 0.01 and o <= l - MIN_STRAIGHT + 0.01


## Where the start line would go for the plan point w: [piece, metres into
## it] on the nearest straight (whole metres; near an end: the end), [] if
## there is none at w.
func start_spot(w: Vector2) -> Array:
	var ps := poses()
	var best := []
	var best_d := TrackPath.ROAD_WIDTH
	for k in pieces.size():
		var p: Dictionary = pieces[k]
		if p.get("t", "S") != "S":
			continue
		var pos: Vector2 = ps[k][0]
		var dir: Vector2 = ps[k][1]
		var l := float(p["l"])
		var along := (w - pos).dot(dir)
		var d := absf(dir.cross(w - pos))
		if along < 0.0 or along > l or d >= best_d:
			continue
		var o := roundf(along)
		var spot := [k, o]
		if o < MIN_STRAIGHT:
			spot = [k, 0.0] if o < MIN_STRAIGHT * 0.5 else [k, MIN_STRAIGHT]
		elif o > l - MIN_STRAIGHT:
			spot = [(k + 1) % pieces.size(), 0.0] if o > l - MIN_STRAIGHT * 0.5 else [k, floorf(l - MIN_STRAIGHT)]
		if _start_ok(spot[0], spot[1]):
			best = spot
			best_d = d
	return best


## Plan pose [pos, dir] of a start_spot().
func spot_pose(spot: Array) -> Array:
	var pd: Array = poses()[spot[0]]
	return [pd[0] + pd[1] * float(spot[1]), pd[1]]


## Moves the start line to piece k, o metres into it (start_spot()): the
## straight there is split in two at the line, the two straights the line
## split before are one again. The height profile keeps its shape: the start
## height becomes the height there, the old start a free point (a plain point
## right at the new start becomes the start). False if not allowed there (or
## too near a profile point).
func move_start(k: int, o: float) -> bool:
	if not closed or not _start_ok(k, o) or (k == 0 and o < 0.01):
		return false
	var x_new := piece_x(k) + o
	var pts := points()
	var h_new := HeightSpline.height(pts, x_new)
	var on := -1
	for i in range(1, pts.size() - 1):
		var dx := absf(float(pts[i][0]) - x_new)
		if dx < 0.5 and not pts[i][2] and _wall_partner(pts, i) < 0:
			on = i - 1
			h_new = float(pts[i][1])
		elif dx < MIN_POINT_GAP:
			return false
	var pose := spot_pose([k, o])
	record()
	if on >= 0:
		heights.remove_at(on)
	var bound := _bind_heights()
	var wbound := _bind_waves()
	var old0: Dictionary = pieces[0]
	bound.append([old0, 0.0, base, false, 0])
	var seq := pieces.duplicate()
	var new0: Dictionary = pieces[k]
	if o >= 0.01:
		var b: Dictionary = new0.duplicate()
		b["l"] = float(new0["l"]) - o
		b["g"] = _next_group
		b.erase("auto")
		_next_group += 1
		new0["l"] = o
		# a held banking stays on its end of the straight
		b.erase("bank_out")
		new0.erase("bank_in")
		if b.has("bank_in"):
			b["bank_in"] = minf(float(b["bank_in"]), float(b["l"]))
		if new0.has("bank_out"):
			new0["bank_out"] = minf(float(new0["bank_out"]), o)
		for e in bound + wbound:
			if is_same(e[0], new0) and float(e[1]) >= o - 0.01:
				e[0] = b
				e[1] = float(e[1]) - o
		seq.insert(k + 1, b)
		new0 = b
	# the straight the old line split goes back together with the one before
	var prev: Dictionary = seq[-1]
	if _plain_straight(prev) and _plain_straight(old0) and not is_same(prev, old0):
		var lp := float(prev["l"])
		prev["l"] = lp + float(old0["l"])
		prev.erase("auto")
		prev.erase("bank_in")
		if old0.has("bank_in"):
			prev["bank_in"] = old0["bank_in"]
		for e in bound + wbound:
			if is_same(e[0], old0):
				e[0] = prev
				e[1] = float(e[1]) + lp
		seq.remove_at(0)
	var i0 := 0
	for i in seq.size():
		if is_same(seq[i], new0):
			i0 = i
	pieces = seq.slice(i0) + seq.slice(0, i0)
	start = pose[0]
	start_dir = pose[1]
	base = h_new
	_place_heights(bound)
	_place_waves(wbound)
	return true


## Reverses the direction of the closed lap: the pieces backwards (left
## curves turn right and bank the other way; loops and corkscrews keep their side), the
## start line where it is, the height profile and the waves mirrored (the
## same heights at the same places; a wave on the other edge then). Esc
## undoes it.
func reverse() -> bool:
	if not closed:
		return false
	record()
	var length := profile_length()
	var out := []
	for i in range(pieces.size() - 1, -1, -1):
		var p: Dictionary = pieces[i]
		if is_curve(p):
			p["t"] = "L" if p["t"] == "R" else "R"
			if p.has("bank"):
				p["bank"] = -float(p["bank"])
		# banking held on after a curve: before it now (and the other way round)
		var bo = p.get("bank_out")
		var bi = p.get("bank_in")
		p.erase("bank_out")
		p.erase("bank_in")
		if bo != null:
			p["bank_in"] = bo
		if bi != null:
			p["bank_out"] = bi
		out.append(p)
	pieces = out
	start_dir = -start_dir
	var hs := []
	for q in heights:
		# a wall's points swap sides: the flag goes to the other one's side
		hs.append([length - float(q[0]), q[1], q[2] if q.size() > 2 else false, -int(q[3]) if q.size() > 3 else 0])
	heights = hs
	var ws := []
	for w in waves:
		ws.append([length - float(w[0]), -int(w[1]), w[2]])
	waves = ws
	_tidy_waves()
	return true


## The free profile points bound to their pieces: [piece, metres into it,
## h, corner, wall]. A point on the border of two pieces belongs to the
## later one (both points of a wall to one piece).
func _bind_heights() -> Array:
	var out := []
	for q in heights:
		var x := float(q[0])
		var x0 := 0.0
		for p in pieces:
			var l := profile_len(p)
			if l > 0.0 and x < x0 + l - 0.01:
				out.append([p, x - x0, float(q[1]), bool(q[2]) if q.size() > 2 else false, int(q[3]) if q.size() > 3 else 0])
				break
			x0 += l
	return out


## The waves bound to their pieces like the profile points: [piece, metres
## into it, side, h].
func _bind_waves() -> Array:
	var out := []
	for w in waves:
		var x := float(w[0])
		var x0 := 0.0
		for p in pieces:
			var l := profile_len(p)
			if l > 0.0 and x < x0 + l - 0.01:
				out.append([p, x - x0, int(w[1]), float(w[2])])
				break
			x0 += l
	return out


## Waves from _bind_waves() at their pieces' places now.
func _place_waves(bound: Array) -> void:
	waves = []
	for b in bound:
		if not (b[0] is Dictionary):
			continue
		var x0 := 0.0
		for p in pieces:
			if is_same(p, b[0]):
				waves.append([x0 + float(b[1]), b[2], b[3]])
				break
			x0 += profile_len(p)
	_tidy_waves()


## Profile points from _bind_heights() at their pieces' places now (those of
## pieces no longer in the lap, or bound to null, go).
func _place_heights(bound: Array) -> void:
	heights = []
	for b in bound:
		if not (b[0] is Dictionary):
			continue
		var x0 := 0.0
		for p in pieces:
			if is_same(p, b[0]):
				heights.append([x0 + float(b[1]), b[2], b[3], b[4]])
				break
			x0 += profile_len(p)
	_tidy_heights()


# --- checks ----------------------------------------------------------------------------

## Points where the layout crosses itself (to be resolved by heights later).
##
## Asked for at every mouse move: kept until the layout changes.
func crossings() -> PackedVector2Array:
	var key := [start, start_dir, pieces, closed, tail, tail_pos, tail_dir].hash()
	if key != _crossings_key:
		_crossings_key = key
		_crossings = _find_crossings()
	return _crossings


func _find_crossings() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var ss := PackedFloat32Array()
	var in_loop := PackedByteArray()   # a loop passes over its own entry: wanted
	var pos := start
	var dir := start_dir
	var s := 0.0
	for kp in pieces.size() + tail.size():
		if kp == pieces.size():
			# the tail of a gap: from its anchor on (the gap counts as 40 m)
			pos = tail_pos
			dir = tail_dir
			s += 40.0
		var p: Dictionary = pieces[kp] if kp < pieces.size() else tail[kp - pieces.size()]
		var smp := sample(pos, dir, p, 3.0, shape_of(kp) if kp < pieces.size() else null)
		var l := piece_length(p)
		for k in smp.size():
			pts.append(smp[k])
			ss.append(s + l * float(k) / maxi(1, smp.size() - 1))
			in_loop.append(1 if p.get("t", "S") == "O" else 0)
		var e := advance(pos, dir, p)
		pos = e[0]
		dir = e[1]
		s += l
	var total := s
	# only points in the same or a neighbouring cell can be a road width apart
	var cells := {}
	for i in pts.size():
		if in_loop[i] == 1:
			continue
		var c := Vector2i((pts[i] / TrackPath.ROAD_WIDTH).floor())
		if not cells.has(c):
			cells[c] = []
		(cells[c] as Array).append(i)
	var around_lap := closed or has_gap()
	var found := PackedVector2Array()
	for i in pts.size():
		if in_loop[i] == 1:
			continue
		var at := Vector2i((pts[i] / TrackPath.ROAD_WIDTH).floor())
		var near := PackedInt32Array()
		for cx in range(at.x - 1, at.x + 2):
			for cy in range(at.y - 1, at.y + 2):
				for j: int in cells.get(Vector2i(cx, cy), []):
					if j <= i:
						continue
					var ds := absf(ss[j] - ss[i])
					if ds < 40.0 or (around_lap and total - ds < 40.0):
						continue
					if pts[i].distance_to(pts[j]) < TrackPath.ROAD_WIDTH:
						near.append(j)
		near.sort()     # along the lap: which of several close spots is kept depends on it
		for j in near:
			var m := (pts[i] + pts[j]) * 0.5
			var dup := false
			for f in found:
				if f.distance_to(m) < 20.0:
					dup = true
					break
			if not dup:
				found.append(m)
	return found


# --- heights (stage 2) -----------------------------------------------------------------

const MIN_SEPARATION := 7.0     # crossing roads at least this far apart in height
const HEIGHT_STEP := 0.5
## Height range of the profile points: tunnels down to 100 m below the ground.
const MIN_HEIGHT := -100.0
const MAX_HEIGHT := 200.0
const MIN_POINT_GAP := 2.0      # profile points at least this far apart (m)
## Walls: a point dragged at least 80 deg steep to a neighbour (and at least
## 1 m above / below it) snaps right under / over it; dragged sideways till
## it is under 78 deg (and at least WALL_SNAP m away) it is a spline point
## again. (tan 80 / 78 deg: no constant expression.)
const WALL_SLOPE := 5.6713       # tan(80 deg)
const UNWALL_SLOPE := 4.7046     # tan(78 deg)
const WALL_SNAP := 4.0
## The lower point of a wall this close (m) to the ground snaps onto it
## (less than half of it away) or to GROUND_SNAP above / below it.
const GROUND_SNAP := 5.0


## Profile length of one piece (loops, corkscrews: 0, they keep their start height).
static func profile_len(p: Dictionary) -> float:
	match p.get("t", "S"):
		"S":
			return float(p.get("l", 40.0))
		"L", "R":
			return float(p.get("r", TrackPath.DEFAULT_RADIUS)) * deg_to_rad(float(p.get("a", 90.0)))
	return 0.0


## Length of the height profile: the lap without its loops (TrackPath x).
func profile_length() -> float:
	return piece_x(pieces.size())


## Profile x where piece k starts.
func piece_x(k: int) -> float:
	var x := 0.0
	for i in k:
		x += profile_len(pieces[i])
	return x


## All profile points [x, h, corner]: 0 = start, then the free points, last =
## end of the lap (always at the start height).
func points() -> Array:
	return HeightSpline.points(base, heights, profile_length())


## Keeps the waves sorted and inside the lap.
func _tidy_waves() -> void:
	var length := profile_length()
	waves = waves.filter(func(w): return float(w[0]) >= 0.0 and float(w[0]) <= length)
	waves.sort_custom(func(a, b): return float(a[0]) < float(b[0]))


# --- waves ---

const WAVE_HEIGHT := 1.0        # a new wave (m)
const WAVE_STEP := 0.5
const WAVE_MAX := 3.0           # highest wave / deepest hollow (m)


## New wave at profile x on the edge `side` (-1 left, 1 right); its index in
## waves, -1 if not on the lap.
func add_wave(x: float, side: int) -> int:
	x = roundf(x)
	if x < 0.0 or x > profile_length():
		return -1
	record()
	var w := [x, -1 if side < 0 else 1, WAVE_HEIGHT]
	waves.append(w)
	_tidy_waves()
	for i in waves.size():
		if is_same(waves[i], w):
			return i
	return -1


## Wave i to profile x with height h (a hollow below 0; never 0, within
## WAVE_MAX); returns its index then (the waves stay sorted by x).
func set_wave(i: int, x: float, h: float, record := true) -> int:
	if i < 0 or i >= waves.size():
		return -1
	h = clampf(snappedf(h, WAVE_STEP), -WAVE_MAX, WAVE_MAX)
	if is_zero_approx(h):
		h = WAVE_STEP * (-1.0 if float(waves[i][2]) > 0.0 else 1.0)    # over 0: the other way
	x = clampf(roundf(x), 0.0, profile_length())
	if record:
		record()
	var w: Array = waves[i]
	w[0] = x
	w[2] = h
	_tidy_waves()
	for k in waves.size():
		if is_same(waves[k], w):
			return k
	return -1


func delete_wave(i: int) -> bool:
	if i < 0 or i >= waves.size():
		return false
	record()
	waves.remove_at(i)
	return true


# --- banking held on into a straight ---

static func _banked(p: Dictionary) -> bool:
	return is_curve(p) and absf(float(p.get("bank", 0.0))) > 0.01


## Piece at profile x (loops have no length there); -1 if none.
func piece_at_x(x: float) -> int:
	var x0 := 0.0
	for k in pieces.size():
		var l := profile_len(pieces[k])
		if l > 0.0 and x < x0 + l:
			return k
		x0 += l
	return -1


## The points where a straight next to a banked curve lets the banking run
## out: [piece, side, profile x] - side "out": held on from the curve before
## it ("bank_out" m), "in": from this far before the curve after it.
func hold_marks() -> Array:
	var out := []
	for k in pieces.size():
		var p: Dictionary = pieces[k]
		if p.get("t", "S") != "S":
			continue
		if p.has("bank_out"):
			out.append([k, "out", piece_x(k) + float(p["bank_out"])])
		if p.has("bank_in"):
			out.append([k, "in", piece_x(k) + float(p["l"]) - float(p["bank_in"])])
	return out


## Profile x of the hold point of piece k on its side.
func hold_x(k: int, side: String) -> float:
	var p: Dictionary = pieces[k]
	if side == "out":
		return piece_x(k) + float(p.get("bank_out", 0.0))
	return piece_x(k) + float(p["l"]) - float(p.get("bank_in", 0.0))


## U: a hold point at profile x on a straight next to a banked curve (the
## side of the nearer one); [piece, side], [] if there is no such straight.
func add_hold(x: float) -> Array:
	var k := piece_at_x(x)
	if k < 0 or pieces[k].get("t", "S") != "S":
		return []
	var nn := pieces.size()
	var can_out := _banked(pieces[(k - 1 + nn) % nn])
	var can_in := _banked(pieces[(k + 1) % nn])
	if not can_out and not can_in:
		return []
	var l := float(pieces[k]["l"])
	var o := clampf(roundf(x - piece_x(k)), 0.0, l)
	var side := "out" if can_out and (not can_in or o < l * 0.5) else "in"
	record()
	pieces[k]["bank_" + side] = o if side == "out" else l - o
	return [k, side]


## The hold point of piece k (side) to profile x (within the straight).
func move_hold(k: int, side: String, x: float, record := true) -> void:
	var l := float(pieces[k]["l"])
	var o := clampf(roundf(x - piece_x(k)), 0.0, l)
	var v := o if side == "out" else l - o
	if is_equal_approx(v, float(pieces[k].get("bank_" + side, -1.0))):
		return
	if record:
		record()
	pieces[k]["bank_" + side] = v


func delete_hold(k: int, side: String) -> bool:
	if k < 0 or k >= pieces.size() or not pieces[k].has("bank_" + side):
		return false
	record()
	pieces[k].erase("bank_" + side)
	return true


## Keeps the free points sorted and inside the lap.
func _tidy_heights() -> void:
	var pts := points()
	heights = pts.slice(1, pts.size() - 1)


# --- steepness ---

## Steepest slope of the spline pts between x0 and x1 (1 m steps; walls,
## i.e. segments of no width, do not count).
static func _max_slope(pts: Array, x0: float, x1: float) -> float:
	var m := 0.0
	for i in pts.size() - 1:
		var a := float(pts[i][0])
		var b := float(pts[i + 1][0])
		if b - a < 0.01 or b < x0 or a > x1:
			continue
		var x := maxf(a, x0)
		var end := minf(b, x1)
		var seg := HeightSpline.segment_hermite(pts, i)     # once per segment
		var prev := HeightSpline.hermite_at(seg, x)
		while x < end - 1e-6:
			var nx := minf(x + 1.0, end)
			var h := HeightSpline.hermite_at(seg, nx)
			m = maxf(m, absf(h - prev) / maxf(nx - x, 0.01))
			prev = h
			x = nx
	return m


## The other point of the wall point i stands in (-1 if none).
static func _wall_partner(pts: Array, i: int) -> int:
	if HeightSpline.is_wall(pts, i - 1):
		return i - 1
	if HeightSpline.is_wall(pts, i):
		return i + 1
	return -1


## New free point; returns its index in points() (-1 if too close to
## another).
func add_point(x: float, h: float, record := true) -> int:
	x = roundf(x)
	h = snappedf(clampf(h, MIN_HEIGHT, MAX_HEIGHT), HEIGHT_STEP)
	var pts := points()
	for q in pts:
		if absf(float(q[0]) - x) < MIN_POINT_GAP:
			return -1
	var i := 1
	while float(pts[i][0]) < x:
		i += 1
	if record:
		record()
	heights.append([x, h, false, 0])
	_tidy_heights()
	return i


## Moves point i of points() towards (x, h) - the mouse:
## - start and end only change the start height (both together);
## - a free point stays between its neighbours (as steep as it gets). Dragged
##   at least 80 deg steep to a neighbour (WALL_SLOPE, by the mouse), it
##   snaps below / above it: a vertical wall (jump, pit, ski jump);
## - the lower (yellow) point of a wall moves only up and down (at least 1 m
##   below the upper one); pulled away to its free side till it is under
##   78 deg (and at least `snap` m) it is a spline point again - it never
##   takes the upper point along;
## - the upper point of a wall takes the wall along sideways; its height on
##   its own (at least 1 m above the lower one).
## snap: WALL_SNAP, or more when the profile is drawn small (the editor
## passes a few pixels' worth).
## key: a step of the cursor keys - no snapping into a wall; a step off a
## wall to its free side or into the ground snap goes on to the next place
## possible (beside the wall, the other border of the snap).
func move_point(i: int, x: float, h: float, record := true, snap := WALL_SNAP, key := false) -> void:
	h = snappedf(clampf(h, MIN_HEIGHT, MAX_HEIGHT), HEIGHT_STEP)
	var pts := points()
	var last := pts.size() - 1
	if i <= 0 or i >= last:
		if not is_equal_approx(h, base):
			if record:
				record()
			base = h
		return
	var q: Array = pts[i]
	var a := Vector2(float(q[0]), float(q[1]))
	var partner := _wall_partner(pts, i)
	if partner >= 0 and float(q[1]) < float(pts[partner][1]):
		# the lower (yellow) point: up and down only, or off the wall
		var free_side := 1.0 if partner < i else -1.0
		var wx := float(pts[partner][0])
		var ph := float(pts[partner][1])
		if (x - wx) * free_side > (0.01 if key else maxf(snap, absf(h - ph) / UNWALL_SLOPE)):
			# pulled off the wall: a spline point again (and the upper one too)
			var lo := wx + MIN_POINT_GAP if free_side > 0.0 else float(pts[i - 1][0]) + MIN_POINT_GAP
			var hi := float(pts[i + 1][0]) - MIN_POINT_GAP if free_side > 0.0 else wx - MIN_POINT_GAP
			if lo <= hi:      # no room beside the wall: it stays
				var ox := wx + free_side * MIN_POINT_GAP if key else roundf(x)     # a key: right beside it
				var hs := heights.duplicate(true)
				hs[i - 1] = [clampf(ox, lo, hi), h, q[2], 0]
				hs[partner - 1][3] = 0
				_set_heights(hs, record)
				return
		# a wall at least 1 m high
		h = minf(h, ph - 1.0)
		h = _ground_step(a.y, h) if key else _ground_snap(h)
		if h > ph - 1.0:
			h = 0.0 if ph >= 1.0 else a.y     # (the snap must not lift it over the upper point: the ground)
		if not is_equal_approx(h, a.y):
			_set_point(i, [float(q[0]), h, q[2], q[3]], record)   # x not via Vector2 (32 bit)
		return
	if partner >= 0:
		# the upper point: the wall moves along, height on its own
		var left := mini(i, partner)
		var right := maxi(i, partner)
		var nx := clampf(roundf(x), float(pts[left - 1][0]) + MIN_POINT_GAP, float(pts[right + 1][0]) - MIN_POINT_GAP)
		h = maxf(h, float(pts[partner][1]) + 1.0)
		if is_equal_approx(nx, a.x) and is_equal_approx(h, a.y):
			return
		var hs := heights.duplicate(true)
		hs[i - 1] = [nx, h, q[2], q[3]]
		hs[partner - 1][0] = nx
		_set_heights(hs, record)
		return
	# at least 80 deg steep to a neighbour (by the mouse): a wall there
	for nb in [i - 1, i + 1] if not key else []:
		if nb <= 0 or nb >= last or _wall_partner(pts, nb) >= 0:
			continue
		var n_pt: Array = pts[nb]
		var rise := absf(h - float(n_pt[1]))
		if rise >= 1.0 and rise >= absf(x - float(n_pt[0])) * WALL_SLOPE:
			var hw := _ground_snap(h) if h < float(n_pt[1]) else h
			_set_point(i, [float(n_pt[0]), hw, q[2], 1 if nb < i else -1], record)
			return
	var b := Vector2(clampf(roundf(x), float(pts[i - 1][0]) + MIN_POINT_GAP, float(pts[i + 1][0]) - MIN_POINT_GAP), h)
	if not a.is_equal_approx(b):
		_set_point(i, [b.x, b.y, q[2], q[3]], record)


## Moves the free points sel (indices in points(); the other point of a wall
## goes along) together by (dx, dh): their distances and heights to each
## other stay. Not past a point that is not moved (MIN_POINT_GAP), within
## MIN_HEIGHT..MAX_HEIGHT. No snapping to walls. Returns the offset taken.
func move_points(sel: Array, dx: float, dh: float, record := true) -> Vector2:
	var pts := points()
	var last := pts.size() - 1
	var s := {}
	for i in sel:
		if i > 0 and i < last:
			s[i] = true
			var pa := _wall_partner(pts, i)
			if pa > 0 and pa < last:
				s[pa] = true
	if s.is_empty():
		return Vector2.ZERO
	var idx: Array = s.keys()
	idx.sort()
	var lo := -INF
	var hi := INF
	var hmin := -INF
	var hmax := INF
	for i in idx:
		var x := float(pts[i][0])
		if not s.has(i - 1):
			lo = maxf(lo, float(pts[i - 1][0]) + MIN_POINT_GAP - x)
		if not s.has(i + 1):
			hi = minf(hi, float(pts[i + 1][0]) - MIN_POINT_GAP - x)
		hmin = maxf(hmin, MIN_HEIGHT - float(pts[i][1]))
		hmax = minf(hmax, MAX_HEIGHT - float(pts[i][1]))
	var want := Vector2(clampf(roundf(dx), minf(ceilf(lo), 0.0), maxf(floorf(hi), 0.0)),
		clampf(snappedf(dh, HEIGHT_STEP), minf(hmin, 0.0), maxf(hmax, 0.0)))
	if want == Vector2.ZERO:
		return want
	var got := want
	var hs := heights.duplicate(true)
	for i in idx:
		hs[i - 1][0] = float(hs[i - 1][0]) + got.x
		hs[i - 1][1] = float(hs[i - 1][1]) + got.y
	if not _set_heights(hs, record):
		return Vector2.ZERO
	return got


## Heights within GROUND_SNAP of the ground: the nearer border - on it
## (less than half of GROUND_SNAP away) or GROUND_SNAP above / below it.
static func _ground_snap(h: float) -> float:
	if absf(h) >= GROUND_SNAP:
		return h
	return 0.0 if absf(h) < GROUND_SNAP * 0.5 else signf(h) * GROUND_SNAP


## A key step from `was` to h into the ground snap: on to its other border
## (away from the ground: GROUND_SNAP; towards it: the ground).
static func _ground_step(was: float, h: float) -> float:
	if absf(h) >= GROUND_SNAP or is_zero_approx(h):
		return h
	return signf(h) * GROUND_SNAP if absf(h) > absf(was) else 0.0


func _set_point(i: int, q: Array, record: bool) -> void:
	var hs := heights.duplicate(true)
	hs[i - 1] = q
	_set_heights(hs, record)


## Takes the new free points only if every one of them stays (a move never
## removes a point - only delete_point does).
func _set_heights(hs: Array, record: bool) -> bool:
	var pts := HeightSpline.points(base, hs, profile_length())
	if pts.size() != hs.size() + 2:
		return false
	if record:
		record()
	heights = pts.slice(1, pts.size() - 1)
	return true


## Removes free point i of points() (start and end stay; the other point of
## a wall is a plain point then).
func delete_point(i: int) -> bool:
	if i <= 0 or i > heights.size():
		return false
	var pts := points()
	var partner := _wall_partner(pts, i)
	record()
	if partner >= 0:
		heights[partner - 1][3] = 0
	heights.remove_at(i - 1)
	_tidy_heights()
	return true


## Removes the free points sel of points() together (start and end stay; the
## other point of a wall left behind is a plain point then); one undo step.
## False if none of them is a free point.
func delete_points(sel: Array) -> bool:
	var pts := points()
	var idx := []
	for i in sel:
		if int(i) > 0 and int(i) <= heights.size() and not idx.has(int(i)):
			idx.append(int(i))
	if idx.is_empty():
		return false
	record()
	for i in idx:
		var partner := _wall_partner(pts, i)
		if partner > 0 and partner <= heights.size() and not idx.has(partner):
			heights[partner - 1][3] = 0
	idx.sort()
	idx.reverse()
	for i in idx:
		heights.remove_at(i - 1)
	_tidy_heights()
	return true


## Kink at free point i of points() instead of a smooth curve (or back).
func toggle_corner(i: int) -> bool:
	if i <= 0 or i > heights.size():
		return false
	record()
	heights[i - 1][2] = not heights[i - 1][2]
	return true


## Flags of piece k: "bridge" (drawbridge: straights of at least 40 m).
## False if not possible there.
func toggle_flag(k: int, flag: String) -> bool:
	var t: String = pieces[k].get("t", "S")
	if t == "O" or t == "K":
		return false
	if flag == "bridge" and (t != "S" or float(pieces[k]["l"]) < 40.0):
		return false
	record()
	pieces[k][flag] = not pieces[k].get(flag, false)
	if not pieces[k][flag]:
		pieces[k].erase(flag)
	return true


## Sets the radius of loop k (snapped to LOOP_R_STEP, clamped to LOOP_R_MIN
## .. LOOP_R_MAX; the default is not stored). False if k is no loop or the
## radius stays as it is.
func set_loop_radius(k: int, r: float) -> bool:
	if k < 0 or k >= pieces.size() or pieces[k].get("t", "S") != "O":
		return false
	r = clampf(snappedf(r, LOOP_R_STEP), LOOP_R_MIN, LOOP_R_MAX)
	if is_equal_approx(r, loop_radius(pieces[k])):
		return false
	record()
	if is_equal_approx(r, TrackPath.LOOP_RADIUS):
		pieces[k].erase("r")
	else:
		pieces[k]["r"] = r
	return true


## Plan coordinates of a TrackPath point (the track is built from the origin
## heading -z; the editor's start and direction place it in the plan).
func path_to_plan(v: Vector3) -> Vector2:
	return start + Vector2(v.x, v.z).rotated(_frame_angle())


## Path coordinates (x, z) of a plan point (the inverse of path_to_plan).
func plan_to_path(w: Vector2) -> Vector2:
	return (w - start).rotated(-_frame_angle())


## Turn of the path frame against the plan; no direction yet counts as -z.
func _frame_angle() -> float:
	if start_dir == Vector2.ZERO:
		return 0.0
	return Vector2(0, -1).angle_to(start_dir)


## The 3D world (path coordinates) changes exactly when this changes:
## the start point and the angle of the start direction.
func frame_key() -> Vector3:
	return Vector3(start.x, start.y, _frame_angle())


## Problems of the built track: crossings closer than MIN_SEPARATION in
## height ("crossing") and road steeper than 80 deg outside walls ("steep"), as
## [{pos: plan point, kind}].
func problems(path: TrackPath) -> Array:
	var out := []
	# crossings: every third sample in a 20 m grid, compared within the cell
	# and its neighbours only
	var grid := {}
	for i in range(0, path.n, 3):
		if path.loop_mask[i] == 0 or path.pieces[path.piece_of[i]]["type"] == "K":
			var c := Vector2i(floori(path.center[i].x / 20.0), floori(path.center[i].z / 20.0))
			if not grid.has(c):
				grid[c] = []
			grid[c].append(i)
	for c in grid:
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var other: Array = grid.get(c + Vector2i(dx, dz), [])
				for i in grid[c]:
					for j in other:
						if j <= i or absf(path.delta_s(path.s_arr[i], path.s_arr[j])) < 40.0:
							continue
						var d := Vector2(path.center[j].x - path.center[i].x, path.center[j].z - path.center[i].z).length()
						if d < path.half_width[i] + path.half_width[j] and absf(path.center[i].y - path.center[j].y) < MIN_SEPARATION:
							_add_problem(out, path_to_plan(path.center[i]), "crossing")
	# steeper than the spline may be (older files; walls do not count)
	for i in path.n:
		var j := (i + 1) % path.n
		var d := Vector2(path.center[j].x - path.center[i].x, path.center[j].z - path.center[i].z).length()
		var rise := absf(path.center[j].y - path.center[i].y)
		if path.road[i] == 1 and path.step[i] == 0 and path.loop_mask[i] == 0 and path.loop_mask[j] == 0 \
				and rise > WALL_SLOPE * maxf(d, 0.01):
			_add_problem(out, path_to_plan(path.center[i]), "steep")
	return out


static func _add_problem(out: Array, pos: Vector2, kind: String) -> void:
	for o in out:
		if o["kind"] == kind and (o["pos"] as Vector2).distance_to(pos) < 20.0:
			return
	out.append({"pos": pos, "kind": kind})


# --- export / save ---------------------------------------------------------------------

## A TrackLibrary definition of the (closed) layout. The start straight is
## piece 0; heights are flat at base until the height stage adds points.
func to_def(track_name: String) -> Dictionary:
	var ps := []
	for p in pieces:
		var q: Dictionary = p.duplicate()
		q.erase("g")
		q.erase("auto")
		ps.append(q)
	# an official track keeps its definition as it was (theme, boost values;
	# a league track has no division of its own - the league table gives it);
	# own tracks: the defaults, a copy of an official one its values
	var d := {} if official != "" else {"theme": 0, "boost": 60, "boost_super": 45, "division": 1}
	d.merge(meta, true)
	d.merge({"name": track_name, "base": base, "pieces": ps, "heights": points().slice(1, -1)}, true)
	var length := profile_length()
	var ws := waves.filter(func(w): return float(w[0]) >= 0.0 and float(w[0]) <= length)
	if not ws.is_empty():
		d["waves"] = ws.duplicate(true)
	else:
		d.erase("waves")
	return d


func to_dict(track_name: String) -> Dictionary:
	var d := {"version": 1, "name": track_name, "start": [start.x, start.y], "start_dir": [start_dir.x, start_dir.y],
		"has_start": has_start, "closed": closed, "base": base, "heights": heights.duplicate(true),
		"waves": waves.duplicate(true),
		"pieces": pieces.duplicate(true)}
	if has_gap():
		d["tail"] = tail.duplicate(true)
		d["tail_pos"] = [tail_pos.x, tail_pos.y]
		d["tail_dir"] = [tail_dir.x, tail_dir.y]
		d["tail_heights"] = (_cut.get("heights", []) as Array).duplicate(true)
		d["tail_waves"] = (_cut.get("waves", []) as Array).duplicate(true)
	if official != "":
		d["official"] = official
	if not meta.is_empty():
		d["meta"] = meta.duplicate(true)
	return d


static func from_dict(d: Dictionary) -> TrackEditorModel:
	var m := TrackEditorModel.new()
	var s: Array = d.get("start", [0, 0])
	var sd: Array = d.get("start_dir", [0, 0])
	m.start = Vector2(s[0], s[1])
	m.start_dir = Vector2(sd[0], sd[1])
	m.has_start = d.get("has_start", false)
	m.closed = d.get("closed", false)
	m.base = float(d.get("base", DEFAULT_BASE))
	m.pieces = (d.get("pieces", []) as Array).duplicate(true)
	m.tail = (d.get("tail", []) as Array).duplicate(true)
	if m.has_gap():
		var tp: Array = d.get("tail_pos", [0, 0])
		var td: Array = d.get("tail_dir", [0, -1])
		m.tail_pos = Vector2(tp[0], tp[1])
		m.tail_dir = Vector2(td[0], td[1])
		m._cut = {"heights": (d.get("tail_heights", []) as Array).duplicate(true),
			"waves": (d.get("tail_waves", []) as Array).duplicate(true)}
		m.closed = false
	for p in m.pieces + m.tail:
		m._next_group = maxi(m._next_group, int(p.get("g", 0)) + 1)
	for w in d.get("waves", []):
		m.waves.append([float(w[0]), int(w[1]), float(w[2])])     # JSON knows no integers
	if d.has("heights"):
		m.heights = (d["heights"] as Array).duplicate(true)
	else:
		m._heights_from_pieces()
	m.official = str(d.get("official", ""))
	m.meta = (d.get("meta", {}) as Dictionary).duplicate(true)
	for p in m.pieces:
		p.erase("no_crane")      # older files: crane marks and gap pieces are gone
		p.erase("gap")
	return m


## Older files: the end heights of the pieces become profile points.
func _heights_from_pieces() -> void:
	var h := base
	var x := 0.0
	for k in pieces.size():
		var p: Dictionary = pieces[k]
		x += profile_len(p)
		if not p.get("t", "S") in ["O", "K"] and p.has("h") and k < pieces.size() - 1 and not is_equal_approx(float(p["h"]), h):
			heights.append([x, float(p["h"]), p.get("p", "") == "kick" or p.get("p", "") == "lin"])
		h = float(p.get("h", h))
		for key in ["h", "p", "bump"]:
			p.erase(key)
	_tidy_heights()
