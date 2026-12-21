class_name PieceTiles
extends RefCounted
## Logic of the piece palette in the track editor: the five tiles, their sizes
## and the groups they place. No scene nodes here, so it can be tested headless.

const KINDS := ["normal", "loop_l", "loop_r", "cork_l", "cork_r"]

## The chosen loop radius in metres.
var loop_r := TrackPath.LOOP_RADIUS
## The chosen corkscrew length in metres.
var cork_len := Corkscrew.L_DEFAULT


## The loop radii the dropdown offers (8 to 30 m in 2 m steps).
static func loop_sizes() -> Array:
	var out := []
	var r := TrackEditorModel.LOOP_R_MIN
	while r <= TrackEditorModel.LOOP_R_MAX + 0.001:
		out.append(r)
		r += 2.0
	return out


## The corkscrew lengths the dropdown offers (L_MIN to L_MAX in L_STEP steps).
static func cork_sizes() -> Array:
	var out := []
	var l := Corkscrew.L_MIN
	while l <= Corkscrew.L_MAX + 0.001:
		out.append(l)
		l += Corkscrew.L_STEP
	return out


## True while the track has an open end that a piece can be added to.
static func acts(model: TrackEditorModel) -> bool:
	return model.has_start and model.start_dir != Vector2.ZERO and not model.closed


## The pieces a miniature shows.
func pieces(kind: String) -> Array:
	match kind:
		"loop_l":
			return [{"t": "O", "side": -1, "r": loop_r}]
		"loop_r":
			return [{"t": "O", "side": 1, "r": loop_r}]
		"cork_l":
			return [{"t": "K", "side": -1, "l": cork_len}]
		"cork_r":
			return [{"t": "K", "side": 1, "l": cork_len}]
	return [TrackEditorModel.straight(20.0), TrackEditorModel.curve("R", 90.0, 55.0)]


## The group a click on the tile places (empty for the normal tile).
func group(kind: String, model: TrackEditorModel) -> Array:
	match kind:
		"loop_l":
			return model.loop_group(-1, loop_r)
		"loop_r":
			return model.loop_group(1, loop_r)
		"cork_l":
			return model.corkscrew_group_len(-1, cork_len)
		"cork_r":
			return model.corkscrew_group_len(1, cork_len)
	return []
