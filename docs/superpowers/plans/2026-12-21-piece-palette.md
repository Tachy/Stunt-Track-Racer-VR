# Piece Palette Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A bar on the right of the track editor with 5 tiles (curves and straights, loop left/right, corkscrew left/right) showing real 3D road miniatures; a loop or corkscrew tile places its piece at the open end, sized by the tile's dropdown.

**Architecture:** Pure logic (which tiles, sizes, which group a tile places, when tiles act) in a class_name RefCounted `PieceTiles`. Miniatures are `PieceMini` nodes built with the track's own road builder (TrackPath + TrackNode on a short open def). A 2D `PiecePalette` Control in the editor's viewport holds the tiles and dropdowns; each frame it puts every miniature in 3D in front of its tile (desktop: on the camera ray through the tile; VR: on the screen sphere via EditorView). TrackEditor lays it out, counts it in ui_at() and places through `_place()`.

**Tech Stack:** Godot 4.7.2, GDScript.

**Spec:** docs/superpowers/specs/2026-12-21-piece-palette-design.md

## Global Constraints

- Godot: `GODOT="D:/Eigene_Programme/Godot 4/Godot_v4.7.2-stable_win64_console.exe"`.
- Suite: `$GODOT --headless --xr-mode off --path . --script res://tests/run_tests.gd`; last line `N passed, M failed` must read `0 failed`. "ERROR: Decompression failed." is known noise.
- Scene check: `timeout 300 "$GODOT" --rendering-driver vulkan --xr-mode off --path . res://tests/editor_scene_check.tscn -- --no-xr [--case=<name>]`; every case prints `OK <case>`.
- After adding a class_name script run `$GODOT --headless --path . --import` once.
- Testable logic in class_name scripts without autoload references (--script mode cannot compile XrManager etc.).
- Tiles in this order: `normal`, `loop_l`, `loop_r`, `cork_l`, `cork_r`. Side: right = +1, left = -1 (as O / K; Shift = left).
- Loop dropdown: radius 8 .. 30 m in 2 m steps (TrackEditorModel.LOOP_R_MIN / LOOP_R_MAX), default TrackPath.LOOP_RADIUS (12). Corkscrew dropdown: Corkscrew.L_MIN .. L_MAX in Corkscrew.L_STEP (80 .. 160 by 10), default Corkscrew.L_DEFAULT (100). Sizes kept per editor session only; O / K do not change them.
- The `normal` tile never places; it is always highlighted. Loop / corkscrew tiles highlight under the mouse only.
- Tiles act only while there is an open end: `model.has_start and model.start_dir != Vector2.ZERO and not model.closed`. Otherwise drawn dimmed; a click flashes a hint and changes nothing.
- Placing goes through `TrackEditor._place(group)` (undo step, rebuild, flash on closing).
- O and K keys unchanged.
- Hover: the hovered miniature turns about its vertical axis, one turn in 4 s; on leaving it turns back to its rest angle.
- Miniatures are rebuilt only when their size changes (no per-frame mesh building).
- English in code/docs; German entries in scripts/core/lang.gd for every new UI text.
- Commits: conventional (`feat:`, `fix:`, `test:`, `docs:`), ending with
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` and
  `Claude-Session: https://claude.ai/code/session_01WYV5w3CpmKCHB5PAWMXm3q`.
- Never delete files you did not create (also not gitignored ones).

## Review Focus

1. A click on a tile or in an open dropdown must not also reach the 3D field (no piece placed by the field, no mark): ui_at() covers the bar and its popups.
2. Tiles on a closed lap, before the start straight and with a gap open: dimmed / acting exactly per the constraint; with a gap open a tile places at the head end like the mouse.
3. Ctrl+Z after a tile placing takes back exactly that piece (one step), Ctrl+Y redoes it.
4. Changing a dropdown rebuilds only that tile's miniature, once; hovering and moving the camera build nothing.
5. The miniature stays in front of its tile while the camera turns, zooms or the window is resized (desktop) and while the head moves (VR: fixed to the dome).

---

### Task 1: PieceTiles logic and sized loop / corkscrew groups

**Files:**
- Modify: `scripts/editor/track_editor_model.gd` (loop_group, corkscrew_group near line 343)
- Create: `scripts/editor/piece_tiles.gd`
- Test: `tests/run_tests.gd` (new `test_piece_tiles`, add it to the test list at line 18)

**Interfaces:**
- Produces:
  - `TrackEditorModel.loop_group(side: int, radius := TrackPath.LOOP_RADIUS) -> Array` - the loop piece carries `"r": radius` only when radius differs from TrackPath.LOOP_RADIUS (keeps old tracks' dicts unchanged).
  - `TrackEditorModel.corkscrew_group_len(side: int, length: float) -> Array` - length clamped to L_MIN..L_MAX and snapped to L_STEP; `corkscrew_group(side, mouse)` calls it.
  - `class_name PieceTiles extends RefCounted` with `const KINDS := ["normal", "loop_l", "loop_r", "cork_l", "cork_r"]`, `var loop_r := TrackPath.LOOP_RADIUS`, `var cork_len := Corkscrew.L_DEFAULT`, `static func loop_sizes() -> Array` (floats 8..30 step 2), `static func cork_sizes() -> Array` (80..160 step 10), `static func acts(model: TrackEditorModel) -> bool`, `func pieces(kind: String) -> Array` (the pieces a miniature shows: normal = `[straight(20), curve("R", 90, 55)]`, loops / corkscrews = the bare piece dict with side and size), `func group(kind: String, model: TrackEditorModel) -> Array` (normal: `[]`; else the model group).

- [ ] **Step 1: Write the failing test** `test_piece_tiles`:

```gdscript
func test_piece_tiles() -> void:
	var m := TrackEditorModel.new()
	check(not PieceTiles.acts(m), "no start: tiles do not act")
	m.set_start(Vector2.ZERO)
	check(not PieceTiles.acts(m), "no start straight: tiles do not act")
	m.place_first(Vector2(0, -100))
	check(PieceTiles.acts(m), "open end: tiles act")
	var t := PieceTiles.new()
	check(t.group("normal", m).is_empty(), "the normal tile places nothing")
	t.loop_r = 20.0
	var g := t.group("loop_l", m)
	check(g[-1]["t"] == "O" and int(g[-1]["side"]) == -1 and near(TrackEditorModel.loop_radius(g[-1]), 20.0), "loop left, radius 20")
	check(not m.loop_group(1)[-1].has("r"), "default loop: no radius key")
	t.cork_len = 133.0
	var k := t.group("cork_r", m)
	check(k[-1]["t"] == "K" and int(k[-1]["side"]) == 1 and near(float(k[-1]["l"]), 130.0), "corkscrew right, length snapped to 130")
	check(near(float(m.corkscrew_group_len(1, 500.0)[-1]["l"]), Corkscrew.L_MAX), "length clamped")
	check(PieceTiles.loop_sizes()[0] == 8.0 and PieceTiles.loop_sizes()[-1] == 30.0 and PieceTiles.loop_sizes().size() == 12, "loop sizes 8..30 by 2")
	check(PieceTiles.cork_sizes() == [80.0, 90.0, 100.0, 110.0, 120.0, 130.0, 140.0, 150.0, 160.0], "corkscrew sizes")
	m.place(g)
	check(m.pieces[-1]["t"] == "O", "placed")
	check(m.undo() and m.pieces[-1]["t"] != "O", "one undo step")
	check(t.pieces("normal").size() == 2 and t.pieces("cork_l")[0]["t"] == "K", "miniature pieces")
```

- [ ] **Step 2:** Run the suite; expect FAIL (PieceTiles unknown / test errors).
- [ ] **Step 3:** Implement the interfaces above; run `--import`.
- [ ] **Step 4:** Run the suite; expect `0 failed`.
- [ ] **Step 5:** Commit `feat: piece tiles - sized loop and corkscrew groups for the palette`.

---

### Task 2: PieceMini - a road miniature from the track's road builder

**Files:**
- Create: `scripts/editor/piece_mini.gd`
- Test: `tests/run_tests.gd` (new `test_piece_mini`)

**Interfaces:**
- Consumes: `PieceTiles.pieces(kind)`.
- Produces: `class_name PieceMini extends Node3D`, `static func build(pieces: Array, size: float) -> PieceMini` - road of def `{"name": "mini", "base": 0.0, "pieces": [straight(8)] + pieces + [straight(8)], "heights": []}` built with `TrackPath.new(def)` and `TrackNode.new().build(path)`, child of a `body: Node3D` that is centred on the origin and uniformly scaled so the largest extent is `size`; `var rest_yaw: float`; `func spin(dt: float, hovered: bool) -> void` (turns `body` about its y axis per the hover rule); `func extent() -> AABB` (scaled bounds, local).

Note: a probe showed TrackPath and TrackNode build such an open def without errors, but `path.bounds()` looked too small for the corkscrew; compute the miniature's bounds from the built meshes (or path.center with the road's half width), not from `bounds()`, and check it with a screenshot.

- [ ] **Step 1: Write the failing test** `test_piece_mini`: for every kind of `PieceTiles.KINDS`, build with size 1.0 and check: more than 0 triangles (count as in tests/editor_scene_check.gd `_triangles`), `extent()` inside a 1.02 cube around the origin and its largest side > 0.95; the loop's extent is taller (y) than 0.5, the normal tile's extent is flat (y < 0.25); after `spin(1.0, true)` the body's yaw changed by about TAU/4, after `spin(10.0, false)` it is back at `rest_yaw` (within 0.01). Free the nodes.
- [ ] **Step 2:** Run the suite; expect FAIL.
- [ ] **Step 3:** Implement `PieceMini`; `--import`.
- [ ] **Step 4:** Suite `0 failed`.
- [ ] **Step 5:** Commit `feat: road miniatures of the editor's pieces`.

---

### Task 3: PiecePalette - the bar, its dropdowns and the miniatures in 3D

**Files:**
- Create: `scripts/editor/piece_palette.gd`
- Test: `tests/run_tests.gd` (new `test_piece_palette_layout`)

**Interfaces:**
- Consumes: `PieceTiles`, `PieceMini`, `EditorView` (`ray(pos)`, `sphere_point(pos)`, `dome`, `radius`, `pixel_metres`).
- Produces: `class_name PiecePalette extends Control` with
  - `var tiles := PieceTiles.new()`; `signal tile_pressed(kind: String)`
  - `func setup(world_parent: Node3D, view: EditorView) -> void` (creates the 5 miniatures under world_parent)
  - `func place_in(r: Rect2) -> void` - lays the tiles out top-down in r (one column; a tile = a square for the miniature plus, for loop / corkscrew, an OptionButton under it)
  - `func set_acts(on: bool) -> void` (dimmed when off)
  - `func tile_at(pos: Vector2) -> String` ("" if none), `func covers(pos: Vector2) -> bool`
  - `func hovered() -> String`
  - `func mini_spot(kind: String) -> Transform3D` - where the miniature stands: desktop `from + dir * DESK_DEPTH` on `view.ray(tile centre)`, scaled so it spans about 80 % of the tile (via `pixel_metres`); VR (`view.dome != null`): on the sphere direction of the tile centre at `view.radius * MINI_DEPTH_FACTOR` (MINI_DEPTH_FACTOR 0.95), facing the sphere's centre, scaled by the tile's angle
  - `_process(dt)`: moves each miniature to `mini_spot`, `spin(dt, kind == hovered())`; on a dropdown change sets `tiles.loop_r` / `tiles.cork_len` and rebuilds that tile's two miniatures (left and right) once.
- Miniatures draw over the track and, in VR, over the screen sphere (whose material is transparent, `no_depth_test`, `render_priority` 20): give them a material path that is visible there (e.g. a later render priority in the transparent pass, or the tile area of the screen left fully transparent) - verify on a desktop screenshot; the VR look is checked by the user.

- [ ] **Step 1: Write the failing test** `test_piece_palette_layout` (no autoloads: an EditorView with a plain Camera3D in a test SubViewport or the test's own root, as test_editor_plane_hit does): `place_in(Rect2(1700, 100, 200, 900))` -> every kind's `tile_at` of its own tile centre is that kind, `covers()` false left of the rect; desktop `mini_spot("loop_l").origin` projects (camera.unproject_position) within 5 px of the loop tile's square centre; with a dome view (`EditorView.new(cam, dome, 2.0, 0.05, Vector2(3200, 2200))`) the spot lies 1.9 m (+-0.01) from the dome origin along `sphere_point(tile centre)`'s direction; changing the loop dropdown to 20 sets `tiles.loop_r == 20.0`.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement; `--import`.
- [ ] **Step 4:** Suite `0 failed`.
- [ ] **Step 5:** Commit `feat: the piece palette bar with 3D miniatures`.

---

### Task 4: The palette in the track editor

**Files:**
- Modify: `scripts/editor/track_editor.gd` (_ready / _build_bar, `_update` layout near line 505, `ui_at` near line 868, `_open_3d` near line 835 for setup with `world_parent` and `view`)
- Modify: `scripts/editor/editor_help.gd` (Building section), `scripts/core/lang.gd`
- Test: `tests/editor_scene_check.gd` (new case `palette`, add to CASES and the match)

**Interfaces:**
- Consumes: `PiecePalette` (Task 3), `TrackEditor._place(group)`, `_flash(text)`.
- Layout: desktop - a column at the right edge of `_ui()` (about 190 px wide, from below the top bar to above the status line); VR - right of `ui_rect` inside the viewport (`ui_rect.end.x + 20`), same height. `ui_at(pos)` also returns true for `_palette.covers(pos)` (dropdown popups are embedded subwindows and already count).
- On `tile_pressed(kind)`: not `PieceTiles.acts(model)` -> `_flash(Lang.t("TILES NEED AN OPEN END"))`; `normal` -> nothing; else `_place(_palette.tiles.group(kind, model))`. `_update()` calls `_palette.set_acts(PieceTiles.acts(model))`.
- Help rows (Building): `["Bar on the right", "Loop / corkscrew: click places it at the open end (size: its list)"]`, `["Mouse over a piece", "It turns"]`; German entries for these and "TILES NEED AN OPEN END".

- [ ] **Step 1: Write the failing scene case** `case_palette`: a new track with start and start straight (as `case_new_track_build` builds one) in the whole editor; then
  - push a click on the `loop_r` tile centre -> `m.pieces[-1]` is a loop with side 1, one more undo step, and no other piece placed;
  - select loop radius 20 through the OptionButton (`select()` + `item_selected.emit`) and click `loop_l` -> last piece side -1, radius 20;
  - corkscrew dropdown 140, click `cork_r` -> last piece K, l 140;
  - Ctrl+Z -> the corkscrew is gone, Ctrl+Y -> back;
  - `te.ui_at(tile centre)` true; a click on the `normal` tile changes nothing (pieces equal);
  - move the mouse onto `loop_l`, wait 0.5 s: its miniature's body yaw changed; move off, wait 4 s: back at rest;
  - close the lap (as an existing case does) -> clicking `loop_r` changes nothing and the status line shows the flash text;
  - save a screenshot of the editor with the bar (`get_viewport().get_texture().get_image().save_png(...)` into the screenshots folder) for a visual check.
- [ ] **Step 2:** Run `--case=palette`; expect FAIL.
- [ ] **Step 3:** Implement the integration, help and Lang entries.
- [ ] **Step 4:** All scene cases OK and suite `0 failed`; look at the screenshot: five tiles at the right, miniatures in front of their tiles, road visible behind.
- [ ] **Step 5:** Commit `feat: piece palette in the track editor - loops and corkscrews by click`.

---

### Task 5: Docs and memory of the verification

**Files:**
- Modify: `scripts/editor/track_editor.gd` header comment (keys/mouse list), `scripts/editor/vr_editor_host.gd` header (the bar right of the controls, miniatures in 3D)

- [ ] **Step 1:** Update the header comments to describe the bar (where it is, what a tile does, hover turn, VR depth).
- [ ] **Step 2:** Suite and all scene cases once more; record the numbers in the task report.
- [ ] **Step 3:** Commit `docs: describe the piece palette`.
