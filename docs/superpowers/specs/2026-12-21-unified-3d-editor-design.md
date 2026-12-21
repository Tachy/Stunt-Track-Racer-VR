# Unified 3D track editor - design

**Why:** the editor should be more flexible. Today a track is drawn in a 2D
plan stage and its heights are set in a separate 3D stage (Tab). Changing a
piece in the middle of a finished lap means cutting it in the plan, redrawing
the gap and going back to the heights. The user wants one editor in 3D where
single pieces can be deleted and replaced by others, without switching stages.

## Approaches

- **A - open parts as a light preview (picked by the user).** While the lap is
  open (a new track, or a gap after deleting), the last built 3D road stays
  visible, deleted pieces are hidden, new pieces and the closing suggestion are
  drawn as a flat ribbon. The real road is built (as today) once the lap is
  closed again. Race and track code (`TrackPath`, tunnels, pits, AI) stay as
  they are.
- B - teach `TrackPath` open chains, so every piece is real road while
  building. Rejected: deep change in code the race depends on (everything
  assumes a closed lap), most effort and most risk.
- C - first editing in 3D, plan stage kept for new tracks, removed later.
  Rejected as a goal: the user wants one editor for everything. (Building it
  in steps is still the builder's call, see below.)

## Behaviour (decided with the user)

- **One editor, in 3D.** The 2D plan stage and the Tab switch go away. A new
  track is also started in 3D. The navigation map (`PlanNav`, top left) stays.
- **Delete:** click a piece on the road to mark it (with its run-out, as
  today); Shift+click marks a stretch. Deleting leaves a gap; the rest of the
  lap stays where it is (`TrackEditorModel.cut()`).
- **Replace = delete + extend.** There is no swap command. New pieces are only
  added at the end before the gap (as at the end of a new track). The solver
  that closes a lap also closes the gap onto its anchor (`closing_group()` /
  `_bridge()`); its suggestion is shown green, a click takes it. If there is
  no room or no solution, the user deletes more neighbouring pieces.
- **Deleting with a gap open:** clicking a piece next to the open gap - on
  the head side or on the tail side (after the anchor) - deletes it too and
  widens the same gap. Only one gap at a time: elsewhere on the lap nothing
  can be deleted until the gap is closed again. A new, not yet closed track
  has no deleting in the middle: Esc / Ctrl+Z take back the last piece, as
  today. (Today `cut()` works on a closed lap only, so the model needs this.)
- **Choosing a piece:** as today the mouse suggests the piece that fits best
  (`candidate()`); in addition the user can step through the angles and radii
  of that suggestion. Loop (O / Shift+O) and corkscrew (K / Shift+K) as today.
  Must work in VR without an extra menu.
- **Moving marked pieces stays** (`moved()` / `move_block()` / `nudge()`):
  dragged, the pieces keep their direction, the gaps before and after are
  filled, a plain straight next to them gets longer, shorter or goes; cursor
  keys move by the 5 m grid. Height points go along as today.
- **Driving** (test drive, practice) only with a closed lap, as today.
- **Heights:** profile points, waves (W), held banking (U), kinks (C), loop
  radius, drawbridge (B) as today, only on a closed lap. Height points and
  waves on deleted pieces go, those on the rest follow (as `cut()` does).
- **Everything else of the plan stage stays:** start line dragging, reversing
  the lap (R), undo / redo, crossing and other problem marks, save / load,
  admin mode for official and example tracks.

## My calls (proposals the user did not decide)

- **Placing in 3D:** the mouse ray meets a horizontal plane at the height of
  the end the next piece is added to (for a new track: the base height). The
  hit point is the "mouse" for `candidate()`, `near_target()` etc. - the model
  keeps working in plan coordinates.
- **Dragging marked pieces:** horizontally, on the plane at their height; the
  height itself is changed through the height points.
- **Camera:** the existing orbit camera may tilt down to a straight top view,
  so the old plan view is just one camera position. A new track starts in top
  view over the empty ground.
- **Stepping through pieces:** keys (the mouse wheel is the camera distance).
  Exact keys are the builder's call; they must be in the help and usable in VR.
- **Cursor keys** act on what is selected: a height point / wave / hold / loop
  as today, marked pieces: nudge by the grid.
- **One undo history** for plan and height actions (today separate group,
  plan and height stacks), so Ctrl+Z always undoes the last thing done, step
  by step: after a gap was closed it reopens that gap, the next step brings
  the deleted pieces back; Ctrl+Y redoes across all of it, height edits
  included. Today `cut()` / `place()` clear the redo and plan stacks and
  `_join()` drops the cut state, so this means whole-state snapshots
  (pieces, start, tail and anchor, cut state, heights, waves) - a rewrite of
  the undo system, to be done before the new edit actions, not retrofitted.
- **Preview drawing:** the open part is drawn without the worker-thread road
  build (a simple mesh / lines), so placing stays smooth, also in VR.

## Constraints

- Track file format (`to_dict()` / `from_dict()`, TrackLibrary) unchanged:
  every existing own, example and official track loads and saves as before.
- No change to `TrackPath`, `TrackNode`, race, AI or physics code.
- Desktop and VR (`EditorView`, `VrEditorHost`) both work.
- Geometry logic stays in `TrackEditorModel` (headless tested); new model
  logic gets headless tests in `tests/run_tests.gd`.
- Help (`EditorHelp`) and all texts translated (`Lang`), the translation test
  passes.

## Goals, non-goals, anti-goals

- Goal: any piece of a finished lap can be deleted and replaced in 3D without
  leaving the view; a whole track can be built there.
- Non-goals: drivable or fully built open tracks; new piece types; changes to
  the solver's catalogue; a swap command that keeps the rest of the lap
  attached and rotates it.
- Anti-goals (a failure even if it works): any feature of today's plan stage
  lost; the view stuttering while placing or dragging (worst in VR); old
  tracks loading differently.

## Left to the builder

- Order of the work (e.g. editing on a closed lap first, then building a new
  track in 3D, removing the plan drawing code last).
- How the open preview is drawn and how the hidden / deleted part of the last
  built road is masked.
- Exact keys and mouse buttons where the 3D stage already uses one (right
  click deletes a height point and turns the camera); clicks must stay
  unambiguous.
- How `TrackEditor` and `HeightEditor3D` are split or merged.

## Addendum (user, 2026-12-21): placed open pieces rendered at once

Placed pieces of an open lap (a new track, or pieces placed into a gap)
are shown as real road right away, no longer only as flat ribbons:
- Built with TrackPath in its open mode (TrackPath.new(def, true), as the
  piece palette's miniatures) and TrackNode see-through, on the worker thread
  like the closed build; until a build is there the flat ribbon shows.
- Flat at the placing height (place_y); heights, waves and ramps come only
  with a closed lap, as before.
- The suggestion under the mouse stays a flat coloured ribbon (green /
  yellow); marked pieces keep their red highlight as a flat ribbon over the
  road; the crossing rings stay.
