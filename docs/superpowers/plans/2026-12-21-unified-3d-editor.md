# Unified 3D Track Editor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One track editor in 3D: build a track, delete single pieces (and widen the gap), refill the gap with new pieces closed by the solver, move marked pieces, edit heights - without the 2D plan stage.

**Architecture:** All geometry stays in `TrackEditorModel` (plan coordinates, headless tested); it gets one whole-state undo history, gap widening and piece stepping. `HeightEditor3D` becomes the only view: it keeps the last built road of a closed lap (deleted pieces cut out of its mesh by `GapMask`) and draws everything open (new pieces, suggestion, closing fill, moved stretch) as flat ribbons (`GapPreview`). `TrackEditor` keeps toolbar, files and keys, loses its 2D drawing and the Tab switch.

**Tech Stack:** Godot 4.7.2, GDScript. Godot: `"D:/Eigene_Programme/Godot 4/Godot_v4.7.2-stable_win64_console.exe"` (below: `$GODOT`).

**Spec:** `docs/superpowers/specs/2026-12-21-unified-3d-editor-design.md`

## Global Constraints

- Track file format unchanged: `to_dict()` / `from_dict()` / `to_def()` keep their keys; existing own, example and official tracks load and save as before (a file saved with a gap: `tail`, `tail_pos`, `tail_dir`, `tail_heights`, `tail_waves`).
- No change to `TrackPath`, `TrackNode`, race, AI or physics code.
- Desktop and VR (`EditorView` with dome, `VrEditorHost`) both work.
- Logic that tests need lives in `class_name` scripts without autoload references (`--script` cannot compile autoload names). New logic gets headless tests in `tests/run_tests.gd` (add each new test name to the list in `_init`).
- Every UI text goes through `Lang.t()` and has a German entry in `Lang.DE`; `test_translations` passes.
- Driving (test drive, practice) only with a closed lap.
- Only one gap at a time. With a gap open only pieces next to it can be deleted. A new, not yet closed track has no deleting in the middle (Esc / Ctrl+Z take back the last piece).
- Code, comments and commits in English; commit subjects `feat:` / `fix:` / `docs:` / `chore:` / `refactor:` / `test:` (release-please).
- Test command: `$GODOT --headless --xr-mode off --path . --script res://tests/run_tests.gd` → last line `N passed, 0 failed`. After adding a new `class_name` script run `$GODOT --headless --path . --import` once first.

## Review Focus

1. **A track file saved with an open gap** is loaded: there is no built road of a closed lap to show. Expected: head and tail drawn as preview ribbons, the gap can be filled and closed, then the real road appears. (Test: Task 7 scene check 3.)
2. **Undo across a cut and its closing** (close gap → Ctrl+Z → Ctrl+Z → Ctrl+Y): expected the gap reopens, then the lap is whole again with its old road and heights, then the cut again. (Tests: Task 1 `test_editor_history`, Task 8 scene check.)
3. **Widening until one side is empty** (head deleted back to the start piece, or tail deleted up to the end of the lap): expected the gap then reaches the start and closes onto it like a new track; deleting the very last remaining piece is refused. (Test: Task 2.)
4. **Mouse ray nearly parallel to the placing plane** (camera low, VR pointer at the horizon): expected no piece placed kilometres away; the hit is ignored beyond `EditorView.PLANE_REACH`. (Test: Task 4.)
5. **Step keys on a suggestion that is no curve** (first straight, a straight, the green closing fill, a loop): expected nothing happens, the suggestion stays. (Test: Task 3.)

---

### Task 1: One undo history in the model

**Files:**
- Modify: `scripts/editor/track_editor_model.gd` (state vars ~l.40-75, `place()` ~l.302, `undo()`/`redo()` ~l.342-393, `cut()` ~l.439, `set_start()` ~l.234, `move_block()`, `move_start()`, `reverse()`, `_plan_snapshot()` ~l.956, `_snapshot()`/`undo_height()`/`snapshot_heights()` ~l.1153-1173, every `_snapshot()` caller)
- Modify: `scripts/editor/height_editor_3d.gd` (4 calls of `snapshot_heights()` ~l.711-728)
- Modify: `scripts/editor/track_editor.gd` (Esc / Ctrl+Z / Ctrl+Y ~l.336-344, `_height_key` Esc ~l.980)
- Test: `tests/run_tests.gd` (new `test_editor_history`; replace `undo_height()` calls with `undo()` at ~l.1742, 1844, 1850, 1875, 2053, 2291, 2347, 2726)

**Interfaces:**
- Produces: `record() -> void` (public; snapshot before an edit that then runs with `record := false`, e.g. a drag), `undo() -> bool`, `redo() -> bool` (false: nothing to undo / redo). Removed: `undo_height()`, `snapshot_heights()`, `_plan_snapshot()`, `_snapshot()`, `_redo`, `_plan_undo`, `_height_undo`, the `"pieces"/"old_heights"/"old_waves"/"size"` entries of `_cut`.
- A snapshot holds: `start, start_dir, has_start, closed, base, pieces, heights, waves, tail, tail_pos, tail_dir, _cut, _next_group, official, meta` (deep copies). History capped at 200 entries; any new `record()` clears the redo list.

- [ ] **Step 1: Write the failing test `test_editor_history`**

```gdscript
func test_editor_history() -> void:
	var m := _editor_oval()
	var n := m.pieces.size()
	m.add_point(m.piece_x(1) + 10.0, 12.0)
	check(m.cut(3, 3) and m.has_gap(), "cut")
	m.place(m.closing_group(), true)
	check(m.closed and not m.has_gap(), "gap closed")
	check(m.undo() and m.has_gap() and not m.closed and m.pieces.size() == 3, "undo: the gap is open again")
	check(m.undo() and m.closed and m.pieces.size() == n and m.heights.size() == 1, "undo: the lap before the cut")
	check(m.redo() and m.has_gap() and m.pieces.size() == 3, "redo: cut again")
	check(m.redo() and m.closed, "redo: closed again")
	check(not m.redo(), "nothing left to redo")
	# height edits and plan edits in one history
	m.add_point(m.piece_x(2) + 5.0, 20.0)
	var hs := m.heights.size()
	check(m.move_block(1, 1, Vector2(5, 0)), "moved")
	check(m.undo() and m.heights.size() == hs, "undo: the move")
	check(m.undo() and m.heights.size() == hs - 1, "undo: the height point")
	# a new edit drops the redo list
	m.add_point(m.piece_x(2) + 5.0, 20.0)
	check(not m.redo(), "redo cleared by a new edit")
	# a drag: one record(), many moves without, one undo
	m.record()
	for k in 5:
		m.move_point(1, float(m.points()[1][0]) + 1.0, 15.0, false)
	check(m.undo() and m.heights.size() == hs, "a whole drag is one step")
```

- [ ] **Step 2: Run the tests, expect FAIL** (`record` not declared / `undo()` returns nothing).

- [ ] **Step 3: Implement** `record()`, `_restore(s: Dictionary)`, `undo() -> bool`, `redo() -> bool` in `track_editor_model.gd`; every mutator that today calls `_snapshot()`, `_plan_snapshot()` or clears `_redo` / `_plan_undo` calls `record()` instead (with `record := true` where it has that parameter); `place()`, `place_first()`, `set_start()`, `cut()` call `record()` first. `_join()` no longer needs the old-lap entries of `_cut`. Undo on an empty history returns false.

- [ ] **Step 4: Update callers:** `height_editor_3d.gd` `snapshot_heights()` → `record()`; `track_editor.gd` Esc, Ctrl+Z → `model.undo()` (flash `"NOTHING TO UNDO"` when false), Ctrl+Y → `model.redo()`; height-stage Esc uses the same `model.undo()`. Replace `undo_height()` in the listed tests with `undo()`.

- [ ] **Step 5: Run the tests, expect `0 failed`** (all existing editor tests too: `test_editor_basics`, `test_editor_cut`, `test_editor_move`, `test_corkscrew_editor`, `test_bank_hold` ...).

- [ ] **Step 6: Commit** `refactor: one undo history for the whole track editor`

---

### Task 2: Widen an open gap

**Files:**
- Modify: `scripts/editor/track_editor_model.gd` (`piece_at()` ~l.400, `group_range()` ~l.421, `cut()` ~l.439; new `widen()`)
- Test: `tests/run_tests.gd` (new `test_editor_widen_gap`)

**Interfaces:**
- Consumes: `record()` (Task 1).
- Produces:
  - `piece_at(w: Vector2) -> int` with a gap open also finds tail pieces; index space "lap index": `0 .. pieces.size()-1` head, `pieces.size() .. pieces.size()+tail.size()-1` tail (tail piece j = lap index `pieces.size()+j`). Without a gap unchanged.
  - `group_range(k: int) -> Vector2i` works in the same lap index space.
  - `next_to_gap(first: int, last: int) -> bool`: true if the stretch ends at the head's end (`last == pieces.size()-1`) or starts at the tail's start (`first == pieces.size()`), and does not reach across the gap.
  - `widen(first: int, last: int) -> bool`: with a gap open and `next_to_gap()`: head side - removes `pieces[first..]` and the heights / waves with x > `piece_x(first)`; tail side - removes `tail[0 .. last-pieces.size()]`, moves `tail_pos/tail_dir` to the pose after them, drops `_cut["heights"]`/`_cut["waves"]` with x < removed profile length and shifts the rest by minus that length. False (nothing changed) if no gap, not next to it, or no piece would be left in head + tail.
  - `delete(first: int, last: int) -> bool`: closed lap → `cut()`; gap open → `widen()`; open new track → false. The editor only calls this.

- [ ] **Step 1: Write the failing test `test_editor_widen_gap`**

```gdscript
func test_editor_widen_gap() -> void:
	var m := _editor_oval()
	var n := m.pieces.size()
	check(m.delete(3, 3) and m.has_gap(), "first delete cuts")
	check(m.pieces.size() == 3 and m.tail.size() == n - 4, "head 3, tail n-4")
	# head side
	var x2 := m.piece_x(2)
	m.add_point(x2 + 5.0, 9.0)
	check(m.delete(2, 2) and m.pieces.size() == 2 and m.heights.is_empty(), "head side: piece and its points go")
	# tail side: lap index pieces.size() is tail[0]
	var anchor_before := m.tail_pos
	var t0: Dictionary = m.tail[0]
	var after := TrackEditorModel.advance(m.tail_pos, m.tail_dir, t0)
	check(m.delete(m.pieces.size(), m.pieces.size()) and m.tail.size() == n - 5, "tail side")
	check(m.tail_pos.distance_to(after[0]) < 0.01 and m.tail_pos != anchor_before, "the anchor moved on")
	# not next to the gap
	check(not m.delete(0, 0), "elsewhere: refused while the gap is open")
	# piece_at finds tail pieces in lap index space
	var mid: Vector2 = TrackEditorModel.sample(m.tail_pos, m.tail_dir, m.tail[0])[2]
	check(m.piece_at(mid) == m.pieces.size(), "piece_at: tail piece")
	# still closes
	m.place(m.closing_group(), true)
	check(m.closed and _closes(m), "closes after widening")
	# whole head gone: closes from the start pose onto the anchor
	m = _editor_oval()
	m.delete(1, 1)
	check(m.delete(0, 0) and m.pieces.is_empty() and m.has_gap(), "head empty")
	# tail emptied: the gap reaches the start
	m = _editor_oval()
	n = m.pieces.size()
	m.delete(n - 3, n - 3)
	m.delete(m.pieces.size(), m.pieces.size() + 1)
	check(not m.has_gap() and not m.closed, "tail empty: closes onto the start")
	m.place(m.closing_group(), true)
	check(m.closed and _closes(m), "closed onto the start")
	# an open new track: no deleting
	var o := TrackEditorModel.new()
	o.set_start(Vector2.ZERO)
	o.place_first(Vector2(0, -100))
	check(not o.delete(0, 0), "new track: no delete")
	# undo of a widening
	m = _editor_oval()
	m.delete(3, 3)
	var size := m.pieces.size()
	m.delete(2, 2)
	check(m.undo() and m.pieces.size() == size, "undo widen")
```

- [ ] **Step 2: Run, expect FAIL** (`delete` not declared).
- [ ] **Step 3: Implement** `next_to_gap()`, `widen()`, `delete()`, and extend `piece_at()` / `group_range()` (tail pieces sampled from `tail_pos/tail_dir`; `shape_of()` for tail corkscrews: pass `null`, joined shapes only matter on a closed lap). Keep "tail empty" consistent with `cut()` at the lap's end: `tail` empty → `has_gap()` false, `_cut` still holds the tail heights / waves (both empty) so `_join()` works.
- [ ] **Step 4: Run, expect `0 failed`.**
- [ ] **Step 5: Commit** `feat: an open gap can be widened on both sides`

---

### Task 3: Step through angles and radii of a suggestion

**Files:**
- Modify: `scripts/editor/track_editor_model.gd` (next to `candidate()` ~l.255)
- Test: `tests/run_tests.gd` (new `test_editor_step_piece`)

**Interfaces:**
- Produces: `static func stepped(group: Array, d_angle: int, d_radius: int, after: Dictionary) -> Array` - the group's curve (its last piece) with the angle moved `d_angle` places in `ANGLES` and the radius `d_radius` places in `RADII` (clamped at the ends), side kept, rebuilt with `group_for(curve, after)` (run-out recomputed). Returns `group` unchanged if its last piece is not a curve ("L"/"R").

- [ ] **Step 1: Write the failing test `test_editor_step_piece`**

```gdscript
func test_editor_step_piece() -> void:
	var m := TrackEditorModel.new()
	m.set_start(Vector2.ZERO)
	m.place_first(Vector2(0, -100))
	var g := m.group_for(TrackEditorModel.curve("R", 60, 55))
	var s := TrackEditorModel.stepped(g, 1, 0, m.last_piece())
	check(s[-1]["t"] == "R" and int(s[-1]["a"]) == 90 and int(s[-1]["r"]) == 55, "angle up: 60 -> 90")
	s = TrackEditorModel.stepped(g, 0, -1, m.last_piece())
	check(int(s[-1]["r"]) == 40 and near(float(s[-1]["bank"]), 36.0), "radius down: 55 -> 40, banking follows")
	s = TrackEditorModel.stepped(TrackEditorModel.stepped(g, 9, 9, m.last_piece()), 0, 0, m.last_piece())
	check(int(s[-1]["a"]) == 120 and int(s[-1]["r"]) == 100, "clamped at the ends")
	var st := [TrackEditorModel.straight(40)]
	check(TrackEditorModel.stepped(st, 1, 1, m.last_piece()) == st, "a straight: unchanged")
	var lp := m.loop_group(1)
	check(TrackEditorModel.stepped(lp, 1, 0, m.last_piece()) == lp, "a loop: unchanged")
	# the run-out follows the new banking
	m.place(m.group_for(TrackEditorModel.curve("R", 90, 40)))
	var l := m.group_for(TrackEditorModel.curve("L", 90, 40))
	var l2 := TrackEditorModel.stepped(l, 0, 3, m.last_piece())
	check(l[0].get("auto", false) and l2[0].get("auto", false) and float(l2[0]["l"]) < float(l[0]["l"]), "run-out recomputed")
```

- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement `stepped()`** (`group_for` is an instance method; make the run-out part a static helper `static func group_after(next: Dictionary, last: Dictionary) -> Array` that `group_for()` uses too).
- [ ] **Step 4: Run, expect `0 failed`.**
- [ ] **Step 5: Commit** `feat: step through the angles and radii of the suggested curve`

---

### Task 4: Placing plane and editor frame

**Files:**
- Modify: `scripts/editor/editor_view.gd` (new `plane_hit()`)
- Modify: `scripts/editor/track_editor_model.gd` (`path_to_plan()` / `plan_to_path()` ~l.1613: a zero `start_dir` counts as `Vector2(0, -1)`; new `frame_key()`)
- Test: `tests/run_tests.gd` (new `test_editor_plane_hit`)

**Interfaces:**
- Produces:
  - `EditorView.PLANE_REACH := 3000.0` (m); `EditorView.plane_hit(pos: Vector2, y: float) -> Variant`: the point (Vector3) where the mouse ray through screen point `pos` meets the horizontal plane at height `y`; null if the ray is parallel, points away, or meets it farther than `PLANE_REACH` from the eye.
  - `TrackEditorModel.frame_key() -> Vector3`: `(start.x, start.y, angle of start_dir)` - the 3D world (path coordinates) changes exactly when this changes; the view compensates (Task 7).
  - 3D ↔ plan: the existing `plan_to_path(w) -> Vector2` / `path_to_plan(v: Vector3) -> Vector2` are the only conversions the view uses.

- [ ] **Step 1: Write the failing test `test_editor_plane_hit`** (camera built like in `test_editor_view_dome`, desktop and dome):

```gdscript
func test_editor_plane_hit() -> void:
	var cam := Camera3D.new()
	cam.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.25), Vector3(0, 100, 0))
	var v := EditorView.new(cam, null, 2.0, 0.05, Vector2(1000, 800))
	var p: Variant = v.plane_hit(Vector2(500, 400), 10.0)
	check(p != null and near((p as Vector3).y, 10.0) and near((p as Vector3).z, -90.0, 0.5), "45 deg down onto y=10")
	cam.transform = Transform3D(Basis(Vector3.RIGHT, -0.001), Vector3(0, 100, 0))
	check(v.plane_hit(Vector2(500, 400), 0.0) == null, "near the horizon: beyond PLANE_REACH")
	cam.transform = Transform3D(Basis(), Vector3(0, 100, 0))
	check(v.plane_hit(Vector2(500, 100), 0.0) == null, "looking up: none")
	cam.free()
	var m := TrackEditorModel.new()
	m.set_start(Vector2(30, 40))
	check(m.plan_to_path(Vector2(30, 0)).is_equal_approx(Vector2(0, -40)), "no direction yet: -z")
	var k0 := m.frame_key()
	m.place_first(Vector2(130, 40))
	check(m.frame_key() != k0, "first straight turns the frame")
```

  (Adjust the construction to how `test_editor_view_dome` builds an `EditorView` outside the tree; keep the assertions.)
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** `plane_hit()` from `ray(pos)`; the zero-direction case in both conversions; `frame_key()`.
- [ ] **Step 4: Run, expect `0 failed`.**
- [ ] **Step 5: Commit** `feat: placing plane for the 3D editor`

---

### Task 5: GapPreview - open parts as flat ribbons

**Files:**
- Create: `scripts/editor/gap_preview.gd` (`class_name GapPreview extends MeshInstance3D`)
- Test: `tests/run_tests.gd` (new `test_gap_preview`)

**Interfaces:**
- Consumes: `TrackEditorModel.sample()`, `advance()`, `plan_to_path()`, `TrackPath.ROAD_WIDTH`.
- Produces:
  - `static func ribbon(m: TrackEditorModel, pos: Vector2, dir: Vector2, group: Array, y: float, col: Color) -> Array` → `[PackedVector3Array verts, PackedColorArray cols]`: triangles of a flat band `ROAD_WIDTH` wide along the group's samples (plan → path coordinates via `m.plan_to_path()`), at height `y + LIFT` (`LIFT := 0.3`), plus a darker centre line. No autoloads.
  - `func show_parts(parts: Array) -> void`: `parts` = `[{pos, dir, group, y, col}]`; builds one `ArrayMesh` (unshaded vertex colours, no depth write past `XRAY_ALPHA` like the height line) and assigns it; `[]` hides it.
  - Colours (constants): `PLACED := Color("#bbbb99")` (pieces of an open track / drawn into the gap), `SUGGEST := Color(1.0, 0.85, 0.2, 0.7)`, `CLOSING := Color(0.3, 1.0, 0.4, 0.7)`, `NO_FIT := Color(1.0, 0.25, 0.2, 0.7)`, `ANCHOR := Color(1.0, 0.85, 0.2)` (a short cross bar at the anchor pose).

- [ ] **Step 1: Write the failing test `test_gap_preview`**

```gdscript
func test_gap_preview() -> void:
	var m := TrackEditorModel.new()
	m.set_start(Vector2.ZERO)
	m.place_first(Vector2(0, -100))
	var e := m.end_pose()
	var r := GapPreview.ribbon(m, e[0], e[1], [TrackEditorModel.straight(40)], 6.0, GapPreview.SUGGEST)
	var vs: PackedVector3Array = r[0]
	check(vs.size() > 0 and vs.size() % 3 == 0, "triangles")
	var ok := true
	for v in vs:
		ok = ok and near(v.y, 6.0 + GapPreview.LIFT, 0.01)
	check(ok, "flat at the plane height")
	var far := 0.0
	for v in vs:
		far = maxf(far, Vector2(v.x, v.z).distance_to(m.plan_to_path(e[0])))
	check(far > 39.0 and far < 41.0 + TrackPath.ROAD_WIDTH, "40 m long (%f)" % far)
```

- [ ] **Step 2: Run `--import`, then the tests, expect FAIL.**
- [ ] **Step 3: Implement `GapPreview`.**
- [ ] **Step 4: Run, expect `0 failed`.**
- [ ] **Step 5: Commit** `feat: flat preview of open track parts in 3D`

---

### Task 6: GapMask - deleted pieces out of the built road

**Files:**
- Create: `scripts/editor/gap_mask.gd` (`class_name GapMask extends RefCounted`)
- Test: `tests/run_tests.gd` (new `test_gap_mask`)

**Interfaces:**
- Consumes: a built track node (`TrackNode.new().build(path, true)`), `TrackPath.center`, `TrackPath.piece_of`.
- Produces: `static func cut_out(node: Node3D, path: TrackPath, gone: PackedInt32Array) -> void` - for every `MeshInstance3D` below `node` that belongs to the road (not the ground / environment: skip nodes added by `EnvironmentBuilder`, identify them by name or group in `_build`), drops each triangle whose centroid's nearest centre sample (`path.center[i]`, 3D distance, spatial hash with cell 20 m) has `path.piece_of[i]` in `gone`. Works on a node not in the tree (worker thread). `gone` holds piece indices of the path the node was built from.

- [ ] **Step 1: Write the failing test `test_gap_mask`**

```gdscript
func test_gap_mask() -> void:
	var m := _editor_oval()
	var p := TrackPath.new(m.to_def("t"))
	var node := TrackNode.new().build(p, true)
	var before := _tri_centroids(node)
	GapMask.cut_out(node, p, PackedInt32Array([3]))
	var after := _tri_centroids(node)
	check(after.size() < before.size(), "triangles removed")
	var wrong := 0
	for c in after:
		if p.piece_of[_nearest_sample(p, c)] == 3:
			wrong += 1
	check(wrong == 0, "nothing of piece 3 left (%d)" % wrong)
	var kept := 0
	for c in before:
		if p.piece_of[_nearest_sample(p, c)] != 3:
			kept += 1
	check(after.size() == kept, "everything else kept")
	node.free()
```

  with test helpers `_tri_centroids(node: Node) -> PackedVector3Array` (all triangle centroids of all `MeshInstance3D` surfaces below it, in node space) and `_nearest_sample(p: TrackPath, v: Vector3) -> int` (brute force).
- [ ] **Step 2: Run `--import`, then the tests, expect FAIL.**
- [ ] **Step 3: Implement `GapMask.cut_out()`** (rebuild each surface with `SurfaceTool`/arrays keeping its material; surfaces left empty are removed).
- [ ] **Step 4: Run, expect `0 failed`.**
- [ ] **Step 5: Commit** `feat: cut deleted pieces out of the editor's built road`

---

### Task 7: HeightEditor3D works on an open track

**Files:**
- Modify: `scripts/editor/height_editor_3d.gd` (`setup()`, `_build()`, `_take()`, `changed()`, camera ~l.540-600, `_process()`, `handle()`, `_left_click()`, `_draw_*`)
- Modify: `scripts/editor/plan_nav.gd` (no built path: draw the plan from the model; `piece_at` in lap index space)

**Interfaces:**
- Consumes: Tasks 2-6.
- Produces (used by Task 8 / 9):
  - `path` may be null (nothing closed built yet). `built_for: Dictionary` - the `model.to_dict()` the shown road was built from (`{}`: none).
  - `place_y() -> float`: height of the placing plane - with a gap open and a built road: the road's centre height at the start of the first deleted piece; else `model.base`.
  - `mouse_plan() -> Variant`: plan point (Vector2) under the mouse on the placing plane (`view.plane_hit()` + `model.path_to_plan()`), null if none.
  - `show_open(preview: Array, closes: bool) -> void`: draws via a child `GapPreview`: head and tail pieces that are not part of the shown road (a new track, a loaded gap, pieces drawn into the gap) in `PLACED`, `preview` in `SUGGEST` or `CLOSING`, the anchor mark.
  - `top_view() -> void`: camera pitch to `PITCH_TOP := 1.5700` (straight down; `PITCH_MAX` raised to it; `_place_camera()` uses `Vector3.FORWARD` as up vector when looking straight down).
  - signal `placed_click(at: Vector2)` - a left click on an open track that hit the placing plane (Task 8 decides what it places).
- Behaviour:
  - Closed lap: as today (rebuild in the worker thread, heights, checks).
  - Gap open: no rebuild; the last closed build stays, `GapMask.cut_out()` (in the worker thread on a copy built from `built_for`) hides the deleted pieces; height tools (points, waves, holds, loops, B, C) do nothing.
  - Nothing closed built yet: no road; ground grid at y = 0 and the open parts only; camera target = plan bounds of the model (or 400 m around the start), starts in `top_view()`.
  - When `model.frame_key()` changes, `_c`, `_target_c`, `_pivot` and `_yaw` are turned / moved by the same change, so the picture does not jump.

- [ ] **Step 1: Write a scripted scene check** `.tmp_dbg/editor3d_open.tscn` + `.gd` (not committed, see the recipe in the project memory: `TrackEditor`/`HeightEditor3D` with autoloads, `push_input()`, `XrManager.save_screenshot()`, `get_tree().quit()`), with three cases, each printing `OK <case>` or `FAIL <case>`:
  1. new model: `HeightEditor3D` set up with an empty model → no error, camera pitch == `PITCH_TOP`, `mouse_plan()` under the screen centre is near the plan centre of the view.
  2. `_editor_oval()`-like closed track (load an example track) → `delete(3,3)`: `path` still set, the shown road has fewer triangles, height click on a point does not select it.
  3. a model loaded from a dict saved with a gap → `path == null`, the preview mesh has triangles for head and tail.
  Run: `timeout 90 $GODOT --rendering-driver vulkan --xr-mode off --path . res://.tmp_dbg/editor3d_open.tscn -- --no-xr`; expect three `OK` lines.
- [ ] **Step 2: Run it, expect FAIL lines.**
- [ ] **Step 3: Implement the behaviour above.**
- [ ] **Step 4: Run the scene check (three `OK`) and the test suite (`0 failed`); look at the screenshot of case 3.**
- [ ] **Step 5: Commit** `feat: the 3D editor shows open tracks and gaps`

---

### Task 8: One editor - building, deleting, stepping in 3D

**Files:**
- Modify: `scripts/editor/track_editor.gd` (remove `_mode`, `_set_mode()`, `_toggle_mode()`, Tab, the mode button, `_draw()`, `_draw_grid()`, `_draw_piece()`, `_draw_start()`, `to_screen()`/`to_world()`, `zoom`, `view_center`, `_panning`; `_ready()` always creates the 3D view (today in `_set_mode("height")`); `--editor-heights` is ignored; merge `_input()` and `_height_key()` into one key handler; `_update()` drives `HeightEditor3D.show_open()`; `ui_at()` without the mode check)
- Modify: `scripts/editor/height_editor_3d.gd` (marking pieces: click on the road marks its group (`group_range`), Shift+click a stretch; marked pieces drawn in `PIECE_ON` like the selected piece; right click without turning on a marked piece → deletes)
- Modify: `scripts/editor/editor_help.gd` (one section list `EDITOR` replaces `PLAN` + `HEIGHT`; `sections()` takes no mode)
- Modify: `scripts/core/lang.gd` (German entries for new / changed texts)

**Interfaces:**
- Consumes: `delete()`, `group_range()`, `piece_at()` (Task 2), `stepped()` (Task 3), `undo()`/`redo()` (Task 1), `mouse_plan()`, `placed_click`, `show_open()`, `top_view()` (Task 7).
- Keys and mouse (help texts follow this table):
  - Click on the plane, open track: start point / end of the start straight / place the suggestion (green: closes the lap or the gap). O / Shift+O loop, K / Shift+K corkscrew (as today, mouse = `mouse_plan()`).
  - Q / E: angle of the suggested curve down / up; Shift+Q / Shift+E: radius down / up (`stepped()`). The stepped choice is kept until it is placed or the mouse moves on by more than 10 m on the plane; then the mouse suggests again.
  - Click on the road: mark its piece (with its run-out); Shift+click: a stretch; Ctrl+click on a height point: as today.
  - Right click (not dragged) or Delete on marked pieces: `model.delete()`; refused → flash `"ONLY NEXT TO THE GAP"` (gap open) or `"NOT POSSIBLE - THE WHOLE LAP"`. Right click on a point / wave / hold: deletes that, as today. Delete with a point / wave / hold selected: that, as today.
  - Esc / Ctrl+Z: `undo()`; Ctrl+Y: `redo()`; T: `top_view()`; R: reverse (closed lap); H help; Ctrl+S save.
  - Cursor keys: selected height point / wave / hold / loop as today; marked pieces on a closed lap: `nudge()` (Task 9 wires the drag; the keys come here).
  - Status line texts: `"CLICK THE START POINT"`, `"CLICK THE END OF THE START STRAIGHT (ACROSS OR UP/DOWN)"`, `"CLICK = PLACE  Q/E = ANGLE  SHIFT+Q/E = RADIUS  ESC = UNDO"`, `"FILL THE GAP TO THE YELLOW MARK - CLICK NEXT PIECES TO WIDEN IT"`, `"LAP CLOSED - SAVE OR TEST DRIVE"`; each followed by `"H = HELP: KEYS AND MOUSE"`.

- [ ] **Step 1: Extend the scene check** with a case `edit_flow`: load an example track, mark piece 3 by a click on its road (`push_input`), right click → `model.has_gap()`; Shift+click... (mark the next tail piece) + Delete → tail shorter; press E twice → suggested curve angle went up two places; click near the anchor with the closing suggestion → `model.closed`; Ctrl+Z ×2 → whole lap again; Tab does nothing. Print `OK edit_flow`. And a case `new_track`: empty editor, three clicks build start, start straight and a curve; Esc removes the curve.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** the merge and the input table; help `EDITOR` sections: "Building", "Pieces of a closed lap", "Heights", "View"; translations.
- [ ] **Step 4: Run the scene check (all `OK`) and the test suite (`0 failed`, `test_translations` included).**
- [ ] **Step 5: Commit** `feat: one 3D track editor - build, delete and replace pieces`

---

### Task 9: Moving marked pieces and the start line in 3D

**Files:**
- Modify: `scripts/editor/height_editor_3d.gd` (left drag on a marked piece / on the start mark), `scripts/editor/track_editor.gd` (`_drag_*` reworked from screen to plane coordinates, `_nudge()`)

**Interfaces:**
- Consumes: `moved()`, `move_block()`, `nudge()`, `start_spot()`, `move_start()` (model, unchanged), `plane_hit()` (Task 4), `GapPreview` (Task 5).
- Behaviour: closed lap only. Left drag starting on a marked piece: the plane is horizontal at the road height under the drag start; offset = plane hit − start hit, in plan metres, rounded to whole metres; the moved lap (`moved()`) is drawn with `GapPreview` (block + fills in `CLOSING`, `NO_FIT` red when `{}`), the built road stays until release; release → `move_block()` + full rebuild. Left drag on the start line (a mark across the road at the start, `PIECE_ON` style): `start_spot()` on the plane at the start's height, release → `move_start()`. A click without moving (< `CLICK_SLOP` px) marks as usual. Cursor keys with marked pieces: `nudge()` with plan directions taken from the camera yaw (key Up = away from the viewer, snapped to the nearest of ±x / ±z).

- [ ] **Step 1: Extend the scene check** with `move_flow`: example track, mark piece 2, drag by 20 m across → `model.pieces` changed, closed, `_closes()`-equivalent check (end pose == start pose within 0.01); Ctrl+Z → the old pieces; drag the start line 10 m along the start straight → start moved; Up key with a marked piece → `nudge` happened (pieces changed).
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the scene check (all `OK`) and the test suite (`0 failed`).**
- [ ] **Step 5: Commit** `feat: drag marked pieces and the start line in the 3D editor`

---

### Task 10: Whole check and clean-up

**Files:**
- Modify: `scripts/editor/track_editor.gd`, `scripts/editor/height_editor_3d.gd` (doc comments at the top describe the one editor; no leftover plan-stage code), `README.md` if it describes the two editor stages.

- [ ] **Step 1:** `grep -n "_mode\|KEY_TAB\|\"plan\"\|undo_height\|snapshot_heights" scripts/editor` → no hits except unrelated ones.
- [ ] **Step 2:** Test suite → `0 failed`. Scene check → all `OK`.
- [ ] **Step 3:** Load every official track in admin mode in the scene check (`TrackLibrary`), save to a temp id, compare `to_dict()` before / after → equal (format unchanged).
- [ ] **Step 4:** Desktop VR panel: run with `--editor-vr-screen` and take a screenshot of a gap with preview; hand the user the VR check on the headset (cannot be done from the CLI).
- [ ] **Step 5: Commit** `docs: describe the unified 3D track editor`
