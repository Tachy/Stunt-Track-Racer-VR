# Piece palette in the track editor - design

Status: agreed with the user (2026-12-21), builds on the unified 3D editor
(docs/superpowers/specs/2026-12-21-unified-3d-editor-design.md).

## Why

Today the special pieces are hidden behind keys (O loop, K corkscrew, Q/E
for a curve's angle and radius) or come from the mouse suggestion. The user
wants them visible and clickable: a bar on the right with the pattern pieces
as small 3D models; a click puts the piece at the open end. In VR this is the
clou: the pieces in the bar are real spatial models, not pictures.

## Goals

- A bar on the right side of the editor with 5 tiles: "curves and
  straights", loop left, loop right, corkscrew left, corkscrew right.
- Each tile shows the piece as a real 3D road model (same road look as the
  track: road surface, edges/walls, colours), seen at a slant from above.
- Mouse over a tile (VR: the pointer): its model turns slowly about the
  vertical axis. The others stand still.
- "Curves and straights" is the normal mode, the one that exists now: the
  mouse suggestion in the field picks straight or curve, length, angle and
  radius (Q/E stepping), a click in the field places. Its tile is the
  active one (highlighted) whenever no other mode applies; it has no
  dropdown. A click on it sets this mode (user).
- Loop tiles: a dropdown, opened with the mouse, chooses the loop's radius
  (LOOP_R_MIN 8 .. LOOP_R_MAX 30 m). A click on the tile places the loop
  (model.loop_group(side) with that radius), same as O / Shift+O.
- Corkscrew tiles: a dropdown chooses its length (Corkscrew L_MIN 80 ..
  L_MAX 160 m, L_STEP 10). A click on the tile places it at the open end.
- The tile's model shows the size chosen in its dropdown.
- Desktop: the bar is at the right edge of the window. VR: the bar is on the
  right part of the screen sphere (VrEditorHost), the models standing there
  at the sphere's depth as real 3D objects (stereo); the pointer hits them
  at their real depth, as it hits the road today.
- Undo: a placed piece is one undo step, as every placing today.

## Non-goals

- Height elements (ski jump, ramp, wave, steep wall, drawbridge) are not
  pieces and not in the bar: jumps are modelled with heights on straights,
  as before (user).
- No new piece kinds, no new sizes: the bar shows what the model already
  has (ANGLES, RADII, loop LOOP_R_MIN..MAX, corkscrew L_MIN..L_MAX).
- No dropdown for track pieces (curves, straights): their size is solved
  in the field (user).
- No change to how a gap is closed or how pieces are deleted/moved.

## Anti-goals

- Flat pictures (rendered thumbnails) in VR: that loses the point of the bar.
- A model in the bar that looks different from what gets placed.
- The bar covering the place where the user builds; clicks on the bar must
  not fall through to the 3D field (ui_at).
- Stutter: building the tile models must not hitch the frame (build once,
  rebuild a loop or corkscrew tile only when its size changes).

## Behaviour around the edges (my calls, to be corrected)

- Tiles act only while there is an open end (a new track after the start
  straight, or a gap). Before the start straight and on a closed lap they
  are shown dimmed and a click does nothing but flash a hint.
- With a gap open, a tile places at the end of the head (where placing goes
  today; model.place()). If the piece closes the gap exactly it closes it
  like any other placing; if it does not fit nothing special happens (the
  gap stays open, as with a mouse-placed piece).
- A dropdown starts at the size last used (loop: the model's default
  radius; corkscrew: 100 m (Corkscrew.L_DEFAULT)).
- A loop or corkscrew tile places at once; the editor stays in (or goes
  back to) the normal mode, so the next click in the field builds on with
  the mouse suggestion. The normal tile's click is therefore needed only to
  show / confirm that mode; it never places anything itself.
- The corkscrew's length comes from its dropdown, not from the mouse (the
  K key keeps the mouse length).
- The dropdowns work in VR too (user: the bar goes onto the sphere). They
  are ordinary 2D controls of the editor's viewport, placed right of the
  existing controls (in VR the viewport spans the whole sphere band, so the
  pointer reaches them as it reaches the top bar); only the tile models
  are 3D. ui_at() counts the bar and an open dropdown as controls.
- There is no new mode state: loops and corkscrews place at once, so the
  "curves and straights" tile is simply always highlighted (the field
  always builds with the mouse suggestion); a click on it does nothing
  else. Loop and corkscrew tiles are highlighted only under the mouse.
- A loop or corkscrew placed from a tile goes through the same model call
  as O (loop_group) and K (corkscrew_group, with the dropdown's length
  instead of the mouse's), so it fits wherever O / K fit; crossings or
  steep spots show as they do today.
- Dropdown sizes are kept for the session only (not saved), and O / K do
  not change them.
- Hover rotation: about one turn in 4 s; on leaving the tile the model
  turns back to its rest angle.
- Help (H) and the German texts (Lang) get the bar's rows.

## Approaches

1. **Real 3D models in the scene (chosen).** The miniatures are small
   MeshInstance3D nodes fixed to the camera (VR: to the dome at the
   sphere's depth; desktop: in front of the camera at the right edge, or in
   an overlay viewport with its own camera). Truly spatial in VR, the
   pointer hits them at their depth. Needs its own hit test and layout.
2. Rendered thumbnails per tile (SubViewport textures on Controls). Simpler
   and identical on desktop and VR, but flat in VR - it drops the user's
   clou. Rejected.
3. Draw the pieces as 2D outlines. Rejected for the same reason and it
   would not show loops and corkscrews.

## Constraints

- Godot 4.7.2, GDScript. Testable logic in class_name scripts without
  autoload references (tests run with --script).
- The road geometry of a miniature comes from the same road builder as the
  track (TrackPath / TrackNode / MeshKit), so loop and corkscrew look as
  they will on the track. How a single piece is turned into a road model
  (a small TrackPath of its own, a piece-only sampler, ...) is the
  builder's choice.
- VR: VrEditorHost's sphere (DOME_RADIUS 2 m, DEG_PER_PX 0.05,
  UI_PX 1500x860 in the middle). The bar sits right of the existing
  controls on the sphere; the pointer's depth over a tile is the model's.
- Placing goes through TrackEditor._place() (undo, rebuild, flash on
  closing) - the same path as O and the mouse.
- English in the repo, German entries in Lang.

## Left to the builder

- Exact layout: tile size, spacing, how far right, the dropdown's form, as
  long as it is opened and chosen with the mouse.
- Whether the desktop bar lives in the main 3D scene in front of the camera
  or in an overlay viewport.
- The miniature's scale (one common scale or each fitted to its tile).
- Tests: logic (which group a tile places, dimmed states, dropdown choice
  -> group) in run_tests; the scene check gets a case that clicks tiles in
  a real window (desktop) and checks the placed pieces and the hover turn.

## Changes after the first build (user, 2026-12-21)

- Bug: the miniatures must stay fixed in their tiles, without lag or
  jitter, also while the view changes (turn, zoom, move, VR head).
  Root cause found: physics interpolation is on project-wide
  (project.godot common/physics_interpolation=true); the miniatures are
  world nodes moved in _process, so they are interpolated in the physics
  tick and trail the camera (whose rig has interpolation off). They are now
  children of the camera (desktop) / the dome (VR) with interpolation off and
  a fixed local transform, recomputed only when the layout, the window size
  or the camera's projection changes.
- Four tiles instead of five, in this order:
  1. "Track / curve" (normal mode, never places): its miniature is a piece
     of straight with a curve at its end.
  2. "Loop": one tile; a button in the tile toggles left / right (the
     miniature mirrors), a second button chooses the radius (8..30 m).
     A click on the tile (outside the buttons) places the loop.
  3. "Corkscrew": the same with left / right and the length (80..160 m).
  4. "Drawbridge" (new): places a straight with a drawbridge ("bridge":
     true, as the B key sets it; drawbridges need straights of at least
     40 m). Its button chooses the length: 40..120 m in 10 m steps, default
     60 m (my call: the user did not name sizes). No left / right.
- Side and sizes are kept per editor session.
