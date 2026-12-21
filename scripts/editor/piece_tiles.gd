class_name PieceTiles
extends RefCounted
## Logic of the piece palette in the track editor: the four tiles (track /
## curve, loop, corkscrew, drawbridge), their side and sizes and the groups
## they place. No scene nodes here, so it can be tested headless.

const KINDS := ["track", "loop", "cork", "bridge"]
## Drawbridge lengths: BRIDGE_MIN .. BRIDGE_MAX in BRIDGE_STEP (drawbridges need 40 m).
const BRIDGE_MIN := 40.0
const BRIDGE_MAX := 120.0
const BRIDGE_STEP := 10.0
const BRIDGE_DEFAULT := 60.0

## Side of the loop and of the corkscrew: +1 right, -1 left (as O / K).
var loop_side := 1
var cork_side := 1
## The chosen loop radius in metres.
var loop_r := TrackPath.LOOP_RADIUS
## The chosen corkscrew length in metres.
var cork_len := Corkscrew.L_DEFAULT
## The chosen drawbridge length in metres.
var bridge_len := BRIDGE_DEFAULT


## The loop radii the size button offers (8 to 30 m in 2 m steps).
static func loop_sizes() -> Array:
	return _range(TrackEditorModel.LOOP_R_MIN, TrackEditorModel.LOOP_R_MAX, 2.0)


## The corkscrew lengths the size button offers (L_MIN to L_MAX in L_STEP steps).
static func cork_sizes() -> Array:
	return _range(Corkscrew.L_MIN, Corkscrew.L_MAX, Corkscrew.L_STEP)


## The drawbridge lengths the size button offers (40 to 120 m in 10 m steps).
static func bridge_sizes() -> Array:
	return _range(BRIDGE_MIN, BRIDGE_MAX, BRIDGE_STEP)


static func _range(lo: float, hi: float, step: float) -> Array:
	var out := []
	var v := lo
	while v <= hi + 0.001:
		out.append(v)
		v += step
	return out


## True while the track has an open end that a piece can be added to.
static func acts(model: TrackEditorModel) -> bool:
	return model.has_start and model.start_dir != Vector2.ZERO and not model.closed


## The drawbridge straight of the chosen length.
func bridge_piece() -> Dictionary:
	var p := TrackEditorModel.straight(bridge_len)
	p["bridge"] = true
	return p


## The pieces a miniature shows: track / curve a piece of straight with a
## curve at its end (kept short: the more compact, the larger it is drawn);
## the others the piece with the current side and size.
func pieces(kind: String) -> Array:
	match kind:
		"loop":
			return [{"t": "O", "side": loop_side, "r": loop_r}]
		"cork":
			return [{"t": "K", "side": cork_side, "l": cork_len}]
		"bridge":
			return [bridge_piece()]
	return [TrackEditorModel.straight(24.0), TrackEditorModel.curve("R", 90, 40)]


## The straight a miniature ends with: none after the track / curve tile's
## curve (it reads as straight-then-curve), PieceMini.LEAD after the others.
static func lead_out(kind: String) -> float:
	return 0.0 if kind == "track" else PieceMini.LEAD


## The group a click on the tile places (empty for the track / curve tile).
func group(kind: String, model: TrackEditorModel) -> Array:
	match kind:
		"loop":
			return model.loop_group(loop_side, loop_r)
		"cork":
			return model.corkscrew_group_len(cork_side, cork_len)
		"bridge":
			return model.group_for(bridge_piece())
	return []
