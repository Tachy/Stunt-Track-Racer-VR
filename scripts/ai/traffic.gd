class_name Traffic
## How a computer driver moves in a field: which lane it takes and how fast
## it may go with the other cars around it. Pure decisions on numbers;
## AiDriver does the driving.
##
## cars: [{ahead: m along the road (behind: negative), v: m/s, lat: m}].

const SIDE_GAP := 3.0         # lateral centre distance of two cars side by side
const IN_LANE := 2.8          # less than this apart: the same lane
const ALONGSIDE := 7.0        # m ahead / behind: no room to change over
const FOLLOW := 7.0           # m to the car ahead, plus ...
const FOLLOW_TIME := 0.25     # s at the own speed
const STUNT_TIME := 0.75      # s: ... towards jumps and loops
const FIRM := 0.6             # 1/s: how hard the distance is kept
const PASS_TIME := 3.5        # s a pass takes: none begins closer to a jump or loop
const LINE_UP_TIME := 7.0     # s before one the drivers open their gaps
const STANDING := 4.0         # m/s: a car slower than this stands in the way
const HALF := 2.0             # lane of two cars side by side over a jump


## {lane, cap}: the lane to take (from the one wanted) and the speed not to
## exceed (INF: no car in the way). stunt: m to the next jump, loop or
## corkscrew (0: in it); room: the outermost lane.
static func decide(v: float, lat: float, wanted: float, target: float, stunt: float, room: float, cars: Array, pushy := false) -> Dictionary:
	var lane := clampf(wanted, -room, room)
	var lining_up := stunt < v * LINE_UP_TIME
	var may_pass := stunt > v * PASS_TIME
	# the next car in the own lane
	var front := {}
	for c in cars:
		if c["ahead"] > 0.0 and absf(c["lat"] - lat) < IN_LANE and (front.is_empty() or c["ahead"] < front["ahead"]):
			front = c
	var cap := INF
	if not front.is_empty():
		var standing: bool = front["v"] < STANDING
		var want := FOLLOW + v * (STUNT_TIME if lining_up else (0.0 if pushy else FOLLOW_TIME))
		cap = maxf(front["v"] + (front["ahead"] - want) * FIRM, 0.0)
		if standing:
			cap = maxf(cap, 8.0)       # rolls around it
		if (may_pass or standing) and front["v"] < target - 1.0 and front["ahead"] < 12.0 + v * (2.0 if standing else 0.8):
			var way := _way_past(front, lat, room, cars)
			if is_finite(way):
				lane = way
	if not may_pass and not (not front.is_empty() and front["v"] < STANDING):
		lane = _line_up(lat, cars)
	# alongside: keep room
	var left := -INF
	var right := INF
	for c in cars:
		if absf(c["ahead"]) < ALONGSIDE:
			if c["lat"] < lat:
				left = maxf(left, c["lat"])
			else:
				right = minf(right, c["lat"])
	if is_finite(left) and is_finite(right) and not may_pass:
		cap = minf(cap, v - 3.0)       # three abreast towards a jump: the middle one gives way
	lane = minf(maxf(lane, left + SIDE_GAP), right - SIDE_GAP) if right - left >= SIDE_GAP * 2.0 else (left + right) * 0.5
	return {"lane": clampf(lane, -room, room), "cap": cap}


## The lane past the car ahead: the side with more room, if it is free.
static func _way_past(front: Dictionary, lat: float, room: float, cars: Array) -> float:
	var best := INF
	var best_cost := INF
	for side: float in [-1.0, 1.0]:
		var lane: float = front["lat"] + side * (SIDE_GAP + 0.2)
		if absf(lane) > room:
			continue
		var cost := absf(lane - lat)
		for c in cars:
			if absf(c["lat"] - lane) < IN_LANE and c["ahead"] > -ALONGSIDE - 3.0 and c["ahead"] < front["ahead"] + 15.0:
				cost = INF
		if cost < best_cost:
			best_cost = cost
			best = lane
	return best


## Before and in a jump or loop: the middle, with a car close by the own half.
static func _line_up(lat: float, cars: Array) -> float:
	var near := {}
	for c in cars:
		if absf(c["ahead"]) < 20.0 and (near.is_empty() or absf(c["ahead"]) < absf(near["ahead"])):
			near = c
	if near.is_empty():
		return 0.0
	var side := signf(lat - near["lat"])
	if side == 0.0:
		side = 1.0 if near["ahead"] < 0.0 else -1.0
	return side * HALF
