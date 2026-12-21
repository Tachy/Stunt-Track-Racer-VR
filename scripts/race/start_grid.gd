class_name StartGrid
## Starting places of a field: rows of two, the front row first. The last row
## stands where a single car starts (Race.START_S), the others ahead of it -
## unless the front row would lose its run-up to the first jump, loop or
## corkscrew: then the rows move back, behind the start line (s below 0).

const FIRST := 8.0            # m past the line: the start of a single car
const ROW := 11.0
const LAT := 2.4
## Room a row needs before and behind it (m), and how far back rows may be.
const ROOM := 4
const MAX_BACK := 130.0


## [s, lateral] for up to `cars` cars; fewer if the track has no room.
static func places(path: TrackPath, cars: int) -> Array:
	var rows := (cars + 1) / 2
	var front := FIRST + (rows - 1) * ROW
	var need := first_stunt(path) - TrackPath.JUMP_RUNUP
	front = clampf(need, FIRST, front)
	var out := []
	var s := front
	while out.size() < cars and s > -minf(MAX_BACK, path.total_length * 0.25):
		if _fits(path, s):
			var lat := minf(LAT, path.half_width[path.index_at_s(s)] * 0.5)
			out.append([s, lat])
			if out.size() < cars:
				out.append([s, -lat])
			s -= ROW
		else:
			s -= 1.0
	if out.is_empty():
		out.append([FIRST, LAT])    # no room at all: the single car's start
	return out


## Where the first jump, loop or corkscrew of the lap begins.
static func first_stunt(path: TrackPath) -> float:
	var at := INF
	for g in AiProfile.jumps(path):
		at = minf(at, path.s_arr[g[0]])
	for p in path.pieces:
		if TrackPath.is_stunt(p):
			at = minf(at, p["s0"])
	return at


static func _fits(path: TrackPath, s: float) -> bool:
	for k in range(-ROOM, ROOM + 1, 2):
		if not path._crane_spot(path.index_at_s(s + k), true):
			return false
	return true
